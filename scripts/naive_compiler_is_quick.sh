#!/usr/bin/env bash
# Shows that a development build of the compiler stays quick (D4433, spite_compiler#854): builds this source with
# --hot-reload (the naive compiler, every function translated on its own), checks that its helper objects leave out
# the defaults their constructors replace, and times spec test console_error compiled by it.
# It builds a whole compiler, so it is a script and not a spite_spec test.
#
#   bash scripts/naive_compiler_is_quick.sh
#
# COMPILER names the compiler that builds the naive one (default .spite/spite.exe), LIMIT the most seconds
# console_error may take (default 50: over 170 s before #854, 35 s after it on a loaded machine, where hr9's naive compiler took 34 s). Exits 1 when a check fails.
set -uo pipefail

here="$(cd "$(dirname "$0")/.." && pwd)"
parent="$(cd "$here/.." && pwd)"
compiler="${COMPILER:-$here/.spite/spite.exe}"
limit="${LIMIT:-50}"
work="$here/.spite/naive_check"
library="$(cygpath -m "$parent/spite_standard_library")"
failed=0

check() {
  if [ "$2" = "true" ]; then
    echo "ok: $1"
  else
    echo "FAILED: $1"
    failed=1
  fi
}

# The naive compiler is a development program: running it starts a compile server beside it, which builds this
# source again. Stop every process of this check when it ends.
stop_the_servers() {
  powershell -NoProfile -Command "Get-CimInstance Win32_Process | Where-Object { \$_.CommandLine -like '*$(cygpath -w "$work")*' -and \$_.Name -ne 'powershell.exe' } | ForEach-Object { Stop-Process -Id \$_.ProcessId -Force -ErrorAction SilentlyContinue }"
}
trap stop_the_servers EXIT

rm -rf "${work:?}"
mkdir -p "$work/console_error"
naive="$work/naive.exe"
start=$SECONDS
(cd "$here/compiler" && "$compiler" --hot-reload --build "--standard-library-path=$library" \
  "--executable-path=$(cygpath -w "$naive")") > "$work/build.txt" 2>&1
built=$?
echo "the naive compiler built in $((SECONDS - start)) seconds"
if [ $built -ne 0 ] || [ ! -f "$naive" ]; then
  tail -20 "$work/build.txt"
  echo "FAILED: the source does not build with --hot-reload"
  exit 1
fi

# A helper made for each variable the builder builds: its constructor replaces the context and values its
# defaults would make (a whole resolver), so a naive build that made them is 5x slower.
host="$work/naive.reload_host"
check "Building.Fitting leaves out the defaults its constructor replaces" \
  "$(grep -q 'Building.Fitting.Fitting\$defaults' "$host" && echo true)"
check "Building.Context leaves out the defaults its constructor replaces" \
  "$(grep -q 'Building.Context.Context\$defaults' "$host" && echo true)"

cp -r "$parent/spite_spec/tests/console_error/." "$work/console_error/"
flags=""
written_flags="$parent/spite_spec/tests/console_error/flags.txt"
[ -f "$written_flags" ] && flags="$(tr -d '\r' < "$written_flags")"
start=$SECONDS
(cd "$work/console_error" && timeout $((limit * 3)) "$naive" "--standard-library-path=$library" $flags --build) \
  > "$work/console_error.txt" 2>&1
compiled=$?
spent=$((SECONDS - start))
echo "console_error compiled by the naive compiler in $spent seconds (exit $compiled)"
check "console_error compiles with the naive compiler" "$([ $compiled -eq 0 ] && echo true)"
check "console_error takes at most $limit seconds" "$([ $spent -le "$limit" ] && echo true)"

exit $failed
