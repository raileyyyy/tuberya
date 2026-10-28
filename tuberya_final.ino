#define ENABLE_DATABASE

#include <WiFi.h>
#include <WiFiClientSecure.h>
#include <Wire.h>
#include <Adafruit_MPU6050.h>
#include <Adafruit_Sensor.h>
#include <FirebaseClient.h>

// -------------------- USER CONFIGURATION --------------------

#define WIFI_SSID       ""
#define WIFI_PASSWORD   ""

#define DATABASE_URL    "https://tuberya-b698f-default-rtdb.asia-southeast1.firebasedatabase.app"

constexpr float INLET_PULSES_PER_LITER  = 450.0f;
constexpr float OUTLET_PULSES_PER_LITER = 450.0f;

constexpr float PRESSURE_RANGE_KPA = 1600.0f;

constexpr float PRESSURE_DIVIDER_RATIO = 1.5f;
constexpr float PRESSURE_ZERO_V = 0.50f;
constexpr float PRESSURE_FULL_V = 4.50f;

constexpr uint32_t UPLOAD_INTERVAL_MS = 5000;
constexpr uint32_t WIFI_RETRY_MS = 10000;
constexpr uint32_t SENSOR_SAMPLE_MS = 20;


constexpr uint8_t PRESSURE_PIN = 34;
constexpr uint8_t INLET_FLOW_PIN = 27;
constexpr uint8_t OUTLET_FLOW_PIN = 26;

TwoWire I2CBusA(0);
TwoWire I2CBusB(1);

Adafruit_MPU6050 mpuA;
Adafruit_MPU6050 mpuB;

bool mpuAAvailable = false;
bool mpuBAvailable = false;
bool pressureAvailable = true;


// No Firebase Authentication: relies on open Realtime Database rules.
NoAuth no_auth;
FirebaseApp app;
WiFiClientSecure ssl_client;
using AsyncClient = AsyncClientClass;
AsyncClient aClient(ssl_client);
RealtimeDatabase Database;

bool firebaseStarted = false;


volatile uint32_t inletPulses = 0;
volatile uint32_t outletPulses = 0;

uint32_t previousInletPulses = 0;
uint32_t previousOutletPulses = 0;

float inletFlowLpm = 0.0f;
float outletFlowLpm = 0.0f;
float inletTotalLiters = 0.0f;
float outletTotalLiters = 0.0f;


struct VibrationStats {
  double sumSquares = 0.0;
  float peak = 0.0f;
  uint32_t samples = 0;
  float rms = 0.0f;
};

VibrationStats vibrationA;
VibrationStats vibrationB;

float aAx = 0.0f, aAy = 0.0f, aAz = 0.0f;
float bAx = 0.0f, bAy = 0.0f, bAz = 0.0f;

uint32_t lastSensorSampleMs = 0;
uint32_t lastUploadMs = 0;
uint32_t lastWiFiAttemptMs = 0;


void IRAM_ATTR inletPulseISR() {
  inletPulses++;
}

void IRAM_ATTR outletPulseISR() {
  outletPulses++;
}


void initializeSensors() {
  analogReadResolution(12);
  analogSetPinAttenuation(PRESSURE_PIN, ADC_11db);

  pinMode(INLET_FLOW_PIN, INPUT_PULLUP);
  pinMode(OUTLET_FLOW_PIN, INPUT_PULLUP);

  attachInterrupt(digitalPinToInterrupt(INLET_FLOW_PIN),
                  inletPulseISR, FALLING);
  attachInterrupt(digitalPinToInterrupt(OUTLET_FLOW_PIN),
                  outletPulseISR, FALLING);

  I2CBusA.begin(21, 22, 400000);
  I2CBusB.begin(18, 19, 400000);

  mpuAAvailable = mpuA.begin(0x68, &I2CBusA);
  mpuBAvailable = mpuB.begin(0x68, &I2CBusB);

  if (mpuAAvailable) {
    mpuA.setAccelerometerRange(MPU6050_RANGE_4_G);
    mpuA.setFilterBandwidth(MPU6050_BAND_44_HZ);
    Serial.println("MPU6050 A ready");
  } else {
    Serial.println("WARNING: MPU6050 A unavailable");
  }

  if (mpuBAvailable) {
    mpuB.setAccelerometerRange(MPU6050_RANGE_4_G);
    mpuB.setFilterBandwidth(MPU6050_BAND_44_HZ);
    Serial.println("MPU6050 B ready");
  } else {
    Serial.println("WARNING: MPU6050 B unavailable");
  }

  Serial.println("Flow interrupts and pressure ADC initialized");
}


void connectWiFi() {
  if (WiFi.status() == WL_CONNECTED) {
    return;
  }

  const uint32_t now = millis();
  if (now - lastWiFiAttemptMs < WIFI_RETRY_MS) {
    return;
  }

  lastWiFiAttemptMs = now;
  Serial.println("Starting Wi-Fi connection...");
  WiFi.mode(WIFI_STA);
  WiFi.begin(WIFI_SSID, WIFI_PASSWORD);
}

