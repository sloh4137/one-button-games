// receiver.ino — Milestone 4, the real receiver firmware (see plans/controller-plan.md)
//
// What it does:
//   Listens for pod packets over ESP-NOW and prints one line per packet on USB
//   serial (115200 baud) for bridge.py:
//     S <pod> <seq> <buttons>    a valid pod packet, e.g. "S 1 1042 5"
//     R <uptime_ms> <packets>    receiver heartbeat, once a second
//     # anything                 log line, ignored by the bridge
//   Every copy of a burst is printed; the bridge drops repeats by seq.
//
// The packet format and Wi-Fi channel are in protocol.h (same file in pod/).
// This board needs no buttons and no soldering: just USB to the PC.
//
// Rule from M3: the radio callback only COPIES packets into a queue.
// All printing happens in loop(). Printing inside the callback can crash the board.

#include <ESP8266WiFi.h>
#include <espnow.h>
extern "C" {
#include <user_interface.h>  // wifi_set_channel()
}
#include "protocol.h"

const unsigned long HEARTBEAT_MS = 1000;

// --- Queue between the radio callback and loop() ---------------------------
// One writer (callback, at head) and one reader (loop, at tail): no locking needed.
// 8 pods x ~33 heartbeats/s plus bursts is a few hundred packets a second;
// 32 slots gives loop() plenty of slack.
const uint8_t QUEUE_SIZE = 32;
PodPacket queue[QUEUE_SIZE];
volatile uint8_t head = 0;
volatile uint8_t tail = 0;

volatile uint32_t goodPackets = 0;    // valid pod packets received
volatile uint32_t badPackets = 0;     // wrong length, magic or version
volatile uint32_t queueOverflows = 0; // dropped because loop() fell behind

void onReceive(uint8_t* /*mac*/, uint8_t* data, uint8_t len) {
  if (len != sizeof(PodPacket) || data[0] != PROTO_MAGIC || data[1] != PROTO_VERSION) {
    badPackets++;
    return;
  }
  goodPackets++;
  uint8_t next = (head + 1) % QUEUE_SIZE;
  if (next == tail) {
    queueOverflows++;
    return;
  }
  memcpy(&queue[head], data, sizeof(PodPacket));
  head = next;
}

unsigned long lastHeartbeat = 0;
uint32_t reportedBad = 0;
uint32_t reportedOverflows = 0;

void setup() {
  Serial.begin(115200);
  pinMode(LED_BUILTIN, OUTPUT);
  digitalWrite(LED_BUILTIN, HIGH);  // LED off (LOW = on)

  WiFi.mode(WIFI_STA);
  WiFi.disconnect();
  wifi_set_channel(WIFI_CHANNEL);

  Serial.println();
  Serial.print("# receiver ready, MAC ");
  Serial.print(WiFi.macAddress());
  Serial.print(", channel ");
  Serial.print(WIFI_CHANNEL);
  Serial.print(", protocol v");
  Serial.println(PROTO_VERSION);

  if (esp_now_init() != 0) {
    Serial.println("# ERROR: esp_now_init failed, restarting in 1 s");
    delay(1000);
    ESP.restart();
  }
  esp_now_set_self_role(ESP_NOW_ROLE_SLAVE);
  esp_now_register_recv_cb(onReceive);
}

void loop() {
  while (tail != head) {
    PodPacket p = queue[tail];  // copy out before freeing the slot
    tail = (tail + 1) % QUEUE_SIZE;

    Serial.print("S ");
    Serial.print(p.pod_id);
    Serial.print(' ');
    Serial.print(p.seq);
    Serial.print(' ');
    Serial.println(p.buttons);
  }

  unsigned long now = millis();
  if (now - lastHeartbeat >= HEARTBEAT_MS) {
    lastHeartbeat = now;
    Serial.print("R ");
    Serial.print(now);
    Serial.print(' ');
    Serial.println(goodPackets);

    // Short LED blink once a second: the receiver is alive.
    digitalWrite(LED_BUILTIN, LOW);
    delay(2);
    digitalWrite(LED_BUILTIN, HIGH);

    if (badPackets != reportedBad || queueOverflows != reportedOverflows) {
      reportedBad = badPackets;
      reportedOverflows = queueOverflows;
      Serial.print("# ignored ");
      Serial.print(reportedBad);
      Serial.print(" foreign packets, dropped ");
      Serial.print(reportedOverflows);
      Serial.println(" (queue full)");
    }
  }
}
