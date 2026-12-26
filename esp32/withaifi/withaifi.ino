/*
 * BBJOMS MACHINE MONITOR V2.0
 * Target: ESP32 DevKit V1
 * Based on user's working V1.3.1 sensor logic.
 *
 * SENSOR: GPIO18, INPUT_PULLUP, count one HIGH -> LOW transition.
 * LEDs: GPIO2 RUNNING, GPIO4 IDLE/STOPPED.
 * Online simulation: Wokwi ESP32 DevKit V1 + pushbutton to GPIO18/GND.
 *
 * IMPORTANT CONFIGURATION:
 * 1) Set FACTORY_WIFI_SSID / FACTORY_WIFI_PASSWORD.
 * 2) Set BBJOMS_API_URL to your backend endpoint. Leave blank for local-only.
 * 3) Set MACHINE_ID to the machine UUID used by your backend.
 * 4) Use a proper isolated NPN sensor interface on the real machine. Never
 *    connect a 12/24V sensor output directly to an ESP32 GPIO.
 */

#include <WiFi.h>
#include <WebServer.h>
#include <Preferences.h>
#include <LittleFS.h>
#include <time.h>
#include <HTTPClient.h>
#include <ArduinoJson.h>

// ---------------- USER CONFIGURATION ----------------
const char* AP_SSID = "BBJOMS-MACHINE-01";
const char* AP_PASSWORD = "bbjoms123";
const char* FACTORY_WIFI_SSID = "JioFiber 4g";
const char* FACTORY_WIFI_PASSWORD = "Sandhir@1";
const char* BBJOMS_API_URL = "http://192.168.29.6:4000";
const char* MACHINE_ID = "566b25d1-ce72-4d41-b987-cc7aa0b0d78d";
const char* FW_VERSION = "2.0.0";

// India timezone: UTC+05:30. NTP is used when factory Wi-Fi is available.
const char* TZ_INFO = "IST-5:30";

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
static constexpr uint32_t SNAPSHOT_INTERVAL_MS = 60000;
static constexpr uint32_t COUNTER_SAVE_INTERVAL_MS = 30000;
static constexpr uint32_t SYNC_INTERVAL_MS = 15000;
static constexpr uint32_t WIFI_RETRY_INTERVAL_MS = 15000;
static constexpr uint32_t OVERSPEED_CONFIRM_MS = 3000;
static constexpr uint32_t LOG_RETENTION_SECONDS = 48UL * 60UL * 60UL;

WebServer server(80);
Preferences preferences;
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
String machineStatus = "IDLE";
String previousStatus = "";
String currentShift = "SHIFT_1";
uint64_t observedPulseCount = 0;
uint64_t shiftPulses = 0;
uint64_t shiftStartTotal = 0;
uint32_t lastWindowPulseCount = 0;
uint32_t cycleStartMs = 0;
uint32_t lastCounterSaveMs = 0;
uint32_t lastSnapshotMs = 0;
uint32_t lastSyncMs = 0;
uint32_t lastWiFiRetryMs = 0;
uint32_t overspeedSinceMs = 0;
uint32_t lastRpmSampleMs = 0;
uint32_t lastKnownPulseAgeMs = 0;
uint64_t lastShiftKey = 0;
bool overspeedActive = false;
bool clockValid = false;
bool fsReady = false;
String lastAlert = "";

const char* EVENT_FILE = "/events.jsonl";
const char* PENDING_FILE = "/pending.jsonl";

// ---------------- SENSOR ISR: V1.3.1 LOGIC PRESERVED ----------------
// Count only HIGH-to-LOW once, and re-arm only after returning HIGH.
void IRAM_ATTR onSensorChange() {
  const uint32_t nowUs = micros();
  const int sensorState = digitalRead(SENSOR_PIN);
  portENTER_CRITICAL_ISR(&pulseMux);
  if ((uint32_t)(nowUs - lastSensorTransitionMicros) < MIN_PULSE_INTERVAL_US) {
    portEXIT_CRITICAL_ISR(&pulseMux);
    return;
  }
  lastSensorTransitionMicros = nowUs;
  if (sensorState == HIGH) {
    sensorArmed = true;
  } else if (sensorArmed) {
    sensorArmed = false;
    if (lastPulseMicros != 0) lastPulseIntervalUs = nowUs - lastPulseMicros;
    if (firstPulseMicros == 0) firstPulseMicros = nowUs;
    pulsesInWindow++;
    totalPulses++;
    lastPulseMicros = nowUs;
  }
  portEXIT_CRITICAL_ISR(&pulseMux);
}

