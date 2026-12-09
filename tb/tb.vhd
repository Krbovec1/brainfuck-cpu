library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use std.textio.all;

entity tb is
end tb;

architecture sim of tb is
  signal clk        : std_logic := '0';
  signal reset      : std_logic := '1';
  signal en         : std_logic := '1';
  signal data_addr  : std_logic_vector(12 downto 0);
  signal data_wdata : std_logic_vector(7 downto 0);
  signal data_rdata : std_logic_vector(7 downto 0) := (others => '0');
  signal data_rdwr  : std_logic;
  signal data_en    : std_logic;
  signal in_data    : std_logic_vector(7 downto 0) := (others => '0');
  signal in_vld     : std_logic := '0';
  signal in_req     : std_logic;
  signal out_data   : std_logic_vector(7 downto 0);
  signal out_busy   : std_logic := '0';
  signal out_inv    : std_logic;
  signal out_we     : std_logic;
  signal ready      : std_logic;
  signal done       : std_logic;

  type ram_t is array (0 to 8191) of std_logic_vector(7 downto 0);

  impure function load_program(filename : string) return ram_t is
    file f         : text open read_mode is filename;
    variable l     : line;
    variable ch    : character;
    variable ok    : boolean;
    variable addr  : integer := 0;
    variable mem   : ram_t := (others => (others => '0'));
  begin
    while not endfile(f) and addr < 8192 loop
      readline(f, l);
      loop
        read(l, ch, ok);
        exit when not ok or addr >= 8192;
        mem(addr) := std_logic_vector(to_unsigned(character'pos(ch), 8));
        addr := addr + 1;
      end loop;
    end loop;
    return mem;
  end function;

  signal ram : ram_t := load_program("program.b");

begin
  uut: entity work.cpu
    port map (
      CLK        => clk,
      RESET      => reset,
      EN         => en,
      DATA_ADDR  => data_addr,
      DATA_WDATA => data_wdata,
      DATA_RDATA => data_rdata,
      DATA_RDWR  => data_rdwr,
      DATA_EN    => data_en,
      IN_DATA    => in_data,
      IN_VLD     => in_vld,
      IN_REQ     => in_req,
      OUT_DATA   => out_data,
      OUT_BUSY   => out_busy,
      OUT_INV    => out_inv,
      OUT_WE     => out_we,
      READY      => ready,
      DONE       => done
    );

  clk <= not clk after 5 ns when done = '0' else '0';

  process
  begin
    wait for 20 ns;
    reset <= '0';
    wait;
  end process;

  -- Synchronous RAM
  process(clk)
    variable addr_int : integer;
  begin
    if rising_edge(clk) then
      if data_en = '1' then
        addr_int := to_integer(unsigned(data_addr));
        if data_rdwr = '1' then
          data_rdata <= ram(addr_int);
        else
          ram(addr_int) <= data_wdata;
        end if;
      end if;
    end if;
  end process;

  -- Print LCD output cleanly on a single line and flush on DONE
  process(clk, done)
    variable l : line;
  begin
    if rising_edge(clk) then
      if out_we = '1' and out_busy = '0' then
        write(l, character'val(to_integer(unsigned(out_data))));
      end if;
    end if;
    if rising_edge(done) and l /= null then
      writeline(output, l);
    end if;
  end process;
end sim;