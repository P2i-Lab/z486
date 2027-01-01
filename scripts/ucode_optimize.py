#!/usr/bin/env python3
"""Apply z486 microcode optimizations to the extracted 80386 CROM.

`ucode_base.hex` is the original 37-bit extracted microcode and is NEVER edited.
This script applies the documented PATCHES below and writes the optimized
40-bit `ucode.hex` (+ `ucode.mif`): the native word remains in bits 36:0 and
the D2 early kind occupies bits 39:37. This script also owns the hardwired
common-instruction recipe inventory and
generates its SystemVerilog lookup and human-readable manifest, so microcode
words and the recipes that consume them cannot silently drift apart.

37-bit word field layout:
    bus[5:0]  sub[7:6]  op[10:8]  aluop[17:11]  src[23:18]  dst[30:24]  alusrc[36:31]
  RNI = op field 0 (default 7);  DLY = sub field 0 (default 3).
"""
from __future__ import annotations

import argparse
from dataclasses import dataclass
from enum import IntEnum
from pathlib import Path

BASE_DEPTH = 2560          # Extracted 80386 CROM words (000-9FF).
ROM_DEPTH = 3584          # ROM words; grow in 512-word steps (UCODE_ROM_DEPTH too)
                          # when optimizer-owned words go past 9FF.
UCODE_BITS = 37
ROM_BITS = 40
SRC_TMPC = 0x0C            # Canonical CROM source encoding.
DEST_SRCREG = 0x3E         # Canonical CROM destination encoding.
DEST_USTEP_RPTI_EIP = 0x6D # Optimizer-owned: restart EIP write.
DEST_USTEP_TASK_CS = 0x6E  # Optimizer-owned: task load establishes CS RPL.
DEST_USTEP_FAULT_DONE = 0x6F # Optimizer-owned: fault delivery completion.
DEST_DES_ALL = 0x77         # P2i Lab (v86a): the descriptor registers of ES CS SS DS FS GS together.
DEST_DATASEGS = 0x79        # P2i Lab (v86a): ES DS FS GS together, selectors and descriptor registers.
DEST_USTEP_INVLPG = 0x70   # Optimizer-owned: invalidate one TLB page.
DEST_USTEP_X87_STORE = 0x71 # Optimizer-owned: x87 store command and result read.
DEST_USTEP_X87_LOAD2 = 0x72 # P2i Lab: x87 m64 load overlay, wait for the second double word.
DEST_USTEP_X87_STORE2 = 0x73 # P2i Lab: x87 m64 store overlay, second result read.
DEST_USTEP_X87_STATUS = 0x74 # P2i Lab: FNSTSW AX overlay, status word into OPR_R.
DEST_USTEP_X87_LDCW = 0x75  # P2i Lab: FLDCW overlay, command and OPR_R to the x87.
DEST_USTEP_X87_LOAD3 = 0x76 # P2i Lab: x87 m80 load overlay, wait for the third double word.
DEST_USTEP_ALU = 0x7E       # Optimizer-owned: commit this word's ALU result to DSTREG.
DEST_USTEP_BSWAP = 0x7C     # Optimizer-owned: byte-swap SRCREG into itself.
ALUJMP_JDESCA = 0x20        # Optimizer-owned: jump if descriptor A bit is set.
ALUJMP_USTEP_AAD_SHIFT = 0x21 # Optimizer-owned: AAD barrel result and CF clear.
ALUJMP_USTEP_IMUL_FLAGS = 0x1E # Optimizer-owned: IMUL CF/OF from the DSP product.
ALUJMP_USTEP_FAULT_DONE = 0x22 # Optimizer-owned: fault delivery completion.
ALUJMP_PASS = 0x14
DEST_TMPC = 0x0C            # P2i Lab: canonical CROM destination encoding (REP SCAS 23A).
SRC_SIGMA = 0x1E            # P2i Lab: canonical CROM source encoding (REP SCAS 23A).
ALUSRC_OPR_R = 0x0F         # P2i Lab: z486 ALU source OPR_R (z486_pkg.sv ALUSRC_OPR_R).
ALUJMP_DECNTR = 0x3F        # Canonical CROM ALU/jump encoding: COUNTR - 1.
ALUJMP_JREPNI = 0x4A        # P2i Lab: REP SCAS loop test (z486_pkg.sv ALUJMP_JREPNI).
SRC_USTEP_SEG_INDEX = 0x3A  # Optimizer-owned: decoded segment as legacy IRF selector.
SRC_FOP = 0x3B              # Architectural x87 ESC/ModR/M command.
SRC_MDTMP = 0x1D            # Multiplier low product / quotient.
# P2i Lab (fptr, 2026-12-10): the x87 pointers (z486_pkg.sv; data_unit.sv, "the x87 pointers").
SRC_X87_FOPRAW = 0x27       # FOP as the opcode bytes (ESC byte in 7:0, ModR/M in 15:8).
SRC_X87_CSFOP = 0x2C        # FOP << 16 | FCS (the 32-bit protected-mode image's word).
DEST_X87_FOPIMG = 0x1E      # FOP <- value 10:0, the image's FOP word (FLDENV, real / V86 mode).
DEST_X87_FOPHI = 0x1F       # FOP <- value 26:16 of a 32-bit image (FLDENV, protected mode).
DEST_X87_RECREG = 0x27      # A register form records the pointers; FNINIT clears them.
DEST_X87_RECMEM = 0x2C      # A memory form records FCS, FDS and FOP.
DEST_X87_SAVECLR = 0x2E     # FNSAVE clears the pointers once stored.
# P2i Lab (fmul, the Fast core, 2026-12-05): the fast IMUL / MUL routines (FMUL_ROUTINES below).
ALUJMP_FMUL_LD = 0x31       # TMPB <- the word's ALU source beside its MDTMP write (z486_pkg.sv).
ALUJMP_FMUL_GO = 0x77       # One DSP start, SIGMA <- the low product (z486_pkg.sv).
ALUJMP_NOPMOVE = 0x7F       # Canonical CROM ALU/jump encoding: no operation, no jump.
ALUSRC_NONE = 0x3F          # Canonical CROM ALU-source encoding of a word without one.
ALUSRC_EAX = 0x00           # z486 ALU source EAX, the whole register.
ALUSRC_DSTREG = 0x3D        # z486 ALU source DSTREG at the operand size.
ALUSRC_SRCREG = 0x3E        # z486 ALU source SRCREG at the operand size.
DEST_TMPB = 0x0B            # Canonical CROM destination encoding (the multiplier).
DEST_MDTMP = 0x1D           # Canonical CROM destination encoding (the multiplicand).
DEST_eAX_AL = 0x28          # AL / AX / EAX by the operand size.
DEST_eDX_AH = 0x2A          # AH / DX / EDX by the operand size.

# field name -> (shift, width)
FIELDS = {
    'bus': (0, 6), 'sub': (6, 2), 'op': (8, 3), 'aluop': (11, 7),
    'src': (18, 6), 'dst': (24, 7), 'alusrc': (31, 6),
}


def set_fields(word: int, **kw: int) -> int:
    for name, val in kw.items():
        shift, width = FIELDS[name]
        mask = ((1 << width) - 1) << shift
        word = (word & ~mask) | ((val << shift) & mask)
    return word


@dataclass
class Patch:
    addr: int
    comment: str
    fields: dict | None = None    # override these fields on the base word
    copy_from: int | None = None  # set this address's word from another base word
                                  # (fields, if also given, are applied on top)
    word: int | None = None       # absolute 37-bit word
    fresh: bool = False           # P2i Lab: a new private word, blank in the base ROM


class EarlyKind(IntEnum):
    """D2 operation class encoded by the three ROM metadata bits."""

    SEQ = 0
    NONE = 1
    EA = 2
    LOAD = 3
    STORE = 4
    RMW = 5
    BRANCH = 6
    STACK = 7


class OverlayQualifier(IntEnum):
    """Structured decoder predicates for optimizer-owned entry overlays."""

    X87_M32_FLOAT = 1
    RMW_MEMORY = 2
    RMW_UNARY = 3
    X87_REG = 4
    X87_ST_M32 = 5
    X87_M64_FLOAT = 6
    X87_ST_M64 = 7
    X87_FNSTSW_AX = 8
    X87_FNST_M16 = 9
    X87_FLDCW = 10
    X87_ST_M80 = 11
    X87_M80_LOAD = 12
    X87_M16_INT = 13
    ALWAYS = 14                                 # P2i Lab (lods3): the entry belongs to one instruction only


class RecipeAction(IntEnum):
    """Registered D2 actions selected by optimizer-owned entry addresses."""

    NONE = 0
    X87_OVERLAY = 1
    INVLPG = 2
    RMW_FAST = 3


@dataclass(frozen=True)
class Recipe:
    name: str
    entry: int
    early: EarlyKind
    legacy: tuple[tuple[int, ...], ...]
    targets: tuple[tuple[int, ...], ...]
    commit: str
    slot: str
    hazards: tuple[str, ...] = ()
    overlay_retire: bool = False


@dataclass(frozen=True)
class OverlayRecipe:
    """Qualified architectural entry redirected to optimizer-owned usteps."""

    name: str
    source_entry: int
    entry: int
    early: EarlyKind
    targets: tuple[int, ...]
    qualifier: OverlayQualifier
    action: RecipeAction
    commit: str
    hazards: tuple[str, ...] = ()
    retire_in_delay: bool = False


