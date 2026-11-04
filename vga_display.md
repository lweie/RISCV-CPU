# VGA显示模块

使用Verilog-2001实现Basys 3的VGA基础显示，并通过现有MMIO接口接收CPU写入的图块编号。

## 显示功能

- 分辨率640×480，像素时钟25.2 MHz，刷新率60 Hz。
- 每行800拍，每帧525行，行同步和场同步均为低有效。
- 画面分为40×30个图块，每块16×16像素。
- 图块表共1200项，每项8位。编号0及其他编号显示蓝色，1显示绿色，2显示红色。
- 所有表项初始为0，上电显示全蓝画面。复位重启扫描，不清空图块表。

图块表由CPU时钟域写入、像素时钟域同步读取。坐标和有效显示标志随读取结果延迟一拍，保持颜色与同步信号对齐。

## MMIO接口

沿用`memory_map.vh`中的`VGA_FB_BASE`，只使用窗口前1200字节，默认范围为`0x2000_0000`～`0x2000_04AF`。

```text
tile_index = tile_y * 40 + tile_x
address    = VGA_FB_BASE + tile_index
```

软件使用`mmio_write8()`写入编号。硬件根据地址低两位选择`wdata`中的字节，并检查`wstrb`；越界写入、对齐的SH/SW被忽略。CPU复位期间屏蔽写入。

`soc_vga_top`复用原`soc_top`导出的`vga_fb_sel`和`peripheral_*`信号，不改动CPU流水线和地址映射。读取仍由原SoC返回0。

## 文件结构

```text
src/soc/
    vga_tile_slave.v        # 图块表、MMIO写入和VGA扫描
    soc_vga_top.v           # SoC与VGA连接
fpga/
    basys3_vga_top.v        # 独立VGA板级顶层
    basys3_vga.xdc          # Basys 3引脚与时钟约束
    create_project.tcl     # 创建工程和Clocking Wizard
sim/
    tb_vga_tile_slave.sv    # 外设时序及访问测试
    tb_soc_vga_top.sv       # 真实CPU集成测试
    tb_basys3_vga_top.sv    # 时钟IP和板级顶层测试
    cpu_smoke.S             # 测试程序
    cpu_smoke.hex           # 对应机器码
```

## 构建与验证

在仓库根目录使用Vivado 2019.1执行：

```text
vivado -mode batch -source fpga/create_project.tcl
```

生成工程位于`fpga/build/basys3_vga/basys3_vga.xpr`。默认硬件顶层为`basys3_vga_top`，仅验证独立VGA显示，CPU写端关闭。

已完成整帧颜色与同步检查、字节写入和地址边界测试、真实CPU指令执行测试及板级顶层仿真。独立VGA工程已生成位流。

## 当前限制

- 尚未实现图块读回、图案ROM、Sprite和VGA控制寄存器。
- 双时钟同地址读写可能出现当前帧暂态，不保证无撕裂更新。
- 完整CPU上板仍需处理原主存的FPGA适配，当前CPU对接通过仿真验证。

