library IEEE;
use IEEE.STD_LOGIC_1164.ALL;
use IEEE.NUMERIC_STD.ALL;

-- HW6 一顆球（規格見 HW6/SPEC.md §5.3 ~ §5.6、§5.7）
--   HW5 的 HW_5_game 裡和球有關的部分搬出來，HW_6_game 例化兩次（多球模式）。電路和 HW5 相同：
--     SERVE 中（stick）黏在發球方擊球面；發球（launch）時設定方向、速度、vy；
--     PLAY 中每幀移動、撞牆反彈、穿過擊球面且與球拍重疊就擊球（反彈角度看打在哪一段、每 SPEEDUP_HITS 次加速），
--     越過畫面左右邊就出界（lose 一拍），這顆球停用（active = 0），由 HW_6_game 計分
--   所有暫存器只在 frame_tick 更新。判定的輸入（球、球拍的暫存器）也只在 frame_tick 改變，所以判定結果每拍先存進
--   r_* 暫存器、下一個 frame_tick 才用：一幀有上百萬拍，結果早就穩定了，100 MHz 下不用一拍算完（SPEC §16）
entity HW_6_ball is
    Generic (
        VX_SLOW      : positive := 4;
        VX_STEP      : positive := 2;
        VX_MAX       : positive := 12;
        SPEEDUP_HITS : positive := 2
    );
    Port (
        clk        : in  STD_LOGIC;
        reset      : in  STD_LOGIC;
        frame_tick : in  STD_LOGIC;
        play       : in  STD_LOGIC;                  -- 狀態是 PLAY
        stick      : in  STD_LOGIC;                  -- 狀態是 SERVE：位置跟著 stick_x / stick_y
        stick_x    : in  integer range 0 to 628;
        stick_y    : in  integer range 8 to 460;
        launch     : in  STD_LOGIC;                  -- 發球（frame_tick 那一拍）：這顆球出發
        launch_tl  : in  STD_LOGIC;                  -- '1' = 往左
        launch_spd : in  integer range 0 to VX_MAX;
        launch_vy  : in  integer range -4 to 4;
        kill       : in  STD_LOGIC;                  -- 這一球結束（frame_tick 那一拍）：停用
        pad_l      : in  integer range 8 to 376;
        pad_r      : in  integer range 8 to 376;
        active     : out STD_LOGIC;                  -- PLAY 中還在場上
        lose       : out STD_LOGIC;                  -- 這一幀出界（frame_tick 那一拍）
        lose_left  : out STD_LOGIC;                  -- 出界的是左邊（右方得分）
        ball_x     : out integer range 0 to 628;
        ball_y     : out integer range 8 to 460
    );
end HW_6_ball;

architecture Behavioral of HW_6_ball is

    -- 畫面配置（SPEC §4.1，與 HW_6_game 相同）
    constant FIELD_T    : positive := 8;
    constant FIELD_B    : positive := 472;
    constant PAD_W      : positive := 12;
    constant PAD_H      : positive := 96;
    constant PAD_L_X    : positive := 32;
    constant PAD_R_X    : positive := 596;
    constant PAD_Y_INIT : positive := 192;
    constant BALL       : positive := 12;
    constant BALL_Y_MIN : positive := FIELD_T;
    constant BALL_Y_MAX : positive := FIELD_B - BALL;             -- 460
    constant HIT_L_X    : positive := PAD_L_X + PAD_W;            -- 44
    constant HIT_R_X    : positive := PAD_R_X - BALL;             -- 584
    constant OUT_R_X    : positive := 640 - BALL;                 -- 628
    constant SERVE_DY   : positive := (PAD_H - BALL) / 2;         -- 42
    constant ZONE_H     : positive := PAD_H / 8;                  -- 12

    type vy_table_t is array (0 to 7) of integer range -4 to 4;
    constant BOUNCE_VY : vy_table_t := (-4, -3, -2, -1, 1, 2, 3, 4);

    signal act       : std_logic := '0';
    signal to_left   : std_logic := '0';        -- '1' = 球往左，接球方是左玩家
    signal spd       : integer range 0 to VX_MAX := VX_SLOW;
    signal hits      : integer range 0 to SPEEDUP_HITS - 1 := 0;
    signal vy        : integer range -4 to 4 := 0;
    signal bx        : integer range 0 to OUT_R_X := HIT_L_X;
    signal by        : integer range BALL_Y_MIN to BALL_Y_MAX := PAD_Y_INIT + SERVE_DY;

    -- 判定（組合邏輯，同 HW5 SPEC §7.2）
    signal nx        : integer range -64 to 704;
    signal ny_raw    : integer range -16 to 496;
    signal ny        : integer range BALL_Y_MIN to BALL_Y_MAX;
    signal vy_wall   : integer range -4 to 4;
    signal pad_rx    : integer range 8 to 376;  -- 接球方球拍
    signal overlap   : std_logic;
    signal cross     : std_logic;
    signal out_edge  : std_logic;
    signal zone_raw  : integer range -512 to 511;
    signal zone      : integer range 0 to 7;
    signal spd_up    : integer range 0 to VX_MAX;

    -- 判定結果的暫存器
    signal r_nx      : integer range -64 to 704 := 0;
    signal r_ny      : integer range BALL_Y_MIN to BALL_Y_MAX := BALL_Y_MIN;
    signal r_vy_wall : integer range -4 to 4 := 0;
    signal r_overlap : std_logic := '0';
    signal r_cross   : std_logic := '0';
    signal r_out     : std_logic := '0';
    signal r_zone    : integer range 0 to 7 := 0;
    signal r_spd_up  : integer range 0 to VX_MAX := 0;

    signal hit       : std_logic;
    signal lost      : std_logic;
    signal move      : std_logic;

