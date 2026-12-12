#!/bin/bash
# scripts/no_mode_in_stages.sh [--list]: counts the places where a stage of compiler/ tests the build mode, and fails
# when the count grows past the most kept below (DEVELOPMENT_BUILDS.md, section 9, "No stage names the mode"; D4531).
#
# A mode test is a line that reads a mode name and tests it: an if, else if, fallback, while or return, or a line with
# and, or, not, == or !=. Comments, function headers and attribute declarations are not tests.
# - The mode names are the issue's words (Inspection, hot_reload, repl, development, swaps, translates_alone; holds and
#   swaps as Inspection's predicates) and the names the stages carry the mode in today (is_inspected,
#   pings_on_reload, walks_the_blocks, reload_host, counts_memory, ...), anywhere in compiler/.
# - A local name that holds the mode only in one file (walks in small_blocks.spite, shows in progress.spite) is
#   counted in that file alone, so the same word elsewhere is not a mode test.
# When a step gives the mode a new name, the name joins a list in the same commit.
#
# The places that decide the mode are left out: compiler/build_plan/, compiler/command_line/ (the compile server
# included), compiler/validators/command_line/ (they judge the command line itself) and compiler/compiler.spite (the
# driver that asks the plan).
#
# The count may only go down: a step that removes tests lowers `most` in the same commit. It was 260 on master
# 6c1c2d8e: the design's hand count (228, its appendix) plus the bodies of the predicates that wrap Inspection
# (is_inspected, is_interactive, flag-presence tests) and lines it missed in the files it names.
# Train nt2 (bp1's build plan, #862, with hb1's swap builds deciding defaults as the plain build) brings it to 188.
# --list prints every counted line (file:line: text) before the count.
most=188

here=$(cd "$(dirname "$0")/.." && pwd)
cd "$here/compiler" || exit 2

names=(
    'Inspection' 'inspection' 'translates_alone' 'hot_reload' 'repl' 'repl_port' 'development' 'swaps'
    'is_inspected' 'is_interactive' 'by_shape_only' 'has_a_console' 'has_a_session' 'serves_a_port'
    'starts_a_development_program' 'reads_every_file' 'pings_on_reload' 'prompt' 'prompt_runs_the_console'
    'prompt_sleeps' 'prompt_flag_label' 'reload_start' 'reload_check_point' 'rescue_line_label' 'rescue_swap_label'
    'walks_the_blocks' 'reload_host' 'has_a_reload_host' 'reload_running' 'compile_server' 'counts_memory'
    'counts_the_memory' 'debug_memory' 'trace_fallbacks' 'keeps_a_read_only_section' 'keeps_a_read_only_segment'
    'keeps_each_value_in_its_slot' 'splits_values'
)
# file (a path ending, as grep --include takes it) and the local name that holds the mode there
local_names=(
    'small_blocks.spite walks'
    'progress.spite shows'
    'build_setting_reads.spite is_live'
    'live_pieces.spite dispatches'
    'crashes.spite asked'
    'fixes.spite reloads'
    'outputs.spite reloads'
    'builder.spite reloads'
    'builder.spite reads_again'
    'unread_attributes.spite interactive'
    'crash_rescues.spite rescues'
    'emitter.spite rescues'
    'rounds.spite serves'
    'unreached_holders.spite hot'
)

# tests_of PATTERN: keeps the lines of grep -rn that still name PATTERN once prose texts are blanked, and test it
tests_of() {
    perl -pe 's/"([^"]*)"/index($1, " ") < 0 ? "\"$1\"" : "\"\""/ge' |
        grep -E "^[^:]+:[0-9]+:.*$1" |
        grep -vE '^\./(build_plan|command_line|validators/command_line)/' |
        grep -vE '^\./compiler\.spite:' |
        grep -vE '^[^:]+:[0-9]+:\s*#' |
        grep -vE '^[^:]+:[0-9]+:(func |var [a-z_]+ = (true|false|0|-1|""|null)\s*$)' |
        grep -E '^[^:]+:[0-9]+:\s*(if|\} else if|fallback|while|return)\b|\s(and|or|not)\s|==|!='
}

joined=$(IFS='|'; echo "${names[*]}")
counted=$(
    {
        pattern="(\\b|\")($joined)(\\b|\")"
        grep -rnE --include='*.spite' "$pattern" . | tests_of "$pattern"
        for pair in "${local_names[@]}"; do
            file=${pair% *}
            pattern="\\b${pair#* }\\b"
            grep -rnE --include="$file" "$pattern" . | tests_of "$pattern"
        done
    } | sort -u
)

if [ "$1" = "--list" ] && [ -n "$counted" ]; then
    echo "$counted" | sed 's#^\./##'
fi
count=0
if [ -n "$counted" ]; then
    count=$(echo "$counted" | wc -l)
fi
echo "mode tests in stages: $count (at most $most)"
if [ "$count" -gt "$most" ]; then
    echo "a stage tests the build mode: the plan decides it once (DEVELOPMENT_BUILDS.md, section 9); run with --list"
    exit 1
fi
