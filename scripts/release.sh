#!/usr/bin/env bash
# Publishes a release of the compiler (D1761). Mortaro runs it, and only once he says the language is stable: no agent
# runs this script, creates a tag or a release, or calls `gh release create` (AGENTS.md).
#
#   bash scripts/release.sh <version>
#
# Given a version, it:
#   1. checks the version is the next one after the last release tag (`v<major>.<minor>.<patch>`); the first is 0.0.1;
#   2. checks spite_compiler, spite_standard_library, spite_spec and spite_documentation, cloned side by side, are on
#      master, clean and the same as origin/master;
#   3. builds the fixed point: the installed .spite/spite.exe builds compiler/, and each compiler builds it again
#      until two builds write the same bytes, with no source rewritten;
#   4. installs the fixed point as .spite/spite.exe (the one before it kept as spite.exe.replaced<N>) and runs the whole
#      suite of spite_spec with it, the documentation's programs included: no failure;
#   5. tags the commit `v<version>` and pushes the tag;
#   6. publishes the release with the compiler and its .functions file, naming the commits of the other repositories.
#
# No bootstrap seed is pointed at the release. D1764: "bootstrap shouldnt even exist once we release a stable version,
# we just use stable to build with a output to same place", and D1887 ended the stepping stones, so the first stable
# release replaces scripts/bootstrap.sh and its SEED_TAG: from then on the latest release builds the compiler, writing to
# .spite/spite.exe. The script reminds you while scripts/bootstrap.sh is still there.
set -euo pipefail

fail() {
    echo "release: $1" >&2
    exit 1
}

[ -z "${CLAUDECODE:-}" ] || fail "an agent may not release (D1761): Mortaro runs this script himself"
[ -t 0 ] || fail "run this from a terminal: it asks you to confirm the release"
[ $# -eq 1 ] || fail "give the version: bash scripts/release.sh 0.0.1"

version="$1"
[[ "$version" =~ ^([0-9]+)\.([0-9]+)\.([0-9]+)$ ]] || fail "'$version' is not a version: write <major>.<minor>.<patch>, like 0.0.1"
tag="v$version"

root="$(cd "$(dirname "$0")/.." && pwd)"
parent="$(dirname "$root")"
work="$root/.spite/release"
repositories=(spite_compiler spite_standard_library spite_spec spite_documentation)

# 1. the version follows the last release
last="$(git -C "$root" tag --list 'v*' | grep -E '^v[0-9]+\.[0-9]+\.[0-9]+$' | sed 's/^v//' | sort -V | tail -n 1 || true)"
if [ -z "$last" ]; then
    [ "$version" = "0.0.1" ] || fail "there is no release yet, so the first is 0.0.1, not $version"
else
    IFS=. read -r major minor patch <<<"$last"
    allowed=("$major.$minor.$((patch + 1))" "$major.$((minor + 1)).0" "$((major + 1)).0.0")
    printf '%s\n' "${allowed[@]}" | grep -qx "$version" ||
        fail "the last release is $last, so the next is ${allowed[0]}, ${allowed[1]} or ${allowed[2]}, not $version"
fi
if git -C "$root" rev-parse -q --verify "refs/tags/$tag" >/dev/null; then
    fail "the tag $tag already exists"
fi

# 2. every repository is master, clean and pushed
for repository in "${repositories[@]}"; do
    folder="$parent/$repository"
    [ -d "$folder/.git" ] || fail "$repository is not beside spite_compiler: gh repo clone Spite-Language/$repository $folder"
    git -C "$folder" fetch --quiet origin master || fail "could not fetch $repository"
    branch="$(git -C "$folder" rev-parse --abbrev-ref HEAD)"
    [ "$branch" = master ] || fail "$repository is on $branch, not master"
    [ -z "$(git -C "$folder" status --porcelain)" ] || fail "$repository has changes that are not committed"
    [ "$(git -C "$folder" rev-parse HEAD)" = "$(git -C "$folder" rev-parse origin/master)" ] ||
        fail "$repository is not the same as origin/master: pull or push first"
done
commit="$(git -C "$root" rev-parse --short=8 HEAD)"

echo "release: $tag of spite_compiler $commit"
read -r -p "release: type the version again to release it: " typed
[ "$typed" = "$version" ] || fail "you typed '$typed', not $version: nothing was released"

# 3. the fixed point, from the installed compiler
mkdir -p "$work"
previous="$root/.spite/spite.exe"
[ -f "$previous" ] || fail "no compiler is installed in .spite/spite.exe to build the release with"
round=1
fixed=""
while [ $round -le 4 ]; do
    echo "release: build $round of compiler/ by $previous"
    rm -f "$work/spite_$round.exe" "$work/spite_$round.functions"
    (cd "$root/compiler" && "$previous" --build --executable-path="../.spite/release/spite_$round.exe") ||
        fail "build $round failed"
    [ -f "$work/spite_$round.exe" ] || fail "build $round wrote no compiler"
    if cmp -s "$previous" "$work/spite_$round.exe"; then
        fixed="$work/spite_$round.exe"
        break
    fi
    previous="$work/spite_$round.exe"
    round=$((round + 1))
done
[ -n "$fixed" ] || fail "no fixed point after four builds"
for repository in "${repositories[@]}"; do
    [ -z "$(git -C "$parent/$repository" status --porcelain)" ] || fail "building rewrote files in $repository: commit them first"
done
echo "release: fixed point: $fixed"

# 4. installed, and the whole suite passes with it
highest="$(ls "$root/.spite" | sed -n 's/^spite\.exe\.replaced\([0-9][0-9]*\)$/\1/p' | sort -n | tail -n 1)"
replaced=$((${highest:-0} + 1))
mv -n "$root/.spite/spite.exe" "$root/.spite/spite.exe.replaced$replaced"
cp "$fixed" "$root/.spite/spite.exe"
cp "${fixed%.exe}.functions" "$root/.spite/spite.functions"
echo "release: installed the fixed point; the compiler before it is .spite/spite.exe.replaced$replaced"
(cd "$parent/spite_spec/runner" && ../../spite_compiler/.spite/spite.exe --build) || fail "the spec runner did not build"
(cd "$parent/spite_spec" && runner/.spite/build/runner.exe) || fail "the suite failed: nothing was tagged or released"
for repository in "${repositories[@]}"; do
    [ -z "$(git -C "$parent/$repository" status --porcelain)" ] || fail "the suite left changes in $repository"
done

# 5. the tag
notes="$work/notes.md"
{
    echo "Spite $version, built from spite_compiler $commit beside:"
    echo
    for repository in spite_standard_library spite_spec spite_documentation; do
        echo "- $repository $(git -C "$parent/$repository" rev-parse --short=8 HEAD)"
    done
    echo
    echo "The standard library is inside spite.exe. Put spite.exe and spite.functions in spite_compiler/.spite/."
} >"$notes"
git -C "$root" tag -a "$tag" -m "Spite $version"
git -C "$root" push origin "$tag"

# 6. the release
cp "$fixed" "$work/spite.exe"
cp "${fixed%.exe}.functions" "$work/spite.functions"
gh release create "$tag" "$work/spite.exe" "$work/spite.functions" \
    --repo Spite-Language/spite_compiler --verify-tag --title "Spite $version" --notes-file "$notes"
echo "release: published $tag"
if [ -f "$root/scripts/bootstrap.sh" ]; then
    echo "release: scripts/bootstrap.sh is still here; with a stable release it goes (D1764), and the latest release builds the compiler"
fi