PATCHES = [
    # ---- 80486 instruction extensions -----------------------------------
    # The extracted 80386 PUSHFD routine first truncates EFLAGS to 16 bits at
    # 7F3, before 7F4 applies the architectural 0x37fd7 mask: on a 386 that
    # stores VM and RF as 0. A 486 must keep AC, so 7F3 masks with 0xFFFCFFFF
    # instead (ALUSRC 0x11, otherwise only a jump-target field): AC kept, VM
    # and RF stored as 0 (i486 PRM: PUSHFD reads RF as clear). Keeping this in
    # the generated z486 ROM avoids changing the shared MASK16 literal used by
    # interrupt and fault delivery.
    # P2i Lab: that mask and the architectural one of 7F4 (00077FD7h) in one constant,
    # 00047FD7h (ALUSRC 0x0E); 7F4 is then the store with RNI and 7F5 its delay slot.
    Patch(0x7F3, "486 PUSHFD: keep AC, store VM and RF as 0, and the architectural mask",
          fields=dict(alusrc=0x0E)),
    Patch(0x7F4, "PUSHF: the store, RNI (the former 7F5)", copy_from=0x7F5),
    Patch(0x7F5, "PUSHF: the delay slot (the former 7F6)", copy_from=0x7F6),
    # P2i Lab, 27 November: PUSHF / PUSHFD in real mode and V86 mode (the PE = 0 lane of the
    # entry PLA, pe_enable = PE && !VM, enters at 7F9) in four words instead of six. 7F9, the
    # IOPL test (JIO_OK: V86 mode needs IOPL 3, real mode passes), also moves eSP <- SIGMA (the
    # new stack pointer the entry's stack_op formed at issue, as 7F2 does on the protected-mode
    # path) and jumps to the store 7F4 (offset 3Ah: 7FAh - 6); its delay slot 7FA forms the
    # image, SIGMA = EFLAGS AND 00047FD7h (as 7F3). Before: 7F9, 7FA (blank), 7F2, 7F3, 7F4,
    # 7F5; now the protected-mode order. EFLAGS is read in the second word, as on the
    # protected-mode path: a flag-writing hardwired predecessor issued in the B1 slot has
    # committed by then (hardwired_control.sv, pb_b1m_noflag); JIO_OK reads IOPL, VM and PE,
    # which no hardwired instruction writes.
    # 7F9 and 7FA are not reached from the entry PLA only: CLI and STI (entry 7F7, JIO_OK, delay
    # slot 7F8) fall through them when their IOPL test fails (CPL > IOPL in protected mode,
    # IOPL < 3 in V86 mode), as PUSHF / PUSHFD do in V86 mode at IOPL < 3: 7FB-800 (the other
    # IOPL tests fail alike), 801 (LJUMP 85D), 802, 85D... #GP(0). On that path eSP now takes
    # SIGMA (for CLI / STI whatever SIGMA held: with a 32-bit SS the whole ESP) and SIGMA the
    # masked EFLAGS. Neither is seen: no word of 7FB-802 or 85D-899 reads ESP, 802 and 85D do
    # not read SIGMA, 85D rewrites SIGMA (TMP_TR AND -4, TMP_TR = 0 from 802) and 89A the whole
    # ESP from TMPeSP (the instruction-start ESP) before any frame push: the #GP(0) frames are
    # unchanged. AND changes no flag; no RNI and no access is added, removed or reordered.
    Patch(0x7F9, "PUSHF (real / V86): eSP <- SIGMA, JIO_OK -6 (-> 7F4, the store)",
          fields=dict(dst=0x5C, src=0x1E, alusrc=0x3A)),
    Patch(0x7FA, "PUSHF (real / V86): SIGMA = EFLAGS AND 00047FD7h in the delay slot (as 7F3)",
          copy_from=0x7F3, fields=dict(alusrc=0x0E)),
    # Interrupt and exception entry: the 386 clears the whole high word of
    # EFLAGS (MASK16) at 632 (more-privilege, including from V86) and 8D5
    # (trap/interrupt gate), where it holds only VM and RF. The i486 PRM's INT
    # pseudocode clears VM and TF (and IF/NT on the paths that do), not AC, so
    # the handler keeps AC. A DOS extender's 386/486 test toggles AC with
    # POPFD in V86 mode; a V86 interrupt then cleared it and the extender saw
    # a 386 (Fistfight: ".INI file corrupt"). Mask with 0xFFFCFFFF instead.
    Patch(0x632, "486 interrupt entry (more privilege): clear VM and RF, keep AC",
          fields=dict(alusrc=0x11)),
    Patch(0x8D5, "486 interrupt entry (trap/interrupt gate): clear VM and RF, keep AC",
          fields=dict(alusrc=0x11)),

    # 0F C8-CF has no 80386 PLA entry. The decoder redirects it to this
    # otherwise unused word and selects the register through opcode[2:0].
    Patch(0x9C4, "BSWAP r32 extension: SRCREG -> byte-swapped SRCREG + RNI",
          copy_from=0x003, fields=dict(dst=DEST_USTEP_BSWAP)),

    # XADD (0F C0/C1) and CMPXCHG (0F B0/B1) have no 80386 PLA entry; the
    # decoder selects these words by ModR/M form. Operands follow ALU r/m,r:
    # DSTREG is r/m, SRCREG is reg; the decoder supplies ADD for XADD, CMP for
    # CMPXCHG's CMPTST and condition Z for its JNcond.
    # XADD r,r: SRC gets the old DEST before DEST gets the sum, so XADD r,r
    # with one register leaves the sum.
    Patch(0x9D9, "XADD r,r: DSTREG -> TMPB, ALU DSTREG + SRCREG (flags)",
          copy_from=0x030, fields=dict(src=0x3D, dst=0x0B, alusrc=0x3E, aluop=0x00)),
    Patch(0x9DA, "XADD r,r: TMPB -> SRCREG + RNI",
          copy_from=0x030, fields=dict(src=0x0B, dst=0x3E, op=0)),
    Patch(0x9DB, "XADD r,r: SIGMA -> DSTREG in the RNI delay slot",
          copy_from=0x030, fields=dict(src=0x1E, dst=0x3D)),
    # XADD m,r: read for write (as ALU m,r), write the sum, and update SRC from
    # OPR_R only after the write has completed, as XCHG m,r does (an RNI delay
    # slot GPR write takes SIGMA, OPR_R, COUNTR or -1).
    Patch(0x9DC, "XADD m,r: flags backup + RD for write",
          copy_from=0x04A),
    Patch(0x9DD, "XADD m,r: DLY for the read",
          copy_from=0x030, fields=dict(sub=0)),
    Patch(0x9DE, "XADD m,r: ALU OPR_R + SRCREG (flags)",
          copy_from=0x030, fields=dict(src=0x2D, alusrc=0x3E, aluop=0x00)),
    Patch(0x9DF, "XADD m,r: SIGMA -> OPR_W + WR",
          copy_from=0x030, fields=dict(src=0x1E, dst=0x2D, bus=0x12)),
    Patch(0x9E0, "XADD m,r: RNI + DLY for the write",
          copy_from=0x030, fields=dict(op=0, sub=0)),
    Patch(0x9E1, "XADD m,r: OPR_R -> SRCREG + UNL in the RNI delay slot",
          copy_from=0x030, fields=dict(src=0x2D, dst=0x3E, sub=1)),
    # CMPXCHG r,r: compare the accumulator with DEST; equal stores SRC in
    # DEST, otherwise the accumulator takes DEST.
    Patch(0x9E2, "CMPXCHG r,r: CMPTST eAX_AL - DSTREG (flags)",
          copy_from=0x030, fields=dict(src=0x28, alusrc=0x3D, aluop=0x03)),
    Patch(0x9E3, "CMPXCHG r,r: JNcond (not equal) -> 9E7",
          copy_from=0x030, fields=dict(aluop=0x41, alusrc=0x03)),
    Patch(0x9E4, "CMPXCHG r,r: blank jump delay slot",
          copy_from=0x030),
    Patch(0x9E5, "CMPXCHG r,r equal: SRCREG -> DSTREG + RNI",
          copy_from=0x030, fields=dict(src=0x3E, dst=0x3D, op=0)),
    Patch(0x9E6, "CMPXCHG r,r equal: blank RNI delay slot",
          copy_from=0x030),
    Patch(0x9E7, "CMPXCHG r,r not equal: DSTREG -> eAX_AL + RNI",
          copy_from=0x030, fields=dict(src=0x3D, dst=0x28, op=0)),
    Patch(0x9E8, "CMPXCHG r,r not equal: blank RNI delay slot",
          copy_from=0x030),
    # CMPXCHG m,r always writes the destination: SRC when equal, the old
    # value otherwise (as the 486 does); the accumulator is updated only
    # after that write has completed.
    Patch(0x9E9, "CMPXCHG m,r: flags backup + RD for write",
          copy_from=0x04A),
    Patch(0x9EA, "CMPXCHG m,r: DLY for the read",
          copy_from=0x030, fields=dict(sub=0)),
    Patch(0x9EB, "CMPXCHG m,r: CMPTST eAX_AL - OPR_R (flags) + UNL (as ALU m,r 04C)",
          copy_from=0x030, fields=dict(src=0x28, alusrc=0x0F, aluop=0x03, sub=1)),
    Patch(0x9EC, "CMPXCHG m,r: SRCREG -> OPR_W, JNcond (not equal) -> 9F0",
          copy_from=0x030, fields=dict(src=0x3E, dst=0x2D, aluop=0x41, alusrc=0x03)),
    Patch(0x9ED, "CMPXCHG m,r: blank jump delay slot",
          copy_from=0x030),
    Patch(0x9EE, "CMPXCHG m,r equal: WR + RNI",
          copy_from=0x030, fields=dict(bus=0x12, op=0)),
    Patch(0x9EF, "CMPXCHG m,r equal: DLY for the write in the RNI delay slot",
          copy_from=0x030, fields=dict(sub=0)),
    Patch(0x9F0, "CMPXCHG m,r not equal: OPR_R -> OPR_W + WR",
          copy_from=0x030, fields=dict(src=0x2D, dst=0x2D, bus=0x12)),
    Patch(0x9F1, "CMPXCHG m,r not equal: RNI + DLY for the write",
          copy_from=0x030, fields=dict(op=0, sub=0)),
    Patch(0x9F2, "CMPXCHG m,r not equal: OPR_R -> eAX_AL in the RNI delay slot",
          copy_from=0x030, fields=dict(src=0x2D, dst=0x28)),
    # INVD/WBINVD (0F 08/09): CPL 0 only (as CLTS); the L1 caches are
    # write-through and coherent with every bus master, so there is nothing
    # to write back and discarding lines is not architecturally visible.
    Patch(0x9F3, "INVD/WBINVD: LJMPNP NO_PRIVILEGE (as CLTS)",
          copy_from=0x0DC),
    Patch(0x9F4, "INVD/WBINVD: RNI in the jump delay slot",
          copy_from=0x030, fields=dict(op=0)),
    Patch(0x9F5, "INVD/WBINVD: blank RNI delay slot",
          copy_from=0x030),
    # P2i Lab (p5, the Fast core, 2026-12-28): THE PENTIUM'S INSTRUCTIONS (the 486 core's decoder never comes here). A word that reads CR2 between C00 and CFF takes
    # the value that z486.sv prepared from the address, and JBUSY its condition; such a word stands at an odd address, a neutral one in front of it.
    # CMPXCHG8B asks for both halves' right to be written first: a fault leaves memory and registers as they were.
    Patch(0xC00, "p5: MOV r32,CR4: #GP(0) unless CPL 0", copy_from=0x0DC, fresh=True),
    Patch(0xC01, "p5: BITS32", copy_from=0x030, fields=dict(aluop=0x27), fresh=True),
    Patch(0xC02, "p5: CR4 is made ready", copy_from=0x030, fresh=True),
    Patch(0xC03, "p5: CR4 into SIGMA, RNI", copy_from=0x030, fields=dict(src=0x2B, aluop=0x14, op=0x00), fresh=True),
    Patch(0xC04, "p5: DSTREG <- SIGMA", copy_from=0x030, fields=dict(src=0x1E, dst=0x3D), fresh=True),
    Patch(0xC20, "p5: MOV CR4,r32: #GP(0) unless CPL 0", copy_from=0x0DC, fresh=True),
    Patch(0xC21, "p5: BITS32", copy_from=0x030, fields=dict(aluop=0x27), fresh=True),
    Patch(0xC22, "p5: the new value into SIGMA", copy_from=0x030, fields=dict(src=0x3E, aluop=0x14), fresh=True),
    Patch(0xC23, "p5: its reserved bits are looked at", copy_from=0x030, fresh=True),
    Patch(0xC24, "p5: a reserved bit is 1: -> C28", copy_from=0x030, fields=dict(aluop=0x4F, alusrc=0x03), fresh=True),
    Patch(0xC25, "p5: slot", copy_from=0x030, fresh=True),
    Patch(0xC26, "p5: CR4 <- SIGMA (z486.sv), RNI", copy_from=0x030, fields=dict(op=0x00), fresh=True),
    Patch(0xC27, "p5: slot", copy_from=0x030, fresh=True),
    Patch(0xC28, "p5: LJUMP 85D: #GP(0)", copy_from=0x366, fresh=True),
    Patch(0xC29, "p5: its slot: TMP_TR <- 0, PTGEN", copy_from=0x367, fresh=True),
    Patch(0xC40, "p5: WRMSR: #GP(0) unless CPL 0", copy_from=0x0DC, fresh=True),
    Patch(0xC41, "p5: BITS32", copy_from=0x030, fields=dict(aluop=0x27), fresh=True),
    Patch(0xC42, "p5: the condition is worked out", copy_from=0x030, fresh=True),
    Patch(0xC43, "p5: WRMSR refused: -> +A", copy_from=0x030, fields=dict(aluop=0x4F, alusrc=0x06), fresh=True),
    Patch(0xC44, "p5: slot", copy_from=0x030, fresh=True),
    Patch(0xC45, "p5: WRMSR: the unit takes EDX:EAX", copy_from=0x030, fresh=True),
    Patch(0xC46, "p5: RNI", copy_from=0x030, fields=dict(op=0x00), fresh=True),
    Patch(0xC47, "p5: slot", copy_from=0x030, fresh=True),
    Patch(0xC4A, "p5: LJUMP 85D: #GP(0)", copy_from=0x366, fresh=True),
    Patch(0xC4B, "p5: its slot: TMP_TR <- 0, PTGEN", copy_from=0x367, fresh=True),
    Patch(0xC50, "p5: RDTSC: nothing", copy_from=0x030, fresh=True),
    Patch(0xC51, "p5: BITS32", copy_from=0x030, fields=dict(aluop=0x27), fresh=True),
    Patch(0xC52, "p5: the condition is worked out", copy_from=0x030, fresh=True),
    Patch(0xC53, "p5: RDTSC refused: -> +A", copy_from=0x030, fields=dict(aluop=0x4F, alusrc=0x06), fresh=True),
    Patch(0xC54, "p5: slot", copy_from=0x030, fresh=True),
    Patch(0xC55, "p5: EAX <- low half", copy_from=0x030, fields=dict(src=0x2B, dst=0x00), fresh=True),
    Patch(0xC56, "p5: the high half is made ready", copy_from=0x030, fresh=True),
    Patch(0xC57, "p5: the high half into SIGMA, RNI", copy_from=0x030, fields=dict(src=0x2B, aluop=0x14, op=0x00), fresh=True),
    Patch(0xC58, "p5: EDX <- SIGMA", copy_from=0x030, fields=dict(src=0x1E, dst=0x02), fresh=True),
    Patch(0xC5A, "p5: LJUMP 85D: #GP(0)", copy_from=0x366, fresh=True),
    Patch(0xC5B, "p5: its slot: TMP_TR <- 0, PTGEN", copy_from=0x367, fresh=True),
    Patch(0xC60, "p5: RDMSR: #GP(0) unless CPL 0", copy_from=0x0DC, fresh=True),
    Patch(0xC61, "p5: BITS32", copy_from=0x030, fields=dict(aluop=0x27), fresh=True),
    Patch(0xC62, "p5: the condition is worked out", copy_from=0x030, fresh=True),
    Patch(0xC63, "p5: RDMSR refused: -> +A", copy_from=0x030, fields=dict(aluop=0x4F, alusrc=0x06), fresh=True),
    Patch(0xC64, "p5: slot", copy_from=0x030, fresh=True),
    Patch(0xC65, "p5: EAX <- low half", copy_from=0x030, fields=dict(src=0x2B, dst=0x00), fresh=True),
    Patch(0xC66, "p5: the high half is made ready", copy_from=0x030, fresh=True),
    Patch(0xC67, "p5: the high half into SIGMA, RNI", copy_from=0x030, fields=dict(src=0x2B, aluop=0x14, op=0x00), fresh=True),
    Patch(0xC68, "p5: EDX <- SIGMA", copy_from=0x030, fields=dict(src=0x1E, dst=0x02), fresh=True),
    Patch(0xC6A, "p5: LJUMP 85D: #GP(0)", copy_from=0x366, fresh=True),
    Patch(0xC6B, "p5: its slot: TMP_TR <- 0, PTGEN", copy_from=0x367, fresh=True),
    Patch(0xC70, "p5: CPUID: BITS32", copy_from=0x030, fields=dict(aluop=0x27), fresh=True),
    Patch(0xC71, "p5: EAX is looked at", copy_from=0x030, fresh=True),
    Patch(0xC72, "p5: EAX is looked at", copy_from=0x030, fresh=True),
    Patch(0xC73, "p5: EAX is looked at", copy_from=0x030, fresh=True),
    Patch(0xC74, "p5: EAX is looked at", copy_from=0x030, fresh=True),
    Patch(0xC76, "p5: the next value is made ready", copy_from=0x030, fresh=True),
    Patch(0xC78, "p5: the next value is made ready", copy_from=0x030, fresh=True),
    Patch(0xC7A, "p5: the next value is made ready", copy_from=0x030, fresh=True),
    Patch(0xC75, "p5: EAX", copy_from=0x030, fields=dict(src=0x2B, dst=0x00), fresh=True),
    Patch(0xC77, "p5: EBX", copy_from=0x030, fields=dict(src=0x2B, dst=0x03), fresh=True),
    Patch(0xC79, "p5: ECX", copy_from=0x030, fields=dict(src=0x2B, dst=0x01), fresh=True),
    Patch(0xC7B, "p5: the last value into SIGMA, RNI", copy_from=0x030, fields=dict(src=0x2B, aluop=0x14, op=0x00), fresh=True),
    Patch(0xC7C, "p5: EDX <- SIGMA", copy_from=0x030, fields=dict(src=0x1E, dst=0x02), fresh=True),
    Patch(0xC80, "p5: CMPXCHG8B: BITS32", copy_from=0x030, fields=dict(aluop=0x27), fresh=True),
    Patch(0xC81, "p5: the low half may be written? IND += 4", copy_from=0x030, fields=dict(bus=0x0B, alusrc=0x33), fresh=True),
    Patch(0xC82, "p5: the high half? IND -= 4", copy_from=0x030, fields=dict(bus=0x0B, alusrc=0x37), fresh=True),
    Patch(0xC83, "p5: read the low half", copy_from=0x030, fields=dict(bus=0x16), fresh=True),
    Patch(0xC84, "p5: DLY, IND += 4", copy_from=0x030, fields=dict(bus=0x1F, sub=0x00, alusrc=0x33), fresh=True),
    Patch(0xC85, "p5: TMPB <- low, read the high half", copy_from=0x030, fields=dict(src=0x2D, dst=0x0B, bus=0x16, sub=0x01), fresh=True),
    Patch(0xC86, "p5: EAX ^ low, DLY", copy_from=0x030, fields=dict(src=0x00, aluop=0x0A, alusrc=0x0B, sub=0x00), fresh=True),
    Patch(0xC87, "p5: TMPC <- high", copy_from=0x030, fields=dict(src=0x2D, dst=0x0C, sub=0x01), fresh=True),
    Patch(0xC88, "p5: TMPD <- SIGMA, IND -= 4", copy_from=0x030, fields=dict(src=0x1E, dst=0x0D, bus=0x1F, sub=0x00, alusrc=0x37), fresh=True),
    Patch(0xC89, "p5: EDX ^ high", copy_from=0x030, fields=dict(src=0x02, aluop=0x0A, alusrc=0x0C), fresh=True),
    Patch(0xC8A, "p5: any difference", copy_from=0x030, fields=dict(src=0x1E, aluop=0x09, alusrc=0x0D), fresh=True),
    Patch(0xC8B, "p5: it is looked at", copy_from=0x030, fresh=True),
    Patch(0xC8C, "p5: not the same: -> C94", copy_from=0x030, fields=dict(aluop=0x4F, alusrc=0x07), fresh=True),
    Patch(0xC8D, "p5: slot", copy_from=0x030, fresh=True),
    Patch(0xC8E, "p5: the same: OPR_W <- EBX", copy_from=0x030, fields=dict(src=0x03, dst=0x2D), fresh=True),
    Patch(0xC8F, "p5: write the low half", copy_from=0x030, fields=dict(bus=0x12), fresh=True),
    Patch(0xC90, "p5: DLY, IND += 4, OPR_W <- ECX", copy_from=0x030, fields=dict(src=0x01, dst=0x2D, bus=0x1F, sub=0x00, alusrc=0x33), fresh=True),
    Patch(0xC91, "p5: write the high half, ZF <- 1, RNI", copy_from=0x030, fields=dict(bus=0x12, aluop=0x29, op=0x00), fresh=True),
    Patch(0xC92, "p5: slot: DLY", copy_from=0x030, fields=dict(sub=0x00), fresh=True),
    Patch(0xC94, "p5: not the same: OPR_W <- the low half read", copy_from=0x030, fields=dict(src=0x0B, dst=0x2D), fresh=True),
    Patch(0xC95, "p5: write it back", copy_from=0x030, fields=dict(bus=0x12), fresh=True),
    Patch(0xC96, "p5: DLY, IND += 4, OPR_W <- the high half read", copy_from=0x030, fields=dict(src=0x0C, dst=0x2D, bus=0x1F, sub=0x00, alusrc=0x33), fresh=True),
    Patch(0xC97, "p5: write it back", copy_from=0x030, fields=dict(bus=0x12), fresh=True),
    Patch(0xC98, "p5: EAX <- low half, ZF <- 0", copy_from=0x030, fields=dict(src=0x0B, dst=0x00, aluop=0x28), fresh=True),
    Patch(0xC99, "p5: EDX <- high half, RNI", copy_from=0x030, fields=dict(src=0x0C, dst=0x02, op=0x00), fresh=True),
    Patch(0xC9A, "p5: slot: DLY", copy_from=0x030, fields=dict(sub=0x00), fresh=True),

    # 0F 01 /7 uses an address operand but performs no data transfer. The CPU
    # sidecar serializes this RNI word with the paging unit and invalidates the
    # addressed TLB entry; the following blank word is its architectural delay
    # slot.
    Patch(0x9C7, "INVLPG m extension: paging-owned single-page invalidate + RNI",
          fields=dict(dst=DEST_USTEP_INVLPG, op=0)),
    Patch(0x9C8, "INVLPG m extension: blank RNI delay slot",
          copy_from=0x030),

    # Opcode 90 is architecturally XCHG EAX,EAX, but does not need the shared
    # three-word XCHG r,EAX routine.  D1 redirects only that opcode to a blank
    # hardwired RNI word; 91-97 retain the original exchange path.
    Patch(0x9C9, "NOP extension: blank hardwired RNI word",
          copy_from=0x030, fields=dict(op=0)),
    Patch(0x9CA, "NOP extension: blank RNI delay slot",
          copy_from=0x030),

    # P2i Lab (lods1, 2026-12-29): the single string instructions without their idle words. The 386 waits for the read or for the store in a
    # word of its own (DLY) and moves the index register in the next one. That word can do both: it runs once the access has been accepted,
    # and an access that is refused (page, limit) suppresses it, so the index keeps its value, as POP and PUSH m do it (0A0, 084).
    # LODS 5 words -> 4 (a 486: 5 clocks, a Pentium 2), STOS 4 -> 3 (5; 3), MOVS 7 -> 6 (7; 4), SCAS 7 -> 5 (6; 4), CMPS 9 -> 8 (8; 5).
    Patch(0x25C, "LODS: after the read, eSI <- SIGMA, RNI", copy_from=0x25D, fields=dict(sub=0)),
    Patch(0x25D, "LODS: the accumulator in the delay slot", copy_from=0x25E),
    Patch(0x26F, "STOS: the store, RNI", fields=dict(op=0)),
    Patch(0x270, "STOS: eDI <- SIGMA in the delay slot, after the store", copy_from=0x271, fields=dict(sub=0)),
    Patch(0x215, "MOVS: after the store, eSI <- TMPB, RNI", copy_from=0x216, fields=dict(sub=0)),
    Patch(0x216, "MOVS: eDI <- SIGMA in the delay slot", copy_from=0x217),
    Patch(0x249, "SCAS: after the read, eDI <- SIGMA", copy_from=0x24A, fields=dict(sub=0)),
    Patch(0x24A, "SCAS: the compare with OPR_R, RNI", copy_from=0x24C, fields=dict(alusrc=ALUSRC_OPR_R)),
    Patch(0x24B, "SCAS: the delay slot", copy_from=0x24D),
    Patch(0x230, "CMPS: after the second read, eDI <- TMPB", copy_from=0x231, fields=dict(sub=0)),
    Patch(0x231, "CMPS: eSI <- SIGMA", copy_from=0x232),
    Patch(0x232, "CMPS: the compare, RNI", copy_from=0x233),
    Patch(0x233, "CMPS: the delay slot", copy_from=0x234),
    # P2i Lab (pushm, 2026-12-23): PUSH m without the word between the store and the end of the instruction, 5 clocks -> 4 (a 486: 4).
    # The 386 writes ESP with the store (083) and waits for the store's end in a word of its own (084 DLY, RNI). Here the store ends the
    # instruction and ESP is written in the delay slot, as PUSH r does it (086, 087): that slot runs when the store has been accepted, and a
    # store that is refused (page, limit) suppresses it, so ESP keeps its value. 085 is no longer used.
    Patch(0x083, "PUSH m: the store of the operand, RNI", fields=dict(dst=0x7F, src=0x3F, op=0)),
    Patch(0x084, "PUSH m: eSP <- SIGMA in the delay slot", copy_from=0x087),
    # P2i Lab: PUSHA/PUSHAD without the loop of 08D-08F (three words per register). The
    # set-up and the first store are the 386's; the other stores step IND themselves.
    Patch(0xA50, "PUSHA486: SIGMA = ESP - (width - 1)", copy_from=0x088),
    Patch(0xA51, "PUSHA486: IND = SIGMA - 1 (the lowest slot), SIGMA = the new SP", copy_from=0x089),
    Patch(0xA52, "PUSHA486: store eDI, COUNTR = 6", copy_from=0x08A),
    Patch(0xA53, "PUSHA486: IND += word size (and IND_DELTA)", copy_from=0x08B),
    Patch(0xA54, "PUSHA486: store eSI, COUNTR--, IND += IND_DELTA", copy_from=0x08C, fields=dict(bus=0x1E)),
    Patch(0xA55, "PUSHA486: store eBP, COUNTR--, IND += IND_DELTA", copy_from=0x08C, fields=dict(bus=0x1E)),
    Patch(0xA56, "PUSHA486: store the old eSP, COUNTR--, IND += IND_DELTA", copy_from=0x08C, fields=dict(bus=0x1E)),
    Patch(0xA57, "PUSHA486: store eBX, COUNTR--, IND += IND_DELTA", copy_from=0x08C, fields=dict(bus=0x1E)),
    Patch(0xA58, "PUSHA486: store eDX, COUNTR--, IND += IND_DELTA", copy_from=0x08C, fields=dict(bus=0x1E)),
    Patch(0xA59, "PUSHA486: store eCX, COUNTR--, IND += IND_DELTA", copy_from=0x08C, fields=dict(bus=0x1E)),
    Patch(0xA5A, "PUSHA486: store eAX + RNI", copy_from=0x08F),
    Patch(0xA5B, "PUSHA486: SIGMA -> eSP in the RNI delay slot", copy_from=0x090),
    # P2i Lab: POPA/POPAD without the loop of 092-094: one load per word, each word moving
    # the previous load into its register through IRF (which drops the slot of eSP).
    Patch(0xA60, "POPA486: COUNTR = 47h; load (eDI), IND += IND_DELTA",
          copy_from=0x091, fields=dict(dst=0x7F, bus=0x20)),
    Patch(0xA61, "POPA486: OPR_R -> eDI, COUNTR--; load (eSI)",
          copy_from=0x093, fields=dict(alusrc=0x3F, aluop=0x3F, bus=0x20)),
    Patch(0xA62, "POPA486: OPR_R -> eSI, COUNTR--; load (eBP)",
          copy_from=0x093, fields=dict(alusrc=0x3F, aluop=0x3F, bus=0x20)),
    Patch(0xA63, "POPA486: OPR_R -> eBP, COUNTR--; load (the slot of eSP)",
          copy_from=0x093, fields=dict(alusrc=0x3F, aluop=0x3F, bus=0x20)),
    Patch(0xA64, "POPA486: the slot of eSP is dropped, COUNTR--; load (eBX)",
          copy_from=0x093, fields=dict(alusrc=0x3F, aluop=0x3F, bus=0x20)),
    Patch(0xA65, "POPA486: OPR_R -> eBX, COUNTR--; load (eDX)",
          copy_from=0x093, fields=dict(alusrc=0x3F, aluop=0x3F, bus=0x20)),
    Patch(0xA66, "POPA486: OPR_R -> eDX, COUNTR--; load (eCX)",
          copy_from=0x093, fields=dict(alusrc=0x3F, aluop=0x3F, bus=0x20)),
    Patch(0xA67, "POPA486: OPR_R -> eCX, COUNTR--; load (eAX)",
          copy_from=0x093, fields=dict(alusrc=0x3F, aluop=0x3F, bus=0x20)),
    Patch(0xA68, "POPA486: RNI, DLY for the last load; IND (past the frame) -> eSP",
          copy_from=0x095, fields=dict(src=0x2E, dst=0x5C)),
    Patch(0xA69, "POPA486: OPR_R -> eAX (COUNTR = 40h) in the RNI delay slot", copy_from=0x096),

    # P2i Lab: CLI and STI restarted the prefetch at the next instruction (7EC IND = EIP, 7ED
    # PREF, 7EE DLY) before their flag operation: three cycles and a refill of the queue for
    # nothing the instruction needs (STI's one-instruction shadow is the decoder's boundary
    # action; POPF and IRET change IF without it). The words are shared with the end of a
    # task switch, so only the jump of CLI/STI changes: from 7F7 to 7EF.
    Patch(0x7F7, "CLI/STI: privilege test, then straight to the flag operation at 7EF",
          fields=dict(alusrc=0x37)),

    # P2i Lab: the real-mode far-transfer tail without its five idle words (LLIM, TMPB <-
    # IRF2 and SLIM rewrite the CS limit with itself, SPCR's mode ends with the
    # instruction, the delay slot was blank). 2F0-2F4 stay for the protected-mode routines.
    Patch(0x2EB, "real-mode far tail: CS base from the selector (SBRM), SIGMA = the selector",
          copy_from=0x2ED),
    Patch(0x2EC, "real-mode far tail: IND = the new IP", copy_from=0x2F0),
    Patch(0x2ED, "real-mode far tail: eIP, PREF", copy_from=0x2F1),
    # P2i Lab (fartail, 2026-12-23): in the 80386's order, PROTUN and then CS. A target beyond the segment's limit faults in the clock
    # behind 2ED (xferlim, z486.sv): 2EE still runs then, 2EF does not. With CS in 2EE the #GP(0) of a refused JMP, CALL or RET FAR of
    # real or virtual-8086 mode held the new CS beside the instruction's own IP (a real 80386's captures 66CA, 66CB: its own CS).
    Patch(0x2EE, "real-mode far tail: PROTUN <- 0, RNI", copy_from=0x2F2, fields=dict(op=0, sub=3)),
    Patch(0x2EF, "real-mode far tail: SIGMA -> CS, DLY, in the RNI delay slot", copy_from=0x2F3, fields=dict(op=7, sub=0)),
    Patch(0x2FA, "RETF (real mode): jump to the tail at 2EB, no LLIM",
          fields=dict(dst=0x7F, alusrc=0x30, bus=0x3F)),

    # P2i Lab: the real-mode / V86 IRET formed its EFLAGS mask 0001FFFFh from MASK16 in three
    # ALU words (80F PASS2, 810 ADD, 811 OR) and a move (812). The mask is now an ALU source
    # constant (ALUSRC_CONST_5FFFF): a DLY for the FLAGS read, the AND, the jump to the far
    # tail with FLAGS <- SIGMA in its delay slot. 814-815 are no longer reached.
    # P2i Lab, 28 November: the constant is 0005FFFFh, so that an IRETD loads AC (bit 18) as a
    # 486 does (the 386's 0001FFFFh dropped it); VM (bit 17) is still never loaded here.
    #
    # P2i Lab, 25 November: the PREF four words before the end, so that the target issues in
    # the RNI delay slot instead of two cycles after it (the queue refill is hidden). The jump
    # leaves for a private tail: CS comes from COUNTR (SIGMA carries the FLAGS image there).
    Patch(0x810, "IRET (real mode): DLY, the FLAGS read commits; jump to A91",
          copy_from=0x814, fields=dict(src=0x2A, alusrc=0x11)),
    Patch(0x811, "IRET (real mode): CS base from the selector (SBRM) in the delay slot",
          copy_from=0x2ED),
    Patch(0xA91, "IRET (real mode): IND = the new IP", copy_from=0x2F0),
    Patch(0xA92, "IRET (real mode): eIP, PREF", copy_from=0x2F1),
    Patch(0xA93, "IRET (real mode): SIGMA = OPR_R AND 0005FFFFh (AC kept)", copy_from=0x813,
          fields=dict(alusrc=0x0A)),
    Patch(0xA94, "IRET (real mode): FLAGS <- SIGMA", copy_from=0x815),
    Patch(0xA95, "IRET (real mode): CS <- COUNTR, RNI", copy_from=0x2F3, fields=dict(src=0x14)),
    Patch(0xA96, "IRET (real mode): PROTUN <- 0 in the RNI delay slot", copy_from=0x2F2),

    # P2i Lab, 26 November: INT n, INT 3 and INTO go to 8A0, not through 89F (ICESIG only,
    # inert without an in-circuit emulator).
    Patch(0x808, "INT n: LJUMP 8A0 (skip the inert 89F)", fields=dict(alusrc=0x20)),
    Patch(0x816, "INT 3: LJUMP 8A0 (skip the inert 89F)", fields=dict(alusrc=0x20)),
    Patch(0x829, "INTO: LJUMP 8A0 (skip the inert 89F)", fields=dict(alusrc=0x20)),
    # P2i Lab, 26 November: INT n in real mode and V86 mode, entered at A97 by the decode PLA
    # (scripts/gen_pla_group.py ENTRY_PATCHES): the IOPL test, then straight to the V86 split
    # (8A2) and to the real-mode IDT read (8A5).
    Patch(0xA97, "INT n (real / V86): JIO_OK +3 (-> A9B)", copy_from=0x7FD, fields=dict(alusrc=0x03)),
    Patch(0xA98, "INT n (real / V86): SIGMA = the vector (delay slot)", copy_from=0x809),
    Patch(0xA9B, "INT n (real / V86): LJMP86 8B0", copy_from=0x8A2),
    Patch(0xA9C, "INT n (real / V86): BITS32 (delay slot)", copy_from=0x8A1),
    Patch(0xA9D, "INT n (real mode): TMPB <- SIGMA, LDBSLU", copy_from=0x8A3),
    Patch(0xA9E, "INT n (real mode): LJUMP 8A5", copy_from=0x808, fields=dict(src=0x22, alusrc=0x25)),
    Patch(0xA9F, "INT n (real mode): SHIFT (delay slot)", copy_from=0x8A4),

    # P2i Lab, 27 November (study ip-1, the exact swint-3): a software INT n, INT 3 or INTO whose
    # gate check fails (8C1's TST_DES_INT_SW matches no term: gate DPL < CPL, as for every V86
    # INT n of Windows and EMM386 at IOPL 3 through their DPL-0 gates, or an IDT entry that is not
    # a gate) raises #GP(vector*8+2) through a private straight-line prologue instead of 8BD-8A3
    # and 8B0: no PTGEN 2Ah and no second pass of 865-867, no hops 860 / 880 / 8A0 / 8A2, no
    # conditional words whose conditions are false on this path. 8C0, the JMP 8BA reached only
    # from 8BF (8B6 JINTSW), becomes an LJUMP to AA0. AA0-AA2 are 8BA-8BC: 8C1's verdict acts at
    # AA1 with AA2 its delay slot, as at 8BB / 8BC, so usable gates are entered as before.
    # AA3-AB7 leave every register, flag and descriptor field as 8BD-8A3 + 8B0 do, the LAR (AAD)
    # right before the PTGEN 2Eh copy_stack_dpl (AAE) as 890 before 891, and jump to 8B1: 21
    # words instead of 43 (protected mode) or 45 (V86). The hardware path (8B9, 8BA-8BE, 865...)
    # is unchanged. Checked in simulation by z486.sv ("P2I V86INT").
    Patch(0x8C0, "software INT n, gate check failed: LJUMP AA0 (was JMP 8BA); 8C1 stays its delay slot",
          fields=dict(aluop=0x71, src=0x2A, alusrc=0x20)),
    Patch(0xAA0, "INT n #GP prologue P0 = 8BA: SHIFT TMPD",
          copy_from=0x8BA, fresh=True),
    Patch(0xAA1, "INT n #GP prologue P1 = 8BB: TMPH <- SIGMA (8C1's verdict acts here)",
          copy_from=0x8BB, fresh=True),
    Patch(0xAA2, "INT n #GP prologue P2 = 8BC: DES_CS, PTSAV7, SPTR (the verdict's delay slot)",
          copy_from=0x8BC, fresh=True),
    Patch(0xAA3, "INT n #GP prologue Q1: SIGMA = TMP_TR OR 2 (TMP_TR = vector * 8: 865's AND -4 is inert)",
          copy_from=0x865, fields=dict(aluop=0x09, alusrc=0x31), fresh=True),
    Patch(0xAA4, "INT n #GP prologue Q2: TMPE <- SIGMA (the error code), SCNTFF",
          copy_from=0x861, fields=dict(aluop=0x2C, alusrc=0x3F), fresh=True),
    Patch(0xAA5, "INT n #GP prologue Q3 = 87B: TMPB <- SIGMA, LDBSLU 16",
          copy_from=0x87B, fresh=True),
    Patch(0xAA6, "INT n #GP prologue Q4 = 87C: SHIFT TMPB (the error code << 16)",
          copy_from=0x87C, fresh=True),
    Patch(0xAA7, "INT n #GP prologue Q5 = 87D: TMPB <- SIGMA, SERRCF",
          copy_from=0x87D, fresh=True),
    Patch(0xAA8, "INT n #GP prologue Q6 = 87E: SIGMA = TMPF AND 0000FFFFh",
          copy_from=0x87E, fresh=True),
    Patch(0xAA9, "INT n #GP prologue Q7 = 87F: SIGMA = SIGMA OR TMPB",
          copy_from=0x87F, fresh=True),
    Patch(0xAAA, "INT n #GP prologue Q8 = 848: TMPF <- SIGMA, SIGMA = 13 (PASS2)",
          copy_from=0x848, fresh=True),
    Patch(0xAAB, "INT n #GP prologue Q9: TMPC <- SIGMA (13), SINTHW (877 without its BITS32)",
          copy_from=0x877, fields=dict(aluop=0x32), fresh=True),
    Patch(0xAAC, "INT n #GP prologue Q10: TMPD <- SIGMA (13) (893 without its JTSSAF)",
          copy_from=0x893, fields=dict(aluop=0x7F, alusrc=0x3F), fresh=True),
    Patch(0xAAD, "INT n #GP prologue Q11: DES_SS <- NEG1, LAR, DLY (890 without its JNFLGB)",
          copy_from=0x890, fields=dict(aluop=0x7F, alusrc=0x3F), fresh=True),
    Patch(0xAAE, "INT n #GP prologue Q12 = 891: PROTUN <- IRF2, PTGEN 2Eh (right after the LAR)",
          copy_from=0x891, fresh=True),
    Patch(0xAAF, "INT n #GP prologue Q13: EFLAGS <- FLAGSB, JTSSAF +4 (-> AB4, as 893 -> 89A)",
          copy_from=0x892, fields=dict(aluop=0x50, alusrc=0x04), fresh=True),
    Patch(0xAB0, "INT n #GP prologue Q14: SIGMA = 0 - FFFF0000h = 00010000h (RF); JTSSAF's delay slot",
          copy_from=0x865, fields=dict(src=0x38, alusrc=0x27, aluop=0x0E), fresh=True),
    Patch(0xAB1, "INT n #GP prologue Q15 = 897: TMPB <- SIGMA",
          copy_from=0x897, fresh=True),
    Patch(0xAB2, "INT n #GP prologue Q16 = 898: SIGMA = EFLAGS OR TMPB",
          copy_from=0x898, fresh=True),
    Patch(0xAB3, "INT n #GP prologue Q17 = 899: EFLAGS <- SIGMA, SIGMA = TMPD (13)",
          copy_from=0x899, fresh=True),
    Patch(0xAB4, "INT n #GP prologue Q18: EIP <- TMPeIP, CTSSAF (894 without its ICESIG)",
          copy_from=0x894, fields=dict(aluop=0x3A), fresh=True),
    Patch(0xAB5, "INT n #GP prologue Q19: ESP <- TMPeSP (89A without its JICEWT)",
          copy_from=0x89A, fields=dict(aluop=0x7F), fresh=True),
    Patch(0xAB6, "INT n #GP prologue Q20: LJUMP 8B1",
          copy_from=0x8A0, fields=dict(aluop=0x71, alusrc=0x31), fresh=True),
    Patch(0xAB7, "INT n #GP prologue Q21: TMPB <- TMPC (13), LDBSLU 3 (8B0's work, the delay slot)",
          copy_from=0x8B0, fields=dict(src=0x0C), fresh=True),

    # P2i Lab: CALL r/m (memory): the target is requested before the push. 07C reads it and
    # jumps to A70; its delay slot 07D is the 80386's word (IND = SS:ESP - size, SIGMA too,
    # with the DLY that commits the read: a pure DLY, IND_PLUS_ALU is no bus operation).
    # A70 latches the return address in OPR_W and restarts the prefetch at CS:OPR_R
    # (PREF_OPR, bus 3Bh: no IND <- target word); its free cycle lets the sidecar preread the
    # stack page, so the store posts in its own cycle. ESP and EIP are written after the
    # store, as before. A75-A76 are no longer used.
    Patch(0x07C, "CALL [m]: RD the target, jump to A70",
          fields=dict(src=0x29, alusrc=0x30, aluop=0x71)),
    Patch(0xA70, "CALL [m]: OPR_W <- EIP, PREF_OPR (restart at CS:target)",
          copy_from=0x07E, fields=dict(bus=0x3B)),
    Patch(0xA71, "CALL [m]: the store of the return address",
          copy_from=0x07E, fields=dict(dst=0x7F, src=0x3F)),
    Patch(0xA72, "CALL [m]: eSP <- SIGMA behind the DLY for the store (07F without its jump)",
          copy_from=0x07F, fields=dict(aluop=0x7F, alusrc=0x3F)),
    Patch(0xA73, "CALL [m]: eIP <- the target, RNI", copy_from=0x068, fields=dict(src=0x2D)),
    Patch(0xA74, "CALL [m]: the delay slot", copy_from=0x069),

    # P2i Lab: JMP r/m (memory): 06F reads the target and jumps to A78; its delay slot 070 is
    # the DLY that commits the read (070 without its JMP to the shared tail). A78 restarts
    # the prefetch at CS:OPR_R (PREF_OPR), A79 writes eIP with RNI, A7A is the delay slot.
    # 071 is no longer reached; 06B 06C 068 069 stay for their other callers.
    Patch(0x06F, "JMP [m]: RD the target, jump to A78",
          fields=dict(src=0x29, alusrc=0x38, aluop=0x71)),
    Patch(0x070, "JMP [m]: DLY (the read commits) in the delay slot",
          fields=dict(aluop=0x7F, alusrc=0x3F)),
    Patch(0xA78, "JMP [m]: PREF_OPR (restart at CS:target)", copy_from=0x7ED,
          fields=dict(bus=0x3B)),
    Patch(0xA79, "JMP [m]: eIP <- the target, RNI", copy_from=0x068, fields=dict(src=0x2D)),
    Patch(0xA7A, "JMP [m]: the delay slot", copy_from=0x069),

    # P2i Lab (loopnj, 2026-12-23): a LOOP, LOOPE or LOOPNE that does not jump wrote its own end into eIP, like a jump: with a 16-bit
    # operand size (66h in a 32-bit segment) an EIP above 64 KB lost its upper half. The manual gives it no EIP to write, and EIP holds
    # the next instruction's address since the issue. The words 05B and 05C, which it shared with the LOOP that jumps, are left out.
    # The former words are the 386's own: a 386 very probably does cut EIP there. That a 486 does not rests on its manual's pseudo-code and
    # on a later Intel processor; no 386 capture and no 486 measurement decides it. Real mode and virtual-8086 mode reach the case too: a
    # LOOP whose last byte lies at FFFFh went on at 0, and gives #GP(0) now (p2i_loopnjr, p2i_loopnjv).
    Patch(0x05D, "LOOP, no jump: IND = EIP, whole; JMP 071", fields=dict(dst=0x7F, alusrc=0x13)),
    Patch(0x05E, "LOOP, no jump: PREF; RNI", fields=dict(op=1)),
    Patch(0x071, "LOOP, no jump: eCX <- COUNTR in the RNI delay slot (05C)", copy_from=0x05C, fields=dict(op=7)),

    # P2i Lab: POP ES / POP DS in real mode, entered by the decoder when CR0.PE is clear:
    # 0A7-0AB without the jump to the protected-mode routine (0A8).
    Patch(0xA80, "POP sreg (real mode): eSP, RD_WORD", copy_from=0x0A7),
    Patch(0xA81, "POP sreg (real mode): SPTR, DLY", copy_from=0x0A9),
    Patch(0xA82, "POP sreg (real mode): SBRM, RNI", copy_from=0x0AA),
    Patch(0xA83, "POP sreg (real mode): SEGREG <- SIGMA in the delay slot", copy_from=0x0AB),
    # P2i Lab, 25 November: POP SS likewise (0A2-0A6 without the LJMPP at 0A3).
    Patch(0xA84, "POP SS (real mode): eSP, RD_WORD", copy_from=0x0A2),
    Patch(0xA85, "POP SS (real mode): SPTR, DLY", copy_from=0x0A4),
    Patch(0xA86, "POP SS (real mode): SBRM, RNI", copy_from=0x0A5),
    Patch(0xA87, "POP SS (real mode): SEGREG <- SIGMA in the delay slot", copy_from=0x0A6),

    # P2i Lab, 27 November: LDS / LES with a memory operand in real and V86 mode, entered by the
    # decoder when CR0.PE && !EFLAGS.VM is clear (decoder.sv instr_lxs_rm): 0BB-0C1 / 0C2-0C8
    # without the word of the selector read, which carried the jump to the protected-mode
    # routine (LJMPP 59F / 595, never taken in these modes; its 12-bit target fills the source
    # and ALU-source fields, so the offset capture TMPD <- OPR_R had a word of its own, 0BE /
    # 0C5). The copy reads the selector in the word that takes the offset (OPR_R committed by
    # the DLY before it; a bus word waits for any read in flight), the 386's POPA pattern
    # (091-093): 7 -> 6 words (a 486: 6 clocks). check_lxs_words guards the twelve words.
    Patch(0xB00, "LDS (real / V86): RD the offset", copy_from=0x0BB),
    Patch(0xB01, "LDS (real / V86): IND += operand size, DLY (the offset commits)",
          copy_from=0x0BC),
    Patch(0xB02, "LDS (real / V86): TMPD <- the offset, RD_WORD the selector",
          copy_from=0x0BE, fields=dict(bus=0x15)),
    Patch(0xB03, "LDS (real / V86): DLY (the selector commits)",
          copy_from=0x0BF),
    Patch(0xB04, "LDS (real / V86): DS <- the selector (SBRM), SIGMA = the offset, RNI",
          copy_from=0x0C0),
    Patch(0xB05, "LDS (real / V86): SRCREG <- SIGMA in the delay slot",
          copy_from=0x0C1),
    Patch(0xB08, "LES (real / V86): RD the offset", copy_from=0x0C2),
    Patch(0xB09, "LES (real / V86): IND += operand size, DLY (the offset commits)",
          copy_from=0x0C3),
    Patch(0xB0A, "LES (real / V86): TMPD <- the offset, RD_WORD the selector",
          copy_from=0x0C5, fields=dict(bus=0x15)),
    Patch(0xB0B, "LES (real / V86): DLY (the selector commits)",
          copy_from=0x0C6),
    Patch(0xB0C, "LES (real / V86): ES <- the selector (SBRM), SIGMA = the offset, RNI",
          copy_from=0x0C7),
    Patch(0xB0D, "LES (real / V86): SRCREG <- SIGMA in the delay slot",
          copy_from=0x0C8),

    # P2i Lab, 25 November: LD_DESCRIPTOR for the segment-register instructions with the
    # low-dword read and the protection test in one word (A8B): OPR_R still holds the high
    # dword there (the read commits at the next bus or DLY word), as at 5CD. 5C9-5D2 stay for
    # the gates, the task switches and the other loads (the far JMP, CALL and RETF / IRET call
    # LDD486 since 15 December, below).
    Patch(0xA88, "LDD486: IND = selector + 4", copy_from=0x5C9),
    Patch(0xA89, "LDD486: RD_D the high dword", copy_from=0x5CA),
    Patch(0xA8A, "LDD486: DLY, IND -= 4", copy_from=0x5CB),
    Patch(0xA8B, "LDD486: RD_D the low dword, PROTUN <- the high dword, PTOVRR",
          copy_from=0x5CD, fields=dict(bus=0x07, sub=3)),
    Patch(0xA8C, "LDD486: TMPB <- the high dword (before the verdict)", copy_from=0x5CE),
    Patch(0xA8D, "LDD486: the verdict word", copy_from=0x5CF),
    Patch(0xA8E, "LDD486: the carrying delay slot", copy_from=0x5D0),
    Patch(0xA8F, "LDD486: no redirect: #GP", copy_from=0x5D1),
    Patch(0xA90, "LDD486: its delay slot", copy_from=0x5D2),

    # P2i Lab, 26 November: IRET to V86 mode without the 657-65B loop: a copy of 63F-656 at
    # AC0-AD7, then one segment write per word (SS, DS, FS, GS, ES), RNI on the last,
    # CS <- SIGMA in the delay slot.
    Patch(0x67E, "IRET to V86: LJMP86 to the copy at AC0", fields=dict(src=0x2B, alusrc=0x00)),
    # P2i Lab (v86a, 2026-12-23): THE SAME IN 22 WORDS, 25 clocks less: the frame read with RD_STEP, one double word every other clock (each
    # read had its own word for the address), the constants made between the reads, and the access rights and the limit written into
    # the six segments at once (DEST_DES_ALL): in virtual mode they are the same for all. IRETD's own RD of the flags (AE8) leaves IND on
    # the image of ESP. The 80386's SPCR at 64F (its page cache) does nothing here.
    Patch(0xAC0, "IRET to V86: RD ESP, IND goes on; PROTUN for the test of 65h; the shift of the access rights", copy_from=0x20E,
          fields=dict(dst=0x15, src=0x3F, aluop=0x7B, alusrc=0x1C, bus=0x20, sub=3), fresh=True),
    Patch(0xAC1, "IRET to V86: SIGMA = 3 << 13", copy_from=0x643, fields=dict(bus=0x3F, sub=3), fresh=True),
    Patch(0xAC2, "IRET to V86: ESP, RD SS", copy_from=0x644,
          fields=dict(dst=0x04, bus=0x20, sub=1), fresh=True),
    Patch(0xAC3, "IRET to V86: SIGMA = E200h: present, level 3, data, writable", copy_from=0x645, fields=dict(bus=0x3F, sub=3), fresh=True),
    Patch(0xAC4, "IRET to V86: TMPB <- SS, RD ES", copy_from=0x644,
          fields=dict(bus=0x20, sub=1), fresh=True),
    Patch(0xAC5, "IRET to V86: TMPC <- E200h; SIGMA = FFFFh", copy_from=0x647,
          fields=dict(aluop=0x15, alusrc=0x36, bus=0x3F, sub=3), fresh=True),
    Patch(0xAC6, "IRET to V86: TMPD <- ES, RD DS", copy_from=0x646,
          fields=dict(bus=0x20, sub=1), fresh=True),
    Patch(0xAC7, "IRET to V86: MDTMP <- FFFFh, the limit", copy_from=0x641,
          fields=dict(aluop=0x7F, alusrc=0x3F, bus=0x3F, sub=3), fresh=True),
    Patch(0xAC8, "IRET to V86: TMPE <- DS, RD FS", copy_from=0x648,
          fields=dict(bus=0x20, sub=1), fresh=True),
    Patch(0xAC9, "IRET to V86: IP", copy_from=0x649, fields=dict(bus=0x3F, sub=3), fresh=True),
    Patch(0xACA, "IRET to V86: TMP_TR <- FS, RD GS", copy_from=0x64A,
          fields=dict(bus=0x20, sub=1), fresh=True),
    Patch(0xACB, "IRET to V86: IND = EIP, behind the last read (harmless if it faults)", copy_from=0x650, fresh=True),
    Patch(0xACC, "IRET to V86: the six segments: access rights", copy_from=0x657,
          fields=dict(dst=DEST_DES_ALL, aluop=0x6F, alusrc=0x2E), fresh=True),
    Patch(0xACD, "IRET to V86: the base of CS", copy_from=0x64D, fresh=True),
    Patch(0xACE, "IRET to V86: the six segments: limit", copy_from=0x65A,
          fields=dict(dst=DEST_DES_ALL, op=7), fresh=True),
    Patch(0xACF, "IRET to V86: PREF; SIGMA = CS", copy_from=0x651, fresh=True),
    Patch(0xAD0, "IRET to V86: FS", copy_from=0x652,
          fields=dict(aluop=0x7F, alusrc=0x3F, sub=3), fresh=True),
    Patch(0xAD1, "IRET to V86: DS", copy_from=0x653, fresh=True),
    Patch(0xAD2, "IRET to V86: SS", copy_from=0x654, fresh=True),
    Patch(0xAD3, "IRET to V86: ES", copy_from=0x655, fresh=True),
    Patch(0xAD4, "IRET to V86: GS, RNI", copy_from=0x656,
          fields=dict(op=0), fresh=True),
    Patch(0xAD5, "IRET to V86: CS in the RNI delay slot", copy_from=0x65B, fresh=True),
    # P2i Lab (vmtsk, a correction, both cores, 2026-12-24): A TASK SWITCH TO A VIRTUAL-8086 TASK. The 80386's loop (7A1-7A3) writes the access
    # rights and the limit of GS, FS, DS, SS and CS, named by COUNTR (65h to 61h), and the two words behind it those of ES. The number of CS
    # names no segment in this core (resolve_seg_target, as in the original text): CS kept the limit and the rights of the task before. With a
    # flat one a jump beyond FFFFh was not refused and the code ran on; with a small one good code met #GP(0). The two words behind the
    # loop now write all six, as in IRETD (v86a). Found by a random program (h_ey19k). Check "P2I V86SEG" (z486.sv).
    Patch(0x7A4, "task switch to V86: the six segments: access rights (vmtsk)", fields=dict(dst=DEST_DES_ALL)),
    Patch(0x7A5, "task switch to V86: the six segments: limit (vmtsk)", fields=dict(dst=DEST_DES_ALL)),
    # P2i Lab (v86a): FROM VIRTUAL MODE TO LEVEL 0. The 80386 empties the data segments (63B-63E) before it restarts the prefetch, where
    # the target's limit is tested: a gate whose offset lies beyond that limit raised #GP(0) with the four selectors already 0 in the
    # registers, thus in the frame of that fault. Here they are emptied together, behind the restart, as SS is.
    Patch(0x631, "to an inner level, from virtual mode: LJMP86 A23",
          fields=dict(src=0x28, alusrc=0x23)),
    Patch(0xA23, "from virtual mode: as 633", copy_from=0x633, fresh=True),
    Patch(0xA24, "from virtual mode: as 634", copy_from=0x634, fresh=True),
    Patch(0xA25, "from virtual mode: as 635, PREF", copy_from=0x635, fresh=True),
    Patch(0xA26, "from virtual mode: as 636", copy_from=0x636, fresh=True),
    Patch(0xA27, "from virtual mode: ES, DS, FS, GS emptied (63B-63E)", copy_from=0x63C,
          fields=dict(dst=DEST_DATASEGS), fresh=True),
    Patch(0xA28, "from virtual mode: as 637", copy_from=0x637, fresh=True),
    Patch(0xA29, "from virtual mode: as 638", copy_from=0x638, fresh=True),
    Patch(0xA2A, "from virtual mode: as 639, RNI", copy_from=0x639,
          fields=dict(aluop=ALUJMP_USTEP_FAULT_DONE), fresh=True),
    Patch(0xA2B, "from virtual mode: as 63A", copy_from=0x63A, fresh=True),
    Patch(0x581, "segment load: LCALL LDD486", fields=dict(src=0x2A, alusrc=0x08)),
    Patch(0x586, "segment load: LCALL LDD486", fields=dict(src=0x2A, alusrc=0x08)),
    Patch(0x58A, "segment load: LCALL LDD486", fields=dict(src=0x2A, alusrc=0x08)),
    Patch(0x58E, "segment load: LCALL LDD486", fields=dict(src=0x2A, alusrc=0x08)),
    Patch(0x596, "segment load: LCALL LDD486", fields=dict(src=0x2A, alusrc=0x08)),
    Patch(0x5A0, "segment load: LCALL LDD486", fields=dict(src=0x2A, alusrc=0x08)),
    # P2i Lab (selrd, 2026-12-22): a null selector loads its segment without a read (592: the GDT's entry 0 was read, for nothing, on the
    # paging unit's slow path; 6DD, LLDT, likewise): Intel's pseudo-code reads no descriptor there.
    Patch(0x592, "null selector: no read", fields=dict(bus=0x3F)),
    # P2i Lab (ltrwp, 2026-12-23): LTR loaded TR, then wrote the busy bit into the table (6C9-6CB): when that write was refused (a page
    # that level 0 may not write, CR0.WP = 1), TR held the new task all the same. The bit is written first now, in the descriptor's
    # own tail (protection.sv TST_DES_TSSLTR leaves for B2A), and TR, its descriptor and its selector, comes behind it.
    Patch(0xB2A, "LTR: TMPC <- SIGMA, IND += 4 (5D5)", copy_from=0x5D5, fresh=True),
    Patch(0xB2B, "LTR: SIGMA = the high dword, busy (6CA)", copy_from=0x6CA, fresh=True),
    Patch(0xB2C, "LTR: WR the busy bit (6CB)", copy_from=0x6CB, fields=dict(op=7), fresh=True),
    Patch(0xB2D, "LTR: LJUMP 5D7, the rest of the tail", copy_from=0x5D1, fields=dict(src=0x17, alusrc=0x17), fresh=True),
    Patch(0xB2E, "LTR: DLY", copy_from=0x458, fresh=True),
    Patch(0x6C8, "LTR: TR <- the selector, SDEL, RNI; CTSKS (tsksv, event_control.sv)", fields=dict(op=0, aluop=0x3B)),
    Patch(0x6C9, "LTR: its delay slot", fields=dict(dst=0x7F, src=0x3F, aluop=0x7F, alusrc=0x3F, bus=0x3F)),
    Patch(0x6DD, "LLDT, null selector: no read", fields=dict(bus=0x3F)),
    # P2i Lab (seg1, 2026-12-22): a segment register loaded in protected mode: MOV, POP, LDS, LES. The callers had their selector's
    # test in the delay slot of the LCALL, and LDD486 (A88-A8B) read the descriptor's high dword in a word of its own. Here each caller
    # is in line with the first words of LDD486 and its LCALL stands in the word of that read; it enters LDD486 at A8B, the read of
    # the low dword, which carries the descriptor's test. The verdict on the selector arrives in the LCALL's word, as it did in A89:
    # a null selector goes to 592, whose RETURN takes the address that the LCALL has just kept; a fault does not return. The entries
    # (gen_pla_group.py) are those of protected mode: the callers with a memory operand and POP lose their LJMPP, LDS and LES the word
    # of the selector's read, as their real-mode copies (B00-B0D). B60-B7F: the callers whose last word may be the delay slot of the
    # load's carrying word (z486.sv ldf_end).
    Patch(0xB60, "MOV sreg,r: the segment (SPTR), DLY", copy_from=0x580, fresh=True),
    Patch(0xB61, "MOV sreg,r: SLCTR <- the selector, its test", copy_from=0x582, fresh=True),
    Patch(0xB62, "MOV sreg,r: IND = selector + 4 (A88)", copy_from=0x5C9, fresh=True),
    Patch(0xB63, "MOV sreg,r: RD_D the high dword (A89), LCALL A8B", copy_from=0x581,
          fields=dict(aluop=0x70, src=0x2A, alusrc=0x0B, bus=0x07), fresh=True),
    Patch(0xB64, "MOV sreg,r: delay slot: DLY, IND -= 4 (A8A)", copy_from=0x5CB, fresh=True),
    Patch(0xB65, "MOV sreg,r: the selector, the limit, RNI", copy_from=0x583, fresh=True),
    Patch(0xB66, "MOV sreg,r: its delay slot", copy_from=0x584, fresh=True),
    Patch(0xB67, "MOV sreg,m: RD_WORD the selector", copy_from=0x00F,
          fields=dict(aluop=0x7F, src=0x3F, alusrc=0x3F), fresh=True),
    Patch(0xB68, "MOV sreg,m: the segment (SPTR), DLY", copy_from=0x010, fresh=True),
    Patch(0xB69, "MOV sreg,m: SLCTR <- the selector, its test", copy_from=0x58B,
          fields=dict(sub=0), fresh=True),
    Patch(0xB6A, "MOV sreg,m: IND = selector + 4 (A88)", copy_from=0x5C9, fresh=True),
    Patch(0xB6B, "MOV sreg,m: RD_D the high dword (A89), LCALL A8B", copy_from=0x581,
          fields=dict(aluop=0x70, src=0x2A, alusrc=0x0B, bus=0x07), fresh=True),
    Patch(0xB6C, "MOV sreg,m: delay slot: DLY, IND -= 4 (A8A)", copy_from=0x5CB, fresh=True),
    Patch(0xB6D, "MOV sreg,m: the selector, the limit, RNI", copy_from=0x583, fresh=True),
    Patch(0xB6E, "MOV sreg,m: its delay slot", copy_from=0x584, fresh=True),
    Patch(0xB6F, "POP sreg: eSP, RD_WORD the selector", copy_from=0x0A7, fresh=True),
    Patch(0xB70, "POP sreg: the segment (SPTR), DLY", copy_from=0x0A9, fresh=True),
    Patch(0xB71, "POP sreg: SLCTR <- the selector, its test", copy_from=0x58B,
          fields=dict(sub=0), fresh=True),
    Patch(0xB72, "POP sreg: IND = selector + 4 (A88)", copy_from=0x5C9, fresh=True),
    Patch(0xB73, "POP sreg: RD_D the high dword (A89), LCALL A8B", copy_from=0x581,
          fields=dict(aluop=0x70, src=0x2A, alusrc=0x0B, bus=0x07), fresh=True),
    Patch(0xB74, "POP sreg: delay slot: DLY, IND -= 4 (A8A)", copy_from=0x5CB, fresh=True),
    Patch(0xB75, "POP sreg: the selector, the limit, RNI", copy_from=0x583, fresh=True),
    Patch(0xB76, "POP sreg: its delay slot", copy_from=0x584, fresh=True),
    Patch(0xB80, "MOV SS,r: the segment (SPTR), DLY", copy_from=0x585, fresh=True),
    Patch(0xB81, "MOV SS,r: SLCTR <- the selector, its test", copy_from=0x587, fresh=True),
    Patch(0xB82, "MOV SS,r: IND = selector + 4 (A88)", copy_from=0x5C9, fresh=True),
    Patch(0xB83, "MOV SS,r: RD_D the high dword (A89), LCALL A8B", copy_from=0x581,
          fields=dict(aluop=0x70, src=0x2A, alusrc=0x0B, bus=0x07), fresh=True),
    Patch(0xB84, "MOV SS,r: delay slot: DLY, IND -= 4 (A8A)", copy_from=0x5CB, fresh=True),
    Patch(0xB85, "MOV SS,r: the selector, the limit, the end that holds the interrupts", copy_from=0x588, fresh=True),
    Patch(0xB86, "MOV SS,r: its delay slot", copy_from=0x589, fresh=True),
    Patch(0xB87, "MOV SS,m: RD_WORD the selector", copy_from=0x00B,
          fields=dict(aluop=0x7F, src=0x3F, alusrc=0x3F), fresh=True),
    Patch(0xB88, "MOV SS,m: the segment (SPTR), DLY", copy_from=0x00C, fresh=True),
    Patch(0xB89, "MOV SS,m: SLCTR <- the selector, its test", copy_from=0x58F,
          fields=dict(sub=0), fresh=True),
    Patch(0xB8A, "MOV SS,m: IND = selector + 4 (A88)", copy_from=0x5C9, fresh=True),
    Patch(0xB8B, "MOV SS,m: RD_D the high dword (A89), LCALL A8B", copy_from=0x581,
          fields=dict(aluop=0x70, src=0x2A, alusrc=0x0B, bus=0x07), fresh=True),
    Patch(0xB8C, "MOV SS,m: delay slot: DLY, IND -= 4 (A8A)", copy_from=0x5CB, fresh=True),
    Patch(0xB8D, "MOV SS,m: the selector, the limit, the end that holds the interrupts", copy_from=0x588, fresh=True),
    Patch(0xB8E, "MOV SS,m: its delay slot", copy_from=0x589, fresh=True),
    Patch(0xB8F, "POP SS: eSP, RD_WORD the selector", copy_from=0x0A2, fresh=True),
    Patch(0xB90, "POP SS: the segment (SPTR), DLY", copy_from=0x0A4, fresh=True),
    Patch(0xB91, "POP SS: SLCTR <- the selector, its test", copy_from=0x58F,
          fields=dict(sub=0), fresh=True),
    Patch(0xB92, "POP SS: IND = selector + 4 (A88)", copy_from=0x5C9, fresh=True),
    Patch(0xB93, "POP SS: RD_D the high dword (A89), LCALL A8B", copy_from=0x581,
          fields=dict(aluop=0x70, src=0x2A, alusrc=0x0B, bus=0x07), fresh=True),
    Patch(0xB94, "POP SS: delay slot: DLY, IND -= 4 (A8A)", copy_from=0x5CB, fresh=True),
    Patch(0xB95, "POP SS: the selector, the limit, the end that holds the interrupts", copy_from=0x588, fresh=True),
    Patch(0xB96, "POP SS: its delay slot", copy_from=0x589, fresh=True),
    Patch(0xB97, "LES: RD the offset", copy_from=0x0C2, fresh=True),
    Patch(0xB98, "LES: IND += operand size, DLY (the offset commits)", copy_from=0x0C3, fresh=True),
    Patch(0xB99, "LES: TMPD <- the offset, RD_WORD the selector", copy_from=0x0C5,
          fields=dict(bus=0x15), fresh=True),
    Patch(0xB9A, "LES: the segment (SPTR), DLY", copy_from=0x595, fresh=True),
    Patch(0xB9B, "LES: SLCTR <- the selector, its test", copy_from=0x597,
          fields=dict(sub=0), fresh=True),
    Patch(0xB9C, "LES: IND = selector + 4 (A88)", copy_from=0x5C9, fresh=True),
    Patch(0xB9D, "LES: RD_D the high dword (A89), LCALL A8B", copy_from=0x581,
          fields=dict(aluop=0x70, src=0x2A, alusrc=0x0B, bus=0x07), fresh=True),
    Patch(0xB9E, "LES: delay slot: DLY, IND -= 4 (A8A)", copy_from=0x5CB, fresh=True),
    Patch(0xB9F, "LES: ES <- the selector, the limit, RNI", copy_from=0x598, fresh=True),
    Patch(0xBA0, "LES: SRCREG <- the offset in the delay slot", copy_from=0x599, fresh=True),
    Patch(0xBA1, "LDS: RD the offset", copy_from=0x0BB, fresh=True),
    Patch(0xBA2, "LDS: IND += operand size, DLY (the offset commits)", copy_from=0x0BC, fresh=True),
    Patch(0xBA3, "LDS: TMPD <- the offset, RD_WORD the selector", copy_from=0x0BE,
          fields=dict(bus=0x15), fresh=True),
    Patch(0xBA4, "LDS: the segment (SPTR), DLY", copy_from=0x59F, fresh=True),
    Patch(0xBA5, "LDS: SLCTR <- the selector, its test", copy_from=0x5A1,
          fields=dict(sub=0), fresh=True),
    Patch(0xBA6, "LDS: IND = selector + 4 (A88)", copy_from=0x5C9, fresh=True),
    Patch(0xBA7, "LDS: RD_D the high dword (A89), LCALL A8B", copy_from=0x581,
          fields=dict(aluop=0x70, src=0x2A, alusrc=0x0B, bus=0x07), fresh=True),
    Patch(0xBA8, "LDS: delay slot: DLY, IND -= 4 (A8A)", copy_from=0x5CB, fresh=True),
    Patch(0xBA9, "LDS: DS <- the selector, the limit, RNI", copy_from=0x5A2, fresh=True),
    Patch(0xBAA, "LDS: SRCREG <- the offset in the delay slot", copy_from=0x5A3, fresh=True),
    # P2i Lab, 15 December: the CS load of a far JMP, CALL and RETF / IRET through LDD486 too
    # (one word less). A8B has subcode 11 where 5CD has 01 (UNL), which no predecode reads.
    # The return to an outer level (686) still enters 5C9's copy at 5CE.
    Patch(0x5AD, "far JMP: LCALL LDD486", fields=dict(src=0x2A, alusrc=0x08)),
    Patch(0x5E1, "far CALL: LCALL LDD486", fields=dict(src=0x2A, alusrc=0x08)),
    Patch(0x681, "far RETF / IRET: LCALL LDD486", fields=dict(src=0x2A, alusrc=0x08)),
    # P2i Lab (far1, 2026-12-23): THE FAR JMP, CALL, RETF AND IRET THAT STAY AT THEIR LEVEL, in protected mode, as the segment loads
    # above: in line with the first words of LDD486, and with the common tails 2F0-2F4. The order of what can fault is the
    # 80386's: the stack's reads, the selector, its descriptor, the pushes, the target against the new limit (xferlim: the word
    # behind PREF). Not taken over: SPCR (a stack mode that nothing reads), PAGER5 (likewise), PROTUN <- 0 at the end.
    # The word that carries the test of a call gate's own target returns here too, with the gate's offset in TMPG. A selector of
    # an outer level goes from its test to 686, which reads the selector in SLCTR now (RETF no longer has it in COUNTR).
    # The words that restart the prefetch are known by their address (z486.sv xl_pf_word: BC0-BFF, AF3).
    Patch(0xBC7, "JMP far: TMPG <- the offset, COUNTR <- the selector", copy_from=0x2D7, fresh=True),
    Patch(0xBC8, "JMP far: CS is the target (SPTR), the class of its test, DLY", copy_from=0x5AC, fresh=True),
    Patch(0xBC9, "JMP far: SLCTR <- the selector, its test", copy_from=0x5AE, fresh=True),
    Patch(0xBCA, "JMP far: IND = selector + 4 (A88)", copy_from=0x5C9, fresh=True),
    Patch(0xBCB, "JMP far: RD_D the high dword (A89), LCALL A8B", copy_from=0x581,
          fields=dict(aluop=0x70, src=0x2A, alusrc=0x0B, bus=0x07), fresh=True),
    Patch(0xBCC, "JMP far: delay slot: DLY, IND -= 4 (A8A)", copy_from=0x5CB, fresh=True),
    Patch(0xBCD, "JMP far: PROTUN <- the selector, the limit", copy_from=0x5E3, fresh=True),
    Patch(0xBCE, "JMP far: IND = the target; conforming code takes the CPL (5AF)", copy_from=0x2F0,
          fields=dict(aluop=0x6B, alusrc=0x2D), fresh=True),
    Patch(0xBCF, "JMP far: eIP <- the target, PREF", copy_from=0x2F1, fresh=True),
    Patch(0xBD0, "JMP far: nothing (a target beyond the limit faults here)", copy_from=0x20E,
          fields=dict(sub=3, src=0x38), fresh=True),
    Patch(0xBD1, "JMP far: CS <- the selector, RNI", copy_from=0x2F3,
          fields=dict(src=0x15), fresh=True),
    Patch(0xBD2, "JMP far: its delay slot: nothing", copy_from=0x20E,
          fields=dict(sub=3, src=0x38), fresh=True),
    Patch(0xBD3, "CALL far: TMPG <- the offset, COUNTR <- the selector", copy_from=0x2D7, fresh=True),
    Patch(0xBD4, "CALL far: CS is the target (SPTR), the class of its test, DLY", copy_from=0x5E0, fresh=True),
    Patch(0xBD5, "CALL far: SLCTR <- the selector, its test", copy_from=0x5E2, fresh=True),
    Patch(0xBD6, "CALL far: IND = selector + 4 (A88)", copy_from=0x5C9, fresh=True),
    Patch(0xBD7, "CALL far: RD_D the high dword (A89), LCALL A8B", copy_from=0x581,
          fields=dict(aluop=0x70, src=0x2A, alusrc=0x0B, bus=0x07), fresh=True),
    Patch(0xBD8, "CALL far: delay slot: DLY, IND -= 4 (A8A)", copy_from=0x5CB, fresh=True),
    Patch(0xBD9, "CALL far: PROTUN <- the selector, the limit", copy_from=0x5E3, fresh=True),
    Patch(0xBDA, "CALL far: IND = SIGMA = ESP - operand size, DLY", copy_from=0x5E5, fresh=True),
    Patch(0xBDB, "CALL far: push CS, IND goes on; conforming code takes the CPL (5E4)", copy_from=0x5E6,
          fields=dict(bus=0x1E, aluop=0x6B, alusrc=0x2D), fresh=True),
    Patch(0xBDC, "CALL far: push EIP", copy_from=0x5E8, fresh=True),
    Patch(0xBDD, "CALL far: IND = the target", copy_from=0x2F0, fresh=True),
    Patch(0xBDE, "CALL far: eIP <- the target, PREF", copy_from=0x2F1, fresh=True),
    Patch(0xBDF, "CALL far: SIGMA = the new ESP (a target beyond the limit faults here)", copy_from=0x5E9, fresh=True),
    Patch(0xBE0, "CALL far: CS <- the selector, RNI", copy_from=0x2F3,
          fields=dict(src=0x15), fresh=True),
    Patch(0xBE1, "CALL far: its delay slot: eSP <- SIGMA", copy_from=0x5EB,
          fields=dict(aluop=0x7F, alusrc=0x3F), fresh=True),
    Patch(0xBE2, "RETF: RD EIP, IND goes on; SIGMA = ESP behind CS; CS is the target", copy_from=0x2FC,
          fields=dict(dst=0x61, bus=0x20), fresh=True),
    Patch(0xBE3, "RETF: TMPG <- EIP, RD CS; the class of its test", copy_from=0x2FF,
          fields=dict(aluop=0x63, alusrc=0x18, bus=0x16), fresh=True),
    Patch(0xBE4, "RETF: eSP <- SIGMA; DLY: the selector's read", copy_from=0x680,
          fields=dict(sub=0), fresh=True),
    Patch(0xBE5, "RETF: SLCTR <- the selector, its test", copy_from=0x682,
          fields=dict(src=0x2D, sub=1), fresh=True),
    Patch(0xBE6, "RETF: IND = selector + 4 (A88)", copy_from=0x5C9, fresh=True),
    Patch(0xBE7, "RETF: RD_D the high dword (A89), LCALL A8B", copy_from=0x581,
          fields=dict(aluop=0x70, src=0x2A, alusrc=0x0B, bus=0x07), fresh=True),
    Patch(0xBE8, "RETF: delay slot: DLY, IND -= 4 (A8A)", copy_from=0x5CB, fresh=True),
    Patch(0xBE9, "RETF: PROTUN <- the selector, the limit", copy_from=0x5E3, fresh=True),
    Patch(0xBEA, "RETF: IND = the target", copy_from=0x2F0, fresh=True),
    Patch(0xBEB, "RETF: eIP <- the target, PREF", copy_from=0x2F1, fresh=True),
    Patch(0xBEC, "RETF: nothing (a target beyond the limit faults here)", copy_from=0x20E,
          fields=dict(sub=3, src=0x38), fresh=True),
    Patch(0xBED, "RETF: CS <- the selector, RNI", copy_from=0x2F3,
          fields=dict(src=0x15), fresh=True),
    Patch(0xBEE, "RETF: its delay slot: nothing", copy_from=0x20E,
          fields=dict(sub=3, src=0x38), fresh=True),
    Patch(0xBEF, "RETF n: RD EIP, IND goes on; SIGMA = ESP behind CS; CS is the target", copy_from=0x2FC,
          fields=dict(dst=0x61, bus=0x20), fresh=True),
    Patch(0xBF0, "RETF n: TMPG <- EIP, RD CS; the class of its test", copy_from=0x2FF,
          fields=dict(aluop=0x63, alusrc=0x18, bus=0x16), fresh=True),
    Patch(0xBF1, "RETF n: SIGMA += n", copy_from=0x2FE,
          fields=dict(bus=0x3F), fresh=True),
    Patch(0xBF2, "RETF n: eSP <- SIGMA; DLY: the selector's read", copy_from=0x680,
          fields=dict(sub=0), fresh=True),
    Patch(0xBF3, "RETF n: SLCTR <- the selector, its test", copy_from=0x682,
          fields=dict(src=0x2D, sub=1), fresh=True),
    Patch(0xBF4, "RETF n: IND = selector + 4 (A88)", copy_from=0x5C9, fresh=True),
    Patch(0xBF5, "RETF n: RD_D the high dword (A89), LCALL A8B", copy_from=0x581,
          fields=dict(aluop=0x70, src=0x2A, alusrc=0x0B, bus=0x07), fresh=True),
    Patch(0xBF6, "RETF n: delay slot: DLY, IND -= 4 (A8A)", copy_from=0x5CB, fresh=True),
    Patch(0xBF7, "RETF n: PROTUN <- the selector, the limit", copy_from=0x5E3, fresh=True),
    Patch(0xBF8, "RETF n: IND = the target", copy_from=0x2F0, fresh=True),
    Patch(0xBF9, "RETF n: eIP <- the target, PREF", copy_from=0x2F1, fresh=True),
    Patch(0xBFA, "RETF n: nothing (a target beyond the limit faults here)", copy_from=0x20E,
          fields=dict(sub=3, src=0x38), fresh=True),
    Patch(0xBFB, "RETF n: CS <- the selector, RNI", copy_from=0x2F3,
          fields=dict(src=0x15), fresh=True),
    Patch(0xBFC, "RETF n: its delay slot: nothing", copy_from=0x20E,
          fields=dict(sub=3, src=0x38), fresh=True),
    Patch(0xAE3, "IRET: NT set: AF7", copy_from=0x673,
          fields=dict(alusrc=0x13), fresh=True),
    Patch(0xAE4, "IRET: delay slot: CLRNMI", copy_from=0x674, fresh=True),
    Patch(0xAE5, "IRET: RD EIP, IND goes on; SIGMA = ESP behind CS; CS is the target", copy_from=0x675,
          fields=dict(dst=0x61, bus=0x20), fresh=True),
    Patch(0xAE6, "IRET: TMPG <- EIP, RD CS, IND goes on; the class of its test", copy_from=0x2FF,
          fields=dict(aluop=0x63, alusrc=0x18, bus=0x20), fresh=True),
    Patch(0xAE7, "IRET: SIGMA = ESP behind the flags", copy_from=0x675,
          fields=dict(bus=0x3F), fresh=True),
    Patch(0xAE8, "IRET: COUNTR <- the selector, RD the flags, IND goes on (v86a)", copy_from=0x67A, fields=dict(bus=0x20), fresh=True),
    Patch(0xAE9, "IRET: FLAGSB <- EFLAGS, for a fault behind; DLY: the flags' read", copy_from=0x679,
          fields=dict(bus=0x3F, sub=0), fresh=True),
    Patch(0xAEA, "IRET: FLAGS <- the new ones", copy_from=0x67C, fresh=True),
    Patch(0xAEB, "IRET: to virtual-8086 mode: AC0", copy_from=0x67E,
          fields=dict(src=0x2B, alusrc=0x00), fresh=True),
    Patch(0xAEC, "IRET: delay slot: eSP <- SIGMA", copy_from=0x680, fresh=True),
    Patch(0xAED, "IRET: SLCTR <- the selector, its test, DLY", copy_from=0x682, fresh=True),
    Patch(0xAEE, "IRET: IND = selector + 4 (A88)", copy_from=0x5C9, fresh=True),
    Patch(0xAEF, "IRET: RD_D the high dword (A89), LCALL A8B", copy_from=0x581,
          fields=dict(aluop=0x70, src=0x2A, alusrc=0x0B, bus=0x07), fresh=True),
    Patch(0xAF0, "IRET: delay slot: DLY, IND -= 4 (A8A)", copy_from=0x5CB, fresh=True),
    Patch(0xAF1, "IRET: PROTUN <- the selector, the limit", copy_from=0x5E3, fresh=True),
    Patch(0xAF2, "IRET: IND = the target", copy_from=0x2F0, fresh=True),
    Patch(0xAF3, "IRET: eIP <- the target, PREF", copy_from=0x2F1, fresh=True),
    Patch(0xAF4, "IRET: nothing (a target beyond the limit faults here)", copy_from=0x20E,
          fields=dict(sub=3, src=0x38), fresh=True),
    Patch(0xAF5, "IRET: CS <- the selector, RNI", copy_from=0x2F3,
          fields=dict(src=0x15), fresh=True),
    Patch(0xAF6, "IRET: its delay slot: nothing", copy_from=0x20E,
          fields=dict(sub=3, src=0x38), fresh=True),
    Patch(0xAF7, "IRET, NT set: LJUMP 65C, the return to another task", copy_from=0x808,
          fields=dict(src=0x19, alusrc=0x1C), fresh=True),
    Patch(0xAF8, "IRET, NT set: delay slot", copy_from=0x20E, fresh=True),
    # P2i Lab (loopcx, 2026-12-23, the Fast core): the #GP(0) of a LOOP on one word whose target lies beyond the limit (z486.sv, event_control.sv)
    # enters here, at 63F for a count in CX and at 65B for one in ECX: the count is given back, then the fault goes on. They are dead words (the
    # 80386's end of an IRET to virtual-8086 mode, 63F-65B, is AC0-AD5 here), and their addresses are 83F's and 85B's but for the three upper
    # bits. The delay slot of 65B is another routine's word: it writes TMPD and COUNTR, which are not needed yet.
    Patch(0x65B, "refused LOOP, ECX: LJUMP 641", copy_from=0x85B, fields=dict(src=0x19, alusrc=0x01)),
    Patch(0x63F, "refused LOOP, CX: JMP 642", copy_from=0x05B, fields=dict(dst=0x7F, src=0x3F, alusrc=0x02, sub=3)),
    Patch(0x640, "refused LOOP, CX: BITS16 (delay slot)", copy_from=0x8EC, fields=dict(aluop=0x25)),
    Patch(0x641, "refused LOOP, ECX: BITS32", copy_from=0x8EC),
    Patch(0x642, "refused LOOP: COUNTR = 1, IRF's number of (E)CX", copy_from=0x8EC, fields=dict(aluop=0x3E, alusrc=0x30)),
    Patch(0x643, "refused LOOP: SIGMA = ECX + 1", copy_from=0x882, fields=dict(src=0x01)),
    Patch(0x644, "refused LOOP: LJUMP 85B", copy_from=0x85B, fields=dict(alusrc=0x1B)),
    Patch(0x645, "refused LOOP: IRF <- SIGMA, a word or a double word (delay slot)", copy_from=0x2F3, fields=dict(dst=0x39, op=7)),
    # P2i Lab (far2, 2026-12-23): RETF AND IRET TO AN OUTER LEVEL, 49 words before: CS and SS loaded in line with LDD486, and the four
    # data segments, which the 80386 looks at one by one (16 words), looked at together: JSEGOK (event_control.sv) jumps when none of
    # them has to be emptied. The order is the real processors' (a later Intel, program h_ord): CS, the reads of ESP and SS, the
    # tests of SS, then only the target's limit: the prefetch starts early (68F), its fault waits for the verdict on SS (z486.sv
    # xl_out_r). The words 695-6A4 moved to 697-6A6, 6A8 and 6A9 to BFE and BFF (protection.sv TST_DES_RTOLOS).
    Patch(0x686, "return to an outer level: LCALL A8C, the end of LDD486",
          fields=dict(src=0x2A, alusrc=0x0C)),
    Patch(0x688, "outer level: TMPB <- the selector (SLCTR), the limit",
          fields=dict(src=0x13)),
    Patch(0x689, "outer level: IND = ESP; the shift that makes a DPL of an RPL", copy_from=0x68A,
          fields=dict(aluop=0x7B, alusrc=0x1C)),
    Patch(0x68A, "outer level: SIGMA = the new level as a DPL; RD the outer ESP", copy_from=0x68B),
    Patch(0x68B, "outer level: TMPH <- the selector, IND goes on", copy_from=0x68C,
          fields=dict(src=0x13)),
    Patch(0x68C, "outer level: CPL <- the new level; RD the outer SS", copy_from=0x68D),
    Patch(0x68D, "outer level: SIGMA = the outer ESP + n", copy_from=0x68E),
    Patch(0x68E, "outer level: IND = the target; the class of the test of SS", copy_from=0x68F,
          fields=dict(aluop=0x63, alusrc=0x19)),
    Patch(0x68F, "outer level: TMPD <- SIGMA, PREF (a limit fault waits for the verdict on SS)", copy_from=0x690),
    Patch(0x690, "outer level: SLCTR <- the selector of SS, its test", copy_from=0x693),
    Patch(0x691, "outer level: IND = selector + 4 (A88)", copy_from=0x5C9),
    Patch(0x692, "outer level: RD_D the high dword (A89), LCALL A8B; the descriptor to write is that of SS", copy_from=0x5CA,
          fields=dict(dst=0x62, aluop=0x70, src=0x2A, alusrc=0x0B)),
    Patch(0x693, "outer level: delay slot: DLY, IND -= 4 (A8A)", copy_from=0x5CB),
    Patch(0x695, "outer level: CS <- TMPH; no data segment to empty: 6A9", copy_from=0x6A5,
          fields=dict(aluop=0x5E, alusrc=0x13)),
    Patch(0x696, "outer level: eIP <- TMPG; RNI if 695 jumped", copy_from=0x6A6,
          fields=dict(op=1)),
    Patch(0x697, "outer level, the data segments (695)", copy_from=0x695),
    Patch(0x698, "outer level, the data segments (696)", copy_from=0x696),
    Patch(0x699, "outer level, the data segments: LCALL to the next one", copy_from=0x697,
          fields=dict(alusrc=0x1B)),
    Patch(0x69A, "outer level, the data segments (698)", copy_from=0x698),
    Patch(0x69B, "outer level, the data segments (699)", copy_from=0x699),
    Patch(0x69C, "outer level, the data segments (69A)", copy_from=0x69A),
    Patch(0x69D, "outer level, the data segments: LCALL to the next one", copy_from=0x69B,
          fields=dict(alusrc=0x1F)),
    Patch(0x69E, "outer level, the data segments (69C)", copy_from=0x69C),
    Patch(0x69F, "outer level, the data segments (69D)", copy_from=0x69D),
    Patch(0x6A0, "outer level, the data segments (69E)", copy_from=0x69E),
    Patch(0x6A1, "outer level, the data segments: LCALL to the next one", copy_from=0x69F,
          fields=dict(alusrc=0x23)),
    Patch(0x6A2, "outer level, the data segments (6A0)", copy_from=0x6A0),
    Patch(0x6A3, "outer level, the data segments (6A1)", copy_from=0x6A1),
    Patch(0x6A4, "outer level, the data segments (6A2)", copy_from=0x6A2),
    Patch(0x6A5, "outer level, the data segments: LCALL to the next one", copy_from=0x6A3,
          fields=dict(alusrc=0x27)),
    Patch(0x6A6, "outer level, the data segments (6A4)", copy_from=0x6A4),
    Patch(0x6A7, "outer level: SIGMA = the new ESP, RNI", copy_from=0x6A5,
          fields=dict(dst=0x7F, src=0x3F, op=0)),
    Patch(0x6A8, "outer level: its delay slot: eSP <- SIGMA", copy_from=0x6A7),
    Patch(0x6A9, "outer level, nothing to empty: eSP <- SIGMA", copy_from=0x6A7),
    # (retord) SS has passed, and the target lies beyond the code segment's limit (protection.sv TST_DES_RTOLSS, ret_beyond): SS's
    # descriptor is marked Accessed if it is not yet, as the real processor does, then #GP(0), the registers as they were.
    Patch(0xB78, "outer level, beyond the limit: SS's descriptor is Accessed: B7B", copy_from=0x5D3, fields=dict(aluop=0x20, alusrc=0x02), fresh=True),
    Patch(0xB79, "outer level, beyond the limit: IND += 4 (5D5)", copy_from=0x5D5, fresh=True),
    Patch(0xB7A, "outer level, beyond the limit: WR the access rights (5D6)", copy_from=0x5D6, fresh=True),
    Patch(0xB7B, "outer level, beyond the limit: LJUMP 85D, DLY", copy_from=0x366, fields=dict(sub=0), fresh=True),
    Patch(0xB7C, "outer level, beyond the limit: error code 0", copy_from=0x367, fresh=True),
    Patch(0xBFE, "a data segment is emptied: RETURN (was 6A8)", copy_from=0x6A8, fresh=True),
    Patch(0xBFF, "a data segment is emptied: selector 0, SDEH 0 (was 6A9)", copy_from=0x6A9, fresh=True),
    Patch(0x3D3, "JICEWT, never taken: no jump",
          fields=dict(aluop=0x7F, alusrc=0x3F)),
    Patch(0x83A, "JICEWT, never taken: no jump",
          fields=dict(aluop=0x7F, alusrc=0x3F)),
    Patch(0x86D, "JICEWT, never taken: no jump",
          fields=dict(aluop=0x7F, alusrc=0x3F)),
    Patch(0x8EA, "JICEWT, never taken: no jump",
          fields=dict(aluop=0x7F, alusrc=0x3F)),
    Patch(0x94F, "JICEWT, never taken: no jump",
          fields=dict(aluop=0x7F, alusrc=0x3F)),
    Patch(0x95A, "JICEWT, never taken: no jump",
          fields=dict(aluop=0x7F, alusrc=0x3F)),
    # ... and CALL and JMP through memory (FF /3, FF /5) name CS and the class of its test in their own words (nothing in real mode)
    # and enter those routines at the selector's test.
    Patch(0x2DB, "CALL far [m]: CS is the target", fields=dict(dst=0x61)),
    Patch(0x2DC, "CALL far [m]: the class of its test", fields=dict(aluop=0x67, alusrc=0x15)),
    Patch(0x2DD, "CALL far [m], protected mode: BD5", fields=dict(src=0x2F, alusrc=0x15)),
    Patch(0x2F6, "JMP far [m]: CS is the target", fields=dict(dst=0x61)),
    Patch(0x2F7, "JMP far [m]: the class of its test", fields=dict(aluop=0x67, alusrc=0x12)),
    Patch(0x2F8, "JMP far [m], protected mode: BC9", fields=dict(src=0x2F, alusrc=0x09)),

    # P2i Lab (io4, 2026-12-23): the I/O permission map, read for IN, OUT, INS and OUTS at a level above IOPL and in virtual-8086 mode. A double
    # word looked at the bits of the first three of its four ports: the 80386's own words make the mask as 2 * size - 1 (1, 3, 7). The
    # manuals of the 386 and of the 486 want all four bits clear, and later processors look at the four (ca_ioba, ca_iob); what an Intel486
    # does is not known. The mask is now "size" ones shifted out of FFFFFFFFh (1, 3, Fh), in the same words and clocks. All its bits lie in
    # the two bytes that are read. With a 286 TSS (2CD jumps) the mask itself, never 0, goes to the test at 2D3: refused, as before.
    Patch(0x2C2, "I/O map: TMPB <- the port; the shift by the size of the transfer", fields=dict(aluop=0x7B, alusrc=0x39)),
    Patch(0x2C4, "I/O map: SIGMA = a one for each port: 1, 3, Fh", fields=dict(src=0x3F, aluop=0x10, alusrc=0x38)),
    Patch(0x2CE, "I/O map: SIGMA = these ones", fields=dict(aluop=0x15)),
    # P2i Lab (tss16, 2026-12-23): the offset of the map's word in the TSS, base + port / 8, is cut to 16 bits in every mode. A base above DFFFh
    # (FFFFh is an old way to say "no map") then takes the permission from the start of the TSS and no limit refuses it. Intel says so of the
    # Intel486, whose TSS is a 16-bit segment (Architecture Compatibility, "Differences in I/O Map Base Addresses"), and asks for DFFFh at most
    # on every 80386 (C0 sheet); a Pentium refuses. 16-bit and virtual-8086 code did it already (segmentation_unit.sv, eff_offset), 32-bit code
    # did not (ca_iobb, ca_iob2). No clock more (one more when the map's word misses the TLB or the cache, its read starts one word later):
    # the AND that made port modulo 8 is not needed, the shift of a byte (LDBSLM) counts so by itself.
    Patch(0x2CA, "I/O map: SIGMA = the map's base + port / 8", fields=dict(aluop=0x0C, alusrc=0x0C)),
    Patch(0x2CB, "I/O map: SIGMA = its 16 low bits", fields=dict(dst=0x7F, aluop=0x08, alusrc=0x36, bus=0x3F, sub=3)),
    Patch(0x2CC, "I/O map: IND <- that offset; byte size for 2CF and 2D0", fields=dict(dst=0x69, src=0x1E, aluop=0x24, alusrc=0x3F, bus=0x25, sub=0)),
    Patch(0x2CD, "I/O map: read the word there; a 286 TSS has no map", fields=dict(bus=0x15)),
    Patch(0x2CF, "I/O map: the ones go up by port modulo 8", fields=dict(aluop=0x79, alusrc=0x0B)),
    # P2i Lab (tssdsc, 2026-12-23): a task switch by JMP or IRET ends the busy state of the task it leaves: 78E reads the high dword of its
    # descriptor, 790 clears bit 9, 791 writes it back. The 80386 does this with a word. Here the store behind a step of four writes four
    # bytes, and since selw (z486.sv, 2026-12-22) the read took two: the upper half came back as 0, bits 31:24 of the TSS's base with it. A
    # task whose TSS lies above 16 MB (Linux 2.0: C0000000h and up) was lost at its first switch. 78E now reads four bytes (crA_j5).
    Patch(0x78E, "TSS descriptor of the old task: read its high dword, 32 bits", fields=dict(bus=0x17)),
    # P2i Lab (tssldt, 2026-12-23): the first store of the outgoing state into a 286 TSS, DS at 28h, wrote four bytes: the last step of IND was
    # still the 4 of 74B, and a store of a selector is as wide as that step. The LDT's selector behind it (2Ah), a static field, became 0:
    # a 286 task left by JMP, CALL, INT or IRETD had no LDT the next time. The address is now made as 29h - 1, a step of one: two bytes (crA_j5).
    Patch(0x72D, "leave a 286 task: IND <- 29h - 1, STSKS", fields=dict(src=0x14, alusrc=0x34, bus=0x26)),
    # P2i Lab (cr3sw, 2026-12-23): a task switch loads CR3 when paging is on and the new value is another one. The difference went to COUNTR
    # and 792 (JCNTZ) tested it, but that test sees 16 bits when the instruction's address size is 16: from 16-bit code, from virtual-8086
    # code (INT, a fault or an interrupt through a task gate) or with a 67h prefix, a CR3 that differed by a multiple of 64 KB was not
    # loaded, and the new task ran with the old one's pages (crA_j4). The difference is now tested by a carry, all its 32 bits: 782 adds
    # FFFFFFFFh (paging on) or 0, 784 jumps when there is no carry, else 786 sets COUNTR, which 778 has cleared, to 1. So that the carry has
    # its place the word with the T bit is read first. The same number of words; one clock less when CR3 stays, one more for a 286 TSS.
    Patch(0x779, "load a task: a 286 TSS goes on at 783", fields=dict(alusrc=0x09)),
    Patch(0x77C, "load a task: IND <- the word with the T bit (780)", copy_from=0x780),
    Patch(0x77D, "load a task: TMPC <- the new CR3; read the T bit", copy_from=0x77F, fields=dict(aluop=0x7F, alusrc=0x3F, bus=0x15)),
    Patch(0x77E, "load a task: IND <- CR3 (77D), behind the read", copy_from=0x77D, fields=dict(sub=0)),
    Patch(0x77F, "load a task: SIGMA = the T bit (783)", copy_from=0x783),
    Patch(0x780, "load a task: TMPE <- the T bit (784)", copy_from=0x784),
    Patch(0x781, "load a task: SIGMA = the old CR3 - the new one", fields=dict(dst=0x7F, src=0x2E, aluop=0x0E, alusrc=0x0C, bus=0x3F, sub=3)),
    Patch(0x782, "load a task: carry = paging is on and they differ", fields=dict(dst=0x7F, src=0x1E, aluop=0x0C, alusrc=0x0B, bus=0x3F, sub=3)),
    Patch(0x783, "load a task: TMPeSP <- ESP (785)", copy_from=0x785),
    Patch(0x784, "load a task: no carry: 787", fields=dict(dst=0x7F, src=0x3F, aluop=0x5D, alusrc=0x02, bus=0x3F, sub=3)),
    Patch(0x785, "load a task: delay slot: TMPeIP <- EIP; FLGSBA (786)", copy_from=0x786),
    Patch(0x786, "load a task: COUNTR = 1: 792 loads CR3", fields=dict(dst=0x7F, src=0x3F, aluop=0x3E, alusrc=0x30, bus=0x3F, sub=3)),
    # 792 asks "not 1" instead of "0" (COUNTR is 0 or 1 there): with a breakpoint armed MOVS forces the condition "0" (movsbp, event_control.sv),
    # so a fault or a debug exception of MOVS that went through a task gate kept the old task's CR3 (p2i_tskmovs).
    Patch(0x792, "load a task: COUNTR is not 1: CR3 stays", fields=dict(aluop=0x49)),
    # P2i Lab (tsknul, 2026-12-23): a new TSS with a null selector (LDT, DS, ES, FS, GS). 7E5 and 7E6 are the 386's locked way to give a refused
    # descriptor back as it was read. Since selrd (protection.sv, 2026-12-22) a refused selector's descriptor is not read, and 7E6 stored what
    # an older read had left over bytes 4 to 7 of the GDT's entry 0, where programs may keep data (p2i_tsknul, p2i_tsknul2). Nothing is stored now:
    # the descriptor of a refused selector has not changed.
    Patch(0x7E6, "load a task: a selector is refused: its descriptor is not written", fields=dict(bus=0x3F, sub=3)),

    # D8 m32 arithmetic and D9 /0 FLD use a paging-owned demand read and post
    # the completed operand directly to the integrated x87. Dynamic CR0/x87
    # eligibility falls back to the original 4D7 routine.
    Patch(0x9C5, "x87 m32 direct-load overlay: wait for fault-checked operand",
          copy_from=0x20E),
    Patch(0x9C6, "x87 m32 direct-load overlay: retire after x87 queue accepts operand",
          copy_from=0x20F),

    # P2i Lab: DC m64 arithmetic and DD /0 FLD m64 read their two double words through
    # the same demand read, one after the other, then post the command with the 64 bits.
    # 9F7 does nothing: it is the delay slot of a fallback to 4DB, which needs IND = EA.
    Patch(0x9F6, "x87 m64 direct-load overlay: wait for the low double word",
          copy_from=0x20E),
    Patch(0x9F7, "x87 m64 direct-load overlay: fallback delay slot",
          copy_from=0x20E),
    Patch(0x9F8, "x87 m64 direct-load overlay: IND += 4",
          copy_from=0x4D9, fields=dict(alusrc=0x33, src=0x3F, dst=0x7F, aluop=0x7F)),
    Patch(0x9F9, "x87 m64 direct-load overlay: wait for the high double word, post both",
          copy_from=0x030, fields=dict(dst=DEST_USTEP_X87_LOAD2, sub=0)),
    Patch(0x9FA, "x87 m64 direct-load overlay: retire",
          copy_from=0x20F),
    Patch(0x9FB, "x87 m64 direct-load overlay: RNI delay slot",
          copy_from=0x20E),

    # P2i Lab: FST/FSTP m64 (540). As the m32 store overlay, twice: both halves of the
    # destination are checked for writing before the command (FSTP pops), then each double
    # word is read from the x87 into OPR_R and written. A01 does nothing (fallback delay slot).
    # (P2i Lab, fist64, 2026-12-11: FISTP m64, DF /7, enters 540 too and takes this overlay)
    Patch(0xA00, "x87 m64 store overlay: fallback point, 32-bit operand size",
          copy_from=0x20E, fields=dict(aluop=0x27)),
    Patch(0xA01, "x87 m64 store overlay: fallback delay slot",
          copy_from=0x20E),
    # (P2i Lab, st8, 2026-12-16: nine words instead of thirteen: the two checks and the low write move IND themselves)
    Patch(0xA02, "x87 m64 store overlay: check the low double word for writing, IND += 4",
          copy_from=0x030, fields=dict(bus=0x0B, alusrc=0x33)),
    Patch(0xA03, "x87 m64 store overlay: check the high double word for writing, IND -= 4",
          copy_from=0x030, fields=dict(bus=0x0B, alusrc=0x37)),
    Patch(0xA04, "x87 m64 store overlay: command and low double word into OPR_R",
          copy_from=0x030, fields=dict(dst=DEST_USTEP_X87_STORE, sub=0)),
    Patch(0xA05, "x87 m64 store overlay: write the low double word, IND += 4",
          copy_from=0x0AE, fields=dict(bus=0x1B, alusrc=0x33)),
    Patch(0xA06, "x87 m64 store overlay: wait for the write, high double word into OPR_R",
          copy_from=0x030, fields=dict(dst=DEST_USTEP_X87_STORE2, sub=0)),
    Patch(0xA07, "x87 m64 store overlay: write the high double word and retire",
          copy_from=0x0AE, fields=dict(op=0)),
    Patch(0xA08, "x87 m64 store overlay: RNI delay slot waits for the write",
          copy_from=0x047),
    # P2i Lab (st8, the Fast core, 2026-12-16): the m64 store overlay in four words, for the 32-bit operand size, entered by
    # decoder.sv instr_x87st8 in the Fast core only (OVERLAY_ALIASES: B40 is A00 for the recipe functions, under
    # P2I_CORE_FAST). B40 checks the destination for writing and is the fallback point; B41 is the store word (the command's
    # go-ahead and its first double word), writes that double word and moves IND; B42 writes the second one and retires; B43 is
    # the RNI delay slot, which waits for that write. When the eight bytes are not in one page or not all inside the segment's
    # limit (z486.sv st8_fit, known at the end of B40), B41 writes nothing and redirects to A03 (IND already at the high double
    # word), B42 being that jump's delay slot, void too. A fallback redirects from B40 to B44, B41 being its delay slot
    # (void, but it moves IND): B44 moves IND back, and goes to the routine 540. 11 -> 5 cycles.
    Patch(0xB40, "x87 m64 store overlay, four words (Fast): fallback point, check the destination for writing",
          copy_from=0x030, fields=dict(bus=0x0A), fresh=True),
    Patch(0xB41, "x87 m64 store overlay, four words (Fast): command and low double word, write it, IND += 4",
          copy_from=0x0AE, fields=dict(bus=0x1B, alusrc=0x33, dst=DEST_USTEP_X87_STORE), fresh=True),
    Patch(0xB42, "x87 m64 store overlay, four words (Fast): write the high double word and retire",
          copy_from=0x0AE, fields=dict(op=0, dst=DEST_USTEP_X87_STORE2), fresh=True),
    Patch(0xB43, "x87 m64 store overlay, four words (Fast): RNI delay slot waits for the write",
          copy_from=0x047, fresh=True),
    Patch(0xB44, "x87 m64 store overlay, four words (Fast), fallback: IND -= 4",
          copy_from=0x4D9, fields=dict(alusrc=0x37, src=0x3F, dst=0x7F, aluop=0x7F), fresh=True),
    Patch(0xB45, "x87 m64 store overlay, four words (Fast), fallback: LJUMP 540",
          copy_from=0x808, fields=dict(src=0x15, alusrc=0x00), fresh=True),
    Patch(0xB46, "x87 m64 store overlay, four words (Fast), fallback: delay slot",
          copy_from=0x20E, fresh=True),

    # P2i Lab (x80, the Fast core, 2026-12-29): FSTP m80 in five words, for the 32-bit operand size, entered by decoder.sv (als_st10) in the Fast core
    # only (OVERLAY_ALIASES: D40 is A30 for the recipe functions): B40's words with a third unit. D40's check stands for the ten bytes when they are in one
    # page and inside the segment's limit (z486.sv st10_fit); else D41 writes nothing and redirects to D48 (D42 being its delay slot, void too; both move
    # IND), which goes to A32, the three checks of the overlay A30. A fallback redirects from D40 to D45, D41 being its delay slot.
    Patch(0xD40, "x87 m80 store overlay, five words (Fast): fallback point, check the destination for writing",
          copy_from=0x030, fields=dict(bus=0x0A), fresh=True),
    Patch(0xD41, "x87 m80 store overlay, five words (Fast): command and low double word, write it, IND += 4",
          copy_from=0x0AE, fields=dict(bus=0x1B, alusrc=0x33, dst=DEST_USTEP_X87_STORE), fresh=True),
    Patch(0xD42, "x87 m80 store overlay, five words (Fast): write the high double word, IND += 4",
          copy_from=0x0AE, fields=dict(bus=0x1B, alusrc=0x33, dst=DEST_USTEP_X87_STORE2), fresh=True),
    # (the last stride of IND is 4: microsequencer.sv makes this `wr W` a word, as the routine's own 57B)
    Patch(0xD43, "x87 m80 store overlay, five words (Fast): write the last word and retire",
          copy_from=0x57B, fields=dict(dst=DEST_USTEP_X87_STORE2), fresh=True),
    Patch(0xD44, "x87 m80 store overlay, five words (Fast): RNI delay slot waits for the write",
          copy_from=0x047, fresh=True),
    Patch(0xD45, "x87 m80 store overlay, five words (Fast), fallback: IND -= 4",
          copy_from=0x4D9, fields=dict(alusrc=0x37, src=0x3F, dst=0x7F, aluop=0x7F), fresh=True),
    Patch(0xD46, "x87 m80 store overlay, five words (Fast), fallback: LJUMP 538",
          copy_from=0x808, fields=dict(src=0x14, alusrc=0x38), fresh=True),
    Patch(0xD47, "x87 m80 store overlay, five words (Fast), fallback: delay slot",
          copy_from=0x20E, fresh=True),
    Patch(0xD48, "x87 m80 store overlay, five words (Fast), not in one page or near the limit: IND -= 4",
          copy_from=0x4D9, fields=dict(alusrc=0x37, src=0x3F, dst=0x7F, aluop=0x7F), fresh=True),
    Patch(0xD49, "x87 m80 store overlay, five words (Fast), the same: IND -= 4",
          copy_from=0x4D9, fields=dict(alusrc=0x37, src=0x3F, dst=0x7F, aluop=0x7F), fresh=True),
    Patch(0xD4A, "x87 m80 store overlay, five words (Fast), the same: LJUMP A32",
          copy_from=0x808, fields=dict(src=0x28, alusrc=0x32), fresh=True),
    Patch(0xD4B, "x87 m80 store overlay, five words (Fast), the same: delay slot",
          copy_from=0x20E, fresh=True),

    # P2i Lab (scd, the Fast core, 2026-12-16): REP SCAS's short loop, two clocks a double word of elements. The routine's
    # own loop (23A-23F, above) compares one element in six words. Its jump (23E) goes to B58 instead of 23A when
    # z486.sv finds that the next elements begin a double word, with room in their page and segment (scd_enter). B58 and
    # B5A read a double word each (RD_SCD) and compute TMPC + 4; the word after a read compares the one before it, whose
    # data is then in OPR_R; B59 waits for the read and decides on that compare: TMPC and COUNTR go on by a double word and
    # the loop with them, or both go to the element that ends the scan and the routine takes over at 23D, which writes
    # EDI (its DECNTR does nothing then) before ECX and the next element, compared by the routine itself.
    Patch(0xB58, "REP SCAS short loop (Fast): read the first double word, SIGMA = TMPC + 4",
          copy_from=0x202, fields=dict(bus=0x29, sub=3, dst=0x7F, alusrc=0x33), fresh=True),
    Patch(0xB59, "REP SCAS short loop (Fast), loop: the double word's data; go on (TMPC <- SIGMA, COUNTR less its elements) "
                 "or back to 23D", copy_from=0x23E, fields=dict(bus=0x2A), fresh=True),
    Patch(0xB5A, "REP SCAS short loop (Fast), loop: read the next double word, SIGMA = TMPC + 4, compare the one before it",
          copy_from=0x202, fields=dict(bus=0x29, sub=3, dst=0x7F, alusrc=0x33), fresh=True),

    # P2i Lab (loop1, the Fast core, 2026-12-16): LOOP (057) and JCXZ / JECXZ (051) on one word, a hardwired branch uStep
    # like a Jcc's, entered by decoder.sv instr_loop1 in the Fast core only (the same sizes of operand and address, no REP).
    # B5B writes the count register less one through the ALU (no flag: ADD), B5D only names it as its source (the check
    # P2I LOOP1 reads it); the blank words behind them (B5C, B5E) are the RNI delay slots.
    Patch(0xB5B, "LOOP on one word (Fast): (E)CX <- (E)CX - 1, RNI; the branch is the hardwired uStep's",
          copy_from=0x021, fields=dict(aluop=0x0C, alusrc=0x34, dst=DEST_USTEP_ALU, bus=0x3F, sub=3, op=0), fresh=True),
    Patch(0xB5D, "JCXZ / JECXZ on one word (Fast): RNI", copy_from=0x021,
          fields=dict(aluop=0x7F, alusrc=0x3F, dst=0x7F, bus=0x3F, sub=3, op=0), fresh=True),
    # P2i Lab (flg1, the Fast core, 2026-12-30): CLC, STC and CMC in one word (decoder.sv instr_flg1); D3F, blank, is the RNI delay slot
    Patch(0xD3E, "CLC, STC, CMC on one word (Fast): the flag operation, RNI", copy_from=0x7EF,
          fields=dict(aluop=0x13, src=0x3F, dst=0x7F, alusrc=0x3F, bus=0x3F, sub=3, op=0), fresh=True),

    # P2i Lab (fmv, the Fast core, 2026-12-16): REP MOVS's short loop, two clocks a double word. The routine's own loop
    # (201-204) moves one element in four words. Its write (203) goes on at B48 instead of 201 when z486.sv finds that the
    # next double words of both sides are aligned, in their pages and inside their segments (fmv_enter); the elements may
    # be bytes or words: they go by double words. B49 reads the first double word; the loop B4B / B4C reads the next one
    # and, in that read's resolve cycle, writes the one before it; B4D / B4E write the last one and go back to 201, or to
    # 205 when nothing is left or an interrupt waits, with the registers the routine expects there (TMPB and TMPC the next
    # source and destination, COUNTR the elements left, SIGMA = TMPB + INCREM). The bus codes 21-23 do what the words'
    # fields have no room for: TMPB and TMPC <- SIGMA, COUNTR, and the jumps (z486_pkg.sv BUSOP_RD_FMV).
    Patch(0xB48, "REP MOVS short loop (Fast): IND <- the source, SIGMA = TMPB + 4",
          copy_from=0x204, fields=dict(alusrc=0x33), fresh=True),
    Patch(0xB49, "REP MOVS short loop (Fast): read the first double word, TMPB <- SIGMA, IND <- the destination",
          copy_from=0x202, fields=dict(bus=0x21, sub=3, alusrc=0x33), fresh=True),
    Patch(0xB4A, "REP MOVS short loop (Fast): IND <- the source, SIGMA = TMPB + 4",
          copy_from=0x204, fields=dict(alusrc=0x33), fresh=True),
    Patch(0xB4B, "REP MOVS short loop (Fast), loop: read the next double word, TMPB <- SIGMA, IND <- the destination, "
                 "COUNTR less a double word, again while three are left",
          copy_from=0x202, fields=dict(bus=0x21, sub=1, alusrc=0x33), fresh=True),
    Patch(0xB4C, "REP MOVS short loop (Fast), loop: write the double word before it, TMPC <- SIGMA, IND <- the source",
          copy_from=0x204, fields=dict(bus=0x22, sub=3, alusrc=0x33), fresh=True),
    Patch(0xB4D, "REP MOVS short loop (Fast), end: IND <- the destination, SIGMA = TMPC + 4, COUNTR less a double word",
          copy_from=0x202, fields=dict(bus=0x23, alusrc=0x33), fresh=True),
    Patch(0xB4E, "REP MOVS short loop (Fast), end: write the last double word, TMPC <- SIGMA, go to 201 or 205",
          copy_from=0x204, fields=dict(bus=0x22, sub=1, alusrc=0x33), fresh=True),
    Patch(0xB4F, "REP MOVS short loop (Fast), end: delay slot, IND <- the source, SIGMA = TMPB + INCREM (as 204)",
          copy_from=0x204, fresh=True),
    # P2i Lab (fst, the Fast core, 2026-12-29): REP STOS, a double word a clock (z486.sv, "REP STOS, a double word a clock").
    # 268's jump goes to B53 instead of 266 when the next elements begin a double word in the page of the last write (fst_enter).
    # B54 and B55 write a double word each; B54 decides whether they come again behind B55, its slot, or whether the routine
    # goes on at 265, with EDI and COUNTR as its own loop leaves them. The bus code 3A does what the words' fields have no room
    # for: the write of OPR_W, a double word whatever the operand's size, IND += 4, COUNTR less the elements of a double word.
    Patch(0xB53, "REP STOS short loop (Fast): IND <- EDI, SIGMA = EDI + 4",
          copy_from=0x266, fields=dict(alusrc=0x33, op=7), fresh=True),
    Patch(0xB54, "REP STOS short loop (Fast), loop: write a double word, IND += 4, EDI <- SIGMA, SIGMA += 4, again or -> 265",
          copy_from=0x269, fields=dict(aluop=0x0C, alusrc=0x33, bus=0x3A, sub=1), fresh=True),
    Patch(0xB55, "REP STOS short loop (Fast), loop: the same, B54's slot",
          copy_from=0x269, fields=dict(aluop=0x0C, alusrc=0x33, bus=0x3A), fresh=True),

    # P2i Lab: FNSTSW AX (3DA). Hardware waits for the x87 to be idle and puts its status
    # word into OPR_R; the routine's own last words (3E6, 3E7) retire and move it to AX.
    Patch(0xA10, "FNSTSW AX overlay: fallback point",
          copy_from=0x20E),
    Patch(0xA11, "FNSTSW AX overlay: fallback delay slot",
          copy_from=0x20E),
    Patch(0xA12, "FNSTSW AX overlay: status word into OPR_R once the x87 is idle",
          copy_from=0x030, fields=dict(dst=DEST_USTEP_X87_STATUS, sub=0)),
    Patch(0xA13, "FNSTSW AX overlay: retire",
          copy_from=0x3E6),
    Patch(0xA14, "FNSTSW AX overlay: OPR_R to AX in the RNI delay slot",
          copy_from=0x3E7),

    # P2i Lab (sw3, the Fast core, 2026-12-16): the overlay A10 in three words, entered by decoder.sv instr_x87sw3 in the
    # Fast core only (OVERLAY_ALIASES: B3C is A10 for the recipe functions, under P2I_CORE_FAST). B3C is the fallback
    # point; B3D takes the status word into OPR_R once the x87 is idle and retires; B3E is the RNI delay slot (OPR_R to AX).
    # A fallback redirects from B3C to 3DA, B3D being that jump's delay slot: no status word is taken there (x87_unit.sv
    # direct_sw_r) and its RNI does not act. 5 -> 3 cycles.
    Patch(0xB3C, "FNSTSW AX overlay, three words (Fast): fallback point",
          copy_from=0x20E, fresh=True),
    Patch(0xB3D, "FNSTSW AX overlay, three words (Fast): status word into OPR_R once the x87 is idle, retire",
          copy_from=0x030, fields=dict(dst=DEST_USTEP_X87_STATUS, sub=0, op=0), fresh=True),
    Patch(0xB3E, "FNSTSW AX overlay, three words (Fast): OPR_R to AX in the RNI delay slot",
          copy_from=0x3E7, fresh=True),

    # P2i Lab: FNSTCW m16 and FNSTSW m16 (3D9). As FNSTSW AX: hardware puts the control or
    # the status word into OPR_R once the x87 is idle; the routine's own last words (3E9,
    # 3EA) write it at IND (the operand address: the overlay never moved IND) and retire.
    Patch(0xA18, "FNSTCW/FNSTSW m16 overlay: fallback point",
          copy_from=0x20E),
    Patch(0xA19, "FNSTCW/FNSTSW m16 overlay: fallback delay slot",
          copy_from=0x20E),
    Patch(0xA1A, "FNSTCW/FNSTSW m16 overlay: the word into OPR_R once the x87 is idle",
          copy_from=0x030, fields=dict(dst=DEST_USTEP_X87_STATUS, sub=0)),
    Patch(0xA1B, "FNSTCW/FNSTSW m16 overlay: write the word and retire",
          copy_from=0x3E9),
    Patch(0xA1C, "FNSTCW/FNSTSW m16 overlay: RNI delay slot waits for the write",
          copy_from=0x3EA),

    # P2i Lab: FLDCW m16 (4DF). The word operand is read into OPR_R (517 of the original
    # routine), then hardware posts the command and the operand to the x87 together.
    # P2i Lab (cw4, 2026-12-17): in three words, four clocks as on a 486 (six words, eight clocks before): A20 reads the operand and is
    # the fallback point (the read is void when the instruction falls back: x87_unit.sv cw4); A21 waits for the operand
    # (DLY), gives the command with it and retires; A22 is the RNI delay slot. In a fallback A21 is the jump's delay slot.
    Patch(0xA20, "FLDCW overlay: fallback point, read the word operand",
          copy_from=0x517),
    Patch(0xA21, "FLDCW overlay: after the read (DLY), command and operand to the x87, retire",
          copy_from=0x030, fields=dict(dst=DEST_USTEP_X87_LDCW, sub=0, op=0)),
    Patch(0xA22, "FLDCW overlay: RNI delay slot",
          copy_from=0x20E),

    # P2i Lab (fint, 2026-12-16): FILD m16 (DF /0) and the integer arithmetic with an m16 operand (DE /0-7), the routine 4E0:
    # FLDCW's words. The word is read into OPR_R, then hardware posts the command and the operand to the x87 together and
    # records the instruction's pointers (z486.sv x87_load_commit).
    Patch(0xB50, "x87 m16 integer overlay: fallback point, read the word operand",
          copy_from=0x517, fresh=True),
    Patch(0xB51, "x87 m16 integer overlay: after the read (DLY), command and operand to the x87, retire",
          copy_from=0x030, fields=dict(dst=DEST_USTEP_X87_LDCW, sub=0, op=0), fresh=True),
    Patch(0xB52, "x87 m16 integer overlay: RNI delay slot",
          copy_from=0x20E, fresh=True),

    # P2i Lab: FSTP m80 (538). The destination is checked for writing where it will be
    # written and with the same double-word accesses (the double words at +4, at +6 and at
    # +0: TMPG keeps the operand address), so that nothing can fault after the command;
    # then the three units as in the m64 store overlay: two double words and a word, each
    # taken from the x87 into OPR_R and written. IND moves in the word that waits for the
    # write (DLY). A30 and A31 write nothing (fallback point and its delay slot).
    Patch(0xA30, "x87 m80 store overlay: fallback point",
          copy_from=0x20E),
    Patch(0xA31, "x87 m80 store overlay: fallback delay slot",
          copy_from=0x20E),
    Patch(0xA32, "x87 m80 store overlay: TMPG = operand address, IND += 4, 32-bit operand size",
          copy_from=0x53A, fields=dict(alusrc=0x33)),
    Patch(0xA33, "x87 m80 store overlay: check the double word at +4 for writing",
          copy_from=0x030, fields=dict(bus=0x0A)),
    Patch(0xA34, "x87 m80 store overlay: IND += 2",
          copy_from=0x4D9, fields=dict(alusrc=0x31, src=0x3F, dst=0x7F, aluop=0x7F)),
    Patch(0xA35, "x87 m80 store overlay: check the double word at +6 for writing",
          copy_from=0x030, fields=dict(bus=0x0A)),
    Patch(0xA36, "x87 m80 store overlay: IND = operand address",
          copy_from=0x563),
    Patch(0xA37, "x87 m80 store overlay: check the low double word for writing",
          copy_from=0x030, fields=dict(bus=0x0A)),
    Patch(0xA38, "x87 m80 store overlay: command and low double word into OPR_R",
          copy_from=0x030, fields=dict(dst=DEST_USTEP_X87_STORE, sub=0)),
    Patch(0xA39, "x87 m80 store overlay: write the low double word",
          copy_from=0x0AE),
    Patch(0xA3A, "x87 m80 store overlay: after the write, IND += 4",
          copy_from=0x4D9, fields=dict(alusrc=0x33, src=0x3F, dst=0x7F, aluop=0x7F, sub=0)),
    Patch(0xA3B, "x87 m80 store overlay: high double word into OPR_R",
          copy_from=0x030, fields=dict(dst=DEST_USTEP_X87_STORE2, sub=0)),
    Patch(0xA3C, "x87 m80 store overlay: write the high double word",
          copy_from=0x0AE),
    # (not IND += 4: the width of the `wr W` that follows is the last stride of IND, and a
    # stride of 4 would make it a double word; 57A of the original routine does the same)
    Patch(0xA3D, "x87 m80 store overlay: after the write, IND = operand address + 8",
          copy_from=0x57A, fields=dict(src=0x12, alusrc=0x19)),
    Patch(0xA3E, "x87 m80 store overlay: last word into OPR_R",
          copy_from=0x030, fields=dict(dst=DEST_USTEP_X87_STORE2, sub=0)),
    Patch(0xA3F, "x87 m80 store overlay: write the last word and retire",
          copy_from=0x57B),
    Patch(0xA40, "x87 m80 store overlay: RNI delay slot waits for the write",
          copy_from=0x57C),

    # P2i Lab: FLD m80 (4D3). As the m64 load overlay with a third demand read: the double
    # words at +0, +4 and +6 (the last one overlaps: nothing is read beyond the ten bytes),
    # then the command with the 80 bits. A49 does nothing (fallback delay slot).
    Patch(0xA48, "x87 m80 direct-load overlay: wait for the low double word",
          copy_from=0x20E),
    Patch(0xA49, "x87 m80 direct-load overlay: fallback delay slot",
          copy_from=0x20E),
    Patch(0xA4A, "x87 m80 direct-load overlay: IND += 4",
          copy_from=0x4D9, fields=dict(alusrc=0x33, src=0x3F, dst=0x7F, aluop=0x7F)),
    Patch(0xA4B, "x87 m80 direct-load overlay: wait for the double word at +4",
          copy_from=0x030, fields=dict(dst=DEST_USTEP_X87_LOAD2, sub=0)),
    Patch(0xA4C, "x87 m80 direct-load overlay: IND += 2",
          copy_from=0x4D9, fields=dict(alusrc=0x31, src=0x3F, dst=0x7F, aluop=0x7F)),
    Patch(0xA4D, "x87 m80 direct-load overlay: wait for the double word at +6, post the operand",
          copy_from=0x030, fields=dict(dst=DEST_USTEP_X87_LOAD3, sub=0)),
    Patch(0xA4E, "x87 m80 direct-load overlay: retire",
          copy_from=0x20F),
    Patch(0xA4F, "x87 m80 direct-load overlay: RNI delay slot",
          copy_from=0x20E),

    # Register-form FP instructions (4C1) post their FOP straight to the
    # integrated x87; hardware records FIP/FCS/FOP (the 4CE/4CF/4D0 moves) when
    # the direct path is taken, so neither word writes state and the fallback
    # to the original 4C1 routine is clean.
    Patch(0x9D1, "x87 register direct overlay: command posted at issue",
          copy_from=0x20E),
    Patch(0x9D2, "x87 register direct overlay: retire",
          copy_from=0x20F),
    # P2i Lab (x87rf1, the Fast core): the same overlay in one word, entered by decoder.sv
    # instr_x87rf1 in the Fast core only (OVERLAY_ALIASES: B30 is 9D1 for the recipe functions,
    # under P2I_CORE_FAST). B30 is the fallback point and the retirement word at once: a fallback
    # voids its RNI (z486.sv x87rf1_kill) and redirects to 4C1, B31 being that jump's delay slot;
    # going direct, B31 is the RNI delay slot. Neither writes state.
    Patch(0xB30, "x87 register direct overlay, one word (Fast): fallback point and retire",
          copy_from=0x20F, fresh=True),
    Patch(0xB31, "x87 register direct overlay, one word (Fast): RNI / fallback delay slot",
          copy_from=0x20E, fresh=True),
    # P2i Lab (wait1, the Fast core, 2026-12-14): WAIT / FWAIT (3BD) in one word, entered by decoder.sv
    # instr_wait1 in the Fast core only. B32 retires when the x87 was quiet with no error in the cycle
    # before and CR0 raises no #NM (z486.sv wait1_go); otherwise z486.sv voids its RNI and redirects
    # to 3BD, B33 being that jump's delay slot (going on, B33 is the RNI delay slot). Neither writes
    # state. 6 -> 2 cycles.
    Patch(0xB32, "WAIT one word (Fast): fallback point and retire",
          copy_from=0x20F, fresh=True),
    Patch(0xB33, "WAIT one word (Fast): RNI / fallback delay slot",
          copy_from=0x20E, fresh=True),
    # P2i Lab (m64x, the Fast core, 2026-12-11): the m64 load overlay 9F6 in three words, entered
    # by decoder.sv instr_x87m64x in the Fast core only (OVERLAY_ALIASES: B38 is 9F6 for the recipe
    # functions, under P2I_CORE_FAST). Its first read takes both double words at once (data_access.sv:
    # an aligned m64 operand inside its page probes its two dwords as a crossing microcode read
    # does), and the command goes with the 64 bits; B39 retires. While that read waits, only the
    # execution stalls: the ROM moves B39 into execution, so the first word that executes is B39
    # (B38 when it was held). When only the low double word came (a miss of either dword, a
    # misaligned operand, a high dword in the next page), z486.sv redirects that first word to 9F8
    # (IND += 4, then 9F9's second read and 9FA's retirement, as in the overlay 9F6), B39's RNI
    # voided there (z486.sv m64x_kill); a fallback (no direct path) redirects it to 4DB the same way.
    # The next word (B39) is the delay slot of either jump, where its RNI does not act
    # (microsequencer.sv jump_taken_prev). None of the three writes state.
    Patch(0xB38, "x87 m64 direct-load overlay, three words (Fast): wait for both double words",
          copy_from=0x20E, fresh=True),
    Patch(0xB39, "x87 m64 direct-load overlay, three words (Fast): retire / redirect delay slot",
          copy_from=0x20F, fresh=True),
    Patch(0xB3A, "x87 m64 direct-load overlay, three words (Fast): RNI delay slot",
          copy_from=0x20E, fresh=True),

    # P2i Lab (x80, the Fast core, 2026-12-29): FLD m80 in five words, entered by decoder.sv (als_ld10) in the Fast core only (OVERLAY_ALIASES: D38 is
    # A48 for the recipe functions). Its first read takes the double words at +0 and +4 at once, at the issue when it can (as B38's); then the word at
    # +8 is read as FLDCW's operand is, into OPR_R, and goes to the x87 with the other two. D38 and D39 run as B38 and B39 do (z486.sv, m64x): D39 twice, or
    # D38 when it was held and then D39: each moves IND by 4, so it stands at +8 in both cases. The first of them that executes redirects when only the low
    # double word came (to D4C: IND back to +4, then A4B, the second read of the overlay A48) or when the instruction falls back (to D50: IND back to the
    # operand, then the routine 4D3); D39 is the delay slot of that jump, D3A never is.
    Patch(0xD38, "x87 m80 load overlay, five words (Fast): the double words at +0 and +4 are taken; IND += 4",
          copy_from=0x4D9, fields=dict(alusrc=0x33, src=0x3F, dst=0x7F, aluop=0x7F), fresh=True),
    Patch(0xD39, "x87 m80 load overlay, five words (Fast): the same, the second time: IND += 4",
          copy_from=0x4D9, fields=dict(alusrc=0x33, src=0x3F, dst=0x7F, aluop=0x7F), fresh=True),
    Patch(0xD3A, "x87 m80 load overlay, five words (Fast): read the word at +8",
          copy_from=0x517, fresh=True),
    Patch(0xD3B, "x87 m80 load overlay, five words (Fast): after the read (DLY), the command with the ten bytes, retire",
          copy_from=0x030, fields=dict(dst=DEST_USTEP_X87_LOAD3, sub=0, op=0), fresh=True),
    Patch(0xD3C, "x87 m80 load overlay, five words (Fast): RNI delay slot",
          copy_from=0x20E, fresh=True),
    Patch(0xD4C, "x87 m80 load overlay, five words (Fast), the low double word alone: IND -= 4",
          copy_from=0x4D9, fields=dict(alusrc=0x37, src=0x3F, dst=0x7F, aluop=0x7F), fresh=True),
    Patch(0xD4D, "x87 m80 load overlay, five words (Fast), the low double word alone: LJUMP A4B",
          copy_from=0x808, fields=dict(src=0x29, alusrc=0x0B), fresh=True),
    Patch(0xD4E, "x87 m80 load overlay, five words (Fast), the low double word alone: delay slot",
          copy_from=0x20E, fresh=True),
    Patch(0xD50, "x87 m80 load overlay, five words (Fast), fallback: IND -= 4",
          copy_from=0x4D9, fields=dict(alusrc=0x37, src=0x3F, dst=0x7F, aluop=0x7F), fresh=True),
    Patch(0xD51, "x87 m80 load overlay, five words (Fast), fallback: IND -= 4",
          copy_from=0x4D9, fields=dict(alusrc=0x37, src=0x3F, dst=0x7F, aluop=0x7F), fresh=True),
    Patch(0xD52, "x87 m80 load overlay, five words (Fast), fallback: LJUMP 4D3",
          copy_from=0x808, fields=dict(src=0x13, alusrc=0x13), fresh=True),
    Patch(0xD53, "x87 m80 load overlay, five words (Fast), fallback: delay slot",
          copy_from=0x20E, fresh=True),

    # P2i Lab (st4, the Fast core, 2026-12-16): the m32 store overlay 9D3 below in three words, for the 32-bit operand size,
    # entered by decoder.sv instr_x87st4 in the Fast core only (OVERLAY_ALIASES: B34 is 9D3 for the recipe functions, under
    # P2I_CORE_FAST). B34 checks the destination for writing and is the fallback point; B35 is the store word (9D6: the
    # command's go-ahead and its result) and writes that result (9D7) and retires; B36 is the RNI delay slot, which waits for the
    # write (9D8). A fallback voids B34's check and B35's write (x87_unit.sv st4_void) and redirects from B34 to 53C, B35
    # being that jump's delay slot, where its RNI does not act (microsequencer.sv jump_taken_prev). 7 -> 5 cycles.
    Patch(0xB34, "x87 m32 store overlay, three words (Fast): fallback point, check the destination for writing",
          copy_from=0x030, fields=dict(bus=0x0A), fresh=True),
    Patch(0xB35, "x87 m32 store overlay, three words (Fast): command and result, write it and retire",
          copy_from=0x0AE, fields=dict(op=0, dst=DEST_USTEP_X87_STORE), fresh=True),
    Patch(0xB36, "x87 m32 store overlay, three words (Fast): RNI delay slot waits for the write",
          copy_from=0x047, fresh=True),

    # FST/FSTP/FIST/FISTP m32 (53C) in 32-bit code: check the destination for
    # writing first (FSTP pops, so the store must not fault after the
    # command), then hardware posts the FOP and reads the result into OPR_R,
    # and the word after writes it back. The first two words write nothing,
    # so the fallback to 53C (whose protection test raises #NM first) is clean.
    # P2i Lab: BITS32 here (as 53E of the original routine) makes the check at 9D5 and the
    # write at 9D7 four bytes wide in 16-bit code too; harmless on the fallback, whose
    # routine sets it itself.
    Patch(0x9D3, "x87 m32 store overlay: fallback point, 32-bit operand size",
          copy_from=0x20E, fields=dict(aluop=0x27)),
    Patch(0x9D4, "x87 m32 store overlay: fallback delay slot",
          copy_from=0x20E),
    Patch(0x9D5, "x87 m32 store overlay: check the destination for writing",
          copy_from=0x030, fields=dict(bus=0x0A)),
    Patch(0x9D6, "x87 m32 store overlay: after the check (DLY), command and result read into OPR_R",
          copy_from=0x030, fields=dict(dst=DEST_USTEP_X87_STORE, sub=0)),
    Patch(0x9D7, "x87 m32 store overlay: write the result back and retire",
          copy_from=0x0AE, fields=dict(op=0)),
    Patch(0x9D8, "x87 m32 store overlay: RNI delay slot waits for the write",
          copy_from=0x047),

    # Cached RMW alternate entries. RD_FAST/WR_FAST are semantic actions owned
    # by the entry, while the ordinary fields keep ALU, flags, OPR_R/OPR_W and
    # RNI behavior in the microcode/data-unit path. Rejected RD_FAST probes
    # redirect to the untouched 04A/04E routines.
    Patch(0x9CB, "ALU m,r RD_FAST read_write entry",
          copy_from=0x04A, fields=dict(bus=0x3F)),
    Patch(0x9CC, "ALU m,r fast ALU from OPR_R plus RNI",
          copy_from=0x04D, fields=dict(src=0x2D, op=0)),
    Patch(0x9CD, "ALU m,r WR_FAST in RNI delay slot",
          copy_from=0x046, fields=dict(bus=0x3F, op=7)),
    Patch(0x9CE, "unary memory RD_FAST read_write entry",
          copy_from=0x04E, fields=dict(bus=0x3F, alusrc=0x3E)),
    Patch(0x9CF, "unary memory fast ALU from OPR_R plus RNI",
          copy_from=0x050, fields=dict(op=0)),
    Patch(0x9D0, "unary memory WR_FAST in RNI delay slot",
          copy_from=0x046, fields=dict(bus=0x3F, op=7)),

    # P2i Lab (rmwi, 2026-12-30): op [m],imm in the same way (039, its fallback). It took the slow routine: 5 clocks where op [m],r takes 3; a 486 takes 3 for both.
    Patch(0xA7C, "ALU m,imm RD_FAST read_write entry", copy_from=0x039, fields=dict(bus=0x3F), fresh=True),
    Patch(0xA7D, "ALU m,imm fast ALU from OPR_R plus RNI", copy_from=0x03C, fields=dict(src=0x2D, op=0), fresh=True),
    Patch(0xA7E, "ALU m,imm WR_FAST in RNI delay slot", copy_from=0x046, fields=dict(bus=0x3F, op=7), fresh=True),

    # P2i Lab (idivs, 2026-12-30): IDIV begins as DIV does (data_unit.sv: PREDIV counts its own bit).
    Patch(0x1D3, "IDIV r: MDTMP4 <- the dividend's low half, COUNTR <- bits - 1", copy_from=0x1C7),
    Patch(0x1D4, "IDIV r: TMPB <- the divisor, -> 1D8 behind 1D5 (SIGMA <- the high half)", copy_from=0x1E4, fields=dict(src=0x3D, dst=0x0B, alusrc=0x03, sub=3)),
    Patch(0x1E1, "IDIV m: MDTMP4 <- the dividend's low half, COUNTR <- bits - 1, the read", copy_from=0x1CF),
    Patch(0x1E2, "IDIV m: SIGMA <- the high half", copy_from=0x1D0),
    Patch(0x1E3, "IDIV m: -> 1D8, the read's end", copy_from=0x1E4, fields=dict(src=0x3F, dst=0x7F, alusrc=0x34)),
    Patch(0x1E4, "IDIV m: TMPB <- the divisor, in the jump's slot", copy_from=0x1E5),

    # P2i Lab (shm, 2026-12-30): shifts and rotations of an operand in memory as op [m],imm (rmwi); 11E, 12A and 12D are their way back.
    Patch(0xAD8, "shift m,imm RD_FAST read_write entry", copy_from=0x039, fields=dict(bus=0x3F), fresh=True),
    Patch(0xAD9, "shift m,imm: TMPB <- OPR_R, the shift is set up", copy_from=0x120, fields=dict(alusrc=0x09), fresh=True),
    Patch(0xADA, "shift m,imm: the shift plus RNI", copy_from=0x121, fields=dict(op=0), fresh=True),
    Patch(0xADB, "shift m,imm WR_FAST in RNI delay slot", copy_from=0x046, fields=dict(bus=0x3F, op=7), fresh=True),
    Patch(0xADC, "shift m,1 RD_FAST read_write entry", copy_from=0x039, fields=dict(bus=0x3F), fresh=True),
    Patch(0xADD, "shift m,1: TMPB <- OPR_R, the shift is set up", copy_from=0x120, fields=dict(alusrc=0x30), fresh=True),
    Patch(0xADE, "shift m,1: the shift plus RNI", copy_from=0x121, fields=dict(op=0), fresh=True),
    Patch(0xADF, "shift m,1 WR_FAST in RNI delay slot", copy_from=0x046, fields=dict(bus=0x3F, op=7), fresh=True),
    Patch(0xAF9, "shift m,CL RD_FAST read_write entry", copy_from=0x039, fields=dict(bus=0x3F), fresh=True),
    Patch(0xAFA, "shift m,CL: TMPB <- OPR_R, the shift is set up", copy_from=0x120, fields=dict(alusrc=0x01), fresh=True),
    Patch(0xAFB, "shift m,CL: the shift plus RNI", copy_from=0x121, fields=dict(op=0), fresh=True),
    Patch(0xAFC, "shift m,CL WR_FAST in RNI delay slot", copy_from=0x046, fields=dict(bus=0x3F, op=7), fresh=True),

    # P2i Lab (lods3, 2026-12-30): LODS with its operand read at the issue; 25A is the way back.
    Patch(0xAE0, "LODS RD_FAST read entry: SIGMA = (E)SI +/- size", copy_from=0x25A, fields=dict(bus=0x3F, sub=3), fresh=True),
    Patch(0xAE1, "LODS: (E)SI <- SIGMA, RNI", fields=dict(bus=0x3F, sub=3, op=0, aluop=0x7F, src=0x1E, dst=0x36, alusrc=0x3F), fresh=True),
    Patch(0xAE2, "LODS: the operand to AL, AX, EAX in the slot", fields=dict(bus=0x3F, sub=1, op=7, aluop=0x7F, src=0x2D, dst=0x28, alusrc=0x3F), fresh=True),

    # P2i Lab (rdf, 2026-12-30): PUSH, CALL and JMP with their operand read at the issue; 081, 07C, 06F are the ways back.
    # PUSH enters at its second word, 082, CALL at A75: both put the stack's address into IND beside the operand's early read. So their ways back start with the operand's address again (EA).
    Patch(0xB56, "PUSH [m] early read, the way back: jump to 081", fields=dict(bus=0x3F, sub=3, op=7, aluop=0x71, src=0x02, dst=0x7F, alusrc=0x01), fresh=True),
    Patch(0xB57, "PUSH [m]: the operand's address and segment again, in the delay slot", fields=dict(bus=0x25, sub=3, op=7, aluop=0x7F, src=0x36, dst=0x5D, alusrc=0x3F), fresh=True),
    Patch(0xAFD, "JMP [m] early read: jump to A79", fields=dict(bus=0x3F, sub=3, op=7, aluop=0x71, src=0x29, dst=0x7F, alusrc=0x39), fresh=True),
    Patch(0xAFE, "JMP [m]: PREF_OPR (restart at CS:target) in the delay slot", copy_from=0x7ED, fields=dict(bus=0x3B), fresh=True),
    Patch(0xA75, "CALL [m] early read: IND = ESP - size (07D without its wait)", copy_from=0x07D, fields=dict(sub=3), fresh=True),
    Patch(0xA76, "CALL [m]: OPR_W <- EIP, PREF_OPR (restart at CS:target), jump to A72", copy_from=0x07E, fields=dict(bus=0x3B, aluop=0x5A, alusrc=0x3B), fresh=True),
    Patch(0xA77, "CALL [m]: WR in the delay slot (A71)", fields=dict(bus=0x12, sub=3, op=7, aluop=0x7F, src=0x3F, dst=0x7F, alusrc=0x3F), fresh=True),
    Patch(0x1D6, "CALL [m] early read, the way back: jump to 07C (IDIV leaves this word out since idivs)", fields=dict(bus=0x3F, sub=3, op=7, aluop=0x71, src=0x01, dst=0x7F, alusrc=0x3C)),
    Patch(0x1D7, "CALL [m]: the operand's address and segment again, in the delay slot", fields=dict(bus=0x25, sub=3, op=7, aluop=0x7F, src=0x36, dst=0x5D, alusrc=0x3F)),

    # ---- Original 386 microcode repairs ---------------------------------
    # BSR's loop leaves the final bit index in TMPC. The extracted routine's
    # 182 CLZF/RNI word does not encode the architectural destination write,
    # which previously required an opcode-specific RTL writeback. Make the
    # write part of the microcode word so normal destination handling owns it.
    Patch(0x182, "BSR completion: TMPC -> SRCREG with CLZF/RNI",
          fields=dict(src=SRC_TMPC, dst=DEST_SRCREG)),

    # RPTI's EIP restore restarts an interrupted repeat instruction. Give the
    # write its own semantic destination instead of recognizing routine
    # addresses in the CPU control path.
    Patch(0x20D, "RPTI restart: TMPeIP -> restart EIP and prefetch",
          fields=dict(dst=DEST_USTEP_RPTI_EIP)),

    # P2i Lab (tssflt, 2026-12-23): two more entries for the limit faults (z486.sv), in dead words (the 80386's page fault, 849-856: 8E9 here):
    # 853 #TS(TR) for the running task's TSS, 84B #SS(TMP_TR) for the stack of an inner level. 853 asks TR itself: the word that reads the inner
    # stack's pointer (602) also loads TMP_TR, and does not run when it waits for the memory in the clock of its fault. 84E is the microcode's
    # own #TS(TMP_TR), for 749 and A6D.
    # P2i Lab (tsslim, 2026-12-23): A TASK SWITCH LOOKS AT THE NEW TSS'S LIMIT BEFORE IT CHANGES ANYTHING, as the documents want it (step 2): 747 and
    # 669, JSEGOK (z486.sv tss_short), else #TS(the new TSS). The 80386's microcode meets the limit when it reads the new state: the new TSS
    # busy, the old state saved. An IRET has filled TR's descriptor register by then: A6A-A6E fill it again from the GDT (an entry that somebody
    # has changed since LTR is refused there: the fault then names TR, not the new TSS; two errors of the system at once). The words 669-66B
    # were the ICE's, 71F-723 and 747-749 are packed, 723 is there for the clocks. 722 is free.
    Patch(0x84B, "no room on the stack of an inner level: SIGMA = its selector (86A)", copy_from=0x86A),
    Patch(0x84C, "no room on the stack of an inner level: LJUMP 874 (868)", copy_from=0x868),
    Patch(0x84D, "no room on the stack of an inner level: the error code, #SS (86C)", copy_from=0x86C),
    Patch(0x84E, "the new TSS is too short: SIGMA = its selector (86A)", copy_from=0x86A),
    Patch(0x84F, "the new TSS is too short: LJUMP 874 (868)", copy_from=0x868),
    Patch(0x850, "the new TSS is too short: the error code, #TS (869)", copy_from=0x869),
    Patch(0x853, "beyond the limit of the TSS: SIGMA = TR's selector (86A)", copy_from=0x86A, fields=dict(src=0x29)),
    Patch(0x854, "beyond the limit of the TSS: LJUMP 874 (868)", copy_from=0x868),
    Patch(0x855, "beyond the limit of the TSS: the error code, #TS (869)", copy_from=0x869),
    Patch(0x720, "task gate: LJUMP 747", copy_from=0x722,
          fields=dict(alusrc=0x07)),
    Patch(0x721, "task gate: delay slot: SIGMA = the high dword, busy (720)", copy_from=0x720),
    Patch(0x723, "the old task is saved: a word that does nothing (the clocks stay the same)",
          fields=dict(dst=0x7F, src=0x3F, aluop=0x7F, alusrc=0x3F)),
    Patch(0x73F, "the old task is saved: LCALL 723",
          fields=dict(alusrc=0x23)),
    Patch(0x661, "IRET to another task, the old one is saved: LCALL 723",
          fields=dict(alusrc=0x23)),
    Patch(0x747, "JMP, CALL, INT to a task: the new TSS is long enough: 74A",
          fields=dict(aluop=0x5E, alusrc=0x02)),
    Patch(0x748, "JMP, CALL, INT to a task: delay slot: TMPD <- TMPG (748, 749)", copy_from=0x749,
          fields=dict(src=0x12)),
    Patch(0x749, "JMP, CALL, INT to a task: the new TSS is too short: LJUMP 84E", copy_from=0x722,
          fields=dict(src=0x21, alusrc=0x0E)),
    Patch(0x669, "IRET to another task: the new TSS is long enough: 66C",
          fields=dict(dst=0x7F, src=0x3F, aluop=0x5E, alusrc=0x02)),
    Patch(0x66A, "IRET to another task: delay slot",
          fields=dict(dst=0x7F, src=0x3F, aluop=0x7F, alusrc=0x3F)),
    Patch(0x66B, "IRET to another task: the new TSS is too short: LJUMP A6A", copy_from=0x722,
          fields=dict(src=0x29, alusrc=0x2A)),
    Patch(0xA6A, "IRET, the new TSS is too short: TR's descriptor register again (665)", copy_from=0x665, fresh=True),
    Patch(0xA6B, "IRET, the new TSS is too short: LCALL 5C9 (666)", copy_from=0x666, fresh=True),
    Patch(0xA6C, "IRET, the new TSS is too short: SLCTR <- TR, its test (667)", copy_from=0x667,
          fields=dict(src=0x29, sub=3), fresh=True),
    Patch(0xA6D, "IRET, the new TSS is too short: LJUMP 84E", copy_from=0x722,
          fields=dict(src=0x21, alusrc=0x0E), fresh=True),
    Patch(0xA6E, "IRET, the new TSS is too short: delay slot: SDEL (668); TMP_TR <- its selector", copy_from=0x668,
          fields=dict(dst=0x13, src=0x12), fresh=True),

    # A task switch establishes CPL from the incoming CS selector. Ordinary
    # protected-mode CS writes retain the current RPL, so distinguish this
    # architectural task-load write in the generated microcode.
    Patch(0x76F, "LOAD_TASK: incoming selector establishes full CS including RPL",
          fields=dict(dst=DEST_USTEP_TASK_CS)),

    # Descriptor loading writes the Accessed bit back only when it was clear.
    # Express the branch condition in the micro-op rather than recognizing the
    # original routine address in the sequencer path.
    Patch(0x5D3, "LD_DESCRIPTOR: jump when descriptor Accessed bit is already set",
          fields=dict(aluop=ALUJMP_JDESCA)),

    # Fault delivery has three completion paths with different useful fields.
    # Mark the two NOPMOVE words through ALU/JMP and the task-gate OR word
    # through its otherwise-empty destination, producing one semantic event.
    Patch(0x639, "cross-privilege interrupt delivery completion",
          fields=dict(aluop=ALUJMP_USTEP_FAULT_DONE)),
    Patch(0x7E0, "task-gate interrupt delivery completion",
          fields=dict(dst=DEST_USTEP_FAULT_DONE)),
    Patch(0x8E3, "ordinary interrupt/fault delivery completion",
          fields=dict(aluop=ALUJMP_USTEP_FAULT_DONE)),

    # LSS/LFS/LGS originally borrow IMM to carry the second opcode byte, then
    # XOR it with 0x10 to form the segment IRF selector. Use the decoder's
    # segment selection directly, leaving the architectural immediate field
    # exclusively for instruction operands.
    Patch(0x0C9, "LSS: decoded segment target replaces opcode-in-IMM XOR",
          fields=dict(src=SRC_USTEP_SEG_INDEX, alusrc=0, aluop=ALUJMP_PASS)),
    Patch(0x0D0, "LFS/LGS: decoded segment target replaces opcode-in-IMM XOR",
          fields=dict(src=SRC_USTEP_SEG_INDEX, alusrc=0, aluop=ALUJMP_PASS)),
    Patch(0x5C5, "LSS/LFS/LGS descriptor load: retain decoded segment target",
          fields=dict(src=SRC_USTEP_SEG_INDEX, alusrc=0, aluop=ALUJMP_PASS)),

    # x87 command transport uses the architectural OPCODE/FOP source rather
    # than borrowing the instruction immediate field. Every IMM read in the
    # original x87 region observed that borrowed FOP value.
    Patch(0x3D0, "x87 flag command: decoded FOP -> OPR_W",
          fields=dict(src=SRC_FOP)),
    Patch(0x3E2, "x87 misc command setup: decoded FOP source",
          fields=dict(src=SRC_FOP)),
    Patch(0x3E3, "x87 misc command: decoded FOP -> OPR_W",
          fields=dict(src=SRC_FOP)),
    Patch(0x404, "x87 save command: decoded FOP -> OPR_W",
          fields=dict(src=SRC_FOP)),
    Patch(0x478, "x87 restore command: decoded FOP -> OPR_W",
          fields=dict(src=SRC_FOP)),
    Patch(0x4CC, "x87 register command setup: decoded FOP source",
          fields=dict(src=SRC_FOP)),
    Patch(0x4CD, "x87 register command: decoded FOP -> OPR_W",
          fields=dict(src=SRC_FOP)),
    Patch(0x500, "x87 load command: decoded FOP -> OPR_W",
          fields=dict(src=SRC_FOP)),
    Patch(0x507, "x87 load loop: retain decoded FOP",
          fields=dict(src=SRC_FOP)),
    Patch(0x51E, "x87 load command: decoded FOP -> OPR_W",
          fields=dict(src=SRC_FOP)),
    Patch(0x531, "x87 short load: decoded FOP -> TMPF",
          fields=dict(src=SRC_FOP)),
    Patch(0x566, "x87 store command: decoded FOP -> OPR_W",
          fields=dict(src=SRC_FOP)),
    Patch(0x56A, "x87 store abort: decoded FOP -> TMPF",
          fields=dict(src=SRC_FOP)),

    # P2i Lab (fptr, 2026-12-10): the x87 pointers as a 486 keeps them (data_unit.sv, "the x87
    # pointers": CSOPCD = FDS << 16 | FCS, the last opcode FOP in a register of its own). The
    # FNSTENV / FNSAVE routines take FOP from it: real / V86 mode at 423 (TMPF held the opcode
    # bytes, ESC first, as the 80386's IMM did; 424 swaps the bytes and 427 keeps 10:0 as before),
    # 32-bit protected mode at 431 (FOP << 16 | FCS; a 16-bit image stores its low half, FCS).
    # FLDENV / FRSTOR load it: real / V86 mode at 487 (the image's FOP word as read; 488-48D
    # still make TMPF from it, where a 32-bit image's FOP 7:0 is lost), protected mode at 49D
    # (from the word FOP << 16 | FCS of a 32-bit image; 0 from a 16-bit one). A non-control
    # instruction records the pointers: 4CF (register forms) and 3D6
    # (DB E0-E4: FENI, FDISI and FSETPM record them, FNINIT clears them, FNCLEX leaves them), 502,
    # 532 and 56B (memory forms, beside the FSVeIP and OPROFF words of their routines; they wrote
    # CSOPCD <- TMPB = FOP << 16 | CS). FNSAVE clears them once stored, at 44A (protected mode)
    # and 452 (real / V86 mode), the words after the JMISC1 by which FNSTENV leaves for 457 (the
    # destination tests the opcode, so FNSTENV may pass them). Only destination and source fields
    # change: no word is added, moved or timed differently. (The last pointer word of each image,
    # 42E / 435, the delay slot of the FSAVE test's redirect, now reaches memory: protection.sv,
    # redirect_prev_bus.)
    Patch(0x423, "FNSTENV/FNSAVE (real/V86): FOP in its opcode-byte order (was TMPF)",
          fields=dict(src=SRC_X87_FOPRAW)),
    Patch(0x431, "FNSTENV/FNSAVE (protected): FOP << 16 | FCS (was CSOPCD)",
          fields=dict(src=SRC_X87_CSFOP)),
    Patch(0x487, "FLDENV/FRSTOR (real/V86): FOP from the image's FOP word (was no destination)",
          fields=dict(dst=DEST_X87_FOPIMG)),
    Patch(0x49D, "FLDENV/FRSTOR (protected): FOP from a 32-bit image",
          fields=dict(dst=DEST_X87_FOPHI)),
    Patch(0x4CF, "x87 register form: record FIP, FCS, FOP, FDP 0, FDS = DS (was CSOPCD <- CS)",
          fields=dict(dst=DEST_X87_RECREG)),
    Patch(0x3D6, "FENI/FDISI/FSETPM: record the x87 pointers; FNINIT: clear them",
          fields=dict(dst=DEST_X87_RECREG)),
    Patch(0x502, "x87 memory operand: record FCS, FDS, FOP (was CSOPCD <- TMPB)",
          fields=dict(dst=DEST_X87_RECMEM)),
    Patch(0x532, "x87 load: record FCS, FDS, FOP (was CSOPCD <- TMPB)",
          fields=dict(dst=DEST_X87_RECMEM)),
    Patch(0x56B, "x87 store: record FCS, FDS, FOP (was CSOPCD <- TMPB)",
          fields=dict(dst=DEST_X87_RECMEM)),
    Patch(0x44A, "FNSAVE (protected): clear the x87 pointers once stored",
          fields=dict(dst=DEST_X87_SAVECLR)),
    Patch(0x452, "FNSAVE (real/V86): clear the x87 pointers once stored",
          fields=dict(dst=DEST_X87_SAVECLR)),

    # P2i Lab (fptr, 2026-12-10): the probes of the FNSTENV / FNSAVE (400) and FLDENV / FRSTOR (474)
    # images stopped 2 bytes short of the image's end. Both routines set IND = EA + 13 (3EF / 45B,
    # FNSTENV / FLDENV) or EA + 93 (3F2 / 45E, FNSAVE / FRSTOR), then add 8t - W (3FA-3FF, 46E-473;
    # W = 2 or 4, the operand size, t = W - 2): -2 or +12, so the probe read EA + 11 / 25 / 91 / 105
    # for images whose last bytes are EA + 13 / 27 / 93 / 107 (14, 28, 94 and 108 bytes). An image
    # whose last one or two bytes lay in an absent page was then not refused before the routine began:
    # FLDENV / FRSTOR hung, and the last word of an FNSTENV / FNSAVE image (42E / 435, written since
    # fptr) faulted only after the 387 had masked its exceptions or been initialized, so the restarted
    # instruction stored another state. 3FD / 471 now subtract t instead of W: 8t - t = 7t, 0 or +14,
    # the image's last byte in every format (gen_pf_matrix.py, forms *_l and fnstenv16_x).
    Patch(0x3FD, "FNSTENV/FNSAVE probe: the image's last byte (was 2 bytes short)",
          fields=dict(alusrc=0x0C)),
    Patch(0x471, "FLDENV/FRSTOR probe: the image's last byte (was 2 bytes short)",
          fields=dict(alusrc=0x0C)),

    # P2i Lab (cr0, 2026-12-23): MOV CR0 with NW = 1 and CD = 0 is a general protection fault on a 486 (Intel, Architecture Compatibility:
    # "loading CR0 with CD = 0 and NW = 1 causes a #GP(0)"); the 386's words refuse PG = 1 with PE = 0 only (COUNTR = {PE, PG}, 35E-363).
    # A second test of the same form, of {CD, NW}, follows it: 17 clocks, those of the 486's manual.
    Patch(0x362, "MOV CR0: LJUMP BBD", copy_from=0x82B, fields=dict(src=0x2E, alusrc=0x3D)),
    Patch(0x363, "MOV CR0: the barrel for {CD, NW} (35E, three places), in the jump's delay slot", copy_from=0x35E, fields=dict(alusrc=0x25)),
    Patch(0xBBD, "MOV CR0: JCNT1 BC5 (PG without PE)", copy_from=0x363, fields=dict(alusrc=0x07), fresh=True),
    Patch(0xBBE, "MOV CR0: TMPB turned left by three (35F)", copy_from=0x35F, fresh=True),
    Patch(0xBBF, "MOV CR0: {CD, NW} (360)", copy_from=0x360, fresh=True),
    Patch(0xBC0, "MOV CR0: COUNTR <- SIGMA (361)", copy_from=0x361, fresh=True),
    Patch(0xBC1, "MOV CR0: DLY", copy_from=0x458, fresh=True),
    Patch(0xBC2, "MOV CR0: JCNT1 BC5 (NW without CD)", copy_from=0x363, fresh=True),
    Patch(0xBC3, "MOV CR0: PASS TMPB, RNI (364)", copy_from=0x364, fresh=True),
    Patch(0xBC4, "MOV CR0: CR0 <- SIGMA (365)", copy_from=0x365, fresh=True),
    Patch(0xBC5, "MOV CR0: LJUMP 85D (366)", copy_from=0x366, fresh=True),
    Patch(0xBC6, "MOV CR0: error code 0 (367)", copy_from=0x367, fresh=True),
    # P2i Lab (escud, 2026-12-22): an ESC opcode that is no instruction (z486_pkg.sv esc_undefined; decoder.sv gives this entry): the
    # x87 routines' #NM test (TS or EM), then the invalid-opcode fault. The LJUMP stands behind the delay slot of the test's redirect.
    Patch(0xBAB, "undefined ESC: #NM test (3CD)", copy_from=0x3CD, fresh=True),
    Patch(0xBAC, "undefined ESC: DLY", copy_from=0x458, fresh=True),
    Patch(0xBAD, "undefined ESC: DLY (the test's redirect)", copy_from=0x458, fresh=True),
    Patch(0xBAE, "undefined ESC: DLY (its delay slot)", copy_from=0x458, fresh=True),
    Patch(0xBAF, "undefined ESC: LJUMP 890 (82B)", copy_from=0x82B, fresh=True),
    Patch(0xBB0, "undefined ESC: vector 6 (82C)", copy_from=0x82C, fresh=True),
    # P2i Lab (x87img, 2026-12-22): the reserved halves of a 32-bit FNSTENV / FNSAVE image are ones on a 486 (Linux's math-emu, written
    # against a real 80486: "an 80486 sets nearly all of the reserved bits to 1"; a later processor does the same): the control, status
    # and tag words' (x87_control_fpu64.sv), FDS' in protected mode (here: TMPC, 435) and, in real and V86 mode, those of the words that
    # hold bits 15:0 of FIP and FDP (here: TMPB, 426, and TMPG, 42C; the 80386 wrote bits 31:16 of the addresses there, which the image
    # also holds in their own words). FLDENV and FRSTOR look at none of them. A 16-bit image does not store them.
    Patch(0x40E, "FNSTENV/FNSAVE: LJMPP to the protected-mode tail through BB1 (was 42F)", fields=dict(src=0x2E, alusrc=0x31)),
    Patch(0xBB1, "FNSTENV/FNSAVE (protected): FDS | FFFF0000h", copy_from=0x428, fields=dict(src=0x0C, alusrc=0x27), fresh=True),
    Patch(0xBB2, "FNSTENV/FNSAVE (protected): TMPC <- SIGMA", copy_from=0x3FB, fresh=True),
    Patch(0xBB3, "FNSTENV/FNSAVE (protected): LJUMP 430", copy_from=0x82B, fields=dict(src=0x10, alusrc=0x30), fresh=True),
    Patch(0xBB4, "FNSTENV/FNSAVE (protected): FIP (42F), the delay slot", copy_from=0x42F, fresh=True),
    Patch(0x41F, "FNSTENV/FNSAVE (real/V86): LJUMP BB5 (420 in its delay slot writes a TMPD that BB6 writes again)", copy_from=0x82B,
          fields=dict(src=0x2E, alusrc=0x35)),
    Patch(0xBB5, "FNSTENV/FNSAVE (real/V86): FIP 31:16 (41F)", copy_from=0x41F, fresh=True),
    Patch(0xBB6, "FNSTENV/FNSAVE (real/V86): TMPD <- SIGMA (420)", copy_from=0x420, fresh=True),
    Patch(0xBB7, "FNSTENV/FNSAVE (real/V86): FIP | FFFF0000h", copy_from=0x428, fields=dict(src=0x0B, alusrc=0x27), fresh=True),
    Patch(0xBB8, "FNSTENV/FNSAVE (real/V86): TMPB <- SIGMA", copy_from=0x420, fields=dict(dst=0x0B), fresh=True),
    Patch(0xBB9, "FNSTENV/FNSAVE (real/V86): FDP | FFFF0000h", copy_from=0x428, fields=dict(src=0x12, alusrc=0x27), fresh=True),
    Patch(0xBBA, "FNSTENV/FNSAVE (real/V86): TMPG <- SIGMA", copy_from=0x420, fields=dict(dst=0x12), fresh=True),
    Patch(0xBBB, "FNSTENV/FNSAVE (real/V86): LJUMP 422", copy_from=0x82B, fields=dict(src=0x10, alusrc=0x22), fresh=True),
    Patch(0xBBC, "FNSTENV/FNSAVE (real/V86): 0:TMPD shifted (421), the delay slot", copy_from=0x421, fresh=True),

    # AAD's final ADC must behave as ADD regardless of the incoming carry.
    # Mark its preceding barrel step explicitly instead of recognizing opcode
    # D5 inside the data unit's shared SHIFT implementation.
    Patch(0x1A0, "AAD shift: barrel result plus explicit carry clear",
          fields=dict(aluop=ALUJMP_USTEP_AAD_SHIFT)),

    # REP STOS has already decremented COUNTR at 267 and records the precise
    # architectural count beside the EDI update at 269. Loop directly to the
    # address step while count remains nonzero and no interrupt is pending.
    Patch(0x268, "REP STOS: skip redundant per-element count check",
          fields=dict(alusrc=0x3D, aluop=0x47)),

    # ---- REP SCAS 8 -> 6 words per element (P2i Lab, study 6 str-p3) ---------
    # The 386 loop spent 8 words per element (23D RD / 23E DLY / 23F eDI / 240 TMPC <- OPR_R,
    # JNOINT / 241 CMP / 23A DECNTR / 23B eCX, LOOPnE / 23C IND): a separate DECNTR word, the
    # OPR_R copy and two tests. The new micro-jump JREPNI (microsequencer.sv) is LOOPnE's
    # "not done" and JNOINT in one test. Same element order: read, compare, EDI / ECX, test; the
    # DLY has no effect (nothing architectural moves before the element's data is in OPR_R), and
    # the DECNTR word (the pacer's per-element event and hold point) follows the compare, as in
    # the 386 routine. ECX = 0 ends at 238 / 239 as before; exit through LOOPnE / RNI / RPTI.
    #   patched: 237 JCNTNZ -> 23A / 23A TMPC <- SIGMA, RD / 23B DLY / 23C CMP eAX - OPR_R /
    #            23D eDI <- TMPC, DECNTR / 23E eCX <- COUNTR, JREPNI -> 23A / 23F IND (slot) /
    #            240 eCX <- COUNTR, LOOPnE -> 239 / 241 RNI (slot) / 242 LJUMP 208 / 243 slot
    #   cycles:  8c + 5 -> 6c + 7 (c >= 1); c = 0 stays 5. 244-246 are no longer reached.
    Patch(0x236, "REP SCAS: IND <- ES:EDI, SIGMA = EDI + INCREM a word early (sidecar page)",
          copy_from=0x238, fields=dict(op=7)),
    Patch(0x237, "REP SCAS: count nonzero -> 23A", fields=dict(alusrc=0x02)),
    Patch(0x23A, "REP SCAS: TMPC <- SIGMA (the next index), RD ES:[EDI]",
          copy_from=0x23D, fields=dict(dst=DEST_TMPC, src=SRC_SIGMA)),
    Patch(0x23B, "REP SCAS: DLY, the element's data", copy_from=0x23E),
    Patch(0x23C, "REP SCAS: CMP eAX/AL - OPR_R", copy_from=0x241,
          fields=dict(alusrc=ALUSRC_OPR_R)),
    Patch(0x23D, "REP SCAS: eDI <- TMPC, DECNTR", copy_from=0x23F,
          fields=dict(src=SRC_TMPC, aluop=ALUJMP_DECNTR)),
    Patch(0x23E, "REP SCAS: eCX <- COUNTR, JREPNI -5 -> 23A", copy_from=0x23B,
          fields=dict(aluop=ALUJMP_JREPNI, alusrc=0x3B)),
    Patch(0x23F, "REP SCAS: [slot] IND <- ES:EDI, SIGMA = EDI + INCREM", copy_from=0x23C,
          fields=dict(op=7)),
    Patch(0x240, "REP SCAS: eCX <- COUNTR, LOOPnE -8 -> 239 when done", copy_from=0x23B,
          fields=dict(alusrc=0x38)),
    Patch(0x241, "REP SCAS: [slot] RNI when done", copy_from=0x244),
    Patch(0x242, "REP SCAS: LJUMP 208 (RPTI)", copy_from=0x245),
    Patch(0x243, "REP SCAS: [slot]", copy_from=0x246),

    # ---- IMUL r,r/m(,imm) 17 -> 12 cycles -----------------------------
    # The 80386 shift-and-add multiplier left the product split across
    # SIGMA/MDTMP and realigned it in six words (1B6-1BB: LDBSRM, two SHIFTs,
    # IMCS). The DSP multiplier delivers the low product (MDTMP source) and
    # the high product (SIGMA) already aligned when the 1B5 IMUL4 repeat
    # exits, so retire straight away: SRCREG takes the low product and the
    # new micro-op sets CF = OF = (high product != sign extension of the low
    # one), as IMCS did. SF/ZF/AF/PF stay unchanged as before.
    #   patched:  1B5 IMUL4 RPT / 1B6 MDTMP->SRCREG IMUL_FLAGS RNI / 1B7 slot
    #   was:      1B5 IMUL4 RPT / 1B6-1BB realign + IMCS + RNI / 1BC slot
    Patch(0x1B6, "IMUL2_COMMON: low product -> SRCREG, CF/OF from the product, RNI",
          copy_from=0x030, fields=dict(src=SRC_MDTMP, dst=DEST_SRCREG,
                                       aluop=ALUJMP_USTEP_IMUL_FLAGS, op=0)),
    Patch(0x1B7, "IMUL2_COMMON: blank RNI delay slot",
          copy_from=0x030),

    # ---- IMUL / MUL, the fast routines (P2i Lab, fmul, the Fast core, 2026-12-05) ---------
    # Entered by decoder.sv instr_fmul in the Fast core only (the 486 core, the fast-off switch
    # and +p2i_fmul_off keep the 386 routines above): IMUL r,r/m (0F AF), IMUL r,r/m,imm
    # (69 / 6B), MUL / IMUL r/m (F6 / F7 /4 /5). The word that writes MDTMP keeps today's operand
    # (the pacer's ev_mul); a register form loads TMPB in that word (FMUL_LD, its ALU source),
    # a memory form keeps the originals' RD / DLY / OPR_R words without LDCNTR, JMP or PASS2.
    # FMUL_GO starts the DSP once (no repeat, no done pulse) and loads SIGMA with the low
    # product; USTEP_IMUL_FLAGS, the word after it, sets CF = OF from the full product and, in
    # F6 / F7 (destination eAX_AL), loads SIGMA with the high one (mul_div.sv, data_unit.sv
    # sg_fmul). The words after FMUL_GO read SIGMA: a delay-slot register write reaches the
    # successor's address stage from SIGMA, OPR_R, COUNTR or all ones only (z486.sv
    # dly_fwd_mux). SF / ZF / AF / PF stay unchanged, as in the 386 routines.
    # 0F AF / 69 / 6B write SRCREG and the flags in the RNI delay slot, the successor's issue
    # cycle (data_unit.sv uc_flags, hardwired_control.sv jcc_unsafe); F6 / F7 write eAX_AL and
    # the flags in the RNI word, eDX_AH in the slot. check_fmul_words guards the 26 words.
    #   0F AF r,r  B10-B12   8 -> 3 cycles      0F AF r,m  B13-B17  10 -> 5
    #   69/6B r,r  B18-B1A   9 -> 3             69/6B r,m  B1B-B1F   9 -> 5
    #   F6/F7 r    B20-B23  13 -> 4             F6/F7 m    B24-B29  15 -> 6
    Patch(0xB10, "FMUL 0F AF r,r: MDTMP <- DSTREG, TMPB <- SRCREG (FMUL_LD)",
          copy_from=0x1B3, fields=dict(aluop=ALUJMP_FMUL_LD, alusrc=ALUSRC_SRCREG), fresh=True),
    Patch(0xB11, "FMUL 0F AF r,r: FMUL_GO (SIGMA <- the low product), RNI",
          copy_from=0x030, fields=dict(aluop=ALUJMP_FMUL_GO, op=0), fresh=True),
    Patch(0xB12, "FMUL 0F AF r,r: [slot] SRCREG <- SIGMA, CF/OF from the product",
          copy_from=0x030, fields=dict(src=SRC_SIGMA, dst=DEST_SRCREG,
                                       aluop=ALUJMP_USTEP_IMUL_FLAGS), fresh=True),
    Patch(0xB13, "FMUL 0F AF r,m: RD the operand (1BD without LDCNTR)",
          copy_from=0x1BD, fields=dict(aluop=ALUJMP_NOPMOVE, alusrc=ALUSRC_NONE), fresh=True),
    Patch(0xB14, "FMUL 0F AF r,m: TMPB <- SRCREG, DLY (1BE)",
          copy_from=0x1BE, fresh=True),
    Patch(0xB15, "FMUL 0F AF r,m: MDTMP <- OPR_R (1BF without JMP)",
          copy_from=0x1BF, fields=dict(aluop=ALUJMP_NOPMOVE, alusrc=ALUSRC_NONE), fresh=True),
    Patch(0xB16, "FMUL 0F AF r,m: FMUL_GO, RNI",
          copy_from=0x030, fields=dict(aluop=ALUJMP_FMUL_GO, op=0), fresh=True),
    Patch(0xB17, "FMUL 0F AF r,m: [slot] SRCREG <- SIGMA, CF/OF from the product",
          copy_from=0x030, fields=dict(src=SRC_SIGMA, dst=DEST_SRCREG,
                                       aluop=ALUJMP_USTEP_IMUL_FLAGS), fresh=True),
    Patch(0xB18, "FMUL 69/6B r,r: MDTMP <- IMM, TMPB <- DSTREG (FMUL_LD)",
          copy_from=0x1C4, fields=dict(aluop=ALUJMP_FMUL_LD, alusrc=ALUSRC_DSTREG), fresh=True),
    Patch(0xB19, "FMUL 69/6B r,r: FMUL_GO, RNI",
          copy_from=0x030, fields=dict(aluop=ALUJMP_FMUL_GO, op=0), fresh=True),
    Patch(0xB1A, "FMUL 69/6B r,r: [slot] SRCREG <- SIGMA, CF/OF from the product",
          copy_from=0x030, fields=dict(src=SRC_SIGMA, dst=DEST_SRCREG,
                                       aluop=ALUJMP_USTEP_IMUL_FLAGS), fresh=True),
    Patch(0xB1B, "FMUL 69/6B r,m: RD the operand (1C1 without LDCNTR and MDTMP <- IMM)",                         # (rdf)
          copy_from=0x1C1, fields=dict(aluop=ALUJMP_NOPMOVE, alusrc=ALUSRC_NONE, src=0x3F, dst=0x7F), fresh=True),
    Patch(0xB1C, "FMUL 69/6B r,m: MDTMP <- IMM, DLY (1C1's move); the entry with the early read",                # (rdf)
          copy_from=0x1C1, fields=dict(aluop=ALUJMP_NOPMOVE, alusrc=ALUSRC_NONE, bus=0x3F, sub=0), fresh=True),
    Patch(0xB1D, "FMUL 69/6B r,m: TMPB <- OPR_R (1C3 without PASS2)",
          copy_from=0x1C3, fields=dict(aluop=ALUJMP_NOPMOVE), fresh=True),
    Patch(0xB1E, "FMUL 69/6B r,m: FMUL_GO, RNI",
          copy_from=0x030, fields=dict(aluop=ALUJMP_FMUL_GO, op=0), fresh=True),
    Patch(0xB1F, "FMUL 69/6B r,m: [slot] SRCREG <- SIGMA, CF/OF from the product",
          copy_from=0x030, fields=dict(src=SRC_SIGMA, dst=DEST_SRCREG,
                                       aluop=ALUJMP_USTEP_IMUL_FLAGS), fresh=True),
    Patch(0xB20, "FMUL F6/F7 r: MDTMP <- DSTREG, TMPB <- EAX (FMUL_LD)",
          copy_from=0x1A5, fields=dict(aluop=ALUJMP_FMUL_LD, alusrc=ALUSRC_EAX), fresh=True),
    Patch(0xB21, "FMUL F6/F7 r: FMUL_GO",
          copy_from=0x030, fields=dict(aluop=ALUJMP_FMUL_GO), fresh=True),
    Patch(0xB22, "FMUL F6/F7 r: eAX_AL <- SIGMA, CF/OF and SIGMA <- the high product, RNI",
          copy_from=0x030, fields=dict(src=SRC_SIGMA, dst=DEST_eAX_AL,
                                       aluop=ALUJMP_USTEP_IMUL_FLAGS, op=0), fresh=True),
    Patch(0xB23, "FMUL F6/F7 r: [slot] eDX_AH <- SIGMA (the high product)",
          copy_from=0x030, fields=dict(src=SRC_SIGMA, dst=DEST_eDX_AH), fresh=True),
    Patch(0xB24, "FMUL F6/F7 m: RD the operand (1AF without LDCNTR and TMPB <- eAX_AL)",                         # (rdf)
          copy_from=0x1AF, fields=dict(aluop=ALUJMP_NOPMOVE, alusrc=ALUSRC_NONE, src=0x3F, dst=0x7F), fresh=True),
    Patch(0xB25, "FMUL F6/F7 m: TMPB <- eAX_AL, DLY (1AF's move); the entry with the early read",                # (rdf)
          copy_from=0x1AF, fields=dict(aluop=ALUJMP_NOPMOVE, alusrc=ALUSRC_NONE, bus=0x3F, sub=0), fresh=True),
    Patch(0xB26, "FMUL F6/F7 m: MDTMP <- OPR_R (1B1 without JMP)",
          copy_from=0x1B1, fields=dict(aluop=ALUJMP_NOPMOVE, alusrc=ALUSRC_NONE), fresh=True),
    Patch(0xB27, "FMUL F6/F7 m: FMUL_GO",
          copy_from=0x030, fields=dict(aluop=ALUJMP_FMUL_GO), fresh=True),
    Patch(0xB28, "FMUL F6/F7 m: eAX_AL <- SIGMA, CF/OF and SIGMA <- the high product, RNI",
          copy_from=0x030, fields=dict(src=SRC_SIGMA, dst=DEST_eAX_AL,
                                       aluop=ALUJMP_USTEP_IMUL_FLAGS, op=0), fresh=True),
    Patch(0xB29, "FMUL F6/F7 m: [slot] eDX_AH <- SIGMA (the high product)",
          copy_from=0x030, fields=dict(src=SRC_SIGMA, dst=DEST_eDX_AH), fresh=True),

    # ---- direct ALU usteps -------------------------------------------
    # Every hardwired ALU retire word owns its architectural write through one
    # destination encoding. This replaces the parallel RECIPE_COMMIT_ALU write
    # site while leaving SEQ/hardwired_off to execute the original slot writeback.
    Patch(0x003, "MOV r,r ustep: commit entry ALU result to DSTREG",
          fields=dict(dst=DEST_USTEP_ALU)),
    Patch(0x005, "MOV r,imm ustep: commit entry ALU result to DSTREG",
          fields=dict(dst=DEST_USTEP_ALU)),
    Patch(0x01D, "ALU r,r ustep: commit entry ALU result to DSTREG",
          fields=dict(dst=DEST_USTEP_ALU)),
    Patch(0x021, "INC/DEC/NOT/NEG r ustep: commit entry ALU result to DSTREG",
          fields=dict(dst=DEST_USTEP_ALU)),
    Patch(0x023, "ALU r,imm ustep: commit entry ALU result to DSTREG",
          fields=dict(dst=DEST_USTEP_ALU)),

    # ---- Load (MOV r,m) 4 -> 3 cycles --------------------------------------
    # The PIPT dcache returns the read data by 01A: with the modrm linear
    # registered at i_issue, the 019 RD is issued/accepted at i_first and
    # resp_valid lands the next cycle (01A).  The original routine then spends
    # two more cycles -- 01B (bare RNI) and 01C (the result write).  Fold RNI
    # into the 01A DLY (exactly POP's 0A0 "RNI DLY") and move the result write
    # up into 01B, the RNI delay slot.  01C becomes unreached.
    #   patched:  019 RD / 01A RNI DLY / 01B OPR_R->DSTREG
    #   was:      019 RD / 01A DLY / 01B RNI / 01C OPR_R->DSTREG
    Patch(0x01A, "MOV r,m load 4->3: 01A DLY -> RNI DLY (data is back by 01A)",
          fields=dict(op=0)),
    Patch(0x01B, "MOV r,m load 4->3: 01B RNI -> OPR_R->DSTREG (write in RNI delay slot)",
          copy_from=0x01C),

    # ---- ALU r,m 4 -> 3 cycles (M5 F-ALUM) --------------------------------
    # The base routine stages the memory operand through TMPB (029 OPR_R->TMPB)
    # only because the alusrc field has no OPR_R encoding.  The m,r CMPTST
    # forms (033/037) already read OPR_R directly via the source field; the
    # z486 hardware adds ALUSRC_OPR_R (0x0F, unused in the base CROM as a
    # consumed ALU source) to complete the symmetry for r,m.
    #   patched:  027 RD / 028 DLY / 029 DSTREG(op)OPR_R +-&|^ RNI / 02A slot SIGMA->DSTREG
    #   was:      027 RD / 028 DLY / 029 OPR_R->TMPB / 02A DSTREG(op)TMPB RNI / 02B slot
    # hardwired shape is unchanged (multi_ustep, commit_sel=ALU): the RNI word moves
    # one earlier, chainN keys on uc_next content, the ALU-commit sideband
    # keys on the RNI word's aluop.  SEQ/hardwired_off path speeds up identically.
    Patch(0x029, "ALU r,m 4->3: 029 = ALU DSTREG,OPR_R +-&|^ RNI (was OPR_R->TMPB)",
          copy_from=0x02A, fields=dict(alusrc=0x0F, dst=DEST_USTEP_ALU)),
    Patch(0x02A, "ALU r,m 4->3: 02A = SIGMA->DSTREG (slot writeback; was the ALU word)",
          copy_from=0x02B),

    # ---- CMP r,m 4 -> 3 cycles (M5 F-ALUM, CMPTST flavor) ------------------
    #   patched:  02C RD / 02D DLY / 02E DSTREG,OPR_R CMPTST RNI / 02F blank slot
    #   was:      02C RD / 02D DLY / 02E OPR_R->TMPB / 02F DSTREG,TMPB CMPTST RNI
    # Only 3A/3B (CMP r,m, group 0x05) enter 02C; CMP m,r (38/39, group 0x04)
    # has its own already-folded routine at 035.  02F must become a blank slot
    # word: the old CMPTST there would redo flags from stale TMPB in SEQ mode.
    Patch(0x02E, "CMP r,m 4->3: 02E = CMPTST DSTREG,OPR_R RNI (was OPR_R->TMPB)",
          copy_from=0x02F, fields=dict(alusrc=0x0F)),
    Patch(0x02F, "CMP r,m 4->3: 02F = blank slot (was the CMPTST word)",
          copy_from=0x030),

    # ---- ALU m,r / m,imm RMW 6 -> 4 cycles (M5 F-RMW) ----------------------
    # Retime into the INC/DEC-m shape (04E/04F/050), which the base CROM
    # already uses: move the JMP WRITE_RESULT up into the DLY word (fires at
    # DLY release), and do the ALU in the jump delay slot reading OPR_R
    # directly via the source field (dst port = the memory operand, correct
    # m,r operand order).  The shared 046 SIGMA->OPR_W+WR+RNI / 047 DLY tail
    # and the 04A/039 FLGSBA restart backup are untouched, so write-fault
    # restart semantics are identical.  Stays SEQ (not hardwired-classified).
    #   patched:  04A FLGSBA+RD / 04B DLY+JMP(046) / 04C OPR_R,SRCREG +-&|^ / 046 WR+RNI / 047
    #   was:      04A FLGSBA+RD / 04B DLY / 04C OPR_R->TMPB+JMP / 04D TMPB,SRCREG / 046 / 047
    # Jump offset: reljump target = uaddr + sext6(alusrc) with uaddr already
    # at word+1, so 04B: 0x46-0x4C = -6 = 0x3A; 03A: 0x46-0x3B = +11 = 0x0B.
    Patch(0x04B, "ALU m,r 6->4: 04B = DLY + JMP WRITE_RESULT (was pure DLY)",
          fields=dict(aluop=0x5A, alusrc=0x3A)),
    Patch(0x04C, "ALU m,r 6->4: 04C = OPR_R,SRCREG +-&|^ in jump delay slot (04D unreached)",
          copy_from=0x04D, fields=dict(src=0x2D)),
    Patch(0x03A, "ALU m,i 6->4: 03A = DLY + JMP WRITE_RESULT (was pure DLY)",
          fields=dict(aluop=0x5A, alusrc=0x0B)),
    Patch(0x03B, "ALU m,i 6->4: 03B = OPR_R,IMM +-&|^ in jump delay slot (03C unreached)",
          copy_from=0x03C, fields=dict(src=0x2D)),

    # P2i Lab, step 1 of C2: the short #GP(0) prologue (gp0)
    Patch(0xAB8, "#GP(0) G0: EIP <- TMPeIP, SCNTFF", copy_from=0x894, fields=dict(aluop=0x2C), fresh=True),
    Patch(0xAB9, "#GP(0) G1: ESP <- TMPeSP, SINTHW", copy_from=0x89A, fields=dict(aluop=0x32, alusrc=0x3F), fresh=True),
    Patch(0xABA, "#GP(0) G2: BITS32", copy_from=0x8A1, fresh=True),
    Patch(0xABB, "#GP(0) G3: SIGMA = 0 - FFFF0000h = 00010000h (RF)", copy_from=0x865, fields=dict(src=0x38, alusrc=0x27, aluop=0x0E), fresh=True),
    Patch(0xABC, "#GP(0) G4: EFLAGS <- FLAGSB, SIGMA = FLAGSB OR 10000h", copy_from=0x892, fields=dict(aluop=0x09, alusrc=0x1E), fresh=True),
    Patch(0xABD, "#GP(0) G5: EFLAGS <- SIGMA (RF set), SIGMA = 60h (event_control.sv names this word)",
          copy_from=0x899, fields=dict(alusrc=0x28), fresh=True),
    Patch(0xABE, "#GP(0) G6: LJUMP 8B2", copy_from=0x8A0, fields=dict(aluop=0x71, alusrc=0x32), fresh=True),
    Patch(0xABF, "#GP(0) G7: SIGMA = 60h + 8 = 13 * 8, the gate (delay slot)", copy_from=0x896, fields=dict(alusrc=0x19), fresh=True),
    Patch(0xA99, "INT n (V86, IOPL < 3): LJUMP AB8, #GP(0)", copy_from=0x808, fields=dict(src=0x2A, alusrc=0x38)),
    Patch(0xA9A, "INT n (V86, IOPL < 3): TMPF <- 0, SERRCF (delay slot)", copy_from=0x845, fields=dict(dst=0x0F, src=0x38)),
    Patch(0x7FD, "CLI STI PUSHF POPF (V86, IOPL < 3; CLI STI at level 3): LJUMP AB8, #GP(0)", copy_from=0x808, fields=dict(src=0x2A, alusrc=0x38)),
    Patch(0x7FE, "... TMPF <- 0, SERRCF (delay slot)", copy_from=0x845, fields=dict(dst=0x0F, src=0x38)),
    Patch(0x801, "IRET (V86, IOPL < 3): LJUMP AB8, #GP(0)", copy_from=0x808, fields=dict(src=0x2A, alusrc=0x38)),
    Patch(0x802, "... TMPF <- 0, SERRCF (delay slot)", copy_from=0x845, fields=dict(dst=0x0F, src=0x38)),
    Patch(0x845, "a privileged instruction (LJMPNP 844): LJUMP AB8, #GP(0)", copy_from=0x808, fields=dict(src=0x2A, alusrc=0x38)),
    Patch(0x846, "... TMPF <- 0, SERRCF (delay slot)", copy_from=0x845, fields=dict(dst=0x0F, src=0x38)),
    Patch(0xAD6, "a refused port (protection.sv TST_PORTIO_BIT): LJUMP AB8, #GP(0)", copy_from=0x808, fields=dict(src=0x2A, alusrc=0x38), fresh=True),
    Patch(0xAD7, "... TMPF <- 0, SERRCF (delay slot)", copy_from=0x845, fields=dict(dst=0x0F, src=0x38), fresh=True),

    # P2i Lab, step 2 of C2: the handler's code segment and SS0's descriptor in line (gpc)
    Patch(0x8C9, "286 gate: JMP 8D4 (was 8D3)", fields=dict(alusrc=0x0A)),
    Patch(0x8CD, "386 gate: SIGMA = EFLAGS AND FFFFBFFFh (was 8CE)", copy_from=0x8CE, fields=dict(alusrc=0x1E)),
    Patch(0x8CE, "386 gate: EFLAGS <- SIGMA (NT = 0), CMISC2 (8CF and 8CD's command)", copy_from=0x8CF, fields=dict(aluop=0x3C)),
    Patch(0x8CF, "386 gate: SLCTR <- the selector, its test, DLY (was 8D1)", copy_from=0x8D1),
    Patch(0x8D0, "386 gate: IND = selector + 4 (A88)", copy_from=0x5C9),
    Patch(0x8D1, "386 gate: RD_D the high dword (A89), LCALL A8B", copy_from=0x581, fields=dict(aluop=0x70, src=0x2A, alusrc=0x0B, bus=0x07)),
    Patch(0x8D2, "386 gate: delay slot: DLY, IND -= 4 (A8A)", copy_from=0x5CB),
    Patch(0x8D3, "386 gate: PROTUN <- the selector, BITS32, the limit, DLY (was 8D2)", copy_from=0x8D2),
    Patch(0x8D7, "same level: IND = the handler; conforming code takes the CPL (was 8D3's command)", fields=dict(aluop=0x6B, alusrc=0x2D)),
    Patch(0x606, "inner level: LCALL LDD486", fields=dict(src=0x2A, alusrc=0x08)),

    # P2i Lab, step 3 of C2: eleven words of every fault (gpf)
    Patch(0x893, "fault: TMPD <- SIGMA, JTSSAF 898 (was 89A)", fields=dict(alusrc=0x04)),
    Patch(0x894, "fault: EIP <- TMPeIP, SINTHW (was ICESIG; the delay slot)", fields=dict(aluop=0x32)),
    Patch(0x895, "fault: SIGMA = 0 - FFFF0000h = 00010000h (RF)", copy_from=0x865, fields=dict(src=0x38, alusrc=0x27, aluop=0x0E)),
    Patch(0x896, "fault: SIGMA = EFLAGS OR 10000h (was 898)", copy_from=0x898, fields=dict(alusrc=0x1E)),
    Patch(0x897, "fault: EFLAGS <- SIGMA, SIGMA = TMPD (was 899)", copy_from=0x899),
    Patch(0x898, "fault: ESP <- TMPeSP, CTSSAF (89A and 89B)", copy_from=0x89A, fields=dict(aluop=0x3A, alusrc=0x3F)),
    Patch(0x899, "fault: JREP 882 (was 89C)", copy_from=0x89C, fields=dict(alusrc=0x28)),
    Patch(0x89A, "fault: TMPD <- SIGMA, BITSDE (was 89D; the delay slot)", copy_from=0x89D),
    Patch(0x89B, "fault: LJMPP 8B0 (as 8A0)", copy_from=0x8A0),
    Patch(0x89C, "fault: BITS32 (as 8A1; the delay slot)", copy_from=0x8A1),
    Patch(0x89D, "fault: LJMP86 8B0 (as 8A2); its delay slot is 89E, SINTHW", copy_from=0x8A2),
]


