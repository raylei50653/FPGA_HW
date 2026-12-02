library IEEE;
use IEEE.STD_LOGIC_1164.ALL;
use IEEE.NUMERIC_STD.ALL;

-- HW6 遊戲邏輯：狀態機、球拍、兩顆球、計分、閃爍（規格見 HW6/SPEC.md §5 ~ §7、§10.3）
--   HW5 的 HW_5_game 加上多球模式：球的移動、擊球、出界搬到 HW_6_ball，例化兩次（球 0、球 1）。
--   單球模式（sw_multi = '0'）只有球 0 出發，行為和 HW5 完全相同。
--   多球模式（發球時 sw_multi = '1'）：半場發球。球 0 照常發出；球 1 留在發球方的擊球面上（跟著球拍動），
--   等球 0 的中心越過中線才發出，往對方飛、垂直速度取那一幀 SERVE_VY 的相反號；之後兩顆各自移動、撞牆、擊球、加速。
--   計分（SPEC §5.7）：每顆球出界，對方就得 1 分、那顆球消失，其他球繼續打；
--   場上沒有球（還沒發出的球 1 也算在場上）、或有人到勝分，這一球才結束（進入 POINT），
--   由最後得分的一方（到勝分的一方）發下一球。
--
--   所有暫存器只在 frame_tick 更新；例外是發球鍵事件 req_l / req_r（隨時鎖存，frame_tick 時清除），
--   它們不直接畫在畫面上。frame_tick 落在每幀的垂直遮沒開頭，畫面合成在整幀可視期間看到的座標都不變。
--
--   ④ 遊戲 FSM      state、server、wait_cnt、req_l、req_r
--   ⑤ 半場發球      pend1、srv1、spd1（球 1 等著發出）
--   ⑤ 判定          serve、lose、over、again（組合邏輯：這一幀要發生什麼）
--   ⑤ 球拍          pad_l_y、pad_r_y
--   ⑤ 球            u_b0、u_b1（HW_6_ball）
--   ⑥ 計分與閃爍    score_l、score_r、blink_cnt、blink_on
--
--   座標單位為像素，畫面 640×480；常數見 SPEC §4.1
entity HW_6_game is
    Generic (
        PADDLE_SPEED      : positive := 6;      -- 球拍每幀移動的像素
        VX_SLOW           : positive := 4;      -- SW3 撥下：發球時的水平速度（像素／幀）
        VX_FAST           : positive := 6;      -- SW3 撥上
        VX_STEP           : positive := 2;      -- 每次加速增加的水平速度
        VX_MAX            : positive := 12;     -- 水平速度上限
        SPEEDUP_HITS      : positive := 2;      -- 每回擊幾次加速一階
        WIN_SCORE         : positive := 5;      -- 1 ~ 8
        BLINK_HALF_FRAMES : positive := 30;     -- 閃爍半週期（約 0.5 s）
        SCORE_SHOW_FRAMES : positive := 120     -- POINT 長度（約 2 s）
    );
    Port (
        clk        : in  STD_LOGIC;
        reset      : in  STD_LOGIC;
        frame_tick : in  STD_LOGIC;             -- 每幀一拍，落在垂直遮沒開頭
        press_l    : in  STD_LOGIC;             -- 發球鍵按下瞬間的單拍脈衝
        press_r    : in  STD_LOGIC;
        up_l       : in  STD_LOGIC;             -- 左球拍往上（電位）
        dn_l       : in  STD_LOGIC;
        up_r       : in  STD_LOGIC;
        dn_r       : in  STD_LOGIC;
        sw_speed   : in  STD_LOGIC;             -- '1' = 快速發球，發球時取樣
        sw_multi   : in  STD_LOGIC := '0';      -- '1' = 多球模式，發球時取樣
        phase      : out integer range 0 to 3;  -- 0 SERVE、1 PLAY、2 POINT、3 OVER
        server     : out STD_LOGIC;             -- '1' = 左方發球；POINT / OVER 中也代表得分方 / 勝方
        ball_x     : out unsigned(9 downto 0);  -- 球 0 左上角
        ball_y     : out unsigned(8 downto 0);
        ball2_x    : out unsigned(9 downto 0);  -- 球 1 左上角
        ball2_y    : out unsigned(8 downto 0);
        ball_on    : out STD_LOGIC_VECTOR(1 downto 0);   -- 要畫哪幾顆球：bit 0 球 0、bit 1 球 1（含還沒發出的）
        pad_l_y    : out unsigned(8 downto 0);  -- 球拍上緣
        pad_r_y    : out unsigned(8 downto 0);
        score_l    : out unsigned(3 downto 0);
        score_r    : out unsigned(3 downto 0);
        blink_on   : out STD_LOGIC;             -- POINT / OVER 的 1 Hz 閃爍；SERVE / PLAY 恆為 '1'
        heartbeat  : out STD_LOGIC              -- 每 32 幀翻轉一次
    );
