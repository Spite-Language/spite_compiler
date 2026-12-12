# Proofs

A **proof** is a fact the compiler establishes while compiling: that a `T?` holds a value here, that an index is in
range, that an object never leaves its function, that no other thread reaches a singleton. With the fact in hand
the compiler **accepts** code it would otherwise refuse, **drops** a check it would otherwise emit, **chooses
cheaper code**, or **refuses** code that would go wrong (D276). A proof emits nothing of its own: what it costs is
the check it leaves in place when it does not hold, and a proof that does not hold never fails silently (D244):
the code is refused, saying what to write, or the run-time check stays.

The rules are the language's, taught in `../spite_documentation` and held by the programs of `../spite_spec`; this page says, for each proof, what this compiler does
with it. Each section has the same parts:

- **Status**: built, partly built (what is missing is its issue labelled `proof`), or
  missing.
- **Rule**: what is proven and how, with a link to the documentation page that teaches it.
- **Buys**: the code accepted or refused, the check dropped, the cost saved.
- **Falls back**: when it does not apply, what the compiler does and what the user writes.
- **Lives in**: the pass or the file that makes it. A proof is a pass of its own (D1086), in `proofs/<name>/`; a
  proof still made inside a step or another pass says "embedded", and moving it out is an issue.
- **Checked by**: the `../spite_spec` programs that pin it (`tests/` must run, `conformance/` must be refused).

Two kinds of proof run at two places (D1086, D1072). A proof that decides whether code is **accepted** runs on the
high representation once it is built and before any optimisation pass, so what a program may say never depends on
how well it is optimised. A proof that only makes code **cheaper** runs where its facts exist (after inlining, for
placing objects in the frame) and records its fact; the optimisation passes read those facts rather than proving
anything themselves. A proof on the low representation is a `LowProof`, in its own folder of `proofs/` like every
proof, registered among the low passes right before the pass that reads its facts. `ARCHITECTURE.md` lists the
order.

Of the 92 proofs the old compiler made, 41 are built, 31 are partly built and 20 are missing (audit of
2026-10-24, with what was built since). Where a proof is partly built and what is missing could let a wrong program through, the section says
**fails silently**: that is a D244 bug and its issue is labelled `urgency: silent` and comes first.

## A development build proves after the program starts

A proof that only judges (it records no fact a later stage reads) is registered with `Proofs.register_a_judge`:
`rules_after_building`, `switch_cover`, `vector_fit`, `every_attribute_is_read`, `every_preload_is_read` and
`narrowings_fit`. `--check`, a release build, and every compile a reload runs check them all, in their order
(`Proofs.run`). A build that starts a development program (`--hot-reload`, `--repl`, `--repl-port`, not a reload's
own compile: `Inspection.starts_a_development_program`) runs only the others (`run_unless_judged_later`), so the program
starts without waiting for the judges. The compile server checks the judges on the program it holds, once it has
built it (`Server.judged_at_the_start`), and what they refuse is printed on the program's console, as the checks after
a swap are (D4439). Every other proof records something the translation reads (presence, ranges, sites, setup lists,
lists in the frame, compile-time facts, literal dictionaries, folded crashes, what a reload changed), so it stays
in the build.

## What the builder records for the proofs

The builder decides what each piece of code is (the type of every read, which branch of a decided condition is
compiled), so the facts that decide a type stay in it: narrowing, the bounds and counts that make a `[]` read a `T`,
and the conditions it folds. What it no longer does is refuse: where a proof needs what the builder resolved, the
builder records the site, with that data, in its context (`HighProgram.context`), and builds on as if the code were
right; the proof judges every recorded site after the build, in the order they were built, with the same validator and
the same text. A refused program never reaches the lowering, so what the builder made past a recorded site is never
used.

| Site | Recorded by | What it holds | Judged by |
|---|---|---|---|
| `StatementSite` | `statements.spite` (`note_a_block`, `note_a_statement`), every block entered and left and every statement of the program's own code, before it is built | the statement list and index, the blocks around it, the line, and a `ScopeView`: every name in scope with its internal name, its narrowed type and its declared type | `proofs/lost_writes` |
| `PresenceSite` | `values.spite` (`note_a_maybe_null`, `note_a_maybe_null_type`), `statements.spite` (`note_a_maybe_boolean`) | a value that may be null where a value is needed: its type, the value (for the list read it came from), what was wanted, the member or operator | `proofs/present_values` |
| `CheckSite` | `statements.spite` (`note_a_proven_check`, `note_a_proven_read_check`, `note_a_check_of_a_plain_value`, `note_a_narrowed_copy`) | the check written and what the scope says already proved it, the checked type, the copy and its source | `proofs/proven_checks` |
| `CheckSite` | `assignments.spite` (`note_an_undone_loop_check`, `note_an_undone_path`) | a path assigned a value that may be null inside a loop: whether it was narrowed before the loop and read in it, or whether the end of the body left it narrowed | `proofs/loop_narrowings` |
| `GuardSite` | `crashes.spite` (`default_return`), `statements.spite` (`note_a_terminal_if`) | a guard `fallback` with no "nothing" to answer, or an `if` that may be the last statement | `proofs/guard_asserts` |
| `SwitchSite`, `VectorSite` | `switches.spite`, `constraints.spite` | a switch's cases and members, a `Vector` made | `proofs/switch_cover`, `proofs/vector_fit` |

`building/function_entry.spite` puts a proof back inside the function of a site (its class, its function, its line,
and the member a member template binds), so a validator names the same place it named while building.

