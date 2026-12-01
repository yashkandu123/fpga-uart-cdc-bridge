-- Declaration only, so that GHDL can check the board top level. Quartus uses its own.
library ieee;
use ieee.std_logic_1164.all;

package altera_mf_components is
  component altpll
    generic (
      clk0_multiply_by, clk0_divide_by, inclk0_input_frequency, width_clock : natural := 1;
      compensate_clock, intended_device_family, operation_mode : string := "";
      port_clk0, port_locked : string := ""
    );
    port (
      inclk  : in  std_logic_vector(1 downto 0);
      clk    : out std_logic_vector(width_clock - 1 downto 0);
      locked : out std_logic
    );
  end component;
end package;
