#define ENABLE_DATABASE

// =====================================================
// LIBRARIES
// =====================================================

#include <Wire.h>
#include <Adafruit_MPU6050.h>
#include <Adafruit_Sensor.h>

#include <WiFi.h>
#include <WiFiClientSecure.h>
#include <FirebaseClient.h>


// =====================================================
// WIFI SETTINGS
// =====================================================

#define WIFI_SSID "GANAPIN"
#define WIFI_PASSWORD "ganapin2648"


// =====================================================
// FIREBASE REALTIME DATABASE
// =====================================================

// Example:
// https://your-project-default-rtdb.asia-southeast1.firebasedatabase.app
//
// Copy this from:
// Firebase Console -> Realtime Database

#define DATABASE_URL "https://tuberya-b698f-default-rtdb.asia-southeast1.firebasedatabase.app/"


// =====================================================
// FIREBASE OBJECTS
// =====================================================

// No Firebase Authentication
NoAuth no_auth;


// Firebase application
FirebaseApp app;


// Secure WiFi client
WiFiClientSecure ssl_client;


// Async Firebase client
using AsyncClient = AsyncClientClass;

AsyncClient aClient(ssl_client);


// Realtime Database
RealtimeDatabase Database;


// =====================================================
// MPU6050 SENSORS
// =====================================================

// MPU6050 #1
// Address = 0x68
// AD0 -> GND

Adafruit_MPU6050 mpu1;


// MPU6050 #2
// Address = 0x69
// AD0 -> 3.3V

Adafruit_MPU6050 mpu2;


bool mpu1Found = false;
bool mpu2Found = false;


// =====================================================
// MPU6050 #1 DATA
// =====================================================

// Acceleration
float mpu1_ax = 0.0;
float mpu1_ay = 0.0;
float mpu1_az = 0.0;


// Gyroscope
float mpu1_gx = 0.0;
float mpu1_gy = 0.0;
float mpu1_gz = 0.0;


// =====================================================
// MPU6050 #2 DATA
// =====================================================

// Acceleration
float mpu2_ax = 0.0;
float mpu2_ay = 0.0;
float mpu2_az = 0.0;


// Gyroscope
float mpu2_gx = 0.0;
float mpu2_gy = 0.0;
float mpu2_gz = 0.0;


// =====================================================
// WATER FLOW SENSOR
// =====================================================

// YF-S201 signal pin
const int flowPin = 27;


// Pulse counter
volatile unsigned long pulseCount = 0;


// Flow rate in liters per minute
float flowRate = 0.0;


// =====================================================
// TIMING
// =====================================================

unsigned long lastFlowTime = 0;
unsigned long lastMPUTime = 0;
unsigned long lastPrintTime = 0;
unsigned long lastFirebaseUpload = 0;


// Flow calculation every 1 second
const unsigned long FLOW_INTERVAL = 1000;


// MPU6050 sampling every 100 ms
const unsigned long MPU_INTERVAL = 100;


// Serial Monitor output every 1 second
const unsigned long PRINT_INTERVAL = 1000;


// Firebase upload every 5 seconds
const unsigned long FIREBASE_INTERVAL = 5000;


// =====================================================
// WATER FLOW INTERRUPT
// =====================================================

void IRAM_ATTR pulseCounter() {

  pulseCount++;

}


// =====================================================
// UPDATE WATER FLOW SENSOR
// =====================================================

void updateFlowSensor() {

  unsigned long currentTime = millis();


  if (currentTime - lastFlowTime >= FLOW_INTERVAL) {

    float elapsedSeconds =
      (currentTime - lastFlowTime) / 1000.0;


    unsigned long pulses;


    // Safely copy pulse counter
    noInterrupts();

    pulses = pulseCount;

    pulseCount = 0;

    interrupts();


    // =================================================
    // YF-S201 CALCULATION
    // =================================================
    //
    // Frequency = 7.5 x Flow Rate
    //
    // Therefore:
    //
    // Flow Rate = Frequency / 7.5
    //
    // =================================================

    float frequency =
      pulses / elapsedSeconds;


    flowRate =
      frequency / 7.5;


    lastFlowTime =
      currentTime;
  }
}


