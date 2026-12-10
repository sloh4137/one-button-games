// receiver.ino — Milestone 3, receiver half (see plans/controller-plan.md)
//
// What it does:
//   Listens for ESP-NOW packets from sender.ino on Wi-Fi channel 1 and prints
//   each counter with the sender's MAC address. Notices gaps in the counter
//   (lost packets) and prints a loss summary every 5 seconds. The onboard LED
//   blinks briefly on every packet received.
//
// Partner sketch: ../sender/sender.ino on a second board.
//
// How to use:
//   - Board:  Tools -> Board -> esp8266 -> "LOLIN(WEMOS) D1 R2 & mini"
//   - Upload, keep it on USB, open Tools -> Serial Monitor at 115200 baud.
//
// A few lines of garbage when the board starts are normal (boot messages at 74880 baud).
//
// Important rule (also for the real receiver in M4): the radio callback only
// COPIES the packet into a queue. All printing happens in loop(). Printing
// inside the callback can crash the board.

#include <ESP8266WiFi.h>
#include <espnow.h>
extern "C" {
#include <user_interface.h>  // wifi_set_channel()
}

const uint8_t WIFI_CHANNEL = 1;  // must match the sender
const unsigned long LED_FLASH_MS = 10;
const unsigned long SUMMARY_INTERVAL_MS = 5000;
const unsigned long SILENCE_WARN_MS = 1000;

// The packet. Same layout in sender.ino.
const uint8_t HELLO_MAGIC = 0xA5;
struct __attribute__((packed)) HelloPacket {
  uint8_t  magic;
  uint32_t counter;
};

// --- Queue between the radio callback and loop() ---------------------------
// The callback writes at 'head', loop() reads at 'tail'. One writer, one
// reader, so no locking is needed. If loop() falls behind and the queue
// fills up, new packets are dropped and counted.
struct Received {
  uint8_t  mac[6];
  uint32_t counter;
};
const uint8_t QUEUE_SIZE = 16;
Received queue[QUEUE_SIZE];
volatile uint8_t head = 0;
volatile uint8_t tail = 0;
volatile uint32_t queueOverflows = 0;
volatile uint32_t badPackets = 0;  // wrong size or magic: someone else's ESP-NOW

void onReceive(uint8_t* mac, uint8_t* data, uint8_t len) {
  if (len != sizeof(HelloPacket) || data[0] != HELLO_MAGIC) {
    badPackets++;
    return;
  }
  uint8_t next = (head + 1) % QUEUE_SIZE;
  if (next == tail) {  // full
    queueOverflows++;
    return;
  }
  HelloPacket pkt;
  memcpy(&pkt, data, sizeof(pkt));
  memcpy(queue[head].mac, mac, 6);
  queue[head].counter = pkt.counter;
  head = next;
}

// --- State used only by loop() ----------------------------------------------
uint8_t  lastMac[6];
bool     haveLast = false;
uint32_t lastCounter = 0;

uint32_t received = 0;  // since the last summary
uint32_t missed = 0;    // since the last summary
uint32_t totalReceived = 0;
uint32_t totalMissed = 0;

unsigned long lastPacketAt = 0;
unsigned long lastSummary = 0;
bool silenceWarned = false;
unsigned long ledOnAt = 0;
bool ledOn = false;

void printMac(const uint8_t* mac) {
  for (int i = 0; i < 6; i++) {
    if (mac[i] < 0x10) Serial.print('0');
    Serial.print(mac[i], HEX);
    if (i < 5) Serial.print(':');
  }
}

void handle(const Received& r, unsigned long now) {
  received++;
  totalReceived++;
  lastPacketAt = now;
  silenceWarned = false;

  bool sameSender = haveLast && memcmp(r.mac, lastMac, 6) == 0;
  if (!sameSender) {
    Serial.print("# new sender ");
    printMac(r.mac);
    Serial.println();
  } else if (r.counter > lastCounter + 1) {
    uint32_t gap = r.counter - lastCounter - 1;
    missed += gap;
    totalMissed += gap;
    Serial.print("# missed ");
    Serial.print(gap);
    Serial.println(gap == 1 ? " packet" : " packets");
  } else if (r.counter <= lastCounter) {
    Serial.println("# counter went backwards: sender restarted");
  }

  memcpy(lastMac, r.mac, 6);
  lastCounter = r.counter;
  haveLast = true;

  Serial.print("counter ");
  Serial.print(r.counter);
  Serial.print("  from ");
  printMac(r.mac);
  Serial.println();

  digitalWrite(LED_BUILTIN, LOW);  // flash on
  ledOn = true;
  ledOnAt = now;
}

void printLoss(uint32_t got, uint32_t lost) {
  uint32_t expected = got + lost;
  if (expected == 0) {
    Serial.print("n/a");
    return;
  }
  Serial.print(100.0 * lost / expected, 1);
  Serial.print('%');
}

void setup() {
  Serial.begin(115200);
  pinMode(LED_BUILTIN, OUTPUT);
  digitalWrite(LED_BUILTIN, HIGH);  // LED off (wired backwards: LOW = on)

  WiFi.mode(WIFI_STA);
  WiFi.disconnect();
  wifi_set_channel(WIFI_CHANNEL);

  Serial.println();
  Serial.println("# espnow_hello receiver");
  Serial.print("# my MAC ");
  Serial.print(WiFi.macAddress());
  Serial.print("  channel ");
  Serial.println(WIFI_CHANNEL);

  if (esp_now_init() != 0) {
    Serial.println("# ERROR: esp_now_init failed, restarting in 1 s");
    delay(1000);
    ESP.restart();
  }
  esp_now_set_self_role(ESP_NOW_ROLE_SLAVE);
  esp_now_register_recv_cb(onReceive);

  Serial.println("# listening...");
}

void loop() {
  unsigned long now = millis();

  while (tail != head) {
    Received r = queue[tail];  // copy out before freeing the slot
    tail = (tail + 1) % QUEUE_SIZE;
    handle(r, now);
  }

  if (ledOn && now - ledOnAt >= LED_FLASH_MS) {
    digitalWrite(LED_BUILTIN, HIGH);
    ledOn = false;
  }

  if (haveLast && !silenceWarned && now - lastPacketAt >= SILENCE_WARN_MS) {
    Serial.println("# no packets for 1 s (sender off, out of range, or wrong channel?)");
    silenceWarned = true;
  }

  if (now - lastSummary >= SUMMARY_INTERVAL_MS) {
    lastSummary = now;
    Serial.print("# last 5 s: got ");
    Serial.print(received);
    Serial.print(", missed ");
    Serial.print(missed);
    Serial.print(" (");
    printLoss(received, missed);
    Serial.print(")   total: got ");
    Serial.print(totalReceived);
    Serial.print(", missed ");
    Serial.print(totalMissed);
    Serial.print(" (");
    printLoss(totalReceived, totalMissed);
    Serial.print(")");
    if (badPackets || queueOverflows) {
      Serial.print("   ignored ");
      Serial.print(badPackets);
      Serial.print(", queue full ");
      Serial.print(queueOverflows);
    }
    Serial.println();
    received = 0;
    missed = 0;
  }
}
