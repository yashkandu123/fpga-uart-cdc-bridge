-- Terasic DE0-Nano (EP4CE22F17C6). UART on 3.3 V pins: GPIO_00 receive, GPIO_01 transmit,
-- 115200 baud. The command processor runs from an 80 MHz PLL output, the UART from the
-- 50 MHz board clock. KEY0 resets. The LEDs show register 2.
library ieee;
use ieee.std_logic_1164.all;

library altera_mf;
use altera_mf.altera_mf_components.all;

entity top_de0_nano is
  port (
    CLOCK_50 : in  std_logic;
    KEY      : in  std_logic_vector(0 downto 0);  -- low when pressed
    GPIO_RXD : in  std_logic;
    GPIO_TXD : out std_logic;
    LED      : out std_logic_vector(7 downto 0)
  );
end entity;

architecture rtl of top_de0_nano is
  signal pll_in    : std_logic_vector(1 downto 0);
  signal pll_clk   : std_logic_vector(4 downto 0);
  signal locked    : std_logic;
  signal arst      : std_logic;
begin
  pll_in <= '0' & CLOCK_50;

  pll : altpll
    generic map (
      clk0_multiply_by       => 8,
      clk0_divide_by         => 5,
      compensate_clock       => "CLK0",
      inclk0_input_frequency => 20000,           -- ps
      intended_device_family => "Cyclone IV E",
      operation_mode         => "NORMAL",
      port_clk0              => "PORT_USED",
      port_locked            => "PORT_USED",
      width_clock            => 5
    )
    port map (inclk => pll_in, clk => pll_clk, locked => locked);

  arst <= not KEY(0) or not locked;

  bridge : entity work.uart_bridge
    generic map (CLKS_PER_BIT => 434, TIMEOUT => 80000, FIFO_BITS => 4)
    port map (io_clk => CLOCK_50, core_clk => pll_clk(0), arst => arst, rxd => GPIO_RXD,
              txd => GPIO_TXD, leds => LED);
end architecture;
