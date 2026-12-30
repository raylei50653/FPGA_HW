# HW2 8 顆 LED 呼吸燈規格

操作方式見 [README](README.md)，電路的作法見[設計細節](docs/design.md)。

## 1. 需求

| 編號 | 需求 |
|---|---|
| R1 | 8 顆 LED 以 [PWM](https://zh.wikipedia.org/zh-tw/脈衝寬度調變) 平滑地漸亮、漸暗，週期固定約 2 s，看不出閃爍 |
| R2 | 三種模式：8 顆同步呼吸、亮光由 LD0 流向 LD7、由 LD7 流向 LD0 |
| R3 | 最亮停留可選 0%、25%、50%、75%，改變時呼吸週期不變 |
| R4 | 可切換呼吸與恆亮，切換時亮度不跳變 |
| R5 | 按鈕短按換下一項、長按 1 s 回預設，抖動不會誤觸 |

條件：

- 目標板 e-elements EGO-XZ7（`xc7z020clg484-1`，100 MHz），Top 模組 `HW_2`
- 設計為 [VHDL](https://zh.wikipedia.org/zh-tw/VHDL)-93（`ieee.numeric_std`），測試檔為 VHDL 2008
- 全同步設計、單一時脈域；時間參數都是 generic，模擬時可以縮短

## 2. 架構

![HW2 架構圖](docs/architecture.png)

圓圈編號對應 `src/HW_2.vhd` 的區段：

| 區段 | 功能 | 章節 |
|---|---|---|
| ① PWM 計數器 | 產生約 1 kHz 的 PWM 週期 | §4 |
| ② 亮度 [FSM](https://zh.wikipedia.org/zh-tw/有限狀態機) | 產生一條呼吸波形 `level` | §5 |
| ③ 1 ms 節拍 | 按鈕計時的基準 | §7.2 |
| ④ 按鈕介面 ×3 | [去彈跳](https://en.wikipedia.org/wiki/Switch#Contact_bounce)、分辨短按與長按 | §7.2 |
| ⑤ 設定暫存器 | 保存 `mode`、`hold_sel`、`breath_en` | §7.1 |
| ⑥ 流水延遲線 | 把波形存進 RAM，每顆 LED 讀不同時間點的值，再做 [Gamma 校正](https://zh.wikipedia.org/zh-tw/伽瑪校正) | §6 |
| ⑦⑧ 輸出 ×8 | duty 暫存器與比較器 | §4 |

8 顆 LED 共用同一條波形，差別只在讀取的延遲。所以停留佔比與呼吸開關在每種模式下行為都一致。

## 3. 介面

### 3.1 Generic

| 名稱 | 預設值 | 說明 |
|---|---|---|
| `CLK_FREQ_HZ` | 100_000_000 | 系統時脈，須為 1000 的倍數 |
| `PWM_BITS` | 8 | PWM 解析度 |
| `PWM_DIV` | 390 | PWM 計數器的前除頻 |
| `CYCLE_PERIODS` | 2048 | 呼吸週期，單位是 PWM 週期（約 2.04 s） |
| `HOLD_BOTTOM_PERIODS` | 0 | 最暗停留的 PWM 週期數 |
| `GAMMA_EN` | true | 是否做 Gamma 校正 |
| `DEBOUNCE_MS` | 20 | 去彈跳時間 |
| `LONG_PRESS_MS` | 1000 | 長按門檻 |
| `LED_ACTIVE_LOW`、`BTN_ACTIVE_LOW` | false | LED、按鈕極性 |

### 3.2 Port

| 名稱 | 方向 | 說明 |
|---|---|---|
| `clk`、`reset` | in | 時脈；同步 reset，高電位有效 |
| `btn_mode`、`btn_hold`、`btn_breath` | in | 三顆設定按鈕，見 §7 |
| `led(7:0)` | out | PWM 輸出，`led(k)` 接 LD k |

## 4. PWM

```math
f_\mathrm{PWM} = \frac{f_\text{clk}}{\mathrm{PWM\_DIV} \times 2^{\mathrm{PWM\_BITS}}} = \frac{100\,\text{MHz}}{390 \times 256} \approx 1\,\text{kHz}
```

- 1 kHz 遠高於人眼看得出閃爍的頻率。
- 計數值小於 `duty` 時點亮。
- `duty` 只在 PWM 週期交界更新，不會出現殘缺的脈波。

## 5. 呼吸波形

### 5.1 三角波

一個呼吸週期固定是 `CYCLE_PERIODS`，依序是漸亮、最亮停留、漸暗、最暗停留。

![亮度狀態機](docs/breath_fsm.png)

- 停留時間為 0 時直接跳過停留狀態。
- 斜坡長度不一定能被 255 階整除，所以用累加器平均分配每一階的時間（[DDA](https://en.wikipedia.org/wiki/Digital_differential_analyzer_%28graphics_algorithm%29)），不需要除法器。

### 5.2 Gamma 校正

人眼對亮度的感受不是線性的，直接用[三角波](https://zh.wikipedia.org/zh-tw/三角波)會覺得燈很快就變亮。所以輸出前先查表校正，γ = 2.2：

```math
\mathrm{gamma}(x) = \mathrm{round}\left( 255 \times \left( \frac{x}{255} \right)^{2.2} \right)
```

8 顆 LED 共用一份表。

### 5.3 最亮停留佔比（`hold_sel`）

| `hold_sel` | 最亮佔比 | 單程漸亮時間 |
|---|---|---|
| `00` | 0% | 1.02 s |
| `01` | 25% | 0.77 s |
| `10` | 50% | 0.51 s |
| `11` | 75% | 0.26 s |

週期不變，所以停留越久、斜坡越快。新設定從下一個呼吸週期開始生效。

### 5.4 呼吸開關（`breath_en`）

- 關閉時亮度平滑升到最亮後保持，不會跳變。
- 重新開啟後從最亮開始變暗。
- 流水模式下，8 顆會依序升到最亮；重新開啟後依序開始變暗。

## 6. 模式與流水

| `mode` | 名稱 | 行為 |
|---|---|---|
| `00` | 基礎 | 8 顆同步呼吸 |
| `01` | 流水 → | LD k 比 LD0 晚 k/8 個週期，亮光由 LD0 流向 LD7 |
| `10` | 流水 ← | 方向相反 |
| `11` | 保留 | 同 `00` |

- 做法：每個 PWM 週期把 `level` 寫進一塊[環狀 RAM](https://zh.wikipedia.org/zh-tw/環形緩衝區)，再依序用 8 個不同的延遲讀出來。
- 只需要一個 FSM、一個 RAM 讀取埠和一份 Gamma 表，8 顆分時共用。
- 切換模式立即生效，切換瞬間亮度會跳變，這是刻意的，讓操作有即時回饋。
- reset 不會清除 RAM，所以另外記錄寫入了幾筆，還沒寫到的位置視為全暗。

## 7. 按鈕

### 7.1 操作

| 按鈕 | 短按 | 長按（≥ 1 s） |
|---|---|---|
| `btn_mode` | `00` → `01` → `10` → `00` | 回到 `00` |
| `btn_hold` | 0% → 25% → 50% → 75% → 0% | 回到 0% |
| `btn_breath` | 呼吸 ↔ 恆亮 | 回到呼吸 |

三顆按鈕各自獨立，可以同時按。

### 7.2 訊號處理

1. 兩級同步。
2. 去彈跳：連續穩定 20 ms 才算數。
3. 短按在**放開時**觸發，長按在按滿 1 s 時立即觸發。一次按壓只會觸發其中一種。

## 8. Reset

LED 熄滅，波形從最暗開始漸亮。設定回到預設：基礎模式、停留 0%、呼吸。

## 9. 驗收

`HW_2_tb`（VHDL 2008）縮短時間參數後 `run all` 約 2.61 ms，全部符合才印出 PASS：

| 需求 | 怎麼確認 |
|---|---|
| R1 | 每個 PWM 週期只有開頭一段亮、沒有毛刺；漸亮依序走過 Gamma 曲線 |
| R2 | 同步模式 8 顆完全相同；流水模式每顆都等於領頭 LED 在固定時間之前的值 |
| R3 | 四種佔比的呼吸週期都相同，最亮持續的時間正確 |
| R4 | 在每個狀態下關閉呼吸，亮度都平滑升到最亮並保持 |
| R5 | 抖動、短按、長按、同時按 |

另外檢查 reset（包含流水途中）與低電位有效的版本。測試參數與每項的作法見[設計細節 §9](docs/design.md#9-驗證計畫hw_2_tb)。

## 10. 腳位（EGO-XZ7）

`constraints/HW_2.xdc`，取自 Vivado 內建 board file（`EGO-XZ7/1.1/part0_pins.xml`）。按鈕按下與 LED 點亮都是高電位，所以兩個 `ACTIVE_LOW` 都維持 `false`。

| Port | 板上元件 | 腳位 | IOSTANDARD |
|---|---|---|---|
| `clk` | System clock 100 MHz | Y9 | LVCMOS33 |
| `reset` | BTNC（中） | P16 | LVCMOS25 |
| `btn_mode` | BTNU（上） | T18 | LVCMOS25 |
| `btn_hold` | BTNL（左） | N15 | LVCMOS25 |
| `btn_breath` | BTNR（右） | R18 | LVCMOS25 |
| `led(0)` ~ `led(7)` | LD0 ~ LD7 | T22 / T21 / U22 / U21 / V22 / W22 / U19 / U14 | LVCMOS33 |

實作結果（Vivado 2018.3）：約 290 LUT、320 FF、0.5 Block RAM，WNS +3.2 ns。
