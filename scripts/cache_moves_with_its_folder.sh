#!/bin/bash
# cache_moves_with_its_folder.sh COMPILER ROOT CHECK [LIBRARY]: spite_compiler#865's test that a cache folder can be sent to someone.
# ROOT is a program's repository (Slop, say) and CHECK the folder of one program in it (checks/hot_reload_check).
# The program is checked once from a copy of ROOT with an empty cache of its own; then the cache folder and ROOT are
# both copied to other paths, and the program is checked again from the new copy with the copied cache. It passes when
# both checks answer the same (paths aside), the second writes no entry (every file is taken from the copied cache),
# and no entry holds the first copy's path or the cache's own path.
compiler=$(cd "$(dirname "$1")" && pwd)/$(basename "$1"); root=${2:?}; check=${3:?}; library=${4:-}
work=$(mktemp -d); trap 'rm -rf "${work:?}"' EXIT
flags=(--check); [ -n "$library" ] && flags+=(--standard-library-path="$library")
mkdir -p "$work/here/cache" "$work/there"
cp -r "$root" "$work/here/program"
checked() { # checked PROGRAM CACHE OUT
  (cd "$1/$check" && SPITE_CACHE="$2" timeout 1800 "$compiler" "${flags[@]}" > "$3" 2>&1; echo "exit $?" >> "$3")
  sed -i "s#$1/##g" "$3"
}
entries() { find "$1" -path "*/objects/*" -type f | wc -l; }
checked "$work/here/program" "$work/here/cache" "$work/first"
before=$(entries "$work/here/cache")
cp -r "$work/here/cache" "$work/there/cache"
cp -r "$root" "$work/there/program"
checked "$work/there/program" "$work/there/cache" "$work/second"
after=$(entries "$work/there/cache")
failed=0
echo "entries: $before written by the first check, $after after the second from the moved cache"
[ "$before" -gt 0 ] || { echo "FAIL: the first check kept no entry"; failed=1; }
cmp -s "$work/first" "$work/second" || { echo "FAIL: the moved cache changed the answer"; diff "$work/first" "$work/second" | head; failed=1; }
[ "$after" = "$before" ] || { echo "FAIL: the second check wrote $((after - before)) entries: the moved cache was not reused"; failed=1; }
here=$(grep -rla "$work/here\|$(cygpath -m "$work/here" 2>/dev/null || echo "$work/here")" "$work/there/cache" | wc -l)
[ "$here" = 0 ] || { echo "FAIL: $here cache files hold the first copy's path"; failed=1; }
[ $failed = 0 ] && echo "PASS: the cache folder moved to another path and was reused whole"
exit $failed