String timestampNow() {
  struct tm t;
  if (getLocalTime(&t, 10)) {
    char buf[25];
    strftime(buf, sizeof(buf), "%Y-%m-%dT%H:%M:%S%z", &t);
    return String(buf);
  }
  return String("UNSYNCED_UPTIME_") + String(millis());
}

uint64_t epochNow() {
  time_t now;
  time(&now);
  return now > 1700000000 ? (uint64_t)now : 0;
}

void appendLine(const char* path, const String& line) {
  if (!fsReady) return;
  File f = LittleFS.open(path, FILE_APPEND);
  if (!f) return;
  f.println(line);
  f.close();
}

void logEvent(const String& type, const String& detail, bool alert = false) {
  StaticJsonDocument<512> doc;
  doc["machine_id"] = MACHINE_ID;
  doc["firmware"] = FW_VERSION;
  doc["event"] = type;
  doc["detail"] = detail;
  doc["timestamp"] = timestampNow();
  doc["epoch"] = epochNow();
  doc["status"] = machineStatus;
  doc["rpm"] = actualRpm;
  doc["total_pulses"] = (uint64_t)totalPulses;
  doc["shift"] = currentShift;
  doc["alert"] = alert;
  String line;
  serializeJson(doc, line);
  appendLine(EVENT_FILE, line);
  appendLine(PENDING_FILE, line);
  if (alert) lastAlert = type + ": " + detail;
  Serial.printf("EVENT %s | %s | %s\n", type.c_str(), detail.c_str(), timestampNow().c_str());
}

void saveCounter() {
  if (millis() - lastCounterSaveMs < COUNTER_SAVE_INTERVAL_MS) return;
  uint64_t snap;
  portENTER_CRITICAL(&pulseMux);
  snap = totalPulses;
  portEXIT_CRITICAL(&pulseMux);
  preferences.putULong64("totalPulse", snap);
  preferences.putULong64("shiftPulse", shiftPulses);
  lastCounterSaveMs = millis();
}

void updateShift() {
  struct tm t;
  if (!getLocalTime(&t, 5)) return;
  // Shift 1: 09:00-19:00. Shift 2: 19:00-09:00.
  const bool shift1 = (t.tm_hour >= 9 && t.tm_hour < 19);
  currentShift = shift1 ? "SHIFT_1" : "SHIFT_2";
  // Stable key changes at 09:00 and 19:00, including midnight within shift 2.
  // Anchor the overnight shift to the date on which it began (19:00).
  // This prevents an erroneous counter reset at midnight.
  struct tm anchor = t;
  if (!shift1 && t.tm_hour < 9) {
    time_t localEpoch = mktime(&anchor) - 24 * 60 * 60;
    localtime_r(&localEpoch, &anchor);
  }
  int dayKey = (anchor.tm_year + 1900) * 10000 + (anchor.tm_mon + 1) * 100 + anchor.tm_mday;
  uint64_t key = (uint64_t)dayKey * 10 + (shift1 ? 1 : 2);
  if (key != lastShiftKey) {
    lastShiftKey = key;
    shiftStartTotal = totalPulses;
    shiftPulses = 0;
    preferences.putULong64("shiftPulse", 0);
    preferences.putULong64("shiftKey", lastShiftKey);
    logEvent("SHIFT_STARTED", currentShift + (shift1 ? " 09:00-19:00" : " 19:00-09:00"));
  }
}