// =====================================================
// UPDATE MPU6050 SENSORS
// =====================================================

void updateMPUs() {

  unsigned long currentTime = millis();


  if (
    currentTime - lastMPUTime
    < MPU_INTERVAL
  ) {

    return;

  }


  lastMPUTime =
    currentTime;


  sensors_event_t a;
  sensors_event_t g;
  sensors_event_t temp;


  // ===================================================
  // MPU6050 #1
  // ===================================================

  if (mpu1Found) {

    mpu1.getEvent(
      &a,
      &g,
      &temp
    );


    // Acceleration
    // Unit = m/s^2

    mpu1_ax =
      a.acceleration.x;

    mpu1_ay =
      a.acceleration.y;

    mpu1_az =
      a.acceleration.z;


    // Gyroscope
    // Unit = rad/s

    mpu1_gx =
      g.gyro.x;

    mpu1_gy =
      g.gyro.y;

    mpu1_gz =
      g.gyro.z;
  }


  // ===================================================
  // MPU6050 #2
  // ===================================================

  if (mpu2Found) {

    mpu2.getEvent(
      &a,
      &g,
      &temp
    );


    // Acceleration

    mpu2_ax =
      a.acceleration.x;

    mpu2_ay =
      a.acceleration.y;

    mpu2_az =
      a.acceleration.z;


    // Gyroscope

    mpu2_gx =
      g.gyro.x;

    mpu2_gy =
      g.gyro.y;

    mpu2_gz =
      g.gyro.z;
  }
}


// =====================================================
// FIREBASE CALLBACK
// =====================================================

void processFirebaseResult(
  AsyncResult &result
) {

  if (!result.isResult()) {

    return;

  }


  // Firebase event
  if (result.isEvent()) {

    Serial.print(
      "Firebase event: "
    );

    Serial.println(
      result.eventLog().message()
    );
  }


  // Debug information
  if (result.isDebug()) {

    Serial.print(
      "Firebase debug: "
    );

    Serial.println(
      result.debug()
    );
  }


  // Error
  if (result.isError()) {

    Serial.print(
      "Firebase ERROR: "
    );

    Serial.println(
      result.error().message()
    );


    Serial.print(
      "Error code: "
    );

    Serial.println(
      result.error().code()
    );
  }


  // Successful response
  if (result.available()) {

    Serial.print(
      "Firebase response: "
    );

    Serial.println(
      result.c_str()
    );
  }
}


// =====================================================
// UPLOAD DATA TO FIREBASE
// =====================================================

