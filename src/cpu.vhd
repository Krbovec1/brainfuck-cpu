library ieee;
use ieee.std_logic_1164.all;
use ieee.std_logic_arith.all;
use ieee.std_logic_unsigned.all;

-- ----------------------------------------------------------------------------
--                        Entity declaration
-- ----------------------------------------------------------------------------
entity cpu is
 port (
   CLK   : in std_logic;  -- hodinovy signal
   RESET : in std_logic;  -- asynchronni reset procesoru
   EN    : in std_logic;  -- povoleni cinnosti procesoru
 
   -- synchronni pamet RAM
   DATA_ADDR  : out std_logic_vector(12 downto 0); -- adresa do pameti
   DATA_WDATA : out std_logic_vector(7 downto 0); -- mem[DATA_ADDR] <- DATA_WDATA pokud DATA_EN='1'
   DATA_RDATA : in std_logic_vector(7 downto 0);  -- DATA_RDATA <- ram[DATA_ADDR] pokud DATA_EN='1'
   DATA_RDWR  : out std_logic;                    -- cteni (1) / zapis (0)
   DATA_EN    : out std_logic;                    -- povoleni cinnosti
   
   -- vstupni port
   IN_DATA   : in std_logic_vector(7 downto 0);   -- IN_DATA <- stav klavesnice pokud IN_VLD='1' a IN_REQ='1'
   IN_VLD    : in std_logic;                      -- data platna
   IN_REQ    : out std_logic;                     -- pozadavek na vstup data
   
   -- vystupni port
   OUT_DATA : out  std_logic_vector(7 downto 0);  -- zapisovana data
   OUT_BUSY : in std_logic;                       -- LCD je zaneprazdnen (1), nelze zapisovat
   OUT_INV  : out std_logic;                      -- pozadavek na aktivaci inverzniho zobrazeni (1)
   OUT_WE   : out std_logic;                      -- LCD <- OUT_DATA pokud OUT_WE='1' a OUT_BUSY='0'

   -- stavove signaly
   READY    : out std_logic;                      -- hodnota 1 znamena, ze byl procesor inicializovan
   DONE     : out std_logic                       -- hodnota 1 znamena, ze procesor ukoncil vykonavani programu (narazil na instrukci halt)
 );
end cpu;


-- ----------------------------------------------------------------------------
--                      Architecture declaration
-- ----------------------------------------------------------------------------
architecture behavioral of cpu is
  signal pc_reg  : std_logic_vector(12 downto 0); -- programove pocitadlo
  signal ptr_reg : std_logic_vector(12 downto 0); -- datovy ukazatel
  signal cnt_reg : std_logic_vector(7 downto 0);  -- pocitadlo smycky
  signal dec : std_logic_vector(7 downto 0);  -- dekoder ascii

  signal pc_inc, pc_dec : std_logic; 
  signal ptr_inc, ptr_dec : std_logic;
  signal cnt_inc, cnt_dec : std_logic;

  signal mux_addr : std_logic;
  signal mux_wdata : std_logic_vector(1 downto 0);

  type states is (
    idle,
    init,
    init_check,
    fetch,
    decode,
    inc_ptr,
    dec_ptr,
    inc_val_r,
    inc_val_w,
    dec_val_r,
    dec_val_w,
    begin_while,
    begin_while_c,
    find_while_end,
    find_while_end_c,
    end_while,
    end_while_c,
    find_while_start,
    find_while_start_c,
    begin_do_while,
    end_do_while,
    end_do_while_c,
    find_do_while_start,
    find_do_while_start_c,
    sprint_r,
    sprint_w,
    alphnum,
    sinput,
    halt,
    snull
  );
  signal cstate, nstate : states;
