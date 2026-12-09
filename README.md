# RV32IM五级流水线CPU设计

本项目实现了一个使用纯Verilog-2001编写的32位RISC-V处理器核心。处理器采用经典的IF（取指）→ ID（译码）→ EX（执行）→ MEM（访存）→ WB（写回）五级流水线，在原有RV32I基础上增加了完整RV32M整数乘除法、64项BHT+BTB动态分支预测和误预测恢复。

`core` 的取指端口和数据端口共享主存。Basys 3 有两个可独立构建的演示。选择 `arcade` 运行双人坦克、单人卡牌、CPU 计时与流水线对照、串口加载器。选择 `default` 保留蓝底红方块和 ASCII 键盘测试。两者使用不同的电脑端输入协议。

## RV32 Arcade 街机版

**[软件使用说明](docs/arcade/README.md)**　[双人坦克](docs/arcade/README.md#tank-battle) · [卡牌规则](docs/arcade/README.md#slay-the-spire) · [CPU 评测解读](docs/arcade/README.md#cpu-test) · [UART 程序加载](docs/arcade/README.md#uart-loader)

[下载 Basys 3 验收包 v2.2 RC5](https://github.com/lweie/RISCV-CPU/raw/refs/tags/arcade-v2.2-rc5/releases/RV32-Arcade-v2.2-rc5-Basys3.zip) · [单独下载 sample.bin](https://github.com/lweie/RISCV-CPU/raw/refs/heads/feature/rv32-arcade-v2/software/arcade/sample.bin) · [SHA-256 校验文件](https://github.com/lweie/RISCV-CPU/blob/arcade-v2.2-rc5/releases/SHA256SUMS.txt)

解压后按 `START-HERE.txt` 下载位流、运行 `Play.cmd`。包内提供源码、键盘控制程序、串口示例和 Vivado 报告。RC5 已通过坦克游戏规则测试和布线后时序检查，尚未接板验收。

> **从旧版升级时，请把 RC5 的 `.bit` 文件重新下载到 FPGA。** 本次更新了坦克游戏固件和 VGA 显示电路，RC2 至 RC4 的电脑端控制程序可以继续使用。

![复古主菜单的 VGA 仿真输出](docs/arcade/menu.png)

在仓库根目录用 Vivado 2023.2 执行下列命令。工程输出目录应当是一个新的短路径。已提供 [RV32IM 固件](software/arcade/arcade.hex)，可直接构建位流。

```powershell
vivado -mode batch -source fpga/create_project.tcl -tclargs . arcade D:/rv_arcade bit
```

1. 用 Micro-USB 数据线连接电脑与 Basys 3 的 J4，接好 VGA 显示器并上电。在 Hardware Manager 中打开目标，给 `xc7a35t` 下载 `D:/rv_arcade/basys3_vga_top.bit`。
2. 在 Windows 双击 [arcade.cmd](software/arcade/host/arcade.cmd)，输入板卡 COM 口并保持控制窗口在前台。使用带 Tk 的 Python 3.9 或更高版本，无需第三方包。
3. 用 W/S 或上下方向键选择，回车进入，Esc 回菜单。游戏内空格暂停和继续，R 重开。板上中央按钮复位回首项。

| 菜单 | 操作与验收重点 |
| --- | --- |
| [TANK BATTLE](docs/arcade/tanks.png) | P1 用 W/S 前后移动、A/D 转向、**J** 动作。P2 用 ↑/↓ 前后移动、←/→ 转向、**小键盘 1**（开启 Num Lock）或**逗号键** `,` 动作。每轮随机生成地图，支持 64 个方向、每人 5 个弹位和四种道具。每轮 180 秒。先赢两局进入[整场结算](docs/arcade/results.png)，Enter 重赛，Esc 回菜单。 |
| [SLAY THE SPIRE](docs/arcade/cards.png) | 回车开始，A/D 选牌，F 或回车确认，S 结束回合。打完前两关可选择强化，共三关。 |
| [CPU TEST](docs/arcade/perf.png) | 先看五项计算任务的周期数、毫秒数和校验结果。按 ← / → 或 A / D 切到[流水线对照](docs/arcade/pipeline.png)，回车重测。 |
| [UART LOADER](docs/arcade/loader.png) | 看到 READY 后在控制窗口按 F9，选择按地址 `0x5000` 链接的可信程序。选择 [`software/arcade/sample.bin`](software/arcade/sample.bin) 后应显示 RETURN 5050。 |

**CPU TEST** 启动后约 3.33 秒完成 200 次计算。[运行中](docs/arcade/progress.png)可以随时切页。第一屏的 `TOTAL` 只统计计时区间，RC3 的 RTL 仿真得到 4,928,720 周期，按 25.2 MHz 折合 **195.58 ms**。第二屏对比同一个求和循环，四种配置结果都为 5050，耗时从 27.78 µs 缩短至 16.11 µs。[查看各项计算量与验收标准](docs/arcade/README.md#cpu-test)。

坦克大战开局没有道具。每过 15 秒，从地上还没有的种类中随机补一个，已有道具留在原位。如果一直没人拾取，[第 15 秒出现第一件](docs/arcade/pickup.png)，[第 60 秒集齐四种](docs/arcade/full.png)。满场时跳过刷新，捡走后等下一个固定刷新点再补。暂停时计时停止。

**[LASER 光束](docs/arcade/laser.png)从 13 像素加宽至 33 像素**，约为迷宫一格的宽度。对手的坦克中心距离光束中线不超过 26 像素就会被击中。蓄力仍为 0.5 秒，持续 0.4 秒。

**普通弹和 RAY 首次反弹后都能击中自己。** 普通弹命中一人就消失。RAY 可以同时击中双方，同一束光反复经过同一人也只算一次。护盾可以抵挡一次自伤。只有自己出局时对手得 1 分，双方同帧出局算平局。详见[友伤规则](docs/arcade/README.md#普通弹与友伤)。

按住动作键可连续发射。捡到主动道具后松开再按即可使用。[RAY](docs/arcade/ray.png) 每次使用等概率随机反弹 5、6 或 7 次，立即生效，只显示一帧。出局时，坦克原地浮现[灰色椭圆十字印记](docs/arcade/stamp.png)。普通小局约 1.75 秒后自动换图。整场结束时，胜方获得像素皇冠，双方可查看最终比分、总局数、平局数和有效对战时长。可查看[道具与回合规则](software/arcade/README.md#双人坦克大战)和[随机地图对照图](docs/arcade/map-comparison.png)。

两款游戏都由 RV32IM 执行 C 代码，硬件负责 VGA 扫描和绘图。菜单和游戏画面由固件状态经 RTL 回放生成。查看[固件、地址映射及验收步骤](software/arcade/README.md)、[电脑端说明](software/arcade/host/README.md)和[工作日志](WORKLOG.md)。

## Basys 3 红方块版实物验收

板卡型号为 **Basys 3 / XC7A35T-1CPG236C**。电脑键盘接在电脑上，按键由串口程序转发给 FPGA。开发板通过 VGA 线连接带 VGA 输入的显示器。

### 生成位流

已有 `basys3_vga_top.bit` 时直接进入下一节。自行构建时，在 Vivado 2023.2 命令行进入仓库根目录，指定一个新的短路径工程目录。仓库已包含演示程序的 [HEX 镜像](software/keyboard_vga.hex)，构建位流只需 Vivado。

```text
vivado -mode batch -source fpga/create_project.tcl -tclargs . default D:/b3_demo bit
```

看到 `BITSTREAM_READY` 后，取 `D:/b3_demo/basys3_vga_top.bit`。同一目录下的 `timing_summary.rpt` 和 `utilization.rpt` 记录布线后时序与资源。将最后的 `bit` 换成 `project` 可只建立工程，默认仿真顶层为 `tb_keyboard_vga`。重复构建可换一个新目录，或打开原工程重新运行。

### 接线、下载和按键

1. 用 Micro-USB **数据线**连接电脑与开发板的 **J4 / PROG**，选择 USB 供电并开机。接好 VGA 线，将显示器输入切到 VGA。
2. 在 Vivado 的 Hardware Manager 中选择 **Open Target → Auto Connect**，在 `xc7a35t` 上选择 **Program Device**，载入 `basys3_vga_top.bit`。下载后应出现蓝底、中央一块红色方块。JTAG 下载在断电后失效。
3. 查看 Windows 设备管理器「端口 (COM 和 LPT)」中插入开发板时出现的 USB Serial Port。在仓库根目录打开 PowerShell，按实际端口替换 `COM5`，保持控制台在前台。

```powershell
.\software\keyboard.ps1 -Port COM5
```

也可用任意串口终端，设置为 **115200、8 位数据、无校验、1 位停止位、无流控**，选择按键立即发送 ASCII。一次只用一个程序打开串口。演示只接收字符，操作结果在 VGA 显示器上观察。

| 操作 | 预期现象 |
| --- | --- |
| 下载完成或按下并松开板上中央按钮 BTNC | 红块回到图块坐标 (20, 15)，左上角像素为 (320, 240) |
| 依次按 W、A、S、D | 依次上、左、下、右各移动 16 像素，原位置恢复蓝色，最终回到起点 |
| 连续按同一方向直至边缘，再按一次 | 方块停在边缘，屏幕上始终只有一个红块 |
| 按 X，再按 R | X 保持位置，R 回到中央，大小写均可 |
| 在 PowerShell 控制台按 Esc | 关闭串口并退出控制程序 |

若有画面但按键无响应，先核对插拔时新增的 COM 口、终端焦点和逐键发送设置。若只有蓝底，检查综合日志是否成功读入 `keyboard_vga.hex`，确认下载的是本次工程生成的位流。板上 USB-A 口直插键盘使用另一种接口。

### 硬件和软件如何配合

- 板载 100 MHz 经 Clocking Wizard 产生 25.2 MHz，CPU、UART 和 VGA 共享该时钟。UART 通过 B18 接收 115200 波特率的 8N1 数据，接收队列深度为 16 字节。
- [演示程序](software/keyboard_vga.S) 从地址 0 启动，先清屏，再轮询 `0x1000_0000` 的 bit 0。非空时读取 `+4` 的队首字符，并向 `+8` 执行一次整字写完成出队。状态字的 bit 1、2、3 分别表示已满、溢出、帧错误，位 12 至 8 为队列长度。向 `+12` 整字写 1 或 2 分别清除溢出或帧错误。
- 图块地址为 `0x2000_0000 + y * 40 + x`，左上角为 (0, 0)。每格 16×16 像素，编号 0、1、2 对应蓝、绿、红。程序用两次 `SB` 清除旧位置并绘制新位置。显示时序和多字节访问见 [VGA 说明](vga_display.md)。
- Basys 3 使用 **16 KiB** 零等待读写主存，取指、数据访问和 RAM 片选使用相同的容量上限。通用 `soc_top` 默认使用 64 KiB。自定义 C 程序按 [板级链接配置](software/README.md) 构建。

### 复跑测试

安装 Python 3 和 Icarus Verilog，确保 `iverilog`、`vvp` 在 PATH 中，在仓库根目录执行 `python sim/run.py`。脚本依次运行 UART 接收与 FIFO、VGA 整帧扫描、CPU 访存和键盘控制四项测试。最后的 `PASS_KEYBOARD_VGA` 覆盖串口波形、真实 CPU 执行、四个方向及边界、无关按键、回中、RGB 输出和热复位。短 HEX 载入时 Icarus 可能提示未填满主存，其余地址已由 RTL 初始化为零。

2026-12-08 使用 Vivado 2023.2 在 `xc7a35tcpg236-1` 上完成综合、布局布线和位流生成。25.2 MHz 配置下，布线后 WNS 为 +13.505 ns，WHS 为 +0.029 ns，最小脉宽裕量为 +3.000 ns，内部未约束端点为 0。Slice LUT 使用 10,041 / 20,800，其中存储用 LUT 为 4,458 / 9,600。位流 DRC 为 0 个错误，48 个 DSP 流水化建议。四项 Icarus 仿真通过。实物显示和按键响应待按上表核验。

---

## 🚀 核心架构特性

### 1. 五级流水线

- **IF阶段**：维护PC、查询分支预测器、完成取指并保存IF/ID流水寄存器
- **ID阶段**：完成指令译码、寄存器读取、立即数生成和冒险检测
- **EX阶段**：完成Forwarding、ALU、乘除法控制和真实控制流解析
- **MEM阶段**：完成Load/Store访问、数据扩展和byte enable生成
- **WB阶段**：在ALU结果、Load结果和PC + 4之间选择写回数据

仍然保留四组流水寄存器：

```text
IF/ID -> ID/EX -> EX/MEM -> MEM/WB
```

### 2. 数据冒险处理

- 实现EX/MEM → EX前递
- 实现MEM/WB → EX前递
- EX/MEM前递优先级高于MEM/WB
- `reg_write`有效且`rd != x0`时才允许前递
- 前递结果用于ALU、Multiplier、Divider、Branch、Store data和JALR
- Register File包含WB → ID同周期旁路
- x0始终读取为0，并禁止写入

### 3. Load-use暂停

ID阶段根据`uses_rs1`和`uses_rs2`判断当前指令是否真正使用源寄存器。当ID/EX中的Load目标寄存器产生相关时：

1. PC保持
2. IF/ID保持
3. ID/EX插入bubble
4. Load继续向后续流水级推进

LUI、JAL等不使用对应源寄存器的指令不会产生虚假暂停。

### 4. Divider暂停

DIV、DIVU、REM和REMU在EX阶段启动多周期Divider。运算期间：

- PC和IF/ID保持
- ID/EX保持当前除法指令上下文
- EX/MEM在等待周期写入bubble，防止旧指令重复提交
- Divider完成时，结果只进入EX/MEM一次
- 流水线随后恢复正常推进

`start`只在Divider空闲且当前EX指令为新的除法指令时有效。`busy`表示迭代计算进行中，`done`是结果完成事件。

### 5. 全局控制优先级

```text
reset
  > branch/jump misprediction redirect + flush
  > divider stall
  > load-use stall
  > normal pipeline advance
```

误预测恢复不会被普通Stall阻止。

---

## 🔧 指令集支持

### RV32I

| 类型 | 指令 |
| --- | --- |
| R-Type | ADD、SUB、SLL、SLT、SLTU、XOR、SRL、SRA、OR、AND |
| I-Type | ADDI、SLTI、SLTIU、XORI、ORI、ANDI、SLLI、SRLI、SRAI |
| Load | LB、LH、LW、LBU、LHU |
| Store | SB、SH、SW |
| Branch | BEQ、BNE、BLT、BGE、BLTU、BGEU |
| Jump | JAL、JALR |
| Upper Immediate | LUI、AUIPC |

### RV32M

| 类型 | 指令 | 实现方式 |
| --- | --- | --- |
| Multiply | MUL、MULH、MULHSU、MULHU | 单周期组合乘法器 |
| Divide | DIV、DIVU、REM、REMU | 32轮多周期恢复除法器 |

Multiplier使用64位乘积：

- MUL取低32位
- MULH执行signed × signed并取高32位
- MULHSU执行signed × unsigned并取高32位
- MULHU执行unsigned × unsigned并取高32位

实现中先显式计算操作数绝对值，再根据操作类型恢复64位乘积符号，避免Verilog signed/unsigned表达式自动转换造成高位错误。

Divider处理RV32M规定的特殊情况：

- DIV/DIVU除数为0时返回`32'hffff_ffff`
- REM/REMU除数为0时返回原dividend
- `32'h8000_0000 / 32'hffff_ffff`时，DIV返回`32'h8000_0000`
- 对应REM返回`32'h0000_0000`

---

## 🎯 动态分支预测

### BHT

- 64项Branch History Table
- 使用`PC[7:2]`作为Index
- 每项为2-bit饱和计数器
- Reset后初始化为`01`（Weakly Not Taken）
- 使用计数器最高位作为Taken/Not Taken预测

条件分支在EX阶段得到真实结果后更新BHT：

```text
actual taken     -> counter + 1，最大为11
actual not taken -> counter - 1，最小为00
```

### BTB

- 64项Direct-Mapped Branch Target Buffer
- Index：`PC[7:2]`
- Tag：`PC[31:8]`
- 每项保存valid、tag和target PC
- BTB查询同时检查Index和Tag
- Taken Branch、JAL和JALR在EX解析后更新BTB

### Jump预测策略

- JAL在IF阶段根据完整指令立即数静态预测Taken
- JALR在BTB命中时预测Taken并使用BTB target
- JALR未命中时预测PC + 4
- 当前不包含Return Address Stack

### Prediction Metadata

IF/ID和ID/EX保存：

- `predicted_taken`
- `predicted_target`
- `predicted_next_pc`

这些信息与对应指令一起到达EX，避免使用当前IF预测结果判断另一条已进入EX的指令。

### Misprediction Recovery

EX阶段计算：

```text
actual_next_pc = actual_taken ? actual_target : ex_pc + 4
mispredict     = predicted_next_pc != actual_next_pc
```

该比较能够同时检测方向预测错误和目标地址预测错误：

- 预测正确：不Flush
- 预测错误：redirect到`actual_next_pc`
- IF/ID和ID/EX中的错误路径指令被置为无效
- 错误路径指令不能写Register File或Data Memory

---

## 📁 项目结构

```text
RISCV-CPU/
├── README.md                # 项目说明
├── src/
│   ├── arcade/             # 街机 SoC、双口 BRAM、VGA 字符与游戏渲染
│   ├── soc/
│   │   ├── memory_map.vh    # RTL地址映射
│   │   ├── mmio_interconnect.v # Data Port地址译码和读数据选择
│   │   ├── main_memory.v    # IF/Data 共享主存，容量可配置
│   │   ├── uart_mmio.v      # UART 接收、FIFO 和寄存器
│   │   ├── vga_tile_slave.v # 图块存储与 VGA 扫描
│   │   ├── soc_vga_top.v    # CPU、主存、UART 和 VGA
│   │   └── soc_top.v        # CPU、Main RAM和Interconnect顶层
│   │
│   ├── core.v               # CPU顶层和结构级连接
│   ├── IF.v                 # PC、预测next PC和IF/ID流水寄存器
│   ├── ID.v                 # Decoder、Register File和ID/EX流水寄存器
│   ├── EX.v                 # Forwarding、RV32M控制和控制流解析
│   ├── MEM.v                # Data Memory访问和MEM/WB流水寄存器
│   ├── WB.v                 # Writeback数据选择
│   ├── multiplier.v         # RV32M组合乘法器
│   ├── divider.v            # RV32M多周期迭代除法器
│   └── branch_predictor.v   # 64项BHT和BTB
├── fpga/                    # Basys 3 顶层、约束、Vivado 工程脚本
├── sim/                     # 仿真入口、CPU 与 VGA 联合测试
├── tb/                      # UART 独立测试
└── software/
    ├── arcade/              # 街机固件、游戏规则、性能测试、串口工具
    ├── keyboard_vga.S       # 红块控制程序，配套同名 HEX
    ├── keyboard.ps1         # Windows 逐键串口发送工具
    ├── Makefile             # RV32IM裸机构建入口
    ├── linker.ld            # 默认 64 KiB，Basys 3 使用 16 KiB
    ├── start.S              # Reset入口和最小启动代码
    ├── main.c               # 最小C程序
    ├── include/mmio.h       # 软件侧MMIO地址定义
    ├── scripts/bin2hex.py   # BIN转readmemh HEX
    └── README.md            # 软件构建和加载说明
```

`core.v`只负责CPU内部实例化和信号连接。SoC地址译码、统一主存和软件构建均位于独立目录，不把系统逻辑重新写入流水级。

---

## 📦 Pipeline Register内容

### IF/ID

- `valid`、PC、instruction
- predicted taken
- predicted target
- predicted next PC

### ID/EX

- `valid`、PC
- rs1/rs2寄存器值与索引、rd
- immediate
- ALU操作和操作数选择
- Load/Store、Branch/Jump和Writeback控制
- RV32M操作类型
- Prediction Metadata

### EX/MEM

- `valid`、rd
- ALU或RV32M结果
- Store data
- PC + 4
- Register File、Memory和Writeback控制

### MEM/WB

- `valid`、rd
- ALU/RV32M结果
- Load结果
- PC + 4
- Register File和Writeback控制

---

## 🔌 顶层接口

CPU顶层模块仍为`core`，Data Port增加`dmem_valid`访问指示：

```verilog
module core (
    input  wire        clk,
    input  wire        reset,

    output wire [31:0] imem_addr,
    input  wire [31:0] imem_rdata,

    output wire        dmem_valid,
    output wire [31:0] dmem_addr,
    output wire [31:0] dmem_wdata,
    output wire [3:0]  dmem_wstrb,
    input  wire [31:0] dmem_rdata
);
```

`dmem_valid`仅在MEM阶段存在有效Load或Store时拉高。`dmem_wstrb != 0`表示写访问，`dmem_valid && dmem_wstrb == 0`表示读访问；接口没有`ready`，仍按固定时序、零等待模型工作。

可直接集成的系统顶层为`soc_top`：

```text
core
  ├── Instruction Port ──────────────┐
  └── Data Port ── MMIO Interconnect ├── Main RAM
                       ├──────────────┴── UART window
                       ├───────────────── Timer window
                       ├───────────────── Keyboard window
                       ├───────────────── VGA CTRL window
                       └───────────────── VGA FB window
```

Instruction Port 和 RAM Data Port 访问 `main_memory.v` 中的同一数组。基础顶层 `soc_top` 导出片选和共享总线，外设读回为零。板级顶层 `basys3_vga_top` 使用 `soc_vga_top`，把 UART 和 VGA 的读回数据接入互连。

Reset为高有效同步复位。复位时PC、Pipeline valid、Divider状态、BHT和BTB均回到初始状态。

---

## 🗺️ SoC Memory Map

| 区域 | 起始地址 | 结束地址 | 大小 | 当前状态 |
| --- | --- | --- | --- | --- |
| Main RAM | `0x0000_0000` | `0x0000_FFFF` | 64 KiB | Basys 3 实现前 16 KiB，末地址为 `0x0000_3FFF` |
| UART | `0x1000_0000` | `0x1000_0FFF` | 4 KiB | 板级接收寄存器位于 +0、+4、+8、+12 |
| Timer | `0x1000_1000` | `0x1000_1FFF` | 4 KiB | 仅预留译码 |
| Keyboard | `0x1000_2000` | `0x1000_2FFF` | 4 KiB | 仅预留译码 |
| VGA CTRL | `0x1000_3000` | `0x1000_3FFF` | 4 KiB | 仅预留译码 |
| VGA Framebuffer | `0x2000_0000` | `0x2001_FFFF` | 128 KiB | 板级实现前 1200 字节，末地址为 `0x2000_04AF` |

RTL地址常量集中在`src/soc/memory_map.vh`，软件侧镜像位于`software/include/mmio.h`。修改地址映射时应同时更新两处。未映射地址读取返回0，写入不选中任何Slave。

---

## 💻 Bare-metal软件

`software/`使用RISC-V GCC交叉工具链把C和启动汇编链接到地址`0x0000_0000`。默认编译选项与当前硬件一致：

```text
-march=rv32im -mabi=ilp32
```

构建命令：

```bash
cd software
make
```

输出包括`program.elf`、`program.bin`、`program.hex`、`program.dump`和`program.map`。`start.S`设置栈顶、清零`.bss`并调用`main`；工程不依赖操作系统、标准C运行库或CSR。

仿真时将HEX传给SoC顶层：

```verilog
soc_top #(
    .MEM_INIT_FILE("software/build/program.hex")
) dut (...);
```

HEX每行保存一个little-endian 32位word，可由`main_memory.v`的`$readmemh`直接加载。详细工具链配置和文件说明见`software/README.md`。

---

## ✅ 当前实现进度

### 已完成

- ✅ RV32I五级流水线
- ✅ 完整RV32M整数乘除法指令
- ✅ EX/MEM和MEM/WB Forwarding
- ✅ Forwarding覆盖ALU、MUL、DIV、Store、Branch和JALR
- ✅ Load-use Stall和bubble插入
- ✅ Divider Stall及一次性start/done交接
- ✅ 64项2-bit BHT
- ✅ 64项带Tag的Direct-Mapped BTB
- ✅ JAL静态预测和JALR BTB预测
- ✅ Prediction Metadata随指令传递
- ✅ EX真实控制流解析
- ✅ 仅在Misprediction时Redirect和Flush
- ✅ Load符号/零扩展和Store byte enable
- ✅ x0保护和同步Reset
- ✅ Data Port有效访问指示`dmem_valid`
- ✅ 统一Memory Map和MMIO Interconnect
- ✅ 64 KiB IF/Data共享Main RAM
- ✅ Basys 3 UART 接收、VGA 图块读写及键盘控制固件
- ✅ RV32IM Bare-metal C启动、链接和HEX转换环境

### 已执行检查

- Icarus Verilog Verilog-2001编译检查
- Verilator Verilog-2001 lint
- 禁止的SystemVerilog关键字扫描
- MUL、MULH、MULHSU、MULHU定向运算检查
- DIV、DIVU、REM、REMU定向运算检查
- Division by zero和`INT_MIN / -1`检查
- BHT状态更新、BTB Tag alias和JAL预测检查
- SoC顶层Icarus Verilog编译和Verilator lint
- MMIO各地址窗口边界、Select互斥和Read Data Mux检查
- `dmem_valid`有效项门控和Store byte strobe透传检查
- Main RAM整字、单字节、半字写入以及IF/Data共享读取检查
- RTL/C Memory Map一致性和BIN转HEX little-endian/补零检查

基础编译命令：

```bash
iverilog -g2001 -Wall -s core -tnull \
  src/core.v src/IF.v src/ID.v src/EX.v src/MEM.v src/WB.v \
  src/multiplier.v src/divider.v src/branch_predictor.v
```

---

## 🧪 建议的后续Testbench场景

### RV32M和Forwarding

1. `add -> mul`：验证ALU结果前递到Multiplier
2. `mul -> add`：验证乘法结果从EX/MEM前递
3. `add -> div`：验证前递后的操作数进入Divider
4. `div -> add`：验证Divider Stall和完成后的结果依赖
5. DIV/REM除数为0
6. `INT_MIN / -1`
7. 连续两条DIV/REM
8. `mul/div -> store、branch、jalr`

### Branch Predictor

1. 连续Taken Branch
2. 连续Not Taken Branch
3. Taken/Not Taken交替
4. 同一Branch循环执行，观察2-bit计数器学习
5. BTB Index相同但Tag不同
6. 方向预测正确
7. 方向预测错误
8. 方向正确但BTB target错误
9. `add -> branch` Forwarding
10. `load -> branch` Load-use Stall
11. JAL静态预测
12. JALR首次未命中和后续BTB命中

---

## ⚠️ 当前限制

- 不支持FENCE、ECALL、EBREAK和CSR指令
- 不支持A/F/D/C/V等扩展
- 不包含异常、中断和特权级处理
- Timer、独立 Keyboard 和 VGA CTRL 仅预留地址窗口。电脑键盘走 UART，显示使用 VGA Framebuffer
- 不包含AXI、Wishbone、MMU、TLB和Cache
- 分支预测器不包含RAS、GShare、Tournament或TAGE
- 不处理非法指令异常，未支持编码作为无效流水项处理
- 没有非对齐访问异常或跨32位边界拆分机制，LH/LW/SH/SW应自然对齐
- Memory接口不支持wait state
- 当前Main RAM采用组合读、同步byte write，以匹配Core的固定零等待时序；映射到特定FPGA同步Block RAM时可能需要调整CPU/Memory时序
- Instruction Port只从Main RAM取指，不允许从MMIO区域执行代码
- Divider固定执行32轮迭代，当前没有提前结束优化
- Bare-metal构建需要另行安装`riscv32-unknown-elf-`或兼容的RISC-V GCC工具链
- 程序级回归覆盖 VGA 和 UART，仍缺少与指令集参考模型的差分测试

---

## 🎯 后续优化方向

1. 增加更多裸机 C 程序的系统级回归
2. 在预留接口上接入 Timer
3. 增加RISC-V汇编测试与参考模型比对
4. 统计BHT/BTB命中率和Misprediction率
5. 为Divider增加前导零检测或提前结束
6. 增加同步 Block RAM 访问时序支持，扩大板上可用主存
