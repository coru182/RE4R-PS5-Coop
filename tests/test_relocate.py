# Compares the moved start of real functions with what capstone reads. Usage: test_relocate.py image.bin tdb_live.bin (image: the executable's segments in place)
import struct,sys,subprocess,os,collections
from capstone import *
from capstone.x86 import *
md=Cs(CS_ARCH_X86,CS_MODE_64); md.detail=True
im=open(sys.argv[1],'rb').read(0xadd0000); v=open(sys.argv[2],'rb').read()
base,tdb,_=struct.unpack_from('<QQQ',v,8); L=v[64:]; b=struct.unpack_from('<Q',L,0x70)[0]; b=b-tdb if b>=tdb else b
fs=sorted({0x6a10250+e for e in struct.unpack_from('<'+'i'*(1200830*3),L,b)[2::3] if e}); fs=[a for a in fs if a<0xadce247-32 and a%8==0][int(sys.argv[3]) if len(sys.argv)>3 else 0::16]
exe=os.path.join(os.path.dirname(os.path.abspath(__file__)),'..','relocate_pc')
r=subprocess.run([exe],input='\n'.join(f'{a:x} {im[a:a+32].hex()}' for a in fs),capture_output=True,text=True).stdout.split('\n')
J={X86_INS_JMP,X86_INS_CALL}; bad=no=0; why=collections.Counter()
Q=lambda c,o: struct.unpack_from('<Q',c,o)[0]
for a,l in zip(fs,r):
    n,h=int(l.split()[1]),l.split()[2]
    src=[]; k=0
    for i in md.disasm(im[a:a+32],a):
        if k>=6: break
        src.append(i); k+=i.size
        if i.mnemonic in('ret','jmp') : break
    if not n: no+=1; why[' / '.join(i.mnemonic+' '+('rip' if 'rip' in i.op_str else '') for i in src)]+=1; continue
    c=bytes.fromhex(h); o=0; ok=True
    for i in src:
        rel=i.operands and i.operands[0].type==X86_OP_IMM and (i.group(CS_GRP_JUMP) or i.group(CS_GRP_CALL))
        rip=[x for x in i.operands if x.type==X86_OP_MEM and x.mem.base==X86_REG_RIP]
        if rel:
            t=i.operands[0].imm
            if i.id==X86_INS_JMP: ok&=c[o:o+6]==b'\xff\x25\0\0\0\0' and Q(c,o+6)==t; o+=14
            elif i.id==X86_INS_CALL: ok&=c[o:o+8]==b'\xff\x15\2\0\0\0\xeb\x08' and Q(c,o+8)==t; o+=16
            else:
                j=next(md.disasm(c[o:o+2],0)); inv=(i.bytes[0]&15 if i.size==2 else i.bytes[1]&15)^1
                ok&=j.operands[0].imm==16 and c[o]==0x70|inv and c[o+2:o+8]==b'\xff\x25\0\0\0\0' and Q(c,o+8)==t; o+=16
        elif rip:
            t=i.address+i.size+rip[0].mem.disp; m=next(md.disasm(c[o:o+10],0)); reg=i.reg_name(i.operands[0].reg)
            ok&=m.mnemonic=='movabs' and m.op_str==f'{reg}, {hex(t)}' and Q(c,o+2)==t; o+=10
            if i.mnemonic=='mov': m=next(md.disasm(c[o:o+3],0)); ok&=m.op_str==f'{reg}, qword ptr [{reg}]' and m.size==3; o+=3
        else: ok&=c[o:o+i.size]==bytes(i.bytes); o+=i.size
    if src[-1].mnemonic not in('ret','jmp'): ok&=c[o:o+6]==b'\xff\x25\0\0\0\0' and Q(c,o+6)==a+k; o+=14
    ok&=o==n
    if not ok: bad+=1; print('FAIL',hex(a),[i.mnemonic+' '+i.op_str for i in src],h) if bad<8 else 0
print(len(fs),'functions, wrong',bad,', cannot be moved far',no,why.most_common(8))
# near copy: same instructions, same targets
def view(i):
    rip=[x for x in i.operands if x.type==X86_OP_MEM and x.mem.base==X86_REG_RIP]
    if rip: return i.mnemonic,i.op_str.split('rip')[0],i.address+i.size+rip[0].mem.disp
    return i.mnemonic,i.op_str,0
r=subprocess.run([exe,'near'],input='\n'.join(f'{a:x} {im[a:a+32].hex()}' for a in fs),capture_output=True,text=True).stdout.split('\n'); wrong=none=0
for a,l in zip(fs,r):
    n,h=int(l.split()[1]),l.split()[2]
    if not n: none+=1; continue
    c=bytes.fromhex(h); src=[]; k=0
    for i in md.disasm(im[a:a+32],a):
        if k>=5: break
        src.append(view(i)); k+=i.size
        if i.mnemonic in('ret','jmp'): break
    out=[view(i) for i in md.disasm(c,0xadce800)]
    if src[-1][0] not in('ret','jmp'): src.append(('jmp',hex(a+k),0))
    if out!=src: wrong+=1; print('FAIL near',hex(a),src,out) if wrong<8 else 0
print('near: wrong',wrong,', cannot be moved',none); raise SystemExit(bad+wrong>0)
