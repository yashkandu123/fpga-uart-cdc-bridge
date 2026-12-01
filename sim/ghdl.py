"""Compile and run the testbenches with GHDL."""

from __future__ import annotations

import subprocess
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
RTL = [ROOT / "rtl" / name for name in (
    "protocol_pkg.vhd", "synchroniser.vhd", "reset_sync.vhd", "async_fifo.vhd", "uart_rx.vhd",
    "uart_tx.vhd", "command_processor.vhd", "uart_bridge.vhd")]
SKEWED = ROOT / "tb" / "synchroniser_skew.vhd"


def sources(testbench: str, skew: bool = False, replace: dict[str, Path] | None = None) -> list[Path]:
    """Design files and one testbench. ``replace`` maps a file name to another file."""
    replace = dict(replace or {})
    if skew:
        replace.setdefault("synchroniser.vhd", SKEWED)
    return [replace.get(p.name, p) for p in RTL] + [ROOT / "tb" / f"{testbench}.vhd"]


def run(work: Path, testbench: str, generics: dict | None = None, skew: bool = False,
        replace: dict[str, Path] | None = None) -> subprocess.CompletedProcess:
    work.mkdir(parents=True, exist_ok=True)
    options = ["--std=08", f"--workdir={work}"]
    files = [str(p) for p in sources(testbench, skew, replace)]
    done = subprocess.run(["ghdl", "-a", *options, *files], cwd=work, capture_output=True, text=True)
    if done.returncode:
        raise RuntimeError(done.stdout + done.stderr)
    flags = [f"-g{key}={str(value).lower() if isinstance(value, bool) else value}"
             for key, value in (generics or {}).items()]
    return subprocess.run(["ghdl", "--elab-run", *options, testbench, *flags], cwd=work,
                          capture_output=True, text=True, timeout=900)


def passed(done: subprocess.CompletedProcess) -> bool:
    return done.returncode == 0 and "PASS:" in done.stdout + done.stderr