# Current hardwired routines and their bounded target recipes. `legacy` is
# descriptive: it records the current general-sequencer control paths.
# `targets` are explicit recipes and must contain 1..3 logical
# usteps.  A memory ustep may hold for completion, absorbing legacy DLY/JMP
# plumbing without increasing the target step count.
HARDWIRED_RECIPES = [
    Recipe("nop", 0x9C9, EarlyKind.NONE,
           ((0x9C9,),), ((0x9C9,),), "none", "reclaim"),
    Recipe("mov-r-r", 0x003, EarlyKind.NONE,
           ((0x003, 0x004),), ((0x003,),), "alu-dst", "reclaim", ("src",)),
    Recipe("mov-r-imm", 0x005, EarlyKind.NONE,
           ((0x005, 0x006),), ((0x005,),), "alu-dst", "reclaim"),
    Recipe("alu-r-r", 0x01D, EarlyKind.NONE,
           ((0x01D, 0x01E),), ((0x01D,),), "alu-dst/flags", "reclaim",
           ("dst", "src", "flags-adc-sbb")),
    Recipe("cmp-test-r-r", 0x01F, EarlyKind.NONE,
           ((0x01F, 0x020),), ((0x01F,),), "flags", "reclaim", ("dst", "src")),
    Recipe("inc-dec-not-neg-r", 0x021, EarlyKind.NONE,
           ((0x021, 0x022),), ((0x021,),), "alu-dst/flags", "reclaim", ("dst",)),
    Recipe("alu-r-imm", 0x023, EarlyKind.NONE,
           ((0x023, 0x024),), ((0x023,),), "alu-dst/flags", "reclaim",
           ("dst", "flags-adc-sbb")),
    Recipe("cmp-test-r-imm", 0x025, EarlyKind.NONE,
           ((0x025, 0x026),), ((0x025,),), "flags", "reclaim", ("dst",)),
    Recipe("lea", 0x0B9, EarlyKind.EA,
           ((0x0B9, 0x0BA),), ((0x0B9,),), "src-reg", "reclaim", ("ea",)),

    Recipe("shift-r-imm", 0x0F9, EarlyKind.NONE,
           ((0x0F9, 0x0FA, 0x0FB),), ((0x0F9, 0x0FA),), "shift-dst/flags",
           "reclaim", ("dst",)),
    Recipe("shift-r-cl", 0x0FF, EarlyKind.NONE,
           ((0x0FF, 0x100, 0x101),), ((0x0FF, 0x100),), "shift-dst/flags",
           "reclaim", ("dst", "ecx")),
    Recipe("shxd-r-imm", 0x0FC, EarlyKind.NONE,
           ((0x0FC, 0x0FD, 0x0FE),), ((0x0FC, 0x0FD),), "shift-dst/flags",
           "reclaim", ("dst", "src")),
    Recipe("shxd-r-cl", 0x102, EarlyKind.NONE,
           ((0x102, 0x103, 0x104),), ((0x102, 0x103),), "shift-dst/flags",
           "reclaim", ("dst", "src", "ecx")),
    Recipe("shift-r-one", 0x105, EarlyKind.NONE,
           ((0x105, 0x106, 0x107),), ((0x105, 0x106),), "shift-dst/flags",
           "reclaim", ("dst",)),
    Recipe("szext-r-16", 0x1E8, EarlyKind.NONE,
           ((0x1E8, 0x1E9, 0x1EA),), ((0x1E8, 0x1E9),), "sigma-src", "reclaim",
           ("dst",)),
    Recipe("szext-r-32", 0x1F0, EarlyKind.NONE,
           ((0x1F0, 0x1F1, 0x1F2),), ((0x1F0, 0x1F1),), "sigma-src", "reclaim",
           ("dst",)),

    Recipe("store-r", 0x013, EarlyKind.STORE,
           ((0x013, 0x014),), ((0x013,),), "store", "retain", ("ea", "src")),
    Recipe("store-imm", 0x015, EarlyKind.STORE,
           ((0x015, 0x016),), ((0x015,),), "store", "retain", ("ea",)),
    Recipe("load-r", 0x019, EarlyKind.LOAD,
           ((0x019, 0x01A, 0x01B),), ((0x019, 0x01A),), "mem-dst", "retain",
           ("ea",)),
    Recipe("alu-r-m", 0x027, EarlyKind.LOAD,
           ((0x027, 0x028, 0x029, 0x02A),), ((0x027, 0x029),), "alu-dst/flags",
           "reclaim", ("ea", "dst", "flags-adc-sbb")),
    Recipe("cmp-r-m", 0x02C, EarlyKind.LOAD,
           ((0x02C, 0x02D, 0x02E, 0x02F),), ((0x02C, 0x02E),), "flags",
           "reclaim", ("ea",)),
    Recipe("cmp-test-m-imm", 0x031, EarlyKind.LOAD,
           ((0x031, 0x032, 0x033, 0x034),), ((0x031, 0x033),), "flags",
           "reclaim", ("ea",)),
    Recipe("cmp-test-m-r", 0x035, EarlyKind.LOAD,
           ((0x035, 0x036, 0x037, 0x038),), ((0x035, 0x037),), "flags",
           "reclaim", ("ea", "src")),
    Recipe("rmw-m-imm", 0x039, EarlyKind.RMW,
           ((0x039, 0x03A, 0x03B, 0x046, 0x047),), ((0x039, 0x03B, 0x046),),
           "store/flags", "retain", ("ea",)),
    Recipe("rmw-m-r", 0x04A, EarlyKind.RMW,
           ((0x04A, 0x04B, 0x04C, 0x046, 0x047),), ((0x04A, 0x04C, 0x046),),
           "store/flags", "retain", ("ea", "src")),
    Recipe("szext-m-16", 0x1EB, EarlyKind.LOAD,
           ((0x1EB, 0x1EC, 0x1ED, 0x1EE, 0x1EF),), ((0x1EB, 0x1ED, 0x1EE),),
           "sigma-src", "reclaim", ("ea",)),
    Recipe("szext-m-32", 0x1F3, EarlyKind.LOAD,
           ((0x1F3, 0x1F4, 0x1F5, 0x1F6, 0x1F7),), ((0x1F3, 0x1F5, 0x1F6),),
           "sigma-src", "reclaim", ("ea",)),

    Recipe("jcc-rel", 0x065, EarlyKind.BRANCH,
           ((0x065, 0x066), (0x065, 0x067, 0x068)),
           ((0x065,), (0x065, 0x068)), "eip", "conditional", ("flags",), True),
    Recipe("jmp-rel", 0x06A, EarlyKind.BRANCH,
           ((0x06A, 0x06B, 0x06C, 0x067, 0x068),), ((0x06A, 0x068),),
           "eip", "reclaim"),
    Recipe("call-rel", 0x075, EarlyKind.STACK,
           ((0x075, 0x076, 0x077, 0x078, 0x067, 0x068),),
           ((0x075, 0x077, 0x068),), "store/esp/eip", "reclaim", ("stack",)),
    Recipe("ret-near", 0x072, EarlyKind.STACK,
           ((0x072, 0x073, 0x074, 0x06B, 0x06C, 0x067, 0x068),),
           ((0x072, 0x074, 0x068),), "esp/eip", "reclaim", ("stack",)),
    Recipe("push-r", 0x086, EarlyKind.STACK,
           ((0x086, 0x087),), ((0x086,),), "store/esp", "retain", ("stack", "dst")),
    Recipe("push-seg", 0x09B, EarlyKind.STACK,
           ((0x09B, 0x09C),), ((0x09B,),), "store/esp", "retain", ("stack",)),
    Recipe("push-imm", 0x09D, EarlyKind.STACK,
           ((0x09D, 0x09E),), ((0x09D,),), "store/esp", "retain", ("stack",)),
    Recipe("pop-r", 0x09F, EarlyKind.STACK,
           ((0x09F, 0x0A0, 0x0A1),), ((0x09F, 0x0A0),), "mem-dst/esp", "retain",
           ("stack",)),
]