void uploadToFirebase() {

  unsigned long currentTime =
    millis();


  // Upload only every 5 seconds
  if (
    currentTime - lastFirebaseUpload
    < FIREBASE_INTERVAL
  ) {

    return;

  }


  lastFirebaseUpload =
    currentTime;


  // Make sure Firebase is ready
  if (!app.ready()) {

    Serial.println(
      "Firebase not ready."
    );

    return;
  }


  // ===================================================
  // CREATE JSON
  // ===================================================

  String json = "{";


  // ===================================================
  // WATER FLOW
  // ===================================================

  json +=
    "\"flow_lpm\":";

  json +=
    String(flowRate, 2);


  // ===================================================
  // MPU6050 #1
  // ===================================================

  json +=
    ",\"mpu1\":{";


  // Sensor connection status

  json +=
    "\"connected\":";

  json +=
    mpu1Found ? "true" : "false";


  // ---------------------------------------------------
  // ACCELERATION
  // ---------------------------------------------------

  json +=
    ",\"acceleration\":{";


  json +=
    "\"x\":";

  json +=
    String(mpu1_ax, 3);


  json +=
    ",\"y\":";

  json +=
    String(mpu1_ay, 3);


  json +=
    ",\"z\":";

  json +=
    String(mpu1_az, 3);


  json += "}";


  // ---------------------------------------------------
  // GYROSCOPE
  // ---------------------------------------------------

  json +=
    ",\"gyroscope\":{";


  json +=
    "\"x\":";

  json +=
    String(mpu1_gx, 3);


  json +=
    ",\"y\":";

  json +=
    String(mpu1_gy, 3);


  json +=
    ",\"z\":";

  json +=
    String(mpu1_gz, 3);


  json += "}";


  // Close MPU1
  json += "}";


  // ===================================================
  // MPU6050 #2
  // ===================================================

  json +=
    ",\"mpu2\":{";


  // Sensor connection status

  json +=
    "\"connected\":";

  json +=
    mpu2Found ? "true" : "false";


  // ---------------------------------------------------
  // ACCELERATION
  // ---------------------------------------------------

  json +=
    ",\"acceleration\":{";


  json +=
    "\"x\":";

  json +=
    String(mpu2_ax, 3);


  json +=
    ",\"y\":";

  json +=
    String(mpu2_ay, 3);


  json +=
    ",\"z\":";

  json +=
    String(mpu2_az, 3);


  json += "}";


  // ---------------------------------------------------
  // GYROSCOPE
  // ---------------------------------------------------

  json +=
    ",\"gyroscope\":{";


  json +=
    "\"x\":";

  json +=
    String(mpu2_gx, 3);


  json +=
    ",\"y\":";

  json +=
    String(mpu2_gy, 3);


  json +=
    ",\"z\":";

  json +=
    String(mpu2_gz, 3);


  json += "}";


  // Close MPU2
  json += "}";


  // ===================================================
  // FIREBASE SERVER TIMESTAMP
  // ===================================================

  json +=
    ",\"timestamp\":{\".sv\":\"timestamp\"}";


  // Close complete JSON
  json += "}";


  // ===================================================
  // DISPLAY BEFORE UPLOAD
  // ===================================================

  Serial.println();

  Serial.println(
    "Uploading to Firebase:"
  );

  Serial.println(json);


  // ===================================================
  // SEND TO FIREBASE
  // ===================================================

  Database.set<object_t>(
    aClient,
    "/pipe_monitor/latest",
    object_t(json),
    processFirebaseResult,
    "sensorUpload"
  );
}


// =====================================================
// PRINT SENSOR READINGS
// =====================================================

void printSensorData() {

  unsigned long currentTime =
    millis();


  if (
    currentTime - lastPrintTime
    < PRINT_INTERVAL
  ) {

    return;

  }


  lastPrintTime =
    currentTime;


  Serial.println();

  Serial.println(
    "======================================"
  );

  Serial.println(
    "          SENSOR READINGS"
  );

  Serial.println(
    "======================================"
  );


  // ===================================================
  // WATER FLOW
  // ===================================================

  Serial.print(
    "Flow Rate: "
  );

  Serial.print(
    flowRate,
    2
  );

  Serial.println(
    " L/min"
  );


  // ===================================================
  // MPU6050 #1
  // ===================================================

  Serial.println();

  Serial.println(
    "--- MPU6050 #1 (0x68) ---"
  );


  if (mpu1Found) {

    Serial.print(
      "Accel X: "
    );

    Serial.print(
      mpu1_ax
    );


    Serial.print(
      "  Y: "
    );

    Serial.print(
      mpu1_ay
    );


    Serial.print(
      "  Z: "
    );

    Serial.println(
      mpu1_az
    );


    Serial.print(
      "Gyro X: "
    );

    Serial.print(
      mpu1_gx
    );


    Serial.print(
      "  Y: "
    );

    Serial.print(
      mpu1_gy
    );


    Serial.print(
      "  Z: "
    );

    Serial.println(
      mpu1_gz
    );
  }

  else {

    Serial.println(
      "NOT DETECTED"
    );
  }


  // ===================================================
  // MPU6050 #2
  // ===================================================

  Serial.println();

  Serial.println(
    "--- MPU6050 #2 (0x69) ---"
  );


  if (mpu2Found) {

    Serial.print(
      "Accel X: "
    );

    Serial.print(
      mpu2_ax
    );


    Serial.print(
      "  Y: "
    );

    Serial.print(
      mpu2_ay
    );


    Serial.print(
      "  Z: "
    );

    Serial.println(
      mpu2_az
    );


    Serial.print(
      "Gyro X: "
    );

    Serial.print(
      mpu2_gx
    );


    Serial.print(
      "  Y: "
    );

    Serial.print(
      mpu2_gy
    );


    Serial.print(
      "  Z: "
    );

    Serial.println(
      mpu2_gz
    );
  }

  else {

    Serial.println(
      "NOT DETECTED"
    );
  }


  Serial.println(
    "======================================"
  );
}


