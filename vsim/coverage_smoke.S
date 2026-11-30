.section .text
.globl _start
_start:
    li t0, 0x10013000
    li t1, 4
    sw t1, 0(t0)
1:  j 1b
