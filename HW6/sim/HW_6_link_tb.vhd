library IEEE;
use IEEE.STD_LOGIC_1164.ALL;
use IEEE.NUMERIC_STD.ALL;

-- HW6 板對板連線測試檔（驗證計畫見 HW6/SPEC.md §15.2）
--   兩個 HW_6_link（a = 左方、b = 右方）接在同一條模擬線上：線上只要有人拉低就是 0，否則是上拉的 1。
--   兩塊板子的幀週期不同（FA、FB，差 1.4 %，比實際的振盪器誤差大很多），模擬兩塊板子各自的時脈。
--   測試檔可以：剪斷線（cut）、注入短暫的低電位雜訊（glitch）、把線一直拉低（stuck）、
--   用「推挽的高電位」頂住整條線（push，模擬對面燒了別的設計）。
--
--   lockstep 的重點檢查：兩塊板子每執行一幀（game_tick），測試檔記下那一幀送進遊戲的左方、右方輸入；
--   同一局裡兩邊的紀錄必須逐幀完全相同（log_a(k) = log_b(k)），兩邊的遊戲才會算出同樣的結果。
--   開局同步（game_rst）時紀錄從頭開始。
--
--   全程檢查（monitor，只看 port 與線上的波形）：
--     - 封包的開始 = 某塊板子停了超過 12 個位元之後又開始拉低
--     - 被推高電位時，拉低的時間不超過 SETTLE + 幾拍，之後再也不拉
--   （xsim 2018.3 的 external name 遇到同一個 entity 例化兩次時會指錯 instance，所以這裡不用 external name）
--   需以 VHDL 2008 編譯，最後印出 PASS / FAIL
entity HW_6_link_tb is
end HW_6_link_tb;

architecture sim of HW_6_link_tb is

    constant T       : time     := 10 ns;
    constant BITC    : positive := 40;      -- 一個位元 40 clk（設計預設 2000，縮短讓模擬快）
    constant SETTLE  : positive := 8;
    constant PROBE   : positive := 4;
    constant LOST    : positive := 6;
    constant DLY     : positive := 2;       -- INPUT_DELAY
    constant FA      : positive := 10000;   -- a 的幀週期（clk）：一包 90 位元 = 3600 clk
    constant FB      : positive := 10139;   -- b 的幀週期，比 a 慢 1.4 %
    constant NLOG    : positive := 4096;

    signal clk       : std_logic := '0';
    signal rst_a     : std_logic := '1';
    signal rst_b     : std_logic := '1';
    signal done      : boolean := false;

    signal side_a    : std_logic := '1';
    signal side_b    : std_logic := '0';
    signal enable_a  : std_logic := '0';
    signal enable_b  : std_logic := '0';
    signal ft_a      : std_logic := '0';
    signal ft_b      : std_logic := '0';
    signal up_a, dn_a, pr_a, sw_a, mu_a : std_logic := '0';   -- a 的本板輸入（mu = SW2）
    signal up_b, dn_b, pr_b, sw_b, mu_b : std_logic := '0';
    signal grst_a    : std_logic;
    signal grst_b    : std_logic;
    signal gt_a      : std_logic;
    signal gt_b      : std_logic;
    signal inl_a, inr_a, inl_b, inr_b : std_logic_vector(4 downto 0);
    signal fn_a      : unsigned(7 downto 0);
    signal fn_b      : unsigned(7 downto 0);
    signal link_a    : std_logic;
    signal link_b    : std_logic;
    signal conf_a    : std_logic;
    signal conf_b    : std_logic;
    signal fault_a   : std_logic;
    signal fault_b   : std_logic;
    signal drv_a     : std_logic;
    signal drv_b     : std_logic;
    signal in_a      : std_logic;
    signal in_b      : std_logic;
    signal rx_ok_a, rx_ok_b, rx_err_a, rx_err_b : std_logic;

    -- 線的模型
    signal cut       : boolean := false;    -- 剪斷：兩邊各自只看到自己
    signal glitch    : boolean := false;    -- 短暫拉低（雜訊）
    signal stuck     : boolean := false;    -- 一直拉低
    signal push      : boolean := false;    -- 推挽高電位頂住整條線（比 FPGA 的拉低強）

    -- 每幀送進遊戲的輸入：bit 9..5 左方、4..0 右方（各自 bit 0 上、1 下、2 發球、3 SW3、4 SW2）
    type log_t is array (0 to NLOG - 1) of std_logic_vector(9 downto 0);
    signal log_a     : log_t := (others => (others => 'U'));
    signal log_b     : log_t := (others => (others => 'U'));
    signal cnt_a     : natural := 0;        -- 這一局執行了幾幀
    signal cnt_b     : natural := 0;
    signal starts_a  : natural := 0;        -- 開局同步了幾次（game_rst 放開）
    signal starts_b  : natural := 0;
    signal fn_err    : natural := 0;        -- frame_no 和執行幀數對不上

    -- 統計（monitor 寫）
    signal n_tx_a    : natural := 0;
    signal n_tx_b    : natural := 0;
    signal fight_max : natural := 0;        -- push 時 a 或 b 拉低最久幾拍
    signal n_fight   : natural := 0;        -- push 時開始拉低的次數

