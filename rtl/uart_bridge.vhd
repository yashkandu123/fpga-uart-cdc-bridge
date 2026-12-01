-- UART in the I/O clock domain, command processing in the core clock domain, with one
-- asynchronous FIFO in each direction.
library ieee;
use ieee.std_logic_1164.all;
use work.protocol_pkg.all;

entity uart_bridge is
  generic (
    CLKS_PER_BIT : positive := 434;     -- I/O clock cycles per UART bit
    TIMEOUT      : positive := 80000;   -- core clock cycles
    FIFO_BITS    : positive := 4
  );
  port (
    io_clk   : in  std_logic;
    core_clk : in  std_logic;
    arst     : in  std_logic;           -- asynchronous, active high
    rxd      : in  std_logic;
    txd      : out std_logic;
    leds     : out byte_t               -- core clock domain
  );
end entity;

architecture rtl of uart_bridge is
  signal io_rst, core_rst : std_logic;

  signal in_data  : byte_t;
  signal in_valid, in_error, in_full : std_logic;
  signal flags_io, flags_core : std_logic_vector(1 downto 0) := "00";

  signal cmd_data  : byte_t;
  signal cmd_en, cmd_valid, cmd_empty : std_logic;
  signal rsp_data  : byte_t;
  signal rsp_en, rsp_full : std_logic;

  signal out_data  : byte_t;
  signal out_en, out_valid, out_empty, tx_ready : std_logic;
begin
  io_reset   : entity work.reset_sync port map (clk => io_clk, arst => arst, rst => io_rst);
  core_reset : entity work.reset_sync port map (clk => core_clk, arst => arst, rst => core_rst);

  receiver : entity work.uart_rx
    generic map (CLKS_PER_BIT => CLKS_PER_BIT)
    port map (clk => io_clk, rst => io_rst, rxd => rxd, data => in_data, valid => in_valid,
              frame_error => in_error);

  -- sticky flags: bit 0 a received byte was lost, bit 1 a framing error occurred
  process (io_clk)
  begin
    if rising_edge(io_clk) then
      if io_rst = '1' then
        flags_io <= "00";
      else
        if in_valid = '1' and in_full = '1' then
          flags_io(0) <= '1';
        end if;
        if in_error = '1' then
          flags_io(1) <= '1';
        end if;
      end if;
    end if;
  end process;

  flag_sync : entity work.synchroniser
    generic map (WIDTH => 2)
    port map (clk => core_clk, rst => core_rst, d => flags_io, q => flags_core);

  request_fifo : entity work.async_fifo
    generic map (WIDTH => 8, ADDR_BITS => FIFO_BITS)
    port map (wr_clk => io_clk, wr_rst => io_rst, wr_en => in_valid, wr_data => in_data,
              wr_full => in_full, rd_clk => core_clk, rd_rst => core_rst, rd_en => cmd_en,
              rd_data => cmd_data, rd_valid => cmd_valid, rd_empty => cmd_empty);

  processor : entity work.command_processor
    generic map (TIMEOUT => TIMEOUT)
    port map (clk => core_clk, rst => core_rst, rx_en => cmd_en, rx_data => cmd_data,
              rx_valid => cmd_valid, rx_empty => cmd_empty, tx_en => rsp_en,
              tx_data => rsp_data, tx_full => rsp_full, io_flags => flags_core, leds => leds);

  response_fifo : entity work.async_fifo
    generic map (WIDTH => 8, ADDR_BITS => FIFO_BITS)
    port map (wr_clk => core_clk, wr_rst => core_rst, wr_en => rsp_en, wr_data => rsp_data,
              wr_full => rsp_full, rd_clk => io_clk, rd_rst => io_rst, rd_en => out_en,
              rd_data => out_data, rd_valid => out_valid, rd_empty => out_empty);

  -- fetch the next byte only when the transmitter is free and none is on its way
  out_en <= tx_ready and not out_empty and not out_valid;

  transmitter : entity work.uart_tx
    generic map (CLKS_PER_BIT => CLKS_PER_BIT)
    port map (clk => io_clk, rst => io_rst, data => out_data, valid => out_valid,
              ready => tx_ready, txd => txd);
end architecture;