OVERLAY_RECIPES = [
    OverlayRecipe("x87-m32-load", 0x4D7, 0x9C5, EarlyKind.LOAD,
                  (0x9C5, 0x9C6), OverlayQualifier.X87_M32_FLOAT,
                  RecipeAction.X87_OVERLAY, "x87-direct-m32",
                  ("ea", "paging", "x87-order")),
    OverlayRecipe("x87-m64-load", 0x4DB, 0x9F6, EarlyKind.LOAD,
                  (0x9F6, 0x9F7, 0x9F8, 0x9F9, 0x9FA), OverlayQualifier.X87_M64_FLOAT,
                  RecipeAction.X87_OVERLAY, "x87-direct-m64",
                  ("ea", "paging", "x87-order")),
    OverlayRecipe("x87-reg", 0x4C1, 0x9D1, EarlyKind.NONE,
                  (0x9D1, 0x9D2), OverlayQualifier.X87_REG,
                  RecipeAction.X87_OVERLAY, "x87-direct-reg",
                  ("x87-order",)),
    OverlayRecipe("x87-st-m32", 0x53C, 0x9D3, EarlyKind.SEQ,
                  (0x9D3, 0x9D4, 0x9D5, 0x9D6, 0x9D7, 0x9D8), OverlayQualifier.X87_ST_M32,
                  RecipeAction.X87_OVERLAY, "x87-direct-store",
                  ("ea", "paging", "x87-order"), True),
    OverlayRecipe("x87-st-m64", 0x540, 0xA00, EarlyKind.SEQ,
                  (0xA00, 0xA01, 0xA02, 0xA03, 0xA04, 0xA05, 0xA06, 0xA07, 0xA08), OverlayQualifier.X87_ST_M64,
                  RecipeAction.X87_OVERLAY, "x87-direct-store64",
                  ("ea", "paging", "x87-order"), True),
    OverlayRecipe("x87-fnstsw-ax", 0x3DA, 0xA10, EarlyKind.NONE,
                  (0xA10, 0xA11, 0xA12, 0xA13, 0xA14), OverlayQualifier.X87_FNSTSW_AX,
                  RecipeAction.X87_OVERLAY, "x87-direct-status",
                  ("x87-order",), True),
    OverlayRecipe("x87-fnst-m16", 0x3D9, 0xA18, EarlyKind.SEQ,
                  (0xA18, 0xA19, 0xA1A, 0xA1B, 0xA1C), OverlayQualifier.X87_FNST_M16,
                  RecipeAction.X87_OVERLAY, "x87-direct-status16",
                  ("ea", "paging", "x87-order"), True),
    OverlayRecipe("x87-st-m80", 0x538, 0xA30, EarlyKind.SEQ,
                  (0xA30, 0xA31, 0xA32, 0xA33, 0xA34, 0xA35, 0xA36, 0xA37, 0xA38, 0xA39,
                   0xA3A, 0xA3B, 0xA3C, 0xA3D, 0xA3E, 0xA3F, 0xA40), OverlayQualifier.X87_ST_M80,
                  RecipeAction.X87_OVERLAY, "x87-direct-store80",
                  ("ea", "paging", "x87-order"), True),
    OverlayRecipe("x87-m80-load", 0x4D3, 0xA48, EarlyKind.LOAD,
                  (0xA48, 0xA49, 0xA4A, 0xA4B, 0xA4C, 0xA4D, 0xA4E), OverlayQualifier.X87_M80_LOAD,
                  RecipeAction.X87_OVERLAY, "x87-direct-m80",
                  ("ea", "paging", "x87-order")),
    OverlayRecipe("x87-fldcw", 0x4DF, 0xA20, EarlyKind.SEQ,
                  (0xA20, 0xA21), OverlayQualifier.X87_FLDCW,
                  RecipeAction.X87_OVERLAY, "x87-direct-ldcw",
                  ("ea", "paging", "x87-order")),
    OverlayRecipe("x87-m16-int", 0x4E0, 0xB50, EarlyKind.SEQ,
                  (0xB50, 0xB51), OverlayQualifier.X87_M16_INT,
                  RecipeAction.X87_OVERLAY, "x87-direct-m16",
                  ("ea", "paging", "x87-order")),
    OverlayRecipe("rmw-m-r-fast", 0x04A, 0x9CB, EarlyKind.RMW,
                  (0x9CB, 0x9CC, 0x9CD), OverlayQualifier.RMW_MEMORY,
                  RecipeAction.RMW_FAST, "store/flags",
                  ("ea", "paging", "store-order"), True),
    OverlayRecipe("rmw-m-imm-fast", 0x039, 0xA7C, EarlyKind.RMW,                               # P2i Lab (rmwi)
                  (0xA7C, 0xA7D, 0xA7E), OverlayQualifier.RMW_MEMORY,
                  RecipeAction.RMW_FAST, "store/flags",
                  ("ea", "paging", "store-order"), True),
    OverlayRecipe("shift-m-imm-fast", 0x11E, 0xAD8, EarlyKind.RMW,                             # P2i Lab (shm)
                  (0xAD8, 0xAD9, 0xADA, 0xADB), OverlayQualifier.RMW_MEMORY,
                  RecipeAction.RMW_FAST, "store/flags",
                  ("ea", "paging", "store-order"), True),
    OverlayRecipe("shift-m-one-fast", 0x12A, 0xADC, EarlyKind.RMW,                             # P2i Lab (shm)
                  (0xADC, 0xADD, 0xADE, 0xADF), OverlayQualifier.RMW_MEMORY,
                  RecipeAction.RMW_FAST, "store/flags",
                  ("ea", "paging", "store-order"), True),
    OverlayRecipe("shift-m-cl-fast", 0x12D, 0xAF9, EarlyKind.RMW,                             # P2i Lab (shm)
                  (0xAF9, 0xAFA, 0xAFB, 0xAFC), OverlayQualifier.RMW_MEMORY,
                  RecipeAction.RMW_FAST, "store/flags",
                  ("ea", "paging", "store-order"), True),
    OverlayRecipe("push-m-fast", 0x081, 0x082, EarlyKind.RMW,                                  # P2i Lab (rdf)
                  (0x082, 0x083), OverlayQualifier.RMW_MEMORY,
                  RecipeAction.RMW_FAST, "esp/store",
                  ("ea", "paging")),
    OverlayRecipe("call-m-fast", 0x07C, 0xA75, EarlyKind.RMW,                                  # P2i Lab (rdf)
                  (0xA75, 0xA76, 0xA77, 0xA72, 0xA73), OverlayQualifier.RMW_MEMORY,
                  RecipeAction.RMW_FAST, "eip/esp/store",
                  ("ea", "paging")),
    OverlayRecipe("jmp-m-fast", 0x06F, 0xAFD, EarlyKind.RMW,                                   # P2i Lab (rdf)
                  (0xAFD, 0xAFE, 0xA79), OverlayQualifier.RMW_MEMORY,
                  RecipeAction.RMW_FAST, "eip",
                  ("ea", "paging")),
    OverlayRecipe("lods-fast", 0x25A, 0xAE0, EarlyKind.RMW,                                    # P2i Lab (lods3)
                  (0xAE0, 0xAE1), OverlayQualifier.ALWAYS,
                  RecipeAction.RMW_FAST, "eax/esi",
                  ("ea", "paging")),
    OverlayRecipe("rmw-unary-fast", 0x04E, 0x9CE, EarlyKind.RMW,
                  (0x9CE, 0x9CF, 0x9D0), OverlayQualifier.RMW_UNARY,
                  RecipeAction.RMW_FAST, "store/flags",
                  ("ea", "paging", "store-order"), True),
]

