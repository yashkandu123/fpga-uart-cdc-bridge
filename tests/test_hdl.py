import shutil
import subprocess

import pytest

from sim import ghdl, stimulus

pytestmark = pytest.mark.skipif(shutil.which("ghdl") is None, reason="GHDL not installed")


def check(done):
    assert ghdl.passed(done), (done.stdout + done.stderr)[-1500:]


@pytest.mark.parametrize("skew", [False, True], ids=["no-delays", "bit-skew"])
@pytest.mark.parametrize("write_ps, read_ps", [(7000, 19300), (23100, 8000), (10000, 10010), (12000, 12000)])
@pytest.mark.parametrize("address_bits", [2, 4])
def test_fifo(tmp_path, skew, write_ps, read_ps, address_bits):
    check(ghdl.run(tmp_path, "tb_async_fifo",
                   {"WR_PS": write_ps, "RD_PS": read_ps, "ADDR_BITS": address_bits, "WORDS": 8000},
                   skew=skew))


@pytest.mark.parametrize("error_per_mille", [-25, 0, 25])
def test_uart_with_baud_rate_error(tmp_path, error_per_mille):
    check(ghdl.run(tmp_path, "tb_uart", {"ERROR_PPT": error_per_mille}))


@pytest.mark.parametrize("seed, io_ps, core_ps, skew", [
    (1, 20000, 12500, False), (2, 20000, 12500, True), (3, 20000, 31000, True), (4, 20000, 8100, True),
])
def test_bridge_against_reference_model(tmp_path, seed, io_ps, core_ps, skew):
    text, seen = stimulus.script(seed)
    assert {"write", "read", "bad_crc", "bad_command", "bad_address", "read_only",
            "truncated", "noise", "burst"} <= set(seen)
    script = tmp_path / "script.txt"
    script.write_text(text, encoding="ascii")
    check(ghdl.run(tmp_path, "tb_bridge", {"SCRIPT": script, "IO_PS": io_ps, "CORE_PS": core_ps},
                   skew=skew))


def mutate(tmp_path, name, changes):
    """Copy of rtl/<name> with each (original, replacement, count) applied."""
    text = (ghdl.ROOT / "rtl" / name).read_text(encoding="utf-8")
    for original, replacement, count in changes:
        assert text.count(original) == count, original
        text = text.replace(original, replacement)
    target = tmp_path / name
    target.write_text(text, encoding="utf-8")
    return {name: target}


# Each entry plants one bug: (file, change, testbench, generics, expected complaint)
MUTANTS = {
    "full flag compares the wrong bits": (
        "async_fifo.vhd",
        ("(not rgray_wr(ADDR_BITS downto ADDR_BITS - 1)) & rgray_wr(ADDR_BITS - 2 downto 0)",
         "(not rgray_wr(ADDR_BITS)) & rgray_wr(ADDR_BITS - 1 downto 0)"),
        "tb_async_fifo", {}, "overfilled"),
    "empty flag compares binary with Gray": (
        "async_fifo.vhd", ("if next_gray = wgray_rd then", "if next_bin = unsigned(wgray_rd) then"),
        "tb_async_fifo", {}, "data"),
    "receiver samples far too early": (
        "uart_rx.vhd", ("if count = CLKS_PER_BIT / 2 - 2 then", "if count = 1 then"),
        "tb_uart", {"ERROR_PPT": 25}, "received wrongly"),
    "stop bit not checked": (
        "uart_rx.vhd", ("if line_s(0) = '1' then\n                valid",
                        "if line_s(0) /= 'U' then\n                valid"),
        "tb_uart", {}, "bad stop bit accepted"),
    "request checksum ignored": (
        "command_processor.vhd", ("if frame(4) /= crc then", "if false then"),
        "tb_bridge", {}, "response"),
    "incomplete frames never dropped": (
        "command_processor.vhd",
        ("              bad   <= bad + 1;\n              state <= SYNC;\n",
         "              idle  <= 0;\n"),
        "tb_bridge", {}, "response"),
    "read-only registers report success": (
        "command_processor.vhd", ("status := STATUS_READ_ONLY;", "status := STATUS_OK;"),
        "tb_bridge", {}, "response byte"),
}


