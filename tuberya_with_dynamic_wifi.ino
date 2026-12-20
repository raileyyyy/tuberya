// TuBerya firmware with Wi-Fi setup through a hotspot: tuberya_final.ino
// plus the WiFiManager setup described in docs/device_wifi_setup.md.
// Build it on its own: the Arduino IDE compiles every .ino in a sketch
// folder together, so keep it out of tuberya_final.ino's folder.

#define ENABLE_DATABASE

#include <WiFi.h>
#include <WiFiManager.h>  // tzapu/WiFiManager, from the Library Manager
#include <WiFiClientSecure.h>
#include <Wire.h>
#include <Adafruit_MPU6050.h>
#include <Adafruit_Sensor.h>
#include <FirebaseClient.h>
#include <esp_timer.h>
#include <sys/time.h>
#include <time.h>

// -------------------- USER CONFIGURATION --------------------

// Optional default network, used only until a network is saved through the
// setup hotspot. Leave both blank to configure Wi-Fi from a phone instead
// (docs/device_wifi_setup.md).
#define WIFI_SSID       ""
#define WIFI_PASSWORD   ""

#define DATABASE_URL    ""

// Sent as device/firmware_id so uploaded frames show which build made them.
// Change it whenever this file changes before flashing.
constexpr const char *FIRMWARE_ID = "tuberya-final-wifisetup-3";

constexpr float INLET_PULSES_PER_LITER  = 450.0f;
constexpr float OUTLET_PULSES_PER_LITER = 450.0f;

constexpr float PRESSURE_RANGE_KPA = 1600.0f;

constexpr float PRESSURE_DIVIDER_RATIO = 1.5f;
constexpr float PRESSURE_ZERO_V = 0.50f;
constexpr float PRESSURE_FULL_V = 4.50f;

constexpr uint32_t UPLOAD_INTERVAL_MS = 5000;
constexpr uint32_t WIFI_RETRY_MS = 10000;

// Wi-Fi setup hotspot (docs/device_wifi_setup.md). The device opens it by
// itself when no network is saved or the saved one has been unreachable for
// WIFI_SETUP_AFTER_MS, and when an administrator asks from the app. The app
// shows the same hotspot name and password, so keep them in step with
// lib/core/constants/device_wifi.dart.
constexpr const char *SETUP_AP_PREFIX = "TuBerya-Setup-";
constexpr const char *SETUP_AP_PASSWORD = "tuberya-setup";  // 8+ characters
constexpr uint32_t WIFI_SETUP_AFTER_MS = 60000;
// The hotspot closes after this long without a phone on it, and the device
// goes back to its saved network.
constexpr uint16_t SETUP_PORTAL_TIMEOUT_S = 300;
// Seconds the setup page waits for a newly entered network to connect.
constexpr uint16_t SETUP_CONNECT_TIMEOUT_S = 20;

// Requests from the app to open the setup hotspot. The app writes
// {"requested_at": server time}; requests older than this are ignored so a
// device that was offline does not act on them later.
constexpr const char *WIFI_COMMAND_PATH =
    "/water_monitoring/device_commands/wifi_setup";
constexpr uint32_t WIFI_COMMAND_POLL_MS = 10000;
constexpr int64_t WIFI_COMMAND_MAX_AGE_MS = 120000;

// Backup only, for when the enclosure is open: holding the board's BOOT
// button (GPIO0) this long forgets the saved network and opens the hotspot.
// -1 disables it.
constexpr int8_t WIFI_RESET_BUTTON_PIN = 0;
constexpr uint32_t WIFI_RESET_HOLD_MS = 5000;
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

// A second connection for waveform recordings, so a 12 KB recording upload
// never queues behind or in front of the 5 s telemetry writes.
WiFiClientSecure ssl_client_tdoa;
AsyncClient aClientTdoa(ssl_client_tdoa);
RealtimeDatabase Database;

bool firebaseStarted = false;


volatile uint32_t inletPulses = 0;
volatile uint32_t outletPulses = 0;

uint32_t previousInletPulses = 0;
uint32_t previousOutletPulses = 0;

float inletFlowLpm = 0.0f;
float outletFlowLpm = 0.0f;

// Both pulse counters and the board uptime, latched together. Declared
// before the first function: Arduino inserts function prototypes there.
struct FlowSnapshot {
  uint32_t uptimeMs;
  uint32_t inletPulses;
  uint32_t outletPulses;
};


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

// Wi-Fi setup state.
WiFiManager wifiManager;
char setupApName[32] = "";
bool wifiLost = false;
uint32_t wifiLostSinceMs = 0;
bool wifiCommandInFlight = false;
uint32_t wifiCommandSentMs = 0;
uint32_t lastWiFiCommandPollMs = 0;


// -------------------- PAIRED WAVEFORM CAPTURE --------------------
// One paired raw recording per serial request or automatic capture
// (docs/waveform_capture.md).
// Samples are buffered in RAM during capture and sent afterwards as
// CRC-checked text lines, so the sampling loop does no serial output, JSON
// or network work. Normal telemetry keeps its 5 s schedule.

// Fresh samples per channel, and the target rate. The MPU6050 accelerometer
// outputs at most 1 kHz, so faster polling would only re-read old samples.
constexpr uint16_t CAPTURE_SAMPLES = 2048;
constexpr uint16_t CAPTURE_RATE_HZ = 1000;

// Capture filter (CONFIG.DLPF_CFG), the same on both sensors. 0 gives the
// widest accelerometer bandwidth (about 260 Hz); monitoring uses 3 (44 Hz)
// and is restored after each capture.
constexpr uint8_t CAPTURE_DLPF_CFG = 0;

// Signed single axis recorded on both sensors: 0 = x, 1 = y, 2 = z. Both
// sensors must be mounted in the same orientation.
constexpr uint8_t CAPTURE_AXIS = 2;

// ACCEL_CONFIG.AFS_SEL: 1 is ±4 g, 8192 counts per g (as monitoring uses).
constexpr uint8_t CAPTURE_ACCEL_FS_SEL = 1;

// Fresh samples discarded after reconfiguring, before recording starts, to
// let the new filter settle.
constexpr uint16_t CAPTURE_SETTLE_SAMPLES = 32;

// GPIOs wired to each MPU6050 INT pin, or -1 when not wired. With INT wired,
// each sample is timestamped in an interrupt and missed samples are counted
// exactly; without it, data-ready is polled over I2C (INT_STATUS).
constexpr int8_t MPU_A_INT_PIN = -1;
constexpr int8_t MPU_B_INT_PIN = -1;

// A capture starts at least this long after an upload (so its asynchronous
// Firebase work can progress) and must end this long before the next one.
constexpr uint32_t CAPTURE_AFTER_UPLOAD_MS = 1000;
constexpr uint32_t CAPTURE_GUARD_MS = 300;

// A requested capture that cannot find a window this long is abandoned.
constexpr uint32_t CAPTURE_PENDING_TIMEOUT_MS = 12000;

// Automatic captures, uploaded by the board itself to
// water_monitoring/tdoa/latest (no laptop needed). 0 disables them; the
// serial "@CAP" path for tool/rig/waveform_capture.py keeps working.
// 15000 gives one recording every third 5 s telemetry cycle. wifisetup-2
// used 4000 (every cycle); on the rig (12 Dec 2026) the board crashed inside
// the tdoa/latest upload call (FirebaseClient, aClientTdoa) about once in
// 200 uploads, so the interval was raised to make a crash during a run less
// likely. It does not remove the crash.
constexpr uint32_t AUTO_CAPTURE_INTERVAL_MS = 15000;

