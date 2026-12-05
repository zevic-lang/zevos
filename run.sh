#!/bin/sh
# Builds the kernel and the image, boots it in QEMU with a disk, and checks a session of the shell.
# usage: ./run.sh   (zevicc, zevpm and zevimg on PATH, or in $ZEVIC_BIN; needs qemu and xorriso)
set -eu
HERE=$(cd "$(dirname "$0")" && pwd)
if [ -n "${ZEVIC_BIN:-}" ]; then PATH="$ZEVIC_BIN:$PATH"; fi
cd "$HERE"
for t in qemu-system-x86_64 xorriso; do
    command -v "$t" >/dev/null 2>&1 || { echo "skipped: $t is not installed"; exit 0; }
done
zevimg build >/dev/null
DISK=$(mktemp -u)
trap 'rm -f "$DISK"' EXIT
OUT=$( (sleep 4; for c in "format" "yes" "write a.txt hello disk" "peek 0xffffffff80000000 b" "peek 0 b" "cat a.txt" "calc (1<<40)+0x10" "calc 1/0" "fill 0 1 1" "write a.txt rewritten" "append b.txt one" "append b.txt two" "wc b.txt" "grep tw b.txt" "date" "pci" "regs" "samples" "run hello.bas" "run primes.bas" "compile hello.bas h.com" "run h.com"; do printf '%s\r' "$c"; sleep 1; done; sleep 1) |
    zevimg run --headless --disk "$DISK" --timeout 40 2>/dev/null || true)
# a second boot: the file is still on the disk
OUT2=$( (sleep 4; printf 'cat a.txt\r'; sleep 1; printf 'cat b.txt\r'; sleep 1) | zevimg run --headless --disk "$DISK" --timeout 8 2>/dev/null || true)
fail() { echo "FAILED: $1"; echo "$OUT"; echo "$OUT2"; exit 1; }
echo "$OUT" | grep -q "hello disk" || fail "cat after write"
echo "$OUT" | grep -q "page fault" || fail "a fault at a typed address"
echo "$OUT" | grep -q "1099511627792  0x10000000010" || fail "calc"
echo "$OUT" | grep -q "not a good expression" || fail "calc of 1/0"
echo "$OUT" | grep -q "2 lines, 2 words, 8 bytes" || fail "append and wc"
echo "$OUT" | grep -qE "^20[0-9][0-9]-[01][0-9]-[0-3][0-9] [0-2][0-9]:[0-5][0-9]:[0-5][0-9]" || fail "date"
echo "$OUT" | grep -q "device(s)" || fail "pci"
echo "$OUT" | grep -q "cr3 " || fail "regs"
echo "$OUT" | grep -q "^5	25" || fail "a BASIC program compiled and run"
echo "$OUT" | grep -q "^2 3 5 7 11 13 17 19 23 29" || fail "BASIC: loops, MOD, a jump out of a loop"
echo "$OUT" | grep -q "bytes of machine code written" || fail "compile to a COM file"
test "$(echo "$OUT" | grep -c '^5	25')" -ge 2 || fail "running the COM file"
echo "$OUT" | grep -qE "0xffffffff80000000: [0-9a-f]{2}  \([0-9]+\)" || fail "peek"
echo "$OUT2" | grep -q "files are kept" || fail "the file system after a reboot"
echo "$OUT2" | grep -q "rewritten" || fail "the file after a reboot"
echo "zevos: ok (shell, peek, fault, calc, date, pci, files, reboot, BASIC compile and run)"
