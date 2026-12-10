// hello_board.ino — Milestone 1 (see plans/controller-plan.md)
//
// What it does:
//   1. Blinks the onboard LED once per second, so you can see the board is alive.
//   2. Prints the board's MAC address over USB every second.
//
// How to use:
//   - Board:  Tools -> Board -> esp8266 -> "LOLIN(WEMOS) D1 R2 & mini"
//   - Port:   Tools -> Port -> COMx (Windows) or /dev/cu.usbserial-* (Mac)
//   - Upload, then open Tools -> Serial Monitor and set it to 115200 baud.
//   - Copy the MAC address into controller/boards.md next to the board's sticker (B1-B6).
//
// A few lines of garbage when the board starts are normal: the ESP8266 prints
// boot messages at a different speed (74880 baud). Ignore them.

#include <ESP8266WiFi.h>

const unsigned long BLINK_INTERVAL_MS = 500;   // LED on 0.5 s, off 0.5 s
const unsigned long PRINT_INTERVAL_MS = 1000;  // print the MAC once per second

unsigned long lastBlink = 0;
unsigned long lastPrint = 0;
bool ledOn = false;

void setup() {
  Serial.begin(115200);

  // The onboard LED is on pin D4 (LED_BUILTIN). It is wired "backwards":
  // writing LOW turns it ON and HIGH turns it OFF.
  pinMode(LED_BUILTIN, OUTPUT);
  digitalWrite(LED_BUILTIN, HIGH);  // start with the LED off

  // Station mode is the mode ESP-NOW uses later, so this is the MAC that
  // the pods and receiver will actually use on the radio.
  WiFi.mode(WIFI_STA);
  WiFi.disconnect();

  Serial.println();
  Serial.println("# hello_board ready");
}

void loop() {
  unsigned long now = millis();

  // Blink without delay(), so the board never "freezes" between prints.
  if (now - lastBlink >= BLINK_INTERVAL_MS) {
    lastBlink = now;
    ledOn = !ledOn;
    digitalWrite(LED_BUILTIN, ledOn ? LOW : HIGH);
  }

  if (now - lastPrint >= PRINT_INTERVAL_MS) {
    lastPrint = now;
    Serial.print("# MAC ");
    Serial.print(WiFi.macAddress());   // e.g. 48:3F:DA:12:34:56
    Serial.print("  uptime ");
    Serial.print(now / 1000);
    Serial.println(" s");
  }
}
