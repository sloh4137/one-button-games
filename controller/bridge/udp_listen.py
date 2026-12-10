"""udp_listen.py: a stand-in for Godot. Prints what bridge.py sends over UDP.

Run it in one terminal and the bridge in another:
    py udp_listen.py                   # button changes + a status line each second
    py udp_listen.py --all             # every message, exactly as received
    py bridge.py --fake 5              # (other terminal) or the real receiver

Like Godot's ButtonHub it maps pods to player slots, slot = (pod - 1) * 4 + bit,
and it checks the bridge's work: a repeated or older seq reaching here means
the bridge's de-duplication is broken.
"""

from __future__ import annotations

import argparse
import json
import socket
import sys
import time

POD_TIMEOUT_S = 0.25  # the same safety rule Godot uses


def slots_held(pod: int, buttons: int) -> list[int]:
    return [(pod - 1) * 4 + bit for bit in range(4) if buttons & (1 << bit)]


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description="Print the UDP messages bridge.py sends to Godot.")
    parser.add_argument("--host", default="127.0.0.1")
    parser.add_argument("--port", type=int, default=4242)
    parser.add_argument("--all", action="store_true", help="print every message, including heartbeats")
    args = parser.parse_args(argv)
    try:
        sys.stdout.reconfigure(encoding="utf-8", errors="replace")
    except (AttributeError, ValueError):
        pass

    sock = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    try:
        sock.bind((args.host, args.port))
    except OSError as e:
        print(f"Couldn't listen on {args.host}:{args.port}: {e}")
        print("Is Godot (or another udp_listen.py) already using that port?")
        return 1
    sock.settimeout(0.1)
    print(f"Listening on {args.host}:{args.port}. Start bridge.py. Ctrl+C to quit.")

    buttons: dict[int, int] = {}    # pod -> last buttons
    last_seq: dict[int, int] = {}
    last_seen: dict[int, float] = {}
    timed_out: set[int] = set()
    counts = {"pod": 0, "status": 0, "bad": 0, "repeats": 0}
    last_status = None
    start = time.monotonic()
    next_summary = start + 1.0

    try:
        while True:
            try:
                data, _ = sock.recvfrom(2048)
            except socket.timeout:
                data = None
            except ConnectionResetError:  # Windows quirk on UDP sockets; harmless
                data = None
            now = time.monotonic()

            if data is not None:
                if args.all:
                    print(data.decode("utf-8", "replace"))
                try:
                    msg = json.loads(data)
                    kind = msg["t"]
                except (ValueError, KeyError, TypeError):
                    counts["bad"] += 1
                    print(f"!! not a bridge message: {data[:80]!r}")
                    kind = None

                if kind == "pod":
                    counts["pod"] += 1
                    pod, seq, bits = msg["pod"], msg["seq"], msg["buttons"]
                    if pod in last_seq and ((seq - last_seq[pod]) & 0xFFFF) == 0:
                        counts["repeats"] += 1
                        print(f"!! pod {pod} seq {seq} arrived twice (bridge should drop repeats)")
                    last_seq[pod] = seq
                    last_seen[pod] = now
                    if pod in timed_out:
                        timed_out.discard(pod)
                        print(f"   pod {pod} is back")
                    if not args.all and buttons.get(pod) != bits:
                        held = slots_held(pod, bits)
                        print(f"{now - start:8.3f}s  pod {pod}  buttons={bits:<2} seq={seq:<5}  "
                              f"slots held: {held if held else '-'}")
                    buttons[pod] = bits
                elif kind == "status":
                    counts["status"] += 1
                    last_status = msg

            # Godot's safety rule: a silent pod's buttons are released.
            for pod, seen in last_seen.items():
                if pod not in timed_out and now - seen >= POD_TIMEOUT_S:
                    timed_out.add(pod)
                    if not args.all:
                        print(f"   pod {pod} silent for {POD_TIMEOUT_S * 1000:.0f} ms: Godot would release slots "
                              f"{(pod - 1) * 4}-{(pod - 1) * 4 + 3}")
                    buttons[pod] = 0

            if not args.all and now >= next_summary:
                next_summary = now + 1.0
                if last_status is not None:
                    pods = last_status.get("pods", {})
                    pod_text = "  ".join(f"{p}:{v['age_ms']}ms/{100 * v['loss']:.1f}%" for p, v in pods.items())
                    print(f"   [status] receiver_ok={last_status.get('receiver_ok')}  "
                          f"{counts['pod']} pod msgs/s  pods {pod_text or '-'}")
                    last_status = None
                counts["pod"] = 0
    except KeyboardInterrupt:
        print(f"\nBye. Repeats seen: {counts['repeats']}, bad messages: {counts['bad']}.")
        return 0
    finally:
        sock.close()


if __name__ == "__main__":
    sys.exit(main())
