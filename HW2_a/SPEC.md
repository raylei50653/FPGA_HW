# HW2_a 呼吸燈規格（白板架構版）

## 1. 目標

照課堂白板的架構做單色呼吸燈：用一個兩狀態 [FSM](https://zh.wikipedia.org/zh-tw/有限狀態機) 控制亮暗比例，並重用 HW1 的雙計數器產生 [PWM](https://zh.wikipedia.org/zh-tw/脈衝寬度調變)。

- 目標板：EGO-XZ7（`xc7z020clg484-1`，100 MHz）
- Top 模組 `HW_2_a`，測試檔 `HW_2_a_tb`（看波形）、`HW_2_a_check_tb`（自動檢查）
- 全同步設計、單一時脈域

## 2. 架構

![HW2_a 架構圖](docs/architecture.svg)

| 區塊 | 功能 | 檔案 |
|---|---|---|
| FSM1 | 決定現在要變亮還是變暗 | `HW_2_a.vhd` |
| `upbnd1` / `upbnd2` | 亮、暗兩段的長度，和固定為 `MAX` | `HW_2_a.vhd` |
| HW1 雙計數器 | 輪流數亮、暗兩段，形成 PWM | `HW_1_pwm.vhd` |
| PWM counter | 每 1/30 s 送出 `step`，讓亮度走一階 | `HW_2_a.vhd` |

## 3. 介面

### 3.1 Generic

| 名稱 | 預設值 | 說明 |
|---|---|---|
| `CLK_FREQ_HZ` | 100_000_000 | 系統時脈 |
| `MAX` | 30 | 亮度階數，也是 PWM 週期的 clk 數 |
| `STEP_HZ` | 30 | 每秒走幾階 |
| `LED_ACTIVE_LOW` | false | LED 極性 |

### 3.2 Port

| 名稱 | 方向 | 說明 |
|---|---|---|
| `clk`、`reset` | in | 時脈；同步 reset，高電位有效 |
| `led` | out | PWM 輸出 |

## 4. FSM1（亮暗方向）

```mermaid
stateDiagram-v2
    [*] --> DIMMING : reset
    DIMMING --> BRIGHTENING : 已最暗
    BRIGHTENING --> DIMMING : 已最亮
    DIMMING : 變暗ing<br/>每個 step：upbnd1 −1、upbnd2 +1
    BRIGHTENING : 變亮ing<br/>每個 step：upbnd1 +1、upbnd2 −1
```

reset 後是全暗，所以馬上轉到 `BRIGHTENING`，從暗開始漸亮。

```text
呼吸週期 = 2 × MAX / STEP_HZ = 2 × 30 / 30 = 2 s
```

## 5. HW1 雙計數器 PWM（`HW_1_pwm`）

沿用 HW1 的寫法，把固定的上限換成輸入 `upbnd1`、`upbnd2`：

| 狀態 | 動作 | LED |
|---|---|---|
| `COUNT1_STATE` | 數滿 `upbnd1` 個 clk | 亮 |
| `COUNT2_STATE` | 數滿 `upbnd2` 個 clk | 暗 |

```text
PWM 週期 = upbnd1 + upbnd2 = MAX 個 clk（預設 300 ns，約 3.33 MHz）
duty     = upbnd1 / MAX
```

- 上限為 0 的那一段直接跳過，所以可以做到全暗與全亮。
- 上限在每個 PWM 週期開頭才鎖存，週期中途不會改變，沒有殘缺的脈波。新的亮度因此晚一個週期生效。

## 6. PWM counter

數 PWM 週期，每 111,111 個週期（約 33.3 ms）送出一次 `step`。

## 7. Reset

亮度回到最暗，LED 熄滅。放開後從最暗開始漸亮。

## 8. 驗證

兩個測試檔都用縮小的參數（`MAX = 8`，一次呼吸 3.84 µs）：

- `HW_2_a_tb`：看波形用，跑約 3 次呼吸（11700 ns）。可以加入 `uut` 的 `fsm1_state`、`upbnd1`、`upbnd2`，
  與 `uut/hw1` 的 `state`、`b1`、`b2`。
- `HW_2_a_check_tb`：執行 `run all`，自動檢查 PWM 週期固定、每週期只有一段亮、亮度是完整的[三角波](https://zh.wikipedia.org/zh-tw/三角波)、
  中途 reset 與低電位有效的版本。

## 9. 腳位（EGO-XZ7）

| Port | 板上元件 | 腳位 | IOSTANDARD |
|---|---|---|---|
| `clk` | 100 MHz | Y9 | LVCMOS33 |
| `reset` | BTNC | P16 | LVCMOS25 |
| `led` | LD0 | T22 | LVCMOS33 |

## 10. 待確認

- LED 能否跟得上 3.33 MHz 的 PWM。跟不上時加大 `MAX`，或加前除頻。