void processFirebaseResult(AsyncResult &result) {
  if (!result.isResult()) {
    return;
  }

  if (result.isError()) {
    Serial.printf("Firebase %s failed: %s (code %d)\n",
                  result.uid().c_str(),
                  result.error().message().c_str(),
                  result.error().code());
  } else if (result.available()) {
    Serial.printf("Firebase %s OK\n", result.uid().c_str());
  }
}

// Runs once Wi-Fi is up, from loop().
void initializeFirebase() {
  Serial.print("Wi-Fi connected, IP: ");
  Serial.println(WiFi.localIP());

  // Skip SSL certificate verification (development/testing).
  ssl_client.setInsecure();
  ssl_client.setConnectionTimeout(1000);
  ssl_client.setHandshakeTimeout(5);

  initializeApp(aClient, app, getAuth(no_auth),
                processFirebaseResult, "noAuthTask");
  app.getApp<RealtimeDatabase>(Database);
  Database.url(DATABASE_URL);

  firebaseStarted = true;
  Serial.println("Firebase initialized");
}

bool firebaseReady() {
  return firebaseStarted &&
         WiFi.status() == WL_CONNECTED &&
         app.ready();
}


void updateFlowMeasurements() {
  static uint32_t previousFlowTime = 0;
  const uint32_t now = millis();

  if (previousFlowTime == 0) {
    previousFlowTime = now;
    return;
  }

  const uint32_t elapsedMs = now - previousFlowTime;
  if (elapsedMs == 0) {
    return;
  }

  uint32_t inletNow;
  uint32_t outletNow;

  noInterrupts();
  inletNow = inletPulses;
  outletNow = outletPulses;
  interrupts();

  const uint32_t inletDelta = inletNow - previousInletPulses;
  const uint32_t outletDelta = outletNow - previousOutletPulses;
  const float elapsedSeconds = elapsedMs / 1000.0f;

  inletFlowLpm =
      (inletDelta / INLET_PULSES_PER_LITER) *
      (60.0f / elapsedSeconds);

  outletFlowLpm =
      (outletDelta / OUTLET_PULSES_PER_LITER) *
      (60.0f / elapsedSeconds);

  inletTotalLiters = inletNow / INLET_PULSES_PER_LITER;
  outletTotalLiters = outletNow / OUTLET_PULSES_PER_LITER;

  previousInletPulses = inletNow;
  previousOutletPulses = outletNow;
  previousFlowTime = now;
}


float readPressureKPa() {
  uint32_t totalMilliVolts = 0;
  constexpr int NUM_READINGS = 10;

  for (int i = 0; i < NUM_READINGS; i++) {
    totalMilliVolts += analogReadMilliVolts(PRESSURE_PIN);
  }

  const float adcVoltage =
      (totalMilliVolts / static_cast<float>(NUM_READINGS)) / 1000.0f;

  const float sensorVoltage = adcVoltage * PRESSURE_DIVIDER_RATIO;

  float pressureKPa =
      ((sensorVoltage - PRESSURE_ZERO_V) /
       (PRESSURE_FULL_V - PRESSURE_ZERO_V)) *
      PRESSURE_RANGE_KPA;

  if (pressureKPa < 0.0f) {
    pressureKPa = 0.0f;
  }

  return pressureKPa;
}


void updateVibration(Adafruit_MPU6050 &mpu,
                     bool available,
                     VibrationStats &stats,
                     float &ax, float &ay, float &az) {
  if (!available) {
    return;
  }

  sensors_event_t accel;
  sensors_event_t gyro;
  sensors_event_t temp;

  // Adafruit_MPU6050::getEvent returns void.
  mpu.getEvent(&accel, &gyro, &temp);

  ax = accel.acceleration.x;
  ay = accel.acceleration.y;
  az = accel.acceleration.z;

  const float magnitude = sqrtf(ax * ax + ay * ay + az * az);
  const float dynamicMagnitude = fabsf(magnitude - 9.80665f);

  stats.sumSquares +=
      static_cast<double>(dynamicMagnitude) * dynamicMagnitude;

  if (dynamicMagnitude > stats.peak) {
    stats.peak = dynamicMagnitude;
  }

  stats.samples++;
}

void sampleSensors() {
  const uint32_t now = millis();

  if (now - lastSensorSampleMs < SENSOR_SAMPLE_MS) {
    return;
  }

  lastSensorSampleMs = now;

  updateVibration(mpuA, mpuAAvailable,
                  vibrationA, aAx, aAy, aAz);
  updateVibration(mpuB, mpuBAvailable,
                  vibrationB, bAx, bAy, bAz);

  updateFlowMeasurements();
}

void finalizeVibrationWindow() {
  if (vibrationA.samples > 0) {
    vibrationA.rms = sqrt(
        vibrationA.sumSquares / vibrationA.samples);
  }

  if (vibrationB.samples > 0) {
    vibrationB.rms = sqrt(
        vibrationB.sumSquares / vibrationB.samples);
  }
}

