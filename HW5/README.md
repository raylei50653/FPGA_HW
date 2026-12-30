# HW5 HDMI 乒乓球

成果影片：[在 YouTube 觀看](https://youtu.be/L0rkgwjnV50)

把 HW4 的雙人乒乓球搬到螢幕上：畫面從 [HDMI](https://zh.wikipedia.org/zh-tw/HDMI) 輸出（640×480@60），用 USB 鍵盤控制球拍，玩法和經典 [Pong](https://zh.wikipedia.org/zh-tw/乓) 相同。

設計細節見 [SPEC.md](SPEC.md)。

![模擬畫面](docs/sim_play.png)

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
| xsct 顯示 `DR shift through all zeroes` | 板子還沒上電，或剛重插 USB 線：等幾秒再試 |

PS 會從板上的 USB-[UART](https://zh.wikipedia.org/zh-tw/UART) 印出鍵盤連線過程與按鍵，用終端機開 115200、Flow control None 就看得到。

## 架構

![HW5 架構圖](docs/architecture.svg)

PS 只負責讀鍵盤，把按鍵狀態交給 PL。遊戲、畫面與 HDMI 輸出都在 PL。

## 模擬

開啟專案後按 Run Simulation 會跑 `HW_5_tb`，檢查畫面與 HDMI 輸出。
另一個測試檔 `HW_5_game_tb` 自動對打 30000 幀檢查遊戲規則，設成模擬 top 就能跑。兩者最後都印出 PASS / FAIL。

球速、球拍速度、勝分等參數見 [SPEC §3.1](SPEC.md#31-generic)。
