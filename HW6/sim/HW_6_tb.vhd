library IEEE;
use IEEE.STD_LOGIC_1164.ALL;
use IEEE.NUMERIC_STD.ALL;
use STD.TEXTIO.ALL;

-- HW6 雙板對打整體測試檔（驗證計畫見 HW6/SPEC.md §15.3）
--   例化兩個 PL 部分 HW_6_pong：ab（左方，SW1 撥上）與 bb（右方，SW1 撥下），兩塊的 link 接在同一條模擬線上
--   （'H' = 上拉），PS 不模擬，鍵盤狀態 kbd 由測試檔直接給。PIX_DIV = 2（模擬快一倍），連線用設計預設的 50 kbps，
--   只把探測間隔縮成 2 幀。右方板比左方板晚約 60 ms 放開 reset（先測單機預覽），兩塊的畫面不同步。
--
--   兩塊板子各自跑遊戲：測試檔從 dbg_* port 記下兩塊每執行一幀之後的遊戲狀態，同一局裡逐幀比對，必須完全相同。
--   xsim 2018.3 的 external name 遇到同一個 entity 例化兩次時一律指到第一個 instance，所以左方板排在第一個，
--   畫面、時序、HDMI、ADV7511 都在左方板上檢查（external name 讀它的內部）；右方板只看 port。
--
--   檢查：
--     1. 連線前：左方板畫 reset 後的畫面，中線是紅的，遊戲不跑；
--        單機預覽：按住 S，畫面上的左球拍與發球的球往下，遊戲狀態不變；連上之後回到開局位置
--     2. 連線：兩塊的 LD4 亮、LD3 只有左方板亮、LD5 不亮；之後中線是灰的
--     3. 同一局：兩塊板子每一幀的遊戲狀態完全相同（全程）
--     4. 按鍵：右方板按住 W → 右球拍往上；左方板按住 S → 左球拍往下（兩塊都看得到）；
--        左方板 SW2 撥上（多球）、按 BTNL 發球：兩塊都進入 PLAY；球 0 先出去、球 1 留在左球拍上，
--        球 0 的中心過了中線的下一幀才發出（從逐幀紀錄檢查），跟在後面
--     5. 右方板按 BTNC：兩塊一起重新開局（回到 SERVE、0 : 0），之後兩塊仍然一樣
--     6. 畫面：左方板每個可視像素 = 依 SPEC §4 畫的參考畫面；4:2:2；HDMI 輸出級；遊戲狀態只在垂直遮沒期間改變
--     7. 線上的封包：標頭、停止位元、CRC 全部正確
--     8. ADV7511、同步時序、LED（左方板）
--     9. 連線診斷（左方板 SW7 撥上）：LD1 自己在送、LD2 收到正確封包都亮，LD4 壞封包、LD5 不亮（碰撞是正常的仲裁，不檢查）
--   畫面存成 PPM（frame_wait.ppm、frame_solo.ppm、frame_link.ppm、frame_play.ppm）。需以 VHDL 2008 編譯，最後印出 PASS / FAIL
entity HW_6_tb is
    Generic (
        OUT_DIR : string := ""                  -- PPM 輸出目錄（含結尾斜線），空字串為模擬工作目錄
    );
end HW_6_tb;