void updateRPM() {
  const uint32_t now = millis();
  const uint32_t nowUs = micros();
  uint64_t pulseSnapshot;
  uint32_t lastPulseAtUs, firstPulseAtUs, intervalUs, windowCount;
  portENTER_CRITICAL(&pulseMux);
  pulseSnapshot = totalPulses;
  lastPulseAtUs = lastPulseMicros;
  firstPulseAtUs = firstPulseMicros;
  intervalUs = lastPulseIntervalUs;
  windowCount = pulsesInWindow;
  pulsesInWindow = 0;
  portEXIT_CRITICAL(&pulseMux);
  lastWindowPulseCount = windowCount;

  if (pulseSnapshot != observedPulseCount) {
    const bool restarting = (observedPulseCount == 0 || machineStatus == "IDLE" || machineStatus == "STOPPED");
    const uint64_t delta = pulseSnapshot - observedPulseCount;
    shiftPulses += delta;
    observedPulseCount = pulseSnapshot;
    if (restarting) {
      cycleStartMs = now;
      actualRpm = 0;
      displayedRpm = 0;
    } else if (intervalUs > 0 && intervalUs <= IDLE_TIMEOUT_MS * 1000UL) {
      // Keep the raw RPM: never clamp an overspeed reading to the configured limit.
      actualRpm = 60000000.0f / ((float)intervalUs * PULSES_PER_REVOLUTION);
    }
  }

  if (lastPulseAtUs == 0 || firstPulseAtUs == 0) {
    machineStatus = "IDLE";
    actualRpm = 0;
    displayedRpm = 0;
  } else {
    const uint32_t pulseAgeMs = (uint32_t)(nowUs - lastPulseAtUs) / 1000UL;
    const uint32_t startupAgeMs = (uint32_t)(nowUs - firstPulseAtUs) / 1000UL;
    lastKnownPulseAgeMs = pulseAgeMs;
    if (pulseAgeMs >= STOPPED_TIMEOUT_MS) machineStatus = "STOPPED";
    else if (pulseAgeMs >= IDLE_TIMEOUT_MS) machineStatus = "IDLE";
    else if (intervalUs > 0 && intervalUs <= IDLE_TIMEOUT_MS * 1000UL && startupAgeMs >= STARTUP_VALIDATION_MS) machineStatus = "RUNNING";
    else machineStatus = "STARTING";

    if (machineStatus == "IDLE" || machineStatus == "STOPPED") {
      displayedRpm = 0;
      actualRpm = 0;
    } else {
      float ramp = (float)(now - cycleStartMs) / (float)RPM_RAMP_MS;
      if (ramp > 1.0f) ramp = 1.0f;
      if (ramp < 0.0f) ramp = 0.0f;
      displayedRpm = actualRpm * ramp;
    }
  }

  if (machineStatus != previousStatus) {
    if (previousStatus.length()) logEvent("STATUS_CHANGED", previousStatus + " -> " + machineStatus);
    else logEvent("MACHINE_INITIALIZED", machineStatus);
    previousStatus = machineStatus;
  }

  if (actualRpm > MAX_RPM) {
    if (!overspeedSinceMs) overspeedSinceMs = now;
    if (!overspeedActive && now - overspeedSinceMs >= OVERSPEED_CONFIRM_MS) {
      overspeedActive = true;
      logEvent("OVERSPEED_ALERT", "Measured " + String(actualRpm, 2) + " RPM; configured maximum " + String(MAX_RPM, 2) + " RPM. Check machine and sensor integrity.", true);
    }
  } else {
    if (overspeedActive) logEvent("OVERSPEED_CLEARED", "RPM returned within configured limit");
    overspeedActive = false;
    overspeedSinceMs = 0;
  }

  if (now - lastRpmSampleMs >= 1000) {
    lastRpmSampleMs = now;
    Serial.printf("RPM raw %.2f | display %.2f | total %llu | shift %llu | %s\n", actualRpm, displayedRpm, (unsigned long long)pulseSnapshot, (unsigned long long)shiftPulses, machineStatus.c_str());
  }
}

void writeSnapshot() {
  if (millis() - lastSnapshotMs < SNAPSHOT_INTERVAL_MS) return;
  lastSnapshotMs = millis();
  StaticJsonDocument<384> doc;
  doc["machine_id"] = MACHINE_ID;
  doc["timestamp"] = timestampNow();
  doc["epoch"] = epochNow();
  doc["event"] = "SNAPSHOT";
  doc["status"] = machineStatus;
  doc["rpm"] = actualRpm;
  doc["display_rpm"] = displayedRpm;
  doc["total_pulses"] = (uint64_t)totalPulses;
  doc["shift_pulses"] = shiftPulses;
  doc["shift"] = currentShift;
  doc["wifi_connected"] = WiFi.status() == WL_CONNECTED;
  String line;
  serializeJson(doc, line);
  appendLine(EVENT_FILE, line);
  appendLine(PENDING_FILE, line);
}

void pruneOldEvents() {
  // Keep unsynced queue intact. Rotate the history file only when timestamps are valid.
  if (!fsReady || !epochNow()) return;
  File in = LittleFS.open(EVENT_FILE, FILE_READ);
  if (!in || in.size() < 1024) { if (in) in.close(); return; }
  File out = LittleFS.open("/events.tmp", FILE_WRITE);
  if (!out) { in.close(); return; }
  while (in.available()) {
    String line = in.readStringUntil('\n');
    StaticJsonDocument<512> doc;
    if (deserializeJson(doc, line) == DeserializationError::Ok) {
      uint64_t e = doc["epoch"] | 0ULL;
      if (!e || epochNow() - e <= LOG_RETENTION_SECONDS) out.println(line);
    }
  }
  in.close(); out.close();
  LittleFS.remove(EVENT_FILE);
  LittleFS.rename("/events.tmp", EVENT_FILE);
}

