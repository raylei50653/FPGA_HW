# HW2_a 呼吸燈（白板架構版）

照課堂白板的架構做單色呼吸燈：FSM1 決定要變亮還是變暗，HW1 的雙計數器負責產生 [PWM](https://zh.wikipedia.org/zh-tw/脈衝寬度調變)。
LED 1 秒漸亮、1 秒漸暗，亮度共 31 階。

設計細節見 [SPEC.md](SPEC.md)。8 顆 LED、可用按鈕切換模式的版本在 [HW2](../HW2/README.md)。

## 架構

![HW2_a 架構圖](docs/architecture.svg)

| 區塊 | 功能 |
|---|---|
| FSM1 | 變亮時 `upbnd1` 加 1、`upbnd2` 減 1，變暗時相反；到底就換方向 |
| `upbnd1` / `upbnd2` | 一個 PWM 週期裡亮、暗各佔幾個 clk，兩者的和固定 |
| HW1 雙計數器 | 先數 `upbnd1`（亮）再數 `upbnd2`（暗），不斷重複就是 PWM |
| PWM counter | 每 1/30 秒讓亮度走一階 |

輸入只有 `clk` 和 `reset`（BTNC），輸出接 LD0。

## 使用

```powershell
.\Manage-FPGA.ps1 create HW2_a
```

```powershell
.\Manage-FPGA.ps1 open HW2_a
```

有兩個測試檔：

- `HW_2_a_tb`：看波形用，Run Simulation 預設跑這個。
- `HW_2_a_check_tb`：自動檢查。把它設成模擬 top 後執行 `run all`，會印出 PASS / FAIL。
