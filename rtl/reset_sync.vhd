-- Reset that asserts without a clock and releases synchronously.
library ieee;
use ieee.std_logic_1164.all;

entity reset_sync is
  port (clk : in std_logic; arst : in std_logic; rst : out std_logic);
end entity;

architecture rtl of reset_sync is
  signal chain : std_logic_vector(1 downto 0) := "11";
begin
  process (clk, arst)
  begin
    if arst = '1' then
      chain <= "11";
    elsif rising_edge(clk) then
      chain <= chain(0) & '0';
    end if;
  end process;
  rst <= chain(1);
end architecture;
