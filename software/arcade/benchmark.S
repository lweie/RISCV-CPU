    .section .text
    # a0: address of the end of the 100-word array, a1: counter control,
    # a2: 1 = cold BHT, 3 = predict conditional branches as fall-through.
    # Nothing inside the measured region polls the keyboard or the display.
    .macro sum_loop name, scheduled
    .globl \name
    .type \name,@function
\name:
    addi t0,a0,-400
    li t1,0
    sw a2,0(a1)
    nop                         # Let start reach MEM before first lw enters EX.
1:  lw t2,-4(a0)
    .if \scheduled
    addi a0,a0,-4
    add t1,t1,t2
    .else
    add t1,t1,t2
    addi a0,a0,-4
    .endif
    bne a0,t0,1b
    nop                         # Final branch retires before counter stop.
    sw zero,0(a1)
    mv a0,t1
    ret
    .size \name,.-\name
    .endm
    sum_loop sum_plain,0
    sum_loop sum_scheduled,1

    .globl check_m
    .type check_m,@function
check_m:
    # Exercise a dependent multiply/divide pair. Return 43 on success.
    li t0,37
    li t1,43
    li t2,1
    sw t2,0(a0)
    nop
    mul t3,t0,t1
    div t4,t3,t0
    nop
    sw zero,0(a0)
    li t2,1591
    bne t3,t2,1f
    mv a0,t4
    ret
1:  li a0,0
    ret
    .size check_m,.-check_m