architecture Behavioral of HW_6_tb is

    constant T         : time     := 10 ns;
    constant PIX_DIV   : positive := 2;
    constant TP        : time     := PIX_DIV * T;   -- 一個像素
    constant H_ACTIVE  : positive := 640;
    constant H_SYNC    : positive := 96;
    constant H_TOTAL   : positive := 800;
    constant V_ACTIVE  : positive := 480;
    constant V_SYNC    : positive := 2;
    constant V_TOTAL   : positive := 525;
    constant NPIX      : positive := H_ACTIVE * V_ACTIVE;
    constant DB        : positive := 20;            -- 去彈跳 clk 數
    constant CFG_DELAY : positive := 1000;          -- ADV7511 每輪設定前等待的 clk 數
    constant BITC      : positive := 2000;          -- 連線一個位元（設計預設值）
    constant NHIST     : positive := 64;            -- 每塊板子記住這一局的前幾幀
    constant VX_F      : positive := 32;            -- 快速發球 32 像素／幀（讓球幾幀就過中線，模擬短一點）
    constant MID_X     : natural  := 314;           -- 球 0 的 x 越過這裡才發第二顆球

    subtype rgb_t is std_logic_vector(23 downto 0);
    subtype gs_t is std_logic_vector(69 downto 0);

    -- 參考畫面（SPEC §4）：和設計分開寫一次
    type seg_t is array (0 to 9) of std_logic_vector(6 downto 0);
    constant SEG : seg_t := ("0111111", "0000110", "1011011", "1001111", "1100110",
                             "1101101", "1111101", "0000111", "1111111", "1101111");

    function in_rect(x, y, x0, y0, w, h : integer) return boolean is
    begin
        return x >= x0 and x < x0 + w and y >= y0 and y < y0 + h;
    end function;

    -- 七段數字：格子左上角 (cx, cy)，32 × 56，筆畫粗 8
    function digit_hit(x, y, cx, cy, d : integer) return boolean is
        variable m : std_logic_vector(6 downto 0);
    begin
        if d < 0 or d > 9 then
            return false;
        end if;
        m := SEG(d);
        return (m(0) = '1' and in_rect(x, y, cx,      cy,      32, 8))  or   -- a
               (m(1) = '1' and in_rect(x, y, cx + 24, cy,      8,  32)) or   -- b
               (m(2) = '1' and in_rect(x, y, cx + 24, cy + 24, 8,  32)) or   -- c
               (m(3) = '1' and in_rect(x, y, cx,      cy + 48, 32, 8))  or   -- d
               (m(4) = '1' and in_rect(x, y, cx,      cy + 24, 8,  32)) or   -- e
               (m(5) = '1' and in_rect(x, y, cx,      cy,      8,  32)) or   -- f
               (m(6) = '1' and in_rect(x, y, cx,      cy + 24, 32, 8));      -- g
    end function;

    function ref_rgb(x, y, bx, by, bx2, by2, pl, pr, sl, sr, ph : integer;
                     on0, on1, srv, blink, net_ok : std_logic) return rgb_t is
        variable show_l, show_r : boolean;
    begin
        show_l := not (ph >= 2 and srv = '1' and blink = '0');
        show_r := not (ph >= 2 and srv = '0' and blink = '0');
        if (on0 = '1' and in_rect(x, y, bx, by, 12, 12)) or (on1 = '1' and in_rect(x, y, bx2, by2, 12, 12)) then
            return x"FFFFFF";                                       -- 球
        elsif in_rect(x, y, 32, pl, 12, 96) then
            return x"FF8000";                                       -- 左球拍
        elsif in_rect(x, y, 596, pr, 12, 96) then
            return x"00C0FF";                                       -- 右球拍
        elsif show_l and digit_hit(x, y, 256, 24, sl) then
            return x"FF8000";                                       -- 左分數
        elsif show_r and digit_hit(x, y, 352, 24, sr) then
            return x"00C0FF";                                       -- 右分數
        elsif in_rect(x, y, 318, 8, 4, 464) and (y mod 16) < 8 then
            if net_ok = '1' then
                return x"808080";                                   -- 中線：已連線
            else
                return x"FF0000";                                   -- 中線：沒連線
            end if;
        elsif y < 8 or y >= 472 then
            return x"FFFFFF";                                       -- 上下牆
        else
            return x"000000";
        end if;
    end function;

    -- HDMI 輸出級的參考模型（同 HW3）：RGB -> YCbCr，4:2:2 時偶數像素送 Cb、奇數送 Cr
    function ycc422(pix : rgb_t; odd : boolean) return std_logic_vector is
        variable r, g, b, y, c : natural;
    begin
        r := to_integer(unsigned(pix(23 downto 16)));
        g := to_integer(unsigned(pix(15 downto 8)));
        b := to_integer(unsigned(pix(7 downto 0)));
        y := (4224 + 47 * r + 157 * g + 16 * b) / 256;
        if odd then
            c := (32896 + 112 * r - 102 * g - 10 * b) / 256;
        else
            c := (32896 - 26 * r - 87 * g + 112 * b) / 256;
        end if;
        return std_logic_vector(to_unsigned(c, 8)) & std_logic_vector(to_unsigned(y, 8)) & x"00";
    end function;

    -- CRC-8（0x07，初值 0xFF），依線上送出的順序（每個 byte LSB 先）逐位元計算（SPEC §13.4）
    function crc_step(c : std_logic_vector(7 downto 0); d : std_logic) return std_logic_vector is
    begin
        if (c(7) xor d) = '1' then
            return (c(6 downto 0) & '0') xor x"07";
        else
            return c(6 downto 0) & '0';
        end if;
    end function;



    signal clk       : std_logic := '0';
    signal done      : boolean := false;
    signal link      : std_logic;                   -- 兩塊板子之間的線

    -- 左方板（ab）：畫面、HDMI 在這塊上檢查
    signal a_reset   : std_logic := '1';
    signal a_enable  : std_logic := '0';            -- 左方板的 SW0
    signal a_btn_l   : std_logic := '0';
    signal a_multi   : std_logic := '0';            -- 左方板的 SW2
    signal a_diag    : std_logic := '0';            -- 左方板的 SW7（連線診斷）
    signal a_kbd     : std_logic_vector(7 downto 0) := (others => '0');
    signal a_led     : std_logic_vector(7 downto 0);
    signal hdmi_clk  : std_logic;
    signal hdmi_d    : std_logic_vector(23 downto 0);
    signal hdmi_hs   : std_logic;
    signal hdmi_vs   : std_logic;
    signal hdmi_scl  : std_logic;
    signal hdmi_sda  : std_logic;
    signal sda_ack   : std_logic := 'Z';            -- ADV7511 模型拉低 SDA 回 ACK
    signal a_tick    : std_logic;
    signal a_frame   : unsigned(7 downto 0);
    signal a_gs      : gs_t;

    -- 右方板（bb）
    signal b_reset   : std_logic := '1';
    signal b_enable  : std_logic := '0';            -- 右方板的 SW0
    signal b_kbd     : std_logic_vector(7 downto 0) := (others => '0');
    signal b_led     : std_logic_vector(7 downto 0);
    signal b_scl     : std_logic;
    signal b_sda     : std_logic;
    signal b_tick    : std_logic;
    signal b_frame   : unsigned(7 downto 0);
    signal b_gs      : gs_t;

    -- 兩塊板子這一局每一幀執行完的遊戲狀態（rec 寫）
    type hist_t is array (0 to NHIST - 1) of gs_t;
    signal hist_a    : hist_t := (others => (others => 'U'));
    signal hist_b    : hist_t := (others => (others => 'U'));
    signal n_a       : natural := 0;                -- 這一局執行了幾幀
    signal n_b       : natural := 0;
    signal games_a   : natural := 0;                -- 開了幾局（執行第 0 幀的次數）
    signal games_b   : natural := 0;
    signal last_a    : gs_t := (others => 'U');     -- 最近一幀的狀態
    signal last_b    : gs_t := (others => 'U');
    signal diff_err  : natural := 0;                -- 同一局同一幀，兩塊的狀態不同

    -- 線上解碼（decoder 寫）
    signal n_pkt_l   : natural := 0;
    signal n_pkt_r   : natural := 0;
    signal n_pkt_err : natural := 0;

    signal sync_err  : natural := 0;
    signal tear_err  : natural := 0;
    type reg_map_t is array (0 to 255) of integer range -1 to 255;
    signal adv_reg   : reg_map_t := (others => -1); -- ADV7511 模型收到的暫存器值，-1 = 沒寫過
    signal i2c_n     : natural := 0;
    signal i2c_err   : natural := 0;
    signal hclk_n    : natural := 0;
    signal hclk_err  : natural := 0;

