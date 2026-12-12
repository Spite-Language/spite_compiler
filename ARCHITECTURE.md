# Architecture

## Four kinds of folder

| Kind | Takes | Answers | Writes errors | Writes text |
|---|---|---|---|---|
| step | the representation before it | a new representation | no | no |
| pass | a representation | the same kind, transformed | no | no |
| validator | one representation | the problems in it | only it | no |
| printer | one representation | text | no | only it |
| fix | one representation | the same representation, changed, and a `fixed:` problem for each change | no | no |

A representation is data only: no function on it writes text or decides an error.

## The order

Every stage folder is a class, and its own file named for the folder (`proofs/proofs.spite`, the class `Proofs`) is its entry, whose
`run` does the stage. `compiler/compiler.spite` only makes each stage and calls its `run`, in this order:

    command_line                           the settings, the program they name, the last build removed
    build_plan                             once the program's `Build` is read: the plan, which chooses the proofs and
                                           passes below and the settings each is given (no stage tests the mode)
    mapping                                the program's folders; then validators/mapping
    symbols                                the entry class and every class it names, a class at a time as names ask
                                           for it, each read through abstract_syntax_tree's `run` (lexed, parsed,
                                           fixed by fixes/abstract_syntax_tree, written by `Fixes.Fixes` through
                                           printers/spite's Printer and read again, its tags desugared
                                           by abstract_syntax_tree/markup); then
                                           validators/abstract_syntax_tree; once every class is read, fixes/symbols,
                                           then validators/mapping
    name_resolution                        the model; then validators/name_resolution, then a reopening that
                                           changes the type of a standard library attribute or the parameters or
                                           answer of a standard library function (validators/mapping/reopened_type,
                                           reopened_parameters and reopened_answer, comparing the resolved types),
                                           before the library's own code is built on it
    high_intermediary_representation       every reached function built (building only builds)
    proofs                                 the proofs, in their order (below), the rules of
                                           validators/abstract_syntax_tree that need the built program among them
    fixes                                  the fixes found while or after building written, and the compile
                                           restarted on the fixed files (`Fixes.Fixes`'s `run`, below)
    high_optimization_passes               the high passes, in their order (below)
    low_intermediary_representation        the lowering
    low_optimization_passes                the low passes, in their order (below); then
                                           low_intermediary_representation/written_functions, which crashes on
                                           a call of a function never written
    outputs                                the texts (high and low representations, generated classes, the
                                           optimisation report, the crash map), then the target's `run` (generators/windows_x64 or linux_x64)
                                           and the executable with its function map

The outputs stage runs the generator after writing the texts, so a refusal while emitting still leaves the
representations to read. With `--check` the low stages and the generator do not run, and the outputs stage writes
only what the high representation gives. No stage reaches back into an earlier one.

### What a stage built is let go once nothing reads it

`compiler/compiler.spite` runs the stages up to the high passes in `optimized` and the lowering in `lowered_from`, so
what only they read (the symbol table's trees, the resolver, the builder and its recorded sites, the proofs, the
lowering's state) is let go when each returns. After the lowering, a build that reads none of the high side again
lets go of the high program too, keeping only its crash sites (`HighProgram.with_only_its_crash_sites`), and the
outputs let go of the symbols and the model (`Outputs.let_go_of_the_sources`). The high side is read again only by
a reload (`--hot-reload` or a session's reload, which keep the whole program for the next one, D569), and by
`--high-ir`, `--optimization-report` and `--final-classes`, which keep it as before. Measured on the compiler's own
`--build` (spite_compiler#684): the live heap when the low passes start goes from about 3.6 GB to 2.9 GB.

## A stage's passes

A stage with passes (proofs, high_optimization_passes, low_optimization_passes) has a `type` for them, with the one
function every pass has, in its entry class or, where other stages take it too, in the entry class holding them all, so a class that does not fit is a compile error where it is
registered:

| Stage | Type | The function |
|---|---|---|
| proofs | `Proof` | `check(HighIntermediaryRepresentation.HighProgram)` |
| proofs (on the low representation) | `LowProof` | `proved(LowIntermediaryRepresentation.LoweredProgram)` |
| high_optimization_passes | `HighOptimizationPass` | `optimized(HighIntermediaryRepresentation.HighProgram)` |
| low_optimization_passes | `LowOptimizationPass` | `optimized(LowIntermediaryRepresentation.LoweredProgram)` |

The build's plan chooses the passes (`build_plan/`, [DEVELOPMENT_BUILDS.md](DEVELOPMENT_BUILDS.md#the-rule), D4531):
`build_plan/proof_list.spite`, `high_pass_list.spite` and `low_pass_list.spite` each register, in their own setup, in
order, with the stage's `register(pass)`, the passes the plan runs, each made there and never changed; the stage's
`run` runs them in that order. That setup is the stage's list: there is no `every_pass.spite` or `every_proof.spite`
(D1924). A pass that one plan runs and another does not is left out of the list, never skipped by a test of the
mode inside the pass; a pass that a plan runs differently is a second entry beside it or is handed a setting when it
is made (`build_plan/contract.md`). `register` crashes once `run` has started. A high pass's entry is its folder's `pass.spite`
(class `Pass`), which the list registers; a low pass's entry class is named for the folder and is what the list registers,
and a low pass whose work is per function keeps that work in its `pass.spite` (`Pass(function)`), its entry class running it over every selected function (`LoweredProgram.is_selected`: every
function, except between the late inlining and `EveryFunction`, where only the functions the late inlining changed).
A pass that needs more than the representation reads it from the representation: the high passes and proofs read
the builder's context through `HighProgram.context` (the model, the symbol table, the flags, the facts asked).

A proof whose facts exist only on the low representation (after inlining, say) is a `LowProof`, declared in
`proofs/proofs.spite` and kept in its own folder of `proofs/` like every proof, but registered among the low passes,
right before the pass that reads its facts, through `LowOptimizationPasses.Proving(proof)`, whose `optimized` runs
the proof's `proved`. It records its facts on the representation (`LowFunction.placed_objects`,
`LowFunction.proven_tests`, `LoweredProgram.made_at_start`), and the pass after it only acts on what was recorded,
clearing a function's facts once it has, so no fact outlives the round that proved it.

### The proofs, in order

0. `proven_present`: first the literal conversions (`literal_conversions`, which evaluates each conversion of a literal
   the builder recorded over the high representation, so it runs in every build and `--check` agrees with `--build`),
   and the lookups every tag placing their class proves (`placed_lookups`);
   then the `T?` locals, attributes and answers every assignment or `return` of which is present
   (`present_assignments` and `present_answers`, run together until neither proves more), recorded as the builder
   context's `PresenceFacts`, which `present_values` and `proven_checks` read. A refusal the builder makes first
   proves them over the functions built so far.
1. `recorded_sites`: every site the builder recorded, in the order built, judged by the proof of its kind:
   - `present_values`: a value that may be null (an unnarrowed `T?`, an unproven `[]` read) is never used where a
     value is needed;
   - `proven_checks`: no check repeats what is already proven, no `fallback` or `crash` checks a plain value, and no
     copy is made only to narrow it;
   - `loop_narrowings`: an assignment inside a loop does not undo a narrowing the next pass reads;
   - `guard_asserts`: a guard `fallback` answers only "nothing", and a last `if` is not a hidden guard;
   - `lost_writes`: a write to an object only this function holds is read, and a name read from a list is not
     assigned as its last mention;
   - `literal_conversions`: a literal's conversion did not answer `null`.
   A refusal the builder still makes asks this walk first, for all but `present_values`.
2. `rules_after_building`: the rules of `validators/abstract_syntax_tree` that need the built program (the call
   inside a call, unused names, and the lone hole, which reads whether each hole the builder built is text), and the
   reopening of the program's or a package's class that changes an attribute's type or a function's or
   constructor's parameters or answer (`validators/mapping/reopened_type`, `reopened_parameters` and
   `reopened_answer`). The symbols stage merges every reopening, so an
   unused one is checked too.
3. `switch_cover`: every switch the builder recorded covers its cases, and a `_:` answers for something.
4. `vector_fit`: every `Vector` the builder recorded making holds a class that fits one.
5. `compile_time_facts`: the answers to `function_waits`, `function_writes` and their kind, and the refusal of an
   answer that would decide itself.
6. `literal_dictionaries`: a local dictionary written out and only read by keys written out holds exactly its
   entries; it records each one and marks each read of a key it lacks (a speed proof, and what lets the next proof
   refuse a `crash` on such a read).
7. `folded_crashes`: a `crash` that folds false in reached code is a compile error.
8. `every_attribute_is_read`: an attribute nothing reads is a compile error.
9. `every_preload_is_read`: a `preload` no `Volume` reads is a compile error.
10. `narrowings_kept_across_calls`: a narrowed attribute is not read past a call that may assign it.
11. `ranges`: the ranges of numbers that let arithmetic and divisions go unchecked (a speed proof: it records its
   facts on the operations). It first reads which attributes nothing writes (`AttributeUses`) and records those
   whose default is a number (`HighProgram.numbers_nothing_writes`), which it reads as that number.
   It also records each narrowing a program wrote (`HighProgram.narrowing_sites`) and whether its range fits.
12. `narrowings_fit`: a narrowing into a plain number fits by the ranges, and a decimal that loses its fraction or
   precision is written on its own line (`validators/high_intermediary_representation/narrowing_fit`).
13. `setup_lists`: a list its setup fills with objects it makes holds exactly those (a speed proof: it records each
   counted loop over such a list in `HighProgram.setup_list_walks`).
14. `lists_in_the_frame`: a local list of numbers filled at its own level and then only counted and read by
   index holds a known count of items (a speed proof: it records the count on the list's declaration,
   `Declare.frame_items`, which a high pass carries with the statement, and the lowering lays the list out in the
   frame).
15. `reload_changed_classes`: in a reload compile (`--reload-at`), which of the program's files and classes changed
   since the running program's manifest; none answers `unchanged` before anything is lowered.
The sites `recorded_sites` judges hold what the builder resolved where it recorded them (the names in scope with
their narrowed types, the block and the statement's place in it); `PROOFS.md` lists them.

### The low proofs, where they run

1. `singletons_made_at_start`: which singletons the entry class's defaults make on every path, and which functions
   may run before they end; once, before `made_singletons`.
2. `objects_in_the_frame`: which objects a function makes never leave it, and how each is placed; before each
   `object_placement`, so after inlining and compile-time evaluation, and again after the late inlining on the
   functions it changed.
3. `bounds_proven_by_signed_tests`: which unsigned bound tests a signed test of the same values already proved, and
   which sign tests a never negative value decides; before each `proven_bounds`, in every cleaning.

### The high passes, in order

Before them, the proof `fixpoint_loops` (registered through `HighOptimizationPasses.Proving`) studies each
fixed-point loop and records, for the optimisation report, which obligation keeps its passes from being skipped
([PROOFS.md](PROOFS.md#a-pass-whose-inputs-did-not-change-is-skipped-in-a-fixed-point-loop)); it changes nothing.
Then `fixpoint_worklists` replaces each loop the proof accepted in a production build with a worklist
([OPTIMIZATIONS.md](OPTIMIZATIONS.md#a-fixed-point-loop-revisits-only-the-passes-whose-inputs-changed)).

First, `unsubscribed_observers`: each `Observer` class whose `subscribe` was not built is never told, so its
   `notify` and `unsubscribe` calls are left out, with the locals only they read, its attributes nothing else touches
   are absent, and the observer and change classes no kept code names leave `HighProgram.model.order`
   ([OPTIMIZATIONS.md](OPTIMIZATIONS.md#an-observer-nothing-subscribes-to-is-never-told)); before that it marks each
   function value handed to an observer to hold its owner back
   ([PROOFS.md](PROOFS.md#a-function-subscribed-to-an-observer-holds-its-owner-back)). `FunctionBuilding` runs the
   same leaving out over the functions a later pass builds, and it runs once more right before `untouched_attributes`, for the classes a pass made since (`indexed_lists` makes a `Dictionary` for its index).
   Then `folded_runs`: in a loop whose body is setter calls and locals, a setter that stores and then calls functions
   that only store what nothing in the loop reads stores in the loop, and those calls run once after it, when it
   wrote ([OPTIMIZATIONS.md](OPTIMIZATIONS.md#a-setters-calls-run-once-after-a-loop-of-writes)).
   Right after it, the proof `children_stay_with_their_owner`, registered through `HighOptimizationPasses.Proving`
   so it reads the program without the telling nobody hears: in a lowered build, a back attribute that cannot be null
   (`var parent: Parent`) whose children never outlive their owner holds no count
   (`BackReferences.hold_back_without_null`, read by `holds_no_count` from the layout on); see `PROOFS.md`.
0. `literal_answers`: a number or an enum value the proof `literal_conversions` worked out replaces its call.
   Right after it, `folded_lookups`: a `node.closest(Kind)` the placement proof found at one distance is that many
   parent reads ([OPTIMIZATIONS.md](OPTIMIZATIONS.md#a-lookup-at-one-distance-reads-its-parents)). Then `walked_lists`: a list of a few plain items made only to be handed to a function whose body only
   walks it (`proofs/walked_lists`, asked per call) is a call of the function's copy taking the items
   ([OPTIMIZATIONS.md](OPTIMIZATIONS.md#a-list-made-only-to-be-walked-is-never-made)).
1. `setup_list_calls`: each recorded loop over a setup's list is one direct call per item, to the function of the
   item's class. This is what makes a stage's `run` direct calls in order.
2. `fused_chains`: a `List` or `Vector` template called on the answer of `filter_` and `map_` steps is one call to
   a function written from the last template's body, with the steps inside its loop.
3. `banded_loops`: an `each_` over a `List` whose passes write only their own item calls the template that runs it
   in bands, and a counted loop of one such call runs its count inside each band. A loop over a list's positions,
   and an `each`, `map` or `_with_index` walk given a named function (written out as such a loop by
   `passed_walks.spite`), runs in bands when its passes write only what they alone reach.
   Right after it, the proof `independent_work`, registered through `HighOptimizationPasses.Proving`, marks each
   declaration whose call is quiet work and each that stands apart from the run before it, and the pass
   `overlapped_work` starts every heavy marked call of a run but the last on the pool and joins each where its name
   is first read.
4. `folded_dictionaries`: a local dictionary written out and only read by keys written out is its entries.
   Right after it, the proof `steady_class_objects`, registered through `HighOptimizationPasses.Proving`, records
   what each class object's fill hands the reflection attributes only their constructor writes
   (`HighProgram.steady_class_object_values`), and the pass `class_object_reads` turns a call that only answers one
   of them, on a known class object, into that constant, leaving out a local holding a class object nothing reads
   any more ([OPTIMIZATIONS.md](OPTIMIZATIONS.md#a-read-of-what-a-class-object-holds-is-its-answer)).
   Right before the next, `unread_fields`: a field of a reflection class nothing reads has no slot, no write and no
   constructor argument. Then `unread_fills` hands each fill whose class object no function and no reached fill
   reads any more to the next ([OPTIMIZATIONS.md](OPTIMIZATIONS.md#a-class-object-nothing-reads-is-never-filled)),
   after leaving out of each fill the collections nothing reads (`unread_parts.spite`). Then `static_class_objects`
   records each class object kept that no `drop()` at exit can see (`HighProgram.static_class_objects`): the lowering
   writes it in the executable's data, whole when its fill only gives it constants and class objects, and otherwise
   runs its fill once before the entry ([OPTIMIZATIONS.md](OPTIMIZATIONS.md#a-class-object-is-static-data)).
5. `unreached_functions`: a function only the calls those passes replaced reached is dropped.
   Right after it, `constant_texts` proves that the program writes a text only while one local holds it; where it
   does, it marks each literal nothing writes into to live in the executable's data (`TextConstant.lives_in_data`)
   and turns a split only searched into a call of `String._holds_piece`, which it writes
   ([OPTIMIZATIONS.md](OPTIMIZATIONS.md#a-text-literal-is-made-once-in-the-programs-data)); an interpolation only
   compared becomes a call of a comparison it writes on `String` that matches the pieces in place
   ([OPTIMIZATIONS.md](OPTIMIZATIONS.md#an-interpolation-only-compared-is-compared-in-place)).
   After it, the proof `set_lists`, registered through `HighOptimizationPasses.Proving`, marks each `contains`,
   `index_of` and `append` of a list used only as a set, and each loop searching one (`Call.is_on_a_set`,
   `While.searches_a_set`), and the pass `indexed_lists` calls the functions it writes for them (`contains$set`,
   `index_of$set`, `append$set`), which keep a hash index in the list.
   `constant_texts` goes first: a split only searched is found by its `List.contains`, which `indexed_lists` would
   have replaced, and what `set_lists` proves covers the functions `constant_texts` wrote.
   The same walk marks each `count`, `is_empty`, `remove_first`, `first`, `get_at` and `clear` of a list used only
   as a queue (`Call.is_on_a_queue`), and the pass `queued_lists`, right after `indexed_lists`, calls the functions
   it writes for them (`remove_first$queue` and the rest), which keep where the list starts in a slot of their own
   ([OPTIMIZATIONS.md](OPTIMIZATIONS.md#a-list-used-as-a-queue-keeps-where-it-starts)).
6. `untouched_attributes`: attributes nothing reads have no slot, and attributes nothing writes are rebuilt where
   they are read, from the walk `AttributeUses` that `ranges` ran too, run again over what passes built since. It hands each attribute of a class it shrinks, with whether it left it out, to
   `validators/high_intermediary_representation/recursive_default`, which decides whether a kept attribute of
   `String` makes texts. A `--check` and an inspectable build lay out no class, so there it shrinks only `String`,
   whose refusal it judges, and asks no facts of the receivers' calls (D4270).
7. `layouts_by_use`: every class's layout (offsets, sizes, packing, the shared blocks of union members, the room of
   a short text), recorded as `HighProgram.layout`.
   Right after it, `split_classes` marks each call whose receiver or argument holds one known value in an attribute
   only its constructor sets (`Call.known_regions`), which the specialised calls read to split the class.
8. `static_singletons`: the singletons that hold nothing and make nothing, each one object in the executable's data
   (`HighProgram.static_singletons`).
9. `call_assignments`: what each call may assign (`HighProgram.assignments`).
10. `singleton_locks`: which functions wait or can be resumed, which singletons keep a lock and which loops share
   it (`HighProgram.waits`).
   Right after it, the proof `no_thread_counts`, registered through `HighOptimizationPasses.Proving` since it reads
   that walk, records the classes another thread may count (`HighProgram.thread_counted_classes`); every other
   class is counted plainly. Then the proof `copies_nothing_changes`, registered the same way since it reads what
   each call may assign and the waits, marks each copy that nothing changes while it lives, and the pass
   `shared_copies` declares each marked copy from its original. Between `singleton_locks` and `no_thread_counts`,
   the proof `lone_atomic_attributes` records the attributes of a locked singleton that are atomic on their own
   (`HighProgram.lone_atomic_attributes`), which another class reads with no lock.
11. `replaced_defaults`: the defaults a constructor replaces and those only left-out defaults read, trimmed for that
   constructor, and the slots it hands a fresh object (`HighProgram.trimmed_defaults`, `trimmed_keys`,
   `fresh_by_constructor`); also those a function assigns on a local right after making it, before reading it,
   trimmed for that making (`MakeObject.trimmed_defaults_key`).
12. `taken_parameters`: the parameters a function keeps, which its callers hand over without counting
   (`HighProgram.taken_parameters`).
13. `embedded_attributes`: an object only its holder holds lives inside it (into `HighProgram.layout`).
14. `inline_items`: a list's objects sit inside its storage, or in one array per attribute (into the layout).
15. `lent_attributes`: an attribute that only holds an item of its holder's list is not counted (into the layout).
   Right after it, in a reload compile, the proof `reload_reaches_moved_objects`, registered through
   `HighOptimizationPasses.Proving` since it reads the final layout, refuses a reload whose layout of a class the
   running program holds, or whose numbers of an enum's values, differ from the manifest's.
   Then the proof `steady_singleton_attributes` records the singleton attributes nothing assigns after their
   singleton is made (`HighProgram.steady_singleton_attributes`), whose loads `made_singletons` marks invariant.
   Last, the proof `alone_counts` walks what may run at once (`run_at_once.spite`, the walk `set_lists` reads too)
   on the final representation and marks each function that runs alone (`HighFunction.runs_alone`), which the
   lowering counts plainly. After it, the proof `constant_text_holders` follows every text from where it is made to
   where it is compared and marks each `String.equals` whose two sides only ever hold literals living in the data
   (`Call.compares_constant_texts`); the lowering compares their addresses
   ([OPTIMIZATIONS.md](OPTIMIZATIONS.md#a-text-that-only-ever-holds-constant-texts-is-compared-by-its-address)).
   It runs on the final representation because identity, unlike equality, is not kept by the passes: a read
   `untouched_attributes` rebuilds, for one, makes its text again.

Passes 2 to 15 run only when the program is lowered (not with `--check`). Passes 7 to 15 make the decisions the
lowering reads, so the lowering only lowers; they read nothing a later high pass changes. The layout and the studies of calls
they share (`Layout`, `Assignments`, `Waits`, `SingletonForms`, `CoarseLoops`, `QuietValues`, `ListGets`) are
classes of `high_intermediary_representation/`, beside the representation they describe.

### A high pass that rewrites and builds functions

The builder builds what the program says, plain: a chain of templates builds each template, a dictionary literal
makes its dictionary. A high pass that replaces such a call with a cheaper one uses two kits at the top of
`high_optimization_passes/`:

- `Rewriting(rule)` walks every statement and value of a body and hands each value to the rule's
  `rewritten(value)`, before its parts, putting back what the rule answers; a rule that only reads answers the value.
- `FunctionBuilding(high)` builds the functions a pass asks for (`need`): the builder goes on from where it
  stopped (`Builder.continue_from`, `build_the_needed`), building them and whatever they newly reach, after every
  function built before, and the proof `ranges` records its facts on each new body, so its arithmetic is unchecked
  where a range proves it as in any other function. The new functions are then placed right after the first
  function whose call the pass replaced, where the builder would have built them, so the order of the others stays
  as it was. `replaced` records the function a call reached before a pass
  replaced it, for `unreached_functions`.

A pass that builds functions runs after the proofs that decide what a program may say, so what a program may say
never depends on these passes. Moving a function to the end of the order changes the executable, so such a pass is
proven by the same outputs on every test and the same or better times on the benchmarks it affects, not by
identical bytes.

### Checking the functions nobody calls

Every function of the program's own classes outside a generic class is built in every build, called or not, so a
mistake in it is refused the way one in a reached function is. One that takes a member a walk hands it (as
`check_the_unreached` says) is built per member walked, never on its own, and so is a wrapper, whose answer is its
wrapped function's (`: wrapped.returns`): it is built per function it wraps. Every build, inspectable or not
(D3740), checks them once the reached program is built (`Builder.check_the_unreached`), in the same
context, and then puts back everything the check made: `building/checkpoint.spite` remembers the context (the lists
the builder only appends to are cut back to their length, a dictionary or a value is set back to a copy) and the
built functions, and `building/model_checkpoint.spite` the program model (its classes and shapes, the fillers, members
and assigned members of a shape, the functions, attributes, enums, unions and shapes of each class, and the foreign
names each attribute's library looks up). So what the proofs, the high passes,
the lowering and the outputs read is what the reached functions made, and the executable does not change.

What no build reaches (a branch every copy rules out, a function taking a `type` nobody calls, a generic class
nothing makes) is still read for one mistake: after `check_the_unreached`, `building/unbuilt_class_tests.spite`
walks every function of the program's own files and hands each `.class` or codegen value compared with `==`/`!=`
that no copy built (`Context.built_comparisons`, noted by the fix and by `binary_value`) to the class-test
validator, which the type-test fix rewrites or refuses as in built code.

The validators the builder calls refuse in every function. The proofs that run after building
(`proven_present`, `every_attribute_is_read`, the rules after building) read the reached functions only, since
they prove facts the executable relies on; `every_attribute_is_read` also counts the reads of the checked ones,
which the check keeps aside in `HighProgram.checked_functions`. A context field or a model collection that the builder writes and a
later stage reads is put back here; one that is not would let an uncalled function change the executable.

### A call copies a function taking a union or a type

A call of a function of the program's own classes whose parameter is a `union`, a `type` or a generic holding one
(`List<Shape>`) keeps each argument whose type is a class that fits as it is (`Arguments.fitted_or_kept`), and
calls the copy of the function for those types (`building/typed_copies.spite`), named `<name>_typed_<types>` and kept
in `Context.known_function_copies`. The copy has the original's declaration with those parameters retyped, so the
builder builds and checks it like hand-written code: a member read is direct, and a mistake that only that copy
makes is told with the copy's types and the call (`EveryRule.text_in_its_copy`). The original is needed before its
first copy, so it is built and checked as written first and a mistake both make keeps the original's words; it is
listed in `HighProgram.replaced_functions` (`Context.copied_originals`), so `unreached_functions` drops it when no
call reaches it. Crash texts and sites name the function as written (`FunctionModel.written_name`).
Copies whose lowered code is the same are folded by `low_optimization_passes/identical_functions`, which compares
the code itself. A library function, a generic class's function, a constructor and a variadic parameter are not
copied, nor is a function already copied on the way to this copy for types of a smaller size (a type counts one, plus
the size of each type it is bound to), so a recursion that wraps its argument calls it as written (#601), and a parameter the body assigns or copies into a local with no written
type keeps its declared type (`TypedCopies.keeps_its_type`), since that local may later hold any value of it.

### A type is filled by the classes that reach it

Every place names what it holds (D2635, D2637): no program and no library class writes `Anything`
(`validators/abstract_syntax_tree/anything_named` refuses it), so no type is filled with every class. A `type` is
filled by the classes that reach it, and a value moved from one `type` into another links them
(`Fitting.refill_a_shape`, remembered in `Context.shape_links`), so `follow_the_shape_links` repeats until no link
adds a class. A value narrowed to a `type` it may fit (`held.class.satisfies_type(Keyed)`) links its `type` to that one for
the classes that fit it (`Fitting.fill_with_the_fitting`, a link ending `>fitting`), so a class that reaches the value
later, as inside a copy per argument type built after the test, is tested and read as well (#712).
A hole `"{value}"` or `value.to_string()` on a `T?` of a `type` asking `to_string` passes the value into the
compiler's own `type Printable`, keyed `Printable` (`Fitting.shown_through_their_own`), which only a class with its
own `to_string` fills, so null shows `null` and nothing stands in for a missing one.

The reflection classes say what they hold with types a program can write. A `Spite.Attribute<Value>` is minted per
value type (`Writing.attribute_type_of`, `Instances.generic_instance_of`; its key starts `Spite.Attribute_of_`,
`Type.is_a_bound_attribute`): an instance's attribute named in the code or by a declaration answers one of its own
class (`Reads.named_attribute_object`), and a walk calls its function only on the attributes whose class fits that
function's `Value` (`WalkedLists.takes_the_attribute`), reading `.value` fitted into it. Its writer is a function of the
owner's class (`Writers.writer_of`) made only when `Value` is the attribute's own type. An instance's attributes listed as a
value are refused (`InstanceAttributeNamed`), since which attribute each item is would be known only while running.
An object made from a class known only at run time is a `Console.Debuggable` (`Making.made_anew_type`), and a
`Spite.Call` of a declaration known only at run time takes no arguments: its wrapper (`Wrappers.calling_on_wrapper`,
`_called_on`) tests the instance's class and calls the function, and stops for one that takes arguments. The REPL keeps each `var` in a singleton the compiler writes for its name
and class (`Reload.KeptValues`, `.spite/build/spite/kept_<name>_as_<Class>.spite`): `_loop.keep` and `_loop.kept` in the
session's code are the compiler's own calls, never library functions.

`==` on a value typed by a `type` or a union passes both sides into the compiler's own shape
`held_equals|<type>` (`Equality.held_equal`), whose one member `equals` every class that reaches the value fills with
its own `equals`, written or given (`Equality.need_the_held_equals`, through the same links as any shape). The lowering
dispatches on the left side's class and answers `false` when the right side's class differs
(`Conversions.compare_a_held_class`); a number, an enum or a name is unboxed first, an enum and a singleton compare as
they are.

### The low passes, in order

`low_optimization_passes/low_optimization_passes.spite` lists them, with the low proofs before the passes that
read them: the cold reports, the singletons made at the start, a first folding and threading, compile-time evaluation, inlining, compile-time evaluation again and the
specialised calls; then the placement (known headers, object placement) and the cleaning (thirty-five function
passes from settling the singletons to the last live values, the registers written more than once renamed into
one per write and joined again once copies are read through); then direct calls and the late inlining, the placement
and the cleaning again on the functions it changed; then, on every function again, leaving out the counts of data
constants, releasing in place, vector loops,
and the last shaping of blocks, live values and copy coalescing. A build that swaps code (`--hot-reload`, `--repl`,
`--repl-port`) runs none of them (`LowOptimizationPasses.run`, D3746, extending D3624): the lowered code goes straight
to the generator, so it starts fast and a reload can tell a function unchanged from its lowered code
([HOT_RELOAD.md](HOT_RELOAD.md#a-reload-writes-only-the-functions-whose-lowered-code-changed)).

## The folders

One layout for each kind of folder, so opening one says where its entry is. `folder_layout/` walks the compiler's own
folder classes with `crash`es decided while compiling, so a stage without its entry, a pass or proof folder without its
class, a low pass without the entry named for its folder (D1923), a rule folder without `Validator` or holding anything
else, a fix layer without `EveryFix` or a printer without `Printer` refuses the build, under `--check` too (D1885,
`spite_spec`'s `compiler_folder_layout_broken`). A `Validator` holds a `check*`, the entry that is handed content and
finds the mistakes in it (D1975, which replaces D1886). `compiler_contracts_are_true` holds that every stage has a `contract.md`, and that every `contract.md` names only files,
folders and flags that exist. The size of every file is held by `validators/abstract_syntax_tree/file_content_budget`
(D1854, D1925).

| Folder kind | What it holds today |
|---|---|
| stage (`name_resolution/`, `outputs/`, ...) | `<stage>.spite` (the folder's own file, the class `Stage`) and `contract.md` |
| high pass | `high_optimization_passes/<pass>/pass.spite` (class `Pass`) and its helpers |
| low pass | `low_optimization_passes/<pass>/<pass>.spite` (the entry the stage registers, named for the folder) and `pass.spite` (class `Pass`, the per-function work), with its helpers; some folders hold several entries (D1923) |
| proof | `proofs/<proof>/proof.spite` (class `Proof`) and its helpers |
| validator rule | `validators/<layer>/<rule>/validator.spite` (class `Validator` with a `check*` or a `refuse*`) and nothing else; `every_rule.spite` in the layer |
| fix rule | `fixes/<layer>/<rule>/fix.spite` (class `Fix`), and `every_fix.spite` in the layer; `fixes/fixes.spite` writes |
| printer | `printers/<printer>/printer.spite` (class `Printer`) |
| emitter | `generators/<target>/instructions/<instruction>.spite` per instruction kind |
| builder (`high_intermediary_representation/building`, `low_intermediary_representation/lowering`) | flat folders of one file per concern; a hub holding the exhaustive `switch`, and a `<hub>_state.spite` where the concerns share one state object: `lowering/function_lowering.spite` (`FunctionLoweringState`), `building/statements.spite` (`StatementsState`), `building/reflection.spite` (`ReflectionState`); `building/values.spite` has no state file, since its concerns take the `Values`. `low_optimization_passes/vector_loops` (`VectorLoopState`) is a pass split the same way |
| helper | next to what uses it: beside the one pass or proof that reads it; in the stage folder when several passes read it (`high_optimization_passes/references.spite`, `low_optimization_passes/machine.spite`); on the representation when proofs share it (`high_intermediary_representation/writes.spite`); in the tree's folder when rules and fixes share it (`abstract_syntax_tree/unused_names`). A pass may run another pass's `Pass` (`known_headers`, `partial_evaluation`), which is no helper (D1925) |
| other | `diagnostics`, `model`, `folder_layout`, `generators/<target>`, `development` (what a development start leaves to the first call), what the stages share: no stage of their own, so no layout beyond the emitter's; `cache` (its `contract.md`), the machine-wide store that sits at stage boundaries, which no stage knows it reads from ([DEVELOPMENT_BUILDS.md](DEVELOPMENT_BUILDS.md#2-the-cache)) |

The passes and proofs are registered in the constructor of the plan's list for their stage (`build_plan/`), in order;
that constructor takes the place of an `every_pass.spite` or `every_proof.spite`, and is the list a pass folder is
added to (D1924).

## The lowering of a function

`low_intermediary_representation/lowering/function_lowering.spite` is the entry of the lowering of one function. It holds
the exhaustive `switch`es over the values and statements (`lower_value`, `lower_a_statement`), the block and register
primitives (`emit`, `new_register`, `new_block`, `switch_to`), the small questions every concern asks (`is_a_pointer`,
`width_of`) and the setup of a function (`lowered`). Its fields live in one object, `FunctionLoweringState`, which every concern
takes (never the `FunctionLowering`, which would be a reference cycle). The concerns call each other both ways, since a
statement lowers a value and a value lowers a call, so none holds another as an attribute: a function that needs the
primitives, a switch or another concern makes one over the same state as a local (`var lowering = FunctionLowering(state)`).

`frame_lists` lays out the lists a frame holds and the appends of a slot, `counting` owns, retains and releases a value,
`statements` lowers a block and each statement, `values` the plain values, the operations and the objects made,
`calls` the calls, their arguments, function values and foreign calls, `singletons` the making, locking and sharing of
a singleton, and `conversions` the conversions, boxing, shape calls and the checks of decimals and ranges. The
collaborators that write one kind of function (`working`, `settling`, `callbacks`, `list_reads` and the rest) take the
`FunctionLowering` they write into and reach its fields through `lowering.state`.

## A checked operation is two instructions

An instruction does one job (D1939). A run-time halt the program must carry is an instruction of its own, never fields
on the operation it guards: `Instructions.Arithmetic` holds only the operation (target, operator, operands, width,
`is_signed`, `wraps`), and a `Check` right after it is the halt when the result does not fit or the divisor is zero,
holding only what its message needs (line, shown text, type, path, owner). The low `Stop` is the halt that always
fires; the high `Statements.Stop` and the `Branch` and `Stop` that `conversions` writes for a null read or an item
outside its list are the other halts. A compile-time refusal is never carried by a pass's data: it is a validator's.

Nothing ever stands between an arithmetic and its check, and the check reads no register: it belongs to the
instruction before it by place alone, as a compare belongs to the branch the emitter fuses it with.
`LowIntermediaryRepresentation.Checks` answers the questions a pass asks of the pair (`check_after`, `is_checked_at`,
`end_of`), and `operation_count` counts a pair as one, so no size limit moves. A pass that moves or copies an
arithmetic moves or copies its check with it (inlining, unrolling, the pairing of a division and its remainder); one
that removes an arithmetic as dead or hoists it as invariant leaves a checked one where it is; one that proves the
result fits removes the check (`checked_ranges`, `power_divisions`, `remainder_tests`, a fold into a constant). The
emitter writes the check with its arithmetic, as a jump to a cold stop, and writes nothing for the check itself.

## What a constructor takes

A model, instruction or value class takes in its constructor every field a construction decides, so a field added
later is a compile error wherever the class is built (D1932, D2000). Three kinds of field are not parameters:

- A fact a pass or a later step of the stage fills keeps its default, even where one construction already knows it:
  the ranges and folds on a `MachineOperation`, `Load.is_invariant` and `cannot_fault`, the `line` and `frames` a low
  call gets as it is emitted and inlined, `Call.is_guarded` and `hands_over`, the known arguments `split_classes` marks
  on a high call and its lowering carries, `Values.Call.is_a_join` (marked on the call `method_call` made), the case
  a `switch` names on its `Block` once the body is built, a `VectorLoop`'s steps and lanes, and a `Join`'s sources.
- A list starts empty and the constructions that have items fill it (`Block.statements`, `Stop.labels` and `numbers`,
  `CallAt.decimal_sizes`); it is a parameter only when every construction hands one over (`Call.arguments`), since a
  constructor is never an argument and a list parameter would cost every other construction a line.
- A field the constructor works out from a parameter (`value_type` of a `Values.Call`, an `AttributeRead` or a
  `NumberRoom`, `Class.Object.reflection_kind`).

State holders are not constructions: they start empty and fill as a stage runs, so no construction can forget a field.
They are the builders' shared states (`FunctionLoweringState`, `StatementsState`, `ReflectionState`, `SourceState`,
`VectorLoopState`, the compile-time evaluation's `State`, `EmitterState`, `AllocationState`, `ResolutionState`), the
building `Context` and its checkpoints, and the containers a stage fills past what their constructors take
(`ProgramModel`, `ClassModel`, `HighProgram`, `HighFunction`, `LoweredProgram`, `LowFunction`, `LowBlock`).
Three classes hold a part only some constructions build as one nullable value, which takes every field it holds
(D2001, D2060): a `MachineOperation` the source wrote holds its words as a `Values.WrittenOperation` (`null` on one the
compiler builds; `shown()` answers the whole text or nothing), a function or handle `Model.Type` its parameters, answer
and variadic mark as a `Model.Signature` (`signature_or_empty()` answers no parameters and no answer for any other
type), and a fused step `FunctionModel` its filters as a `Model.FusedStep`. A `Model.Type` keeps its two-field
constructor, since 158 of its 166 constructions name no signature. A `FunctionModel` holds four such parts (D2001,
D2060, D2075): what a written declaration says (`Model.DeclaredFunction`: constructor, conversion, preset, a template's
own index and the reflected answer, built once by `Reading.read_function`), what a specialisation binds
(`Model.TemplateBinding`, with a walked function pattern as a `Model.BoundPattern` and a compared enum value as a
`Model.ComparedValue`; each kind of specialisation builds it whole and hands it to `Reading.specialized`), what a walk
or known-argument copy knows (`Model.WalkCopy`, whose presence makes the function a walk copy) and the fused step.
Readers take `binding_or_empty()`, `pattern_or_empty()` and `walk_copy_or_empty()`, or ask the function
(`is_a_constructor()`, `template_index()`, `bound_parameter()`, `is_a_walk_copy()`). `FunctionModel` takes every field
a construction decides in its constructor, placeholders included: name, owner, answer, declaration, the four parts and
its four flags (`is_synthetic`, `is_written_by_the_compiler`, `is_an_attribute`, `is_a_function_member`), so none is
forgotten (Mortaro, D2075); a construction names a flag it sets with a local. Its `parameters` and
`known_parameter_functions` are filled by the constructions that have them, and `placed_at_line`, `inferred_owner` and
`narrowed_names` by a later step.

## Mentioned classes are read from a stack

`SymbolTable.read_class` reads a class and then each class its tokens name. A class naming another, which names
another, would nest one call per class (#611), so a reading waits instead: `read_one_class` parses a file and adds
a `MentionReading` (its tokens, the next token, the files the current mention found) to `readings`, and
`read_class` takes steps on the reading on top until the readings it added are done. A step reads the next file
a mention found, merges those files once all are read, moves to the next token, or removes a finished reading, so
classes are read and merged in the order nested calls took. Every step moves an index forward or empties the found
files, and a reading is added only for a file not yet read, so the steps end without a cap.

Only what a reading names is read (#694), unless `--check` asks for everything (#702). `read_the_program` and
`read_the_packages` go through `read_or_note`: a file of the program's folder, of a folder it loads or of a package
is read when `reads_every_file` (`--check`, or a session) or when it reopens a class declared outside its root; any
other one is left unread, and when the entry's loads are judged its tokens are lexed for the mentions alone, so the
judgement stays the one a reading would give. `follow_the_root` lexes a root's files and
parses only the ones that write a `load`, and applies those loads. When a build leaves files unread, it does this for
every file of a loaded root, its folders included (`follow_the_files_of`), and `read_the_program` does it for the
program's own root before it notes the unread ones, so a `load` in a file nothing names, or in one only a late read
reaches (a `tests/` file naming the class whose constructor loads a package), counts as it does when every file is
read (#705, D3342); the standard library's roots are followed for every file, their `spite/` folder's included, before the entry is read, so `common/` is a root by then and every class of the library is known to the entry's fixes. A standard library file
parsed by `tree_to_ask_about` is not parsed again when it is read (`parsed_once`). A reflection walk reads its classes late, through
`Instances.read_later_class`, which also merges a class of several files; `Folded.NarrowedReads` answers a name, a
position, `first()` and `is_empty()` over `nested_classes` or `Spite.Class.instances` from as few files as settle it,
and `CopiesWritten` reads the whole program for written copies only when the walked file is a generic class.
A late read checks the unions of a generic class it brings in once the resolver's own pass has run, and runs what
`symbols` runs over the program files it brings in (`SymbolTable.check_the_late_reads`): the doubled paths, the
repeated unions and types (`late_repeats` picks the repeats a late file is in, `Fixes.Symbols.EveryFix.fixed_late`
moves them) and the mapping
rules that read files (`Validators.Mapping.EveryRule.check_the_late`). A session
(`--repl`) still reads every program file, and `Types.check_a_class_member` reads them all, packages' too, before it
names who declares an unknown name. `follow_the_root` parses a file that may hold a build condition (`if build.`, `if true`)
as well, since judging one reads `Build` as it always did.

## A class of the library keeps its key

Every class of the standard library is in a `spite/` folder of the library (`common/spite/string.spite`), so each is
`Spite.<Name>` (spite_compiler#706). Inside the compiler a class is known by its key, and every class kept the key it
had before the move: `Mapping.StandardLibrary.key_of` drops the implied `Spite.` from a library class's key unless the
class is one the compiler builds itself (`keyed_in_the_namespace`: `Spite.Class`, `Spite.Function` and the other
reflection and machinery classes), so `String` is still `"String"` and `Spite.Class` still `"Spite.Class"`. No
program sees a key: a name is looked up from the nearest class outwards and reaches the library last
(`SymbolTable.find_files`, then `FolderMap.library_class_files_of`, which takes `X` and `Spite.X` alike), a library
class answers `Spite.<Name>` as its dotted name (`DescribedNames.dotted_name_of`), and a check that reads a name as
written asks `FolderMap.key_reached` for the key the name reaches. A class's nested classes are the ones its key holds (`FolderMap.nested_classes_of`), so `Spite.nested_classes` lists the reflection classes and a walk over it never reads the whole library.

## The resolver and the reflection builder

A class too large for one file keeps its fields in one state object, and each concern is a class beside it that takes
that object (never the entry, which would be a reference cycle), as the emitter does. The more basic class never
names the one above it.

The resolver (`name_resolution/resolver.spite`) only holds the state and the concerns and starts the resolution.
`ResolutionState` holds the fields; `same_members` finds a union or type already written under another name,
`instances` (the `monomorphiser`) is the worklist of classes to fill and the generic instances minted for it, `types`
resolves a written type, `owners` works out the owner and class of the names of a template, `reading` reads a class
file's declarations into the model, and `declared_names` reads the enums, unions and types a class declares. A class
waiting in the worklist is filled by a `Reading` that `instances` makes when it drains the list, since `types` asks for
a drain and `reading` asks `types` for a type.

### A class is filled once, in its turn

Name resolution never nests one class's filling inside another's, so its stack does not grow with the program (#609).
A class's enums, unions and types are read when it joins the program (`Instances.join`), before any class is filled:
`Owner.Kind` needs only those names, so a type naming one never waits for its owner. Then one loop drains the worklist
in the order classes joined, each class filled once. A drain asked for while that loop runs (a type resolved inside a
fill, a class read late) returns at once and leaves what it added to the loop. The one type that reads another class's
functions, `$value_type.argument_class("name", 0)`, is written in a template, and the class bound to `$value_type` joined
before the instance that binds it, so it has had its turn.

The reflection builder (`high_intermediary_representation/building/reflection.spite`) is split the same way, over
`ReflectionState`: `described_names` (names and paths), `features` (which reflection functions the program asks for),
`writing` (constants, locals and calls a fill writes), `class_objects` (the objects of classes, enums,
unions and types), `declarations` (the objects describing one declaration), `wrappers` (the wrappers of a described
function), `member_lists` (a class's attribute and function lists), `fills` (the fill of each reflection object) and
`making` (the constructor of every reflected class). A caller names the concern: `reflection.class_objects.class_object`,
`resolver.types.type_in`.

The statements builder (`high_intermediary_representation/building/statements.spite`) keeps its fields in
`StatementsState` (`statements_state.spite`) and builds a block and each statement. Like the lowering, its concerns call
each other both ways, since an `if` builds a block and a block builds a loop, so none holds another as an attribute: a
function that needs another concern makes one over the same state as a local (`var statements = Statements(state)`).
`statements` holds the block and body orchestration, the exhaustive `switch` over the written statements (`build`), the
variable, the evaluation, the return, an `if` up to its else branch and the `fallback`, the facts an `if` proves and what the builder
records for the proofs; `ifs` builds the chain of an `if`'s `else if`s, its else branch and the `if` whose condition
is decided; `assignments` writes a name, an attribute, a bound member, a shape and an index and forgets
what a write undoes; `loops` builds the `while`, the renewal of a list of lists and the checks a loop asks of a count
or a bound; `switches` builds the `switch`, checks its cover and its case kinds and reads a case's condition; `class_test_copies` builds the `then` of an `if`
on an `or` of class tests of one path once per class, each copy narrowed to its class; `crashes`
builds the `crash`, the guard's failure, and the site and identity a crash is recorded under; `reports` writes the
program that prints a crash's report and the parts of the failed condition it shows. A caller outside names the entry:
`statements.function_body_of`.

### The waiting functions are built in the order they were asked for

`Context.need` appends a function to `context.waiting` once; `Builder.build_the_waiting_functions` walks that list
from the front with an index, building each in the order it was asked for (what it asks for goes on the end and is
reached in the same walk), and clears the list once the walk reaches its end. Taking each one off the front instead
moved every function still waiting, once per function built: on a program of 7,200 files that was 69% of a
20-minute check (spite_compiler#812). The index walk is a hand-written form kept only until the compiler makes a
`remove_first` loop cheap itself (spite_compiler#828); then the plain loop comes back.

### An else-if chain is built in a loop

An `else if` is an else branch holding one `if`, so built by nested calls each link would deepen the stack by
`build`, `build_if`, `other_branch_of`, `block_of` and `build_all` (#612). `ifs.build_if` builds the chain in a loop
instead: `statements.built_up_to_its_else_if` builds an `if` up to its else branch and, when that branch is an
`else if`, does what those calls do before they build the inner `if` (enters the other branch, opens the block and
its statements, notes the statement), keeps what they would hold as an `ElseIfLink` and answers the inner `if`.
Once an `if` with no `else if` is built whole, the links are closed from the last, doing what the calls do after,
so every state change happens in the order of the nested calls. Each turn takes the next `if` written in the chain,
so the loop ends with the chain and needs no cap.

### An else-if chain is walked in a loop

The high representation keeps an `else if` as an else branch holding one `if` (`If.else_if()` answers that `if`; the
syntax tree's `IfStatement.else_if()` does the same), and a `switch` is built into the same chain, one link per case
(`Switches.switch_chain` builds the cases in order and links them from the last). A walker that went down it by nested
calls would deepen the stack by its block, statement and `if` functions for every link (#626), so every walker after
the parser takes the links in a loop: the passes, the proofs, the analyses of the high representation, the lowering,
the printers, the syntax-tree walk (`AbstractSyntaxTree.Walk`), the markup desugarer, the validators that go into
branches and the fixes that look for a chain's last line (`FixableSite.last_line_of`). A walker does what it does for an `if`, walks the `then` branch, and moves to the next link instead of
calling itself on the else branch. What it would do on entering the link's block (a scope, a saved flag, a counted
depth, a found statement) it does there, and what it would do on leaving (a fact joined after both branches, a flag
put back, a list replaced) it keeps per link and does from the last link back, so everything happens in the order
the nested calls took and no executable changes bytes. The lowering keeps what `lower_block` and `lower_statement`
would hold for each link in an `ElseIfLink` (`low_intermediary_representation/lowering/ifs.spite`). Each turn takes
the next link of the chain, so the loop ends with the chain and needs no cap. Freeing a chain is the free functions'
work ([Freeing a chain takes no stack per link](OPTIMIZATIONS.md#freeing-a-chain-takes-no-stack-per-link)).
Sampled on a 597-link chain and the 1201-case `switch` of `tests/file_content_budget`, no stage after the parser goes
deeper than it does for a 20-link chain; the deepest stack of a build is the formatter's (#608).

### An operator chain is walked in a loop

`a + b + c` is read left to right into a left-leaning tree, `(a + b) + c`, so a long sum is as deep as it is long
(#627). The parser already reads it in a loop; every walker after it takes such a chain in a loop too: it goes down
the left side while each left operand is another operation, handles the leftmost operand, then each link's right
operand and what it does for the link, from the lowest link up, in the order the nested calls took. The builder
(`Operators.chained_binary_value`) does so while each link is an ordinary arithmetic operation that reads its left
side first (no `and` or `or`, no decimal constant, no test of a class or a maybe), the lowering
(`Values.lower_operation`) while each link is an unfolded operation other than `and` and `or`, and the syntax-tree walk,
the formatter (`ExpressionPrinter.binary_text`), the rewriting of the passes, the ranges proof, the value walkers of
the passes, proofs and printers (`<walker>_in_a_chain`) and the syntax-tree checks of the builder, the validators and
the model (`InnerCalls.either_side_holds_a_call`, `ConstructorPaths.mentions_in_a_binary`) for every operation. A check
that only reads the tree (`Operators.is_a_decimal_constant`) walks its left side in a loop as well. A walker that answers a value for an
operation from its two sides starts from the answer of the leftmost operand and folds each link's right side into it
from the lowest link up (`operated` of the literal conversions, the printer's `operation_text`); one that stops early
stops the fold where the nested calls would have stopped (`is_a_quiet_operation`); what a walker did for a link
before going down (a step counted, a type counted, a compared side noted) it does for each link on the way down. So
no walker costs a frame per term of a sum. Walkers that follow only `and` and `or` (the narrowing of conditions, the
default guard's flip, the build conditions) still call themselves on the left.

The values builder (`high_intermediary_representation/building/values.spite`) builds the value of every expression.
Its concerns take the `Context` and the `Values` and do not hold their parent, as `declared_walks.spite` does, so
`Values(context)` and every caller that holds a `Values` stay as they are; the fields they share (`temporary_count`,
`spread_into`) stay on the `Values`. A concern that needs another makes one as a local
(`var fitting = Fitting(context, values)`). The order of the fits, of the calls and of the operators is written as plain
functions in each file, never as a list of rules, since the order is the meaning. `values` keeps `value_of` (the
exhaustive `switch` over the written expressions), `known_constants` and the helpers more than one concern uses;
`operators` builds the binary and unary values, logic, comparisons and class tests; `literals` the literal, default,
text, enum and `this` values; `fitting` the fit of a value to a type (`fitted`), its conversions, unions, shapes and
signatures; `collections` the list, dictionary and object literals, the index and the foreign call; `reads` the
names, members, getters, attributes and what a build setting reads; `walked_lists` the walks over the classes, values
and attributes a class declares; `arguments` the arguments of a call, their spreading and the refusals of a value passed;
`calls` the calls, constructions, member calls, presets and function values; `templates` the specialising of a member
template, pattern matching and the template match; `naming` plurals and inflection; `questions` the value calls,
the reflection questions, the waits and writes questions and the folded counts. A caller outside names the concern:
`operators.condition_of`, `fitting.fitted`.

A link never works over the links below it again, so a chain costs time in proportion to its length (#649). The
builder answers `is_a_decimal_constant` for every written link once, from the lowest up
(`Operators.decimal_links_of`), before it walks the chain (`chain_link_at`), and hands each link the constant fold of
the links below (`finished_with_the_folded_left`), which `operated_value` uses only while its left side is still the
one it was handed (no swap, no comparison of equals, no maybe made present). The ranges proof carries the range of
the links below up the chain (`prove_after_both` is handed both sides' ranges) instead of asking `range_of` of the
left side, which would fold the whole chain below each link.

### An operation is written out only when asked

A `MachineOperation` keeps how it was written for the texts that name it: the constant overflow error, the overflow
check's message in the executable, the optimization report and `--high-ir`. Its `WrittenOperation` holds the
expression it was built from (`expression`, `shows_its_sides` when its sides are the operation's left and right,
`before` for the `0 - ` of a negation), and `Printers.Spite.WrittenOperationPrinter` writes the text (`text`,
`left_text`, `right_text`) only when one of those asks. An operation the compiler made itself (`total + measure(item)`,
a banded loop's count) has no expression and keeps its text in `whole`, `left` and `right`. Writing the text of every
link of a chain while building would cost text as long as the chain for each link (#649). The tree an operation
points to is the one it was built from; a fix that rewrites the tree restarts the compile, so the text never shows a
later tree.

## The targets

A target is a folder of `generators/` (`windows_x64`, `linux_x64`), chosen once by which one `compiler/compiler.spite`
makes (`made_generator`, from `--target-operating-system`; the outputs stage takes either as an `Outputs.Generator`);
no other code asks which system it builds for (D1709). What every x64 target writes the same bytes for is shared in
`generators/x64`: the instruction encoding (`Encoder`, `Fixup`, the divisions by a constant `Magic` and
`UnsignedMagic`), the vector kernels and the register allocation. What a target alone owns stays in its folder:
its emitter, its calling convention, its executable format, its fault handler, its allocator of small blocks
(which asks the system for memory), and its hot-reload host.

The emitter (`windows_x64/emitter.spite`) holds the exhaustive `switch` over the low instructions and the walk over
functions and blocks. Its fields live in one object, `EmitterState`, which every helper class takes (never the
`Emitter`, which would be a reference cycle): `instructions/<instruction>.spite` writes one kind of instruction
(`instructions/decimal/` the decimal ones), and `fixups`, `frames`, `edge_moves`, `block_analysis`, `places`,
`runtime_routines`, `decimals`, `cold_stops` and `division` hold what several of them share. A constant two classes
use lives in `opcodes.spite`. A jump is written in the emitter, since a rotated loop emits the test of its head again.
After every function, the emitter writes the copies `low_intermediary_representation/alone_copies.spite` finds: a
function that both code run at once and code run alone call, written again with no lock on its counts for the code
run alone. Which copies there are is decided once for every target, as every decision about parallelism is (D4431):
a target's folder holds only the primitives of threads (starting one, its block, its waits and wakes).

The allocator never names a register a convention decides. It reads the target's `X64.CallingConvention`, a table
the target fills (`windows_x64/convention.spite`, `linux_x64/convention.spite` for System V): the registers that carry the first arguments, the registers a
call keeps (in the order values take them), the scratch registers a value may hold where nothing it lives through
calls, the first decimal register a call keeps (16 when none is kept), and the room a caller leaves above its
arguments (the shadow space).

`x64/allocation.spite` is the allocator's entry: its lists live in one object, `AllocationState` (`allocation_state.spite`), and
`allocate` calls the phases by name, each a class of its own that reads and fills those lists through the state it is given:
`lay_out_the_blocks` and `find_the_flow` (`block_flow.spite`: block layout, positions, edges, reachability, loop depths),
`read_the_operands` (`operand_readings.spite`: counts, constants, decimals), `fold_the_addresses` (`address_folds.spite`: fused
compares, folded addresses, rematerialised loads), `find_the_lives` (`lives.spite`: liveness, weights, live sets),
`build_the_intervals` (`intervals.spite`: segments and joined copies) and `place_the_values` (`placement.spite`, which asks
`occupancy.spite` what a physical register may hold where and `splits.spite` for the split and spill choice). `answers.spite` holds
what the emitter asks once the registers are placed (`home_of`, `moves_on_the_edge`, ...) and the small readers of the tables the phases share.
`NoAllocation` (`no_allocation.spite`) is the state a phase holds until its constructor is given the real one, so making a phase
builds no lists. Each phase reads what the ones before it filled. The layout runs first because the emitter reads it for a function
the rest skips, and liveness runs after the flow because it walks the blocks in layout order.

### The Linux target

`linux_x64` repeats the Windows emitter (D1709) and changes what Linux does differently. `executable_and_linkable_format.spite`
writes a static ELF64 executable at a fixed address (headers and code read and run, data read and write, data nothing
writes read only, a stack that never runs, and section headers for the tools). Its functions take System V arguments
(`frames.spite`: the whole numbers and decimals counted apart, the stacked ones above the return address; a resumable
function's frame comes in `rdi`), and `instructions/call_at.spite` calls a foreign function the same way, with `al`
the count of decimal registers. The lowering still names Windows' functions (`the system's TlsAlloc`, `Sleep`,
`WriteFile`, the C library's `roundf` ...): in a Linux build each is a routine of the target (`system_routines.spite`),
written with system calls, called the way the runtime routines call them (`rcx`, `rdx`, `r8`, `r9`) and keeping
every register but `rax`, reached through the same table of addresses a Windows build reads its imports from, so the
emitter's other files and the small block allocator are the Windows ones with `fs` for `gs`. The start routine
(`_start`, the entry) keeps the kernel's stack for the command line, gives the first thread its block (`fs`: its
identity at `0x48`, the thread slots from `0x1480`, where Windows keeps them) and leaves with what the entry answers.
A static build opens no foreign library but `libc.so.6`, of which it carries `write`, `isatty`, `strlen`, `exit` and
`_exit`, and every C library function the standard library's `linux` folder names that is one system call
(`system_call_numbers`: `read`, `open`, `statx`, `getdents64`, `socket`, `poll`, `fork`, `execve`, `inotify_add_watch`,
`getrandom` ...): `rcx` moved to `r10`, the call's number in `eax`, `syscall`, so it answers what the kernel answers,
a negative error number where the C library answers -1, and the library tests for below zero, which both mean.

What a Linux build cannot do is refused while compiling, never left to the run. Before emitting, `refusals.spite`
walks the low program and hands each finding to `validators/command_line/linux_build`: a foreign function that is not
one of those carried from `libc.so.6` (any other library, a callback into one), and a system routine the target has
no answer for (`SystemRoutines.answers`).
`validators/command_line/known_flag`'s `check_the_target` refuses `--hot-reload`, `--repl` and a run when the target
is not the system the compiler itself was built for. Every decision about parallelism (what runs at once, the pool,
the scheduler, their queues and the copies for code run alone) is the shared lowering's (D4431), and the thread
primitives it is made of are low instructions (D4432): `StartThread`, `JoinThread`, `ThreadIdentity` and
`ThreadPrimitive` (`lock`, `unlock`, `wait_on_condition`, `wake_one_on_condition`, `wake_all_on_condition`,
`let_the_thread_go`, `clock_ticks`, `clock_frequency`, `processor_count` and `pause`). Each target gives them its
system's form (Windows' `windows_x64/system_names.spite` names its kernel32 functions). On Linux they are system routines: `CreateThread` maps one region per thread (a guard
page, a 64 MiB stack as a Windows build reserves, a 256 KiB signal stack and the thread's 8 KiB block, its record at
`0x1F00`) and starts it with `clone` (`CLONE_VM|CLONE_FS|CLONE_FILES|CLONE_SIGHAND|CLONE_THREAD|CLONE_SYSVSEM|
CLONE_SETTLS|CLONE_PARENT_SETTID|CLONE_CHILD_CLEARTID`): the new thread's `fs` is its block, it keeps its identity at
`0x48`, sets its signal stack, calls the entry with the parameter in `rdi` and ends with `exit`. The kernel clears the
record's thread identity when the thread ends and wakes its futex, which `WaitForSingleObject` waits on;
`let_the_thread_go` gives the region back once the thread ended. A lock is a futex word (0 free, 1 held, 2 held with sleepers), a
condition variable a futex sequence a wake steps (a sleeper may wake early, as on Windows), `Sleep(0)` is
`sched_yield`, and `processor_count` counts the processors `sched_getaffinity` allows. What the standard library leaves to each system and a Linux build lacks (files, sockets, processes, time
zones ...) is refused by the library's `linux` folder itself, with a `crash` on a private `Build` field that is false.
A crash report walks its callers through the frame pointers: `RtlCaptureContext`, `RtlLookupFunctionEntry` and
`RtlVirtualUnwind` are routines that read the `rbp` chain (every code address has an entry, a frame pointer of zero
ends the walk), so no unwind table is written. A resumable function points `rbp` at its frame on the heap, so the
walk reads the table `unwind.resumable_frames` (each resumable function's start, end and outgoing room, written once
every function is placed): there the caller's `rbp` and return address are on the stack above the outgoing room.
`VirtualAlloc` maps 64 KiB more and keeps the 64 KiB boundary inside, as the small block allocator finds a block's
header by masking its address. `GetCommandLineW` rebuilds the command line from the kernel's arguments with Windows'
quoting (a `"` escaped, backslashes before a quote or the end doubled), so the settings read it as on Windows.
`AddVectoredExceptionHandler` keeps the program's `_fault_handler`, gives the thread a signal stack (`sigaltstack`)
and listens for `SIGSEGV`, `SIGBUS`, `SIGFPE` and `SIGILL` with `SA_SIGINFO|SA_ONSTACK|SA_RESTORER`. The signal handler
makes the Windows shapes the lowering reads on its signal stack: an exception record (the code the signal stands for,
`0xc00000fd` when a `SIGSEGV`'s address is within 64 KiB below to 1 MiB above the stack pointer; the faulting
instruction; read, write or execute from the page fault's error code; the address) and a context with the
ucontext's `rsp`, `rbp` and `rip`, then calls `_fault_handler`. When that answers (a code it does not watch), the
signal's default comes back and the instruction faults again, so the kernel ends the program as it would have.

## What the compiler writes itself

`Concurrent`, `Parallel` and their scheduler are not Spite classes: the lowering writes them as low functions
(`low_intermediary_representation/lowering/machine_writing.spite` is the kit). `scheduling.spite` writes the
scheduler (`_scheduler_*`: the frames each thread steps, joins, sleeps, the poll limit and the circle of joins),
`work_writing.spite` the functions of each handle and the table of calls in a row, and `cycle_guard_writing.spite`
the guards that cut a `to_debug()` cycle and a cycle of generated `equals` calls. A handle is a block the compiler lays out (`Spite.Work_of_<T>`: the frame
it waits for, its answer and its presence); the resolver makes its class model with no source, and its functions
have no body (`is_written_by_the_compiler`), so a call to one is an ordinary call. Only `to_debug` of a handle and
the stand-in for a null in a shape (`Spite.Absent`) are high functions the builder writes. A program that makes no
handle writes none of it, and a program that never starts calls in a row has no table.

The rest is Spite code. What does not vary with the program is library code: the fault and crash reports
`Spite.Fault`, the program's settings check `Spite.Settings`, the fallback ring `Spite.Asserts` and the deep copy
table `Spite.CopyTable` (`spite_standard_library/common/spite/`), read like any library class the first time a program needs one, so a program that never needs one reads none of it. These four and `Spite.Tree` are `Symbols.MachineryNames`: a program that names one, reopens one from a `spite/` folder of
its own, or names any `Spite.Internal` name is refused, a crash inside one names no values, and the `Spite`
class's reflected `nested_classes` leave them out. The reloader
`Spite.HotReload` and the REPL's console `Spite.ReadEvaluatePrintLoop` are library code too (HOT_RELOAD.md), and so
are the classes markup needs: `Spite.Tree` (the type `Placed` of a program's tree), `Spite.Taking` and `Spite.Taken<T>`
(a tag a running piece takes back) and `Node.remove_children` (how a live block takes its last run's tags out). What
the compiler writes as text is only what varies with the program (D4445): as a generated class under the program's
`.spite/build/spite/` with the library's rights, `Spite.ReloadPoint` (the build's values for the reloader,
`high_intermediary_representation/building/reload/source.spite`, with its value slots `kept_values.spite`) and, in a
REPL build, `Spite.Session` (`building/reload/session.spite`: the entry's members and the session's `var`s; the typed
`func`s and line go to `typed_lines.spite` beside it, which is checked as the program's own code); and, inside a
component's own class, the members markup desugaring adds, named and typed after its pieces. Even there a body that
is the same for every component calls the library instead of being written out (a watched object's
`jsx_watch_writes` only subscribes to its `Observer<String>`). A generated attribute holding a singleton (`_taking`,
`_live_reload`) is marked by the same rule as a written one (`Symbols.SingletonAttributes`, run again after
desugaring) and placed among the variables holding singletons, so `--final-classes` prints it where and as the
formatter writes it.

Beside every executable the compiler writes `<name>.functions`: one line per function of the code, its start and
end as offsets from the start of the code section and its key (`# spite functions 1`, then `start\tend\tkey` in
hexadecimal). Nothing of it is in the executable. When a native fault halts the program, the fault report reads that
file and adds `spite.function\t<key>` for the function that faulted and one `spite.caller\t<key>` for each frame it
walks up through the frame pointers; without the file it prints only the fault line.

## The unwind tables

Every executable carries the system's unwind data (`generators/windows_x64/unwind_tables.spite`): one entry per
function, pointed to by the exception directory and written at the end of the data section, saying how to step out
of it (`push rbp`, `mov rbp, rsp`; a resumable function pushes `rbp` and lowers the stack by its outgoing room), with
`_frame_handler` as its handler, and one entry for each part of a runtime routine (`runtime_routines.spite`,
`small_blocks.spite`) that lowers the stack, saying by how much (`sub rsp, n` at its start); the parts that do not are
leaves, and a call that never returns ends with `int3`, so its return address stays inside its routine; so does a function
whose last instruction is a call (`encoder.keep_a_last_call_inside`), which never returns. A free function whose last
step frees another object leaves its frame (`mov rsp, rbp`, `pop rbp`) and jumps to that free, an epilogue the unwinder
reads like one ending in `ret`
([Freeing a chain takes no stack per link](OPTIMIZATIONS.md#freeing-a-chain-takes-no-stack-per-link)). The
lowering writes three handlers (`lowering.spite`): `_fault_handler`, the vectored one, reports at once unless this
thread is in a foreign call and the fault is outside the program's own code, and then leaves it to the library's
own handlers; the current foreign-call site and library are kept in two thread slots (`TlsAlloc` at the start), so
the decision and the report's `foreign=` are the faulting thread's own, and a foreign call puts back the site it found
when it returns, so after a foreign call made from a callback the outer call's site holds again; `_frame_handler` reports a watched fault that
reaches a Spite frame and any unwinding through one; `_unhandled_fault`, the unhandled-exception filter, reports one
that reaches the bottom of a thread with no Spite frame on the way. All three call `_report_the_fault`
(`fault_report_writing.spite`), which steps a copy of the faulting context out frame by frame with the same tables
(`RtlLookupFunctionEntry`, `RtlVirtualUnwind`) and hands the report a chain of the return addresses that land in a
Spite function (an entry of the program's own image that names `_frame_handler`), since `rbp` in a resumable
function is its heap frame. Code a reload swapped in has no entries: an address inside a reload's place record
(HOT_RELOAD.md, "Crash reports inside reloaded code") is a caller too, and the walk steps out of it through `rbp`
when `rbp` points into the stack within 16 MiB (a resumable function swapped in ends the walk), so every build walks
the same frames (spite_compiler#874). A stop's
`spite.frame` lines walk the same way: `_callers`, which `Spite.Fault.frames` reads, captures the current context
(`RtlCaptureContext`) and steps it out into a chain of up to 257 callers on the heap, so a walk deeper than the 256
the library reads still says `more`. An
unwinding by Microsoft's C++ runtime carries the thrown exception's record inside its own, and the report names
that one.

## How the compiler is built

The repositories sit side by side under one folder, as `gh repo clone` names them: this one as `spite_compiler`
and [spite_standard_library](https://github.com/Spite-Language/spite_standard_library) beside it. The source is
written to the language this compiler checks: it reads the standard library it preloads (the `spite_standard_library`
cloned beside it, carried in the executable as `spite_standard_library://`, or `--standard-library-path=<folder>`), and every
rule the programs of [spite_spec](https://github.com/Spite-Language/spite_spec) check holds in it.
Nothing else is needed: no link, no copied file, no chain of older compilers. Two compilers matter, the installed
one and the one it builds, which becomes the installed one (D1887: "we just need the installed, and the new one we
generate which becomes the installed, if you need history go to git"). `bash scripts/bootstrap.sh` does it:

1. **The installed compiler** is `.spite/spite.exe` with its `.functions` file: the latest release's, in a fresh
   clone.
2. **It builds the source**, about ten minutes. The program's folder is `compiler/`, one level down, with the
   `spite/` folder it loads (`load "../spite"`, its settings) beside it, since the standard library is reopened from a
   `spite` folder beside the program (spite_compiler#718); the paths written into the compiler are the same in every
   checkout.
3. **The compiler builds itself** until two builds write the same bytes. That fixed point becomes the installed
   `.spite/spite.exe`, and the one before it is kept as `spite.exe.replaced<N>`. An installed compiler built from
   this same source is already the fixed point: its first build writes its own bytes and nothing is replaced.

Day to day nobody runs the chain: in `compiler/`, `../.spite/spite.exe --build
--executable-path=../.spite/spite_next.exe` builds the next compiler from the current source, and the
next one is kept when it rebuilds itself to the same bytes. The latest compiler builds the next one: a fresh clone
building from an old seed is not a goal, so there are no stepping stones and nothing proves a chain; the history is
git's (D1887). A change the current compiler cannot build is built through a compiler that accepts both forms. No
agent publishes a release; only Mortaro does (D1761).

## A failure stops its own check

A step holds no error text. When it finds something to judge (a folder name, a token it cannot read, a parsed
file), it hands it to the validator of that rule at once. The validator answers fine or a mistake, and the step
or entry that called it tells a mistake through `Diagnostics.Failure` right after the call. A mistake with one fix is fixed before it is told: the layer's fix rule changes the tree
first (below).

Reading a file judges nothing (D1975). The lexer reads every mark as a token of its own and keeps what starts no token
(a character with no token, a text, symbol or hole that never closes, a `$` with no name) as an
`AbstractSyntaxTree.Tokens.Unreadable`, then reads on after it. `spelling` walks those tokens and pieces and finds the
mistakes: a piece, two marks written together that Spite does not read (`->`, `++`, `//`, `/*` ...), a number whose
`_` or exponent is wrong, and, through `borrowed_word`, a word from another language. The parser reads the grammar;
where the token at hand does not continue it, it keeps an `AbstractSyntaxTree.Shapes.Unfit` (what it was reading and
the token's index) and reads on at the next safe point: the next statement of the same block, or the next
declaration of the file, past the braces the broken one opened (a `}` closing the block ends the skip). `syntax` is
handed the tokens and those pieces and finds every mistake: what each piece is (a keyword or reserved word where a
name goes, a codegen list, a `<<`, an `else` with no `if` ...) and the forms the grammar reads that Spite is not
(`assert`, `this.`, `load(`, a reserved word after a dot). It reports one mistake for each piece's region (the first,
form or piece), one on each line, none after a `func` met where a value goes (an unclosed brace swallowed the rest),
one for a run of statements standing in the file, one for every stray `}` there, and none where a keyword it told as
a name is used again, so a broken brace or name never floods the list. `spelling` likewise skips from a text that
never closes to the quote that was meant to close it, and tells a word from another language where it is first written. Holes in texts are read
by a lexer and parser of their own, and their tokens and pieces are judged the same way.

`validators/abstract_syntax_tree/every_rule.spite` runs `spelling` once the file is lexed (before `fixes/tokens`: a
file whose spelling is wrong stops there, since its tokens are not what was meant) and `syntax` once it is parsed,
gathers what they find in line order and hands it all to `Diagnostics.Failure.stop_every`, so one compile tells every
reading mistake of a file.

A refusal stops the check it happened in, and the compile goes on to the other checks. `Diagnostics.Gathering`
(a singleton) holds what was found, and what happens next depends on the check:

| The check | What a refusal does | Why |
|---|---|---|
| a rule of `validators/abstract_syntax_tree` on a read file, a proof | `Failure` keeps the problem and returns, and the walk goes on (`gathering.goes_on`); a rule gathers every mistake it finds into its one answer | they only read a whole tree or program; the compile server's rebuild of changed functions goes on the same way, and a read the building cannot make stands in as `Values.unbuilt()`, a null of type `nothing`, and the class asked of such a value (a call on it, a hole showing it) as the class being built (`Context.class_of`), since the answer is the gathered refusal and that build is thrown away (spite_compiler#805) |
| a rule that asks for another shape of a statement the builder builds the same either way (a `while` that is a template walk, an `if` chain that is a switch, a rest case, a returned local, a call on the same instance) when its fix cannot be written (a file holding markup) | `Context.tell_and_go_on` gathers it like a proof and the building goes on (spite_compiler#812) | the statement builds the same, so nothing is left half way; a round each cost a whole compile, which on a program of 7,000 files was 5 to 20 minutes per such line |
| reading a file (its lexer and parser), building a function or a class's defaults | a new round: `Diagnostics.Rounds` runs the compiler again, and that run skips the failed check | a step cannot be left half way, and nothing in the language unwinds it. A fresh run has no half-built state, so it cannot echo |
| anything else (the command line, the mapping, name resolution, the steps after the proofs) | everything found so far is told and the compile ends | nothing can go on without it |

The first run drives the rounds, so at most two compilers are in memory: each later round writes what it found to
`.spite/failed_checks.txt` (`Diagnostics.Ledger`) and answers `goes_on_answer`, and the last one tells everything.
A round costs one compile up to the next failure, the same as fixing that error and compiling again. A function's check is where it is written (its file and line, `FunctionModel.written_place`), so a failure skips every copy of it in later rounds (each class filling a generic one, each template or walk copy): those copies would fail on the same line, and a round each told nothing new while the check waited on them (#591). Rounds stop at
25 errors in the program or after `most_rounds`; the list then ends `and possibly more in the program`. A fix
written in a round restarts the compile from nothing, since the lines it found may have moved.

A stage does not run on a broken input. Once every file is read, any refusal so far ends the compile before name
resolution (`tell_if_reading_broke`); once every reached function is built, any refusal ends it before the proofs
(`Builder.build`), since a proof reads the whole build and would call a proven line unproven. The proofs all run,
and any refusal ends the compile after them. A refusal the builder makes first asks the proofs about what is recorded
so far, since a check of a plain value is a fix or a proof's error before it is a type error; only what does not need
the whole build answers then, so `present_values` waits, and the builder's own refusal is dropped when that found an
error in its function, as it may be an echo of it. So an entry file that does not parse, or one error
in a stage's input, hides what later stages would say; that is a missing error, never a false one, and `Gathering.add`
keeps only the first error of a line for the same reason. `Diagnostics.Listing` cuts the list to its limits.

## Fixes

What has exactly one fix is fixed in a program's own file instead of refused (D800, D1767). `fixes/<layer>/` holds
one rule per folder (`fixes/<layer>/<rule>/fix.spite`, a class `Fix()`), and each layer reaches its rules through
one entry, `Fixes.<Layer>.EveryFix`, called the way a pass is, just before that layer's validators, so a
validator only ever sees what stays an error:

| Layer | Entry, called from | Rules |
|---|---|---|
| tokens | `fixes/tokens/every_fix.spite`'s `fixed`, per file between the lexer and the spelling rules, so they see only what stays an error (`AbstractSyntaxTree.run`) | `byte_order_mark` (one at the very start of a file, which the lexer steps over), `line_break`, `misspelt_keyword`, `borrowed_word` (`import "folder"` or `require "folder"` alone on a line inside a function becomes `load "folder"`; `nil`, `let`, `const`, `fn`, `def`, `elif`), `written_number` (an exponent or a misplaced `_`), `compound_assignment` (`+=` and the rest, `++`, `--`), `borrowed_form` (`assert`, `load(...)`, `new X(`, `this.`/`self.`), `borrowed_mark` (`&&`, `\|\|`, `!`, a line-ending `;`, `&Type`, from the lexer's unread marks), `walked_index` (`value[attribute]` in a template over attributes), `written_declaration` (`enum X = {`, entry commas, a missing answer `:`, shape parameter names), `replaced_class` (`Nullable<T>`, `Vector`/`Items` of a plain class, `Parallel(f)`), `generic_line` (`generics $a` and `generic $a, $b`, one `generic` line each), `generic_place` (a `generic` line inside a function, and a function's `<$a, $b>` list, become `generic` lines at the top of the file, the lines between moving down) and `left_over` (code after a `}` on its line), which move the tokens after them one line down so the parser reads them on a line of their own; and after the parse, `missing_colon` (a case or a written key the parser stopped at for a missing `:`, with more on its line, gets the `:` and the file is parsed again) |
| syntax tree | `fixes/abstract_syntax_tree/every_fix.spite`'s `fixed`, per file as it is read (`SymbolTable.read_class`) | `misplaced_comment`, `declaration_order` (the printer prints declarations in the enforced order: attributes holding singletons, public, then private ones, each group apart by one blank line, and public functions before private ones; whether an attribute holds a singleton is marked on its declaration by `Symbols.SingletonAttributes` (from `fixed_with_the_symbols` and `Desugaring.run`, looking a class not mapped yet up in the folders the file's own loads name) before the fixes and the rules read the file; the order rule accepts a singleton attribute in its own visibility group too, so a file it never rewrites is not refused over what the reading program happened to load first), `type_member_form`, `after_return`, `local_names`, `null_class_test` (`value.class == Null` in a condition becomes `not value`), `default_guard`, `own_storage` (a bare attribute name inside its own setter or getter becomes `attributes["x"].value`, rebuilt as new nodes so no proof about a written node is undone); before them, right after the first parse, `doubled_path` (`Framework.Framework.Component` becomes `Framework.Component`, a folder being its own class) and then `own_namespace` (`Sidebar.Picker` inside `sidebar/` becomes `Picker`, in code and in tags): each takes the symbol table to look the mapped classes up and answers the text with the path cut where the tokens spell it, and `SymbolTable.read_class` reads the file again, `singleton_function` (`is_singleton()` returning `true` becomes the `singleton` line), `empty_constructor`, `load_path` (a `load` of an absolute path becomes relative to its file; of two loads in one block, one inside the other, the inner goes), `repeated_entry` (an enum value, a union member or a dictionary entry written twice alike loses the second), `joined_text` (`"a " + name`), `constructor_argument` (a constructor passed as an argument is made first as a local named for its class), `lone_hole` (`"{x}"` becomes `x` where the place converts it, `x.to_string()` elsewhere), `switch_cases` (a case written twice alike goes; a switch asking one case becomes `return`, one case and `_:` an `if` returning early, all cases but one alike an `if`/`else`; a `_:` after two named cases or more is left to `rest_case` after building, which knows the members), `nested_if` (an `if` holding only an `if`); with the symbol table (`fixed_with_the_symbols`), `singleton_binding` (a singleton bound as a local or made inline is bound once beside the attributes) |
| symbols | `fixes/symbols/every_fix.spite`'s `fixed`, once, when every class is read (`Symbols.run`), and it writes and restarts right there | `misnamed_path` (a file or folder of the program the mapping noted as having one right spelling is renamed, with the last segment of every `load` naming it, unless a `load` it cannot rewrite reaches it; what stays is refused by `validators/mapping/misnamed_path`), `library_load` (a `load` of the standard library in use goes: every program has it), `unneeded_load`, `repeated_declaration` (a `union` or `type` two classes of a root declare with one name and content moves to the class of the lowest folder holding every copy, where every class inside names it plainly); `fixed_while_reading` runs first, before a reading error is told: `misnamed_member` (an attribute, function or enum value the `names` rule held for its one snake_case spelling, renamed in every program file) and `old_spelling` (asked by `type_use` while a file is read: `Int`, `Bool`, `LocalDate` and the rest) |
| after building | `fixes/after_building/every_fix.spite`: `fixed_a_check` from the proof `proven_checks` before each refusal, `fixed_a_terminal_if` from `guard_asserts`, `fixed_a_walk` before the rules after building, `fixed_an_attribute` from `every_attribute_is_read`, `fixed_a_comparison` from `Operators.binary_value` while building, `fixed_a_negated_order` from `Crashes.judge_a_negated_order` while building a `fallback`, `fixed_a_type_test` and `fixed_the_type_tests_of` from `Statements` before a statement is built, `fixed_a_renamed_member` from `RenamedReads` while building a member read, `fixed_a_template_walk` from `Loops` before a `while` is built, `fixed_a_switch_chain` from `Ifs` before an `if` is built, `fixed_a_rest_case` from `Switches` while it reads a switch's cover | `proven_check` (a `crash` or `fallback` line that proves nothing), `decided_condition` (an `if`, a `while` or a `fallback` decided while compiling), `known_if` (an `if` on what is already narrowed, proven or a decided class test), `terminal_if`, `copy_to_narrow`, `ignored_parameter` (an unread parameter of a function that replaces another by reopening becomes `_name`), `unread_plain_local`, `unread_attribute`, `swapped_comparison` (`count < total` with a wider `total` becomes `total > count`: the tree's sides swap in place, since the build already read them), `negated_order` (`fallback not (count < 0 or count > limit)` becomes `fallback count >= 0 and count <= limit` when every order it turns compares whole numbers: the syntax-tree `default_guard` cannot see types and keeps the `not`, and building notes each order's types in `Context.orders`), `type_test` (`value.class == AnyCustom` against a `type` or a union, in an `if`, `while`, `fallback`, `return` or local's value, through `and`, `or` and `not`, becomes `value.class.satisfies_type(AnyCustom)`, and `!=` its `not`: the call replaces the binary in its parent before the statement is built), `renamed_member` (a read of a library member that was renamed, `call.line` on a `Spite.CallDeclaration` or `.owner` on a `Spite.Function` or a `Spite.Attribute`, takes the new name, `call.source_line` or `.instance`, in the tree in place; a function value's is fixed by `fixed_a_renamed_function_value` from `Reads.function_value_member`); while building and resolving names: `respelled_member`, `suggested_type`, `generic_arguments`, `symbol_for_text`, `operator_call` (through a `type` or a union too, and `set_at` on a line of its own as `[] =`), `accessor_call` (with `get_attribute('x')`, `set_attribute('x', value)` and `get_this()`), `memory_read` (`_memory` in a number's own class becomes `this`), `conversion_by_name`, `class_test_on_a_value`, `returned_local`; `template_walk` (a `while` a template says becomes that template's line, the counter, the result's empty start and a returned answer after it going: the rule writes the line and the fixer parses it), `switch_chain` (three `if`s or more comparing one enum value with its values and returning become one `switch`, when they name every value, a trailing `return` or `crash` going, or when one statement after them, or their `else`, becomes the case of the values they leave out), `rest_case` (a `_:` after cases naming every member or value goes; any other `_:` in a program's file is the error), `suggested_type` names a class in a call too (`Server.Component.Eye()` becomes `Component.Eye()`: `Types.called_path_at` finds the written path on the line in the file's tree, and the fix registers its replacement; a loaded folder's file, never rewritten, keeps the error), `generic_arguments` removes `<...>` after a codegen value inside a generic class too, since it means nothing in every instance alike, and `accessor_call` writes `count.set_this(4)` as `count = 4`. An expression these replace is registered with `Printers.Spite.Replacements` and printed in place of the one written, since the build is still reading the tree (a slot assigned while building made the proofs distrust every read across it) |

A fix rule changes the tree it is given (a statement replaced in or removed from the block that holds it, a
declaration moved between files) and answers a `Diagnostics.Problem` with `is_fix` for each change. Whether a fix
can be done is its validator's to decide (D2005): the fixer asks the rule, acts on `is_fixable()`, assumes the
problem is there and only rewrites. Every fix works this way: its rule answers each candidate with a `check...` that
returns a `Validators.Answer` (fine when the line was fixed already), and what the fixer needs to rewrite (the keyword
meant, the name without its underscore, the statement at a site, the writes to remove) it asks the rule, never decides
(D2055). The after-building rules are `proven_check` (for `proven_check`, `known_if`, `decided_condition` and
`copy_to_narrow`), `guard_assert` (`terminal_if`), `read_attribute` (`unread_attribute`) and the syntax
tree's `unused_names` (`unread_plain_local`, `ignored_parameter`, handed the replacing functions the symbol table noted); what they share about a site (its tree, whether its line was fixed, whether
replacing an `if` moves a name onto another) is `HighIntermediaryRepresentation.Building.FixableSite`. The symbols rules
are `validators/mapping/` `misnamed_path`, `library_load` (handed a `Mapping.LoadedLibrary`, the load's folder and
whether another library holds it, which `read_one_load` finds with the load's own IO), `unneeded_load` and
`repeated_declaration`. A proof or step asks the rule, calls the fix when the answer is fixable, and
tells the answer otherwise. A fix never writes. A rule called while the proofs still read the blocks hands its change to the owner instead (`replaced_later`, `cut_later`, `renamed_with_the_last_fix`), which makes it right before writing. A rename changes only the name a declaration or an identifier holds, so nothing proven about a value's slot is assigned again. A library file, a pinned
package's file, a generated class, a generic class and a walk are never fixed: their
mistakes stay errors.

One owner writes, `fixes/fixes.spite` (`Fixes.Fixes`, a singleton): no step, validator or proof writes a file or
restarts.

- `rewritten` prints a file read with `printers/spite`'s `Printer`, and when the text differs from the file
  checks that it reads back to the same text with every comment and every text's value (`validators/abstract_syntax_tree/formatting`),
  writes it, and prints the `fixed:` lines, or `formatted <path>` when no rule changed it; the symbol table then
  reads the written text again.
- `found_later` keeps a tree a fix changed, a file not yet on disk included. `run`, called once the proofs end, by
  the symbols layer and by
  `Diagnostics.Failure` before it tells an error, prints every such tree and reads each back, writes them only when
  all of them read back, then makes every move `moved_later` kept (a file or folder renamed, the last noted first, so
  what a folder holds moves before the folder), prints the `fixed:` lines and
  runs the compiler again with the same flags, folder and environment, answering what that run answers (D1833).
  The number of restarts so far travels in `SPITE_FIX_RESTARTS`; past 8, the compiler names the fix that keeps
  coming back and crashes.

A `fixed:` line names the line the mistake was on in the file that run read.

`symbols/repeated_declarations.spite` (`Symbols.RepeatedDeclarations`) finds what repeats and decides where each lands
and whether it can: it needs every file of a root, so the fix runs after `read_the_program`, the first moment every class
the compile will use is read, and before name resolution, which would otherwise read each class's copy. The syntax-tree
layer sees one file at a time, and the after-building layer comes after name resolution has already minted a type for
every copy. What cannot move stays in `SymbolTable.repeated_declarations` for `validators/mapping/repeated_declaration`.

### A fix rests on no narrowing a proof took back

A fix of a check (`proven_check`, `decided_condition`, `known_if`) rests on what building narrowed, and a later proof
may still take that narrowing back: `narrowings_kept_across_calls` (a call or a write between the check and a read,
a loop's next pass) or a loop's narrowing (`loop_narrowing`, `refuse_undone_loop_proof`). So `fixed_a_check` marks
each such fix, with the renamings it made (`rests_on_a_narrowing`), and a refusal of those proofs drops every marked fix before it stops
(`a_narrowing_was_taken_back`): the compile fails with those lines as they were, and prints no `fixed:` line for
them. Every other fix is still written by a failing compile, so an error in code a decided test removes goes with it.
`copy_to_narrow` is not marked: it rests on nothing changing the source between the copy and its reads, which is
what those proofs check themselves. A refusal that stops building before the proofs run cannot know, so a fix
marked before it is still written.

Fixes stop at the root's boundary (#719): `FolderMap.is_past_the_root` tells a file outside the namespace the compile
uses as root (the standard library, a loaded package or folder, anything outside the program's folder but the `spite/`
beside it), and `SymbolTable.is_never_rewritten` holds for it, so nothing is fixed, formatted or renamed there and what
has one fix stays the validator's error, as in the library. A file other programs may load too (`FolderMap.is_shared`,
the `spite/` beside the program included) is also never judged by this program's reach (#711):
`KeptCopies.may_change_under` counts every call between the narrowing and the read, and a read through a getter, since
what a call reaches (the classes a `type` hands it, a function value, a drop) depends on the program loading the file
(#809), and `proves_a_check_of_a_proven_value` asks no presence fact (they are this program's), so the copy and the
check stay with no error and a shared file is judged the same whoever loads it.

A `load` nothing names is removed (`validators/mapping/unneeded_load`) by the mentions in `SymbolTable.mentioned_from`;
`Symbols.LoadedMentions` scans every file of every loaded folder nothing read yet before the fix runs, so a name in a
file the program never reaches keeps the load `--check` needs for it (#808).

A bare name resolves in the file's own namespace, then `Spite`, then the other roots (#720, `SymbolTable.files_named`);
the program's root is reached only from its own files (`may_reach_into`), so a package's `Function` is never the
program's.

## A refusal names what the program wrote

A crash report holds each call's answer in a hidden local (`___reported_1`, `reports.spite`: `held_answer_of`), so
the condition it builds names that local. `Context.reported_texts` keeps what each one holds as the program wrote it,
and a refusal that prints a part of that condition prints it with `Context.written_text_of`, which shows the call
instead of the local (`crash thing.pop().class == Thing`: "'thing.pop()' is a Thing here, ..."). Paths and keys
still print the hidden name, since a second `thing.pop()` is another call.

## Validators

`validators/<level>/<rule>/validator.spite` holds a class `Validator()` whose `check(...)` takes the data the rule
needs. The folder is named after the rule, and the validator holds every word of its error.

Anything that can go wrong hands its state to a validator, which answers fine, fixable or a mistake (D2005,
spite_compiler#407). The answer is one class for every rule, `validators/answer.spite` (`Validators.Answer`): `fix`
names the fix when one can be done, `mistakes` holds the problems with the rule's words in the order it found them,
and `tell()` stops with each
(D2006). A validator never applies a fix and never does IO: a step that writes, removes, moves, connects or runs git
records what the system answered as a fact (`CommandLine.Attempt`, `Mapping.GitRun`) and hands that, and a file is
read elsewhere and its content handed in: the symbol table reads the markdown each comment links and whether each
linked `.spite` file exists into a `Symbols.LinkedFiles` before a file's rules run, `ForeignConstants` reads what a C
header declares a function to answer into a `HeaderAnswer`, and the settings record what the environment handed into a
`CommandLine.HandedSetting` (D2055). A rule that needs what a step can answer (whether two signatures are the same, a
literal, a member kept inline, whether a walk drops an answer) is handed that step (`Values`, `Operators`, `Fitting`,
`Constraints`, `Keys`, `DroppingWalks`, a proof, a pass) or the site it recorded, and asks it itself (D2055).
Every rule answers through `Validators.Answer`, those a fixer asks and those it does not: its `check...` returns the
answer and never stops in place, and the step or entry that called it tells it right after the call (`answer.tell()`),
so the first error told and the list are what they were when a rule stopped where it found the mistake. A rule that
walks while the gathering goes on gathers every mistake into the one answer, in the order it finds them; a rule that
asks another takes its answer (`take`) or returns it. The high entry's `mistake` and `mistake_at` build an answer
with the site's place (`problem_at`), and its `tell` judges what the proofs recorded first, then tells; a building
step or proof tells through `Context.tell(answer)`, which asks the entry.
`validators/mapping/misnamed_path` is an example: its fixer asks it and renames only what it answers fixable
(`symbols/load_reach.spite` is what both read about the loads), and the mapping's entry tells what it answers wrong.

- A rule lives at the earliest level that has the facts it needs, and runs as soon as those facts exist: a file's
  rules run right after the file is parsed, before the next file is read.
- A validator never changes what it is given.
- Each layer reaches its rules through one entry, `validators/<layer>/every_rule.spite`, called the way a pass is
  (D1750): the syntax tree's `check` per file, name resolution's `check` once the model is resolved, the high
  representation's `check_an_evaluation` and the like as the builder meets each statement, the command line's
  `check` once the program's `Build` settles
  the settings (`take_the_build`), and the mapping's `check` once every mapped class is read (the end of
  `Symbols.run`). The high entry also holds `mistake`, which a rule answers with its own words, and `tell`, which
  judges the sites the proofs have not judged yet before it ends the compile, so the earliest error is the one told;
  the wording helpers the rules share (`article_of`, `is_a_number`, `plain_class_name`,
  `shown_function_name`) sit beside it. A check still
  written inside a step moves behind its layer's entry (spite_compiler#243).
- A rule is a `check` or `check_...` that receives the data it is about (what the resolver found, the built value,
  the site a proof recorded) and decides: a step never tests the condition and then asks a validator to word it.
  Name resolution hands its rules a `NameResolution.Place`, which finds the function a message names only when one
  is told.
- A proof decides what it proves and hands what breaks it to a validator of its own
  (`validators/high_intermediary_representation/<rule>`), never to a shared one.
- A check no program can reach, a fault of the compiler itself, is a `crash` on a condition named for the fault
  (`expects_its_slots_fresh`, `hands_the_count_it_keeps` and `writes_what_nothing_else_holds` in the lowering,
  `low_intermediary_representation/written_functions`), not a rule with a message.
- `diagnostics/failure.spite` (`Diagnostics.Failure`) ends the compile; only `Validators.Answer.tell`, an entry or a
  proof builds one. A
  command-line rule that stops a run with no compile to tell it in (`--connect`, a compiler not handed its flags)
  prints its `error:` line itself and exits with 1.
- A validator finds the mistake itself (AGENTS.md): it is handed content and decides from it. No caller decides a
  mistake and hands it the kind, the words or a flag to print (D1975).
- The test `tests/compiler_rules_are_validators` of spite_spec reads this source: every
  `validators/**/validator.spite` defines a `check`; no file outside `validators/` and `proofs/` defines a
  `refuse...` or builds a `Diagnostics.Failure`; no file outside `validators/` calls a `.refuse...(`, hands its own
  words to a `.stop(...)` or to a rule's `check...` (a text written in the call), hands a rule's `check...` a symbol
  (the kind of a mistake it named), or (outside `diagnostics/`) prints a `console.error` and exits; inside
  `validators/` no `check...` refuses before it tests anything, none is handed the kind of its mistake (an
  `enum Mistake`, a `Mistake` or `mistake:` parameter) or a `Boolean`, none does IO (`Directory(`, `File(`,
  `Process(`, reading or writing a file, the working directory), none rewrites (`is_fix`, a writer's `..._later(`),
  none stops in place (outside the entries and `answer.spite`, no `Diagnostics.Failure(`, `.stop...(` or `.tell(`:
  it answers, and its caller tells), and no rule words a fault of the compiler; and under `fixes/<layer>/` no function answers a `Boolean` and every
  `fix.spite` acts on a rule's `is_fixable()`. It keeps no waiting list: whatever breaks one of these is
  refused. It judges samples
  written for it (a printer, a validator handed a Boolean that does IO and rewrites, a caller handing words, a
  fixer that decides, a rule that stops in place), to show each is refused.
- A file over its file content budget ([the rule](https://github.com/Spite-Language/spite_documentation/blob/master/style.md#the-file-content-budget))
  is told alone, by `validators/abstract_syntax_tree/file_content_budget` as soon as the file is parsed: the file is
  then read no further, so no fix or walk meets a tree of any length (D2594). No list or flag excuses a file.
- A file's rules read one `AbstractSyntaxTree.Walk.Walk`: every block, statement and expression of the file with
  its line and function, made once. A message quotes code through `printers/spite`.
- A rule that needs the whole program runs once the program is complete; a rule about one class runs per class,
  and a reload runs only those.
- The message says what the old compiler's message says (the old compiler's diagnostic programs), in this compiler's
  words, and a `conformance` test of [spite_spec](https://github.com/Spite-Language/spite_spec) pins it.

## Printers

`printers/<what>/printer.spite` holds a class `Printer(input)` answering `text(): String`. A printer never writes
a file and never changes its input.

- `printers/spite` prints a tree as Spite: a statement or an expression to quote code in a message, and a whole
  file (`Printer`, with `LineBreaking` for lines over 120 columns) as the one way a file is printed: the
  same tree always prints the same text, with the comments the tree holds (a function's, the class's heading).
  `Fixes.Fixes` writes what it prints ([Fixes](#fixes)); `--final-classes` writes its merged classes as
  `printers/final_class` prints them.
- `printers/diagnostics`, `printers/high_intermediary_representation`, `printers/low_intermediary_representation`,
  `printers/optimization_report`. `--high-ir` and `--low-ir` write the two
  representations next to the executable, as `<program>.high_ir.txt` and `<program>.low_ir.txt`.

A text that is an identity (a type's key, an instance's name) is not printing: it belongs to the step that owns it.

## Passes

`<stage>/<name>/pass.spite` is the pass of the folder (a proof's is `proof.spite`); a high pass's and every proof's fits the stage's type, and a low pass's entry class is `<name>.spite`. What several low passes
and low proofs read the same way is a reader at the top of `low_optimization_passes/` (`Operands`, `Flow`,
`BlockEdges`, `Dominance`, `RegisterLives`, `SingletonTests`), not part of any one pass. A unit pass reads one
function or class at a time; a program pass needs the whole program (tree shaking, inlining across classes,
placement of objects that leave their function). Each optimisation and each proof is a pass of its own (D1086,
D1087), and nothing that builds a representation also optimises it.

## Proofs

`proofs/<what_it_proves>/proof.spite` proves one fact over the whole built high representation and hands
what breaks it to its validator (D1072). A proof that decides whether code is accepted runs here, after every
function is built and before any optimisation, so what a program may say never depends on how well it is optimised;
a proof that only makes code cheaper records its facts for the passes after it, where those facts exist: on the
high representation as a `Proof`, or on the low representation as a `LowProof` run among the low passes. `PROOFS.md` lists every proof, the
pass that makes it, and the ones still made inside a step or a pass, with why.

## A walk stops where it passed before

A walk that follows names, functions or registers keeps what it passed and stops where it would pass one again,
never after a set number of steps (#581): a set limit drops answers silently. So it ends, since a program holds
finitely many of each. In name resolution, a template's parameter handed on through helpers stops at a helper it is
already in, and the class of a local read from another local stops at a name it read; building, the walkers a known
walk hands its list to stop at a walker they asked already, and a C type renamed by `typedef` in a header stops at a
name it passed (a header renaming in a ring). Before, they stopped after 8, 8, 4 and 16 steps. The copies the
builder makes stop the same way (#601): whether a known list stays as it was follows the helpers it is handed to and
stops at a helper's parameter it is already in, which answers that the list may change; whether a walk drops its
answer stops at a template it is already in; a copy for a constant argument is made once per function and constant
at any depth, and ends because a constant is only read from the program (a name, a number, a list of its classes or
declarations, their counts and lengths, the pieces of a known text), never built from another, so there are
finitely many; a per-type copy calls a function already on its way as written when its types grew since (above).
They stopped after 8 copies or 8 calls before.

Measured (#581) building the compiler and the 3 027 spec programs: none of these walks went as far as its old
limit.

Measured (#601) building the compiler and the 3 143 spec programs: copies for a constant go 2 calls deep in the
compiler and 10 in the spec programs, past 8 only in `walk_helper_chain_nine_deep`, whose false `crash` in the ninth
helper is now decided and refused (it ran until then); per-type copies go 6 deep in the compiler and 2 in the spec
programs, and met a function already on their way once in the compiler (`Operators.operator_call`, with types of the
same size, so copied as before) and only in `typed_copies_end_at_a_recursion` in the spec programs; a known list was
handed to a helper 1 998 times in the compiler and 22 in the spec programs, never on to a second helper; the dropped
answer walk followed one template, never a second.

## Memory

- An object lives on the heap and is freed by reference counting (D658); where the proof `objects_in_the_frame`
  records that an object never leaves its function, the pass `object_placement` places it in registers or the frame
  instead. The lowering writes every count:
  - a value is owned (a new object, a call's answer, a text constant, a box) or borrowed (a read of a local, an
    attribute, a list slot, `this`, a singleton);
  - a place that keeps a value (a local, an attribute, a list slot, a function value's receiver, an answer) retains
    a borrowed one and releases what it held before;
  - an owned value nobody keeps (an argument, a receiver, a tested or discarded value) is released after its use;
  - a caller holds what it passes for the whole call, so a function counts only the parameters it assigns again
    (and every parameter of a step of a `Concurrent` work); the caller counts an argument or a receiver read from
    a place the call may assign, and lets it go after the call (`high_intermediary_representation/assignments.spite`,
    recorded by the high pass `call_assignments`, answers what a call may assign, following every call to the end);
  - every block releases its locals when it ends or returns; a local declared from an attribute or a list slot
    that nothing after it in its block can write holds it uncounted;
  - `_release` frees an object whose count reaches zero through its class's `_free_<class>`: `drop()` first, then
    a list's items, the attributes that hold objects, and a buffer's bytes. A class whose links can hold a structure
    as deep as itself (`lowering/deep_links.spite`) is freed onto a pending list, its `_free_<class>` calling
    `_free_onto_<class>` and `_free_the_pending` (`lowering/pending_frees.spite`)
    ([Freeing a deep structure takes no stack per level](OPTIMIZATIONS.md#freeing-a-deep-structure-takes-no-stack-per-level)).
  - a cycle no proven form frees is freed by a count that knows it: the holder of a store that can close a cycle
    is a suspect, and trial deletion from the suspects runs at drop points and at the end
    ([A cycle is freed by a count that knows it](OPTIMIZATIONS.md#a-cycle-is-freed-by-a-count-that-knows-it)).
- A `Buffer`'s room is sized by the compiler (D659): a buffer proven never to grow keeps its bytes inside the
  value that holds it, exactly `size` of them; every other buffer keeps a heap block that grows.
- A class whose only memory is a room of at most 8 bytes, and nothing else, is a number: its value travels in a
  register (`Integer`, `Boolean`, ...), and its room is materialised in the frame when its bytes are read.

### A drop carries its place

Every `_release`, retain and `free` the lowering writes carries a `LowIntermediaryRepresentation.DropSite`
(spite_compiler#692): the line of the statement it is written for, the name it drops (a local, a parameter, an
attribute, or `a made <class>` for a temporary) and why it happens there: the end of its scope, the function
returning, an overwrite, a hidden name, the last use, or a proof (D2595's cleared closing slot, D755's back reference,
D2690's held-back owner, a cycle suspect or drop point). `Counting` makes them (`drop_site`) and `emit` gives any left
without one a plain one; `Freeing` names the attribute its holder lets go, at the attribute's line. A pass that turns a
drop into others hands the site on (`released_in_place` to `_free_by_class` and `_cycle_let_go`), and one that proves a
drop away records it on the function's `proven_drops` (`object_placement` for the frame and registers, the lowering for
an unreached holder and a value handed uncounted to its keeper). A function `identical_functions` folds into another
keeps its own sites on the program's `folded_functions`, so a class whose free function another class's replaced still
lists its attributes' drops at their lines. `--low-ir` prints each as `| site: ...` and each proven
one as `proven, no drop written: ...`; `--optimization-report` lists those of the program's own files under "Drop
places". The sites are read only by those printers: no pass decides anything from them, so the program built is the
same with or without them.

### The list let go at exit

A singleton and a reflection object each have a slot of state (`singleton.<class>`, `singleton.<kind>:<name>`): the
object, the next slot on the list, whether it is made, its `drop()` or let-go function and the thread making it.
The thread that wins the claim on a slot (a compare-exchange of its state) makes the object and pushes the slot on
the list the program lets go of at exit, newest first. Two threads can each be making a different one at the same
moment, so the push is a compare-exchange on the list's head that reads the head again and retries when another
push came between, instead of a plain store that would lose one of them.

### Work a condition needs runs where the condition reaches it

Building a value can need statements before it (a temporary that holds a call's answer once, an object literal's
fields): the builder keeps them pending and writes them before the statement that reads the value. The right side
of `and` and `or` is reached only when the left does not decide, so its work cannot be written before the whole
condition: that would run a call the program skips (`shown and maybe_true()` asks `maybe_true` when `shown` is
false) and read a temporary on a path where it was never set. When the right side needs work, the builder holds
the answer in a `Boolean` local set to the left side and writes the right side's work, then the assignment of its
answer, in an `if` that runs only when the left side did not decide. A `while` whose condition has work holds its
answer the same way: a `Boolean` local starts true, and each round of the loop does the work, sets the local to the
condition and runs the body in an `if` on it. The work is written once, so its temporaries live and die within a round
and a fact a proof records on a value holds for every round that value is reached by.

### A fold keeps the calls it was asked of

A read worked out while compiling (`thing.pop().class` is `Thing`, `count().attributes` is empty) answers without
the value it was asked of. When that value calls (`reads_without_a_call` is false), the builder keeps it as pending
work (`Operators.run_what_a_fold_drops`), so the call runs once, where the condition reaches it, and the answer is
still the folded one. A value that only reads folds with nothing kept.