// =====================================================
// CONNECT TO WIFI
// =====================================================

void connectWiFi() {

  Serial.println();

  Serial.print(
    "Connecting to WiFi"
  );


  WiFi.begin(
    WIFI_SSID,
    WIFI_PASSWORD
  );


  while (
    WiFi.status() != WL_CONNECTED
  ) {

    delay(300);

    Serial.print(".");
  }


  Serial.println();

  Serial.println(
    "WiFi connected!"
  );


  Serial.print(
    "ESP32 IP: "
  );

  Serial.println(
    WiFi.localIP()
  );
}


// =====================================================
// SETUP
// =====================================================

void setup() {

  Serial.begin(115200);

  delay(1000);


  Serial.println();

  Serial.println(
    "Starting Pipe Monitoring System..."
  );


  // ===================================================
  // WATER FLOW SENSOR
  // ===================================================

  pinMode(
    flowPin,
    INPUT_PULLUP
  );


  attachInterrupt(
    digitalPinToInterrupt(flowPin),
    pulseCounter,
    FALLING
  );


  lastFlowTime =
    millis();


  Serial.println(
    "YF-S201 initialized."
  );


  // ===================================================
  // I2C
  // ===================================================

  // SDA = GPIO32
  // SCL = GPIO33

  Wire.begin(
    32,
    33
  );


  // ===================================================
  // MPU6050 #1
  // ===================================================

  Serial.println(
    "Looking for MPU6050 #1 at 0x68..."
  );


  mpu1Found =
    mpu1.begin(
      0x68,
      &Wire
    );


  if (mpu1Found) {

    Serial.println(
      "MPU6050 #1 found!"
    );


    mpu1.setAccelerometerRange(
      MPU6050_RANGE_8_G
    );


    mpu1.setGyroRange(
      MPU6050_RANGE_500_DEG
    );


    mpu1.setFilterBandwidth(
      MPU6050_BAND_44_HZ
    );
  }

  else {

    Serial.println(
      "MPU6050 #1 NOT found!"
    );
  }


  // ===================================================
  // MPU6050 #2
  // ===================================================

  Serial.println(
    "Looking for MPU6050 #2 at 0x69..."
  );


  mpu2Found =
    mpu2.begin(
      0x69,
      &Wire
    );


  if (mpu2Found) {

    Serial.println(
      "MPU6050 #2 found!"
    );


    mpu2.setAccelerometerRange(
      MPU6050_RANGE_8_G
    );


    mpu2.setGyroRange(
      MPU6050_RANGE_500_DEG
    );


    mpu2.setFilterBandwidth(
      MPU6050_BAND_44_HZ
    );
  }

  else {

    Serial.println(
      "MPU6050 #2 NOT found!"
    );
  }


  // ===================================================
  // WIFI
  // ===================================================

  connectWiFi();


  // ===================================================
  // FIREBASE
  // ===================================================

  // Skip SSL certificate verification
  // Suitable for development/testing
  ssl_client.setInsecure();


  ssl_client.setConnectionTimeout(
    1000
  );


  ssl_client.setHandshakeTimeout(
    5
  );


  Serial.println();

  Serial.println(
    "Initializing Firebase without authentication..."
  );


  // ===================================================
  // NO AUTHENTICATION
  // ===================================================

  initializeApp(
    aClient,
    app,
    getAuth(no_auth),
    processFirebaseResult,
    "noAuthTask"
  );


  // Connect Firebase app
  // to Realtime Database
  app.getApp<RealtimeDatabase>(
    Database
  );


  // Set database URL
  Database.url(
    DATABASE_URL
  );


  Serial.println(
    "Firebase initialized."
  );


  Serial.println();

  Serial.println(
    "Setup complete!"
  );
}


// =====================================================
// MAIN LOOP
// =====================================================

void loop() {

  // Required by FirebaseClient
  app.loop();


  // Read water-flow sensor
  updateFlowSensor();


  // Read MPU6050 sensors
  updateMPUs();


  // Print values
  printSensorData();


  // Upload every 5 seconds
  uploadToFirebase();
}