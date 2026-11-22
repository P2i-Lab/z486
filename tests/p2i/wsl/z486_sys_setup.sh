#!/bin/bash
# The whole-system Verilator harness of z486_MiSTer in WSL: /root/z486sim/mister-$V
#   V=fpu64 (default): the CPU of the local working tree (branch p2i/fpu64) with our x87
#   V=ref:             the CPU at its pinned commit 62ae68e, z486's own x87
# Nothing is installed in WSL: SDL2, libpng and zlib headers come from /root/z486sim/deps
# (wsl_get_dev.sh), the libraries are the ones already present.
set -e
V=${V:-fpu64}
SRCM="/root/src/z486_MiSTer"
SRCZ="/root/src/z486"
D=/root/z486sim/mister-$V
DEPS=/root/z486sim/deps
mkdir -p $D $DEPS/lib
ln -sf /usr/lib/aarch64-linux-gnu/libz.so.1 $DEPS/lib/libz.so
ln -sf /usr/lib/aarch64-linux-gnu/libpng16.so.16 $DEPS/lib/libpng16.so
ln -sf /usr/lib/aarch64-linux-gnu/libSDL2-2.0.so.0 $DEPS/lib/libSDL2.so
rsync -a --delete --exclude .git --exclude 'verilator/obj_dir*' --exclude output_files --exclude 'src/z486' \
      --exclude 'verilator/*.vhd' --exclude 'verilator/shots*' "$SRCM/" $D/
mkdir -p $D/src/z486
if [ "$V" = ref ]; then
  rm -rf $D/src/z486; mkdir -p $D/src/z486
  git -c safe.directory='*' -C "$SRCZ" archive 62ae68e -- . ':!tests' | tar -x -C $D/src/z486
else
  rsync -a --delete --exclude .git --exclude tests "$SRCZ/" $D/src/z486/
fi
find $D -type f \( -name '*.py' -o -name '*.sh' -o -name '*.sv' -o -name '*.svh' -o -name '*.v' -o -name '*.vh' \
     -o -name '*.hex' -o -name '*.mif' -o -name '*.mem' -o -name '*.cpp' -o -name '*.c' -o -name '*.h' \
     -o -name 'Makefile' \) -exec sed -i 's/\r$//' {} +
cd $D/verilator
# the author's local path of a header that is in this folder
sed -i 's#"../../12.386tang/verilator/scancode.h"#"scancode.h"#' main.cpp
# Verilator 5.020 does not take an initializer on an unpacked-array net: variables instead
python3 -I /root/z486scratch/fix_v5020.py ../src
# Verilator 5.020 wants the packages before the files that import them; our x87 instead of
# z486's for the fpu64 variant (edit_mk.py)
cp /root/z486scratch/edit_mk.py /root/z486sim/edit_mk.py
python3 -I /root/z486sim/edit_mk.py Makefile $V
XF=""
[ "$V" != ref ] && XF="-DX87_FPU64=1"
grep -n "x87" Makefile | cut -c1-150 | head -12
echo "== build $V ($(date +%H:%M:%S))"
nice -n 10 make VERILATOR_BUILD_JOBS=${JOBS:-6} VERILATOR_X_FLAGS="$XF" \
  SDL_CFLAGS="-I$DEPS/root/usr/include -I$DEPS/root/usr/include/SDL2 -I$DEPS/root/usr/include/aarch64-linux-gnu -D_REENTRANT" \
  SDL_LIBS="-L$DEPS/lib -lSDL2" \
  PNG_CFLAGS="-I$DEPS/root/usr/include/libpng16" \
  PNG_LIBS="-L$DEPS/lib -lpng16 -lz" > /root/z486sim/build-mister-$V.log 2>&1 \
  || { grep -m 14 -B1 -A5 "%Error\|rror:" /root/z486sim/build-mister-$V.log | cut -c1-240; tail -4 /root/z486sim/build-mister-$V.log | cut -c1-240; exit 1; }
echo "built ($(date +%H:%M:%S))"; ls -la obj_dir/Vz486_mister_sim | awk '{print $5, $9}'
