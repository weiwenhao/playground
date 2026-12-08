#!/usr/bin/env bash
# End-to-end smoke tests for a running nax-playground server.
# usage: scripts/smoke-test.sh [base_url]
set -euo pipefail

BASE_URL="${1:-http://127.0.0.1:8888}"
HEALTH_PATH="${HEALTH_PATH:-/hello}"

echo "Waiting for ${BASE_URL}${HEALTH_PATH}..."
ready=0
for _ in $(seq 1 30); do
  if [ "$(curl -fsS --max-time 3 "${BASE_URL}${HEALTH_PATH}" 2>/dev/null || true)" = "hello world" ]; then
    ready=1
    break
  fi
  sleep 0.5
done
if [ "$ready" -ne 1 ]; then
  echo "FAIL: server did not become ready at ${BASE_URL}${HEALTH_PATH}" >&2
  exit 1
fi
echo "OK: healthcheck"

run_expect() {
  local name="$1"
  local query="$2"
  local code="$3"
  local expected_status="$4"
  local expected_substring="$5"

  local body_file
  body_file="$(mktemp)"
  local status
  status="$(curl -sS --max-time 25 -o "$body_file" -w "%{http_code}" \
    -X POST "${BASE_URL}/api/playgrounds/run${query}" \
    -H "Content-Type: text/plain" \
    --data-binary "$code")"
  local body
  body="$(cat "$body_file")"
  rm -f "$body_file"

  if [ "$status" != "$expected_status" ]; then
    echo "FAIL [$name]: expected HTTP $expected_status, got $status; body=$body" >&2
    exit 1
  fi
  if ! printf '%s' "$body" | grep -Fq "$expected_substring"; then
    echo "FAIL [$name]: expected body to contain [$expected_substring], got: $body" >&2
    exit 1
  fi
  echo "OK: $name"
}

run_expect "default-n" "" $'fn main() {\n    println(\'hello n\')\n}' 200 '"data":"hello n\n"'
run_expect "explicit-n" "?mode=n" $'fn main() {\n    println(1 + 2)\n}' 200 '"data":"3\n"'
run_expect "x-arena" "?mode=x" $'import allocator.arena\ntype book_t = struct{\n    string title\n    int pages\n}\nfn main() {\n    var ar = arena.init(4096)\n    defer ar.deinit()\n    var b = ar.new(book_t{title: \'nax\', pages: 42})\n    println(b.title, b.pages)\n}' 200 '"data":"nax 42\n"'
run_expect "x-vec" "?mode=x" $'import allocator as ac\nfn main() {\n    var list = vec<int>.alloc(&ac.heap, 0, 3)\n    defer list.deinit()\n    list[0] = 12\n    list.push(100)\n    println(list.len(), list[0], list[3])\n}' 200 '"data":"4 12 100\n"'
run_expect "n-macro" "?mode=n" $'macro swap(ident a, ident b) -> quote {\n    var tmp = $a\n    $a = $b\n    $b = tmp\n}\n\nfn main() {\n    int a = 1\n    int b = 2\n    int tmp = 100\n    @swap(a, b)\n    println(a, b, tmp)\n}' 200 '"data":"2 1 100\n"'
run_expect "x-asm" "?mode=x" $'asm scale(ptr<[f64;8]> p, ptr<[f64;8]> k) {\n    f64x8 x = VLD [p]\n    f64x8 f = VLD [k]\n    x = VMUL x, f\n    [p] = VST x\n    RET\n}\n\nfn main() {\n    [f64;8] v = [1.0, 2.0, 3.0, 4.0, 5.0, 6.0, 7.0, 8.0]\n    [f64;8] k = [2.0, 2.0, 2.0, 2.0, 2.0, 2.0, 2.0, 2.0]\n    scale(&v, &k)\n    println(v[0], v[7])\n}' 200 '"data":"2.000000 16.000000\n"'
run_expect "x-inst" "?mode=x" $'#target amd64\ninst ROR {\n    (amd64.RAX x, imm n):(amd64.RAX r) -> {\n        return [0x48, 0xc1, 0xc8, n.val as u8]\n    }\n    (amd64.RAX x, amd64.RCX n):(amd64.RAX r) -> {\n        return [0x48, 0xd3, 0xc8]\n    }\n}\n\nasm rotate(u64 x, u64 n):u64 {\n    a = ROR x, n\n    b = ROR a, 8\n    RET b\n}\n\nfn main() {\n    println(rotate(65536, 4))\n}' 200 '"data":"16\n"'
run_expect "x-diagnostic-filename" "?mode=x" $'fn main() { unknown_ident }' 200 'main.x:1:'
run_expect "invalid-mode" "?mode=bad" $'fn main() {}' 400 '"error":"unsupported mode"'

echo "ALL SMOKE TESTS PASSED"
