#include <WiFi.h>
#include <Wire.h>
#include <Adafruit_MPU6050.h>
#include <Adafruit_Sensor.h>
#include <Firebase_ESP_Client.h>
#include "addons/TokenHelper.h"
#include "addons/RTDBHelper.h"

// -------------------- USER CONFIGURATION --------------------

#define WIFI_SSID       ""
#define WIFI_PASSWORD   ""

#define API_KEY         "AIzaSyB66Sr-E7PKS1848PhtCL9jOjRRnNPTf4A"
#define DATABASE_URL    "https://tuberya-b698f-default-rtdb.asia-southeast1.firebasedatabase.app"
#define USER_EMAIL      "tuberya@iot.com"
#define USER_PASSWORD   "tuberya1"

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


FirebaseData fbdo;
FirebaseAuth auth;
FirebaseConfig config;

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

void initializeFirebase() {
  config.api_key = API_KEY;
  config.database_url = DATABASE_URL;

  auth.user.email = USER_EMAIL;
  auth.user.password = USER_PASSWORD;

  config.token_status_callback = tokenStatusCallback;
  config.max_token_generation_retry = 5;

  Firebase.begin(&config, &auth);
  Firebase.reconnectWiFi(true);
  firebaseStarted = true;
}

bool firebaseReady() {
  return firebaseStarted &&
         WiFi.status() == WL_CONNECTED &&
         Firebase.ready();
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


void addFlowJSON(FirebaseJson &json, const char *path,
                 float rate, float total) {
  const String base(path);
  json.set(base + "/flow_rate_lpm", rate);
  json.set(base + "/total_liters", total);
}

void addVibrationJSON(FirebaseJson &json, const char *path,
                      bool available, float ax, float ay, float az,
                      const VibrationStats &stats) {
  const String base(path);
  json.set(base + "/available", available);

  if (!available) {
    return;
  }

  json.set(base + "/ax_m_s2", ax);
  json.set(base + "/ay_m_s2", ay);
  json.set(base + "/az_m_s2", az);
  json.set(base + "/rms_m_s2", stats.rms);
  json.set(base + "/peak_m_s2", stats.peak);
  json.set(base + "/sample_count", static_cast<int>(stats.samples));
}

FirebaseJson buildPayload(float pressureKPa) {
  FirebaseJson json;

  json.set("device/online", true);
  json.set("device/uptime_ms", static_cast<double>(millis()));
  json.set("device/wifi_connected", WiFi.status() == WL_CONNECTED);

  addFlowJSON(json, "flow_in", inletFlowLpm, inletTotalLiters);
  addFlowJSON(json, "flow_out", outletFlowLpm, outletTotalLiters);

  json.set("pressure/available", pressureAvailable);
  json.set("pressure/pressure_kpa", pressureKPa);
  json.set("pressure/pressure_bar", pressureKPa / 100.0f);
  json.set("pressure/pressure_psi", pressureKPa * 0.1450377f);

  addVibrationJSON(json, "vibration_a", mpuAAvailable,
                   aAx, aAy, aAz, vibrationA);
  addVibrationJSON(json, "vibration_b", mpuBAvailable,
                   bAx, bAy, bAz, vibrationB);

  json.set("sensor_health/pressure", pressureAvailable);
  json.set("sensor_health/flow_in", true);
  json.set("sensor_health/flow_out", true);
  json.set("sensor_health/mpu6050_a", mpuAAvailable);
  json.set("sensor_health/mpu6050_b", mpuBAvailable);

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

  FirebaseJson currentPayload = buildPayload(pressureKPa);

  const bool currentOK = Firebase.RTDB.setJSON(
      &fbdo,
      "/water_monitoring/current",
      &currentPayload);

  if (currentOK) {
    Serial.println("Current readings uploaded");
  } else {
    Serial.print("Current upload failed: ");
    Serial.println(fbdo.errorReason());
  }

  FirebaseJson historyPayload = buildPayload(pressureKPa);
  historyPayload.set("timestamp_ms", static_cast<double>(millis()));

  const bool historyOK = Firebase.RTDB.pushJSON(
      &fbdo,
      "/water_monitoring/history",
      &historyPayload);

  if (historyOK) {
    Serial.println("History record saved");
  } else {
    Serial.print("History upload failed: ");
    Serial.println(fbdo.errorReason());
  }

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

  initializeFirebase();

  lastUploadMs = millis();
  lastSensorSampleMs = millis();

  Serial.println("Initialization complete");
}

void loop() {
  sampleSensors();
  connectWiFi();

  const uint32_t now = millis();

  if (now - lastUploadMs >= UPLOAD_INTERVAL_MS) {
    lastUploadMs = now;
    uploadReadings();
  }

}
