library IEEE;
use IEEE.STD_LOGIC_1164.ALL;

-- ============================================================================
-- HW6 雙板對打乒乓球：top（規格見 HW6/SPEC.md §2、§12、§13）
-- ============================================================================
--
--   PS：block design HW_6_ps（HW6/bd/HW_6_ps.tcl）。PS 上的裸機程式（HW6/sw/usb_kbd）當 USB host 讀鍵盤，
--       把按鍵狀態寫進 AXI GPIO，從 kbd[7:0] 交給 PL。DDR、MIO 等 PS 的腳位直接拉到 top。
--   PL：HW_6_pong（遊戲、板對板連線、畫面合成、HDMI 輸出）。
--   link：板對板連線的腳位，開汲極（只拉低或放開），xdc 開內部上拉；兩塊板子的 link 接在一起，GND 也要接。
--   AXI 與 GPIO 跑在 PL 的 clk（Y9，100 MHz），kbd 和遊戲在同一個時脈域。
--   PS 沒開機（只燒 bitstream）時 kbd 一直是 0：鍵盤沒作用，但 BTNU / BTND / BTNL / BTNR 照樣能玩。
-- ============================================================================
entity HW_6 is
    Port (
        clk               : in    STD_LOGIC;
        reset             : in    STD_LOGIC;                     -- BTNC
        btn_l             : in    STD_LOGIC;                     -- BTNL：發球
        btn_r             : in    STD_LOGIC;                     -- BTNR：發球
        btn_u             : in    STD_LOGIC;                     -- BTNU：球拍往上
        btn_d             : in    STD_LOGIC;                     -- BTND：球拍往下
        sw_link           : in    STD_LOGIC;                     -- SW0：開啟板對板通訊
        sw_speed          : in    STD_LOGIC;                     -- SW3：起始球速（左方的有效）
        sw_side           : in    STD_LOGIC;                     -- SW1：撥上左方玩家、撥下右方玩家
        sw_multi          : in    STD_LOGIC;                     -- SW2：多球模式（左方的有效）
        sw_diag           : in    STD_LOGIC;                     -- SW7：LED 顯示連線診斷
        link              : inout STD_LOGIC;                     -- 板對板連線（開汲極）
        hdmi_clk          : out   STD_LOGIC;
        hdmi_d            : out   STD_LOGIC_VECTOR(23 downto 0);
        hdmi_hs           : out   STD_LOGIC;
        hdmi_vs           : out   STD_LOGIC;
        hdmi_scl          : out   STD_LOGIC;
        hdmi_sda          : inout STD_LOGIC;
        led               : out   STD_LOGIC_VECTOR(7 downto 0);
        -- PS 的固定腳位（DDR3、MIO：USB0、UART1、SD…），由 PS7 IP 決定，不需要在 xdc 指定
        DDR_addr          : inout STD_LOGIC_VECTOR(14 downto 0);
        DDR_ba            : inout STD_LOGIC_VECTOR(2 downto 0);
        DDR_cas_n         : inout STD_LOGIC;
        DDR_ck_n          : inout STD_LOGIC;
        DDR_ck_p          : inout STD_LOGIC;
        DDR_cke           : inout STD_LOGIC;
        DDR_cs_n          : inout STD_LOGIC;
        DDR_dm            : inout STD_LOGIC_VECTOR(3 downto 0);
        DDR_dq            : inout STD_LOGIC_VECTOR(31 downto 0);
        DDR_dqs_n         : inout STD_LOGIC_VECTOR(3 downto 0);
        DDR_dqs_p         : inout STD_LOGIC_VECTOR(3 downto 0);
        DDR_odt           : inout STD_LOGIC;
        DDR_ras_n         : inout STD_LOGIC;
        DDR_reset_n       : inout STD_LOGIC;
        DDR_we_n          : inout STD_LOGIC;
        FIXED_IO_ddr_vrn  : inout STD_LOGIC;
        FIXED_IO_ddr_vrp  : inout STD_LOGIC;
        FIXED_IO_mio      : inout STD_LOGIC_VECTOR(53 downto 0);
        FIXED_IO_ps_clk   : inout STD_LOGIC;
        FIXED_IO_ps_porb  : inout STD_LOGIC;
        FIXED_IO_ps_srstb : inout STD_LOGIC
    );
