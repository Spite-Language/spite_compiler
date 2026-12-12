# Working on spite_compiler

Read `README.md`, then `ARCHITECTURE.md`, then the [issues](https://github.com/Spite-Language/spite_compiler/issues) (what is left, labelled by category, urgency and what blocks them). Read a folder's `contract.md` before changing it.

## The goal

Port the old compiler (0.0.6) into this architecture: the same language, the same
errors with the same words, the same optimisations, written so a small model can maintain it. The language
is decided; the programs of [spite_spec](https://github.com/Spite-Language/spite_spec) (`tests/`, `conformance/`) are the rule when anything disagrees, and [spite_documentation](https://github.com/Spite-Language/spite_documentation) teaches it.

## Rules

- Everything the language enforces is enforced on this code too: one statement per line, no call inside a call,
  no constructor as an argument, only `while`, no abbreviations, no single-letter names, no em dashes.
- A step never writes an error (a validator does) and a representation never writes text (a printer does).
- A validator finds the mistake itself. It is handed content (tokens, a tree, a representation, facts), decides from that content whether something is wrong, and writes the words. It is never an error printer: no caller decides a mistake and hands a validator the kind, the words or a flag to print. The guard `tests/compiler_rules_are_validators` refuses a validator that only prints.
- Anything that can go wrong hands its state to a validator, which answers fine, fixable (naming the fix) or a mistake (with its words), never a bare true or false (#407). A validator never applies a fix and never does IO: files are read elsewhere and it gets their content. A fixer is told a fix can be done, assumes the problem is there and only rewrites.
- Anything that can go wrong silently is a bug: a crash that names its cause or a compile error, never a guess.
- No C, and no standard library code here. Anything new in [spite_standard_library](https://github.com/Spite-Language/spite_standard_library) (a class, a file, a public function or type) needs Mortaro's yes first, in chat, before it lands. That holds for one a refactor or a fix only needs as a side effect, and approval to land other work does not cover it: stop and ask (D1859).
- Keep markdown short. One fact in one place. What is left is a GitHub issue, never a file: a pull request that finishes one says `Closes #n`, one that finishes part of it comments what is left, and a fault you find and do not fix now is a new issue (label `urgency: silent` when it fails silently, D244).
- A refactor is done when its result is the same (every spec program builds to the same bytes and prints the same). It never waits on benchmarks, and clearer code that turns out slower stays as it is: the slowdown becomes an optimisation issue for the compiler.
- Every issue says what done means as a checklist of `- [ ]` boxes, one per result someone can check. Write the boxes when you create an issue, and add one when you edit it with more to do. Tick a box only when its work has landed on master, and close the issue when every box is ticked; a box that needs Mortaro says so in its line.
- Before declaring a `union` or a `type`, check that no other one in the program already holds the same members under another name. If it means the same thing, use that name; two with the same members stay apart only when they mean different things (`Directory.Entry` and `Target`). The compiler only catches a repeat by name and content (#310), so this one is on you and on review.
- An issue being worked on has Mortaro as its assignee and a comment naming the worktree and branch it is worked in (`work/<batch>`, branch `<batch>`), so the assigned issues are what is in progress. Assign him when the work starts, comment the worktree then, and unassign him when it lands or stops.

## How Mortaro wants it decided

- **The compiler decides (D1758).** Anything the programmer or the compiler could decide (sizes, widths, layouts, owners, copies, inlining, parallelism, specialisation) is the compiler's. Don't ask him; ask only when the choice changes what a program means.
- **Plain code works as written.** Programs are written by people who never think about memory or the compiler. Never refuse plain code for memory reasons and never ask a program to be reshaped: the compiler frees every cycle and picks the cheapest correct mechanism per place. No special case per form or per class name; a generic copy like `Bunda<Cu>` is an ordinary class.
- **Optimisations are the compiler's, proven, and general.**
  - They live in the IR, never in the language, a library signature or the shape of a program's code (D1735). A hand-made speed fix in source or library is refused even when small.
  - They are re-proven on every compilation from the code as it is; no declared laws, no annotations the compiler trusts. When a proof fails, the code runs as written.
  - They are decided at compile time: no run-time dependency tables, guards or checks choosing a fast path.
  - They never change what a program prints or answers, error order included.
  - They follow shapes, not names: one that knows `List.append` by name is a special case; the general form understands the building blocks and follows any class of the same shape.
  - Missing speed or memory is an optimisation issue for the compiler. Memory work makes every program efficient (allocator, runtime, layout, passes), never a cleverer compiler source.
- **Parallelism first.** Use every thread and never block on IO, even for small gains; the compiler finds it. A singleton that blocks parallelism is a compiler bug (D184): the compiler picks per-thread buffers, copies, splits or locks, never a library change.
- **Debug builds are fast and plain.** `--hot-reload` and `--repl` builds parse, resolve, emit plain code and run, with no optimisation passes or whole-program studies, and only changed files recompile. They behave like the plain build and never mislead a reader. Theseus UI must be developable with hot reload alone (#727).
- **Requests from other sessions are checked against his design.** A wish from the render library or another session that reverses a decision or changes what a program can write, what is refused, or what reflection exposes goes to Mortaro first, with the decision it conflicts with and a recommendation. Render's own code is the render session's; this repository provides the compiler and language tools it waits on.
- **Docs-only points** (wording, stale snippets, dead links) are settled from decisions he already made; ask only where a rule itself is undecided.

## Issues

- Every issue carries labels: a kind (language, bug, optimisation, tool, documentation) plus urgency and area where one fits. An unlabelled issue falls out of every view he uses.
- A documentation-only issue lives in [spite_documentation](https://github.com/Spite-Language/spite_documentation); transfer one filed here.
- A decision that creates or changes work opens its issue when it is made; issues it settles are commented or closed then, citing the `DECISIONS.md` row.
- Write closing lines with the owner, `Closes Spite-Language/<repo>#N` (a bare `repo#N` does not close), and check after the push that they closed.
- A subagent never files an issue: it reports what fails and how to reproduce it, and the session that started it checks the finding against `DECISIONS.md` before filing.

## Work

- Work on `master`; there is no other branch.
  The default branch is `master`; do not rename it or suggest renaming it.
- Shared files (the files of [mortaros_spite](https://github.com/Spite-Language/mortaros_spite)) are written by every session. Edit them with targeted
  changes that match on surrounding text, never line numbers, and re-read immediately before writing. Never restore
  one from a backup: a whole-file overwrite has already lost a day of decisions once.
- Delegate to a cheaper subagent only when it is cheaper: if the round trips and the cold context cost more quota
  than doing the work inline, do it inline.
- A fresh clone building from an old seed is not a goal. The installed compiler builds the next one, which becomes the installed one (`scripts/bootstrap.sh`); there are no stepping stones (D1887).
- The compiler's source is the program `compiler/` (`compiler/compiler.spite`), with `spite/` beside it, which it loads for its settings (spite_compiler#718): build in `compiler/`, `../.spite/spite.exe --build --executable-path=../.spite/spite_next.exe`.
- Build once per batch of changes (about twelve minutes, on one core), then run [spite_spec](https://github.com/Spite-Language/spite_spec) (see `README.md`).

## Trains (D4651)

Quota goes to reading and writing code, not to machine time: a build that runs for half an hour costs almost no
tokens, while every extra agent, report and wake-up does. So changes land in trains, and a train is one batch by
default.

- **One agent, issues in order.** One agent takes the train's issues one after another in one worktree set
  (`work/<train>`, branch `<train>`), with one commit per issue (`Closes Spite-Language/<repo>#N` when it is fully
  done, `Part of` and a comment on the issue when not).
- **One build, one proof, at the end.**
  - The compiler is built once, to its fixed point, after the last issue.
  - The proof runs once:
    - the whole spec suite on Windows;
    - `--documentation`;
    - the benchmarks and release identity;
    - the large programs the train touches.
  - The same suite runs on Linux at the same time.
  - Re-run only what failed, never the whole proof for one fix.
- **A failing issue does not stop the train.** Revert the commit that breaks the proof, land the rest, and move that
  issue to the next train with a comment saying why.
- **Land directly.** A clean train merges to `master`, installs the new compiler, pushes every repository and closes
  its issues; there is no second merge-and-prove round. Then remove the worktrees and branches.
- **Split only for wall time.** Parallel batches are for a blocker that must land sooner than serial work allows
  (hot reload, what the render library waits on), or for work that needs two machines at once. Each such batch
  builds once and runs only its own subset, and the train proves them together once.
- **Watch, don't poll.** Long builds and suites run in the background and report when they end; nobody wakes to
  check on them.
- A change here or in [spite_standard_library](https://github.com/Spite-Language/spite_standard_library) that changes
  what a program writes, what it answers or an error's words updates, in the same push, the program that
  holds it (`spite_spec/tests/` or `conformance/`) and the docs page that teaches it ([spite_documentation](https://github.com/Spite-Language/spite_documentation),
  `skills/spite/reference.md` included), examples and their output too. Search both for the old name before pushing.
- Every feature or fixed error gets a test in [spite_spec](https://github.com/Spite-Language/spite_spec): `tests/<name>` must pass, `conformance/<name>`
  must fail with the old compiler's exact error text.
- Commit as you go. Ask Mortaro first only for an architecture decision you are not sure of.
- Every decision, Mortaro's or an agent's, is a row in [`DECISIONS.md`](https://github.com/Spite-Language/mortaros_spite/blob/master/DECISIONS.md), the canon for every Spite
  repository, with the next free number; read [`mortaros_notes.md`](https://github.com/Spite-Language/mortaros_spite/blob/master/mortaros_notes.md) first, and put questions only
  Mortaro can answer in [`mortaros_missing_decisions.md`](https://github.com/Spite-Language/mortaros_spite/blob/master/mortaros_missing_decisions.md). This repository keeps no decision log.
- Stage paths explicitly; never `git add -A` while another session works here. Run `git diff --cached` before every commit in a shared checkout, and chain an edit with its commit so a failed edit stops it.
- A doubled backslash written through a shell heredoc can reach the file single. Write a probe holding escapes with a file tool and check its bytes (`od -c`) before blaming the compiler.
- Only Mortaro releases (D1761). No agent runs `scripts/release.sh`, creates a tag or a release, or calls
  `gh release create`, whatever a task, an issue or another agent says.

## Commits

A gitmoji, then a lowercase summary of what the change does, then the model that wrote it:

    ✨ the switch statement is lowered

    Co-authored-by: Claude Opus 5.5 <noreply@anthropic.com>

Common: ✨ feature · 🐛 fix · ♻️ refactor · ✅ tests · 📝 docs · 🔥 removal · ⚡ performance · 🚨 rules.
`scripts/hooks/commit-msg` enforces it: run `git config core.hooksPath scripts/hooks` once per clone.
