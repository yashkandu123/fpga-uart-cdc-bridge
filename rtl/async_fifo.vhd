-- Dual-clock FIFO with Gray-coded pointers. Read data is registered: it is valid in the
-- cycle after an accepted rd_en. Both resets have to be asserted together.
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity async_fifo is
  generic (WIDTH : positive := 8; ADDR_BITS : natural range 2 to 16 := 4);
  port (
    wr_clk   : in  std_logic;
    wr_rst   : in  std_logic;
    wr_en    : in  std_logic;
    wr_data  : in  std_logic_vector(WIDTH - 1 downto 0);
    wr_full  : out std_logic;
    rd_clk   : in  std_logic;
    rd_rst   : in  std_logic;
    rd_en    : in  std_logic;
    rd_data  : out std_logic_vector(WIDTH - 1 downto 0);
    rd_valid : out std_logic;
    rd_empty : out std_logic
  );
end entity;

architecture rtl of async_fifo is
  type ram_t is array (0 to 2 ** ADDR_BITS - 1) of std_logic_vector(WIDTH - 1 downto 0);
  signal ram : ram_t;
  -- one bit wider than the address, to tell full from empty
  signal wbin, rbin         : unsigned(ADDR_BITS downto 0) := (others => '0');
  signal wgray, rgray       : std_logic_vector(ADDR_BITS downto 0) := (others => '0');
  signal wgray_rd, rgray_wr : std_logic_vector(ADDR_BITS downto 0);
  signal full  : std_logic := '1';
  signal empty : std_logic := '1';
begin
  wr_full  <= full;
  rd_empty <= empty;

  to_write : entity work.synchroniser
    generic map (WIDTH => ADDR_BITS + 1)
    port map (clk => wr_clk, rst => wr_rst, d => rgray, q => rgray_wr);

  to_read : entity work.synchroniser
    generic map (WIDTH => ADDR_BITS + 1)
    port map (clk => rd_clk, rst => rd_rst, d => wgray, q => wgray_rd);

  write_memory : process (wr_clk)
  begin
    if rising_edge(wr_clk) then
      if wr_en = '1' and full = '0' then
        ram(to_integer(wbin(ADDR_BITS - 1 downto 0))) <= wr_data;
      end if;
    end if;
  end process;

  write_pointer : process (wr_clk)
    variable next_bin  : unsigned(ADDR_BITS downto 0);
    variable next_gray : std_logic_vector(ADDR_BITS downto 0);
  begin
    if rising_edge(wr_clk) then
      if wr_rst = '1' then
        wbin  <= (others => '0');
        wgray <= (others => '0');
        full  <= '1';
      else
        next_bin := wbin;
        if wr_en = '1' and full = '0' then
          next_bin := wbin + 1;
        end if;
        next_gray := std_logic_vector(next_bin xor shift_right(next_bin, 1));
        wbin  <= next_bin;
        wgray <= next_gray;
        -- full: one complete lap ahead, which inverts the two top Gray bits
        if next_gray = (not rgray_wr(ADDR_BITS downto ADDR_BITS - 1)) & rgray_wr(ADDR_BITS - 2 downto 0) then
          full <= '1';
        else
          full <= '0';
        end if;
      end if;
    end if;
  end process;

  read_memory : process (rd_clk)
  begin
    if rising_edge(rd_clk) then
      if rd_en = '1' and empty = '0' then
        rd_data <= ram(to_integer(rbin(ADDR_BITS - 1 downto 0)));
      end if;
      rd_valid <= rd_en and not empty and not rd_rst;
    end if;
  end process;

  read_pointer : process (rd_clk)
    variable next_bin  : unsigned(ADDR_BITS downto 0);
    variable next_gray : std_logic_vector(ADDR_BITS downto 0);
  begin
    if rising_edge(rd_clk) then
      if rd_rst = '1' then
        rbin  <= (others => '0');
        rgray <= (others => '0');
        empty <= '1';
      else
        next_bin := rbin;
        if rd_en = '1' and empty = '0' then
          next_bin := rbin + 1;
        end if;
        next_gray := std_logic_vector(next_bin xor shift_right(next_bin, 1));
        rbin  <= next_bin;
        rgray <= next_gray;
        if next_gray = wgray_rd then
          empty <= '1';
        else
          empty <= '0';
        end if;
      end if;
    end if;
  end process;
end architecture;
