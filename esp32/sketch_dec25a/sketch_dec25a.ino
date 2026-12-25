
/*
 * BBJOMS MACHINE MONITOR
 * ESP32 DevKit V1
 * Version 1.3.1
 *
 * WiFi: BBJOMS-MACHINE-01
 * Password: bbjoms123
 * Dashboard: http://192.168.4.1
 *
 * Sensor: GPIO18, active LOW
 * One pulse = one machine revolution
 */

#include <WiFi.h>
#include <WebServer.h>
#include <Preferences.h>

// ================= WIFI ACCESS POINT =================

const char* ssid = "BBJOMS-MACHINE-01";
const char* password = "bbjoms123";

WebServer server(80);
Preferences preferences;

// ================= MACHINE CONFIGURATION =================

static const char* MACHINE_ID =
  "566b25d1-ce72-4d41-b987-cc7aa0b0d78d";

static constexpr uint8_t SENSOR_PIN = 18;
static constexpr uint8_t GREEN_LED_PIN = 2;
static constexpr uint8_t RED_LED_PIN = 4;

static constexpr float PULSES_PER_REVOLUTION = 1.0f;

static constexpr float MAX_RPM = 20.0f;

static constexpr uint32_t MIN_PULSE_INTERVAL_US = 2000;

static constexpr uint32_t STARTUP_VALIDATION_MS = 15000;
static constexpr uint32_t RPM_RAMP_MS = 60000;

static constexpr uint32_t IDLE_TIMEOUT_MS = 75000;
static constexpr uint32_t STOPPED_TIMEOUT_MS = 600000;

static constexpr uint32_t COUNTER_SAVE_INTERVAL_MS = 30000;

// ================= INTERNAL STATE =================

portMUX_TYPE pulseMux = portMUX_INITIALIZER_UNLOCKED;

volatile uint32_t pulsesInWindow = 0;
volatile uint64_t totalPulses = 0;

volatile uint32_t lastPulseMicros = 0;
volatile uint32_t firstPulseMicros = 0;
volatile uint32_t lastPulseIntervalUs = 0;
volatile uint32_t lastSensorTransitionMicros = 0;
volatile bool sensorArmed = true;

float actualRpm = 0.0f;
float displayedRpm = 0.0f;

uint32_t cycleStartMs = 0;
uint32_t lastCounterSaveMs = 0;
uint32_t lastRpmSampleMs = 0;

uint32_t lastWindowPulseCount = 0;

uint64_t observedPulseCount = 0;

String machineStatus = "IDLE";

// ================= SENSOR INPUT =================

// Count ONLY the HIGH-to-LOW transition (signal drops to 0V).
// Keep the sensor disarmed while LOW; re-arm when it returns HIGH.
// This prevents repeated counts while the input stays at 0V.

void IRAM_ATTR onSensorChange() {

  const uint32_t nowUs = micros();
  const int sensorState = digitalRead(SENSOR_PIN);

  portENTER_CRITICAL_ISR(&pulseMux);

  // Ignore electrical bounce / transitions that happen too quickly.
  if ((uint32_t)(nowUs - lastSensorTransitionMicros) <
      MIN_PULSE_INTERVAL_US) {
    portEXIT_CRITICAL_ISR(&pulseMux);
    return;
  }

  lastSensorTransitionMicros = nowUs;

  if (sensorState == HIGH) {
    // Signal has returned HIGH: allow the next HIGH-to-LOW count.
    sensorArmed = true;
  } else if (sensorArmed) {
    // Signal has dropped LOW (approximately 0V): count exactly once.
    sensorArmed = false;

    if (lastPulseMicros != 0) {
      lastPulseIntervalUs = nowUs - lastPulseMicros;
    }

    if (firstPulseMicros == 0) {
      firstPulseMicros = nowUs;
    }

    pulsesInWindow++;
    totalPulses++;
    lastPulseMicros = nowUs;
  }

  portEXIT_CRITICAL_ISR(&pulseMux);
}

// ================= COUNTER STORAGE =================

void loadCounter() {

  preferences.begin("bbjoms-mm", false);

  totalPulses = preferences.getULong64("totalPulse", 0);

  lastCounterSaveMs = millis();
}

void saveCounter() {

  if (millis() - lastCounterSaveMs <
      COUNTER_SAVE_INTERVAL_MS) {
    return;
  }

  uint64_t snapshot;

  portENTER_CRITICAL(&pulseMux);
  snapshot = totalPulses;
  portEXIT_CRITICAL(&pulseMux);

  preferences.putULong64("totalPulse", snapshot);

  lastCounterSaveMs = millis();
}

// ================= RPM CALCULATION =================

