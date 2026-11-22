# WSL helpers (P2i Lab, local)

Scripts written for one machine (Windows on ARM64, WSL2 Ubuntu 24.04, Verilator 5.020): the
paths inside them are absolute. They are kept here so that they survive the session's
temporary folder; adapt the paths before reuse.

- `z486_setup.sh`: copies this repository to `/root/z486sim/<DST>` and builds its benches
  (patches for Verilator 5.020: packages first, no FST for test386).
- `wsl_get_dev.sh`: SDL2, libpng and zlib headers unpacked under `/root/z486sim/deps`, without
  installing anything.
- `z486_sys_setup.sh`, `edit_mk.py`, `fix_v5020.py`: the whole-system harness of z486_MiSTer
  (`verilator/`) with this CPU tree, `V=fpu64` (our x87) or `V=ref`.
- `z486_sys_run.sh`, `z486_sys_peek.sh`: a headless boot of the FreeDOS image of z486_MiSTer,
  screenshots and text screen.
- `nasm_wrap.sh`: NASM for WSL through the Windows executable.

First whole-system result (22 November 2026, commit 172ac8e + the co-simulation hooks): BIOS,
FreeDOS boot menu, JemmEx loaded, FreeCom started.

Later the same day: the FreeDOS boot reaches the `C:\>` prompt (800M of simulation time).

- `p2i_x87_boot.asm`, `z486_x87boot.sh`: an x87 check that the BIOS boots from a 32 MB disk
  image (boot sector + 8 sectors, real mode, BIOS services only). 17 checks: the equipment word
  of INT 11h, FNINIT, add, divide, square root, FPATAN, FLDPI, FSIN, FBSTP / FBLD, FNSAVE /
  FRSTOR, the masked and the unmasked divide by zero (IRQ13 -> INT 75h, port F0h), FYL2X,
  64-bit integers. Assemble with `nasm -f bin -o boot.bin p2i_x87_boot.asm` next to the
  script. Result with fpu64: `P2I X87 002E ................. FAILS=00 END` (one minute).
