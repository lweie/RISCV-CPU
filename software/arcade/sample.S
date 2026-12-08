    # Entry at 0x5000. Return sum(1..100) in a0 per the ILP32 calling convention.
    .globl app
app:
    li a0, 0
    li t0, 100
1:  add a0, a0, t0
    addi t0, t0, -1
    bnez t0, 1b
    ret
