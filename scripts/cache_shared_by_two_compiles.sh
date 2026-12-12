#!/bin/bash
# cache_shared_by_two_compiles.sh COMPILER SLOP [LIBRARY]: spite_compiler#865's test of the machine-wide cache.
# Two different Slop programs (checks/hot_reload_check and checks/navigation_check of the Slop folder SLOP, a copy:
# a --check may rewrite it) are checked once each with an empty cache of their own (the expected answers), then both
# at once on one fresh shared cache, then each again on that warm cache. It passes when every answer (exit code and
# output) equals the expected one, the shared cache holds exactly as many entries as the two separate caches held
# together less the entries they share (one set of Slop entries, none written twice), the warm runs add no entry,
# and no temporary file is left behind.
compiler=$(cd "$(dirname "$1")" && pwd)/$(basename "$1"); slop=${2:?}; library=${3:-}
work=$(mktemp -d); trap 'rm -rf "${work:?}"' EXIT
first=checks/hot_reload_check; second=checks/navigation_check
flags=(--check); [ -n "$library" ] && flags+=(--standard-library-path="$library")
check() { # check FOLDER CACHE OUT
  (cd "$slop/$1" && SPITE_CACHE="$2" timeout 1800 "$compiler" "${flags[@]}" > "$3" 2>&1; echo "exit $?" >> "$3")
  sed -i "s#$slop/##g" "$3"
}
entries() { find "$1" -path "*/objects/*" -type f 2>/dev/null | sed 's#.*/##' | sort; }
check $first "$work/alone_first" "$work/expected_first"
check $second "$work/alone_second" "$work/expected_second"
check $first "$work/shared" "$work/first" & check $second "$work/shared" "$work/second" & wait
failed=0
cmp -s "$work/expected_first" "$work/first" || { echo "FAIL: $first answered differently on the shared cache"; diff "$work/expected_first" "$work/first" | head; failed=1; }
cmp -s "$work/expected_second" "$work/second" || { echo "FAIL: $second answered differently on the shared cache"; diff "$work/expected_second" "$work/second" | head; failed=1; }
entries "$work/alone_first" > "$work/keys_first"; entries "$work/alone_second" > "$work/keys_second"
expected=$(sort -u "$work/keys_first" "$work/keys_second" | wc -l); shared=$(entries "$work/shared" | wc -l)
both=$(comm -12 "$work/keys_first" "$work/keys_second" | wc -l)
echo "entries: $first alone $(wc -l < "$work/keys_first"), $second alone $(wc -l < "$work/keys_second"), shared by both $both, one shared cache $shared (expected $expected)"
[ "$shared" = "$expected" ] || { echo "FAIL: the shared cache holds $shared entries, expected $expected"; failed=1; }
[ "$both" -gt 0 ] || { echo "FAIL: the two programs share no entry"; failed=1; }
check $first "$work/shared" "$work/first_again"; check $second "$work/shared" "$work/second_again"
cmp -s "$work/expected_first" "$work/first_again" && cmp -s "$work/expected_second" "$work/second_again" || { echo "FAIL: a warm run answered differently"; failed=1; }
again=$(entries "$work/shared" | wc -l)
[ "$again" = "$shared" ] || { echo "FAIL: the warm runs wrote $((again - shared)) entries"; failed=1; }
left=$(find "$work/shared" -path "*/temporary/*" -type f | wc -l)
[ "$left" = 0 ] || { echo "FAIL: $left temporary files left"; failed=1; }
[ $failed = 0 ] && echo "PASS: two compiles at once share one set of entries and answer as alone"
exit $failed
