-- Receiver against a serial source whose bit time deviates from nominal, framing errors,
-- start-bit glitches, and the transmitter decoded at the nominal bit time.
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use ieee.math_real.all;
use std.env.finish;

entity tb_uart is
  generic (
    CLKS_PER_BIT : positive := 16;
    ERROR_PPT    : integer := 0;        -- bit time error of the source, parts per thousand
    BYTES        : positive := 400
  );
end entity;

architecture sim of tb_uart is
  constant PERIOD : time := 20 ns;
  constant BIT_TIME : time := CLKS_PER_BIT * PERIOD;
  constant SOURCE_BIT : time := (BIT_TIME * (1000 + ERROR_PPT)) / 1000;

  signal clk : std_logic := '0';
  signal rst : std_logic := '1';
  signal line_in : std_logic := '1';
  signal rx_data, tx_data : std_logic_vector(7 downto 0) := (others => '0');
  signal rx_valid, rx_error, tx_valid, tx_ready, tx_line : std_logic := '0';
  signal rx_count, error_count : natural := 0;
  signal last_byte : std_logic_vector(7 downto 0);
  signal rx_done, tx_done : boolean := false;

  type bytes_t is array (0 to BYTES - 1) of std_logic_vector(7 downto 0);
  impure function random_bytes(seed : positive) return bytes_t is
    variable s1 : positive := seed;
    variable s2 : positive := 99;
    variable r  : real;
    variable result : bytes_t;
  begin
    for i in result'range loop
      uniform(s1, s2, r);
      result(i) := std_logic_vector(to_unsigned(integer(floor(r * 256.0)) mod 256, 8));
    end loop;
    return result;
  end function;

  constant TO_RX : bytes_t := random_bytes(5);
  constant TO_TX : bytes_t := random_bytes(6);
begin
  clk <= not clk after PERIOD / 2;
  rst <= '1', '0' after 5 * PERIOD;

  receiver : entity work.uart_rx
    generic map (CLKS_PER_BIT => CLKS_PER_BIT)
    port map (clk => clk, rst => rst, rxd => line_in, data => rx_data, valid => rx_valid,
              frame_error => rx_error);

  transmitter : entity work.uart_tx
    generic map (CLKS_PER_BIT => CLKS_PER_BIT)
    port map (clk => clk, rst => rst, data => tx_data, valid => tx_valid, ready => tx_ready,
              txd => tx_line);

  collect : process (clk)
  begin
    if rising_edge(clk) then
      if rx_valid = '1' then
        rx_count  <= rx_count + 1;
        last_byte <= rx_data;
      end if;
      if rx_error = '1' then
        error_count <= error_count + 1;
      end if;
    end if;
  end process;

  source : process
    procedure send(value : std_logic_vector(7 downto 0); stop : std_logic) is
    begin
      line_in <= '0';
      wait for SOURCE_BIT;
      for i in 0 to 7 loop
        line_in <= value(i);
        wait for SOURCE_BIT;
      end loop;
      line_in <= stop;
      wait for SOURCE_BIT;
      line_in <= '1';
    end procedure;
    variable s1 : positive := 3;
    variable s2 : positive := 7;
    variable r  : real;
  begin
    wait for 20 * PERIOD + 3 ns;
    for i in TO_RX'range loop
      send(TO_RX(i), '1');
      uniform(s1, s2, r);
      if r > 0.5 then                   -- otherwise the next start bit follows directly
        wait for integer((r - 0.5) * 6.0 * real(CLKS_PER_BIT)) * PERIOD;
      end if;
      assert rx_count = i + 1 and last_byte = TO_RX(i)
        report "byte " & integer'image(i) & " received wrongly" severity failure;
    end loop;
    wait for 2 * BIT_TIME;

    -- a low pulse shorter than half a bit is not a start bit
    line_in <= '0';
    wait for BIT_TIME / 4;
    line_in <= '1';
    wait for 12 * BIT_TIME;
    assert rx_count = BYTES and error_count = 0 report "glitch accepted" severity failure;

    send(x"3C", '0');                   -- missing stop bit
    wait for 3 * BIT_TIME;
    assert rx_count = BYTES report "byte with bad stop bit accepted" severity failure;
    assert error_count = 1 report "framing error not reported once" severity failure;

    send(x"C3", '1');                   -- reception continues afterwards
    wait for 3 * BIT_TIME;
    assert rx_count = BYTES + 1 and last_byte = x"C3"
      report "no recovery after framing error" severity failure;
    rx_done <= true;
    wait;
  end process;

  drive_tx : process
  begin
    wait until falling_edge(rst);
    for i in TO_TX'range loop
      wait until rising_edge(clk);
      tx_data  <= TO_TX(i);
      tx_valid <= '1';
      loop
        wait until rising_edge(clk);
        exit when tx_ready = '1';
      end loop;
      tx_valid <= '0';
    end loop;
    wait;
  end process;

  decode_tx : process
    variable value : std_logic_vector(7 downto 0);
  begin
    for i in TO_TX'range loop
      wait until falling_edge(tx_line);
      wait for BIT_TIME / 2;
      assert tx_line = '0' report "start bit too short" severity failure;
      for b in 0 to 7 loop
        wait for BIT_TIME;
        value(b) := tx_line;
      end loop;
      wait for BIT_TIME;
      assert tx_line = '1' report "stop bit missing" severity failure;
      assert value = TO_TX(i)
        report "transmitted byte " & integer'image(i) & " wrong" severity failure;
    end loop;
    tx_done <= true;
    wait;
  end process;

  done : process
  begin
    wait until rx_done and tx_done;
    report "PASS: " & integer'image(BYTES) & " bytes each way" severity note;
    finish;
  end process;

  watchdog : process
  begin
    wait for BYTES * 20 * BIT_TIME;
    report "timeout" severity failure;
  end process;
end architecture;
