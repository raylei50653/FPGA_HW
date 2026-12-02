library IEEE;
use IEEE.STD_LOGIC_1164.ALL;
use IEEE.NUMERIC_STD.ALL;

-- HW6 板對板連線協定：對稱的 lockstep（規格見 HW6/SPEC.md §13）
--
--   兩塊板子地位相同，都跑同一份 HW_6_game；SW1 只決定自己是左方還是右方玩家。線上只傳「自己這一方的輸入」，
--   兩邊用完全相同的輸入、從同一個起點一幀一幀推進遊戲，所以兩邊算出來的球、球拍、比分永遠一樣（lockstep）。
--
--   每幀的輸入 5 bit：bit 0 上、bit 1 下、bit 2 發球（這一幀之前按過）、bit 3 SW3、bit 4 SW2
--   （起始球速與多球模式都用左方的 SW3、SW2）
--
--   lockstep（SPEC §13.5）：
--     G   下一個要執行的遊戲幀
--     NL  本板已經記下的最新一幀輸入（本板輸入延遲 INPUT_DELAY 幀才生效，讓對方來得及收到）
--     RK  已經收到的對方輸入（G 之後連續到 RK 都有）
--     每個 frame_tick：G <= RK 才執行第 G 幀（game_tick），否則這一幀停住等對方；
--                      再把本板目前的輸入記成第 NL + 1 幀（最多領先 G 共 INPUT_DELAY 幀），然後送出封包
--     封包帶「最新的 8 幀」輸入，掉了幾包，後面的封包會補上；兩邊互相等，所以落後永遠不超過 2 × INPUT_DELAY + 1 幀
--
--   開局同步（SPEC §13.6）：SYNC 時遊戲 reset，封包帶 run = 0 與 heard（這次 SYNC 之後聽過對方的 SYNC）
--     SYNC 收到對方 SYNC        → heard = 1；對方 heard = 1 就進入 RUN
--     SYNC 收到對方 RUN         → 自己 heard = 1 才進入 RUN（對方是聽到我這次的 SYNC 才開始的，一定是新的一局）
--     RUN  收到對方 SYNC、heard = 0 → 對方重新開機或按了 BTNC：回到 SYNC（heard = 1），兩邊一起重新開局
--     RUN  收到的幀號接不上      → 不該發生；回到 SYNC 重新開局
--
--   確認之前不拉線（SPEC §13.3）：
--     - LOST_FRAMES 幀內沒聽過對方（剛開機、線沒接、對方沒開）時，每 PROBE_FRAMES 幀才送一次（探測）；
--       聽到對方之後才每幀送
--     - 線路層（HW_6_serial）：只拉低不推高、拉之前要閒置、拉低卻讀到高電位就鎖住（fault）
--     - 收到和自己同一方的封包 → 兩塊 SW1 撥成同一邊，conflict：不再送，直到收到另一方的封包或 reset
--
--   封包：標頭（左方 HDR_L、右方 HDR_R）+ 7 byte + CRC，bit 編號從標頭後面的第一個 byte 算起：
--     bit 0      run
--     bit 1      heard
--     bit 7..2   0
--     bit 15..8  n：這一包裡最新的那一幀（= NL）
--     bit 55..16 第 n − i 幀的輸入在 bit 5i+20 .. 5i+16（i = 0 ~ 7）
entity HW_6_link is
    Generic (
        BIT_CYCLES    : positive := 2000;   -- 50 kbps
        SETTLE_CYCLES : positive := 200;    -- 2 us
        IDLE_BITS     : positive := 12;
        PROBE_FRAMES  : positive := 8;      -- 沒聽到對方時，每 8 幀（約 134 ms）探測一次
        LOST_FRAMES   : positive := 30;     -- 30 幀（約 0.5 s）沒收到對方的封包就算斷線
        INPUT_DELAY   : positive := 2       -- 本板輸入延遲幾幀才生效（1 ~ 3）
    );
    Port (
        clk        : in  STD_LOGIC;
        reset      : in  STD_LOGIC;
        enabled    : in  STD_LOGIC;                      -- 已同步的 SW0：'1' = 開啟通訊
        side       : in  STD_LOGIC;                      -- 已同步的 SW1：'1' = 左方、'0' = 右方
        frame_tick : in  STD_LOGIC;                      -- 本板的幀節拍（垂直遮沒開頭）
        -- 本板玩家
        lk_up      : in  STD_LOGIC;                      -- 上 / 下鍵電位
        lk_dn      : in  STD_LOGIC;
        lk_press   : in  STD_LOGIC;                      -- 發球鍵按下（一拍）
        lk_sw      : in  STD_LOGIC;                      -- SW3
        lk_multi   : in  STD_LOGIC;                      -- SW2
        -- 給遊戲
        game_rst   : out STD_LOGIC;                      -- SYNC 時把遊戲停在 reset
        game_tick  : out STD_LOGIC;                      -- 執行一幀（= frame_tick，且這一幀兩邊的輸入都到了）
        in_l       : out STD_LOGIC_VECTOR(4 downto 0);   -- game_tick 那一拍：左方、右方這一幀的輸入
        in_r       : out STD_LOGIC_VECTOR(4 downto 0);
        frame_no   : out unsigned(7 downto 0);           -- G（除錯、測試用）
        -- 狀態
        link_up    : out STD_LOGIC;                      -- RUN 而且最近有收到對方的封包
        conflict   : out STD_LOGIC;                      -- 兩塊撥成同一邊
        fault      : out STD_LOGIC;                      -- 線被別的東西推高電位
        -- 連線診斷（SW7，SPEC §10.4）
        dg_tx      : out STD_LOGIC;                      -- 正在送（電位）
        dg_rx_ok   : out STD_LOGIC;                      -- 收到對方正確的封包（一拍）
        dg_rx_err  : out STD_LOGIC;                      -- 收到壞的封包（一拍）
        dg_coll    : out STD_LOGIC;                      -- 送的時候碰撞（一拍）
        -- 腳位
        line_in    : in  STD_LOGIC;
        drive_low  : out STD_LOGIC
    );
