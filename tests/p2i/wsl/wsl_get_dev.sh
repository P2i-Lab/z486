#!/bin/bash
# development headers for the z486 full-system harness WITHOUT installing anything in WSL:
# the .deb files are downloaded and unpacked under /root/z486sim/deps (private to this work)
set -e
D=/root/z486sim/deps
mkdir -p $D/debs $D/root && cd $D/debs
for p in libsdl2-dev libpng-dev zlib1g-dev; do
  ls ${p}_*.deb > /dev/null 2>&1 || apt-get download $p 2>&1 | tail -1
done
ls -la *.deb | awk '{print $5, $9}'
for f in *.deb; do dpkg -x $f $D/root; done
find $D/root -name "SDL.h" -o -name "png.h" -o -name "zlib.h" | head
# unversioned names of the libraries already installed, for the linker
L=$D/lib; mkdir -p $L
for n in SDL2-2.0 png16 z; do
  so=$(ls /usr/lib/aarch64-linux-gnu/lib$n.so.* 2>/dev/null | head -1)
  echo "lib$n -> $so"
done
