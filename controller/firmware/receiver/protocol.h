// protocol.h — the radio packet between pods and the receiver.
//
// KEEP IDENTICAL COPIES in firmware/pod/ and firmware/receiver/.
// (The Arduino IDE only compiles files inside a sketch's own folder.)
// If you change one, copy it over the other. A test in bridge/ (M6) checks they match.
//
// See plans/controller-plan.md, Section 3.

#pragma once
#include <stdint.h>

// Wi-Fi channel for ESP-NOW: 1, 6 or 11. Pods and receiver MUST match, which is
// why it lives here (one shared file) and not in each board's config.h.
// To change it: edit this line, copy the file to the other folder, reflash everything.
#define WIFI_CHANNEL 1

#define PROTO_MAGIC   0xB7  // anything else is another ESP-NOW device: ignore it
#define PROTO_VERSION 1     // bump if PodPacket changes

// Button bits: bit 0 = D1, bit 1 = D2, bit 2 = D5, bit 3 = D6. 1 = pressed.
// seq counts up for every new packet (change or heartbeat) and wraps at 65535.
// The 3 copies of a change burst share one seq, so the bridge can drop the repeats.
struct __attribute__((packed)) PodPacket {
  uint8_t  magic;    // PROTO_MAGIC
  uint8_t  version;  // PROTO_VERSION
  uint8_t  pod_id;   // 1-8 (10+ reserved for the Uno hub)
  uint8_t  buttons;  // 0-15
  uint16_t seq;      // little-endian (both boards are ESP8266)
};

static_assert(sizeof(PodPacket) == 6, "PodPacket must be 6 bytes");
