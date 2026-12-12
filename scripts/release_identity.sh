#!/bin/bash
# scripts/release_identity.sh OLD NEW [--tests=<prefix>,...] [--jobs=N] [--no-compiler]: release identity
# (DEVELOPMENT_BUILDS.md, section 9, "Release identity"). Builds the compiler (compiler/ with spite/ beside it) and
# every program of ../spite_spec/tests with `--build`, once with the compiler OLD and once with NEW, and compares the
# executables and their .functions byte for byte. Prints every program that differs, the first one again at the end,
# and how many are identical; leaves 1 when any differs.
#
# - Each program is built in a fresh copy of its folder, the same folder for both compilers, so paths written into a
#   build are the same, inside a copy of the repositories as they sit side by side (spite_spec/tests/<name>, the
#   library, spite_documentation), so the links in comments resolve. Each is built with its flags.txt flags plus
#   --build and that copy of ../spite_standard_library (unless the flags name their own library).
# - Both compilers run from the same path, a hard link compilers/<name>/spite.exe (with its .functions), because a
#   --hot-reload or --repl build writes the path of the compiler that built it into the program, to call it again.
# - A test whose flags say --check builds nothing and is left out. One that neither compiler builds is counted apart.
# - --tests=<prefix>,... keeps the tests whose folder name starts with one of the prefixes; --no-compiler leaves the
#   compiler's own build out (a quick run). --jobs=N builds N programs at once (default 2).
# - Work happens in $RELEASE_IDENTITY_FOLDER, default .spite/release_identity (removed and made again each run).
set -u
old=${1:?usage: release_identity.sh OLD NEW [--tests=...] [--jobs=N] [--no-compiler]}
new=${2:?usage: release_identity.sh OLD NEW [--tests=...] [--jobs=N] [--no-compiler]}
shift 2
prefixes=""
jobs=2
with_compiler=1
for argument in "$@"; do
    case $argument in
        --tests=*) prefixes=${argument#--tests=} ;;
        --jobs=*) jobs=${argument#--jobs=} ;;
        --no-compiler) with_compiler=0 ;;
        *) echo "unknown argument $argument"; exit 2 ;;
    esac
done

here=$(cd "$(dirname "$0")/.." && pwd)
spec=$(cd "$here/../spite_spec" && pwd) || exit 2
library=$(cd "$here/../spite_standard_library" && pwd) || exit 2
documentation=$(cd "$here/../spite_documentation" && pwd) || exit 2
old=$(cd "$(dirname "$old")" && pwd)/$(basename "$old")
new=$(cd "$(dirname "$new")" && pwd)/$(basename "$new")
folder=${RELEASE_IDENTITY_FOLDER:-$here/.spite/release_identity}
rm -rf "${folder:?}"
# every copy sits where the runner's would, beside the library and spite_documentation its comments link to
repositories=$folder/repositories
mkdir -p "$repositories/spite_spec/tests" "$folder/built" "$folder/results"
export old new folder repositories

# copy_fresh SOURCE COPY: COPY becomes SOURCE without its .spite and .git folders
copy_fresh() {
    rm -rf "${2:?}"
    mkdir -p "$2"
    tar -C "$1" --exclude=.spite --exclude=.git -cf - . | tar -C "$2" -xf -
}

# build_with WHICH NAME PROJECT FLAGS...: builds PROJECT with compiler WHICH (old or new), keeps .spite/build in built/WHICH/NAME
build_with() {
    local which=$1 name=$2 project=$3
    shift 3
    local compiler=$old
    if [ "$which" = new ]; then
        compiler=$new
    fi
    # one path for both compilers: a swap build holds the path of the compiler that made it
    local runner=$folder/compilers/$name
    rm -rf "${runner:?}"
    mkdir -p "$runner"
    ln "$compiler" "$runner/spite.exe" || cp "$compiler" "$runner/spite.exe"
    if [ -f "${compiler%.exe}.functions" ]; then
        ln "${compiler%.exe}.functions" "$runner/spite.functions" || cp "${compiler%.exe}.functions" "$runner/spite.functions"
    fi
    (cd "$project" && "$runner/spite.exe" "$@" > "$folder/built/$name.$which.log" 2>&1)
    local status=$?
    rm -rf "${runner:?}"
    mkdir -p "$folder/built/$which"
    rm -rf "${folder:?}/built/$which/$name"
    if [ -d "$project/.spite/build" ]; then
        cp -r "$project/.spite/build" "$folder/built/$which/$name"
    fi
    return $status
}

