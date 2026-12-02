library IEEE;
use IEEE.STD_LOGIC_1164.ALL;
use IEEE.NUMERIC_STD.ALL;

-- HW6 遊戲邏輯測試檔（驗證計畫見 HW6/SPEC.md §14.1）
--   直接例化 HW_6_game，每 4 個 clk 送一個 frame_tick（不用真的掃一幀），直接驅動發球鍵的按下脈衝
--   press_l / press_r 與鍵盤上下鍵的電位 up_l、dn_l、up_r、dn_r。
--   ref_model 依 SPEC §5、§7 自己算一份遊戲狀態，每幀與 DUT 的輸出逐項比對。
--   前半段是定向測試（reset、球拍、只有發球方能發球、起始球速），後半段兩支球拍自動追球對打，
--   SW2（多球模式）隨機切換，並統計擊球的 8 個 zone、撞牆、加速到上限、左右失分、OVER、重新開局、
--   多球發球、第二顆在半場發出、一顆出界但這一球繼續、到勝分時收掉場上的球都有出現。
--   球 0 的 spd、vy、to_left 以 VHDL-2008 external name 讀取（u_b0 是第一個 HW_6_ball，xsim 2018.3 只認得
--   第一個 instance，球 1 只比對 port），需以 VHDL 2008 編譯；最後印出 PASS / FAIL。
entity HW_6_game_tb is
end HW_6_game_tb;

architecture sim of HW_6_game_tb is

    constant T        : time := 10 ns;

    -- DUT generic（縮短 POINT 與閃爍，讓對打時常出現 OVER）
    constant SPEED    : positive := 6;
    constant V_SLOW   : positive := 4;
    constant V_FAST   : positive := 6;
    constant V_STEP   : positive := 2;
    constant V_MAX    : positive := 12;
    constant SP_HITS  : positive := 2;
    constant WIN      : positive := 3;
    constant HALF     : positive := 2;
    constant SHOW     : positive := 8;
    constant N_RALLY  : positive := 30000;    -- 自動對打的幀數
    constant MID_X    : integer := 314;       -- 球 0 的 x 越過這裡（中心過中線）才發第二顆球

    -- 畫面配置（SPEC §4.1）
    constant PAD_H      : integer := 96;      -- 球拍 12 × 96
    constant PAD_Y_MIN  : integer := 8;
    constant PAD_Y_MAX  : integer := 376;     -- 472 − 96
    constant PAD_Y_INIT : integer := 192;
    constant BALL       : integer := 12;      -- 球 12 × 12
    constant BALL_Y_MIN : integer := 8;
    constant BALL_Y_MAX : integer := 460;     -- 472 − 12
    constant HIT_L_X    : integer := 44;      -- 左球拍 32 ~ 44 的右緣
    constant HIT_R_X    : integer := 584;     -- 右球拍 596 ~ 608 的左緣減球寬
    constant OUT_R_X    : integer := 628;     -- 640 − 12
    constant SERVE_DY   : integer := 42;      -- (96 − 12) / 2

    type int8_t is array (0 to 7) of integer;
    constant BOUNCE_VY : int8_t := (-4, -3, -2, -1, 1, 2, 3, 4);
    type int4_t is array (0 to 3) of integer;
    constant SERVE_VY  : int4_t := (-2, -1, 1, 2);

    signal clk        : std_logic := '0';
    signal reset      : std_logic := '1';
    signal frame_tick : std_logic := '0';
    signal press_l    : std_logic := '0';
    signal press_r    : std_logic := '0';
    signal up_l       : std_logic := '0';    -- 鍵盤電位：W、S、↑、↓
    signal dn_l       : std_logic := '0';
    signal up_r       : std_logic := '0';
    signal dn_r       : std_logic := '0';
    signal sw_speed   : std_logic := '0';
    signal sw_multi   : std_logic := '0';

    signal phase      : integer range 0 to 3;
    signal server     : std_logic;
    signal ball_x     : unsigned(9 downto 0);
    signal ball_y     : unsigned(8 downto 0);
    signal ball2_x    : unsigned(9 downto 0);
    signal ball2_y    : unsigned(8 downto 0);
    signal ball_on    : std_logic_vector(1 downto 0);
    signal pad_l_y    : unsigned(8 downto 0);
    signal pad_r_y    : unsigned(8 downto 0);
    signal score_l    : unsigned(3 downto 0);
    signal score_r    : unsigned(3 downto 0);
    signal blink_on   : std_logic;
    signal heartbeat  : std_logic;

    signal done       : boolean := false;

    -- 參考模型的比對結果與統計（ref_model 寫、stim 讀）
    signal m_errors   : natural := 0;
    signal m_frames   : natural := 0;
    type cnt8_t is array (0 to 7) of natural;
    signal cov_zone   : cnt8_t := (others => 0);
    signal cov_wall   : natural := 0;
    signal cov_speed  : natural := 0;    -- 加速次數
    signal cov_vmax   : natural := 0;    -- spd = VX_MAX 時擊到球
    signal cov_lose_l : natural := 0;
    signal cov_lose_r : natural := 0;
    signal cov_over   : natural := 0;
    signal cov_again  : natural := 0;
    signal cov_coinc  : natural := 0;    -- 和 frame_tick 同一拍的按下事件被處理
    signal cov_multi  : natural := 0;    -- 多球發球
    signal cov_part   : natural := 0;    -- 一顆出界、這一球繼續打
    signal cov_kill   : natural := 0;    -- 到勝分，場上還有球被收掉
    signal cov_both   : natural := 0;    -- 兩顆都在場上時擊到球
    signal cov_stag   : natural := 0;    -- 第二顆球在半場發出

    -- 參考模型的球（給 stim 追球用）
    type int2_t is array (0 to 1) of integer;
    type bool2_t is array (0 to 1) of boolean;
    signal m_act      : bool2_t := (others => false);
    signal m_tl       : int2_t := (others => 0);
    signal m_by       : int2_t := (others => 0);
    signal m_bx       : int2_t := (others => 0);

