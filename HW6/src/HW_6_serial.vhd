library IEEE;
use IEEE.STD_LOGIC_1164.ALL;
use IEEE.NUMERIC_STD.ALL;

-- HW6 板對板單線收發器（規格見 HW6/SPEC.md §13.2 ~ §13.4）
--
--   一條線（加上共地）連兩塊板子，半雙工、開汲極：本模組只會「拉低」或「放開」，從不主動輸出高電位，
--   高電位靠兩邊 FPGA 的內部上拉（xdc 的 PULLUP）。所以兩塊板子同時送也只是兩邊一起拉低，不會短路。
--
--   位元格式和 UART 相同：閒置為 1、起始位元 0、8 個資料位元（LSB 先送）、停止位元 1，一個 byte 10 個位元，
--   byte 之間不留空。一個封包 = 標頭 byte + 資料 + CRC-8，長度由標頭決定（HDR_A → LEN_A、HDR_B → LEN_B）。
--
--   拉低之前的確認（SPEC §13.3）：
--     - 線要先連續閒置（高電位）IDLE_BITS（12）個位元時間才准送，接收端正在收封包時也不准送
--     - 封包裡面最長會有 9 個位元連續是 1（資料 0xFF 加停止位元），所以「閒置」一定要比 9 個位元長：
--       接收端閒置滿 ARM_BITS（10）個位元才開始等起始位元，送的一方要閒置滿 IDLE_BITS（> ARM_BITS）。
--       這樣剛 reset、或剛送完的一方絕不會在對方封包的中間開始收或開始送（SPEC §13.3）
--     - 拉低後 SETTLE_CYCLES 個 clk 線還是高電位 → 對方有東西主動推高電位（推挽輸出），立刻放開，
--       fault 鎖住（到 reset 為止不再送）
--     - 送 1（放開）卻在位元中間讀到 0 → 對方同時在送（collision），放開、放棄這個封包。線是 wired-AND，
--       送 0 的一方完全沒被干擾，它的封包照樣完整送到；兩方的標頭第一個位元就不同，最晚在標頭就分出勝負
--
--   送：tx_ready = '1' 時給 tx_start 一拍，tx_data 的 byte 0 ~ tx_len − 1 依序送出，最後自動加 CRC
--   收：收到標頭認得、每個 byte 的停止位元正確、CRC 相符的封包 → rx_valid 一拍，rx_data 放 byte 0 ~ LEN − 1
--       自己送的時候不收（單線會讀回自己的波形）
--
--   CRC-8：多項式 x^8 + x^2 + x + 1（0x07），初值 0xFF，依「線上送出的順序」逐位元計算，涵蓋標頭與資料
entity HW_6_serial is
    Generic (
        BIT_CYCLES    : positive := 2000;     -- 一個位元的 clk 數：100 MHz / 2000 = 50 kbps
        SETTLE_CYCLES : positive := 200;      -- 拉低後多久線一定要讀到 0（2 us）
        IDLE_BITS     : positive := 12;       -- 送之前線要連續閒置的位元數（要大於 ARM_BITS）
        HDR_A         : std_logic_vector(7 downto 0) := x"A6";   -- 認得的標頭（左方）
        LEN_A         : positive := 8;        -- 這種封包 CRC 之前的 byte 數（含標頭）
        HDR_B         : std_logic_vector(7 downto 0) := x"59";   -- 認得的標頭（右方）
        LEN_B         : positive := 8
    );
    Port (
        clk       : in  STD_LOGIC;
        reset     : in  STD_LOGIC;
        line_in   : in  STD_LOGIC;                      -- 線上的電位（'0' / '1'）
        drive_low : out STD_LOGIC;                      -- '1' = 拉低；'0' = 放開（高阻抗）
        tx_ready  : out STD_LOGIC;                      -- 現在可以送
        tx_start  : in  STD_LOGIC;                      -- tx_ready = '1' 時才接受
        tx_len    : in  integer range 1 to 8;           -- CRC 之前的 byte 數（含標頭）
        tx_data   : in  STD_LOGIC_VECTOR(63 downto 0);  -- byte k 在 bit 8k+7 .. 8k，byte 0 = 標頭
        tx_busy   : out STD_LOGIC;
        rx_valid  : out STD_LOGIC;                      -- 收到一個完整、CRC 正確的封包（一拍）
        rx_data   : out STD_LOGIC_VECTOR(63 downto 0);  -- 同 tx_data 的排法；下一個封包開始收之前不變
        rx_err    : out STD_LOGIC;                      -- 停止位元錯、CRC 錯、不認得的標頭、byte 之間斷掉（一拍）
        collision : out STD_LOGIC;                      -- 送的時候有人同時拉低（一拍）
        fault     : out STD_LOGIC                       -- 拉低卻讀到高電位：對方在推高電位，鎖住不再送
    );