void resetVibrationWindow() {
  vibrationA.sumSquares = 0.0;
  vibrationA.peak = 0.0f;
  vibrationA.samples = 0;

  vibrationB.sumSquares = 0.0;
  vibrationB.peak = 0.0f;
  vibrationB.samples = 0;
}


// NaN/inf would print as "nan"/"inf", which is not valid JSON.
String jsonNumber(float value) {
  return isfinite(value) ? String(value, 3) : String("null");
}

const char *jsonBool(bool value) {
  return value ? "true" : "false";
}

String flowJSON(float rate, float total) {
  return String("{\"flow_rate_lpm\":") + jsonNumber(rate) +
         ",\"total_liters\":" + jsonNumber(total) + "}";
}

String vibrationJSON(bool available, float ax, float ay, float az,
                     const VibrationStats &stats) {
  if (!available) {
    return String("{\"available\":false}");
  }

  return String("{\"available\":true") +
         ",\"ax_m_s2\":" + jsonNumber(ax) +
         ",\"ay_m_s2\":" + jsonNumber(ay) +
         ",\"az_m_s2\":" + jsonNumber(az) +
         ",\"rms_m_s2\":" + jsonNumber(stats.rms) +
         ",\"peak_m_s2\":" + jsonNumber(stats.peak) +
         ",\"sample_count\":" + String(stats.samples) + "}";
}

String buildPayload(float pressureKPa) {
  String json = "{";

  json += String("\"device\":{\"online\":true,\"uptime_ms\":") +
          String(millis()) + ",\"wifi_connected\":" +
          jsonBool(WiFi.status() == WL_CONNECTED) + "}";

  json += ",\"flow_in\":" + flowJSON(inletFlowLpm, inletTotalLiters);
  json += ",\"flow_out\":" + flowJSON(outletFlowLpm, outletTotalLiters);

  json += String(",\"pressure\":{\"available\":") +
          jsonBool(pressureAvailable) +
          ",\"pressure_kpa\":" + jsonNumber(pressureKPa) +
          ",\"pressure_bar\":" + jsonNumber(pressureKPa / 100.0f) +
          ",\"pressure_psi\":" + jsonNumber(pressureKPa * 0.1450377f) + "}";

  json += ",\"vibration_a\":" +
          vibrationJSON(mpuAAvailable, aAx, aAy, aAz, vibrationA);
  json += ",\"vibration_b\":" +
          vibrationJSON(mpuBAvailable, bAx, bAy, bAz, vibrationB);

  json += String(",\"sensor_health\":{\"pressure\":") +
          jsonBool(pressureAvailable) +
          ",\"flow_in\":true,\"flow_out\":true" +
          ",\"mpu6050_a\":" + jsonBool(mpuAAvailable) +
          ",\"mpu6050_b\":" + jsonBool(mpuBAvailable) + "}";

  // Firebase fills in the real time on write.
  json += ",\"timestamp\":{\".sv\":\"timestamp\"}";

  json += "}";
  return json;
}

// FIREBASE UPLOAD

void uploadReadings() {
  const float pressureKPa = readPressureKPa();
  finalizeVibrationWindow();

  if (!firebaseReady()) {
    Serial.println("Firebase unavailable; upload skipped");
    resetVibrationWindow();
    return;
  }

  const String payload = buildPayload(pressureKPa);

  // Asynchronous: results are printed by processFirebaseResult.
  Database.set<object_t>(aClient, "/water_monitoring/current",
                         object_t(payload), processFirebaseResult,
                         "currentUpload");
  Database.push<object_t>(aClient, "/water_monitoring/history",
                          object_t(payload), processFirebaseResult,
                          "historyUpload");

  Serial.printf(
      "Inlet: %.2f L/min | Outlet: %.2f L/min | Pressure: %.1f kPa\n",
      inletFlowLpm, outletFlowLpm, pressureKPa);

  resetVibrationWindow();
}


void setup() {
  Serial.begin(115200);
  delay(300);

  Serial.println();
  Serial.println("ESP32 Smart Water Monitoring System");
  Serial.println("Initializing sensors...");

  initializeSensors();

  WiFi.mode(WIFI_STA);
  WiFi.begin(WIFI_SSID, WIFI_PASSWORD);
  lastWiFiAttemptMs = millis();

  lastUploadMs = millis();
  lastSensorSampleMs = millis();

  Serial.println("Initialization complete");
}

void loop() {
  // Required by FirebaseClient
  app.loop();

  sampleSensors();
  connectWiFi();

  if (!firebaseStarted && WiFi.status() == WL_CONNECTED) {
    initializeFirebase();
  }

  const uint32_t now = millis();

  if (now - lastUploadMs >= UPLOAD_INTERVAL_MS) {
    lastUploadMs = now;
    uploadReadings();
  }

}