# Semantic execution actions for ordinary generated microcode entries.  Keep
# literal entry addresses in this generated decode table; execution registers
# and consumes only the action.
# P2i Lab (x87rf1, the Fast core): alternate entries of a qualified overlay, entered by the decoder
# in the Fast core only. ucode_recipes.svh gives them their overlay's fallback entry, action, early
# kind and metadata under `ifdef P2I_CORE_FAST; their word carries that early kind
# (annotate_recipes), is an RNI word (a one-word overlay) and the next word is not.
# P2i Lab (m64x, st4): or the first of three words (B38, B34, B3C): not RNI, RNI, not RNI.
# (st8: or the first of four words, B40.) A fallback goes to the overlay's own routine, or to the words of OVERLAY_ALIAS_FALLBACK.
# (x80: D38, FLD m80, and D40, FSTP m80: five words, the fourth one RNI.)
OVERLAY_ALIASES = {0xB30: 0x9D1, 0xB34: 0x9D3, 0xB38: 0x9F6, 0xB3C: 0xA10, 0xB40: 0xA00,      # (B34: st4, B3C: sw3, B40: st8)
                   0xD38: 0xA48, 0xD40: 0xA30,
                   0xB14: 0x9CB, 0xB1C: 0x9CB, 0xB25: 0x9CB}                                                # (x80)
