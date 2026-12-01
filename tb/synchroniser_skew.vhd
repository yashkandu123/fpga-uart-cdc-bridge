-- Simulation-only replacement for rtl/synchroniser.vhd. Zero-delay RTL simulation cannot
-- show what skew between the bits of a bus does to a clock domain crossing. Here every
-- change of every bit reaches the first flip-flop after its own random delay of up to SKEW.
-- A Gray-coded pointer tolerates this while SKEW is shorter than the source clock period.
-- Metastability itself is not modelled.
library ieee;
use ieee.std_logic_1164.all;
use ieee.math_real.all;

entity synchroniser is
  generic (WIDTH : positive := 1; INIT : std_logic := '0');
  port (
    clk : in  std_logic;
    rst : in  std_logic;
    d   : in  std_logic_vector(WIDTH - 1 downto 0);
    q   : out std_logic_vector(WIDTH - 1 downto 0)
  );
end entity;

architecture rtl of synchroniser is
  constant SKEW : time := 6 ns;
  signal arrived, meta, stable : std_logic_vector(WIDTH - 1 downto 0) := (others => INIT);
begin
  bits : for i in 0 to WIDTH - 1 generate
    wire : process (d(i))
      variable seed1  : positive := 17 + 101 * i + WIDTH;
      variable seed2  : positive := 4711 + i;
      variable random : real;
    begin
      uniform(seed1, seed2, random);
      arrived(i) <= transport d(i) after random * SKEW;
    end process;
  end generate;

  process (clk)
  begin
    if rising_edge(clk) then
      if rst = '1' then
        meta   <= (others => INIT);
        stable <= (others => INIT);
      else
        meta   <= arrived;
        stable <= meta;
      end if;
    end if;
  end process;
  q <= stable;
end architecture;