end HW_6_game;

architecture Behavioral of HW_6_game is

    -- 畫面配置（SPEC §4.1）
    constant FIELD_T    : positive := 8;
    constant FIELD_B    : positive := 472;
    constant PAD_W      : positive := 12;
    constant PAD_H      : positive := 96;
    constant PAD_L_X    : positive := 32;
    constant PAD_R_X    : positive := 596;
    constant PAD_Y_MIN  : positive := FIELD_T;
    constant PAD_Y_MAX  : positive := FIELD_B - PAD_H;            -- 376
    constant PAD_Y_INIT : positive := (PAD_Y_MIN + PAD_Y_MAX) / 2; -- 192
    constant BALL       : positive := 12;
    constant HIT_L_X    : positive := PAD_L_X + PAD_W;            -- 44：左球拍擊球面（右緣）
    constant HIT_R_X    : positive := PAD_R_X - BALL;             -- 584：右球拍擊球面（左緣）減球寬
    constant SERVE_DY   : positive := (PAD_H - BALL) / 2;         -- 42：發球時球對齊球拍中央
    constant MID_X      : positive := 320 - BALL / 2;             -- 314：球的 x 到這裡，中心就在中線上

    -- 發球的垂直速度（SPEC §5.2）；多球模式的球 1 取它發出那一幀的相反號
    type serve_table_t is array (0 to 3) of integer range -4 to 4;
    constant SERVE_VY  : serve_table_t := (-2, -1, 1, 2);

    -- ④ 遊戲 FSM
    type state_t is (S_SERVE, S_PLAY, S_POINT, S_OVER);
    signal state    : state_t := S_SERVE;
    signal srv      : std_logic := '1';
    signal wait_cnt : integer range 0 to SCORE_SHOW_FRAMES - 1 := 0;
    signal req_l    : std_logic := '0';         -- 上一個 frame_tick 之後按過（SPEC §7.1）
    signal req_r    : std_logic := '0';
    signal any_l    : std_logic;                -- 鎖存的或這一拍剛來的按下事件
    signal any_r    : std_logic;

    -- ⑤ 球拍
    signal pad_l     : integer range PAD_Y_MIN to PAD_Y_MAX := PAD_Y_INIT;
    signal pad_r     : integer range PAD_Y_MIN to PAD_Y_MAX := PAD_Y_INIT;
    signal frame_cnt : integer range 0 to 255 := 0;

    -- ⑤ 球
    signal play      : std_logic;
    signal stick     : std_logic;
    signal stick_x   : integer range 0 to 628;
    signal stick_y   : integer range 8 to 460;
    signal stick1    : std_logic;                -- 球 1：SERVE 中、或等著發出時黏在擊球面
    signal stick_x1  : integer range 0 to 628;
    signal stick_y1  : integer range 8 to 460;
    signal pend1     : std_logic := '0';         -- 球 1 等著發出
    signal half0     : std_logic;                -- 球 0 的中心已經越過中線（往對方那一側）
    signal srv1      : std_logic := '1';         -- 這一球的發球方（球 1 從他的球拍發出）
    signal spd1      : integer range 0 to VX_MAX := VX_SLOW;   -- 發球時 SW3 選的速度，球 1 用
    signal launch0   : std_logic;
    signal launch1   : std_logic;
    signal l_tl      : std_logic;                -- 發球方向：往對方
    signal l_tl1     : std_logic;
    signal l_spd     : integer range 0 to VX_MAX;
    signal l_vy0     : integer range -4 to 4;
    signal l_vy1     : integer range -4 to 4;
    signal act0      : std_logic;
    signal act1      : std_logic;
    signal lose0     : std_logic;
    signal lose1     : std_logic;
    signal left0     : std_logic;                -- 出界的是左邊（右方得分）
    signal left1     : std_logic;
    signal bx0, bx1  : integer range 0 to 628;
    signal by0, by1  : integer range 8 to 460;

    -- ⑤⑥ 判定（組合邏輯）
    signal pts_l     : integer range 0 to 2;    -- 這一幀左方得幾分
    signal pts_r     : integer range 0 to 2;
    signal new_l     : integer range 0 to WIN_SCORE;   -- 加分後（不超過勝分）
    signal new_r     : integer range 0 to WIN_SCORE;
    signal win_l     : std_logic;               -- 這一幀左方到勝分
    signal win_r     : std_logic;
    signal remain    : std_logic;               -- 這一幀之後場上還有球
    signal srv_next  : std_logic;               -- 這一幀有球出界時，下一球的發球方

    signal serve     : std_logic;   -- SERVE：發球方按下
    signal lose      : std_logic;   -- PLAY：有球出界（計分）
    signal rally_end : std_logic;   -- PLAY：這一球結束 → POINT
    signal again     : std_logic;   -- OVER：任一鍵重新開局
    signal point_end : std_logic;   -- POINT：顯示時間到

    -- ⑥ 計分與閃爍
    signal sc_l      : integer range 0 to WIN_SCORE := 0;
    signal sc_r      : integer range 0 to WIN_SCORE := 0;
    signal blink_cnt : integer range 0 to BLINK_HALF_FRAMES - 1 := 0;
    signal blink     : std_logic := '1';