begin

    nx     <= bx - spd when to_left = '1' else bx + spd;
    ny_raw <= by + vy;

    process(ny_raw, vy)
    begin
        if ny_raw < BALL_Y_MIN then
            ny      <= BALL_Y_MIN;
            vy_wall <= -vy;
        elsif ny_raw > BALL_Y_MAX then
            ny      <= BALL_Y_MAX;
            vy_wall <= -vy;
        else
            ny      <= ny_raw;
            vy_wall <= vy;
        end if;
    end process;

    pad_rx   <= pad_l when to_left = '1' else pad_r;
    overlap  <= '1' when ny + BALL > pad_rx and ny < pad_rx + PAD_H else '0';
    cross    <= '1' when (to_left = '1' and bx >= HIT_L_X and nx < HIT_L_X) or
                         (to_left = '0' and bx <= HIT_R_X and nx > HIT_R_X) else '0';
    out_edge <= '1' when (to_left = '1' and nx <= 0) or
                         (to_left = '0' and nx >= OUT_R_X) else '0';

    zone_raw <= ny + BALL / 2 - pad_rx;
    zone <= 0 when zone_raw < 1 * ZONE_H else
            1 when zone_raw < 2 * ZONE_H else
            2 when zone_raw < 3 * ZONE_H else
            3 when zone_raw < 4 * ZONE_H else
            4 when zone_raw < 5 * ZONE_H else
            5 when zone_raw < 6 * ZONE_H else
            6 when zone_raw < 7 * ZONE_H else
            7;

    spd_up <= VX_MAX when spd + VX_STEP > VX_MAX else spd + VX_STEP;

    -- 判定結果每拍存一次（輸入只在 frame_tick 改變，下一個 frame_tick 時早已穩定）
    process(clk)
    begin
        if rising_edge(clk) then
            r_nx      <= nx;
            r_ny      <= ny;
            r_vy_wall <= vy_wall;
            r_overlap <= overlap;
            r_cross   <= cross;
            r_out     <= out_edge;
            r_zone    <= zone;
            r_spd_up  <= spd_up;
        end if;
    end process;

    -- 這一幀的事件：PLAY 中還在場上的球才動
    hit  <= '1' when frame_tick = '1' and play = '1' and act = '1' and r_cross = '1' and r_overlap = '1' else '0';
    lost <= '1' when frame_tick = '1' and play = '1' and act = '1' and hit = '0' and r_out = '1' else '0';
    move <= '1' when frame_tick = '1' and play = '1' and act = '1' and hit = '0' and r_out = '0' else '0';

    process(clk)
    begin
        if rising_edge(clk) then
            if reset = '1' or lost = '1' or kill = '1' then
                act <= '0';
            elsif launch = '1' then
                act <= '1';
            end if;
        end if;
    end process;

    process(clk)
    begin
        if rising_edge(clk) then
            if reset = '1' then
                to_left <= '0';
            elsif launch = '1' then
                to_left <= launch_tl;
            elsif hit = '1' then
                to_left <= not to_left;
            end if;
        end if;
    end process;

    process(clk)
    begin
        if rising_edge(clk) then
            if reset = '1' then
                spd <= VX_SLOW;
            elsif launch = '1' then
                spd <= launch_spd;
            elsif hit = '1' and hits = SPEEDUP_HITS - 1 then
                spd <= r_spd_up;
            end if;
        end if;
    end process;

    process(clk)
    begin
        if rising_edge(clk) then
            if reset = '1' or launch = '1' then
                hits <= 0;
            elsif hit = '1' and hits = SPEEDUP_HITS - 1 then
                hits <= 0;
            elsif hit = '1' then
                hits <= hits + 1;
            end if;
        end if;
    end process;

    process(clk)
    begin
        if rising_edge(clk) then
            if reset = '1' then
                vy <= 0;
            elsif launch = '1' then
                vy <= launch_vy;
            elsif hit = '1' then
                vy <= BOUNCE_VY(r_zone);
            elsif move = '1' then
                vy <= r_vy_wall;
            end if;
        end if;
    end process;

    -- bx：SERVE 中黏在發球方擊球面；擊球時拉回擊球面；前進時取 nx
    process(clk)
    begin
        if rising_edge(clk) then
            if reset = '1' then
                bx <= HIT_L_X;
            elsif frame_tick = '1' and stick = '1' then
                bx <= stick_x;
            elsif hit = '1' and to_left = '1' then
                bx <= HIT_L_X;
            elsif hit = '1' then
                bx <= HIT_R_X;
            elsif move = '1' then
                bx <= r_nx;
            end if;
        end if;
    end process;

    process(clk)
    begin
        if rising_edge(clk) then
            if reset = '1' then
                by <= PAD_Y_INIT + SERVE_DY;
            elsif frame_tick = '1' and stick = '1' then
                by <= stick_y;
            elsif hit = '1' or move = '1' then
                by <= r_ny;
            end if;
        end if;
    end process;

    active    <= act;
    lose      <= lost;
    lose_left <= to_left;
    ball_x    <= bx;
    ball_y    <= by;

end Behavioral;