The builder also lists every site in the order it recorded them (`context.recorded_sites`), and the proof
`proofs/recorded_sites` walks that list, handing each site to the proof of its kind (a statement to `lost_writes`), so the first error is the one in the earliest code, whichever proof finds it. A refusal
the builder still makes itself first asks the same walk to judge what was recorded before it
(`Context.judge_what_is_recorded`, from `EveryRule.tell`; the proofs stage hands its walk to the high
representation stage before the build), leaving out `present_values`, since "every assignment is present" is only known once
every function is built ([A failure stops its own check](ARCHITECTURE.md#a-failure-stops-its-own-check)). The rules of
the syntax tree that need the built program run as the proof `proofs/rules_after_building`, right after the walk.

## Presence and control flow

### Narrowing a `T?`

- **Status**: built.
- **Rule**: only a call-free name or path narrows, for every fact a condition proves (presence, a class, a count, a bound): a path holding a call anywhere (`thing.pop().held`, `items[next()]`) narrows nothing, since writing it again calls again, except the list of a `[]` read (`crash Store<$item>().values[index]`), whose proven read still tests what it finds; `if` narrows its block and not its `else`; `fallback` and `crash`
  narrow the rest of the block; `while` narrows its body; a `switch` `T:` case narrows its case; one check narrows
  every link of the path before it. It tests presence, never the value
  ([failure.md](../spite_documentation/failure.md#nothing-fails-silently),
  [control_flow.md](../spite_documentation/control_flow.md)).
- **Buys**: reads, calls and stores through a `T?` are accepted, and the narrowed read has no test.
- **Falls back**: refused, "this value may be null (it is a ...), so '...' cannot be read from it yet: narrow it
  first with 'if value { }', 'fallback value' or 'crash value'". Put a call's result in a `var` and narrow that.
  A path through a getter narrows like an attribute while the getter only reads ([A getter narrows while it only reads](#a-getter-narrows-while-it-only-reads)).
- **Lives in**: the narrowing itself is building, since it decides the type of every read:
  `high_intermediary_representation/building/statements.spite` (`read_facts`, `read_a_fact`, `narrowed_block_of`),
  `scope.spite` (`narrow`), `reads.spite` (`narrowed`), `operators.spite` (`with_its_links`). The refusal of a value that may be null
  where a value is needed is the proof `proofs/present_values`, which judges every `PresenceSite` the builder
  recorded (`values.spite`: `note_a_maybe_null`), a `Boolean?` condition among them: it proves what is present and
  hands the site to `validators/high_intermediary_representation/present_value`, which decides by its kind.
- **Checked by**: tests/path_narrowing, tests/present_zero, tests/nullable_narrowing, tests/narrowed_path_kept,
  tests/narrowed_read_local, tests/while_narrows, tests/nullable_switch_null_case; conformance/store_through_nullable,
  conformance/path_narrow_else, conformance/sibling_path_unnarrowed, conformance/maybe_boolean_conditions,
  conformance/null_comparison, conformance/call_path_after_if_does_not_narrow,
  conformance/call_path_after_while_does_not_narrow, conformance/call_path_after_crash_does_not_narrow,
  conformance/call_path_after_fallback_does_not_narrow.

### Every side of an `and` narrows

- **Status**: built, wider than the old rule.
- **Rule**: each side of an `and` holds where the whole holds, and later sides see the earlier ones narrowed; the
  right side of an `or` sees the left side's opposite. This holds in every condition, `while` and a plain
  expression included, and a `while` body starts with every side of its `and` narrowed. No side of an `or` narrows
  where the whole holds ([failure.md](../spite_documentation/failure.md#nothing-fails-silently)).
- **Buys**: one line proves several reads (`if node and node.ready`).
- **Falls back**: the sides are tested in order, so a later side is never read unproven.
- **Lives in**: embedded, `statements.spite` (`read_a_binary_fact`), `loops.spite` (`read_a_present_side`),
  `operators.spite` (`logic_value`, `right_condition_of`).
- **Checked by**: tests/and_narrowing, tests/and_return_narrowing, tests/while_and_narrows;
  conformance/while_or_proves_nothing, conformance/while_and_or_proves_nothing,
  conformance/while_and_inner_or_proves_nothing, conformance/while_and_not_proves_nothing,
  conformance/while_and_proves_nothing_after_the_loop, conformance/while_and_attribute_written_in_the_body,
  conformance/while_and_local_written_in_the_body, conformance/while_and_written_in_a_branch,
  conformance/while_and_written_around_an_inner_loop, conformance/while_and_earlier_link_written,
  conformance/while_and_item_written_in_the_body, conformance/while_and_call_in_the_body,
  conformance/while_and_write_through_another_object.

### A chain of `or` reads each left side once

- **Status**: built (batch bq1, spite_compiler#850), for [Every side of an `and` narrows](#every-side-of-an-and-narrows).
- **Rule**: the right side of each link of `a or b or c ...` sees the opposite of everything to its left, and those
  facts are the facts of the link below plus the opposite of that link's own right side. The builder remembers the
  facts it read for the last left side (`Context.negated_reading`) and a link whose left side is that one takes them
  instead of reading the whole chain again, so a chain of n links is read in n steps, not n squared: the 32768-link
  `or` of tests/a_function_of_more_than_32768_blocks_is_built read its left sides again at every link.
- **Falls back**: read again from the source when anything could differ: the facts were read into a state that
  already held some, the scope's innermost narrowings changed, or a path was rechecked since.
- **Lives in**: `building/negated_reading.spite`, `statements.spite` (`read_the_negated_left`,
  `remember_a_negated_reading`), `operators.spite` (`right_condition_of`).
- **Checked by**: tests/a_function_of_more_than_32768_blocks_is_built (its time), tests/leaving_or_narrows,
  conformance/while_or_proves_nothing.

### An `if` that leaves proves the rest

- **Status**: built.
- **Rule**: after an `if` with no `else` whose block always leaves (a `return`, a bare `crash`, a `switch` whose
  every case leaves, an `if`/`else` that both leave), the opposite of its condition holds: each `or`
  side written `not path` narrows that path, each side read with the sides before it narrowed (`if not holder or
  not holder.weapon { return }` proves both), and other sides turned around prove `[]` reads and divisors
  ([failure.md](../spite_documentation/failure.md#nothing-fails-silently),
  [control_flow.md](../spite_documentation/control_flow.md#switch-over-values)).
- **Buys**: guards read as answers: `if not monster { return }` and the rest reads `monster`, and `if not found or
  found.count() == 0 { return }` proves `found[0]`.
- **Falls back**: the rest stays unproven, and a read of it is refused.
- **Lives in**: embedded, `statements.spite` (`build_if`, `read_a_negated_fact`, `read_a_negated_binary`,
  `note_the_leaving_if`), `endings.spite` (`always_leaves`), `ranges.spite` (`prove_an_if`).
- **Checked by**: tests/leaving_if, tests/returning_branch_proof, tests/control_switch_leaving_narrows,
  tests/leaving_or_narrows, tests/leaving_count_side; conformance/leaving_if_proves_nothing.

### Assigning undoes a proof

- **Status**: built.
- **Rule**: assigning a narrowed path, or anything it reads through (an index name included), undoes every proof
  beneath it: an attribute assigned by its bare name undoes the paths written from it (`target.weapon` after
  `target = Monster()`), a store through a setter undoes its path, and `list[i] = value` undoes what was proven
  below the items, and every item's narrowing when the value may be null; assigning it a value that cannot be null
  keeps its own narrowing. Inside a `while`, assigning a value that may be null to a path narrowed before the loop
  and read in it is an error: for an attribute at once, for a local or a parameter when the end of the body leaves
  it unnarrowed (a check later in the same pass keeps it). An assignment in a block that always leaves undoes nothing
  after that block, and no next pass reads it, when the block sits inside the loop that holds the assignment; every
  other path keeps it undone: a block that falls through, an `else` that falls through, a loop inside the leaving
  block that goes around. An `else` starts from what was proven before its `then`, and after the `if` a path stays
  narrowed only where every branch that falls through kept it (`Scope.start_the_other_branch`, `join_the_branches`)
  ([failure.md](../spite_documentation/failure.md#nothing-fails-silently)).
- **Buys**: nothing stale is read: a narrowed read has no run-time test.
- **Falls back**: refused, "assigning to '...' inside this loop undoes a narrowing made before the loop, and the
  next pass would read it unproven: narrow it inside the loop instead"; after the assignment, a read is refused
  until it is proven again.
- **Lives in**: forgetting is building, `assignments.spite` (`assign_a_name`,
  `assign_an_attribute`), `statements.spite` (`forget_the_stored_items`, `finish_a_stretch`), `context.spite` (`note_the_loop_writes_left_behind`), `scope.spite` (`forget`, `forget_below`, `forget_below_the_items`, `keep_present`, `hold_the_narrowings`, `let_go_of_the_narrowings`); the
  refusals in a loop are the proof `proofs/loop_narrowings`, judging what `note_an_undone_loop_check` and
  `note_an_undone_path` recorded.
- **Checked by**: tests/narrowed_value_assignment, tests/proof_again_in_loop, tests/narrowing_snapshot_copy,
  tests/loop_narrows_its_local_again, tests/narrowed_past_a_same_path_write_that_returns;
  conformance/same_path_write_falls_through, conformance/same_path_write_in_an_else,
  conformance/same_path_write_in_both_branches, conformance/same_path_write_in_a_then_that_stays,
  conformance/same_path_write_in_a_branch_that_may_stay, conformance/same_path_write_before_a_loop_that_may_stay,
  conformance/same_path_read_after_the_write, conformance/same_path_write_in_a_switch_case_that_stays,
  conformance/same_path_write_around_a_loop, conformance/same_path_write_around_a_loop_in_a_leaving_block,
  conformance/alias_write_around_a_loop_in_a_leaving_block,
  conformance/same_path_write_around_a_loop_that_may_stay, conformance/same_local_write_around_a_loop_that_may_stay,
  conformance/same_item_write_falls_through; conformance/narrowed_name_reassigned, conformance/path_narrow_assignment,
  conformance/path_narrow_loop, conformance/narrowed_path_undone_below, conformance/narrowed_local_undone_in_loop,
  conformance/assigned_start_undoes_narrowing, conformance/index_store_undoes_narrowing.

### A call handed what holds a path may change it

- **Status**: built (D2703 to D2706, to confirm; spite_compiler#666).
- **Rule**: when a rule decides a written proof is needless (a copy made to narrow, a check after a call), a call handed an object on the path, as an argument or the receiver, counts as one that may change the path, whatever it reaches: after `var cu = bunda.cu`, `clean(bunda)` and `bunda.clean()` keep the copy, and so does a function value bound to `bunda`. `this` is never such a holder (D2706): after `var cu = this.cu`, an own call such as `clean()` is followed by what it can write, like any call. A call handed only the copy (`clean(cu)`), or nothing on the path, is followed as [a call keeps a proof](#a-call-keeps-a-proof-it-cannot-change) follows it. The refusal of a narrowed read past a call is unchanged: it still follows the call.
- **Buys**: a file loaded by several programs settles. What a call reaches depends on the program (shape fillers, function values, a generic bound by reflection), so the same `unmount` was a needless copy in one program and a kept one in another, and the fix one wrote the other refused.
- **How**: `NarrowedRead.path_value` holds the read's path (the copied value for a copy); `KeptCopies.is_handed_what_holds_it` collects the objects along it and compares them with what each call between the copy and the read is handed (`Writes.is_the_same_place`).
- **Falls back**: `this` handed to a call, and a holder that reaches the call without being handed (through `this`, a singleton, an alias such as `var other = bunda`, or an object it is stored in) is left to the program's own reach. That is never unsafe: the rule only ever keeps a copy or a check the program's reach would drop, and a fix it still makes is re-checked by every program that loads the file.
- **Lives in**: `proofs/proven_checks/kept_copies.spite`, shared by the copy fixer (`keeps_a_value`) and the repeated-check refusal (`is_a_new_proof`).
- **Checked by**: tests/copy_kept_across_a_call_handed_its_holder, conformance/copy_to_narrow_across_a_call_handed_only_the_copy, conformance/copy_to_narrow_across_an_own_call, tests/copy_kept_across_a_call_that_may_assign_it.

### A call keeps a proof it cannot change

- **Status**: built, for every narrowing a read relies on without a test and for the `[]` and count proofs, which keep a test.
- **Rule**: a narrowed attribute read is refused when a call built between the check and the read may assign that
  attribute, followed through everything the call reaches, or when a write through another object that could break what was proven sits between them: a value that may be null,
  or one of another class than the narrowed one (not one to the same path, which the builder already follows, nor one to an object made in the same function and not handed on yet).
  A call or a write that may assign an earlier attribute of the path counts whatever it writes, since it changes which object is read.
  One in a block that always leaves does not reach a read after that block, nor a read before it in that block when the block sits inside the read's own loop (`NarrowedRead.is_left_behind`); a block that falls through, and a loop that goes around after it, still count.
  A call in a condition counts: `fallback` and `crash` log theirs, and a fact of an `and` (or of the `or` of a guard that leaves) is proven before any call on a later side, while a fact on a later side is proven after it (`statements.spite`: `note_the_facts_before_a_call`, `log_a_condition_that_calls`; `operators.spite`: `right_condition_of`, for what a later side reads).
  A write of a value of the narrowed type leaves the proof true, whichever object it reached. What a call may assign is decided by the attribute's
  class and name: a constructor's writes to its own object and writes to an object made in the same function, before
  it is stored, copied, passed, called on, taken with a function or returned (for a local made before a loop, before
  the loop if the body hands it on), are not writes to anything a proof reads (`Assignments.hand_on`, which marks the write `is_to_a_fresh_object`);
  nor, for what a call reaches, is a constructor's write through an attribute of its own object that nothing but its
  default ever gives a value, and that default a new object (`var workshop = Workshop()`, then `workshop.hero = this`):
  that object is made by the same construction, after any proof the caller holds (`MadeOnce`, `Assignments.writes_through_what_it_made`; spite_compiler#848). A call the constructor makes on that object, a setter's included (`workshop.hero = this` through `set_hero`), reaches what the callee calls, but its writes to its own object are writes to the new object (`Assignments.key_on_what_it_made`, read again as `<function>@made`); a wait writes nothing in a program that makes no `Concurrent` or
  `Parallel`, and anything in one that does; a call through a function value reaches only the functions that can
  flow into what it calls ([A call through a function value reaches what flows into it](#a-call-through-a-function-value-reaches-what-flows-into-it), `Assignments.call_a_value`; a call inside an `Observer` whose `subscribe` is never built reaches nothing, since nothing was ever stored for it to call: `HighProgram.observers_nothing_subscribes_to`), and a function that only calls its parameters reaches the functions each caller passes it; a
  foreign call reaches the functions handed to a `ForeignCallback` (`Assignments.note_a_callback`), which C may call
  back, and through them what they call and take as values, never every function value; a
  `drop()` that may run is followed too. Inside a loop, a call anywhere in the body undoes a narrowing made before
  the loop for the next pass ([failure.md](../spite_documentation/failure.md#nothing-fails-silently)).
  "Before the loop" is told by the scope the narrowing lives in (`NarrowedRead.proven_in_frame` against the loop's
  base, `statements.spite`: `extend_the_reads_over_the_loop`), not by the calls logged since, so a check right
  before the `while`, with nothing logged between, counts too; a copy made right before it the same way. A check
  of the same path still in force at the end of the body proves it for the next pass, so only what comes after that
  check counts there (`NarrowedRead.next_pass_start`, `statements.spite`: `note_what_the_next_pass_starts_proven`):
  `while target.name != "dragon" { forget_target() crash target }` stands.
- **Buys**: no re-check after a harmless call; a call that may null what was proven is never read past.
  A read proven by a `[]` or count proof (`NarrowedRead.watched_lists`) is refused past a call that may shrink its list, whatever the call's answer is used for: `Assignments.note_a_shrink` writes a key for each shrinking call in the program's own code, by the attribute that holds the list, or by the list's class when a parameter or another list's item reaches it. A `fallback`, `crash` or `if` on the same read after a call tests the list again and proves it anew. A local made in the function and not handed on is not counted, and neither is what the library does inside its own functions, since a call of a library function that shrinks is itself the shrinking call.
  A local that may hold a list held elsewhere (a parameter, a local given anything but a list made there or answered new by the library (a `copy()`, a `split`, not an item), and a made list once it is stored, passed or given to another local: `HandedLists`, `Context.shared_lists`) is watched by every read of a list of its type, judged against every such local of the whole function, and a local list nothing else can hold is watched only through its own name, so `var alias = items`, `alias.clear()` and `given.clear()` on a parameter that is the attribute are refused before `items[0]`. A call or a write that may assign the attribute holding the list, or an attribute on the way to it, counts as a shrink (`shelf.renew()` assigning `items`; `Writes.renews_a_list`). A count kept in a `var` proves from the line it was counted (`Context.counted_starts`, `Statements.stamp_the_kept_counts`), so a shrink between the count and the read, or anywhere in a loop around the read, is refused.
  A call counts from where it runs in its statement: every call, a getter's included, is logged as it is built (`Context.log_a_call_as_it_is_built`, from `Values.value_of`), so `cleared(alias) + rack.item.number`, a comparison, a text hole, a list item, an index after the list, or an argument of a call on an earlier call's answer is refused like a read on the next line, while a read before the call in the same statement keeps its proof. A getter on a later side of a condition counts like a call (`WrittenGetters`).
  A call or a write in a `then` does not reach a read in its `else` (`NarrowedRead.is_on_another_branch`), unless the read was proven before a loop around both.
- **Falls back**: refused, "'keeper.target' was proven before line 12, where 'forget(...)' may assign 'target'
  again, so this read would use what the call left there, unproven: prove 'keeper.target' again after that line"
  (a list: "'items[0]' was proven before line 9, where 'trim(...)' may shrink what it reads, so this read may fall outside it: prove 'items[0]' again after that line");
  in a loop, at the call, "'forget(...)' inside this loop may change 'target', which undoes what was proven about
  'keeper.target' before the loop, and the next pass would read it unproven: prove it inside the loop instead". The
  message names the function that writes when it is not the one called; a shrink reached through other functions
  names the shortest chain of them (`Assignments.chain_to_a_writer`, a breadth-first walk of the call graph to a
  writer of the watched key, leaving out the standard library's own functions): "'item_outer_height(...)', through 'Game.counted' and 'Game.trim', inside this loop may
  shrink what it reads, ...". A step reached through a function value an attribute holds names that attribute and where
  the program set it, when an assignment or a setter call in the built program set it to that function
  (`WhereFunctionValuesAreSet.place_set`): "'pause(...)', through 'on_pause' (set to 'Program.close_stream' at
  program/program.spite:6) and 'Streams.close', may assign '_stream' again, ...".
- **Lives in**: the pass `proofs/narrowings_kept_across_calls` (its own folder), run on the high representation
  once every function is built. The builder records each narrowed read
  (`high_intermediary_representation/narrowed_read.spite`, `reads.spite`: `note_a_narrowed_read`) with the calls
  built since its check (`statements.spite`: `log_the_calls_of`); what a call may assign is
  `high_intermediary_representation/assignments.spite` read for narrowings (`read_for_narrowings`).
- **Checked by**: tests/a_constructors_own_made_attribute_keeps_a_proof, tests/a_constructors_call_on_what_it_made_keeps_a_proof, conformance/a_constructors_attribute_given_elsewhere_breaks_a_proof, tests/receiver_call_effects, tests/same_name_call_effects, tests/foreign_callback_keeps_proofs,
  tests/value_call_reaches_functions_taken_later,
  tests/narrowing_kept_across_harmless_call, tests/copy_right_before_a_loop_is_kept;
  conformance/call_in_loop_right_after_the_check_undoes_narrowing,
  conformance/own_call_in_loop_right_after_the_check_undoes_narrowing,
  conformance/getter_read_in_a_loop_right_after_the_check; conformance/condition_call_after_the_if_fact,
  conformance/condition_call_after_the_while_fact, conformance/condition_call_before_a_later_side,
  conformance/condition_call_before_a_later_while_side, conformance/condition_call_in_a_leaving_or,
  conformance/condition_call_before_the_right_of_an_or, conformance/condition_call_in_a_plain_value,
  conformance/condition_call_in_a_while_inside_the_fact, conformance/condition_call_before_its_else,
  conformance/fallback_call_undoes_proof, conformance/crash_call_undoes_proof, conformance/fallback_and_call_undoes_proof,
  conformance/crash_and_call_undoes_proof; conformance/call_undoes_proof, conformance/branch_undoes_proof,
  conformance/receiver_call_undoes_proof, conformance/count_undoes_proof, conformance/bound_proofs_undone,
  conformance/structural_index_undone, conformance/call_on_other_undoes_narrowing,
  conformance/call_in_loop_undoes_narrowing, conformance/shrink_undoes_proof_*, conformance/foreign_callback_shrink_undoes_proof, tests/shrink_keeps_the_proofs_it_cannot_reach,
  conformance/a_shrink_in_a_package_names_its_call_chain, tests/a_shrink_in_a_package_clears_without_the_code_its_chain_names,
  conformance/narrowed_past_a_write_to_an_earlier_attribute,
  conformance/narrowed_past_a_write_to_an_object_handed_on, tests/narrowed_past_filling_a_new_object.

### A getter narrows while it only reads

- **Status**: built (spite_compiler#370).
- **Rule**: a path read through a getter (`thing.reading` running `get_reading()`) is narrowed by a check like an
  attribute, and each read runs the getter again. A getter that reaches a write of any attribute, or a foreign call,
  may change what it answers, so a read of it after the check is refused. One that only reads keeps the proof
  until a call or a write between the check and the read may assign an attribute it reads, followed as in
  [A call keeps a proof it cannot change](#a-call-keeps-a-proof-it-cannot-change). `if`, `while`, `crash`, `fallback`
  and `switch` agree, since all narrow the same path.
- **Buys**: a getter that only reads needs no copy to be read twice; one with an effect is never trusted on its
  second answer.
- **Falls back**: refused, "'thing.reading' calls 'get_reading' again here, and 'get_reading' may change what it
  answers, so the check before proves nothing about this read: hold it once with 'var held = thing.reading' and
  narrow 'held'"; past a change, "'thing.plain' was proven before line 8, where 'clear(...)' may assign 'store',
  which 'get_plain' reads, so this read would call it again unproven: prove 'thing.plain' again after that line"
  (a write: "this write"; in a loop, at the change, "... inside this loop may assign 'store', which 'get_plain'
  reads, ..."). A read the proof could not see change still tests what the getter answers, and halts, "'thing.plain'
  was proven present, but reading it again answered nothing, since what it reads changed after the check".
- **Lives in**: `reads.spite` (`note_a_getter_read`), the pass `proofs/narrowings_kept_across_calls`
  (`check_a_getter_read`), `assignments.spite` (`may_have_an_effect`, `attributes_read_by`), and
  `low_intermediary_representation/lowering/conversions.spite` (`missing_words_of`).
- **Checked by**: tests/getter_that_only_reads_keeps_narrowing, tests/copy_of_a_getter_with_an_effect_is_kept;
  conformance/getter_with_an_effect_after_if, conformance/getter_with_an_effect_after_while,
  conformance/getter_with_an_effect_after_crash, conformance/getter_with_an_effect_after_fallback,
  conformance/getter_with_an_effect_after_switch, conformance/getter_read_after_a_call_that_changes_it,
  conformance/getter_read_after_a_write_that_changes_it.

### A call through a function value reaches what flows into it

- **Status**: built (spite_compiler#640), for [A call keeps a proof it cannot change](#a-call-keeps-a-proof-it-cannot-change).
- **Rule**: one flow over the whole built program answers which functions a call through a function value may run.
  Every function taken as a value (`clearer.clear`) flows from where it is taken into the places it is written:
  a local or a parameter of one function, an attribute of a class (every object of the class shares it), what a
  function answers, and the items of a list class (`_write_value` in, `_read_value` out), so a generic class holding a
  `List<Spite.Function<V, Nothing>>` or an attribute of a function type is followed for each class it is made for.
  A call passes its arguments to the parameters of the function it calls, a call through a `type` to each filler's
  member, and a call through a function value to the parameters of each function that reaches it, and takes what they
  answer, until nothing new flows. The call then reaches what flowed into the value it calls, and nothing when nothing
  did. No count caps it: every place gets each function once. A function value handed to a function that only calls
  its parameters counts as called where it is handed, whatever holds it (`apply(listener)`; before, only a function
  taken right there or a parameter did, and a value read from an attribute was dropped).
- **Falls back**: where the flow cannot follow a value (one cast from `Anything` or a union, answered by a foreign
  call or a function with no body, a `Function.Fact`, a parameter of a function nobody calls in the program or of one
  handed to C, a local of a value logged outside its function), the call reaches every function taken as a value with
  its signature, and every function taken as a value when none is taken with it, as before (#543).
- **Lives in**: `high_intermediary_representation/function_value_reach.spite` (`FunctionValueReach.reached_by`), asked
  by `assignments.spite` (`call_a_value`, `pass_a_function_value`) for the narrowings, by `waits.spite` for the
  singleton locks and by `proofs/no_thread_counts/thread_reach.spite` for what another thread runs.
- **Checked by**: tests/function_value_reach, tests/function_value_reach_through_a_watcher,
  conformance/function_value_reach_flows_there, conformance/function_value_handed_to_a_function_that_calls_it,
  tests/value_call_reaches_functions_taken_later.

### An accessor is called where its attribute is written and read

- **Status**: built (batch hf1, spite_compiler#769, D4185, for the ones the compiler writes; batch bq1,
  spite_compiler#851, D4640, for the ones the class writes), for [A call through a function value reaches what flows
  into it](#a-call-through-a-function-value-reaches-what-flows-into-it).
- **Rule**: an attribute's `set_x` and `get_x`, the ones the compiler writes and the ones the class writes alike, run
  at every write and read of `x`, which every flow already follows as the write and the read themselves, and nothing
  else calls them with what it was not handed: a call by name is an ordinary call, and a run-time `call()` on a
  function that takes arguments stops. So one the program never calls by name is not a function nobody calls. A
  class's `.functions` lists them, which builds them; before, each one built that way counted as called from nowhere,
  its function-typed parameter took every function value, and that poisoned the attribute it writes: in Slop,
  `Button.on_drag_start` then reached every function taking a `Vector2<Float>`, and `Routing.follow_drag` was refused
  past `tell_drag_start`. A setter the class writes that only stores is compiled as the plain write, so it too was
  never called and poisoned its attribute the same way (#851).
- **Falls back**: one handed to C, a template's stand-in (`set_attribute`) and every other function nobody calls keep
  the rules above.
- **Lives in**: `model/program_model.spite` (`is_an_accessor_its_attribute_calls`), asked by
  `function_value_reach.spite` (`note_unseen_callers`), `kept_lists.spite` (`escape_the_unseen`) and
  `proofs/constant_text_holders` (`taint_an_unseen_entry`).
- **Checked by**: tests/listed_accessors_keep_a_narrowing, tests/listed_written_setter_keeps_a_narrowing, Slop's
  checks/physics_check.

### A function value handed to a call is called only where the call calls it

- **Status**: built (batch nr1, D4170), for [A call keeps a proof it cannot change](#a-call-keeps-a-proof-it-cannot-change).
- **Rule**: a function value handed to a call counts as called there only when the function it is handed to may call
  that parameter: it calls it through a value call, or hands it on as a parameter to a function that may, followed over
  the whole program (`FunctionValueReach.called_parameters`, spread back from each parameter called). A function that
  only compares, hashes, stores or answers what it is handed calls nothing there: what it stores or answers is
  followed by the flow above, so whoever calls it later reaches it. Before, every function value handed to any call
  counted as called, so the `==` of two function values (an observer's `unsubscribe` looking for its subscriber,
  then the owners' `equals`, then a class's `equals` comparing its `_children_passed`) reached every tag's children
  function, and a call that tells a node's watchers (a tag's `append`, whose watcher unsubscribes one function to
  subscribe another) was taken to write any attribute a tag sets, so a second tag inside `if label` was refused past
  the first one's `append`.
- **Falls back**: a call with no built body, an argument past the parameters or into a variadic one, a construction
  without a constructor and a call through a function value count what they are handed as called, as before.
- **Lives in**: `high_intermediary_representation/function_value_reach.spite` (`hand_the_parameters`,
  `call_a_parameter`, `spread_the_called_parameters`, `may_call_what_it_is_handed`), asked by `assignments.spite`
  (`pass_the_values_to`).
- **Checked by**: tests/a_tag_after_a_placed_tag_keeps_the_narrowing (a second tag read past the first one's
  `append`, refused before by every compiler), tests/a_tag_inside_a_narrowing_if_keeps_the_narrowing,
  conformance/function_value_handed_to_a_function_that_calls_it.

### A followed list tells only its own changes

- **Status**: built (spite_compiler#710, D3491; widened by spite_compiler#713, D3520), for [A call keeps a proof it cannot change](#a-call-keeps-a-proof-it-cannot-change).
- **Rule**: every `List` or `Dictionary` of the program's functions is followed through the places that hold it:
  attributes (read or written by any class, through its getter and setter or not), locals, the parameters of program
  functions and constructors, and the answers of program functions. Places a list flows between are one group
  (a union-find). A group is lost when one of its lists goes where the flow cannot follow: an item or argument a
  collection function stores (anything but the receiver of a function that never hands it on, or an argument it only
  reads, as `equals` does), a `type`, a conversion that is not a presence test, a value call's, shape call's or
  foreign call's answer, the parameters and answer of a function taken as a value, filling a `type`'s member or never
  called in the program; only a fresh list (`List<String>()`, `copy()`), `null` or a list of the group is written into
  it. A function subscribed only to lists of groups not lost (a live piece's `_live_heard_<n>_<k>`, spite_compiler#675)
  is then reached by each call of a collection function that changes a list and tells its subscribers whose receiver
  or argument is a place of its group, not by every `notify` of the list's observer: an `append` on another
  `List<String>` anywhere else in the program reaches no live piece ([markup.md](../spite_documentation/markup.md#a-list-a-brace-reads)).
- **Buys**: a narrowing across an `append` on an unrelated list of the same type is kept, also when the live piece
  reads a public list attribute that another class writes through its setter or changes in place (`shelf.names =
  ["pot", "pan"]`, `shelf.names.append("cup")`); before #713 the list had to be private and only its class's functions
  could touch it, and before #710 one live piece over a `List<String>` made every `List<String>.append` of the program
  reach it and what it calls.
- **Falls back**: the subscribers of a lost group are reached through the observer as before (the subscribers of that
  signature, [A call through a function value reaches what flows into it](#a-call-through-a-function-value-reaches-what-flows-into-it)).
- **Lives in**: `high_intermediary_representation/kept_lists.spite` (`KeptLists`), asked by `assignments.spite`
  (`hear_a_kept_list`, `reached_outside_kept_lists`) for the narrowings only.
- **Checked by**: tests/a_live_piece_hears_only_its_own_list, tests/a_live_piece_hears_a_public_list_written_from_outside,
  conformance/a_live_piece_over_a_list_it_hands_out_hears_every_change,
  conformance/a_live_piece_over_a_public_list_kept_in_another_list_hears_every_change.

### A setter's calls in a loop of writes are seen only after it

- **Status**: built (spite_compiler#483, D3572).
- **Rule**: `folded_runs` (`high_optimization_passes/folded_runs/effects.spite`) proves a function silent when its body
  is only stores into attributes, calls of setters that store their one parameter into an attribute of their object
  and then call silent functions of it with no arguments, and `if not this.x is present { return }`; every value it
  reads is a constant, a local, `this`, an attribute read, a conversion that never halts or a `present` read of an
  attribute it tested, a negation, a presence test, a comparison, or arithmetic proven to fit (a division with its
  divisor proven). It records what it writes and reads as `Class.attribute`, a setter's stored attribute being the
  value it was handed for the calls it runs. A loop's write runs only after the loop when its setter's calls are
  silent, the loop's other statements are declarations and assignments of locals whose values read and call nothing
  those calls write (and call nothing at all), its condition likewise, the written object is `this` or a local the
  loop never gives, and what the calls write is neither read by them, by the loop, nor stored by a setter of the loop.
  A silent call run again on what it reads writes the same values, so the runs a loop skips leave nothing the program
  can see, and the run after the loop writes what the last write's run would have.
- **Buys**: [A setter's calls run once after a loop of writes](OPTIMIZATIONS.md#a-setters-calls-run-once-after-a-loop-of-writes).
- **Falls back**: the setter runs on every write, and the report says why.
- **Checked by**: tests/live_writes_in_a_loop_run_the_piece_once, tests/live_writes_read_between_keep_every_run,
  tests/live_writes_to_a_printing_piece_keep_every_run.

### An address keeps its owner alive

- **Status**: built, by construction.
- **Rule**: an address read out of an object counts as a use of that object, so the object is let go only after the
  address's last use ([memory.md](../spite_documentation/memory.md)).
- **Buys**: no address outlives its object.
- **Falls back**: nothing to fall back to: the library has no `Memory.Address`, and every object is let go at the
  end of its block or statement, never earlier. The rule comes back with addresses or with a release at last use.
- **Lives in**: `low_intermediary_representation/lowering/statements.spite` (`lower_block`) and `counting.spite`
  (`release_the_pending`, `is_the_last_use`).
- **Checked by**: none.

### Proving what is proven is an error

- **Status**: built (D1445 to D1447).
- **Rule**: a check of a `T?` already narrowed (by a `fallback`, a `crash`, the `if`, `while` or `switch` around
  it), a `[]` read already proven (by a bound, a count or an earlier check), a divisor already proven (`name != 0`
  after `name != 0` or `name > 0`, `name > 0` after `name > 0`), a class test the type already answers, the same
  call-free condition on the very next statement of the same block, a `fallback`/`crash` that folds true, and a check
  of a value that cannot be null are refused, naming where it was proven
  ([failure.md](../spite_documentation/failure.md#nothing-fails-silently)).
  Where the check is a line of its own or an `if`, in a program's own file, `fixes/after_building` rewrites it before the refusal.
  A check after a write or a call that undoes the proof is a new proof, not a repeat: the builder reads the attribute itself for it
  (`Values.note_a_rechecked_read`) and narrows again, and only the whole build answers which it is, by what `a call keeps a proof` answers (`KeptCopies.may_change_under`).
  A class test the type answers, after such a write, is left to that rule's refusal, and proving the value first (`fallback holder.figure`) forgets the class.
- **Buys**: no dead checks in the source.
- **How**: inside a `while`, only a proof made inside that loop makes a check redundant (the frame of the scope the
  path was narrowed in is compared with the loop's), since an assignment later in the loop would leave the next
  pass unproven. A narrowed `Boolean` is not refused when tested again, since an `if` on it tests its value. A folded
  `fallback` is one that asks a compile-time question (a call such as `has_function`, or a `Build` field); a presence
  check that folds is judged as a plain value or a proven read instead; any other folded condition that is not a
  bare name is refused too (D1746). The
  class test and the folded `fallback` are refused only outside a generic class and a walk, where they fold per
  instance, and outside the library and the compiler's generated files. A local is plain when its value cannot be
  null, whatever made it (D1447: a call's answer, a copy of an attribute or another local, a proven `[]` read);
  in a generic class or a walk only a written type or a construction makes it plain, since its type may differ per
  instance. The plain-value refusal judges a local by the type it is declared with (written, or the type of its first
  value), so a local declared `T?` and narrowed since is refused as narrowed instead.
- **Falls back**: the redundant check is refused; a check the compiler cannot prove redundant (two equal checks
  with a statement between, a condition with a call, a stronger check after a weaker one) stays.
- **Lives in**: the proof `proofs/proven_checks`, judging what `statements.spite` recorded
  (`note_a_proven_check`, `note_a_proven_condition`, `note_a_proven_read_check`, `note_a_check_of_a_plain_value`,
  `note_a_repeated_check`, `note_a_proven_divisor`, `note_a_check_that_always_holds`, `note_the_checks`,
  `note_one_check`) and `operators.spite` (`note_an_answered_class_test`). The proof proves the check redundant,
  tries its fix, and hands the site it could not fix to `validators/high_intermediary_representation/proven_check`,
  which words it by its kind.
- **Checked by**: conformance/check_proves_nothing, conformance/known_fact_checked, conformance/proven_element,
  conformance/proven_index_check, conformance/assert_on_plain_value, conformance/leaving_if_proves_nothing,
  conformance/crash_on_plain_local, conformance/known_fact_inside_its_if, conformance/known_fact_divisor,
  conformance/known_fact_next_line, conformance/known_fact_class_never, conformance/known_fact_class_again,
  conformance/proven_element_by_count, conformance/proven_element_by_earlier_check,
  conformance/check_always_holds, conformance/check_of_a_returned_local, conformance/check_of_a_copied_local.

### A copy made to narrow is an error

- **Status**: built (D1447).
- **Rule**: a `var` holding a bare name or path of a `T?`, never assigned again and whose source is not assigned in
  the function, then narrowed (by `fallback`, `crash`, `if`, `while`, `switch`, `not` of it or an `and` side), is
  refused: narrow the source itself. `if not copy { }` tests it whether or not its block leaves. A snapshot taken
  before its source changes is allowed
  ([failure.md](../spite_documentation/failure.md#nothing-fails-silently)).
  A path holding a written call is never a copy's source, since writing it again calls again; a copy through a getter keeps a value when the getter may have an effect, or when a call or a write before the read may assign what it reads (`kept_copies.spite`: `getter_may_change_under`), and one through a getter that only reads is a copy like any other.
  A local whose source (an attribute, or one along its path) a call or a write through any object may change between the copy and a read of the local keeps a value, so it is not a copy: the builder records those reads as `NarrowedRead`s with their `copy_line`, and `proven_checks` asks the question `narrowings_kept_across_calls` asks, plus one of its own: a call handed an object on the path keeps the copy in every program ([A call handed what holds a path may change it](#a-call-handed-what-holds-a-path-may-change-it)). In a file other programs load too (a package's, a loaded folder's, the library's), any call between the copy and a read (a getter read there included) keeps it, while a copy with no call before its read, through a getter or not, stays the error (`conformance/library_copy_to_narrow`), since what a call reaches and assigns depends on the program loading the file (#711, #809).
  The fix renames every use of the copy, and a copy of a copy names the first source: each `Fixes.Renaming` also renames a path an earlier one wrote that starts at its name, and rewrites the source of a later one in the same function that does (`fixes.spite`: `rename_every_use`).
- **Buys**: one name per value.
- **Falls back**: refused, "'watcher' only copies 'tracker' so it can be narrowed: narrow 'tracker' itself ('fallback
  tracker') and use it directly".
- **Lives in**: the proof `proofs/proven_checks`, judging each copy `statements.spite` recorded when the copy is
  narrowed (`note_a_copy`, `note_a_narrowed_copy`, `note_a_loop_copy`, `note_a_tested_copy`, `build_switch`), and
  refused by `validators/high_intermediary_representation/proven_check`.
- **Checked by**: conformance/copy_to_narrow, conformance/library_copy_to_narrow, conformance/copy_to_narrow_conditions,
  conformance/copy_to_narrow_not_leaving, conformance/copy_to_narrow_of_a_copy, conformance/copy_to_narrow_of_a_kept_copy; tests/narrowing_snapshot_copy, tests/copy_of_a_getter_with_an_effect_is_kept,
  tests/copy_of_a_path_holding_a_call_is_kept, tests/copy_of_a_getter_before_a_change_is_kept, conformance/namespace_nullable,
  tests/a_loaded_file_is_judged_the_same_whoever_loads_it.

### A literal that converts is a `T`

- **Status**: built (D1874, D1888).
- **Rule**: a conversion that answers `T?` is worked out while compiling when the value it reads is written at that
  very place: literal text with no hole, or a literal number with its sign. A conversion that answers a value is a
  present `T`; one that answers `null` is a compile error naming the literal and the conversion. An enum read by the
  compiler's own conversion is decided where it is written, with no evaluation.
- **Buys**: `var paint: Color = "#ff8000"` and `client.connect("127.0.0.1", 8080)` need no narrowing, and a mistyped
  literal cannot reach a run.
- **Falls back**: the evaluator (`proofs/literal_conversions/evaluator.spite`) walks the high representation over its
  own model of objects; it stops, and the value stays the run-time `T?` it is declared, at anything only a run can do:
  a foreign call other than `strtod`/`strtof` of `ucrtbase.dll`, a singleton, a write through a `this` it did not
  make, a function value, a reflected class, a `stop`, an arithmetic that would halt or overflow, a read past a
  buffer, or more than 1 000 000 steps for one literal (20 000 000 for all the literals written in the program's own
  classes). A literal in a library class counts only its own 1 000 000 (spite_compiler#798). A literal the compiler
  makes up (a reflected class's `source_files` and `source_directories` paths) counts no steps at all, in any class:
  its text is where the program's folder sits, so no budget may depend on it (spite_compiler#801). The program's
  20 000 000 are spent only by text the program wrote, so its literals are proven the same wherever its folder sits.
  A literal is remembered by its conversion, its text and the budget it ran under, so a program literal past the
  program's budget never leaves the compiler's path with the same text unproven. A local holding a literal is not
  a literal, an interpolated text is not one, and neither is text joined with `+`. A check of one such value is the
  "already narrowed" error of the next section.
- **Lives in**: `proofs/literal_conversions` (run first of all by `proven_present`, so its facts feed the rest;
  its refusals are judged in `recorded_sites` in the order built, in `validators/high_intermediary_representation/literal_conversion`),
  and the builder's `note_a_literal_conversion`, `text_literal_read_into_an_enum` and `number_literal_read_into_an_enum`.
  It runs in every build, `--check`, `--development`, `--hot-reload` and `--repl` too.
- **Checked by**: tests/literal_conversion_*; conformance/literal_conversion_*.

### A value proven present is a `T`

- **Status**: built (D1719): locals, attributes and answers, and the literal conversions the proof above decides.
- **Rule**: a `T?` the compiler proves present is a `T` where it is read, with nothing written: a local every
  assignment of which in its function is present, an attribute of a program class whose default and every
  assignment anywhere in the built program are present, and a function of the program every `return` of which is
  present, at every call of it. A value is present when its type is not a `T?`, when it is a read of a proven local
  or attribute or a call of a proven function, or a `T` made a `T?` to fit; a read of the name itself (a copy
  assigning an attribute from the same attribute) and an `else` taken only when the name tested is null keep the
  proof. The proofs are run together until neither proves more, so a local holding a proven answer, or an answer
  returning a proven attribute, is proven too
  ([failure.md](../spite_documentation/failure.md#nothing-fails-silently)).
- **Buys**: `var shown: Monster? = Monster()`, never assigned null, reads `shown.name` with no narrowing; an
  `fallback`, `crash` or `if` on such a name is the "already narrowed" error: "'shown' is already narrowed by the
  proof that every value it can hold is present: remove this check".
- **Falls back**: not proven, and read as the `T?` it is declared, when any assignment may be null, a `T?`
  parameter is read, an attribute has no default or belongs to the library or to a `Spite.` class, an attribute of
  that name is assigned a `T?` through a `type`, or the function belongs to the library (whose answers are the
  contract every target keeps, D1721). A check in a file other programs load too (a package's) is neither refused
  nor removed, since another program may store `null` where this one never does (#711). The refusal of a check is made outside a generic class and a walk only,
  where a name's type may differ per instance; a check of a call (`crash find()`) is never refused, since a dropped
  answer must be used. A proven `Boolean?` is a condition, and a proven `Spite.Class` or function value held in
  an attribute or a local is called, with nothing written (D1746). A `while` on a proven name is refused like an
  `if`.
- **Lives in**: `proofs/proven_present`, which runs `proofs/present_assignments` and `proofs/present_answers` until
  neither proves more, before `recorded_sites`, recording `PresenceFacts` on the builder's context
  (`high_intermediary_representation/presence_facts.spite`); `proofs/present_values` accepts a use of a proven
  value, and `proofs/proven_checks` refuses a check of one (`statements.spite`: `note_a_check_of_a_proven_value`).
  When the builder refuses something before the proofs run, the proofs are made over the functions built so far,
  so that the earliest error is told.
- **Checked by**: tests/proven_present_local, tests/proven_present_attribute, tests/proven_present_answer,
  tests/proven_present_uses; conformance/proven_present_checked, conformance/proven_present_attribute_checked,
  conformance/proven_present_while_checked.

### A lookup every placement proves is present

- **Status**: built (#707 part 4, D3466; through a wrapper's brace, part 7, D3516).
- **Rule**: `node.closest(Kind)`, on a node of class `C`, is present when every tag that places `C` has `Kind` above
  it, step by step up to the top: each holder is a `Kind`, or is itself placed only by tags that prove it. A class a
  writer's `_children_of_<tag>` function makes is placed under the tag holding each brace of the class that function
  is handed to (and on through a brace inside another wrapper's function). A tag
  whose holder is a root (placed by no tag, or made by code) can never have `Kind` above, and is the compile error
  `'C' is placed here with no Kind above it, and C.f reads node.closest(Kind)`.
- **Buys**: `var camera = node.closest(Camera)` then `camera.zoom` with no check, and a `crash camera` refused as
  already proven; a placement that cannot work is found while compiling.
- **Falls back**: the `Kind?` it is declared, when `C` or a class above it is made by code, placed by hand (an
  `append` or `insert` the program writes, one handed a value typed by a `type` or a union, or one on the `node` of
  such a value, D3541), taken out by hand
  (`remove()`), or placed by a live block; when the lookup is read in a function the object's constructor or defaults
  reach (before its tag places it), or that the making of a class it is placed under, below `Kind`, reaches: through
  any call, another object's function, a function value of that many parameters, a member of a `type` by its name
  or a constructor (D3544, spite_compiler#715); and when the class is placed by no tag. Where a proven lookup is not
  folded, its answer is still tested where it is read, so a proof that is wrong halts with
  `spite: 'node.closest(Camera)' was proven present by where its class is placed, but it found nothing there: the
  object was read before its tag placed it, at ...` (D3545).
- **Lives in**: `proofs/placed_lookups`, run by `proven_present` right after the literal conversions; it marks the
  call (`Values.Call.is_proven_placed`, read by `PresenceFacts.is_present`) and hands each root placement to
  `validators/high_intermediary_representation/placed_lookup`. The desugarer marks what tags wrote
  (`CallExpression.is_written_by_the_compiler`, carried to `Values.Call` and `Values.MakeObject`), and what a brace of
  passed children places (`places_what_was_passed`, `may_drop_what_was_passed`). For a proven lookup it also counts
  how many parents up the nearest `Kind` is from each placement (`steps_of`): one distance is kept on the call
  (`placed_steps`), which `folded_lookups` turns into that many parent reads
  ([OPTIMIZATIONS.md](OPTIMIZATIONS.md#a-lookup-at-one-distance-reads-its-parents)); otherwise the call keeps why it
  walks (`walk_reason`) for `--optimization-report`.
- **Checked by**: tests/a_tag_places_its_object_through_node, tests/a_passed_child_is_made_where_the_brace_is,
  tests/passed_children_go_through_another_wrapper; conformance/a_placement_with_nothing_wanted_above_it,
  conformance/a_proven_lookup_is_not_checked_again, conformance/a_passed_child_placed_with_nothing_wanted_above_it,
  conformance/a_lookup_read_through_another_object_while_made_stays_nullable,
  tests/a_lookup_read_through_another_object_after_placing_is_proven.
### A reload keeps only what the running program proved

- **Status**: built (D3620, replacing D1746's "a live build proves no attribute").
- **Rule**: a `--hot-reload`, `--repl`, `--repl-port` or `--development` build proves what a plain build proves,
  over the code the program runs, so it accepts every program a plain build accepts. A proof about an attribute
  ([present](#a-value-proven-present-is-a-t), or [a number nothing writes](#an-attribute-nothing-writes-is-read-as-its-default))
  also rests on what the running objects hold, so the manifest beside the executable lists them (`present` and
  `number` lines), and the compile of a reload or of a REPL line keeps such a proof only when the running program
  had it too, the same number included. Every other proof is made again over the whole new program, and a reload or
  line that breaks one is refused with the error it causes, while the program keeps running.
- **Buys**: the same program builds in every build kind; a null or a number an older version of the program left in
  a running object is never read under a proof it does not meet.
- **Falls back**: an attribute the running program did not prove keeps its narrowing in the reload: a check of it is
  written and is not the "already narrowed" error.
- **Lives in**: `proofs/present_assignments` (`was_present_running`) and `high_intermediary_representation/attribute_uses.spite`
  (`was_proven_running`); `outputs/reload_facts.spite` writes the manifest lines.
- **Checked by**: tests/proven_present_hot_reload, tests/proven_present_repl, tests/hot_reload_proves_ranges.

### A class test narrows its block

- **Status**: built, wider than the old rule.
- **Rule**: `if value == Monster { }` narrows the block to `Monster`, on a name, a member path, or a side of an
  `and`; a null tests false; in a generic class a test that cannot hold folds to false; `!=`, the `else` and a
  leaving `if` narrow nothing ([values_and_types.md](../spite_documentation/values_and_types.md#unions)).
- **Buys**: a member's attributes and functions are read inside the block.
- **Falls back**: a member read without the test is refused; use a `switch`.
- **Lives in**: embedded, `statements.spite` (`read_a_binary_fact`), `operators.spite` (`class_test_value`, `same_class`).
- **Checked by**: tests/class_test, tests/generic_class_test, tests/codegen_class_test, tests/null_class_test_false,
  tests/tested_classes; conformance/class_test_not_member.

### Every path ends in a `return`

- **Status**: built.
- **Rule**: a path ends at a `return`, a bare `crash`, an `if`/`else` whose branches both end, a `switch` whose every
  case ends, or a folded condition whose taken branch ends; a function that answers something and
  has a path that reaches its end is refused ([failure.md](../spite_documentation/failure.md#fallback-is-a-guard)).
- **Buys**: no caller gets a value nobody wrote.
- **Falls back**: refused, "'...' answers ..., but ... it reaches its end without a 'return' ...: end that path with
  'return <value>', or with 'crash' if it cannot happen".
- **Lives in**: `validators/high_intermediary_representation/missing_return`, run by the builder on each function
  body, asking `high_intermediary_representation/building/endings.spite` (`always_leaves`) whether a path leaves.
- **Checked by**: conformance/falling_end; tests/every_path_returns, tests/control_while_running.

### A fallback answers what its answer type builds with no arguments

- **Status**: built.
- **Rule**: a `fallback` whose condition fails returns what the function's answer type builds with no arguments
  (D1765): nothing, `null` for a `T?`, `0` for a number, `false`, `""`, an empty collection, or the object of a class
  with no constructor or a constructor without parameters. It is refused where the answer type has no such value (an
  enum, a class whose constructor takes arguments, a singleton) and in a constructor; an `if` that only returns that
  value, or a last `if` with no `else` that only checks presence, is refused naming the `fallback`
  ([failure.md](../spite_documentation/failure.md#fallback-is-a-guard)).
- **Buys**: a guard written once, whose answer the answer type states.
- **Falls back**: refused, "'fallback' returns what the answer type builds with no arguments, and a ... has none ...".
- **Lives in**: `crashes.spite` (`default_return`, `is_built_with_no_arguments`), the proof `proofs/guard_asserts`,
  judging every `fallback` whose answer type has no such value and every `if` the builder recorded
  (`note_a_terminal_if`), and `validators/abstract_syntax_tree/default_guard`.
- **Checked by**: tests/fallback_answers, conformance/default_answer_enum,
  conformance/fallback_built_with_arguments, conformance/default_guard, conformance/returning_guard,
  conformance/empty_collection_guard, conformance/terminal_if, conformance/library_terminal_if, conformance/assert_in_constructor,
  conformance/constructor_guard, conformance/guard_de_morgan, conformance/guard_inside_loop,
  conformance/assert_is_fallback.

### A switch covers every case

- **Status**: built.
- **Rule**: a switch over a union covers every member; over a `T?` of a class or a union it covers the class (or
  every member) and `Null`; over an enum or a `Boolean` every value. There is no `_:`, and a switch over a whole
  number or a text is refused; a repeated case is an error
  ([control_flow.md](../spite_documentation/control_flow.md#switch-over-values),
  [values_and_types.md](../spite_documentation/values_and_types.md#unions)).
- **Buys**: a member, a value or a null added later cannot be forgotten.
- **Falls back**: refused, "this switch over '...' has no case for ...: add the cases"; over a `T?`, "this switch
  over 'target' has no case for Null: 'target' is a Monster?, and a switch over a 'T?' covers its value and null, so
  a null cannot be forgotten; add the cases".
- **Lives in**: the proof `proofs/switch_cover`, which judges every switch the builder recorded before writing it as
  `if`s (`context.switch_sites`, from `switches.spite`: `check_the_cover`, `check_the_nullable_cover`) with the
  validator `validators/high_intermediary_representation/switch_cover`; a case of the wrong kind is still refused
  while building the case, and `validators/abstract_syntax_tree/switch_cases` checks the written cases.
  A switch is built as a chain of `if`s, so its cover is judged while it is built.
- **Checked by**: conformance/missing_switch_case, conformance/control_switch_enum_missing,
  conformance/control_switch_number_no_rest,
  conformance/control_switch_text_no_rest, conformance/switch_rest_case, conformance/switch_rest_refused, conformance/switch_on_text, conformance/switch_one_exception,
  conformance/switch_rest_not_last, conformance/switch_same_as_rest, conformance/value_switch,
  conformance/control_switch_value_on_nullable, conformance/nullable_switch_without_null; tests/rest_case,
  tests/value_switch, tests/nullable_switch_null_case.

## Indices and numbers

### A proven count or bound proves a read

- **Status**: built.
- **Rule**: `index < list.count()` (also `- k`, `count() > index`, a count kept in a `var`), with any call-free
  index (`code - 32 < glyphs.count()` proves `glyphs[code - 32]`), `base + k < list.count()` for k from 1 to 63, and
  the count facts `== k`, `>= k`, `> k`, `!= 0` and `not is_empty()` (at most 64 indices) prove `list[...]`, in
  `fallback`, `crash`, `if`, `while`, the right of an `and`, and after an `if` that leaves
  ([failure.md](../spite_documentation/failure.md#nothing-fails-silently)).
- **Buys**: a proven read answers `T`, not `T?`.
- **Bounds written with `<=`**: `crash p + k <= list.count()` (in a `fallback`, a `crash` or an `if`), and the `if
  p + k > list.count()` that leaves, prove `list[p]` to `list[p + k - 1]`, as `p + (k - 1) < list.count()` would.
- **In a `while`** (D1448): a `<=` bound and the count facts prove the reads of its body as they do after a `crash`:
  `while at + 3 <= values.count()` proves `values[at]` to `values[at + 2]`, `while queue.count() > 1` proves
  `queue[0]` and `queue[1]`.
- **A count kept in a `var`** proves only until a call that may shrink its list: past one, the read is refused as in [A call keeps a proof it cannot change](#a-call-keeps-a-proof-it-cannot-change).
- **Falls back**: an unproven read is a `T?`; where a `T` is needed it is refused, "'...' may be missing, since every
  '[ ]' answers a 'T?' ...: ..., or prove the count first, 'crash list.count() > 2'".
- **Lives in**: the proving is building, since it decides whether a read is a `T`: `loops.spite`
  (`read_a_bound`, `read_a_counted_list`, `whole_index_of`), `statements.spite` (`read_a_counted_member`,
  `read_a_turned_bound`, `note_a_counted_list`, `forget_after_a_shrinking_call`), `collections.spite` (`index_value`, `proven_by_its_path`); the
  refusal of an unproven read where a `T` is needed is the proof `proofs/present_values`.
- **Checked by**: tests/count_bound_proofs, tests/bound_proofs, tests/count_in_name_proves, tests/structural_index,
  tests/proof_again_in_loop, tests/compared_count_proves_read, tests/while_bound_facts; conformance/index_reads,
  conformance/bound_proofs_undone, conformance/count_proves_no_key, conformance/count_undoes_proof,
  conformance/structural_index_undone, conformance/proven_index_check, conformance/call_in_index,
  conformance/indexable_unproven.

### A proven read halts outside its list

- **Status**: built.
- **Rule**: a read proven by a bound or a count keeps one never-taken test against the list's length, which halts
  naming the read: a bound proves only the top of an index, and the list may have changed
  ([failure.md](../spite_documentation/failure.md#nothing-fails-silently)).
- **Buys**: a wrong or stale proof halts, never reads out of bounds.
- **Falls back**: "spite: '...' is outside its list: a bound proves only the top of an index, and this one is below 0
  or the list changed, at ...".
- **Lives in**: `low_intermediary_representation/lowering/list_reads.spite` (`read_the_item`), and the low proof
  `proofs/bounds_proven_by_signed_tests`, whose facts let the pass `low_optimization_passes/proven_bounds` drop the
  test where a signed test of the same values and a never negative index already prove it.
- **Checked by**: tests/proven_read_outside.

### A proven count or bound proves a read of a width

- **Status**: built.
- **Rule**: `buffer.read_<number>_at(p)` of width w (1 for `tiny` and `byte`, 2 for `short`, 4 for `integer` and
  `float`, 8 for `long` and `double`) answers the number, not a `T?`, where `buffer[p + w - 1]` is proven: by a
  bound (`while p + 3 < bytes.count()`), a count, or a `<=` bound (`crash body + 10 <= header.count()` proves the
  reads at `body`, `body + 4` and `body + 8` up to a short). The position is a name, a name plus a literal, or a
  literal ([failure.md](../spite_documentation/failure.md#nothing-fails-silently)).
- **Buys**: a header or a record is read with one bound, and each read is a number.
- **Falls back**: the read is a `T?` the program narrows. A proven read still answers null below 0 or past a
  changed buffer, and then halts: "spite: 'header.read_integer_little_endian_at(body)' is outside its list: a
  bound proves only the top of an index, and this one is below 0 or the list changed, at ...".
- **Lives in**: `high_intermediary_representation/building/width_reads.spite`, which reads the facts the bound
  recorded (`statements.spite`, `read_a_bound_at_most`).
- **Checked by**: tests/list_byte_numbers; conformance/byte_reads (the refusals).

### An index built from loop counters is proven by one guard

- **Status**: partly built (D1449): not the reads of a width.
- **Rule**: the guard `rows * stride <= list.count()` (a `fallback`, a `crash`, or the `if rows * stride >
  list.count()` that leaves), with `while row < rows` and inside it `while column < stride`, proves
  `list[row * stride + column]` in the inner loop: `row * stride + column` is below `rows * stride`. The four are
  names. Assigning `rows` or `stride`, or a call that shrinks the list, forgets the guard; assigning `row` or
  `column` forgets the read ([failure.md](../spite_documentation/failure.md#nothing-fails-silently)).
- **Buys**: the cells of an area are read with one guard, each a `T`.
- **Missing**: the reads of a width (`read_<number>_at`) at a cell.
- **Falls back**: the read is a `T?` and is narrowed, or refused where a `T` is needed. The guard proves only the top:
  a negative counter halts at the read, as every proven read does ("... is outside its list ...").
- **Lives in**: `high_intermediary_representation/building/windows.spite` (`note_an_area`, `read_the_areas`,
  `read_an_area_cell`), beside the window it extends: the outer loop's condition marks its counter in the scope of
  its body, and the inner loop's condition proves the cell where that mark still holds.
- **Checked by**: tests/area_guard_proven, tests/area_guard_cells.

### An index offset by a base is proven by one guard

- **Status**: built.
- **Rule**: the guard `base + width <= list.count()` (a `fallback` or a `crash`), or the `if base + width >
  list.count()` that leaves, with `while counter < width`, proves `list[base + counter]` inside the loop, base and
  width and counter being names. Assigning `base` or `width`, or a call that shrinks the list, forgets the guard
  ([failure.md](../spite_documentation/failure.md#nothing-fails-silently)).
- **Buys**: a slice of a list is read with one guard.
- **Falls back**: the read is a `T?` and is narrowed. The guard proves only the top: a negative base or counter
  halts at the read, as every proven read does ("... is outside its list ...").
- **Lives in**: `high_intermediary_representation/building/windows.spite`, called by `statements.spite` (the leaving
  `if`, the `fallback`), `crashes.spite` (the `crash`) and `loops.spite` (the loop condition).
- **Checked by**: tests/list_base_counter.

### A counted loop reads its items unchecked

- **Status**: partly built (done differently).
- **Rule**: inside `while index < values.count()` with the counter stepped last, the count is read once and the
  items with no test; a second list indexed by the counter is tested once before the loop
  ([failure.md](../spite_documentation/failure.md#nothing-fails-silently)). A window read
  `values[at + k]` is proven by a test of `at + m` against the same count on the one way into it, `k <= m`, with
  `at` never negative and not written in between, so `while at + 2 < values.count()` proves `values[at]`,
  `values[at + 1]` and `values[at + 2]`; and a test of a compare's answer against zero (what `crash values[pick]`
  writes) proves as the compare does, its sides turned around.
- **Buys**: a tight loop over numbers costs a load per item.
- **Missing**: in the scalar loop a second list keeps its test on every pass (only the vector loop tests once).
- **Falls back**: each read keeps its unsigned test.
- **Lives in**: the low proof `proofs/bounds_proven_by_signed_tests`, run on the low representation before the
  pass `low_optimization_passes/proven_bounds` twice in each cleaning (once early, and once after the loop's
  invariant loads have moved out and equal loads are merged, when the count read by the loop's test and by the read
  have become one register), which records on each function the unsigned bound
  tests a signed test, or an unsigned test of the same values that passed, already proved and the sign tests a
  never negative value decides; the pass only writes what
  it recorded. With `lowering/list_reads.spite`, `low_optimization_passes/loop_invariants` and
  `low_optimization_passes/vector_loops`.
- **Checked by**: tests/counted_loops, tests/strided_counted_loops, tests/decided_comparisons, tests/window_reads_one_test.

### A test a dominating test already made is answered

- **Status**: built.
- **Rule**: a comparison made in its branch's own block or in a block that dominates it, of two registers each written once (or parameters) whose
  writes dominate an earlier branch on the same comparison of the same registers (or its opposite: `<` against
  `>=`, `==` against `!=`), is answered while compiling when the block one side of that earlier branch enters has no
  other way in and dominates the later branch. The answer is that side's: the comparison is answered when it is
  made in the branch's block, and the branch itself is decided when it is made in another. A decimal comparison is
  answered by the same comparison of the same decimals; only `==` and `!=` count as opposites (a `NaN` makes `<`
  and `>=` both false).
- **Buys**: a second bound test of an index already tested (`crash values[at]` then `values[at]`) and any repeated
  test of the same values are not made; the branch becomes a jump.
- **Missing**: a register written twice (a loop's counter), a function of more than 2000 blocks.
- **Falls back**: the test is made again.
- **Lives in**: the low proof `proofs/dominating_tests`, run in each cleaning after the signed-test proof, which
  adds its answers to the same record on each function; the pass `low_optimization_passes/proven_bounds` writes
  them (the comparison becomes its constant answer) and the folding and jump threading after it take the branch.
- **Checked by**: tests/dominated_tests.

### A proven divisor is not checked

- **Status**: built (by ranges, wider than the old rule).
- **Rule**: a divisor that is a non-zero constant, or whose range leaves out 0 (and -1 when the dividend may be the
  smallest value), is divided with no test ([values_and_types.md](../spite_documentation/values_and_types.md#numeric-types-and-the-casting-rule)).
  A local tested `!= 0` (`crash parts != 0`, `if parts == 0 { return }`, the block of `if parts != 0 { }`) is not zero
  until it is assigned, which a range cannot say, so the ranges keep it as a fact beside the range (D1450); it is
  divided with no test when its range also leaves out -1 or the dividend's range leaves out the smallest value.
  An attribute path through locals and `this` (`parts`, `config.parts`) tested `!= 0`, `> 0` or `< 0` is not zero
  in the same way until any attribute is assigned, a local it starts at is assigned, anything is called or made,
  a wait, or a loop's next pass; a call on the right of an `and` undoes what its left side proved (D1514).
- **Buys**: no zero test on a division.
- **Missing**: nothing.
- **Falls back**: the test stays, "spite: '...' divided by zero, at ...".
- **Lives in**: the proof `proofs/ranges` (`prove_the_divisor`, `prove_a_divisor_not_zero`), a speed proof run after
  the acceptance proofs, whose fact the lowering reads (`is_divisor_proven`).
- **Checked by**: tests/division_by_zero, tests/divisions, tests/smallest_divided, tests/divisor_not_zero,
  tests/divisor_attribute_proven.

### A divisor written as zero is an error

- **Status**: built.
- **Rule**: a whole-number `/` or `%` whose divisor is a constant expression equal to zero is refused
  ([values_and_types.md](../spite_documentation/values_and_types.md#numeric-types-and-the-casting-rule)).
- **Buys**: a division that always halts never compiles.
- **Falls back**: refused, "'...' divides by zero, which always halts the program ...".
- **Lives in**: `validators/high_intermediary_representation/division_by_zero`, handed the folded divisor by
  `operators.spite` (`binary_value`, `judge_a_division`).
- **Checked by**: conformance/division_by_constant_zero, conformance/remainder_by_folded_zero.

### Arithmetic that does not fit halts

- **Status**: partly built.
- **Rule**: every whole-number `+`, `-`, `*`, unary `-` and the smallest value divided by -1 halt if
  it does not fit (a narrowing is judged while compiling, [below](#a-number-that-may-not-fit-is-narrowed)); the step of a counter under its bound carries no check, nor does constant arithmetic; constant
  arithmetic that does not fit is a compile error
  ([values_and_types.md](../spite_documentation/values_and_types.md#numeric-types-and-the-casting-rule)).
- **Buys**: no wrapped number is ever read.
- **Missing**: a `Long` counter whose bound has no range keeps its check. Interactive builds prove ranges like
  every build: a range is about a function's own locals, which nothing typed at the REPL and no reload writes. The constant overflow error is made for `Integer` arithmetic only, as the old compiler made it: other
  widths are folded in their own type and checked where they are narrowed.
- **Falls back**: the check stays, "spite: '...' does not fit in an Integer (...), at ...".
- **Lives in**: the lowering (`conversions.spite`: `check_the_range`), the generator
  (`emit_a_cold_stop`), and the counter proof in `ranges.spite`.
- **Checked by**: tests/counter_room, tests/integer_overflow, tests/unsigned_overflow,
  tests/negate_overflow, tests/smallest_divided, tests/smallest_absolute; conformance/constant_overflow,
  conformance/literal_does_not_fit, conformance/byte_minimum_literal_does_not_fit.

### A number that may not fit is narrowed

- **Status**: built.
- **Rule**: a number put into a narrower one goes through that class's cast, which answers `null` when the value
  does not fit (D1895). Into a `T?` it is that `null`; into a plain number it is refused unless the ranges prove it
  fits, so the failure moves from run time to compile time. A decimal into a whole number, and a `Double` into a
  `Float`, are written on their own line, a declaration or an assignment, never as an argument, a `return` or an
  operand (D1896, D1899) ([values_and_types.md](../spite_documentation/values_and_types.md#a-number-that-may-not-fit-is-narrowed)).
- **Buys**: no narrowing halts at run time; a narrowing the ranges prove has no check at all, into a `T?` too, where
  it is present with no test, and a `crash`, `fallback` or `if` on a local only such narrowings assign is answered by
  the high pass `answered_facts` and left out with its cold path
  ([OPTIMIZATIONS.md](OPTIMIZATIONS.md#a-check-of-a-narrowing-the-ranges-prove-is-not-made), #596).
- **Falls back**: refused, "this value is an Integer, which may not fit in a Tiny: write 'var converted: Tiny? =
  value' on its own line ..., or bound the value first with a condition ('if value >= smallest and value <= largest
  { }')", the condition naming only the side the value can pass (`value <= largest` for an `UnsignedInteger` into an
  `Integer`, `value >= smallest` for an `Integer` into an `UnsignedInteger`, both for a decimal, which
  [a range bounds](#a-range-proves-a-decimal-fits) only from a comparison that holds), or "this value is a Float, which loses its fraction in an Integer: write 'var
  converted: Integer? = value' on the line above, and narrow that".
- **Lives in**: `proofs/ranges` (`prove_a_conversion`, which records each narrowing as a
  `HighIntermediaryRepresentation.NarrowingSite` and whether its range fits), `proofs/narrowings_fit`, which hands
  each to `validators/high_intermediary_representation/narrowing_fit`; the lowering (`conversions.spite`:
  `fits_the_range`, `fits_the_decimal_range`, `fits_the_float_range`) answers the presence of a `T?`.
- **Checked by**: tests/narrowing_into_a_nullable, tests/fitted_narrowing_check_is_not_made, tests/narrowing_overflow, tests/cast_reads_the_range,
  tests/decimal_narrowing, tests/double_too_large_for_float, tests/signedness_change,
  tests/infinity_into_an_integer_is_null, tests/not_a_number_into_an_integer_is_null;
  conformance/narrowing_may_not_fit, conformance/byte_minimum_does_not_fit,
  conformance/decimal_argument_loses_its_fraction, conformance/decimal_returned_loses_its_fraction,
  conformance/decimal_declared_may_not_fit.

### A range proves arithmetic fits

- **Status**: partly built (D768).
- **Rule**: every whole-number local and parameter has a range from literals, assignments and the conditions in
  force (every side of an `and` that holds, every side of an `or` that does not, as after `if amount > 100 or
  amount < 0 { return 1 }`); `count()`, `length()`, `%`, `minimum`, `maximum` and `clamp` bound their answers, and `shifted_right` (or
  `_shifted_right`, whose count must be below the width) by a count with a range bounds a receiver that is never negative
  by its range, and any unsigned receiver by the bits it keeps (from 0 to 2^(width - count) - 1, so
  `hashed._shifted_right(32)` of an `UnsignedLong` fits an `UnsignedInteger`, #594); loops widen counters and
  count passes; a total holds at most `passes` terms
  ([values_and_types.md](../spite_documentation/proofs.md#a-range-proves-arithmetic-fits)). A range is kept only
  within 2^62 either way, so the proof's own arithmetic on bounds never overflows; an 8-byte local a condition bounds
  on one side only keeps that side apart (`name|floor`, `name|ceiling`), read only by the next condition on it, which
  makes a range once both sides are within the limit (#594). A local declared `T?` gets the range its present value
  has: a condition read through its narrowing (`fallback held and held <= top`, `if not held or held > top { return 0 }`,
  or a comparison after `crash held`) bounds it, and a read narrowed later keeps that bound until it is assigned (#622).
  Past an `if` with no `else` whose block reaches its end,
  each local holds the join of what the block left and what the entry narrowed by the opposite of the condition
  leaves; a range joined with a kept side keeps the wider side. An assignment reads the value's range before it forgets
  the name, so `remainder = 0 - remainder` keeps a range.
- **Why it settles**: the proof is one walk over the function in order; an `if` joins its two ends once, a `while`
  proves its body once from ranges the counter argument gives (no iteration), and a kept side is read only by a
  condition, so nothing is revisited.
- **Buys**: an operation the ranges prove carries no overflow check.
- **Missing**: loop locals other than counters; an 8-byte counter has a ceiling only from its own loop's bound.
  `absolute` bounds its answer by its receiver's range, and a counter only stepped down by constants under `>` or
  `>=` keeps a floor and counts its passes like one stepped up (D1515).
- **Falls back**: the check stays and is listed by `--optimization-report`.
- **Lives in**: the proof `proofs/ranges`, a speed proof run after the acceptance proofs, over every function built from
  the source; it records its fact on each operation (`proves_no_ranges`, the unchecked arithmetic) for the lowering.
  An operation is lowered once wherever the tree holds it, so one the proof visits again (a value two places share)
  keeps only what every visit proves: it fits, its divisor is safe or it folds (to the same number) only when each
  visit says so, and its operands' ranges for the report are the widest any visit saw (`prove_a_visit_again`).
  No builder shares an operation today (#314 removed the last), so no program reaches a second visit and no test
  can; the rule stands so that a builder sharing one later cannot fold it wrongly.
- **Checked by**: tests/proven_ranges, tests/optimization_report, tests/counter_room, tests/down_counter_ranges,
  tests/leaving_or_proves_ranges, tests/named_bounds_prove_ranges, tests/long_comparisons_bound,
  tests/clamping_if_keeps_its_bound, tests/shifted_right_bounds_a_narrowing, tests/nullable_read_keeps_its_bound;
  conformance/signed_shift_may_not_fit.

### A range proves a decimal fits

- **Status**: built (#614).
- **Rule**: a `Float` or `Double` local gets a range only from a comparison that holds as written: a side of an `if`
  or `while` condition, a side of an `and` that holds, a `fallback` or `crash` condition (which holds past it), and
  the `else` of a negated test (`if not (scaled > top) { } else { }`). The range bounds the value's floor: from
  `scaled <= bound` the floor is at most the bound's floor, from `scaled >= bound` at least it, `<` and `>` count as
  `<=` and `>=`, and `==` both. A bound is a written decimal (a negative one too, which the builder writes as
  `-0.0 - 1000.0`), a named decimal nothing writes, another decimal local with a range, or a whole number with a range within 2^53 (exact in a `Double`); a range is kept within 2^62 either
  way like a whole number's, one side at a time until both are known (`name|floor`, `name|ceiling`). A decimal into a whole
  number is proven when that floor range fits the whole type, since the cast fits exactly when the value is
  above the type's smallest minus one and below its largest plus one (its whole part fits, D1892); a `Double` into a `Float` when the local has any range,
  since every value within 2^62 fits a `Float`. Rounding is not the proof's: the cast still drops the fraction toward
  zero and is still written on its own line (D2563).
- **Why NaN and the infinities cannot slip through**: every comparison with NaN is false, and `!=` is true. So a
  comparison that holds proves the value is not NaN, and a bound on both sides proves it finite. A comparison that
  does not hold proves nothing: past `if scaled > top or scaled < bottom { return 0 }` NaN reaches the next line, so
  the turned-around sides a whole number would get (`scaled <= top`, `scaled >= bottom`) are never recorded for a
  decimal, nor anything from `!=`. An infinity fails `<=` against a finite bound on its side, so a range from both
  sides holds only finite values; one side alone keeps no range.
- **Buys**: `if scaled <= top and scaled >= bottom { var whole: Integer = scaled }` is accepted with no run-time
  test, and into a `T?` the narrowing is present with no test, as a proven whole-number narrowing is.
- **Falls back**: refused as an unproven narrowing ("... or bound the value first with a condition ('if value >=
  smallest and value <= largest { }')"); arithmetic on decimals keeps no range, so `var half = scaled / 2.0` has
  none.
- **Lives in**: `proofs/ranges` (`narrow_a_decimal`, `decimal_range_of`, `decimal_constant_of`,
  `is_a_decimal_that_fits`); named decimals come from `high_intermediary_representation/attribute_uses.spite`
  (`is_a_written_decimal`); the lowering (`conversions.spite`) leaves out the
  test of a proven `to_whole` or `narrow_decimal`.
- **Checked by**: tests/bounded_decimal_narrowing; conformance/decimal_leaving_if_proves_nothing,
  conformance/decimal_declared_may_not_fit.

### An attribute nothing writes is read as its default

- **Status**: built (#395).
- **Rule**: an attribute no built function writes outside its default, whose default is one number literal,
  holds that number wherever it is read, so the proof `ranges` reads it as that number's range (a decimal's as the
  bound of [a decimal range](#a-range-proves-a-decimal-fits)): after
  `var _hundred = 100`, `floor.minimum(_hundred)` runs to at most 100, and `fallback amount < _thousand` bounds
  `amount` as `amount < 1000` does ([values_and_types.md](../spite_documentation/values_and_types.md#named-numbers)).
  What writes an attribute is what [untouched attributes](OPTIMIZATIONS.md#untouched-attributes-have-no-slot)
  counts: an assignment outside its default, a write through a shape its class fills, a struct handed to a foreign
  function; the slots the lowering writes (`_length`, `_buffer`, ...) and the classes of a fixed layout (`Buffer`,
  the scalars, `Spite.*`) count as written.
- **Buys**: a named bound proves arithmetic as its literal does, so the overflow check goes.
- **Missing**: a default that is not one literal (`var _bound = _hundred * 2`, a preset) keeps its type's range.
- **Falls back**: in a reload, an attribute the running program did not prove with the same number keeps its type's
  range ([A reload keeps only what the running program proved](#a-reload-keeps-only-what-the-running-program-proved)).
- **Lives in**: `high_intermediary_representation/attribute_uses.spite`, the one walk that decides which attributes
  nothing writes. The proof `ranges` runs it before it proves and records the numbers
  (`HighProgram.numbers_nothing_writes`); the pass `untouched_attributes` runs it again over what the high passes
  built since, and crashes if any of those attributes is written there.
- **Checked by**: tests/named_bounds_prove_ranges.

### The range of a register

- **Status**: built.
- **Rule**: on the low representation, after inlining, every register gets the bounds its writes prove, the union
  over all its writes when it has several: a constant its value; a comparison 0 to 1; a load of 8, 16 or 32 bits
  the range of that width; a `Float` operation or a conversion to `Float` 0 to 2^32 - 1 (its bits, with nothing
  above them); a copy and a pick (`select`) their sources' bounds; a sum, difference, product, quotient, shift,
  `bits_and`, `bits_or` or `bits_xor` of bounded operands the bounds of the result, when it fits its width; a
  remainder at most the divisor's size less one, with the dividend's sign; and a checked operation at most its
  width's range, since it halts otherwise. A register written from itself (a loop's counter, a running total)
  gets none. At the start of a block, a register written once (or a parameter never written) is bounded too by
  every test on the one way into it: the branches of the blocks before it, as long as each has one predecessor
  (stopping at a block it passed, [below](#every-loop-in-a-proof-settles-with-no-round-limit)), each test of the
  register against another register's bounds (signed: `<`, `<=`, `>`, `>=`,
  `==`; unsigned `<` and `<=` against a count never negative, from 0), and through a test of such an answer
  against zero (`crash` and `fallback` write that). A write of the register inside those blocks drops what the test
  proved. A write's bounds are worked out with what holds in the block it is in, so a number tested to be between
  0 and 65 535 and then taken apart gives parts that are never negative.
- **Buys**: arithmetic left unchecked ([OPTIMIZATIONS.md](OPTIMIZATIONS.md#arithmetic-whose-operands-bounds-prove-it-fits-is-not-checked)),
  tests answered while compiling, and divisions by powers of two that are shifts
  ([OPTIMIZATIONS.md](OPTIMIZATIONS.md#a-number-never-negative-divided-by-a-power-of-two-is-a-shift)).
- **Falls back**: a register with no bounds keeps every check and every test, and its divisions round toward zero
  with the sign correction.
- **Lives in**: the low proof `proofs/register_ranges`, recorded on each function (`LowFunction.register_ranges`)
  right before the passes `checked_ranges` and `power_divisions` in each cleaning; `power_divisions` clears it.
- **Checked by**: tests/proven_ranges, tests/half_precision, tests/divisions, tests/divisions_by_powers.

### A wider operand is written first

- **Status**: built.
- **Rule**: in arithmetic and bitwise functions, a right side with more bits (or a decimal beside a whole number)
  is refused, naming the turned-around form, unless it is a literal within the left type
  ([values_and_types.md](../spite_documentation/values_and_types.md#numeric-types-and-the-casting-rule)). A
  comparison is a call on its left side instead: its right side is fitted like an argument and refused with the
  assignment's words, or the sides are swapped with a `fixed:` line when the swapped form fits
  (`validators/high_intermediary_representation/swapped_comparison`,
  [functions_and_operators.md](../spite_documentation/functions_and_operators.md#a-comparison-is-a-call-on-its-left-side)).
- **Buys**: nothing is cut to fit.
- **Falls back**: refused, "'...' is added in Integer, since arithmetic takes the left side's type, and the right
  side is a Long, which would be cut to fit: write the Long first ...". A literal out of the left type's range gets
  the literal-fit error instead; inside a template's number copy the cut halts at run time.
- **Lives in**: `validators/high_intermediary_representation/cut_operand`, handed the fitted right side by
  `operators.spite` (`binary_value`, `judge_a_cut`); `calls.spite` hands the built call to
  `validators/high_intermediary_representation/wider_bitwise_operand`.
- **Checked by**: conformance/wider_right_operand, conformance/wider_bitwise_operand,
  conformance/library_wider_bitwise_operand,
  conformance/wider_decimal_right, conformance/wider_multiplication_order, conformance/wider_subtraction;
  tests/signedness_not_wider, tests/comparison_is_a_call_on_its_left_side, conformance/comparison_swapped_to_fit,
  conformance/comparison_that_cannot_swap, conformance/comparison_of_unsigned_long.

### Maths on constants is worked out while compiling

- **Status**: built (wider than the old rule).
- **Rule**: a maths member whose receiver and arguments are known is answered by the compiler, a not-a-number answer
  excepted ([standard_library.md](../spite_documentation/standard_library.md#maths)).
- **Buys**: no call at run time.
- **Falls back**: one call into the C library, or one instruction.
- **Lives in**: the passes `low_optimization_passes/compile_time_evaluation` and `constant_folding`; see
  `OPTIMIZATIONS.md`.
- **Checked by**: tests/maths_folding; conformance/maths_constant_assigned, conformance/maths_constant_called,
  conformance/maths_constant_on_value.

### A dictionary only read by literal keys is never made

- **Status**: built.
- **Rule**: a local made from a dictionary literal of literal keys and values, every later mention of which is
  `name[literal]` and never assigned, holds exactly those entries. A read of a key it holds is its value, still a
  `T?`; a read of a key it does not hold is known to be `null`, so `crash points["platinum"]` is the compile error a
  `crash` that folds false is, with the reason `the dictionary written out as 'points' holds no key 'platinum'`, in
  every build, `--repl` included.
- **Buys**: no dictionary, no hashing, when every read asks a key it holds.
- **Falls back**: the dictionary is made and read as written.
- **Lives in**: the proof `proofs/literal_dictionaries`, before `folded_crashes`, which records each such dictionary
  (`HighProgram.literal_dictionaries`) and marks each read of a key it lacks (`Call.missing_key`); the high pass
  `high_optimization_passes/folded_dictionaries` folds the ones with no such read.
- **Checked by**: tests/dictionary_folding; conformance/dictionary_literal_missing_key.

## Compile-time questions

### Conditions decided while compiling

- **Status**: partly built.
- **Rule**: an `if` on a Build field, a codegen value, a type test, a walk's `attribute.class` or name test, a class
  test the value's type answers, or a compile-time question (and `not`, `and`, `or`, `==`, `!=` over them) keeps
  only its taken branch; only what survives is compiled
  ([metaprogramming.md](../spite_documentation/metaprogramming.md)).
- **Buys**: generic code compiles only the branch its class takes.
- **Missing**: `function_waits` and `function_writes_parameter` are answered after every function is built, so both
  branches are built and checked (D673), and the high pass `answered_facts` then keeps only the taken one; a codegen number compared with a literal folds only when one side is a
  call. `x and $flag` and `x or $flag` fold whatever `x` is (in
  plain code a condition that folds is refused, D1746): one
  that only reads names, attributes and tests is left out (D1143), and one that calls something is run on its own,
  once, before the statement, and its answer dropped (D1513).
- **Falls back**: a run-time test of a constant, removed later by constant folding; both branches must compile.
- **Lives in**: the builder, `statements.spite` (`build_a_decided_if`), `operators.spite` (`condition_of`, `folded_logic`, `decided_comparison`), `questions.spite` (`reflection_question`): deciding a condition is choosing what to build, and
  the branch not taken is never built, so nothing is left for a proof to judge (D1110).
- **Checked by**: tests/codegen_member_fold, tests/walked_class_fold, tests/private_walk, tests/codegen_short_circuit,
  tests/codegen_kind_tests, tests/codegen_class_test, tests/build_settings, tests/folded_helpers,
  tests/folded_functions, tests/folded_argument_count, tests/decided_and_false, tests/decided_and_false_after_a_call,
  tests/a_class_test_on_a_number and its `_local`, `_attribute`, `_parameter` and `_switch` siblings (a number,
  held in place with no header, answers a class test from its type: `type_tests.spite`, `class_test_in_place`).

### A split class behaves as the class

- **Status**: partly built (D1846, spite_compiler#309).
- **Rule**: an attribute its constructor sets from a parameter before anything else, and that nothing else
  writes, holds for the whole life of an object the value the constructor was given, so every object made with a
  literal there holds that literal. A call whose receiver or argument can only be such objects, on every path the
  high pass `split_classes` follows (locals, parameters of functions whose every caller it sees, `this`, answers),
  may run a copy of the callee in which each read of the attribute through that parameter is the literal. A
  parameter written in the callee, or a function reached where the pass did not look (a function address, a call
  from code the compiler wrote), keeps the call as it is.
- **Buys**: a test of an attribute every object reaching a call holds at the same value, given to the
  constructor, costs nothing in the copy, which is what a `Boolean` codegen value bought.
- **Missing**: an object read back from a list, an attribute or a function value is not known, so its calls keep
  the test; the attribute keeps its slot.
- **Falls back**: the run-time test, the same answer, and so does a call past the evaluation's size budgets (64
  split copies in a program, a callee of at most 4 000 instructions), which are budgets, not round limits
  ([OPTIMIZATIONS.md](OPTIMIZATIONS.md#what-the-evaluation-while-compiling-stops-at)).
- **Lives in**: the high pass `high_optimization_passes/split_classes` (which values reach which calls) and
  `low_optimization_passes/compile_time_evaluation/partial_evaluation.spite` (`trusts_the_split`, the copies),
  embedded in an optimisation, since the facts are only worth proving for the copies it makes.
- **Checked by**: tests/decided_and_false, tests/decided_and_false_after_a_call, tests/split_by_a_constant
  (output only).

### Whether a function waits

- **Status**: built (D1134, D1253).
- **Rule**: waiting spreads from `sleep`, console, file and socket reads and joins, through calls, function values
  (to every function taken as a value with the same signature) and `type` dispatch, to a fixed point; letting go of
  a `Concurrent` waits; where it cannot tell, the answer is true
  ([metaprogramming.md](../spite_documentation/metaprogramming.md#walking-a-programs-structure),
  [concurrency.md](../spite_documentation/concurrency.md)).
- **Buys**: `function_waits` and `is_resumable` fold.
- **How**: a function that assigns a local again, assigns an attribute or clears a list, where what it replaces may
  hold a `Concurrent` (the handle itself, an object or a list holding one), lets one go, so it waits (D1134; the
  test of what holds one is `high_intermediary_representation/held_work.spite`, which the lowering's own study reads
  for every handle). A call through a function value the study
  cannot name reaches every function taken as a value anywhere in the program with as many parameters as the call
  passes: the first such call reads every body once.
  A local whose value may hold a `Concurrent` waits when it is let go at the end of its scope, unless the function
  hands it on: passes it as an argument, stores it in an attribute, names it again or returns it (D1253).
  The fixed point is reached from what changed (spite_compiler#737): a question about functions with no body to read
  (or left out) adds no fact and runs no pass; after the newly asked bodies are read, a body
  is read again only when the facts of a function it calls grew, and one last pass over every studied body confirms
  nothing grows (the old pass-until-nothing-changes loop stays as that check). Frame starts gather each body's writes
  and calls once. Before, one `program.sleep` loop in a function reaching the whole program (the compiler's own
  compile server) made every pass read every body again as waiting spread one call level a pass: `--check` of the
  compiler took 628 s instead of about 60 s.
- **Falls back**: refused when the answer would decide itself, "whether '...' can wait was answered ... before the
  functions that ask 'function_waits' were compiled ...".
- **Lives in**: the proof `proofs/compile_time_facts`, which answers every question asked while building and
  refuses an answer that would decide itself; the study it reads is `high_intermediary_representation/building/facts.spite`
  (`waits`, `waits_through`), which the builder also reads for the frame starts; a second study in `high_intermediary_representation/waits.spite`
  (embedded: the lowering's own, for what each call suspends).
- **Checked by**: tests/entry_function_waits, tests/reflection_objects; conformance/function_waits_paradox.

### How many arguments a function takes

- **Status**: built (D1442).
- **Rule**: `$T.argument_count("<pattern>")` and a walk's `phase.argument_count()` fold to a whole number; every
  function a pattern matches must take the same number, and a pattern matching none is an error
  ([metaprogramming.md](../spite_documentation/metaprogramming.md#walking-a-programs-structure)).
- **Buys**: generic code chooses its call by the count.
- **Falls back**: refused, "'...' has no function named '...', so 'argument_count' has nothing to count ...", or
  "... has no one answer: the functions of 'Painter' that fit it take different numbers of arguments ('update_each'
  1, 'render_each' 2), so ask 'phase.argument_count()' in a template over them, where each is walked on its own";
  asked of a walk that is not over functions, "'argument.argument_count()' is how many arguments the function a walk
  over functions stands for takes, so it is asked with no name in a template over functions, such as
  'run_phase_each(phase: Spite.FunctionDeclaration)'".
- **Lives in**: embedded, `questions.spite` (`counted_arguments`, `pattern_argument_count`), judged by
  `validators/high_intermediary_representation/function_question` and `walked_argument_count`.
- **Checked by**: tests/folded_argument_count, tests/system_phases, tests/streamed_rows; conformance/argument_count,
  conformance/argument_count_missing, conformance/passed_argument_count, conformance/argument_count_disagrees,
  conformance/argument_count_outside_walk.

### Whether a class fits a `Vector`

- **Status**: partly built.
- **Rule**: every attribute is a number, a Boolean, a text, an enum, a symbol, a singleton or a `T?` of those; no
  `drop()`; no function uses `this` as a value; not a generic template. `fits_vector()`, `is_fixed_size` and
  `any_attribute_fits_vector` fold, and an `Items<T>` stores its items inline exactly when a `Vector<T>` could be
  made ([collections.md](../spite_documentation/collections.md)).
- **Buys**: items inline, lent rather than counted.
- **Generic templates**: every generic class is made once per set of type arguments before anything asks, so no
  `fits_vector()` is ever asked of an unbound template and the old compiler's "not a generic template" test has
  nothing to refuse here.
- **Falls back**: refused for a `Vector<T>`, "'...' uses 'this' as a value, and an item of a Vector is borrowed ...";
  an `Items<T>` holds such items by reference.
- **Lives in**: the proof `proofs/vector_fit` refuses a `Vector` of a class that does not fit, judging every
  `Vector` the builder recorded making (`context.vector_sites`); the test itself, `constraints.spite`
  (`fits_a_vector`, with `uses_this_as_a_value`, and `is_kept_inline` for each attribute, which the proof asks
  too, so its refusal and the answer an `Items<T>` folds never disagree), is still asked while building by `reads.spite`
  and `fills.spite` (`is_fixed_size`), which choose the form of what they build from it.
- **Checked by**: tests/folded_checks, tests/folded_lends, tests/lent_list_elements,
  tests/reflection_objects; conformance/folded_crash.

### Whether a function writes a parameter

- **Status**: built.
- **Rule**: `function_writes_parameter(...)` and `.is_mutated` fold: a write is an attribute or item set, a call that
  writes, or passing it to a written parameter; storing it is not (Mortaro left it to performance, 2026-11-26: "you
  tell me whats best performance"): `_write_value` writes only `this`, a function keeps the slots it stores into
  `this` or a parameter (`stored`), a caller adds them to what the holding locals hold (`contents`, locals joined when
  one is named from or read out of another), and a write to something read out of a holder marks what it holds (`h:`
  slots, which count as the parameter); a value call in an observer nothing subscribes to never runs, so it writes
  nothing; reassigning, copying plain values out and writing a singleton are not; a call through a function-value
  parameter writes what it hands on only where the function a caller hands in writes that parameter
  (`written_through_values`, resolved at each call that hands a known function, and counted as written when asked
  without a call); where it cannot tell, true
  ([metaprogramming.md](../spite_documentation/metaprogramming.md#walking-a-programs-structure)).
- **Buys**: generic code skips a copy a callee never writes.
- **Falls back**: true for an unknown function value, a member template or a function with a `Spite.*` parameter.
- **Lives in**: the proof `proofs/compile_time_facts`, reading `building/facts.spite` (`writes`, `callee_writes`).
- **Checked by**: tests/parameter_writes, tests/parameter_write_rows, tests/run_time_kinds;
  conformance/parameter_write_question, conformance/snapshot_argument_writes.

### Whether a class keeps state

- **Status**: partly built.
- **Rule**: `$T.is_stateful` folds to "some function other than the constructor and `drop()` writes its own object
  or a singleton, or a singleton it binds keeps state"; where it cannot tell (a function it cannot build, such as a
  member template or one taking a `Spite.*` parameter), true
  ([metaprogramming.md](../spite_documentation/metaprogramming.md#walking-a-programs-structure)).
- **Buys**: generic code shares an object nothing changes.
- **How**: the study (`building/facts.spite`) gives every singleton a slot of its own (`s:<class>`), reached by
  naming the singleton, by an attribute or a local holding it, and through every call that writes one; a program
  class whose writers can all be built asks the proof whether one of them writes its object or any singleton
  (the fact `keeps_state`), with or without attributes of its own (D1135).
- **Missing**: it is a filled reflection value, not a folded constant, so an `if` on it builds both branches.
- **Falls back**: true when a bound singleton has attributes, when a function of a program class cannot be built,
  and for a library class with attributes.
- **Lives in**: the proof `proofs/compile_time_facts` answers the fact; `fills.spite` (`fill_the_state`,
  `every_writer_can_be_built`, `writes_its_object`) asks it.
- **Checked by**: tests/class_walk, tests/run_time_kinds, tests/reflection_objects, tests/stateful_singleton_writes.

### What a function reads and writes

- **Status**: built (spite_compiler#470).
- **Rule**: `.reads` and `.writes` of a function hold every attribute of a class of the program or its packages
  that its code reads or writes, on any object (`this`, a parameter, an attribute's object, a local, an answer),
  and the same of every function it reaches: calls on any object, a function value whose function is known at the
  call, a function it hands to a call as an argument (`items.each(describe)` reaches `describe`), constructors, and
  through a `type` every class that fills it (its getter or setter, or the attribute itself). A call that changes the object it is called on writes the attribute it was called on
  (`outfit.items.append(x)` writes `Outfit.items`). The standard library's own attributes are left out
  ([reflection.md](../spite_documentation/reflection.md#what-a-function-reads-and-writes)).
- **Buys**: a render's read set names what it reads of other objects (`character.health` through
  `character.describe()`), with nothing written in the program.
- **How**: the study (`building/facts.spite`, with `follows_attributes`) notes each attribute read or written as a
  slot `o:<class>.<attribute>` per function, and an answer is the union over every function the study saw it call,
  however deep. At each quiet point of the build the builder studies every function whose declaration carries
  `.reads` (`Wrappers.settle_the_reaches`, one study for all of them) and builds its lists only from the attributes
  found there, each guarded by a fact; when a list grows, the reflection is built again. Each list is filled by
  functions of its own on the list (`_reach_reads_<function>_<first>`, `_reach_written_<function>_<first>`), each
  for at most 32 of its attributes and rebuilt only when they change, so neither a class's fill nor any function the
  compiler writes for it grows with how far the functions reach. The proof answers every fact on the finished program
  and halts the compiler if an attribute it finds was not among those built.
- **Missing**: a call through a function value kept in an attribute, a list or a local the study cannot name is not
  followed (the builder's facts keep their own reach, D2634, not D2632's); the function that hands such a value
  on is followed only where it hands it to a call.
- **Falls back**: the facts answer on the finished program; a function the study cannot build reaches nothing.
- **Lives in**: `building/facts.spite` (`attribute_reach`, `program_attribute_reach`), `building/wrappers.spite`
  (`add_the_reach`, `settle_the_reaches`), the proof `proofs/compile_time_facts` (`check_the_candidates`).
- **Checked by**: tests/function_accesses, tests/run_time_accesses, tests/reads_through_other_classes.

### Who calls whom

- **Status**: built (spite_compiler#443).
- **Rule**: `.calls` of a function holds every function of the program or its packages that its own code calls
  directly, and `.called_by` every such function whose own code calls it: calls on any object, constructors, a
  function value whose function is known at the call, a function handed to a call as an argument, and through a
  `type` each class that fills it. A typed copy counts as the function as written, and the standard library's
  functions and those the compiler writes are left out
  ([reflection.md](../spite_documentation/reflection.md#who-calls-whom)).
- **How**: the study (`building/facts.spite`, with `follows_attributes`) lists each function's direct callees; a
  declaration's callees are those of the function and of its typed copies, and its callers every studied function
  listing it, each mapped to the written function (`Facts.written_slot_of`). At each quiet point the builder settles
  them (`Wrappers.settle_the_calls`) and fills each list from those found, each guarded by a fact, by a function of
  its own on the list (`_calls_calls_<function>`, `_calls_called_by_<function>`); the proof answers every fact on the
  finished program and halts the compiler if a callee or caller it finds was not among those built.
- **Falls back**: a listed declaration carries no lists of its own and halts when asked them.
- **Lives in**: `building/facts.spite` (`written_callees`, `written_callers`), `building/wrappers.spite`
  (`add_the_calls`, `settle_the_calls`), `proofs/compile_time_facts`.
- **Checked by**: tests/function_calls_and_callers.

### A quiet value changes nothing handed in and never halts

- **Status**: built.
- **Rule**: `HighIntermediaryRepresentation.QuietValues` answers whether a value can be left out without the program
  seeing it. A call is quiet only on an object proven new: one made in the value being asked (a making, `this` inside
  a constructor or the defaults it runs, a parameter handed a new object, a local declared from one); a call on
  anything handed in (`names.append(name)` on a parameter, a call on an attribute's object) is never quiet, since
  the caller sees what it changes. For the defaults the constructor replaces, an attribute of the new object counts
  as new too, since that pass keeps every default that reads one that stays. A conversion is quiet only when it
  cannot halt (`Conversion.never_halts`): a `proven` conversion of a value that may be missing halts when it is, a
  `present` read of an attribute halts when its back reference is gone, and a narrowing halts outside its range;
  `unread_fields` asks the same of the arguments it drops
  ([optimizations.md](../spite_documentation/optimizations.md#an-attribute-that-only-holds-an-item-of-its-holders-list-is-not-counted)).
- **Buys**: a default left out, an unread attribute's default never made, or an argument dropped never takes away
  a change to an object the program still holds, nor a halt.
- **Falls back**: not quiet; the default is made, the argument is passed.
- **Lives in**: `high_intermediary_representation/quiet_values.spite` (embedded), asked by `replaced_defaults` and
  `lent_attributes`; `unread_fields` asks `Conversion.never_halts` (`values/conversion.spite`) of its arguments.
- **Checked by**: tests/lent_default_keeps_a_call_on_what_it_is_handed, tests/default_kept_chain_calls_what_it_kept,
  tests/default_kept_writes_through_an_argument.

### A making that runs to its end on what it makes changes nothing

- **Status**: built.
- **Rule**: `HighIntermediaryRepresentation.Closed.Makings` runs a making while compiling, statement by statement,
  over what the making makes itself. A number, `null`, a text constant and each object it makes are known (an
  object's attributes as its defaults and functions write them; a text constant as the `String` and `Buffer` the
  lowering writes, its length and bytes, marked never to be written); a decimal and anything read through an object
  it did not make are not. It follows `if`s and loops by their conditions and calls into a function of an object it
  made or a text constant, the library's included. A compiler intrinsic (a library function with no body) is
  answered by `closed/intrinsics.spite` from what the lowering makes of it, `LowIntermediaryRepresentation.Lowering.Meanings`
  (the one `Arithmetic` a number intrinsic is, the `Load` or `Store` a buffer access is, a list's item size, the
  bounds a narrowing checks, the numbers a text constant holds), which the lowering itself emits from, worked out by
  `LowIntermediaryRepresentation.Numbers`, which the compile-time machine (`low_optimization_passes/machine.spite`)
  works its own instructions out with. So the run cannot disagree with the lowering or the machine: there is one
  statement of each meaning. A buffer's storage is a map of cells (`closed/bytes.spite`): a write replaces the cells it
  overlaps, a read answers a cell written at that place and size or the bytes of numbers written whole, anything else
  is unknown; `_resize_room` drops what lies past the new room, as a resize keeps the rest. A list's items sit at
  their index times `Meanings.item_size_of`, the size before the layout places objects inside the storage: the
  library's list code only scales its byte counts by that size (its capacity grows to the larger of twice itself and
  what is wanted, both counted in that size), so every positive size takes the same path. A taken `fallback`'s record
  (`Spite.Asserts.failed` with no stream) is no output, so it is passed over, and the trail a crash report prints loses
  that making's lines. It gives up at a condition it does not know, a write or call on anything it did not make, a
  write into a text constant, a `crash` or stop reached, a conversion that may halt, arithmetic outside the `Integer`
  and `Long` room it works in (a division only of known non-negative numbers), an intrinsic `Meanings` does not state
  (foreign calls, waits, the system, a function value's bits), a function value called, a class with a `drop()`, a
  singleton made with arguments, 100000 steps or 48 calls deep. A run that reaches its end wrote only objects it made,
  called nothing outside, and stopped, so leaving the making out changes nothing but its own work; the singletons it
  used first are handed back, in order, as the quiet rules hand them.
- **Buys**: a default the constructor replaces or nothing reads is left out even when its making loops, writes a
  dictionary or holds a `crash` it never reaches ([OPTIMIZATIONS.md](OPTIMIZATIONS.md#a-making-that-runs-to-its-end-on-what-it-makes-is-quiet)).
- **Falls back**: not quiet; the default is made.
- **Lives in**: `high_intermediary_representation/closed` (`makings.spite`, `intrinsics.spite`, `bytes.spite`, with
  `value.spite`, `object.spite` and `cell.spite`), reading `low_intermediary_representation/lowering/meanings.spite`
  and `low_intermediary_representation/numbers.spite`; asked by `quiet_values.spite` for the defaults `replaced_defaults` drops, when a making is not
  quiet by [the rules above](#a-quiet-value-changes-nothing-handed-in-and-never-halts).
- **Checked by**: tests/default_replaced_runs_on_what_it_makes, tests/default_replaced_runs_through_its_own_buffer,
  tests/default_kept_runs_into_a_crash.

### The one class a `type` admits

- **Status**: built (wider than the old rule).
- **Rule**: with the whole program known, an attribute read through a `type` is read at the offset every class that
  fills it shares, with no class test; off in interactive builds
  ([values_and_types.md](../spite_documentation/values_and_types.md#inline-types-and-duck-typing)).
- **Buys**: no class test on a read through a `type`.
- **Falls back**: a test of the class id, for a member some filler answers with a function, a shape call with
  arguments, or an offset another union takes.
- **Lives in**: embedded, the high pass `high_optimization_passes/untouched_attributes` (`optimized`), and the lowering (`lower_shape_call`).
- **Checked by**: none aimed at it (tests/class_through_shape and tests/unions read through a `type`).

### A condition known while compiling is an error

- **Status**: built (D1746).
- **Rule**: outside a generic class, a walk and a copy made for what a call hands (a `Class` or `type` argument, a
  known function; spite_compiler#849), an `if` or `while` whose condition the builder decides while compiling, and a `fallback` that folds false, are refused: the condition is always true or always false, so writing
  it tells a reader nothing. A condition that reads a `Build` field is kept, since the field is set from the command
  line and choosing the branch is its purpose; the literal `while true` is refused like any other (a loop states
  the condition it runs under). A
  bare name is judged by the narrowing errors instead ("already narrowed", a plain value). A `fallback` or `crash`
  that folds true is "Proving what is proven is an error"; a `crash` that folds false is the next section
  ([failure.md](../spite_documentation/failure.md#nothing-fails-silently)).
- **Buys**: no dead branch in the source.
- **Falls back**: refused, "'if 2 > 1' is decided while compiling and is always true here, so it tells a reader
  nothing: remove the 'if' and keep the code it runs".
- **Lives in**: `statements.spite` (`note_a_decided_condition`, from `build_if`, `build_while` and `build_assert`),
  judged by `proofs/proven_checks`; `reads.spite` counts each `Build` read it folds (`folded_build_read`).
- **Checked by**: conformance/decided_if_true, conformance/decided_if_false, conformance/decided_while,
  conformance/decided_assert_false; tests/decided_conditions_kept, tests/class_or_type_copies_keep_both_tests.

### A `crash` that folds false is a compile error

- **Status**: built.
- **Rule**: a `fallback` or a `crash` that asks only what is decided while compiling folds; a `crash` that folds false is
  refused when the program would stop there every time the function runs and the program reaches the function, naming
  the instance and each side of an `and`; a `fallback` that folds false answers its default and the rest of its block is
  not compiled, and so is the rest of a block after a `crash` that folds false
  ([metaprogramming.md](../spite_documentation/metaprogramming.md)).
- **Decided**: a `Build` field, a `Fact`, a Boolean constant, a comparison of two written numbers, and every answer of
  the next section. The condition of an `if` on such a value decides which branch counts.
- **Not refused**: a `crash` in a branch that never runs; one under an `if`, a `while` or a `switch` case not decided while compiling, or after a `return`, a
  `fallback` or a `crash` under one, since the function can run without reaching it, and it stays a `crash` that halts at run time; one in a function the
  program does not reach, in every build. The refusal is this proof's and never the builder's, so a function built only
  because an inspectable build keeps it (`CommandLine.Inspection`), or called only from a branch a late fact drops, is not refused.
- **Reach**: `proofs/folded_crashes/reach.spite`, walked only once a `crash` is found, so a program with none pays nothing:
  from the entries, what tree shaking protects and the constructors of singletons, through `HighOptimizationPasses.References`, without the branch a decided
  condition drops. A function value in a reflection table's fill is not followed, so a function only `call_function()` runs
  is not refused and halts at run time naming its `crash`.
- **Buys**: a generic class that cannot work for a class is refused for it, and a broken shape of the program stops the
  build.
- **Falls back**: refused, "'crash ...' always halts in ...: its condition is decided while compiling and is false
  ...".
- **Lives in**: the proof `proofs/folded_crashes`, run once the facts are answered; `crashes.spite` (`build_crash`)
  stops compiling the block after a `crash` it folded.
- **Checked by**: conformance/folded_crash, conformance/folded_build_crash, conformance/folded_crash_and_side,
  conformance/empty_walk_crash, conformance/snapshot_argument_writes, conformance/folded_crash_numbers,
  conformance/folded_crash_after_a_decided_if; tests/folded_crash_uncalled, tests/folded_checks, tests/folded_crash_not_decided.

### A walk over known classes is decided while compiling

- **Status**: built, for what `building/folded/constants.spite` answers.
- **Rule**: a class named in the code (a folder's class included), `$T`, `class`, the parameter of a walk over classes,
  and a `var` or a parameter given one of these and never assigned again are constants, and so are their `name`,
  `name_with_outer_classes`, `outer_class` (when there is one), `nested_classes`, `functions` and a class's `attributes` (when its fill lists them: not for `String`, a scalar, a list or a dictionary), `Spite.Class.instances` (the
  program's classes, which no code can add to or take from while it runs), a list literal that only names classes; `count()`, `is_empty()`, `map_names()`,
  `contains`, `count_name_starts_with` and `count_name_ends_with` of a constant list; `first()`, `last()`, `[n]` written as a
  whole number and `["Name"]` of a constant list of classes, which are the item (`first()`, `last()` and a name
  a constant `T?` holding it, proven present, so a `crash` on a local holding one is removed as proven, as after
  `Phase.values.find_by_name('update')`), or run time when there is none; `starts_with`, `ends_with`,
  `contains`, `split` and `length()` of a constant text; and `==`, `!=`, the orders, `and`, `or` and `not` over them.
  Each answers what the object made at run time would answer, from the same names (`DescribedNames`, `FolderMap.nested_classes_of`).
- **Walks**: `each` over a constant list of classes with a walker of the class is one call per item, of a copy
  of the walker that knows it: the copy binds the class as `Theme.nested_classes.each(...)` does (`walked_class_keys`),
  so inside it the class is a type, makes its objects and narrows `value.class == part`. A call of a function, of this class or of another object, handed a class
  constant is a copy for that value (a class alone binds it the same way, `_over_<Class>`), and inside any walk copy so is
  a call handed any constant, however deep (#601: a copy is made once per function and constant, and constants are
  only read from the program, so there are finitely many). A
  function that takes a class is never built on its own as an uncalled function (`is_a_walked_member`).
- **A list stays known only while nothing can write to it**: a local or parameter holding a known list is known only when each
  mention in the function is a read (`stays_as_it_was`) or an argument of a function that only reads it. Anything else is
  built as it was written, at run time, undecided.
- **Buys**: a walk whose every check folds costs nothing at run time: no reflection object is made for it, and a `crash` that
  holds is not written. A walk over `Spite.Class.instances` that checks the program's layout refuses the build, as the compiler's own `folder_layout` does (`tests/compiler_folder_layout_broken`).
- **Falls back**: what does not fold (an attribute's list, a call on another object handed no class, a filter over a constant list, a text with holes, an index that is not written as a number or a name, or names no item) is run time, so
  a `crash` under it is not decided.
- **Lives in**: `building/folded/constants.spite`, `building/folded/known_copies.spite`, asked first by `Values.value_of`.
- **Checked by**: tests/reflection_names_fold, tests/attribute_list_folds, tests/reflection_list_first_folds, tests/reflection_list_last_folds,
  tests/reflection_list_index_folds, tests/reflection_list_name_folds, tests/namespace_walk_decided, tests/known_list_walk, tests/class_name_is_short; conformance/reflection_name_crash, conformance/known_list_walk_crash, conformance/walk_name_crash,
  tests/registry_finds_components, tests/namespace_argument_folds,
  conformance/reflection_count_crash, conformance/reflection_names_contains_crash, conformance/namespace_walk_crash,
  conformance/namespace_walk_helper_crash.

### Tree shaking: what `main` can reach

- **Status**: partly built.
- **Rule**: only what the entry reaches is kept, transitively: a function called, a member a dispatch may call, a
  function taken as a value ([compiler.md](../spite_documentation/compiler.md)).
- **Buys**: a program carries none of what it does not use.
- **Missing**: reach is decided only while the high representation is built: a function whose only callers were
  inlined, or that sits in a branch folded later, is still written; a function nobody calls is never built, so it
  is not type-checked; an inspectable build keeping everything.
- **Falls back**: keeps too much, never too little.
- **Lives in**: `builder.spite` (`build`), `building/context.spite` (`need`).
- **Checked by**: tests/folded_helpers, tests/folded_crash_uncalled, tests/unreached_function_reads, tests/hello.

### What a class object holds is known while compiling

- **Status**: built (spite_compiler#54), for the attributes a class object's fill gives a constant.
- **Rule**: a class object (`Spite.Class`, `Spite.Enum`, `Spite.Union`, `Spite.Type`) is made
  once, by the fill the compiler writes for it, which runs the reflection class's defaults and then its constructor
  on the new object. An attribute of the reflection class that its constructor writes once, at the top of its body,
  from a parameter it never assigns, and that no other function of the program writes (its defaults aside, which run
  before the constructor) nor any `type` member of its name can reach, holds for the object's whole life what the
  fill handed that parameter. Where that is a whole number, a decimal, a text, `null` or another class object, it is
  known while compiling. The facts are proven from the built program at each compile, never taken from the library
  ([reflection.md](../spite_documentation/reflection.md#the-spite-classes)).
- **Buys**: a call of a function that only answers such an attribute (`get_name`, `get_is_singleton`, `to_string`,
  `fits_vector`), on a class object written in the code, on another such answer (`Monster.outer_class.name`) or on a
  local given one and never assigned again, is the attribute's value, with no test of the object's slot and no fill
  (`high_optimization_passes/class_object_reads`).
- **Keeps the order**: a class object is let go at exit, and a `drop()` that reads one after that halts with D1256's
  words, which depends on when the object was first made. So a class object that a function a `drop()` can reach
  names (through calls, `type` members of the same name, and, once such a function calls a function value, every
  function the program takes as a value), one the fill of such an object names, and one whose fill names such an
  object, is never folded anywhere, so each is made when it was and halts the same way; a `drop()` that reaches
  a `.class` of a value folds nothing. The program's output never changes.
- **Falls back**: an attribute that is a list or a dictionary, one the fill works out from a late answer
  (`is_stateful` of a program class), a class object read from a list, an attribute that is not
  [only given by its defaults](#an-attribute-only-its-defaults-give-a-class-object-holds-it) or a parameter of a
  function that is not a copy for one class, and any build
  that keeps everything (`CommandLine.Inspection`) read the object at run time, as before.
- **Lives in**: the proof `proofs/steady_class_objects`, registered among the high passes right before
  `class_object_reads` (`HighProgram.steady_class_object_values`).
- **Checked by**: tests/class_object_reads_fold, tests/class_object_read_in_a_drop_at_exit, tests/reflection_names_fold,
  tests/enum_reflection (output only).

### An attribute only its defaults give a class object holds it

- **Status**: built (spite_compiler#54).
- **Rule**: an attribute whose every write in the built program is in a defaults function of its class, at the top of
  its body, writing one class object named in the code (the same in each defaults function the class has), holds that
  object whenever an object of the class is read, as long as nothing before the write in the defaults can reach the
  object being made: for a class with many objects, no value before it reads `this`; for a singleton or the entry,
  which another function can reach while it is made, no value before it reads `this` or calls anything. It falls when
  a `type` member shares the attribute's name, or when an object of the class is made without its defaults.
- **Buys**: a read of what a class object holds through such an attribute, on a local or `this`, is the constant
  `class_object_reads` gives that class object (`keeper.held.name` is `"Monster"`).
- **Falls back**: any other write (a constructor, a reflection writer, a write in a branch), and a read through a
  call, read the attribute at run time.
- **Lives in**: `high_optimization_passes/class_object_reads/steady_attributes.spite`.
- **Checked by**: tests/class_object_read_through_an_attribute.

### A class object is filled only where it is read

- **Status**: built (spite_compiler#54).
- **Rule**: a fill runs only from a read of its class object's slot, and the only values that read one are a class
  object written in a function and a `.class` of a value, which reads the object of each class it may answer. A fill
  that no function but the fills reaches through those, transitively through the fills that are reached, never runs.
- **Buys**: such a fill is not compiled, nor what only it called (`high_optimization_passes/unread_fills`).
- **Falls back**: a fill reached from a function that is dropped later stays; builds that keep everything
  (`CommandLine.Inspection`) keep every fill.
- **Lives in**: `high_optimization_passes/unread_fills`.
- **Checked by**: tests/unread_fills_are_left_out, tests/class_object_reads_fold, tests/enum_reflection.

### A fill makes nothing but its objects

- **Status**: built (spite_compiler#620).
- **Rule**: a fill is written by the compiler's reflection writer, and its statements are a making of a reflection
  object, a list, a dictionary, a `File` or a `Directory` kept in a local, an `append` or `set_at` into such a local,
  and the constructor of its own class object. Making those and filling them does nothing but allocate and read the
  class objects named in them. So a local of a fill that nothing reads but its own `append`s and `set_at`s (the
  collection of a reflection field that `unread_fields` took out of the constructor) can go with them, and with it
  every class object only it named.
- **Buys**: the fill does not make the parts nothing reads, and the fills only they reached are not compiled
  (`high_optimization_passes/unread_fills/unread_parts.spite`, before the reached fills are found).
- **Falls back**: a local read anywhere else, inside an `if` included, stays with everything that fills it.
- **Lives in**: `high_optimization_passes/unread_fills/unread_parts.spite`.
- **Checked by**: tests/unread_fills_are_left_out, tests/static_class_objects.

### A class object is static data where no drop() at exit can see it

- **Status**: built (spite_compiler#620).
- **Rule**: a fill only makes objects and stores them into its own class object; it reads what no other fill writes,
  and no fill reads what another class object holds. So the fills can run in any order, once each, before the entry
  runs and before any other thread starts, with every class object at an address fixed in the executable, and each
  read of a class object is that address. The one thing the order changes is the order things are let go at exit, which
  only a `drop()` run at exit can see: a class object such a `drop()` can reach (`objects_seen_at_exit`, which counts a
  fill that names one as reaching it too) keeps its fill on first read, and when a `drop()` asks the class of a value,
  every class object does.
- **Buys**: no test, claim or wait at a read, no fill nesting inside another, and no allocation of the object itself
  (`high_optimization_passes/static_class_objects`, `low_intermediary_representation/lowering/static_class_objects.spite`).
- **Falls back**: builds that keep everything (`CommandLine.Inspection`) fill on first read.
- **Lives in**: `high_optimization_passes/static_class_objects`.
- **Checked by**: tests/static_class_objects, tests/class_object_read_in_a_drop_at_exit, tests/threaded_class_objects.

### A reflection field's write that goes keeps what its value does

- **Status**: built.
- **Rule**: a write to a field of a reflection class that no built function reads goes with the field, and its object
  and its value are each kept as an evaluation unless they are quiet: a literal, a local, `this`, a read of something
  quiet, a conversion of something quiet, or a making with no arguments whose defaults and
  constructor `HighIntermediaryRepresentation.QuietValues` proves quiet. A call is never quiet here, since it may
  change the object it is called on, nor a making with arguments, since its constructor may change what it is handed ([reflection.md](../spite_documentation/reflection.md#what-the-compiler-leaves-out)).
- **Buys**: the field's slot and its write go without changing what the program prints or changes; the evaluation
  lets go of what it answered, so nothing made leaks.
- **Falls back**: keeps the evaluation, never drops one that could do something.
- **Lives in**: `high_optimization_passes/unread_fields` (embedded).
- **Checked by**: tests/unread_reflection_field_keeps_its_effects.

## Memory

### Objects that never leave their function live in the frame

- **Status**: partly built (D801, D953).
- **Rule**: a fresh object of a class that holds only numbers, Booleans, enums and singletons, that never leaves its
  function, lives in registers or the frame; a constructor-made local whose class holds text or lists too
  ([memory.md](../spite_documentation/memory.md)). Comparing it with `==` or `!=` does not make it leave: its room
  in the frame is an address no other object has while it lives, so the comparison answers as it would on the heap,
  and an object compared is placed only in the frame, never in registers, where it would have no address.
- **Buys**: no allocation, no count.
- **Missing**: the fresh result of a function that is not inlined goes to the heap; an object whose class lets go
  of attributes is placed only in registers, never in the frame, but a `Buffer`, which is placed in the frame and
  lets go of its own bytes; `.memory.section` answering `'stack'`.
- **Falls back**: a heap object.
- **Lives in**: the low proof `proofs/objects_in_the_frame`, run on the low representation after inlining and
  compile-time evaluation (and again after the late inlining, on the functions it changed): it follows each object
  a function makes through its copies, loads, stores, calls and returns, asks whether each callee keeps what it is
  handed (`kept_parameters.spite`: an address made from the parameter and stored only into the parameter, as a
  `Buffer` points at the room inside it, keeps nothing) and reads the class's free function, and records on the
  function how each object that never leaves it is placed (`LowFunction.placed_objects`: in shared registers, in
  registers of its own, in the frame, or, for a `Buffer`, in the frame marked as living inside another value) with
  the fields it has, and whether anything reads an object's count: a load of its count in the function, or a callee
  that loads it (or reads through an address made from it, or copies its bytes). It runs once more right after the
  first cleaning, for an object stored only into one placed then. The pass `low_optimization_passes/object_placement`
  right after it only writes what was recorded, and an object in the frame whose count nothing reads gets no count.
- **Checked by**: tests/generic_vectors, tests/written_codegen_in_frame, tests/owned_objects (output only),
  tests/compared_object_in_the_frame (counts with `--debug-memory`).

### A short text that never leaves its function lives in the frame

- **Status**: partly built (D1990).
- **Rule**: a text a function makes that never leaves it, reached only through its own address, the addresses
  added to it (its `Buffer`, the bytes inside) and the `Buffer` read from its slot, each only read, written
  through, compared, copied from or handed to a call that keeps nothing of it, lives in the frame when its bytes fit
  the room inside it; no function of the program keeps a text's `Buffer`
  ([standard_library.md](../spite_documentation/standard_library.md)).
- **Buys**: no allocation for a short text that only lives in its function.
- **Missing**: a short text held inside a 16-byte `String` value wherever it goes (stored, answered, passed to a
  call that keeps it), spite_compiler#394.
- **Falls back**: a heap text, made in one block; a join longer than the room is made on the heap even in a
  function where its text never leaves.
- **Lives in**: the low proof `proofs/objects_in_the_frame` (`study.spite`, the derived addresses and the
  frees by class; `kept_parameters.spite`, whether any function keeps what it reads from a text's `_buffer`,
  asked once per program), and the pass `low_optimization_passes/object_placement`, which writes the room and the
  test of the length; `_free_String` (`low_intermediary_representation/lowering/freeing.spite`) leaves a text
  marked as living in the frame where it is.
- **Checked by**: tests/short_text_allocations (counts with `program.live_allocations()`, at the 15/16 and the
  47/48 byte edges), tests/short_text_boundaries (a stored, answered, foreign and handed-out text, output only),
  tests/short_text.

### A default replaced before any read is not made

- **Status**: built.
- **Rule**: an attribute of a local just made, assigned in the straight statements after the making before any
  statement reads the local, and not read by its constructor, is never read with its default: until the local is
  read nothing else holds the object. A quiet default no staying default reads is left out of the making
  ([OPTIMIZATIONS.md](OPTIMIZATIONS.md#a-default-replaced-right-after-its-making-is-never-made)).
- **Buys**: the default's allocation, count and free.
- **Falls back**: the making runs every default; a branch, a loop, a `return` or a read of the local before the
  assignment keeps it.
- **Lives in**: embedded in the pass `high_optimization_passes/replaced_defaults` (`writes_after_making.spite`
  finds the writes, the pass trims the defaults), read by the lowering through `MakeObject.trimmed_defaults_key`.
- **Checked by**: tests/default_replaced_after_making (counts with `--debug-memory`),
  tests/jsx_nested_tags_set_children (counts with `--debug-memory`).

### A text is written only while nothing else holds it

- **Status**: built, embedded in the pass `high_optimization_passes/constant_texts` (D2120).
- **Rule**: every write into a text (into its length, its `Buffer` or the bytes, by any function, through `this`,
  a parameter or a local) writes a text one local of one function holds: the local starts from a text nothing else
  holds (made there, a join, a literal, or the answer of a function that answers only such texts), and until the
  statement of its last write nothing hands it on (stores, answers or passes it to a call that keeps or writes it).
  A text appended to in place after `_ready_to_grow` counts as held once, since that call copies it otherwise. What
  a function does with its `this` and its parameters (keeps them, writes them) is summarised per function and
  followed through every call until nothing changes. A text's `Buffer` is never kept: it is only read where it is,
  handed to a call that keeps nothing of it, or named by a local that does the same. A function that writes a text
  it is handed is never taken as a value or called through a shape. When anything breaks the rule the whole program
  keeps every text as today.
- **Buys**: [a text literal made once in the program's data](OPTIMIZATIONS.md#a-text-literal-is-made-once-in-the-programs-data)
  and [a text split only to search it](OPTIMIZATIONS.md#a-text-split-only-to-search-it-is-scanned-in-place): a text
  nothing writes keeps its bytes for the whole run.
- **Falls back**: every literal is made on each evaluation and every split is made, as before. A literal that starts
  a local the function writes into is made on each evaluation in a program where the rule holds.
- **Lives in**: `high_optimization_passes/constant_texts/written_texts.spite`, embedded.
- **Checked by**: tests/constant_texts (counts with `--debug-memory`, and literals appended to and kept). Since
  D4090 no public function of `String` writes into a text, so only the library and a program reopening `String`
  write one in place; text a program builds (`text = "{text}!"`) is [appended in place](OPTIMIZATIONS.md#text-appended-to-itself-grows-in-place).

### A text that only ever holds constant texts is compared by its address

- **Status**: built, registered last among the high passes, on the final representation (D2707, confirmed by Mortaro).
- **Rule**: every text and every collection has a place: a name or a parameter of a function, a function's answer,
  an attribute of a class, or the items of the lists and dictionaries of a place. A text flows from where it is made
  to the place it is given (a name assigned, a parameter passed, an answer returned, an attribute written, an item
  appended, inserted or set, a dictionary value set); lists and dictionaries are joined as in [a list used only as
  a set](#a-list-used-only-as-a-set), so every name for one list shares its items. A place is tainted when a text
  that is not a literal living in the data can reach it: a join, a slice, a `String()`, the answer of a call the
  proof does not follow, a conversion out of a union, the `this` of `String`, a text read through a shape or a
  function value. A list or a dictionary handed to code the proof does not follow (a function it does not walk, a
  foreign call, a function value, a shape, a conversion into a union) taints its items. The parameters and answers
  of a function taken as a value, of a shape's filler, of the entry, of `String` and `Buffer`, and of every function
  no call of the program reaches (the code that calls it is the compiler's) are tainted, and so is a parameter a
  call leaves out. Taint goes along the flows and from a list to its items until nothing changes. A call of the
  library's `String.equals` whose receiver and argument are in places no taint reaches compares two literals of the
  data. Handing a text to code is not a taint: a text is never written once it lives in the data. The compile-time
  evaluation reads a literal as a copy that keeps the literal's count; it compares two copies of one literal as the
  same object, gives up on comparing a copy whose words changed, and writes a copy it answers as the literal's
  address, so a folded call keeps the identity too.
- **Buys**: [a text that only ever holds constant texts is compared by its
  address](OPTIMIZATIONS.md#a-text-that-only-ever-holds-constant-texts-is-compared-by-its-address)
  (`Call.compares_constant_texts`).
- **Falls back**: the call to `String.equals`, as before; so does every marked call of a program whose texts are not
  held whole, which the lowering checks.
- **Lives in**: `proofs/constant_text_holders` (`places.spite`, the places, the flows and the taint;
  `proof.spite`, the walk), registered through `HighOptimizationPasses.Proving`.
- **Checked by**: tests/texts_compared_by_address (literals through a list, a parameter, an attribute and a
  dictionary compare the same, and a join and a slice equal to a literal still compare equal).

### A dictionary whose keys only ever hold constant texts hashes their addresses

- **Status**: built, in the proof [a text that only ever holds constant texts is compared by its
  address](#a-text-that-only-ever-holds-constant-texts-is-compared-by-its-address) (D2709, to confirm).
- **Rule**: a dictionary's place has a place for its keys beside the one for its values; joined dictionaries join
  their keys, and a tainted dictionary taints its keys. The key handed to `get_at`, `set_at`, `contains` and
  `remove_at` flows into the keys; `keys()` answers a list whose items are those keys; `copy()` and `deep_copy()`
  share them. A dictionary class (one copy of `Dictionary` the program builds) hashes by address when every call of
  those functions on any of its dictionaries, from outside the class, is on a place whose keys no taint reaches,
  its key type is `String`, and no function of the class is taken as a value or fills a shape. Calls the class makes
  on itself are not counted: they hand on keys its callers handed it.
- **Buys**: [a dictionary whose keys only ever hold constant texts hashes their
  addresses](OPTIMIZATIONS.md#a-dictionary-whose-keys-only-ever-hold-constant-texts-hashes-their-addresses)
  (`Call.hashes_constant_texts` on the class's `_text_hash` call, `Call.compares_constant_keys` on its `_same_text`
  call).
- **Falls back**: the class hashes and compares bytes, as before; so does a program whose texts are not held whole.
- **Lives in**: `proofs/constant_text_holders` (`mark_the_dictionaries`), lowered in `lowering/calls.spite`.
- **Checked by**: tests/texts_compared_by_address (a dictionary of literal keys answers, orders and prints as
  before, and its class's `_tag_of` hashes no bytes; a dictionary of the same shape given a joined key keeps hashing
  bytes).

### A data constant is never counted

- **Status**: built, embedded in the pass `low_optimization_passes/uncounted_constants` (D2200, to confirm).
- **Rule**: a register holds a data constant when every write of it is the address of a text literal laid out in the
  program's data or of a static object, a `0`, a copy or a pick (`if`-select, a join of edges) of registers that
  hold one, or the answer of a function every `return` of which answers one; a parameter never does. Inside one
  block, a register the block has set to such an address (or copied from one) holds it until it is written again,
  even when other paths give the register something else: the count taken where an `if` gives a name a literal is
  left out there. Such an object
  is never freed and nothing writes it in place: a literal lives in the data only where [a text is written only while
  nothing else holds it](#a-text-is-written-only-while-nothing-else-holds-it), a write into one takes its copy as
  before, and a test for being held once (`_ready_to_grow`) sees a count far from one. Which functions answer only
  constants is worked out over the whole program until nothing changes; none is under `--hot-reload`, where a
  function can be replaced.
- **Buys**: [a data constant is never counted](OPTIMIZATIONS.md#a-data-constant-is-never-counted): no retain and no
  release on such a register, so no locked count update on a constant, the count words every thread would share.
- **Falls back**: a register written once by anything else (a load, a parameter, an unknown call) is counted as
  before, even when it holds a constant at run time; a holder that lets go of a constant it was handed uncounted
  (a list, or the release of a name a constant reached on one path) takes its count down by one. A constant starts at 2^60, so no run takes one to zero (a billion such lettings go a
  second would take 36 years).
- **Lives in**: `low_optimization_passes/uncounted_constants` (`constant_registers.spite`, the registers of one
  function; `constant_answers.spite`, the functions that answer only constants), embedded.
- **Checked by**: tests/data_constants_are_never_counted (counts with `--debug-memory`, texts let go by their list
  and read again), tests/data_constants_are_never_counted_in_the_low_ir (no count update on a constant register).

### Labels nothing writes that hold the same text are one

- **Status**: built, embedded in the generator (`generators/windows_x64/portable_executable.spite`, D4120 to D4124, to confirm).
- **Rule**: two labels of the program's data may share one offset when both go to the read-only section (the labels
  the lowering marks constant), neither has an address filled into it (`pointer_labels`), and their bytes read as the
  same text. Nothing writes such a label (a write would be an access violation, never a changed constant), nothing
  compares two of them by address, and the generator lays out the place and call tables after the code is written,
  so a reader of either label reads the same bytes through either address. The place and call tables hold each
  distinct text once by construction: an entry says where its text is, and the crash report follows it.
- **Buys**: [each text a crash report reads is written once](OPTIMIZATIONS.md#each-text-a-crash-report-reads-is-written-once):
  the compiler's own `.rdata` went from 313.7 MB to 44.6 MB.
- **Falls back**: a label whose bytes are not a text (a decimal, the cycle table), one an address is filled into, and
  every label of a hot-reload build keep their own offset.
- **Lives in**: `generators/windows_x64/portable_executable.spite` (`shared_text_of`), the tables in
  `generators/windows_x64/places.spite`, `place_entries.spite` and `shared_texts.spite`, embedded; the Linux target's
  copies in `generators/linux_x64/` (`executable_and_linkable_format.spite`, `places.spite`, `place_entries.spite`,
  `shared_texts.spite`).
- **Checked by**: tests/each_crash_text_is_written_once (the read-only section of its own executable holds an inlined
  function's overflow words once), and every crash and frame report of the suite (tests/crash_reports_frames and the
  hot-reload crash tests) for the tables.

### An interpolation compared in place answers what its text answers

- **Status**: built, embedded in the pass `high_optimization_passes/constant_texts` (D2125, to confirm).
- **Rule**: an interpolation handed straight to the library's `String.equals`, `contains`, `starts_with` or the
  compiler's `_holds_piece` is equal to a run of the other text exactly when each piece, in order, matches where the
  last one ended: a text piece byte for byte, an `Integer` or `Long` hole as the digits its `to_string()` writes
  (a `-` below 0, the digits from the last). The holes are worked out in the order the join works them out, and the
  join reads its text holes' bytes only after the last hole, as the comparison does, so no call runs between a hole
  and its reading that the join did not have too. A join on the left of `==` is compared in place only when the
  right side is a local, `this` or a literal, which nothing a hole calls can change. The written pieces are
  literals living in the program's data, so the rule runs only where [a text is written only while nothing else
  holds it](#a-text-is-written-only-while-nothing-else-holds-it).
- **Buys**: [an interpolation only compared is compared in
  place](OPTIMIZATIONS.md#an-interpolation-only-compared-is-compared-in-place): no text is made for it.
- **Falls back**: the interpolation is made and compared, as before.
- **Lives in**: `high_optimization_passes/constant_texts/compared_joins.spite`, embedded; the comparisons are
  written by `piece_forms.spite`.
- **Checked by**: tests/compared_joins (matches, mismatches, empty pieces, negative, zero and `Long` holes, the
  order of holes that call, and the counts with `--debug-memory`).

### Local and variadic lists in the frame

- **Status**: partly built (D991).
- **Rule**: a local list made by a literal or `List<T>()` and filled at its own level, then only read, lives in the
  frame; a variadic list its callee only reads lives in the caller's frame
  ([functions_and_operators.md](../spite_documentation/functions_and_operators.md)).
- **Buys**: no allocation.
- **Missing**: variadic lists; lists of objects or texts; reads other than `count()` and `[]`; constant data.
- **Falls back**: a heap list.
- **Lives in**: the speed proof `proofs/lists_in_the_frame`, run on the high representation after the acceptance
  proofs, which records on the list's declaration (and on a name that only holds it) how many items it holds
  (`Declare.frame_items`); the lowering lays out what was recorded. A name declared twice in one function is never
  placed in the frame.
- **Checked by**: tests/frame_lists, tests/frame_lists_of_decimals, tests/variadic_answers_in_frame,
  tests/text_building (output only).

### A list its callee only walks is never made

- **Status**: built for literal lists of at most 8 items (spite_compiler#486).
- **Rule**: a list made, filled with plain values and read only by one call, whose callee's whole body is
  `parameter.each(walker)` with a walker of the callee's own class, is the callee's copy taking the items, each walk
  one call per item in order ([OPTIMIZATIONS.md](OPTIMIZATIONS.md#a-list-made-only-to-be-walked-is-never-made)).
- **Why it holds**: the list is fresh and no other name reaches it, so the walker cannot change it; `each` reads its
  items in order and calls the walker once for each; the callee keeps, answers and hands on nothing of the list. The
  copy shows the callee's place, so a crash report names the same frames.
- **Buys**: no list, buffer or appends per call; the call costs what the hand-written calls of the walker cost.
- **Missing**: a callee that does more than walk (a count, an index, a test); a walker passed in; a list built in
  a loop.
- **Falls back**: the list is made and walked.
- **Lives in**: `proofs/walked_lists`, which the high pass `walked_lists` asks for each candidate call before it
  writes the copy.
- **Checked by**: tests/walked_lists.

### A function value its callee only calls lives in the frame

- **Status**: partly built (only through inlining and known closures, D1043).
- **Rule**: a function value passed to a function whose every mention of it is a call lives in the caller's frame,
  uncounted ([functions_and_operators.md](../spite_documentation/functions_and_operators.md)).
- **Missing**: the "only calls it" proof over the callee, so a callee not inlined gets a counted heap value.
- **Falls back**: a heap function value with a counted receiver.
- **Lives in**: indirectly, `compile_time_evaluation/partial_evaluation.spite` (an optimisation, which calls a
  known closure directly) and the low proof `proofs/objects_in_the_frame` (a closure object the inlined callee only
  calls never leaves the caller).
- **Checked by**: tests/function_value_in_frame, tests/held_value_functions, tests/function_values.

### A back reference read holds its object

- **Status**: built (D1251).
- **Rule**: a back reference (the attribute of a cycle the compiler picks to hold no count,
  [memory.md](../spite_documentation/memory.md)) answers `null` once its object is freed, and a read of it holds its
  object for as long as the value read is used, so `child.parent.leave()` whose body lets the parent's owner go
  still runs on a live parent, and frees it when the call returns.
- **How**: the read calls `_back_counted`, which answers `null` when the object's count is zero and otherwise
  raises the count by one and answers the object; the value read is then an owned temporary, let go like a call's
  result. In a program with threads the test and the raise are one compare-and-exchange, retried when another
  thread changed the count between them, so a read never revives an object whose last release has begun.
  A back reference proven present (`crash child.parent`) may still lose its object at any later call that lets the
  owner go, so a read that relies on the proof tests the answer and halts on a freed object, "spite:
  'Child.parent' was proven present, but its object was freed since, and a back reference holds no count: prove it
  again after the call that lets it go, at ...", instead of using `null` as an object.
- **Buys**: no read of a back reference runs on freed memory, on one thread or on two.
- **Costs**: a call, a count up and a count down per read of a back reference, and a test of the answer where it
  was proven present; a program with no back reference
  carries nothing.
- **Lives in**: `low_intermediary_representation/lowering/freeing.spite` (`lower_the_back_counted`),
  `values.spite` (`held_back`).
- **Checked by**: tests/back_reference_calls, tests/back_reference_gone, tests/parent_back_reference.

### A back reference is picked from how the program links its objects

- **Status**: partly built (D759, D1396, D2525, D2526, D2580, D2609, D2746 to confirm).
- **Rule**: an attribute `a: T?` of a class `C` holds no count when one function both sets `c.a = t` and stores `c`
  into `t`'s attribute `f`, which holds a `C` ([memory.md](../spite_documentation/memory.md)); never from the class
  graph alone, since taking an owning reference for a back one would free an object the program still holds. When
  a function makes `t` and links it this way (`leaf = Leaf(this)`), the made object is the one that points back, so
  `a` keeps its count whatever `f` is: a `f` that cannot be null (`var tree: Tree`) keeps its count too, and the
  cycle is freed by the count that knows it (D2746, #678; before, `a` was picked and the made object, held by
  nothing else, was freed at once, so `a` read `null`). A
  collection `f` holds a `C` when its items are `C`, a union with `C` among its members, or a `type` every member of
  which `C` declares (D2525). An attribute `a: U?` holding a union, or `a: S?` holding a `type`, holds no count when
  every class it may hold links back that way: each class member of the union, or each class of the program that
  declares every member of the `type`; one that does not, or a member that is not a class, keeps it counted (D2526).
  Two objects one function makes side by side and links to each other directly (`question.answer = answer` beside
  `answer.question = question`) both die with that function when neither leaves it, so the attribute of the one made
  later is the back reference: when every function that links the two attributes this way makes the same one later
  and keeps both objects in, and no function stores into that attribute any other way (D2580). A pair one function
  makes where one object is reached through an attribute of an object it makes (`last.first`, the `Alpha` a `Link`
  constructor made) and the other is held by a `var` of its outer block, linked both ways there or by the functions
  it calls (`pair_down(head, second, 2)`), points back from the object reached through the attribute: when nothing
  the function makes leaves it, the object its outer `var` holds outlives every object it made, so that back
  reference is never read once its object is freed, but by a `drop()` as the function's names go (D2609).
- **How**: each function of the program is read for the stores it makes: `x.a = y`, `x.f.append(y)` (and
  `insert`, `prepend`, `add`, `set_at`), `x.f[k] = y`, and a constructor that keeps its argument in an attribute. A
  call of a program function adds that function's own stores, with `this` and its parameters replaced by the call's
  receiver and arguments, so `team.recruit(player)` beside `player.play_for(team)` links the two as
  `team.players.append(player)` beside `player.team = team` would (D1396). When two classes declare the name, the
  call is followed only into the function of the receiver's class, known when the receiver is `this`, a parameter
  of a class, an object the function makes, or an attribute of a class reached from one of these; any other
  receiver is not followed (D2525). A function's own stores
  include those of the program functions it calls, followed to a fixed point: one round over the program, then
  rounds over only the callers of a function whose summary grew, until none grows, so a link made any number of
  calls down counts (D1663, D1818, spite_compiler#26, #495). A partial reading is never used: a link found only in a later
  round can decide that an attribute pointing both ways keeps its counts. An object a function makes is named by that function and its place
  in it (`#Team:sign:1`), the same on every reading, so a summary read again is equal. A summary keeps each store
  once, however many parts its keys have (`box.inner.deeper.deepest.first.beta`, #618). The functions are grouped
  into cycles of calls (`model/call_cycles.spite`: two functions share one when each calls the other, directly or
  through others), and a call into the reading function's own cycle is a recursive call. A store a recursive call
  would place with a key of more parts than the callee's summary gives it (`walk(node.next)` placing `@0.a` as
  `@0.next.a`) is folded: the summary keeps only the first part of its holder and of its value (`@0`, `a`, `@1`),
  marked folded, and a folded store is placed through every call like any other and folded again, so following
  recursive calls stops when they add no store the summary does not already hold (D2581, D2592, D2608). **Why it
  ends**: a summary only grows from one round to the next, since a reading places every store of each callee's
  summary and whether one is folded depends on that store and that call alone; so a round in which no summary grows
  is the last, and it comes once each summary is drawn from a finite set. It is, taking the cycles callees first: a
  cycle's summaries hold its functions' own stores (as many as the code writes) and the stores placed through calls
  into lower cycles (finitely many, those summaries being finite by the same argument), and a call inside the cycle
  never gives a key more parts, so every key in the cycle has at most as many parts as the longest that entered it,
  over finitely many names (the program's attribute names, `this`, the parameters' places and the objects the
  functions make); a folded store has one part each side. **Why folding hides no other-way link** (the induction
  step, #634): each store the summaries would hold with no folding and do not is a deeper copy, one recursive call
  further down, of a store a level above it, and the folded store has its attribute and the first parts of its keys
  in every reading it is placed in, since a call replaces only a key's first part and keeps the rest; the first
  parts are all a deeper copy shares with its level, and all a link needs from it. A link counts by its two
  attribute names; the made rule asks only whether one store's holder is an object some function makes (its key
  starts with `#`) and its value is not; and a pair made side by side needs both keys to be a single made object,
  which a deeper copy, with two parts or more on one side, never is. So each reading notes the attribute of each
  folded store placed in it whose holder is made and value is not (it may be the made store of a link `a|b`) and of
  each whose value is made and holder is not (it may be the other store of a link `b|a`). A link that folding hides
  only adds a back reference the program then misses (it keeps counting), unless it is the link the other way of one
  the made rule picks: an attribute `A` (`partner: Person?`, `beta: Beta?` beside `alpha: Alpha?`, or `leaf: Leaf?`
  beside `tree: Tree`, D2746) keeps its counts when its owning attribute `O` was noted the first way or `A` the second
  way, since a folded store may then be the link `O|A` that keeps both counted. A recursion whose deeper copies only
  repeat the level's own pair (`pair_down(link.next, second)` placing `link.first.beta = second` beside
  `second.alpha = link.first` one link further each call) notes `beta` and `alpha` the way the level does, so its
  pair is picked as the level's would be and freed (`tests/back_reference_recursive_call_deeper`); one whose deeper
  copy closes the other way keeps both counted (`tests/back_reference_other_way_one_call_deeper`,
  `tests/back_reference_other_way_one_call_deeper_into_the_made`). Before #634 any name a deeper store wrote kept
  its pair counted (#602; before that, a store past a four-part budget hid such a link, the attribute was picked as
  the back reference and its object freed while still held, `tests/back_reference_other_way_six_parts_deep`).
  A call whose summary names an object the reading function itself makes (through recursion) adds
  nothing of that object, since it is another call's object under the same name. A link found in one
  function decides the attribute for the whole program. Every class an object back attribute holds gets a back word
  (the count of back references that keep its memory); the classes a union or `type` back attribute may hold put it
  at one offset, the first slot free in all of them, so the store, the read's freed check and the release use one
  slot whichever class the value holds, with no check of its class at run time (D2526). A pair made side by side
  stays in its function (`model/made_pair_walk.spite`) when the stores read for it (its own and its callees') put
  neither object anywhere but in the other's link, and each mention of either is a name a `var` gives one of them, a
  receiver of an attribute read, a link store, a narrowing alone, or the receiver of a call of one of the two
  classes' functions whose answer is discarded or holds no object; the functions called that way, and the classes'
  constructors, are read the same way with `this` and the two link attributes as the pair. Anything else (an
  argument, a return, a list, an assignment of the local, a function value) lets the pair leave. A pair reached
  through an attribute path (a closing pair whose holder key has two parts or more and starts at an object the
  reading makes, and whose value is a single object it makes, held by one name declared once, in the outer block) is
  read by `model/made_group_walk.spite` from that function (the root): its group is every object made there and every
  value read from one of the group through an attribute whose type may reach the back attribute's class (a class
  whose attributes or bound types reach it, a union, `type`, function or unknown class counting as reaching; a
  singleton never in it). The walk follows the group into every function called with one of it (its parameters bound
  to what they are given), every method called on one of it (the receiver's class known), and the constructors,
  attribute defaults and `drop()` of every class it makes that may reach the back class. It refuses: a group value
  returned, put in a list, an index, a text or an operator, stored anywhere but in a group object's attribute, or
  handed to a function value or a function it cannot read (a compiler-written function, a template, a walk copy); a
  group name assigned a value from outside the group, the outer `var` assigned at all, a value from outside stored
  in a group object's attribute that may reach the back class, and a store of the back attribute other than
  `group.a = held` (or `null`) in a function read by an explicit call. A function the root reaches through calls
  holds a store of the back attribute that counts as linked only when every mention of its name in the program is
  a call the accepted walks read, from a root or a function itself kept this way (the largest such set), and the
  name is none the compiler may call without it being written (`drop`, `equals`, `to_string`, `get_` and `set_`
  names, `_` names, and the others it calls by name). Every other store of the back attribute keeps it counted.
- **Missing**: a call of a function two classes name on a receiver whose class is not known (a local that is not
  made there), a link a recursive call may place the other way one attribute deeper, a pair whose two objects are
  both reached through attributes, or whose held object is not in the outer block, two objects made side by side and linked directly
  where one of them leaves the function (`return answer`), one attribute pointing both ways that
  [the pair below](#a-pair-linked-through-one-attribute-is-cleared-when-it-goes) does not cover (`first.join(second)`,
  as `tests/memory_leak_summary`), a union or `type` back attribute one of whose classes does not link
  back, and a back attribute that cannot be null that [the proof below](#children-that-never-outlive-their-owner-point-back-without-a-count)
  does not cover: each keeps its counts and leaks, which `--debug-memory` names at exit. Nothing in the first three
  proves which side outlives the other; a class that does not link back could be freed while the program still means
  to hold it; and one that cannot be null has no `null` to answer once its object is freed.
- **Falls back**: counted; the cycle leaks until the program clears the `T?` field that closes it.
- **Lives in**: `model/back_references.spite`, `model/made_pair_walk.spite` and `model/made_group_walk.spite`, asked by `ProgramModel.holds_no_count`, which reads the program's links only for an attribute that can be null and
  holds an object, a union or a `type` (the only ones the rule above picks): any other is answered from
  [the proof below](#children-that-never-outlive-their-owner-point-back-without-a-count) alone, so a `--check` whose
  deep copies ask only about lists and numbers never reads them; the shared back word in
  `high_intermediary_representation/layout.spite` (`place_the_shared_back_words`).
- **Checked by**: tests/parent_back_reference, tests/back_reference_two_functions, tests/back_reference_calls,
  tests/back_reference_two_levels, tests/a_back_reference_found_many_calls_down (73 calls down),
  tests/back_reference_other_way_six_parts_deep, tests/back_reference_six_parts_deep,
  tests/back_reference_named_by_two_classes, tests/back_reference_union_items, tests/back_reference_type_items,
  tests/back_reference_union_attribute, tests/back_reference_type_attribute,
  tests/back_reference_made_side_by_side, tests/back_reference_made_side_by_side_leaving,
  tests/back_reference_recursive_call_deeper, tests/back_reference_recursive_call_deeper_made_together,
  tests/back_reference_other_way_one_call_deeper, tests/back_reference_other_way_one_call_deeper_into_the_made,
  tests/back_reference_made_together_other_way, tests/back_reference_made_together_leaving,
  tests/back_reference_made_together_linked_elsewhere, tests/back_reference_constructor_keeps_this.

### The back-reference study finds a store by its ends

- **Status**: built (D4240 to confirm).
- **Rule**: the back-reference study above gives the same facts however many stores a function gathers; finding the
  stores that answer one store costs about what those answers cost, not a pass over every store the function holds.
- **How**: three questions of that study pair one store with others: the stores that link back to it (`x.a = y`
  beside `y.f = x`, `link_back`), the earlier stores that close a pair through one attribute
  (`note_the_closing_slots`), and whether a summary or a reading's folded stores already hold a store
  (`is_new_in`). Each was a pass over every store of the function for every store, so a function whose calls
  expand into many stores paid their square: the compiler's own source spent about 35 s there, which a `--check`
  pays once anything asks whether an attribute holds no count while building (a deep copy through a table does,
  spite_compiler#653's `--desugar`), and every `--build` pays at layout. Each question now looks its stores up by
  their ends: a function's stores by holder and value, the earlier stores by holder, attribute and value, a
  summary's and a reading's folded stores by holder, attribute and value. Every store found is checked with the
  same comparison as before, and each list keeps the order its stores were written in, so the links, closing slots
  and summaries come out the same and in the same order.
- **Why it is the same answer**: a store the lookup leaves out has other ends than the ones asked for, so the old
  comparison was false for it; a store it finds is compared as before; and the stores of one key are visited in the
  order the old pass met them, so every link, slot and summary entry is noted in the same order.

### Children that never outlive their owner point back without a count

- **Status**: built (#26, Mortaro 2026-11-18, D2598; reach D2601 to D2604 to confirm).
- **Rule**: a back attribute that cannot be null (`var parent: Parent` in `Child`, set from `Child(name, this)`, the
  children kept in `Parent`'s `List<Child>`) holds no count when the compiler proves that no child outlives its
  owner: every child is made by its owner, kept only in its owner's list, and every read of one, in any function, ends
  while its owner is still held ([memory.md](../spite_documentation/memory.md#a-parent-that-cannot-be-null)). The
  owner is then freed when its last other holder goes: its `drop()` runs, then the list is let go and each child's
  `drop()` runs, in the list's order. Where the proof does not hold, the attribute keeps its count and the pair leaks,
  which `--debug-memory` names at exit; a child is never freed early.
- **How**: the proof `proofs/children_stay_with_their_owner` names the candidates (`list_owning`): an attribute `a: P`
  of a class `C` (neither a singleton nor generic, `C` not `P`) where `P` declares exactly one attribute `L: List<C>`
  (neither of them nullable). It then reads every function
  the build made (the list class's own functions aside) on the high representation, where every value has its type,
  and follows each value that is a `C` or the list:
  - a `C` comes only from a making in a function of `P` that hands `this` where the constructor keeps `a` (each
    constructor of `C` stores one parameter into `a`, never assigned in it), the list's `get_at`, `first`, `last`,
    `remove_first`, `remove_last` or `find`, a parameter or local, or `this` in a function of `C`. The list comes
    only from reading `L` on an anchor, or from a fresh `List<C>()` stored into `this.L` by a function of `P`;
  - an anchor holds its object for the whole function: `this` in a function of `P`, a parameter never assigned, a
    local declared once in the function's outer block and never assigned, or `a` read on `this` in a function of `C`
    or on such a parameter or local of `C` (a caller holds what it passes for the whole call, and a local is let go at
    its block's end);
  - a `C` may be kept in a local, read for its attributes, called (a function the build made, never a constructor),
    passed to a function the build made, compared, tested or narrowed; nothing else: not stored in any attribute,
    returned, bound in a function value, handed to a function value, a foreign call or a `type` call, carried into a
    union or a `type`, or shown in a crash report. The list may be read, counted, cleared, searched (`contains`,
    `index_of`), walked by `each`, `any`, `all`, `count_where`, `find` or `remove_where` with a function the build
    made that takes a `C`, and appended to only by a function of `P` on its own list with a child it made there;
    nothing else (`copy()`, `filter`, a local holding the list);
  - `a` is stored only by a constructor of `C` from its parameter, or `null` by `_attribute_defaults`;
  - in `drop()` of `P` and of `C`, `this` is only read for its attributes, never `L` or `a`, and stored into, so
    nothing a freeing runs reads a child of the object being freed or its back attribute;
  - no listing of `.attributes` reads an object at run time (the reach of D2597).
  Every `C` read in a function is then held by its owner until the function returns, and the only lasting holder of a
  `C` is its owner's list, so when the owner goes its children go with it. A `copy()` or `deep_copy()` reaching either
  class reads the list or stores a `C`, so it breaks the proof. An attribute asked about before the proof ran keeps its
  count.
- **Buys**: the pair frees with no `drop()` skipped; a read of `a` costs what a back reference read costs.
- **Costs**: a back word in `P`, and the read of `a` calls `_back_counted` and stops the program if the object was
  freed (`low_intermediary_representation/lowering/values.spite`), which the proof means never happens.
- **Missing**: a child that adds itself (`parent.children.append(this)`), a list held in a local, a child returned,
  stored or carried anywhere else, a `drop()` that reads the back attribute or calls a function of its own class, a
  `Dictionary` or another collection of children, and two such attributes on one class: each keeps its counts and
  leaks.
- **Falls back**: counted; the docs teach `Parent?` meanwhile (D2598).
- **Lives in**: `proofs/children_stay_with_their_owner` (`proof.spite`, `child_flows.spite`), registered among the
  high passes right after `unsubscribed_observers` (so a list's telling nobody hears is not a way out for a child),
  and only when the program is lowered; `model/back_references.spite` (`hold_back_without_null`, read by
  `holds_no_count`).
- **Checked by**: tests/back_reference_without_null_freed, tests/back_reference_without_null_leaving.

### A ForeignCallback kept by the object it calls holds that object back

- **Status**: built (#473, D2536 to confirm).
- **Rule**: a `ForeignCallback(f, ...)` made in a function of a class `C` (not a singleton, not generic) from `f` or
  `this.f`, one of `C`'s own functions, and kept only in `C`'s own attributes holds its owner without a count, so
  `C` holding the callback and the callback holding `C` is no cycle: `C` is freed when its last other holder goes,
  its `drop()` runs (and tells C to stop) while the callback is alive, and then the callback is released with `C`'s
  attributes ([foreign_libraries.md](../spite_documentation/foreign_libraries.md#calling-back-into-spite)). A
  callback the program may also keep anywhere else keeps its count and so its owner (D232).
- **How**: `model/kept_callbacks.spite` reads every function's written statements for such a making stored in an
  own attribute, directly or through the local it was made in, and names its site (`function key|line:column`). The
  site counts only when nothing lets the callback out: every mention of the attribute's name in the program (any
  class, so a name another class also uses keeps the count) and of the local in its function is a read of
  `.address` or `.context`, an assignment to it, a `fallback`, `crash`, `if` or `while` on it alone, or (the local)
  one of those stores. `C` then gets a back slot in the layout like the target of a back reference, and the
  function value made at the site is a `Spite.FunctionValueHoldingItsOwnerBack`: it points back at its owner
  (`_point_back`) instead of counting it, keeps the slot's offset beside the receiver, and lets the owner go back
  (`_let_go_back`) when it is freed. The trampoline reads the owner with `_back_counted`, holds it for the call and
  lets it go after. No copy can share or remake the callback: `copy()` and `deep_copy()` of a class holding a
  `ForeignCallback` are refused while compiling (below), so the owner is alive whenever C can call, with no check
  while running.
- **Buys**: the pattern foreign_libraries.md teaches frees, with no `drop()` of the program skipped.
- **Costs**: a back slot in `C`, and a count up and down around each call from C.
- **Missing**: a callback stored in another object's attribute, kept in a list, made in an attribute's default, or
  read for anything but its numbers keeps its count and leaks with its owner, which `--debug-memory` names at exit.
- **Lives in**: `model/kept_callbacks.spite`, `high_intermediary_representation/building/foreign_crossing.spite`
  (`hold_the_owner_back`), `low_intermediary_representation/lowering/calls.spite` (`point_back_at_the_owner`),
  `freeing.spite` (`let_the_owner_go_back`), `callbacks.spite` (`call_through_held_back`).
- **Checked by**: tests/foreign_callback_kept_by_its_owner_is_freed,
  tests/foreign_callback_kept_elsewhere_keeps_its_owner.

### A pair linked through one attribute is cleared when it goes

- **Status**: built (#26, Mortaro 2026-11-18, D2595).
- **Rule**: two objects one function makes side by side and links both ways through one attribute (`first.partner =
  second` beside `second.partner = first`) have no owner side, so no back reference can be picked. When neither leaves
  the function, the compiler clears the slot that closed the cycle (`second.partner`, the store written later) right
  before the locals holding the pair go, so the pair is freed then; that object's `drop()` sees the attribute as
  `null` ([memory.md](../spite_documentation/memory.md#two-objects-linked-both-ways-through-one-attribute)).
- **How**: `model/back_references.spite` (`note_the_closing_slots`) reads the stores of each function for two that
  close each other through the same attribute, both on objects the function makes itself. The pair counts when each
  object has one name, both names are declared once and in the same block (`model/declaration_blocks.spite`), and the
  pair stays in its function as `model/made_pair_walk.spite` reads it (the same walk D2580 uses). The function's key
  and the closing object's name are recorded; lowering (`low_intermediary_representation/lowering/statements.spite`,
  `note_a_closing_slot`, `clear_the_closing_slot`) stores `null` into that attribute wherever the local is let go: at
  its block's end and at every return that leaves the block.
- **Buys**: the pair is freed with no `drop()` skipped and nothing written by the program.
- **Costs**: one store and one release where the local goes, written while compiling; nothing else at run time.
- **Missing**: a pair linked through calls of another function, made in different blocks, held under two names, or
  one of whose objects leaves the function keeps its counts and leaks, which `--debug-memory` names at exit.
- **Lives in**: `model/back_references.spite`, `model/declaration_blocks.spite`, `model/made_pair_walk.spite`,
  `low_intermediary_representation/lowering/statements.spite` and `counting.spite` (`release_held`).
- **Checked by**: tests/partner_pair_cleared_when_it_goes.

### A function value bound to its own owner holds it back

- **Status**: built (#26, Mortaro 2026-11-18, D2596, D2597 to confirm).
- **Rule**: an attribute whose default names one of its own class's functions (`var act: Spite.Function<Nothing> =
  rest`) holds a function value bound to the object itself. When that value can only be called (`act()`,
  `holder.act()`, `act.call_function()`), narrowed (`fallback`, `crash`, `if`, `while` on it alone), cleared
  (`act = null`) or handed to `subscribe`/`unsubscribe` of a standard library `List`, `Dictionary` or `Observer` the
  class holds in an attribute or gets as a parameter (`names.subscribe(act)`) anywhere in the program, it holds its owner without a count, like a ForeignCallback kept by its owner,
  so the object is freed when its last other holder goes, its `drop()` runs, and the function value is released with
  its attributes ([functions_and_operators.md](../spite_documentation/functions_and_operators.md#functions-are-values)).
  A call through the value holds the owner for the call: the value's entry counts the owner up, calls, and counts it
  down, so the owner outlives a call that lets go of its last other holder. `copy()` and `deep_copy()` of the owner bind
  the copy's value to the copy, never to the original.
- **How**: `model/own_function_values.spite` reads every class's attributes for such a default (the class not a
  singleton, not generic) and every mention of the attribute's name in the program (any class, so a name another
  class also uses counts too); a mention that is not a call, a narrowing or a `null` store, or any listing of
  `.attributes` not indexed by a declaration, keeps the count. The owner gets a back slot (`layout.spite`); the default
  is made a `Spite.FunctionValueHoldingItsOwnerBack` (`builder.spite`, `hold_the_owner_back`), whose address is the
  entry `<function>$held` (`low_intermediary_representation/lowering/held_owner_entries.spite`): it reads the owner
  with `_back_counted`, stops the program naming the function if the owner was freed, calls the function and lets the
  owner go. `copying.spite` (`bind_to_the_copy`) makes the copy's value from the copy. Such an attribute holds only its
  default or `null`, so the class's given `equals` (`building/equality.spite`, `held_back_equal`) compares it by
  presence: both values are the same function on the two objects being compared, which are equal while they compare.
- **Buys**: the cycle the default makes frees, with no `drop()` skipped.
- **Costs**: a back slot in the owner, and a count up and down around each call through the value.
- **Missing**: a function value of the class stored in its own attribute by a function (not the default), one read
  for anything but a call, and one whose function waits (a resumable function) keep their counts and leak, which
  `--debug-memory` names at exit.
- **Lives in**: `model/own_function_values.spite`, `high_intermediary_representation/builder.spite`,
  `building/copying.spite`, `low_intermediary_representation/lowering/held_owner_entries.spite` and `calls.spite`
  (`lower_function_value`).
- **Checked by**: tests/fn_own_function_attribute_cycle, tests/own_function_default_holds_its_owner_back.

### A function subscribed to an observer holds its owner back

- **Status**: built (spite_compiler#637, #658, #659, #661, to confirm).
- **Rule**: an observer never holds the object its subscribed function is bound to: `Observer.subscribe` keeps
  `_held_back(function)`, the same function on the same owner held without a count, however the value reached it
  (made where it is handed, held in a local, read from an attribute or a list, kept by another function or answered
  by one). A reader that holds what it observes (`Row` holding the list it subscribed to) is freed when its last other
  holder goes. A call through the link counts the owner up for the call; once the owner was freed the call does
  nothing, and the observer lets go of that reader's link (D2688, D2689): at its next `notify`, when a `subscribe` or
  an `unsubscribe` meets the link on its way through the links, or at the walk `subscribe` runs whenever the links
  have doubled since the last one. A value made where it is handed to `subscribe` (directly or through functions that
  only hand that parameter on, `List.subscribe`, a class's own `watch_degrees(reader)`), first held in a local only
  handed so, or read from an attribute whose default names the class's own function, is made held there already, so
  `subscribe` makes nothing more for it.
- **How**: `Observer._held_back` is answered by a function the compiler builds per function type beside the
  comparers (`building/function_comparers.spite`, `held_form_of`): for each function taken as a value with that
  type whose owner may be held back (an object of an ordinary class, not a singleton, not the entry, not a `String`),
  a value whose address is that function's plain entry is answered as a fresh value of the same function on the same
  owner, made `<function>$held_or_skipped` (`held_owner_entries.spite`), which returns at once when the owner was
  freed; any other value (already held, a number's, a singleton's) is answered as it is. Each such owner gets a back
  slot (`ProgramModel.owners_held_by_observers`, read by `layout.spite`). The direct forms are still marked by
  `high_optimization_passes/unsubscribed_observers/held_subscribers.spite` (`holds_its_receiver_back`,
  `holds_its_owner_for_the_call`, `skips_a_freed_owner`) so their value is held from the start.
  `Observer._is_bound_to_a_freed_object` (`intrinsics.spite`) answers whether a link's value holds its owner back and
  that owner's count is 0, so the observer clears the link and never compares it; comparing two function values reads
  each candidate's entry address without making a value (`values.spite`, `address_of_a_made_value`).
- **Buys**: a reader holding what it observes is freed, with its `drop()`, whatever way its function reached
  `subscribe`.
- **Costs**: a back slot in each owner whose function of an observed type is taken as a value, a count up and down
  around each call, one small value made by `subscribe` for a value that was not held, a look at the links met on
  `subscribe` and `unsubscribe`, and the link of a reader that is gone (one small object and the owner's memory) until
  the observer lets go of it.
- **Missing**: a resumable function keeps its count (its entry cannot be held), so such a cycle leaks and
  `--debug-memory` names it. A cycle that does not pass through the observer (the reader also keeping its own function
  value) is the next rule's.
- **Lives in**: `high_intermediary_representation/building/function_comparers.spite`, `building/calls.spite`
  (`observer_intrinsic`), `high_optimization_passes/unsubscribed_observers/held_subscribers.spite`,
  `low_intermediary_representation/lowering/held_owner_entries.spite`, `high_intermediary_representation/layout.spite`.
- **Checked by**: tests/an_observer_reader_holding_its_list_is_freed, tests/an_observer_lets_go_of_freed_readers,
  tests/an_observer_reader_subscribing_its_attribute_is_freed, tests/an_observer_reader_subscribing_a_local_is_freed,
  tests/an_observer_reader_subscribing_from_a_list_is_freed, tests/an_observer_reader_kept_by_a_function_is_freed.

### A function value its owner stores in itself holds it back

- **Status**: built (spite_compiler#661, D2690 to confirm).
- **Rule**: a function value bound to an object and stored by a function into one of that object's own attributes
  (`act = given` in `keep(given)`, called as `keep(changed)`), or appended to a `List` the object holds in an attribute
  (`acts.append(changed)`, `acts.insert(0, changed)`), holds the object without a count, so the object is freed when
  its last other holder goes. It holds when the program never lets the value out of the object: every mention of the
  attribute's name anywhere in the program is a call through it, a narrowing, a store into it, a `null` store or a
  hand-off to `subscribe`/`unsubscribe` of a `List`, `Dictionary` or `Observer` the class holds; for the list, every
  mention is `append`, `insert`, `count`, `is_empty` or `clear`, an item called directly (`acts[0](change)`), or an
  item kept in a local (`var act = acts[0]`) that is only narrowed and handed to `subscribe`/`unsubscribe` (a call
  through such a local could outlive the object). The class is not a singleton, not
  generic, not the library's, and the compiler makes no `copy()` or `deep_copy()` of it (a copy would share the value
  bound to the original). A call through the value holds the owner for the call (`<function>$held`).
- **How**: `model/own_function_values.spite` (`stores_its_own_held_back`, `only_called` counting stores,
  `only_listed`) picks the attributes. Each store into such an attribute (`building/assignments.spite`) and each
  `append` or `insert` into such a list (`building/calls.spite`, `hold_what_it_lists`) passes the value through a
  function built per function type and class beside the comparers (`own_held_form_of`): a plain value of one of the
  class's functions bound to the very object stored into is answered as a fresh value of it held back; any other value
  as it is, so a function bound to another object keeps its count. The function is rebuilt with no candidates when the
  compiler made a copy of the class, so nothing is held then.
- **Buys**: the cycle such a store makes frees, with no `drop()` skipped.
- **Costs**: a back slot in the owner, one look and one small value per store of the owner's own function, and a
  count up and down around each call through it.
- **Missing**: the value stored any other way (in another object's attribute, a `Dictionary`, a list item set by
  index), read for anything else, or held by a class the compiler copies, keeps its count, so such a cycle leaks and
  `--debug-memory` names it.
- **Lives in**: `model/own_function_values.spite`, `high_intermediary_representation/building/function_comparers.spite`,
  `building/assignments.spite`, `building/calls.spite`.
- **Checked by**: tests/an_observer_reader_subscribing_from_a_list_is_freed,
  tests/an_observer_reader_kept_by_a_function_is_freed.

### A function taken only as a replaced default is never compared

- **Status**: built (spite_compiler#717, D3600 to confirm).
- **Rule**: a function taken as a value only as the default of attributes of its own class (`var _called:
  Spite.Function<Nothing> = _not_made`), bound to the object being made, never exists while the program runs when every
  object of the class that runs its defaults is made by a constructor that writes the attribute first. The defaults
  must hold the value only in that attribute: nothing else in them reads the attribute, names `this` other than to
  read or write an attribute or to bind a function stored straight into one, or calls a function value. Each making of
  the class must skip the defaults or run a constructor whose statements, up to its write of the attribute, read
  nothing of `this` and do not return. A class the compiler makes elsewhere (a singleton, the entry, a class object's
  kind, `Buffer`, `String`) never counts. Such a function is no candidate of the function-value comparers, hashes and
  holders (`same_function_and_owner_*`, `hash_of_function_and_owner_*`, `held_form_*`, `own_held_form_*`), so its
  owner's `equals` is not built for them.
- **Buys**: the comparers name only functions that can reach them. `Spite.Function`'s `_not_made` made
  `Spite.Function.equals` and through it `Spite.FunctionDeclaration.equals`, which read every reflection field, so
  [unread fields](OPTIMIZATIONS.md#a-reflection-field-nothing-reads-has-no-slot) kept them all.
- **Falls back**: any other taking of the function, any other making of the class (a copy, an object made without a
  constructor, a constructor that reads `this` or returns before the write), and a `--repl`, `--repl-port`,
  `--hot-reload` or `--development` build keep it a candidate.
- **Lives in**: `high_intermediary_representation/building/placeholder_defaults.spite` (embedded in the builder):
  `Context.note_a_taken_function` records where each function is taken, the builder judges the defaults at each quiet
  point before it recompares the comparers (`fill_the_reflection`), and `function_comparers.candidates_of` asks
  `never_exists`. Between quiet points a default not judged yet is left out, and the comparers are recompared once it
  is.
- **Checked by**: tests/a_placeholder_default_is_never_compared.

### A function value is compared only with the functions that flow to the comparison

- **Status**: built (spite_compiler#723, D3730 to confirm).
- **Rule**: a function-value comparer, hash or holder (`same_function_and_owner_*`, `hash_of_function_and_owner_*`,
  `held_form_*`, `own_held_form_*`) gets a branch only for the functions that can reach its first parameter, by
  [the flow over the whole built program](#a-call-through-a-function-value-reaches-what-flows-into-it): where each
  function is taken, the locals, parameters, attributes, answers and list items it is written to, until it is handed
  to the comparer. Inside a comparer, the function it names in a branch is the value it was handed (the branch runs
  only when the addresses match), so a comparer's own branches never feed it. A `Lobby.typed` handed only to a
  `Field` that calls it is no candidate of the `Function<String, Nothing>` comparer an `Observer<String>` uses, so
  `Lobby.equals` is not built for it and `Lobby` is not held back by observers.
- **Buys**: the comparers name only the functions that reach them, not every function of their type taken as a value
  anywhere in the program; their owners' `equals`, and what those read, are built only for the functions compared.
- **Falls back**: where the flow cannot follow the value (a cast from `Anything` or a union, a foreign call's answer,
  a `Function.Fact`, a parameter of a function nobody calls in the program or one handed to C) the comparer keeps
  every function of its type, as before; so does a `--repl`, `--repl-port`, `--hot-reload` or `--development` build,
  and a comparer first made after the builder's last quiet point (by a high pass that builds later, or while checking
  the functions nobody calls).
- **Lives in**: `high_intermediary_representation/building/compared_flows.spite` (`ComparedFlows`), embedded in the
  builder: when the builder would stop, `follow` runs `FunctionValueReach` over every function built so far, the
  synthetic functions and the fills, and records what reaches each comparer; when that changed, the comparers are
  recompared and the builder builds on what they need, then follows again (`Builder.comparisons_flowed_further`).
  Until a comparer is first followed it has no branch, so the flow runs a few times per build, not at every quiet
  point. Each high pass that builds later follows again over the whole program and
  crashes the compile (never a silent wrong comparer) if more would reach a comparer (`check_the_late_flows`).
  `function_comparers.candidates_of` asks `may_reach`; `FunctionValueReach.visit_a_taken_function` reads a function
  taken inside a comparer as the comparer's `left`.
- **Checked by**: tests/a_function_value_is_compared_only_with_what_flows_to_it.

### A copy never shares or remakes a C registration

- **Status**: built (#512, Mortaro 2026-11-15, reach D2537 to confirm).
- **Rule**: a `copy()` or `deep_copy()` the compiler makes for a class is refused when the copy would reach a
  `ForeignCallback`: for `copy()`, an attribute of the class whose type is `ForeignCallback`, holds one as a type
  argument (`List<ForeignCallback>`) or is a union with it as a member; for `deep_copy()` also any class it reaches
  through attributes, type arguments, union members and the classes that fill a `type`, stopping at a class that
  declares its own `deep_copy()`. A copy of a `ForeignCallback` itself is refused too. The words name the class, the
  attribute and, when it is reached, the attribute it is reached through: "a copy of Window would share the C
  registration in '_on_close': ...".
- **How**: `Values.made_copy` and `made_copy_in`, the one place a class's copy is made, ask
  `validators/high_intermediary_representation/copied_registration` before making it, at the line being built: a
  written `x.copy()`, a bare `copy()`, a copy through a union or `type`, and the deep copy of a list of such objects
  all pass there. A class that declares its own `copy()` or `deep_copy()` is copied by it and not judged.
- **Buys**: the owner of a `ForeignCallback` it holds back (above) is the only object C can call, so the trampoline
  needs no run-time check, and `deep_copy()` no longer stops the compiler in `handed_over`.
- **Missing**: a copy through a `type` is judged by every class known to fill it, even one the program never copies.
- **Lives in**: `high_intermediary_representation/building/values.spite` (`judge_a_copied_registration`),
  `validators/high_intermediary_representation/copied_registration/validator.spite`.
- **Checked by**: conformance/foreign_callback_owner_copied, conformance/foreign_callback_owner_deep_copied,
  conformance/foreign_callback_reached_by_a_deep_copy.

### A deep copy copies a graph with its shape

- **Status**: built (D488, D724, D1252, D1397, D1754, D2545).
- **Rule**: every deep copy makes one new object per original object, so what the original reaches twice (two
  attributes, a list and an attribute, a union, a cycle, a back reference) is one object in the copy
  ([memory.md](../spite_documentation/memory.md)). A class is copied through a table made for the call unless the
  proof below shows that nothing its copy reaches can be reached twice.
- **Proof that drops the table**: for a class with no `deep_copy()` of its own, worked out per program from its
  monomorphised classes. It holds when the class cannot reach itself (no cycle, no back reference, no `type`
  attribute anywhere it reaches, a class with its own `deep_copy()` reaching only through its bound types, so a list's observer is no cycle), has no bound type that is copied (generic items can repeat), and the classes
  each of its copied attributes can reach (through object attributes, bound types and union members, a class
  with its own `deep_copy()`, `List` and `Dictionary` included, through its bound types only) are disjoint from
  those every other copied attribute can reach. Two ways to one object part at some object: at this class
  they leave through two attributes whose reachable classes share none, so no object is on both; below it the
  attribute's own `deep_copy()` keeps the shape, by the same rule. A `List` or `Dictionary` whose items are
  copied (objects, unions, `type` values) always copies them through one table, since two items can be one
  object; a copy without a table calls that table copy for such an attribute.
- **How**: a class reaches another through an object attribute, a bound type, or a union attribute (each member of
  the union); a union attribute inside a table copy is copied through its member's `_deep_copy_in`, dispatched on
  the class it holds, with the same table. A class that reaches a `type` attribute is copied through a table
  whatever fills it, since the classes that fill a `type` are known only once the whole program is built (D1397),
  and the `type` value is copied through `_deep_copy_in` with the same table.
  A `List` or `Dictionary` whose items reach such a class (or a union or a `type`) is copied through one
  table for all its items (`_deep_copy_through_a_table`, made when a `deep_copy()` of it is built), so items that
  hold each other stay one graph; one reached inside a table copy uses that table (its `_deep_copy_in`), and is
  itself one copy however many objects hold it (`tests/deep_copy_list_graph`, `tests/deep_copy_shared_collections`).
  A collection whose items need no table copies them one by one and makes none. The table finds a copy through
  the hashed `Dictionary<Long, Long>` of `Spite.CopyTable`.
  Inside a table copy a class with its own `deep_copy()` is copied through it once and remembered, so it too is
  one object in the copy however often it is reached.
- **Falls back**: a table, whenever the proof cannot show the ways apart: a class that reaches a `type` (even when
  no filler reaches it back), two attributes of one class or of classes that reach a common one (even when the
  program only ever stores fresh objects in them), and any list or dictionary of objects.
- **Missing**: a proof from the writes (each attribute and each list written only from an object made for it and
  kept nowhere else) that would drop the table for a tree of such classes and for a list of fresh objects.
- **Lives in**: embedded, `high_intermediary_representation/building/copying.spite` (`uses_a_table`,
  `two_ways_can_meet`, `classes_reached_from`, `holds_a_type`, `copy_in_call`, `deep_copy_call`).
- **Checked by**: tests/deep_copy_graphs, tests/deep_copy_list_graph, tests/deep_copy_shared_collections,
  tests/deep_copy_union_cycles, tests/deep_copy_type_cycles, tests/deep_copy_shares_a_leaf_through_two_attributes,
  tests/deep_copy_shares_a_leaf_through_a_list_and_an_attribute, tests/deep_copy_shares_a_leaf_through_a_union,
  tests/deep_copy_shares_an_object_with_its_own_copy.

### A singleton made at the start is never tested again

- **Status**: built.
- **Rule**: a singleton the entry class's attribute defaults make on every path is made before the entry function
  starts, so a function that cannot run before those defaults end reads its slot without testing that it is made;
  the functions that may run before are the ones reached by calls and function addresses from what the start calls
  up to the defaults, the fault handler and every singleton's destroy at exit.
- **Buys**: no first-use test, and a slot load that never changes (moved out of loops, shared across calls).
- **Falls back**: the test stays in every function that may run before the defaults end, and for every singleton
  made only on some paths.
- **Lives in**: the low proof `proofs/singletons_made_at_start`, run on the low representation before the singletons
  are settled, which records `LoweredProgram.made_at_start` and `runs_before_the_entry`; the passes
  `low_optimization_passes/made_singletons` (once, and `Settled` in each cleaning) skip the tests it recorded.
- **Checked by**: tests/singleton_attribute_reads (output only).

## Borrowing and lending

These proofs let the lowering pass a value uncounted where its holder outlives the use. The borrow study of a
`Vector` or `Items` item (its refusals of a kept, listed, returned or renamed item, of a read past a resize, of rows
and of lends: D729, D730, D1139 to D1141, D1399, D1400) could no longer be reached once those classes left (D1707)
and was removed (#274); a `List` that stores its items inline (#205) keeps counted every item it cannot follow, and
refuses nothing (D1781).

### A list element lent to a row

- **Status**: missing.
- **Rule**: a row line calling a singleton function that only reads `list[i]` gets one count per row and takes the
  lock once.
- **Falls back**: a counted call and a lock per call.
- **Checked by**: tests/lent_list_elements, tests/lent_list_elements_parallel (output only).

### An argument its caller holds is passed uncounted

- **Status**: built (as a convention: a function counts only the parameters it assigns again).
- **Rule**: a caller holds what it passes for the whole call, so an argument read from a place the call cannot
  assign is not counted.
- **Falls back**: an argument read from a place the call may assign is counted before the call and let go after.
- **Lives in**: the lowering, `function_lowering.spite` (`note_the_borrowed_parameters`), `calls.spite` (`is_steady`).
- **Checked by**: tests/held_arguments, tests/held_value_functions.

### An attribute a call cannot assign is passed uncounted

- **Status**: built.
- **Rule**: an attribute path from `this` or a held name whose callee may assign none of its attributes is passed
  uncounted; see `OPTIMIZATIONS.md`.
- **Falls back**: counted before the call and let go after.
- **Lives in**: the lowering, `calls.spite` (`is_a_steady_attribute`), `high_intermediary_representation/assignments.spite`
  (`may_assign`).
- **Checked by**: tests/held_paths.

### A singleton attribute that never changes is read in place

- **Status**: partly built.
- **Rule**: an object attribute of a singleton assigned by no function but its constructor is read from other
  classes as its address, with no count and no lock. Attribute by attribute: a number, `Boolean`, enum or object
  attribute (not a text, not nullable, not embedded, lent or a back reference) that nothing assigns after its
  singleton is made, and of a class no `type` writes through, holds the same value for the rest of the program, so
  its load through a singleton made at the start is the same everywhere and is moved out of loops and shared.
- **Missing**: the read with no count for an object attribute of a singleton that has other attributes that change.
- **Falls back**: a counted read, loaded where it is written.
- **Lives in**: `high_intermediary_representation/singleton_forms.spite`, the low proof
  `proofs/singletons_made_at_start` (the next section), the passes `made_singletons` and `unread_objects`; the
  attributes by the proof `proofs/steady_singleton_attributes`, the last of the high passes
  (`HighProgram.steady_singleton_attributes`), which `made_singletons` reads to mark the loads. Not in the
  inspectable builds.
- **Checked by**: tests/singleton_attribute_reads, tests/steady_singleton_reads (output only).

### A list's templates read their elements uncounted

- **Status**: built.
- **Rule**: in a template's pass, an element is read uncounted when the rest of the pass cannot let go of an object
  or write a list of the element's class.
- **Falls back**: a counted read.
- **Lives in**: the lowering, `statements.spite` (`is_a_borrowed_local`, `gather_the_sources`).
- **Checked by**: tests/template_lend_drop, tests/fused_chain_allocations, tests/fused_chains, tests/kept_templates,
  tests/member_templates.

### An item written back to its own slot is the slot

- **Status**: partly built.
- **Rule**: between `var item = list[index]` and `list[index] = item`, with nothing between that may change the
  name, the index, the path or the list, the write-back is not written and the read is uncounted.
  A write-back nested in an `if`, a `while` or a block after the read is the slot too, when the index never moves in
  the rest of the block and nothing else there can change the name, the path or the list.
- **Missing**: lists other than a library `List` of numbers or objects.
- **Falls back**: a counted read and the write-back written.
- **Lives in**: the lowering, `statements.spite` (`write_back_of`, `is_a_write_back`,
  `leaves_alone_but_a_nested_write_back`).
- **Checked by**: tests/slot_write_backs, tests/nested_write_backs.

### A value followed through calls is the slot it was read from

- **Status**: missing.
- **Rule**: a call made as a statement that only stores back what each slot already holds is dropped.
- **Falls back**: the call runs.
- **Checked by**: tests/mirrored_write_backs (output only).

### An item a name holds from its list is not counted

- **Status**: built (D992).
- **Rule**: `var item = list[index]` with a proven read, when nothing after it in its block can write the slot,
  holds no count.
- **Falls back**: a counted read; a name kept across a call that may write any list of the item's class keeps its
  count.
- **Lives in**: the lowering, `statements.spite` (`is_a_borrowed_item`), `list_reads.spite` (`held_item`).
- **Checked by**: tests/held_items, tests/slot_write_backs.

### A list item read only to test it is not counted

- **Status**: partly built.
- **Rule**: a presence test of `list[index]` tests the slot in place.
- **Missing**: lists of nullable items, and a test of a path through the item.
- **Falls back**: a counted read and its release.
- **Lives in**: the lowering, `values.spite` (`lower_presence_test`), `list_reads.spite`.
- **Checked by**: tests/tested_items.

### An item used at once is not counted

- **Status**: partly built.
- **Rule**: a proven `list[index]` used once, as a receiver or passed to a call that cannot change the list, is
  read in its slot.
- **Missing**: indices and arguments that are not plain reads (or such item reads), and a call through a function
  value.
- **Falls back**: a counted read.
- **Lives in**: the lowering, `calls.spite` (`is_a_held_receiver`, `is_a_held_item`,
  `is_a_held_argument`).
- **Checked by**: tests/held_item_arguments.

### A list held only in a slot of another list

- **Status**: missing.
- **Rule**: inner lists put fresh into a `List<List<T>>` and only used through it live inside the outer list's block.
- **Falls back**: a list of references.
- **Checked by**: tests/nested_lists (output only).

### A list only its class fills holds only what it fills

- **Status**: missing.
- **Rule**: a list attribute filled only by its own class with values the compiler can list decides `==` against a
  value it never holds.
- **Falls back**: the test runs.
- **Checked by**: tests/listed_values (output only).

### A list its setup fills holds what the setup made

- **Status**: built.
- **Rule**: a list attribute read only by the one function that appends its parameter to it and by counted loops
  over it, written by nothing but its default, and filled only from the class's setup with objects the setup makes
  (a `register` called anywhere else leaves the loop as written, D1781),
  holds exactly those objects, in the order the setup made them, whenever a function of the object runs after its
  setup.
- **Buys**: a loop over the list that calls through the list's `type` calls each item's function directly
  ([a walk over a list its setup filled calls each item directly](OPTIMIZATIONS.md#a-walk-over-a-list-its-setup-filled-calls-each-item-directly)).
- **Falls back**: the loop as written; nothing is refused.
- **Lives in**: the proof `proofs/setup_lists`, a speed proof run after the acceptance proofs; it records each walk it
  proves (`HighProgram.setup_list_walks`) for `high_optimization_passes/setup_list_calls`.
- **Checked by**: the compiler's own stages (their `run` is direct calls in its low representation).

### A table filled once holds what its setup put in

- **Status**: partly built (by whole-function evaluation).
- **Rule**: a table filled by one setup function and never changed is read as constants.
- **Missing**: tables held by a singleton or made in another function.
- **Falls back**: the function as written.
- **Lives in**: the pass `low_optimization_passes/compile_time_evaluation`.
- **Checked by**: tests/configured_tables.

### A list used only as a set

- **Status**: built.
- **Rule**: every list value has a place: a name or a parameter of a function, a function's answer, an attribute of a
  class, or the items of the lists and dictionaries of a place. Assigning, passing, answering, putting a list into
  another list or a dictionary and reading it back join two places into one family, and the items of joined lists
  are joined too. A family is used only as a set when it is searched (`contains`, `index_of`, or a
  [search loop](OPTIMIZATIONS.md#a-search-loop-over-such-a-list-is-one-lookup)), when no call writes it but `append`
  and `truncate` (any other function of `List` that writes, and any the proof does not name, marks the family written; `==`, the
  `equals` a list or a dictionary is given, only reads both), when none
  of its lists reaches code the proof does not follow (a foreign call, a function value, a call through a `type` that
  some class fills with something other than a function the program builds, a conversion into a union or a shape,
  an answer one of those hands back, or the receiver of a function taken as a value: each taints the family, and the
  items of a tainted list are tainted too), and when its items are `String`s or whole numbers. A call through a
  `type` whose every filler is a class with that member as a function the program builds is followed like a call of
  each of them: its arguments join each filler's parameters and its answer joins their answers (the compiler's own
  `Outputs.Generator`, filled by both generators, hands the reload its declared keys this way). The functions of `List` and `Dictionary` themselves are not walked: a call of one is judged by its
  name. Where a list was made does not matter: a list made elsewhere holds no index yet and is searched item by item
  until its searches index it.
  A family is never a set when code that may run at once with other code searches it, appends to it or walks it
  in a search loop, since `contains$set` writes the list's count of items read and builds and stores its index:
  code that may run at once is every function the compiler starts on the pool (a `Parallel`: a band of a banded
  loop, a call of overlapped work; and a `Concurrent` of a frame loop), what its starter does from the start to
  the join that answers it in the same block (the whole starter when that join is anywhere else), and everything
  that code reaches: every function it calls, every filler's member of a shape it calls through, every
  constructor and attribute defaults of what it makes, every function handed straight to the parameter whose value
  it calls (every function taken as a value when it calls one that is not a parameter, a parameter that was handed
  on or reassigned, or once any function value goes to a call through a shape, a function value or a foreign
  function), and every `drop`. A function that code run at once enters only by calls (a call or a constructor,
  never as a value, a `drop`, a whole starter or a filler) calls through its parameter only what those calls hand
  it, which they reach themselves, so `list.each(f)` run at once reaches `f` and not every function the program
  hands to `each` elsewhere (D2290). The passes that start work run before this proof and leave each start in the
  IR (`Conversion` of kind `into_handle`), so the proof reads them there; nothing else records them.
  A search or an `append` in a band of a loop over a list's positions does not count when the band's own proof
  ([passes that write only what they alone reach](#passes-that-write-only-what-they-alone-reach)) saw its list, in
  every study of it, only as a list the pass made (made in the pass, or read from an attribute of something the pass
  made into which the pass stored only lists it made), and the function holding it runs at once only in such bands,
  outside a starter's region: no other band, and no other thread, reaches a list a pass made, so the count and the
  index its searches write are the band's own (D2290). Everything else that runs at once still counts: overlapped
  work, a frame loop, a band of `list.each_f()`, a starter until its join, a `drop`, a function value, and what a
  band reaches only through a block that ends the program, which its proof does not study.
- **Buys**: [a list used as a set keeps a hash index](OPTIMIZATIONS.md#a-list-used-as-a-set-keeps-a-hash-index): it
  marks each `contains`, `index_of`, `append` and `truncate` of the family (`Call.is_on_a_set`) and each search loop
  over it (`While.searches_a_set`). A `truncate` writes the index like a search does, so code run at once that
  truncates the family keeps it plain too (D4271).
- **Falls back**: the list as written, searched item by item; nothing is refused.
- **Lives in**: the proof `proofs/set_lists`, registered among the high passes through `HighOptimizationPasses.Proving`
  right before `indexed_lists`, which acts on its marks; a search loop's shape is
  `high_intermediary_representation/search_loop.spite`; what runs at once is `high_intermediary_representation/run_at_once.spite`
  with `reaches_only_handed_values` on, walked
  twice: once from every start, and once leaving out the bands whose proof followed every list (`HighProgram.band_fresh_classes`)
  but walking the blocks their proof skipped (`HighProgram.band_ending_blocks`). The band proof marks each search and
  `append` it studied by the lists it saw there (`Call.receiver_made_in_a_band`, `Call.receiver_not_made_in_a_band`,
  `Owned.Writes.keep_the_set_calls`) once the loop is banded.
- **Checked by**: tests/lists_used_as_sets (a 100,000-item set answers `contains` about as fast as a 1,000-item one,
  and a list that stops being a set keeps its answers), tests/a_list_handed_through_a_type_keeps_its_index (a list handed
  through a `type` two classes fill is searched as fast as one handed straight to a class),
  tests/a_shortened_list_keeps_its_index (a set that is truncated is searched as fast as a small one, and answers
  the same after the truncate), tests/set_searched_in_bands (a set every band searches
  keeps its plain `contains` and answers the same every run), tests/set_private_to_a_band (a set each pass of a
  band makes keeps its index, read from the high representation), tests/set_shared_between_bands (a set made
  before the loop and searched by every band keeps its plain `contains`).

### A list used only as a queue

- **Status**: built (spite_compiler#828).
- **Rule**: the walk of [a list used only as a set](#a-list-used-only-as-a-set), with its families of places, also
  notes how each family is called. A family is used only as a queue when some call takes from its front
  (`remove_first`), when every call on its lists is `append`, `count`, `is_empty`, `remove_first`, `first`,
  `get_at` or `clear` (any other function of `List`, `==` and the `equals` a list is given included, reads or
  writes its items by position from the first, so it leaves the family as written), when none of its lists is
  tainted (the same rule as for sets: a foreign call, a function value, an unfollowed call through a `type`, a
  union or a shape, the receiver of a function taken as a value), when no list or dictionary holds its lists as
  items (the functions of `List` and `Dictionary` are not walked, and one of them, `contains` or `equals` of the
  outer list, would read an inner list from its first slot), and when no code that may run at once with other code
  takes from it, clears it or appends to it (what runs at once is the set proof's; a list a band's pass made
  itself does not count, as for sets). Reading from code run at once is left to the rule that already holds for
  the plain list.
- **Buys**: [a list used as a queue keeps where it starts](OPTIMIZATIONS.md#a-list-used-as-a-queue-keeps-where-it-starts):
  it marks each `count`, `is_empty`, `remove_first`, `first`, `get_at` and `clear` of the family
  (`Call.is_on_a_queue`). `append` is not marked: it writes past the last item, as written.
- **Falls back**: the list as written, each `remove_first` moving every item behind it; nothing is refused.
- **Lives in**: `proofs/set_lists` (`Places.is_a_queue`, `Proof.note_a_queue_use`), read by the high pass
  `queued_lists` right after `indexed_lists`.
- **Checked by**: tests/a_list_used_as_a_queue_takes_from_its_front (a million pops take linear time, a queue of
  objects lets go of each, and a list read by `each` or held in another list answers as before).

## Threads and locks

The rules are in [concurrency.md](../spite_documentation/concurrency.md) and, for the counts,
[memory.md](../spite_documentation/memory.md).

### Calls that share nothing written

- **Status**: partly built (spite_compiler#218).
- **Rule**: in a straight run of declarations `var name = receiver.function(arguments)`, a call is quiet work when
  its receiver is `this` or an attribute of `this`, its arguments and answer are numbers, and its function, through
  every function it calls, belongs to an ordinary class of the program or to the entry class (no singleton), takes
  and answers only numbers, writes only its own locals, reads only its parameters and locals, calls only functions of
  `this`, and holds no object, text or list, no attribute, no fallback (it writes the fallback ring), no foreign call or
  function value, and no recursion. It may halt (D1747): a block that ends the program (a `crash` and its report),
  whole-number arithmetic that keeps its overflow or divisor check, and a narrowing of one number into another.
  Each quiet declaration whose work may halt is marked too (`Declare.quiet_work_may_halt`), found by proving it again
  with nothing that halts allowed. Two quiet calls in a
  row are independent when the later one's arguments read no name the earlier ones of the run declare; neither can
  see the other, since neither writes anything another reads. The proof marks each quiet declaration
  (`Declare.is_quiet_work`) and each that stands apart from the whole run before it
  (`Declare.stands_apart_from_the_run_before`).
- **Buys**: [independent calls in a row run at once](OPTIMIZATIONS.md#independent-calls-in-a-row-run-at-once).
- **Missing**: every other kind of statement (calls answering nothing, attribute and list writes kept apart, output
  kept in order, statements that are not side by side) and work found by the data it touches rather than by call
  (spite_compiler#242).
- **Falls back**: the calls run in order, as written.
- **Lives in**: the speed proof `proofs/independent_work`, registered among the high passes right after
  `banded_loops`; the high pass `overlapped_work` right after it only acts on its marks.
- **Checked by**: tests/overlapped_work, tests/overlapped_work_runs_at_once, tests/overlapped_work_crashes,
  tests/overlapped_work_halts.

### Classes in a list that share nothing written

- **Status**: missing. **Falls back**: a plain loop. **Checked by**: tests/row_of_classes (output only).

### Passes that write only their own item

- **Status**: partly built.
- **Rule**: every pass of `list.each_f()` writes only its own element and reads nothing another pass writes, so the
  passes run in bands.
- **Missing**: `Vector`; writes other than the element's number and enum attributes; calls other than its own
  number functions; a kept thread pool.
- **Falls back**: the loop in order.
- **Lives in**: embedded, the high pass `high_optimization_passes/banded_loops` (`pass_weights.spite`).
- **Checked by**: tests/band_passes, tests/banded_pass_halts (a pass that halts prints what came before the loop
  and nothing after it, as running in order does, spite_compiler#222).

### A pass whose inputs did not change is skipped in a fixed-point loop

- **Status**: built (spite_compiler#421): the five obligations below are proved, the optimisation report names the
  first that fails for each loop, and a production build runs each loop that meets them as a
  [worklist](OPTIMIZATIONS.md#a-fixed-point-loop-revisits-only-the-passes-whose-inputs-changed).
- **Rule**: in `changed = true; while changed { changed = false; list.each(f) }` (`f` a function of the loop's class,
  taken on `this`), the pass `f(item)` is skipped when nothing it reads has changed since its last run, and every
  other pass runs in list order, so writes and their order stay as written: a skipped pass would read the same
  values, take the same path and write what is already there. Which passes read what is decided while compiling
  (no table filled while the loop runs, no check choosing a path; Mortaro, 2026-11-13). D2270 lets the compiler
  build, once before the loop, the reverse of the relation the passes list their callees in, and revisit a pass
  only when it is new since the loop last ran, or it or a callee it listed changed its own entries. The pass
  group is `f` and every function of its class it reaches on `this`, called or taken as a value; a call on
  another object of the class refuses the loop. Five obligations, each proved from the code on every compilation
  (no declared or trusted law; when one fails the loop runs as written):
  1. [every key a pass reads another item's entries under is one it listed](#a-key-a-pass-reads-under-is-one-it-listed);
  2. [the list the passes add new items to is drained before the loop](#a-pass-adds-new-items-only-before-a-fixed-point-loop);
  3. [what a pass writes for itself is scratch or put back](#state-every-pass-writes-before-reading-is-dead-after-a-fixed-point-loop);
  4. [a pass changes what others read only through its own entries](#a-pass-changes-what-others-read-only-through-its-own-entries);
  5. no pass may take a `fallback`: a skipped pass would have written the fallback ring, which a later crash
     prints (D1747). A loop that fails only this one still runs as a worklist, which writes one ring line
     (`spite.skipped`) after each round that skipped a pass, so the crash report says passes were left out.
- **Missing**: for `Facts.study` the report names (1) the bound on the search, spent by round 6, (4)
  `read_function` handing on `bodies`, which the [write facts](#whether-a-function-writes-a-parameter) say the
  passes write (storing a value counts as writing it, and `List.append` stores; so a function's body counts as loop
  state), and (5) the `fallback`s every pass takes, which the worklist answers with its `spite.skipped` line.
  `ExactSums.study` (`vector_loops`) joins its arguments' facts into its callee's parameter facts, so it
  reads the callee's state to join into it; skipping is right only if `Exact.joined` absorbs a fact it has joined
  before, which a later batch proves from `Exact.joined`.
  Measured by hand on one self-build round (batch w421b, the loop rewritten in a probe copy only): 2 Facts
  objects, 6,669 calls, 28,017 passes instead of 22,442,574, `pending` never grew in the loop, and the built
  compiler was byte-identical. `--check` of the compiler took 30.0 s instead of 45.4 s.
- **Falls back**: every pass runs every round. The optimisation report lists each such loop under "Fixed-point
  loops that run every pass", with the first refusal of each obligation that fails.
- **Lives in**: `proofs/fixpoint_loops` (`LoopShape` finds the loop, `PassGroup` the passes, `Scratch` proves (3),
  `StateUses` with `ListedKeys` proves (1), (2), (4) and (5), `LoopStudy` gathers them), run first among the high
  passes.
- **Checked by**: tests/fixpoint_loops_reported (one loop meeting every obligation, and one refused by each),
  tests/fixpoint_rounds, tests/fixpoint_shared_writes, tests/fixpoint_callers (output only).

### A key a pass reads under is one it listed

- **Status**: built (spite_compiler#421), for the report.
- **Rule**: state other passes read (an attribute a pass reads through `contains` outside the test before an
  `append`, or an entry of a `Dictionary` it reads) is read only under the pass's own item (an attribute every pass
  sets to its item first, or the item itself) or under a key the pass has listed by then: an `append` to the entry
  of a `Dictionary` under its own item, after `if not entry.contains(key)` or in it, lists `key`. A key is followed as
  a symbol of the function's parameters and of what the loop does not change (`function.key()` of a parameter); a
  function that lists its parameter on every way out lists the argument for its caller, and a key listed at every
  call of a function is listed in it. A text key whose own item is told apart from another's only by the separator
  after it (`"{key}|{slot}"`) is refused too: no proof shows a key never holds the separator.
  - **What a function cannot show its callers show.** A read under a key a function names only through its
    parameters (`lists_a_return(key, slot)` reading `returned[key]`) is a requirement on the function, checked at
    every call inside the passes with the arguments put in (a call from outside the passes runs outside the loop);
    a parameter passed `null` meets any requirement about it. Inside the function its own requirements hold (a recursive call is shown
    from them), and a function that shows a need only through them keeps them for the next round, so a requirement
    is not dropped by the round it made true. A read under the
    pass's own item needs no listing wherever the item is handed. A need that a key a parameter names is listed is
    passed to the callers as it is; only a deeper one is widened to a walk. What a function leaves for its callers
    keeps facts at most two list elements deep (`node.children[*].children[*]`), so a recursive walk's summary stops
    growing; a deeper fact follows from the walk's summary when it is asked.
  - **Two walks of one tree.** A call `walk(value)` of a pass function leaves the fact that `walk` ran on `value`.
    For a walker that tests its parameter's class (a `switch`), the facts it leaves on every way out where the
    parameter is of class `C` are its summary for `C` (an arm's facts survive the join of the chain as facts that
    hold where the value is of that class). Where a value's class is known (its parameter's class, or a class test
    around it), that it was walked gives the summary for its class, so `look(value)` before `roots(value)` lists
    the key of every call `roots` meets: `look` lists `call.function.key()` for a `Call` and walks its receiver and
    each argument, and `each(look_present)` walks every element of a list. A requirement a function meets only for
    one class of its parameter is passed to its callers for that class only; one that grows through a recursion is
    widened to "this parameter was walked", which is what the walk's summary repeats.
  - A local assigned again, or whose value has no symbol, is its own symbol, and what was listed of it is
    dropped when it is assigned and at the start of a loop that assigns it.
  - The search is bounded: at most 400 facts follow from what a point lists, and at most 5,000 such closures are
    worked out for one loop. Past that nothing more follows, and the loop is refused under (1), so a proof that would
    take too long only keeps the loop as written. A proof whose summaries still change after 64 rounds is refused
    under (1) too; the report names which bound stopped it, before any refusal found on the way.
- **Falls back**: the loop runs every pass. **Lives in**: `proofs/fixpoint_loops/listed_keys.spite`,
  `state_uses.spite`. **Checked by**: tests/fixpoint_loops_reported.

### A pass adds new items only before a fixed-point loop

- **Status**: built (spite_compiler#421), for the report.
- **Rule**: an `append` to the list the function drains before the loop
  (`while not waiting.is_empty() { key = waiting.remove_last(); if not list.contains(key) { list.append(key); f(key) } }`)
  sits under `if not list.contains(key) and ...` with the rest of the condition reading only what the loop does
  not change, and nothing else adds to or replaces the loop's list. A pass reads only its item, what the loop does
  not change and the entries of (1), so a pass run again with nothing changed meets the keys it met when the drain
  ran it, every one of them already in the list: the `append` never runs inside the loop.
- **Falls back**: the loop runs every pass. **Lives in**: `proofs/fixpoint_loops/loop_study.spite`,
  `state_uses.spite`. **Checked by**: tests/fixpoint_loops_reported.

### A pass changes what others read only through its own entries

- **Status**: built (spite_compiler#421), for the report.
- **Rule**: every attribute the passes write ([whether a function writes a parameter](#whether-a-function-writes-a-parameter))
  is scratch or put back (3), the loop's flag, or loop state written only as: an `append` under
  `if not same.contains(value)` (or after `fallback not same.contains(value)`), a new list stored into a
  `Dictionary` entry found missing, or anything inside a block that adds the pass's own entry (keyed by its item)
  after such a test and sets the flag; that block runs once for each entry. State other passes read is changed only
  inside such a block, so every change of what another pass reads sets the flag and names its own item. A new empty
  list stored into the pass's own entry found missing belongs to the block after it, in the same block of statements
  with no `return` between, that binds that entry and tests `if not entry.contains(value)` before appending `value`
  and setting the flag: on the way that made the entry, the entry is empty, so the test is true and the flag is set
  (`if not marks[current_key] { marks[current_key] = List<String>() }` before `note`'s append). A new object
  stored into the pass's own entry found missing by an `if` of the pass function itself, with no `return` before
  it, is made on the item's first pass, which the drain runs (2): in the loop the entry is always there, and the
  loop's first round runs every pass after the drain. The flag is
  set only there and never read by a pass, and no pass hands the loop's state to anything else.
- **Falls back**: the loop runs every pass. **Lives in**: `proofs/fixpoint_loops/state_uses.spite`,
  `own_entries.spite`.
  **Checked by**: tests/fixpoint_loops_reported.

### A one-entry memo answers by its key alone

- **Status**: missing (spite_compiler#421).
- **Rule**: a pair of attributes `key` and `answer` used only as `if key != asked { answer = made_from(...); key = asked }`
  is a memo: reading it is not a read of loop state, and writing it is not a change, when what fills `answer`
  reads only state the loop does not write and values the caller names by `asked` (in `Holders.keys_of`,
  `defined_function` and `definition_lists`, filled from `program.lowered_functions[function_index]`, passed with
  its own index by every caller).
- **Missing**: all of it. **Falls back**: the memo is loop state, so every pass that reaches it reads what the pass
  before wrote. **Checked by**: tests/fixpoint_rounds (`remembered_for` and `remembered_weight`).

### State every pass writes before reading is dead after a fixed-point loop

- **Status**: built (spite_compiler#421), for the report: `proofs/fixpoint_loops/scratch.spite`. An attribute every
  pass writes only between `var saved = this.name` and `this.name = saved`, with no return between, is put back.
- **Rule**: an attribute every path of a pass writes before it reads it (`ExactSums.local_wholes`, `is_local`,
  `current`, `Operands.defines`; `Facts.current_key`, `aliases`, `held_locals`, `moved_locals`) carries nothing from
  one pass to the next, so it is not loop state, when nothing after the loop reads it before writing it again.
  Proved over the pass group: every read of the attribute follows a write on every way to it, counting at the
  start of a function only what every call of it (a value taken counts as a call) has written, and no function
  outside the passes reads it. A read that is only the object of a call whose function never uses its object (no
  `this` in its body, like `aliases.add_all(found, slots)`) reads nothing the attribute holds.
- **Missing**: the worklist that uses it. **Falls back**: the attribute is loop state written by every pass, so
  every pass marks every other. **Checked by**: tests/fixpoint_rounds (`visiting`, read after the loop),
  tests/fixpoint_loops_reported.

### Passes that write only what they alone reach

- **Status**: partly built (spite_compiler#411).
- **Rule**: a pass of `list.each_f()` that the number rule above refuses still runs in bands when every value it
  handles, through every function it calls (the library's included) and every constructor and attribute defaults
  of what it makes, has a known origin, and it writes only through values that are its own. A value is made in the
  pass (an object or a list it makes), the element itself, or shared (anything else: a text written in the
  source, an attribute of the element or of anything shared, what a shared list holds). A write of an attribute,
  and a write the compiler supplies for a list or a buffer (`_write_value`, `_write_*_at`, `_forget_value`,
  `_reserve`), goes only to the element or to what the pass made. What a pass reads back from an attribute of
  something it made is what any pass stored there, joined, so a shared value kept in a fresh list is read back
  shared. A shared value that could be an element (of the element's class, a union, a shape or a function value)
  refuses the pass, so no pass reads another's element. Each function is studied once for each origin of its
  receiver and arguments; the stores are joined over the whole pass until they settle. A taken `fallback`, and any
  [call that only changes a singleton](#a-call-that-only-changes-a-singleton-waits-for-the-join), is no use of
  it. Refused: any other use of a singleton, a foreign call, a function value, a call
  through a shape, a wait or a handle, recursion, and a function the compiler supplies outside that list. A block
  that only ends the program (a `crash` and its report) is not studied: the pass may halt (D1747).
  A `contains` of a shared list stays a read: [a list used only as a set](#a-list-used-only-as-a-set) keeps no
  index for a list that code run at once searches, unless the pass made that list itself. In a loop over a list's
  positions the pass may also write its own slot of the walked list, and, for a [walk given a named
  function](OPTIMIZATIONS.md#a-walk-given-a-named-function-runs-in-bands) that is a `map`, its own slot of the
  answer list the compiler made just before the loop (`set_at` at the counter): no other code holds that list yet.
- **Buys**: [bands](OPTIMIZATIONS.md#a-loop-whose-passes-write-only-their-own-item-runs-in-bands) for a pass that
  makes objects, lists and texts per element and writes any attribute of its element.
- **Missing** (spite_compiler#411): writes through objects the element alone reaches (a run-time walk that every
  one is held once), reading singletons that never change, function values, the compiler's
  own form of a loop over a list's positions that hands each item to a fresh worker and writes its answer back
  to the item's slot, and appends to shared lists joined in item order.
- **Falls back**: the loop in order, as written. A loop over a list's positions heavy enough for bands that the
  proof refuses is listed by `--optimization-report` under "Loops run in order", with the first thing that refused
  it and the function it was in (and the program's own function that reached it, when that one is the library's).
- **Lives in**: `high_optimization_passes/banded_loops/owned/writes.spite`, tried by the high pass `banded_loops` (and by `position_loops.spite` for a loop over positions)
  when `pass_weights.spite` refuses; the pass is weighed as [calls in a row](OPTIMIZATIONS.md#independent-calls-in-a-row-run-at-once)
  weigh theirs (`overlapped_work/work_weights.spite`), every function it reaches included.
- **Checked by**: tests/band_passes_that_make_objects, tests/loops_run_in_order_reported (the report names a
  pass's fallback and a write into a list the pass does not own).

### An object made for its owner is told apart

- **Status**: missing. **Falls back**: nothing runs at once, so nothing depends on it. **Checked by**: none.

### No other thread counts a class

- **Status**: built.
- **Rule**: code that can run on another thread is every function a `Parallel` or a `Concurrent` starts (a band of
  a banded loop among them: the compiler starts it with the same IR node), every function those call, every constructor and attribute defaults of what they make, and, where they call a function
  value, every function that can flow into it ([A call through a function value reaches what flows into it](#a-call-through-a-function-value-reaches-what-flows-into-it), the one `Waits.reach`). A class is counted by another thread when that code names a
  value, a local, a parameter, an answer or an attribute of it, or of anything that holds it (an attribute, a list's
  or a dictionary's items, a union's member, a shape's filler); a function value there counts every class whose
  function is taken as a value, and a union or shape whose members are not known counts every class. A program that
  makes a `ForeignCallback` counts every class atomically.
  A band of a loop over a list's positions is walked on its own, and leaves out the classes its proof
  ([passes that write only what they alone reach](#passes-that-write-only-what-they-alone-reach)) saw only as
  objects the pass made (`Writes.fresh_classes`), less every class a value the pass did not make, or a write
  through its item, can reach (`Writes.held_types`, followed through attributes, list items, union members and
  shape fillers); a block that only ends the program counts every class it names.
- **Buys**: [plain counts](OPTIMIZATIONS.md#plain-counts-where-no-other-thread-counts-a-class) for every other
  class whose objects' class is known where they are counted.
- **Falls back**: an atomic count wherever the class is not known while compiling, or another thread may count it.
- **Lives in**: `proofs/no_thread_counts`, registered among the high passes right after `singleton_locks`, whose
  walk it reads; it records `HighProgram.thread_counted_classes`.
- **Checked by**: tests/plain_counts, tests/thread_counted_classes (output only), tests/plain_counts_in_bands
  (a class only a band's passes make takes no locked count, read from the low representation).

### A function only one thread runs counts plainly

- **Status**: built.
- **Rule**: a function runs alone when no code that may run at once with other code reaches it, by the walk of
  [a list used only as a set](#a-list-used-only-as-a-set) (`high_intermediary_representation/run_at_once.spite`,
  with `reaches_only_handed_values` off, so a function run at once that calls through its parameter reaches every
  function the program hands to it anywhere, not only what the calls run at once hand it as D2290 lets the set walk do):
  not a function the compiler starts on the pool, nor one they reach, nor a `drop`, nor a function that starts work
  itself. Such a function only ever runs while no other thread the compiler made runs: every start is joined in the
  block that made it, and the join waits for the work and everything it let go, so what the bands counted is
  settled before the function goes on. So every count it takes or lets go, of any class, a union, a shape or a
  value whose class is not known, is plain. It holds for the whole program only when nothing else can run beside
  it: no `ForeignCallback` (C may call it on a thread of its own), no start whose join is not in its own block (the
  work may outlive the function that started it), and no interactive build (the prompt and the reloader start
  threads of their own).
  The lowering then checks the rule against what it wrote: from every function that does not run alone (the
  functions the compiler writes itself among them, but `_start`, which runs before any thread), it follows every
  call, function address and thread start it wrote; a function counted plainly that one of those reaches is
  counted atomically again, and so on from it, so a call the lowering adds that the walk did not see never runs a
  plain count beside another thread. A band's `<key>$logged` copy
  ([a call that only changes a singleton waits for the join](OPTIMIZATIONS.md#a-call-that-only-changes-a-singleton-waits-for-the-join))
  never counts alone, whatever its function's mark: only bands call it, and they run at once.
  A function both kinds of code call is written twice: from every function that runs alone (and `_start`, which
  runs before any thread), each direct call the generator writes to a function that does not run alone reaches a
  copy of it, `<key>$alone`, written from the same low function with no `lock` on its count updates (a retain, and
  a count a release takes down), whose own calls reach copies the same way. A function that starts work (a call of
  `_pool_submit` or a thread start), a resumable step and the end of a thread get no copy: the code that calls them
  runs alone again once they answer. A function value always points to the copy with locked counts, and a stop's
  words name the function as written.
- **Buys**: [plain counts in code no other thread runs](OPTIMIZATIONS.md#a-function-only-one-thread-runs-counts-plainly).
- **Missing**: inside a band, an object made and let go there, or held once through its item, still counts
  atomically unless its class does not reach another thread
  ([a class only a band's passes make](OPTIMIZATIONS.md#a-class-only-a-bands-passes-make-is-counted-plainly)).
- **Falls back**: the counts of [no other thread counts a class](#no-other-thread-counts-a-class).
- **Lives in**: the proof `proofs/alone_counts`, registered last among the high passes, which marks
  `HighFunction.runs_alone`; the lowering (`counting.spite`) counts plainly where `FunctionLoweringState.counts_alone`
  holds, and `lowering/alone_counts.spite` checks the calls it wrote; the copies are
  `low_intermediary_representation/alone_copies.spite`, written by the emitter after every other function.
- **Checked by**: tests/plain_counts_alone (a function only the program's thread runs lets go of a class the bands
  count without a locked count, while one the bands call too keeps its locked counts; read from the low
  representation), tests/set_searched_in_bands, tests/band_passes (the same output on every run).

### What one of the calls run at once counts

- **Status**: missing. **Falls back**: atomic counts once threads exist. **Checked by**: none.

### Objects of a class made on one thread

- **Status**: missing.
- **Falls back**: blocks come from each thread's own size lists, through a call.
- **Checked by**: tests/class_pools, tests/threaded_class_objects (output only).

### A copy nothing changes is the original

- **Status**: built.
- **Rule**: while a `copy()` or `deep_copy()` kept in a `var` lives, nothing writes anything (no attribute, no list,
  no buffer's bytes, in its statements or in what they call), nothing of it outlives its block, and nothing in the
  program asks a copied class which object it is (`===`, `!==` or another comparison of addresses; the
  `equals` a class is given compares attributes and is not read for this); the copied classes have no `drop()`, no back reference and no
  cycle ([memory.md](https://github.com/Spite-Language/spite_documentation/blob/master/memory.md)).
- **Buys**: the copy is the original, counted once more: no object is made and none let go
  ([OPTIMIZATIONS.md](OPTIMIZATIONS.md#a-deep-copy-nothing-changes-is-the-original)).
- **Falls back**: the copy, as written: a write anywhere while it lives, a call whose effects are not known, a copy
  kept or answered, a comparison of a copied class anywhere, threads, work or callbacks, an interactive build.
  Nothing is an error, and nothing changes in what the program prints.
- **Lives in**: the speed proof `proofs/copies_nothing_changes`, registered among the high passes right after
  `no_thread_counts` (it reads what each call may assign, `HighProgram.assignments`, and the waits), which marks the
  declaration (`Declare.shares_the_original`); the high pass `shared_copies` right after it only acts on the mark.
- **Checked by**: tests/shared_copies (output only).

### A fused chain leaves its first list

- **Status**: built.
- **Rule**: no member a chain's steps run (a `filter_`, `map_` or `find_by_` step, or the last step) reaches, through
  everything it calls, a write of the chained list's class: its slots (`_write_value`, `_forget_value`), its growth or
  any of its attributes (`_length` among them). The writes are those `HighIntermediaryRepresentation.Assignments`
  gathers, keyed by class, so a member that writes any list of that class counts. A member read as an attribute writes
  nothing (spite_compiler#240).
- **Buys**: the chain runs as one loop over the first list read in place
  ([OPTIMIZATIONS.md](OPTIMIZATIONS.md#a-chain-of-filter_-steps-runs-as-one-loop)).
- **Falls back**: each step on its own copy, as written, and the optimisation report lists the chain under "Chains run
  step by step" naming the member. Nothing is an error, and the output is the step-by-step output.
- **Lives in**: `proofs/chains_leave_their_list`, asked by the high pass `fused_chains` for each chain it would fuse;
  it reads the program's assignments itself, the first time a chain has a member function, since `call_assignments`
  runs later.
- **Checked by**: tests/fused_chain_changes_its_list.

### Which singletons another thread reaches

- **Status**: built.
- **Rule**: walk the calls from every function the pool can run, and from every function handed to C
  as a `ForeignCallback`, which C may call on a thread of its own (D1137); a reached singleton is made safe, an
  unreached one takes no lock. A reached function that reads or writes an attribute of a singleton of the program
  directly, from another class, reaches that singleton too (D1138).
- **Falls back**: locked.
- **Lives in**: `high_intermediary_representation/waits.spite`, recorded by the high pass `singleton_locks`.
- **Checked by**: tests/foreign_callbacks.

### No other thread touches a singleton

- **Status**: missing (the second walk over the tree-shaken program).
- **Falls back**: the form the first walk chose.
- **Checked by**: none.

### Read-only and atomic singletons

- **Status**: built.
- **Rule**: a singleton nothing changes after it is made takes no lock; one whose changing attributes are numbers
  touched once per function, outside loops, is atomic. In a singleton that keeps its lock, a whole number or `Boolean`
  attribute that each of its functions writes at most once, outside loops, not again through another of its
  functions and not beside a call through a function value or a `type`, is atomic on its own: it is never seen half
  changed, so a read of it from another class takes no lock.
- **Buys**: no lock for the singleton, or for each read of an attribute atomic on its own from another class.
- **Falls back**: the whole singleton takes its lock; a write from another class to an attribute atomic on its own
  still takes it, around the whole statement.
- **Lives in**: `high_intermediary_representation/singleton_forms.spite` and `waits.spite`, recorded by the high pass
  `singleton_locks`; the attributes atomic on their own by the proof `proofs/lone_atomic_attributes`, registered among
  the high passes right after `singleton_locks` (`HighProgram.lone_atomic_attributes`), read by the lowering
  (`singletons.spite`, `reads_under_the_lock`). Not in the inspectable builds.
- **Checked by**: tests/singleton_forms, tests/singleton_lock_calls, tests/lone_atomic_counter,
  tests/steady_singleton_reads (output only).

### A call that only changes a singleton waits for the join

- **Status**: built for calls from bands (spite_compiler#441, D2210, D2211).
- **Rule**: in a pass the band proof studies, a call is written down instead of made when its receiver is a
  singleton made with no arguments, its function answers nothing and is not a constructor, and each of its
  arguments (at most two) is a text written in the source, a whole number, a `Boolean` or an enum. The band
  refuses every other use of a singleton, so nothing a band runs can read what such a call changes, and the
  arguments need no count. A band chunk's calls are replayed in the order of the list's positions after the join,
  so the singleton sees the calls in the order running in order makes them. A pass the number rule bands
  (`pass_weights.spite`) calls no singleton but the fallback ring, through its `fallback`s, whose site texts are
  written in the source. The band calls copies of the functions it reaches (`<key>$logged`), and only the copies
  write the call down; every function a band can reach the call from is copied, reading the lowered calls, with a
  call through a function value taken to reach every function made a value, whose value made in a copy names the
  copy. Code outside bands is lowered as written.
- **Buys**: [bands for passes that take fallbacks](OPTIMIZATIONS.md#a-call-that-only-changes-a-singleton-waits-for-the-join),
  and no lock for a singleton only bands reach this way: the walk of [which singletons another thread
  reaches](#which-singletons-another-thread-reaches) stops at such a function from a band, after every other start
  is walked whole.
- **Missing**: calls from overlapped work and `Parallel` (they keep the lock); arguments other than numbers and
  texts written in the source; a singleton split into one per group of attributes its callers use apart (D2210).
- **Falls back**: the band refuses the pass, which runs in order.
- **Lives in**: `high_optimization_passes/banded_loops/owned/writes.spite` (`is_a_deferred_call`),
  `banded_loops/pass.spite` (`keep_the_fallback_ring`), `high_intermediary_representation/waits.spite`
  (`reach_from_a_band`), the lowering (`band_copies.spite`, `deferred_writing.spite`).
- **Checked by**: tests/band_fallbacks_replayed, tests/band_fallbacks_traced, tests/band_singleton_calls_replayed.

### A function that touches no changing state takes no lock

- **Status**: partly built.
- **Rule**: a function that reads or writes no changing attribute, and calls nothing that does, runs unlocked; a
  call from a locked function to another of the same singleton goes to its unlocked body.
  A read of a number, `Boolean` or enum attribute of its own that nothing assigns after the singleton is made is no
  touch: it holds the same value for the rest of the program.
- **Missing**: a call between two locked functions takes the lock again.
- **Falls back**: the lock, taken again by its owner. A lock that would wait forever is still judged by the
  attributes a function names, so a function naming an attribute nothing changes is
  refused there as before.
- **Lives in**: `high_intermediary_representation/waits.spite` (`touch_what_reads_a_changing_attribute`),
  `function_lowering.spite` (`is_locked_here`), `calls.spite` (`lower_call`).
- **Checked by**: tests/singleton_function_values, tests/steady_singleton_reads
  (output only).

### Reading functions share the lock

- **Status**: partly built (D988): only for a counted loop that holds the lock.
- **Falls back**: the lock alone.
- **Lives in**: `high_intermediary_representation/waits.spite` and `coarse_loops.spite`.
- **Checked by**: tests/singleton_reads.

### A counted loop takes a singleton's lock once

- **Status**: built.
- **Rule**: a counted `while` that calls only one singleton's functions and plain helpers, and reaches no wait,
  start or other lock, takes the lock once.
- **Falls back**: a lock per call.
- **Lives in**: `high_intermediary_representation/coarse_loops.spite` and `waits.spite`.
- **Checked by**: tests/coarse_locks.

### A loop that starts no task tests for tasks once

- **Status**: missing. **Falls back**: the task count is tested on every call. **Checked by**: none.

### No attribute is read past the lock

- **Status**: partly built (D1138, D1254).
- **Rule**: no attribute of a locked singleton is read or written directly from another class, except a lone atomic
  one, without its lock.
- **How**: the lowering takes the singleton's lock (re-entered by the thread that holds it) around a load of a
  locked singleton's attribute from a function of another class, and around the whole statement that assigns one,
  so `tally.total = tally.total + 1` from another class adds once per run. An attribute nothing assigns after the singleton is
  made (outside its constructor and defaults) is read with no lock, since it holds the same value for the rest of
  the program. A counted attribute (an object, a list, a text) read this way is counted before the lock is let go,
  so a write on another thread cannot let it go between the load and the count (D1254).
- **Missing**: the old compiler's plain attributes under the lock and atomic attributes are not built.
- **Lives in**: `low_intermediary_representation/lowering/singletons.spite` (`locks_from_outside`), reading
  `waits.spite` (`is_a_locked_class`).
- **Checked by**: tests/singleton_outside_writes.

### A loop that can never end is an error

- **Status**: partly built.
- **Rule**: every `while true` is refused, since a loop states the condition it runs under (D1746, "A condition
  known while compiling is an error"). A loop whose condition reads only locals
  (and parameters) that nothing inside it assigns, and that has no `return`, `fallback` or `crash`, is endless too:
  when it also calls nothing it is refused on its own ("'while running' never ends: nothing inside it changes
  'running', ..."). A condition reading an attribute, a member or a call is not judged.
- **Missing**: a call through a function value, a `type` or a union is not followed.
- **Missing**: a loop on an attribute nothing in it changes is not read as endless, since another thread may set it.
- **Falls back**: refused, "'while true' is decided while compiling and is always true here: ...".
- **Lives in**: `statements.spite` (`note_a_decided_condition`), `validators/abstract_syntax_tree/unchanged_loop`
- **Checked by**: conformance/spinning_loop, conformance/unchanged_loop; tests/parallel_loop_that_leaves.

### A write to an object only this function holds must be read

- **Status**: built.
- **Rule**: a write to a local only this function holds, never read after it, is refused
  ([failure.md](../spite_documentation/failure.md#nothing-fails-silently)). The local holds a constructor's result,
  a copy, or the answer of a function (its own class's, `this`'s or another object's, through any number of calls) whose
  every `return` is such a result or a local made so that it only reads or writes through; the last whole
  assignment before the write (`made = Tally()`) says what it holds. A write inside a branch of an `if` or a
  `switch` to a local an outer block made is judged the same way, when nothing after it in any block around it
  names the local and nothing from the declaration to the write (the conditions and the other branches included)
  can let the object go. A loop between them is crossed only when the loop names the local just to write it
  (`tally.count = round`, `first = round` for a local read from a list item); any other mention in the loop may be
  its next pass reading the write.
- **Falls back**: not refused for a library class's answer or a loop that reads the local.
- **Lives in**: the proof `proofs/lost_writes`, judging every assignment the builder recorded (a `StatementSite`),
  and `validators/high_intermediary_representation/lost_write`, handed whether anything lets the object go.
- **Checked by**: conformance/lost_writes, conformance/lost_write_in_a_branch, conformance/lost_write_in_a_loop,
  conformance/lost_item_in_a_loop, conformance/lost_write_answered_elsewhere, conformance/lost_write_after_a_new_object,
  conformance/lost_write_made_by_a_function, conformance/memory_replaced_depth_5 (an item answered through five calls);
  tests/lost_writes_read_later keeps writes that are read.

### A name read from a list, assigned and never read, is an error

- **Status**: built.
- **Rule**: a local read from a list item, then assigned as its last mention, is refused: the list still holds the
  old item ([memory.md](../spite_documentation/memory.md#a-name-read-from-a-list-names-the-item-until-you-assign-it)).
- **Lives in**: the proof `proofs/lost_writes` (`check_a_replaced_item`), and
  `validators/high_intermediary_representation/lost_write`, handed whether the local still holds the item.
- **Checked by**: conformance/replaced_items, conformance/memory_replaced_branch,
  conformance/memory_replaced_answered, conformance/memory_replaced_unwritten; tests/memory_replaced_allowed.

### Which calls suspend work the compiler starts

- **Status**: built.
- **Rule**: a function the compiler starts as a state machine (a wait in a frame, reads in a row) that can wait, and
  every waiting function it calls, gets a resumable copy.
- **Falls back**: a wait the study does not see as such runs the event loop in place.
- **Lives in**: `high_intermediary_representation/waits.spite`, `lowering/machine_writing.spite`.
- **Checked by**: tests/frame_waits, tests/frame_waits_kept.

### A wait in a frame is started

- **Status**: built.
- **Rule**: in a loop that sleeps, a call with no arguments and no answer that can wait is started as a
  state machine of the compiler's own, unless either side writes back a value read before a wait
  ([concurrency.md](../spite_documentation/concurrency.md#a-wait-in-a-frame-does-not-hold-the-frame)).
- **Falls back**: it waits where it is written, listed under "Waits that hold the frame".
- **Lives in**: `high_intermediary_representation/building/frame_starts.spite`.
- **Checked by**: tests/frame_waits, tests/frame_waits_kept.

### Reads in a row are independent

- **Status**: missing. **Falls back**: the reads run one after another. **Checked by**: tests/overlapped_reads
  (output only).

## Other refusals built on an analysis

### Unused is an error

- **Status**: built.
- **Rule**: a name, parameter or attribute only written and never read is refused
  ([style.md](../spite_documentation/style.md#nothing-unused)). An attribute is read when a built function
  reads it, counted for the class that owns it (every `AttributeRead` of the high representation, whatever made
  it: the program's code, a template's walk, a writer of JSON or binary, `to_debug`), so another class's attribute
  of the same name never hides it. A function no call reaches counts the same way, from the functions
  `Builder.check_the_unreached` builds before it puts them back (`HighProgram.checked_functions`). Code the
  builder does not build still counts from the syntax tree: a bare name as its own class's attribute, and `x.name`
  by name for every class, while a call `x.name()` counts only for an attribute holding a function, so an
  uncalled `list.count()` cannot hide a program's unread `count`; that is a function the unreached check skips (a generic class's, one taking a
  function, a shape or a walked member), an attribute default of a class never made, and a
  whole function from which the builder folded a branch away (it records each one, `Context.folded_functions`).
  Standard library code the builder neither built nor folded counts no `x.name`: it never runs, and the library's
  own attributes are not checked, so its uncalled `other.red` cannot hide a program's unread `red`. Library code the builder
  folded counts no `x.name` either: library code names only library classes and reaches a program's class only
  through a copy made for it, which is built and counted by type. Such an `x.name` in a generic class of the program
  counts only for the classes that template reaches (`proofs/every_attribute_is_read/template_reach.spite`): the
  bound types of its copies, the classes its file names, and, from each of those, the classes its attributes,
  parameters and answers name. An `x.name` on `.attributes[...]` is a
  `Spite.Attribute`'s own value and counts for no attribute. A member of a shape a class fills is read. In a folder the
  program loads only singleton bindings are checked, counting reads from inside that folder.
- **Falls back**: an unread attribute is refused (`the attribute 'label' is never read: remove it`).
- **Lives in**: `validators/abstract_syntax_tree/unused_names`, and the proof `proofs/every_attribute_is_read`
  for attributes, which hands what it found, and whether its fix removed it, to
  `validators/high_intermediary_representation/read_attribute`.
- **Checked by**: conformance/unused_names, written_not_read, unused_attributes, attribute_read_in_another_class,
  loaded_singleton_unread, template_unused_attribute, template_unused_function,
  attribute_hidden_by_an_uncalled_read, attribute_hidden_by_an_uncalled_library_read,
  attribute_hidden_by_an_uncalled_call, attribute_hidden_by_a_library_template,
  attribute_hidden_by_a_program_template; tests/attribute_read_by_an_uncalled_function,
  attribute_read_by_an_uncalled_template.

### A constructed object must be kept and used

- **Status**: built.
- **Rule**: a construction written as a statement of its own is refused
  ([classes_and_files.md](../spite_documentation/classes_and_files.md#a-constructed-object-is-kept-and-used)).
- **Lives in**: `validators/abstract_syntax_tree/dropped_construction`.
- **Checked by**: conformance/dropped_construction.

### A drop keeps nothing of its object

- **Status**: built (D2792).
- **Rule**: a `drop()` runs right before its object is freed, so it may not keep `this`
  ([memory.md](../spite_documentation/memory.md#drop-runs-once-right-before-the-object-is-freed)). The proof follows
  `this` through the drop's body: the locals that hold it, a function value bound to it, an object made in the drop
  that holds it (a list literal or a variadic argument among them, since those are lists the drop makes), a call
  that answers it back. It refuses a store of any of these into an attribute or through a `type`, and a call or a
  constructor that keeps one. Whether a function keeps a parameter (or its receiver) is settled over every function
  the drop reaches, with no round limit: a store into an attribute or through a `type`, `List._write_value`, or a
  call that keeps it keeps it; a store into its own receiver keeps it there, which keeps it for good unless that
  receiver is an object the drop made. The words name what keeps it and `copy()`: "'drop' can't keep 'this':
  'keep' keeps it, but the object is freed when 'drop' returns; keep a copy instead, 'copy()', ...".
- **Falls back**: what the proof cannot see is not refused: a call through a function value or a `type` member, a
  C function, and a path that reaches `this` through what the object already holds (`partner.partner`, a list it
  is in). Those are links the program makes while it runs, and the cycle collector frees such an object all the same.
- **Lives in**: `proofs/drops_keep_nothing_of_this`, the rule in
  `validators/high_intermediary_representation/kept_this_in_drop`.
- **Checked by**: conformance/drop_keeps_this_in_a_list, conformance/drop_keeps_this_in_an_attribute,
  conformance/drop_keeps_this_through_a_call, conformance/drop_keeps_a_function_value_bound_to_this,
  conformance/drop_keeps_a_list_holding_this; tests/drop_keeps_a_copy_of_this.

### Singletons that make each other in a circle are an error

- **Status**: built (D1444; circles that read nothing allowed by spite_compiler#456).
- **Rule**: following every attribute of every singleton through the objects those attributes make, a path back to
  the start is refused when a class on its circle reads, while it is made, an attribute that closes the circle
  ([classes_and_files.md](../spite_documentation/classes_and_files.md#singletons)). An attribute whose default
  constructs its class links to it, and so does a literal its class is made from (`var place: Path = "home"`, a text,
  number, list or dictionary literal): "binds" for a singleton, "makes" for an ordinary object. The links are grouped
  into circles (`model/binding_circles.spite`, the strongly connected classes of `CallCycles`); a class reads a link
  when its name (or `this.` name) is written in a default, a constructor, or a function of the class they reach by
  name, a local of the same name counted too. A refused circle has a singleton on it, told from the last singleton
  on it, at that singleton's attribute that starts the rest: "singleton 'Metronome' makes 'Tick', which binds
  'Metronome': singletons initialise each other in a circle, ...". A circle of ordinary objects alone is not this
  rule.
- **Why an allowed circle is safe**: a singleton on a circle is held in its slot (at 64) as soon as it is allocated,
  and the same thread asking for it again while it is made is handed that object instead of halting; since nothing
  on the circle reads a link while it is made, nobody sees the attributes not yet given. Another thread still waits
  until it is made.
- **Falls back**: a circle only a constructor's body closes, which this does not follow, halts at run time,
  "spite: singleton ...: singletons initialise each other in a circle".
- **Lives in**: `validators/name_resolution/singleton_circle`, `model/binding_circles.spite`,
  `low_intermediary_representation/lowering/singletons.spite`.
- **Checked by**: conformance/singleton_circle, conformance/singleton_circle_through_an_object;
  tests/singleton_circle, tests/singletons_bind_each_other,
  tests/a_singleton_made_through_a_literal_conversion_binds_in_a_circle.

### Objects that make each other in a circle are an error

- **Status**: built (spite_compiler#670).
- **Rule**: following, from every class, the attribute defaults that construct a class and the constructor lines
  that do before its first `if`, `while`, `switch`, `return`, `fallback` or `crash`, a path back to the start is
  refused ([classes_and_files.md](../spite_documentation/classes_and_files.md#objects-that-make-each-other-in-a-circle)),
  at the line that begins it in the first class the walk reaches: "'Flow' makes 'Grid', which makes 'Flow': objects
  that make each other in a circle never finish being made, ...". A link is a call named like the class it makes,
  not a preset or a one-argument conversion; a singleton ends the walk, so a circle through one is the singleton rule's.
- **Falls back**: a making under a condition, inside a function the constructor calls, or after a statement that
  may leave is not followed, and such a circle overflows the stack when it runs.
- **Lives in**: `validators/name_resolution/making_circle`.
- **Checked by**: conformance/defaults_make_each_other, conformance/constructor_makes_in_a_circle;
  tests/making_circle_broken.

### Build settings are constants

- **Status**: built.
- **Rule**: a flag's value has its field's type, an unknown flag is refused, and an `if` around a `load` is decided
  from Build fields and literals ([programs.md](../spite_documentation/programs.md#compile-time-settings-build)).
- **Lives in**: `validators/command_line/known_flag`, `validators/name_resolution/settings`,
  `validators/abstract_syntax_tree/load_statement`.
- **Checked by**: conformance/flag_value, load_unknown_condition, unknown_compiler_flag, bare_flag_not_boolean,
  flag_given_twice, setting_named_like_flag, program_flag, check_and_build_flags, underscore_flag, format_flag.

### A value fits a `type`

- **Status**: partly built.
- **Rule**: a value fits a `type`, and a `$T` its constraint, on its attributes, its functions, their types and
  not-null ([values_and_types.md](../spite_documentation/values_and_types.md#inline-types-and-duck-typing)).
- **How**: a class passed as a `type` must have each attribute with the type's type, and each function with as many
  parameters, exactly the same parameter types (a parameter typed by the type's own name is also met by the class
  itself, so `Integer`'s `sum(Integer)` meets `Number`; a narrower class that fits is not, spite_compiler#415) and
  the same answer (D1136), the type's own name elsewhere meaning the type, any class that fits it, never only the
  class being checked (spite_compiler#545); a `type` given to a constrained `generic` is compared member by member
  the same way (spite_compiler#415); while a class is judged against a
  `type`, the class counts as fitting it inside the members, so a missing member is what the refusal names. A member whose type is a union is filled by the same union or by one of its classes; one whose type is a
  `type` by the same `type`, or by a class or a union whose classes each have the `type`'s members; one whose type
  is a function value by a function value with the same parameter types and answer (D1255).
- **How, for a `$T`**: the class a `$T` is given is compared with its constraint the same way, each member's types
  as well as its name (D1398), and a `type` member's own members are compared by type too, a pair of class and
  `type` already being compared counting as fitting so a `type` that names itself ends. A `T?` is compared as its `T`,
  and null has to fill every member too: it answers `to_string()` and `to_debug()` with a `String` and nothing else
  (D754, D1934).
- **Missing**: nothing known.
- **Falls back**: refused, "'...' does not fit type '...': it has no function '...'", "... it has no attribute
  '...'", "... attribute 'size' is a String, but the type needs an Integer", "... its 'render' returns an Integer,
  but the type needs a String", "... argument 1 of its 'scaled' is a String, but the type needs an Integer", "... its
  'scaled' takes 2 argument(s), but the type needs 1".
- **Lives in**: embedded, `fitting.spite` (`filled_shape`, `fits_as_a_class`), `constraints.spite`.
- **Checked by**: conformance/shape_mismatch, shape_function_mismatch, shape_attribute_type_mismatch,
  shape_return_type_mismatch, shape_parameter_type_mismatch, shape_parameter_narrower_than_the_type,
  shape_parameter_wider_than_the_type, generic_constraints, generic_constraint_nullable,
  generic_constraint_not_a_type, generic_constraint_given_a_type, shape_operator_without_function,
  generic_constraint_mistyped, tests/nullable_meets_printable, tests/generic_constraint_given_a_type_that_fits.

### A value written through a `type` fits the attribute

- **Status**: built (spite_compiler#414).
- **Rule**: an assignment through a `type`, `keeper.pet = other`, stores a value known only as the member's type
  into the attribute of whichever class the value really is, so it can never store what that attribute does not hold.
- **How**: a call handing a class to a function taking the `type` calls its copy for that class
  ([a function taking a union or a `type` is copied per argument type](#a-function-taking-a-union-or-a-type-is-copied-per-argument-type)),
  where the write is checked as written for the class. What is left is a value whose class is known only while
  running: once the program assigns a member through a `type`, every class that fits the `type` must hold the member's
  own type in that attribute (the member's type fits the attribute's, and an attribute that may hold nothing meets
  a member written with `?`), checked for the classes that already fit when the assignment is built and for each
  class that fits later. Reading alone keeps the wider rule of [a value fits a `type`](#a-value-fits-a-type): a `Cat`
  attribute meets a `pet: Named` member until the program writes `pet` through the `type`.
- **Missing**: nothing known.
- **Falls back**: refused, "'CatKeeper' does not fit type 'Keeper': this program assigns 'pet' through the type,
  which can store a Zoo.Named there, but attribute 'pet' is a Cat".
- **Lives in**: `fitting.spite` (`judge_the_assigned_members`), `validators/high_intermediary_representation/shape_fit`.
- **Checked by**: conformance/type_member_written_wider, tests/type_member_written_where_the_attribute_holds_the_type.

### A function taking a union or a `type` is copied per argument type

- **Status**: built (spite_compiler#496, #414, D2500; the standard library's and generic classes' functions,
  constructors and variadic parameters by #507).
- **Rule**: a call handing a class to a function whose parameter is a `union`, a `type` or a generic holding one (of
  the program, of the standard library, or of a generic class inside its copy per `$T`) calls a copy whose
  parameter is that class, and the copy is checked as if written for it, so nothing
  tests the class while running and a body that does not fit the class is refused.
- **How**: `Arguments.fitted_or_kept` keeps an argument whose type is a class that fits the parameter
  (`TypedCopies.copied_type`: a member of the union, a class with the `type`'s members, the same generic with each
  bound type the same or such a class), and `TypedCopies.copy_for` makes the copy with those parameters retyped,
  which the builder builds from the same declaration. In the copy a class test on a value of one class is decided
  (`Operators.copied_class_test`) and a `switch` on such a parameter builds the case naming its class
  (`Switches.case_of_the_copied_class`); neither is a decided condition to fix, since the copy is walked. Copies whose
  lowered code is the same are folded by `identical_functions`, which compares that code. A parameter the body
  assigns or copies into an untyped local keeps its declared type (`TypedCopies.keeps_its_type`), `==` on a copied
  parameter compares it as its declared type (`TypedCopies.as_declared`), and the function as written is built
  first and dropped by `unreached_functions` when no call reaches it.
- **Constructors and variadic parameters**: a constructor is copied like any function (`Calls.constructed_as`, the
  copy keeps the constructor's `declared`), and a variadic parameter is copied when every value given to it is of one
  class (`Collections.gathered_list_by_class` gathers a `List` of that class, each value's own statements kept in
  order). A conversion is met only by the class it names and a preset takes no argument, so neither has a copy.
- **Missing**: a value whose class is known only while running, and a variadic list of values of several classes,
  reach the function as written.
- **Falls back**: the copy's mistake with ", in its copy for (Link, Chain) that the call at line 10 in Zoo.Zoo makes".
- **Lives in**: `high_intermediary_representation/building/typed_copies.spite`, `arguments.spite`, `calls.spite`.
- **Checked by**: tests/type_parameter_copied_per_class, tests/union_parameter_copied_per_class,
  tests/generic_class_function_copied_per_class, tests/constructor_copied_per_class,
  tests/variadic_parameter_copied_per_class, conformance/type_member_written_in_a_constructor_copy,
  tests/list_of_a_class_where_a_type_is_wanted, tests/type_member_written_in_a_copy_that_fits,
  conformance/list_copy_appends_what_does_not_fit, conformance/type_member_written_in_a_copy.

### A member template fits

- **Status**: built (D1441, D1443).
- **Rule**: the member a template names exists and has the right kind (a Boolean for `filter_`, a number for
  `sum_`), and a passed function takes the element
  ([collections.md](../spite_documentation/collections.md#member-templates-loops-you-do-not-write)).
- **How**: on a library collection, `sum_` needs a number, `count_` a Boolean, `each_` a function, `map_` a member
  that answers something, `sort_by_` a number or a text, and `filter_`, `any_` and `all_` a Boolean, each refused at
  the call with its own text (D1142).
- **Program collections**: the same checks hold for a member template of a program's own class that holds an
  `$element_type`; before, `bag.sum_name()` on a `String` member summed the texts onto "0" (D244). A program class
  with no `$element_type` names its templates as it likes, so its prefixes say nothing.
- **`each` given a value**: "'each' takes a function to call with each element, such as 'each(say_hello)' or
  'each(greeter.say_hello)', and 'engine' is not one".
- **Falls back**: refused with its own text.
- **Lives in**: embedded, `templates.spite` (`specialized_over_a_class`), judged by
  `validators/high_intermediary_representation/member_fit`, `plural_template` and `template_member`.
- **Checked by**: conformance/member_template_mistakes, member_template_map_nothing, member_template_sort_boolean,
  member_template_filter_text, member_template_any_number, own_member_template_mistakes, each_of_a_value,
  conformance/passed_functions.

### A value can be written

- **Status**: built.
- **Rule**: the `T` of a JSON or binary writer or reader holds no union, `type` or function value anywhere
  ([json.md](../spite_documentation/json.md)).
- **Lives in**: `constraints.spite` (`check_the_written_form`, judged by `validators/high_intermediary_representation/generic_constraint`), `validators/high_intermediary_representation/serializer`.
- **Checked by**: conformance/json_unwritable, binary_writer_union, binary_object_key.

### What crosses into C

- **Status**: built.
- **Rule**: numbers, Booleans, enums, text, lists of numbers, number-only `type`s and function values cross into C;
  a callback's parameters and context are checked
  ([foreign_libraries.md](../spite_documentation/foreign_libraries.md#what-crosses)).
- **Lives in**: `high_intermediary_representation/building/foreign_crossing.spite`.
- **Checked by**: conformance/foreign_call_mistakes, foreign_call_through_parameter, foreign_callback_mistakes,
  foreign_callback_context_literal, foreign_callback_named_directly, foreign_callback_needs_singleton,
  foreign_callback_text_parameter, foreign_callback_text_result, foreign_callback_thread_reach,
  foreign_list_of_text, foreign_type_with_text, foreign_size_of_shape, foreign_literal_arguments.

### The short form is proven the same, and the long form refused

- **Status**: built.
- **Rule**: a `while` a member template already says, a chain of `if`s that is a `switch`, the same call opening
  every branch, a switch that is a class test and a text that is one hole are rewritten to the short form where it
  has one, and refused naming it otherwise ([control_flow.md](../spite_documentation/control_flow.md)).
- **Lives in**: `validators/high_intermediary_representation/template_walk` (called from `loops.spite`),
  `validators/high_intermediary_representation/switch_chain` (called from `ifs.spite`, where the compared value's
  enum is known), `validators/abstract_syntax_tree/repeated_branch_call`, `switch_cases`, `lone_hole` (run by
  `proofs/rules_after_building`, reading whether the builder built each declared hole as text:
  `statements.spite`, `note_a_lone_hole`, so `'var shown = label'` is named for any text, an attribute or a call
  included).
- **Checked by**: conformance/walk_with_function, argument_walk_without_function, repeated_branch_call,
  repeated_branch_call_chain, switch_chain, switch_chain_else_if, switch_chain_or, lone_hole and its variants.

## Every loop in a proof settles with no round limit

A proof that repeats a step until a round changes nothing has no round limit (#495, #576): a limit that stops it
early leaves an answer that has not settled, which the proofs below then threw away. Each loop ends because what
it changes only goes one way over finitely many things.

- [Passes that write only what they alone reach](#passes-that-write-only-what-they-alone-reach)
  (`high_optimization_passes/banded_loops/owned/writes.spite`): where a name's value may come from (made here, the
  item, shared, owned) and what a pass stores in a class only gain kinds, over a function's names and the
  program's classes. Before, 16 rounds for what is stored and 8 for the names, past which the loop was refused
  ("did not settle").
- [A text is written only while nothing else holds it](#a-text-is-written-only-while-nothing-else-holds-it)
  (`high_optimization_passes/constant_texts/written_texts.spite`): what holds the text at a loop's head is the
  larger of itself and what the body leaves, so it only rises over three states (held by nothing, held alone,
  handed on) and settles in three rounds at most, which the old limit of 3 allowed.
- The registers never negative that [a signed test](#a-counted-loop-reads-its-items-unchecked) proves bounds with
  (`proofs/bounds_proven_by_signed_tests`), and those [the range of a register](#the-range-of-a-register) floors at
  0: a register only loses the mark. [The range of a register](#the-range-of-a-register) learns a register's
  bounds once and never forgets them, so a round that learns nothing ends (8 rounds before).
- The dominators of [a test a dominating test made](#a-test-a-dominating-test-already-made-is-answered)
  (`proofs/dominating_tests`): a block's dominator only moves up the tree towards the first block, as in the
  passes after lowering ([OPTIMIZATIONS.md](OPTIMIZATIONS.md#every-loop-after-lowering-settles-with-no-round-limit)).
  Before, past 64 rounds the proof answered nothing.
- [A signed test](#a-counted-loop-reads-its-items-unchecked) follows a register to the one it copies while both
  are written once, and walks up from a block to the one way into it; [the range of a register](#the-range-of-a-register)
  walks up the same way. Each stops at a register or a block it passed (copies in a ring, or blocks with one way in
  that come round, out of reach from the start), so it passes each once (8 steps before, #581).
- [Passes that write only what they alone reach](#passes-that-write-only-what-they-alone-reach) studies a function
  once per round for each context: where `this` and each argument come from, and the function values its parameters
  hold. Each answer is kept for the round, and a function already being studied in the same context answers
  shared, so a round ends: a program has finitely many functions, origins and function values. Before (#581) it
  gave up past 4 000 studies ("it reaches more than 4000 functions") and ran the loop in order.
- [A write to an object only this function holds](#a-write-to-an-object-only-this-function-holds-must-be-read)
  follows the item a function answers through the attribute it calls on, and stops at a function it asked already;
  whether every return of a function makes a new object asks the functions it returns from, and one asked again on
  the way answers no, so each walk passes a function once on its way. Before (#581), it stopped after four calls,
  so a fifth call's lost write was not refused (now conformance/memory_replaced_depth_5).

Measured (#581) the same way: walking up through blocks with one way in, the range of a register goes up to 508
blocks in the compiler (`Collections.watch_the_shared_lists`; 6 091 functions went past 8) and 596 in the spec
programs (`Color.named_hex`, 4 948 functions past 8), so 8 dropped facts from tests further up in thousands of
functions; the signed tests' copies and blocks never went past 8, and the banded loops' proof never studied 500
functions in one round, far under the old budget of 4 000.

Measured (#576) with every loop counted while building the compiler and the 3 027 spec programs: the registers
never negative of the signed tests need up to 58 rounds (`native_fault_stack`'s constructor, and 56 in
`ForeignSiteIsTheFaultingThreads`), where 32 dropped every mark and the proof answered nothing in those
functions; the ranges settle in at most 5 rounds, the dominators and the banded loops' proof in at most 4, and the
texts in at most 3, so the other limits never stopped a loop.

## Live reload

### A reload compiles only the changed classes

- **Status**: built in part: the proof finds what changed; the compile does not skip the rest yet.
- **Rule**: a reload compile (`--reload-at`) compares a digest of each of the program's files with the one the
  running program's manifest holds. No file changed, added or removed answers `unchanged` before anything is
  lowered; otherwise the classes the changed files declare are the reload's changed classes
  (`HighProgram.reload_changed_classes`), and a removed file counts as changed
  ([repl.md](https://github.com/Spite-Language/spite_documentation/blob/master/repl.md#how-it-works)).
- **What it buys**: a save that changed nothing answers at once, and the generator swaps in only the functions whose
  machine code changed (their digests, [HOT_RELOAD.md](HOT_RELOAD.md#the-parts)), so an unchanged class's functions
  keep the code the program runs.
- **When it does not apply**: the whole program is still compiled to find which functions changed: compiling only
  the changed classes against the manifest's facts is to build.
- **Lives in**: `proofs/reload_changed_classes`.
- **Checked by**: tests/hot_reload_swaps_a_function (a save that changed nothing answers `unchanged`), hot_reload_watches_saved_files.

### A reload reaches every object whose attributes it changes

- **Status**: built (D3743): objects of a program class move in place; other changes are refused.
- **Rule**: after the last high pass, every class the running program's manifest describes is compared with the
  layout the reload compiled (its size, and each attribute's name, type and place). A program class is laid out from
  the running layout (a kept attribute keeps its place, a new one takes a free place within the room every object was
  made with), so a class whose size stayed the same takes the reload and `_reload_settle` moves its live objects
  ([HOT_RELOAD.md](HOT_RELOAD.md#a-reload-moves-objects-to-new-attributes)). A class that outgrew its room, a class of
  the standard library whose layout changed, and a class whose generated `_live_*` tag state changed refuse the
  reload, naming the class and the attributes that are new or gone; an enum whose values change other than by new ones
  added last refuses it too, since a value the program holds keeps its number. Class ids are seeded from the manifest,
  so a class keeps the id its objects carry. Object literals of one layout in one function are told apart only by
  their place among each other (`Object_<layout>_<n>`), so a reload that changes how many a function writes is
  refused: the running objects of one would take the other's class.
- **What it buys**: no reloaded function ever reads a live object through a layout it was not made with: the objects
  move first, or the reload is refused and the program keeps all of its code.
- **When it does not apply**: a build without `--hot-reload` has no reload.
- **Lives in**: `proofs/reload_reaches_moved_objects`, registered after `lent_attributes` through
  `HighOptimizationPasses.Proving`.
- **Checked by**: tests/hot_reload_takes_new_attributes, tests/hot_reload_moves_objects_to_new_attributes,
  tests/hot_reload_refuses_attributes_past_the_room.