// Automatic captures pause while the laptop tool is talking to the board
// over serial (@CAP, @PING or @RESEND within this long), so its requests are
// never answered "busy". They resume by themselves afterwards.
constexpr uint32_t AUTO_PAUSE_AFTER_SERIAL_MS = 30000;

// Operating condition declared on automatic captures. The board cannot see
// the valve, so this is a declaration made before flashing: change it when
// the rig's condition changes, or set "" to leave it undeclared.
constexpr const char *AUTO_CAPTURE_CONDITION = "V2";

// The gyro output rate is 8 kHz with the filter off (DLPF_CFG 0 or 7) and
// 1 kHz otherwise; the sample rate is that divided by (1 + SMPLRT_DIV).
// (A constant, not a function: Arduino inserts prototypes before the first
// function, which must come after the structs below.)
constexpr uint32_t CAPTURE_GYRO_OUTPUT_HZ =
    (CAPTURE_DLPF_CFG == 0 || CAPTURE_DLPF_CFG == 7) ? 8000 : 1000;
constexpr uint8_t CAPTURE_SMPLRT_DIV =
    CAPTURE_GYRO_OUTPUT_HZ / CAPTURE_RATE_HZ - 1;
static_assert(CAPTURE_RATE_HZ <= 1000,
              "the MPU6050 accelerometer outputs at most 1 kHz");
static_assert(CAPTURE_GYRO_OUTPUT_HZ % CAPTURE_RATE_HZ == 0,
              "the capture rate must divide the gyro output rate");
static_assert(CAPTURE_DLPF_CFG <= 6, "DLPF_CFG 7 is reserved");
static_assert(CAPTURE_AXIS <= 2, "axis must be 0 (x), 1 (y) or 2 (z)");

constexpr uint32_t CAPTURE_DURATION_MS =
    (static_cast<uint32_t>(CAPTURE_SAMPLES + CAPTURE_SETTLE_SAMPLES) * 1000) /
        CAPTURE_RATE_HZ +
    50;
static_assert(CAPTURE_AFTER_UPLOAD_MS + CAPTURE_DURATION_MS +
                      CAPTURE_GUARD_MS <
                  UPLOAD_INTERVAL_MS,
              "a capture must fit between two telemetry uploads");

// MPU6050 registers used directly by the capture.
constexpr uint8_t MPU_ADDRESS = 0x68;
constexpr uint8_t REG_SMPLRT_DIV = 0x19;
constexpr uint8_t REG_CONFIG = 0x1A;
constexpr uint8_t REG_ACCEL_CONFIG = 0x1C;
constexpr uint8_t REG_INT_PIN_CFG = 0x37;
constexpr uint8_t REG_INT_ENABLE = 0x38;
constexpr uint8_t REG_INT_STATUS = 0x3A;  // followed by ACCEL_XOUT_H..ZOUT_L

// Samples per serial data line: 75 × 2 bytes = 200 base64 characters.
constexpr uint16_t CAPTURE_CHUNK = 75;
constexpr uint16_t CAPTURE_CHUNKS =
    (CAPTURE_SAMPLES + CAPTURE_CHUNK - 1) / CAPTURE_CHUNK;

// One firmware channel's capture. Offsets are esp_timer microseconds from
// capture start at which each fresh sample was detected (or, with INT
// wired, signalled), not when it was read or sent.
struct CaptureChannel {
  int16_t samples[CAPTURE_SAMPLES];
  uint32_t detectedUs[CAPTURE_SAMPLES];
  uint16_t count;
  uint16_t settleLeft;
  int64_t lastPollUs;
  uint32_t maxDetectWindowUs;
  uint32_t missedEdges;
  uint32_t lastEdgeCount;
  uint32_t deltaOverflows;
  uint32_t i2cErrors;
};

// The monitoring configuration saved before a capture and restored after.
struct MpuRegisters {
  uint8_t smplrtDiv, config, accelConfig, intPinCfg, intEnable;
};

// A least-squares line through one channel's detection times (offsets from
// capture start), with sample indices that account for missed samples.
struct ChannelFit {
  double firstUs;
  double periodUs;
  uint32_t missed;
  uint32_t duplicated;
  double maxResidualUs;
};

enum CaptureState : uint8_t { CAPTURE_IDLE, CAPTURE_PENDING, CAPTURE_SENDING };

CaptureChannel captureA;
CaptureChannel captureB;
CaptureState captureState = CAPTURE_IDLE;
char captureCondition[17] = "";
uint32_t captureSeq = 0;
uint32_t captureRequestedMs = 0;
int64_t captureStartUs = 0;
int64_t captureEndUs = 0;
int64_t captureWallMs = -1;
FlowSnapshot captureFlowStart;
FlowSnapshot captureFlowEnd;
uint16_t captureLine = 0;
char serialCommand[64];
uint8_t serialCommandLength = 0;
char deviceId[32] = "";
bool ntpStarted = false;

// Automatic capture state and the buffers its upload is built in.
bool captureAuto = false;
uint32_t lastAutoCaptureMs = 0;
uint32_t lastSerialCommandMs = 0;
uint32_t fitIndex[CAPTURE_SAMPLES];
uint8_t sampleBytes[2 * CAPTURE_SAMPLES];
char recordingJson[14000];
size_t recordingLength = 0;
char flagList[900];
size_t flagLength = 0;

// INT-pin timestamps, written by interrupt handlers.
volatile int64_t edgeUsA = 0;
volatile int64_t edgeUsB = 0;
volatile uint32_t edgeCountA = 0;
volatile uint32_t edgeCountB = 0;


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


// -------------------- WI-FI AND SETUP HOTSPOT --------------------

// A network saved by the setup page, or the optional one in this sketch.
bool hasSavedWiFi() {
  return wifiManager.getWiFiIsSaved() || strlen(WIFI_SSID) > 0;
}

void beginSavedWiFi() {
  Serial.println("Starting Wi-Fi connection...");
  WiFi.mode(WIFI_STA);
  if (wifiManager.getWiFiIsSaved()) {
    WiFi.begin();  // the network saved by the setup page
  } else if (strlen(WIFI_SSID) > 0) {
    WiFi.begin(WIFI_SSID, WIFI_PASSWORD);
  }
}

void configureWiFiSetup() {
  // TuBerya-Setup-XXXX, XXXX being the end of device_id, which the app also
  // shows.
  const size_t idLength = strlen(deviceId);
  const char *suffix = idLength >= 4 ? deviceId + idLength - 4 : deviceId;
  snprintf(setupApName, sizeof setupApName, "%s%s", SETUP_AP_PREFIX, suffix);
  for (char *c = setupApName + strlen(SETUP_AP_PREFIX); *c != '\0'; ++c) {
    *c = static_cast<char>(toupper(static_cast<unsigned char>(*c)));
  }

  // Its log lines would mix with the capture lines on the serial port.
  wifiManager.setDebugOutput(false);
  // Sensors and capture keep running while the hotspot is open.
  wifiManager.setConfigPortalBlocking(false);
  wifiManager.setConfigPortalTimeout(SETUP_PORTAL_TIMEOUT_S);
  // Keep the hotspot open while a phone is connected to it.
  wifiManager.setAPClientCheck(true);
  wifiManager.setConnectTimeout(SETUP_CONNECT_TIMEOUT_S);
  wifiManager.setTitle("TuBerya device Wi-Fi");
  std::vector<const char *> menu = {"wifi", "exit"};
  wifiManager.setMenu(menu);

  if (WIFI_RESET_BUTTON_PIN >= 0) {
    pinMode(WIFI_RESET_BUTTON_PIN, INPUT_PULLUP);
  }
}

