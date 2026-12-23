# HW6 雙板對打乒乓球

成果影片：[在 YouTube 觀看](https://youtu.be/nqjtZlq2E7Q)

## 用途

HW5 的 HDMI 乒乓球拆到**兩塊 EGO-XZ7** 上：兩個人一人一塊板子，各看自己的螢幕、各用自己的 USB 鍵盤對打。
兩塊板子之間只接**一條訊號線和一條地線**。

- **兩塊地位相同，不分主從**：燒同一份 bitstream，**兩塊都跑完整的遊戲**。
- SW1 只決定自己是哪一方：撥上是左方（橘色球拍），撥下是右方（青色球拍）。
- 兩塊的 SW0 都撥上才會建立連線。任一塊撥下時，本板停止收發並回到單機預覽；撥回後兩塊重新開局。
- 線上只傳**自己這一方的輸入**（上、下、發球、SW2、SW3）。兩塊每一幀都用完全相同的左右方輸入推進遊戲（lockstep），
  所以兩個螢幕畫的是同一局。

完整規格與設計理由見 [`SPEC.md`](SPEC.md)，連線在 §13。

- 目標板：e-elements EGO-XZ7 × 2（`xc7z020clg484-1`，100 MHz），腳位見 `constraints/HW_6.xdc`
- Top 模組：`HW_6` = PS block design（讀 USB 鍵盤，同 HW5）+ PL 部分 `HW_6_pong`
- 測試檔：`HW_6_tb`（兩塊板子對打）、`HW_6_link_tb`（連線協定）、`HW_6_game_tb`（遊戲邏輯），皆為 VHDL 2008
- 連線：JA2（Pi-CON）第 18 腳（AB1），單線、半雙工、50 kbps，UART 格式的封包加 CRC-8；每塊每幀送一包（1.8 ms），
  帶自己最近 8 幀的輸入，掉幾包也能補回來
- 按鍵延遲 2 幀（約 34 ms）生效，兩塊在同一幀看到
- **確認之前不拉線**：
  - 腳位是開汲極，只會拉低或放開，從不輸出高電位，兩塊同時送也不會短路
  - 還沒聽到對方時，約 134 ms 才探測一次；聽到對方之後才每幀送
  - 拉低後線還是高電位（對面在推高電位）就立刻放開並鎖住（SPEC §13.3）

![模擬畫面](docs/sim_play.png)

`HW_6_tb` 擷取的左方板畫面：多球模式，第一顆球過了中線之後第二顆才從左球拍發出、跟在後面（測試檔把球速調到 32 像素／幀）；左方板的玩家按過 S（左球拍往下），右方板的玩家按過 W（右球拍往上）；中線灰色表示已連線。
右方板在同一幀號的狀態和它逐幀相同。

## 接線

![接線與封包時序](docs/link.svg)

[JA2 完整腳位圖（40 腳）](docs/ja2-pinout.svg)

| 板子 A JA2 | 板子 B JA2 | |
|---|---|---|
| 第 18 腳（AB1） | 第 18 腳（AB1） | 訊號 `link` |
| 第 20 腳（GND） | 第 20 腳（GND） | **一定要接** |
| 第 1、17 腳（+3.3V）、第 2、4 腳（+5V） | — | **不要接** |

JA2 是板子左邊 2×20 的「Pi-CON」排針（樹莓派排法，《EGO-XZ7 硬體手冊》V1.2 §4.16、表 17），不是有外框、
2×10 的 J11。第 18、20 腳在偶數排、相鄰，用兩條母對母杜邦線（或一個 2 pin 杜邦頭）就好。偶數排的第 2、4 腳是
+5V，在同一排的另一端；插之前先數清楚。

## 怎麼玩

兩塊板子的操作完全一樣，每個人只控制自己的球拍：

| 輸入 | 功能 |
|---|---|
| W / S 或 ↑ / ↓ | 自己的球拍往上 / 往下（按住才動） |
| D 或 ← | 發球（輪到自己時）；比賽結束後重新開局 |
| BTNU / BTND、BTNL / BTNR | 和上面相同（沒接鍵盤也能玩） |
| SW1 | **撥上左方、撥下右方**，兩塊要撥不同邊 |
| SW0 | **板對板通訊**。每塊板撥下停收發、撥上啟用；兩塊都啟用才會連線 |
| SW2 | **多球模式**，只看左方的：撥上時第一顆球過了中線才發第二顆 |
| SW3 | 起始球速，只看左方的。撥下慢、撥上快 |
| BTNC | 任何一塊按下：兩塊一起重新開局 |
| SW7 | 撥上時 LED 改成**連線診斷**（見下面「連不上時」） |

1. 接好線，一塊 SW1 撥上、一塊撥下，兩塊 SW0 都撥上，再開機（先後都可以）。
2. 兩塊聽到對方之後一起開局：**LD4 亮**、螢幕中線從紅變灰。斷線時兩邊的遊戲停在原地，接回來接著玩。
   還沒連上時中線是紅的、遊戲不跑，但自己的球拍照樣能上下動（只是預覽，連上之後從開局位置開始），可以先確認鍵盤有作用。
3. 左方先發球，之後由得分方發球；規則和 HW5 相同，先到 5 分獲勝。
4. 多球模式（左方板 SW2 撥上，下一次發球生效）：半場發球，第一顆照常發出，第二顆留在發球方的球拍上，等第一顆過了中線才發出，
   兩顆固定差半個球場。每顆出界對方都得 1 分、那顆消失，另一顆繼續打；兩顆都出界、或有人到勝分，這一球才結束，由最後得分的一方發球。

| LED | SERVE / PLAY | POINT / OVER |
|---|---|---|
| LD0 | 本板 SW0（亮 = 啟用通訊） | 得分方的分數長條，1 Hz 閃 |
| LD1 | USB 鍵盤已連線 | |
| LD2 | PS 程式心跳（每 250 ms 翻轉） | |
| LD3 | 這塊是左方 | |
| LD4 | 板對板已連線 | |
| LD5 | 連線錯誤：兩塊撥成同一方，或線被其他裝置推高。排除後按 BTNC，或將 SW0 撥下再撥上 | |
| LD6 | ADV7511 設定成功 | |
| LD7 | PL 心跳（約 1 Hz） | |

連不上時：

| 現象 | 原因 |
|---|---|
| LD3 兩塊一樣，LD5 亮 | 兩塊撥成同一方：把其中一塊的 SW1 撥到另一邊 |
| 任一塊 LD0 不亮（一般模式，等待發球畫面） | 把該板的 SW0 撥上 |
| LD5 亮，SW1 沒撥錯 | 線上有東西在推高電位：檢查是不是插到第 1、2 腳，或對面燒的不是 HW6；處理好之後按 BTNC |
| LD3 對、LD5 不亮、LD4 不亮 | 線沒接好，或沒接 GND；把兩塊的 SW7 都撥上看連線診斷 |

連線診斷（SW7 撥上，SPEC §10.4）：

| LED | 意思 |
|---|---|
| LD0 | 別人在拉線（對方在送） |
| LD1 | 自己在送（沒連上時約每 0.13 s 閃一下） |
| LD2 | 收到對方正確的封包 |
| LD4 | 收到壞的封包 |
| LD6 | 碰撞（偶爾亮是正常的） |
| LD7 | 線現在是高電位（閒置） |

- 兩塊 LD1 都閃、LD0 都不亮 → 訊號沒傳到對面：杜邦線、腳位、GND。
- LD0 會亮但只有 LD4 亮、LD2 不亮 → 讀得到但都是錯的：線太長或雜訊，試著加外接上拉（SPEC §17）。
- LD7 一直不亮 → 線被拉在低電位：插到 GND 了，或對方的腳位在拉低。

## 上板

1. 兩塊板子都照 HW5 設定：USB 旁的 **S11** 與 **JP11** 撥到 **HOST / OTG**（要用鍵盤時）。
2. 建置（在儲存庫根目錄，只要做一次，兩塊共用）：

   ```powershell
   .\Manage-FPGA.ps1 create HW6
   C:\Xilinx\Vivado\2018.3\bin\vivado.bat -mode batch -source HW6/Build-Hardware.tcl
   C:\Xilinx\SDK\2018.3\bin\xsct.bat HW6/sw/Build-Software.tcl
   ```

   產生 `vivado/HW6/sdk/BOOT.bin`（FSBL + bitstream + `usb_kbd`）。
3. 開機：兩塊都用同一個 `BOOT.bin`（SD 卡），或輪流接 JTAG 執行
   `C:\Xilinx\SDK\2018.3\bin\xsct.bat HW6/sw/Run-JTAG.tcl`（一台電腦接兩塊時，xsct 會連到第一個找到的板子，
   一次只接一塊比較單純）。若只有 bitstream 更新，在命令最後加上新版 `.bit` 的路徑即可沿用已建好的 PS 鍵盤程式。
4. 只用 Vivado 燒 bitstream（不跑 PS 程式）也可以玩：鍵盤沒作用，用 BTNU / BTND / BTNL / BTNR。
   要用鍵盤就一定要跑 PS 程式（`BOOT.bin` 或 `Run-JTAG.tcl`）：LD2 閃表示程式在跑，LD1 亮表示鍵盤列舉好了。

## 架構

![HW6 架構圖](docs/architecture.svg)

| 編號 | 功能 | 檔案 | 規格章節 |
|---|---|---|---|
| ①②⑦⑧ | 像素致能、視訊時序、畫面合成、HDMI 輸出級（同 HW5；中線顏色表示連線） | `src/HW_6_pong.vhd`、`src/HW_6_timing.vhd`、`src/HW_6_hdmi_cfg.vhd` | §4、§8、§9 |
| ③⑪ 本板玩家 | 鍵盤兩組鍵、四顆按鈕 OR 成自己的上、下、發球 | `src/HW_6_pong.vhd`、`src/HW_6_btn.vhd` | §11 |
| ⑫ 連線 | lockstep：記下本板輸入、交換、湊齊兩方輸入才執行一幀；開局同步；探測 | `src/HW_6_link.vhd` | §13.3 ~ §13.6 |
| ④⑤⑥ 遊戲 | HW5 的遊戲加多球模式（兩顆球各一個 `HW_6_ball`），兩塊都跑，吃 `game_tick` 與湊齊的兩方輸入 | `src/HW_6_game.vhd`、`src/HW_6_ball.vhd` | §5 ~ §7 |
| ⑫ 線路層 | 開汲極收發、UART 位元、CRC-8、推高與碰撞偵測 | `src/HW_6_serial.vhd` | §13.2、§13.3 |
| ⑨ LED | 角色、連線、錯誤、鍵盤、HDMI、心跳；分數長條 | `src/HW_6_pong.vhd` | §10 |
| ⑩ PS：USB 鍵盤 | 同 HW5 | `src/HW_6.vhd`、`bd/HW_6_ps.tcl`、`sw/usb_kbd/` | §12 |

![HW6 狀態機](docs/fsm.svg)

主要 generic（在 `HW_6_pong`）：遊戲的部分同 HW5；連線的 `LINK_BIT_CYCLES`（位元長度）、`LINK_SETTLE`（推高偵測時間）、
`LINK_PROBE_FRAMES`、`LINK_LOST_FRAMES`、`LINK_INPUT_DELAY`（輸入延遲幀數），預設值見 SPEC §3.1。

## 檔案

| 路徑 | 內容 |
|---|---|
| `SPEC.md` | 設計規格：HW5 的遊戲與畫面、本板玩家、板對板連線與 lockstep（§13）、驗證計畫、腳位 |
| `src/HW_6.vhd` | Top：PS block design 的 wrapper + `HW_6_pong` |
| `src/HW_6_pong.vhd` | PL 部分：本板玩家、連線、遊戲、畫面合成、HDMI 輸出級、LED |
| `src/HW_6_link.vhd` | 連線協定（lockstep、開局同步） |
| `src/HW_6_serial.vhd` | 單線開汲極收發器 |
| `src/HW_6_game.vhd` | 遊戲邏輯：HW5 加上多球模式的發球、計分與結束條件 |
| `src/HW_6_ball.vhd` | 一顆球：移動、撞牆、擊球、加速、出界（HW5 的電路搬出來，例化兩次） |
| `src/HW_6_btn.vhd`、`src/HW_6_timing.vhd`、`src/HW_6_hdmi_cfg.vhd` | 同 HW5（只改名稱） |
| `bd/HW_6_ps.tcl`、`sw/` | PS 與 USB 鍵盤程式（同 HW5） |
| `sim/HW_6_tb.vhd` | 兩塊板子對打：兩塊的遊戲逐幀相同、按鍵、一邊 BTNC、畫面逐像素比對、線上封包解碼、HDMI、ADV7511 |
| `sim/HW_6_link_tb.vhd` | 連線協定：兩邊每幀的輸入相同、探測、斷線續玩、雜訊、一邊 reset、推高、撥成同一方 |
| `sim/HW_6_game_tb.vhd` | 遊戲邏輯：兩顆球的參考模型逐幀比對，SW2 隨機切換 |
| `constraints/HW_6.xdc` | EGO-XZ7 腳位檔（HW5 + SW1、SW2、SW3、SW7、BTNU、BTND、JA2-18） |
| `Create-Project.tcl`、`Build-Hardware.tcl`、`sw/Build-Software.tcl`、`sw/Run-JTAG.tcl` | 建專案、bitstream、PS 程式、JTAG 執行 |
| `docs/` | 架構圖、接線與時序、畫面配置、擊球判定、狀態機、模擬畫面 |

## 模擬

```powershell
.\Manage-FPGA.ps1 create HW6
.\Manage-FPGA.ps1 open HW6
```

在 Vivado 按 Run Simulation 跑 `HW_6_tb`（約 300 ms 模擬時間，畫面存成 `frame_wait.ppm`、`frame_solo.ppm`、
`frame_link.ppm`、`frame_play.ppm`，在 `vivado/HW6/HW6.sim/sim_1/behav/xsim/`）。要跑 `HW_6_link_tb` 或 `HW_6_game_tb` 時，在 Sources
視窗的 Simulation Sources 對它按右鍵 → Set as Top。三個測試檔最後都印出 PASS / FAIL。PS 與 USB 鍵盤不在模擬範圍內。

xsim 2018.3 的 external name 遇到同一個 entity 例化兩次時一律指到第一個 instance，所以 `HW_6_tb` 把左方板排在第一個，
右方板的遊戲狀態從 `HW_6_pong` 的 `dbg_*` port 讀（SPEC §15）。

## 進度與待辦

- [x] 規格（`SPEC.md`）
- [x] GHDL 模擬通過 `HW_6_link_tb` 和 `HW_6_game_tb`，涵蓋 SW0 關閉收發、重新連線以及多球模式。
- [x] Vivado 2018.3 在 100 MHz 完成新版 bitstream，WNS +0.479 ns、WHS +0.037 ns，無繞線錯誤。
- [x] SDK 2018.3 建置 USB 鍵盤程式。`Run-JTAG.tcl` 可用既有 PS 產物載入新版 `.bit`，並在偵測到 Zynq 後啟動鍵盤程式。
- [ ] 完整 HDMI 畫面模擬 `HW_6_tb`。
- [ ] 上板：確認兩板 SW0 都撥下時線路閒置，撥上後連線，任一板撥下再撥上會重新開局。
- [ ] 上板：測試新版 bitstream 搭配 USB 鍵盤發球和移動。
- [ ] 上板：兩塊接 JA2-18、JA2-20，確認 LD4 亮、中線變灰、兩邊畫面同步
- [ ] 上板：故意把兩塊撥成同一方，確認 LD5 亮、不會開局；撥回來後自動連上
- [ ] 上板：一塊按 BTNC，確認兩塊一起重新開局
- [ ] 上板：左方板 SW2 撥上，確認第一顆過中線才發第二顆、每顆出界都得分
- [ ] 上板試玩
