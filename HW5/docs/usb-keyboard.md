# HW5 USB 鍵盤（PS）細節

PS 裸機程式怎麼讀 USB 鍵盤並交給 PL。HW6 使用相同的程式。需求與驗收見 [SPEC](../SPEC.md)，章節編號和它一致。

## 先看懂幾個 USB 名詞

| 名詞 | 意思 |
|---|---|
| host / device | USB 一定由 host 發問、device 回答。這裡 PS 是 host，鍵盤是 device |
| 列舉 | 裝置插上後，host 問它是誰、給它位址、選定設定的過程 |
| 端點（endpoint） | 裝置上的資料通道。端點 0 用來設定，鍵盤另有一個「中斷 IN 端點」回報按鍵 |
| 中斷傳輸 | 名字叫中斷，其實是 host 每隔幾毫秒來問一次，沒有新資料時裝置回 NAK |
| HID boot protocol | 鍵盤的簡化格式，固定 8 byte：修飾鍵加上最多 6 個按著的鍵 |
| [EHCI](https://en.wikipedia.org/wiki/Host_controller_interface_%28USB,_Firewire%29) | USB 2.0 host 控制器的標準介面。軟體把工作寫成記憶體裡的鏈結串列，硬體自己去執行 |
| QH / qTD | EHCI 的兩種資料結構：QH 代表一個端點，qTD 代表一次傳輸 |
| async / periodic schedule | EHCI 的兩份工作清單：一份有空就做（控制傳輸），一份定時做（中斷傳輸） |
| TT 與 split transaction | [hub](https://zh.wikipedia.org/zh-tw/USB集線器) 用高速和 host 溝通，低速鍵盤的資料要由 hub 代收，host 分兩次來要：先請 hub 去問，再回來拿結果 |
| PHY / ULPI | PHY 是處理 USB 電氣訊號的晶片，ULPI 是它和控制器之間的介面 |

## 12. USB 鍵盤（PS）

### 12.1 為什麼要用 PS

EGO-XZ7 的 USB 接頭 J2 是 USB 2.0 Type-A（《EGO-XZ7 硬體手冊》V1.2 §4.10），後面是 USB3320 PHY，以 ULPI 接到 Zynq **PS 端**的 USB0 控制器（MIO 28 ~ 39），PL 拿不到這些腳。實際的板子上 J2 是上下疊的 4 個孔，中間隔著一顆 GL850A USB 2.0 hub（`05E3:0608`，手冊沒寫，上板時從 [UART](https://zh.wikipedia.org/zh-tw/UART) 訊息看到）。所以鍵盤一定要由 PS 讀：PS 跑一個裸機程式當 USB host，把按鍵狀態寫進 PL 的 [AXI](https://en.wikipedia.org/wiki/Advanced_eXtensible_Interface) GPIO，PL 的遊戲從 `kbd[7:0]` 讀。

![USB 鍵盤的路徑](usb_path.png)

| 檔案 | 內容 |
|---|---|
| `src/HW_5.vhd` | Top：例化 block design 的 wrapper（`HW_5_ps_wrapper`）與 PL 部分 `HW_5_pong`；DDR、MIO 直接拉到 top |
| `src/HW_5_pong.vhd` | PL 部分（原本的 top）：多一個輸入 `kbd[7:0]` |
| `bd/HW_5_ps.tcl` | 產生 block design `HW_5_ps`（由 `Create-Project.tcl` 呼叫） |
| `sw/usb_kbd/src/` | PS 裸機程式：`usbh.c`（精簡 USB host）、`main.c`（解讀按鍵、寫 GPIO） |
| `Build-Hardware.tcl` | 合成、實作、bitstream，匯出 `vivado/HW5/HW_5.hdf` |
| `sw/Build-Software.tcl` | xsct：建 BSP、`usb_kbd`、FSBL，包出 `BOOT.bin` |
| `sw/Run-JTAG.tcl` | xsct：不用 SD 卡，經 [JTAG](https://zh.wikipedia.org/zh-tw/JTAG) 燒 bitstream、載入並執行 `usb_kbd` |

PS 沒開機（只用 Vivado 燒 bitstream）時 `kbd` 一直是 0：畫面照常輸出，球拍不會動，BTNL / BTNR 仍可發球。

### 12.2 Block design `HW_5_ps`

| 元件 | 設定 |
|---|---|
| `ps7`（processing_system7） | 套用 EGO-XZ7 board preset（DDR3、UART1、USB0、SD0…）；開 M_AXI_GP0；開 MIO GPIO（MIO 46 是 USB3320 的 RESET#，preset 沒有分配，當 GPIO 用）；關掉 FCLK_CLK0 |
| `kbd_gpio`（axi_gpio） | 8 bit、全部輸出、預設 0；位址 `0x4120_0000` |
| `axi_ic`、`rst_pl` | AXI interconnect（1 對 1）、proc_sys_reset（`FCLK_RESET0_N` 同步到 `pl_clk`） |
| `pl_clk` | 外部輸入，接 top 的 `clk`（Y9，100 MHz）：AXI 與 GPIO 都跑在 PL 的系統時脈 |

GPIO 和遊戲同一個時脈域，`kbd` 不必跨時脈域；`HW_5_pong` 仍先過兩級同步，PS 沒開機時不受控的值也不會造成[亞穩態](https://zh.wikipedia.org/zh-tw/亞穩態_%28電子%29)。

### 12.3 `kbd[7:0]`

| bit | 按鍵（HID usage） | 用途 |
|---|---|---|
| 0 | W（`0x1A`） | 左球拍往上 |
| 1 | S（`0x16`） | 左球拍往下 |
| 2 | D（`0x07`） | 左方發球、重新開局 |
| 3 | ↑（`0x52`） | 右球拍往上 |
| 4 | ↓（`0x51`） | 右球拍往下 |
| 5 | ←（`0x50`） | 右方發球、重新開局 |
| 6 | — | 鍵盤已列舉完成（LD1） |
| 7 | — | PS 心跳，每 250 ms 翻轉（LD2） |

bit 0 ~ 5 是「目前按著」的電位。`HW_5_pong` 取 bit 2、5 的上升緣當發球脈衝，和 BTNL / BTNR 的按下脈衝 OR 起來送進 `HW_5_game` 的 `press_l`、`press_r`；bit 0、1、3、4 直接送進 `up_l`、`dn_l`、`up_r`、`dn_r`。

### 12.4 USB host 程式（`usbh.c`）

Zynq 的 USB 控制器在 host 模式是 EHCI 相容的。Xilinx 的裸機驅動（XUsbPs）只做 device 模式，所以程式直接操作暫存器（位址見 SDK 的 `xusbps_hw.h`），只做「讀一把鍵盤」需要的最少功能。鍵盤可以接在 J2 後面的 hub 上（板子本來就是這樣），也可以直接接在 root port 上：

1. **PHY 重設**：MIO 46（USB_RESET#）拉低 2 ms 再放開。
2. **控制器**：`USBCMD.RST` 重設、`USBMODE = host`；經 ULPI viewport 讀 PHY 的 ID（USB3320 是 0424 / 0007，印出來確認 ULPI 通了），再寫 OTG Control：D+ / D− 下拉、`DrvVbus`、`DrvVbusExternal`（USB3320 的 CPEN 打開 5V 開關 MIC2025，J2 才有電）；`PORTSC.PP = 1`。
3. **schedule**：
   - async：兩個 QH 串成環——`qh_ctrl`（端點 0，head of reclamation，每次控制傳輸前改成這次的裝置）、`qh_int`（直接插在 root port 的鍵盤的中斷 IN 端點）
   - periodic：1024 項的 frame list，每 8 項指向 `qh_per`（hub 後面的鍵盤的中斷 IN 端點，每 8 ms 輪詢一次）

   每次改 QH 前先關對應的 schedule、改完再開。
4. **root port**：等 `PORTSC.CCS`，等 200 ms 讓電源穩定，port reset 50 ms，從 `PORTSC.PSPD` 讀速度。
5. **列舉**（root port 的裝置位址 1）：GET_DESCRIPTOR(device, 8) 取得端點 0 的封包大小 → SET_ADDRESS → GET_DESCRIPTOR(device, 18) → GET_DESCRIPTOR(configuration)。device class 是 9 就是 hub，走第 6 步；否則當鍵盤，走第 7 步。
6. **hub**（USB 2.0 §11.24）：SET_CONFIGURATION → GET_DESCRIPTOR(hub) 讀埠數與上電時間 → 每個埠 SET_FEATURE(PORT_POWER)。之後每次 `usbh_kbd_open` 掃一遍埠：GET_STATUS 看有沒有插東西；有的話等 100 ms [去彈跳](https://en.wikipedia.org/wiki/Switch#Contact_bounce) → SET_FEATURE(PORT_RESET) → 等 C_PORT_RESET → 從狀態讀速度（低速 / 全速 / 高速）→ 列舉（位址 = 1 + 埠號）→ 第 7 步。不是鍵盤或失敗的埠先跳過，拔掉再插才重試。
7. **鍵盤**：在組態裡找 HID 介面（優先 boot keyboard：class 3 / subclass 1 / protocol 1）與它的中斷 IN 端點 → SET_CONFIGURATION → SET_PROTOCOL(boot) → SET_IDLE(0)（只在按鍵變化時回報）。
8. **讀按鍵**：在中斷 QH 掛一個 IN qTD；鍵盤沒變化時回 NAK，有變化才回 8 byte 的 boot report（byte 0 修飾鍵、byte 2 ~ 7 按著的鍵）。拿到就重新掛下一個。鍵盤接在 hub 上時，每 0.5 s 再問一次 hub 那個埠還插著沒。
9. **錯誤或拔掉**：`kbd` 的按鍵與 bit 6 清 0。鍵盤接在 hub 上就保留 hub、重新掃埠；直接插在 root port 或 hub 本身拔掉就從第 1 步重來。

**split transaction**：hub 是高速的，後面的低速 / 全速鍵盤要經 hub 的 transaction translator（TT）。QH 的 endpoint capabilities 填 hub 位址與埠號，控制器自己送 start-split / complete-split：

| QH | 放在 | EPS | 控制端點旗標 C | S-mask / C-mask |
|---|---|---|---|---|
| `qh_ctrl`（hub 後面的低速 / 全速裝置） | async | 01 / 00 | 1 | 0 / 0 |
| `qh_per`（hub 後面的低速 / 全速鍵盤） | periodic | 01 / 00 | 0 | `0x01` / `0x1C`：microframe 0 送 start-split，2 ~ 4 收 complete-split |
| `qh_per`（hub 後面的高速鍵盤） | periodic | 10 | 0 | `0x01` / 0（不用 split） |
| `qh_int`（直接插 root port） | async | 01 / 00 | 0 | 0 / 0（走控制器內建的 TT，`TTCTRL` 的 hub 位址 0） |

中斷端點經 TT 時一定要放在 periodic schedule：放在 async schedule 的 split 會被當成 bulk，而低速裝置不能做 bulk。

刻意的簡化與限制：

- 直接插在 root port 時中斷端點放在 async schedule（線上看到的 IN token 和 periodic 一樣，只是輪詢得比較勤）。EGO-XZ7 的 J2 後面固定有 hub，這條路徑上板用不到。
- 只支援一層 hub：hub 後面再接 hub（例如帶 USB 孔、有內建 hub 的鍵盤）不會被當成鍵盤。
- 鍵盤接在 hub 上時插拔靠每 0.5 s 問一次埠狀態偵測，沒用 hub 的狀態變化中斷端點。
- 用 boot protocol，所以同時最多 6 個鍵（boot report 的上限），兩個人一起按 W、↑ 等完全沒問題。
- QH 的 overlay 保留 DT（DATA0 / DATA1 交替）位元，清掉的話每隔一個報告會被當成重送丟掉。
- `main()` 一開始就把 D-cache 關掉，QH、qTD、資料緩衝都不必手動清 cache。

除錯訊息從 UART1（板上的 USB-UART，115200 8N1）印出：PHY ID、port reset 後的 `PORTSC` 與速度、裝置 VID / PID、HID 介面與端點，以及每次按鍵變化。

### 12.5 建置與開機

板子設定（《EGO-XZ7 硬體手冊》V1.2 圖 17）：USB 旁的指撥開關 **S11** 與跳線 **JP11** 都要在 **HOST / OTG** 那一邊，J2 才會供 5V 給鍵盤。

```text
.\Manage-FPGA.ps1 create HW5                                    # 建 Vivado 專案（含 block design）
vivado -mode batch -source HW5/Build-Hardware.tcl                # bitstream + vivado/HW5/HW_5.hdf
C:\Xilinx\SDK\2018.3\bin\xsct.bat HW5/sw/Build-Software.tcl      # usb_kbd.elf、fsbl.elf、BOOT.bin
```

兩種開機方式：

| 方式 | 做法 |
|---|---|
| SD 卡 | 把 `vivado/HW5/sdk/BOOT.bin` 複製到 FAT32 SD 卡根目錄，開機模式跳線設成 SD |
| JTAG | 開機模式設成 JTAG，執行 `xsct.bat HW5/sw/Run-JTAG.tcl`：燒 bitstream、`ps7_init`、載入並執行 `usb_kbd.elf` |

開機後 LD2 每 250 ms 閃一次表示 PS 程式在跑；插上鍵盤、列舉完成後 LD1 亮。