void startWiFiSetup(const char *reason) {
  if (wifiManager.getConfigPortalActive()) {
    return;
  }
  Serial.printf("Wi-Fi setup: hotspot %s open (%s)\n", setupApName, reason);
  // Non-blocking: returns at once and serviceWiFi() runs the page.
  wifiManager.startConfigPortal(setupApName, SETUP_AP_PASSWORD);
}

// Called every loop in place of the old fixed-network reconnect.
void serviceWiFi() {
  const uint32_t now = millis();

  if (wifiManager.getConfigPortalActive()) {
    if (wifiManager.process()) {
      Serial.printf("Wi-Fi setup: saved and joined %s\n", WiFi.SSID().c_str());
    }
    if (!wifiManager.getConfigPortalActive()) {
      // Closed after a save, a timeout or Exit.
      Serial.println("Wi-Fi setup: hotspot closed");
      WiFi.mode(WIFI_STA);
      wifiLost = false;
      lastWiFiAttemptMs = now - WIFI_RETRY_MS;  // retry the saved network now
    }
    return;
  }

  if (WiFi.status() == WL_CONNECTED) {
    wifiLost = false;
    return;
  }

  if (!wifiLost) {
    wifiLost = true;
    wifiLostSinceMs = now;
  }

  if (!hasSavedWiFi()) {
    startWiFiSetup("no saved network");
    return;
  }

  if (now - wifiLostSinceMs >= WIFI_SETUP_AFTER_MS) {
    startWiFiSetup("saved network unreachable");
    return;
  }

  if (now - lastWiFiAttemptMs >= WIFI_RETRY_MS) {
    lastWiFiAttemptMs = now;
    beginSavedWiFi();
  }
}

// Backup for an open enclosure: hold BOOT to forget the saved network.
void checkWiFiResetButton() {
  if (WIFI_RESET_BUTTON_PIN < 0) {
    return;
  }
  static bool pressed = false;
  static bool handled = false;
  static uint32_t pressedSinceMs = 0;

  if (digitalRead(WIFI_RESET_BUTTON_PIN) != LOW) {
    pressed = false;
    handled = false;
    return;
  }
  if (!pressed) {
    pressed = true;
    pressedSinceMs = millis();
    return;
  }
  if (!handled && millis() - pressedSinceMs >= WIFI_RESET_HOLD_MS) {
    handled = true;
    Serial.println("Wi-Fi setup: BOOT held; forgetting the saved network");
    if (wifiManager.getConfigPortalActive()) {
      wifiManager.stopConfigPortal();
    }
    wifiManager.resetSettings();
    startWiFiSetup("BOOT button");
  }
}

// Reads requested_at from {"requested_at":1733700000000}; -1 when absent.
int64_t parseRequestedAt(const char *payload) {
  if (payload == nullptr) {
    return -1;
  }
  const char *key = strstr(payload, "\"requested_at\"");
  if (key == nullptr) {
    return -1;
  }
  const char *colon = strchr(key, ':');
  if (colon == nullptr) {
    return -1;
  }
  char *end = nullptr;
  const long long value = strtoll(colon + 1, &end, 10);
  return end == colon + 1 || value <= 0 ? -1 : static_cast<int64_t>(value);
}

// Defined further down.
int64_t wallClockMs();
bool firebaseReady();
void processFirebaseResult(AsyncResult &result);

void processWiFiCommandResult(AsyncResult &result) {
  if (!result.isResult()) {
    return;
  }
  if (result.uid() != "wifiCommandRead") {
    processFirebaseResult(result);
    return;
  }

  wifiCommandInFlight = false;
  if (result.isError()) {
    processFirebaseResult(result);
    return;
  }
  if (!result.available()) {
    return;
  }

  const int64_t requestedAt = parseRequestedAt(result.c_str());
  if (requestedAt < 0) {
    return;  // no request
  }
  const int64_t nowMs = wallClockMs();
  if (nowMs < 0) {
    return;  // no NTP time yet to judge its age; read it again next poll
  }

  // Each request is acted on once.
  Database.remove(aClient, WIFI_COMMAND_PATH, processWiFiCommandResult,
                  "wifiCommandClear");
  const int64_t age = nowMs - requestedAt;
  if (age > WIFI_COMMAND_MAX_AGE_MS || age < -WIFI_COMMAND_MAX_AGE_MS) {
    Serial.println("Wi-Fi setup: ignored an old request from the app");
    return;
  }
  // The device stays on its current network while the hotspot is open, so
  // the request is cleared and readings keep uploading until a new network
  // is saved.
  startWiFiSetup("requested from the app");
}

// Checks for an app request every WIFI_COMMAND_POLL_MS while online.
void pollWiFiCommand() {
  const uint32_t now = millis();
  if (wifiCommandInFlight) {
    if (now - wifiCommandSentMs < 15000) {
      return;
    }
    wifiCommandInFlight = false;  // no answer; try again
  }
  if (!firebaseReady() || wifiManager.getConfigPortalActive() ||
      now - lastWiFiCommandPollMs < WIFI_COMMAND_POLL_MS) {
    return;
  }
  lastWiFiCommandPollMs = now;
  wifiCommandInFlight = true;
  wifiCommandSentMs = now;
  Database.get(aClient, WIFI_COMMAND_PATH, processWiFiCommandResult, false,
               "wifiCommandRead");
}

// Escapes a string for a JSON value (Wi-Fi names may hold any character).
String jsonString(const String &value) {
  String out = "\"";
  for (size_t i = 0; i < value.length(); ++i) {
    const char c = value[i];
    if (c == '"' || c == '\\') {
      out += '\\';
      out += c;
    } else if (static_cast<unsigned char>(c) < 0x20) {
      char escaped[7];
      snprintf(escaped, sizeof escaped, "\\u%04x", c);
      out += escaped;
    } else {
      out += c;
    }
  }
  out += '"';
  return out;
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
  ssl_client_tdoa.setInsecure();
  ssl_client_tdoa.setConnectionTimeout(1000);
  ssl_client_tdoa.setHandshakeTimeout(5);

  initializeApp(aClient, app, getAuth(no_auth),
                processFirebaseResult, "noAuthTask");
  app.getApp<RealtimeDatabase>(Database);
  Database.url(DATABASE_URL);

  firebaseStarted = true;
  Serial.println("Firebase initialized");

  // Wall-clock time for waveform captures (captured_at_ms). Until it syncs,
  // captures report wall_ms as null.
  if (!ntpStarted) {
    configTime(0, 0, "pool.ntp.org", "time.google.com");
    ntpStarted = true;
  }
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

  previousInletPulses = inletNow;
  previousOutletPulses = outletNow;
  previousFlowTime = now;
}

