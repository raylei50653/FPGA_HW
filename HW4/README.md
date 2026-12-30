# HW4 LED 乒乓球

成果影片：[在 YouTube 觀看](https://youtube.com/shorts/p5TsoXxbZS0)

8 顆 LED 當球桌、左右兩顆按鈕當球拍的雙人乒乓球。亮著的 LED 就是球，球到自己這一端時按下按鈕把它打回去。

設計細節見 [SPEC.md](SPEC.md)。

## 怎麼玩

| 輸入 | 功能 |
|---|---|
| BTNL | 左玩家發球、回擊 |
| BTNR | 右玩家發球、回擊 |
| SW0 | 球速：撥下慢（每格 500 ms）、撥上快（每格 250 ms），發球時決定 |
| BTNC | reset：比分歸零，左方發球 |

1. 開始時 LD7 恆亮，左方按 BTNL 發球，球往右移。
2. 球到達邊界的前後 **250 ms** 內按下按鈕才算擊中。太早按或沒按都算輸，對方得 1 分。
3. 得分方那一端亮出長條，亮幾顆就是幾分，閃 2 秒後由得分方發球。
4. 先到 5 分獲勝。按任一鍵重新開局，由勝方先發。

![回擊判定窗](docs/hit_window.svg)

## 架構

![HW4 架構圖](docs/architecture.svg)

![HW4 狀態機](docs/fsm.svg)

## 使用

```powershell
.\Manage-FPGA.ps1 create HW4
```

```powershell
.\Manage-FPGA.ps1 open HW4
```

不開 Vivado 也可以用 GHDL 跑測試檔，結束時印出 PASS / FAIL（安裝：`winget install --id ghdl.ghdl.ucrt64.mcode -e`）：

```powershell
.\HW4\Run-GHDL.ps1
```

球速、判定窗、勝分都是 `src/HW_4.vhd` 的 generic，見 [SPEC §3.1](SPEC.md#31-generic)。
