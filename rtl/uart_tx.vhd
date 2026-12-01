-- UART transmitter, 8N1. A byte is accepted when valid and ready are both high.
library ieee;
use ieee.std_logic_1164.all;

entity uart_tx is
  generic (CLKS_PER_BIT : positive range 8 to 65535 := 434);
  port (
    clk   : in  std_logic;
    rst   : in  std_logic;
    data  : in  std_logic_vector(7 downto 0);
    valid : in  std_logic;
    ready : out std_logic;
    txd   : out std_logic
  );
end entity;

architecture rtl of uart_tx is
  signal shift : std_logic_vector(9 downto 0) := (others => '1');
  signal busy  : std_logic := '0';
  signal count : natural range 0 to CLKS_PER_BIT - 1 := 0;
  signal index : natural range 0 to 9 := 0;
begin
  ready <= not busy;
  txd   <= shift(0);

  process (clk)
  begin
    if rising_edge(clk) then
      if rst = '1' then
        shift <= (others => '1');
        busy  <= '0';
      elsif busy = '0' then
        count <= 0;
        index <= 0;
        if valid = '1' then
          shift <= '1' & data & '0';      -- stop, data (LSB first), start
          busy  <= '1';
        end if;
      elsif count = CLKS_PER_BIT - 1 then
        count <= 0;
        shift <= '1' & shift(9 downto 1);
        if index = 9 then
          busy <= '0';
        else
          index <= index + 1;
        end if;
      else
        count <= count + 1;
      end if;
    end if;
  end process;
end architecture;