// The app divides the change in each total by the change in uptime_ms, so
// the counts and the uptime must come from the same instant. Previously the
// totals came from the last sensor sample and uptime_ms from payload time.
FlowSnapshot takeFlowSnapshot() {
  FlowSnapshot snapshot;
  noInterrupts();
  snapshot.inletPulses = inletPulses;
  snapshot.outletPulses = outletPulses;
  snapshot.uptimeMs = millis();
  interrupts();
  return snapshot;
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

String flowJSON(float rate, uint32_t pulses, float pulsesPerLiter) {
  return String("{\"flow_rate_lpm\":") + jsonNumber(rate) +
         ",\"total_liters\":" + jsonNumber(pulses / pulsesPerLiter) +
         ",\"pulse_count\":" + String(pulses) + "}";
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

String buildPayload(float pressureKPa, const FlowSnapshot &flow) {
  String json = "{";

  // uptime_ms is the instant both pulse counts were latched.
  json += String("\"device\":{\"online\":true,\"uptime_ms\":") +
          String(flow.uptimeMs) + ",\"wifi_connected\":" +
          jsonBool(WiFi.status() == WL_CONNECTED) +
          ",\"firmware_id\":\"" + FIRMWARE_ID + "\"" +
          ",\"device_id\":" + jsonString(deviceId) +
          ",\"wifi_ssid\":" + jsonString(WiFi.SSID()) +
          ",\"wifi_rssi\":" + String(WiFi.RSSI()) + "}";

  json += ",\"flow_in\":" +
          flowJSON(inletFlowLpm, flow.inletPulses, INLET_PULSES_PER_LITER);
  json += ",\"flow_out\":" +
          flowJSON(outletFlowLpm, flow.outletPulses, OUTLET_PULSES_PER_LITER);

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

  const FlowSnapshot flow = takeFlowSnapshot();
  const String payload = buildPayload(pressureKPa, flow);

  // Asynchronous: results are printed by processFirebaseResult.
  Database.set<object_t>(aClient, "/water_monitoring/current",
                         object_t(payload), processFirebaseResult,
                         "currentUpload");
  Database.push<object_t>(aClient, "/water_monitoring/history",
                          object_t(payload), processFirebaseResult,
                          "historyUpload");

  Serial.printf(
      "t=%lu ms | Inlet: %lu pulses, %.2f L/min | "
      "Outlet: %lu pulses, %.2f L/min | Pressure: %.1f kPa\n",
      static_cast<unsigned long>(flow.uptimeMs),
      static_cast<unsigned long>(flow.inletPulses), inletFlowLpm,
      static_cast<unsigned long>(flow.outletPulses), outletFlowLpm,
      pressureKPa);

  resetVibrationWindow();
}


// ==================== PAIRED WAVEFORM CAPTURE ====================

void IRAM_ATTR mpuAEdgeISR() {
  edgeUsA = esp_timer_get_time();
  edgeCountA++;
}

void IRAM_ATTR mpuBEdgeISR() {
  edgeUsB = esp_timer_get_time();
  edgeCountB++;
}

bool mpuWrite(TwoWire &bus, uint8_t reg, uint8_t value) {
  bus.beginTransmission(MPU_ADDRESS);
  bus.write(reg);
  bus.write(value);
  return bus.endTransmission() == 0;
}

bool mpuRead(TwoWire &bus, uint8_t reg, uint8_t *out, uint8_t length) {
  bus.beginTransmission(MPU_ADDRESS);
  bus.write(reg);
  if (bus.endTransmission(false) != 0) return false;
  if (bus.requestFrom(MPU_ADDRESS, length) != length) return false;
  for (uint8_t i = 0; i < length; i++) out[i] = bus.read();
  return true;
}

bool saveRegisters(TwoWire &bus, MpuRegisters &saved) {
  return mpuRead(bus, REG_SMPLRT_DIV, &saved.smplrtDiv, 1) &&
         mpuRead(bus, REG_CONFIG, &saved.config, 1) &&
         mpuRead(bus, REG_ACCEL_CONFIG, &saved.accelConfig, 1) &&
         mpuRead(bus, REG_INT_PIN_CFG, &saved.intPinCfg, 1) &&
         mpuRead(bus, REG_INT_ENABLE, &saved.intEnable, 1);
}

void restoreRegisters(TwoWire &bus, const MpuRegisters &saved) {
  mpuWrite(bus, REG_INT_ENABLE, saved.intEnable);
  mpuWrite(bus, REG_INT_PIN_CFG, saved.intPinCfg);
  mpuWrite(bus, REG_ACCEL_CONFIG, saved.accelConfig);
  mpuWrite(bus, REG_CONFIG, saved.config);
  mpuWrite(bus, REG_SMPLRT_DIV, saved.smplrtDiv);
}

// Identical capture settings on both sensors. INT is an active-high 50 µs
// pulse per sample; reading INT_STATUS clears the data-ready flag.
bool configureForCapture(TwoWire &bus, const MpuRegisters &saved) {
  uint8_t status;
  return mpuWrite(bus, REG_INT_ENABLE, 0x00) &&
         mpuWrite(bus, REG_SMPLRT_DIV, CAPTURE_SMPLRT_DIV) &&
         mpuWrite(bus, REG_CONFIG, CAPTURE_DLPF_CFG) &&
         mpuWrite(bus, REG_ACCEL_CONFIG,
                  (saved.accelConfig & 0xE7) |
                      static_cast<uint8_t>(CAPTURE_ACCEL_FS_SEL << 3)) &&
         mpuWrite(bus, REG_INT_PIN_CFG, 0x00) &&
         mpuWrite(bus, REG_INT_ENABLE, 0x01) &&
         mpuRead(bus, REG_INT_STATUS, &status, 1);
}

void resetChannel(CaptureChannel &ch, int64_t nowUs, uint32_t edgeCount) {
  ch.count = 0;
  ch.settleLeft = CAPTURE_SETTLE_SAMPLES;
  ch.lastPollUs = nowUs;
  ch.maxDetectWindowUs = 0;
  ch.missedEdges = 0;
  ch.lastEdgeCount = edgeCount;
  ch.deltaOverflows = 0;
  ch.i2cErrors = 0;
}

// Polls one sensor once. A sample is stored only when INT_STATUS reports
// data-ready, so a register value is never counted twice.
void pollChannel(TwoWire &bus, CaptureChannel &ch, bool intWired,
                 volatile int64_t &edgeUs, volatile uint32_t &edgeCount) {
  uint8_t raw[7];
  // Taken before the read, so a sample that becomes ready during the read
  // is not paired with an edge that came after it.
  int64_t edgeAtPoll = 0;
  uint32_t edgesAtPoll = 0;
  if (intWired) {
    noInterrupts();
    edgeAtPoll = edgeUs;
    edgesAtPoll = edgeCount;
    interrupts();
  }
  const int64_t pollUs = esp_timer_get_time();
  if (!mpuRead(bus, REG_INT_STATUS, raw, sizeof raw)) {
    ch.i2cErrors++;
    return;
  }
  if ((raw[0] & 0x01) == 0) {
    ch.lastPollUs = pollUs;
    return;
  }
  int64_t sampleUs = pollUs;
  if (intWired) {
    sampleUs = edgeAtPoll;
    // More than one edge since the last stored sample: samples were missed.
    if (edgesAtPoll - ch.lastEdgeCount > 1) {
      ch.missedEdges += edgesAtPoll - ch.lastEdgeCount - 1;
    }
    ch.lastEdgeCount = edgesAtPoll;
  } else {
    // The sample became ready after the previous poll and before this one.
    const uint32_t window = static_cast<uint32_t>(pollUs - ch.lastPollUs);
    if (window > ch.maxDetectWindowUs) ch.maxDetectWindowUs = window;
  }
  ch.lastPollUs = pollUs;
  if (ch.settleLeft > 0) {
    ch.settleLeft--;
    return;
  }
  const uint8_t hi = raw[1 + 2 * CAPTURE_AXIS];
  const uint8_t lo = raw[2 + 2 * CAPTURE_AXIS];
  ch.samples[ch.count] = static_cast<int16_t>((hi << 8) | lo);
  ch.detectedUs[ch.count] = static_cast<uint32_t>(sampleUs - captureStartUs);
  ch.count++;
}

int64_t wallClockMs() {
  struct timeval now;
  gettimeofday(&now, nullptr);
  // Before NTP sync the clock counts from 1970; report it as unknown.
  if (now.tv_sec < 1700000000) return -1;
  return static_cast<int64_t>(now.tv_sec) * 1000 + now.tv_usec / 1000;
}

void sendCaptureLine(const char *body);

// Blocks for about CAPTURE_DURATION_MS. Flow pulses keep counting in their
// interrupts; the 5 s telemetry upload is not due until after it returns.
bool runCapture(char *error, size_t errorSize) {
  MpuRegisters savedA, savedB;
  if (!saveRegisters(I2CBusA, savedA) || !saveRegisters(I2CBusB, savedB)) {
    snprintf(error, errorSize, "i2c_read_config");
    return false;
  }
  const bool ok =
      configureForCapture(I2CBusA, savedA) &&
      configureForCapture(I2CBusB, savedB);
  const bool intA = MPU_A_INT_PIN >= 0;
  const bool intB = MPU_B_INT_PIN >= 0;
  bool success = false;
  if (!ok) {
    snprintf(error, errorSize, "i2c_configure");
  } else {
    captureFlowStart = takeFlowSnapshot();
    captureWallMs = wallClockMs();
    captureStartUs = esp_timer_get_time();
    resetChannel(captureA, captureStartUs, edgeCountA);
    resetChannel(captureB, captureStartUs, edgeCountB);
    const int64_t deadline =
        captureStartUs + static_cast<int64_t>(CAPTURE_DURATION_MS) * 1250;
    while (captureA.count < CAPTURE_SAMPLES || captureB.count < CAPTURE_SAMPLES) {
      if (esp_timer_get_time() > deadline) break;
      if (captureA.count < CAPTURE_SAMPLES) {
        pollChannel(I2CBusA, captureA, intA, edgeUsA, edgeCountA);
      }
      if (captureB.count < CAPTURE_SAMPLES) {
        pollChannel(I2CBusB, captureB, intB, edgeUsB, edgeCountB);
      }
    }
    captureEndUs = esp_timer_get_time();
    captureFlowEnd = takeFlowSnapshot();
    success = captureA.count == CAPTURE_SAMPLES &&
              captureB.count == CAPTURE_SAMPLES;
    if (!success) {
      snprintf(error, errorSize, "timeout_a%u_b%u", captureA.count,
               captureB.count);
    }
  }
  restoreRegisters(I2CBusA, savedA);
  restoreRegisters(I2CBusB, savedB);
  return success;
}

// ---- Serial framing: "@TW1 <body>*<crc32>" with CRC-32 (IEEE) of the text
// before '*'. Lines are written whole, so telemetry lines never split one.

uint32_t crc32Update(uint32_t crc, const uint8_t *data, size_t length) {
  crc = ~crc;
  for (size_t i = 0; i < length; i++) {
    crc ^= data[i];
    for (int bit = 0; bit < 8; bit++) {
      crc = (crc >> 1) ^ (0xEDB88320u & (0u - (crc & 1u)));
    }
  }
  return ~crc;
}

size_t base64Encode(const uint8_t *data, size_t length, char *out) {
  static const char table[] =
      "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";
  size_t o = 0;
  for (size_t i = 0; i < length; i += 3) {
    const uint32_t a = data[i];
    const uint32_t b = i + 1 < length ? data[i + 1] : 0;
    const uint32_t c = i + 2 < length ? data[i + 2] : 0;
    const uint32_t triple = (a << 16) | (b << 8) | c;
    out[o++] = table[(triple >> 18) & 63];
    out[o++] = table[(triple >> 12) & 63];
    out[o++] = i + 1 < length ? table[(triple >> 6) & 63] : '=';
    out[o++] = i + 2 < length ? table[triple & 63] : '=';
  }
  out[o] = '\0';
  return o;
}

char captureLineBuffer[1400];

// Frames [body] into captureLineBuffer; returns the line length.
size_t frameCaptureLine(const char *body) {
  const int n = snprintf(captureLineBuffer, sizeof captureLineBuffer - 12,
                         "@TW1 %s", body);
  const uint32_t crc = crc32Update(
      0, reinterpret_cast<const uint8_t *>(captureLineBuffer), n);
  return n + snprintf(captureLineBuffer + n, 12, "*%08lx\n",
                      static_cast<unsigned long>(crc));
}

void sendCaptureLine(const char *body) {
  const size_t length = frameCaptureLine(body);
  Serial.write(reinterpret_cast<const uint8_t *>(captureLineBuffer), length);
}

void sendCaptureError(uint32_t seq, const char *code) {
  char body[96];
  snprintf(body, sizeof body, "ERR seq=%lu code=%s",
           static_cast<unsigned long>(seq), code);
  sendCaptureLine(body);
}

const char *dlpfName(uint8_t dlpf) {
  static const char *const names[] = {
      "mpu6050_dlpf0_260hz", "mpu6050_dlpf1_184hz", "mpu6050_dlpf2_94hz",
      "mpu6050_dlpf3_44hz",  "mpu6050_dlpf4_21hz",  "mpu6050_dlpf5_10hz",
      "mpu6050_dlpf6_5hz"};
  return names[dlpf];
}

void channelJson(char *out, size_t size, const char *sensorId,
                 const char *bus, const CaptureChannel &ch, bool intWired) {
  snprintf(out, size,
           "{\"sensor_id\":\"%s\",\"bus\":\"%s\",\"count\":%u,"
           "\"data_ready\":\"%s\",\"max_detect_window_us\":%lu,"
           "\"missed_edges\":%lu,\"i2c_errors\":%lu,\"delta_overflows\":%lu}",
           sensorId, bus, ch.count, intWired ? "int_pin" : "status_poll",
           static_cast<unsigned long>(ch.maxDetectWindowUs),
           static_cast<unsigned long>(ch.missedEdges),
           static_cast<unsigned long>(ch.i2cErrors),
           static_cast<unsigned long>(ch.deltaOverflows));
}

// Line 0 is the header, then 4 × CAPTURE_CHUNKS data lines (samples of
// firmware channels A and B, then their detection-time deltas), then END.
uint16_t captureLineCount() { return 4 * CAPTURE_CHUNKS + 2; }

void buildCaptureLine(uint16_t line, char *body, size_t size) {
  if (line == 0) {
    char a[220], b[220];
    channelJson(a, sizeof a, "mpu6050_fwA", "i2c0_sda21_scl22", captureA,
                MPU_A_INT_PIN >= 0);
    channelJson(b, sizeof b, "mpu6050_fwB", "i2c1_sda18_scl19", captureB,
                MPU_B_INT_PIN >= 0);
    char wall[24];
    if (captureWallMs < 0) {
      snprintf(wall, sizeof wall, "null");
    } else {
      snprintf(wall, sizeof wall, "%lld", static_cast<long long>(captureWallMs));
    }
    snprintf(
        body, size,
        "HDR {\"proto\":1,\"seq\":%lu,\"firmware_id\":\"%s\","
        "\"device_id\":\"%s\",\"operating_condition\":\"%s\","
        "\"clock\":\"esp_timer_us\",\"capture_start_us\":%lld,"
        "\"capture_end_us\":%lld,\"header_us\":%lld,\"wall_ms\":%s,"
        "\"nominal_rate_hz\":%u,\"sample_count\":%u,\"settle_samples\":%u,"
        "\"axis\":\"%c\",\"accel_fs_sel\":%u,\"scale_m_s2_per_lsb\":%.9g,"
        "\"dlpf_cfg\":%u,\"smplrt_div\":%u,\"accel_filter\":\"%s\","
        "\"chunk\":%u,\"flow_start\":[%lu,%lu,%lu],\"flow_end\":[%lu,%lu,%lu],"
        "\"channels\":{\"fa\":%s,\"fb\":%s}}",
        static_cast<unsigned long>(captureSeq), FIRMWARE_ID, deviceId,
        captureCondition, static_cast<long long>(captureStartUs),
        static_cast<long long>(captureEndUs),
        static_cast<long long>(esp_timer_get_time()), wall, CAPTURE_RATE_HZ,
        CAPTURE_SAMPLES, CAPTURE_SETTLE_SAMPLES, "xyz"[CAPTURE_AXIS],
        CAPTURE_ACCEL_FS_SEL,
        9.80665 / (16384.0 / (1 << CAPTURE_ACCEL_FS_SEL)), CAPTURE_DLPF_CFG,
        CAPTURE_SMPLRT_DIV, dlpfName(CAPTURE_DLPF_CFG), CAPTURE_CHUNK,
        static_cast<unsigned long>(captureFlowStart.uptimeMs),
        static_cast<unsigned long>(captureFlowStart.inletPulses),
        static_cast<unsigned long>(captureFlowStart.outletPulses),
        static_cast<unsigned long>(captureFlowEnd.uptimeMs),
        static_cast<unsigned long>(captureFlowEnd.inletPulses),
        static_cast<unsigned long>(captureFlowEnd.outletPulses), a, b);
    return;
  }
  if (line == captureLineCount() - 1) {
    snprintf(body, size, "END seq=%lu lines=%u",
             static_cast<unsigned long>(captureSeq), captureLineCount());
    return;
  }
  const uint16_t index = line - 1;
  const uint8_t stream = index / CAPTURE_CHUNKS;  // 0 sa, 1 sb, 2 da, 3 db
  const uint16_t start = (index % CAPTURE_CHUNKS) * CAPTURE_CHUNK;
  const uint16_t remaining = CAPTURE_SAMPLES - start;
  const uint16_t count = remaining < CAPTURE_CHUNK ? remaining : CAPTURE_CHUNK;
  const CaptureChannel &ch = (stream % 2 == 0) ? captureA : captureB;
  uint8_t bytes[2 * CAPTURE_CHUNK];
  for (uint16_t i = 0; i < count; i++) {
    uint16_t value;
    if (stream < 2) {
      value = static_cast<uint16_t>(ch.samples[start + i]);
    } else {
      // Detection-time deltas in µs; the first is the offset from capture
      // start. A gap too long for 16 bits is saturated and reported.
      const uint16_t k = start + i;
      const uint32_t delta =
          k == 0 ? ch.detectedUs[0] : ch.detectedUs[k] - ch.detectedUs[k - 1];
      value = delta > 0xFFFF ? 0xFFFF : static_cast<uint16_t>(delta);
    }
    bytes[2 * i] = value & 0xFF;  // little-endian
    bytes[2 * i + 1] = value >> 8;
  }
  static const char *const names[] = {"sa", "sb", "da", "db"};
  const int n = snprintf(body, size, "DAT seq=%lu s=%s i=%u n=%u ",
                         static_cast<unsigned long>(captureSeq),
                         names[stream], start, count);
  base64Encode(bytes, 2 * count, body + n);
}

// Sends at most one whole line per loop, only when the TX buffer can take
// it, so transmission never blocks the loop.
void continueCaptureTransmission() {
  if (captureState != CAPTURE_SENDING) return;
  char body[1300];
  buildCaptureLine(captureLine, body, sizeof body);
  const size_t length = frameCaptureLine(body);
  if (static_cast<size_t>(Serial.availableForWrite()) < length) return;
  Serial.write(reinterpret_cast<const uint8_t *>(captureLineBuffer), length);
  captureLine++;
  if (captureLine >= captureLineCount()) captureState = CAPTURE_IDLE;
}

void countDeltaOverflows(CaptureChannel &ch) {
  ch.deltaOverflows = 0;
  for (uint16_t k = 1; k < ch.count; k++) {
    if (ch.detectedUs[k] - ch.detectedUs[k - 1] > 0xFFFF) ch.deltaOverflows++;
  }
}

// ---- Automatic capture: checks and direct upload ----------------------
// The same checks as tool/rig/waveform_capture.py analyze(). A recording
// that fails any of them is still uploaded, with the failures listed in
// capture_flags; the app then never computes a location from it.

ChannelFit fitChannel(const CaptureChannel &ch) {
  ChannelFit fit{};
  const uint16_t n = ch.count;
  double period =
      static_cast<double>(ch.detectedUs[n - 1] - ch.detectedUs[0]) / (n - 1);
  for (int pass = 0; pass < 2; pass++) {
    // Whole sample periods per interval: 1 normal, 2+ missed, 0 doubled.
    fit.missed = 0;
    fit.duplicated = 0;
    fitIndex[0] = 0;
    for (uint16_t i = 1; i < n; i++) {
      const double interval =
          static_cast<double>(ch.detectedUs[i] - ch.detectedUs[i - 1]);
      long steps = lround(interval / period);
      if (steps < 0) steps = 0;
      if (steps > 1) fit.missed += steps - 1;
      if (steps == 0) fit.duplicated++;
      fitIndex[i] = fitIndex[i - 1] + steps;
    }
    double mx = 0, my = 0;
    for (uint16_t i = 0; i < n; i++) {
      mx += fitIndex[i];
      my += ch.detectedUs[i];
    }
    mx /= n;
    my /= n;
    double sxx = 0, sxy = 0;
    for (uint16_t i = 0; i < n; i++) {
      const double dx = fitIndex[i] - mx;
      sxx += dx * dx;
      sxy += dx * (ch.detectedUs[i] - my);
    }
    period = sxy / sxx;
    fit.firstUs = my - period * mx;
  }
  fit.periodUs = period;
  fit.maxResidualUs = 0;
  for (uint16_t i = 0; i < n; i++) {
    const double r =
        fabs(ch.detectedUs[i] - (fit.firstUs + period * fitIndex[i]));
    if (r > fit.maxResidualUs) fit.maxResidualUs = r;
  }
  return fit;
}

void addFlag(const char *format, ...) {
  char text[200];
  va_list args;
  va_start(args, format);
  vsnprintf(text, sizeof text, format, args);
  va_end(args);
  const int n = snprintf(flagList + flagLength, sizeof flagList - flagLength,
                         "%s\"%s\"", flagLength == 0 ? "" : ",", text);
  if (n > 0 && flagLength + n < sizeof flagList) flagLength += n;
}

void checkChannel(const char *name, const CaptureChannel &ch,
                  const ChannelFit &fit, bool intWired) {
  const double period = 1e6 / CAPTURE_RATE_HZ;
  if (fit.missed) addFlag("%s: about %lu sample(s) missed", name, fit.missed);
  if (ch.missedEdges) {
    addFlag("%s: %lu data-ready edge(s) missed", name, ch.missedEdges);
  }
  if (fit.duplicated) {
    addFlag("%s: %lu sample(s) detected twice", name, fit.duplicated);
  }
  if (ch.deltaOverflows) {
    addFlag("%s: %lu gap(s) over 65 ms", name, ch.deltaOverflows);
  }
  if (ch.i2cErrors) addFlag("%s: %lu I2C read error(s)", name, ch.i2cErrors);
  if (!intWired && ch.maxDetectWindowUs >= 0.5 * period) {
    addFlag("%s: detection window %lu us is not under half a period, so "
            "missed samples cannot be ruled out",
            name, ch.maxDetectWindowUs);
  }
  if (fit.maxResidualUs > 0.5 * period) {
    addFlag("%s: detection times stray %.0f us from uniform sampling", name,
            fit.maxResidualUs);
  }
  const double rate = 1e6 / fit.periodUs;
  if (fabs(rate - CAPTURE_RATE_HZ) > 0.05 * CAPTURE_RATE_HZ) {
    addFlag("%s: rate %.1f Hz is far from %u Hz", name, rate, CAPTURE_RATE_HZ);
  }
}

bool jsonAppend(const char *format, ...) {
  va_list args;
  va_start(args, format);
  const int n = vsnprintf(recordingJson + recordingLength,
                          sizeof recordingJson - recordingLength, format, args);
  va_end(args);
  if (n < 0 || recordingLength + n >= sizeof recordingJson) return false;
  recordingLength += n;
  return true;
}

// Contract channel a is position 0 = firmware channel A (the default in
// tool/rig/sensor_positions.json: no swap).
bool appendChannel(const char *sensorId, const CaptureChannel &ch,
                   const ChannelFit &fit) {
  for (uint16_t i = 0; i < CAPTURE_SAMPLES; i++) {
    const uint16_t v = static_cast<uint16_t>(ch.samples[i]);
    sampleBytes[2 * i] = v & 0xFF;  // little-endian
    sampleBytes[2 * i + 1] = v >> 8;
  }
  if (!jsonAppend("{\"sensor_id\":\"%s\",\"available\":true,\"axis\":\"%c\","
                  "\"units\":\"m/s^2\",\"first_sample_us\":%lld,"
                  "\"encoding\":\"int16_base64\",\"sample_count\":%u,"
                  "\"scale_m_s2_per_lsb\":%.9g,\"samples\":\"",
                  sensorId, "xyz"[CAPTURE_AXIS],
                  static_cast<long long>(captureStartUs + llround(fit.firstUs)),
                  CAPTURE_SAMPLES,
                  9.80665 / (16384.0 / (1 << CAPTURE_ACCEL_FS_SEL)))) {
    return false;
  }
  const size_t encoded = 4 * ((2 * CAPTURE_SAMPLES + 2) / 3);
  if (recordingLength + encoded + 4 >= sizeof recordingJson) return false;
  recordingLength +=
      base64Encode(sampleBytes, 2 * CAPTURE_SAMPLES,
                   recordingJson + recordingLength);
  return jsonAppend("\"}");
}

// Builds the schema-1 recording and sends it with one set() to
// water_monitoring/tdoa/latest. Needs NTP time for captured_at_ms.
void uploadAutoRecording() {
  if (captureWallMs < 0) {
    Serial.println("Waveform capture: no NTP time yet; recording not uploaded");
    return;
  }
  const ChannelFit fa = fitChannel(captureA);
  const ChannelFit fb = fitChannel(captureB);
  flagLength = 0;
  flagList[0] = '\0';
  checkChannel("fa", captureA, fa, MPU_A_INT_PIN >= 0);
  checkChannel("fb", captureB, fb, MPU_B_INT_PIN >= 0);
  const double period = 1e6 / CAPTURE_RATE_HZ;
  const double offset = fb.firstUs - fa.firstUs;
  const double drift = (fb.periodUs - fa.periodUs) * (CAPTURE_SAMPLES - 1);
  if (fabs(offset) > 5000) {
    addFlag("channel start offset %.0f us exceeds +-5000 us", offset);
  }
  if (fabs(drift) > 0.25 * period) {
    addFlag("the two sensors' clocks drifted %.0f us apart over the window "
            "(limit %.0f us); one shared sample rate cannot describe both",
            drift, 0.25 * period);
  }
  const double rate = (1e6 / fa.periodUs + 1e6 / fb.periodUs) / 2;
  const uint32_t dropped =
      fa.missed + fb.missed + captureA.missedEdges + captureB.missedEdges;
  const int64_t capturedAtMs =
      captureWallMs + llround((fa.firstUs < fb.firstUs ? fa.firstUs
                                                       : fb.firstUs) /
                              1000.0);

  recordingLength = 0;
  bool ok = jsonAppend(
      "{\"schema_version\":1,\"recording_id\":\"%s-%lld-%05lu\","
      "\"device_id\":\"%s\",",
      deviceId, static_cast<long long>(capturedAtMs),
      static_cast<unsigned long>(captureSeq), deviceId);
  if (ok && captureCondition[0] != '\0') {
    ok = jsonAppend("\"operating_condition\":\"%s\",", captureCondition);
  }
  ok = ok &&
       jsonAppend("\"accel_filter\":\"%s\",\"captured_at_ms\":%lld,"
                  "\"timing\":{\"clock\":\"esp_timer_us\","
                  "\"sample_rate_hz\":%.3f,\"dropped_samples\":%lu},"
                  "\"channels\":{\"a\":",
                  dlpfName(CAPTURE_DLPF_CFG),
                  static_cast<long long>(capturedAtMs), rate,
                  static_cast<unsigned long>(dropped)) &&
       appendChannel("mpu6050_fwA", captureA, fa) && jsonAppend(",\"b\":") &&
       appendChannel("mpu6050_fwB", captureB, fb) && jsonAppend("}");
  if (ok && flagLength > 0) ok = jsonAppend(",\"capture_flags\":[%s]", flagList);
  ok = ok && jsonAppend(",\"uploaded_at\":{\".sv\":\"timestamp\"}}");
  if (!ok) {
    Serial.println("Waveform capture: recording too large; not uploaded");
    return;
  }
  Database.set<object_t>(aClientTdoa, "/water_monitoring/tdoa/latest",
                         object_t(String(recordingJson)),
                         processFirebaseResult, "tdoaUpload");
  Serial.printf("Waveform capture %lu uploading (%u bytes, %s)\n",
                static_cast<unsigned long>(captureSeq),
                static_cast<unsigned>(recordingLength),
                flagLength > 0 ? "flagged" : "no flags");
}

// Queues an automatic capture every AUTO_CAPTURE_INTERVAL_MS once Firebase
// and NTP time are available. serviceCapture() runs it between uploads.
void scheduleAutoCapture() {
  if (AUTO_CAPTURE_INTERVAL_MS == 0 || captureState != CAPTURE_IDLE) return;
  if (lastSerialCommandMs != 0 &&
      millis() - lastSerialCommandMs < AUTO_PAUSE_AFTER_SERIAL_MS) {
    return;  // the laptop tool is capturing
  }
  if (!mpuAAvailable || !mpuBAvailable || !firebaseReady()) return;
  if (wallClockMs() < 0) return;
  const uint32_t now = millis();
  if (lastAutoCaptureMs != 0 && now - lastAutoCaptureMs < AUTO_CAPTURE_INTERVAL_MS) {
    return;
  }
  lastAutoCaptureMs = now;
  captureAuto = true;
  captureSeq++;
  strncpy(captureCondition, AUTO_CAPTURE_CONDITION, sizeof captureCondition - 1);
  captureCondition[sizeof captureCondition - 1] = '\0';
  captureRequestedMs = now;
  captureState = CAPTURE_PENDING;
}

// Starts a pending capture only inside the window between uploads.
void serviceCapture() {
  if (captureState != CAPTURE_PENDING) return;
  const uint32_t now = millis();
  if (now - captureRequestedMs > CAPTURE_PENDING_TIMEOUT_MS) {
    captureState = CAPTURE_IDLE;
    sendCaptureError(captureSeq, "no_window");
    return;
  }
  const uint32_t sinceUpload = now - lastUploadMs;
  if (sinceUpload < CAPTURE_AFTER_UPLOAD_MS ||
      sinceUpload + CAPTURE_DURATION_MS + CAPTURE_GUARD_MS > UPLOAD_INTERVAL_MS) {
    return;
  }
  char error[32];
  if (!runCapture(error, sizeof error)) {
    captureState = CAPTURE_IDLE;
    if (captureAuto) {
      Serial.printf("Waveform capture %lu failed: %s\n",
                    static_cast<unsigned long>(captureSeq), error);
    } else {
      sendCaptureError(captureSeq, error);
    }
    return;
  }
  countDeltaOverflows(captureA);
  countDeltaOverflows(captureB);
  if (captureAuto) {
    uploadAutoRecording();
    captureState = CAPTURE_IDLE;
    return;
  }
  captureLine = 0;
  captureState = CAPTURE_SENDING;
}

bool validCondition(const char *text) {
  const size_t n = strlen(text);
  if (n == 0 || n > 16) return false;
  for (size_t i = 0; i < n; i++) {
    const char c = text[i];
    if (!(isalnum(static_cast<unsigned char>(c)) || c == '_' || c == '-')) {
      return false;
    }
  }
  return true;
}

// Commands (one per line): "@CAP <condition>" requests a capture,
// "@RESEND <seq>" resends the last one, "@PING" reports status.
void handleSerialCommand(char *command) {
  lastSerialCommandMs = millis();
  // An automatic capture that is only waiting for its window gives way to
  // the laptop's request; one that is running cannot be interrupted.
  if (captureState == CAPTURE_PENDING && captureAuto) {
    captureState = CAPTURE_IDLE;
  }
  if (strncmp(command, "@CAP ", 5) == 0) {
    const char *condition = command + 5;
    if (captureState != CAPTURE_IDLE) {
      sendCaptureError(captureSeq, "busy");
    } else if (!validCondition(condition)) {
      sendCaptureError(captureSeq + 1, "bad_condition");
    } else if (!mpuAAvailable || !mpuBAvailable) {
      sendCaptureError(captureSeq + 1,
                       mpuAAvailable ? "mpu_b_unavailable" : "mpu_a_unavailable");
    } else {
      captureSeq++;
      captureAuto = false;
      strncpy(captureCondition, condition, sizeof captureCondition - 1);
      captureCondition[sizeof captureCondition - 1] = '\0';
      captureRequestedMs = millis();
      captureState = CAPTURE_PENDING;
      char body[64];
      snprintf(body, sizeof body, "ACK seq=%lu cond=%s",
               static_cast<unsigned long>(captureSeq), captureCondition);
      sendCaptureLine(body);
    }
  } else if (strncmp(command, "@RESEND ", 8) == 0) {
    const unsigned long seq = strtoul(command + 8, nullptr, 10);
    if (captureState != CAPTURE_IDLE) {
      sendCaptureError(seq, "busy");
    } else if (seq != captureSeq || captureA.count != CAPTURE_SAMPLES ||
               captureB.count != CAPTURE_SAMPLES) {
      sendCaptureError(seq, "not_buffered");
    } else {
      captureLine = 0;
      captureState = CAPTURE_SENDING;
    }
  } else if (strcmp(command, "@PING") == 0) {
    char body[200];
    snprintf(body, sizeof body,
             "PONG {\"firmware_id\":\"%s\",\"device_id\":\"%s\",\"state\":%u,"
             "\"seq\":%lu,\"mpu_a\":%s,\"mpu_b\":%s,\"wall_ms\":%lld}",
             FIRMWARE_ID, deviceId, captureState,
             static_cast<unsigned long>(captureSeq), jsonBool(mpuAAvailable),
             jsonBool(mpuBAvailable), static_cast<long long>(wallClockMs()));
    sendCaptureLine(body);
  }
}

void readSerialCommands() {
  while (Serial.available() > 0) {
    const char c = static_cast<char>(Serial.read());
    if (c == '\r') continue;
    if (c == '\n') {
      serialCommand[serialCommandLength] = '\0';
      if (serialCommandLength > 0) handleSerialCommand(serialCommand);
      serialCommandLength = 0;
    } else if (serialCommandLength < sizeof serialCommand - 1) {
      serialCommand[serialCommandLength++] = c;
    } else {
      serialCommandLength = 0;  // overlong line: discard
    }
  }
}

void initializeCapture() {
  const uint64_t mac = ESP.getEfuseMac();
  snprintf(deviceId, sizeof deviceId, "tuberya-esp32-%02x%02x%02x%02x%02x%02x",
           static_cast<unsigned>(mac & 0xFF),
           static_cast<unsigned>((mac >> 8) & 0xFF),
           static_cast<unsigned>((mac >> 16) & 0xFF),
           static_cast<unsigned>((mac >> 24) & 0xFF),
           static_cast<unsigned>((mac >> 32) & 0xFF),
           static_cast<unsigned>((mac >> 40) & 0xFF));
  if (MPU_A_INT_PIN >= 0) {
    pinMode(MPU_A_INT_PIN, INPUT);
    attachInterrupt(digitalPinToInterrupt(MPU_A_INT_PIN), mpuAEdgeISR, RISING);
  }
  if (MPU_B_INT_PIN >= 0) {
    pinMode(MPU_B_INT_PIN, INPUT);
    attachInterrupt(digitalPinToInterrupt(MPU_B_INT_PIN), mpuBEdgeISR, RISING);
  }
}


void setup() {
  // A larger TX buffer lets whole capture lines be queued without blocking.
  Serial.setTxBufferSize(2048);
  Serial.begin(115200);
  delay(300);

  Serial.println();
  Serial.println("ESP32 Smart Water Monitoring System");
  Serial.printf("Firmware: %s\n", FIRMWARE_ID);
  Serial.println("Initializing sensors...");

  initializeSensors();
  initializeCapture();
  Serial.printf("Device: %s\n", deviceId);

  // Start the Wi-Fi driver first: WiFiManager reads the saved network from
  // it, and before it starts that check can report no saved network.
  WiFi.mode(WIFI_STA);
  configureWiFiSetup();
  if (hasSavedWiFi()) {
    beginSavedWiFi();
  } else {
    startWiFiSetup("no saved network");
  }
  lastWiFiAttemptMs = millis();

  lastUploadMs = millis();
  lastSensorSampleMs = millis();

  Serial.println("Initialization complete");
}

void loop() {
  // Required by FirebaseClient
  app.loop();

  sampleSensors();
  checkWiFiResetButton();
  serviceWiFi();

  if (!firebaseStarted && WiFi.status() == WL_CONNECTED) {
    initializeFirebase();
  }
  pollWiFiCommand();

  const uint32_t now = millis();

  if (now - lastUploadMs >= UPLOAD_INTERVAL_MS) {
    lastUploadMs = now;
    uploadReadings();
  }

  // Waveform capture requests arrive over USB serial; the capture itself
  // only starts between uploads, and its lines go out one per loop.
  readSerialCommands();
  scheduleAutoCapture();
  serviceCapture();
  continueCaptureTransmission();

}