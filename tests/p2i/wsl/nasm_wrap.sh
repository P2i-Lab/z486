#!/bin/bash
# nasm for WSL: runs the Windows NASM 3.02 of the ao486 work in a world-readable copy under
# /tmp (the Windows side can neither start in nor read /root), then copies the outputs back.
# Handles the forms used by the z486 tests: nasm [-f FMT] [-o OUT] [-l LST] [-I DIR]... IN
NASM="/root/src/nasm-3.02/extrait/nasm-3.02/nasm.exe"
out=""; lst=""; in=""; pass=()
while [ $# -gt 0 ]; do
  case "$1" in
    -o) out="$2"; shift 2 ;;
    -o*) out="${1:2}"; shift ;;
    -l) lst="$2"; shift 2 ;;
    -l*) lst="${1:2}"; shift ;;
    -I) pass+=("-I"); shift; idirs+=("$1"); pass+=("__IDIR${#idirs[@]}__"); shift ;;
    -I*) idirs+=("${1:2}"); pass+=("-I__IDIR${#idirs[@]}__"); shift ;;
    -v|-h) exec "$NASM" "$1" ;;
    -f|-D|-U|-W|-w|-O|-P) pass+=("$1" "$2"); shift 2 ;;
    -*) pass+=("$1"); shift ;;
    *) in="$1"; shift ;;
  esac
done
[ -n "$in" ] || exec "$NASM" "${pass[@]}"
tmp=$(mktemp -d /tmp/nasmw.XXXXXX); chmod 777 "$tmp"
src_dir=$(cd "$(dirname "$in")" && pwd)
cp -r "$src_dir"/. "$tmp/src/" 2>/dev/null || { mkdir -p "$tmp/src"; cp -r "$src_dir"/. "$tmp/src/"; }
chmod -R a+rwX "$tmp"
args=()
for a in "${pass[@]}"; do
  if [[ "$a" =~ __IDIR([0-9]+)__ ]]; then
    k=${BASH_REMATCH[1]}; d="${idirs[$((k-1))]}"; dd="$tmp/inc$k"; mkdir -p "$dd"; cp -r "$d"/. "$dd/"; chmod -R a+rwX "$dd"
    args+=("${a/__IDIR${k}__/../inc$k/}")
  else
    args+=("$a")
  fi
done
cd "$tmp/src"
o_arg=(); l_arg=()
[ -n "$out" ] && o_arg=(-o out.bin)
[ -n "$lst" ] && l_arg=(-l out.lst)
"$NASM" "${args[@]}" "${o_arg[@]}" "${l_arg[@]}" "$(basename "$in")"
rc=$?
[ $rc -eq 0 ] && [ -n "$out" ] && cp out.bin "$out"
[ -n "$lst" ] && [ -f out.lst ] && cp out.lst "$lst"
cd /tmp; rm -rf "$tmp"
exit $rc
