#!/bin/sh
# usage: run-sandbox <executable>
#
# Runs one compiled program in a throwaway container: no network, a read-only root, no capabilities, 128 MB of memory,
# half a cpu, 64 processes and 8 seconds. Stdout and stderr come out together, cut at 64 KiB (a line says so). The exit
# code is the program's, 137 when the time ran out.
#
# Nothing may stay in the background holding this script's output open: the server reads until that closes.
exe="$1"
name="playground-$$-$(date +%s)"
status="$(mktemp)"
out="$(mktemp)"
trap 'docker rm -f "$name" >/dev/null 2>&1; rm -f "$status" "$out"' EXIT

# --init puts a real init at pid 1: a program that is pid 1 itself cannot be killed by the timeout next to it. The
# outer timeout is a second stop from outside, the trap above then removes whatever is left of the container.
{
    timeout 12 docker run --rm --init --name "$name" \
        --network none \
        --read-only --tmpfs /tmp:rw,noexec,nosuid,size=16m \
        --cap-drop ALL --security-opt no-new-privileges \
        --memory 128m --memory-swap 128m --cpus 0.5 --pids-limit 64 \
        --ulimit nofile=64:64 --ulimit core=0 \
        --user 65534:65534 \
        -v "$exe:/app/main:ro" \
        alpine:3.18 timeout -s KILL 8 /app/main 2>&1
    echo $? > "$status"
} | head -c 65536 > "$out"

cat "$out"
if [ "$(wc -c < "$out")" -ge 65536 ]; then
    printf '\n[output truncated at 64 KiB]\n'
    exit 0
fi
exit "$(cat "$status")"