bool syncPending() {
  if (WiFi.status() != WL_CONNECTED || String(BBJOMS_API_URL).length() == 0 || !fsReady) return false;
  File in = LittleFS.open(PENDING_FILE, FILE_READ);
  if (!in || in.size() == 0) { if (in) in.close(); return true; }
  File remaining = LittleFS.open("/pending.tmp", FILE_WRITE);
  if (!remaining) { in.close(); return false; }
  bool allSent = true;
  HTTPClient http;
  while (in.available()) {
    String line = in.readStringUntil('\n');
    line.trim();
    if (!line.length()) continue;
    http.begin(BBJOMS_API_URL);
    http.addHeader("Content-Type", "application/json");
    int code = http.POST(line);
    http.end();
    if (code < 200 || code >= 300) {
      remaining.println(line);
      allSent = false;
      // Preserve order; do not hammer a failing server.
      while (in.available()) remaining.println(in.readStringUntil('\n'));
      break;
    }
  }
  in.close(); remaining.close();
  LittleFS.remove(PENDING_FILE);
  LittleFS.rename("/pending.tmp", PENDING_FILE);
  // Do not enqueue a SYNC_COMPLETED event here: that would create an
  // endless self-replenishing upload queue after every successful sync.
  if (allSent) Serial.println("Pending event queue synchronized");
  return allSent;
}

void connectWiFi() {
  WiFi.mode(WIFI_AP_STA);
  WiFi.softAP(AP_SSID, AP_PASSWORD);
  Serial.print("Backup AP: "); Serial.println(WiFi.softAPIP());
  if (String(FACTORY_WIFI_SSID) != "YOUR_FACTORY_WIFI" && strlen(FACTORY_WIFI_SSID)) {
    WiFi.begin(FACTORY_WIFI_SSID, FACTORY_WIFI_PASSWORD);
    Serial.printf("Connecting to factory Wi-Fi: %s\n", FACTORY_WIFI_SSID);
  }
}

String dashboardHTML = R"HTML(
<!doctype html><html><head><meta name="viewport" content="width=device-width,initial-scale=1"><title>BBJOMS Monitor V2</title>
<style>body{margin:0;background:#101820;color:#eef4f7;font:16px Arial;text-align:center}.wrap{max-width:760px;margin:auto;padding:16px}.card{background:#1c2935;border-radius:14px;padding:18px;margin:12px 0}.rpm{font-size:58px;color:#00bfa6;font-weight:bold}.muted{color:#9fb0bd;font-size:13px}.grid{display:grid;grid-template-columns:1fr 1fr;gap:10px}.value{font-size:24px;font-weight:bold}.green{color:#00d084}.red{color:#ff5252}.orange{color:#ffad42}.blue{color:#42a5f5}button{background:#00bfa6;border:0;border-radius:8px;padding:10px 16px;font-weight:bold}</style></head>
<body><div class="wrap"><h2>BBJOMS MACHINE MONITOR V2.0</h2><div class="card"><div class="muted">LIVE RPM</div><div class="rpm" id="rpm">0.0</div><div id="status" class="value orange">IDLE</div></div>
<div class="grid"><div class="card"><div class="muted">ACTUAL RPM</div><div class="value" id="actual">0</div></div><div class="card"><div class="muted">SHIFT</div><div class="value" id="shift">--</div></div><div class="card"><div class="muted">SHIFT COUNTER</div><div class="value" id="shiftCount">0</div></div><div class="card"><div class="muted">LIFETIME COUNTER</div><div class="value" id="total">0</div></div><div class="card"><div class="muted">WIFI</div><div class="value" id="wifi">--</div></div><div class="card"><div class="muted">PENDING LOGS</div><div class="value" id="pending">--</div></div></div>
<div class="card"><div class="muted">LATEST ALERT</div><div id="alert">None</div><p class="muted" id="clock">Clock not synchronized</p><button onclick="fetch('/sync').then(refresh)">Sync now</button></div><p class="muted">Local dashboard · AP 192.168.4.1 · V2.0.0</p></div>
<script>async function refresh(){try{let d=await(await fetch('/data')).json();rpm.textContent=Number(d.rpm).toFixed(1);actual.textContent=Number(d.actual_rpm).toFixed(2);status.textContent=d.status;status.className='value '+(d.status==='RUNNING'?'green':d.status==='STOPPED'?'red':d.status==='STARTING'?'blue':'orange');shift.textContent=d.shift;shiftCount.textContent=d.shift_pulses;total.textContent=d.total_pulses;wifi.textContent=d.wifi?'Connected':'AP only';pending.textContent=d.pending;alert.textContent=d.alert||'None';clock.textContent=d.timestamp+(d.clock_valid?'':' · UNSYNCED');}catch(e){}}setInterval(refresh,1000);refresh();</script></body></html>
)HTML";

