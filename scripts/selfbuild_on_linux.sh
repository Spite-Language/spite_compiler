#!/bin/sh
# Builds this compiler on Linux with a compiler built for Linux, until two rounds write the same bytes, as
# ARCHITECTURE.md ("How the compiler is built") describes; the standard library is spite_standard_library beside this
# repository, as on Windows. The first compiler is either built on Windows
# (spite.exe --build --target-operating-system=linux --executable-path=linux.exe in compiler/, then copied over) or
# an earlier Linux round. Each round's time and peak memory come from /usr/bin/time (apt install time); the rounds are
# left in .spite/linux_rounds/rN.exe, and the fixed point is .spite/linux_rounds/fixed.exe. Exits 0 at the fixed point,
# 1 when a round fails, 2 when ROUNDS pass without one.
#
#   sh scripts/selfbuild_on_linux.sh FIRST_COMPILER [ROUNDS]
set -u
first=${1:?name the Linux compiler that builds round 1}
rounds=${2:-4}
root=$(cd "$(dirname "$0")/.." && pwd)
library=$(dirname "$root")/spite_standard_library
out=$root/.spite/linux_rounds
[ -d "$library/linux" ] || { echo "the standard library is not beside this repository: $library"; exit 1; }
[ -x /usr/bin/time ] || { echo "/usr/bin/time is missing: apt install time"; exit 1; }
rm -rf -- "${out:?}"
mkdir -p "$out"
cp "$first" "$out/r0.exe" && cp "${first%.exe}.functions" "$out/r0.functions" || exit 1
round=1
while [ "$round" -le "$rounds" ]; do
  previous=$out/r$((round - 1)).exe
  made=$out/r$round.exe
  echo "round $round: $(date +%T)"
  chmod +x "$previous"
  (cd "$root/compiler" && /usr/bin/time -v "$previous" --build --target-operating-system=linux \
    "--standard-library-path=$library" "--executable-path=$made" > "$out/r$round.log" 2> "$out/r$round.time")
  code=$?
  grep -E "Elapsed|Maximum resident" "$out/r$round.time"
  [ "$code" = 0 ] && [ -f "$made" ] || { echo "round $round failed with exit $code:"; tail -5 "$out/r$round.log"; exit 1; }
  if cmp -s "$previous" "$made" && cmp -s "${previous%.exe}.functions" "${made%.exe}.functions"; then
    cp "$made" "$out/fixed.exe" && cp "${made%.exe}.functions" "$out/fixed.functions"
    echo "fixed point at round $round: $(sha256sum "$made" | cut -c1-64)"
    exit 0
  fi
  round=$((round + 1))
done
echo "no fixed point after $rounds rounds"
exit 2
