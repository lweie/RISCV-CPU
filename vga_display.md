# VGA显示模块

使用Verilog-2001实现Basys 3的基础VGA显示，通过现有MMIO接口接收CPU读写。

---

## 🖥️ 显示功能

- 分辨率640×480，像素时钟25.2 MHz，标称刷新率60 Hz；RGB各4位。
- 每行800拍、每帧525行，行同步和场同步低有效。
- 画面划分为40×30个图块，每块16×16像素，每个图块编号占1字节。
- 编号1显示绿色、2显示红色，0及其他编号显示蓝色；当前每块内部均为纯色。
- 初始图块编号全为0，显示全蓝；扫描复位不清空图块，CPU复位期间屏蔽VGA访问。

当前先以整块纯色作为基础版本交付。后续确定具体显示需求后，再考虑增加图案、文字或Sprite等功能。

板级顶层中 CPU、UART 与 VGA 共用 25.2 MHz 时钟。演示固件在每次启动时清屏并画出红块。按 WASD 移动，按 R 回中。

---

## 🔌 MMIO接口

沿用`memory_map.vh`中的`VGA_FB_BASE`，仅实现预留窗口的前1200字节：`0x2000_0000`～`0x2000_04AF`。

```text
tile_index = tile_y * 40 + tile_x
address    = VGA_FB_BASE + tile_index
```

| 操作 | 当前行为 |
| --- | --- |
| SB | 更新1个图块编号 |
| 自然对齐的SH/SW | 更新连续2/4个编号，按wstrb逐字节写入 |
| CPU读取 | 组合返回地址所属的完整32位字，由原MEM阶段截取并扩展 |
| 有效范围外访问 | 写入忽略，读取返回0 |

内部使用300个32位字保存1200个编号，采用分布式RAM以匹配CPU的零等待读取；每字低地址对应低字节。非对齐半字、整字访问不在支持范围内。

VGA按像素时钟读取图块编号，坐标和可见标志同步延迟一拍。CPU更新与扫描显示之间没有换帧缓冲，不保证整帧原子更新。

---

## 📁 文件结构与连接

```text
src/soc/
    vga_tile_slave.v        # 图块读写、扫描和颜色输出
    soc_vga_top.v           # 连接 CPU、主存、MMIO、UART 与 VGA
    uart_mmio.v             # UART 接收器、FIFO 和寄存器
fpga/
    basys3_vga_top.v        # 板级时钟、复位和完整系统入口
    basys3_vga.xdc          # Basys 3引脚与时钟约束
    create_project.tcl     # 自动创建Vivado工程及配置时钟IP
sim/
    tb_vga_tile_slave.sv    # VGA独立验证
    tb_soc_vga_top.sv       # CPU与VGA对接验证
    tb_keyboard_vga.sv      # 串口输入到屏幕像素的程序级验证
    cpu_smoke.S            # VGA接口测试汇编
    cpu_smoke.hex          # 对应机器码
```

`soc_vga_top` 将 UART 和图块读数据接回 `mmio_interconnect`。CPU 在 `0x1000_0000` 轮询 UART，并通过图块区控制显示。独立 Keyboard、Timer 和 VGA CTRL 窗口仍为预留。

---

## 🛠️ 工程与程序

使用 Vivado 2023.2，在仓库根目录执行以下命令创建工程。

```text
vivado -mode batch -source fpga/create_project.tcl
```

生成工程位于 `fpga/build/basys3_vga/basys3_vga.xpr`，硬件顶层为 `basys3_vga_top`，默认仿真顶层为 `tb_keyboard_vga`。同名工程已存在时脚本会停止，可直接打开已有工程。

默认镜像为 `software/keyboard_vga.hex`，板级主存为 16 KiB。要自动生成位流，在命令后加 `-tclargs . default D:/b3_demo bit`，也可用自定义 HEX 路径替换 `default`。接线与验收步骤见[主 README](README.md#basys-3-实物验收)。

联合仿真`tb_soc_vga_top`会加载`sim/cpu_smoke.hex`测试CPU与VGA读写。`cpu_smoke.S`是对应的汇编源程序，工程脚本不自动汇编；修改指令后需同步更新HEX和仿真预期结果。

---

## ✅ 验证状态与后续工作

- 保留的两个测试平台已适配当前接口，并在Vivado 2019.1通过仿真及重复Run All检查，覆盖总线读写、地址边界、整帧输出、复位，以及真实CPU的SB/SH/SW和LB/LBU/LH/LHU/LW。
- 测试汇编与HEX已同步更新，四份仿真验证文件已复核修改并验证，VGA核心综合等已通过。
- 当前 Basys 3 工程已完成 Vivado 2023.2 整机实现、时序检查和位流生成。电脑键盘、CPU 与 VGA 联动通过 RTL 仿真，实物表现待板上核验。
- 图案ROM、文字、Sprite及VGA控制寄存器尚未实现，显示能力后续按功能要求增强。
