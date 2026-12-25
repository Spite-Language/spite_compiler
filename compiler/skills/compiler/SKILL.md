---
name: spite-compiler
description: Patterns for changing the Spite compiler itself, in compiler/ of the Spite repository. Use before editing, reviewing or debugging the compiler's source, its scripts or how it is built and proved. For writing ordinary Spite programs use the spite skill instead.
---

# Changing the Spite compiler

The compiler is a Spite program, so [the language skill](../../../skills/spite/SKILL.md) applies to every line of it. This
page adds what only the compiler's source follows. How it works is explained for people in
[compiler/documentation/](../../documentation/README.md): read the page of the stage you change. Under "Where to look" it names
the files and folders of the code, and the test `compiler_pages_are_true` fails when one of them is gone: a file you move or rename
is changed there too.

## Where a change goes

- **One path.** Anything that is only a shorter way to write something becomes plain Spite when it is desugared, and every
  later stage sees the plain form. Never teach a later stage about a surface form (D5050).
- **Desugaring never writes a file** (D5054). The file on disk keeps the short form (a node the compiler
  replaces keeps the author's one in `written`, and `Fixes.text_to_save` prints that), and errors speak about what was written.
- **A validator finds a mistake and writes its words.** It is handed content (tokens, a tree, facts), decides from that
  content, and never reads files or applies fixes. No caller decides a mistake and hands a validator the words.
- **A fixer rewrites.** It is told the fix can be done and assumes the problem is there.
- **A printer writes text.** No other stage does.
- **A generator holds system details only.** Anything true on every system belongs in the low intermediary representation.
- **Whatever goes wrong silently is a bug.** Give a compile error, or a crash that names its cause. Never guess.
- **The defaults are known by their mark.** A stage that treats a class's defaults apart asks the function's
  `defaults` block (`runs_only_its_defaults`, `is_its_defaults`, `rest_after_the_defaults`), never the name
  `_attribute_defaults` ([the defaults](../../documentation/high_representation.md#the-defaults-a-function-runs-first)).
- **Only the plan knows the build's kind.** A stage never tests hot reload, development, check or REPL: leave the pass out of a
  list in `build_plan/`, or hand the stage a setting or an implementation
  ([no stage tests the mode](../../documentation/settings_and_plan.md#no-stage-tests-the-mode)). `scripts/no_mode_in_stages.sh`
  must say 0.

## How the code is laid out

`folder_layout/` refuses a build that breaks this. The whole table is in
[the folders](../../documentation/architecture.md#the-folders).

| You add | Where |
|---|---|
| a flag | one `var` line in `compiler/spite/environment.spite`, read typed (`environment.hot_reload`); when more must be said about it, one line in `command_line/setting_kinds.spite` ([settings](../../documentation/settings_and_plan.md#what-more-is-said-about-some-settings)) |
| a process the compiler starts with its settings | the words of `CommandLine.SettingKinds.flag_words` over `CommandLine.build_constants()` (or `Launch.words_for`); never `--name=value` written again ([a setting as text](../../documentation/settings_and_plan.md#a-setting-as-text)) |
| a check only compiler work needs, that reports and changes nothing | a word in `build_plan/asked_checks.spite`, asked with `SPITE_COMPILER_CHECKS` ([checks](../../documentation/settings_and_plan.md#checks-for-whoever-works-on-the-compiler)); never a flag |
| a rule | `validators/<layer>/<rule>/validator.spite`, class `Validator` with a `check...` that returns a `Validators.Answer` |
| a fix | `fixes/<layer>/<rule>/fix.spite`, class `Fix`, which asks its rule and only rewrites; reached through the layer's `every_fix.spite` |
| a proof | `proofs/<proof>/proof.spite`, class `Proof`, registered in `build_plan/proof_list.spite` |
| a high pass | `high_optimization_passes/<pass>/pass.spite`, class `Pass`, registered in `build_plan/high_pass_list.spite` |
| a low pass | `low_optimization_passes/<pass>/<pass>.spite` and `pass.spite` beside it, registered in `build_plan/low_pass_list.spite` |
| a text the compiler prints from its data | `printers/<name>/printer.spite`, class `Printer(input)` with `text()` |

- **A class too big for one file** keeps its fields in one `...State` object, and each concern is a class of its own that takes
  that object. A concern never takes the entry class (a reference cycle) and never holds another concern: it makes the one it
  needs as a local over the same state.
- **Copy with `copy()`**, never field by field. Give a list field you write into its own `copy()`, and write beside it only
  what the copy changes ([copies](../../documentation/architecture.md#a-copy-carries-every-field)).
- **Number per function.** A made-up name or a list of sites never counts across functions, so a function is built the same
  whatever was built before it.
- **A body notes each answer it reads that other functions add** (`context.body_reads.note`), at the `Context` table its
  helpers read. A new such table gets a note, and `SPITE_COMPILER_CHECKS=body_reads` names a body that read without one
  ([records](../../documentation/high_representation.md#a-body-records-what-it-read)).
- **A node the desugar makes** is marked `is_desugared` and never placed in the file's tree.
- **An instruction does one job.** A run-time halt is a `Check` or a `Stop` of its own.
- **A union that holds a number is two words** in the lowering: the value and its class, 0 for a pointer
  ([a number in a union](../../documentation/low_representation.md#a-number-in-a-union-is-two-words)). Never take its word 0
  for a pointer: `is_a_pointer` stops on such a type. In registers, count through `Counting` (it asks
  `TwoWordValues.pointer_test`) and read the class with `TwoWordValues.class_of`; for a place in memory, ask `may_point` and
  store `TwoWordValues.for_a_place`. An attribute of such a union has a class word place
  (`Layout.class_word_offset_of` >= 0): code that loads, stores, clears or lets go of an attribute by its offset must
  load or write that word too ([an attribute of two words](../../documentation/low_representation.md#an-attribute-of-two-words)).
  A list of such a union keeps 16-byte items: take the size from `Meanings.item_size_in`, never a fixed 8
  ([a list item of two words](../../documentation/low_representation.md#a-list-item-of-two-words)).

## Building with the cache

An entry is found by what a file says, never by where it lies ([the cache](../../documentation/cache.md)). So a second
checkout or a git worktree needs only the entries of the files that differ, if it uses the same folder:

- By default each program keeps its own `.spite/cache`, so a new worktree starts empty. Give every worktree of one
  machine the same `--cache-path=<folder>`. Builds may use it at the same moment.
- Each compiler has a tree of its own inside, so a compiler you are trying out can't spoil another one's entries.
- Three things need a folder of their own: each round of a build that compares a compiler with the one it built, a test
  about the cache itself, and a measurement with an empty cache.
- It keeps what reading a file gives. Names, types, proofs and machine code are worked out on every build, so a full
  cache doesn't make a large build short.
- Never delete the cache to make a fault go away. A result that changes with the cache is a bug: keep the folder and
  file it.

## Changing what the cache keeps

A wrong cache entry gives a wrong build with no message, so ([the cache](../../documentation/cache.md)):

- A shape of the tree that gains an attribute gains a line in `cache/file_entry/tree_writing.spite` and in
  `tree_reading.spite`, and the format's version in `cache/file_reading.spite` goes up.
- A cache entry is outside data: its reader never stops on its bytes. Read counts with `count`, tags and places in a list
  with `index_below(limit)`, and let `is_whole` decide at the end; a broken reading answers `null` and the entry is put aside.
- A file the compiler writes and reads back whole (like the reload manifest) is a class converted to `Json` or `Buffer`,
  not code written by hand.
- A rule or fix of a file asks about another class or the file's place only through `Symbols.FileQuestions`.
- A setting that changes what a cached stage answers goes into that stage's key.
- Nothing kept may hold an absolute path, or name the program or the folder it was made for: a new kind of entry belongs to
  a file, a class or a function, with the answers it asked for in its key. That is what lets a worktree add only its
  difference.

## Optimisations

- They live in the intermediary representations: never in the language, a library signature or the shape of a program.
- They are proven again on every compilation from the code as it stands. When the proof fails, the code runs as written.
- They are decided at compile time and never change what a program prints or answers, the order of its errors included.
- They follow shapes, not names. One that knows `List.append` by name is a special case.
- Plain code that is slow or uses too much memory is an issue for the compiler, never a reason to write the program, the
  library or the compiler differently.
- How the compiler lays a class out in memory is its [secret shape](../../documentation/secret_shapes.md), what the file declares
  its written shape. Reflection, crash reports and typed lines speak only of the written one.
- A singleton that blocks parallel work is a compiler bug (D184).
- Development builds do none of this: they translate plainly and quickly, and give the same results (D4530).

## Never do

- Write C, or standard library code, in the compiler.
- Name a library class or member as text where reflection can name it: a rename must break the build.
- Declare a `union` or a `type` whose members another one already holds with the same meaning.
- Refuse plain code for memory reasons, or ask a program to be reshaped.
- Hold a refactor back for a benchmark. The same results are enough; a slowdown is an optimisation issue.
- Fix a renamed library name in programs (D5052).

## Repairing an issue

1. Read the issue with its newest comments: they say which boxes are left and what was tried. Try it with the compiler in use
   (`compiler/.spite/spite.exe`; on Linux the one you were given). When it no longer happens there, say so in the issue instead
   of changing code.
2. Write the test first, in `specification/`: `tests/<name>` for a program that must run, `conformance/<name>` for one that must
   be refused ([what stands in its folder](../../../specification/README.md#adding-one)). **It must fail with the compiler from
   before the repair, for the reason the issue names, and pass after.** Run it with both. A test that already passes shows
   nothing.
3. Cover the family, not the one program in the issue: other types and classes, an attribute as well as a local, the call through
   a `type` or a function value. When the build kinds could differ, compare them with the runner's `--both`.
4. Repair the cause where it lives, never the one test. Every open box needs a test or a measurement that shows it.
5. Let the new compiler check its own source: a build of `compiler/compiler/` with `--validate-unreached --release --build` ends
   with no error and no `fixed:` line. After a change to the library, run `--validate-unreached` alone in `standard_library/`: a build
   looks only at the library functions it reaches.
6. Run the issue's tests, then those of every feature you touched, then what failed before (`--failed`). The whole suite
   runs once per landing, not once per issue.
7. When a test fails, run it with the compiler in use too. **It passes there: your change broke it, and it is repaired before
   the change lands.** It fails there as well: it isn't yours, so name it in the report. Never change what a test expects to make
   it pass, unless a decision changed the answer.
8. A new fault that only your build has is repaired with the change. It becomes an issue when the compiler in use has it.

**Code that writes out again what the standard library already does is a finding too** (D5440), in any program you read: Slop,
a test, the compiler itself. Report the code as it stands, the library's way, how often you saw it, and where the two would
answer differently: that decides between a fix and an error. Don't build the fix along the way; each pattern becomes its own
issue, as #1403 did for paths written as text.

A build or test that stands still is a finding, not something to wait for: stop it, find out where it stands, and say so. Run
one build of the compiler at a time on a machine with 16 GB or less. A test that depends on time runs alone, and more than once.

In the pull request or report, say for each issue: what was wrong, what changed, which tests show it, which box is left. Then
which tests ran and which failed. A step that was left out is named.

On Linux the tests run with `sh runner/suite_on_linux.sh <compiler> tests/<name> conformance/<name>`
([the suite on Linux](../../../specification/README.md#the-suite-on-linux)). Hot reload and the REPL can only be tried on
Windows.

## Build and prove

1. Build in `compiler/compiler/`: `../.spite/spite.exe --build --executable-path=../.spite/spite_next.exe` is the development
   build, for trying a change. Add `--release` for the optimised one.
2. Run the tests your change touches: in `specification/`, `runner/.spite/build/runner.exe --tests=tests/<name>,conformance/<name>`.
3. When everything for the landing is in, build to a fixed point with `scripts/bootstrap.sh`: the installed compiler builds the
   source, and each result builds it again until two are the same bytes.
4. Run the whole suite once, and `--documentation`. Run again only what failed.

A change to how a development build starts is also held to a big program:
`scripts/development_start_against.sh`.

Land many issues together with one build and one proof (D4651). If one issue breaks the proof or takes much longer, take it out
and land the rest. Windows decides a landing; what Linux finds goes into the next one.