end HW_6_serial;

architecture Behavioral of HW_6_serial is

    constant HALF_BIT : positive := BIT_CYCLES / 2;
    constant ARM_BITS : positive := 10;     -- 接收端閒置幾個位元才開始等起始位元（封包裡最長連續 9 個 1）
    constant IDLE_MAX : positive := IDLE_BITS * BIT_CYCLES;
    constant CRC_POLY : std_logic_vector(7 downto 0) := x"07";

    -- 線的同步與閒置計數
    signal ln_s1     : std_logic := '1';
    signal ln_s      : std_logic := '1';
    signal idle_cnt  : integer range 0 to IDLE_MAX := 0;   -- 線連續為 1 的 clk 數（飽和）
    signal line_idle : std_logic;                           -- 閒置滿 IDLE_BITS 個位元：可以送
    signal rx_armed  : std_logic;                           -- 閒置滿 ARM_BITS 個位元：可以開始等起始位元

    -- 送
    signal t_busy    : std_logic := '0';
    signal t_cnt     : integer range 0 to BIT_CYCLES - 1 := 0;   -- 位元內的 clk
    signal t_bit     : integer range 0 to 9 := 0;                -- 0 起始、1 ~ 8 資料、9 停止
    signal t_byte    : integer range 0 to 8 := 0;                -- 第幾個 byte（= t_len 時是 CRC）
    signal t_len     : integer range 1 to 8 := 1;
    signal t_sr      : std_logic_vector(7 downto 0) := (others => '1');   -- 正在送的 byte，bit 0 先出去
    signal t_buf     : std_logic_vector(63 downto 0) := (others => '0');  -- 還沒送的 byte，bit 15..8 是下一個
    signal t_crc     : std_logic_vector(7 downto 0) := (others => '1');
    signal t_val     : std_logic;                                -- 這個位元要送的值
    signal t_crc_nx  : std_logic_vector(7 downto 0);             -- t_crc 吃進 t_sr(0) 之後的值
    signal t_bit_end : std_logic;                                -- 這一拍是位元的最後一拍
    signal t_fault   : std_logic;                                -- 拉低卻讀到 1
    signal t_coll    : std_logic;                                -- 放開卻在位元中間讀到 0
    signal t_go      : std_logic;                                -- 接受 tx_start
    signal drv_reg   : std_logic := '0';
    signal fault_reg : std_logic := '0';

    -- 收
    type rx_state_t is (R_WAIT, R_IDLE, R_START, R_BITS, R_STOP, R_GAP);
    signal r_state   : rx_state_t := R_WAIT;
    signal r_cnt     : integer range 0 to 2 * BIT_CYCLES - 1 := 0;
    signal r_bit     : integer range 0 to 7 := 0;
    signal r_byte    : integer range 0 to 8 := 0;
    signal r_len     : integer range 1 to 8 := 1;               -- 標頭決定的長度（CRC 之前的 byte 數）
    signal r_sr      : std_logic_vector(7 downto 0) := (others => '0');
    signal r_buf     : std_logic_vector(63 downto 0) := (others => '0');
    signal r_crc     : std_logic_vector(7 downto 0) := (others => '1');
    signal r_crc_nx  : std_logic_vector(7 downto 0);            -- r_crc 吃進 ln_s 之後的值

    -- 收：組合邏輯判斷
    signal r_fall    : std_logic;   -- R_IDLE / R_GAP 看到起始位元的下降緣
    signal r_glitch  : std_logic;   -- 起始位元中間又變回 1
    signal r_sample  : std_logic;   -- 資料位元中間取樣
    signal r_stop_ck : std_logic;   -- 停止位元中間取樣
    signal r_frm_err : std_logic;   -- 停止位元是 0
    signal r_hdr_bad : std_logic;   -- 第一個 byte 不是認得的標頭
    signal r_done    : std_logic;   -- 一個 byte（含停止位元）收完，而且沒錯
    signal r_last    : std_logic;   -- 收完的是 CRC byte
    signal r_gap_to  : std_logic;   -- byte 之間等太久
    signal r_len_hdr : integer range 1 to 8;
    signal rx_ok     : std_logic := '0';
    signal rx_bad    : std_logic := '0';
    signal coll_reg  : std_logic := '0';

