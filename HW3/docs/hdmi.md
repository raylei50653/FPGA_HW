# HW3 HDMI 輸出級與 ADV7511 設定

色彩轉換、資料與時脈的相位、暫存器表與上板紀錄。HW5、HW6 也沿用這一級。需求與驗收見 [SPEC](../SPEC.md)，章節編號和它一致。

### 6.5 HDMI 輸出級

EGO-XZ7 的 [HDMI](https://zh.wikipedia.org/zh-tw/HDMI) 接頭前面是 ADV7511（HDMI 發送晶片，《EGO-XZ7 硬體手冊》V1.2 表 14），[TMDS](https://zh.wikipedia.org/zh-tw/最小化傳輸差分訊號) 編碼與
序列化由它負責。[FPGA](https://zh.wikipedia.org/zh-tw/現場可程式化邏輯閘陣列) 送平行的影像資料、hs、vs 與像素時脈，並在開機後經 [I2C](https://zh.wikipedia.org/zh-tw/I²C) 設定它。

**為什麼是 [YCbCr](https://zh.wikipedia.org/zh-tw/YCbCr) [4:2:2](https://zh.wikipedia.org/zh-tw/色度抽樣)**：ADV7511 的輸入匯流排有 36 bit（D35..D0），24 bit RGB 4:4:4 時 R 在 D35..28、
G 在 D23..16、B 在 D11..4。EGO-XZ7 只把 D23..D0 接到 FPGA（電路圖網路 HDMI_D0..23），R 根本收不到。
第一次上板就是這樣：背景全紅（D35..28 沒接、讀成 1），紅色塊變黃（R 跑到 G）、綠色塊變洋紅
（G 的低 4 bit 跑到 B 的高 4 bit），藍色塊幾乎看不到。所以改用 ZedBoard 的接法：16 bit YCbCr 4:2:2
（輸入 ID 1），只用到 D23..D8，ADV7511 先補回 4:4:4、再用內建的 CSC 轉回 RGB 送出。EGO-XZ7 的
HDMI_D0..15 和 ZedBoard 的 HD-D0..15 是同一組 FPGA 腳位，設定照 ZedBoard 的 Linux 裝置樹
（`yuv422`、style 1、right justification）與 Linux `adv7511_drv.c` 的 CSC 係數。

![HDMI 輸出級的資料路徑](hdmi_path.png)

**RGB → YCbCr**：Y 是亮度，人眼對綠色最敏感，所以 G 的權重最大；Cb、Cr 是色差，大致是「藍減亮度」
與「紅減亮度」，灰色（R = G = B）的色差為 0，加上偏移 128 後落在中間。用的是 [BT.709](https://zh.wikipedia.org/zh-tw/Rec._709)、有限範圍
（Y 16 ~ 235、Cb / Cr 16 ~ 240），和 ADV7511 的 CSC 係數同一套標準：

```text
         R        G        B        偏移
Y    0.183    0.614    0.062     16
Cb  −0.101   −0.339    0.439    128
Cr   0.439   −0.399   −0.040    128
```

硬體把係數乘 256 取整數；偏移量多加 0.5，讓除以 256（右移 8 位）變成四捨五入，也讓被除數不會是負數：

```text
Y  = (4224  +  47 R + 157 G +  16 B) / 256          4224  = (16  + 0.5) × 256
Cb = (32896 -  26 R -  87 G + 112 B) / 256          32896 = (128 + 0.5) × 256
Cr = (32896 + 112 R - 102 G -  10 B) / 256
```

例：黑色 (0, 0, 0) → (16, 128, 128)；純紅 (255, 0, 0) → (63, 102, 240)；白色 (255, 255, 255) →
(235, 127, 128)。白色的 Cb 是 127 而不是 128，因為三個係數取整數後加起來是 −1 而不是 0，差一階看不出來。**4:2:2**：每行第一個可視像素送 Cb，之後 Cr、Cb
輪流（和 ADI 的 `ad_ss_444to422` 相同），色度直接取該像素的值、不濾波；遮沒期間輸出 0。D7..D0 不用，
固定輸出 0。整條路徑比 [VGA](https://zh.wikipedia.org/zh-tw/視訊圖形陣列) 多一拍：串流到腳位共 2 個像素。

**資料與時脈**：`hd_reg`、`hhs_reg`、`hvs_reg` 在 `pix_ce` 更新，像素時脈
`hclk_reg` 在 `div_cnt >= PIX_DIV / 2` 時為 1。`PIX_DIV = 4` 時，資料在 `div_cnt = 0` 的 clk 換值，
時脈在 2 個 clk（20 ns）之後才上升、再 20 ns 下降，ADV7511 在上升緣取樣，setup 與 hold 各有半個
像素。這些暫存器都放進 IOB（xdc 的 `IOB TRUE`），各腳位的輸出時間一致，不需要 I/O 時序約束，也
不需要 MMCM 或 ODDR。

**ADV7511 設定（`HW_3_hdmi_cfg`）**：I2C 主控端，SCL 100 kHz，每筆寫入是 START、0x72、暫存器位址、
資料、STOP，每個 byte 後讀 [ACK](https://zh.wikipedia.org/zh-tw/確認訊息)。開機等 `HDMI_CFG_DELAY`（約 168 ms）後寫入下表（47 筆），寫完再等
同樣的時間重寫一次，一直重複：螢幕晚插上、或 ADV7511 因 HPD 改變而重設時，下一輪就會恢復。最近
一輪全部收到 ACK 時 LD6 亮。

| 暫存器 | 值 | 用途 |
|---|---|---|
| 0xD6 | 0xC0 | HPD 視為一直有接，不必等熱插拔偵測 |
| 0x41 | 0x10 | 開啟電源 |
| 0x98、0x9A、0x9C、0x9D、0xA2、0xA3、0xE0、0xF9 | 0x03、0xE0、0x30、0x61、0xA4、0xA4、0xD0、0x00 | 手冊要求的固定值 |
| 0x15 | 0x01 | 輸入 ID 1：YCbCr 4:2:2、分離同步 |
| 0x16 | 0x38 | 輸出 4:4:4、每個分量 8 bit、輸入樣式 1（暫存器值 2）、輸出 RGB |
| 0x48 | 0x08 | 輸入資料靠右對齊（16 bit 在 D23..D8） |
| 0x17 | 0x61 | vs、hs 低電位有效，4:3，DE 產生器開啟 |
| 0x35 ~ 0x3A | 0x24、0x23、0x05、0x00、0x1E、0x00 | DE 產生器：hsync 延遲 144、vsync 延遲 35、寬 640、高 480 |
| 0x1A | 0x24 | CSC 進入更新模式（0x1A[5]） |
| 0x18 ~ 0x2F | 0xC7、0x34 … 0x1B、0x77 | CSC：0x18[7] 開啟、0x18[6:5] = 2 縮放 ×4；12 個 13 bit 係數 0x0734、0x04AD、0x0000、0x1C1B、0x1DDC、0x04AD、0x1F24、0x0135、0x0000、0x04AD、0x087C、0x1B77（BT.709 有限範圍 YCbCr → RGB） |
| 0x1A | 0x04 | 離開更新模式 |
| 0xAF | 0x04 | [DVI](https://zh.wikipedia.org/zh-tw/DVI) 模式（只有影像，沒有聲音與 InfoFrame） |
| 0xBA | 0x60 | 輸入時脈不延遲 |

以紅色 (255, 0, 0) 驗算：YCbCr = (63, 102, 240)，經 CSC 得 R ≈ 256（截成 255）、G ≈ 0.6、B ≈ −0.3（截成 0）。

**上板紀錄**：
1. 24 bit RGB（輸入 ID 0）：位置、同步與 DE 產生器都正確，但顏色錯，原因見上面「為什麼是 YCbCr 4:2:2」
2. YCbCr 4:2:2：待上板確認。若顏色只是紅藍互換，把 `cr_sel` 在遮沒期間的初值改成 1（每行先送 Cr）

**DE 產生器**：板子沒有把 DE 接到 FPGA，ADV7511 依 hs、vs 自己算出可視區：hsync 前緣之後
`H_SYNC + H_BP` 個像素開始、寬 `H_ACTIVE`；vsync 前緣之後 `V_SYNC + V_BP` 行開始、高 `V_ACTIVE`。
這些值由 `HW_3` 的時序 generic 算出，換解析度不必改表。若上板後畫面整體偏移幾個像素或幾行，先調
`H_DE_DELAY`、`V_DE_DELAY`（暫存器 0x35 ~ 0x36 的計算起點以 ADV7511 Programming Guide 為準）。

**限制**：像素時脈由 100 MHz 分頻，只能是 100 / `PIX_DIV` MHz；720p 的 74.25 MHz 要改用 MMCM 產生
像素時脈，整個設計改跑在那個時脈上（`PIX_DIV = 1`），時脈輸出改用 ODDR。
