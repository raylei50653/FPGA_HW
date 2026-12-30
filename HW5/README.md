# HW5 HDMI 乒乓球

成果影片：[在 YouTube 觀看](https://youtu.be/L0rkgwjnV50)

把 HW4 的雙人乒乓球搬到螢幕上：畫面從 [HDMI](https://zh.wikipedia.org/zh-tw/HDMI) 輸出（640×480@60），用 USB 鍵盤控制球拍，玩法和經典 [Pong](https://zh.wikipedia.org/zh-tw/乓) 相同。

需求與規則見 [SPEC.md](SPEC.md)，它會連到各部分的細節。

![模擬畫面](docs/sim_play.png)

`HW_5_tb` 擷取的畫面：左方剛發球，球離開左球拍。

## 怎麼玩

| | 左玩家 | 右玩家 |
|---|---|---|
| 球拍上 / 下（按住） | W / S | ↑ / ↓ |
| 發球、重新開局 | D 或 BTNL | ← 或 BTNR |

SW0 選起始球速（撥上快、撥下慢），BTNC 重新開始。

1. 左方先發球。發球前可以先移動球拍，球會跟著走。
2. 球打在球拍上半段往上彈、下半段往下彈，越靠邊角度越大。每回擊 2 次球就變快一點。
3. 沒接到就失分，由得分方發下一球。先到 5 分獲勝。

## 上板

**1. 設定板子**：USB 旁的開關 S11 和跳線 JP11 都撥到 **HOST / OTG**，鍵盤才有電。鍵盤插 J2 的任一孔。

**2. 建置**，在儲存庫根目錄依序執行：

```powershell
.\Manage-FPGA.ps1 create HW5
```

```powershell
C:\Xilinx\Vivado\2018.3\bin\vivado.bat -mode batch -source HW5/Build-Hardware.tcl
```

```powershell
C:\Xilinx\SDK\2018.3\bin\xsct.bat HW5/sw/Build-Software.tcl
```

**3. 開機**，二選一：

- **SD 卡**：把 `vivado/HW5/sdk/BOOT.bin` 複製到 FAT32 SD 卡根目錄，開機模式跳線設成 SD 再上電。
- **[JTAG](https://zh.wikipedia.org/zh-tw/JTAG)**：開機模式設成 JTAG，執行：

  ```powershell
  C:\Xilinx\SDK\2018.3\bin\xsct.bat HW5/sw/Run-JTAG.tcl
  ```

只用 Vivado 燒 bitstream 時畫面正常，但鍵盤沒有作用，因為鍵盤要靠 PS 上的程式讀取。

## LED 與除錯

| LED | 亮或閃爍代表 |
|---|---|
| LD0 | SW0 撥在快速 |
| LD1 | 鍵盤已連線 |
| LD2 | PS 程式在跑（閃爍） |
| LD6 | HDMI 晶片設定成功 |
| LD7 | PL 在跑（閃爍） |

得分與比賽結束時，8 顆 LED 改成閃爍得分方的分數長條。

| 現象 | 檢查 |
|---|---|
| LD2 不閃 | PS 程式沒跑起來：要用 `BOOT.bin` 或 `Run-JTAG.tcl` 開機 |
| LD2 會閃但 LD1 不亮 | S11、JP11 的位置；換一把沒有內建 USB [hub](https://zh.wikipedia.org/zh-tw/USB集線器) 的鍵盤 |
| xsct 顯示 `DR shift through all zeroes` | 板子還沒上電，或剛重插 USB 線：確認電源開關 S1 打開、電源燈亮，等幾秒再試 |

PS 會從 UART1 印出 PHY ID、hub 與鍵盤的連線過程，以及每次按鍵變化。看到 `keyboard ready on hub port N` 就是鍵盤連上了。UART1 和 JTAG 是同一條 micro-USB（FTDI 的第二個通道，Windows 上是 `USB Serial Port (COMn)`），用 MobaXterm 等終端機開 Serial、115200、Flow control None，只看不用打字。

## 架構

![HW5 架構圖](docs/architecture.png)

PS 只負責讀鍵盤，把按鍵狀態交給 PL。遊戲、畫面與 HDMI 輸出都在 PL。

## 模擬

開啟專案後按 Run Simulation 會跑 `HW_5_tb`（約 30 ms 模擬時間），檢查畫面與 HDMI 輸出。畫面存成 `frame_serve.ppm`、`frame_play.ppm`，在 `vivado/HW5/HW5.sim/sim_1/behav/xsim/`。另一個測試檔 `HW_5_game_tb` 自動對打 30000 幀檢查遊戲規則。在 Sources 視窗的 Simulation Sources 對它按右鍵 → Set as Top 就能跑（約 1.2 ms）。兩者最後都印出 PASS / FAIL。

球速、球拍速度、勝分等參數見 [SPEC §3.1](SPEC.md#31-generic)。

## 檔案

| 路徑 | 內容 |
|---|---|
| `src/HW_5.vhd` | Top：PS block design 的 wrapper + `HW_5_pong` |
| `src/HW_5_pong.vhd` | PL 部分：輸入、畫面合成、HDMI 輸出級、LED |
| `src/HW_5_game.vhd` | 遊戲邏輯：[狀態機](https://zh.wikipedia.org/zh-tw/有限狀態機)、球與球拍、計分、閃爍 |
| `src/HW_5_btn.vhd` | 按鈕介面（HW4 的版本多一個 `held` 輸出） |
| `src/HW_5_timing.vhd`、`src/HW_5_hdmi_cfg.vhd` | 視訊時序、ADV7511 設定（與 HW3 相同） |
| `bd/HW_5_ps.tcl` | 產生 block design：PS7 + [AXI](https://en.wikipedia.org/wiki/Advanced_eXtensible_Interface) GPIO |
| `sw/usb_kbd/src/` | PS 程式：`usbh.c` 精簡 USB host、`main.c` 按鍵對應與 GPIO |
| `sim/HW_5_tb.vhd`、`sim/HW_5_game_tb.vhd` | 整體、遊戲邏輯的測試檔 |
| `constraints/HW_5.xdc` | EGO-XZ7 腳位檔（PS 腳位由 PS7 IP 決定） |
| `Create-Project.tcl`、`Build-Hardware.tcl` | 建立專案；合成、實作、bitstream，匯出 `vivado/HW5/HW_5.hdf` |
| `sw/Build-Software.tcl`、`sw/Run-JTAG.tcl` | 建 BSP、`usb_kbd`、FSBL 並包出 `BOOT.bin`；經 JTAG 載入執行 |
| `Import-FromVivado.ps1` | 從舊專案匯入 |
| `docs/` | 圖片與細節文件 |
