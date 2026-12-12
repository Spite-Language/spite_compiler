# high_intermediary_representation

The program as values and control flow, once every name answers and every type is known.

## What it takes and answers

It takes the `Model.ProgramModel` the name resolution answered and answers a `HighProgram` (`high_program.spite`): every
function the program reaches built as a `HighFunction` (`high_function.spite`) with a body of `Statements` over
`Values`, and what the builder recorded for the proofs.

## Why a second shape

The abstract syntax tree answers where a name was written. The high representation answers what the program *is*: a
value has a type, a call names the function it reaches. The proofs and the high passes read it because a question
like "is this call ever reached" or "may this value be null" has no answer on the syntax tree.

## The files

- `high_intermediary_representation.spite`: the entry, `HighIntermediaryRepresentation(model, resolver, flags)`; its
  `run` makes the `builder.spite` and builds.
- `builder.spite`: builds every reached function, one at a time, as names ask for them, through `building/`; then
  builds the functions nobody calls for their errors and puts back what they made (`building/checkpoint.spite`,
  `building/model_checkpoint.spite`, [ARCHITECTURE.md](../../ARCHITECTURE.md#checking-the-functions-nobody-calls)).
- `building`: the builder's concerns, one file each, around the `Context` it builds in (`building/context.spite`) and
  the sites it records for the proofs (`building/recorded_site.spite`).
  `building/statements.spite` is the entry of the statements builder: it keeps its fields in one object,
  `StatementsState` (`building/statements_state.spite`), which every concern takes (never the `Statements`, which would
  be a reference cycle). The concerns call each other both ways, so a function that needs another makes one over the
  same state as a local (`var statements = Statements(state)`). `building/statements.spite` holds blocks and bodies,
  `build`, the variable, evaluation, return, `if` and `fallback`; `building/assignments.spite` the writes;
  `building/loops.spite` the `while`, the renewal of lists and the loop checks; `building/switches.spite` the `switch`;
  `building/class_test_copies.spite` the `then` of an `if` on an `or` of class tests of one path, built once per class;
  `building/crashes.spite` the `crash` and the site it is recorded under; `building/negated_reading.spite` the facts the last left side of an `or` chain gave, which the next link takes; `building/reports.spite` the programs that
  print a crash's and a fallback's report.
  `building/values.spite` is the entry of the values builder: `Values(context)` keeps `value_of` (the exhaustive `switch`
  over the written expressions) and the helpers several concerns use. Its concerns take the `Context` and the `Values`
  and never hold the parent; one that needs another makes it as a local (`var fitting = Fitting(context, values)`).
  `building/operators.spite` holds the binary and unary values, logic, comparisons and class tests;
  `building/type_tests.spite` a class test, `value.class.satisfies_type(...)` on a named value's class and the classes it fills that `type` with;
  `building/literals.spite` the literal, default, text, enum and `this` values; `building/fitting.spite` `fitted`, the
  conversions, unions, shapes and signatures; `building/collections.spite` the list, dictionary and object literals, the
  index and the foreign call; `building/reads.spite` names, members, getters and attributes, `building/types_as_values.spite` a class or a type named as a value (`Holder`, `Holder.Measured`), `building/enum_conversions.spite` an enum read by its path from text or a number (`to_<enum path>()`), `building/build_setting_reads.spite` the build settings read as constants;
  `building/walked_lists.spite` the walks over what a class declares; `building/arguments.spite` the arguments of a call
  and their spreading; `building/calls.spite` calls, constructions, member calls, presets and function values;
  `building/templates.spite` specialising, pattern matching and the template match; `building/naming.spite` plurals and
  inflection; `building/questions.spite` value calls, reflection questions, waits and writes questions and folded counts.
- `building/folded/constants.spite` and `building/folded/known_copies.spite`: what a question on a class known while
  compiling answers, and the copy of a function that knows it.
- `building/writers.spite`: the writer a `Spite.Attribute<Value>` carries when `Value` is the attribute's own type, a
  function of the owner's class that writes the field; `Spite.Attribute.set_value` calls it. A write through a union or
  a `type` is refused (`validators/high_intermediary_representation/attribute_kind_written`).
- `building/reload/kept_values.spite`: the REPL's `_loop.keep` and `_loop.kept`, a write and a read of the singleton
  the compiler writes for each kept name and class.
- `building/typed_copies.spite`: the copy of a function whose parameter is a union or a `type` (or a generic holding
  one) for the types a call hands it (`Model.TypedCopy` on the copy), which the builder builds like any function, so
  each copy is checked as written for its types ([ARCHITECTURE.md](../../ARCHITECTURE.md#a-call-copies-a-function-taking-a-union-or-a-type)).
- `statements` and `values`: the representation itself, data only, one file per kind; the unions of both are
  declared in `compiler.spite`. `values/written_operation.spite` is no value: it is the words a
  `MachineOperation` the source wrote holds.
- `ownership`: which parameters a function keeps and how a value is used, which the lowering counts with.
- `layout.spite`, `waits.spite`, `assignments.spite`, `singleton_forms.spite`, `coarse_loops.spite`, `quiet_values.spite`,
  `list_gets.spite` and `setup_list_walk.spite`: what the high passes record on the program for the lowering.
- `presence_facts.spite` and `narrowed_read.spite`: what is proven present and what is narrowed; `writes.spite`: which write undoes a narrowed read, for the proofs that ask.
- `made_once.spite`: which attributes only their own default gives a value, a new object, so a constructor's write through one is to an object its own construction made (`assignments.spite`).
- `kept_lists.spite`: which lists only their class reaches, and which subscribers only that class's changes tell, for the narrowings (`assignments.spite`).
- `where_function_values_are_set.spite`: where the program set an attribute to a function value, which a "may assign" error names on its path (`assignments.spite`).
- `run_at_once.spite`: which functions may run at once with other code and which run alone, for the proofs that ask
  (`set_lists`, `alone_counts`).

## What the builder does

It only builds: a rule decides every error, so every check the builder meets is handed to the rule of
`validators/high_intermediary_representation` that owns it, with what was built; the rule decides and answers, and the builder tells a mistake through
`Context.tell` and the layer's entry. What a program may say is decided by the proofs before any pass runs, and what is cheaper by the
passes after them; nothing that builds the representation also optimises it.

**An argument is passed by its parameter's type only.** The builder fits each argument to its parameter (made nullable,
boxed into a shape, widened, narrowed) by the two types alone, and the lowering passes the value it lowered, so the
callee is handed the same thing whether the caller's value is a local, an attribute, a list item or a call's answer.
Where the value came from decides only how it is counted (owned, borrowed or held), never what is passed.

**A crash and an assertion are one statement.** Both stop the program when their condition does not hold: a `crash` is a
guard that stops the program where a `fallback` stops the function. The builder builds both as a `Stop` statement with
the text the program prints when it stops.

**An index is a call to `get_at`.** `a[b]` is a shortcut for `a.get_at(b)`, and `a[b] = v` for `a.set_at(b, v)`; the
builder builds the call.

**The owner of a call** is the class whose function it reaches, so two functions of one name apart: a call with no
receiver reaches the class the file declares, a call of a class's name makes an object of it, and a call on an
instance reaches the class of the value the receiver holds. A receiver whose class is not known names no owner.
