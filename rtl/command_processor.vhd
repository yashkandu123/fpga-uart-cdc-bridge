-- Reads request frames from the receive FIFO, accesses the register bank and writes
-- response frames to the transmit FIFO.
--   request : A5 cmd addr data_hi data_lo crc
--   response: 5A status addr data_hi data_lo crc
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.protocol_pkg.all;

entity command_processor is
  generic (TIMEOUT : positive := 80000);  -- clock cycles allowed between bytes of a frame
  port (
    clk      : in  std_logic;
    rst      : in  std_logic;
    rx_en    : out std_logic;
    rx_data  : in  byte_t;
    rx_valid : in  std_logic;
    rx_empty : in  std_logic;
    tx_en    : out std_logic;
    tx_data  : out byte_t;
    tx_full  : in  std_logic;
    io_flags : in  std_logic_vector(1 downto 0);  -- already synchronised
    leds     : out byte_t
  );
end entity;

architecture rtl of command_processor is
  type state_t is (SYNC, COLLECT, EXECUTE, RESPOND);
  type frame_t is array (0 to 4) of byte_t;      -- request: cmd addr hi lo crc
  type reply_t is array (0 to 5) of byte_t;

  signal state   : state_t := SYNC;
  signal frame   : frame_t := (others => (others => '0'));
  signal reply   : reply_t := (others => (others => '0'));
  signal index   : natural range 0 to 5 := 0;
  signal crc     : byte_t := (others => '0');
  signal pending : std_logic := '0';
  signal pop     : std_logic;
  signal idle    : natural range 0 to TIMEOUT - 1 := 0;

  signal scratch   : std_logic_vector(15 downto 0) := (others => '0');
  signal led_reg   : byte_t := (others => '0');
  signal good, bad : unsigned(15 downto 0) := (others => '0');
begin
  pop   <= '1' when (state = SYNC or state = COLLECT) and rx_empty = '0' and pending = '0' else '0';
  rx_en <= pop;
  leds  <= led_reg;

  tx_en   <= '1' when state = RESPOND and tx_full = '0' else '0';
  tx_data <= reply(index);

  process (clk)
    variable status : byte_t;
    variable value  : std_logic_vector(15 downto 0);
    variable word   : std_logic_vector(15 downto 0);
    variable check  : byte_t;
    variable known  : boolean;
    variable address : natural range 0 to 255;
  begin
    if rising_edge(clk) then
      pending <= pop;
      if rst = '1' then
        state   <= SYNC;
        pending <= '0';
        index   <= 0;
        scratch <= (others => '0');
        led_reg <= (others => '0');
        good    <= (others => '0');
        bad     <= (others => '0');
      else
        case state is
          when SYNC =>
            index <= 0;
            idle  <= 0;
            crc   <= (others => '0');
            if rx_valid = '1' and rx_data = REQUEST_START then
              state <= COLLECT;
            end if;

          when COLLECT =>
            if rx_valid = '1' then
              idle         <= 0;
              frame(index) <= rx_data;
              if index = 4 then
                state <= EXECUTE;
              else
                crc   <= crc8(crc, rx_data);
                index <= index + 1;
              end if;
            elsif idle = TIMEOUT - 1 then
              bad   <= bad + 1;
              state <= SYNC;
            else
              idle <= idle + 1;
            end if;

          when EXECUTE =>
            address := to_integer(unsigned(frame(1)));
            word    := frame(2) & frame(3);
            value   := (others => '0');
            known   := true;
            case address is
              when 0 => value := DEVICE_ID;
              when 1 => value := scratch;
              when 2 => value := x"00" & led_reg;
              when 3 => value := std_logic_vector(good);
              when 4 => value := std_logic_vector(bad);
              when 5 => value := (15 downto 2 => '0') & io_flags;
              when others => known := false;
            end case;

            if frame(4) /= crc then
              status := STATUS_CRC;
              bad    <= bad + 1;
            else
              good <= good + 1;
              if frame(0) /= CMD_READ and frame(0) /= CMD_WRITE then
                status := STATUS_COMMAND;
              elsif not known then
                status := STATUS_ADDRESS;
              elsif frame(0) = CMD_READ then
                status := STATUS_OK;
              elsif address = 1 then
                status  := STATUS_OK;
                scratch <= word;
                value   := word;
              elsif address = 2 then
                status  := STATUS_OK;
                led_reg <= word(7 downto 0);
                value   := x"00" & word(7 downto 0);
              else
                status := STATUS_READ_ONLY;
              end if;
            end if;
            if status /= STATUS_OK then
              value := (others => '0');
            end if;

            check := crc8(crc8(crc8(crc8(x"00", status), frame(1)), value(15 downto 8)),
                          value(7 downto 0));
            reply <= (RESPONSE_START, status, frame(1), value(15 downto 8), value(7 downto 0), check);
            index <= 0;
            state <= RESPOND;

          when RESPOND =>
            if tx_full = '0' then
              if index = 5 then
                index <= 0;
                state <= SYNC;
              else
                index <= index + 1;
              end if;
            end if;
        end case;
      end if;
    end if;
  end process;
end architecture;