begin

    clk <= not clk after T / 2 when not done else '0';

    dut : entity work.HW_6_game
        generic map (
            PADDLE_SPEED => SPEED, VX_SLOW => V_SLOW, VX_FAST => V_FAST, VX_STEP => V_STEP,
            VX_MAX => V_MAX, SPEEDUP_HITS => SP_HITS, WIN_SCORE => WIN,
            BLINK_HALF_FRAMES => HALF, SCORE_SHOW_FRAMES => SHOW)
        port map (
            clk => clk, reset => reset, frame_tick => frame_tick,
            press_l => press_l, press_r => press_r, up_l => up_l, dn_l => dn_l, up_r => up_r, dn_r => dn_r,
            sw_speed => sw_speed, sw_multi => sw_multi,
            phase => phase, server => server, ball_x => ball_x, ball_y => ball_y,
            ball2_x => ball2_x, ball2_y => ball2_y, ball_on => ball_on,
            pad_l_y => pad_l_y, pad_r_y => pad_r_y, score_l => score_l, score_r => score_r,
            blink_on => blink_on, heartbeat => heartbeat);

    watchdog : process
    begin
        wait for 50 ms;
        assert done report "HW_6_game_tb FAIL: timeout" severity failure;
        wait;
    end process;

    --------------------------------------------------
    -- 參考模型：依 SPEC 逐幀更新，每個 frame_tick 先比對 DUT 的輸出（上一幀的結果），再算這一幀
    --   兩顆球各一組狀態（索引 0、1）；單球模式只有球 0 出發
    --------------------------------------------------
    ref_model : process
        alias d_spd     is << signal .HW_6_game_tb.dut.u_b0.spd     : integer range 0 to V_MAX >>;
        alias d_vy      is << signal .HW_6_game_tb.dut.u_b0.vy      : integer range -4 to 4 >>;
        alias d_to_left is << signal .HW_6_game_tb.dut.u_b0.to_left : std_logic >>;
        variable st, srv, wcnt          : integer;   -- st: 0 SERVE、1 PLAY、2 POINT、3 OVER；srv: 1 = 左
        variable req_l, req_r           : boolean;
        variable any_l, any_r           : boolean;
        variable pl, pr                 : integer;   -- 球拍上緣
        variable tl, spd, hits, vy, bx, by : int2_t; -- tl: 1 = 球往左
        variable act, lost              : bool2_t;
        variable pend1, pend_pre        : boolean;   -- 球 1 等著發出（半場發球）
        variable srv1, spd1             : integer;
        variable bx0_pre                : integer;   -- 球 0 這一幀移動前的 x
        variable act0_pre               : boolean;
        variable sl, sr, bcnt, blink    : integer;
        variable fcnt                   : integer;
        variable nx, ny, vyw, prx, zr   : integer;
        variable zone                   : integer;
        variable over_l, cr, outx       : boolean;
        variable n_st, n_srv            : integer;
        variable p_l, p_r, nl, nr       : integer;
        variable w_l, w_r, remain, anyl : boolean;
        variable errs, frames           : natural := 0;
        variable c_zone                 : cnt8_t := (others => 0);
        variable c_wall, c_speed, c_vmax, c_ll, c_lr, c_over, c_again, c_coinc : natural := 0;
        variable c_multi, c_part, c_kill, c_both, c_stag : natural := 0;

        procedure expect(cond : boolean; msg : string) is
        begin
            if not cond then
                errs := errs + 1;
                if errs <= 20 then
                    report "frame " & integer'image(frames) & ": " & msg severity error;
                end if;
            end if;
        end procedure;

        procedure init is
        begin
            st := 0; srv := 1; wcnt := 0; req_l := false; req_r := false;
            pl := PAD_Y_INIT; pr := PAD_Y_INIT;
            for k in 0 to 1 loop
                tl(k) := 0; spd(k) := V_SLOW; hits(k) := 0; vy(k) := 0;
                bx(k) := HIT_L_X; by(k) := PAD_Y_INIT + SERVE_DY; act(k) := false;
            end loop;
            sl := 0; sr := 0; bcnt := 0; blink := 1; fcnt := 0;
            pend1 := false; srv1 := 1; spd1 := V_SLOW;
        end procedure;

    begin
        init;
        loop
            wait until rising_edge(clk);
            exit when done;
            if reset = '1' then
                init;
            elsif frame_tick = '0' then
                if press_l = '1' then req_l := true; end if;
                if press_r = '1' then req_r := true; end if;
            else
                -- 1. 比對上一幀的結果
                expect(phase = st, "phase " & integer'image(phase) & " /= " & integer'image(st));
                expect((server = '1') = (srv = 1), "server");
                expect(to_integer(ball_x) = bx(0), "ball_x " & integer'image(to_integer(ball_x)) & " /= " & integer'image(bx(0)));
                expect(to_integer(ball_y) = by(0), "ball_y " & integer'image(to_integer(ball_y)) & " /= " & integer'image(by(0)));
                expect(to_integer(ball2_x) = bx(1), "ball2_x " & integer'image(to_integer(ball2_x)) & " /= " & integer'image(bx(1)));
                expect(to_integer(ball2_y) = by(1), "ball2_y " & integer'image(to_integer(ball2_y)) & " /= " & integer'image(by(1)));
                expect((ball_on(0) = '1') = (st = 0 or (st = 1 and act(0))), "ball_on(0)");
                expect((ball_on(1) = '1') = (st = 1 and (act(1) or pend1)), "ball_on(1)");
                expect(to_integer(pad_l_y) = pl, "pad_l_y " & integer'image(to_integer(pad_l_y)) & " /= " & integer'image(pl));
                expect(to_integer(pad_r_y) = pr, "pad_r_y " & integer'image(to_integer(pad_r_y)) & " /= " & integer'image(pr));
                expect(to_integer(score_l) = sl and to_integer(score_r) = sr, "score");
                expect((blink_on = '1') = (blink = 1), "blink_on");
                expect(d_spd = spd(0), "spd " & integer'image(d_spd) & " /= " & integer'image(spd(0)));
                expect(d_vy = vy(0), "vy " & integer'image(d_vy) & " /= " & integer'image(vy(0)));
                expect((d_to_left = '1') = (tl(0) = 1), "to_left");
                expect((heartbeat = '1') = ((fcnt / 32) mod 2 = 1), "heartbeat");
                expect(to_integer(ball_x) mod 2 = 0 and to_integer(ball2_x) mod 2 = 0, "ball_x is odd");
                expect(by(0) >= BALL_Y_MIN and by(0) <= BALL_Y_MAX and by(1) >= BALL_Y_MIN and by(1) <= BALL_Y_MAX,
                       "ball_y out of the field");
                frames := frames + 1;

                -- 2. 算這一幀（SPEC §5、§7）
                any_l := req_l or press_l = '1';
                any_r := req_r or press_r = '1';
                if (press_l = '1' and not req_l) or (press_r = '1' and not req_r) then
                    if st = 0 or st = 3 then
                        c_coinc := c_coinc + 1;
                    end if;
                end if;
                req_l := false;
                req_r := false;
                n_st  := st;
                n_srv := srv;

                case st is
                    when 0 =>                                       -- SERVE：兩顆球都黏在發球方球拍
                        for k in 0 to 1 loop
                            if srv = 1 then
                                bx(k) := HIT_L_X; by(k) := pl + SERVE_DY;
                            else
                                bx(k) := HIT_R_X; by(k) := pr + SERVE_DY;
                            end if;
                        end loop;
                        if (srv = 1 and any_l) or (srv = 0 and any_r) then
                            n_st := 1;
                            tl(0) := 1 - srv;                       -- 球 0 發出
                            if sw_speed = '1' then spd(0) := V_FAST; else spd(0) := V_SLOW; end if;
                            vy(0)   := SERVE_VY(fcnt mod 4);
                            hits(0) := 0;
                            act(0)  := true;
                            srv1 := srv;
                            spd1 := spd(0);
                            if sw_multi = '1' then                  -- 多球：球 1 等球 0 過中線才發出
                                pend1   := true;
                                c_multi := c_multi + 1;
                            end if;
                        end if;

                    when 1 =>                                       -- PLAY：每顆在場上的球各自移動
                        bx0_pre  := bx(0);
                        act0_pre := act(0);
                        for k in 0 to 1 loop
                            lost(k) := false;
                            if act(k) then
                                if tl(k) = 1 then nx := bx(k) - spd(k); else nx := bx(k) + spd(k); end if;
                                ny  := by(k) + vy(k);
                                vyw := vy(k);
                                if ny < BALL_Y_MIN then
                                    ny := BALL_Y_MIN; vyw := -vy(k);
                                elsif ny > BALL_Y_MAX then
                                    ny := BALL_Y_MAX; vyw := -vy(k);
                                end if;
                                if tl(k) = 1 then prx := pl; else prx := pr; end if;
                                over_l := ny + BALL > prx and ny < prx + PAD_H;
                                cr     := (tl(k) = 1 and bx(k) >= HIT_L_X and nx < HIT_L_X) or
                                          (tl(k) = 0 and bx(k) <= HIT_R_X and nx > HIT_R_X);
                                outx   := (tl(k) = 1 and nx <= 0) or (tl(k) = 0 and nx >= OUT_R_X);
                                if cr and over_l then               -- 擊球
                                    zr := ny + BALL / 2 - prx;
                                    if zr < 0 then zone := 0; elsif zr > 95 then zone := 7; else zone := zr / 12; end if;
                                    c_zone(zone) := c_zone(zone) + 1;
                                    if act(0) and act(1) then c_both := c_both + 1; end if;
                                    if spd(k) = V_MAX then c_vmax := c_vmax + 1; end if;
                                    if tl(k) = 1 then bx(k) := HIT_L_X; else bx(k) := HIT_R_X; end if;
                                    by(k) := ny;
                                    tl(k) := 1 - tl(k);
                                    vy(k) := BOUNCE_VY(zone);
                                    if hits(k) = SP_HITS - 1 then
                                        hits(k) := 0;
                                        if spd(k) /= V_MAX then c_speed := c_speed + 1; end if;
                                        if spd(k) + V_STEP > V_MAX then spd(k) := V_MAX; else spd(k) := spd(k) + V_STEP; end if;
                                    else
                                        hits(k) := hits(k) + 1;
                                    end if;
                                elsif outx then                     -- 漏接：這顆球停用（位置不動）
                                    lost(k) := true;
                                else                                -- 前進
                                    if vyw /= vy(k) then c_wall := c_wall + 1; end if;
                                    bx(k) := nx; by(k) := ny; vy(k) := vyw;
                                end if;
                            end if;
                        end loop;

                        -- 半場發球：球 1 等著時黏在發球方擊球面（球拍移動前）；這一幀開始時球 0 的中心已經過中線
                        --   （或球 0 不在場上）就發出
                        pend_pre := pend1;
                        if pend1 then
                            if srv1 = 1 then
                                bx(1) := HIT_L_X; by(1) := pl + SERVE_DY;
                            else
                                bx(1) := HIT_R_X; by(1) := pr + SERVE_DY;
                            end if;
                            if not act0_pre or (srv1 = 1 and bx0_pre >= MID_X) or (srv1 = 0 and bx0_pre <= MID_X) then
                                tl(1) := 1 - srv1; spd(1) := spd1; vy(1) := -SERVE_VY(fcnt mod 4); hits(1) := 0;
                                act(1) := true;
                                pend1  := false;
                                c_stag := c_stag + 1;
                            end if;
                        end if;

                        -- 計分（SPEC §5.7）：往左出界右方得分，往右出界左方得分；不超過勝分
                        p_l := 0; p_r := 0;
                        for k in 0 to 1 loop
                            if lost(k) then
                                if tl(k) = 1 then p_r := p_r + 1; c_ll := c_ll + 1; else p_l := p_l + 1; c_lr := c_lr + 1; end if;
                            end if;
                        end loop;
                        anyl := lost(0) or lost(1);
                        if anyl then
                            nl := sl + p_l; if nl > WIN then nl := WIN; end if;
                            nr := sr + p_r; if nr > WIN then nr := WIN; end if;
                            w_l := p_l > 0 and nl = WIN;
                            w_r := p_r > 0 and nr = WIN;
                            if w_l then n_srv := 1;
                            elsif w_r then n_srv := 0;
                            elsif lost(1) then n_srv := 1 - tl(1);
                            else n_srv := 1 - tl(0);
                            end if;
                            sl := nl; sr := nr;
                            remain := (act(0) and not lost(0)) or (act(1) and not lost(1)) or pend_pre;
                            if not remain or w_l or w_r then        -- 這一球結束
                                if remain then c_kill := c_kill + 1; end if;
                                n_st  := 2;
                                act   := (others => false);
                                pend1 := false;
                            else
                                c_part := c_part + 1;
                                for k in 0 to 1 loop
                                    if lost(k) then act(k) := false; end if;
                                end loop;
                            end if;
                        end if;

                    when 2 =>                                       -- POINT
                        if wcnt = SHOW - 1 then
                            if (srv = 1 and sl = WIN) or (srv = 0 and sr = WIN) then
                                n_st := 3; c_over := c_over + 1;
                            else
                                n_st := 0;
                            end if;
                        else
                            wcnt := wcnt + 1;
                        end if;

                    when others =>                                  -- OVER
                        if any_l or any_r then
                            sl := 0; sr := 0; n_st := 0; c_again := c_again + 1;
                        end if;
                end case;

                -- 閃爍：這一幀開始時在 POINT / OVER 就計數
                if st >= 2 then
                    if bcnt = HALF - 1 then
                        bcnt := 0; blink := 1 - blink;
                    else
                        bcnt := bcnt + 1;
                    end if;
                end if;

                -- 球拍：按住上鍵往上、按住下鍵往下，都沒按或同時按就不動（SPEC §5.1）
                if up_l = '1' and dn_l = '0' then pl := pl - SPEED; elsif dn_l = '1' and up_l = '0' then pl := pl + SPEED; end if;
                if pl < PAD_Y_MIN then pl := PAD_Y_MIN; elsif pl > PAD_Y_MAX then pl := PAD_Y_MAX; end if;
                if up_r = '1' and dn_r = '0' then pr := pr - SPEED; elsif dn_r = '1' and up_r = '0' then pr := pr + SPEED; end if;
                if pr < PAD_Y_MIN then pr := PAD_Y_MIN; elsif pr > PAD_Y_MAX then pr := PAD_Y_MAX; end if;

                fcnt := (fcnt + 1) mod 256;
                st   := n_st;
                srv  := n_srv;
                if st /= 2 then wcnt := 0; end if;
                if st <= 1 then bcnt := 0; blink := 1; end if;

                m_errors   <= errs;
                m_frames   <= frames;
                cov_zone   <= c_zone;
                cov_wall   <= c_wall;
                cov_speed  <= c_speed;
                cov_vmax   <= c_vmax;
                cov_lose_l <= c_ll;
                cov_lose_r <= c_lr;
                cov_over   <= c_over;
                cov_again  <= c_again;
                cov_coinc  <= c_coinc;
                cov_multi  <= c_multi;
                cov_part   <= c_part;
                cov_kill   <= c_kill;
                cov_both   <= c_both;
                cov_stag   <= c_stag;
                m_act      <= act;
                m_tl       <= tl;
                m_bx       <= bx;
                m_by       <= by;
            end if;
        end loop;
        wait;
    end process;

    --------------------------------------------------
    -- 測試流程
    --------------------------------------------------
    stim : process
        alias d_to_left is << signal .HW_6_game_tb.dut.u_b0.to_left : std_logic >>;
        alias d_spd     is << signal .HW_6_game_tb.dut.u_b0.spd     : integer range 0 to V_MAX >>;

        variable errors : natural := 0;
        variable seed   : natural := 12345;
        variable aim_l  : integer := 48;     -- 球拍要對準球中心的哪個位置（0 ~ 95）
        variable aim_r  : integer := 48;
        variable lazy   : boolean := false;  -- 這一趟接球方不追球（製造失分）
        variable last_tl: integer := -1;
        variable tgt_l, tgt_r : integer;     -- 追哪一顆球（-1 = 沒有球往這邊來）
        variable sig_tl : integer;
        variable wait_n : integer := 0;
        variable at_l, at_r : integer;
        variable want_l, want_r : integer;
        variable p0     : integer;

        procedure check(cond : boolean; msg : string) is
        begin
            if not cond then
                errors := errors + 1;
                report "FAIL: " & msg severity error;
            end if;
        end procedure;

        impure function rnd(n : positive) return natural is
        begin
            seed := (seed * 75 + 74) mod 65537;
            return seed mod n;
        end function;

        -- 讓球拍上緣靠近 target：−1 往上、+1 往下、0 停；差超過 3 像素才移動，避免每幀來回抖
        function steer(pad, target : integer) return integer is
        begin
            if pad > target + 3 then
                return -1;
            elsif pad < target - 3 then
                return 1;
            else
                return 0;
            end if;
        end function;

        -- 一幀 = 4 個 clk，第一個 clk 送 frame_tick；
        --   pl_at / pr_at：發球鍵的按下脈衝放在第幾個 clk（0 = 和 frame_tick 同一拍，−1 = 不按）
        procedure frame(pl_at, pr_at : integer) is
        begin
            for k in 0 to 3 loop
                if k = 0 then frame_tick <= '1'; else frame_tick <= '0'; end if;
                if k = pl_at then press_l <= '1'; else press_l <= '0'; end if;
                if k = pr_at then press_r <= '1'; else press_r <= '0'; end if;
                wait until rising_edge(clk);
                wait for 1 ns;
            end loop;
            frame_tick <= '0';
            press_l    <= '0';
            press_r    <= '0';
        end procedure;

        procedure frames(n : natural) is
        begin
            for i in 1 to n loop
                frame(-1, -1);
            end loop;
        end procedure;

        -- 上下鍵：want −1 按上、+1 按下、0 都放開；偶爾兩個一起按（應該不動）
        procedure keys(want : integer; both : boolean; signal up, dn : out std_logic) is
        begin
            if both then
                up <= '1'; dn <= '1';
            elsif want < 0 then
                up <= '1'; dn <= '0';
            elsif want > 0 then
                up <= '0'; dn <= '1';
            else
                up <= '0'; dn <= '0';
            end if;
        end procedure;

    begin
        wait for 5 * T;
        wait until rising_edge(clk);
        wait for 1 ns;
        reset <= '0';
        wait until rising_edge(clk);
        wait for 1 ns;

        -- 1. Reset：比分 0:0、左發、球拍置中、球黏在左球拍擊球面中央
        check(phase = 0 and server = '1', "reset: SERVE, left serves");
        check(to_integer(pad_l_y) = 192 and to_integer(pad_r_y) = 192, "reset: paddles centered");
        check(to_integer(ball_x) = 44 and to_integer(ball_y) = 234, "reset: ball on the left paddle");
        check(score_l = 0 and score_r = 0, "reset: score 0:0");

        -- 2. 球拍（用右球拍）：按住上鍵每幀上移 6、停在 8；放開停在原地；上下同時按不動；
        --    按住下鍵停在 376；沒按的左球拍一直不動
        up_r <= '1';
        frame(-1, -1);
        check(to_integer(pad_r_y) = 186, "paddle: one frame up = 186");
        frames(40);
        check(to_integer(pad_r_y) = 8, "paddle: stops at the top wall");
        up_r <= '0';
        frames(5);
        check(to_integer(pad_r_y) = 8, "paddle: stays put when no key is held");
        dn_r <= '1';
        frame(-1, -1);
        check(to_integer(pad_r_y) = 14, "paddle: one frame down = 14");
        up_r <= '1';
        frames(5);
        check(to_integer(pad_r_y) = 14, "paddle: up and down together do not move");
        up_r <= '0';
        frames(80);
        check(to_integer(pad_r_y) = 376, "paddle: stops at the bottom wall");
        dn_r <= '0';
        check(to_integer(pad_l_y) = 192, "paddle: the left paddle stays put");
        check(to_integer(ball_y) = 192 + SERVE_DY, "serve: ball sits at the middle of the left paddle");

        -- 3. 只有發球方能發球：右方按發球鍵不影響
        frame(-1, 2);
        frames(2);
        check(phase = 0, "serve: the receiver cannot serve");

        -- 4. SW3 撥上、左方按發球鍵（和 frame_tick 同一拍）：進入 PLAY，起始速度 VX_FAST，球往右
        sw_speed <= '1';
        frame(0, -1);
        check(phase = 1, "serve: left press starts PLAY");
        check(d_spd = V_FAST and d_to_left = '0', "serve: VX_FAST toward the right");
        p0 := to_integer(ball_x);
        frame(-1, -1);
        check(to_integer(ball_x) = p0 + V_FAST, "serve: ball moves VX_FAST per frame");
        sw_speed <= '0';

        -- 5. 自動對打：接球方的球拍追著球；每 6 趟有一趟不追，製造失分；另一方隨機按
        for i in 1 to N_RALLY loop
            -- 每顆球往哪邊、在場上沒有：有變就重新挑對準位置（每 6 次有一次不追）
            sig_tl := 0;
            for k in 0 to 1 loop
                if m_act(k) then sig_tl := sig_tl + (m_tl(k) + 1) * (3 ** k); end if;
            end loop;
            if phase = 1 and sig_tl /= last_tl then
                last_tl := sig_tl;
                aim_l   := rnd(96);
                aim_r   := rnd(96);
                lazy    := rnd(6) = 0;
            end if;

            -- 左球拍追往左飛、最靠近左邊的球；右球拍追往右飛、最靠近右邊的球
            tgt_l := -1;
            tgt_r := -1;
            for k in 0 to 1 loop
                if m_act(k) and m_tl(k) = 1 and (tgt_l < 0 or m_bx(k) < m_bx(tgt_l)) then tgt_l := k; end if;
                if m_act(k) and m_tl(k) = 0 and (tgt_r < 0 or m_bx(k) > m_bx(tgt_r)) then tgt_r := k; end if;
            end loop;
            want_l := rnd(3) - 1;
            want_r := rnd(3) - 1;
            if phase = 1 and tgt_l >= 0 and not lazy then
                want_l := steer(to_integer(pad_l_y), m_by(tgt_l) + BALL / 2 - aim_l);
            end if;
            if phase = 1 and tgt_r >= 0 and not lazy then
                want_r := steer(to_integer(pad_r_y), m_by(tgt_r) + BALL / 2 - aim_r);
            end if;
            keys(want_l, rnd(50) = 0, up_l, dn_l);
            keys(want_r, rnd(50) = 0, up_r, dn_r);

            -- 發球鍵：SERVE、OVER 中等幾幀後按下；其他時候偶爾亂按（應被忽略）
            at_l := -1;
            at_r := -1;
            if phase = 0 or phase = 3 then
                if wait_n = 0 then
                    wait_n := 1 + rnd(20);
                end if;
                wait_n := wait_n - 1;
                if wait_n = 0 then
                    if (phase = 3 and rnd(2) = 0) or (phase = 0 and server = '0') then
                        at_r := rnd(4);
                    else
                        at_l := rnd(4);
                    end if;
                elsif rnd(8) = 0 then
                    if server = '1' then at_r := rnd(4); else at_l := rnd(4); end if;   -- 非發球方亂按
                end if;
            elsif rnd(30) = 0 then
                at_l := rnd(4);
            end if;

            -- SW3、SW2 偶爾撥動（只在發球時生效）
            if rnd(200) = 0 then
                sw_speed <= not sw_speed;
            end if;
            if rnd(300) = 0 then
                sw_multi <= not sw_multi;
            end if;

            frame(at_l, at_r);
        end loop;

        frames(2);
        done <= true;
        wait for 2 * T;

        -- 6. 結果
        report "frames compared " & integer'image(m_frames) & ", model mismatches " & integer'image(m_errors);
        for z in 0 to 7 loop
            report "hits in zone " & integer'image(z) & ": " & integer'image(cov_zone(z));
            check(cov_zone(z) > 0, "coverage: zone " & integer'image(z) & " never hit");
        end loop;
        report "wall bounces " & integer'image(cov_wall) & ", speed-ups " & integer'image(cov_speed) &
               ", hits at VX_MAX " & integer'image(cov_vmax);
        report "left lost " & integer'image(cov_lose_l) & ", right lost " & integer'image(cov_lose_r) &
               ", games over " & integer'image(cov_over) & ", restarts " & integer'image(cov_again) &
               ", presses on frame_tick " & integer'image(cov_coinc);
        report "multi-ball serves " & integer'image(cov_multi) & ", rallies that went on after a point " &
               integer'image(cov_part) & ", balls cleared by a win " & integer'image(cov_kill) &
               ", hits with two balls in play " & integer'image(cov_both) &
               ", second balls launched at half court " & integer'image(cov_stag);
        check(m_errors = 0, "DUT differs from the reference model");
        check(cov_wall > 0, "coverage: no wall bounce");
        check(cov_speed > 0 and cov_vmax > 0, "coverage: never sped up to VX_MAX");
        check(cov_lose_l > 0 and cov_lose_r > 0, "coverage: both sides must lose a point");
        check(cov_over > 0 and cov_again > 0, "coverage: no game over / restart");
        check(cov_coinc > 0, "coverage: no press on the frame_tick clock");
        check(cov_multi > 0 and cov_both > 0 and cov_stag > 0, "coverage: no multi-ball rally");
        check(cov_part > 0, "coverage: no rally that went on after one ball was lost");
        check(cov_kill > 0, "coverage: no win with a ball still in play");

        if errors = 0 then
            report "HW_6_game_tb PASS";
        else
            report "HW_6_game_tb FAIL: " & integer'image(errors) & " error(s)" severity failure;
        end if;
        wait;
    end process;

end sim;
