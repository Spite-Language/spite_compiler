#!/bin/bash
# scripts/development_start_timing.sh <program folder> [touch <file> | edit <file> <old> <new>] [line <text>]...
#     [-- <flags>...]
# The start timing of a development build (DEVELOPMENT_BUILDS.md, section 6; spite_compiler#861).
#
# Runs `spite --hot-reload` (or the flags after --) in the program's folder twice, the second run giving the warm
# number, and prints for each run the time from the command to the program's first output line (when it prints
# nothing: to its end, or to when it listens for typed lines; for --check: to the compiler's end), when the program's
# process ran, and the peak private bytes of the compiler, of the compile server and of the program.
# Each run is stopped once the program has answered (and
# SETTLE seconds more, default 10, so the server's peak is seen): the program is closed, so its compile server rests for
# the next run as after a person closes it, and every process the runs started is stopped at the end.
# - touch <file>: before the second run the file's modified time is set to now, its bytes unchanged.
# - edit <file> <old> <new>: before the second run the first <old> in the file becomes <new> (back again before a third),
#   so the second run is a restart after a one-file edit; the file is put back at the end. A file is named from the
#   program's folder.
# - line <text>: a typed line, sent through --repl-port once the program listens; the time to its answer is printed.
# - SPITE names the compiler (default: this repository's .spite/spite.exe); TIMEOUT (default 900 s), SETTLE and RUNS
#   (default 2) are read too, and MEMORY_LIMIT (MB): a run is stopped past it, or under 3 GB available. Run it on a
#   copy: the compiler may write the folder's .spite and fix its files.
# Needs python with psutil.
set -u
here=$(cd "$(dirname "$0")" && pwd)
usage="usage: development_start_timing.sh <program folder> [touch <file> | edit <file> <old> <new>] [line <text>]... [-- <flags>...]"
folder=${1:?$usage}
shift
tab=$'\t'
change=""
lines=""
flags=(--hot-reload)

to_native() {
    if command -v cygpath > /dev/null; then
        cygpath -w "$1"
    else
        echo "$1"
    fi
}

# native_in_folder FILE: FILE, named from the program's folder, as the system names it
native_in_folder() {
    to_native "$(cd "$folder" && cd "$(dirname "$1")" && pwd)/$(basename "$1")"
}

while [ $# -gt 0 ]; do
    case $1 in
        touch) change="touch$tab$(native_in_folder "$2")"; shift 2 ;;
        edit) change="edit$tab$(native_in_folder "$2")$tab$3$tab$4"; shift 4 ;;
        line) lines="$lines$2"$'\n'; shift 2 ;;
        --) shift; flags=("$@"); break ;;
        *) echo "$usage"; exit 2 ;;
    esac
done
compiler=${SPITE:-$here/../.spite/spite.exe}
python "$(to_native "$here/development_start_timing.py")" "$(to_native "$compiler")" "$(to_native "$folder")" \
    "$change" "$lines" -- "${flags[@]}"
