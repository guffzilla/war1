"""Bounded x86 execution of isolated Warcraft II routines for differential checks.

No game initialization or Windows imports are emulated. Callers must recover
addresses, calling conventions, globals and dependencies from THIS executable.
"""
import struct
import pefile
from unicorn import Uc, UC_ARCH_X86, UC_MODE_32
from unicorn.x86_const import (
    UC_X86_REG_ESP, UC_X86_REG_EAX, UC_X86_REG_EIP, UC_X86_REG_ECX,
    UC_X86_REG_EDX, UC_X86_REG_EBX, UC_X86_REG_ESI, UC_X86_REG_EDI,
    UC_X86_REG_EBP, UC_X86_REG_EFLAGS,
)

class NativeOracle:
    STACK = 0x02000000
    HEAP = 0x01000000
    STOP = 0x02010000

    def __init__(self, executable):
        self.pe = pefile.PE(str(executable))
        if self.pe.FILE_HEADER.Machine != 0x14c:
            raise ValueError('Oracle supports only 32-bit x86 PE images')
        self.uc = Uc(UC_ARCH_X86, UC_MODE_32)
        base = self.pe.OPTIONAL_HEADER.ImageBase
        size = (self.pe.OPTIONAL_HEADER.SizeOfImage + 4095) & ~4095
        if base + size > self.HEAP:
            raise ValueError('PE overlaps the oracle scratch address range')
        self.uc.mem_map(base, size)
        self.uc.mem_write(base, self.pe.get_memory_mapped_image())
        self.uc.mem_map(self.HEAP, 0x100000)
        self.uc.mem_map(self.STACK, 0x20000)

    def write(self, address, fmt, *values):
        self.uc.mem_write(address, struct.pack('<'+fmt, *values))

    def read(self, address, fmt):
        return struct.unpack('<'+fmt, self.uc.mem_read(address, struct.calcsize('<'+fmt)))

    def call(self, address, *args, ecx=0, edx=0, timeout_us=2_000_000):
        if len(args)>1024:
            raise ValueError('Too many stack arguments')
        for reg in (UC_X86_REG_EAX, UC_X86_REG_EBX, UC_X86_REG_ESI, UC_X86_REG_EDI, UC_X86_REG_EBP):
            self.uc.reg_write(reg,0)
        self.uc.reg_write(UC_X86_REG_EFLAGS,2)
        self.uc.reg_write(UC_X86_REG_ECX,ecx)
        self.uc.reg_write(UC_X86_REG_EDX,edx)
        sp=self.STACK+0xf000
        self.write(sp,'I'*(len(args)+1),self.STOP,*args)
        self.uc.reg_write(UC_X86_REG_ESP,sp)
        self.uc.emu_start(address,self.STOP,timeout=timeout_us,count=500_000)
        if self.uc.reg_read(UC_X86_REG_EIP)!=self.STOP:
            raise RuntimeError(f'Routine {address:08x} did not return within the limit')
        return self.uc.reg_read(UC_X86_REG_EAX)