void setupWebServer() {
  server.on("/", HTTP_GET, [](){ server.send(200, "text/html", dashboardHTML); });
  server.on("/data", HTTP_GET, [](){
    StaticJsonDocument<768> d;
    d["rpm"] = displayedRpm; d["actual_rpm"] = actualRpm; d["status"] = machineStatus;
    d["total_pulses"] = (uint64_t)totalPulses; d["shift_pulses"] = shiftPulses;
    d["shift"] = currentShift; d["wifi"] = WiFi.status() == WL_CONNECTED;
    unsigned long pendingBytes = 0;
    if (fsReady && LittleFS.exists(PENDING_FILE)) {
      File pf = LittleFS.open(PENDING_FILE, FILE_READ);
      if (pf) { pendingBytes = (unsigned long)pf.size(); pf.close(); }
    }
    d["pending"] = pendingBytes;
    d["alert"] = lastAlert; d["timestamp"] = timestampNow(); d["clock_valid"] = epochNow() > 0;
    String out; serializeJson(d, out); server.send(200, "application/json", out);
  });
  server.on("/events", HTTP_GET, [](){
    File f = LittleFS.open(EVENT_FILE, FILE_READ);
    if (!f) { server.send(200, "application/json", "[]"); return; }
    String body = "["; bool first = true;
    while (f.available()) { String line = f.readStringUntil('\n'); line.trim(); if (line.length()) { if (!first) body += ","; body += line; first = false; } }
    f.close(); body += "]"; server.send(200, "application/json", body);
  });
  server.on("/sync", HTTP_GET, [](){ bool ok = syncPending(); server.send(ok ? 200 : 503, "application/json", ok ? "{\"ok\":true}" : "{\"ok\":false,\"message\":\"Offline, endpoint not configured, or backend rejected data\"}"); });
  server.begin();
}

void setup() {
  Serial.begin(115200); delay(400);
  pinMode(SENSOR_PIN, INPUT_PULLUP);
  pinMode(GREEN_LED_PIN, OUTPUT); pinMode(RED_LED_PIN, OUTPUT);
  digitalWrite(GREEN_LED_PIN, LOW); digitalWrite(RED_LED_PIN, HIGH);

  preferences.begin("bbjoms-mm", false);
  totalPulses = preferences.getULong64("totalPulse", 0);
  shiftPulses = preferences.getULong64("shiftPulse", 0);
  lastShiftKey = preferences.getULong64("shiftKey", 0);
  observedPulseCount = totalPulses;

  fsReady = LittleFS.begin(true);
  if (!fsReady) Serial.println("ERROR: LittleFS mount failed; offline event retention unavailable");
  else Serial.printf("LittleFS ready: %u bytes total, %u bytes used\n", (unsigned)LittleFS.totalBytes(), (unsigned)LittleFS.usedBytes());

  attachInterrupt(digitalPinToInterrupt(SENSOR_PIN), onSensorChange, CHANGE);
  connectWiFi();
  configTzTime(TZ_INFO, "pool.ntp.org", "time.google.com", "time.nist.gov");
  setupWebServer();
  logEvent("DEVICE_BOOT", "Firmware V2.0.0 started; persisted total counter restored");
  Serial.println("BBJOMS ESP32 V2.0 ready");
  Serial.println("Dashboard: http://192.168.4.1");
  Serial.println("Sensor: GPIO18 active LOW; count HIGH-to-LOW only");
}

void loop() {
  server.handleClient();
  updateShift();
  updateRPM();
  saveCounter();
  writeSnapshot();
  if (millis() - lastWiFiRetryMs >= WIFI_RETRY_INTERVAL_MS) {
    lastWiFiRetryMs = millis();
    if (WiFi.status() != WL_CONNECTED && String(FACTORY_WIFI_SSID) != "YOUR_FACTORY_WIFI") WiFi.reconnect();
    if (WiFi.status() == WL_CONNECTED && !clockValid) { configTzTime(TZ_INFO, "pool.ntp.org", "time.google.com"); clockValid = true; }
  }
  if (millis() - lastSyncMs >= SYNC_INTERVAL_MS) { lastSyncMs = millis(); syncPending(); }
  if (millis() % 3600000UL < 10) pruneOldEvents();
  digitalWrite(GREEN_LED_PIN, machineStatus == "RUNNING" ? HIGH : LOW);
  digitalWrite(RED_LED_PIN, (machineStatus == "IDLE" || machineStatus == "STOPPED") ? HIGH : LOW);
  delay(2);
}
