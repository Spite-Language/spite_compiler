# build_plan

The one place a build's mode is decided ([DEVELOPMENT_BUILDS.md](../../DEVELOPMENT_BUILDS.md#9-why-the-architecture-stays-clean),
D4531): the plan is made from the flags, and it chooses which passes and proofs run and the settings each is given.
A pass or proof never tests the mode itself.

- `build_plan.spite`: the entry, `BuildPlan(flags)`. The build has one plan, `CommandLine.plan`: `command_line` decides
  it from the flags (`decide`) once they are read and again once the program's `Build` is read (and the compile server
  when it names the reload address), and hands that one plan on: `Symbols` and `HighIntermediaryRepresentation` take
  it as a parameter (the symbol table's `plan`, the building context's `plan`, which the lowering reads through the
  high program). No stage makes a plan of its own. `kind` is one of `release`, `check` (`--check`), `development`
  (`--development`, `--hot-reload`, `--repl`, `--repl-port`), `reload` (a reload compile or the compile server) and
  `typed_line` (a reload with a REPL session). Beside it, what the stages not moved yet still ask (steps 2b and 2c of
  spite_compiler#860): `holds` (an inspectable build, D1384), `swaps` (a build that swaps code), `has_a_session`,
  `serves_a_port`, `translates_alone` (a lowered build that swaps code) and `starts_a_development_program` (the
  judges run after the start). `proofs()`, `high_passes()` and `low_passes()` answer the plan's lists.
- `proof_list.spite`: the proofs `Proofs` runs, in order. An inspectable build leaves out `every_attribute_is_read`
  and `setup_lists`.
- `high_pass_list.spite`: the high passes and the proofs registered among them, in order
  ([ARCHITECTURE.md](../../ARCHITECTURE.md#the-high-passes-in-order)). An inspectable build leaves out the passes
  that need the whole program and runs `unsubscribed_observers`' `HeldOwners` and `constant_texts`' `MadeEachTime`
  in their place; a build that translates each function alone leaves out `fused_chains`, `banded_loops`,
  `embedded_attributes`, `inline_items` and `lent_attributes`, and runs `taken_parameters`' `NothingTaken`
  ([HOT_RELOAD.md](../../HOT_RELOAD.md#a-build-that-swaps-code-translates-each-function-on-its-own)); a build that
  swaps code leaves out `alone_counts`.
- `low_pass_list.spite`: the low passes, in order ([ARCHITECTURE.md](../../ARCHITECTURE.md#the-low-passes-in-order));
  a build that swaps code runs none.

## The settings each stage is given

| setting | given to | from the plan |
|---|---|---|
| `may_build_worklists` | `proofs/fixpoint_loops` | not inspectable |
| `folds_the_steps` | `high_optimization_passes/folded_lookups` | does not swap code |
| `follows_element_passes` | `high_optimization_passes/banded_loops` | not inspectable |
| `shrinks_every_class` | `high_optimization_passes/untouched_attributes` | not inspectable |
| `trims_each_constructor_alone`, `reads_every_attribute` | `high_optimization_passes/replaced_defaults` | translates alone; inspectable |