OVERLAY_ALIAS_FALLBACK = {0xB40: 0xB44, 0xD38: 0xD50, 0xD40: 0xD45, 0xB14: 0xB13, 0xB1C: 0xB1B, 0xB25: 0xB24}      # (rdf: B14, B1C, B25)
# P2i Lab (loop1): one-word entries that the decoder describes itself (no recipe here): the early kind of their word.
DECODER_ENTRIES = {0xB5B: EarlyKind.BRANCH, 0xB5D: EarlyKind.BRANCH, 0xD3E: EarlyKind.NONE}


# P2i Lab (rdf): overlays whose first word changes IND: their ways back
OVERLAY_FALLBACK = {0x082: 0xB56, 0xA75: 0x1D6}


def overlay_alias_base(alias: int) -> "OverlayRecipe":
    return next(r for r in OVERLAY_RECIPES if r.entry == OVERLAY_ALIASES[alias])


ENTRY_ACTIONS = {
    0x9C7: RecipeAction.INVLPG,
}

# P2i Lab (timing study 6, str-p1): microcode reads whose next word may run in the read's resolve
# cycle while the read's translation is not known yet (data_access.sv ucrd_next_scratch). An
# explicit list, the string reads of MOVS and CMPS: REP MOVS 1FD / 201, MOVS 212, REP CMPS 220 /
# 222, CMPS 22C / 22E. Each is checked against the final ROM (resolve_scratch_problems), so a
# microcode patch that moves or changes one of them stops this script:
#   the read       bus RD, op 7 (no RNI or RPT), ALU NOPMOVE or DECNTR (no jump), and the word
#                  before it ADD or NOPMOVE (no jump: the read is no delay slot, so the word that
#                  follows it in execution is the next address);
#   the next word  op 7 (no RNI, RPT or WIO), bus none or IND_SRC (no bus operation), destination
#                  DES_ES, DES_OS (IND's segment), TMPC or none, ALU ADD or NOPMOVE (SIGMA and the
#                  microcode flags only: no jump, no EFLAGS write), and no OPR_R read if it is a
#                  DLY (the read's data may not be there yet).
# Every fault entry sets IND, SIGMA (any_fault clears it) and TMPC up again before reading them,
# and tests the microcode flags only after ALU ops of its own; REP MOVS's SREPF fix-up (882-88C)
# reads COUNTR, ECX, ESI and EDI only. The LODS (252, 25B) and SCAS (23D, 248) reads pass the same
# rule but are not listed (str-p1 does not cover them; str-p3 rewrites 235-243). Never list a
# SCAS read whose next word writes EDI (str-p3's 23A / 23B).
# P2i Lab (fmv): and B49, the first read of REP MOVS's short loop (bus RD_FMV, ALU ADD: SIGMA only).
# P2i Lab (seg1, 2026-12-22): and the first read of a descriptor, its high dword (A89, 5CA, and the callers in line, where the LCALL
# stands in the read's word: the next word is its delay slot): the next word waits for the data and takes 4 off IND, nothing else.
RESOLVE_SCRATCH_READS = (0x1FD, 0x201, 0x212, 0x220, 0x222, 0x22C, 0x22E, 0xB49,
                         0xA89, 0x5CA, 0xB63, 0xB6B, 0xB73, 0xB83, 0xB8B, 0xB93, 0xB9D, 0xBA7,
                         0xBCB, 0xBD7, 0xBE7, 0xBF5, 0xAEF, 0x692,
                         0x8D1)                                                          # (gp0) an event's code segment
