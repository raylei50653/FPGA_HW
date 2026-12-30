# HW4 LED 乒乓球

成果影片：[在 YouTube 觀看](https://youtube.com/shorts/p5TsoXxbZS0)

8 顆 LED 當球桌、左右兩顆按鈕當球拍的雙人乒乓球。亮著的 LED 就是球，球到自己這一端時按下按鈕把它打回去。

需求與規則見 [SPEC.md](SPEC.md)，電路作法見[設計細節](docs/design.md)。

## 怎麼玩

| 輸入 | 功能 |
|---|---|
| BTNL（左） | 左玩家發球、回擊 |
| BTNR（右） | 右玩家發球、回擊 |
| SW0 | 球速：撥下慢（每格 500 ms）、撥上快（每格 250 ms），發球時決定 |
| BTNC（中） | reset：比分歸零，左方發球 |

1. 開始時 LD7 恆亮，左方按 BTNL 發球，球往右移。
2. 球到達邊界的前後 **250 ms** 內按下按鈕才算擊中。太早按或沒按都算輸，對方得 1 分。
3. 得分方那一端亮出長條，亮幾顆就是幾分，閃 2 秒後由得分方發球。
4. 先到 5 分獲勝。按任一鍵重新開局，由勝方先發。

![回擊判定窗](docs/hit_window.png)

## 架構

![HW4 架構圖](docs/architecture.png)

![HW4 狀態機](docs/fsm.png)

## 使用

```powershell
.\Manage-FPGA.ps1 create HW4
```

```powershell
.\Manage-FPGA.ps1 open HW4
```

上板：在 Vivado 按 Generate Bitstream，完成後用 Hardware Manager 燒錄。

模擬：不開 Vivado 也可以用 GHDL 跑測試檔，結束時印出 PASS / FAIL（安裝：`winget install --id ghdl.ghdl.ucrt64.mcode -e`）：

```powershell
.\HW4\Run-GHDL.ps1
```

球速、判定窗、勝分都是 `src/HW_4.vhd` 的 generic，見 [SPEC §3.1](SPEC.md#31-generic)。

## 檔案

| 路徑 | 內容 |
|---|---|
| `src/HW_4.vhd` | 設計原始碼（Top） |
| `src/HW_4_btn.vhd` | 按鈕介面：同步、[去彈跳](https://en.wikipedia.org/wiki/Switch#Contact_bounce)、按下脈衝（與 HW3 相同） |
| `sim/HW_4_tb.vhd` | 自我檢查測試檔（VHDL 2008），約 0.17 ms 後印出 `HW_4_tb PASS` |
| `constraints/HW_4.xdc` | EGO-XZ7 腳位檔 |
| `Create-Project.tcl` | 建立 Vivado 專案（測試檔設為 VHDL 2008） |
| `Import-FromVivado.ps1` | 從舊專案匯入 |
| `Run-GHDL.ps1` | 不開 Vivado，用 GHDL 跑測試檔 |
| `docs/*.png` | 架構圖、[狀態機](https://zh.wikipedia.org/zh-tw/有限狀態機)、判定窗（原始檔為同名的 `.svg`） |