void updateRPM() {

  uint32_t now = millis();
  uint32_t nowUs = micros();

  uint64_t pulseSnapshot;
  uint32_t lastPulseAtUs;
  uint32_t firstPulseAtUs;
  uint32_t intervalUs;
  uint32_t windowCount;

  portENTER_CRITICAL(&pulseMux);

  pulseSnapshot = totalPulses;
  lastPulseAtUs = lastPulseMicros;
  firstPulseAtUs = firstPulseMicros;
  intervalUs = lastPulseIntervalUs;

  windowCount = pulsesInWindow;
  pulsesInWindow = 0;

  portEXIT_CRITICAL(&pulseMux);

  lastWindowPulseCount = windowCount;

  // Detect a newly received pulse.

  if (pulseSnapshot != observedPulseCount) {

    const bool restarting =
      (observedPulseCount == 0 ||
       machineStatus == "IDLE" ||
       machineStatus == "STOPPED");

    observedPulseCount = pulseSnapshot;

    if (restarting) {

      cycleStartMs = now;

      // Do not calculate RPM using the long
      // interval from the previous stopped cycle.

      actualRpm = 0;
      displayedRpm = 0;

    } else if (intervalUs > 0 &&
               intervalUs <= IDLE_TIMEOUT_MS * 1000UL) {

      actualRpm =
        60000000.0f /
        (static_cast<float>(intervalUs) *
         PULSES_PER_REVOLUTION);

      if (actualRpm > MAX_RPM) {
        actualRpm = MAX_RPM;
      }
    }
  }

  // No sensor pulse received yet.

  if (lastPulseAtUs == 0 || firstPulseAtUs == 0) {

    machineStatus = "IDLE";
    actualRpm = 0;
    displayedRpm = 0;

    return;
  }

  const uint32_t pulseAgeMs =
    static_cast<uint32_t>(nowUs - lastPulseAtUs) / 1000UL;

  const uint32_t startupAgeMs =
    static_cast<uint32_t>(nowUs - firstPulseAtUs) / 1000UL;

  // ================= MACHINE STATUS =================

  if (pulseAgeMs >= STOPPED_TIMEOUT_MS) {

    machineStatus = "STOPPED";

  } else if (pulseAgeMs >= IDLE_TIMEOUT_MS) {

    machineStatus = "IDLE";

  } else if (intervalUs > 0 &&
             intervalUs <= IDLE_TIMEOUT_MS * 1000UL &&
             startupAgeMs >= STARTUP_VALIDATION_MS) {

    // RUNNING requires at least TWO real LOW-going edges,
    // so one false edge when an unpowered sensor is connected
    // cannot mark the machine as running.
    machineStatus = "RUNNING";

  } else {

    // A single edge is only a possible start, not proof of motion.
    machineStatus = "STARTING";
  }

  // ================= RPM DISPLAY RAMP =================

  if (machineStatus == "IDLE" ||
      machineStatus == "STOPPED") {

    displayedRpm = 0;
    actualRpm = 0;

  } else {

    float rampFactor =
      static_cast<float>(now - cycleStartMs) /
      static_cast<float>(RPM_RAMP_MS);

    if (rampFactor > 1.0f) {
      rampFactor = 1.0f;
    }

    if (rampFactor < 0.0f) {
      rampFactor = 0.0f;
    }

    displayedRpm = actualRpm * rampFactor;
  }

  // ================= SERIAL MONITOR =================

  if (now - lastRpmSampleMs >= 1000) {

    lastRpmSampleMs = now;

    Serial.printf(
      "Actual RPM: %.2f | Display RPM: %.2f | "
      "Pulses: %lu | Status: %s\n",
      actualRpm,
      displayedRpm,
      (unsigned long)windowCount,
      machineStatus.c_str()
    );
  }
}

// ================= WEB DASHBOARD =================

const char dashboardHTML[] PROGMEM = R"rawliteral(
<!DOCTYPE html>
<html>
<head>

<meta name="viewport"
content="width=device-width, initial-scale=1">

<title>BBJOMS Machine Monitor</title>

<style>

body {
  background: #101820;
  color: white;
  font-family: Arial;
  text-align: center;
  padding: 20px;
}

.card {
  background: #1c2935;
  border-radius: 15px;
  padding: 25px;
  margin: 15px auto;
  max-width: 420px;
}

.rpm {
  font-size: 65px;
  font-weight: bold;
  color: #00bfa6;
}

.status {
  font-size: 25px;
  font-weight: bold;
}

