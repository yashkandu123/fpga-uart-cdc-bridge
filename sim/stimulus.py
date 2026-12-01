"""Random test scripts for tb_bridge, with expected responses from the reference model."""

from __future__ import annotations

import random

from host import protocol

GAP_BITS = 0xF0  # longer than the frame timeout used in simulation (125 bit times at most)


def _line(command: str, data: bytes) -> str:
    return f"{command} {data.hex(' ')}"


def random_request(rng: random.Random) -> tuple[str, bytes]:
    kind = rng.choices(["write", "read", "bad_crc", "bad_command", "bad_address", "read_only"],
                       weights=[30, 35, 10, 8, 8, 9])[0]
    value = rng.randrange(0x10000)
    if kind == "write":
        frame = protocol.request(protocol.WRITE, rng.choice([1, 2]), value)
    elif kind == "read":
        frame = protocol.request(protocol.READ, rng.randrange(6))
    elif kind == "bad_crc":
        frame = bytearray(protocol.request(rng.choice([protocol.READ, protocol.WRITE]), 1, value))
        frame[rng.randrange(1, 6)] ^= 1 << rng.randrange(8)
        frame = bytes(frame)
    elif kind == "bad_command":
        command = rng.choice([c for c in range(256) if c not in (protocol.READ, protocol.WRITE)])
        frame = protocol.request(command, rng.randrange(6), value)
    elif kind == "bad_address":
        frame = protocol.request(rng.choice([protocol.READ, protocol.WRITE]), rng.randrange(6, 256), value)
    else:
        frame = protocol.request(protocol.WRITE, rng.choice([0, 3, 4, 5]), value)
    return kind, frame


def script(seed: int, frames: int = 150) -> tuple[str, dict[str, int]]:
    """Script text and how often each kind of traffic occurs."""
    rng = random.Random(seed)
    device = protocol.Device()
    lines: list[str] = []
    seen: dict[str, int] = {}

    def count(kind: str) -> None:
        seen[kind] = seen.get(kind, 0) + 1

    # every register and a known write first
    for frame in [protocol.request(protocol.WRITE, 2, 0x00A5), protocol.request(protocol.READ, 0)]:
        lines += [_line("T", frame), _line("E", device.handle(frame))]
    lines.append(f"L {device.leds:02x}")

    for _ in range(frames):
        extra = rng.random()
        if extra < 0.06:  # incomplete frame, dropped after the timeout
            part = protocol.request(protocol.WRITE, 1, 0xFFFF)[: rng.randrange(1, 6)]
            lines += [_line("T", part), f"G {GAP_BITS:02x}"]
            device.timeout()
            count("truncated")
        elif extra < 0.12:  # noise between frames is ignored
            noise = bytes(rng.choice([b for b in range(256) if b != protocol.REQUEST_START])
                          for _ in range(rng.randrange(1, 5)))
            lines.append(_line("T", noise))
            count("noise")
        elif extra < 0.20:  # several requests without waiting for the answers
            answers = []
            for _ in range(rng.randrange(3, 9)):
                _, frame = random_request(rng)
                lines.append(_line("T", frame))
                answers.append(device.handle(frame))
            lines += [_line("E", answer) for answer in answers]
            lines.append(f"L {device.leds:02x}")
            count("burst")
        else:
            kind, frame = random_request(rng)
            lines += [_line("T", frame), _line("E", device.handle(frame)), f"L {device.leds:02x}"]
            count(kind)
    return "\n".join(lines) + "\n", seen