begin

    -- 左方板一定要排在第一個（external name 只會指到第一個 HW_6_pong）
    ab : entity work.HW_6_pong
        generic map (PIX_DIV => PIX_DIV, DEBOUNCE_CYCLES => DB, HDMI_CFG_DELAY => CFG_DELAY,
                     LINK_PROBE_FRAMES => 2, VX_FAST => VX_F, VX_MAX => VX_F)
        port map (
            clk => clk, reset => a_reset, btn_l => a_btn_l, btn_r => '0', btn_u => '0', btn_d => '0',
            sw_link => a_enable, sw_speed => '1', sw_side => '1', sw_multi => a_multi,
            sw_diag => a_diag, link => link, kbd => a_kbd,
            hdmi_clk => hdmi_clk, hdmi_d => hdmi_d, hdmi_hs => hdmi_hs, hdmi_vs => hdmi_vs,
            hdmi_scl => hdmi_scl, hdmi_sda => hdmi_sda, led => a_led,
            dbg_tick => a_tick, dbg_frame => a_frame, dbg_gs => a_gs);

    bb : entity work.HW_6_pong
        generic map (PIX_DIV => PIX_DIV, DEBOUNCE_CYCLES => DB, HDMI_CFG_DELAY => CFG_DELAY,
                     LINK_PROBE_FRAMES => 2, VX_FAST => VX_F, VX_MAX => VX_F)
        port map (
            clk => clk, reset => b_reset, btn_l => '0', btn_r => '0', btn_u => '0', btn_d => '0',
            sw_link => b_enable, sw_speed => '0', sw_side => '0', sw_multi => '0', link => link, kbd => b_kbd,
            hdmi_clk => open, hdmi_d => open, hdmi_hs => open, hdmi_vs => open,
            hdmi_scl => b_scl, hdmi_sda => b_sda, led => b_led,
            dbg_tick => b_tick, dbg_frame => b_frame, dbg_gs => b_gs);

    clk <= not clk after T / 2 when not done;

    -- 上拉：連線（兩邊 FPGA 的內部上拉）、I2C
    link     <= 'H';
    hdmi_scl <= 'H';
    hdmi_sda <= 'H';
    hdmi_sda <= sda_ack;
    b_scl    <= 'H';
    b_sda    <= 'H';

    watchdog : process
    begin
        wait for 800 ms;
        assert done report "HW_6_tb FAIL: timeout" severity failure;
        wait;
    end process;

    --------------------------------------------------
    -- 記錄兩塊板子每一幀執行完的遊戲狀態：game_tick 那一拍執行第 frame 幀，下一拍狀態更新。
    --   執行第 0 幀 = 新的一局，從頭記；同一局同一幀，兩塊的狀態一定要相同
    --------------------------------------------------
    rec : process
        variable pa, pb   : boolean := false;     -- 上一拍是 game_tick
        variable ka, kb   : natural := 0;
        variable ga, gb   : natural := 0;
        variable errs     : natural := 0;
        variable ha, hb   : hist_t := (others => (others => 'U'));
        variable fa, fb   : natural;
    begin
        loop
            wait until rising_edge(clk) or done;
            exit when done;
            if pa then
                if fa = 0 then
                    ga := ga + 1;
                    ka := 0;
                    ha := (others => (others => 'U'));
                end if;
                if ka < NHIST then
                    ha(ka) := a_gs;
                    if ga = gb and ka < kb and hb(ka) /= a_gs then
                        errs := errs + 1;
                        report "frame " & integer'image(ka) & ": the two boards disagree" severity error;
                    end if;
                end if;
                ka := ka + 1;
                last_a <= a_gs;
            end if;
            if pb then
                if fb = 0 then
                    gb := gb + 1;
                    kb := 0;
                    hb := (others => (others => 'U'));
                end if;
                if kb < NHIST then
                    hb(kb) := b_gs;
                    if ga = gb and kb < ka and ha(kb) /= b_gs then
                        errs := errs + 1;
                        report "frame " & integer'image(kb) & ": the two boards disagree" severity error;
                    end if;
                end if;
                kb := kb + 1;
                last_b <= b_gs;
            end if;
            pa := a_tick = '1';
            pb := b_tick = '1';
            fa := to_integer(a_frame);
            fb := to_integer(b_frame);
            n_a <= ka;
            n_b <= kb;
            games_a  <= ga;
            games_b  <= gb;
            hist_a   <= ha;
            hist_b   <= hb;
            diff_err <= errs;
        end loop;
        wait;
    end process;

    --------------------------------------------------
    -- 線上解碼：UART 格式（LSB 先），標頭 0xA6（左方）或 0x59（右方），共 9 byte，最後一個是 CRC
    --------------------------------------------------
    decoder : process
        variable bytes : std_logic_vector(71 downto 0);
        variable b     : std_logic_vector(7 downto 0);
        variable c     : std_logic_vector(7 downto 0);
        variable ok    : boolean;
        variable t_s   : time;
    begin
        loop
            -- 和 HW_6_serial 的接收端一樣：線連續閒置 10 個位元才開始等下一個封包的起始位元
            loop
                if to_x01(link) /= '1' then
                    wait until to_x01(link) = '1' or done;
                end if;
                exit when done;
                wait until to_x01(link) = '0' or done for 10 * BITC * T;
                exit when done or to_x01(link) = '1';
            end loop;
            wait until to_x01(link) = '0' or done;
            exit when done;
            t_s := now;
            c  := x"FF";
            ok := true;
            for k in 0 to 8 loop
                if k > 0 then                           -- 等下一個起始位元
                    wait until to_x01(link) = '0' for 2 * BITC * T;
                    if to_x01(link) /= '0' then
                        ok := false;
                        exit;
                    end if;
                end if;
                wait for BITC * T * 3 / 2;              -- 第一個資料位元的中間
                for i in 0 to 7 loop
                    b(i) := to_x01(link);
                    if k < 8 then
                        c := crc_step(c, b(i));
                    end if;
                    wait for BITC * T;
                end loop;
                if to_x01(link) /= '1' then             -- 停止位元
                    ok := false;
                    exit;
                end if;
                bytes(8 * k + 7 downto 8 * k) := b;
                if k = 0 and b /= x"A6" and b /= x"59" then
                    ok := false;
                    exit;
                end if;
            end loop;
            if ok and bytes(71 downto 64) /= c then
                ok := false;
            end if;
            exit when done;                             -- 模擬結束時解到一半的封包不算
            if not ok and (a_reset = '1' or b_reset = '1' or
                           a_reset'last_event < now - t_s or b_reset'last_event < now - t_s) then
                report "packet cut short by a reset at " & time'image(now);   -- 送的一方被 reset：放開線，不算錯
            elsif not ok then
                n_pkt_err <= n_pkt_err + 1;
                report "bad packet on the link at " & time'image(now) severity error;
            elsif bytes(7 downto 0) = x"A6" then
                n_pkt_l <= n_pkt_l + 1;
            else
                n_pkt_r <= n_pkt_r + 1;
            end if;
        end loop;
        wait;
    end process;

    -- ADV7511 模型（I2C 從端，同 HW3）：只接左方板（ab）
    --------------------------------------------------
    adv_model : process
        variable sr   : std_logic_vector(23 downto 0);
        variable errs : natural := 0;
        variable n    : natural := 0;
    begin
        loop
            wait until (falling_edge(hdmi_sda) and to_x01(hdmi_scl) = '1') or done;
            exit when done;
            for nb in 0 to 2 loop
                for i in 7 downto 0 loop
                    wait until rising_edge(hdmi_scl);
                    sr := sr(22 downto 0) & to_x01(hdmi_sda);
                end loop;
                wait until falling_edge(hdmi_scl);
                sda_ack <= '0';
                wait until falling_edge(hdmi_scl);
                sda_ack <= 'Z';
            end loop;
            if sr(23 downto 16) /= x"72" then
                errs := errs + 1;
            else
                adv_reg(to_integer(unsigned(sr(15 downto 8)))) <= to_integer(unsigned(sr(7 downto 0)));
            end if;
            n := n + 1;
            i2c_n   <= n;
            i2c_err <= errs;
        end loop;
        wait;
    end process;

    --------------------------------------------------
    -- HDMI 像素時脈（左方板）：週期 = 一個像素；上升緣前後 TP / 4 內資料與同步不變
    --------------------------------------------------
    hdmi_chk : process
        variable last_rise : time := 0 ns;
        variable errs, n   : natural := 0;
    begin
        wait until a_reset = '0';
        loop
            wait until rising_edge(hdmi_clk) or done;
            exit when done;
            if n > 0 and now - last_rise /= TP then
                errs := errs + 1;
            end if;
            last_rise := now;
            if hdmi_d'last_event < TP / 4 or hdmi_hs'last_event < TP / 4 or hdmi_vs'last_event < TP / 4 then
                errs := errs + 1;
            end if;
            wait for TP / 4;
            if hdmi_d'last_event < TP / 4 or hdmi_hs'last_event < TP / 4 or hdmi_vs'last_event < TP / 4 then
                errs := errs + 1;
            end if;
            n := n + 1;
            hclk_n   <= n;
            hclk_err <= errs;
        end loop;
        wait;
    end process;

    --------------------------------------------------
    -- 同步時序（左方板）：HDMI 的 hs / vs 為負極性，檢查脈波寬度與週期
    --------------------------------------------------
    sync_chk : process
        variable hs_fall, vs_fall : time := 0 ns;
        variable hs_seen, vs_seen : boolean := false;
        variable errs             : natural := 0;
    begin
        wait until a_reset = '0';
        loop
            wait until falling_edge(hdmi_hs) or rising_edge(hdmi_hs) or
                       falling_edge(hdmi_vs) or rising_edge(hdmi_vs) or done;
            exit when done;
            if falling_edge(hdmi_hs) then
                if hs_seen and now - hs_fall /= H_TOTAL * TP then
                    errs := errs + 1;
                end if;
                hs_fall := now;
                hs_seen := true;
            elsif rising_edge(hdmi_hs) and hs_seen then
                if now - hs_fall /= H_SYNC * TP then
                    errs := errs + 1;
                end if;
            end if;
            if falling_edge(hdmi_vs) then
                if vs_seen and now - vs_fall /= V_TOTAL * H_TOTAL * TP then
                    errs := errs + 1;
                end if;
                vs_fall := now;
                vs_seen := true;
            elsif rising_edge(hdmi_vs) and vs_seen then
                if now - vs_fall /= V_SYNC * H_TOTAL * TP then
                    errs := errs + 1;
                end if;
            end if;
            sync_err <= errs;
        end loop;
        wait;
    end process;

    --------------------------------------------------
    --------------------------------------------------
    -- 不撕裂（左方板）：遊戲狀態只在時序產生器的 y >= 480（垂直遮沒）時改變
    --------------------------------------------------
    tear_chk : process
        alias t_y is << signal .HW_6_tb.ab.t_y : unsigned(11 downto 0) >>;
        variable errs : natural := 0;
    begin
        wait until a_reset = '0';
        loop
            wait on a_gs, done;
            exit when done;
            if to_integer(t_y) < V_ACTIVE then
                errs := errs + 1;
                report "game state changed at y = " & integer'image(to_integer(t_y)) severity error;
            end if;
            tear_err <= errs;
        end loop;
        wait;
    end process;

    --------------------------------------------------
    -- 測試流程
    --------------------------------------------------
    stim : process
        alias pix_ce     is << signal .HW_6_tb.ab.pix_ce     : std_logic >>;
        alias stream_rgb is << signal .HW_6_tb.ab.stream_rgb : std_logic_vector(23 downto 0) >>;
        alias stream_de  is << signal .HW_6_tb.ab.stream_de  : std_logic >>;
        alias stream_vs  is << signal .HW_6_tb.ab.stream_vs  : std_logic >>;
        alias ball_x     is << signal .HW_6_tb.ab.ball_x     : unsigned(9 downto 0) >>;
        alias ball_y     is << signal .HW_6_tb.ab.ball_y     : unsigned(8 downto 0) >>;
        alias ball2_x    is << signal .HW_6_tb.ab.ball2_x    : unsigned(9 downto 0) >>;
        alias ball2_y    is << signal .HW_6_tb.ab.ball2_y    : unsigned(8 downto 0) >>;
        alias ball_on    is << signal .HW_6_tb.ab.ball_on    : std_logic_vector(1 downto 0) >>;
        alias pad_l_y    is << signal .HW_6_tb.ab.pad_l_y    : unsigned(8 downto 0) >>;
        alias pad_r_y    is << signal .HW_6_tb.ab.pad_r_y    : unsigned(8 downto 0) >>;
        alias score_l    is << signal .HW_6_tb.ab.score_l    : unsigned(3 downto 0) >>;
        alias score_r    is << signal .HW_6_tb.ab.score_r    : unsigned(3 downto 0) >>;
        alias phase      is << signal .HW_6_tb.ab.phase      : integer range 0 to 3 >>;
        alias server     is << signal .HW_6_tb.ab.server     : std_logic >>;
        alias blink_on   is << signal .HW_6_tb.ab.blink_on   : std_logic >>;
        alias net_ok     is << signal .HW_6_tb.ab.net_ok     : std_logic >>;
        alias heartbeat  is << signal .HW_6_tb.ab.heartbeat  : std_logic >>;
        alias hdmi_ok    is << signal .HW_6_tb.ab.hdmi_ok    : std_logic >>;
        alias g_pad_l_y  is << signal .HW_6_tb.ab.g_pad_l_y  : unsigned(8 downto 0) >>;
        alias g_ball_y   is << signal .HW_6_tb.ab.g_ball_y   : unsigned(8 downto 0) >>;

        variable errors : natural := 0;
        variable pl0, pr0, k0, k1 : integer;
        variable t0     : time;

        procedure check(cond : boolean; msg : string) is
        begin
            if not cond then
                errors := errors + 1;
                report "FAIL: " & msg severity error;
            end if;
        end procedure;

        -- 擷取左方板的下一個完整畫面：每個像素比對參考畫面、偶奇像素同色、HDMI 輸出；需要時存成 PPM
        procedure capture(name : string; save : boolean) is
            file     f         : text;
            variable l         : line;
            variable pix, want : rgb_t;
            variable prev      : rgb_t;
            variable n, col, row : natural := 0;
            variable n_ref, n_pair, n_hdmi, n_obj : natural := 0;
            variable want_ycc, want_ycc2 : std_logic_vector(23 downto 0);
            variable pend, pend2 : boolean := false;
        begin
            if save then
                file_open(f, OUT_DIR & name & ".ppm", write_mode);
                write(l, string'("P3"));
                writeline(f, l);
                write(l, integer'image(H_ACTIVE) & " " & integer'image(V_ACTIVE));
                writeline(f, l);
                write(l, string'("255"));
                writeline(f, l);
            end if;

            -- 從垂直同步結束後開始，確保拿到一整幀
            wait until rising_edge(clk) and stream_vs = '1';
            wait until rising_edge(clk) and stream_vs = '0';

            -- HDMI 腳位比串流晚兩個 ce：每個 ce 先檢查兩個 ce 之前讀到的像素，再讀這個像素
            while n < NPIX or pend or pend2 loop
                wait until rising_edge(clk);
                if pix_ce = '1' then
                    if pend2 and hdmi_d /= want_ycc2 then
                        n_hdmi := n_hdmi + 1;
                    end if;
                    pend2     := pend;
                    want_ycc2 := want_ycc;
                    pend      := false;

                    if stream_de = '1' and n < NPIX then
                        col  := n mod H_ACTIVE;
                        row  := n / H_ACTIVE;
                        pix  := stream_rgb;
                        want := ref_rgb(col, row,
                                        to_integer(ball_x), to_integer(ball_y),
                                        to_integer(ball2_x), to_integer(ball2_y),
                                        to_integer(pad_l_y), to_integer(pad_r_y),
                                        to_integer(score_l), to_integer(score_r),
                                        phase, ball_on(0), ball_on(1), server, blink_on, net_ok);
                        if pix /= want then
                            if n_ref < 10 then
                                report name & ": pixel (" & integer'image(col) & ", " & integer'image(row) &
                                       ") differs from the reference" severity error;
                            end if;
                            n_ref := n_ref + 1;
                        end if;
                        if col mod 2 = 1 and pix /= prev then
                            n_pair := n_pair + 1;
                        end if;
                        if pix /= x"000000" then
                            n_obj := n_obj + 1;
                        end if;
                        prev     := pix;
                        want_ycc := ycc422(pix, col mod 2 = 1);
                        pend     := true;
                        if save then
                            write(l, integer'image(to_integer(unsigned(pix(23 downto 16)))) & " " &
                                     integer'image(to_integer(unsigned(pix(15 downto 8)))) & " " &
                                     integer'image(to_integer(unsigned(pix(7 downto 0)))) & " ");
                            if col = H_ACTIVE - 1 then
                                writeline(f, l);
                            end if;
                        end if;
                        n := n + 1;
                    end if;
                end if;
            end loop;

            if save then
                file_close(f);
                report "wrote " & OUT_DIR & name & ".ppm";
            end if;
            report name & ": phase " & integer'image(phase) &
                   ", ball (" & integer'image(to_integer(ball_x)) & ", " & integer'image(to_integer(ball_y)) &
                   "), paddles " & integer'image(to_integer(pad_l_y)) & " / " & integer'image(to_integer(pad_r_y)) &
                   ", net " & std_logic'image(net_ok) & ", lit pixels " & integer'image(n_obj);
            check(n_ref = 0, name & ": " & integer'image(n_ref) & " pixels differ from the reference screen");
            check(n_pair = 0, name & ": " & integer'image(n_pair) & " odd pixels differ from their even neighbor (4:2:2)");
            check(n_hdmi = 0, name & ": " & integer'image(n_hdmi) & " HDMI pixels differ from the YCbCr 4:2:2 model");
            check(n_obj > 0, name & ": blank screen");
        end procedure;


        -- 等左方板再畫 n 幀
        procedure screens(n : natural) is
        begin
            for i in 1 to n loop
                wait until rising_edge(clk) and stream_vs = '1';
                wait until rising_edge(clk) and stream_vs = '0';
            end loop;
        end procedure;

        -- 等兩塊板子都再執行 n 幀
        procedure frames(n : natural) is
            variable a0, b0 : natural;
        begin
            a0 := n_a;
            b0 := n_b;
            wait until (n_a >= a0 + n and n_b >= b0 + n) or n_a < a0 or n_b < b0;
        end procedure;

        procedure check_adv(a, v : natural) is
        begin
            check(adv_reg(a) = v, "ADV7511 register " & integer'image(a) & " = " & integer'image(adv_reg(a)) &
                                  ", expected " & integer'image(v));
        end procedure;

    begin
        wait for 10 * T;
        wait until rising_edge(clk);
        a_reset <= '0';

        -- 1. 左板 SW0 撥下、右板還沒開機：左板畫單機預覽（中線紅色），遊戲不跑
        capture("frame_wait", true);
        check(net_ok = '0', "the net should be red before the link is up");
        check(phase = 0 and to_integer(pad_l_y) = 192 and to_integer(pad_r_y) = 192 and
              to_integer(ball_x) = 44 and to_integer(ball_y) = 234, "the reset screen before the link");

        --    單機預覽：按住 S 4 幀，畫面上的左球拍往下、發球的球跟著；遊戲本身（g_*）不動、不送進遊戲
        a_kbd(1) <= '1';
        screens(4);
        a_kbd(1) <= '0';
        screens(1);
        report "solo preview: left paddle 192 -> " & integer'image(to_integer(pad_l_y));
        check(to_integer(pad_l_y) >= 192 + 3 * 6 and to_integer(pad_l_y) <= 192 + 5 * 6 and
              to_integer(ball_y) = to_integer(pad_l_y) + 42,
              "before the link, S should move the left paddle (and the ball on it) on the screen");
        check(to_integer(g_pad_l_y) = 192 and to_integer(g_ball_y) = 234 and phase = 0 and n_a = 0,
              "the solo preview must not touch the game");
        capture("frame_solo", true);
        wait until rising_edge(clk);
        b_reset <= '0';                                 -- 右方板開機（兩塊的畫面不同步）
        check(n_pkt_l = 0 and n_pkt_r = 0 and a_led(0) = '0', "SW0 down should keep communication disabled");
        a_enable <= '1';
        b_enable <= '1';

        -- 2. 連線：兩塊的 LD4 亮；LD3 只有左方板亮
        t0 := now;
        wait until a_led(4) = '1' and b_led(4) = '1' for 100 ms;
        check(a_led(4) = '1' and b_led(4) = '1', "both boards should report the link (LD4)");
        check(a_led(3) = '1' and b_led(3) = '0', "LD3 should be lit on the left board only");
        check(a_led(5) = '0' and b_led(5) = '0', "no link error (LD5)");
        report "link up after " & time'image(now - t0);
        wait until games_a = 1 and games_b = 1 for 50 ms;
        check(games_a = 1 and games_b = 1, "each board should have started one game");

        -- 3. 連線後的畫面：中線灰色
        capture("frame_link", true);
        check(net_ok = '1', "the net should be gray once linked");
        check(to_integer(pad_l_y) = 192 and to_integer(ball_y) = 234,
              "once linked, the left paddle should be back at the start position");

        -- 4. 右方板按住 W：右球拍往上；左方板按住 S：左球拍往下（兩塊都一樣）
        pl0 := to_integer(unsigned(last_b(27 downto 19)));
        pr0 := to_integer(unsigned(last_a(36 downto 28)));
        report "step 4: n_a " & integer'image(n_a) & ", n_b " & integer'image(n_b) & ", games " &
               integer'image(games_a) & " / " & integer'image(games_b) & ", pl " & integer'image(pl0) &
               ", pr " & integer'image(pr0) & " at " & time'image(now);
        --    兩塊的執行幀最多差 2 × INPUT_DELAY + 1 = 5 幀，本板的輸入又延遲 2 幀：等 12 幀一定看得到
        b_kbd(0) <= '1';
        a_kbd(1) <= '1';
        frames(12);
        report "step 4 after 12 frames: n_a " & integer'image(n_a) & ", n_b " & integer'image(n_b) & ", games " &
               integer'image(games_a) & " / " & integer'image(games_b) & ", pl " &
               integer'image(to_integer(unsigned(last_b(27 downto 19)))) & ", pr " &
               integer'image(to_integer(unsigned(last_a(36 downto 28)))) & " at " & time'image(now);
        check(to_integer(unsigned(last_a(36 downto 28))) < pr0, "the right board's W should move the right paddle up");
        check(to_integer(unsigned(last_b(27 downto 19))) > pl0, "the left board's S should move the left paddle down");
        b_kbd(0) <= '0';
        a_kbd(1) <= '0';
        frames(12);
        pr0 := to_integer(unsigned(last_a(36 downto 28)));
        frames(3);
        check(to_integer(unsigned(last_a(36 downto 28))) = pr0, "the right paddle should stop when W is released");

        -- 5. 左方板按 BTNL 發球：兩塊都進入 PLAY，球離開左球拍
        a_multi <= '1';                                -- 多球模式（左方的 SW2）
        a_btn_l <= '1';
        wait until last_a(46 downto 45) = "01" and last_b(46 downto 45) = "01" for 100 ms;
        a_btn_l <= '0';
        frames(1);                                     -- 發球之後一幀：球 0 已經出去，球 1 還在等
        check(to_integer(unsigned(last_a(46 downto 45))) = 1 and to_integer(unsigned(last_b(46 downto 45))) = 1,
              "BTNL on the left board should serve on both boards");
        check(last_a(69 downto 68) = "11" and last_b(69 downto 68) = "11",
              "with SW2 up on the left board, both balls should be shown on both boards");
        check(to_integer(unsigned(last_a(9 downto 0))) > 44 and to_integer(unsigned(last_a(58 downto 49))) = 44,
              "staggered serve: ball 0 leaves first, ball 1 waits on the left paddle");
        -- 等球 1 離開球拍，再從逐幀紀錄找它在第幾幀發出：發出那一幀（球 1 的 x 還是 44、下一幀才變）開始時，
        --   球 0 的中心剛過中線（前一幀 x >= 314），再前一幀還沒過
        wait until to_integer(unsigned(last_a(58 downto 49))) > 44 for 200 ms;
        k1 := -1;
        for k in 1 to NHIST - 1 loop
            if k1 < 0 and k < n_a and hist_a(k)(46 downto 45) = "01" and
               to_integer(unsigned(hist_a(k)(58 downto 49))) > 44 then
                k1 := k;                                -- 球 1 第一次離開球拍的那一幀
            end if;
        end loop;
        check(k1 >= 3, "ball 1 should leave the paddle during the rally");
        if k1 >= 3 then
            report "ball 1 left the paddle at frame " & integer'image(k1) & "; ball 0 x before launch: " &
                   integer'image(to_integer(unsigned(hist_a(k1 - 3)(9 downto 0)))) & " -> " &
                   integer'image(to_integer(unsigned(hist_a(k1 - 2)(9 downto 0))));
            check(to_integer(unsigned(hist_a(k1 - 2)(9 downto 0))) >= MID_X and
                  to_integer(unsigned(hist_a(k1 - 3)(9 downto 0))) < MID_X,
                  "ball 1 should launch on the frame after ball 0 crosses the center line");
        end if;
        capture("frame_play", true);
        check(phase = 1 and ball_on = "11" and to_integer(ball2_x) > 44 and to_integer(ball_x) > to_integer(ball2_x),
              "ball 1 should follow behind ball 0");
        k0 := n_a;
        check(k0 > 10, "the game should have run for a while");

        -- 6. 右方板按 BTNC：兩塊一起重新開局
        report "step 6: BTNC on the right board at " & time'image(now);
        b_reset <= '1';
        wait for 100 * T;
        b_reset <= '0';
        wait until games_a = 2 and games_b = 2 for 100 ms;
        check(games_a = 2 and games_b = 2, "a reset on the right board should restart the game on both boards");
        frames(3);
        check(to_integer(unsigned(last_a(46 downto 45))) = 0 and last_a(40 downto 37) = "0000" and
              to_integer(unsigned(last_a(9 downto 0))) = 44, "the restarted game should be back at SERVE");
        report "step 6 done at " & time'image(now);

        -- 9. 連線診斷：左方板 SW7 撥上，兩塊每幀都在送，LED 拉長 6 幀，所以 3 幀之內 LD1、LD2 一定亮
        a_diag <= '1';
        frames(3);
        check(a_led(1) = '1' and a_led(2) = '1' and a_led(3) = '1',
              "diagnostic mode: LD1 (sending), LD2 (good packet) and LD3 (left) should be lit");
        check(a_led(4) = '0' and a_led(5) = '0',
              "diagnostic mode: no bad packet (LD4) or link error (LD5)");
        a_diag <= '0';
        frames(1);
        a_kbd(6) <= '1';                               -- 鍵盤已連線、PS 心跳
        a_kbd(7) <= '1';
        wait for 100 * T;

        done <= true;
        wait for 1 us;

        -- 7. 兩塊一樣、線上的封包、同步、時序、HDMI、ADV7511、LED
        report "packets: left " & integer'image(n_pkt_l) & ", right " & integer'image(n_pkt_r) &
               ", bad " & integer'image(n_pkt_err) & "; frames in this game " & integer'image(n_a) & " / " &
               integer'image(n_b);
        check(diff_err = 0, integer'image(diff_err) & " frame(s) where the two boards disagreed");
        check(n_pkt_err = 0, integer'image(n_pkt_err) & " bad packets on the link");
        check(n_pkt_l > 0 and n_pkt_r > 0, "both boards should have sent packets");
        check(sync_err = 0, "sync timing errors: " & integer'image(sync_err));
        check(tear_err = 0, "game state changed during the visible area");
        check(hclk_n > 1000 and hclk_err = 0, "HDMI pixel clock errors: " & integer'image(hclk_err));
        check(i2c_n >= 47 and i2c_err = 0, "ADV7511: " & integer'image(i2c_n) & " writes, " &
                                            integer'image(i2c_err) & " with a wrong address");
        check_adv(16#41#, 16#10#);     -- 開啟電源
        check_adv(16#15#, 16#01#);     -- YCbCr 4:2:2 輸入
        check_adv(16#16#, 16#38#);
        check_adv(16#48#, 16#08#);     -- 靠右對齊
        check_adv(16#17#, 16#61#);     -- 同步低電位有效、DE 產生器
        check_adv(16#35#, 16#24#);     -- DE 產生器：hsync 延遲 144、vsync 延遲 35、640 × 480
        check_adv(16#36#, 16#23#);
        check_adv(16#37#, 16#05#);
        check_adv(16#38#, 16#00#);
        check_adv(16#39#, 16#1E#);
        check_adv(16#3A#, 16#00#);
        check_adv(16#AF#, 16#04#);     -- DVI
        check(hdmi_ok = '1' and a_led(6) = '1', "LD6 should show the ADV7511 configuration succeeded");
        check(a_led(0) = '1' and b_led(0) = '1', "LD0 should follow each board's SW0, independently of speed");
        check(a_led(7) = heartbeat, "LD7 should be the heartbeat");
        check(a_led(1) = '1' and a_led(2) = '1', "LD1 / LD2 should follow kbd(6) / kbd(7)");
        check(a_led(3) = '1' and b_led(3) = '0', "LD3 = left side");

        if errors = 0 then
            report "HW_6_tb PASS";
        else
            report "HW_6_tb FAIL: " & integer'image(errors) & " error(s)" severity failure;
        end if;
        wait;
    end process;

end Behavioral;
