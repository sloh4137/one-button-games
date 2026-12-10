// pod.ino — Milestone 4, the real pod firmware (see plans/controller-plan.md)
//
// What it does:
//   Reads 4 buttons (D1, D2, D5, D6) with a 5 ms debounce and sends the whole
//   button state over ESP-NOW to the receiver:
//     - on any change: right away, as a burst of 3 copies ~2 ms apart
//     - otherwise: every 30 ms as a heartbeat, even if nothing changed
//   The onboard LED flashes briefly on every button change.
//
// Before uploading: set POD_ID in config.h, and note it in controller/boards.md.
// The packet format and Wi-Fi channel are in protocol.h (same file in receiver/).
//
// Wiring: same as button_test (plans/controller-plan.md, Section 2).
//   Each button: one leg to D1/D2/D5/D6, the diagonal leg to G. Nothing on D3, D4, D8.
//
// Serial Monitor (115200) shows "#" log lines; the pod works fine without USB.

#include <ESP8266WiFi.h>
#include <espnow.h>
extern "C" {
#include <user_interface.h>  // wifi_set_channel()
}
#include "config.h"
#include "protocol.h"

const int NUM_BUTTONS = 4;
// Bit order of the packet: bit 0 = D1, bit 1 = D2, bit 2 = D5, bit 3 = D6.
const uint8_t BUTTON_PINS[NUM_BUTTONS] = { D1, D2, D5, D6 };

const unsigned long DEBOUNCE_MS      = 5;
const unsigned long HEARTBEAT_MS     = 30;
const int           BURST_COPIES     = 3;
const unsigned long BURST_GAP_MS     = 2;
const unsigned long LED_FLASH_MS     = 30;
const unsigned long STATUS_INTERVAL_MS = 5000;

uint8_t BROADCAST_MAC[6] = { 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF };

// Debounce state, per button.
bool          stablePressed[NUM_BUTTONS];
bool          lastRawPressed[NUM_BUTTONS];
unsigned long rawChangedAt[NUM_BUTTONS];

// Sending state.
PodPacket     pkt;               // the packet currently being sent (and repeated)
uint16_t      seq = 0;
int           burstLeft = 0;     // copies of pkt still to send
unsigned long lastSendAt = 0;    // when any copy was last sent
unsigned long lastNewPacketAt = 0;  // when pkt last got a new seq

unsigned long ledOnAt = 0;
bool          ledOn = false;
unsigned long lastStatus = 0;
unsigned long packetsSent = 0;
unsigned long changes = 0;

bool readPressed(int i) {
  return digitalRead(BUTTON_PINS[i]) == LOW;  // pull-up wiring: pressed = LOW
}

uint8_t buttonBits() {
  uint8_t bits = 0;
  for (int i = 0; i < NUM_BUTTONS; i++) {
    if (stablePressed[i]) bits |= (1 << i);
  }
  return bits;
}

void sendCopy(unsigned long now) {
  esp_now_send(BROADCAST_MAC, (uint8_t*)&pkt, sizeof(pkt));
  lastSendAt = now;
  packetsSent++;
}

// Start a new packet (new seq) with the current buttons, and send its first copy.
// copies = BURST_COPIES for a change, 1 for a heartbeat.
void startPacket(int copies, unsigned long now) {
  seq++;  // wraps from 65535 to 0 by itself (uint16_t)
  pkt.magic   = PROTO_MAGIC;
  pkt.version = PROTO_VERSION;
  pkt.pod_id  = POD_ID;
  pkt.buttons = buttonBits();
  pkt.seq     = seq;
  lastNewPacketAt = now;
  burstLeft = copies;
  sendCopy(now);
  burstLeft--;
}

void setup() {
  Serial.begin(115200);
  pinMode(LED_BUILTIN, OUTPUT);  // D4: fine as an output once booted
  digitalWrite(LED_BUILTIN, HIGH);  // LED off (LOW = on)

  for (int i = 0; i < NUM_BUTTONS; i++) {
    pinMode(BUTTON_PINS[i], INPUT_PULLUP);
  }
  delay(10);  // let the pull-ups settle

  unsigned long now = millis();
  for (int i = 0; i < NUM_BUTTONS; i++) {
    bool p = readPressed(i);
    stablePressed[i] = p;
    lastRawPressed[i] = p;
    rawChangedAt[i] = now;
  }

  WiFi.mode(WIFI_STA);
  WiFi.disconnect();
  wifi_set_channel(WIFI_CHANNEL);

  Serial.println();
  Serial.print("# pod ");
  Serial.print(POD_ID);
  Serial.print(" ready, MAC ");
  Serial.print(WiFi.macAddress());
  Serial.print(", channel ");
  Serial.println(WIFI_CHANNEL);

  if (esp_now_init() != 0) {
    Serial.println("# ERROR: esp_now_init failed, restarting in 1 s");
    delay(1000);
    ESP.restart();
  }
  esp_now_set_self_role(ESP_NOW_ROLE_CONTROLLER);
  esp_now_add_peer(BROADCAST_MAC, ESP_NOW_ROLE_SLAVE, WIFI_CHANNEL, NULL, 0);

  if (buttonBits()) {
    Serial.print("# warning: buttons read pressed at startup, bits=");
    Serial.println(buttonBits());
  }

  startPacket(BURST_COPIES, millis());  // say hello straight away
}

void loop() {
  unsigned long now = millis();

  // 1. Debounce the buttons (same method as button_test).
  bool changed = false;
  for (int i = 0; i < NUM_BUTTONS; i++) {
    bool raw = readPressed(i);
    if (raw != lastRawPressed[i]) {
      lastRawPressed[i] = raw;
      rawChangedAt[i] = now;
    }
    if (raw != stablePressed[i] && now - rawChangedAt[i] >= DEBOUNCE_MS) {
      stablePressed[i] = raw;
      changed = true;
    }
  }

  // 2. Send.
  if (changed) {
    // A change always starts a fresh burst, even in the middle of another one.
    startPacket(BURST_COPIES, now);
    changes++;
    digitalWrite(LED_BUILTIN, LOW);
    ledOn = true;
    ledOnAt = now;
    Serial.print("# buttons=");
    Serial.print(pkt.buttons);
    Serial.print(" seq=");
    Serial.println(pkt.seq);
  } else if (burstLeft > 0 && now - lastSendAt >= BURST_GAP_MS) {
    sendCopy(now);  // repeat of the same packet, same seq
    burstLeft--;
  } else if (burstLeft == 0 && now - lastNewPacketAt >= HEARTBEAT_MS) {
    startPacket(1, now);  // heartbeat
  }

  // 3. LED and log.
  if (ledOn && now - ledOnAt >= LED_FLASH_MS) {
    digitalWrite(LED_BUILTIN, HIGH);
    ledOn = false;
  }

  if (now - lastStatus >= STATUS_INTERVAL_MS) {
    lastStatus = now;
    Serial.print("# alive, uptime ");
    Serial.print(now / 1000);
    Serial.print(" s, packets sent ");
    Serial.print(packetsSent);
    Serial.print(", changes ");
    Serial.println(changes);
  }
}
