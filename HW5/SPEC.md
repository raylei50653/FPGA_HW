# HW5 HDMI 乒乓球規格

玩法與上板步驟見 [README](README.md)。這份只寫要做到什麼、規則與參數、怎麼驗收，作法在子文件：

- [遊戲與畫面](docs/game.md)：座標、判定式、每幀更新、畫面合成
- [USB 鍵盤](docs/usb-keyboard.md)：PS 程式、USB 列舉、block design
- [實作與驗證](docs/implementation.md)：介面、LED、輸入處理、測試項目、實作結果

## 1. 需求

| 編號 | 需求 |
|---|---|
| R1 | 從 [HDMI](https://zh.wikipedia.org/zh-tw/HDMI) 輸出 640×480@60 的 [Pong](https://zh.wikipedia.org/zh-tw/乓) 畫面，不撕裂、沒有色邊 |
| R2 | 兩人共用一把 USB 鍵盤控制球拍與發球，插 J2 任一孔都能用 |
| R3 | 球碰牆反彈，碰球拍依位置決定角度，再快也不會穿過球拍 |
| R4 | 每回擊 2 次加速，有上限；起始球速由 SW0 選擇 |
| R5 | 球越過邊界對方得 1 分，得分方發下一球，先到 5 分獲勝 |
| R6 | 分數顯示在畫面與 LED 上，得分時 1 Hz 閃爍 |

條件：

- 目標板 EGO-XZ7（`xc7z020clg484-1`，100 MHz）
- Top 模組 `HW_5` = PS（讀鍵盤）+ PL 部分 `HW_5_pong`（遊戲與畫面）
- 設計為 [VHDL](https://zh.wikipedia.org/zh-tw/VHDL)-93（`ieee.numeric_std`），測試檔為 VHDL 2008；PS 程式為 C，SDK 2018.3 裸機（standalone）
- 不用 [framebuffer](https://zh.wikipedia.org/zh-tw/幀緩衝器)：每個像素直接和球、球拍、牆、數字這些矩形比對
- 遊戲每幀只在[垂直遮沒](https://zh.wikipedia.org/zh-tw/垂直空白間隙)期間更新一次
- 沿用 HW3 的視訊時序與 HDMI 輸出級、HW4 的按鈕介面

## 2. 架構

![HW5 架構圖](docs/architecture.png)

上排是視訊路徑，下排是遊戲路徑，兩者只透過物件座標相連。

| 編號 | 功能 | 檔案 | 章節 |
|---|---|---|---|
| ① 像素致能 | 每 4 個 clk 一拍 `pix_ce` | `HW_5_pong.vhd` | §9 |
| ② 視訊時序 | 座標、同步，以及每幀一次的 `frame_tick` | `HW_5_timing.vhd` | §9 |
| ③ 輸入 | 鍵盤、按鈕、SW0 | `HW_5_pong.vhd`、`HW_5_btn.vhd` | §11 |
| ④⑤⑥ 遊戲 | [狀態機](https://zh.wikipedia.org/zh-tw/有限狀態機)、球與球拍、計分 | `HW_5_game.vhd` | §5 ~ §7 |
| ⑦ 畫面合成 | 決定每個像素的顏色 | `HW_5_pong.vhd` | §8 |
| ⑧ HDMI 輸出級 | 沿用 HW3 | `HW_5_pong.vhd`、`HW_5_hdmi_cfg.vhd` | §9 |
| ⑨ LED | 狀態與分數長條 | `HW_5_pong.vhd` | §10 |
| ⑩ PS：USB 鍵盤 | 讀鍵盤，寫進 [AXI](https://en.wikipedia.org/wiki/Advanced_eXtensible_Interface) GPIO | `bd/HW_5_ps.tcl`、`sw/usb_kbd/` | §12 |

## 3. 介面

### 3.1 Generic

都在 `HW_5_pong`。速度的單位是像素／幀，一幀約 16.8 ms。

| 名稱 | 預設值 | 說明 |
|---|---|---|
| `PADDLE_SPEED` | 6 | 球拍速度（從上到下約 1.0 s） |
| `VX_SLOW`、`VX_FAST` | 4、6 | 起始球速（SW0 撥下、撥上） |
| `VX_STEP`、`VX_MAX` | 2、12 | 每次加速的量、球速上限 |
| `SPEEDUP_HITS` | 2 | 每回擊幾次加速一次 |
| `WIN_SCORE` | 5 | 勝分，1 ~ 8 |
| `BLINK_HALF_FRAMES` | 30 | 閃爍半週期（約 0.5 s） |
| `SCORE_SHOW_FRAMES` | 120 | 得分後顯示分數的時間（約 2 s） |
| `DEBOUNCE_CYCLES` | 2_000_000 | [去彈跳](https://en.wikipedia.org/wiki/Switch#Contact_bounce)（20 ms） |

- `VX_*` 都要是偶數，原因見 §4.4。
- 其他 generic（`PIX_DIV`、`H_*`、`V_*`、`HDMI_CFG_DELAY`、`I2C_DIV`、極性）同 HW3。畫面固定為 640×480。

球從一邊到另一邊的時間：

| 球速 | 時間 |
|---|---|
| 4（慢速發球） | 2.3 s |
| 6（快速發球） | 1.5 s |
| 12（上限） | 0.76 s |

### 3.2 Port

| 名稱 | 方向 | 說明 |
|---|---|---|
| `clk`、`reset` | in | 時脈；同步 reset，高電位有效 |
| `btn_l`、`btn_r` | in | 左方、右方發球 |
| `sw_speed` | in | 起始球速 |
| `hdmi_*` | out / inout | 同 HW3 SPEC §3.2 |
| `led(7:0)` | out | 見 §10 |
| `kbd(7:0)` | in | 按鍵狀態，只在 `HW_5_pong`，見 §12.3 |

`HW_5` 另外有 PS 的 DDR 與 MIO 腳位（`DDR_*`、`FIXED_IO_*`），沒有 `kbd`。

## 4. 畫面配置

![HW5 畫面配置](docs/screen.png)

### 4.1 座標與物件

原點在左上角，x 往右、y 往下。範圍包含起點、不含終點：

| 物件 | x 範圍 | y 範圍 | 顏色 |
|---|---|---|---|
| 上牆、下牆 | 0 ~ 640 | 0 ~ 8、472 ~ 480 | 白 |
| 中線（虛線） | 318 ~ 322 | 8 ~ 472 | 灰 `808080` |
| 左球拍 | 32 ~ 44 | `pad_l_y` 起 96 | 橘 `FF8000` |
| 右球拍 | 596 ~ 608 | `pad_r_y` 起 96 | 青 `00C0FF` |
| 球 | `ball_x` 起 12 | `ball_y` 起 12 | 白 |
| 左分數、右分數 | 256 ~ 288、352 ~ 384 | 24 ~ 80 | 同該方球拍 |

其餘為黑色。球只在 SERVE、PLAY 顯示。

常用的邊界值：

| 常數 | 值 | 意思 |
|---|---|---|
| `PAD_Y_MIN`、`PAD_Y_MAX` | 8、376 | 球拍上緣的範圍 |
| `BALL_Y_MIN`、`BALL_Y_MAX` | 8、460 | 球上緣的範圍 |
| `HIT_L_X`、`HIT_R_X` | 44、584 | 球貼著左、右球拍時的 x |
| `OUT_R_X` | 628 | 球碰到右邊界時的 x |

### 4.2 疊放順序

```text
球 > 左球拍 > 右球拍 > 分數 > 中線 > 牆 > 背景
```

### 4.3 七段數字

每個數字 32 × 56 像素，筆畫粗 8 像素，用 7 個矩形組成，不需要字型 ROM：

![七段數字](docs/digit.png)

得分方的數字在 POINT、OVER 時閃爍。

### 4.4 x 座標都用偶數

HDMI 用的 [YCbCr 4:2:2](../HW3/docs/hdmi.md#先看懂-ycbcr-422) 每兩個像素共用一組色度，物件的左右邊界落在一對中間就會出現色邊。所以所有物件的 x 邊界與球速都是偶數。y 方向沒有這個限制。

## 5. 遊戲規則

### 5.1 球拍

按住上、下鍵時每幀移動 6 像素，碰到牆就停。上下同時按不動。球拍在任何狀態都能移動。

### 5.2 發球

- 左方先發，之後由得分方發。只有發球方的按鍵有效。
- 發球前，球黏在發球方球拍的中央，跟著移動。
- 發出時水平速度依 SW0，垂直速度依按下的時間點從 −2、−1、+1、+2 選一個，等於隨機。

### 5.3 移動與撞牆

每幀 `ball_x` 加減水平速度、`ball_y` 加上垂直速度。超出上下牆時貼回牆邊，垂直方向反向。

### 5.4 擊球判定

![擊球判定](docs/hit_zone.png)

看的是球這一幀有沒有**穿過球拍的擊球面**，而不是有沒有重疊，這樣球速再快也不會穿過球拍。以左球拍為例：

| 條件 | 意思 |
|---|---|
| 穿過擊球面 | 移動前 $`x \ge 44`$ ，移動後 $`x \lt 44`$ |
| 垂直有重疊 | 球和球拍的 y 範圍有交集 |

兩個條件都成立就是擊中：球拉回擊球面，水平反向，並依 §5.5 決定角度。沒擊中而碰到畫面左右邊就失分。球一旦過了擊球面就不會再被擊中。

### 5.5 反彈角度

依球的中心落在球拍的哪一段決定垂直速度，每段 12 像素：

| 位置（由上到下） | 0 | 1 | 2 | 3 | 4 | 5 | 6 | 7 |
|---|---|---|---|---|---|---|---|---|
| 垂直速度 | −4 | −3 | −2 | −1 | +1 | +2 | +3 | +4 |

沒有 0，所以球不會水平來回打不完。原本的垂直速度不影響結果，玩家才能控制方向。

### 5.6 球速與計分

- 每回擊 2 次，水平速度加 2，最高 12。
- SW0 只在發球時讀取。
- 失分時對方得 1 分，顯示約 2 秒後由得分方發球。
- 先到 5 分獲勝。按發球鍵重新開局，由勝方先發。

## 6. 狀態機

![HW5 狀態機](docs/fsm.png)

| 狀態 | 畫面 | 下一個狀態 |
|---|---|---|
| `SERVE` | 球黏在發球方球拍上 | 發球方按下 → `PLAY` |
| `PLAY` | 球移動 | 失分 → `POINT` |
| `POINT` | 得分方數字閃爍 | 約 2 秒後 → `SERVE` 或 `OVER` |
| `OVER` | 勝方數字閃爍 | 任一方按下 → `SERVE`，比分歸零 |

## 7. 每幀更新（`HW_5_game`）

遊戲狀態只在每幀最後一條可視行畫完後（`frame_tick`）更新一次，所以整幀畫面看到的座標都相同。按鍵先記下來，等下一個 `frame_tick` 才處理。同一幀裡擊中優先於失分。

§7.1 ~ §7.3 的事件判斷與暫存器見 [docs/game.md](docs/game.md#7-每幀更新hw_5_game)。

## 8. 畫面合成（⑦）

每個像素先判斷蓋到哪些物件，再依 §4.2 的順序選顏色，不存畫面。兩級管線的內容見 [docs/game.md](docs/game.md#8-畫面合成)。

## 9. 時序與 HDMI 輸出（①②⑧）

沿用 HW3，見 [HW3 SPEC](../HW3/SPEC.md) §4 與 [HDMI 細節](../HW3/docs/hdmi.md)。

## 10. LED（⑨）

### 10.1 SERVE、PLAY

| LED | 意義 |
|---|---|
| LD0 | SW0（亮 = 快速） |
| LD1 | 鍵盤已連線 |
| LD2 | PS 程式心跳，每 250 ms 翻轉 |
| LD6 | ADV7511 設定成功 |
| LD7 | PL 心跳，約 1 Hz |

### 10.2 POINT、OVER

得分方的分數長條，同 HW4 SPEC §6。

### 10.3 閃爍

長條和螢幕上的數字一起以約 1 Hz 閃爍，一定從「亮」開始。

## 11. 按鍵、按鈕與開關（③）

操作見 [README](README.md#怎麼玩)。

- 發球鍵取按下的瞬間，按住不會連發。上下鍵看是否按住。
- 按鈕去彈跳 20 ms。鍵盤不用，因為 USB 傳來的狀態已經很乾淨。

訊號處理見[實作細節 §11.2](docs/implementation.md#112-pl-端的輸入處理)。

## 12. USB 鍵盤（PS）

USB 接頭 J2 接在 Zynq 的 PS 端，PL 碰不到。所以在 PS 跑一個裸機程式當 USB host，再把按鍵狀態寫給 PL：

![USB 鍵盤的路徑](docs/usb_path.png)

| `kbd` 的 bit | 按鍵 | 用途 |
|---|---|---|
| 0、1 | W、S | 左球拍上、下 |
| 2 | D | 左方發球 |
| 3、4 | ↑、↓ | 右球拍上、下 |
| 5 | ← | 右方發球 |
| 6 | — | 鍵盤已連線 |
| 7 | — | PS 心跳 |

- bit 0 ~ 5 按住時為 1。要換按鍵，改 `sw/usb_kbd/src/main.c` 的 `KEY_*`。
- J2 的 4 個孔後面是板上的 [hub](https://zh.wikipedia.org/zh-tw/USB集線器) 晶片，鍵盤插哪個孔都可以。
- 只支援一層 hub，所以**有內建 USB 孔的鍵盤不能用**；同時最多 6 個鍵。
- PS 沒開機時 `kbd` 一直是 0，畫面正常，仍可用 BTNL / BTNR 發球。

§12.1 ~ §12.5 的 block design、USB 列舉流程與建置步驟見 [docs/usb-keyboard.md](docs/usb-keyboard.md)。

## 13. Reset

BTNC 只重設 PL：比分歸零、左方發球、球拍置中，HDMI 重新設定。PS 程式與鍵盤不受影響。

## 14. 驗收

用 xsim 2018.3，兩個測試檔全部符合才印出 PASS。`HW_5_game_tb` 自動對打 30000 幀，逐幀和參考模型比對；`HW_5_tb` 跑 3 幀完整畫面。

| 需求 | 測試檔 | 怎麼確認 |
|---|---|---|
| R1 | `HW_5_tb` | 每個像素等於參考畫面；同步時序、[YCbCr](https://zh.wikipedia.org/zh-tw/YCbCr)、像素時脈、ADV7511 設定；遊戲狀態只在遮沒期間改變 |
| R2 | `HW_5_tb`、上板 | 模擬由測試檔給 `kbd`；USB 列舉與實際按鍵以[影片](https://youtu.be/L0rkgwjnV50)確認 |
| R3 | `HW_5_game_tb` | 8 段反彈位置、撞牆、最高球速時擊球都發生過且正確 |
| R4 | `HW_5_game_tb` | 起始球速、加速與上限 |
| R5 | `HW_5_game_tb` | 左右失分、發球方、勝負與重新開局 |
| R6 | 兩者 | 數字、LED 長條與閃爍時間 |

§14.1、§14.2 的詳細項目見[實作與驗證](docs/implementation.md#14-驗證計畫)。

## 15. 腳位（EGO-XZ7）

| Port | 板上元件 | 腳位 | IOSTANDARD |
|---|---|---|---|
| `clk` | 100 MHz | Y9 | LVCMOS33 |
| `reset` | BTNC | P16 | LVCMOS25 |
| `btn_l`、`btn_r` | BTNL、BTNR | N15、R18 | LVCMOS25 |
| `sw_speed` | SW0 | F22 | LVCMOS25 |
| `led(0)` ~ `led(7)` | LD0 ~ LD7 | T22 / T21 / U22 / U21 / V22 / W22 / U19 / U14 | LVCMOS33 |
| `hdmi_clk`、`hdmi_hs`、`hdmi_vs` | ADV7511 | W18、V17、W17 | LVCMOS33 |
| `hdmi_scl`、`hdmi_sda` | ADV7511 [I2C](https://zh.wikipedia.org/zh-tw/I²C) | AA18、Y16 | LVCMOS33，`PULLUP true` |
| `hdmi_d(23:0)` | ADV7511 | 見 `constraints/HW_5.xdc` | LVCMOS33 |

實作結果（Vivado 2018.3，含 PS 的周邊）：1193 LUT、862 FF，不用 DSP 與 BRAM，WNS +0.30 ns。