begin

    assert VX_SLOW mod 2 = 0 and VX_FAST mod 2 = 0 and VX_STEP mod 2 = 0 and VX_MAX mod 2 = 0
        report "VX_SLOW, VX_FAST, VX_STEP and VX_MAX must be even (ball_x stays even for 4:2:2)"
        severity failure;
    assert VX_SLOW <= VX_FAST and VX_FAST <= VX_MAX and VX_MAX <= 32
        report "Need VX_SLOW <= VX_FAST <= VX_MAX <= 32" severity failure;
    assert PADDLE_SPEED <= PAD_H
        report "PADDLE_SPEED must not exceed the paddle height" severity failure;
    assert WIN_SCORE <= 8
        report "WIN_SCORE must be 1 to 8" severity failure;
    assert SCORE_SHOW_FRAMES mod (2 * BLINK_HALF_FRAMES) = 0
        report "SCORE_SHOW_FRAMES must be a multiple of 2 * BLINK_HALF_FRAMES" severity failure;

    --------------------------------------------------
    -- ④ 按鍵事件鎖存：press 可能出現在任何一拍，留到下一個 frame_tick 處理
    --------------------------------------------------
    process(clk)
    begin
        if rising_edge(clk) then
            if reset = '1' or frame_tick = '1' then
                req_l <= '0';
            elsif press_l = '1' then
                req_l <= '1';
            end if;
        end if;
    end process;

    process(clk)
    begin
        if rising_edge(clk) then
            if reset = '1' or frame_tick = '1' then
                req_r <= '0';
            elsif press_r = '1' then
                req_r <= '1';
            end if;
        end if;
    end process;

    any_l <= req_l or press_l;
    any_r <= req_r or press_r;

    --------------------------------------------------
    -- ⑤ 兩顆球（HW_6_ball）：SERVE 中都黏在發球方擊球面（只畫球 0）；發球時球 0 一定出發，
    --   多球模式球 1 也出發，垂直速度相反
    --------------------------------------------------
    play    <= '1' when state = S_PLAY else '0';
    stick   <= '1' when state = S_SERVE else '0';
    stick_x <= HIT_L_X when srv = '1' else HIT_R_X;
    stick_y <= pad_l + SERVE_DY when srv = '1' else pad_r + SERVE_DY;   -- 這一幀移動前的球拍
    l_tl    <= not srv;
    l_spd   <= VX_FAST when sw_speed = '1' else VX_SLOW;
    l_vy0   <= SERVE_VY(frame_cnt mod 4);
    l_vy1   <= -SERVE_VY(frame_cnt mod 4);
    launch0 <= serve;

    -- 半場發球：發球時球 1 進入等待（pend1），PLAY 中等球 0 的中心越過中線（左方發球 x >= 314、右方 x <= 314），
    --   下一個 frame_tick 從發球方的擊球面發出；球 0 一定先過中線才可能出界，保險起見球 0 不在場上也立刻發出。
    --   等待中位置跟著發球方的球拍（這一幀移動前），這一球結束時一起取消
    stick1   <= '1' when state = S_SERVE or pend1 = '1' else '0';
    stick_x1 <= stick_x when state = S_SERVE else
                HIT_L_X when srv1 = '1' else HIT_R_X;
    stick_y1 <= stick_y when state = S_SERVE else
                pad_l + SERVE_DY when srv1 = '1' else pad_r + SERVE_DY;
    l_tl1    <= not srv1;
    half0    <= '1' when (srv1 = '1' and bx0 >= MID_X) or (srv1 = '0' and bx0 <= MID_X) else '0';
    launch1  <= '1' when frame_tick = '1' and state = S_PLAY and pend1 = '1' and (half0 = '1' or act0 = '0')
                else '0';

    process(clk)
    begin
        if rising_edge(clk) then
            if reset = '1' or launch1 = '1' or rally_end = '1' then
                pend1 <= '0';
            elsif serve = '1' and sw_multi = '1' then
                pend1 <= '1';
            end if;
        end if;
    end process;

    -- 發球時記下發球方與速度：球 1 晚發，但還是從同一個發球方、用同一個速度
    process(clk)
    begin
        if rising_edge(clk) then
            if reset = '1' then
                srv1 <= '1';
                spd1 <= VX_SLOW;
            elsif serve = '1' then
                srv1 <= srv;
                spd1 <= l_spd;
            end if;
        end if;
    end process;

    u_b0 : entity work.HW_6_ball
        generic map (VX_SLOW => VX_SLOW, VX_STEP => VX_STEP, VX_MAX => VX_MAX, SPEEDUP_HITS => SPEEDUP_HITS)
        port map (
            clk => clk, reset => reset, frame_tick => frame_tick, play => play,
            stick => stick, stick_x => stick_x, stick_y => stick_y,
            launch => launch0, launch_tl => l_tl, launch_spd => l_spd, launch_vy => l_vy0,
            kill => rally_end, pad_l => pad_l, pad_r => pad_r,
            active => act0, lose => lose0, lose_left => left0, ball_x => bx0, ball_y => by0
        );

    u_b1 : entity work.HW_6_ball
        generic map (VX_SLOW => VX_SLOW, VX_STEP => VX_STEP, VX_MAX => VX_MAX, SPEEDUP_HITS => SPEEDUP_HITS)
        port map (
            clk => clk, reset => reset, frame_tick => frame_tick, play => play,
            stick => stick1, stick_x => stick_x1, stick_y => stick_y1,
            launch => launch1, launch_tl => l_tl1, launch_spd => spd1, launch_vy => l_vy1,
            kill => rally_end, pad_l => pad_l, pad_r => pad_r,
            active => act1, lose => lose1, lose_left => left1, ball_x => bx1, ball_y => by1
        );

    --------------------------------------------------
    -- ⑤⑥ 判定（組合邏輯）：這一幀要發生什麼（SPEC §5.7、§7.2）
    --   球出界：往左出界右方得分、往右出界左方得分；分數不超過 WIN_SCORE
    --   這一球結束：出界之後場上沒有球（還沒發出的球 1 也算在場上），或有人到勝分（剩下的球一起收掉）
    --   下一球的發球方：到勝分的一方；否則是這一幀得分的一方（兩顆同一幀出界、得分方不同時看球 1）
    --------------------------------------------------
    pts_l <= 2 when lose0 = '1' and left0 = '0' and lose1 = '1' and left1 = '0' else
             1 when (lose0 = '1' and left0 = '0') or (lose1 = '1' and left1 = '0') else 0;
    pts_r <= 2 when lose0 = '1' and left0 = '1' and lose1 = '1' and left1 = '1' else
             1 when (lose0 = '1' and left0 = '1') or (lose1 = '1' and left1 = '1') else 0;
    new_l <= WIN_SCORE when sc_l + pts_l > WIN_SCORE else sc_l + pts_l;
    new_r <= WIN_SCORE when sc_r + pts_r > WIN_SCORE else sc_r + pts_r;
    win_l <= '1' when pts_l > 0 and new_l = WIN_SCORE else '0';
    win_r <= '1' when pts_r > 0 and new_r = WIN_SCORE else '0';
    remain <= '1' when (act0 = '1' and lose0 = '0') or (act1 = '1' and lose1 = '0') or pend1 = '1' else '0';
    srv_next <= '1'          when win_l = '1' else
                '0'          when win_r = '1' else
                not left1    when lose1 = '1' else
                not left0;

    serve     <= '1' when frame_tick = '1' and state = S_SERVE and
                          ((srv = '1' and any_l = '1') or (srv = '0' and any_r = '1')) else '0';
    lose      <= lose0 or lose1;           -- 已經和 frame_tick、PLAY 取過 AND
    rally_end <= '1' when lose = '1' and (remain = '0' or win_l = '1' or win_r = '1') else '0';
    again     <= '1' when frame_tick = '1' and state = S_OVER and (any_l = '1' or any_r = '1') else '0';
    point_end <= '1' when frame_tick = '1' and state = S_POINT and wait_cnt = SCORE_SHOW_FRAMES - 1 else '0';

    --------------------------------------------------
    -- ④ 遊戲 FSM
    --------------------------------------------------
    process(clk)
    begin
        if rising_edge(clk) then
            if reset = '1' then
                state <= S_SERVE;
            elsif serve = '1' then
                state <= S_PLAY;
            elsif rally_end = '1' then
                state <= S_POINT;
            elsif point_end = '1' and ((srv = '1' and sc_l = WIN_SCORE) or (srv = '0' and sc_r = WIN_SCORE)) then
                state <= S_OVER;
            elsif point_end = '1' then
                state <= S_SERVE;
            elsif again = '1' then
                state <= S_SERVE;               -- srv 不變：上一局勝方先發
            end if;
        end if;
    end process;

    process(clk)
    begin
        if rising_edge(clk) then
            if reset = '1' then
                srv <= '1';
            elsif lose = '1' then
                srv <= srv_next;
            end if;
        end if;
    end process;

    process(clk)
    begin
        if rising_edge(clk) then
            if reset = '1' or state /= S_POINT then
                wait_cnt <= 0;
            elsif frame_tick = '1' and point_end = '0' then
                wait_cnt <= wait_cnt + 1;
            end if;
        end if;
    end process;

    --------------------------------------------------
    -- ⑤ 球拍（SPEC §5.1）：按住「上」每幀往上、按住「下」每幀往下；
    --   都沒按或兩個同時按就停在原地，碰到牆就停住，任何狀態都會動
    --------------------------------------------------
    process(clk)
    begin
        if rising_edge(clk) then
            if reset = '1' then
                pad_l <= PAD_Y_INIT;
            elsif frame_tick = '0' or up_l = dn_l then
                null;
            elsif up_l = '1' and pad_l - PADDLE_SPEED < PAD_Y_MIN then
                pad_l <= PAD_Y_MIN;
            elsif up_l = '1' then
                pad_l <= pad_l - PADDLE_SPEED;
            elsif pad_l + PADDLE_SPEED > PAD_Y_MAX then
                pad_l <= PAD_Y_MAX;
            else
                pad_l <= pad_l + PADDLE_SPEED;
            end if;
        end if;
    end process;

    process(clk)
    begin
        if rising_edge(clk) then
            if reset = '1' then
                pad_r <= PAD_Y_INIT;
            elsif frame_tick = '0' or up_r = dn_r then
                null;
            elsif up_r = '1' and pad_r - PADDLE_SPEED < PAD_Y_MIN then
                pad_r <= PAD_Y_MIN;
            elsif up_r = '1' then
                pad_r <= pad_r - PADDLE_SPEED;
            elsif pad_r + PADDLE_SPEED > PAD_Y_MAX then
                pad_r <= PAD_Y_MAX;
            else
                pad_r <= pad_r + PADDLE_SPEED;
            end if;
        end if;
    end process;

    -- frame_cnt：自由計數，給發球方向與心跳用
    process(clk)
    begin
        if rising_edge(clk) then
            if reset = '1' then
                frame_cnt <= 0;
            elsif frame_tick = '1' and frame_cnt = 255 then
                frame_cnt <= 0;
            elsif frame_tick = '1' then
                frame_cnt <= frame_cnt + 1;
            end if;
        end if;
    end process;

    --------------------------------------------------
    -- ⑥ 計分：每顆球出界對方加分（不超過勝分）；OVER 中按任一鍵歸零
    --------------------------------------------------
    process(clk)
    begin
        if rising_edge(clk) then
            if reset = '1' or again = '1' then
                sc_l <= 0;
                sc_r <= 0;
            elsif lose = '1' then
                sc_l <= new_l;
                sc_r <= new_r;
            end if;
        end if;
    end process;

    --------------------------------------------------
    -- ⑥ 1 Hz 閃爍（SPEC §10.3）
    --------------------------------------------------
    process(clk)
    begin
        if rising_edge(clk) then
            if reset = '1' or state = S_SERVE or state = S_PLAY then
                blink_cnt <= 0;
                blink     <= '1';
            elsif frame_tick = '1' and blink_cnt = BLINK_HALF_FRAMES - 1 then
                blink_cnt <= 0;
                blink     <= not blink;
            elsif frame_tick = '1' then
                blink_cnt <= blink_cnt + 1;
            end if;
        end if;
    end process;

    --------------------------------------------------
    -- 輸出
    --------------------------------------------------
    phase <= 0 when state = S_SERVE else
             1 when state = S_PLAY  else
             2 when state = S_POINT else
             3;
    server     <= srv;
    ball_x     <= to_unsigned(bx0, 10);
    ball_y     <= to_unsigned(by0, 9);
    ball2_x    <= to_unsigned(bx1, 10);
    ball2_y    <= to_unsigned(by1, 9);
    ball_on(0) <= '1' when state = S_SERVE or (state = S_PLAY and act0 = '1') else '0';
    ball_on(1) <= '1' when state = S_PLAY and (act1 = '1' or pend1 = '1') else '0';
    pad_l_y    <= to_unsigned(pad_l, 9);
    pad_r_y    <= to_unsigned(pad_r, 9);
    score_l    <= to_unsigned(sc_l, 4);
    score_r    <= to_unsigned(sc_r, 4);
    blink_on   <= blink;
    heartbeat  <= '1' when (frame_cnt / 32) mod 2 = 1 else '0';

end Behavioral;
