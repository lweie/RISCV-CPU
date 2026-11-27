# VGA接口测试程序，对应cpu_smoke.hex；改指令后需同步机器码。
# 测试平台尚待适配当前接口。
.text
.globl _start
_start:
    # 设置VGA基址和图块编号。
    lui x1, 0x20000
    addi x2, x0, 1
    # 测试四个字节通道。
    sb x2, 80(x1)
    addi x2, x0, 2
    sb x2, 81(x1)
    sb x2, 82(x1)
    addi x2, x0, 1
    sb x2, 83(x1)
    addi x2, x0, 2
    # 测试合法末端与越界访问。
    sb x2, 1199(x1)
    addi x2, x0, 1
    sb x2, 1200(x1)
    # 读取图块82。
    lbu x3, 82(x1)
    # 测试整字、半字写入。
    sw x2, 84(x1)
    sh x2, 88(x1)
    # 访问未实现控制区及图块范围外地址。
    lui x4, 0x10003
    sb x2, 0(x4)
    lui x4, 0x20001
    sb x2, 82(x4)
    # 测试普通主存写入。
    lui x4, 0
    sb x2, 256(x4)
    # 原地循环，由测试平台结束。
    loop: jal x0, loop

