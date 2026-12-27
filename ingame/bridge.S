/* Bridge: lives in the free space at the end of the game's code. That area cannot be read as
 * data, so every constant is embedded in the instructions and filled in by the payload.
 * slot: 0 = request memory | 2 = none available | addr = granted | addr|4 = touch pages | addr|8 = ready, paused | addr|1 = run */
    .section .rodata
    .globl bridge, bridge_end, bridge_size, bridge_back
bridge:
    pushq %rax; pushq %rcx; pushq %rdx; pushq %rsi; pushq %rdi
    pushq %r8;  pushq %r9;  pushq %r10; pushq %r11; pushq %rbx; pushq %r12
    movq %rsp, %rbx
    subq $528, %rsp
    andq $-64, %rsp
    movq %rsp, %r12
    fxsave (%rsp)
    cld
    movabsq $0x1111111111111111, %rax        /* slot */
    movq (%rax), %rdx
    testq %rdx, %rdx
    jz 1f
    testb $1, %dl
    jnz 3f
    testb $4, %dl
    jnz 2f
    jmp 9f
1:  xorl %edi, %edi                          /* mmap(0, size, RW, PRIVATE|ANON, -1, 0) */
    .byte 0xBE                               /* movl $size, %esi */
bridge_size:
    .long 0
    movl $3, %edx
    movl $0x1002, %ecx
    movq $-1, %r8
    xorl %r9d, %r9d
    movabsq $0x2222222222222222, %rax        /* the game's mmap */
    callq *%rax
    testl $0x3fff, %eax
    jnz 4f
    testq %rax, %rax
    jg 5f
4:  movl $2, %eax
5:  movabsq $0x1111111111111111, %rdx
    movq %rax, (%rdx)
    jmp 9f
2:  andq $-16384, %rdx                       /* make sure the pages exist before the payload writes to them */
    movq %rdx, %rsi
    movl $0x5C0, %ecx
6:  movb $0, (%rdx)
    addq $4096, %rdx
    decl %ecx
    jnz 6b
    orq $8, %rsi
    movq %rsi, (%rax)
    jmp 9f
3:  andq $-16384, %rdx
    movq %rdx, %rdi
    movq 48(%rbx), %rsi                      /* context: first argument of the original function */
    movq 16(%rdx), %rsp                      /* own stack */
    callq *8(%rdx)
9:  movq %r12, %rsp
    fxrstor (%rsp)
    movq %rbx, %rsp
    popq %r12; popq %rbx; popq %r11; popq %r10; popq %r9; popq %r8
    popq %rdi; popq %rsi; popq %rdx; popq %rcx; popq %rax
    pushq %rbp                               /* original instructions of the function */
    movq %rsp, %rbp
    pushq %r15
    pushq %r14
    .byte 0xE9
bridge_back:
    .long 0
bridge_end:
    .section .note.GNU-stack,"",@progbits
