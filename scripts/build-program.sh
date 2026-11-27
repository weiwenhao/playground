#!/bin/sh
# usage: build-program <dir> [mode]
#
# Builds <dir>/main.<mode> (mode: n or x, default n) into <dir>/main with the compiler getting 12 seconds.
# It runs inside the directory and strips the directory name from compiler diagnostics so they read
# main.n:2:13 or main.x:2:13 rather than a host path. Exit code is the compiler's, 137 on timeout.
dir="$1"
mode="${2:-n}"
case "$mode" in
    n|x) ;;
    *) echo "unsupported mode: $mode" >&2; exit 1 ;;
esac

cd "$dir" || exit 1
nax_bin=/usr/local/nax/bin/nax
[ -x "$nax_bin" ] || nax_bin=/usr/local/nature/bin/nature

err="$(mktemp)"
timeout -s KILL 12 "$nax_bin" build --target linux_amd64 -o main "main.$mode" 2>"$err"
rc=$?
sed "s#playgrounds-[0-9]*/##g" "$err" >&2
rm -f "$err"
exit $rc