RS_BUS_NONE, RS_BUS_RD, RS_BUS_IND_SRC, RS_BUS_RD_FMV = 0x3F, 0x16, 0x25, 0x21
RS_BUS_RD_D, RS_BUS_IND_PLUS, RS_ALU_LCALL, RS_ALUSRC_NEG4 = 0x07, 0x1F, 0x70, 0x37      # P2i Lab (seg1)
RS_DEST_SCRATCH = (0x60, 0x5D, 0x0C, 0x7F)   # DES_ES, DES_OS, TMPC, none
RS_ALU_ADD, RS_ALU_NOPMOVE, RS_ALU_DECNTR = 0x0C, 0x7F, 0x3F
RS_SRC_OPR_R, RS_ALUSRC_OPR_R = 0x2D, 0x0F


def resolve_scratch_problems(words: list[int], addr: int) -> list[str]:
    """Why the read at addr may not let its next word run in its resolve cycle (empty: it may)."""
    rd, nxt, prev = words[addr], words[addr + 1], words[addr - 1]
    problems = []
    descr = get_field(rd, "bus") == RS_BUS_RD_D          # P2i Lab (seg1)
    if get_field(rd, "bus") not in (RS_BUS_RD, RS_BUS_RD_FMV, RS_BUS_RD_D):
        problems.append("the word is not a RD")
    if get_field(rd, "op") != 7:
        problems.append("the read has an RNI or RPT op")
    if get_field(rd, "aluop") not in ((RS_ALU_ADD,) if get_field(rd, "bus") == RS_BUS_RD_FMV
                                      else (RS_ALU_NOPMOVE, RS_ALU_LCALL) if descr
                                      else (RS_ALU_NOPMOVE, RS_ALU_DECNTR)):
        problems.append("the read's ALU field may jump")
    if get_field(prev, "aluop") not in (RS_ALU_ADD, RS_ALU_NOPMOVE):
        problems.append("the word before the read may jump (the read would be a delay slot)")
    if get_field(nxt, "op") != 7:
        problems.append("the next word has an RNI, RPT or WIO op")
    if get_field(nxt, "bus") not in ((RS_BUS_IND_PLUS,) if descr else (RS_BUS_NONE, RS_BUS_IND_SRC)):
        problems.append("the next word has a bus operation")
    if descr and (get_field(nxt, "aluop") != RS_ALU_NOPMOVE or get_field(nxt, "alusrc") != RS_ALUSRC_NEG4 or
                  get_field(nxt, "sub") != 0 or get_field(nxt, "dst") != 0x7F or get_field(nxt, "src") != 0x3F):
        problems.append("the word behind a descriptor's read is not DLY, IND -= 4 alone")
    if get_field(nxt, "dst") not in RS_DEST_SCRATCH:
        problems.append("the next word writes more than IND's segment, TMPC or nothing")
    if get_field(nxt, "aluop") not in (RS_ALU_ADD, RS_ALU_NOPMOVE):
        problems.append("the next word's ALU field is not ADD or NOPMOVE")
    if get_field(nxt, "sub") == 0 and (get_field(nxt, "src") == RS_SRC_OPR_R or
                                       get_field(nxt, "alusrc") == RS_ALUSRC_OPR_R):
        problems.append("the next word is a DLY that reads OPR_R")
    return problems


# P2i Lab (far2): JSEGOK jumps when a return to an outer level leaves the data segments as they are. Its code was JICEWT's, which never
# jumped: seven words of the 80386 carried it.
# (tsslim) 669 and 747: a new TSS that is long enough; the words in front of them (668, 746, 721) must have bit 7 of their address clear (z486.sv segs_ok_r).
JSEGOK, JSEGOK_WORDS = 0x5E, (0x669, 0x695, 0x747)


def validate_resolve_scratch(words: list[int]) -> None:
    found = tuple(a for a, w in enumerate(words) if get_field(w, "aluop") == JSEGOK)
    if found != JSEGOK_WORDS:
        raise ValueError("JSEGOK in the words " + ", ".join(f"{a:03X}" for a in found))
    if len(set(RESOLVE_SCRATCH_READS)) != len(RESOLVE_SCRATCH_READS):
        raise ValueError("RESOLVE_SCRATCH_READS lists a read twice")
    for addr in RESOLVE_SCRATCH_READS:
        if not 1 <= addr < ROM_DEPTH - 1:
            raise ValueError(f"resolve-scratch read 0x{addr:03X} is out of the ROM")
        problems = resolve_scratch_problems(words, addr)
        if problems:
            raise ValueError(f"resolve-scratch read 0x{addr:03X}: " + "; ".join(problems))


def render_resolve_scratch_svh(words: list[int]) -> list[str]:
    validate_resolve_scratch(words)
    reads = ", ".join(f"12'h{addr:03X}" for addr in RESOLVE_SCRATCH_READS)
    return [
        "// P2i Lab (timing study 6, str-p1): the microcode reads whose next word may run in the",
        "// read's resolve cycle before the read's translation is known (data_access.sv",
        "// ucrd_next_scratch): RESOLVE_SCRATCH_READS of scripts/ucode_optimize.py, each checked",
        "// there against the ROM. The next word writes only IND (with its segment), SIGMA (and",
        "// the microcode flags) or TMPC, with no RNI, bus operation or jump.",
        "function automatic logic ucrd_resolve_scratch(input logic [11:0] a);",
        "    case (a)",
        f"        {reads}:",
        "            ucrd_resolve_scratch = 1'b1;",
        "        default:",
        "            ucrd_resolve_scratch = 1'b0;",
        "    endcase",
        "endfunction",
        "",
    ]


def render_resolve_scratch_manifest(words: list[int]) -> list[str]:
    validate_resolve_scratch(words)
    lines = [
        "## Reads whose next word may run in the resolve cycle",
        "",
        "`RESOLVE_SCRATCH_READS` (data_access.sv `ucrd_next_scratch`, timing study 6 str-p1): the",
        "next word writes only IND (with its segment), SIGMA (and the microcode flags) or TMPC,",
        "with no RNI, bus operation or jump.",
        "",
        "| read | read word | next word |",
        "| ---: | --- | --- |",
    ]
    for addr in RESOLVE_SCRATCH_READS:
        lines.append(f"| `{addr:03X}` | `{words[addr]:010X}` | `{words[addr + 1]:010X}` |")
    lines += ["", f"Reads: {len(RESOLVE_SCRATCH_READS)}.", ""]
    return lines


def read_words(path: Path) -> list[int]:
    words: list[int] = []
    for lineno, raw in enumerate(path.read_text().splitlines(), start=1):
        line = raw.split('//', 1)[0].split('#', 1)[0].strip()
        if not line:
            continue
        word = int(line, 16)
        if not 0 <= word < (1 << UCODE_BITS):
            raise ValueError(f"{path}:{lineno}: word out of {UCODE_BITS}-bit range: 0x{word:x}")
        words.append(word)
    if len(words) != BASE_DEPTH:
        raise ValueError(f"{path}: expected {BASE_DEPTH} words, found {len(words)}")
    # Words beyond the extracted CROM start as the CROM's unused-word value.
    return words + [(1 << UCODE_BITS) - 1] * (ROM_DEPTH - BASE_DEPTH)


def render_hex(words: list[int]) -> str:
    return ''.join(f"{w:010X}\n" for w in words)


def render_mif(words: list[int]) -> str:
    lines = [f"WIDTH={ROM_BITS};", f"DEPTH={ROM_DEPTH};", "",
             "ADDRESS_RADIX=HEX;", "DATA_RADIX=HEX;", "", "CONTENT BEGIN"]
    lines += [f"    {a:03X} : {w:010X};" for a, w in enumerate(words)]
    lines.append("END;")
    return "\n".join(lines) + "\n"


# P2i Lab, 27 November: the words of the real / V86 LDS / LES copies (decoder.sv instr_lxs_rm)
# must be words nothing else uses: the unused value in ucode_base.hex (or past it), written by
# exactly one patch, and copied from words that no patch changes (copy_from reads the base
# image, so a patched source would be copied stale). Checked before the patches are applied.
LXS_RM_WORDS = (tuple(range(0xB00, 0xB06)) + tuple(range(0xB08, 0xB0E)))


def check_lxs_words(base: list[int]) -> None:
    unused = (1 << UCODE_BITS) - 1
    writes: dict[int, int] = {}
    for p in PATCHES:
        writes[p.addr] = writes.get(p.addr, 0) + 1
    for addr in LXS_RM_WORDS:
        if base[addr] != unused or writes.get(addr, 0) != 1:
            raise ValueError(
                f"LDS / LES copy word 0x{addr:03X}: base word {base[addr]:010X}, written by "
                f"{writes.get(addr, 0)} patch(es); it must be unused and written once")
    for p in PATCHES:
        if p.addr in LXS_RM_WORDS and p.copy_from is not None and p.copy_from in writes:
            raise ValueError(
                f"patch at 0x{p.addr:03X} ({p.comment}) copies 0x{p.copy_from:03X}, "
                f"which a patch changes")


# P2i Lab (fmul, the Fast core, 2026-12-05): the fast IMUL / MUL routines (decoder.sv instr_fmul,
# z486_pkg.sv UADDR_FMUL_*), (entry, words) each, B10-B29 without a gap. Every word must be unused
# in ucode_base.hex (past it) and written by one fresh patch copying a word no patch changes, and
# every routine must keep the shape the RTL relies on: one MDTMP write (the pacer's ev_mul) and one
# TMPB load (a TMPB destination or FMUL_LD) before its FMUL_GO, USTEP_IMUL_FLAGS in the word right
# after FMUL_GO (mul_div.sv: sum2), its only RNI in the word before its last (the last is the RNI
# delay slot), every word after FMUL_GO reading SIGMA (the products' register: z486.sv forwards a
# delay-slot register write from SIGMA, not from MDTMP), and USTEP_IMUL_FLAGS with destination
# eAX_AL (data_unit.sv sg_fmul: SIGMA <- the high product) in F6 / F7's flag words and nowhere
# else in the ROM; FMUL_LD / FMUL_GO nowhere outside B10-B29. Checked on the patched words.
FMUL_ROUTINES = ((0xB10, 3), (0xB13, 5), (0xB18, 3), (0xB1B, 5), (0xB20, 4), (0xB24, 6))
FMUL_WORDS = tuple(a for entry, n in FMUL_ROUTINES for a in range(entry, entry + n))


def check_fmul_words(base: list[int], words: list[int]) -> None:
    unused = (1 << UCODE_BITS) - 1
    owner = {p.addr: p for p in PATCHES}
    if FMUL_WORDS != tuple(range(0xB10, 0xB2A)):
        raise ValueError("FMUL_ROUTINES must cover B10-B29 without a gap or an overlap")
    for addr in FMUL_WORDS:
        p = owner.get(addr)
        if base[addr] != unused or p is None or not p.fresh:
            raise ValueError(f"fast IMUL / MUL word 0x{addr:03X}: base word {base[addr]:010X}; "
                             f"it must be unused and written by a fresh patch")
        if p.copy_from is not None and p.copy_from in owner:
            raise ValueError(f"patch at 0x{addr:03X} ({p.comment}) copies 0x{p.copy_from:03X}, "
                             f"which a patch changes")
    for entry, n in FMUL_ROUTINES:
        r = [words[a] for a in range(entry, entry + n)]
        md = [i for i, w in enumerate(r) if get_field(w, "dst") == DEST_MDTMP]
        tb = [i for i, w in enumerate(r) if get_field(w, "dst") == DEST_TMPB or
              get_field(w, "aluop") == ALUJMP_FMUL_LD]
        go = [i for i, w in enumerate(r) if get_field(w, "aluop") == ALUJMP_FMUL_GO]
        fl = [i for i, w in enumerate(r) if get_field(w, "aluop") == ALUJMP_USTEP_IMUL_FLAGS]
        rni = [i for i, w in enumerate(r) if get_field(w, "op") == 0]
        if not (len(md) == len(tb) == len(go) == len(fl) == 1 and rni == [n - 2] and
                max(md[0], tb[0]) < go[0] and fl[0] == go[0] + 1):
            raise ValueError(f"fast IMUL / MUL routine 0x{entry:03X}: MDTMP {md}, TMPB {tb}, "
                             f"FMUL_GO {go}, USTEP_IMUL_FLAGS {fl}, RNI {rni}")
        after = [get_field(w, "src") for w in r[go[0] + 1:]]
        if any(s != SRC_SIGMA for s in after):
            raise ValueError(f"fast IMUL / MUL routine 0x{entry:03X}: the words after FMUL_GO "
                             f"read sources {[hex(s) for s in after]}, not SIGMA")
        md_form = entry in (0xB20, 0xB24)   # F6 / F7: eAX_AL in the flag word, eDX_AH in the slot
        if (get_field(r[fl[0]], "dst") == DEST_eAX_AL) != md_form:
            raise ValueError(f"fast IMUL / MUL routine 0x{entry:03X}: flag word destination "
                             f"0x{get_field(r[fl[0]], 'dst'):02X}")
    hi_words = [a for a, w in enumerate(words) if w != unused and
                get_field(w, "aluop") == ALUJMP_USTEP_IMUL_FLAGS and
                get_field(w, "dst") == DEST_eAX_AL]
    if hi_words != [0xB22, 0xB28]:
        raise ValueError(f"USTEP_IMUL_FLAGS with destination eAX_AL at "
                         f"{[hex(a) for a in hi_words]}: only B22 / B28 (sg_fmul)")
    stray = [a for a, w in enumerate(words) if w != unused and a not in FMUL_WORDS and
             get_field(w, "aluop") in (ALUJMP_FMUL_LD, ALUJMP_FMUL_GO)]
    if stray:
        raise ValueError(f"FMUL_LD / FMUL_GO outside B10-B29 at {[hex(a) for a in stray]}")


def apply_patches(base: list[int]) -> list[int]:
    words = base[:]
    print(f"Applying {len(PATCHES)} microcode patch(es):")
    # P2i Lab: two patches at one address would silently overwrite each other (two families of
    # changes claiming the same blank words), and a new private word must start blank.
    owner: dict[int, str] = {}
    for p in PATCHES:
        if p.addr in owner:
            raise ValueError(f"two patches at 0x{p.addr:03X}: {owner[p.addr]!r} and {p.comment!r}")
        owner[p.addr] = p.comment
        if p.fresh and base[p.addr] != (1 << UCODE_BITS) - 1:
            raise ValueError(f"patch at 0x{p.addr:03X} ({p.comment}) must take a blank word, "
                             f"not {base[p.addr]:010X}")
    for p in PATCHES:
        old = words[p.addr]
        if p.word is not None:
            new = p.word
        elif p.copy_from is not None:
            new = base[p.copy_from]
            if p.fields is not None:
                new = set_fields(new, **p.fields)
        elif p.fields is not None:
            new = set_fields(old, **p.fields)
        else:
            raise ValueError(f"patch at 0x{p.addr:03X} has no action")
        words[p.addr] = new
        print(f"  0x{p.addr:03X}: {old:010X} -> {new:010X}  {p.comment}")
    return words


def annotate_recipes(words: list[int]) -> list[int]:
    """Attach the D2 early kind to each hardwired entry word."""
    annotated = words[:]
    for recipe in HARDWIRED_RECIPES:
        annotated[recipe.entry] |= int(recipe.early) << UCODE_BITS
    for recipe in OVERLAY_RECIPES:
        annotated[recipe.entry] |= int(recipe.early) << UCODE_BITS
    for alias in OVERLAY_ALIASES:      # P2i Lab (x87rf1)
        annotated[alias] |= int(overlay_alias_base(alias).early) << UCODE_BITS
    for entry, early in DECODER_ENTRIES.items():      # P2i Lab (loop1)
        if get_field(words[entry], "op") != 0 or get_field(words[entry + 1], "op") == 0:
            raise ValueError(f"decoder entry 0x{entry:03X}: not an RNI word followed by a non-RNI word")
        annotated[entry] |= int(early) << UCODE_BITS
    if any(word >= (1 << ROM_BITS) for word in annotated):
        raise ValueError(f"annotated word exceeds {ROM_BITS}-bit ROM width")
    return annotated


def get_field(word: int, name: str) -> int:
    shift, width = FIELDS[name]
    return (word >> shift) & ((1 << width) - 1)


def fmt_path(path: tuple[int, ...]) -> str:
    return " ".join(f"{addr:03X}" for addr in path)


def validate_recipes(words: list[int]) -> None:
    default_word = (1 << UCODE_BITS) - 1
    entries: dict[int, str] = {}

    for recipe in HARDWIRED_RECIPES:
        if recipe.entry in entries:
            raise ValueError(
                f"recipe {recipe.name}: entry 0x{recipe.entry:03X} already used by "
                f"{entries[recipe.entry]}"
            )
        entries[recipe.entry] = recipe.name

        if recipe.early == EarlyKind.SEQ:
            raise ValueError(f"recipe {recipe.name}: hardwired recipe cannot use SEQ early kind")
        if not recipe.legacy or not recipe.targets:
            raise ValueError(f"recipe {recipe.name}: legacy and target paths are required")

        for label, paths in (("legacy", recipe.legacy), ("target", recipe.targets)):
            for path in paths:
                if not path or path[0] != recipe.entry:
                    raise ValueError(
                        f"recipe {recipe.name}: {label} path must start at entry "
                        f"0x{recipe.entry:03X}: {fmt_path(path)}"
                    )
                if label == "target" and not 1 <= len(path) <= 3:
                    raise ValueError(
                        f"recipe {recipe.name}: target has {len(path)} usteps, expected 1..3"
                    )
                for addr in path:
                    if not 0 <= addr < ROM_DEPTH:
                        raise ValueError(f"recipe {recipe.name}: address 0x{addr:X} out of ROM")
                    # A legacy path may intentionally execute a blank delay
                    # slot.  Target usteps must all perform explicit work.
                    if label == "target" and words[addr] == default_word:
                        raise ValueError(
                            f"recipe {recipe.name}: address 0x{addr:03X} is an unused ROM word"
                        )

        if not recipe.overlay_retire:
            for path in recipe.targets:
                if get_field(words[path[-1]], "op") != 0:
                    raise ValueError(
                        f"recipe {recipe.name}: final target word 0x{path[-1]:03X} is not RNI"
                    )

    overlay_entries: set[int] = set()
    for recipe in OVERLAY_RECIPES:
        if recipe.entry in entries or recipe.entry in overlay_entries:
            raise ValueError(f"overlay {recipe.name}: duplicate entry 0x{recipe.entry:03X}")
        if recipe.source_entry == recipe.entry:
            raise ValueError(f"overlay {recipe.name}: source and overlay entries match")
        if recipe.action == RecipeAction.NONE:
            raise ValueError(f"overlay {recipe.name}: invalid action {recipe.action}")
        if not 1 <= len(recipe.targets) <= 17 or recipe.targets[0] != recipe.entry:
            raise ValueError(f"overlay {recipe.name}: target must be 1..17 words from its entry")
        for addr in recipe.targets:
            if not 0 <= addr < ROM_DEPTH or words[addr] == default_word:
                raise ValueError(f"overlay {recipe.name}: invalid target word 0x{addr:03X}")
        rni_addr = recipe.targets[-2] if recipe.retire_in_delay else recipe.targets[-1]
        if get_field(words[rni_addr], "op") != 0:
            raise ValueError(f"overlay {recipe.name}: retirement word is not RNI")
        overlay_entries.add(recipe.entry)

    # P2i Lab (x87rf1): the overlay aliases
    for alias, base in OVERLAY_ALIASES.items():
        if base not in overlay_entries or alias in overlay_entries or alias in entries:
            raise ValueError(f"overlay alias 0x{alias:03X}: bad base 0x{base:03X} or duplicate entry")
        one_word = get_field(words[alias], "op") == 0 and get_field(words[alias + 1], "op") != 0
        three_words = (get_field(words[alias], "op") != 0 and get_field(words[alias + 1], "op") == 0 and
                       get_field(words[alias + 2], "op") != 0)     # P2i Lab (m64x)
        four_words = (get_field(words[alias], "op") != 0 and get_field(words[alias + 1], "op") != 0 and
                      get_field(words[alias + 2], "op") == 0 and get_field(words[alias + 3], "op") != 0)     # P2i Lab (st8)
        more_words = (alias in (0xD38, 0xD40, 0xB25) and                                           # P2i Lab (x80): five words
                      [get_field(words[alias + k], "op") == 0 for k in range(5)] == [False, False, False, True, False])
        if not (one_word or three_words or four_words or more_words):
            raise ValueError(f"overlay alias 0x{alias:03X}: neither an RNI word followed by a non-RNI word"
                             f" nor a non-RNI, RNI, non-RNI triple")

    for entry, action in ENTRY_ACTIONS.items():
        if not 0 <= entry < ROM_DEPTH or words[entry] == default_word:
            raise ValueError(f"entry action {action.name}: invalid word 0x{entry:03X}")
        if action == RecipeAction.NONE:
            raise ValueError(f"entry action 0x{entry:03X}: invalid action {action}")
        if (action == RecipeAction.INVLPG and
                get_field(words[entry], "dst") != DEST_USTEP_INVLPG):
            raise ValueError(
                f"entry action 0x{entry:03X}: INVLPG marker is missing from microcode"
            )