begin

    assert SETTLE_CYCLES < HALF_BIT
        report "SETTLE_CYCLES must be shorter than half a bit" severity failure;
    assert IDLE_BITS > ARM_BITS
        report "IDLE_BITS must be longer than ARM_BITS (10)" severity failure;
    assert LEN_A <= 8 and LEN_B <= 8
        report "Packets carry at most 8 bytes before the CRC" severity failure;

    --------------------------------------------------
    -- 線：兩級同步（'Z' / 'H' 讀成 1，同 HDMI 的 SDA）、閒置計數
    --------------------------------------------------
    process(clk)
    begin
        if rising_edge(clk) then
            if line_in = '0' then
                ln_s1 <= '0';
            else
                ln_s1 <= '1';
            end if;
            ln_s <= ln_s1;
        end if;
    end process;

    process(clk)
    begin
        if rising_edge(clk) then
            if reset = '1' or ln_s = '0' then
                idle_cnt <= 0;
            elsif idle_cnt /= IDLE_MAX then
                idle_cnt <= idle_cnt + 1;
            end if;
        end if;
    end process;

    line_idle <= '1' when idle_cnt = IDLE_MAX else '0';
    rx_armed  <= '1' when idle_cnt >= ARM_BITS * BIT_CYCLES else '0';

    --------------------------------------------------
    -- 送：判斷
    --------------------------------------------------
    t_val <= '0'      when t_bit = 0 else
             '1'      when t_bit = 9 else
             t_sr(0);

    t_crc_nx <= (t_crc(6 downto 0) & '0') xor CRC_POLY when (t_crc(7) xor t_sr(0)) = '1' else
                (t_crc(6 downto 0) & '0');

    t_bit_end <= '1' when t_busy = '1' and t_cnt = BIT_CYCLES - 1 else '0';

    -- 拉低之後 SETTLE_CYCLES 還讀到 1：對方推高電位。只在自己真的拉著的時候檢查（drv_reg 比 t_val 晚一拍，
    -- 同步再晚兩拍，SETTLE_CYCLES 遠大於這幾拍）
    t_fault <= '1' when t_busy = '1' and t_val = '0' and t_cnt = SETTLE_CYCLES and ln_s = '1' else '0';
    t_coll  <= '1' when t_busy = '1' and t_val = '1' and t_cnt = HALF_BIT and ln_s = '0' else '0';

    tx_ready <= '1' when t_busy = '0' and fault_reg = '0' and line_idle = '1' and r_state = R_IDLE else '0';
    t_go     <= '1' when tx_start = '1' and t_busy = '0' and fault_reg = '0' and line_idle = '1' and
                         r_state = R_IDLE else '0';

    --------------------------------------------------
    -- 送：暫存器
    --------------------------------------------------
    -- t_busy：送完最後一個 byte（CRC）的停止位元、或 fault / collision 時結束
    process(clk)
    begin
        if rising_edge(clk) then
            if reset = '1' or t_fault = '1' or t_coll = '1' then
                t_busy <= '0';
            elsif t_go = '1' then
                t_busy <= '1';
            elsif t_bit_end = '1' and t_bit = 9 and t_byte = t_len then
                t_busy <= '0';
            end if;
        end if;
    end process;

    -- 位元內計數、第幾個位元、第幾個 byte
    process(clk)
    begin
        if rising_edge(clk) then
            if reset = '1' or t_go = '1' then
                t_cnt  <= 0;
                t_bit  <= 0;
                t_byte <= 0;
            elsif t_bit_end = '1' and t_bit = 9 and t_byte = t_len then
                t_cnt  <= 0;                    -- CRC 送完，t_busy 同時變 0
                t_bit  <= 0;
            elsif t_bit_end = '1' and t_bit = 9 then
                t_cnt  <= 0;
                t_bit  <= 0;
                t_byte <= t_byte + 1;
            elsif t_bit_end = '1' then
                t_cnt  <= 0;
                t_bit  <= t_bit + 1;
            elsif t_busy = '1' then
                t_cnt  <= t_cnt + 1;
            end if;
        end if;
    end process;

    process(clk)
    begin
        if rising_edge(clk) then
            if t_go = '1' then
                t_len <= tx_len;
            end if;
        end if;
    end process;

    -- 移位：資料位元結束時右移；停止位元結束時換下一個 byte（最後一個是 CRC）
    process(clk)
    begin
        if rising_edge(clk) then
            if t_go = '1' then
                t_sr  <= tx_data(7 downto 0);
                t_buf <= tx_data;
            elsif t_bit_end = '1' and t_bit = 9 and t_byte + 1 = t_len then
                t_sr  <= t_crc;
            elsif t_bit_end = '1' and t_bit = 9 then
                t_sr  <= t_buf(15 downto 8);
                t_buf <= x"00" & t_buf(63 downto 8);
            elsif t_bit_end = '1' and t_bit >= 1 and t_bit <= 8 then
                t_sr  <= '1' & t_sr(7 downto 1);
            end if;
        end if;
    end process;

    -- CRC：資料位元結束時把送出去的位元算進去（CRC byte 本身不算）
    process(clk)
    begin
        if rising_edge(clk) then
            if t_go = '1' then
                t_crc <= x"FF";
            elsif t_bit_end = '1' and t_bit >= 1 and t_bit <= 8 and t_byte < t_len then
                t_crc <= t_crc_nx;
            end if;
        end if;
    end process;

    -- 腳位：只有「正在送、而且這個位元是 0」才拉低；fault 之後永遠放開
    process(clk)
    begin
        if rising_edge(clk) then
            if reset = '1' or fault_reg = '1' or t_fault = '1' or t_coll = '1' then
                drv_reg <= '0';
            elsif t_busy = '1' and t_val = '0' then
                drv_reg <= '1';
            else
                drv_reg <= '0';
            end if;
        end if;
    end process;

    process(clk)
    begin
        if rising_edge(clk) then
            if reset = '1' then
                fault_reg <= '0';
            elsif t_fault = '1' then
                fault_reg <= '1';
            end if;
        end if;
    end process;

    process(clk)
    begin
        if rising_edge(clk) then
            coll_reg <= t_coll and not reset;
        end if;
    end process;

    --------------------------------------------------
    -- 收：判斷（以位元中間為取樣點；起始位元的下降緣之後半個位元確認還是 0）
    --------------------------------------------------
    r_fall    <= '1' when (r_state = R_IDLE or r_state = R_GAP) and ln_s = '0' else '0';
    r_glitch  <= '1' when r_state = R_START and r_cnt = HALF_BIT - 1 and ln_s = '1' else '0';
    r_sample  <= '1' when r_state = R_BITS and r_cnt = BIT_CYCLES - 1 else '0';
    r_stop_ck <= '1' when r_state = R_STOP and r_cnt = BIT_CYCLES - 1 else '0';
    r_frm_err <= '1' when r_stop_ck = '1' and ln_s = '0' else '0';
    r_len_hdr <= LEN_A when r_sr = HDR_A else LEN_B;
    r_hdr_bad <= '1' when r_stop_ck = '1' and ln_s = '1' and r_byte = 0 and r_sr /= HDR_A and r_sr /= HDR_B
                 else '0';
    r_done    <= '1' when r_stop_ck = '1' and ln_s = '1' and r_hdr_bad = '0' else '0';
    r_last    <= '1' when r_done = '1' and r_byte /= 0 and r_byte = r_len else '0';
    r_gap_to  <= '1' when r_state = R_GAP and ln_s = '1' and r_cnt = 2 * BIT_CYCLES - 1 else '0';

    r_crc_nx <= (r_crc(6 downto 0) & '0') xor CRC_POLY when (r_crc(7) xor ln_s) = '1' else
                (r_crc(6 downto 0) & '0');

    --------------------------------------------------
    -- 收：暫存器
    --------------------------------------------------
    -- 狀態：自己在送時一律回到 R_WAIT（線上是自己的波形）；R_WAIT 等線閒置 ARM_BITS 個位元才開始等起始位元，
    --   所以一定是從封包的第一個起始位元開始收，不會從封包中間的某個 0 開始
    process(clk)
    begin
        if rising_edge(clk) then
            if reset = '1' or t_busy = '1' then
                r_state <= R_WAIT;
            else
                case r_state is
                    when R_WAIT =>
                        if rx_armed = '1' then
                            r_state <= R_IDLE;
                        end if;
                    when R_IDLE | R_GAP =>
                        if r_fall = '1' then
                            r_state <= R_START;
                        elsif r_gap_to = '1' then
                            r_state <= R_WAIT;
                        end if;
                    when R_START =>
                        if r_glitch = '1' then
                            r_state <= R_WAIT;
                        elsif r_cnt = HALF_BIT - 1 then
                            r_state <= R_BITS;
                        end if;
                    when R_BITS =>
                        if r_sample = '1' and r_bit = 7 then
                            r_state <= R_STOP;
                        end if;
                    when R_STOP =>
                        if r_frm_err = '1' or r_hdr_bad = '1' or r_last = '1' then
                            r_state <= R_WAIT;
                        elsif r_done = '1' then
                            r_state <= R_GAP;
                        end if;
                end case;
            end if;
        end if;
    end process;

    -- 計數：進入每個狀態時歸零
    process(clk)
    begin
        if rising_edge(clk) then
            if reset = '1' or t_busy = '1' or r_fall = '1' or r_sample = '1' or r_stop_ck = '1' or r_gap_to = '1' or
               (r_state = R_START and r_cnt = HALF_BIT - 1) or r_state = R_WAIT or r_state = R_IDLE then
                r_cnt <= 0;
            else
                r_cnt <= r_cnt + 1;
            end if;
        end if;
    end process;

    process(clk)
    begin
        if rising_edge(clk) then
            if r_state = R_START then
                r_bit <= 0;
            elsif r_sample = '1' and r_bit /= 7 then
                r_bit <= r_bit + 1;
            end if;
        end if;
    end process;

    -- 第幾個 byte：每個封包的第一個起始位元歸零，每收完一個 byte 加 1
    process(clk)
    begin
        if rising_edge(clk) then
            if r_state = R_IDLE then
                r_byte <= 0;
            elsif r_done = '1' and r_last = '0' then
                r_byte <= r_byte + 1;
            end if;
        end if;
    end process;

    process(clk)
    begin
        if rising_edge(clk) then
            if r_done = '1' and r_byte = 0 then
                r_len <= r_len_hdr;
            end if;
        end if;
    end process;

    process(clk)
    begin
        if rising_edge(clk) then
            if r_sample = '1' then
                r_sr <= ln_s & r_sr(7 downto 1);
            end if;
        end if;
    end process;

    -- CRC：標頭一定算；之後的 byte 只算 CRC 之前的
    process(clk)
    begin
        if rising_edge(clk) then
            if r_state = R_IDLE then
                r_crc <= x"FF";
            elsif r_sample = '1' and (r_byte = 0 or r_byte < r_len) then
                r_crc <= r_crc_nx;
            end if;
        end if;
    end process;

    -- 收到的 byte 依序放進 r_buf（CRC byte 不放）
    g_buf : for k in 0 to 7 generate
        process(clk)
        begin
            if rising_edge(clk) then
                if r_done = '1' and r_last = '0' and r_byte = k then
                    r_buf(8 * k + 7 downto 8 * k) <= r_sr;
                end if;
            end if;
        end process;
    end generate;

    -- 結果
    process(clk)
    begin
        if rising_edge(clk) then
            if reset = '1' or t_busy = '1' then
                rx_ok  <= '0';
                rx_bad <= '0';
            else
                if r_last = '1' and r_sr = r_crc then
                    rx_ok <= '1';
                else
                    rx_ok <= '0';
                end if;
                if (r_last = '1' and r_sr /= r_crc) or r_frm_err = '1' or r_hdr_bad = '1' or r_gap_to = '1' or
                   (r_glitch = '1' and r_byte /= 0) then
                    rx_bad <= '1';
                else
                    rx_bad <= '0';
                end if;
            end if;
        end if;
    end process;

    drive_low <= drv_reg;
    tx_busy   <= t_busy;
    rx_valid  <= rx_ok;
    rx_data   <= r_buf;
    rx_err    <= rx_bad;
    collision <= coll_reg;
    fault     <= fault_reg;

end Behavioral;
