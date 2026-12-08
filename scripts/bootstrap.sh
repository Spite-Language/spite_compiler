#!/usr/bin/env bash
# Builds this compiler with the installed one, as ARCHITECTURE.md ("How the compiler is built") describes (D1887:
# "we just need the installed, and the new one we generate which becomes the installed, if you need history go to git"):
#   1. the installed compiler, .spite/spite.exe, builds this checkout's source (the program compiler/);
#   2. that compiler builds the source again, and again, until two builds write the same bytes;
#   3. the fixed point becomes the installed compiler, and the one before it is kept as .spite/spite.exe.replaced<N>.
# The rounds are left in .spite/bootstrap/. The standard library is the repository spite_standard_library, cloned
# beside this one.
#
#   bash scripts/bootstrap.sh
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
parent="$(dirname "$root")"
name="$(basename "$root")"
work="$root/.spite/bootstrap"
installed="$root/.spite/spite.exe"

fail() {
    echo "bootstrap: $1" >&2
    exit 1
}

[ "$name" = "spite_compiler" ] || fail "this repository is cloned as '$name': clone it as spite_compiler, a snake_case folder the compiler can build"
[ -d "$parent/spite_standard_library/windows" ] ||
    fail "the standard library is not beside this repository: gh repo clone Spite-Language/spite_standard_library $parent/spite_standard_library"
[ -f "$installed" ] && [ -f "${installed%.exe}.functions" ] ||
    fail "no compiler is installed: put the latest release's spite.exe and spite.functions in $root/.spite/"

rm -rf "${work:?}"
mkdir -p "$work"

build() {
    # build <compiler> <round>: the compiler builds this checkout's source, the folder compiler/ it runs in, into
    # .spite/bootstrap/spite_<round>.exe
    (cd "$root/compiler" && "$1" --build --executable-path="../.spite/bootstrap/spite_$2.exe") || fail "build $2 by $1 failed"
    [ -f "$work/spite_$2.exe" ] || fail "$1 wrote no compiler"
}

previous="$installed"
round=1
fixed=""
while [ $round -le 4 ]; do
    echo "bootstrap: build $round of the source by $previous"
    build "$previous" $round
    if cmp -s "$previous" "$work/spite_$round.exe" && cmp -s "${previous%.exe}.functions" "$work/spite_$round.functions"; then
        fixed="$work/spite_$round.exe"
        break
    fi
    previous="$work/spite_$round.exe"
    round=$((round + 1))
done
[ -n "$fixed" ] || fail "no fixed point after four builds: $work/spite_3.exe and $work/spite_4.exe differ"

if [ $round -eq 1 ]; then
    echo "bootstrap: the installed compiler is already the fixed point of this source"
    exit 0
fi
echo "bootstrap: fixed point: build $round writes the same bytes as build $((round - 1))"
highest="$(ls "$root/.spite" | sed -n 's/^spite\.\(exe\|functions\)\.replaced\([0-9][0-9]*\)$/\2/p' | sort -n | tail -n 1)"
replaced=$((${highest:-0} + 1))
mv -n "$installed" "$root/.spite/spite.exe.replaced$replaced"
mv -n "${installed%.exe}.functions" "$root/.spite/spite.functions.replaced$replaced"
cp "$fixed" "$installed"
cp "${fixed%.exe}.functions" "${installed%.exe}.functions"
echo "bootstrap: installed $installed; the compiler before it is .spite/spite.exe.replaced$replaced"