end HW_6;

architecture Behavioral of HW_6 is

    -- block design 的 wrapper（Vivado 產生的 Verilog），以 component 宣告
    component HW_6_ps_wrapper is
        port (
            DDR_addr          : inout STD_LOGIC_VECTOR(14 downto 0);
            DDR_ba            : inout STD_LOGIC_VECTOR(2 downto 0);
            DDR_cas_n         : inout STD_LOGIC;
            DDR_ck_n          : inout STD_LOGIC;
            DDR_ck_p          : inout STD_LOGIC;
            DDR_cke           : inout STD_LOGIC;
            DDR_cs_n          : inout STD_LOGIC;
            DDR_dm            : inout STD_LOGIC_VECTOR(3 downto 0);
            DDR_dq            : inout STD_LOGIC_VECTOR(31 downto 0);
            DDR_dqs_n         : inout STD_LOGIC_VECTOR(3 downto 0);
            DDR_dqs_p         : inout STD_LOGIC_VECTOR(3 downto 0);
            DDR_odt           : inout STD_LOGIC;
            DDR_ras_n         : inout STD_LOGIC;
            DDR_reset_n       : inout STD_LOGIC;
            DDR_we_n          : inout STD_LOGIC;
            FIXED_IO_ddr_vrn  : inout STD_LOGIC;
            FIXED_IO_ddr_vrp  : inout STD_LOGIC;
            FIXED_IO_mio      : inout STD_LOGIC_VECTOR(53 downto 0);
            FIXED_IO_ps_clk   : inout STD_LOGIC;
            FIXED_IO_ps_porb  : inout STD_LOGIC;
            FIXED_IO_ps_srstb : inout STD_LOGIC;
            kbd               : out   STD_LOGIC_VECTOR(7 downto 0);
            pl_clk            : in    STD_LOGIC
        );
    end component;

    signal kbd : std_logic_vector(7 downto 0);

begin

    u_ps : HW_6_ps_wrapper
        port map (
            DDR_addr => DDR_addr, DDR_ba => DDR_ba, DDR_cas_n => DDR_cas_n,
            DDR_ck_n => DDR_ck_n, DDR_ck_p => DDR_ck_p, DDR_cke => DDR_cke, DDR_cs_n => DDR_cs_n,
            DDR_dm => DDR_dm, DDR_dq => DDR_dq, DDR_dqs_n => DDR_dqs_n, DDR_dqs_p => DDR_dqs_p,
            DDR_odt => DDR_odt, DDR_ras_n => DDR_ras_n, DDR_reset_n => DDR_reset_n, DDR_we_n => DDR_we_n,
            FIXED_IO_ddr_vrn => FIXED_IO_ddr_vrn, FIXED_IO_ddr_vrp => FIXED_IO_ddr_vrp,
            FIXED_IO_mio => FIXED_IO_mio, FIXED_IO_ps_clk => FIXED_IO_ps_clk,
            FIXED_IO_ps_porb => FIXED_IO_ps_porb, FIXED_IO_ps_srstb => FIXED_IO_ps_srstb,
            kbd => kbd, pl_clk => clk
        );

    u_pong : entity work.HW_6_pong
        port map (
            clk => clk, reset => reset, btn_l => btn_l, btn_r => btn_r, btn_u => btn_u, btn_d => btn_d,
            sw_link => sw_link, sw_speed => sw_speed, sw_side => sw_side, sw_multi => sw_multi,
            sw_diag => sw_diag, link => link, kbd => kbd,
            hdmi_clk => hdmi_clk, hdmi_d => hdmi_d, hdmi_hs => hdmi_hs, hdmi_vs => hdmi_vs,
            hdmi_scl => hdmi_scl, hdmi_sda => hdmi_sda, led => led,
            dbg_tick => open, dbg_frame => open, dbg_gs => open
        );

end Behavioral;
