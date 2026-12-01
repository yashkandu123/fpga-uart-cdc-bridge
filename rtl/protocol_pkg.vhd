-- Frame constants shared by the design. The same values are in host/protocol.py.
library ieee;
use ieee.std_logic_1164.all;

package protocol_pkg is
  subtype byte_t is std_logic_vector(7 downto 0);

  constant REQUEST_START  : byte_t := x"A5";
  constant RESPONSE_START : byte_t := x"5A";
  constant CMD_WRITE      : byte_t := x"57";
  constant CMD_READ       : byte_t := x"52";

  constant STATUS_OK        : byte_t := x"00";
  constant STATUS_CRC       : byte_t := x"01";
  constant STATUS_COMMAND   : byte_t := x"02";
  constant STATUS_ADDRESS   : byte_t := x"03";
  constant STATUS_READ_ONLY : byte_t := x"04";

  constant DEVICE_ID : std_logic_vector(15 downto 0) := x"CDC1";

  -- CRC-8, polynomial x^8 + x^2 + x + 1, initial value 0, most significant bit first
  function crc8(crc : byte_t; data : byte_t) return byte_t;
end package;

package body protocol_pkg is
  function crc8(crc : byte_t; data : byte_t) return byte_t is
    variable value : byte_t := crc xor data;
  begin
    for i in 0 to 7 loop
      if value(7) = '1' then
        value := (value(6 downto 0) & '0') xor x"07";
      else
        value := value(6 downto 0) & '0';
      end if;
    end loop;
    return value;
  end function;
end package body;