begin

    a : entity work.HW_6_link
        generic map (BIT_CYCLES => BITC, SETTLE_CYCLES => SETTLE, PROBE_FRAMES => PROBE,
                     LOST_FRAMES => LOST, INPUT_DELAY => DLY)
        port map (clk => clk, reset => rst_a, enabled => enable_a, side => side_a, frame_tick => ft_a,
                  lk_up => up_a, lk_dn => dn_a, lk_press => pr_a, lk_sw => sw_a, lk_multi => mu_a,
                  game_rst => grst_a, game_tick => gt_a, in_l => inl_a, in_r => inr_a, frame_no => fn_a,
                  link_up => link_a, conflict => conf_a, fault => fault_a, dg_rx_ok => rx_ok_a,
                  dg_rx_err => rx_err_a, line_in => in_a, drive_low => drv_a);

    b : entity work.HW_6_link
        generic map (BIT_CYCLES => BITC, SETTLE_CYCLES => SETTLE, PROBE_FRAMES => PROBE,
                     LOST_FRAMES => LOST, INPUT_DELAY => DLY)
        port map (clk => clk, reset => rst_b, enabled => enable_b, side => side_b, frame_tick => ft_b,
                  lk_up => up_b, lk_dn => dn_b, lk_press => pr_b, lk_sw => sw_b, lk_multi => mu_b,
                  game_rst => grst_b, game_tick => gt_b, in_l => inl_b, in_r => inr_b, frame_no => fn_b,
                  link_up => link_b, conflict => conf_b, fault => fault_b, dg_rx_ok => rx_ok_b,
                  dg_rx_err => rx_err_b, line_in => in_b, drive_low => drv_b);

    clk <= not clk after T / 2 when not done;

    -- 線：push 最強；其次任何人拉低就是 0；剪斷時兩邊各自是一段線
    in_a <= '1' when push else
            '0' when drv_a = '1' or glitch or stuck or (not cut and drv_b = '1') else '1';
    in_b <= '1' when push else
            '0' when drv_b = '1' or (not cut and (drv_a = '1' or glitch or stuck)) else '1';

    process(clk)
    begin
        if falling_edge(clk) then
            assert enable_a = '1' or (drv_a = '0' and gt_a = '0' and link_a = '0' and rx_ok_a = '0' and rx_err_a = '0')
                report "left board communicated with SW0 down" severity failure;
            assert enable_b = '1' or (drv_b = '0' and gt_b = '0' and link_b = '0' and rx_ok_b = '0' and rx_err_b = '0')
                report "right board communicated with SW0 down" severity failure;
        end if;
    end process;

    -- 兩塊板子各自的幀節拍
    process
    begin
        wait until rst_a = '0';
        loop
            for i in 1 to FA - 1 loop
                wait until rising_edge(clk);
            end loop;
            ft_a <= '1';
            wait until rising_edge(clk);
            ft_a <= '0';
            exit when done;
        end loop;
        wait;
    end process;

    process
    begin
        wait until rst_b = '0';
        wait for 1234 * T;
        loop
            for i in 1 to FB - 1 loop
                wait until rising_edge(clk);
            end loop;
            ft_b <= '1';
            wait until rising_edge(clk);
            ft_b <= '0';
            exit when done;
        end loop;
        wait;
    end process;

    --------------------------------------------------
    -- 紀錄每塊板子每幀送進遊戲的輸入
    --------------------------------------------------
    rec : process
        variable ca, cb : natural := 0;
        variable sa, sb : natural := 0;
        variable ra, rb : std_logic := '1';
        variable fe     : natural := 0;
    begin
        loop
            wait until rising_edge(clk) or done;
            exit when done;
            if grst_a = '1' then
                ca := 0;
            elsif ra = '1' then
                sa := sa + 1;                       -- game_rst 剛放開：新的一局
            end if;
            ra := grst_a;
            if grst_b = '1' then
                cb := 0;
            elsif rb = '1' then
                sb := sb + 1;
            end if;
            rb := grst_b;
            if gt_a = '1' then
                if to_integer(fn_a) /= ca mod 256 then
                    fe := fe + 1;
                end if;
                if ca < NLOG then
                    log_a(ca) <= inl_a & inr_a;
                end if;
                ca := ca + 1;
            end if;
            if gt_b = '1' then
                if to_integer(fn_b) /= cb mod 256 then
                    fe := fe + 1;
                end if;
                if cb < NLOG then
                    log_b(cb) <= inl_b & inr_b;
                end if;
                cb := cb + 1;
            end if;
            cnt_a <= ca;
            cnt_b <= cb;
            starts_a <= sa;
            starts_b <= sb;
            fn_err <= fe;
        end loop;
        wait;
    end process;

    --------------------------------------------------
    -- monitor：封包的開始
    --------------------------------------------------
    mon : process
        constant QUIET : natural := 12 * BITC;
        variable idle_a : natural := QUIET;
        variable idle_b : natural := QUIET;
    begin
        loop
            wait until rising_edge(clk) or done;
            exit when done;
            if drv_a = '1' then
                if idle_a >= QUIET then
                    n_tx_a <= n_tx_a + 1;
                end if;
                idle_a := 0;
            elsif idle_a < QUIET then
                idle_a := idle_a + 1;
            end if;
            if drv_b = '1' then
                if idle_b >= QUIET then
                    n_tx_b <= n_tx_b + 1;
                end if;
                idle_b := 0;
            elsif idle_b < QUIET then
                idle_b := idle_b + 1;
            end if;
        end loop;
        wait;
    end process;

    -- 被推高電位時，拉低最多幾拍
    fight : process
        variable len : natural := 0;
        variable mx  : natural := 0;
        variable n   : natural := 0;
    begin
        loop
            wait until rising_edge(clk) or done;
            exit when done;
            if push and (drv_a = '1' or drv_b = '1') then
                if len = 0 then
                    n := n + 1;
                end if;
                len := len + 1;
                if len > mx then
                    mx := len;
                end if;
            else
                len := 0;
            end if;
            fight_max <= mx;
            n_fight   <= n;
        end loop;
        wait;
    end process;

    --------------------------------------------------
    -- 測試流程
    --------------------------------------------------
    stim : process
        variable errors : natural := 0;
        variable n0, n1 : natural;
        variable c0     : natural;

        procedure check(cond : boolean; msg : string) is
        begin
            if not cond then
                errors := errors + 1;
                report "FAIL: " & msg severity error;
            end if;
        end procedure;

        procedure frames_a(n : natural) is
        begin
            for i in 1 to n loop
                wait until rising_edge(clk) and ft_a = '1';
            end loop;
        end procedure;

        -- 兩邊這一局的紀錄逐幀相同
        procedure check_same(msg : string) is
            variable n, bad : natural := 0;
        begin
            n := cnt_a;
            if cnt_b < n then
                n := cnt_b;
            end if;
            if n > NLOG then
                n := NLOG;
            end if;
            for k in 0 to n - 1 loop
                if log_a(k) /= log_b(k) then
                    if bad < 5 then
                        report msg & ": frame " & integer'image(k) & " inputs differ" severity error;
                    end if;
                    bad := bad + 1;
                end if;
            end loop;
            check(bad = 0, msg & ": " & integer'image(bad) & " of " & integer'image(n) &
                           " frames got different inputs on the two boards");
        end procedure;

        -- 這一局從第 k0 幀起，某個 bit 為 1 的幀數（在 a 的紀錄裡）
        impure function count_bit(k0, bitn : natural) return natural is
            variable c : natural := 0;
        begin
            for k in k0 to cnt_a - 1 loop
                if k < NLOG and log_a(k)(bitn) = '1' then
                    c := c + 1;
                end if;
            end loop;
            return c;
        end function;

        procedure press(signal p : out std_logic) is
        begin
            wait until rising_edge(clk);
            p <= '1';
            wait until rising_edge(clk);
            p <= '0';
        end procedure;

    begin
        wait for 10 * T;
        wait until rising_edge(clk);

        -- SW0 都撥下：即使兩板已開機且接線，也沒有探測封包
        rst_a <= '0';
        rst_b <= '0';
        frames_a(2 * PROBE);
        check(n_tx_a = 0 and n_tx_b = 0, "neither board should probe with both switches down");

        -- 1. 對方不在（剪斷）：各自每 PROBE 幀探測一次，遊戲不跑
        cut      <= true;
        enable_a <= '1';
        enable_b <= '1';
        frames_a(1);
        n0 := n_tx_a;
        frames_a(8 * PROBE);
        n1 := n_tx_a;
        check(n1 - n0 = 8, "a should probe once every PROBE frames while alone, sent " & integer'image(n1 - n0));
        check(n_tx_b >= 6 and n_tx_b <= 10, "b should only probe while alone, sent " & integer'image(n_tx_b));
        check(cnt_a = 0 and cnt_b = 0, "no game frames before the boards found each other");
        check(link_a = '0' and link_b = '0', "no link while the wire is cut");

        -- 2. 接上：開局同步，兩邊都開始跑
        cut <= false;
        frames_a(PROBE + 6);
        check(link_a = '1' and link_b = '1', "both boards should link after the wire is connected");
        check(starts_a = 1 and starts_b = 1, "each board should start exactly one game");
        frames_a(30);
        check(cnt_a > 25 and cnt_b > 25, "both games should run: " & integer'image(cnt_a) & " / " &
                                          integer'image(cnt_b) & " frames");
        check_same("linked");

        -- 3. 輸入：b 按住上、a 按住下、各按 5 次發球、a 的 SW3 與 SW2；兩邊的紀錄都要看得到而且一樣
        c0   := cnt_a;
        up_b <= '1';
        dn_a <= '1';
        sw_a <= '1';
        mu_a <= '1';
        frames_a(6);
        up_b <= '0';
        dn_a <= '0';
        for i in 1 to 5 loop
            press(pr_a);
            frames_a(2);
            press(pr_b);
            frames_a(2);
        end loop;
        frames_a(2 * DLY + 4);
        check(count_bit(c0, 0) >= 4, "b's up key should reach both games (right player)");
        check(count_bit(c0, 6) >= 4, "a's down key should reach both games (left player)");
        check(count_bit(c0, 8) >= 10, "a's SW3 should be in the left player's input");
        check(count_bit(c0, 9) >= 10, "a's SW2 should be in the left player's input");
        check(count_bit(c0, 7) = 5, "a's 5 serve presses should appear once each, got " & integer'image(count_bit(c0, 7)));
        check(count_bit(c0, 2) = 5, "b's 5 serve presses should appear once each, got " & integer'image(count_bit(c0, 2)));
        sw_a <= '0';
        mu_a <= '0';
        check_same("inputs");

        -- 4. 雜訊：封包中間偶爾拉低 3 拍，壞掉的封包丟掉，後面的封包補回來；連線不斷，兩邊一樣
        for i in 1 to 12 loop
            wait until rising_edge(clk) and ft_a = '1';
            wait for (100 + 517 * i) * T;
            glitch <= true;
            wait for 3 * T;
            glitch <= false;
        end loop;
        frames_a(4);
        check(link_a = '1' and link_b = '1', "occasional glitches should not drop the link");
        check(starts_a = 1 and starts_b = 1, "glitches must not restart the game");
        check_same("glitches");

        -- 5. 斷線：兩邊都停住等對方，最多領先 2 × DLY + 1 幀；接回來接著跑，不重新開局
        cut <= true;
        frames_a(2);
        c0 := cnt_a;
        frames_a(LOST + 6);
        check(link_a = '0' and link_b = '0', "both boards should report the link lost");
        check(cnt_a - c0 <= 2 * DLY + 1, "a must stall while it has no inputs from b, ran " &
                                         integer'image(cnt_a - c0) & " frames");
        n0 := n_tx_a;
        frames_a(4 * PROBE);
        check(n_tx_a - n0 = 4, "a should fall back to probing while the link is lost");
        cut <= false;
        frames_a(PROBE + 6);
        check(link_a = '1' and link_b = '1', "the link should come back");
        check(starts_a = 1 and starts_b = 1, "reconnecting should resume the same game");
        frames_a(10);
        check_same("reconnected");

        -- 6. 只有 b 按 BTNC：兩邊一起重新開局，從第 0 幀開始，紀錄還是一樣
        rst_b <= '1';
        wait for 10 * T;
        rst_b <= '0';
        frames_a(PROBE + 8);
        check(starts_a = 2 and starts_b = 2, "a reset on one board should restart the game on both, starts " &
                                             integer'image(starts_a) & " / " & integer'image(starts_b));
        check(link_a = '1' and link_b = '1', "linked again after the restart");
        frames_a(10);
        check(cnt_a > 5 and cnt_b > 5, "the new game should run");
        check_same("after one-sided reset");

        -- 7. 線一直被拉低（例如接到 GND）：誰都不送
        stuck <= true;                  -- 這一拍可能正好有人開始送（低電位還在同步器裡），送 1 時會撞到而放棄
        frames_a(1);
        n0 := n_tx_a + n_tx_b;
        frames_a(3 * PROBE);
        check(n_tx_a + n_tx_b = n0, "nobody may transmit while the line is held low");
        check(link_a = '0', "a line held low means no link");
        stuck <= false;
        frames_a(PROBE + 6);
        check(link_a = '1' and link_b = '1', "the link should recover when the line is released");
        check_same("after stuck line");

        -- 8. 對面推高電位（推挽輸出）：拉低後 SETTLE 拍內發現，放開並鎖住，之後再也不拉
        push <= true;
        frames_a(3);
        check(fault_a = '1' and fault_b = '1', "both boards should detect a line driven high");
        check(fight_max > 0 and fight_max <= SETTLE + 4,
              "pulling low against a driven-high line must stop within SETTLE clocks, lasted " &
              integer'image(fight_max));
        n0 := n_fight;
        frames_a(3 * PROBE);
        check(n_fight = n0, "after a fault the boards must never pull the line again");
        check(link_a = '0' and link_b = '0', "no link after a fault");
        push <= false;
        frames_a(2 * PROBE);
        check(fault_a = '1' and fault_b = '1', "the fault stays latched until reset");
        rst_a <= '1';
        rst_b <= '1';
        wait for 10 * T;
        rst_a <= '0';
        rst_b <= '0';
        frames_a(PROBE + 8);
        check(fault_a = '0' and link_a = '1' and link_b = '1', "reset should clear the fault and relink");

        -- 9. 兩塊都撥成左方：conflict，不會開始
        side_b <= '1';
        frames_a(4 * PROBE);
        check(conf_a = '1' or conf_b = '1', "two left players should be detected");
        check(link_a = '0' and link_b = '0', "two left players must not link");
        n0 := cnt_a;
        frames_a(4);
        check(cnt_a = n0, "no game frames while both boards are on the same side");
        side_b <= '0';
        frames_a(2 * PROBE + 8);
        check(link_a = '1' and link_b = '1', "the link should come back with one left and one right player");
        frames_a(10);
        check_same("after side conflict");

        -- 10. 右板正在傳送時關閉 SW0：立刻放開線；只有左板持續探測，右板撥上後從第 0 幀開新局
        c0 := starts_a;
        n0 := starts_b;
        wait until drv_b = '1' for 2 * FB * T;
        check(drv_b = '1', "right board should be driving before SW0 is turned off");
        enable_b <= '0';
        wait for 1 ns;
        check(drv_b = '0' and link_b = '0', "SW0 down should release an active transmission and clear link status");
        frames_a(LOST + 2);
        check(link_a = '0' and grst_b = '1', "peer should time out while the switched-off board returns to preview");
        n1 := n_tx_a;
        frames_a(2 * PROBE);
        check(n_tx_a > n1, "enabled peer should still send probes to the switched-off board");
        enable_b <= '1';
        frames_a(2 * PROBE + 8);
        check(link_a = '1' and link_b = '1' and starts_a = c0 + 1 and starts_b = n0 + 1,
              "SW0 up should start one fresh game on each board");
        frames_a(10);
        check_same("after SW0 re-enabled");

        -- 全程
        check(fn_err = 0, "frame_no did not match the executed frame count " & integer'image(fn_err) & " time(s)");
        report "packets: a " & integer'image(n_tx_a) & ", b " & integer'image(n_tx_b) &
               "; games started " & integer'image(starts_a) & " / " & integer'image(starts_b) &
               "; frames in this game " & integer'image(cnt_a) & " / " & integer'image(cnt_b);

        done <= true;
        wait for 1 us;
        if errors = 0 then
            report "HW_6_link_tb PASS";
        else
            report "HW_6_link_tb FAIL: " & integer'image(errors) & " error(s)" severity failure;
        end if;
        wait;
    end process;

end sim;
