create_clock -name CLOCK_50 -period 20.000 [get_ports {CLOCK_50}]
derive_pll_clocks
derive_clock_uncertainty

# Data crosses between the two domains only through synchronisers and the FIFO memories.
# A bound on the skew of the Gray pointer bits (set_max_skew) would be tighter than this
# blanket exception and is not included.
set_clock_groups -asynchronous \
  -group [get_clocks {CLOCK_50}] \
  -group [get_clocks {*pll1|clk[0]}]

set_false_path -from [get_ports {KEY[*] GPIO_RXD}]
set_false_path -to [get_ports {GPIO_TXD LED[*]}]
