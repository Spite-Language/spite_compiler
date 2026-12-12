# high_optimization_passes

The passes that transform the high representation, in the order `build_plan/high_pass_list.spite` registers them for
the build's plan; no pass tests the mode itself.

- `high_optimization_passes.spite`: the entry, whose `register` the plan's list calls and whose `run` runs the passes in order.
- `<pass>/pass.spite`: one pass, class `Pass`, with `optimized(HighIntermediaryRepresentation.HighProgram)`. A pass
  that a plan runs differently has a second entry beside it, which the plan registers instead
  (`unsubscribed_observers/held_owners.spite`, `constant_texts/made_each_time.spite`,
  `taken_parameters/nothing_taken.spite`), or is handed a setting when it is made: `folded_lookups`
  (`folds_the_steps`), `banded_loops` (`follows_element_passes`), `untouched_attributes` (`shrinks_every_class`) and
  `replaced_defaults` (`trims_each_constructor_alone`, `reads_every_attribute`), as `build_plan/contract.md` lists.
- `proving.spite`: `Proving(proof)`, which registers a proof among the passes.
- `rewriting.spite` and `function_building.spite`: the two kits a pass that rewrites or builds functions uses.
- `references.spite`: what a call reached, read by the passes that drop functions.

`../ARCHITECTURE.md#the-high-passes-in-order` says what each pass does.

## Copies

A pass that copies a statement or a value calls `copy()`, which carries every field, and gives each list field a list
of its own with a walk over the copy's attributes (`own_list`), so a field added later is copied without anyone
writing it. Only what the copy changes is written beside it.

### What a copy leaves out

A field a copy must not carry is reset by name beside the copy, under a link here saying why:

- `replaced_defaults` evaluates a copy of each first use of a quiet write, only so the defaults run where they used
  to. The copy must run them (`skips_the_defaults` is `false`) and hands nothing to foreign code (`foreign_place` is
  empty): it is a fresh object made for its defaults, not the object that was handed over.
