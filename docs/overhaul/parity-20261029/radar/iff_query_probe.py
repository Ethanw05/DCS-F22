"""Execute MCP-captured current native leaf bytes in owned emulator memory only.

No DCS process, DLL loading, instance lifetime or host-thread claim is involved.
Dependencies are pinned outside the repository by the verification record.
"""
from pathlib import Path
import hashlib
import json
import struct
import sys

ROOT = Path(__file__).resolve().parents[4]
OUT = ROOT.parent / 'F22-Build/parity-20261029/radar'
sys.path.insert(0, str(OUT / 'python-tools'))
from unicorn import Uc, UC_ARCH_X86, UC_MODE_64
from unicorn.x86_const import (UC_X86_REG_RCX, UC_X86_REG_RDX, UC_X86_REG_R8,
                              UC_X86_REG_R9, UC_X86_REG_RSP, UC_X86_REG_RAX)

raw = json.loads((OUT / 'iff-query-current.json').read_text(encoding='utf-8-sig'))['result']
code = bytes(int(value, 16) for value in raw.split())
digest = hashlib.sha256(code).hexdigest()
assert len(code) == 230
assert digest == '8a3500f7ffe26cd156bb39d82788ae8f751d46db338bfa2a3068a838b9f04c59'


def probe(target, own, native_mask, query_mask, flag, present):
    machine = Uc(UC_ARCH_X86, UC_MODE_64)
    start, instance, output, sentinel, bucket, node, stack, stop = (
        0x18011DF80, 0x200000, 0x201000, 0x202000, 0x203000, 0x204000, 0x308008, 0x400000)
    for address, size in [(0x180110000, 0x10000), (instance, 0x10000), (0x300000, 0x10000), (stop, 0x1000)]:
        machine.mem_map(address, size)
    machine.mem_write(start, code)
    def qword(address, value):
        machine.mem_write(address, struct.pack('<Q', value))
    qword(instance + 0x10, sentinel)
    qword(instance + 0x20, bucket)
    qword(instance + 0x38, 0)  # A single owned hash bucket isolates lookup/result semantics.
    qword(bucket, node if present else sentinel)
    qword(bucket + 8, node if present else sentinel)
    machine.mem_write(node + 0x10, struct.pack('<I', target))
    qword(node + 0x20, native_mask)
    machine.mem_write(node + 0x2C, bytes([flag]))
    machine.mem_write(output, b'\xA5' * 16)
    qword(stack, stop)
    qword(stack + 0x28, query_mask)
    for register, value in [(UC_X86_REG_RCX, instance), (UC_X86_REG_RDX, output),
                            (UC_X86_REG_R8, own), (UC_X86_REG_R9, target), (UC_X86_REG_RSP, stack)]:
        machine.reg_write(register, value)
    machine.emu_start(start, stop, count=500)
    status, suffix = struct.unpack('<II', bytes(machine.mem_read(output, 8)))
    expected = 0 if not present else 2 if flag else 3 if native_mask & 4 else 1 if native_mask & query_mask else 2
    assert machine.reg_read(UC_X86_REG_RAX) == output
    assert bytes(machine.mem_read(output + 8, 8)) == b'\xA5' * 8
    assert (status, suffix) == (expected, target % 100)
    return dict(target=target, own=own, native_mask=native_mask, query_mask=query_mask,
                flag=flag, present=present, status=status, suffix=suffix)


results = []
for target in [1, 99, 100, 4294967295]:
    for native_mask, query_mask, flag, present in [
        (2, 2, 0, False), (2, 2, 0, True), (1, 2, 0, True), (0, 2, 0, True),
        (4, 2, 0, True), (6, 2, 0, True), (2, 2, 1, True), (4, 2, 1, True)]:
        results.append(probe(target, 42, native_mask, query_mask, flag, present))
for own in [0, 4294967295]:
    results.append(probe(99, own, 2, 2, 0, True))
(OUT / 'iff-query-results.json').write_text(json.dumps(dict(
    sha256=digest, passed=len(results), emulator='unicorn 2.1.4', results=results,
    live_dcs_verified=False), indent=2) + '\n', encoding='utf-8')
print(f'{len(results)} current native query ABI/status/output-boundary experiments passed')
