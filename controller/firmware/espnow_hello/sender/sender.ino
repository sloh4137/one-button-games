// sender.ino — Milestone 3, sender half (see plans/controller-plan.md)
//
// What it does:
//   Broadcasts a counter over ESP-NOW 10 times a second on Wi-Fi channel 1.
//   No buttons, no Wi-Fi network: just the radio. The onboard LED blinks
//   briefly on every packet, so you can see it working on a power bank.
//
// Partner sketch: ../receiver/receiver.ino on a second board (on USB at the PC).
//
// How to use:
//   - Board:  Tools -> Board -> esp8266 -> "LOLIN(WEMOS) D1 R2 & mini"
//   - Upload, open Tools -> Serial Monitor at 115200 baud to see "sent N" lines.
//   - Then run it from a power bank or any USB charger and walk it around the room.
//
// A few lines of garbage when the board starts are normal (boot messages at 74880 baud).

#include <ESP8266WiFi.h>
#include <espnow.h>
extern "C" {
#include <user_interface.h>  // wifi_set_channel()
}

const uint8_t WIFI_CHANNEL = 1;            // must match the receiver
const unsigned long SEND_INTERVAL_MS = 100; // 10 packets a second
const unsigned long LED_FLASH_MS = 10;
const unsigned long STATUS_INTERVAL_MS = 1000;

// "Send to everyone": no need to know the receiver's MAC address yet.
uint8_t BROADCAST_MAC[6] = { 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF };

// The packet. Same layout in receiver.ino. 'packed' = no hidden padding bytes.
const uint8_t HELLO_MAGIC = 0xA5;  // lets the receiver ignore other ESP-NOW devices
struct __attribute__((packed)) HelloPacket {
  uint8_t  magic;
  uint32_t counter;
};

uint32_t counter = 0;
unsigned long lastSend = 0;
unsigned long lastStatus = 0;
unsigned long ledOnAt = 0;
bool ledOn = false;

// Called by the radio after each send. Broadcasts are never acknowledged, so
// "ok" only means "went out", not "was received". Just count them here.
volatile uint32_t sendOk = 0;
volatile uint32_t sendFail = 0;
void onSent(uint8_t* mac, uint8_t status) {
  if (status == 0) sendOk++;
  else sendFail++;
}

void setup() {
  Serial.begin(115200);
  pinMode(LED_BUILTIN, OUTPUT);
  digitalWrite(LED_BUILTIN, HIGH);  // LED off (wired backwards: LOW = on)

  // Radio on, but not joined to any Wi-Fi network, on a fixed channel.
  WiFi.mode(WIFI_STA);
  WiFi.disconnect();
  wifi_set_channel(WIFI_CHANNEL);

  Serial.println();
  Serial.println("# espnow_hello sender");
  Serial.print("# my MAC ");
  Serial.print(WiFi.macAddress());
  Serial.print("  channel ");
  Serial.println(WIFI_CHANNEL);

  if (esp_now_init() != 0) {
    Serial.println("# ERROR: esp_now_init failed, restarting in 1 s");
    delay(1000);
    ESP.restart();
  }
  esp_now_set_self_role(ESP_NOW_ROLE_CONTROLLER);
  esp_now_register_send_cb(onSent);
  esp_now_add_peer(BROADCAST_MAC, ESP_NOW_ROLE_SLAVE, WIFI_CHANNEL, NULL, 0);

  Serial.println("# sending 10 packets a second");
}

void loop() {
  unsigned long now = millis();

  if (now - lastSend >= SEND_INTERVAL_MS) {
    lastSend = now;
    counter++;

    HelloPacket pkt;
    pkt.magic = HELLO_MAGIC;
    pkt.counter = counter;
    esp_now_send(BROADCAST_MAC, (uint8_t*)&pkt, sizeof(pkt));

    digitalWrite(LED_BUILTIN, LOW);  // flash on
    ledOn = true;
    ledOnAt = now;
  }

  if (ledOn && now - ledOnAt >= LED_FLASH_MS) {
    digitalWrite(LED_BUILTIN, HIGH);
    ledOn = false;
  }

  if (now - lastStatus >= STATUS_INTERVAL_MS) {
    lastStatus = now;
    Serial.print("# sent ");
    Serial.print(counter);
    Serial.print("  (radio ok ");
    Serial.print(sendOk);
    Serial.print(", failed ");
    Serial.print(sendFail);
    Serial.println(")");
  }
}
