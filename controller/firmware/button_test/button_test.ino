// button_test.ino — Milestone 2 (see plans/controller-plan.md)
//
// What it does:
//   Reads the 4 buttons on D1, D2, D5, D6 and prints "D5 pressed" /
//   "D5 released" over USB each time one changes. Bounce is filtered out,
//   so each push should print exactly one "pressed" and one "released".
//   The onboard LED lights while any button is held.
//
// Wiring (plans/controller-plan.md, Section 2):
//   Each button: one leg to its pin (D1, D2, D5 or D6), the diagonal leg to G (GND).
//   No resistors. Never wire 5V or 3V3 to anything.
//
// How to use:
//   - Board:  Tools -> Board -> esp8266 -> "LOLIN(WEMOS) D1 R2 & mini"
//   - Upload, then open Tools -> Serial Monitor at 115200 baud.
//   - Push each button once, then hold all 4 at once.
//
// A few lines of garbage when the board starts are normal (boot messages at 74880 baud).

#include <ESP8266WiFi.h>

const int NUM_BUTTONS = 4;
// This order is the bit order of the radio packet later (bit 0 = D1 ... bit 3 = D6).
const uint8_t BUTTON_PINS[NUM_BUTTONS]  = { D1, D2, D5, D6 };
const char*   BUTTON_NAMES[NUM_BUTTONS] = { "D1", "D2", "D5", "D6" };

// A pin must read the same for this long before its change counts.
const unsigned long DEBOUNCE_MS = 5;
const unsigned long STATUS_INTERVAL_MS = 5000;  // "still alive" line

// Per button:
bool          stablePressed[NUM_BUTTONS];   // the debounced state we report
bool          lastRawPressed[NUM_BUTTONS];  // what the pin read last time
unsigned long rawChangedAt[NUM_BUTTONS];    // when the raw reading last changed

unsigned long lastStatus = 0;
unsigned long changeCount = 0;

// Pull-up wiring: not pressed = HIGH, pressed = LOW.
bool readPressed(int i) {
  return digitalRead(BUTTON_PINS[i]) == LOW;
}

// Bitmask of held buttons: bit 0 = D1, bit 1 = D2, bit 2 = D5, bit 3 = D6.
uint8_t buttonBits() {
  uint8_t bits = 0;
  for (int i = 0; i < NUM_BUTTONS; i++) {
    if (stablePressed[i]) bits |= (1 << i);
  }
  return bits;
}

void printHeld() {
  Serial.print("#   held: ");
  bool any = false;
  for (int i = 0; i < NUM_BUTTONS; i++) {
    if (stablePressed[i]) {
      Serial.print(BUTTON_NAMES[i]);
      Serial.print(' ');
      any = true;
    }
  }
  if (!any) Serial.print("(none) ");
  Serial.print(" bits=");
  Serial.println(buttonBits());
}

void setup() {
  Serial.begin(115200);

  // The radio isn't needed for this test; switch it off.
  WiFi.mode(WIFI_OFF);

  pinMode(LED_BUILTIN, OUTPUT);
  digitalWrite(LED_BUILTIN, HIGH);  // LED off (wired backwards: LOW = on)

  for (int i = 0; i < NUM_BUTTONS; i++) {
    pinMode(BUTTON_PINS[i], INPUT_PULLUP);
  }
  delay(10);  // let the pull-ups settle before the first read

  unsigned long now = millis();
  for (int i = 0; i < NUM_BUTTONS; i++) {
    bool p = readPressed(i);
    stablePressed[i] = p;
    lastRawPressed[i] = p;
    rawChangedAt[i] = now;
  }

  Serial.println();
  Serial.println("# button_test ready: push D1, D2, D5, D6");
  for (int i = 0; i < NUM_BUTTONS; i++) {
    if (stablePressed[i]) {
      Serial.print("# warning: ");
      Serial.print(BUTTON_NAMES[i]);
      Serial.println(" reads pressed at startup (held down, or wired straight to GND?)");
    }
  }
}

void loop() {
  unsigned long now = millis();

  for (int i = 0; i < NUM_BUTTONS; i++) {
    bool raw = readPressed(i);

    // Any flicker restarts this button's debounce timer.
    if (raw != lastRawPressed[i]) {
      lastRawPressed[i] = raw;
      rawChangedAt[i] = now;
    }

    // Steady for DEBOUNCE_MS and different from what we reported: a real change.
    if (raw != stablePressed[i] && now - rawChangedAt[i] >= DEBOUNCE_MS) {
      stablePressed[i] = raw;
      changeCount++;

      Serial.print(BUTTON_NAMES[i]);
      Serial.println(raw ? " pressed" : " released");
      printHeld();
    }
  }

  // LED on while any button is held: a quick check without the Serial Monitor.
  digitalWrite(LED_BUILTIN, buttonBits() ? LOW : HIGH);

  if (now - lastStatus >= STATUS_INTERVAL_MS) {
    lastStatus = now;
    Serial.print("# alive, uptime ");
    Serial.print(now / 1000);
    Serial.print(" s, changes ");
    Serial.println(changeCount);
  }
}
