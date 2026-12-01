# UART register bridge with clock domain crossing (VHDL)

A host reads and writes registers in an FPGA over a serial line. The UART runs on one
clock, the command processor on another, and two asynchronous FIFOs carry the bytes
between them. Developed with AI assistance (Claude).

> **Verified in simulation (GHDL).** The DE0-Nano files have not been compiled in Quartus,
> timing-analysed or tried on a board.

```
          I/O clock domain            |          core clock domain
                                      |
 rxd --> uart_rx ----> async FIFO ----+----> command_processor <--> registers
                                      |              |
 txd <-- uart_tx <---- async FIFO <---+--------------+
```

## Protocol

| Direction | Bytes |
|---|---|
| Request | `A5` command (`57` write, `52` read), address, data high, data low, CRC-8 |
| Response | `5A` status, address, data high, data low, CRC-8 |

Status: 0 ok, 1 CRC error, 2 unknown command, 3 unknown address, 4 read only. CRC-8 uses
polynomial `07` over the four bytes after the start byte. An incomplete frame is dropped
after a timeout.

| Address | Register | Access |
|---:|---|---|
| 0 | identifier `CDC1` | read |
| 1 | scratch | read, write |
| 2 | LEDs (low byte) | read, write |
| 3 | frames with correct CRC before this one | read |
| 4 | CRC errors and timeouts | read |
| 5 | bit 0: received byte lost, bit 1: framing error (cleared by reset) | read |

## Verification

| Testbench | What it checks |
|---|---|
| `tb_async_fifo` | Order and completeness under random traffic with several clock ratios, no overfill, full and empty both reached, pointers change one bit at a time |
| `tb_uart` | Reception with a source 2.5 % fast and slow (16 clocks per bit), back-to-back bytes, glitches, framing errors, transmitted waveform |
| `tb_bridge` | The whole bridge over its serial pins against a Python reference model: valid, corrupted, unknown, truncated and back-to-back frames |

The tests also plant bugs in a copy of the design and require the testbenches to fail.

### What delay-free simulation misses

Replacing the Gray pointers by binary ones is a classic clock domain crossing bug. With
the one-bit-change check switched off:

| Synchroniser model | Binary pointers | Gray pointers |
|---|---|---|
| No delays (ordinary RTL simulation) | passes | passes |
| Random delay of up to 6 ns per bit, fast reading clock | **fails**: reads data never written | passes |

The second model is in [`tb/synchroniser_skew.vhd`](tb/synchroniser_skew.vhd). Gray
pointers tolerate the skew while it is shorter than the writing clock's period, which in
hardware has to be enforced by a timing constraint.

## Run it

Needs Python 3.10+ and GHDL (`apt install ghdl-mcode`). Tested on Ubuntu 24.04.

```
pip install -r requirements.txt
python -m sim        # main testbenches with a summary
python -m pytest     # all tests, including planted bugs
```

## DE0-Nano

Open `fpga/de0_nano/top_de0_nano.qpf` in Quartus Prime Lite. Connect a **3.3 V** USB to
serial adapter: adapter TX to GPIO_00, adapter RX to GPIO_01, ground to ground. Then,
with `pip install pyserial`:

```
python -m host --port COM5 read id
python -m host --port COM5 write leds 0x55
```

## Limitations

- Metastability is not modelled in simulation. The two-stage synchronisers follow common
  practice, but no mean time between failures has been calculated.
- The SDC file declares the clocks asynchronous. It does not bound the skew of the Gray
  pointer bits (`set_max_skew` or `set_max_delay`), which a production design should.
- Both resets must be asserted together; resetting one side alone corrupts the FIFOs.
- The protocol has no sequence numbers or retransmission.
- The PLL is the vendor `altpll` block. In simulation the two clocks come from the testbench.