end HW_6_link;

architecture Behavioral of HW_6_link is

    constant HDR_L : std_logic_vector(7 downto 0) := x"A6";
    constant HDR_R : std_logic_vector(7 downto 0) := x"59";
    constant LEN   : positive := 8;                 -- 標頭 + 7 byte
    constant D     : natural  := INPUT_DELAY;

    type buf_t is array (0 to 15) of std_logic_vector(4 downto 0);   -- 以幀號的低 4 bit 為索引
    type win_t is array (0 to 7) of std_logic_vector(4 downto 0);    -- 封包裡的 8 幀，0 = 最新

    -- SW1 改變時整個協定重來
    signal side_d    : std_logic := '0';
    signal board_rst : std_logic;
    signal lrst      : std_logic;
    signal hdr_me    : std_logic_vector(7 downto 0);
    signal hdr_peer  : std_logic_vector(7 downto 0);

    -- 線路層
    signal tx_ready  : std_logic;
    signal tx_start  : std_logic;
    signal tx_data   : std_logic_vector(63 downto 0);
    signal rx_valid  : std_logic;
    signal rx_data   : std_logic_vector(63 downto 0);
    signal coll      : std_logic;
    signal tx_busy   : std_logic;
    signal rx_err    : std_logic;
    signal fault_i   : std_logic;
    signal serial_drv : std_logic;

    -- 收到的封包
    signal rx_peer   : std_logic;                   -- 對方的封包
    signal rx_self   : std_logic;                   -- 和自己同一方的封包：conflict
    signal p_run     : std_logic;
    signal p_heard   : std_logic;
    signal p_n       : unsigned(7 downto 0);
    signal p_win     : win_t;
    signal p_ahead   : unsigned(7 downto 0);        -- p_n − RK
    signal rx_new    : std_logic;                   -- RUN：帶來新的幀
    signal rx_gap    : std_logic;                   -- RUN：幀號接不上

    -- 開局同步
    signal run       : std_logic := '0';
    signal act       : std_logic := '0';            -- 遊戲在跑：run 只在 frame_tick 才生效，遊戲不會在畫面中間被 reset
    signal restart   : std_logic := '0';            -- 上個 frame_tick 之後回過 SYNC：下一個 frame_tick 一定要 reset 遊戲
    signal heard     : std_logic := '0';
    signal conf      : std_logic := '0';
    signal go_run    : std_logic;
    signal go_sync   : std_logic;                   -- 對方重新開局（heard 設 1）
    signal go_resync : std_logic;                   -- 幀號接不上（heard 設 0）

    -- lockstep
    signal g         : unsigned(7 downto 0) := to_unsigned(0, 8);
    signal nl        : unsigned(7 downto 0) := to_unsigned(D - 1, 8);
    signal rk        : unsigned(7 downto 0) := to_unsigned(D - 1, 8);
    signal lbuf      : buf_t := (others => (others => '0'));
    signal rbuf      : buf_t := (others => (others => '0'));
    signal press_p   : std_logic := '0';            -- 上次記錄之後按過發球
    signal hold      : std_logic;                   -- SYNC 中：lockstep 的暫存器都停在起點
    signal rk_g      : unsigned(7 downto 0);        -- RK − G
    signal nl_g      : unsigned(7 downto 0);        -- NL − G
    signal exec      : std_logic;                   -- 這一幀可以執行
    signal capture   : std_logic;                   -- 這一幀記下本板輸入
    signal cur_in    : std_logic_vector(4 downto 0);
    signal win       : win_t;                       -- 要送的 8 幀

    -- 送
    signal rx_age    : integer range 0 to LOST_FRAMES := LOST_FRAMES;   -- 多少幀沒收到對方的封包
    signal fresh     : std_logic;
    signal probe     : integer range 0 to PROBE_FRAMES - 1 := 0;
    signal tx_pend   : std_logic := '0';

