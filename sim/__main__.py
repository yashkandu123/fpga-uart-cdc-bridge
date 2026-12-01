"""python -m sim: run every testbench once and print a summary."""

from __future__ import annotations

import sys
import tempfile
from pathlib import Path

from . import ghdl, stimulus


def main() -> int:
    failures = 0
    with tempfile.TemporaryDirectory() as folder:
        work = Path(folder)
        text, seen = stimulus.script(seed=1)
        (work / "script.txt").write_text(text, encoding="ascii")
        runs = []
        for skew in (False, True):
            model = "bit skew" if skew else "no delays"
            runs += [
                (f"FIFO, fast write, {model}", "tb_async_fifo", {"WR_PS": 7000, "RD_PS": 19300}, skew),
                (f"FIFO, fast read, {model}", "tb_async_fifo", {"WR_PS": 23100, "RD_PS": 8000}, skew),
                (f"bridge, {model}", "tb_bridge", {"SCRIPT": work / "script.txt"}, skew),
            ]
        runs.append(("UART", "tb_uart", {}, False))
        for index, (name, testbench, generics, skew) in enumerate(runs):
            done = ghdl.run(work / str(index), testbench, generics, skew=skew)
            ok = ghdl.passed(done)
            failures += not ok
            message = next((line for line in (done.stdout + done.stderr).splitlines()
                            if "PASS:" in line), (done.stdout + done.stderr)[-500:])
            print(f"{'ok  ' if ok else 'FAIL'} {name:32s} {message.split('PASS:')[-1].strip()}")
        print("bridge traffic:", ", ".join(f"{k} {v}" for k, v in sorted(seen.items())))
    return 1 if failures else 0


if __name__ == "__main__":
    sys.exit(main())
