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

## Work

- Work on `master`; there is no other branch.
  The default branch is `master`; do not rename it or suggest renaming it.
- Shared files (the files of [mortaros_spite](https://github.com/Spite-Language/mortaros_spite)) are written by every session. Edit them with targeted
  changes that match on surrounding text, never line numbers, and re-read immediately before writing. Never restore
  one from a backup: a whole-file overwrite has already lost a day of decisions once.
- Delegate to a cheaper subagent only when it is cheaper: if the round trips and the cold context cost more quota
  than doing the work inline, do it inline.
- A fresh clone building from an old seed is not a goal. The latest compiler builds the next one, and no push adds a stepping stone to `STONES` (D1887).
- The compiler's source is the program `compiler/` (`compiler/compiler.spite`), with `spite/` beside it, which it loads for its settings (spite_compiler#718): build in `compiler/`, `../.spite/spite.exe --build --executable-path=../.spite/spite_next.exe`.
- Build once per batch of changes (about twelve minutes, on one core), then run [spite_spec](https://github.com/Spite-Language/spite_spec) (see `README.md`).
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
- Stage paths explicitly; never `git add -A` while another session works here.
- Only Mortaro releases (D1761). No agent runs `scripts/release.sh`, creates a tag or a release, or calls
  `gh release create`, whatever a task, an issue or another agent says.

## Commits

A gitmoji, then a lowercase summary of what the change does, then the model that wrote it:

    ✨ the switch statement is lowered

    Co-authored-by: Claude Opus 5.5 <noreply@anthropic.com>

Common: ✨ feature · 🐛 fix · ♻️ refactor · ✅ tests · 📝 docs · 🔥 removal · ⚡ performance · 🚨 rules.
`scripts/hooks/commit-msg` enforces it: run `git config core.hooksPath scripts/hooks` once per clone.
