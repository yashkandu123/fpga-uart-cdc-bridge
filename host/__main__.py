"""Read and write registers over a serial port (needs pyserial).

    python -m host --port COM5 read id
    python -m host --port COM5 write leds 0x55
"""

from __future__ import annotations

import argparse
import sys

from . import protocol


def transfer(port, command: int, address: int, value: int = 0) -> protocol.Response:
    """Send one request and return the checked response. ``port`` needs write() and read()."""
    port.write(protocol.request(command, address, value))
    frame = port.read(6)
    if len(frame) != 6:
        raise TimeoutError(f"expected 6 bytes, received {len(frame)}")
    return protocol.parse_response(frame)


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(prog="python -m host", description=__doc__.splitlines()[0])
    parser.add_argument("--port", required=True)
    parser.add_argument("--baud", type=int, default=115200)
    parser.add_argument("action", choices=["read", "write"])
    parser.add_argument("register", choices=sorted(protocol.REGISTERS))
    parser.add_argument("value", nargs="?", type=lambda text: int(text, 0))
    args = parser.parse_args(argv)
    if args.action == "write" and (args.value is None or not 0 <= args.value <= 0xFFFF):
        parser.error("write needs a value from 0 to 0xFFFF")

    import serial  # imported here so that the tests do not need pyserial

    with serial.Serial(args.port, args.baud, timeout=1.0) as port:
        port.reset_input_buffer()
        command = protocol.READ if args.action == "read" else protocol.WRITE
        reply = transfer(port, command, protocol.REGISTERS[args.register], args.value or 0)
    print(f"{protocol.STATUS_NAMES[reply.status]}: {args.register} = 0x{reply.value:04X}")
    return 0 if reply.status == protocol.OK else 1


if __name__ == "__main__":
    sys.exit(main())
