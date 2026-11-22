#!/bin/bash
# boot of the FreeDOS image of z486_MiSTer in the whole-system simulator (headless):
#   z486_sys_run.sh [VARIANT] [END_SIM_TIME] [extra options...]
V=${1:-fpu64}; END=${2:-600000000}; shift 2 2>/dev/null
D=/root/z486sim/mister-$V/verilator
K=/root/z486sim/disks; mkdir -p $K
if [ ! -f $K/.done ]; then
  python3 -I - <<'PY'
import zipfile
z = zipfile.ZipFile("/root/z486sim/mister-fpu64/verilator/freedos.zip")
for i in z.infolist():
    print(i.filename, i.file_size)
z.extractall("/root/z486sim/disks")
PY
  touch $K/.done
fi
ls -la $K | awk '{print $5, $9}' | tail -5
cd $D
IMG=$(ls $K/*.vhd $K/*/*.vhd $K/*.img 2>/dev/null | head -1)
echo "disk: $IMG"
rm -rf /root/z486sim/shots-$V; mkdir -p /root/z486sim/shots-$V
echo "== run ($(date +%H:%M:%S))"
SDL_VIDEODRIVER=dummy SDL_AUDIODRIVER=dummy nice -n 10 timeout ${TMO:-1500} ./obj_dir/Vz486_mister_sim --headless --disk "$IMG" --no-audio-clock --end $END \
   --screenshot-dir /root/z486sim/shots-$V --screenshot-interval ${SHOT:-100000000} "$@" > /root/z486sim/sys-$V.log 2>&1
echo "exit $? ($(date +%H:%M:%S))"
tail -25 /root/z486sim/sys-$V.log | cut -c1-200
ls /root/z486sim/shots-$V | tail -5
