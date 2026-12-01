-- Random traffic through the FIFO with unrelated clocks. Checks order and completeness,
-- that the memory is never overfilled, that both flags occur and that the pointers which
-- cross between the domains change one bit at a time.
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use ieee.math_real.all;
use std.env.finish;

entity tb_async_fifo is
  generic (
    WR_PS      : positive := 10000;     -- write clock period in picoseconds
    RD_PS      : positive := 13700;
    WORDS      : positive := 20000;
    ADDR_BITS  : positive := 4;
    SEED       : positive := 1;
    CHECK_GRAY : boolean := true;
    NEED_FULL  : boolean := true      -- false when the reader is too fast for it to fill up
  );
end entity;

architecture sim of tb_async_fifo is
  constant DEPTH : positive := 2 ** ADDR_BITS;
  signal wr_clk, rd_clk : std_logic := '0';
  signal wr_rst, rd_rst : std_logic := '1';
  signal wr_en, rd_en   : std_logic := '0';
  signal wr_data, rd_data : std_logic_vector(7 downto 0) := (others => '0');
  signal wr_full, rd_valid, rd_empty : std_logic;
  signal written, taken, received : natural := 0;
  signal full_seen, empty_seen_after_data : boolean := false;

  -- expected contents: a fixed pseudo-random function of the position in the stream
  function pattern(n : natural) return std_logic_vector is
  begin
    return std_logic_vector(to_unsigned((n * 37 + n / 251 + 11) mod 256, 8));
  end function;

  function ones(v : std_logic_vector) return natural is
    variable count : natural := 0;
  begin
    for i in v'range loop
      if v(i) = '1' then
        count := count + 1;
      end if;
    end loop;
    return count;
  end function;
begin
  wr_clk <= not wr_clk after (WR_PS / 2) * 1 ps;
  rd_clk <= not rd_clk after (RD_PS / 2) * 1 ps;

  dut : entity work.async_fifo
    generic map (WIDTH => 8, ADDR_BITS => ADDR_BITS)
    port map (wr_clk => wr_clk, wr_rst => wr_rst, wr_en => wr_en, wr_data => wr_data,
              wr_full => wr_full, rd_clk => rd_clk, rd_rst => rd_rst, rd_en => rd_en,
              rd_data => rd_data, rd_valid => rd_valid, rd_empty => rd_empty);

  reset : process
  begin
    wait for 100 ns;
    wr_rst <= '0';
    rd_rst <= '0';
    wait;
  end process;

  -- The write side alternates between phases in which it tries to write often and rarely.
  writer : process (wr_clk)
    variable s1 : positive := SEED;
    variable s2 : positive := 1234;
    variable r  : real;
    variable cycle : natural := 0;
    variable sent  : natural := 0;
    variable rate  : real;
  begin
    if rising_edge(wr_clk) then
      if wr_en = '1' and wr_full = '0' then
        sent := sent + 1;
        written <= sent;
        assert sent - taken <= DEPTH report "FIFO overfilled" severity failure;
      end if;
      if wr_full = '1' and wr_rst = '0' and sent > 0 then
        full_seen <= true;
      end if;
      cycle := cycle + 1;
      rate := 0.95 when (cycle / 700) mod 2 = 0 else 0.15;
      uniform(s1, s2, r);
      if r < rate and sent < WORDS then
        wr_en <= '1';
      else
        wr_en <= '0';
      end if;
      wr_data <= pattern(sent);
    end if;
  end process;

  reader : process (rd_clk)
    variable s1 : positive := SEED + 99;
    variable s2 : positive := 4321;
    variable r  : real;
    variable cycle : natural := 0;
    variable got, pops : natural := 0;
    variable rate  : real;
  begin
    if rising_edge(rd_clk) then
      if rd_valid = '1' then
        assert got < written report "data read that was never written" severity failure;
        assert rd_data = pattern(got)
          report "wrong data at position " & integer'image(got) severity failure;
        got := got + 1;
        received <= got;
      end if;
      if rd_en = '1' and rd_empty = '0' then
        pops := pops + 1;
        taken <= pops;
      end if;
      if rd_empty = '1' and got > 0 and got < WORDS then
        empty_seen_after_data <= true;
      end if;
      cycle := cycle + 1;
      rate := 0.2 when (cycle / 900) mod 2 = 0 else 0.95;
      uniform(s1, s2, r);
      if r < rate then
        rd_en <= '1';
      else
        rd_en <= '0';
      end if;
    end if;
  end process;

  gray : if CHECK_GRAY generate
    signal write_pointer, read_pointer : std_logic_vector(ADDR_BITS downto 0);
  begin
    write_pointer <= << signal .tb_async_fifo.dut.wgray : std_logic_vector(ADDR_BITS downto 0) >>;
    read_pointer  <= << signal .tb_async_fifo.dut.rgray : std_logic_vector(ADDR_BITS downto 0) >>;

    check_write : process
      variable before : std_logic_vector(ADDR_BITS downto 0) := (others => '0');
    begin
      wait on write_pointer;
      if wr_rst = '0' and not is_x(before) then
        assert ones(write_pointer xor before) <= 1
          report "write pointer changed more than one bit" severity failure;
      end if;
      before := write_pointer;
    end process;

    check_read : process
      variable before : std_logic_vector(ADDR_BITS downto 0) := (others => '0');
    begin
      wait on read_pointer;
      if rd_rst = '0' and not is_x(before) then
        assert ones(read_pointer xor before) <= 1
          report "read pointer changed more than one bit" severity failure;
      end if;
      before := read_pointer;
    end process;

  end generate;

  done : process
  begin
    wait until received = WORDS;
    wait for 40 * RD_PS * 1 ps;
    assert received = WORDS and written = WORDS report "word count wrong" severity failure;
    assert rd_empty = '1' report "not empty at the end" severity failure;
    assert full_seen or not NEED_FULL report "full never occurred" severity failure;
    assert empty_seen_after_data report "empty never occurred during traffic" severity failure;
    report "PASS: " & integer'image(received) & " words" severity note;
    finish;
  end process;

  watchdog : process
  begin
    wait for (WR_PS * 1 ps + RD_PS * 1 ps) * (WORDS * 20);
    report "timeout: FIFO stopped moving data" severity failure;
  end process;
end architecture;