begin

  DATA_ADDR <= pc_reg when mux_addr = '1' else ptr_reg; -- mx1
  with mux_wdata select --mx2
    DATA_WDATA <= IN_DATA when "11",
                  DATA_RDATA + 1 when "10",
                  DATA_RDATA - 1 when "01",
                  dec when "00",
                  (others => '0') when others;

  with DATA_RDATA select -- prevod ascii na x"V0" hodnotu
      dec <= x"00" when x"30",
            x"10" when x"31",
            x"20" when x"32",
            x"30" when x"33",
            x"40" when x"34",
            x"50" when x"35",
            x"60" when x"36",
            x"70" when x"37",
            x"80" when x"38",
            x"90" when x"39",
            x"A0" when x"41",
            x"B0" when x"42",
            x"C0" when x"43",
            x"D0" when x"44",
            x"E0" when x"45",
            x"F0" when x"46",
            x"00" when others;
    
  pc: process (RESET, CLK) -- programove pocitadlo
  begin
    if RESET='1' then
      pc_reg <= (others => '0');
    elsif (CLK'event) and (CLK = '1') then
      if (pc_inc = '1') then
        pc_reg <= pc_reg + 1;
      elsif (pc_dec = '1') then
        pc_reg <= pc_reg -1;
      end if;
    end if;
  end process;

  ptr: process (RESET, CLK) -- datovy ukazatel
  begin
    if RESET='1' then
      ptr_reg <= (others => '0');
    elsif (CLK'event) and (CLK = '1') then
      if (ptr_dec = '1') then
        ptr_reg <= ptr_reg - 1;
      elsif (ptr_inc = '1') then
        ptr_reg <= ptr_reg + 1;
      end if;
    end if;
  end process;

  cnt: process (RESET, CLK) -- pocitadlo smycky
  begin
    if RESET='1' then
      cnt_reg <= (others => '0');
    elsif (CLK'event) and (CLK = '1') then
      if (cnt_inc = '1') then
        cnt_reg <= cnt_reg + 1;
      elsif (cnt_dec = '1') then
        cnt_reg <= cnt_reg -1;
      end if;
    end if;
  end process;

  fsm_curr_state: process(RESET, CLK) -- FSM
  begin
    if RESET = '1' then
      cstate <= idle;
    elsif (CLK'event) and (CLK = '1') then
      if EN = '1' then
        cstate <= nstate;
      end if;
    end if;
  end process;

  fsm_next_state: process(cstate, DATA_RDATA, IN_VLD, OUT_BUSY, cnt_reg) -- FSM
  begin
    nstate <= cstate;

    -- resetovani signalu
    ptr_inc <= '0';
    ptr_dec <= '0';
    pc_inc <= '0';
    pc_dec <= '0';
    cnt_inc <= '0';
    cnt_dec <= '0';
    mux_wdata <= "00";
    mux_addr <= '0';
    DATA_EN <= '0';
    OUT_WE <= '0';
    DATA_RDWR <= '1';
    OUT_INV <= '0';
    IN_REQ <= '0';

    case cstate is
      when idle => 
        READY <= '0';
        DONE <= '0';
        nstate <= init;
      
      when init => -- inicializace
        DATA_EN <= '1';
        nstate <= init_check;

      when init_check => -- hledani @
        ptr_inc <= '1';
        if(DATA_RDATA = x"40") then -- pokud se najde @
          READY <= '1';
          nstate <= fetch;
        else
          nstate <= init;
        end if;
        
      when fetch => -- nacteni instrukce
        DATA_EN <= '1';
        mux_addr <= '1';
        nstate <= decode;

      when decode => -- dekodovani instrukce
        case DATA_RDATA is
          when x"3E" => nstate <= inc_ptr; -- >
          when x"3C" => nstate <= dec_ptr; -- <
          when x"2B" => nstate <= inc_val_r; -- +
          when x"2D" => nstate <= dec_val_r;-- -
          when x"5B" => nstate <= begin_while; -- [
          when x"5D" => nstate <= end_while; -- ]
          when x"28" => nstate <= begin_do_while; -- (
          when x"29" => nstate <= end_do_while; -- )
          when x"30" | x"31" | x"32" | x"33" | x"34" | x"35" | x"36" | x"37" | x"38" | x"39" => nstate <= alphnum; -- 0-9
          when x"41" | x"42" | x"43" | x"44" | x"45" | x"46" => nstate <= alphnum; -- A-F
          when x"2E" => nstate <= sprint_r; -- .
          when x"2C" => nstate <= sinput; -- ,
          when x"40" => nstate <= halt; -- @
          when others => nstate <= snull; -- ostatni znaky
        end case;

      when inc_ptr => -- inkrementace datoveho ukazatele
          ptr_inc <= '1';
          pc_inc <= '1';
          nstate <= fetch;

      when dec_ptr => -- dekrementace datoveho ukazatele
          ptr_dec <= '1';
          pc_inc <= '1';
          nstate <= fetch;

      when inc_val_r => -- nacteni hodnoty pro inkrementaci
          DATA_EN <= '1';
          mux_addr <= '0';
          nstate <= inc_val_w;
      
      when inc_val_w => -- inkrementace hodnoty a zapsani
          DATA_EN <= '1';
          DATA_RDWR <= '0';
          mux_wdata <= "10";
          pc_inc <= '1';
          nstate <= fetch;

      when dec_val_r => -- nacteni hodnoty pro dekrementaci
          DATA_EN <= '1';
          mux_addr <= '0';
          nstate <= dec_val_w;

      when dec_val_w => -- dekrementace hodnoty a zapsani
          DATA_EN <= '1';
          DATA_RDWR <= '0';
          mux_wdata <= "01";
          pc_inc <= '1';
          nstate <= fetch;

      when sprint_r => -- nacteni hodnoty pro vypsani
        if (OUT_BUSY = '1') then -- cekat pokud je LCD busy
          nstate <= sprint_r;
        else
          mux_addr <= '0';
          DATA_EN <= '1';
          nstate <= sprint_w;
        end if;
      
      when sprint_w => -- vypsani hodnoty na LCD
        OUT_DATA <= DATA_RDATA;
        OUT_WE <= '1';
        pc_inc <= '1';
        nstate <= fetch;

      when sinput => -- nacteni hodnoty ze vstupu
        IN_REQ <= '1'; -- pozadavek na vstup
        if (IN_VLD = '0') then -- cekani na platna data
          nstate <= sinput;
        else
          mux_wdata <= "11";
          DATA_RDWR <= '0';
          DATA_EN <= '1';
          pc_inc <= '1';
          nstate <= fetch;
        end if;
    
      when halt => -- konec programu
        DONE <= '1';
        nstate <= halt;

      when snull => -- neplatny znak
        pc_inc <= '1';
        nstate <= fetch;

      when begin_while => -- zacatek while smycky
        DATA_EN <= '1';
        mux_addr <= '0';
        nstate <= begin_while_c;
      
      when begin_while_c => -- kontrola hodnoty na zacatku while smycky
        pc_inc <= '1';
        if (DATA_RDATA = x"00") then -- pokud je hodnota 0 preskocit smycku
          cnt_inc <= '1';
          nstate <= find_while_end;
        else
          nstate <= fetch; -- jinak pokracovat v programu
        end if;
      
      when find_while_end => -- nacteni znaku programu
        DATA_EN <= '1';
        mux_addr <= '1';
        nstate <= find_while_end_c;

      when find_while_end_c => -- hledani konce while smycky
        if (cnt_reg = 0) then -- nalezen konec smycky
          nstate <= fetch;
        else
          pc_inc <= '1';
          if (DATA_RDATA = x"5D") then -- nalezena zavorka ]
            cnt_dec <= '1';
          elsif (DATA_RDATA = x"5B") then -- nalezena zavorka [
            cnt_inc <= '1';
          end if;
          nstate <= find_while_end;
        end if;

      when end_while => -- konec while smycky
        DATA_EN <= '1';
        mux_addr <= '0';
        nstate <= end_while_c;
      
      when end_while_c => -- kontrola hodnoty na konci while smycky
        if (DATA_RDATA = x"00") then -- pokud je v bunce 0 pokracovat v programu
          pc_inc <= '1';
          nstate <= fetch;
        else -- jinak skocit na zacatek smycky
          pc_dec <= '1';
          cnt_inc <= '1';
          nstate <= find_while_start;
        end if;
      
      when find_while_start => -- nacteni znaku programu
          DATA_EN <= '1';
          mux_addr <= '1';
          nstate <= find_while_start_c;
      
      when find_while_start_c => -- hledani zacatku while smycky
        if (cnt_reg = 0) then -- nalezen zacatek smycky
          pc_inc <= '1';
          nstate <= fetch;
        else
          if (DATA_RDATA = x"5D") then -- nalezena zavorka ]
            cnt_inc <= '1';
          elsif (DATA_RDATA = x"5B") then -- nalezena zavorka [
            cnt_dec <= '1';
          end if;
          pc_dec <= '1';
          nstate <= find_while_start;
        end if;
      
      when begin_do_while => -- zacatek do while smycky
        pc_inc <= '1';
        nstate <= fetch;
      
      when end_do_while => -- konec do while smycky
        DATA_EN <= '1';
        mux_addr <= '0';
        nstate <= end_do_while_c;
      
      when end_do_while_c => -- kontrola hodnoty na konci do while smycky
        if (DATA_RDATA = x"00") then -- pokud je v bunce 0 pokracovat v programu
          pc_inc <= '1';
          nstate <= fetch;
        else -- jinak skocit na zacatek smycky
          pc_dec <= '1';
          cnt_inc <= '1';
          nstate <= find_do_while_start;
        end if;
      
      when find_do_while_start => -- nacteni znaku programu
          DATA_EN <= '1';
          mux_addr <= '1';
          nstate <= find_do_while_start_c;
      
      when find_do_while_start_c => -- hledani zacatku do while smycky
        if (cnt_reg = 0) then -- nalezen zacatek smycky
          pc_inc <= '1';
          nstate <= fetch;
        else
          if (DATA_RDATA = x"29") then -- nalezena zavorka )
            cnt_inc <= '1';
          elsif (DATA_RDATA = x"28") then -- nalezena zavorka (
            cnt_dec <= '1';
          end if;
          pc_dec <= '1';
          nstate <= find_do_while_start;
        end if;

      when alphnum  => -- zapsani hex cislice
        mux_wdata <= "00";
        DATA_EN <= '1';
        DATA_RDWR <= '0';
        pc_inc <= '1';
        nstate <= fetch;

    end case;
  end process;
end behavioral;

