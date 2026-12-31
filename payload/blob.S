/* Everything the loader carries inside: the core and its scripts. SCRIPT comes from the Makefile. */
    .section .rodata
    .globl core_so, core_so_end, script, script_end, script0, script0_end, script1, script1_end, script2, script2_end, script3, script3_end
    .balign 16
core_so: .incbin "build/ingame.so"
core_so_end:
script: .incbin SCRIPT
script_end:
script0: .incbin "ingame/compat.lua"
script0_end:
script1: .incbin "ingame/draw.lua"
script1_end:
script2: .incbin "ingame/menu.lua"
script2_end:
script3: .incbin "build/case.lua"
script3_end:
    .section .note.GNU-stack,"",@progbits
