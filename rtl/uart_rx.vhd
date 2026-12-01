-- UART receiver, 8 data bits, no parity, 1 stop bit. Samples each bit near its middle.
library ieee;
use ieee.std_logic_1164.all;

entity uart_rx is
  generic (CLKS_PER_BIT : positive range 8 to 65535 := 434);
  port (
    clk         : in  std_logic;
    rst         : in  std_logic;
    rxd         : in  std_logic;
    data        : out std_logic_vector(7 downto 0);
    valid       : out std_logic;
    frame_error : out std_logic
  );
end entity;

architecture rtl of uart_rx is
  type state_t is (IDLE, START, BITS, STOP, WAIT_IDLE);
  signal state : state_t := IDLE;
  signal line_s : std_logic_vector(0 downto 0);
  signal count : natural range 0 to CLKS_PER_BIT - 1 := 0;
  signal index : natural range 0 to 7 := 0;
  signal shift : std_logic_vector(7 downto 0) := (others => '0');
begin
  input_sync : entity work.synchroniser
    generic map (WIDTH => 1, INIT => '1')
    port map (clk => clk, rst => rst, d(0) => rxd, q => line_s);

  data <= shift;

  process (clk)
  begin
    if rising_edge(clk) then
      valid       <= '0';
      frame_error <= '0';
      if rst = '1' then
        state <= IDLE;
      else
        case state is
          when IDLE =>
            count <= 0;
            index <= 0;
            if line_s(0) = '0' then
              state <= START;
            end if;
          when START =>
            -- one cycle early, to make up for the cycle spent detecting the edge
            if count = CLKS_PER_BIT / 2 - 2 then
              count <= 0;
              if line_s(0) = '0' then
                state <= BITS;
              else
                state <= IDLE;          -- glitch, not a start bit
              end if;
            else
              count <= count + 1;
            end if;
          when BITS =>
            if count = CLKS_PER_BIT - 1 then
              count <= 0;
              shift <= line_s(0) & shift(7 downto 1);
              if index = 7 then
                state <= STOP;
              else
                index <= index + 1;
              end if;
            else
              count <= count + 1;
            end if;
          when STOP =>
            if count = CLKS_PER_BIT - 1 then
              count <= 0;
              if line_s(0) = '1' then
                valid <= '1';
                state <= IDLE;
              else
                frame_error <= '1';
                state <= WAIT_IDLE;
              end if;
            else
              count <= count + 1;
            end if;
          when WAIT_IDLE =>
            if line_s(0) = '1' then
              state <= IDLE;
            end if;
        end case;
      end if;
    end if;
  end process;
end architecture;