# compare NAME EXECUTABLE: writes results/NAME: identical, different (and why) or built by neither
compare() {
    local name=$1 executable=$2 old_status=$3 new_status=$4
    local result=$folder/results/$name
    if [ "$old_status" != 0 ] && [ "$new_status" != 0 ]; then
        echo "neither" > "$result"
        return
    fi
    if [ "$old_status" != 0 ] || [ "$new_status" != 0 ]; then
        echo "different: built by one compiler only (old exit $old_status, new exit $new_status)" > "$result"
        return
    fi
    local extension
    for extension in exe functions; do
        local first=$folder/built/old/$name/$executable.$extension
        local second=$folder/built/new/$name/$executable.$extension
        if [ ! -f "$first" ] && [ ! -f "$second" ]; then
            continue
        fi
        if ! cmp -s "$first" "$second"; then
            local where
            where=$(cmp "$first" "$second" 2>&1 | head -1 | grep -oE '(char|byte) [0-9]+' | grep -oE '[0-9]+')
            echo "different: $executable.$extension, first at byte ${where:-?}" > "$result"
            return
        fi
    done
    echo "identical" > "$result"
}

# one_test NAME: builds tests/NAME with both compilers in the same fresh copy and compares
one_test() {
    local name=$1
    local source=$spec/tests/$name
    local copy=$repositories/spite_spec/tests/$name
    local flags=""
    if [ -f "$source/flags.txt" ]; then
        flags=$(tr -d '\r' < "$source/flags.txt")
    fi
    case " $flags " in
        *" --check"*) echo "left out: --check" > "$folder/results/$name"; return ;;
    esac
    local library_flag="--standard-library-path=$repositories/spite_standard_library"
    case " $flags " in
        *"--standard-library-path"*) library_flag="" ;;
    esac
    local statuses=""
    local which
    for which in old new; do
        copy_fresh "$source" "$copy"
        local project=$copy
        if [ -f "$copy/$name/$name.spite" ]; then
            project=$copy/$name
        fi
        # shellcheck disable=SC2086
        build_with "$which" "$name" "$project" $flags $library_flag --build
        statuses="$statuses $?"
    done
    rm -rf "${copy:?}"
    # shellcheck disable=SC2086
    compare "$name" "$name" $statuses
}
export -f copy_fresh build_with compare one_test
export spec
copy_fresh "$library" "$repositories/spite_standard_library"
copy_fresh "$documentation" "$repositories/spite_documentation"

if [ "$with_compiler" = 1 ]; then
    echo "building the compiler with both"
    statuses=""
    # the compiler preloads ../../spite_standard_library and its comments link to this repository's pages and to
    # ../spite_documentation
    for which in old new; do
        copy_fresh "$here" "$repositories/spite_compiler"
        build_with "$which" compiler "$repositories/spite_compiler/compiler" --build \
            "--standard-library-path=$repositories/spite_standard_library"
        statuses="$statuses $?"
    done
    rm -rf "${repositories:?}/spite_compiler"
    # shellcheck disable=SC2086
    compare compiler compiler $statuses
    mv "$folder/results/compiler" "$folder/compiler_result"
    echo "compiler: $(cat "$folder/compiler_result")"
fi

names=$(ls "$spec/tests")
if [ -n "$prefixes" ]; then
    kept=""
    for name in $names; do
        for prefix in ${prefixes//,/ }; do
            case $name in
                "$prefix"*) kept="$kept $name"; break ;;
            esac
        done
    done
    names=$kept
fi
echo "building $(echo $names | wc -w) programs of spite_spec/tests with both, $jobs at once"
echo $names | tr ' ' '\n' | xargs -P "$jobs" -I{} bash -c 'one_test "$@"' _ {}

identical=0
different=0
neither=0
left_out=0
first=""
if [ -f "$folder/compiler_result" ]; then
    text=$(cat "$folder/compiler_result")
    if [ "$text" = identical ]; then
        identical=$((identical + 1))
    else
        different=$((different + 1))
        first="the compiler: $text"
    fi
fi
for result in "$folder"/results/*; do
    name=$(basename "$result")
    text=$(cat "$result")
    case $text in
        identical) identical=$((identical + 1)) ;;
        neither) neither=$((neither + 1)) ;;
        left\ out*) left_out=$((left_out + 1)) ;;
        *)
            different=$((different + 1))
            echo "DIFFERENT $name: $text"
            if [ -z "$first" ]; then
                first="$name: $text"
            fi
            ;;
    esac
done
echo "identical $identical, different $different, built by neither $neither, left out (--check) $left_out"
if [ -n "$first" ]; then
    echo "first that differs: $first"
    echo "builds and logs kept in $folder/built"
    exit 1
fi