@pytest.mark.parametrize("name", list(MUTANTS))
def test_testbench_catches_planted_bug(tmp_path, name):
    target, (original, replacement), testbench, generics, complaint = MUTANTS[name]
    if testbench == "tb_bridge":
        script = tmp_path / "script.txt"
        script.write_text(stimulus.script(1)[0], encoding="ascii")
        generics = {**generics, "SCRIPT": script}
    done = ghdl.run(tmp_path / "work", testbench, generics,
                    replace=mutate(tmp_path, target, [(original, replacement, 1)]))
    output = done.stdout + done.stderr
    assert done.returncode != 0 and complaint in output, output[-1500:]


BINARY_POINTERS = [
    ("next_gray := std_logic_vector(next_bin xor shift_right(next_bin, 1));",
     "next_gray := std_logic_vector(next_bin);", 2),
    ("(not rgray_wr(ADDR_BITS downto ADDR_BITS - 1)) & rgray_wr(ADDR_BITS - 2 downto 0)",
     "(not rgray_wr(ADDR_BITS)) & rgray_wr(ADDR_BITS - 1 downto 0)", 1),
]


@pytest.mark.parametrize("skew", [False, True], ids=["no-delays", "bit-skew"])
def test_binary_pointers_pass_without_delays_and_fail_with_skew(tmp_path, skew):
    """Passing binary pointers between clocks is a real CDC bug. With the one-bit-change check
    switched off, delay-free simulation passes it. The skew model shows it when the reading
    clock is fast enough to sample a half-arrived value more than once."""
    done = ghdl.run(tmp_path / "work", "tb_async_fifo",
                    {"CHECK_GRAY": False, "NEED_FULL": False, "WR_PS": 23100, "RD_PS": 2500}, skew=skew,
                    replace=mutate(tmp_path, "async_fifo.vhd", BINARY_POINTERS))
    assert ghdl.passed(done) is (not skew), (done.stdout + done.stderr)[-1500:]


def test_gray_pointers_tolerate_the_same_skew(tmp_path):
    check(ghdl.run(tmp_path, "tb_async_fifo",
                   {"NEED_FULL": False, "WR_PS": 23100, "RD_PS": 2500}, skew=True))


def test_one_bit_change_check_also_catches_binary_pointers(tmp_path):
    done = ghdl.run(tmp_path / "work", "tb_async_fifo",
                    replace=mutate(tmp_path, "async_fifo.vhd", BINARY_POINTERS))
    assert done.returncode != 0 and "changed more than one bit" in done.stdout + done.stderr


def test_design_is_synthesisable(tmp_path):
    done = subprocess.run(["ghdl", "--synth", "--std=08", f"--workdir={tmp_path}",
                           *map(str, ghdl.RTL), "-e", "uart_bridge"],
                          cwd=tmp_path, capture_output=True, text=True)
    assert done.returncode == 0, done.stderr
    assert "found RAM" in done.stderr


def test_board_top_level_analyses_against_the_pll_declaration(tmp_path):
    """Checks VHDL syntax and port widths only. This is not a Quartus compile."""
    options = ["--std=08", f"--workdir={tmp_path}", f"-P{tmp_path}"]
    commands = [
        ["ghdl", "-a", *options, "--work=altera_mf", str(ghdl.ROOT / "tb" / "altera_mf_stub.vhd")],
        ["ghdl", "-a", *options, *map(str, ghdl.RTL),
         str(ghdl.ROOT / "fpga" / "de0_nano" / "top_de0_nano.vhd")],
    ]
    for command in commands:
        done = subprocess.run(command, cwd=tmp_path, capture_output=True, text=True)
        assert done.returncode == 0, done.stderr