.green { color: #00d084; }
.orange { color: #ffad42; }
.red { color: #ff5252; }
.blue { color: #42a5f5; }

.small {
  color: #aab7c4;
  font-size: 13px;
}

</style>
</head>

<body>

<h2>BBJOMS MACHINE MONITOR</h2>

<div class="card">

  <div class="small">LIVE DISPLAY RPM</div>

  <div class="rpm" id="rpm">0</div>

  <div class="small">Revolutions per minute</div>

</div>

<div class="card">

  <div class="small">ACTUAL MEASURED RPM</div>

  <h2 id="actualRpm">0</h2>

</div>

<div class="card">

  <div class="small">MACHINE STATUS</div>

  <div class="status orange" id="status">
    IDLE
  </div>

</div>

<div class="card">

  <div class="small">TOTAL SENSOR PULSES</div>

  <h2 id="pulses">0</h2>

  <div class="small">TOTAL REVOLUTIONS</div>

  <h2 id="revolutions">0</h2>

</div>

<div class="card">

  <div class="small">LATEST SAMPLE PULSES</div>

  <h2 id="window">0</h2>

  <div class="small">ESP32 UPTIME</div>

  <h2 id="uptime">0 sec</h2>

</div>

<p class="small">
BBJOMS ESP32 Firmware V1.3.1
</p>

<script>

async function refreshData() {

  try {

    const response = await fetch('/data');
    const data = await response.json();

    document.getElementById('rpm').innerText =
      Number(data.rpm).toFixed(1);

    document.getElementById('actualRpm').innerText =
      Number(data.actual_rpm).toFixed(2) + ' RPM';

    const status = document.getElementById('status');

    status.innerText = data.status;

    let statusClass = 'orange';

    if (data.status === 'RUNNING') {
      statusClass = 'green';
    }

    if (data.status === 'STARTING') {
      statusClass = 'blue';
    }

    if (data.status === 'STOPPED') {
      statusClass = 'red';
    }

    status.className = 'status ' + statusClass;

    document.getElementById('pulses').innerText =
      data.total_pulses;

    document.getElementById('revolutions').innerText =
      Number(data.total_revolutions).toFixed(1);

    document.getElementById('window').innerText =
      data.window_pulses;

    document.getElementById('uptime').innerText =
      data.uptime_seconds + ' sec';

  } catch (error) {

    console.log('Dashboard connection error', error);

  }
}

setInterval(refreshData, 1000);
refreshData();

</script>

</body>
</html>
)rawliteral";

// ================= WEB SERVER ROUTES =================

void setupWebServer() {

  server.on("/", HTTP_GET, []() {

    server.send_P(
      200,
      "text/html",
      dashboardHTML
    );

  });

  server.on("/data", HTTP_GET, []() {

    uint64_t pulseSnapshot;

    uint32_t windowSnapshot;

    portENTER_CRITICAL(&pulseMux);

    pulseSnapshot = totalPulses;
    windowSnapshot = lastWindowPulseCount;

    portEXIT_CRITICAL(&pulseMux);

    double revolutions =
      static_cast<double>(pulseSnapshot) /
      PULSES_PER_REVOLUTION;

    String json = "{";

    json += "\"rpm\":" + String(displayedRpm, 2) + ",";

    json += "\"actual_rpm\":" +
            String(actualRpm, 2) + ",";

    json += "\"status\":\"" + machineStatus + "\",";

    json += "\"total_pulses\":\"" +
            String((unsigned long long)pulseSnapshot) + "\",";

    json += "\"total_revolutions\":" +
            String(revolutions, 2) + ",";

    json += "\"window_pulses\":" +
            String(windowSnapshot) + ",";

    json += "\"uptime_seconds\":" +
            String(millis() / 1000UL);

    json += "}";

    server.send(
      200,
      "application/json",
      json
    );

  });

  server.begin();

  Serial.println("Web server started");
}

// ================= LED INDICATION =================

void updateLEDs() {

  digitalWrite(
    GREEN_LED_PIN,
    machineStatus == "RUNNING" ? HIGH : LOW
  );

  digitalWrite(
    RED_LED_PIN,
    (machineStatus == "IDLE" ||
     machineStatus == "STOPPED") ? HIGH : LOW
  );
}

// ================= SETUP =================

void setup() {

  Serial.begin(115200);

  delay(500);

  pinMode(SENSOR_PIN, INPUT_PULLUP);

  pinMode(GREEN_LED_PIN, OUTPUT);
  pinMode(RED_LED_PIN, OUTPUT);

  digitalWrite(GREEN_LED_PIN, LOW);
  digitalWrite(RED_LED_PIN, HIGH);

  loadCounter();

  // Persisted pulses are historical only.
  // They must not count as current machine activity.

  observedPulseCount = totalPulses;

  // Detect both transitions so LOW counts once and HIGH re-arms.
  attachInterrupt(
    digitalPinToInterrupt(SENSOR_PIN),
    onSensorChange,
    CHANGE
  );

  // CREATE ESP32 WIFI NETWORK

  WiFi.mode(WIFI_AP);

  bool apStarted = WiFi.softAP(
    ssid,
    password
  );

  if (apStarted) {

    Serial.println();
    Serial.println("==============================");

    Serial.println("BBJOMS MACHINE MONITOR V1.3.0");

    Serial.println("WiFi AP STARTED");

    Serial.print("Network: ");
    Serial.println(ssid);

    Serial.print("Dashboard IP: ");
    Serial.println(WiFi.softAPIP());

    Serial.println("==============================");

  } else {

    Serial.println("WiFi AP failed to start");

  }

  setupWebServer();

  Serial.println("Sensor ready on GPIO18 (count on HIGH-to-LOW only)");
}

// ================= MAIN LOOP =================

void loop() {

  server.handleClient();

  updateRPM();

  saveCounter();

  updateLEDs();

  delay(2);
}