begin

    assert INPUT_DELAY <= 3
        report "INPUT_DELAY must be 1 to 3 (the packet carries 8 frames)" severity failure;

    process(clk)
    begin
        if rising_edge(clk) then
            side_d <= side;
        end if;
    end process;

    board_rst <= '1' when reset = '1' or side /= side_d else '0';
    lrst     <= board_rst or not enabled;
    hdr_me   <= HDR_L when side = '1' else HDR_R;
    hdr_peer <= HDR_R when side = '1' else HDR_L;

    --------------------------------------------------
    -- 線路層
    --------------------------------------------------
    u_serial : entity work.HW_6_serial
        generic map (
            BIT_CYCLES => BIT_CYCLES, SETTLE_CYCLES => SETTLE_CYCLES, IDLE_BITS => IDLE_BITS,
            HDR_A => HDR_L, LEN_A => LEN, HDR_B => HDR_R, LEN_B => LEN
        )
        port map (
            clk => clk, reset => lrst, line_in => line_in, drive_low => serial_drv,
            tx_ready => tx_ready, tx_start => tx_start, tx_len => LEN, tx_data => tx_data, tx_busy => tx_busy,
            rx_valid => rx_valid, rx_data => rx_data, rx_err => rx_err, collision => coll, fault => fault_i
        );
    drive_low <= serial_drv and enabled;

    --------------------------------------------------
    -- 收到的封包
    --------------------------------------------------
    rx_peer <= '1' when rx_valid = '1' and rx_data(7 downto 0) = hdr_peer and lrst = '0' else '0';
    rx_self <= '1' when rx_valid = '1' and rx_data(7 downto 0) = hdr_me and lrst = '0' else '0';
    p_run   <= rx_data(8);
    p_heard <= rx_data(9);
    p_n     <= unsigned(rx_data(23 downto 16));
    g_pwin : for i in 0 to 7 generate
        p_win(i) <= rx_data(5 * i + 28 downto 5 * i + 24);
    end generate;

    p_ahead <= p_n - rk;
    rx_new  <= '1' when rx_peer = '1' and run = '1' and p_run = '1' and
                        p_ahead /= 0 and p_ahead <= 8 else '0';
    rx_gap  <= '1' when rx_peer = '1' and run = '1' and p_run = '1' and
                        p_ahead > 8 and p_ahead(7) = '0' else '0';

    --------------------------------------------------
    -- 開局同步
    --------------------------------------------------
    go_run    <= '1' when run = '0' and conf = '0' and rx_peer = '1' and
                          ((p_run = '0' and p_heard = '1') or (p_run = '1' and heard = '1')) else '0';
    go_sync   <= '1' when run = '1' and rx_peer = '1' and p_run = '0' and p_heard = '0' else '0';
    go_resync <= rx_gap;

    process(clk)
    begin
        if rising_edge(clk) then
            if lrst = '1' or go_sync = '1' or go_resync = '1' or conf = '1' or rx_self = '1' then
                run <= '0';
            elsif go_run = '1' then
                run <= '1';
            end if;
        end if;
    end process;

    -- act：run 的變化等到本板的 frame_tick（垂直遮沒）才生效。開局後第一個 frame_tick 只把 act 設起來，
    --   下一個 frame_tick 才執行第 0 幀；重新開局時遊戲也是在 frame_tick 之後才 reset（BTNC 例外，立刻 reset）
    process(clk)
    begin
        if rising_edge(clk) then
            if board_rst = '1' then
                act <= '0';
            elsif frame_tick = '1' then
                act <= run and enabled and not go_sync and not go_resync and not restart;
            end if;
        end if;
    end process;

    -- 回到 SYNC 或關閉 SW0 後，至少在下一個 frame_tick reset 一次遊戲，避免畫面中途跳動
    process(clk)
    begin
        if rising_edge(clk) then
            if board_rst = '1' or frame_tick = '1' then
                restart <= '0';
            elsif enabled = '0' or go_sync = '1' or go_resync = '1' then
                restart <= '1';
            end if;
        end if;
    end process;

    -- heard：這次 SYNC 之後聽過對方的 SYNC
    process(clk)
    begin
        if rising_edge(clk) then
            if lrst = '1' or go_resync = '1' then
                heard <= '0';
            elsif go_sync = '1' then
                heard <= '1';
            elsif run = '0' and rx_peer = '1' and p_run = '0' then
                heard <= '1';
            end if;
        end if;
    end process;

    process(clk)
    begin
        if rising_edge(clk) then
            if lrst = '1' or rx_peer = '1' then     -- 對方把 SW1 撥回來了：又收得到另一方的封包
                conf <= '0';
            elsif rx_self = '1' then
                conf <= '1';
            end if;
        end if;
    end process;

    --------------------------------------------------
    -- lockstep：判斷
    --------------------------------------------------
    hold    <= '1' when run = '0' or go_sync = '1' or go_resync = '1' else '0';
    rk_g    <= rk - g;
    nl_g    <= nl - g;
    exec    <= '1' when run = '1' and act = '1' and rk_g(7) = '0' and
                        lrst = '0' and restart = '0' else '0';                     -- G <= RK
    capture <= '1' when frame_tick = '1' and run = '1' and
                        ((exec = '1' and nl_g <= D) or nl_g < D) else '0';           -- NL + 1 <= G' + D
    cur_in  <= lk_multi & lk_sw & (press_p or lk_press) & lk_dn & lk_up;

    g_win : for i in 0 to 7 generate
        win(i) <= lbuf(to_integer(nl(3 downto 0) - to_unsigned(i, 4)));
    end generate;

    --------------------------------------------------
    -- lockstep：暫存器（SYNC 中全部停在起點：G = 0、第 0 ~ D−1 幀兩邊都當成沒按）
    --------------------------------------------------
    process(clk)
    begin
        if rising_edge(clk) then
            if lrst = '1' or hold = '1' then
                g <= to_unsigned(0, 8);
            elsif frame_tick = '1' and exec = '1' then
                g <= g + 1;
            end if;
        end if;
    end process;

    process(clk)
    begin
        if rising_edge(clk) then
            if lrst = '1' or hold = '1' then
                nl <= to_unsigned(D - 1, 8);
            elsif capture = '1' then
                nl <= nl + 1;
            end if;
        end if;
    end process;

    process(clk)
    begin
        if rising_edge(clk) then
            if lrst = '1' or hold = '1' then
                rk <= to_unsigned(D - 1, 8);
            elsif rx_new = '1' then
                rk <= p_n;
            end if;
        end if;
    end process;

    process(clk)
    begin
        if rising_edge(clk) then
            if lrst = '1' or hold = '1' or capture = '1' then
                press_p <= '0';
            elsif lk_press = '1' then
                press_p <= '1';
            end if;
        end if;
    end process;

    -- 本板輸入：記在第 NL + 1 幀的位置
    g_lbuf : for k in 0 to 15 generate
        process(clk)
        begin
            if rising_edge(clk) then
                if lrst = '1' or hold = '1' then
                    lbuf(k) <= (others => '0');
                elsif capture = '1' and nl(3 downto 0) + 1 = k then
                    lbuf(k) <= cur_in;
                end if;
            end if;
        end process;
    end generate;

    -- 對方輸入：封包裡第 n − i 幀寫進索引 (n − i) mod 16（舊的幀重寫一次，值不會變）
    g_rbuf : for k in 0 to 15 generate
        signal i_k : unsigned(3 downto 0);
    begin
        i_k <= p_n(3 downto 0) - to_unsigned(k, 4);
        process(clk)
        begin
            if rising_edge(clk) then
                if lrst = '1' or hold = '1' then
                    rbuf(k) <= (others => '0');
                elsif rx_new = '1' and i_k <= 7 then
                    rbuf(k) <= p_win(to_integer(i_k));
                end if;
            end if;
        end process;
    end generate;

    --------------------------------------------------
    -- 送：聽到對方之後每幀送；沒聽到就每 PROBE_FRAMES 幀探測一次；被碰撞打斷就等線閒置再送
    --------------------------------------------------
    process(clk)
    begin
        if rising_edge(clk) then
            if lrst = '1' then
                rx_age <= LOST_FRAMES;
            elsif rx_peer = '1' then
                rx_age <= 0;
            elsif frame_tick = '1' and rx_age /= LOST_FRAMES then
                rx_age <= rx_age + 1;
            end if;
        end if;
    end process;

    fresh <= '1' when rx_age /= LOST_FRAMES else '0';

    process(clk)
    begin
        if rising_edge(clk) then
            if lrst = '1' then
                probe <= 0;
            elsif frame_tick = '1' and probe = PROBE_FRAMES - 1 then
                probe <= 0;
            elsif frame_tick = '1' then
                probe <= probe + 1;
            end if;
        end if;
    end process;

    process(clk)
    begin
        if rising_edge(clk) then
            if lrst = '1' or conf = '1' then
                tx_pend <= '0';
            elsif frame_tick = '1' and (fresh = '1' or probe = 0) then
                tx_pend <= '1';
            elsif tx_start = '1' then
                tx_pend <= '0';
            elsif coll = '1' then
                tx_pend <= '1';
            end if;
        end if;
    end process;

    tx_start <= '1' when tx_pend = '1' and tx_ready = '1' and lrst = '0' and conf = '0' else '0';
    tx_data  <= win(7) & win(6) & win(5) & win(4) & win(3) & win(2) & win(1) & win(0) &
                std_logic_vector(nl) & "000000" & heard & run & hdr_me;

    --------------------------------------------------
    -- 輸出
    --------------------------------------------------
    game_rst  <= not act;
    game_tick <= frame_tick and exec;
    in_l      <= lbuf(to_integer(g(3 downto 0))) when side = '1' else rbuf(to_integer(g(3 downto 0)));
    in_r      <= rbuf(to_integer(g(3 downto 0))) when side = '1' else lbuf(to_integer(g(3 downto 0)));
    frame_no  <= g;
    link_up   <= act and fresh and not lrst and not restart;
    conflict  <= conf;
    fault     <= fault_i;
    dg_tx     <= tx_busy;
    dg_rx_ok  <= rx_peer;
    dg_rx_err <= rx_err;
    dg_coll   <= coll;

end Behavioral;
