-- Two-stage synchroniser. For a vector, the source must change at most one bit at a time
-- (Gray code) or the bits must be independent of each other.
library ieee;
use ieee.std_logic_1164.all;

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
  signal meta, stable : std_logic_vector(WIDTH - 1 downto 0) := (others => INIT);
  attribute altera_attribute : string;
  attribute altera_attribute of meta : signal is
    "-name SYNCHRONIZER_IDENTIFICATION FORCED_IF_ASYNCHRONOUS";
  attribute preserve : boolean;
  attribute preserve of meta   : signal is true;
  attribute preserve of stable : signal is true;
begin
  process (clk)
  begin
    if rising_edge(clk) then
      if rst = '1' then
        meta   <= (others => INIT);
        stable <= (others => INIT);
      else
        meta   <= d;
        stable <= meta;
      end if;
    end if;
  end process;
  q <= stable;
end architecture;
