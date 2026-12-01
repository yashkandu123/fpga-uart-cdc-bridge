-- Drives the complete bridge over its serial pins from a script written by the Python
-- reference model (sim/stimulus.py). Script lines:
--   T <hex bytes>   send these bytes
--   E <hex bytes>   expect exactly these response bytes next
--   G <hex byte>    stay silent for this many bit times
--   L <hex byte>    expect this value on the LEDs
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use std.textio.all;
use std.env.finish;

entity tb_bridge is
  generic (
    IO_PS        : positive := 20000;
    CORE_PS      : positive := 12500;
    CLKS_PER_BIT : positive := 16;
    TIMEOUT      : positive := 2000;
    SCRIPT       : string := "script.txt"
  );
end entity;

architecture sim of tb_bridge is
  constant BIT_TIME : time := CLKS_PER_BIT * IO_PS * 1 ps;
  signal io_clk, core_clk : std_logic := '0';
  signal arst : std_logic := '1';
  signal rxd, txd : std_logic := '1';
  signal leds : std_logic_vector(7 downto 0);

  type store_t is array (0 to 16383) of std_logic_vector(7 downto 0);
  signal store : store_t;
  signal count : natural := 0;
begin
  io_clk   <= not io_clk after (IO_PS / 2) * 1 ps;
  core_clk <= not core_clk after (CORE_PS / 2) * 1 ps;
  arst     <= '1', '0' after 203 ns;

  dut : entity work.uart_bridge
    generic map (CLKS_PER_BIT => CLKS_PER_BIT, TIMEOUT => TIMEOUT, FIFO_BITS => 4)
    port map (io_clk => io_clk, core_clk => core_clk, arst => arst, rxd => rxd, txd => txd,
              leds => leds);

  receive : process
    variable value : std_logic_vector(7 downto 0);
  begin
    wait until falling_edge(txd);
    wait for BIT_TIME / 2;
    for b in 0 to 7 loop
      wait for BIT_TIME;
      value(b) := txd;
    end loop;
    wait for BIT_TIME;
    assert txd = '1' report "stop bit missing" severity failure;
    store(count) <= value;
    count <= count + 1;
  end process;

  run : process
    file source : text open read_mode is SCRIPT;
    variable row     : line;
    variable command : character;
    variable value   : std_logic_vector(7 downto 0);
    variable ok      : boolean;
    variable checked : natural := 0;
    variable number  : natural := 0;
    variable limit   : time;
  begin
    wait for 1 us;
    while not endfile(source) loop
      readline(source, row);
      number := number + 1;
      read(row, command);
      loop
        hread(row, value, ok);
        exit when not ok;
        case command is
          when 'T' =>
            rxd <= '0';
            wait for BIT_TIME;
            for b in 0 to 7 loop
              rxd <= value(b);
              wait for BIT_TIME;
            end loop;
            rxd <= '1';
            wait for BIT_TIME;
          when 'E' =>
            limit := now + 200 * BIT_TIME;
            while count <= checked loop
              wait for BIT_TIME;
              assert now < limit
                report "line " & integer'image(number) & ": response missing" severity failure;
            end loop;
            assert store(checked) = value
              report "line " & integer'image(number) & ": response byte " & to_hstring(store(checked))
                     & ", expected " & to_hstring(value) severity failure;
            checked := checked + 1;
          when 'G' =>
            wait for to_integer(unsigned(value)) * BIT_TIME;
          when 'L' =>
            assert leds = value
              report "line " & integer'image(number) & ": LEDs " & to_hstring(leds) severity failure;
          when others =>
            report "unknown script command" severity failure;
        end case;
      end loop;
    end loop;
    wait for 100 * BIT_TIME;
    assert count = checked report "unexpected extra response bytes" severity failure;
    report "PASS: " & integer'image(checked) & " response bytes" severity note;
    finish;
  end process;

  watchdog : process
  begin
    wait for 500 ms;
    report "timeout" severity failure;
  end process;
end architecture;