def render_recipe_manifest(words: list[int]) -> str:
    validate_recipes(words)
    lines = [
        "# z486 hardwired-instruction recipe manifest",
        "",
        "Generated by `scripts/ucode_optimize.py`; do not edit manually.",
        "Legacy paths describe the general sequencer; target paths are bounded",
        "hardwired recipes. A memory uStep may",
        "hold while its request completes.",
        "",
        "| recipe | entry | early | target usteps | legacy paths | commit | slot | hazards |",
        "| --- | ---: | --- | --- | --- | --- | --- | --- |",
    ]
    for recipe in HARDWIRED_RECIPES:
        targets = " / ".join(fmt_path(path) for path in recipe.targets)
        legacy = " / ".join(fmt_path(path) for path in recipe.legacy)
        hazards = ", ".join(recipe.hazards) if recipe.hazards else "-"
        lines.append(
            f"| `{recipe.name}` | `{recipe.entry:03X}` | `{recipe.early.name}` | "
            f"`{targets}` | `{legacy}` | `{recipe.commit}` | `{recipe.slot}` | "
            f"{hazards} |"
        )
    lines += [
        "",
        f"Recipes: {len(HARDWIRED_RECIPES)}. Native microcode remains {UCODE_BITS}-bit.",
        "The generated 40-bit ROM image stores the D2 early kind in bits 39:37.",
        "",
        "## Qualified overlays",
        "",
        "| overlay | architectural entry | effective entry | action | target usteps | hazards |",
        "| --- | ---: | ---: | --- | --- | --- |",
    ]
    for recipe in OVERLAY_RECIPES:
        hazards = ", ".join(recipe.hazards) if recipe.hazards else "-"
        lines.append(
            f"| `{recipe.name}` | `{recipe.source_entry:03X}` | `{recipe.entry:03X}` | "
            f"`{recipe.action.name}` | `{' '.join(f'{a:03X}' for a in recipe.targets)}` | "
            f"{hazards} |"
        )
    lines += ["", f"Qualified overlays: {len(OVERLAY_RECIPES)}.", ""]
    lines += render_resolve_scratch_manifest(words)
    return "\n".join(lines)


def render_recipe_svh(words: list[int]) -> str:
    validate_recipes(words)
    recipes = {recipe.name: recipe for recipe in HARDWIRED_RECIPES}
    emitted: set[str] = set()

    def recipe_entries(*names: str) -> str:
        emitted.update(names)
        return ", ".join(f"12'h{recipes[name].entry:03X}" for name in names)

    def overlay_qualifier_expr(recipe: OverlayRecipe) -> str:
        if recipe.qualifier == OverlayQualifier.X87_M32_FLOAT:
            # P2i Lab: the integer m32 forms enter 4D7 too (DA /0-7, DB /0 FILD m32)
            return "(opcode == 8'hD8) || (opcode == 8'hDA) || " \
                   "(((opcode == 8'hD9) || (opcode == 8'hDB)) && (modrm[5:3] == 3'd0))"
        if recipe.qualifier == OverlayQualifier.X87_M64_FLOAT:
            # P2i Lab (fint): FILD m64 (DF /5) enters 4DB too
            return "(opcode == 8'hDC) || ((opcode == 8'hDD) && (modrm[5:3] == 3'd0)) || " \
                   "((opcode == 8'hDF) && (modrm[5:3] == 3'd5))"
        if recipe.qualifier == OverlayQualifier.X87_M16_INT:
            return "(modrm[7:6] != 2'b11) && ((opcode == 8'hDE) || ((opcode == 8'hDF) && (modrm[5:3] == 3'd0)))"
        if recipe.qualifier == OverlayQualifier.X87_ST_M64:
            # P2i Lab (fist64): FISTP m64 (DF /7) enters 540 too
            return "(modrm[7:6] != 2'b11) && (((opcode == 8'hDD) && " \
                   "((modrm[5:3] == 3'd2) || (modrm[5:3] == 3'd3))) || " \
                   "((opcode == 8'hDF) && (modrm[5:3] == 3'd7)))"
        if recipe.qualifier == OverlayQualifier.X87_FNSTSW_AX:
            return "(opcode == 8'hDF) && (modrm[7:3] == 5'b11100)"
        if recipe.qualifier == OverlayQualifier.X87_FNST_M16:
            return "(modrm[7:6] != 2'b11) && ((opcode == 8'hD9) || (opcode == 8'hDD)) && " \
                   "(modrm[5:3] == 3'd7)"
        if recipe.qualifier == OverlayQualifier.X87_ST_M80:
            return "(modrm[7:6] != 2'b11) && (opcode == 8'hDB) && (modrm[5:3] == 3'd7)"
        if recipe.qualifier == OverlayQualifier.X87_M80_LOAD:
            return "(modrm[7:6] != 2'b11) && (opcode == 8'hDB) && (modrm[5:3] == 3'd5)"
        if recipe.qualifier == OverlayQualifier.X87_FLDCW:
            return "(modrm[7:6] != 2'b11) && (opcode == 8'hD9) && (modrm[5:3] == 3'd5)"
        if recipe.qualifier == OverlayQualifier.X87_REG:
            return "modrm[7:6] == 2'b11"
        if recipe.qualifier == OverlayQualifier.X87_ST_M32:
            return "(modrm[7:6] != 2'b11) && ((opcode == 8'hD9) || (opcode == 8'hDB)) && " \
                   "((modrm[5:3] == 3'd2) || (modrm[5:3] == 3'd3))"
        if recipe.qualifier == OverlayQualifier.RMW_UNARY:
            return "(modrm[7:6] != 2'b11) && ((((opcode == 8'hF6) || (opcode == 8'hF7)) && " \
                   "((modrm[5:3] == 3'd2) || (modrm[5:3] == 3'd3))) || " \
                   "(((opcode == 8'hFE) || (opcode == 8'hFF)) && " \
                   "((modrm[5:3] == 3'd0) || (modrm[5:3] == 3'd1))))"
        if recipe.qualifier == OverlayQualifier.RMW_MEMORY:
            return "modrm[7:6] != 2'b11"
        if recipe.qualifier == OverlayQualifier.ALWAYS:
            return "1'b1"
        raise ValueError(f"overlay {recipe.name}: unhandled qualifier {recipe.qualifier}")

    lines = [
        "// Generated by scripts/ucode_optimize.py; do not edit.",
        "localparam logic [2:0] RECIPE_EARLY_SEQ    = 3'd0;",
        "localparam logic [2:0] RECIPE_EARLY_NONE   = 3'd1;",
        "localparam logic [2:0] RECIPE_EARLY_EA     = 3'd2;",
        "localparam logic [2:0] RECIPE_EARLY_LOAD   = 3'd3;",
        "localparam logic [2:0] RECIPE_EARLY_STORE  = 3'd4;",
        "localparam logic [2:0] RECIPE_EARLY_RMW    = 3'd5;",
        "localparam logic [2:0] RECIPE_EARLY_BRANCH = 3'd6;",
        "localparam logic [2:0] RECIPE_EARLY_STACK  = 3'd7;",
        "",
        f"localparam logic [1:0] RECIPE_ACTION_NONE = 2'd{int(RecipeAction.NONE)};",
    ]
    for action in RecipeAction:
        if action != RecipeAction.NONE:
            lines.append(
                f"localparam logic [1:0] RECIPE_ACTION_{action.name} = 2'd{int(action)};"
            )
    lines += [
        "",
        "// Resolve opcode-qualified overlays during D1 structural decode.",
        "function automatic logic [11:0] recipe_effective_entry(",
        "    input logic [11:0] entry,",
        "    input logic [7:0] opcode,",
        "    input logic [7:0] modrm",
        ");",
        "    recipe_effective_entry = entry;",
        "    unique case (entry)",
    ]
    for recipe in OVERLAY_RECIPES:
        lines += [
            f"        12'h{recipe.source_entry:03X}: begin",
            f"            if ({overlay_qualifier_expr(recipe)})",
            f"                recipe_effective_entry = 12'h{recipe.entry:03X};",
            "        end",
        ]
    lines += [
        "        12'h0B6: begin",
        "            if (opcode == 8'h90)",
        "                recipe_effective_entry = 12'h9C9;",
        "        end",
    ]
    lines += [
        "        default: ;",
        "    endcase",
        "endfunction",
        "",
        "function automatic logic [11:0] recipe_fallback_entry(input logic [11:0] entry);",
        "    unique case (entry)",
    ]
    for recipe in OVERLAY_RECIPES:
        lines.append(
            f"        12'h{recipe.entry:03X}: recipe_fallback_entry = 12'h{OVERLAY_FALLBACK.get(recipe.entry, recipe.source_entry):03X};"
        )
    for alias in OVERLAY_ALIASES:      # P2i Lab (x87rf1)
        lines += ["`ifdef P2I_CORE_FAST",
                  f"        12'h{alias:03X}: recipe_fallback_entry = "
                  f"12'h{OVERLAY_ALIAS_FALLBACK.get(alias, overlay_alias_base(alias).source_entry):03X};",
                  "`endif"]
    lines += [
        "        default: recipe_fallback_entry = entry;",
        "    endcase",
        "endfunction",
        "",
        "function automatic logic [1:0] recipe_action(input logic [11:0] entry);",
        "    unique case (entry)",
    ]
    for recipe in OVERLAY_RECIPES:
        lines.append(
            f"        12'h{recipe.entry:03X}: recipe_action = RECIPE_ACTION_{recipe.action.name};"
        )
    for entry, action in sorted(ENTRY_ACTIONS.items()):
        lines.append(
            f"        12'h{entry:03X}: recipe_action = RECIPE_ACTION_{action.name};"
        )
    for alias in OVERLAY_ALIASES:      # P2i Lab (x87rf1)
        lines += ["`ifdef P2I_CORE_FAST",
                  f"        12'h{alias:03X}: recipe_action = "
                  f"RECIPE_ACTION_{overlay_alias_base(alias).action.name};",
                  "`endif"]
    lines += [
        "        default: recipe_action = RECIPE_ACTION_NONE;",
        "    endcase",
        "endfunction",
        "",
        "function automatic logic [2:0] recipe_early_kind(input logic [11:0] entry);",
        "    unique case (entry)",
    ]
    by_kind: dict[EarlyKind, list[int]] = {}
    for recipe in HARDWIRED_RECIPES:
        by_kind.setdefault(recipe.early, []).append(recipe.entry)
    for recipe in OVERLAY_RECIPES:
        by_kind.setdefault(recipe.early, []).append(recipe.entry)
    for kind in EarlyKind:
        if kind == EarlyKind.SEQ or kind not in by_kind:
            continue
        entry_list = ", ".join(f"12'h{addr:03X}" for addr in sorted(by_kind[kind]))
        lines.append(f"        {entry_list}: recipe_early_kind = RECIPE_EARLY_{kind.name};")
    for alias in OVERLAY_ALIASES:      # P2i Lab (x87rf1)
        lines += ["`ifdef P2I_CORE_FAST",
                  f"        12'h{alias:03X}: recipe_early_kind = "
                  f"RECIPE_EARLY_{overlay_alias_base(alias).early.name};",
                  "`endif"]
    lines += [
        "        default: recipe_early_kind = RECIPE_EARLY_SEQ;",
        "    endcase",
        "endfunction",
        "",
        "// Architectural GPR inputs needed by a hardwired recipe. The full recipe",
        "// classifier separately qualifies legality; this compact D1 sidecar only",
        "// removes deferred-write hazard decoding from the issue critical path.",
        "function automatic logic [7:0] recipe_gpr_read_mask(input dec_entry_t e);",
        "    logic [7:0] mask;",
        "    logic op_byte;",
        "    logic [2:0] dst_idx, src_idx;",
        "    mask = e.stack_op ? 8'h10 : 8'h00;",
        "    if (e.opcode[7:4] == 4'h4 || e.opcode[7:4] == 4'h5 || (e.has_0f && (e.opcode[7:4] == 4'hA)))      // P2i Lab (shxr): SHLD, SHRD by an immediate too",
        "        op_byte = 1'b0;",
        "    else if (e.opcode[7:4] == 4'hB && !e.has_0f)",
        "        op_byte = !e.opcode[3];",
        "    else",
        "        op_byte = !e.opcode[0];",
        "    dst_idx = op_byte ? {1'b0, e.dst_reg_sel[1:0]} : e.dst_reg_sel;",
        "    src_idx = op_byte ? {1'b0, e.src_reg_sel[1:0]} : e.src_reg_sel;",
        "    unique case (e.entry_point)",
        f"        {recipe_entries('mov-r-r', 'store-r')}: mask[src_idx] = 1'b1;",
        f"        {recipe_entries('alu-r-r', 'cmp-test-r-r', 'shxd-r-imm')}: begin",
        "            mask[dst_idx] = 1'b1; mask[src_idx] = 1'b1;",
        "        end",
        f"        {recipe_entries('inc-dec-not-neg-r', 'alu-r-imm', 'cmp-test-r-imm', 'shift-r-imm', 'shift-r-one', 'szext-r-16', 'szext-r-32', 'push-r', 'alu-r-m')}: mask[dst_idx] = 1'b1;",
        f"        {recipe_entries('shift-r-cl')}: begin",
        "            mask[dst_idx] = 1'b1; mask[3'd1] = 1'b1;",
        "        end",
        f"        {recipe_entries('shxd-r-cl')}: begin",
        "            mask[dst_idx] = 1'b1; mask[src_idx] = 1'b1; mask[3'd1] = 1'b1;",
        "        end",
        "        default: ;",
        "    endcase",
        "    recipe_gpr_read_mask = mask;",
        "endfunction",
        "",
        "// Entry-point-derived hardwired control generated from the recipe inventory.",
        "function automatic recipe_meta_t recipe_metadata(input dec_entry_t e);",
        "    recipe_meta_t r;",
        "    logic [2:0] grp;",
        "    r = '0;",
        "    if (e.opcode[7:4] == 4'h4 || e.opcode[7:4] == 4'h5 || (e.has_0f && (e.opcode[7:4] == 4'hA)))      // P2i Lab (shxr): SHLD, SHRD by an immediate too",
        "        r.op_byte = 1'b0;",
        "    else if (e.opcode[7:4] == 4'hB && !e.has_0f)",
        "        r.op_byte = !e.opcode[3];",
        "    else",
        "        r.op_byte = !e.opcode[0];",
        "    grp = ((e.opcode == 8'h80) || (e.opcode == 8'h81) ||",
        "           (e.opcode == 8'h83)) ? e.modrm[5:3] : e.opcode[5:3];",
        "    if (e.rep_lock == PREFIX_NOREPLOCK) begin",
        "        unique case (e.entry_point)",
        f"            {recipe_entries('nop')}: begin",
        "                r.hardwired = 1'b1;",
        "            end",
        f"            {recipe_entries('mov-r-r')}: begin",
        "                r.hardwired = 1'b1; r.commit_sel = RECIPE_COMMIT_ALU;",
        "                r.reads_src = 1'b1;",
        "            end",
        f"            {recipe_entries('mov-r-imm')}: begin",
        "                if ((e.opcode[7:4] == 4'hB) ||",
        "                    ((e.opcode[7:1] == 7'b1100011) &&",
        "                     (e.modrm[7:6] == 2'b11) && (e.modrm[5:3] == 3'b000))) begin",
        "                    r.hardwired = 1'b1; r.commit_sel = RECIPE_COMMIT_ALU;",
        "                end",
        "            end",
        f"            {recipe_entries('alu-r-r')}: begin",
        "                r.hardwired = 1'b1; r.commit_sel = RECIPE_COMMIT_ALU;",
        "                r.reads_flags = (grp == 3'b010) || (grp == 3'b011);",
        "                r.reads_dst = 1'b1; r.reads_src = 1'b1;",
        "                r.writes_flags = 1'b1;",
        "            end",
        f"            {recipe_entries('cmp-test-r-r')}: begin",
        "                r.hardwired = 1'b1; r.reads_dst = 1'b1; r.reads_src = 1'b1;",
        "                r.writes_flags = 1'b1;",
        "            end",
        f"            {recipe_entries('inc-dec-not-neg-r')}: begin",
        "                r.hardwired = 1'b1; r.commit_sel = RECIPE_COMMIT_ALU;",
        "                r.reads_dst = 1'b1; r.writes_flags = 1'b1;",
        "            end",
        f"            {recipe_entries('alu-r-imm')}: begin",
        "                if (!e.has_0f && (((e.opcode[7:6] == 2'b00) &&",
        "                    (e.opcode[2:1] == 2'b10)) ||",
        "                    (((e.opcode == 8'h80) || (e.opcode == 8'h81) ||",
        "                      (e.opcode == 8'h83)) && (e.modrm[7:6] == 2'b11) &&",
        "                     (grp != 3'b111)))) begin",
        "                    r.hardwired = 1'b1; r.commit_sel = RECIPE_COMMIT_ALU;",
        "                    r.reads_flags = (grp == 3'b010) || (grp == 3'b011);",
        "                    r.reads_dst = 1'b1; r.writes_flags = 1'b1;",
        "                end",
        "            end",
        f"            {recipe_entries('cmp-test-r-imm')}: begin",
        "                if (!e.has_0f && (((e.opcode[7:6] == 2'b00) &&",
        "                    (e.opcode[2:1] == 2'b10) && (grp == 3'b111)) ||",
        "                    (((e.opcode == 8'h80) || (e.opcode == 8'h81) ||",
        "                      (e.opcode == 8'h83)) && (e.modrm[7:6] == 2'b11) &&",
        "                     (grp == 3'b111)) || (e.opcode[7:1] == 7'b1010100) ||",
        "                    ((e.opcode[7:1] == 7'b1111011) &&",
        "                     (e.modrm[7:6] == 2'b11) && (e.modrm[5:3] == 3'b000)))) begin",
        "                    r.hardwired = 1'b1; r.reads_dst = 1'b1;",
        "                    r.writes_flags = 1'b1;",
        "                end",
        "            end",
        f"            {recipe_entries('lea')}: begin",
        "                if (e.has_modrm && (e.modrm[7:6] != 2'b11)) begin",
        "                    r.hardwired = 1'b1; r.uses_ea = 1'b1;",
        "                    r.writes_srcreg = 1'b1;",
        "                end",
        "            end",
        f"            {recipe_entries('shift-r-imm', 'shift-r-one')}: begin",
        "                if (!e.has_0f && (e.modrm[7:6] == 2'b11) &&",
        "                    (e.modrm[5:3] != 3'b010) && (e.modrm[5:3] != 3'b011) &&",
        "                    (e.modrm[5:3] != 3'b110)) begin",
        "                    r.hardwired = 1'b1; r.multi_ustep = 1'b1;",
        "                    r.commit_sel = RECIPE_COMMIT_SHIFT; r.reads_dst = 1'b1;",
        "                    r.writes_flags = 1'b1;",
        "                end",
        "            end",
        f"            {recipe_entries('shift-r-cl')}: begin",
        "                if (!e.has_0f && (e.modrm[7:6] == 2'b11) &&",
        "                    (e.modrm[5:3] != 3'b010) && (e.modrm[5:3] != 3'b011) &&",
        "                    (e.modrm[5:3] != 3'b110)) begin",
        "                    r.hardwired = 1'b1; r.multi_ustep = 1'b1;",
        "                    r.commit_sel = RECIPE_COMMIT_SHIFT; r.reads_dst = 1'b1;",
        "                    r.reads_ecx = 1'b1; r.writes_flags = 1'b1;",
        "                end",
        "            end",
        f"            {recipe_entries('shxd-r-imm')}: begin",
        "                if (e.has_0f && (e.modrm[7:6] == 2'b11) &&",
        "                    ((e.opcode == 8'hA4) || (e.opcode == 8'hAC))) begin",
        "                    r.hardwired = 1'b1; r.multi_ustep = 1'b1;",
        "                    r.commit_sel = RECIPE_COMMIT_SHIFT;",
        "                    r.reads_dst = 1'b1; r.reads_src = 1'b1;",
        "                    r.writes_flags = 1'b1;",
        "                end",
        "            end",
        f"            {recipe_entries('shxd-r-cl')}: begin",
        "                if (e.has_0f && (e.modrm[7:6] == 2'b11) &&",
        "                    ((e.opcode == 8'hA5) || (e.opcode == 8'hAD))) begin",
        "                    r.hardwired = 1'b1; r.multi_ustep = 1'b1;",
        "                    r.commit_sel = RECIPE_COMMIT_SHIFT;",
        "                    r.reads_dst = 1'b1; r.reads_src = 1'b1;",
        "                    r.reads_ecx = 1'b1; r.writes_flags = 1'b1;",
        "                end",
        "            end",
        f"            {recipe_entries('szext-r-16', 'szext-r-32')}: begin",
        "                r.hardwired = 1'b1; r.multi_ustep = 1'b1;",
        "                r.commit_sel = RECIPE_COMMIT_SIGSRC;",
        "                r.writes_srcreg = 1'b1; r.reads_dst = 1'b1;",
        "            end",
        f"            {recipe_entries('store-r')}: begin",
        "                r.hardwired = 1'b1; r.slot_has_work = 1'b1; r.uses_ea = 1'b1;",
        "                r.reads_src = 1'b1;",
        "            end",
        f"            {recipe_entries('store-imm')}: begin",
        "                if ((e.opcode[7:1] == 7'b1100011) &&",
        "                    (e.modrm[7:6] != 2'b11) && (e.modrm[5:3] == 3'b000)) begin",
        "                    r.hardwired = 1'b1; r.slot_has_work = 1'b1; r.uses_ea = 1'b1;",
        "                end",
        "            end",
        f"            {recipe_entries('load-r')}: begin",
        "                if (!e.has_0f && (((e.opcode[7:2] == 6'b100010) &&",
        "                    e.opcode[1] && (e.modrm[7:6] != 2'b11)) ||",
        "                    ((e.opcode[7:2] == 6'b101000) && !e.opcode[1]))) begin",
        "                    r.hardwired = 1'b1; r.multi_ustep = 1'b1;",
        "                    r.commit_sel = RECIPE_COMMIT_MEM; r.slot_has_work = 1'b1;",
        "                    r.uses_ea = 1'b1;",
        "                end",
        "            end",
        f"            {recipe_entries('alu-r-m')}: begin",
        "                if (!e.has_0f && (e.opcode[7:6] == 2'b00) &&",
        "                    !e.opcode[2] && e.opcode[1] && e.has_modrm &&",
        "                    (e.modrm[7:6] != 2'b11) && (grp != 3'b111)) begin",
        "                    r.hardwired = 1'b1; r.multi_ustep = 1'b1;",
        "                    r.commit_sel = RECIPE_COMMIT_ALU; r.uses_ea = 1'b1;",
        "                    r.reads_flags = (grp == 3'b010) || (grp == 3'b011);",
        "                    r.reads_dst = 1'b1;",
        "                    r.writes_flags = 1'b1;",
        "                end",
        "            end",
        f"            {recipe_entries('cmp-r-m', 'cmp-test-m-r')}: begin",
        "                if (!e.has_0f) begin",
        "                    r.hardwired = 1'b1; r.multi_ustep = 1'b1;",
        "                    r.uses_ea = 1'b1; r.writes_flags = 1'b1;",
        "                end",
        "            end",
        f"            {recipe_entries('cmp-test-m-imm')}: begin",
        "                if (!e.has_0f && (((e.opcode == 8'h80) ||",
        "                    (e.opcode == 8'h81) || (e.opcode == 8'h83)) &&",
        "                    (e.modrm[7:6] != 2'b11) && (grp == 3'b111) ||",
        "                    ((e.opcode[7:1] == 7'b1111011) &&",
        "                     (e.modrm[7:6] != 2'b11) &&",
        "                     (e.modrm[5:3] == 3'b000)))) begin",
        "                    r.hardwired = 1'b1; r.multi_ustep = 1'b1;",
        "                    r.uses_ea = 1'b1; r.writes_flags = 1'b1;",
        "                end",
        "            end",
        f"            {recipe_entries('rmw-m-imm')}: begin",
        "                if (!e.has_0f && ((e.opcode == 8'h80) ||",
        "                    (e.opcode == 8'h81) || (e.opcode == 8'h83)) &&",
        "                    (e.modrm[7:6] != 2'b11) && (grp != 3'b111)) begin",
        "                    r.hardwired = 1'b1; r.multi_ustep = 1'b1;",
        "                    r.slot_has_work = 1'b1; r.uses_ea = 1'b1;",
        "                    r.writes_flags = 1'b1;",
        "                end",
        "            end",
        f"            {recipe_entries('rmw-m-r')}: begin",
        "                if (!e.has_0f) begin",
        "                    r.hardwired = 1'b1; r.multi_ustep = 1'b1;",
        "                    r.slot_has_work = 1'b1; r.uses_ea = 1'b1;",
        "                    r.writes_flags = 1'b1;",
        "                end",
        "            end",
        f"            {recipe_entries('szext-m-16', 'szext-m-32')}: begin",
        "                r.hardwired = 1'b1; r.multi_ustep = 1'b1;",
        "                r.commit_sel = RECIPE_COMMIT_SIGSRC;",
        "                r.uses_ea = 1'b1; r.writes_srcreg = 1'b1;",
        "            end",
        f"            {recipe_entries('jcc-rel')}: begin",
        "                r.hardwired = 1'b1; r.multi_ustep = 1'b1; r.jcc = 1'b1;",
        "                r.reads_flags = 1'b1; r.br_rel = 1'b1;",
        "            end",
        f"            {recipe_entries('jmp-rel')}: begin",
        "                r.hardwired = 1'b1; r.multi_ustep = 1'b1; r.br_rel = 1'b1;",
        "            end",
        f"            {recipe_entries('call-rel')}: begin",
        "                r.hardwired = 1'b1; r.multi_ustep = 1'b1;",
        "                r.commit_sel = RECIPE_COMMIT_ESP;",
        "                r.uses_ea = 1'b1; r.br_rel = 1'b1;",
        "            end",
        f"            {recipe_entries('ret-near')}: begin",
        "                r.hardwired = 1'b1; r.multi_ustep = 1'b1; r.uses_ea = 1'b1;",
        "            end",
        f"            {recipe_entries('push-r')}: begin",
        "                if (e.opcode[7:3] == 5'b01010) begin",
        "                    r.hardwired = 1'b1; r.commit_sel = RECIPE_COMMIT_ESP;",
        "                    r.slot_has_work = 1'b1; r.uses_ea = 1'b1;",
        "                    r.reads_dst = 1'b1;",
        "                end",
        "            end",
        f"            {recipe_entries('push-seg')}: begin",
        "                if ((e.opcode[7:6] == 2'b00) && (e.opcode[2:0] == 3'b110)) begin",
        "                    r.hardwired = 1'b1; r.commit_sel = RECIPE_COMMIT_ESP;",
        "                    r.slot_has_work = 1'b1; r.uses_ea = 1'b1;",
        "                end",
        "            end",
        f"            {recipe_entries('push-imm')}: begin",
        "                if ((e.opcode == 8'h68) || (e.opcode == 8'h6A)) begin",
        "                    r.hardwired = 1'b1; r.commit_sel = RECIPE_COMMIT_ESP;",
        "                    r.slot_has_work = 1'b1; r.uses_ea = 1'b1;",
        "                end",
        "            end",
        f"            {recipe_entries('pop-r')}: begin",
        "                if (e.opcode[7:3] == 5'b01011) begin",
        "                    r.hardwired = 1'b1; r.multi_ustep = 1'b1;",
        "                    r.commit_sel = RECIPE_COMMIT_MEM; r.slot_has_work = 1'b1;",
        "                    r.uses_ea = 1'b1;",
        "                end",
        "            end",
    ]
    for recipe in OVERLAY_RECIPES:
        if recipe.action == RecipeAction.X87_OVERLAY:
            uses_ea = "1'b0" if recipe.qualifier in (OverlayQualifier.X87_REG,
                                                    OverlayQualifier.X87_FNSTSW_AX) else "1'b1"
            lines += [
                f"            12'h{recipe.entry:03X}: begin",
                "                // Direct x87 transport; normal sequencer retirement.",
                f"                r.commit_sel = RECIPE_ACTION_X87_DIRECT; r.uses_ea = {uses_ea};",
                "            end",
            ]
        elif recipe.action == RecipeAction.RMW_FAST:
            lines += [
                f"            12'h{recipe.entry:03X}: begin",
                "                // Sequenced BRAM overlay; RD_FAST/WR_FAST own memory only.",
                "                r.uses_ea = 1'b1;",
                "            end",
            ]
        else:
            raise ValueError(
                f"overlay {recipe.name}: no hardwired class for action {recipe.action}"
            )
    for alias in OVERLAY_ALIASES:      # P2i Lab (x87rf1)
        base = overlay_alias_base(alias)
        uses_ea = "1'b0" if base.qualifier in (OverlayQualifier.X87_REG,
                                              OverlayQualifier.X87_FNSTSW_AX) else "1'b1"
        lines += ["`ifdef P2I_CORE_FAST",
                  f"            12'h{alias:03X}: begin",
                  "                // P2i Lab (x87rf1, m64x): the Fast core's own entry of this overlay.",
                  ("                r.uses_ea = 1'b1;" if base.action == RecipeAction.RMW_FAST else          # (rdf)
                   f"                r.commit_sel = RECIPE_ACTION_X87_DIRECT; r.uses_ea = {uses_ea};"),
                  "            end",
                  "`endif"]
    lines += [
        "            default: ;",
        "        endcase",
        "    end",
        "    recipe_metadata = r;",
        "endfunction",
        "",
    ]
    missing = set(recipes) - emitted
    if missing:
        raise ValueError(f"hardwired recipes missing from recipe_metadata: {sorted(missing)}")
    lines += render_resolve_scratch_svh(words)
    return "\n".join(lines)


def main() -> int:
    here = Path(__file__).resolve().parent.parent   # Core directory.
    ap = argparse.ArgumentParser(description=__doc__,
                                 formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--base", type=Path, default=here / "ucode_base.hex")
    ap.add_argument("--hex", type=Path, default=here / "ucode.hex")
    ap.add_argument("--mif", type=Path, default=here / "ucode.mif")
    ap.add_argument("--recipe-svh", type=Path, default=here / "ucode_recipes.svh")
    ap.add_argument("--recipe-manifest", type=Path, default=here / "ucode_recipes.md")
    ap.add_argument("--check", action="store_true",
                    help="fail if generated microcode or recipe files are stale")
    args = ap.parse_args()

    base = read_words(args.base)
    check_lxs_words(base)          # P2i Lab: the real / V86 LDS / LES copies
    words = apply_patches(base)
    check_fmul_words(base, words)  # P2i Lab (fmul): the fast IMUL / MUL routines
    validate_recipes(words)
    rom_words = annotate_recipes(words)
    hex_txt, mif_txt = render_hex(rom_words), render_mif(rom_words)
    recipe_svh_txt = render_recipe_svh(words)
    recipe_manifest_txt = render_recipe_manifest(words)

    if args.check:
        stale = (not args.hex.exists() or args.hex.read_text() != hex_txt or
                 not args.mif.exists() or args.mif.read_text() != mif_txt or
                 not args.recipe_svh.exists() or
                 args.recipe_svh.read_text() != recipe_svh_txt or
                 not args.recipe_manifest.exists() or
                 args.recipe_manifest.read_text() != recipe_manifest_txt)
        if stale:
            raise SystemExit("generated microcode/recipe files are stale; rerun ucode_optimize.py")
        print("generated microcode and recipe files are up to date")
        return 0

    args.hex.write_text(hex_txt)
    args.mif.write_text(mif_txt)
    args.recipe_svh.write_text(recipe_svh_txt)
    args.recipe_manifest.write_text(recipe_manifest_txt)
    print(f"wrote {args.hex}, {args.mif}, {args.recipe_svh}, and {args.recipe_manifest}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
