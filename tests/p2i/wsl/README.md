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
