import pytest

from host import __main__ as cli
from host import protocol


class FakePort:
    """A serial port with the reference model behind it."""

    def __init__(self, corrupt=False, silent=False):
        self.device, self.answer = protocol.Device(), b""
        self.corrupt, self.silent = corrupt, silent

    def write(self, frame):
        self.answer = self.device.handle(frame)
        if self.corrupt:
            self.answer = self.answer[:-1] + bytes([self.answer[-1] ^ 1])

    def read(self, count):
        return b"" if self.silent else self.answer[:count]


def test_crc_matches_the_published_check_value():
    assert protocol.crc8(b"123456789") == 0xF4  # CRC-8, polynomial 0x07, initial value 0


def test_write_and_read_back():
    port = FakePort()
    assert cli.transfer(port, protocol.WRITE, 1, 0x1234).status == protocol.OK
    assert cli.transfer(port, protocol.READ, 1).value == 0x1234


def test_device_identifier():
    assert cli.transfer(FakePort(), protocol.READ, 0).value == protocol.DEVICE_ID


def test_corrupted_response_is_rejected():
    with pytest.raises(ValueError):
        cli.transfer(FakePort(corrupt=True), protocol.READ, 0)


def test_missing_response_times_out():
    with pytest.raises(TimeoutError):
        cli.transfer(FakePort(silent=True), protocol.READ, 0)
