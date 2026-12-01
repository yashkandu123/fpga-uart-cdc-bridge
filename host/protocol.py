"""Frame format and a reference model of the device. Matches rtl/command_processor.vhd.

request : A5 cmd addr data_hi data_lo crc
response: 5A status addr data_hi data_lo crc
"""

from __future__ import annotations

from dataclasses import dataclass

REQUEST_START = 0xA5
RESPONSE_START = 0x5A
WRITE = 0x57
READ = 0x52
OK, BAD_CRC, BAD_COMMAND, BAD_ADDRESS, READ_ONLY = range(5)
STATUS_NAMES = ("ok", "crc error", "unknown command", "unknown address", "read only")
DEVICE_ID = 0xCDC1
REGISTERS = {"id": 0, "scratch": 1, "leds": 2, "good_frames": 3, "errors": 4, "io_flags": 5}


def crc8(data: bytes) -> int:
    """CRC-8, polynomial 0x07, initial value 0."""
    crc = 0
    for byte in data:
        crc ^= byte
        for _ in range(8):
            crc = ((crc << 1) ^ 0x07 if crc & 0x80 else crc << 1) & 0xFF
    return crc


def request(command: int, address: int, value: int = 0) -> bytes:
    body = bytes([command, address, value >> 8, value & 0xFF])
    return bytes([REQUEST_START]) + body + bytes([crc8(body)])


@dataclass(frozen=True)
class Response:
    status: int
    address: int
    value: int


def parse_response(frame: bytes) -> Response:
    if len(frame) != 6 or frame[0] != RESPONSE_START:
        raise ValueError(f"not a response frame: {frame.hex(' ')}")
    if crc8(frame[1:5]) != frame[5]:
        raise ValueError(f"response checksum wrong: {frame.hex(' ')}")
    return Response(frame[1], frame[2], frame[3] << 8 | frame[4])


class Device:
    """What the hardware should answer to a complete request frame."""

    def __init__(self) -> None:
        self.scratch = 0
        self.leds = 0
        self.good = 0
        self.errors = 0
        self.flags = 0

    def timeout(self) -> None:
        self.errors = (self.errors + 1) & 0xFFFF

    def handle(self, frame: bytes) -> bytes:
        assert len(frame) == 6 and frame[0] == REQUEST_START
        command, address, value = frame[1], frame[2], frame[3] << 8 | frame[4]
        registers = [DEVICE_ID, self.scratch, self.leds, self.good, self.errors, self.flags]
        answer = registers[address] if address < len(registers) else 0
        if crc8(frame[1:5]) != frame[5]:
            status = BAD_CRC
            self.errors = (self.errors + 1) & 0xFFFF
        else:
            self.good = (self.good + 1) & 0xFFFF
            if command not in (READ, WRITE):
                status = BAD_COMMAND
            elif address >= len(registers):
                status = BAD_ADDRESS
            elif command == READ:
                status = OK
            elif address == REGISTERS["scratch"]:
                status, self.scratch = OK, value
                answer = value
            elif address == REGISTERS["leds"]:
                status, self.leds = OK, value & 0xFF
                answer = self.leds
            else:
                status = READ_ONLY
        if status != OK:
            answer = 0
        body = bytes([status, address, answer >> 8, answer & 0xFF])
        return bytes([RESPONSE_START]) + body + bytes([crc8(body)])
