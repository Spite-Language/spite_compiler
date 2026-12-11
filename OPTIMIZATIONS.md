# Optimisations

What the compiler does on its own to make a program faster or smaller, worked out while compiling. Each section
says what the optimisation does, when it applies, when it does not, what a program can observe of it, and shows a
small program. None of them changes what a program prints, returns or crashes with: only its time and its memory.

## A function does not count its own parameters

A function's parameters are held by its caller for the whole call, so the function does not count them: it reads
them as they are and lets nothing go when it returns. The caller holds what it passes: a name of its own (a local
or a parameter), `this`, a singleton, or an object it has just made and lets go after the call.

**When it applies:** to every parameter the function never assigns. A function that writes `parameter = other`
counts that parameter, since the assignment lets go of what it held. A function that runs as a step of a
`Concurrent` work (one that can wait) counts its parameters too, since its frame outlives the call that started it.

**What the caller counts instead:** an argument or a receiver read from a place the call may assign (an attribute
the callee, or anything it calls, writes; a list slot; a back reference; the answer of a wait) is counted by the
caller before the call and let go after it, so the call cannot free it under the callee
([An attribute a call cannot assign is passed without counting](#an-attribute-a-call-cannot-assign-is-passed-without-counting)).

**What a program can observe:** nothing but time. `drop()` runs at the same moment as before, since the count a
call made was never the last one.

```spite
func Naive() {
    var rows = List<Integer>()
    rows.append(3)
    var total = first_of(rows, 0)
}

func first_of(rows: List<Integer>, at: Integer): Integer {
    return second_of(rows, at)
}

func second_of(rows: List<Integer>, at: Integer): Integer {
    var found = rows[at]
    crash found
    return found
}
```

Neither `first_of` nor `second_of` counts `rows`: `Naive` holds it in a local for both calls.

## An attribute a call cannot assign is passed without counting

An argument or a receiver that is an attribute, or a path of attributes (`settings.limits`), is passed as it is
when nothing the call can run assigns any attribute along the path: the object that holds it holds it for the whole
call. The compiler works out, for every function, the attributes it assigns and the functions it calls, and follows
the calls to the end, so the question is answered for everything the call can reach.

**When it does not apply:** when the call, or anything it reaches, assigns an attribute on the path, assigns one
of that name through a shape, calls a function value whose function may (any function the program takes as a value
counts), runs a `drop()` that may (a `drop()` can run wherever a count is let go, so every `drop()` counts), waits
(`Program.sleep`, a join, a blocking read, where other work runs), or hands a function to C that may call it back.
Then the caller counts the argument for the call. A path through a back reference is always counted.

**What a program can observe:** nothing but time.

```spite
var readings = List<Integer>()
var settings = Settings()

func measure(at: Integer): Integer {
    return reading_at(readings, at) + offset_of(settings.limits)
}
```

`reading_at` and `offset_of` assign neither `readings`, `settings` nor `Settings.limits`, so both are passed
uncounted. Ten million calls of `measure` went from 0.35 s to 0.22 s.

What each call may assign is found by the high pass `high_optimization_passes/call_assignments`, which records it
for the lowering.

## A name holding an item or an attribute is not counted

`var held = this.part`, `var point = points[position]` once the read is proven, or a list's own
`var held = _read_value(index)`, does not count `held` when nothing after it in its block can write the slot it
came from: no assignment of an attribute on its path and no call that may
write one, no write into a list of that class (`_write_value`, `_forget_value`) and no call that may make one. The
name is then read as it is and let go of nothing when its block ends. This is what makes a list's templates
(`contains`, `index_of`, `join`, `copy`, and the others handed a function that cannot write the list) read their
items without counting them, and a loop that reads `var point = points[position]` and only reads its attributes
neither counts nor lets go of each point (`objects_of_one_class_sit_together`: 94 ms before, 64 ms after;
`report_over_records`: 866 ms before, 517 ms after).

**When it does not apply:** when the name is assigned again anywhere in the function, when what it came from is
itself a name that is assigned again, when anything after it in the block may write the slot (by the same rules as
the [attribute passed to a call](#an-attribute-a-call-cannot-assign-is-passed-without-counting)), or in a step of a
`Concurrent` work. Then the name counts what it holds.

An `append` (to this list or any other list of its class) is not such a write: it fills the empty slot past the
end, so it never replaces or lets go of an item a name holds. A loop that reads `var item = items[index]` and
appends to another list of the same class, as `deep_copy()` does when it copies a list into a new one, holds each
item without counting it. Only where the list holds its objects inside its storage (see [a list's objects sit
inside its storage](#a-lists-objects-sit-inside-its-storage)) does an append count as a write, since growing the
storage moves the slot the name points into.

**What a program can observe:** nothing but time.

```spite
func contains(value: $element_type): Boolean {
    var index = 0
    while index < _length {
        var held = _read_value(index)
        if held == value {
            return true
        }
        index = index + 1
    }
    return false
}
```

## An item a call cannot let go is passed without counting

`buckets[customer].append(order)`, after a `crash buckets[customer]` that proves the read, passes the bucket to
`append` as it is in its slot, with no count taken and none let go, when nothing the call can run writes an item of a
list of that class (`_write_value` or `_forget_value` on it, followed through every call, and every `drop()`), the
list itself is a steady path (a name, `this`, a singleton or attributes no call assigns), and the index and the
call's arguments are plain reads: the slot holds the item for the whole call.

The same holds for an item passed as an argument: `length_of(tracks[at])`, after `crash tracks[at]`, passes the
track as it is in its slot when the call cannot write an item of a list of that class, the list is a steady path,
and every argument of the call is a plain read or such an item read.

**When it does not apply:** to an item read without its `crash` (the read may be missing), to a call that may write
a list of that class or reach a `drop()` that does, to arguments that are calls, to a call through a function
value, and in a function that waits. The item is then counted for the call as before.

**What a program can observe:** nothing but time.

## Storing an object into a list counts it only when it changes the slot

Writing an object into a list's slot compares it with what the slot holds. When it is the same object, nothing is
counted and nothing is written; otherwise the new object is counted and the old one let go, as before.

**When it applies:** to every write of an object, a union, a shape or a function value into a `List`, a
`Vector` or an `Items` slot.

**What a program can observe:** nothing but time.

```spite
var held = names[at]
crash held
names[at] = held
```

Ten million such write-backs went from 0.36 s to 0.23 s.

## Defaults the constructor replaces are never made

`var values = List<Integer>()` written beside a constructor that sets `values = List<Integer>()` itself made the
default list and freed it at once. A constructor that assigns an attribute before anything can read it makes its
objects with a copy of the class's defaults that leaves that attribute out, so the default is never made.

**When it applies:** to an attribute the constructor assigns in its own body, outside any `if` or loop, before
any statement that reads it or that names `this` other than to assign or read an attribute (a call on `this`, or
`this` passed on). The default left out must be quiet: a constant, a text, or an object whose making calls nothing
the compiler cannot see the end of, cannot stop the program (a check on its arguments that the constants given to it
decide is followed), and whose class has no `drop()`. A making that reads only what is left out with it only touches
objects it made itself, so it may write through their attributes (`state.symbols = starting_symbols`); an append to
a list of its own is followed through the list's own code by the
[run below](#a-making-that-runs-to-its-end-on-what-it-makes-is-quiet), with no rule of its own.

A default may read an attribute that is left out with it: `var writing = Writing(state)` beside `var state = State()`
goes when the constructor replaces both. Each constructor's left-out defaults count when the compiler asks whether
making that class is quiet, so a tier of objects that each hold the next, and each replace what they hold, makes
nothing it replaces at any depth. The compiler asks again until nothing more can be left out.

The answer for a class depends only on the class and what its making reaches, never on the order the classes are
asked in or on another class's question: a function refused only because the question already runs it (a recursion)
is refused for that question alone, and asked afresh by the next one (spite_compiler#783). Two identical classes in
one program both get their copy of the defaults (tests/identical_classes_both_leave_out_replaced_defaults).

**A singleton a default uses first:** making a singleton can be seen, so a default left out still uses every
singleton it would have used, in the same order and at the same place among the other defaults: its object is not
made, and the singleton's first use stays. The default is not quiet at all if it holds on to the singleton in any
other way than an attribute of the object it makes (a local, an argument, a union), reads anything of the
singleton, calls it, or uses it only on one side of an `if`.

**When it does not apply:**

- an attribute that stays reads it: a later default that reads an attribute whose own default is left out keeps both;
- it reads an attribute that stays, or a left-out attribute that holds one, unless the constructors of its makings
  only keep what they are given (each statement stores into the new object, with no call and no write through what
  it is handed), and the constructor reaches it having run only plain writes, touching nothing that stays:
  `var values = Values(context)` goes beside a `context` that stays when `Values` only stores it. Holding what stays
  is carried along a chain: `var writer = Writer(keeper)` stays when `keeper` holds a kept object and `Writer` could
  change it. The plain writes keep the moment a `drop()` runs where it was: what a left-out default held is still
  held by what stays until the constructor replaces that default;
- the class's defaults name `this`, or write anything but an attribute of `this`: the class is made from all of its
  defaults. The defaults are given in the order their reads need
  ([classes_and_files.md](../spite_documentation/classes_and_files.md#defaults-are-given-in-the-order-their-reads-need)), so none
  reads an attribute before its default is written;
- a singleton is written, called or passed on anywhere in the making, which is a change the rest of the program can
  see; output, a foreign call, a wait, a loop, arithmetic and a check the constants do not decide are not quiet either;
- the constructor returns first or names `this` before it assigns the attribute.

**What a program can observe:** fewer allocations. A default left out is not made, so nothing it would have made
is ever counted, dropped or freed.

```spite
var values = List<Integer>()
var label = "none"

func Holder(start: Integer) {
    values = List<Integer>()
    values.append(start)
    label = "made"
}
```

`Holder(start)` makes neither the default list nor the default text. Three million holders went from 3.1 s to
1.5 s.

```spite
var state = State()
var writing = Writing(state)
var reading = Reading(state)

func Concern(starting_state: State) {
    state = starting_state
    writing = Writing(starting_state)
    reading = Reading(starting_state)
}
```

`Concern(state)` makes one object, however many concerns hold the next: its constructor's makings are all it runs.
A compiler split this way (#302) went from 17.5 s to 0.56 s to check `tests/enum_reflection`, against 0.62 s for the
same compiler before the split, and the compiler as it stands from 0.70 s to 0.52 s, since `Values(context)`, made
all over its builder, no longer makes another `Context`.

A copy written by the compiler (`copy()` and `deep_copy()` of a class that has none of its own, without a table)
assigns every attribute itself, so it makes its object with no defaults at all: copying an `Order` whose defaults
make a `Customer` and a `List<Line>` makes neither
(`a_deep_copy_is_written_per_class_with_a_table_only_where_a_graph_needs_one`: 37 ms before, 22 ms after).

The trimmed defaults are decided by the high pass `high_optimization_passes/replaced_defaults`, which records them
for the lowering.

A build that swaps code (`--hot-reload`, `--repl`) leaves them out the same way, except that no making leaves out a
default by what the code after it writes. It asks again on every reload
([HOT_RELOAD.md](HOT_RELOAD.md#a-reload-asks-again-which-defaults-a-constructor-leaves-out), spite_compiler#802).

## A making that runs to its end on what it makes is quiet

```spite
var no_program = Model.ProgramModel()
var layout = Layout(no_program)

func Layout(starting_program: Model.ProgramModel) {
    program = starting_program
    offsets["Spite.FunctionValue.address"] = 16
    program.order.each(note_the_back_references)
    if program.reload_host {
        seed_the_class_ids(program.reload_host)
    }
    ...
}
```

`Layout(no_program)` loops, writes a dictionary and can reach a `crash`, so the rules
[above](#defaults-the-constructor-replaces-are-never-made) cannot call it quiet. But the program it is handed is one
its own defaults just made: its lists are empty and its `reload_host` is `null`, so every loop stops before its first
turn and the `if` is never taken. When a default left out is not quiet by those rules, the compiler runs its making
while compiling, on what the making itself makes ([the proof](PROOFS.md#a-making-that-runs-to-its-end-on-what-it-makes-changes-nothing)):
numbers, `null`, text constants and the objects it makes are known, everything else (a decimal, a parameter of the
class whose default it is, an object handed in) is not. If the run reaches its end, the default is quiet and goes. Every `FunctionLowering`
the lowering makes (one per lowered piece of code) replaced a `FunctionLoweringState` whose defaults made a whole
`ProgramModel`, `Layout` and `LoweredProgram`; it now makes none, and `tests/enum_reflection` builds in 1.22 s instead
of 1.79 s (median of 10, #326).

**When it applies:** to a default the constructor replaces, or one nothing reads, whose making
`high_optimization_passes/replaced_defaults` asks about. The run follows calls into the functions of the objects it
made, `if`s and loops whose conditions it knows, and the standard library's own code for lists, dictionaries and
buffers like any other code, so a program's own class built on a `Buffer` is followed the same way. It knows a text
constant as the `String` the lowering writes for it (its length and its bytes, never written to), and each compiler
intrinsic that code meets by what the lowering makes of it, written once in
`low_intermediary_representation/lowering/meanings.spite` and worked out by the machine's own arithmetic
(`low_intermediary_representation/numbers.spite`): a buffer's typed reads and writes over the bytes it holds,
`_resize_room` as a real resize, a list's `_item_size`, `_read_value`, `_write_value` and `_forget_value`, `_key_bits`,
the bit operations and wrapping arithmetic of whole numbers (unsigned ones compared unsigned), and a narrowing by the
bounds the lowering checks. No class is named: `List.append` and `Dictionary.set_at` run their own code.

**When it does not apply:** the run gives up, and the default is made as written, at anything it cannot follow: a
condition it does not know, a write or a call on an object it did not make, a write into a text constant, a `crash` or
a stop it reaches, a conversion or arithmetic that could stop the program, an intrinsic with no meaning written (a
foreign call, the system, a wait, a function value's bits), a function value called, a class with a `drop()`, a
singleton called or made with arguments, more than 100000 steps or 48 calls deep. A singleton the making
uses first keeps that first use, as above. A `fallback` the run takes is followed (its quiet record of the
taken fallback is not output), so a making left out leaves no line in the trail of taken fallbacks a crash report
prints.

**What a program can observe:** fewer allocations and less time. The run is the making's own work, so leaving it out
leaves out nothing but that work.

## A default only left-out defaults read is never made

```spite
var no_program = Model.ProgramModel()
var no_resolver = Resolver(no_program)
var context = Context(no_program, no_resolver)

func Fitting(starting_context: Context) {
    context = starting_context
}
```

The constructor replaces `context`, so [its default goes](#defaults-the-constructor-replaces-are-never-made), but it
never assigns `no_program` or `no_resolver`, whose only reader was that default. Nothing can tell those two were made,
so they go with it: `Fitting(context)` makes one object. The compiler split into concerns held this way (#301) made
84,692 symbol tables to check `tests/enum_reflection`, one more set per concern it made; it now makes 283, and checks
it in 12% less time than before the split, and builds it in 3% less.

**When it applies:** to an attribute no built function reads or writes, other than the defaults of its own class
reading it through `this`, whose default is quiet by the rules above and reads only what is left out with it, when
every default that reads it is left out by that constructor. Its slot stays and holds null, which nothing reads and
letting go of the object skips. A build that swaps code leaves it out too, and a reload that starts
reading it makes it in every live object first ([HOT_RELOAD.md](HOT_RELOAD.md#a-reload-makes-a-default-it-reads-again)).

**When it does not apply:**

- any other read or write of it, a `copy()`, a walk over the class's attributes or a read through another object
  included, or a default that stays reading it (for that constructor: another constructor may make it);
- it is the name of a member of any shape, since a read through a shape or a struct handed to a foreign call does not
  name the class;
- the classes whose layout others rely on (`Buffer`, `String`, `ForeignCallback`, `Spite.*`) and the attributes the
  lowering reads by name.

**What a program can observe:** fewer allocations and time. A default that prints, writes through what it reads, can
crash or holds a `drop()` is not quiet, so it stays and runs in order; a singleton it uses first is still used there.

## A default replaced right after its making is never made

```spite
func built(): Panel {
    var panel = Panel()
    panel.title = "outer"
    var note = Note()
    note.content = "first"
    panel.children = [note]
    return panel
}
```

`Panel` declares `var children = List<Component>()`, and `built` replaces it before anything reads it, so the panel is
made with a copy of its defaults that leaves `children` out: the default list is never made. A tag
(`<Panel><Note /></Panel>`) is written this way, so every tag with children made a list and dropped it at once:
`tests/jsx_nested_tags_set_children` went from 1337 allocations to 833.

**When it applies:** to a local declared with a making (`var panel = Panel()`), for each attribute assigned on it
(`panel.children = ...`) in the statements right after, in the same block, before any statement that reads the
local. A statement in between may declare, assign and call anything that does not name the local: until the local
is read, nothing else holds the object, so nothing else can read its attributes. Its constructor, if it has one,
must not read the attribute or name `this` other than to assign or read an attribute. The default left out follows
the [rules of a default the constructor replaces](#defaults-the-constructor-replaces-are-never-made): it is quiet,
no default that stays reads it, and a singleton it uses first is still used there.

**When it does not apply:** an `if`, a loop, a `return` or a `crash` before the assignment, a statement that reads
the local (passing it, calling it, reading any attribute of it) or assigns it, an assignment whose value reads the
local, a singleton, a class whose layout others rely on (`Buffer`, `String`, `ForeignCallback`, `Spite.*`), a
making that leaves out nothing more than its constructor already does, and a build that swaps code (`--hot-reload`,
`--repl`), where the making's code would rest on what its constructor's body reads; what each constructor leaves out
still goes there ([HOT_RELOAD.md](HOT_RELOAD.md#a-reload-asks-again-which-defaults-a-constructor-leaves-out)).

**What a program can observe:** fewer allocations. Each such making runs its own trimmed copy of the defaults,
shared by every making that leaves out the same attributes.

## A deep copy is written per class, with a table only where a graph needs one

The builder writes each class's `copy()` and `deep_copy()` (`high_intermediary_representation/building/copying.spite`)
when the class declares none: a new object made with no defaults, and every attribute assigned from the original,
through its own class's `deep_copy()` for an object, a union or a shape, and as it is for a number, a `String` or a
singleton. A copy keeps the original's shape (D2545), so a class copies through a table (`Spite.CopyTable`), made
for that call, which remembers every object copied, unless [the proof](PROOFS.md#a-deep-copy-copies-a-graph-with-its-shape)
shows nothing its copy reaches can be reached twice; such a class's copy is a plain sequence of copies and stores,
with no table, no lookup and nothing remembered.

```spite
var id = 0
var customer = Customer("", 0)
var lines = List<Line>()
```

`order.deep_copy()` copies the customer and the lines through their own functions, with no table at the `Order`,
since nothing an `Order` holds leads back to it and nothing a `Customer` reaches is a `Line` or a `List<Line>`.
The lines themselves go through one table, since two of them can be one object.

**When it does not apply:** a class that declares its own `deep_copy()` is copied through it. **What a program can
observe:** nothing but time and allocations: the copy is what [the rule](https://github.com/Spite-Language/spite_documentation/blob/master/memory.md) says.

## A deep copy nothing changes is the original

A copy is worth making only if something tells it from the original: a write to one that the other must not see,
or a question about which object it is. Where the proof [a copy nothing changes is the
original](PROOFS.md#a-copy-nothing-changes-is-the-original) holds, `var copies = orders.deep_copy()` (or `copy()`)
makes nothing: the high pass `high_optimization_passes/shared_copies` declares `copies` from `orders` itself, so it
is the original counted once more, let go at the end of its block like any name.

**When it applies:** the copy is the whole value of a `var` of the copied class, made from a local, `this` or an
attribute read from one of them, by a `copy()` or `deep_copy()` the compiler writes or the library's `List` or
`Dictionary` has. From the copy to the end of its block nothing writes anything: no attribute, no list, no bytes of
a buffer, in the statements or in any function they call (or any `drop()` a release could run), and nothing calls a
function value or a foreign function or makes a function value; a name declared before the copy is assigned only
a number, a `Boolean` or an enum, and a `return` answers only one of those, so nothing of the copy outlives it. A
copy passed on to a call is shared too, since a call that writes nothing keeps nothing. The copied classes (the
class and everything its attributes, items, keys and values hold) are the program's own or the library's `List`,
`Dictionary`, `String` and `Buffer`, have no `drop()`, hold nothing through a back reference, never lead back to
themselves, are not singletons, and nothing in the whole program asks which object one of them is (an
`===` or `!==`, or an `==` that still compares identity; a test against `null` aside)
or keys a `Dictionary` with it. An `==` through the `equals` a class is given asks only the attributes, which a shared
copy answers like the original, so it does not stop the sharing. The program makes no `Concurrent`, starts no thread and
hands no callback to C, the function does not wait, and the build is not a `--repl`, `--repl-port`,
`--development` or `--hot-reload` one.

**When it does not apply:** a copy that is changed, kept or answered, or of a class compared by identity anywhere,
is made as written (one `===` on the class anywhere in the program keeps every copy of it, which is why
the docs ask for it as little as possible); and so is every copy in a block that writes anything at all, even to an object the copy never
reaches.

**What a program can observe:** fewer allocations under `--debug-memory`, and the time: every value read through
the copy is the original's, which nothing changes while the copy lives.

```spite
var sum = 0
var round = 0
while round < 4 {
    var copies = orders.deep_copy()
    sum = sum + copies.sum_total()
    round = round + 1
}
```

No round copies the orders: `copies` is `orders`.

## Arithmetic a range proves is not checked

A `+`, `-` or `*` on whole numbers halts when its answer does not fit its type. Where the compiler proves while
compiling that it always fits, the check is left out and the operation is one machine instruction. The proof is a
range for each operand (the proof `proofs/ranges`), the rule of
[`proofs.md#a-range-proves-arithmetic-fits`](https://github.com/Spite-Language/spite_documentation/blob/master/proofs.md#a-range-proves-arithmetic-fits):

- a literal is its own range; a local or a parameter of a whole-number type of at most four bytes has its type's
  range until a `var` or an assignment gives it its value's; a `Long` has no range until one is given to it;
- `count()` of a library `List`, `Dictionary`, `Vector` or `Items`, and `length()` of a `String`, run from 0 to
  2147483647; `x % n`, `x / n`, `minimum`, `maximum`, `clamp`, `to_long` and `to_integer` are bound by their
  operands;
- a comparison narrows the local it compares inside a `while` or an `if` whose condition says so, on each side of an
  `and`, after a `fallback` or a `crash` of it, and after an `if` that leaves; `counter + c < bound` narrows `counter`
  by `bound - c` too;
- the two branches of an `if` join, and before a `while` every local its body assigns takes its type's range, except
  a counter only ever stepped up by constants: it keeps the floor it entered with and, under `counter < bound` with
  no step in a nested loop, at most the bound's largest value plus its steps;
- a total assigned once in a loop, at the top of its body, as `total = total + term` (or `total - term`, or
  `term + total`), with a term that is not the total itself, holds before that assignment its range on entering
  the loop plus between none and one fewer than the loop's passes of the term's range, and after the loop as many
  as its passes; the passes are counted by a counter the body steps once, at its top, by a constant, under
  `counter < bound`. So a `Long` total of `Integer` terms over a list's items keeps no check, since the count is an
  `Integer`.

```
func total(values: List<Integer>): Long {
    var sum: Long = 0
    var index = 0
    while index < values.count() {
        sum = sum + values[index]
        index = index + 1
    }
    return sum
}
```

`index + 1` is written unchecked: `index` runs from 0 to 2147483646 under the loop's condition. `sum + values[index]`
is unchecked too: the loop runs at most 2147483647 passes, so before the addition `sum` holds at most 2147483646
items, each an `Integer`, which a `Long` always holds.

When it does not apply: an operand that is an attribute (but [one nothing writes](#a-named-bound-proves-what-its-number-proves)),
a list item or a call's answer has its type's range, so an operation on two of them keeps its check. A `--repl`,
`--repl-port` or `--hot-reload` build proves ranges as every build does: a range is about one function's own locals,
which no REPL command and no reload can write (a call already running finishes on the code it started in). What a user can observe: `--optimization-report` lists every check kept, under
"Overflow checks kept", with the ranges that did not prove it.

## A named bound proves what its number proves

An attribute that no built function writes outside its default, whose default is one whole-number literal, always
holds that number, so the range proof reads it as the number
([PROOFS.md](PROOFS.md#an-attribute-nothing-writes-is-read-as-its-default)). A bound given a name proves arithmetic
as the literal does:

```spite
var _hundred = 100
var _thousand = 1000

func scaled(amount: Integer): Integer {
    var floor = amount.maximum(0)
    var bounded = floor.minimum(_hundred)
    return bounded * 1000
}

func guarded(amount: Integer): Integer? {
    fallback amount < _thousand
    fallback amount > 0
    return amount * 1000
}
```

Both products are written unchecked: `bounded` runs from 0 to 100, `amount` from 1 to 999. An attribute anything
writes outside its default keeps its type's range, and so does one in a reload whose running program did not have
the same number ([PROOFS.md](PROOFS.md#a-reload-keeps-only-what-the-running-program-proved)). What a user can observe: `--optimization-report`
no longer lists such an operation under "Overflow checks kept".

## Arithmetic whose operands' bounds prove it fits is not checked

[Ranges](#arithmetic-a-range-proves-is-not-checked) are proved on the high representation, before inlining, so
arithmetic a function receives from an inlined callee (`value * 2 + 3` in `score`, given `index % 100`) is checked
again in the caller. After inlining, the proof [the range of a register](PROOFS.md#the-range-of-a-register) gives
every register the bounds its writes prove, and the pass `checked_ranges` reads them: a checked sum, difference or
product whose operands' bounds (at 2^31 or less on each side) prove it fits its width is not checked, since it can
never overflow.

It does not follow a register written from itself (a loop's counter, `total = total + item`), nor bounds wider than
2^31 on either operand of what it unchecks, and it never unchecks a division.

```spite
func score(value: Integer): Integer {
    return value * 2 + bonus
}
```

Inlined where `value` is `index % 100` and `bonus` is the constant 3, `value * 2` lies between -198 and 198 and the
sum between -195 and 201: neither is checked.

## A test its operands' bounds decide is answered while compiling

The same bounds answer comparisons. A comparison of two registers, each written once with known bounds, whose answer
is the same for every pair of values in them is replaced by that answer. A block's last branch on a register whose
last write in the block is a constant (directly or through copies) becomes a jump, even when the register is
written elsewhere too (a test joined with `and` writes one register twice): a
`bits_and` with 63 is never below 0, a byte read is never above 255, and a value below 10 is never equal to 20. An
unsigned comparison is answered only when neither side can be negative. A register written more than once (a loop's
counter) has no bounds here, so its tests stay; [a bound a signed test already
proved](#a-bound-a-signed-test-already-proved-is-not-tested-again) covers a loop's counter.

```spite
func digit_of(alphabet: String, group: Integer, shift: Integer): Integer {
    var value = group.shifted_right(shift).bits_and(63)
    return alphabet.byte_at(value)
}
```

`byte_at` halts on an index outside the text: here only `value < alphabet.length()` is tested, since `value >= 0`
holds for every value a mask with 63 can give.

**What a program can observe:** nothing but time; a test the bounds do not decide still runs and still halts with
the same report.

## A proven read tests only its bounds

`values[index]` where a bound proves the read (`while index < values.count()`) is a call to the list's `get_at`, which
answers a `T?`, and a test that halts when the answer is missing. For a library `List` whose items are not `T?`
(numbers, `Boolean`, objects), the compiler writes the read in place instead: one unsigned comparison of the index
with the list's length, which halts the same way when the index is below 0 or the list changed, one load of the
item, and for an object the count the call's answer would have taken. `count()` of a library `List`, `Vector` or
`Items`, and `length()` of a `String`, is one load of its length.

```
func rises(values: List<Integer>, threshold: Integer): Integer {
    var count = 0
    var index = 1
    while index < values.count() {
        if values[index] - values[index - 1] > threshold {
            count = count + 1
        }
        index = index + 1
    }
    return count
}
```

The loop calls nothing: `values.count()` is a load, and each read is a comparison and a load.

When it does not apply: a list of `T?` items, of unions or of function values still calls `get_at`; a `List` whose `get_at` or `count` a program replaces by reopening the class calls the
replacement. What a user can observe: nothing but the time; the message of a read outside its list is the same.

## Text joined in one piece

`"{first} meets {second} at the gate."` is one join, not a chain of pairs. The compiler works out every piece
first, left to right as written, adds up their lengths (a written piece's length is known while compiling, a
hole's is read from its text, a number's is counted), makes the text once with exactly that room, and copies each
piece's bytes into it with one block copy (`copy r<n> bytes from r<a> to r<b>` in `--low-ir`, a `rep movsb` in the
machine code). A written piece is copied straight from the executable's data, with no text made for it; a hole's
text is let go once the join is written. A hole's text the join only borrows (an attribute's, a singleton's) is
counted until the join is written when a later piece calls a function, since that call may let it go
(`"{name} then {rename()}"`). A chain of pairs would make a whole new text at every piece and copy
everything joined so far into it.

```
func greeting(first: String, second: String): String {
    return "{first} meets {second} at the gate."
}
```

The same code writes a written text on its own (`"gold"` is one allocation and one copy) and an
[append in place](#text-appended-to-itself-grows-in-place).

When it does not apply: a join written as calls (`first.sum(second)`) is a call, and a program that replaces
`String.sum` by reopening `String` keeps calling its own. What a user can observe: one allocation for the whole
join, and the time.

## A number joined into text is written in place

`"line {index} of {round};"` reads as turning each number into a text and joining the pieces. Inside a join, an
`Integer` or a `Long` piece is written as digits straight into the text being joined: the compiler counts the
digits (and the `-`) before the text is made, so they are part of its one room, and then writes them from the
last, so no text is made for the number.

```
func label(index: Integer, round: Integer): String {
    return "line {index} of {round};"
}
```

The digits are the ones the library's `to_string()` writes: a `-` for a number below 0, and `0` for zero. It
applies inside an [append in place](#text-appended-to-itself-grows-in-place) too (`log = "{log}{index},"`). When it
does not apply: a number that is the whole text (`"{index}"`), which calls `to_string()`, a number of another type,
and a program that replaces `Integer.to_string()` or `Long.to_string()` by reopening the class, which keeps calling
its own. What a user can observe: fewer texts made, and the time.

## Text appended to itself grows in place

`built = "{built}item {index},"`, `text = text + piece` and `joined = joined.sum(separator)` name the text they
assign on their left. When the text is held only by that name (its count is 1 when the line runs), the pieces are
appended to it where it is, with the [one-piece join](#text-joined-in-one-piece)'s code: their lengths are added,
the room is grown once if they do not fit (at least doubled, so a loop of appends copies each byte a constant
number of times), and the bytes are copied in. When something else holds the text too, it is copied first, with
twice its length as room, and the name is given the copy, so what the other holder sees never changes. The test and
the copy are `String._ready_to_grow`, which the compiler writes itself (`high_intermediary_representation/building/held_once_forms.spite`,
D1735).

```
func words(count: Integer): String {
    var text = ""
    var index = 0
    while index < count {
        text = "{text}word {index} "
        index = index + 1
    }
    return text
}
```

When it does not apply: a piece that names the text itself (`text = "{text}{text}"`), which is an ordinary join, a
`String?` or a symbol, and an assignment to an attribute or a list slot. What a user can observe: the time, and
the text's room, which can be up to twice its length.

## Short text lives inside its `String`

A `String` is a 32-byte object that holds its length and a `Buffer` of its bytes, and a `Buffer` holds a pointer
to its storage. Every text is one allocation: the `String`, then its `Buffer`, then the bytes. A written text, a
join and an append's first text get room for 47 bytes or for the whole text if that is longer; a `String()` (what
`slice`, `split`, a number's `to_string()` and the rest of the library start from) gets the room its default
`Buffer(16)` asks for, at least 47 bytes. Every other `Buffer` (one `Buffer(n)` makes) has room for 47 bytes inside
itself too, so a short buffer is one allocation and not two. When the bytes outgrow the room, they move to storage
of their own, and the room inside is not used again.

```
func labels(count: Integer): List<String> {
    var made = List<String>()
    var index = 0
    while index < count {
        made.append("r{index} of {count}")
        index = index + 1
    }
    return made
}
```

Each label is one allocation of 32 + 48 + 48 bytes and one free. The `String` and its `Buffer` mark in their own
padding (the unused upper bytes of the 32-bit length and count slots) that they were made together. Freeing the
`String` frees the block; when something still holds the `Buffer` (a program that reopens `String` and hands
`_buffer` out), the block stays until that holder lets the `Buffer` go, and that release frees it.

When it does not apply: a program whose `String` keeps an attribute other than `_buffer` and `_length` in its
objects, or whose `String` or `Buffer` has a `drop()` or is held back by a cycle, makes the `String` and its
`Buffer` apart (still with the room inside the `Buffer`), and so does a `String()` whose reopened defaults are
anything but `_buffer = Buffer(n)` with a number written out and `_length = 0`. What a user can observe: one allocation per text, 48
more bytes per `Buffer`, and the time.

## A short text that never leaves its function lives in the frame

A text a function makes (a written text, a join, a number's digits, a `slice`) and only reads, compares, looks up
or hands to calls that keep nothing of it is room in the function's frame instead of a heap block, when its bytes
fit the room [inside its `String`](#short-text-lives-inside-its-string) (47 bytes): the `String`, its `Buffer`
and the bytes are the same 120 bytes, cleared where the text is made, and nothing is allocated. Whether a join fits
is known only when it runs, so the compiler writes both: a join whose length fits takes the frame's room, a longer
one is made on the heap as before. The text marks itself as living in the frame (its flag is 2 where a text made
in one block holds 1), its count is kept as on the heap, and the release that brings it to 0 lets go of bytes that
outgrew the room and, seeing the mark, leaves the room alone.

```spite
func tagged(count: Integer): Integer {
    var total = 0
    var index = 0
    while index < count {
        var digit = index % 10
        var text = "id{digit}"
        total = total + text.length()
        index = index + 1
    }
    return total
}
```

Each `text` is the frame's room: ten million of them allocate nothing (0.22 s before, 0.17 s after; `tests/short_text_allocations` has
for the counts).

**When it applies:** to a text that never leaves its function by the rules of [objects that never leave their
function](#objects-that-never-leave-their-function-live-in-registers-or-the-frame), where its buffer, the bytes
inside it and the buffer read from its slot count as the text (read, written through, compared, copied from, or
handed to a call that keeps nothing of them), made at most one at a time in a loop or outside every loop, in a
program where no function keeps a text's `Buffer` (none stores, answers or retains what it reads from a text's
`_buffer`, or hands it to a call that keeps it), and only when texts are held whole.

**When it does not apply:** a text stored into a list, a dictionary, an attribute or a singleton, answered by
`return`, or handed to a call that keeps it, a text in a program that hands a text's `Buffer` out, and a text in a
function that waits. There it is a heap text made in one block, exactly as before. A text longer than 47 bytes is
made on the heap even where it could live in the frame. A foreign call handed a text in the frame reads its bytes
where they are, as it reads a heap text's, and `to_buffer()` copies them into a `Buffer` of its own.

**What a program can observe:** fewer allocations under `--debug-memory`, `program.live_allocations()` and
`program.live_bytes()`, and the time. Text, comparisons, hashing and every function on `String` answer the same.
Holding short text inside a 16-byte `String` value, so that it allocates nothing when it is stored or passed on
too, is the next step (spite_compiler#394).

## A text literal is made once in the program's data

`"gold"` is the same text each time it runs, so where no write can reach it the compiler writes it once into the
executable's data, laid out as a text made in one block (its `String`, its `Buffer` and its bytes, with the
pointers between them filled in when the executable is written) and with counts that never reach zero. Evaluating
it is its address: no allocation, no copy, nothing let go. Equal literals share one text.

```spite
func tally(words: List<String>): Integer {
    var found = 0
    var index = 0
    while index < words.count() {
        var word = words[index]
        if word == "gold" {
            found = found + 1
        }
        index = index + 1
    }
    return found
}
```

Each `"gold"` used to be a text made and let go per pass of the loop; it is now one address. A literal handed to a
function that keeps it (a fallback's site text kept by `Spite.Asserts.failed`, a key stored in a dictionary) is
counted up and down like any text and is never freed.

**When it applies:** to every literal of a program where [a text is written only while nothing else holds
it](PROOFS.md#a-text-is-written-only-while-nothing-else-holds-it), in a program whose texts are held whole (see
[short text lives inside its `String`](#short-text-lives-inside-its-string)).

**When it does not apply:** a literal that starts a local the function then writes into (`var made = ""` followed by
`made._append_code(code)`, which only the library and a program reopening `String` can write, since every public
function of `String` answers a new text, D4090) is made on each evaluation, as before, and so is every literal of a program that breaks
the proof, of a `--development`, `--repl` or `--hot-reload` build, or whose texts are not held whole. Text appended
in place (`text = "{text}more"`) starts from the literal in the data and copies it at the first append, since
its count is never 1. The compile-time evaluation reads such a text as a copy with the same count, so it copies it
at the first append too.

**What a program can observe:** fewer allocations under `--debug-memory`, `program.live_allocations()` and
`program.live_bytes()`, and the time. Two evaluations of one literal answer the same object. `--optimization-report`
lists each literal of the program still made, under "Text literals made on each evaluation", with the local it
starts that is written (or the function that answers it); when the proof breaks or the build is inspected, it lists
one line instead, at the place that breaks it or at the entry
(`tests/text_literals_made_on_each_evaluation`, `tests/text_literals_all_made_when_a_text_is_shared`). An
`--optimization-report` asked with `--check` runs the proof too, so the report says what a build would do.

## A text that only ever holds constant texts is compared by its address

Every distinct text literal is laid out once in the program's data ([a text literal is made once in the program's
data](#a-text-literal-is-made-once-in-the-programs-data): `LoweredProgram.constant_texts` gives one label per
text), so the address of a literal is a number fixed while compiling, one per distinct text in the build, and two
literals are equal exactly when their addresses are. Where [a text only ever holds constant
texts](PROOFS.md#a-text-that-only-ever-holds-constant-texts-is-compared-by-its-address) on both sides of the
library's `String.equals` (what `==` and `!=` between texts call), the call is lowered as one compare of the two
addresses. Nothing is turned back into text: the number is the address of the text itself, so printing, joining,
`length`, slicing and every call that takes any `String` read the literal as before. A dictionary whose keys are
all such texts hashes them by their address too ([below](#a-dictionary-whose-keys-only-ever-hold-constant-texts-hashes-their-addresses)).

```spite
var _sites = List<String>()
var _counts = List<Integer>()

func failed(site: String) {
    var newest = _sites.last()
    if newest == site {
        var at = _counts.count() - 1
        var count = _counts[at]
        crash count
        _counts[at] = count + 1
        return
    }
    _sites.append(site)
    _counts.append(1)
}
```

When every call of `failed` hands it a literal, `_sites` only ever holds literals, and `newest == site` is one
compare instead of a walk over two texts that usually share their first fifty bytes. This is the fallback ring of
`Spite.Asserts.failed`, unchanged in the library: the compiler passes each `fallback`'s site as a literal, so in the
compiler's own `--check` the ring's comparisons are gone: `Spite.Asserts.failed` went from 8.3% of the samples to
3.1% and `String._matches_at` under it from 4.5% to none. With the dictionaries below as well, the run went from
109.4 s to 100.3 s (median of five, alternating, on a busy machine) and a self-build from 1185 s to 1101 s.

The [compile-time evaluation](#calls-on-constants-are-run-while-compiling) reads a literal as a copy of its own,
which keeps the literal's count as at run time (so it is never freed there and an append copies it first); two copies
of one literal compare as the same object there, and a copy a folded call answers is written as the literal's address
instead of being made again, so evaluating a call while compiling keeps the identity this needs (and makes one
allocation fewer). A comparison of a copy whose bytes changed is left to run.

**Why the answers are unchanged:** `String.equals` answers whether two texts hold the same bytes, and reads nothing
else. A literal living in the data is never written ([a text is written only while nothing else holds
it](PROOFS.md#a-text-is-written-only-while-nothing-else-holds-it)) and never freed, and two equal literals share one
label, so two such texts hold the same bytes exactly when they are the same object. The proof marks a call only
when every value either side can hold at run time is such a literal; the call is the library's own `equals` (a
program that declares its own `equals` on `String` is never marked), which has no effect but its answer.

**When it applies:** to `==` and `!=` between two texts, each of which is a literal, or a name, a parameter, a
function's answer, an attribute, a list's item or a dictionary's value every source of which is one, in a program
where literals live in the data and texts are held whole.

**When it does not apply:** a side that may hold a text made at run time (a join, a slice, a `String()`, a text read
from a file or the command line), one that went through a union, a shape, a function value, a foreign call or a
function the proof does not follow, and every comparison of a `--development`, `--repl` or `--hot-reload` build.
There the texts are compared byte by byte as before.

**What a program can observe:** the time. Every answer, every text printed and every count under `--debug-memory`
is the same.

## A dictionary whose keys only ever hold constant texts hashes their addresses

A `Dictionary` with `String` keys hashes a key by walking its bytes and compares two keys byte by byte
([a dictionary hashes a key once](#a-dictionary-hashes-a-key-once-cheaply)). Where [every key a dictionary class is
ever handed is a literal living in the data](PROOFS.md#a-dictionary-whose-keys-only-ever-hold-constant-texts-hashes-their-addresses),
the class hashes a key by its address (one multiply by the dictionary's own multiplier, whose high 32 bits are the
slot's tag) and compares two keys by their addresses: in that class's `_tag_of` the call of `_text_hash` and in its
`_same_key` the call of `_same_text` are lowered to those instead. The library is unchanged.

```spite
var counts = Dictionary<String, Integer>()

func noted(kind: String) {
    var count = counts[kind]
    if count {
        counts[kind] = count + 1
    } else {
        counts[kind] = 1
    }
}
```

When every call of `noted` hands it a literal, `counts` is hashed and searched by addresses.

**Why the answers are unchanged:** the order of a dictionary is the order of its key list, which a hash never
touches (`keys()`, `values()`, `each`, `to_debug` and `==` read the lists), so only where a key's slot is changes.
Every key of the class, set or asked, is a literal of the data, and two such keys are equal exactly when their
addresses are, so equal keys get one tag and one slot as before. The decision is per class, so a copy, a deep copy
and `==` between two dictionaries of the class (which hashes one's keys into the other's table) all use the same
hash. The address may differ from run to run; nothing a program reads depends on where a slot is.

**When it applies:** to a dictionary class (one `Dictionary<String, V>` of the program) every `get_at`, `set_at`,
`contains` and `remove_at` of which, on any dictionary of the class, is handed a key that only ever holds literals,
and none of whose dictionaries goes where the proof cannot follow (a union, a shape, a function value, a foreign
call, a function the proof does not walk), in a program where literals live in the data.

**When it does not apply:** one key from anywhere else in any dictionary of the class (a join, a text read from a
file, a key built from a number) keeps the whole class hashing bytes, and so does a function of the class taken as
a value. The compile-time evaluation does not fold a lookup that hashes an address.

**What a program can observe:** the time. Every answer, order and text is the same.

## A text split only to search it is scanned in place

`key.split(" ").contains("r{register}")` reads as making a list of texts and searching it. Where the list is only
searched, the compiler calls `String._holds_piece(separator, piece)`, which it writes itself
(`high_optimization_passes/constant_texts/scan_forms.spite`): it finds each separator from the start as `split`
does and compares the piece where it lies, so no list and no text is made. An empty separator, whose pieces are the
characters, still splits.

```spite
func names_any(key: String, registers: List<Integer>): Boolean {
    var words = key.split(" ")
    var index = 0
    while index < registers.count() {
        var register = registers[index]
        if words.contains("r{register}") {
            return true
        }
        index = index + 1
    }
    return false
}
```

`words` is never made: each `words.contains(...)` scans `key`. This is `common_subexpressions`' `names_any`, which
was 7.8% of a self-build.

**When it applies:** to `text.split(separator).contains(piece)` written in one piece, and to a local holding a split
that nothing reads but `.contains(...)`, whose text and separator are literals, `this` or names nothing assigns
again and the function writes no text into, with the library's `String.split` and `List.contains`, in a program
where [a text is written only while nothing else holds it](PROOFS.md#a-text-is-written-only-while-nothing-else-holds-it),
so the text holds the same bytes at every search.

**When it does not apply:** a split read any other way (indexed, counted, walked, stored), a program that reopens
`String` or `List` with its own `split` or `contains`, and a program that breaks the proof. **What a program can
observe:** fewer allocations under `--debug-memory`, and the time; the answers are the ones the list gave.

## An interpolation only compared is compared in place

`if words.contains("r{register}")` reads as making the text `r12` and searching for it. Where an interpolation is
only compared (by `==`, `!=`, `contains`, `starts_with`, or as the piece of [a split only
searched](#a-text-split-only-to-search-it-is-scanned-in-place)), the compiler works out its holes left to right as
the join would and hands them, with its written pieces, to a comparison it writes itself on `String`
(`high_optimization_passes/constant_texts/piece_forms.spite`): `_equals_pieces_tw`, `_contains_pieces_tw`,
`_starts_with_pieces_tw` or `_holds_pieces_tw`, named by the kinds of its pieces (`t` a text, `w` a whole number).
Each walks the other text from a start with `_pieces_end_at_tw`, which compares each text piece where it lies and
each `Integer` or `Long` hole digit by digit (`_whole_ends_at`, the digits `to_string()` writes, with the `-`), so
no text is made.

```spite
func names_any(key: String, registers: List<Integer>): Boolean {
    var words = key.split(" ")
    var index = 0
    while index < registers.count() {
        var register = registers[index]
        if words.contains("r{register}") {
            return true
        }
        index = index + 1
    }
    return false
}
```

`words` is never made, and neither is `"r{register}"`: each search calls `key._holds_pieces_tw(" ", "r", register)`.
A short interpolation [lives in the frame](#a-short-text-that-never-leaves-its-function-lives-in-the-frame) and
costs no allocation either way; comparing it in place still saves clearing the frame's room, writing the digits
and copying the written piece (twenty million `key == "r{register}"` take 0.26 s instead of 0.69 s, with no
allocation in either), and it saves an allocation for one longer than 47 bytes.

**When it applies:** to an interpolation (a join of two or more pieces) handed straight to the library's
`String.equals`, `contains` or `starts_with`, or to `_holds_piece`, whose pieces are written texts, `String` values
and `Integer` or `Long` holes, in a program where [a text is written only while nothing else holds
it](PROOFS.md#a-text-is-written-only-while-nothing-else-holds-it), so its written pieces live in the program's data.
An interpolation on the left of `==` is compared in place when the right is a local, `this` or a literal, so
nothing it calls runs in another order.

**When it does not apply:** an interpolation stored in a local first, one with a hole of another type (a decimal,
an enum, a `String?`), `"{index}"` alone (a number's `to_string()`), a program that reopens `String` with its own
`equals`, `contains`, `starts_with` or `sum`, and a program that breaks the proof. **What a program can observe:**
fewer allocations under `--debug-memory` for an interpolation longer than 47 bytes, and the time; the answers are
the ones the made text gave.

## Bytes are copied in one block

The library copies a run of bytes the plain way, one byte read and written per pass of a loop (D1735):

```spite
var index = 0
while index < wanted {
    var copied = other._read_byte_at(start + index)
    _write_byte_at(kept + index, copied)
    index = index + 1
}
```

The compiler (`high_optimization_passes/copied_runs`) makes such a loop one block copy, `rep movsb`, through
`Buffer._copy_bytes`, an intrinsic it declares itself. The copy runs forwards like the loop, so even runs that
overlap end as the loop leaves them; the compiler's own copies of whole objects, which never overlap that way, also
run backwards when the target is after the source. A loop of that shape is one that reads one byte of a buffer at
a start plus the index, writes it to a buffer at a start plus the index, and steps the index by one up to an end,
where the buffers, the starts and the end are names the loop does not assign. `String`'s `_append_text`, `slice`, `sum`,
`replace`, `split`, `trim`, `to_buffer`, `upper_case` and `lower_case`, and `Buffer`'s `append_buffer`, `copy`,
`read_buffer_at` and `read_string_at` are each one copy per run instead of a call per byte. `equals`, `starts_with`, `ends_with`,
`contains`, `index_of`, `split` and `replace` compare eight bytes at a time (one 64-bit load from each side), and
look for a match only where the first byte matches. A number's `to_string()` counts its digits, makes room once
and writes them from the last, into the text it answers.

```
func shout(line: String): String {
    var words = line.split(" ")
    var joined = words.join("! ")
    return joined.upper_case()
}
```

When it applies: every call of these functions. What a user can observe: the time.

## A number's own value is its register

Inside a number's class, `get_this()` reads the number from the `Buffer` the class declares as `_buffer`. The
compiler writes a read at 0 of the number's own type from that room as the number itself, with no `Buffer` made,
so `index.to_string()`, `count.to_long()` and the rest of the numbers' functions cost no allocation. A read of
another type or offset (a number's bytes) still makes the room, and lets it go once read.

```
func digits(count: Integer): String {
    return count.to_string()
}
```

What a user can observe: no allocation for `get_this()`, and the time.

## Letting go of an object of a known class is direct

Letting go of an object whose class is not known while compiling calls `_release`, which counts down and, at
zero, finds the object's free function from its class number by a binary search (a few compares, not one per
class). Where the class is known (an attribute or a list's item whose declared type is a class of the program or
the library), the count is taken down in place and the class's free function is called directly, with no search.
A `Spite` class (`Spite.Function`, which holds a function value of another class) is let go through `_release`.

```
func Lists() {
    var names = List<String>()
    names.append("ada")
}
```

Freeing `names` takes each text's count down in place and calls `_free_String` for the ones that reach 0. What a
user can observe: the time.

## A list item read only to test it is not counted

`list[index] is present` on a library `List`, `Vector` or `Items` of items that cannot be null is the test
`index < count`, compared as unsigned so a negative index is outside too: the item is never read, so it is never
counted and let go. `crash velocities[entity] and healths[entity]` is two such tests, and its report, made only when
one fails, reads the items as before.

What a user can observe: the time. When it does not apply: a list of nullable items (an item there can be missing
inside the bounds), a `Dictionary`, and any other function than `get_at`.

## A singleton a function answers is not counted

A singleton lives from its first use to the program's end, so its count never decides when it goes. A function
whose declared answer is a singleton class returns it without counting it, and every call of such a function
(a plain call, a call through a function value, a call in a function that waits, and the read of an attribute
rebuilt where it is read) takes the answer without letting it go afterwards. In
`thread_safety_for_singletons_the_cheapest_safe_form`, `counter.record(step)` reads `counter` through its
rebuilt attribute; that read answered the `HitCounter` counted, so four threads took and gave back the same count
atomically on every call (about 180 ms); now it is one load (about 135 ms).

When it does not apply: a function whose declared answer is a union, a shape or a nullable of anything else, even
when it answers a singleton: its callers count what any member of the type could be. What a user can observe: the
time.

A local declared from a singleton (`var rules = Rules()`, or from a call answering one) and never assigned again
is not counted either: it is the singleton, read as it is and let go of nothing when its block ends. A local of a
union or a shape that holds a singleton, one assigned again, and one in a step of a `Concurrent` work count it as
before.

## A data constant is never counted

A text literal laid out in the program's data, a static object and [the shared empty room of every
list](#an-empty-list-holds-no-room-of-its-own) live for the whole run, so taking and letting go of their counts decides
nothing. Where [a register holds a data constant](PROOFS.md#a-data-constant-is-never-counted)
on every path, followed through copies, picks and joins and through the answers of functions that answer only
constants, its retains and releases are left out; so is the retain of a name a block has just given a constant
(`name = "right"` in one branch of an `if`), though the name is let go of as before where the paths join. In a program with threads those were locked updates of count
words every thread shares, so they also stop bouncing a cache line between the cores.

```spite
func holds_a_word(key: String, register: Integer): Boolean {
    var words = key.split(" ")
    return words.contains("r{register}")
}

func label_of(index: Integer): String {
    if index % 2 == 0 {
        return "even"
    }
    return "odd"
}
```

`" "` and `"r"` were counted up before the scan and down after it on every call, and `label_of`'s answer was
counted up in it and down in its caller; now neither is counted. In the compiler's own build the locked count
updates on a constant's address went from 36,030 to 0, and its locked instructions from 235,476 to 156,320.

**When it applies:** to every register every write of which is such an address, a `0`, a copy or pick of such
registers or the answer of such a function, after every other pass and right before releases are written in place
(`low_optimization_passes/uncounted_constants`).

**When it does not apply:** a constant read back from a list or an attribute, or handed in as a parameter, is
counted as any text (a list that lets go of it takes its count down, which starts at 2^60 and never reaches zero);
under `--hot-reload` no function is taken to answer only constants. What a user can observe: the time.

## Letting go of an object counts down in place

A release of an object whose class is not known while compiling is written where it stands: the test for no
object, the count taken down (one atomic subtraction in a program with threads) and, only when it reaches zero, a
call of `_free_by_class`, which finds the free function from the class number. Before, every release was a call of
`_release`, which made the same steps behind a call. The passes before it still see one `_release` call, so it is
written last, after every other pass (`low_optimization_passes/released_in_place`).

What a user can observe: the time, and a larger executable where releases are many.

## Freeing a chain takes no stack per link

The free function the compiler writes for a class runs the object's `drop()`, lets go of what the object holds and
gives its memory back. One release goes last, after the memory is given back: the last owned attribute, or for a
list its last item. A text or a buffer runs no `drop()` and no back reference reads one, so one declared after the
last link is let go before it. When that last release brings the count to zero, the free function's last step is
the call that frees the next object, and the generator writes that call as a jump, its own frame already gone
(`generators/windows_x64/instructions/call.spite`). Freeing a chain of a million links, a list whose last item holds
the next list, or a union value that wraps the next one takes the stack of one free, where it took one frame per link
and overflowed the stack.

**When it applies:** to the free functions only (`_release`, `_free_by_class` and each `_free_` function), when the
call frees the last link and nothing but the return follows it. Every other call keeps its frame, so a crash report
names its callers as before.

**When it does not apply:** a link that is not the last owned one, such as the first of two children, can hold a
structure as deep as the one being freed; such a class is freed onto a pending list instead
([Freeing a deep structure takes no stack per level](#freeing-a-deep-structure-takes-no-stack-per-level)).

**What a program can observe:** nothing but the stack it needs. Every `drop()` runs in the same order as before (the
object's own first, then what it holds in order, each with everything it alone holds), and every object that has a
`drop()` or can be read through a back reference is let go in the same order. What moves is never seen: a text or a
buffer let go before the last link, and the memory of the object given back before it, when its count is already zero
and a back reference to it reads `null`.

```spite
var next: Link? = null
var label: String

func Link(given: String) {
    label = given
}
```

A chain of `Link`s, each holding the one made before it, frees link by link in a loop: `next` is the last link, and
`label`, a text, is let go before it.

## A link whose freeing is never seen goes last

Freeing an object is seen only through a `drop()` it runs and a back reference that reads `null` once its object is
gone. A class is seen freed when it declares `drop()`, is held back by a back reference, is a singleton, a
`FunctionValue` or a `Work`, or holds a link (an owned attribute, or a list's items) that may hold a class seen freed or
one the compiler cannot name; every other class, with all it may hold, is never seen freed, and letting go of it
earlier or later than its declared place cannot change a program's output
(`low_intermediary_representation/lowering/deep_links.spite`). The compiler finds the seen classes by walking back from
the ones seen on their own along the classes that hold them.

So the link a free function lets go of last ([Freeing a chain takes no stack per link](#freeing-a-chain-takes-no-stack-per-link))
is picked by its depth, not by its declared place: the last seen link when it can lead back to the class being freed,
else the last never-seen link that can, else the last link as before. Links that are seen keep their order. A link
leads back when one of the classes it may hold reaches the freed class again through links (both are in one component
of the graph of which class holds which, found once per program).

**When it applies:** to every class freed by its parts, when a never-seen link that leads back is declared before a
link that does not.

**What a program can observe:** nothing but the stack it needs.

```spite
var next: Step? = null
var note = Note()
```

`Note` declares no `drop()` and holds only texts, so a chain of `Step`s lets go of `note` first and of `next` last, by a
jump: it frees in the stack of one free, where `note`, declared last, would have made `next` a link that is not the last
one.

## Freeing a deep structure takes no stack per level

A class is freed onto a pending list when a link that is not its last one can hold a structure as deep as the one being
freed: the link is not the last one picked
([A link whose freeing is never seen goes last](#a-link-whose-freeing-is-never-seen-goes-last)), or it is a list's
items, and a class it may hold is in the freed class's component of the graph of which class holds which. Such a class
gets two functions (`low_intermediary_representation/lowering/freeing.spite`):

- `_free_onto_{key}(object, pending)` runs the object's `drop()`, puts its links on the pending list in reverse (the
  attributes from the last declared, then the items from the last), then lets go of a text, a buffer or a back
  reference at once (after the items, which a list keeps in its buffer, are read), gives the object's memory back and
  answers the list;
- `_free_{key}(object)`, which every caller keeps calling, runs `_free_onto_{key}` with no list and then
  `_free_the_pending`.

`_free_the_pending` takes the link on top until none is left: `_free_a_pending` counts it down, and at zero
`_free_onto_by_class` frees it by its class, onto the same list when its class is freed that way and by its
`_free_{key}` otherwise (`pending_frees.spite`). The list is one block (how many links wait, how many fit, the links),
made at the first link that is not `null` and doubled when full; it is given back when it is empty. It comes from the
process heap directly (`HeapAlloc`, `HeapReAlloc`, `HeapFree`), outside the program's own blocks, so it is no object
of the program and `--debug-memory` never counts it.

The first link of an object is on top, so it is counted down, and what it alone holds is freed, before the object's
second link: every count goes down, and every `drop()` runs, in the order a call per link gives. A `drop()` that lets
go of an object starts a list of its own, so what it frees is freed before it returns, as before.

**When it applies:** to classes freed by their parts in a component with such a link. A left spine of a million
branches, a tree whose first child holds the next level, and a list whose items hold lists all free in the stack of one
free, and nothing limits the depth but memory.

**When it does not apply:** a `FunctionValue`, a `Work` and a box are freed as before: a structure deep through what a
function value holds still takes a frame per level. The pending list costs a heap block per freed structure that has a
link, and a call per link.

**What a program can observe:** nothing but the stack it needs: the same `drop()`s in the same order, and the same
`--debug-memory` counts.

The next mode is the class's own: a never-seen class whose every link leads back could be freed by turning the tree
into a spine as it goes (no list at all), and a class holding a `List` of its own kind could keep its children in the
list block itself; neither is written yet.

## A cycle is freed by a count that knows it

A cycle the compiler proves no simpler way (a back reference, a pair cleared where its names go, a parent that cannot
be null, a held-back function value) is freed by a count that knows it, written only where a cycle can be closed
(`low_intermediary_representation/lowering/closing_stores.spite`, `suspect_walks.spite`, `trial_deletion.spite`):

- **Where a cycle can be closed.** The graph of which class holds which through a counted link (an attribute that is
  released, a list's items, a function value's receiver, which is every class one of whose functions is taken as a
  value, a union's members, the classes fitting a `type`, and anything for a type the compiler cannot narrow) gives
  its components; a class is cycle capable when its component has two classes or it holds itself. A store closes a
  cycle when its holder is cycle capable and its value may be a class of the holder's component: an attribute store
  that is not the constructor's first store of a fresh slot and not an attribute default, and `append`, `prepend`,
  `insert` and `set_at` on a `List` or a `Dictionary`. A store into an object no other object reaches yet can never
  close a cycle, so a function value made, an object literal or a default costs nothing.
- **The suspects.** A closing store calls `_cycle_suspect(holder)`: bit 63 of the holder's count marks it, and it goes
  into a hash set (on the process heap, never counted by `--debug-memory`). Every runtime cycle holds the holder of
  the store that closed it last, so every cycle holds a suspect. A suspect stays in the set while it lives.
- **Letting go.** Every place that counts down (`_release`, its copies in place, a known class's direct release, the
  pending list) tests for zero as before; only on the path where the count stays above zero does a negative word (a
  suspect) call `_cycle_let_go`, which frees a suspect whose count reached zero (bit 63 alone). An object that is never a suspect pays one test there and nothing else. A count down the compiler writes in place for a value whose class can hold no cycle (`frees_no_suspect` on the release) leaves even that test out.
- **Collecting.** An event is a drop point (a block letting go of a local that may be in a cycle) or a suspect's count
  going down while it stays alive (`_cycle_let_go`). A word of the record counts the events down from the threshold,
  and is set to zero once the suspects have doubled; the drop point is written in place
  (`released_in_place/drop_points.spite`: the count down and a test, after a test that no other thread runs in a
  program with threads, written after inlining, which weighs a drop point as nothing, so a function inlines as it
  would with no collector) and calls `_cycle_when_due` only when the word reaches zero, which calls
  `_cycle_collect`, which runs trial
  deletion from every suspect over the cycle-capable objects, with lists instead of the stack: it takes away the counts
  they hold of each other (gray), gives them back to whatever is still counted from outside and what it reaches
  (black), and frees the rest (white): first their counts of the black ones are given back, then every white's
  `drop()` runs while all of them still live, then their slots holding each other are cleared, then each is freed by
  its class's `_free_{key}`, which skips the `drop()` by the mark the count holds. The walk is due again after
  `kept / 4 + kept * kept / 256 + 1` events, `kept` being the objects it walked and kept, or once the suspects are
  more than four times the ones it kept: a small structure is checked at the event that lets a cycle go (a walk of a few
  objects per event), and a large one waits longer than its size, so the walks over it become a vanishing share of
  the events, while the growth of the suspects (every cycle holds one) keeps the cyclic garbage that waits at most
  three times what lives, the way a tracing collector sizes its heap. With only `kept / 4 + 1` the compiler's own
  trees, whose recursive classes make every list append a closing store, were walked about once per four drop points:
  `--check` of the compiler took 1176 s instead of 105 s. The end of the program collects before the singletons go and again after, until a walk frees nothing (a singleton such a cycle still holds outlives its turn, [A singleton still held at exit outlives its turn](#a-singleton-still-held-at-exit-outlives-its-turn)), when that can be seen: a
  cycle-capable class declares `drop()`, or the build counts memory (`--debug-memory`, the prompt, a program that reads
  its live allocations) or reloads; otherwise the process ending frees it all the same, and the walk is left out.
- The colors live in bits 61 and 62 only while the walk runs, when no code of the program does. Immortal objects
  (a count of 2^60) and the whites' mark (2^59) are never walked, and a cycle-capable class never lives in a frame.
- **Threads** (`cycle_threads.spite`, written only into a program that starts a thread). The walk needs every count
  of a cycle-capable object to hold still, so it runs only where no other thread runs code of the program. A word of
  the record counts the others: `_pool_submit` adds one before a piece of work can start and the pool's worker takes
  it back after the work has let go of everything (bands, calls run at once, the helpers of a wait), and the
  trampoline of a `ForeignCallback` adds one while C runs it on a thread of its own (on the program's thread it
  adds nothing). A drop point and a closing store count an event and try the walk only while that word is zero,
  so bands and helpers never collect and never write the shared event count; the collector then claims the word
  with one compare-exchange (zero to a flag), and a `ForeignCallback` that arrives meanwhile waits at the
  trampoline until the walk is done. The flag is given back before the first `drop()` runs, so a `drop()` may
  start work or wait for C as anywhere else. The suspect set is shared, so marking (a compare-exchange on the count
  word, which another thread may be counting) and taking a suspect out take a spin lock; the walk itself takes none.
  Resumable functions, the prompt and the reloader run on the program's thread, so they collect like any other code:
  a waiting call's frame holds counts like any holder. In a prompt or a `--hot-reload` build the collector is
  written whenever a class can close a cycle, so a line or a reload that writes the first closing store swaps in
  ordinary functions; its record is named state (`cycles`) and its class table a constant.

**When it applies:** to every program that writes a closing store: one thread or many, the prompt and a
hot-reloaded build. A program with no closing store carries none of it.

**When it does not apply:** a cycle through a work handle is never walked.

**What a program can observe:** a cycle's `drop()`s run at the next collection instead of never, all of the cycle's
before any of its memory goes; `--debug-memory` balances.

## A store into an object no object holds closes no cycle

A store closes a cycle only when the value stored can reach its holder, and an object no other object holds can be
reached by nothing: a cycle needs every one of its objects held by another. So the compiler proves, before it writes
the closing stores (`low_intermediary_representation/lowering/unreached_holders.spite`), the holders that only locals
and parameters ever hold, and a store into one marks no suspect, whatever it stores. One proof over the program's
stores and calls, for attribute stores and `append`/`set_at` alike:

- **What keeps a value.** A parameter is kept by its function when it, or a local copied from it, is stored (as an
  attribute's value, or handed to a parameter that is kept, a constructor's included), returned, taken with a
  function value, handed to a shape, a function value or C, or boxed. A receiver is kept when the function it is
  called on keeps `this`. A function the program does not build keeps every argument; one the compiler writes in place
  (`_write_value`) keeps its arguments but not its receiver. Calls that reach each other assume the best while they are
  open and keep only answers that did not lean on that assumption.
- **What no object holds.** A local just assigned an object made there by a constructor that keeps no `this`, from
  that assignment until the function first keeps it, read in order: a branch that falls through counts in both
  ways, a branch that always leaves (`return`, a stop) does not, and a loop counts what its whole body keeps before
  its first pass. An attribute of such a local whose objects only their owner holds: every store of the attribute
  stores an object just made (by a constructor that keeps no `this`), no read of it is kept anywhere, no `copy()` of
  its class is built and nothing writes it by reflection. So a tree built downward (a node made, its children
  appended, then the node returned) and a list filled before it is handed on mark nothing. A parameter (not `this`) of a function the
  program calls only directly, never as a value, not a constructor, `drop()`, an operator's function or a function the
  compiler calls itself, when every call passes a holder no object holds. In a prompt or a `--hot-reload` build, or a
  program that calls by reflection (`Spite.Call`), parameters are not followed, since calls are made that the build
  does not see.
- **Why it is safe.** Such an object lives only in frames for its whole life, so no slot of any object points at it,
  and it is in no cycle; a store into it cannot close one. Anything the proof cannot settle keeps its suspect.

The same proof leaves out the drop point of a local that only ever holds such objects: letting it go cannot leave
a cycle that was held from outside, and any cycle its object held is checked at the next drop point.

**What a program can observe:** nothing but fewer suspects and drop points; a cycle is freed as before, at the
latest at the next drop point.

## Counts are atomic only in a program with threads

Taking and letting go of a count is a plain addition and subtraction on the object's count, unless the program can
run code on another thread: one that starts a `Parallel` (a banded loop included) or makes a
`ForeignCallback`, which C may call from a thread of its own. Only such a program takes a count with a locked
addition (`lock inc`) and lets one go with a locked subtraction; the allocator's own lists take their lock only there
too. The lowering marks the program as one that uses threads where it writes a thread's start or a callback, and the
generator and the passes that write counts (`released_in_place`, the free functions) read that mark.

```
func Counts() {
    var names = List<String>()
    names.append("ada")
    console.print(names.count())
}
```

Nothing here starts a thread, so the text's count is taken and let go with plain arithmetic. What a user can
observe: the time. A program that makes a `Concurrent` and no `Parallel` runs its tasks on its own thread and counts
plainly.

## Plain counts where no other thread counts a class

In a program with threads, most classes are still counted by one thread only: a worker that sums numbers never
touches the program's `Point`s. The proof [no other thread counts a class](PROOFS.md#no-other-thread-counts-a-class)
finds every class whose objects code on another thread can count, and every count of an object of any other class
is plain arithmetic, in the whole program, while the classes another thread counts keep their atomic counts.

```
func PlainCounts() {
    var summer = Summer(1000000)
    var sum = Parallel(summer.total)
    var points = List<Point>()
    var index = 0
    while index < 1000 {
        var point = Point(index, index * 2)
        points.append(point)
        index = index + 1
    }
    console.print(sum, points.count())
}
```

`summer.total` runs on a worker, which lets go of `summer` when it is done, so `Summer` counts atomically; the
thousand `Point`s and their list are counted only by the program's own thread, so each append takes its count with
a plain addition and the list's release lets each go with a plain subtraction.

A count is plain where its object's class is known while compiling: a name's, a parameter's, an argument's, an
attribute's or an item's declared class. A count whose class is not known there (a union, a shape, a function
value, a count the compiler's own machinery writes, `_release` itself when it is called rather than written in
place) stays atomic in a program with threads. A program that makes a `ForeignCallback` counts every class
atomically, since C may call it from any thread. What a user can observe: the time
(`plain_reference_counts_where_no_thread_reaches_a_class`, 25.6 ms with every count atomic, against 22.4 ms with
no thread at all). `tests/plain_counts` and `tests/thread_counted_classes` (a class counted on both threads, beside
one only the program's thread counts) show it.

## A class only a band's passes make is counted plainly

A loop over a list's positions that [runs in bands](#a-loop-over-a-lists-positions-whose-passes-write-only-what-they-alone-reach-runs-in-bands)
runs its passes on other threads, so every class its passes name would be
[counted by another thread](#plain-counts-where-no-other-thread-counts-a-class) and take locked counts everywhere
in the program. A class whose every object the passes handle was made by the pass itself is the exception: an
object one pass made is seen by no other band, and by the rest of the program only once the bands are joined, so
two threads never count it at once.

```spite
func transformed(): Shape {
    var tallies = List<Tally>()
    var round = 0
    while round < _rounds {
        var tally = Tally(round * shape.seed % 13)
        tallies.append(tally)
        round = round + 1
    }
    shape.total = shape.total + tallies.sum_value()
    return shape
}
```

Each `Tally` and the `List<Tally>` are made in the pass and dropped in it, so both keep plain counts; the `Shape`
items are reached through the list and keep locked ones.

**Why the output cannot change.** The proof that lets the loop band follows where every value its passes handle
comes from ([passes that write only what they alone reach](PROOFS.md#passes-that-write-only-what-they-alone-reach));
it records each class some value of which was made in the pass (`Writes.fresh_classes`), and the type of every
value that was not, and of everything a pass writes through its item (`Writes.held_types`), since a write there
may let go of what the slot held. [No other thread counts a class](PROOFS.md#no-other-thread-counts-a-class) then
walks each band on its own, and leaves out of its classes those made in the pass that nothing held can reach
(the held types followed through their attributes, list items, union members and shape fillers). Code that only
ends the program counts every class it names, since the proof does not follow it.

**What a program can observe:** the time. Only a loop over positions that bands is covered; an `each_<member>()`
walk in bands, a `Parallel` and overlapped calls count every class they name, as before. A class reached through
an item stays locked: two items may share an object the passes only read, and the bands check only what they
write is held once.

## A function only one thread runs counts plainly

A program whose loops run in bands has other threads only while a band runs, and the code around the bands runs
alone: the bands are started and joined inside one function, and once the join answers, every count a band took
or let go is settled. A count in a function no band and no overlapped call can reach is therefore
plain arithmetic, whatever its class, even a class the bands count too, a union, a shape or a function value's
captured object.

```spite
func gathered(shapes: List<Shape>): Integer {
    var even = List<Shape>()
    var index = 0
    while index < shapes.count() {
        var shape = shapes[index]
        if shape.seed % 2 == 0 {
            even.append(shape)
        }
        index = index + 1
    }
    return even.sum_total()
}
```

The bands of `reshape` read and write every `Shape` and the `List<Shape>` that holds them, so both classes are
[counted by another thread](#plain-counts-where-no-other-thread-counts-a-class). `gathered` runs only after
`reshape` has joined its bands, and nothing a band runs calls it, so its appends count each shape with a plain
addition and `even` is let go with a plain subtraction.

**Why the output cannot change.** [A function only one thread runs](PROOFS.md#a-function-only-one-thread-runs-counts-plainly)
walks everything the compiler starts on the pool and everything it reaches, the same walk that keeps a list's
index away from code run at once. A function the walk does not reach runs only on the thread that started the
program while no other runs, so no two threads ever update one count at once in it. The lowering then follows
every call it wrote from every other function and counts atomically again any plain function one reaches. A
program that hands a function to C (`ForeignCallback`), keeps work running past the block that started it, or is
built for the prompt or hot reload counts as before.

A function both the bands and the code around them call (the library's list and text functions, mostly) is written
twice: the bands call it as it is, with locked counts, and the code around them calls a copy whose count updates
take no lock (`<key>$alone` in the `.functions` map).

**What a program can observe:** the time, and a larger executable. A count is still the read and write of one word,
so the gain is the lock: about twenty cycles a count on Mortaro's machine.

## Small blocks come from the compiler's own free lists

Every object, list storage, text and task frame used to be one `HeapAlloc` and one `HeapFree` (about 60 ns each on
Mortaro's machine). The generator now writes its own allocator into every program that allocates
(`generators/windows_x64/small_blocks.spite`): a block of up to 1016 bytes takes one of 127 size classes, 8 bytes
apart from 16 bytes up, and comes from that class's free list; a class whose list is empty carves blocks from a
64 KiB chunk taken from the system (`VirtualAlloc`), and a freed block goes back on its class's list. Larger blocks
are the system heap's, as before. Each block carries 8 bytes in front of it, its tag: its size class and whether it is
live or free, in a program with threads the number of the thread that owns it, and the class number of the object
made in it ([below](#the-allocators-tag-carries-the-class-number)). With size classes 8 bytes apart an object of 40
bytes takes a 48-byte block with its tag; 16 bytes apart, every object whose size is a multiple of 16 lost 8 bytes
to the rounding.

- **The size class is worked out while compiling.** An allocation whose size is a constant (every object, every
  box, every frame) of up to 120 bytes is written in place: a load of its class's list head, a test, two moves to
  unlink the block, its tag, and the stores that clear it, with a call to the shared routine only when the list is
  empty. In a program with threads the place first finds the thread's own lists through its thread slot (two loads
  and two tests), and calls the routine when the thread has none yet. A size known only at run time calls the
  shared routine, which works the class out from the size.
- **Freeing is a few instructions in place**: the block's tag gives its class, the block is marked free and pushed
  on its list. In a program with threads the block is pushed in place only when it belongs to the thread freeing it
  (the owner's number in its tag is the thread's own); a block of another thread's, or a thread with no lists yet,
  calls the shared routine. A block of the system heap goes back to it.
- **Threads**: in a program with threads every thread keeps its own lists in a block of its own, found through a
  thread slot read straight from the thread's own block (`gs:[0x1480]`), so no allocation takes a lock. A block
  freed on another thread than its owner's is pushed with one compare-exchange onto the owner's returned list,
  which the owner takes back whole, with one exchange, when its own list for a class runs dry. When a thread a
  `Parallel` started finishes, its lists are kept for the next thread that starts, so starting threads again and
  again does not grow the memory.
- **Nothing is silent**: memory is cleared as `HeapAlloc` cleared it (a grown block's new bytes are 0), freeing
  memory twice stops with `the program freed the same memory twice`, freeing or resizing a pointer the allocator
  never handed out stops with `the program freed memory it never allocated` (or `resized`), a size past 2^40 bytes
  stops with `the program ran out of memory`, and so does a failed chunk.

Nothing counts the blocks: no counter is kept beside an allocation or a free. Only a `--debug-memory` build
keeps the two counts it reports at exit, and it puts 32 bytes in front of every block: the next and previous live
blocks (one list of every live block, under a lock of its own), the size asked for and the class of the object
made in it (0 for memory that is not an object). Fresh memory is `0xA5` there: every `Allocate` names how many of
its first bytes the code relies on as zero (`zeroed_bytes`: an object's header and attributes, but not a `Buffer`'s
room after them; a task frame, the header of a work block, a `ForeignCallback` block, an object the compile-time
evaluation writes out whole), the allocator writes those zeros and fills the rest, and its resize moves the bytes it
keeps into a new block whose new bytes are `0xA5`. The frame room an object placed in its frame gets is filled the
same way past its zeroed bytes. The compile-time evaluation fills the memory it allocates the same way, so what it
folds is what the program would read. In every build, a text handed to a foreign function is read at its end byte just
before the call: when that byte is zero the text's own bytes are passed, and otherwise a copy that ends in a zero
byte, freed right after the call (D1748). The byte is never written in place, since the room past a text's bytes
can belong to something else, so no build relies on fresh memory for it. At exit, when the allocations and frees differ, it walks the list
once and prints `spite: --debug-memory: N allocation(s) leaked` and a `  <Class>: N leaked object(s)` line for
each class with objects still live, before `allocations: N frees: N`. None of it is in any other build: the
routines, the list and the report function are written only for `--debug-memory`.

**When it does not apply:** a program that allocates nothing carries none of it; blocks above 1016 bytes are the
system heap's; a `--debug-memory` build calls its routines for every allocation and free.

**What a user can observe:** only the time and the memory. Memory freed into a class stays with that class until
its whole chunk is free ([a chunk whose blocks are all free goes back to the system](#a-chunk-whose-blocks-are-all-free-goes-back-to-the-system)). A pointer the program frees and then uses is reused sooner than the system heap reused it, so a
fault of the compiler that reads freed memory shows at once instead of by luck.

```
var count = 0

func Points() {
    var index = 0
    while index < 1000000 {
        var point = Point(index, index)
        count = count + point.x
        index = index + 1
    }
}
```

Each `Point` (two `Integer`s) is its size class's list head popped and pushed back, with no call into the system; measured on
the cases in the report (`objects_that_never_leave_their_function_live_in_the_frame`, `report_over_records`, ...).

## A chunk whose blocks are all free goes back to the system

The chunks small blocks are carved from are 64 KiB each, taken with `VirtualAlloc` so each starts at a multiple of
64 KiB, and the first 96 bytes of a chunk are its own: where its carving has reached, the counts a sweep uses (for
the chunk and for each of its sixteen 4 KiB pages) and the bytes it has cut away. A
block's chunk is its address with the low 16 bits cleared. A thread sweeps its own lists when it asks for a block of
1 MiB or more (a new large block, or a large block grown to that size), or lets go of any large block, when what it
did since its last sweep comes to at least 16 MiB and to at least an eighth of all the chunks it holds: the new chunks
it carved, the large blocks of 1 MiB or more it asked for, and 64 bytes for each small block it let go more than it
took again from its lists (a free adds one to its thread's own count and taking a listed block takes one away, nothing
else), so a program that keeps making and letting go of objects of the same sizes never sweeps for them. So the end of a phase that let go of many small objects, which
lets go of their lists' storage too, gives their chunks back then, not only when the thread next asks for a large
block: it adds up the free bytes of each chunk
and page over every list, takes out of its lists the blocks of every chunk all of whose carved bytes are free (but
the chunk it is carving from) and gives those chunks back with `VirtualFree`. In a chunk that keeps live blocks, a
page (but the first, which holds the chunk's own bytes) whose carved bytes all lie in free blocks is given back on its
own: the blocks on it are taken out of the lists, and their bytes, those on the pages beside it included, count as
cut away, so the whole chunk still goes once every other block of it is free. Only the owner touches its lists, so the sweep
takes no lock; a block another thread let go and the owner has not taken back yet keeps its chunk.

So a phase that made a few gigabytes of small objects and let go of them (a whole-program study, the lowering's
scratch) gives them back as it ends, instead of the program keeping its peak of each size
until it ends. Measured on the compiler's own `--build` (spite_compiler#684): about 3 GB of free blocks were held
from the low passes on.

**When it does not apply:** a chunk with a block still live, or one another thread let go of and the owner has
not taken back, stays; a thread that never asks for a large block never sweeps; a sweep walks the thread's free
lists once to count and once to keep, so it waits until the thread has asked for an eighth of what it holds again.

**What a user can observe:** only the memory (private bytes go down after such a phase) and the time of a sweep,
which is one walk of the free lists.

## A hot-reload build finds its objects in the allocator's chunks

A reload that changes a default or moves a class's attributes has to reach every live object of the class
([HOT_RELOAD.md](HOT_RELOAD.md#a-changed-default-reaches-the-objects-already-made)). A `--hot-reload` build used to
find them on the live list a memory-counting build keeps, so every allocation and every free called the counting
routines: 32 bytes in front of every block, one lock for the whole program and two shared counts. The compiler built
that way spent 49% of a compile in those routines and 36.9 s on `tests/console_error`, against about 2 s for the
optimised compiler (spite_compiler#824).

A `--hot-reload` build now allocates as every other build does, with the small blocks written in place
([above](#small-blocks-come-from-the-compilers-own-free-lists)), and finds the objects in the allocator itself:

- each thread's lists list their chunks too (a chunk's bytes 96 to 111 link it to the next and the one before, so its
  blocks start at byte 112), and a chunk given back is taken off its thread's list first;
- a large block has 32 bytes in front of it and sits on one list of every large block, under a lock of its own;
- the allocator's tag holds the object's class number, as in an optimised build
  ([below](#the-allocators-tag-carries-the-class-number)), and a resize that moves a block keeps it.

`_reload_settle` walks the chunks of every thread's lists, each block by its size class from byte 112 to where the
chunk's carving has reached, and the list of large blocks, and hands each live block that holds an object to
`_reload_settle_an_object`, which does what the walk of the live list did. A page whose blocks are all free stays with
its chunk in such a build, so every block of a chunk can be read; a whole chunk still goes back to the system.

**When it does not apply:** a build that counts memory keeps the live list: `--debug-memory`, a REPL (a typed line can
ask `Program().live_allocations()`), a program that reads its live allocations, and a program of more than 30000
classes. A save that first reads the live allocations is not swapped into a build that does not count them: the
reload answers that the routines every function shares are compiled differently, and the program starts again.

**What a user can observe:** only the time: a development build allocates and frees as an optimised build does, and a
reload settles the same objects (`tests/hot_reload_settles_objects_in_every_block`).

## The allocator's tag carries the class number

Letting go of an object whose class is not known while compiling (`_release`, then `_free_by_class`, the pending
frees and the cycle collector's walks) needs its class number to find its free function. That number is written into
the allocator's tag, the 8 bytes in front of every block (its last 16 bits), when the object is allocated, so the
release path reads it from there and never from the object. A `--debug-memory` build reads it from the record it
keeps in front of every block, which held it already. An object that is never let go this way (a constant in the
data, inside its holder or in its list's storage) has no tag and needs none; an object placed in the frame (a short
text, a buffer, any object whose free function may still be called) gets 8 bytes of frame in front of it holding its
class number the same way. Freeing a block clears its class number, so a release of memory already let go finds no
class, as reading the freed word found none before. A program with more than 30000 classes reads the class number
from the object, as before.

What a user can observe: one more store per allocation. It is what lets
[the next optimisation](#a-class-word-nothing-reads-is-left-out) leave the word out.

## A class word nothing reads is left out

Every object starts with two words: its class number and its count. The count is read by every retain and release;
the class number only by what tells classes apart: a `switch` or a `.class` test, a call or an attribute read through
a union or a `type`, equality between the members of a union, reflection's `.class` of a value, and the release path,
which [reads it from the allocator's tag](#the-allocators-tag-carries-the-class-number) instead. A class whose objects
none of the others can ever be handed (no union or `type` it fills, no test or reflection that names it) carries no
class word: its first attributes take the object's first 8 bytes, and the object is 8 bytes smaller. Nothing writes
the class number into it, in the heap, in the frame, in a list's storage or in the data.

```spite
var low: Long
var high: Long
var count: Integer
var is_exact = false

func Sum(starting_low: Long, starting_high: Long, starting_count: Integer) {
    low = starting_low
    high = starting_high
    count = starting_count
    is_exact = starting_low == starting_high
}
```

A `Sum` nothing tells apart from another class is its count and 24 bytes of numbers: 32 bytes, a 40-byte block with
its tag instead of 48. A `Circle` with the same attributes that fills a `union Shape` keeps its word, because a
`switch` on a `Shape` reads it (`tests/a_class_word_nothing_reads_is_left_out`). The decision is
`high_optimization_passes/layouts_by_use/class_words.spite`: a class a union or `type` may hold, a class a test or a
reflection names, `String`, `Buffer`, the `Spite.` classes, the scalar classes and the singletons keep their word.
The passes that took the store at offset 0 for the class number (the known headers, the frame placement, unread
objects) take it from the allocation instead.

**When it does not apply:** a build that keeps every layout (`--repl`, `--hot-reload`, `--development`), and a
program with more than 30000 classes. What a user can observe: the memory, nothing else; reflection lists every
declared attribute as before.

## A singleton still held at exit outlives its turn

At exit the singletons are let go of newest first, each at its turn: its `drop()` runs and its attributes (and a
generic singleton's items) are cleared and let go of (`_destroy_{key}` in
`low_intermediary_representation/lowering/freeing.spite`). Its memory is not given back then: the turn puts the
object on a list (`singletons_kept_to_the_end.spite`), and the list's blocks go back after the last collection at
exit, the last thing before the program reports its memory and ends. So an object still holding a singleton after
its turn (an object in a cycle that the last collection frees, or one a later singleton held) counts it down in
memory that is still the singleton's. The turn never counts the singleton down, so its count, which its slot holds
one of, never reaches zero on the way, and nothing depends on every holder counting it exactly.

Before (spite_compiler#687) the turn gave the memory back at once, so such an object wrote into freed memory: a
`Codec` of a render program holding the `Sha256` singleton, freed by the last collection at exit. Since the sweep
gives back pages whose blocks are all free
([A chunk whose blocks are all free goes back to the system](#a-chunk-whose-blocks-are-all-free-goes-back-to-the-system)),
that write could land on a page given back, and the program faulted at exit. A `drop()` at the turn also set the
count to one, so a holder letting go later freed the singleton a second time (`tests/class_walk`'s `File`s holding a
`DynamicLibrary`).

**When it does not apply:** a program with no singleton.

**What a user can observe:** nothing but when the memory goes back; `drop()`s run at the same turns, and
`--debug-memory` balances. An object still holding a singleton after its turn reads its number attributes as they
were and its other attributes as `null`.

**`--debug-memory` checks the counts:** right before a kept singleton's memory goes back, its count must be the
one its slot holds; any other count is a holder that never let it go (or one that let go twice), and the program
writes `spite: --debug-memory: the singleton Spite.Session has 2 count(s) at exit, where its slot holds the only
one` beside the allocation balance. It is how spite_compiler#691's holder was found: a reload had handed the
running program's function values to a class it added.

## A fault at exit makes a destroyed singleton again

A fault report (`Spite.Fault.report`) uses the ordinary `Console()` singleton, and a fault can come at any point of
the exit, also after `Console`'s turn (a `drop()` the last collection runs, spite_compiler#690). So the fault handler
marks that a report is running (`_reporting_a_fault`, `fault_report_writing.spite`), and while it is, a singleton's
maker that finds the singleton destroyed makes it again instead of stopping with "a drop() at exit used the
singleton ... after it was destroyed" (`make_again_for_a_fault_report`, `singletons.spite`). The report then prints,
and the program ends with its fault code; nothing runs after it that could need the remade singleton to go.

**When it does not apply:** outside a fault report a destroyed singleton still stops the program with its words.

**What a user can observe:** the `spite.fault` line of a fault in a late `drop()`, where before there was only the
words about `Console`.

## A block written after its free stops a memory-counting build

In a build that counts memory (`--debug-memory`, the prompt, a program that reads its live allocations) every
freed small block of 9 bytes or more gets a mark in its second word (where an object with a class word keeps its count), and taking a
block from the free lists again checks the mark first. A block whose mark changed was written after it was freed,
and the program stops with `spite: the program wrote memory after freeing it`, instead of going on with a count or
an attribute that belongs to nobody.

**When it does not apply:** a build that does not count memory; a block of 8 bytes or less, and a large block,
which goes back to the system at once; a write after a free whose block is never taken again.

**What a user can observe:** only a program that writes memory it freed, which stops when the block is taken again.

## Maths on constants is worked out while compiling

A `+`, `-` or `*` on whole numbers whose operands' ranges are each one value, read from constants, locals and other
such operations, is worked out while compiling and written as its answer. A local given a constant is a constant
where it is read, until something assigns it again (the ranges of
[Arithmetic a range proves is not checked](#arithmetic-a-range-proves-is-not-checked)).

```
func area(): Integer {
    var width = 12
    var height = width * 3
    return width * height + 4
}
```

`area` returns 436 with no arithmetic left. When it does not apply: an answer that does not fit its type keeps the
operation, which halts as it would have. A division, a call and a decimal are left to the lowered program, where
[calls on constants are run while compiling](#calls-on-constants-are-run-while-compiling). What a user can
observe: nothing but the time.
Every optimisation the compiler makes, one section each: what it does, when it applies, when it does not, what a
user can observe, and a small program that shows it. None of them changes what a program prints, returns or
crashes with; they change only its time and its memory.

## A question on a codegen type folds

`$T.is_fixed_size` and `$T.is_singleton`, asked of a class a generic class is specialised for, are answered while
compiling, so an `if` on them keeps only its taken branch in each specialisation, and the other branch is never
built: in `Store<List<Integer>>` the `Vector<$component_type>` below is not made, and so not refused.

```
generic $component_type

func describe(): String {
    if $component_type.is_fixed_size {
        var packed = Vector<$component_type>()
        var packed_count = packed.count()
        return "inline, {packed_count} so far"
    }
    var listed = List<$component_type>()
    var listed_count = listed.count()
    return "as references, {listed_count} so far"
}
```

When it does not apply: a codegen type bound to a number, a text or a `T?`, and the other questions, are read from
the class object at run time. What a user can observe: nothing but the time, and a branch that could not be built
for that class is no longer refused (`tests/fits_vector_doc`).

## Layouts by use (the design)

A class is one class to the program and several layouts to the compiler. The program sees `Player` with its forty
attributes; the compiler sees only what the program does with them, and lays out each object with what its uses
need, so an attribute a use never touches costs it no memory, no default and no release. Attributes that the
uses read together, across classes, sit together in one block that every class lays out the same way, so code
that reads them walks one dense layout whatever the class. The goal of every choice below is the least memory
for what is not needed and data laid out for the CPU cache: dense, aligned, read in order.

Everything here is decided while compiling. A program that has no class to shrink carries nothing of it: no
table, no tag, no check.

### What a use is

The compiler builds the high representation as a worklist, so when it is quiet every function the program can
reach is built and nothing else. A **use** of an attribute is anything in a built function that reads or writes
it:

- an attribute read or write in the program's code;
- a read or write through a union (`shape.name` reads `name` of every class that fills the union);
- the functions the compiler writes for the program: `to_debug()`, `deep_copy()`, the JSON and binary readers and
  writers, reflection walks (`Class.attributes.each(...)`) and templates over attributes. They are built like any
  other function, so their reads count;
- the attributes the generated machine code reads by name (a list's `_buffer` and `_length`, a library's
  `handle`, a callback's `address`, `context`, `_function` and `_cell`, a buffer's `item_count`): these always
  keep their place.

An attribute's default, in the class's `_attribute_defaults`, is not a use: it is what a use would find.

### The steps

1. **Uses per attribute.** One walk over every built function records, per attribute (`Class.name`), whether it is
   written, and every read with where it stands: the receiver of a call, the value of a local, or anywhere else.
   Reads and writes through a union record the union member too.
2. **Untouched attributes have no slot.** An attribute no use touches, whose default is pure (literals, and the
   constructors and functions of the library's collections and texts), gets no slot, and its default is not run.
   Nothing releases it, because nothing was ever stored.
3. **Attributes nothing writes are rebuilt where read.** An attribute that no use writes always holds what its
   default made. When that default is pure and reads nothing of the object, and every read stands where the
   value cannot be changed or kept (a scalar or an enum anywhere; an object only as the receiver of a call that
   does not change its receiver and does not answer it, or as the value of a local used only that way), the
   attribute gets no slot and each read builds the default in place: a number is a constant, a table is built
   where it is looked up. An object that never reads the attribute pays nothing for it.
4. **Shared blocks.** For each union, the members read or written through it that every class filling it holds
   as an attribute of the same type form a block. The compiler places that block at the same offsets in every
   filling class, right after the header, so a read through the union is one load, with no test of the class.
   A class that fills two unions takes the first union's block first and places the second's members at offsets
   free in every filler, or, when no offset is free in all of them, keeps the test of the class for that member.
5. **Dense, aligned slots.** The rest of each class is packed by size: 8 bytes (references, enums, `Long`,
   `Double`), then 4 (`Integer`, `Float`), 2 and 1 (`Boolean`, `Byte`, and the presence byte of a `T?` number),
   each at its natural alignment, so nothing pads and a `Boolean` costs one byte, not eight. Within a size the
   declared order holds, so attributes declared together and read together stay on one cache line.

### Per allocation site (the next step)

The steps above decide one layout per class from the whole program. The full design decides one layout per
**set of objects** that meet: the compiler follows each `Player(...)` it builds to every place the object can
reach (locals, parameters, attributes, lists, unions) and records the attributes read and written there. Sites
whose objects never meet another site's are laid out on their own: a `Monster` made by the level loader that only
the renderer reads carries only what the renderer reads. Where objects of two sites meet (one list, one
parameter, one attribute), the compiler either merges their layouts into the union of both, or compiles the code
past the meeting point once per layout. It chooses by cost: the bytes each object would carry for nothing, times
the objects the site makes in a loop, against the size of the code it would copy. A meeting point reached
through reflection or a function value merges, because its code cannot be copied per layout.

### Objects of one class sit together

Every object today is its own allocation. The layouts decide each class's size while compiling, so objects of
one class made in a loop can come from one run of memory for that class, freed objects of the class reused
first, so a walk over them reads memory in order. A class made at one site and never kept past its loop is a
run the loop owns.

### An `Items`' storage is chosen while compiling

An `Items<T>` holds its items in a block, and the layouts decide the block: the attributes of `T` every use of the
`Items` reads are stored item after item (an array of structures) when the uses read most of each item's
attributes together, and attribute after attribute (one array per attribute) when each walk reads one or two of
them, as an entity system's systems do. The program's code is the same either way.

### What a user can observe

Only memory and time: an object is smaller, and a read through a union takes one load. Reflection still lists
every declared attribute, because it lists the declaration, not the slots. A program built for the REPL, with
hot reload or with `--development` keeps every attribute of its own classes in its declared place, because code
added later may read any of them; only `String` is shrunk there too (see the section on `String`'s words below).

Every layout is decided by the high pass `high_optimization_passes/layouts_by_use`, which records it as
`HighProgram.layout` for the passes after it and the lowering.

## A reflection field nothing reads has no slot

The reflection classes of `spite_standard_library/common/spite/` take every field in their constructors, and the
compiler makes them through those constructors. A field whose reader the program never reaches costs nothing: no slot
in the object, no default, no write in the constructor and no argument at the call. `high_optimization_passes/unread_fields`
looks at the whole program: an attribute of a reflection class that no built function reads is absent, its writes go,
and a constructor parameter nothing reads then goes with its arguments, unless an argument could do something (a call).
A write that goes leaves an evaluation of its object and of its value wherever one could do something, so a call or a
making whose defaults or constructor do something still runs, and the evaluation lets go of what it answered; only
literals, locals, reads and quiet makings go with the write. A making with no arguments is
quiet when `HighIntermediaryRepresentation.QuietValues` proves it, the same question an argument is asked; one with
arguments is kept, since its constructor may change what it is handed.
What such a field would have held is not worked out either: the builder asks whether its reader is queued
(`building/features.spite`), and makes the wrappers and facts only then, or a program reading one name would
build every function of the class. The default of a field read and replaced by the constructor is left out as any other
([below](#defaults-the-constructor-replaces-are-never-made)); `_not_made`, the default of a function field, only names
itself, so it does not stop that, and it is [no comparer candidate](#a-placeholder-default-is-no-comparer-candidate).

A program that reads no reflection makes none of these classes, so it is unchanged. Builds that keep everything
(`CommandLine.Inspection`) keep the slots too.

## The call declarations nothing asks are left out

`Spite.Class` holds a `List<Spite.CallDeclaration>` (the constructions its source writes,
[reflection.md](../spite_documentation/reflection.md#the-calls-written-in-the-source)), so every program that makes a
class object names `Spite.CallDeclaration`, its `Argument` and their lists, even when nothing reads them and
[the field has no slot](#a-reflection-field-nothing-reads-has-no-slot). `high_optimization_passes/unasked_call_declarations`
runs just before the layout is made (`layouts_by_use`), once the unread fields and untouched attributes have gone: when no built function of any other class makes, calls, holds or is handed one of them, and
no attribute still laid out holds one (a write of an absent field in `_attribute_defaults`, which goes later anyway, does not count, and the empty list it would write goes now), those classes and their functions leave the program, so they take no class
number and the program is byte for byte what it was before the classes existed. A program that reads
`.call_declarations` keeps them. Builds that keep everything (`CommandLine.Inspection`) keep them too.

## Untouched attributes have no slot

An attribute that no built function reads or writes, whose default is pure, takes no slot in its object, its
default is not run when the object is made, and nothing releases it. A pure default is made of literals, locals
the default itself declares, and the constructors and functions of `List`, `Dictionary`, `String` and `Buffer`;
a default that calls anything else (a constructor that prints, a function that counts) keeps its slot, so it
still runs once per object.

It applies to the library's classes and to attributes read only from functions the program never reaches: the
program's own attributes must be read somewhere, or the compiler refuses them as never read.

```spite
var console = Console()

func Inventory() {
    var name = "sword"
    console.print(name.length())
}
```

`String` holds the inflection tables (`irregulars`, `uncountables`) beside its buffer and length. This program
never pluralizes, so no text carries them: a text is 32 bytes, its buffer and its length, and making one runs only
those two defaults.

## Attributes nothing writes are rebuilt where read

An attribute that no built function writes always holds what its default made, so the compiler gives it no slot
and makes the default where the attribute is read, when that cannot be told apart:

- a number, a `Boolean` or an enum: the read is the default itself, a constant when the default is one literal,
  or a call that computes it;
- a text: the read builds the text, unless it is read inside a loop;
- any other object: only when every read is the receiver of a call that does not change its receiver and does
  not answer it (the facts the compiler keeps on every function say which), or is the value of a local used only
  that way, and none of those reads is inside a loop.

An attribute whose default is a singleton (`var rules = Rules()`) is read as the singleton itself wherever it is
read, inside loops too, and takes no slot, when the singleton's defaults and its constructor only assign its own
attributes from pure values and nothing in the program has a `drop()`: the singleton is the same object at every
read, so only when it is made can move, and making it does nothing a program can see. A singleton's or the entry
class's attribute keeps its slot, and so does every such attribute in a program with a `drop()`, since a `drop()` at
exit may read it after the singleton is destroyed, which the slot's count keeps from happening. See [a singleton is made on first use, by a function of its
own](#a-singleton-is-made-on-first-use-by-a-function-of-its-own).

It never applies to an attribute written anywhere outside its default, read through a union, read from an
object the read computes (`maker().items`), or whose default is not pure. A singleton's and the entry class's
object attributes keep their slots, because there is one object, so a slot costs once and a rebuild costs at
every read. A table rebuilt where read is built at each read: a function that reads it, called from a loop,
builds it on every call.

```spite
var name = "slime"
var health = 100
var attack = 9
var loot = List<String>()

func describe(): String {
    var carried = loot.count()
    return "{name} {health} {attack} {carried}"
}
```

If nothing writes `name`, `attack` or `loot`, a monster holds only `health`: `attack` reads as the constant 9,
`name` is built where `describe()` reads it, and `loot.count()` counts an empty list made in place.

## Dense, aligned slots

Each class's remaining attributes are packed by size, 8 bytes first (references, enums, `Long`, `Double`), then
4 (`Integer`, `Float`), 2 and 1 (`Boolean`, `Byte`, `Tiny`), each at its natural alignment; the presence of a
`T?` number is one byte, and the object rounds up to 8 bytes. Within one size the declared order holds. A class
whose layout the generated code knows by offset keeps its declared layout: `Buffer`, `ForeignCallback`, the
number classes and the compiler's own `Spite.` classes.

```spite
var alive = true
var health = 100
var flying = false
var target: Monster? = null
```

Declared order would take 8 bytes a slot, 32 after the header; packed, `target` takes 8, `health` 4 and the two
`Boolean`s one each, 16 after the header.

## Attributes read together through a union share one block

When code reads or writes a member through a union (`fighter.attack`, `fighter: Combatant` where `Combatant` is
`Player` or `Monster`), and every class of the union holds that member as an attribute of the same type, the
compiler places it at the same offset in every one of them, before anything else is packed. The read is then one
load, with no test of the object's class. The members a program reads together through one union end up side by
side in every class, one dense block, as an `attacker` would be.

It does not apply to a member some class of the union answers with a function, to a `T?` number, to a back
reference, or when the classes cannot agree on a free offset because another union already placed the member
elsewhere in one of them: that member is read by testing the class, as before.

```spite
union Combatant {
    Player
    Monster
}

func hits(fighter: Combatant): Integer {
    return fighter.attack - fighter.defense
}
```

`attack` and `defense` sit at the same two offsets in `Player` and `Monster`, so `hits` reads two numbers and
never asks which class it was given.

## A call through a union tests only the class

A call through a union (`figure.add(step)`, `figure: Figure`) reads the class word of the object and goes to the
member of the class it finds. When the union value cannot be null (its type is `Figure`, not `Figure?`), nothing tests
it for null first: the compare and the branch to a stop are gone. A value proven present tests for null only when
the value it was proven from is a `T?`. With no test of the object in the loop, the attributes such a call updates
[stay in registers](#an-attribute-a-loop-updates-lives-in-a-register-until-the-loop-ends) through it; the stop when
no class matches is a way out that only stops the program, and does not keep them in memory.

It does not apply to a `Figure?`, proven present at the call: that one is still tested. What a user can observe:
nothing but the time.

## `String`'s words cost a text nothing

`String`'s irregular and uncountable words are its attributes `irregulars` and `uncountables`, and a program
changes them by reopening `String` and declaring the attribute again. Every text is a `String`, so the compiler
never stores them, or any other attribute of `String` but its buffer and its length, in a text: one no use reads
is left out, and one that is read is rebuilt wherever it is read, as the receiver of a call, in a reflection walk,
through a union or in a loop. A text is 32 bytes whether the program inflects words or not, and `pluralize()`
builds the table once per word it inflects, as a function answering the table would. Each read answers a table
of its own, so changing the table a read answered changes only that copy. A program that writes one of them,
or whose reopened default is more than literals, is refused, because each text would then carry the tables and
making the tables makes texts:

    the attribute 'irregulars' of String would be made with every text, and its default makes texts, so making a
    text would never end: never write it, and make its default only of literals, so the compiler rebuilds it
    where it is read

## A walk over a list its setup filled calls each item directly

A class whose setup fills a list with objects it makes there, and nothing else ever changes, holds exactly those
objects in that order; a loop over that list that calls a function through the list's `type` on each item is
written as one direct call per item, to the function of the class the item is, with no test of its class and no
loop. This is how each stage of the compiler runs its passes: its setup registers them, and its `run` calls them.

```spite
type Step {
    applied: Spite.Function<Integer, Integer>
}

var steps = List<Step>()

func Steps() {
    var doubling = Doubling()
    register(doubling)
    var adding = Adding()
    register(adding)
}

func register(step: Step) {
    steps.append(step)
}

func run(number: Integer): Integer {
    var current = number
    var index = 0
    while index < steps.count() {
        var step = steps[index]
        current = step.applied(current)
        index = index + 1
    }
    return current
}
```

`run` becomes `Doubling.applied` then `Adding.applied`, each called directly on the item read from its slot.

**When it applies:** the list is an attribute of the class read only by the one function that appends its parameter
to it and by such loops, and written by nothing but the attribute's default; that function is called only from the
class's setup, directly or through functions of the class called only from it, whose every statement makes an object
of a known class into a local, hands such a local to that function, or calls another such function; the loop counts
a name from 0 below the list's `count()`, reads the item at it, makes one call through the item's `type` with plain
names as arguments, and steps the name by one; and the class's function has the same parameters and answer as the
`type`'s. The proof is `proofs/setup_lists` ([a list its setup fills holds what the setup
made](PROOFS.md#a-list-its-setup-fills-holds-what-the-setup-made)) and the rewrite
`high_optimization_passes/setup_list_calls`.
**When it does not:** anything else reads or writes the list, an item is made anywhere but in the setup's own
statements, a `--repl`, `--repl-port` or `--hot-reload` build: the loop runs as written, testing each item's class.

**What a program can observe:** only the time. The items are read from the list as before, so a list that is somehow
shorter halts on the read, naming it.

## What runs after lowering

These run in this order on the low representation, then in the x64 generator:

1. [inlining](#small-functions-are-inlined) (`low_optimization_passes/inlining`), over the whole program;
2. [running calls on constants](#calls-on-constants-are-run-while-compiling)
   (`low_optimization_passes/compile_time_evaluation`), over the whole program;
3. per function, [object placement](#objects-that-never-leave-their-function-live-in-registers-or-the-frame)
   (`object_placement`);
4. per function: [constant folding](#maths-left-on-constants-after-lowering-is-worked-out-too) (`constant_folding`),
   [jump threading](#jumps-to-jumps-go-straight-to-the-end) (`jump_threading`),
   [copy propagation](#a-copy-of-a-value-that-never-changes-is-the-value) (`copy_propagation`),
   [dead code](#a-value-nobody-reads-is-not-computed) (`dead_code`),
   [counted pairs](#a-count-taken-and-let-go-with-nothing-between-is-never-taken) (`counted_pairs`),
   [common subexpressions](#the-same-computation-in-a-block-is-made-once) (`common_subexpressions`), copy propagation
   again, [proven bounds](#a-bound-a-signed-test-already-proved-is-not-tested-again) (`proven_bounds`), constant
   folding and jump threading again,
   [remainder tests](#a-remainder-by-a-power-of-two-tested-against-zero-is-a-mask) (`remainder_tests`),
   [loop invariants](#what-a-loop-does-not-change-is-computed-before-it) with
   [attributes in registers](#an-attribute-a-loop-updates-lives-in-a-register-until-the-loop-ends)
   (`loop_invariants`), copy propagation again, dead code again,
   [copy coalescing](#a-value-computed-only-to-be-copied-is-computed-in-place) (`copy_coalescing`), and dead code
   again;
5. in `generators/x64`, shared by the targets: [block layout](#blocks-are-laid-out-along-the-likely-path) and
   [register allocation](#values-live-in-registers) (`allocation.spite`); in the target's emitter, instruction selection: the
   [immediates and compares](#constants-are-immediates-and-a-compare-is-the-branch),
   [addressing modes](#an-address-sum-is-the-addressing-mode),
   [division by a constant](#dividing-by-a-constant-is-a-multiplication), the
   [arithmetic checks](#arithmetic-checks-cost-one-jump-on-the-hot-path).

A function that waits (a resumable function, whose values live in a heap frame across a suspension) is left as
the lowering wrote it by every pass, and its values stay in its frame: the frame is sized from its registers
before these passes run, and a value must be in the frame when the function resumes.

## A walk over known classes makes no reflection object

`Monster.name`, `Part.nested_classes.count()`, `Part.nested_classes.map_names().contains("Alpha")` and a walk over
`Spite.Class.instances` are answered while the function is built (`building/folded/constants.spite`,
[PROOFS.md](PROOFS.md#a-walk-over-known-classes-is-decided-while-compiling)), so no `Spite.Class` is made for
them and no table is filled; `Part.nested_classes.first()`, `.last()`, `[0]` and `["Alpha"]` make only the item's object, never the list. A `crash` that holds there writes nothing, a `fallback` a walk copy folds false records no trace, and the local holding a
known list is not declared. A walk over every class of the program, `Spite.Class.instances.each(bind)`, is one call per
class of a copy of `bind` that binds it, so a `has_function("render")` test folds in each copy and a class it does not
take leaves an empty copy; a class handed to a function (`window.register_classes(Theme)`) makes that
function's copy for it, so the walk inside folds the same way. The list of every class and the table behind it are not
made unless something else reads them. What such a walk leaves is a call of a copy per item that does next to nothing; not every copy is inlined away yet (spite_compiler#299's check leaves about 1600 of them).

The compile-time evaluation's budget (`fits`, in `partial_evaluation.spite`) compares a function's registers with
`most_cells / blocks` rather than multiplying them, so a function too large for the evaluation is one it leaves alone, whatever its size,
and never an `Integer` that does not fit.

## A read of what a class object holds is its answer

A class object is made at run time by the fill the compiler writes for it, the first time something reads it: each
read tests the object's slot and runs the fill when it is empty. What the fill gives most attributes is written in
it as a constant (the class's name, whether it is a singleton, an enum, a list or optional, its outer class), and
[nothing changes it afterwards](PROOFS.md#what-a-class-object-holds-is-known-while-compiling), so the compiler reads
it there instead: a call of a function that only answers such an attribute, on a class object it knows, is that
constant.

```spite
func describe(monster: Monster) {
    var alone = Monster.is_singleton
    var described: Spite.Class = Monster
    var its = monster.class
    console.print(alone, described.name, described.is_enum, its.name_with_outer_classes)
}
```

`describe` reads no class object: `false`, `"Monster"`, `false` and `"Monster"` are its constants, and once nothing
else reads it, `Monster`'s class object is never filled. A known class object is one written in the code, one
another such read answers (`Monster.outer_class.name`, the outer class's name), and a local given one and never
assigned again (`high_optimization_passes/class_object_reads`, after `folded_dictionaries` and before
`unread_fields`).

A class object held by an attribute that only its class's defaults give one
([PROOFS.md](PROOFS.md#an-attribute-only-its-defaults-give-a-class-object-holds-it)), read on a local or `this`, is
known too: with `var held: Spite.Class = Monster` in `Keeper`, `keeper.held.name` is `"Monster"`.

When it does not apply: an attribute that is a list or a dictionary (`attributes`, `functions`, `generics`), one the
fill works out from a late answer (`is_stateful` of a program class), a class object read from a list, an
attribute something else writes or a parameter of a function that is not a copy for one class, a class object a `drop()` can reach (which may run at exit after the object is let go,
and must halt as it did, so the object is made where it was: `tests/class_object_read_in_a_drop_at_exit`), and builds that keep everything
(`--development`, `--repl`, `--hot-reload`). What a user can observe: nothing but the time; `--high-ir` shows the
constants where the calls were (`tests/class_object_reads_fold`).

## A class object nothing reads is never filled

A fill is compiled for every class object the code named while it was built, and each fill names the class objects
it hands on (a class's outer and nested classes, the classes of its attributes and generics, an enum's owner). Once the reads above
are constants, and the reflection fields nothing reads have gone with their writes, many of those objects are read
by nothing: the pass `high_optimization_passes/unread_fills` (after `unread_fields`, right before
`unreached_functions`) walks every function
that is not a fill for the class objects it reads (a class object written in it, and each class a `.class` may
answer), then the fills of those, and hands each fill nothing reached to `unreached_functions`, which drops it with
what only it called ([PROOFS.md](PROOFS.md#a-class-object-is-filled-only-where-it-is-read)).

```spite
enum Part {
    'wing'
}

var console = Console()

func Parts() {
    console.print(Part.owner)
}
```

`Parts`'s class object is read, so its fill stays; the fill no longer hands on its attributes' classes once nothing
reads `attributes`, so `Console`'s fill, and the fills only that one reached, are not compiled. Builds that keep
everything (`--development`, `--repl`, `--hot-reload`) keep every fill. What a user can observe: a smaller
executable (`tests/unread_fills_are_left_out`).

## A class object is static data

Each class object the program keeps is an object in the executable's data, at an address fixed when the executable
is written: its class number and a count that never reaches zero. A read of it is that address, with no test that it
is filled, no claim of it by a thread and no wait for another one. The fills run once each, one after the other,
before the entry runs; a fill that names another class object stores its address and fills nothing itself, so no
fill runs inside another and the start-up keeps no list of fills still to run
([PROOFS.md](PROOFS.md#a-class-object-is-static-data-where-no-drop-at-exit-can-see-it)). A fill no longer makes the
collections of the reflection fields nothing reads, nor the class objects only those named
([PROOFS.md](PROOFS.md#a-fill-makes-nothing-but-its-objects)).

```spite
enum Part {
    'wing'
}

var console = Console()

func Parts() {
    console.print(Part.owner, Part.name)
}
```

`Part`'s `Spite.Enum` and `Parts`'s `Spite.Class` are two objects of the data. The enum's fill makes its values and
stores the address of `Parts`'s object as its owner; `Parts`'s fill no longer makes the dictionary of its attributes
that nothing reads.

**When it does not apply:** a class object a `drop()` run at exit can reach (it is filled on its first read and let
go at exit in the order it was made, as before: `tests/class_object_read_in_a_drop_at_exit`), every class object of a
program with a `drop()` that asks the class of a value, and builds that keep everything (`--development`, `--repl`,
`--hot-reload`).

**What a program can observe:** one allocation fewer under `--debug-memory` for each class object, and the
collections a fill makes are made at start-up, so a class object the program reads only on a path that does not run
counts its collections too. Nothing else: the fills do nothing a program sees, and what they made is let go at exit
as before (`tests/static_class_objects`).

## A late answer keeps only its taken branch

`function_waits` and `function_writes_parameter` are answered only once every function is built (D673), so both
branches of an `if` on one are built and checked. Once the proof `compile_time_facts` has answered them, the high
pass `high_optimization_passes/answered_facts` replaces each such `if` (its condition the answer or its `not`) by the
branch the answer takes, and drops the other, before the functions nothing reaches are removed:

```spite
if Mixer.function_waits("blend") {
    started_slowly()
} else {
    started_at_once()
}
```

keeps only `started_at_once()` when `blend` never waits, and `started_slowly` is not in the executable. When it
applies: every `if` on a late answer, in every build. What a user can observe: the executable's size; the branch not
taken must still compile (`tests/late_answer_branch_dropped`).

## A check of a narrowing the ranges prove is not made

A number narrowed into a `T?` is `null` when it does not fit, so the library writes `crash`, `fallback` or `if` on
the local it lands in. Where the proof `ranges` shows that the value always fits, the narrowing answers its number
with no test, and a check of a local every `var` and assignment of which in its function is such a narrowing (not a
parameter) is a late answer: the high pass `high_optimization_passes/answered_facts` keeps only the branch it takes
(`fitted_narrowings.spite` finds the locals), so the check, its report and its cold path are not in the executable:

```spite
var masked = value.bits_and(15)
var maybe: Tiny? = masked
crash maybe
```

is the narrowing alone. It is proven on every compilation, per function and per copy of a generic class, and never
read from the source. When it applies: every build that lowers. What a user can observe: the executable's size; the
output is unchanged (`tests/fitted_narrowing_check_is_not_made`).

## A crash's report is a cold call

The code that reports a failed `crash` (every value it shows, the `spite: the program stopped` line and the
frames) runs only once, as the program halts, so the compiler moves it out of the function before inlining: every
run of blocks that can only end the program, eight instructions or more, becomes a function of its own
(`<function>$cold<n>`) that takes the values it reads, and the guard calls it. The passing path is unchanged, and
the function holding the guard is as small as it was without it, so it is inlined again.

    func checked_half(value: Integer): Integer {
        crash value >= 0
        return value / 2
    }

is inlined into its caller as a compare, a branch to `checked_half$cold0(value)` and the division. The report reads
the same: the cold function's calls carry no frame line of their own, and the call to it carries the guard's line,
so `spite.frame` lines name the guard's function and its callers as before.

Every register the moved blocks write is renamed in one step, past the values passed in, so a call that answers a
value and its presence (`Boolean?`) keeps the two apart: renamed one at a time, the value's new number was the
presence's old one, and the report read a present `false` as missing (#488). The cold function holds only those
registers, numbered in the order they had, not the caller's whole register count, and the blocks the move left empty
leave the caller, whose jumps are renumbered past them (#546). A cold function's frame holds a slot per register, so
before this each one carried the caller's frame: 73 178 slots for `rank_of$cold0` in
`tests/many_crash_arms_in_a_row_still_build`, whose `rank_of` kept 8 824 blocks around its 13 instructions.

The search for the runs is linear in the function's blocks per run it moves: which blocks can still return is
settled by one walk back from the blocks that return (before, rounds over every block until none changed, a round
per block in a chain), the entries are marked in one sweep, and the region, the registers it writes and the
registers written outside it are marks, not lists searched with `contains`. The walk finds the same blocks: a block
returns when it may return itself, leaves to a block outside the function or reaches one that returns, and the walk
marks exactly the blocks that reach a returning one, the least answer the rounds settled on too.

## Data nothing writes costs no memory until read

The executable's data is two sections. What the running program writes (the import table, text literals and static
objects, whose counts a list can take up and down, the foreign slots, every state a reload swaps) stays in the
writable `.data`; what nothing ever writes goes to a read-only `.rdata`: the place table and the call table a crash
report reads, the words of every crash and stop, the decimal constants, the cycle table and the unwind tables.
Windows charges every page of a writable section to the program's committed memory when it loads, read or not,
while a read-only page is the file's own page, shared by every process running the executable and read in only
when touched. A program that never crashes never reads its crash words, so they cost it nothing.

**When it applies:** every executable, unless it is built for hot reload, where a reload writes the place table's
chain and the reloaded parts point into the data (`HOT_RELOAD.md`): it keeps one writable section, as before.

**What a user can observe:** the executable has three sections instead of two, and the memory. The compiler's own
image committed 265 MB of `.data` at load before; it is now (see `work/batch_mm2_extras/MEASURE.md` while it lands)
the writable part alone. A write into a read-only label would stop the program with an access violation instead of
changing a constant, so a mistake here is never silent.

The layout is `generators/windows_x64/portable_executable.spite`; the labels nothing writes are the ones the lowering
and the generator already mark constant (`LoweredProgram.constant_labels`, the labels the compile-time evaluation
reads as read-only), with the two tables.

## Each text a crash report reads is written once

The read-only data holds each identical text once, and every place that reads it points at that one copy:

- **Crash and stop words.** Labels nothing writes and nothing fills with an address (`LowIntermediaryRepresentation.LoweredProgram.constant_labels`
  minus `pointer_labels`) whose bytes are the same text share one offset: the generator lays out the first and points
  every later one at it. A function inlined in a thousand callers carried its overflow words a thousand times.
- **The place table.** Each entry is eight bytes: its code offset in the low half and where its text sits, counted
  from the first entry, in the high half; each distinct place (`file:line`, class, function) is written once after
  the entries. A reload library's place record is laid out the same way.
- **The call table.** Each call site is eight bytes: its return offset in the low half and its frame text's number
  in the high half. Each distinct frame text lists where its lines sit, counted from the start of the texts; each
  distinct frame line is written once after them.

The crash report reads the same texts, so the report, the frames and their order are unchanged
(`spite_standard_library/common/spite/fault.spite`, `place_in` and `call_text`). Before, the compiler's own `.rdata`
held 307 MB, of which 258 MB was text with only 11 MB distinct (spite_compiler#758).

**When it applies:** every executable that keeps a read-only section, that is every one not built for hot reload;
the place and call tables are laid out this way in every build, a hot-reload one and its reload libraries included.
A hot-reload build keeps every label at its own offset in its one writable section: sharing would be safe there too
(a reload copies the constants it reads into its own library), but a debug build stays a plain translation and spends
no time comparing labels (`HOT_RELOAD.md`, spite_compiler#727).

**What a user can observe:** a smaller executable, and nothing else: the same output and the same crash reports.
The compiler's own went from 474.6 MB to 205.6 MB (`.rdata` 313.7 MB to 44.6 MB: the place table 13.2 MB, the call
table 26.1 MB, the crash words 5.2 MB); a benchmark's from about 1.41 MB to 0.91 MB (`.rdata` 635 KB to 133 KB, the
median of the 85). A label nothing writes cannot tell it shares its bytes; a
write into one stops the program with an access violation, as before.

The layout is `generators/windows_x64/portable_executable.spite` (`shared_text_of`), the tables are
`generators/windows_x64/places.spite` with `place_entries.spite` and `shared_texts.spite`. A Linux build does the same
in `generators/linux_x64/executable_and_linkable_format.spite` and its own copies of those three files, since
`Fault`'s readers in the library's common/ read both systems' tables.

## A reported call's answer is let go after its check

A call in a `crash` condition is run once, into a hidden local the check and the report both read
([failure.md](../spite_documentation/failure.md#what-a-crash-reports)). The hidden locals and the check are built as a
block of their own, so the answer is let go as soon as the check passes, not when the function ends:

```spite
func check(seed: Integer) {
    crash probe(seed).value > 0
    console.print("after the check")
}
```

lets go of the `Probe` that `probe(seed)` answers (its `drop()` runs) before `after the check` is printed. When it
applies: every `crash` whose report holds a call's answer. What a user can observe: a `drop()` runs right after the
check, and the memory is free for the rest of the function (`tests/reported_answer_freed`).

## A crash's condition lives beside the executable

The text of a `crash` or `fallback` (its condition, `values[pick]`, `index >= 0 and index < _length`) is not in the
executable: every site is a number, and `<program>.crashes`, written beside the executable, maps each number to the
site's file, line, column, class, function, kind, condition and the names and types of the values its report
prints, each with the line and column it is read at (`value:Integer@2:11`; `# spite crashes 1`, then one line per
site, tab separated). A `fallback` of several parts joined by `and` is a site per part, so its trace line names the
part that failed. The crash line carries its site's id (`, site 1a2b3c4d`), so `grep` finds it in the map. The executable keeps only what the report
prints as the program halts: the place and each value with its name.

```spite
func half_of(value: Integer): Integer {
    crash value >= 0
    return value / 2
}
```

holds no `value >= 0` in the executable; `grep` of the site's number in the `.crashes` file gives it. When it
applies: every `crash` and `fallback` site, in every build. What a user can observe: the report reads as it would
with the text inside, and an executable moved without its `.crashes` file still prints the place and the values.

## The fault handler is in every program

A native fault (a null read inside a foreign library, a stack overflow) can happen in any program, and a silent end
is a bug, so every program installs the handler `Spite.Fault` at its start, from the library
(`spite_standard_library/common/spite/fault.spite`), whatever else it uses. Nothing of it runs until a fault: it is fixed code, not a
runtime. The names of the functions it reports are not in the executable either: they are in
`<program>.functions` beside it ([ARCHITECTURE.md](ARCHITECTURE.md#what-the-compiler-writes-itself)), which the
report reads when the fault happens. What a user can observe: a fault prints a report instead of nothing, and every
executable carries the handler's code.


A call to a function that waits for nothing and holds at most 24 instructions (an accessor, a list's `get_at` and
`set_at`, a tiny helper, a read of a singleton), at most 24 when it calls other functions too, at most 40 when it
makes an object or is passed one the caller made, or at most 40 when it calls nothing, makes nothing, takes no
address and has no loop (a class's `_attribute_defaults`, which only writes each attribute's default), is replaced by a copy of
the function's body. A call inside a
loop that is passed an object the caller made is inlined up to 128 instructions, when the function is written in
the program (not by the compiler) and makes no object itself: the row a walk fills (`fill_attributes(row, found,
entity)`, unrolled into one function per attribute) then lives in the loop's registers instead of on the heap
(`a_walked_crash_lines_read_is_the_rows_read`). The blocks that can
only stop the program (a failed `crash` calling its [cold report](#a-crashs-report-is-a-cold-call)) are not counted,
and their call to the report does not count as a call, so a guard costs a function nothing toward its size. The
address of a singleton's slot or of a function is copied like any other instruction, so a function that reads a
singleton is inlined too. A function the compiler wrote (the scheduler's, a list's machinery) that calls others is
inlined only up to 12 instructions (a [set's search](#a-list-used-as-a-set-keeps-a-hash-index) is not one: it
carries the place of the list function it stands for), and not at all when it takes an address and calls anything but a singleton's
maker, so the frames a call inside it reports stay those of the call it was written for. Its parameters become the caller's argument registers when the body never writes
them, and a copy otherwise; its answers are copied into the call's answer registers; its blocks are added at the
end of the caller and the call becomes a jump into them. A call to a function whose whole body is a bare `return`
(an empty `_attribute_defaults`, a constructor's `$defaults` with nothing to set) is removed.

It applies when the callee makes no foreign call, starts no thread and calls no library but the system (a lock's
wait, its atomic exchange and the thread's number are copied), takes and answers no decimal in a register (only a
function handed to foreign code does), and the caller is not resumable, is under 4000 instructions and has inlined
fewer than 64 calls. Inlining runs again once every function has been cleaned up, with
[the larger budget for calls in loops](#a-function-called-in-a-loop-is-inlined-into-it), on the sizes the cleanup
left; that round copies no function with a loop of its own, whose loop the evaluation while compiling has already
unrolled or answered where it stands. A function the compiler wrote, which has no place in the source,
is inlined too; its blocks report the caller's place. Inlining a callee that calls others is what lets an object
the callee makes and answers, such as `Offset.scaled`'s result or `Point.copy()`'s copy, be
[placed](#objects-that-never-leave-their-function-live-in-registers-or-the-frame) in the caller.

What a user can observe: nothing in a program's output. A crash in inlined arithmetic names the function it was
written in (each copied instruction keeps its owner); a native fault in inlined code reports the inlined
function's place, because each copied block carries that place and the place table gets an entry where the code
changes place. The executable holds the callee's body once per call site, and the callee itself too.

```spite
func Lists() {
    var marks = List<Integer>()
    marks.append(0)
    marks[0] = 1
}
```

`marks[0] = 1` is `set_at`'s bounds check and store, written in `Lists` with no call.

## A function called in a loop is inlined into it

A call inside a loop is inlined when the callee is written in the program and holds at most 96 instructions,
whatever it calls or makes, or at most 400 when that call is the only call to it in the whole program. This is
what clang did to the C the compiler used to write: a body run millions of times pays no call, its answer lands in
the caller's registers, and an object it makes and answers (a `Matrix4` product, a transformed `Vector3`) is
[placed](#objects-that-never-leave-their-function-live-in-registers-or-the-frame) in the caller's loop instead of
on the heap. A singleton's function, whose body claims and lets go of the singleton's lock and reads the thread's
number, is copied with that lock, so a loop of calls to it (`index = tally.add(index)`) runs the lock's test in
place of a call. A function holding either (a call through a function value, a lock) is copied only into a loop,
whatever its size: elsewhere it stays one call, as before. A `Buffer`'s growth (`reserve`, which reallocates) is
never copied: it is the cold path of every append, and copied into a loop it fills the loop's registers. A call that a function value makes (`change(value)`) is copied too, so a small function that only
calls the function it is given is inlined, and once the closure it is given is known the call becomes direct. After
[a call given a known closure gets its own copy of the callee](#a-call-given-a-known-closure-gets-its-own-copy-of-the-callee),
inlining runs once more, so that copy is inlined into the loop that calls it and the closure, read by nothing any
more, is never made. A callee whose `if` already became [a pick with no branch](#an-if-that-only-adds-or-picks-a-value-has-no-branch)
is copied with its picks, so the late inlining still copies a function whose loop was unrolled and whose tests were
turned into picks by the first cleaning.

It does not apply to a function the compiler wrote (the scheduler's, a list's machinery) that calls others, to a
function that has a loop of its own, other than a lock's wait that sleeps until another thread lets go (its call
costs little beside the loop, and the loop is
[run in lanes](#a-counted-loop-over-numbers-runs-eight-at-a-time) or [in bands](#a-loop-whose-passes-write-only-their-own-item-runs-in-bands)
where it stands), to a call outside every loop, or when the caller already holds 4000 instructions or has inlined
64 calls.

A `--hot-reload` build inlines nothing, and neither evaluates calls while compiling nor writes a copy of a callee
for a call: every call goes through the callee's slot, so a loop that is running when a reload swaps a function
calls the new code at its next pass ([HOT_RELOAD.md](HOT_RELOAD.md#the-parts)).

What a user can observe: nothing in the output. The executable holds the callee once per call site.

```spite
func transform_all(model: Matrix4<Float>, point: Vector3<Float>): Float {
    var total = 0.0
    var step = 0
    while step < 1000000 {
        var moved = model.transform_point(point)
        total = total + moved.x
        step = step + 1
    }
    return total
}
```

`transform_point` is written into the loop, and the `Vector3` it answers is three registers: the loop makes no
object.

## The class of an object made in the function is known

An object made in the function has its class number written into its first word once, right after it is made, and
nothing writes that word again (a class whose objects nothing tells apart has no such word:
[a class word nothing reads is left out](#a-class-word-nothing-reads-is-left-out)). A read of that word through the register that holds the object, or a copy of it,
is that number, so a test of the object's class (a function taking a type, given a `Crate` or a number boxed for
it, chooses what to run by its class) is decided while compiling and the other sides are gone before objects are
[placed](#objects-that-never-leave-their-function-live-in-registers-or-the-frame). The object is then read the way
only its own class reads it, and is placed in registers like any other. A block nothing reaches is emptied at the
same time, so its reads (the other classes' attributes, at other widths) do not stop the object from being placed.

It applies when the object is made in this function, held in a register written once (and its copies), and its
class word is written once, in the block that makes it, before anything else reads the object. A class number read
from an object passed in, read from memory, or of an object made in a loop's other branch is read at run time.

```spite
func measure_all(steps: Integer): Double {
    var total: Double = 0.0
    var crate = Crate(1.0, 2.0, 3.0)
    var step = 0
    while step < steps {
        crate.width = step % 7
        total = total + doubled(crate)
        total = total + doubled(step % 10)
        step = step + 1
    }
    return total
}
```

Once `doubled` is inlined, its test of its argument's class is decided for `crate` and for the boxed `Integer`, so
each call is the arithmetic of `Crate.to_double` or of a number, with no box made.

## A function value whose function is known is called directly

A call through a function value (`change(value)`) reads the function's address out of the value and calls that
address. Once the value is [placed](#objects-that-never-leave-their-function-live-in-registers-or-the-frame) in
the caller, the address it reads is the address of one function, written where the value was made
(`scorer.score`); every write of the register the call reads is followed through copies, and when all of them name
the same function, the call becomes a plain call to it, with the same arguments. A plain call can be
[inlined](#a-function-called-in-a-loop-is-inlined-into-it), so a function value made and called in one loop costs
what the function's body costs. This runs after the first cleanup of every function, before inlining runs once
more.

It does not apply when the address can come from more than one function, from a parameter or from memory the
compiler cannot see, nor to a function that waits, or takes or answers a decimal in a register (one handed to
foreign code).

What a user can observe: nothing; the function value still describes its arguments when asked.

```spite
func apply_all(scorer: Scorer, count: Integer): Long {
    var applied: Long = 0
    var index = 0
    while index < count {
        applied = applied + apply(scorer.score, index % 100)
        index = index + 1
    }
    return applied
}
```

## A call that returns at once on a test is tested in place

A call inside a loop to a function too large to inline, whose first block only reads and compares (loads,
constants, copies, comparisons, unchecked arithmetic, at most twelve instructions, none writing a parameter) and then
returns nothing on one side of its branch, makes that test in the caller: the call runs only on the other side. A
list's `reserve()` called by every `append` is a compare with the capacity, and the call is made only when the list
grows. The function is called as before when it runs, and reads its test again. A call tested in place stays
marked so when the function holding it is inlined, since its test is copied in front of it, so it is never tested twice.

**When it does not apply:** to a function the compiler wrote, one that answers a value or waits, or a call outside
any loop. **What a program can observe:** nothing but time.

## Objects that never leave their function live in registers or the frame

After inlining, each function's objects are followed from where they are made: every register a copy joins to the
one an allocation writes forms a group. A group **leaves its function** when one of its registers is a parameter, is
written by anything but an allocation or a copy, is stored into memory, is passed to a call (other than its own
release, or a call that [keeps nothing of it](#what-a-call-keeps-nothing-of)), is answered with a presence, waited
on, or used in any other way; reading and writing its attributes at fixed offsets, retaining it, releasing it and
[comparing it](#an-object-compared-for-sameness-lives-in-the-frame) do not make it leave. A group that does not leave is placed in one of three ways, the first that fits:

1. **One object at a time, in registers.** When no register of the group still holds an earlier object whenever
   the group makes a new one (a loop that makes one row, one copy or one buffer each pass and lets it go before the
   next), every attribute the function touches is one register, shared by the whole group. A read is that
   register, a write sets it, the allocation sets them all to zero (what fresh memory holds), and the object is
   never made. Its count is a register too when the class releases attributes when it is freed (a row of items):
   a retain adds one, a release takes one away and, when it reaches zero, releases those attributes, exactly as
   freeing the object would have.
2. **Several objects, each in its own registers.** When objects of the group overlap in time (a velocity added to
   itself each pass: `velocity = velocity + pulled` makes the new one while the old is still read) but every copy
   of a register is its last use, so no two registers name one object, and the class releases nothing when it is
   freed, each register of the group gets its own register per attribute and a copy copies them all.
3. **In the frame.** Otherwise, when the class releases nothing when freed and is at most 4096 bytes, and the
   function makes at most one object of the group at a time or makes it outside every loop, the allocation becomes
   room in the function's frame (`FrameRoom`, cleared to zero where it is made) and its address in a register;
   its retains and releases are dropped, and so is the write of its count when nothing reads it (no load of the
   count in the function, and no callee it is handed to loads it, reads through an address made from it or copies
   its bytes).

An object of a group placed in registers that is answered by `return` is made at the return, with every attribute
written from its registers and a count of one, so a function that builds its answer through a loop of temporary
objects makes one object, not one per pass.

The free function of the class says which attributes it lets go of: each one it reads from the object and either
passes to `_release` or counts down in place and frees with the attribute's class's own free function (how
[letting go of an object of a known class is direct](#letting-go-of-an-object-of-a-known-class-is-direct) writes
it). A row of items (`{position: positions[entity], velocity: velocities[entity]}`) passed to an inlined
`update_each` is therefore registers, with no allocation per pass
(`a_row_of_borrowed_items_lives_in_the_frame`: 753 ms before, 530 ms after).

It does not apply to an object whose class has a `drop`, is held back by back references or frees its attributes
in another way than releasing them, to an object read at an offset that overlaps another read, to one whose
attribute is read both as signed and unsigned, to one of more than 32 attributes in registers, or to anything in a
function that waits. A whole number attribute narrower than 64 bits read back from a register is cut and extended
as the read would have done.

What each field holds where a block starts is found by rounds over the blocks until one changes nothing, with no
round limit (#495, #548). A block is reached first through a reached predecessor (the first block from nothing
known), and from then on what enters it only loses values: it is what its reached predecessors leave, kept where they
all agree, and a block leaves less when less enters it (an allocation sets its fields to zero, a store sets or forgets
one, a retain or a release moves a known count). So a field at a block only goes from unreached, to one known value,
to unknown, and the rounds end within (fields + 1) x blocks changes. The compiler needs at most 66
rounds (`Intrinsics.typed_access`), the spec programs at most 70 (`function_value_in_frame`).

What a user can observe: only time and memory. An object in registers or in the frame is never allocated, so
`--debug-memory` counts fewer allocations and frees; its `drop`-less class has nothing else to run.

```spite
func simulate(steps: Integer): Offset {
    var position = Offset(0.0, 0.0, 0.0)
    var velocity = Offset(1.0, 0.5, 0.25)
    var step = 0
    while step < steps {
        var moved = velocity.scaled(0.001)
        position = position + moved
        step = step + 1
    }
    return position
}
```

`scaled` and `+` are inlined, `moved` and every `position` but the answer live in registers, and the one object
made is the answer, at the `return`.

### An object compared for sameness lives in the frame

`==` and `!=` between objects without `equals` compare addresses. A group compared that way does not leave its
function, but it is placed only in the frame (the third placement), never in registers, where it would have no
address: its room is an address no other object has while it lives, and the group holds one object at a time
there, so the comparison answers what it would on the heap. A loop that makes an object each pass and compares it
with one made before the loop made one object per pass before (`compared_object_in_the_frame`: 1022 allocations
for 1000 passes before, 20 after, the one less a written text in the frame). An ordering comparison of an address still makes the object leave.

### A row's count is followed while compiling

What a class lets go when it is freed is read from its compiled `_free_` function, whether that releases each
attribute with a call or with the release written in place (a test for null, the count taken down by one and the
object's own `_free_` where it reaches zero), so a row of a `type` holding objects is placed in registers like any
other. Where the count of an object placed in registers is known (one when it is made, one more at each retain, one
less at each release, followed along every path), a retain and a release write the new count and nothing else, and
the release that brings it to zero lets go of the row's attributes in place, with no test.

### What a call keeps nothing of

A call keeps nothing of its argument at a position when, in the called function, the parameter and every copy of it
are only read through, written through, copied from or compared, or passed on to a call that keeps nothing of it
in its turn: never stored, answered, retained or released. An
object passed only to such calls can still live in the frame (the third placement above), since nothing can hold
its address after the call returns. A call that stores an address made from its parameter (the parameter plus an
offset) into the parameter itself keeps nothing of it either: that is how a `Buffer` points at the room inside it,
and the address lives exactly as long as the object.

## A buffer that never leaves its function lives in the frame

A `Buffer` that a function makes and that never leaves it (a local list's storage, a variadic list's, a list made
with `List()` and filled by appends) is room in the function's frame instead of a heap block: the room is cleared
where the buffer is made, and the buffer is marked as living inside another value, the mark a buffer inside a
`String` carries. Its count is kept as before, and the release that brings it to zero runs the buffer's own free
function, which lets go of its bytes when they grew out of the room inside it and, seeing the mark, leaves the
buffer itself alone. A buffer whose bytes fit in the room inside it (48 bytes) therefore costs no allocation at all.

**When it applies:** to a buffer that never leaves its function by the rules of [objects that never leave their
function](#objects-that-never-leave-their-function-live-in-registers-or-the-frame), made at most one at a time in a
loop or outside every loop, of at most 4096 bytes, in a function that never touches the mark itself, and only when
texts are held whole (the buffer's free function reads the mark). The object that held it is often placed first
(the list in registers), so the placement runs a second time right after the first cleaning, when the buffer is
handed only to its own functions and released.

**When it does not apply:** a buffer stored in an object that stays on the heap, answered, or passed to a call
that keeps it.

**What a program can observe:** fewer allocations under `--debug-memory`, and the time.

```spite
func largest(...values: List<Integer>): Integer {
    var biggest = 0
    var index = 0
    while index < values.count() {
        if values[index] > biggest {
            biggest = values[index]
        }
        index = index + 1
    }
    return biggest
}
```

Inlined into `var biggest = largest(round % 10, round % 7, round % 13, round % 3)`, the list is registers and its
buffer is room in the caller's frame: the four items fit inside it, so the call allocates nothing.

## A buffer starts with the room it is proven to use

`Buffer(size)` is a starting size, a suggestion and never a promise (D1757): where the compiler proves that fewer
bytes are ever used, the buffer starts with those, and it never starts one larger than asked.

**When it applies:** to a local made by `Buffer(n)` with `n` a number, declared once and outside every loop, never
assigned again, whose every read is a call of its own on it: appends of one number (`append`, `append_integer_little_endian`
and the like, each adding as many bytes as the number's class holds, read from its `set_this`), made outside every
loop, and functions that read or write only bytes already appended (`count`, `get_at`, `set_at`, the `read_` and
`write_` functions, `truncate`, `clear`, `copy`). The bytes appended in all are its start, when they are fewer than
`n`. A start that fits the room inside the buffer (48 bytes) then needs no block at all
([a buffer that never leaves its function lives in the frame](#a-buffer-that-never-leaves-its-function-lives-in-the-frame)).

**When it does not apply:** a buffer passed, stored, answered or handed to a foreign call, appended to in a loop,
given a run of bytes (`append_buffer`) or written past its count (`take_written`).

**What a program can observe:** fewer allocations under `--debug-memory` (`tests/trimmed_buffer`), and the time.

## A buffer grows where its count does

How a `Buffer`, a `List` and a `String` make room is the compiler's, never code the library or a program can name
(D1735). The library says only what the bytes are: `Buffer(size)` sets `_capacity`, the room it was given; an append
raises `item_count` and writes the bytes below it; a list writes its new item at `_length`. The compiler writes the
rest in `high_intermediary_representation/building/room_forms.spite`:

- setting a buffer's `_capacity` first makes that much room, through `_resize_room`, an intrinsic the compiler
  declares on `Buffer` itself;
- raising a buffer's `item_count` first calls `Buffer._reserve(count)`, and writing a list's item at its `_length`
  first calls `List._reserve(_length + 1)`, functions the compiler writes: when the room is short it grows to twice
  what it held, or to what is wanted when that is more (a list to at least four items), so a run of appends copies
  each byte a constant number of times;
- a join in one piece grows its text once for all its pieces through `String._make_room_for`, which it writes the
  same way.

The functions are placed at the attribute they serve, so a crash inside one names that line, and they are
[tested in place](#a-call-that-returns-at-once-on-a-test-is-tested-in-place) and inlined like the library's own.

```spite
func squares(count: Integer): List<Integer> {
    var made = List<Integer>()
    var index = 0
    while index < count {
        made.append(index * index)
        index = index + 1
    }
    return made
}
```

**When it applies:** every count a buffer raises and every write at a list's end. Setting a count or a capacity to
a written `0` makes no room. **What a program can observe:** nothing but the time and the room, which is at most
twice the bytes held.

## An empty list holds no room of its own

A list's items live in a `Buffer` the list holds (`var _buffer = Buffer(0)`), and a `Buffer` is 88 bytes: its header,
its counts and 48 bytes of room for short contents. Most lists a program makes are never given an item (an empty
list of parameters, of joins, of notes kept in case): in the compiler's own `--check` 6.9 of its 7.7 million live
lists were empty at the peak, and their buffers were 0.66 of its 2.3 GB of objects. Every list made with `List()`
(a local, an attribute's default, an item appended, an argument, an answer) starts with one shared empty `Buffer` in
the program's data instead of a block of its own, and the first time it grows (`List._reserve`, which [the compiler
writes](#a-buffer-grows-where-its-count-does)) it makes its own `Buffer` and grows that, so a list that never holds
an item costs only the list.

**When it applies:** to a `List` made with no arguments, whose items are not [held in one array per
attribute](#a-lists-objects-sit-in-one-array-per-attribute) (those grow through their own room code), in every
build except one for hot reload. The making is lowered without the list's defaults (its numbers start at 0) and
stores the shared `Buffer`'s address, a `Buffer` written into the data with a count no release brings to zero
(`low_intermediary_representation/lowering/values.spite`). A list with another slot (an observer someone subscribes
to) is made with its defaults, and the defaults store the shared address in place of `Buffer(0)`
(`lowering/statements.spite`), so it shares the room too. Before it grows, `_reserve` calls
`_resize_the_shared_room()` (`high_intermediary_representation/building/room_forms.spite`), an intrinsic the lowering
writes as a comparison of `_buffer` with that address and, only when they are the same, a new `Buffer` stored in its
place with nothing let go (`lowering/intrinsics.spite`). Nothing ever writes into the shared `Buffer`: every write
of an item comes after `_reserve`.

Three passes know the shared address, so a list that starts with it is optimised as one with a `Buffer` of its own:

- **The frame.** The `Buffer` `_reserve` makes at a list's first item [lives in the
  frame](#a-buffer-that-never-leaves-its-function-lives-in-the-frame) when the list never leaves its function, like
  the one a list's defaults made before. A register given the shared address does not make the buffers it is joined
  with leave the function (it holds no object of theirs, and a buffer in the frame is still let go by its own
  release, which takes the shared one's count down as before), and a copy of a register that holds the shared
  address on every path into it (followed through the blocks: the address hoisted out of a loop for the comparison)
  joins no group, so that copy does not keep a buffer of the loop alive when the next one is made
  (`proofs/objects_in_the_frame/study.spite`). Only a group of buffers may hold the shared address; any other group
  that does stays on the heap.
- **The evaluation while compiling.** The shared address is a constant to it, like a text literal: a function that
  makes a list and asks `_reserve` still runs while compiling (`var shown: String? = ratio` is a text in the data
  again, `tests/text_cast_to_optional_text_is_released` 30 allocations to 14). It reads the shared `Buffer`'s count
  as the count it starts with, and lets a retain or release of it pass, since no release brings it to zero and
  nothing else reads it (`low_optimization_passes/machine.spite`).
- **Inlining.** Taking the shared address does not count as taking an address (the rule that keeps a singleton's
  making out of line), so an attribute's default that makes a list is still copied into its caller and the object
  holding the list can live in registers.

**What a program can observe:** one allocation less under `--debug-memory` for every list that never holds an item
(`tests/empty_lists_share_their_room`, `tests/local_lists_share_their_room`), and the memory; a list that grows
makes its own `Buffer` at its first item instead of when it is made, and in the frame when the list never leaves its
function (`tests/buffers_in_the_frame`, `tests/a_held_list_grows_in_the_frame`).

## A list's objects sit inside its storage

A `List` of a class of the program whose objects are only ever put into it fresh and read back from it holds the
objects themselves, one after another in its storage, instead of a pointer to each: `append` copies the new
object's bytes into the next slot, `list[index]` is the slot's address, and the objects of the list sit together in
memory, so a walk over them reads memory in order and loads no pointer. The slot keeps the object's header, with a
count no release can bring to zero, so the code that reads an item is the code that reads any object of the class.

**When it applies:** the whole program is read while compiling, and a list class is held this way when all of these
hold:

- its element is a class of the program, not a singleton, with no `drop()`, held by no back reference, whose
  attributes are all numbers, `Boolean`s or enums, or objects it holds inside it (see [an object only its holder
  holds lives inside it](#an-object-only-its-holder-holds-lives-inside-it)) when the list's objects can then sit in
  one array per attribute (below);
- every function of the list that the program can reach is its making, `count()`, `is_empty()`, `append`,
  `get_at` (and what `append` calls to grow), a `sum_`, `count_`, `any_` or `all_` template, or a chain of
  templates fused into one loop (`items.map_owners().sum_age()`) that reads its items only for their attributes;
- every `append` is given a local made with the class's constructor and read nowhere else
  (`var point = Point(x, y)` then `points.append(point)`), or an object a literal makes in place;
- every `list[index]` is tested (`if`, `crash`), read for an attribute or a call of the class, or kept in a local
  that is only read for attributes, written for attributes or called on, and after which nothing in its block may
  grow or write the list (the rule of [a name holding an item](#a-name-holding-an-item-or-an-attribute-is-not-counted));
- no function of the element class lets `this` go anywhere but its own attributes and its own functions;
- the list is never turned into a shape, a union or a function value, and no function of the list or the class is
  taken as a value.

**What a program can observe:** only time and memory. A local made by a constructor and appended by the very next
statement is made in the list's next slot (the list grows first, then the defaults and the constructor run on the
slot, then the count grows by one), when neither the constructor nor the defaults can write the list's items or
change which list the receiver is; any other object appended is made, copied into its slot and let go of, so
`--debug-memory` counts it. The list's storage is larger by the objects it now holds.

```spite
func sum_points(): Long {
    var total: Long = 0
    var position = 0
    while position < points.count() {
        var point = points[position]
        total = total + point.across + point.down
        position = position + 1
    }
    return total
}
```

With every `Point` made as `var point = Point(index % 1000, index % 30)` and then appended, `points[position]` is an address in
the list's storage (`objects_of_one_class_sit_together`: 64 ms before, 39 ms after; `report_over_records`: 517 ms
before, 433 ms after).

**Not built:** one array per attribute (the layout the attributes a walk reads would want), an element holding
text or objects, an object appended that is read again after, and the list's other functions.

It is decided by the high pass `high_optimization_passes/inline_items`, which records each stride in the layout.

## A list's objects sit in one array per attribute

A list whose objects [sit inside its storage](#a-lists-objects-sit-inside-its-storage) goes one step further when
nothing ever needs one of its items whole: its storage holds one array per attribute, the widest first, each as
long as the list's room, and no header at all. `points[position].down` is a load from the `down` array at
`position`, so a loop that reads one attribute reads only that array, four bytes an item for an `Integer` where the
whole object took twenty-four. `append` copies each attribute of the object into its array, and growing the list
moves each array to its place in the larger room.

**When it applies:** to such a list whose element's attributes are all whole numbers held in their own slots, whose
items are only read and written for attributes (never the receiver of a function of the class, and never summed or
counted through a function member such as `sum_fingerprint`). The list's `get_at` as a function is never called
then; if it were, it would stop the program saying the item cannot be handed out whole.

An object an item holds inside it is laid out the same way, one array per number it holds: an `Item` holding its
`Owner` inside it has a `price` array and an `owner.age` array, `items[index].owner.age` is a load from the second,
and a name given `item.owner` stands for that item's place in those arrays. A list of such items is held this way
only in one array per attribute, never whole in its storage: whole, the items are larger than the pointers they
replace, and a list filled once and read once spends more on growing that storage than it saves
(`defaults_the_constructor_replaces_are_never_made`: 6.6 ms as pointers, 14.6 ms whole in the storage, 4.4 ms in
one array per attribute).

**What a program can observe:** only time and memory.

```spite
func sum_points(): Long {
    var total: Long = 0
    var position = 0
    while position < points.count() {
        var point = points[position]
        if point.down >= round {
            total = total + point.across + point.down
        }
        position = position + 1
    }
    return total
}
```

`point` is the position, and `point.down` and `point.across` are reads of two arrays.

It is decided by the high pass `high_optimization_passes/inline_items`, which records each such list in the layout.

## A list used as a set keeps a hash index

A `List` of texts or whole numbers that the program only appends to, searches and reads keeps a hash index beside
its items, so `contains` and `index_of` take the same time however long the list is. The list is the same list: its
items stay in their order, `list[index]`, `count()` and `each` read them as before, and the index only answers where
an item first sits.

**When it applies:** to every list the proof [a list used only as a set](PROOFS.md#a-list-used-only-as-a-set) finds.
Lists that can meet (through names, parameters, answers, attributes, and the items of other lists and dictionaries)
are one family, and a family is indexed when it is searched (`contains`, `index_of`, or the loop below) and:

- nothing writes its lists but `append` and `truncate`: no `list[index] = `, `insert`, `prepend`, `remove_at`,
  `remove_last`, `remove_first`, `clear`, `reverse`, `swap`, template or function the proof does not know (comparing
  two lists with `==` only reads them, so a class's given `equals` comparing a list it holds keeps it a set);
- none of its lists goes where the compiler cannot follow it: to a foreign function, a function value or a call
  through a `type` some class fills with something other than a function the program builds, into a union or a
  shape, or as the receiver of a function taken as a value (a call through a `type` every filler answers with a
  function of its own is followed into each of them, like a plain call);
- its items are `String`s or whole numbers (a decimal's `NaN` is not equal to itself, so a list of decimals is never
  hashed);
- no code that may run at once with other code searches it or appends to it: a band of a banded loop, a call of
  overlapped work, a frame loop's started call, what their starter does until the join, and everything those
  reach. An indexed search writes the list (its count of items read, and the index it builds), so bands searching
  one shared list would build it at the same time; such a family keeps its `contains` as written, a read. A search
  or an `append` in a band of a loop over a list's positions, on a list the band's pass made itself, does not
  count: no other thread reaches that list, so its index is the band's own. A function called through a parameter is reached from such code only when a call run at once hands it, so
  `list.each(f)` in a band does not bring in every function handed to `each` elsewhere;
- the build is not inspectable.

Reading in order does not stop it, since the items stay where they were, and an `append` with no `contains` before it
does not either: the index keeps the first place of an item appended twice. A copy, a filtered list or a deep copy is
a new list outside the family.

**What runs instead:** the list holds two more slots: its index, empty at first, and how many items its searches have
read. Without an index, `append` appends and `contains` reads every item, as written, adding the list's count to
what its searches have read. Once a list of at least 16 items has been searched for 16 times as many items as it
holds, the search indexes the items the list holds, and from then on each `append` places its item in the index
(when it is not there yet) and `contains` and `index_of` ask the index. A `truncate` that shortens the list drops
its index and what its searches have read, and truncates (`truncate$set`): the next searches read the items as
written and index them again once they have paid for it, so a list put back to an earlier count (the compiler's own
queue of functions to build, when a build is taken back) keeps answering at once (D4271). Building the index costs about what 16
searches of the list did, so a list searched rarely (made and dropped after a few searches, as the common
subexpressions make theirs) never pays for one, and a list searched often pays once. A list that came from
elsewhere (a copy, a reader) starts with no index, like a new one.

A search with no index yet costs what the plain search costs, plus a few counts. `contains$set`, `index_of$set` and
the test of whether the index is paid for (`_index_paid_for$set`) carry the place of the list function they stand
for, so they are [inlined](#small-functions-are-inlined) like a function written in the program, and so is the
plain search inside them: where the search is written there is a test of the index, the count and the items read so
far, then the plain scan, with no call. Only building the index (`_index_built$set`) and asking it stay calls. The
items of a list literal are appended with the plain `append`, since a list just made has no index and only a search
builds one: a run of `append`s of texts or whole numbers right after the list is made, before anything else reads
it.

**What a program can observe:** only time and memory: the index is a `Dictionary` the list holds and lets go with
it, made once the searches have paid for it, and `--debug-memory` counts it.

```spite
func mark(slot: String) {
    var entry = "{current_key}|{slot}"
    if not written.contains(entry) {
        written.append(entry)
    }
}
```

`written` is only appended to, searched and passed to functions that search it, so each `contains` is a lookup
(the compiler's own `Facts`, `AttributeUses` and common subexpressions).

**Not built:** a list some other write reaches keeps searching item by item, and so does a list of objects or of
decimals. So does a list whose `append` or `count`, or whose `Dictionary<Item, Integer>`'s `contains`, `get_at` or
`set_at`, a pass already dropped as unreached; and when the program does not already call the writers among them
(`append` of the list and of `List<Integer>`, the dictionary's `set_at`), so they would be built for the index, a list whose program has a number of the list, of `List<Integer>`, of the
`Dictionary<Item, Integer>` or of `Buffer` that the range proof reads as its default because nothing wrote it: those
functions could write it after the proof.

It is proven by `proofs/set_lists` and made by the high pass `high_optimization_passes/indexed_lists`, which writes
`contains$set`, `index_of$set`, `append$set`, `_index_paid_for$set` and `_index_built$set` for each indexed list
class; they are in the function map. `tests/small_set_searched_in_a_loop` searches a 22-item set made from a literal
three million times and checks it takes no longer than the same search of a list that is not a set.

### A search loop over such a list is one lookup

A loop that walks such a list from its first item and answers the place of the first item equal to a name is the
list's `index_of`:

```spite
func flowing_index(key: String): Integer {
    var index = 0
    while index < flowing_keys.count() {
        var known = flowing_keys[index]
        if known == key {
            return index
        }
        index = index + 1
    }
    return -1
}
```

The loop is one lookup in the index, and `index` holds the count after it, as the loop leaves it. It applies when
the counter is set to 0 by the statement right before the loop, the loop's body is exactly the read, the test (either
way round, of the item and a name the loop does not change) answering the counter, and the step by one, and the list
is a name or an attribute of `this`.

## A list used as a queue keeps where it starts

A `List` the program only appends to, takes from the front, counts and peeks at keeps the place of its first item
in a slot of its own, so `remove_first` takes the same time however long the list is. A queue drained in a loop is
the plain form, and it costs what walking the list by an index would:

```spite
func drained(): Integer {
    var waiting = List<Job>()
    waiting.append(Job(1))
    var total = 0
    while not waiting.is_empty() {
        var next = waiting.remove_first()
        crash next
        total = total + next.size
        if next.size < 1000 {
            var bigger = Job(next.size * 2)
            waiting.append(bigger)
        }
    }
    return total
}
```

**When it applies:** to every list the proof [a list used only as a queue](PROOFS.md#a-list-used-only-as-a-queue)
finds: its lists are called only through `append`, `count`, `is_empty`, `remove_first`, `first`, `get_at` and
`clear`, they go nowhere the compiler cannot follow, no list or dictionary holds them as items, and no code run at
once takes from them; and when the list's `_move_values` and `_shrink_to` are already built (they are, since the
plain `remove_first` calls them through `remove_at`). The build is not inspectable.

**What runs instead:** the list holds one more slot, where its first item sits, 0 at first. The items before it
are already let go (their slots hold nothing, so freeing the list, which lets go of every slot, lets go of each
item once). `remove_first$queue` reads the item at the start, lets go of its slot and moves the start on by one,
with no item moved; once the start reaches the end, the list is emptied in place and starts again from its first
slot, and once at least 32 items and at least half of the slots are behind the start, the items still held are
moved to the front, once, so a queue that never empties holds at most twice its items. `count$queue`,
`is_empty$queue`, `first$queue` and `get_at$queue` count and read from the start, and `clear$queue` empties the
list and sets the start back to 0. `append` is the plain one: it writes after the last item, as before. Each
function carries the place of the list function it stands for, so it is
[inlined](#small-functions-are-inlined) where a written one would be.

**What a program can observe:** only time and memory. The list tells no change to an observer: nothing subscribes
to a queue, since `subscribe` is a call the proof does not know.

**Not yet:** the compiler's own `context.waiting` (the builder's waiting functions) is not found a queue in the
compiler's build, most likely because the builder is reached from code run at once; the builder still walks it by an
index ([the waiting functions are built in the order they were asked for](ARCHITECTURE.md#the-waiting-functions-are-built-in-the-order-they-were-asked-for)), until the proof keeps it (spite_compiler#828).

**Not built:** a list some other call reaches (`each`, `contains`, `list[index] = `, `insert`, `remove_last`, a
copy, a `join`, a walk) keeps moving its items on each `remove_first`.

It is proven by `proofs/set_lists` and made by the high pass `high_optimization_passes/queued_lists`, which writes
`count$queue`, `is_empty$queue`, `first$queue`, `get_at$queue`, `remove_first$queue` and `clear$queue` for each
queued list class; they are in the function map. `tests/a_list_used_as_a_queue_takes_from_its_front` drains a
queue of a million numbers in at most three times what ten queues of a hundred thousand take (plus 40 ms), where
the plain list took 85 seconds for the long one, and checks that a list read by `each` or held in another list
answers as before.

## A local list of known size lives in the frame

A list literal kept in a local (`var weights = [4, 3, 2, 1]`) that the function only counts and reads by index is
never made: its items are written into room in the function's frame (`FrameRoom`), its `count()` is the number of
items written, and `list[index]` tests the index against that number and loads the item from the room. No list, no
buffer and no count is allocated, so nothing is freed either.

**When it applies:** to a literal of numbers (any `Integer`, `Long`, `Byte`, `Float`, `Double`... list that is
not nullable), of at most 4096 bytes, kept in a local that is never assigned again, and whose every use in the function is
`count()`, `list[index]` (read, tested with `crash`, `fallback` or `if`), or the literal itself. A list passed to a
call, answered, kept in an attribute, appended to, read by any other function of `List`, or held by a function
that waits is made as before, and so is a list whose name the function declares more than once (in two blocks,
say). A list of objects or texts is made as before. The proof is `proofs/lists_in_the_frame`
([local and variadic lists in the frame](PROOFS.md#local-and-variadic-lists-in-the-frame)), which records the count
on the list's declaration for the lowering.

**What a program can observe:** fewer allocations under `--debug-memory`. An index outside the list still stops
the program with the same report.

```spite
func largest_remainder(round: Integer): Integer {
    var remainders = [round % 10, round % 7, round % 13, round % 3]
    var weights = [4, 3, 2, 1]
    var biggest = 0
    var index = 0
    while index < remainders.count() {
        crash weights[index]
        var weighted = remainders[index] * weights[index]
        if weighted > biggest {
            biggest = weighted
        }
        index = index + 1
    }
    return biggest
}
```

Both lists live in the frame: four stores each, a count of 4 and loads at fixed offsets
(`a_local_list_of_known_size_lives_in_the_frame`: 695 ms before, 98 ms after).

## A list made only to be walked is never made

A list literal of at most 8 items (`[face]`), held by at most one more name and handed straight to a call, is never
made when the callee only walks it: every statement of the callee's body is `items.each(walker)`, with `walker` a
function of the callee's own class taking one item. The call becomes a call of the callee's copy for that many items
(`add_all$walked1_0`), which takes
each item as a parameter and calls each walker with each item, in order. No list, no buffer and no appends are made,
and the callee, `each` and `append` go when nothing else calls them
([PROOFS.md](PROOFS.md#a-list-its-callee-only-walks-is-never-made)).

```spite
func show(face: Face) {
    var shown = [face]
    skeleton.add_all(shown)
}
```

`add_all` is `items.each(add)`: the call is `add_all$walked1_0(skeleton, face)`, whose body is `add(face)`, the code
the hand-written `skeleton.add(face)` made.

**When it applies:** to a list made in the function with `List()` or a literal, filled by `append`s of plain values
(names, `this`, attributes of them, literals, and their conversions) right where it is made, read by nothing else in
the function, and passed as an argument of a call statement whose receiver and other arguments are plain too, to a
function of a class that is not a singleton, answering nothing, whose body is only walks of that parameter. A callee
that also counts, indexes, keeps or hands on the list, a walker that is a function value it was given, or more items
keep the list. A build that can be inspected or reloaded (`--repl`, `--development`, `--hot-reload`) keeps every call
as written.

**What a program can observe:** fewer allocations under `--debug-memory`, and the copy, named
`<function>$walked<items>_<position>`, in the executable's function map. A crash report names the callee, as before
(`tests/walked_lists`).

## Maths left on constants after lowering is worked out too

An arithmetic instruction or a comparison whose two operands are constants (a register written once, by a
constant) becomes a constant; a branch on a constant becomes a jump; a block nothing reaches is emptied.

It applies to `+`, `-` (operands below 2^62), `*` (below 2^31), `/` and `%` (by a divisor that is neither 0 nor
-1), and the bit operations, signed and unsigned, when the exact answer fits the instruction's width. When it does
not fit, the instruction is kept, so the program still halts at run time with the same report.

A retain or a release of a register known to hold nothing (the 0 an attribute of a fresh object reads) is removed.

## Walks over classes, values and members are unrolled while compiling

A walk whose list is known while compiling is no loop in the program: the compiler writes one call per element.
`Folder.nested_classes.each(walker)`, with `walker` taking a `Spite.Class`, makes one copy of `walker` for each class
nested in the folder's class, in which the parameter is that class (`Runner<system>()`, `system.has_function(...)`,
`system.name` are all constants); `Enum.values.each(walker)` calls `walker` once per value, with the value as a
constant; and a template's plural (`fill_attributes(row)`, `run_phases_each()`) is one call of the template's copy
for each member it ranges over. `$type.values`, where the generic is bound to an enum, is a constant list of its
values. Nothing of a walk is left at run time: no reflection object is made, no list of classes or values is
kept, and a walker nobody walks is not compiled.

```spite
func Schedule() {
    System.nested_classes.each(add_system)
}

func add_system(system: Spite.Class) {
    var runner = Runner<system>()
    runners.append(runner)
}
```

It applies when the folder's class or the enum is named directly (or `$type` bound to an enum) and the walker is a
function of the same class taking one parameter. A list of classes or values reached at run time
(`thing.class.outer_class.nested_classes`) is walked as an ordinary list of reflection objects. What a user can observe:
the order of the calls is the order of the folder's files and of the enum's values, the same as the walk at run
time would take.

### A walk over a known function or argument list

`each` over `C.functions` (written directly, or through a local made from `C.functions` or
`C.functions.filter(test)` that nothing assigns again), or over the `arguments` of a function that is itself known
this way, is unrolled when its walker needs the item known: it passes the item to a function whose answer is typed
by it (`made(argument): argument.class`), or walks the item's arguments with such a walker. The compiler writes one
copy of the walker for each function of `C`, in the order `C.functions` lists them, or for each argument, and calls
it with the item the list holds at run time when that item has the name the copy was made for; the item's name is
compared once per item, and a list that holds an item the compiler did not list stops the program naming the walk.
Inside a copy, a call that hands the item to a function typed by it is compiled once for that argument, as a walk
over attributes is.

```spite
func ReflectionWalks() {
    var walked = Runner.functions.filter(walks_each)
    walked.each(run)
}

func run(function: Spite.Function) {
    function.arguments.each(describe_taken)
}

func describe_taken(argument: Spite.Argument) {
    var fresh = made(argument)
}

func made(argument: Spite.Argument): argument.class {
    return argument.class()
}
```

What a user can observe: the filter's test still runs at run time, once per function, and the reflection objects
are made as they would be; a walker that needs nothing known walks the list as an ordinary loop.

## Calls on constants are run while compiling

A call whose arguments are all known while compiling, and whose function touches nothing but its own memory, is run
by the compiler, and the call is replaced by its answer: a number becomes a constant, and an object (a `String`,
a list, any graph of objects the call made) becomes the instructions that allocate it and write its bytes, so the
program gets exactly the object the call would have made, without running the call. A maths function of the C
library on known operands (`0.5.cosine()`, see [the maths functions are one call into the C
library](#the-maths-functions-are-one-call-into-the-c-library)) is answered the same way, and so is every
instruction left with known operands: a decimal operation, a conversion, a read of a text's bytes or of an object
made in the same block.

```spite
func label(count: Integer): String {
    var plural = "cactus".pluralize()
    return "{count} {plural}"
}

func turn(point: Point) {
    var turned_across = point.across * 0.5.cosine() - point.down * 0.5.sine()
    point.across = turned_across
}
```

`"cactus".pluralize()` is the text `cacti` made in three allocations, with none of the inflection tables built or
searched; `0.5.cosine()` and `0.5.sine()` are the constants whose bits are `0x3f60a940` and `0x3ef57744`.
Measured on `a_word_inflected_while_compiling`, which calls `label` a million times: 4.3 s while the inflection ran
every time, 67 ms with it answered while compiling.

How it works (`low_optimization_passes/compile_time_evaluation`): the pass runs twice, once before inlining (so a
call like `"cactus".pluralize()` is answered while it is still one call, before its body is spread into the
caller) and once after it (for the calls inlining leaves with known arguments); before the first run each function's
constants are folded and its jumps threaded. Each block is followed from its start with a model of memory in which
only the objects the block itself allocates exist, and the model carries on into the next block when that block is
entered only from this one: through a jump, or through a branch whose condition the model knows, which is then
written as a jump (so a text literal, whose room is chosen by a branch on its length, is known whole). A register is known when it holds a
constant (a register written once, by a constant, anywhere in the function) or what a known instruction computed;
an object stays known as long as everything that touches it is known. A call whose arguments are all known runs in
the compiler's interpreter of the low representation (`machine.spite`), instruction by instruction, with the
machine's own semantics: the same wrapping and the same checks for whole numbers, the same IEEE operations for
decimals, the C library's own functions for the maths, every allocation zeroed as `HeapAlloc` zeroes it, and a
copy of bytes from a constant text or from another known object (pointers it copies stay pointers when they sit
on whole words). Then:

- when the call changed none of the objects that existed before it, its answer replaces it, and the objects it
  made are written out as allocations and stores (a pointer to another of them becomes its register, a pointer to
  a text the address of that text);
- when it changed objects the block made, and nothing else, the call stays, and the block goes on knowing what the
  call left in them, so `"cactus"` built by its `_append_code` calls is known when `pluralize` is called on it.

A third evaluation, after these two, follows each function over all its paths and through its loops (see [what a
function knows is followed through all its paths](#what-a-function-knows-is-followed-through-all-its-paths)), so a
call whose arguments become known only across blocks is run there.

When it does not apply: the call, or anything it calls, reads or writes a singleton or any memory the block did
not make, calls the system or another library (anything but the maths functions), takes a frame's address, starts
or joins a thread, waits, would halt (an arithmetic check, a `crash`, a division by zero, a call of a crash's
cold report), answers not-a-number,
runs past two million instructions (twenty million for each of the two runs), or leaves an object it made held by
nothing; and an object the block made stops being known as soon as it is passed to something that is not run, so
nothing an unknown function could have written is ever read. The call is then left as it was. A call that failed
once on the same numbers is not tried again. A function is not ruled out ahead of time for what only its paths
that halt or let go of an object could do (a cold crash report, `_release` and the free functions, which may close
a handle): those are refused when a run reaches them, not because the function could reach them.

What a user can observe: the time, and fewer allocations under `--debug-memory` (a folded call's own work
allocates nothing; the objects of its answer are still allocated where it was). A program whose maths is folded
gets the maths library of the machine that compiles it, which is the one it runs on when both are the same
Windows; `sqrt`, `floor`, `ceil`, `trunc`, `round` are exact everywhere, so only the transcendental functions can
differ, by their last bit, between two versions of the C library.

## What a function knows is followed through all its paths

After inlining, every function is evaluated once more, over all its paths at once: the compiler walks its blocks
until what it knows at the start of each block stops changing, and what it knows is the value of every register
it can tell and the contents of every object it can tell. A register is known as a number, as a pointer to a
known object at a known offset, as "a pointer into that object, at an offset only the run knows", or not at all.
An object is known from the moment it is allocated with a known size, or made by a call the compiler runs (see
[calls on constants are run while compiling](#calls-on-constants-are-run-while-compiling)), and each of its words
is known as a value, as "a number only the run knows", as "a pointer into that object", or not at all. Where two
paths meet, what both know alike is kept and the rest is forgotten word by word; a loop is followed until its
start knows nothing new. So a list filled before a loop is still known inside it, as long as nothing in the loop
can write it, and every instruction left with known operands becomes its answer: a read from a known object is
the number it holds, a test on known values is a jump, and a call on known values is run as before.

```spite
var steps = List<Step>()

func Checkout() {
    steps.append('discount')
    steps.append('tax')
    steps.append('discount')
}

func price(amount: Integer): Integer {
    var total = amount
    var index = 0
    while index < steps.count() {
        if steps[index] == 'discount' {
            total = total - total / 10
        }
        if steps[index] == 'tax' {
            total = total + total / 5
        }
        index = index + 1
    }
    return total
}
```

A loop that makes a `Checkout()` and calls `price` ten million times reads, after inlining, the count of a list it
made itself and three of its items: all known, so with the loop unrolled (next section) `price` is the three
steps written out, `total - total / 10`, `total + total / 5`, `total - total / 10`, each a multiplication by a
constant ([dividing by a constant is a multiplication](#dividing-by-a-constant-is-a-multiplication)).
Measured on `a_table_filled_once_is_read_as_constants`: 90 ms before, 27 ms after; on
`an_argument_its_caller_holds_is_passed_without_counting`, whose header list is made in the thread's function and
whose rows list is written in its loop, 25 ms before, 8 ms after.

What can change a known object is followed exactly: a store at a known place writes that word (a value only the
run knows makes it "a number only the run knows", or "a pointer into" its object); a store through a pointer
into an object at an unknown offset forgets every word of that object, keeping "a pointer into it" for the words
that pointed into it; a count taken or let go changes only the count. Anything that could reach a known object
without the compiler seeing which, so that its words could be written behind its back, makes the function forget
every object it knows from there on: a known object passed to a thread or an atomic operation, its pointer stored
into memory that is not a known object, a store or a count through a pointer that may point at a known object, and
bytes copied out of a known object that hold pointers. A known object passed to a call that is not run is the one
exception, below. A path that halts forgets nothing for the others.

### An unknown call forgets only what its arguments reach

A call the evaluation does not run can write the known objects it is handed and every object their words point
to, and keep them, so those are forgotten from there on, for good. Nothing else can reach a known object: one that
was ever stored where the compiler cannot see, or handed to a thread, made the function forget everything then. So
the other known objects keep what is known of them across the call. An argument that may point at a known object
without saying which, or a known object one of whose words may point at one without saying which, still forgets
every object. This is what lets the copy of a walk that fills a list keep its closure known: `list.map(shown)`
appends each answer to the list it makes, a call the evaluation does not run, and before, that append forgot the
closure too, so the call through it stayed a call through a pointer and no copy was kept
([a call given a known closure gets its own copy of the callee](#a-call-given-a-known-closure-gets-its-own-copy-of-the-callee),
spite_compiler#813).

When it does not apply: a function that waits; one of more than 20 000 instructions, or whose registers times
blocks pass 600 000; and a function whose walk passes 20 000 instructions plus 40 for each of its own is left as
it was. A call is run on at most 100 000 instructions, with 300 000 for each function and 20 000 000 for the
program; past them it is left as written. Nothing is guessed: what is not known is left as the program wrote it.

How it works (`low_optimization_passes/compile_time_evaluation/known/`): `flow.spite` walks the blocks in reverse
postorder, sweeping until nothing changes; a register written once in the function keeps one value for the whole
function (its reads are walked again when it changes), and only registers written more than once, and those an
allocation or a call writes, are kept per block (`registers.spite`); `state.spite` holds a block's registers and
its objects, sharing each object's words with the states it was copied from until one of them writes it. The
lowered program's interpreter (`machine.spite`) computes every instruction with the machine's own semantics.

What a user can observe: the time; nothing else, since only instructions whose answer is known while compiling,
and that could not halt, are replaced.

## Short loops on known counts are unrolled

A loop that is not nested around another loop, and whose number of passes the evaluation can count from what it
knows at the loop's start, is written out as that many copies of its body when it runs at most 16 passes and the
copies hold at most 1024 instructions. Each copy then knows the counter's value, so the reads and the tests on it
fold: a walk over a list of three known items becomes three straight pieces of code, each with its item known.
The count is found by following the loop pass by pass from its start; a pass must decide at least one of the
loop's exits from known values, so a loop whose end only the run knows stops being counted at its first pass. A
loop that ends early on a value only the run knows (`while all and index < headers.count()`) is still unrolled:
each copy keeps that test.

```spite
func match_into(entity: Integer, found: List<Integer>): Boolean {
    var index = 0
    var all = true
    while all and index < headers.count() {
        crash headers[index]
        var place = entity % headers[index]
        found[index] = place
        all = place >= 0
        index = index + 1
    }
    return all
}
```

With `headers` known to be `[1, 2, 3]`, the loop is three copies: `entity % 1` is 0, `entity % 2` and `entity % 3`
are divisions by constants, and every bound check is gone.

The unrolled function is evaluated again, and the copies are kept only when that evaluation proves the original
loop is never reached any more; otherwise the loop is left as written. After a loop is unrolled the loops around
it are counted again, up to 8 unrollings in a function.

What a user can observe: the time, and a larger executable where a loop was written out.

## A call given a known closure gets its own copy of the callee

A call that passes a closure the caller knows (an object it made holding the address of a function) to a
function that calls it is given its own copy of that function, evaluated knowing the closure: the closure's
function is called directly, and the copy is inlined into like any function, so the function given to `each`,
`count` or any walk runs inside the walk with no call through a pointer. The copy is kept only when knowing the
argument let the evaluation make a call direct, decide a test or read a known value; at most 64 copies are made
in a program, each of a function of at most 4 000 instructions, and a chain of copies ends where it would copy a
function it already copied on its way (#601).

```spite
func turn_all(points: List<Point>) {
    var round = 0
    while round < 200 {
        points.each(turn)
        round = round + 1
    }
}
```

`points.each(turn)` calls a copy of `List_of_Point.each` in which `turn` is inlined. Measured on
`maths_on_constants_is_worked_out_while_compiling`: 60 ms before, 21 ms after; on `a_binary_schema_is_a_constant`,
whose `headers.count(is_current)` gets the same treatment, 5.4 ms before, 3.5 ms after.

What a user can observe: the time, and the copies, named `<function>$known<n>`, in the executable's function map.

### A closure its copy reads only for its receiver is never made

Once the copies are made and evaluated, a copy called from one place that reads the closure it is given only for
the object the function is bound to (`Spite.FunctionValue.receiver`; any other word it reads, such as the
function's address, is read by nothing any more) is given that object instead: the caller reads it out of the
closure right before the call and passes it, and the copy uses what it is given where it read the closure. The
closure is then only made, read and let go in its caller, so it is
[placed](#objects-that-never-leave-their-function-live-in-registers-or-the-frame) there and never made: a walk
written as `(0..count - 1).each(visit)` or `items.map(shown)` with a function of the program allocates no more
than the loop it replaces (spite_compiler#813). It does not apply to a copy called from more than one place, or to
a closure the copy hands on, stores, compares or counts. What a user can observe: one allocation less per such walk.

## A class is split where a constant attribute decides its branches

A class whose objects keep a value known while compiling in an attribute is compiled once per value its objects
are made with: each function that tests the attribute gets a copy per value, with the test decided and the other
branch gone (D1846, building D1845, which replaced `Boolean` codegen values, spite_compiler#309). An attribute qualifies
when the constructor sets it from a parameter before doing anything else (its first statements only set
attributes from parameters), nothing else in the program writes it, and it holds a number or a `Boolean`.

1. **Which objects hold which value** (the high pass `split_classes`). A `Meter(true)` holds `is_squared = 1`.
   The pass follows that through locals, parameters, `this` and answers, over every built function until nothing
   changes, and marks each call whose receiver or argument holds one value on every path, with the attribute and
   the value (`Call.known_regions`). An object read from a list, an attribute or a function value, or made from an
   argument that is not a literal, holds no known value. A parameter is followed only for a function every caller
   of which the pass sees: not one a function value, a call through a `type` or the compiler's own calls
   (`drop`, `to_string`, `to_debug`, `deep_copy`) can reach.
2. **The copy** (`low_optimization_passes/compile_time_evaluation`, before the calls given a known closure). A
   marked call gets its own copy of the callee in which each read of the attribute through that parameter is the
   value, and the copy is evaluated like any function: it is kept only when that decided a branch. The lowering
   carries the marks to the low call; if any function the pass followed a parameter of is reached in a way it did
   not see (a function address, a call from code the compiler wrote), nothing is split.

```spite
func measure(values: List<Integer>, plain: Meter, squared: Meter) {
    var index = 0
    while index < values.count() {
        var value = values[index]
        plain.add(value)
        squared.add(value)
        index = index + 1
    }
}
```

With `Meter(false)` and `Meter(true)` made by every caller, `measure`'s call gets a copy that adds without
testing `is_squared` (once `add` is inlined into it), as `Meter<false>` and `Meter<true>` did. Measured on
`deciding_conditions_at_compile_time` with the flag as a constructor argument: no slower than the `Boolean` codegen
value it replaced (spite_compiler#309).

Not yet: the attribute keeps its slot (the layout is decided before the copies are made), and an object kept in a
list or an attribute is not followed. The proof is [PROOFS.md](PROOFS.md#a-split-class-behaves-as-the-class).

What a user can observe: the time, and the copies, named `<function>$split<n>`, in the executable's function map.

## What the evaluation while compiling stops at

The evaluation while compiling (`low_optimization_passes/compile_time_evaluation`) has budgets, not round limits: past
each one it leaves that code as it was written, so a budget costs speed or size, never a wrong answer, and no answer
it keeps is one it stopped before it settled (#548).

- A function of more than 20 000 instructions, or whose registers times blocks pass 600 000, is not evaluated
  (`fits`).
- Following a function's paths stops after 20 000 steps of work plus 40 per instruction, and then nothing it found
  is used: the function stays as written.
- A loop is followed pass by pass for at most 16 passes to count them, and its copies hold at most 1 024
  instructions; a longer loop is not unrolled. At most 8 loops are unrolled in a function. Each is kept only once
  the function is evaluated again and the loop is unreached, so stopping after the eighth leaves a function whose
  evaluation is complete, with its other loops as written.
- A call run while compiling stops after 100 000 steps, 300 000 in one function's evaluation and 20 000 000 in the
  program, or past 4 194 304 words of memory (`Machine`); a call that does not finish is not answered and stays a
  call.
- At most 64 copies for known arguments and 64 split copies are made in a program, each of a function of at most
  4 000 instructions; a call past them calls the function as written. They are size budgets: a chain of copies (a
  copy evaluated knowing its arguments that finds a call to copy again, as a recursion does) ends where it would
  copy a function it already copied on its way (`chain_of`), since a program has finitely many functions (#601).
  Before, only the 64 ended it.

Measured (#548): building the compiler, the copies for known arguments stop at 64 of 2 529 candidate calls, 17
functions unroll 8 loops, 383 loops pass 16 passes, and 936 functions are too large to evaluate; no function's work
and no call's steps run out. Over the spec programs no program reaches 64 copies or 64 split copies (at most 27 and
2), 60 functions unroll 8 loops, calls run out of steps 41 times and
find their function's steps spent 6 004 times; no function's work runs out.

Measured (#601): building the compiler, the 64 copies stop with 2 478 candidate calls left, and every copy is the
first of its chain; over the 3 143 spec programs 172 copies are made, in chains of at most 2, none of which reaches a
function already on it, so the chain rule changed no program.

The loops in it settle with no limit. The impure functions are found by rounds that only mark functions, so they end
within one round per function. The dominators the unrolling finds are settled by rounds (#495), and two walks up
them, `meeting` and `dominates`, end because every reached block's dominator is numbered before it in the
depth-first order (the block's parent there is a predecessor handled earlier in the same round, and a meeting only
climbs), so each step lowers a number that cannot go below the first block's 0. They stopped at 100 000 steps
before, which no walk can reach: it takes at most one step per reached block, and the compiler's and the spec
programs' longest meeting took under 50 (#548).

## Compile-time evaluation starts each block from one frame

The evaluation while compiling starts every block it does not reach by a straight line from the same state: the
registers that one `Constant` alone writes hold their value, and every other register is unknown. It made that state
anew for each block, a frame of every register of the function, so a function cost its blocks times its registers
(#547: a function of 9 449 blocks and 73 178 registers built 690 million slots). The frame is now made and seeded once
per function and kept as its start (`Frame.keep_as_the_start`); the frame notes each register it sets or forgets, and
before the next block only those registers go back to their start (`back_to_the_start`). A register past the start's
count, written by the evaluation since, is added unknown, as the new frame had it.

The output is unchanged: before each block the frame holds exactly what the new seeded frame held (every register a
block changed is restored from the start, every other one still is the start, and the block and position are 0), so
every instruction is evaluated against the same values as before. The cost is the registers a block changes.

## Every loop after lowering settles with no round limit

The passes after lowering repeat a step until a round changes nothing, with no round limit (#495, #569): a limit
that stops early may keep an answer that has not settled. Each loop ends because what it changes only goes one way
over finitely many things:

- [Maths left on constants](#maths-left-on-constants-after-lowering-is-worked-out-too) (`constant_folding`): an
  instruction is replaced at most once, by a constant, a copy or a jump, which are never replaced again, and
  nothing is added, so every round that folds leaves one fewer instruction to fold.
- [A value nobody reads](#a-value-nobody-reads-is-not-computed) (`dead_code`): every round that changes something
  removes an instruction, and nothing is added.
- [Counted pairs](#a-count-taken-and-let-go-with-nothing-between-is-never-taken) (`counted_pairs`): every round
  removes a retain and its release, and nothing is added. A block found to lead only to a stop stays found, and a
  round that finds none ends the search.
- [What a loop does not change](#what-a-loop-does-not-change-is-computed-before-it) (`loop_invariants`): every
  round moves an instruction out of the loop's blocks, which stay the same while it runs. A singleton's test moved
  out of a loop lands just before it, inside one loop fewer, so the sum of the tests' loop depths falls each time.
- The slots of singletons made at start (`made_singletons`): a register or a load is marked at most once and never
  unmarked.
- The objects a register may hold, for [exact decimal sums](#a-decimal-sum-is-split-into-lanes-only-where-every-partial-sum-is-exact)
  (`vector_loops/holders.spite`): a set only gains places, and becomes unknown past 8, over the program's
  registers, answers and places.
- The dominators (`dominance.spite`): a block's dominator only moves up the tree towards the first block (each new
  one is the meeting of the old one with another predecessor's), as in the unrolling's.
- [A branch its predecessor decides](#a-branch-its-predecessor-decides-goes-straight-to-its-side)
  (`jump_threading`): where a jump goes next depends only on its own block and the block it goes to, so a jump
  that came back to a block it went to before would go round forever (a loop of tests that decide each other).
  A jump goes to each block at most once, and stops where it would come back.
- [Common subexpressions across blocks](#common-subexpressions-across-blocks): once a block has been followed, what
  it leaves only loses computations: what a round finds is kept only where the round before found it too, with the
  same register. A block leaves at most 128. Before (#569), what a block left could also gain a computation in a
  later round (room freed under the 128, or a computation made again in another register), so some functions went
  round forever, and 16 rounds then shared nothing across blocks.
- The registers a caller makes, which [inlining](#a-function-called-in-a-loop-is-inlined-into-it) looks for in a
  call's arguments: a register is added once and never removed. Before (#569), two passes missed a copy written
  before the copy it copies.
- [A register that only ever holds one constant](#a-register-that-only-ever-holds-one-constant-is-that-constant)
  (`available_copies`): a register goes from no write seen to one constant to many, never back.
- [Straight runs of blocks](#straight-runs-of-blocks-are-one-block): every merge leaves a reachable block that had
  one way in out of reach for good, so a function merges at most as many times as it has blocks.
- [Copies read through](#a-copy-is-read-through-wherever-it-still-holds): what leaves a block starts as every copy
  and only loses copies, since what enters a block is what all its predecessors leave in common, and a block
  passes it on less the copies whose registers it writes, plus the copies it makes. Following a register to the
  source it copies ends too: the copies that hold at one place never form a ring, since of the copies of a ring
  the one made last writes the register another copy of the ring reads, which ends that copy. Before (#576), the
  following stopped after 8 copies.
- [Jump threading](#a-branch-its-predecessor-decides-goes-straight-to-its-side)'s last step, a jump to a block
  that only jumps on: it follows such blocks and stops at a block it passed already, where they jump round in a
  ring (a loop that never ends), so each block is passed at most once. Before (#576), it stopped after 16 and a
  ring had no guard of its own.
- [Exact decimal sums](#a-decimal-sum-is-split-into-lanes-only-where-every-partial-sum-is-exact) follow a
  buffer's register to the register it copies while it is written once, and stop at one they passed (8 steps
  before, #576). [A sum over a loop](#a-sum-over-a-loop-is-kept-in-lanes) follows its chain of additions, and
  each link reads the sum further on in the loop's body, so the chain ends at the body's end (8 links before).
- [Identical functions](#identical-functions-are-folded-into-one): every round that folds marks a function as
  folded, and a folded function is never unfolded or folded again. A function is folded only into one not folded
  yet, so following who a function was folded into passes each function at most once (16 rounds and 64 steps
  before, #576).
- [A decimal lives in a decimal register](#a-decimal-lives-in-a-decimal-register): the generator hands a decimal's
  size on through copies until a round hands on nothing. A register only goes from no size to a size, never back,
  so a function settles in at most one round more than it has registers. Before (#581) it stopped after 4 rounds,
  which cost speed, not a wrong answer: a register left with no size lives in a whole-number register, and a copy
  between the two kinds moves the bits whole (`movd`, `movq`), so the value read is the same.
- [What a loop does not change](#what-a-loop-does-not-change-is-computed-before-it) follows a register to the one
  it copies, to find the tests a loop makes on an address and where the address comes from, and stops at a register
  it passed (copies in a ring, or a copy of a register written more than once, which it does not follow), so it
  passes each register once (8 copies before, #581).
- [Exact decimal sums](#a-decimal-sum-is-split-into-lanes-only-where-every-partial-sum-is-exact) find the buffer an
  address reads and what an address or argument points into by following registers written once through copies
  and additions, and pass each register once: one met again is either on the way here (a ring) or answered nothing
  already, since the first answer found is the walk's answer, so it answers nothing again. The owner of a buffer
  must agree over every write of a register, so it stops only at a register on the way to it (a ring), which owns
  nothing known, as the old limit did (8 steps before, #581).
- [An address sum is the addressing mode](#an-address-sum-is-the-addressing-mode): the generator finds the
  instruction that writes an address, which is written once, by looking back to the start of the block (16
  instructions before, #581).
- The weight of a value's use ([values live in registers](#values-live-in-registers)) is 32 to the power of the
  loops that hold it, at most 4: that is not a walk but the rule of the weight, and the loop ends at the depth.

Measured (#581) building the compiler and the 3 027 spec programs: the address an instruction reads is written up
to 78 instructions before it in the compiler (121 functions past 16, `GenericConstraint.Validator.check_a_written_form`)
and 98 in the spec programs (`LoneHoleUnaffected`), which are now folded. The walks to what an address points into
pass more than 9 registers in 149 of the compiler's functions and 49 of the spec programs' (a count of registers
passed, not of how deep the old walk went, so it does not say whether 8 changed an answer). A decimal's size never
needed more than 4 rounds, and no copy chain of a loop's tests and bases, nor of a buffer, came near 8.

Measured (#569) building the compiler and the 3 027 spec programs: the blocks that only lead to a stop need up to
273 rounds (`OperatorCall.Validator.refuse_an_operator_name`), where 8 stopped them in 708 of the compiler's
functions; constant folding needs up to 66 (`native_fault_stack`'s constructor; 8 stopped 7 functions); the made
registers up to 7 passes, where 2 stopped thousands of calls' checks; jump threading up to 50 rounds
(`AnsweredFacts.keep_the_taken_branches`) and no jump comes back; common subexpressions up to 52 rounds
(`ShrunkLists.keys_watching`); counted pairs 22 rounds; dead code 12; the holders 15; the singleton tests 6; the
singleton slots 3; the dominators and the hoisting never more than 3 and 4. Each limit that stopped a loop early
stopped it on the safe side (fewer constants folded, fewer pairs or values removed, fewer calls inlined, nothing
shared), so the programs printed the same before.

Measured (#576) the same way, for the loops above it added: a run of blocks that only jump on is up to 5 771
blocks long in the compiler (`OperatorCall.Validator.refuse_an_operator_name` and other long chains of tests) and
8 816 in `many_crash_arms_in_a_row_still_build`, where 16 stopped jumps part of the way in 1 775 of the compiler's
functions (they then went through the rest of the run); no ring of such blocks was met, and that program
builds in the same time. A block merges up to 39 blocks after it in the compiler and 305 in the spec programs,
where 64 stopped three (`ForeignSiteIsTheFaultingThreads`, `Color.named_hex`,
`CallsInARowThatStayInOrder.recursive_pair`). The copies that hold settle in up to 74 rounds (96 in the spec
programs), far under the old 1 000; following a copy takes at most 7 steps, the steady constants 4 rounds, the
identical functions 4 rounds and 4 steps, a buffer's copies 2 steps and a sum's chain under 8 links, so those
limits never stopped anything.

### Budgets, not round limits

Some walks stop at a size, and past it leave the code as written, so a budget costs speed, never a wrong answer
(#569):

- `unread_objects`: at most 32 objects are tried in a function (`most_tried`), and following who holds one stops
  after 20 000 blocks (`_most_walk_steps`), which keeps that object. The walk itself ends without it: what enters a
  block only gains holders.
- `inlining`: finding whether a call is in a loop stops after 4 000 blocks (`_most_successor_steps`), and the call
  is then taken as not in a loop. The walk ends without it: it follows each block's successors once.
- `vector_loops/decimal_translating.spite`: finding what a decimal holds before a loop stops after 400 blocks
  (`_most_blocks_walked`), and the total then keeps the loop's order. The walk ends without it too.

- `compile_time_evaluation`: the 64 copies for known arguments (`most_clones`) and 64 split copies (`most_splits`),
  [above](#what-the-evaluation-while-compiling-stops-at).

Measured (#569): 32 objects are reached in 17 of the compiler's functions and 36 of the spec programs'; the
4 000 blocks only in `text_escapes`' `texts_after_a_hole`; the 20 000 and the 400 blocks never.

Measured (#602) building the compiler and the 3 145 spec programs: a quiet singleton's check goes 1 singleton deep in the compiler and 4 in the spec programs (3 before the new
`quiet_singleton_chain_five_deep`), so the old 4 never stopped it.

### Two whole passes repeat until a round changes nothing

`loop_invariants` moves what each loop does not change over all the loops, and again (the next round moves out of
an outer loop what the last moved out of an inner one), until a round moves nothing; `live_values` finds the lives
and removes unread values until a round removes nothing (#583). Before, both ran exactly two rounds.

- They settle: a `live_values` round that changes something removes an instruction and adds none. A
  `loop_invariants` round that changes something moves an instruction into a loop's preheader, which lies in one
  loop fewer than the block it left (loops nest, so the preheader of a loop inside another is inside that one),
  or lifts a region of a loop into a register, which each loop and region does once (`was_promoted`) and only for
  region names the function already has; the blocks, their edges and dominators stay as they are. So the lifts run
  out, and between two lifts the sum of the instructions' loop depths falls with every move.
- The output is unchanged wherever the old two rounds were enough: a round that changes nothing leaves every
  input of the next round as it was (the function, its edges, dominators and definitions, the regions already
  lifted), so the next round would change nothing either. Every change goes through `hoist`, which marks the
  round, so a round that marks nothing is such a round. A function where the first round of `loop_invariants`
  moves nothing now stops there instead of running the second round for nothing.
- Measured (#583): the compiler built by the settled passes is byte for byte the one two rounds built (the fixed
  point of the change is its first round), and the 3 255 spec programs print the same. As #569 measured, a third
  round moves nothing in the compiler or the spec programs, and removes more values only in two spec programs'
  constructors (`singleton_guard`, `singleton_lock_calls`), which now lose them. A self-build round took 974 s
  before and 949 s after, within the noise of a shared machine: `live_values` runs in bands, so a round it saves
  barely shows on the wall clock.

## Every loop before lowering settles with no round limit

The passes on the high representation repeat a step until a round changes nothing, with no round limit (#495,
#576), for the same reason as [the passes after lowering](#every-loop-after-lowering-settles-with-no-round-limit):
what each changes only goes one way over finitely many things.

- [An object handed to the place that keeps it](#an-object-handed-to-the-place-that-keeps-it-is-not-counted)
  (`ownership/taken_parameters.spite`): a parameter found to be kept is never unfound, and a program has finitely
  many parameters (32 rounds before).
- [A class split where a constant attribute decides](#a-class-is-split-where-a-constant-attribute-decides-its-branches)
  (`split_classes`): a name's value goes from not seen to one value to unknown, never back (32 rounds before,
  which then split nothing).

- [A quiet singleton](#a-singleton-the-entry-class-makes-is-never-tested-again) (`untouched_attributes`): whether
  a singleton's defaults and constructor only assign its own attributes asks the same of each singleton they make,
  and stops at one already on its way, which answers not quiet (a ring, which the compiler refuses before anyway:
  singletons initialise each other in a circle). A program has finitely many singletons, so the walk ends (4 deep
  before, #602).
- [A back reference](PROOFS.md#a-back-reference-is-picked-from-how-the-program-links-its-objects)
  (`model/back_references.spite`): a function's summary of the stores it makes, followed through calls, only grows,
  and a call inside a cycle of calls never makes a key longer (a store it would place deeper, `walk(node.next)`, is
  folded to the first parts of its keys), so each summary is drawn from finitely many stores and the rounds end, with
  no limit on a key's parts (four before, #602, #618, #634).
Measured (#576) building the compiler and the 3 027 spec programs: the kept parameters settle in at most 5
rounds and the split classes in 6, so the limits of 32 never stopped them.

Measured (#618) building the compiler: the back-reference summaries settle in 27 rounds (26 under the four-part
budget) and hold 350 748 stores with keys up to 11 parts; 4 776 stores a recursive call would place deeper are left
out, writing 73 attribute names (874 916 stores and 98 names past the budget before). The compiler's decisions stay
the same (it builds itself to the same bytes as the installed compiler builds it) and its build takes as long as
before (938 s and 842 s against the installed compiler's 1 045 s and 846 s, alternating, with two other suites
running). `a_back_reference_found_many_calls_down` settles in 74 rounds and leaves nothing out;
`back_reference_recursive_call_deeper` leaves out the 2 stores its recursive call would place deeper.

Measured (#634) building the compiler: with deeper stores folded the summaries settle in 35 rounds and hold 425 518
stores, 53 525 of them folded (74 attribute names), keys up to 11 parts. No attribute of the compiler changes side (it
links one back reference, `Context.constants`, before and after, and builds itself to the same bytes as the
installed compiler builds it). Its build takes no longer: 1 763 s and 1 226 s against the installed compiler's
2 111 s and 1 365 s, alternating on a loaded machine; `enum_reflection` takes a median 1 097 ms to check and 3 217 ms
to build against 1 059 ms and 3 221 ms.

Measured (#645) building the compiler: no pair of the compiler is reached through an attribute path, so the group walk
never runs on it; it still links one back reference, `Context.constants`, and builds itself to the same bytes in two
rounds. `enum_reflection`, alternating with the installed compiler and #634's on a loaded machine, takes at best
636 ms to check and 2 262 ms to build against 627 ms and 2 322 ms (installed) and 641 ms and 2 271 ms (#634); the
medians (820, 676, 684 ms and 2 497, 2 339, 2 457 ms) move with the load.

## Whether a function sleeps is worked out once

[A wait in a frame](PROOFS.md#a-wait-in-a-frame-is-started) is started only in a loop that sleeps: its body calls
`Program.sleep`, or calls on `this` a function of its class that sleeps (`frame_starts.spite`). Before (#668), every
loop gathered the body of every own function it reached again, and a loop that did not sleep was searched again for
the loops inside it, so a build gathered loops times reachable bodies. Now:

- Each function's body is gathered once per build, into the own functions it calls and whether it calls
  `Program.sleep` itself.
- Whether a function sleeps is whether such a direct sleeper is reached from it through those calls. Asked about a
  function not settled yet, the compiler first collects every function reached from it that is not settled, then
  marks as sleeping, round after round, each one that calls a sleeping one, until a round marks nothing, and only
  then settles them all. A function is marked at most once, so the rounds end. Nothing is settled while a cycle of
  calls is still open, so a cycle cannot answer "does not sleep" too early: the rounds give the least answer, which
  is exactly reachability. A function's calls on `this` reach only functions of its own class, so the answer does
  not depend on which loop asks.
- The answer is the one before. Before, each loop searched depth first, marking a function seen before gathering
  it and stopping only on a sleeper; a search that ends without one has gathered every function reachable from the
  loop's body, so it answered reachability too.
- Only the outermost loops are gathered. A loop inside another is gathered as part of the outer body; if the outer
  body does not sleep, none of its calls reaches a sleeper, so no inner loop can sleep, and the search inside it,
  which never noted a loop, is gone. If it sleeps, the outer loop is the one noted, as before.

Measured (#668): the compiler builds itself to the same bytes as the installed compiler builds it, and the spec
programs' frame tests build to the same bytes. Its own `--check` takes a median 104.6 s against the installed
compiler's 107.2 s (five runs each, alternating, on a loaded machine); its build takes as long (1 328 s against
1 312 s side by side, with 1% fewer CPU samples).

## A frame loop with nothing to start studies nothing

Deciding whether a call in a frame loop is started needs what every function of the program writes and returns
(`FrameStarts.study_every_function`, a whole-program study). A call can be started only when it is a statement of
its own on an object of the program's own class held by the frame, takes nothing and answers nothing, so the
compiler first gathers those calls of every sleeping loop without asking whether they wait (`may_start_a_call`), and
studies the program only when there is one. A sleep loop that only waits for a file or polls, the compile server's
loop of spite_compiler#737 at e56aab12, starts nothing and so costs nothing: `--check` of that source went from
112 s to 53 s with the batch hr5 compiler (54 s without the loop). The decisions are the same, since a loop with no such call decides
nothing.

## A read from a known object cannot fault, and goes when nothing reads it

A read of a word the evaluation proves lies inside a live known object is marked as one that cannot fault, and the
dead-code pass removes it when nothing reads its answer: an unrolled walk over a known list no longer reads the
list's storage in every copy only to throw the pointer away.

## Arithmetic by 0 and 1 is no arithmetic

A remainder by 1, and a product or a bitwise and with 0, are the constant 0, whatever the other side is; on 64-bit
values a division or product by 1, and a sum, difference, or, exclusive or or shift by 0, are a copy of the other
side. The evaluation knows the answer, so what follows folds too: `entity % 1 >= 0` is a jump. None of these can
halt, so a check they carried has nothing to report.

## A literal that converts is its answer

`var count: Integer = "42"` has its answer in hand once the proof `literal_conversions` has run
([PROOFS.md](PROOFS.md#a-literal-that-converts-is-a-t)). The high pass `literal_answers` writes a number or an enum value
in place of the call, and `unreached_functions` drops the parsing when nothing else reaches it. `Float` and `Double`
read through `strtof` and `strtod`, which the low evaluation never runs, so this is what takes them out of the
executable. A conversion that answers an object (`Color`, `Date`) stays a call, which the low evaluation folds where it
can. A build that inspects the running program (`--development`, `--hot-reload`, `--repl`) keeps the call.

## A lookup at one distance reads its parents

`node.closest(Kind)` walks its parents and compares each one's class. Where the placement proof shows the answer is
there ([PROOFS.md](PROOFS.md#a-lookup-every-placement-proves-is-present)) and every tag placing the class, through each
wrapper's brace too, puts the nearest `Kind` the same number of parents up, the walk is that many `_parent` reads and
the `_owner` read of the last: `Gun` placed only in `<Stand>` inside `<Camera>` reads `node._parent._parent._owner`
for `node.closest(Camera)`, with no loop, no class test and no call (spite_compiler#707 part 5, D3468, D3540).

How: `proofs/placed_lookups` counts, for each proven lookup it judges, the distances at which the class asked for
is first met above each placement (`steps_of`, remembered per class) and keeps the one distance on the call
(`placed_steps`), or why it walks (`walk_reason`). The high pass `folded_lookups`, after `literal_answers`, replaces
each such call by the reads, each step a `proven` conversion that halts with a message where the proof would be
wrong instead of reading through `null`; the copy `closest_over_<Kind>` nothing else calls is then tree-shaken.

It does not apply, and the walk stays, when the class asked for is more than one distance up depending on where the
object is placed, when a placement is known only while running (the class, or one above it, made by code, placed or
taken out by hand, placed by a live block, or placed through a value typed by a `type` or a union), when the lookup
is read while the object is made, and in a build that swaps code (`--hot-reload`, `--repl`), where code added later
may place an object by hand. Each such lookup in the program is listed under "Lookups that walk their parents" in
`--optimization-report`, with which of these kept it. A live piece reading a lookup still listens to the node, so it
runs again when the tree changes. Only `closest` is folded; `parents`, `children_of`, `find` and `find_first` walk
as written. `Node` keeps no index (no lookup table by class or key), so there is no unused index to leave out; its
`Observer` is left out when no live piece listens ([below](#an-observer-nothing-subscribes-to-is-never-told)).

## A setter's calls run once after a loop of writes

A setter that stores its value and then calls functions of its object (a live piece's setter, spite_compiler#483:
`set_level` storing `level` and calling `_live_0()`) runs those calls on every write. In a loop whose body is only
such writes and locals, `folded_runs` stores in the loop and runs each call once after it, guarded by a flag the
loop sets, when every call is silent: it only stores into attributes, through plain stores or through setters of the
same kind, values that cannot stop the program (a constant, a local, an attribute read, a presence-tested read, a
comparison, arithmetic proven to fit), returns early only when an attribute of its own object is missing, and reads
nothing it or another call of the loop writes; and the loop reads nothing those calls write, gives the written object
again nowhere, and calls nothing else ([PROOFS.md](PROOFS.md#a-setters-calls-in-a-loop-of-writes-are-seen-only-after-it)).
A call that builds a text, makes an object, prints or may stop keeps running on every write. `--optimization-report`
lists each such loop under "Setter calls in loops of writes", folded or not, with what kept it. Not in an inspectable
build. What a user can observe: the time.

## An observer nothing subscribes to is never told

An `Observer<Value>` whose `subscribe` no reached function calls never holds a function, so telling it anything does
nothing ([collections.md](../spite_documentation/collections.md#observer-tells-who-subscribed)). The first high pass,
`unsubscribed_observers`, finds each `Observer` class whose `subscribe` was not built and leaves out every `notify`
and `unsubscribe` on one of them, with the values only that call read: the change a `List` or a `Dictionary` made to
tell (`ListChange`, `DictionaryChange`) and the item it read for it, when making and reading them do nothing else.
An attribute holding such an observer that nothing else reads or writes is then absent, its default
making nothing, and the observer classes and change classes no kept code names leave the program's class order with
their functions, so every other class keeps its id. A list nothing observes is the list it was
before observers existed: the same layout and the same code, only the library's line numbers in its crash texts
moved. The functions a later pass builds go through the same
pass (`FunctionBuilding.build_the_needed`). It is decided per `Observer` class, so one subscription to a
`List<Integer>` keeps the telling in every `List<Integer>`. A build that inspects the running program
(`--development`, `--hot-reload`, `--repl`) keeps every observer. What runs before the pass reads such an
observer the same way: a call through a function value inside it reaches nothing, for what a call may assign
(`Assignments`) and whether it waits (`Building.Facts`), since nothing was ever stored for it to call
(`HighIntermediaryRepresentation.UntoldObservers`), so a list that tells nobody does not make its callers wait or
lose their proofs.

## An observer finds an equal subscriber by its hash

`Observer.subscribe` keeps an equal function bound to an equal owner once (D2614), and `unsubscribe` finds it, without
comparing with every link: each link keeps a hash of its function value, and the links also form a tree by the bits of
that hash (`_zero`, `_one`), so a lookup compares only the links on one path, about the logarithm of their number
(spite_compiler#662). The hash is the compiler's (`Observer._hash_of`, built per function type beside the comparers
in `building/function_comparers.spite`): the candidate function's number, mixed with the owner's `Integer`, `Long`,
`Short` and `Byte` attributes that only its constructors set (no other function in the program assigns that name,
`model/own_function_values.spite`, `is_set_only_while_made`) when the owner's class uses the given `equals`, so equal
values always hash alike, also after a reader changed; an owner with its own `equals`, a number or a singleton adds
nothing, and such subscribers share one path. The end of the links is kept (`_last`), a link that unsubscribes or
whose reader was freed is a hole until the holes outnumber the links, and a full walk letting go of freed readers runs
when the links have doubled since the last one, so `subscribe` and `unsubscribe` cost the same on average whatever the
number held; `notify` walks the links in the order they subscribed and closes the holes, and the tree is laid again by
the next `subscribe` or `unsubscribe`, so `notify` reaches none of the tree's code. Nothing of it is built for a
program that never subscribes: the hash and held-back functions are made only where `subscribe` is built, and the
model reads the program's own stored function values only when a function attribute is assigned or a list of
functions is appended to.

## A placeholder default is no comparer candidate

```spite
var _called: Spite.Function<Nothing> = _not_made

func Function(starting_name: String, starting_declaration: Spite.FunctionDeclaration, starting_called: Spite.Function<Nothing>, starting_value: Spite.Function<Nothing>) {
    _name = starting_name
    _declaration = starting_declaration
    _called = starting_called
    ...
}
```

Comparing two function values (`==`, `Observer.subscribe`, `list.contains(handler)`), hashing one and holding its
owner back are each a function the compiler builds per function type, with a branch for every function taken as a
value with that type, which compares the owners with `==`. A function taken only as the default of an attribute that
every constructor writes before anything reads it, like `Spite.Function._not_made` above, never exists while the
program runs, so it gets no branch
([the proof](PROOFS.md#a-function-taken-only-as-a-replaced-default-is-never-compared)) and its owner's `equals` is not
built for it. `Spite.Function.equals` was built only through that branch, and it reads `Spite.FunctionDeclaration`
whole, so [every reflection field kept its slot](#a-reflection-field-nothing-reads-has-no-slot) in any program that
compares a function value and runs `Test`: Slop's `network_check` went from 995 s, 5.2 GB and a 247 MB executable to
297 s, 3.0 GB and 133 MB, with its fills' allocation sites back from 315,121 to 84,233 (spite_compiler#717).

**When it does not apply:** the function is taken anywhere else, or the class is made without such a constructor (a
copy, a making with no constructor, a singleton, the entry, a class object), or the build can be inspected or
reloaded.

**What a program can observe:** a smaller executable and a shorter build, and nothing else.

## A function value is compared only with the functions that reach the comparison

```spite
func Room() {
    var lobby = Lobby("hall")
    var field = Field(lobby.typed)
    var news = Observer<String>()
    news.subscribe(listener.heard)
}
```

Each function-value comparer, hash and holder (what `==`, `Observer.subscribe` and `list.contains(handler)` call) is
built per function type, with a branch for each function that can be compared. That used to be every function of the
type taken as a value anywhere in the program, so `Lobby.typed`, handed only to a `Field` that calls it, got a branch
in the `Function<String, Nothing>` comparer an `Observer<String>` uses, and with it `Lobby.equals`, the given `equals`
of everything it reads, and a hold on `Lobby` objects. Now a branch is made only for the functions that the flow over
the whole built program carries to the comparer's argument
([the proof](PROOFS.md#a-function-value-is-compared-only-with-the-functions-that-flow-to-the-comparison)): here only
`Listener.heard`. Slop's `network_check` went from 133,979,648 to 133,313,536 bytes, with its build time (267-279 s
against 271 s) and peak memory (3.04 GB) unchanged: after
[the placeholder defaults](#a-placeholder-default-is-no-comparer-candidate) its comparers had few candidates left, and
the functions still named there (`Ui.TextField`, `Ui.Button`, the live pieces' `_live_heard_*`) do reach an
`Observer`'s `subscribe` or `unsubscribe` (spite_compiler#723).

**When it does not apply:** where the flow cannot follow the value (a cast from `Anything` or a union, a foreign call,
a `Function.Fact`, a parameter of a function nobody calls or one handed to C), or the build can be inspected or
reloaded, the comparer keeps every function of its type.

**What a program can observe:** a smaller executable and a shorter build, and nothing else.

## An operand the evaluation knows is written as a constant

When an arithmetic or a comparison is left with one operand the evaluation knows but the register holding it is
written elsewhere too (a counter, a value that differs on another path), the known value is written into a fresh
register just before it, so the generator sees a constant: a division by it is a multiplication, and a comparison
with it takes an immediate.

## A number's own bits are read in place

A number class reads its value through the bytes of its room (`Float.get_this()` is
`_buffer._read_float_at(0)`), and the room of a number is made only when its bytes are needed. A read of the room
at offset 0, of the number's own width and sign, is the number itself: no `Buffer` is made, written and read back.

```spite
func half_of(value: Float): Float {
    return value.divide(2.0)
}
```

`divide` reads both operands with `get_this()`, and each read is the register that holds the number. Before, every
`get_this()` allocated a `Buffer` of four bytes, stored the number in it and loaded it again, so every library
function of a number (`sum`, `minimum`, `to_string`, `bits`, the maths) paid an allocation per operand. When it does
not apply: a read at another offset or of another width, and `to_buffer()`, which still copies the bytes into a
`Buffer` the caller keeps. What a user can observe: the time, and no allocation under `--debug-memory`.

## The maths functions are one call into the C library

`sine()`, `cosine()`, `tangent()`, `arc_sine()`, `arc_cosine()`, `arc_tangent()`, `arc_tangent_over(run)`,
`power(exponent)`, `exponential()`, the three logarithms, `floor()`, `ceiling()`, `truncate()` and `round()` on
`Float` and `Double` are bodiless declarations (`_sine()` and the rest), and `%` on them is `fmodf` or `fmod`, exact
where `x - trunc(x / y) * y` lost digits once the quotient passed 2^53. The compiler writes them as one call through the
import table to the C library's function (`sinf`, `cos`, ...), with the operands in the decimal registers the
Windows calling convention passes them in. The executable imports `ucrtbase.dll` only when it calls one of them,
and only the functions it calls. `square_root()` is one `sqrtss` or `sqrtsd`.

```spite
func height_at(angle: Float): Float {
    return angle.sine() * 10.0
}
```

Before, each call made a `DynamicLibrary` (three `String`s copied byte by byte), opened `ucrtbase.dll`, looked the
function up and called it through a pointer. When it does not apply: nothing else calls the C library this way;
the system classes still open their library with `DynamicLibrary`. What a user can observe: the answers are the C
library's, bit for bit, as before; the time; and one more imported library in the executable.

## A count taken and let go with nothing between is never taken

A `retain` of an object followed, on the only path from it, by a release of the same object (through any copy of
the register that holds it) with nothing in between that can let any object go is removed together with that
release: the count would only have gone up by one and down by one. Nothing in between may call a function, free
memory, release another object, or read or write a count (offset 8 of an object). The path may leave its block
through jumps and through branches whose other side can only stop the program (a failed `crash` or a halted
arithmetic check, with no release on the way), as long as every block it enters has no other way in. The pairs are
found from the last `retain` of a block backwards, again and again, so a count taken twice and let go twice goes
in two rounds, and a pair inside another pair is removed before the outer one.

**When it applies:** to what the lowering counts for a moment: an item read from a list into a row and let go when
the row goes, an argument counted for a call that was inlined, a singleton answered by a function and let go after
one read. With a [row placed in registers](#objects-that-never-leave-their-function-live-in-registers-or-the-frame),
the row's attributes are let go where its count reaches zero, so the item's count and its release meet in one path
and both go.

**When it does not apply:** across any call that is not inlined, across a release of another object (that one could
be the same object, and its release the last but for ours), across a loop's head or any block two paths enter, and
in a function that waits.

**What a program can observe:** nothing but time. `drop()` runs at the same moment, since the count removed was
never the one that reached zero.

```spite
func ticks(positions: Vector<Position>, velocities: Vector<Velocity>) {
    var index = 0
    while index < positions.count() {
        crash velocities[index]
        var moving = {position: positions[index], velocity: velocities[index]}
        mover.advance(moving, 2)
        index = index + 1
    }
}
```

The row is registers, `advance` is inlined, and neither the position nor the velocity is counted: the loop reads
both, moves the position and goes on (`reading_through_a_type_without_counting` went from 0.77 s to 0.12 s).

## A branch its predecessor decides goes straight to its side

A jump, or one side of a branch, that leads to a block which only computes a condition and branches on it goes
straight to the side that block would take, when what the jumping block leaves is enough to decide it: a constant it
wrote last (`missing = 0`), a copy of one, or, on a branch's side, the branch's own condition (false on the false
side; true on the true side when the condition is a comparison). The block jumped over may compute constants,
copies and comparisons that nothing outside it reads, and release a register that is known to be null there.

```spite
crash velocities[index]
```

reads the item, and when the index is out of range writes `0` and jumps to the test of `0 != 0`: that path now goes
straight to the report, so the test is entered only from the path that read an item, and the item's count can meet
its release ([counted pairs](#a-count-taken-and-let-go-with-nothing-between-is-never-taken)). A counted loop's first
test of a constant start (`index = 0`, `index < 200`) is decided the same way.

**What a program can observe:** nothing but time.

## Jumps to jumps go straight to the end

A jump or branch to a block that only jumps on goes to where that block jumps (through at most 16 such blocks),
and a branch whose two targets are the same block is a jump.

## A copy of a value that never changes is the value

A copy `t = s`, where `t` is written only by that copy and `s` is a parameter never written or a register written
once earlier in the same block (with no read of `t` in between), is removed by reading `s` wherever `t` is read. So
is a copy whose every read is later in its own block, with nothing writing `s` before the last of them, whatever
writes `s` elsewhere: `r5 = angle; r9 = r5 + step` reads `angle` itself. Copy propagation runs once more after
[attributes are put in registers](#an-attribute-a-loop-updates-lives-in-a-register-until-the-loop-ends), whose reads
are such copies, and [copy coalescing](#a-value-computed-only-to-be-copied-is-computed-in-place) also moves decimal maths and
conversions into the register they are copied to.

## A value nobody reads is not computed

A constant, copy, comparison, unchecked arithmetic, decimal arithmetic or address whose answer no instruction
reads is removed, repeatedly until none is left. Checked arithmetic, division, loads, stores and calls are never
removed: each of them can halt the program or change memory.

## A value computed only to be copied is computed in place

`t = a + b` followed in the same block by `x = t`, where `t` is written and read only there and `x` is neither
read nor written in between, becomes `x = a + b`. This is what turns `index = index + 1` into one `add`.

## A copy is read through wherever it still holds

Across the whole function, a register written only by a copy `t = s` reads `s` wherever that copy reached it on
every path with `s` not written since, following chains of such copies, so `t` is gone. A register written in
several places (a loop's variable, an object's attribute [kept in a register](#objects-that-never-leave-their-function-live-in-registers-or-the-frame))
is not read through: its own register lives anyway, and reading its source instead would keep both alive at once
and push decimals out of their registers. A copy into such a register from a value written once
(`position = moved`) is read the other way inside its block: later reads of `moved` read `position`, so the sum is
[computed in place](#a-value-computed-only-to-be-copied-is-computed-in-place) in `position`'s register. The copy itself is left for
[the next pass](#a-value-overwritten-before-it-is-read-is-not-computed) to remove when nothing reads `t` any more.
It runs right after the first removal of unread values, and once more at the end of the cleanup.

## A comparison tested against zero is the opposite comparison

`t = a > b` followed at once by `u = t == 0`, where `t` is read nowhere else, is `u = a <= b` (and `u = t != 0` is
`t` itself), so the branch on `u` is one compare and jump instead of a compare, a byte set, a test of it and a
jump. A list's growth test (`if not count > capacity`) is written that way. Only whole numbers are inverted: a
decimal comparison against a value that is not a number is false both ways.

## A register that only ever holds one constant is that constant

A register every write of which is the same constant, or a copy of a register that only holds it (a loop's object
header kept in a register, written once before the loop and copied back on every pass), is read as a constant
written once at the start of the function. Its writes then have no reader and go, and the constant is an immediate
wherever the generator can use one.

## Straight runs of blocks are one block

A block that jumps, or falls, into a block nothing else reaches, with the same place in the source (or where one of
the two cannot fault, so its place is never reported), takes that block's instructions in; the block left behind
is empty and reached by nothing. This runs once loops have been [run in lanes](#a-counted-loop-over-numbers-runs-eight-at-a-time),
which read a loop's blocks as lowering wrote them, together with the
[inverted comparisons](#a-comparison-tested-against-zero-is-the-opposite-comparison) and the
[steady constants](#a-register-that-only-ever-holds-one-constant-is-that-constant), and is followed by computing
values in place and removing what nothing reads. The passes that work inside one
block ([computing a value in place](#a-value-computed-only-to-be-copied-is-computed-in-place),
[the same computation made once](#the-same-computation-in-a-block-is-made-once)) then see the whole run, which
inlining and placing objects cut into many small blocks.

## A value overwritten before it is read is not computed

A constant, copy, comparison, unchecked arithmetic, decimal arithmetic, address or load that cannot fault is
removed when no path from it reads its answer before the register is written again: the function's live registers
are worked out across every block, so `r5 = 0` followed on every path by `r5 = x` is gone, and so is a copy every
reader of which now [reads its source](#a-copy-is-read-through-wherever-it-still-holds). Fewer values live at once,
so more of them stay in registers.

```spite
func ended(steps: Integer): Offset {
    var position = Offset(0.0, 0.0, 0.0)
    var velocity = Offset(1.0, 0.5, 0.25)
    var step = 0
    while step < steps {
        var moved = velocity.scaled(0.001)
        position = position + moved
        step = step + 1
    }
    return position
}
```

The attributes of `position`, `velocity` and `moved` are decimal registers; their zero defaults and the copies
between the three objects are gone, and the loop is three multiplications and three additions.

## A decimal is never masked to its own width

`t = s bits_and 4294967295`, where every write of `s` is a `Float` operation, a conversion to `Float`, a 32-bit
unsigned load, a constant that fits in 32 bits, or a copy of such a value, is a copy: such a value already holds nothing above its low 32 bits. Placing a `Float` attribute in
a register used to write that mask, and the mask made the value an integer, which moved it out of its decimal
register and back on every use.

## The same computation in a block is made once

Within a block, an unchecked arithmetic, a decimal arithmetic or conversion, an address of data or of a function,
or a load, that repeats one made earlier in the block on the same registers, with neither register written in
between (and, for a load, no store, call, allocation or other write of memory in between; a retain only changes
the count, at offset 8), copies the earlier answer instead. `a + b` and `b + a` are the same for `+`, `*` and the
bit operations.

### Common subexpressions across blocks

Across blocks, the same holds for a computation whose answer's register is written once in the function: when it
is made on every path to a block (found by following the blocks forward, keeping only what every path leading in
made, forgetting loads at every write of memory, and forgetting a computation wherever a register it reads is
written again), a repeat in that block copies the answer. A computation over a loop's counter (written before the
loop and on every pass) is shared between two blocks of one pass, since nothing writes the counter between them.
The following runs until it settles ([every loop after lowering settles](#every-loop-after-lowering-settles-with-no-round-limit)).
`list.count()` read before a loop and again in the loop's bound test is one load when the loop writes nothing.
The sharing runs again after [what a loop does not change is computed before
it](#what-a-loop-does-not-change-is-computed-before-it), so two loads of one singleton's slot moved out of a loop
from two inlined calls are one register, not two.

A constant other than zero repeated in a block is one register too (a `Vector3`'s three `0.016` are one decimal
register, not three); zero is left alone, since a whole `0` and a decimal `0.0` share its bits and would then share
a register neither kind can keep.

It does not apply to checked arithmetic, a division or a comparison (which is better made again just before the
branch that reads its flags), nor across blocks to a computation whose answer's register is written more than once
or in a function of more than 400 blocks. A load the compiler knows never changes (see [a singleton the entry class makes is never tested
again](#a-singleton-the-entry-class-makes-is-never-tested-again)) is not forgotten at a write of memory or a call.

## A value stored is read back from its register

A store `[a + k] = v` stands, for what follows, for a load of the same width and offset from the same `a`: a load
that repeats it, with no write of memory, call or allocation in between and neither `a` nor `v` written again, copies
`v` instead, in a block and across blocks under the same rules as a repeated load. A 64-bit store stands for both a
signed and an unsigned load; a 32-bit store only when `v` is known to fit what the load would give back: a checked
32-bit addition or subtraction of that signedness, a 32-bit load of that signedness, a constant in range, or (for
an unsigned load, which gives back the same 32 bits with nothing above them) a `Float` that decimal maths made.

```spite
var running = 0

func add_attribute(attribute: Spite.Attribute) {
    if attribute.class == Integer {
        running = running + attribute.value
    }
}
```

Unrolled over the four attributes of a `Stats`, the sum is four additions in registers, each stored, instead of a
chain where every addition waited for the store before it to come back from memory
(`reflection_on_constants_folds_and_unrolls` went from 110 ms to 34 ms, with the next section).

**What a program can observe:** only the time. Every store is still made, so another thread or a later read sees
the same memory.

## A write to one attribute keeps what was read from another

A load or store of an object's attribute carries the attribute it reaches (its region), and two different
attributes are never the same memory. A store to one attribute therefore forgets, of what the block (or every path
into it) has already read or stored, only the loads of that same attribute and the loads that carry no attribute;
what was read from or stored into every other attribute stays known. A call, an allocation, a free, a copy of bytes
or a store that carries no attribute still forgets every load.

```spite
func step() {
    velocity_y = velocity_y - 9.8 * 0.016
    position_x = position_x + velocity_x * 0.016
    position_y = position_y + velocity_y * 0.016
}
```

`velocity_y` is read once: the store to `position_x` between its store and its second read no longer forgets it,
so the second read is the register the subtraction made.

**What a program can observe:** only the time. Every store is still made.

## An attribute a loop updates lives in a register until the loop ends

Every load and store of an attribute through an object whose class is known exactly where it is read (not a union,
a shape or a type parameter) carries the attribute it reads, its region (`Tally.total`; `--low-ir` prints it as
`in Tally.total`). Two regions never share memory: an object has one class, and two attributes of one class have
their own slots, so a store to `Tally.calls` cannot change what a load of `Tally.total` or `Counter.rounds` reads,
whichever objects the registers hold. A load or store the compiler wrote itself (a count, a list's buffer, a
singleton's lock) carries no region and may touch anything, except a list's count and buffer and a buffer's
storage, which carry the regions `List_of_Float._length`, `List_of_Float._buffer` and `Buffer.$storage`, and an
item of a list or vector of numbers, which carries the region of its class's items (`List_of_Float.[]`): items live
in a buffer's storage, never in an object's slots.

A loop in which every memory access carries a region, and which makes no call, allocation or other write of memory,
keeps each region it stores to in a register when all its accesses go through one register written before the loop
at one offset: the attribute is loaded once before the loop, each read inside is the register, each store writes
the register (narrowed to the attribute's width when the value might not fit it), and it is stored once at each
way out of the loop. It applies when the object is known to be there before the loop runs (the register is the
slot of a singleton made at start, the loop's first block reads through it, or nothing in the loop tests it) and
every way out leads only from the loop or only stops the program. In a program with threads it applies only to the
attributes of a singleton that takes its lock, since those are only touched while the lock is held, and to the
attributes of a class [no other thread touches](#an-attribute-a-loop-only-reads-is-read-before-it); any other
object's attribute is still loaded and stored on every pass. The regions a loop only reads are read once before it,
by the same rule.

A call, an allocation, a load or store that carries no region, the freeing of something the loop made, an exit or a
report that lets the program go on is allowed on a cold path of the loop: a block that does not run on every pass (it
does not dominate the way back to the loop's start) and is in no loop inside it. Each attribute kept in a register
is stored just before such an instruction and loaded again just after it, so what is called reads and writes the
attribute's memory as before and the loop goes on with what it left there. A list's growth (`rare.append(total)`)
and a call to a function that is not inlined are both such paths. A loop with such a path also keeps the attributes
it only reads in registers, loaded before the loop and again after each such instruction. In a program with threads
all this holds for the attributes of a class no other thread touches.

Two widenings of the rule that every access carries a region. Accesses at one offset of one register whose regions
differ (the branches a call through a union takes, `Circle.total` and `Square.total` at the same place) are one
place, kept in one register and stored without a region. And a loop whose every access goes through one register,
at offsets that do not overlap, keeps the places it writes in registers even when they carry no region (an object
reached through a shape, `counting.total`), when each such place is reached on every pass and the program has no
threads.

```spite
func advance() {
    var step = 0
    while step < 1000 {
        angle = angle + speed * 0.001
        if angle > 6.28318 {
            angle = angle - 6.28318
            turns = turns + 1
        }
        step = step + 1
    }
}
```

`angle` and `turns` live in registers for the thousand passes (`angle` in a decimal register), `speed` is read once
before the loop, and `angle` and `turns` are written once, after it, also when `advance` runs in a
[band](#a-loop-whose-passes-write-only-their-own-item-runs-in-bands).

```spite
func count_up(limit: Integer) {
    var step = 0
    while step < limit {
        total = total + step
        if step % 97 == 0 {
            rare.append(total)
            trim(_limit)
        }
        step = step + 1
    }
}
```

`total` lives in a register for every pass; it is stored before the list grows and before `trim`, which reads and
writes it, and loaded again after each.

```spite
func add(amount: Integer) {
    total = total + amount
    calls = calls + 1
    if amount > largest {
        largest = amount
    }
}
```

Called from a counted loop that [holds `Tally`'s lock](#a-counted-loop-of-calls-to-one-singleton-takes-its-lock-once),
`total`, `calls` and `largest` live in registers for the whole loop and are stored once when it ends
(`a_counted_loop_of_calls_to_one_singleton_takes_its_lock_once` went from 42 ms to 22 ms,
`thread_safety_for_singletons_the_cheapest_safe_form` from 8.4 ms to 2.1 ms).

The same holds when the object is the receiver of a function value the loop calls: a function value's function and
receiver are read and written as places of their own (`Spite.FunctionValue.address`, `Spite.FunctionValue.receiver`),
which no attribute shares, so `values.each(tally.count_value)` reads `tally` once before the loop and keeps
`tally.total` and `tally.large` in registers.

**What a program can observe:** only the time. A loop that stops the program halfway (a crash, an addition that does
not fit) leaves the attribute as it was before the loop, which nothing can read afterwards.

## A block nothing reaches leads nowhere

A block no path from the function's start reaches (an empty block left after a branch was decided, the making of a
singleton proven made) has no successors for the passes that follow blocks and for the register allocator: it is
no loop's back edge, it makes no value live, and it is not counted as a way into the block after it. Before, such a
block falling into a loop's body hid the loop from [what a loop does not change is computed
before it](#what-a-loop-does-not-change-is-computed-before-it), cut the values [shared across
blocks](#the-same-computation-in-a-block-is-made-once), and, laid out after the function's end and falling back
into the middle, made every value live into its successor live to the end of the function and counted every block
between as one loop deeper, so values that fit in registers were spilled. **What a program can observe:** only the
time.

## What a loop does not change is computed before it

A loop is found from each jump back to a block that dominates it. When the loop is entered from exactly one block
that only goes on to it, an instruction in the loop is moved to the end of that block when every register it reads
is written only outside the loop (or by an instruction already moved), it writes a register nothing else writes,
and it is a constant, an unchecked arithmetic, a copy, a decimal arithmetic or conversion, or an address. A load
moves too when it is in the loop's first block (which every pass runs) and nothing in the loop writes memory or calls
(a retain only blocks a load of the count), and an attribute's load under the wider rule of
[an attribute a loop only reads](#an-attribute-a-loop-only-reads-is-read-before-it). Each instruction moved runs once
instead of once per pass. A block no path from the function's start reaches is no part of any loop.

It does not apply to a function of more than 400 blocks or that waits, to checked arithmetic, divisions and
comparisons, nor to a load past the loop's first block that is not an attribute's, since a pass that leaves early
would not have made it. In a program with threads a load without a region never moves: another thread may write
what it reads, and a loop waiting for that write (`while not gate.is_open() { }`) would never see it and spin
forever; a load with a region moves only under the rule of
[an attribute a loop only reads](#an-attribute-a-loop-only-reads-is-read-before-it). A load the compiler knows never
changes and can always be made (the slot of a singleton made at start, an attribute of a steady one) moves from any
block of the loop, whatever the loop writes or calls.

## A remainder by a power of two tested against zero is a mask

`x % 2^k` read only by `== 0` or `!= 0` is `x` with its low `k` bits kept (`and`), signed or not: a whole number is
divisible by `2^k` exactly when those bits are zero. `if index % 2 == 0` is a `test`.

## An if that only adds or picks a value has no branch

An `if` with no `else` whose body only adds to (or takes from) a running number, or sets a variable to a value,
is run without a jump: the test becomes a mask of all ones or all zeros and the amount added is cut by the mask, and
a value picked is one conditional move (`test` and `cmovnz`, from a `Select` in the low representation that names the
test and both values). A test the processor cannot guess (`if point.down >= round` over points in no order) then
costs nothing when it is wrong. In a [loop that runs eight at a time](#a-counted-loop-over-numbers-runs-eight-at-a-time)
the pick is mixed in through the mask in every lane (`kept xor ((picked xor kept) and mask)`); a body that rewrites its
own test before the pick keeps that form too.

**When it applies:** to a body of at most twelve instructions reached only from its test, that only computes
(numbers, copies, loads through an object or address the code before the test already read), whose every checked
addition or subtraction adds to the variable it updates, and whose test is a comparison. A body that calls, stores,
divides, makes or lets go of anything, or that the test guards from a fault (a load through what the test checks),
keeps its jump, and so does a function that computes with decimals.

**What a program can observe:** only time. The body's sums still halt on overflow exactly when they would have:
an addition the test skips adds 0.

```spite
var biggest = 0
var index = 0
while index < 4 {
    var weighted = remainders[index] * weights[index]
    if weighted > biggest {
        biggest = weighted
    }
    index = index + 1
}
```

`biggest` is picked through the mask, with no jump.

## Blocks are laid out along the likely path

The generator writes a function's blocks in the order of their likely path rather than in the order the lowering
made them: after a block comes the block it jumps to, or the true side of its branch, and the false side is written
once the path that went the other way ends. A loop's exit comes after its body, and the body of an inlined call
right after its call. A jump to the block written next costs nothing, and a branch whose true side comes next is
inverted.

## Values live in registers

Every value of a function that does not wait lives in a machine register when one is free, and in its frame slot
otherwise. Liveness is found over the blocks (a value live into a block is live at the end of every block that
leads there, up to the blocks that write it), and each value lives in the stretches of the layout where it is
live: in each block, from the block's start (or its first write there) to the block's end (or its last read
there). A linear scan takes the values in the order they start and gives each a register that no value holding it
is live in any of the same stretches, so two values share a register in each other's gaps: a value read only in a
release or a report laid out after the loop does not hold its register through the loop's body.

- The registers given are the ones the target's calling convention keeps across calls
  ([the targets](ARCHITECTURE.md#the-targets)), on Windows x64 the seven `rbx`, `rsi`, `rdi`, `r12` to `r15`,
  saved in the frame by a function that uses them and restored at each return, and the three scratch registers
  `r10`, `r9` and `r8` (`r9` and `r8` not for a parameter, which may arrive in them) for a value
  none of whose stretches holds a call or an instruction that may call (an allocation, a free, a copy of bytes).
  A checked or dividing arithmetic does not count: its crash report calls the console only on the way to stopping
  the program, and it first copies any number it shows from a scratch register to the number's frame slot. `rax`,
  `rcx`, `rdx` and `r11` stay the scratch registers instructions work in.
- A value takes `r10` first when it is free over the value's whole life, then a kept register, then `r9` or `r8`.
- When no register is free for the whole value, a scratch register may hold it everywhere but the blocks where one
  of its stretches holds a call ([below](#a-value-leaves-a-scratch-register-only-around-a-call)).
- When no register is free, the value whose uses weigh least for how long it lives is spilled (of the new value
  and each value that is alone in the way on a register): each use or write weighs 32 to the power of how many loops
  hold it (at most 4), and the weight is divided by the number of instructions its stretches cover (plus eight). A
  value made and read at once keeps its register; one that lives across a whole loop and is read once in it goes to
  its slot, where each read is one load. A value spilled this way may still take a scratch register around its
  calls.
- A value spilled and given no scratch register lives in its frame slot for its whole life.

What a user can observe: nothing but time; a crash report reads its numbers from wherever the values live.

## Values whose lives do not overlap share a frame slot

A value's frame slot is not its own for the whole function: values whose lives do not overlap share one. Each value
is live from the first to the last position of its stretches ([above](#values-live-in-registers)), counting a write
nothing reads and a parameter's arrival at the function's start. A scan over the positions gives each value, when
its life starts, a slot freed by a value whose life ended at an earlier position, or a new one; the frame holds as
many slots as values were ever live at one position. A value read and written in one instruction holds both its
slot and the slot of the value it replaces, since both lives reach that position.

Every load or store of a slot happens where its value is live: a read, a write, a store around a call, a move on an
edge into a block the value is live in, a crash report's number. So two values that share a slot are never both
in it, and what each reads is what it last stored. A value with no life at all (written only in a block no path
reaches) takes the first slot, and asking for its slot anywhere a path reaches stops the compiler naming the
mistake. A function that waits (`resumable`) keeps one slot per value, since its frame is an object of its own.

It applies to every function. A function that inlined much keeps as many slots as it holds values at once, rather
than one per value it ever made: frames of hundreds of kilobytes become a few kilobytes, so deep recursion needs far
less stack.

What a user can observe: nothing but time and stack. A program that recursed deep enough to run out of stack may
now finish.

## A value leaves a scratch register only around a call

A value the scratch registers `r10`, `r9` and `r8` cannot hold for its whole life, because a call in one of its
stretches would overwrite them, is split at the edges of the blocks where that happens: it lives in a scratch register
in every block where none of its stretches holds a call, and in its frame slot in the blocks where one does. Where a
path goes from a block that holds it in the register to one that holds it in the slot, the register is stored to the
slot; the other way, the slot is loaded into the register. The moves sit at the start of the block the path enters
when nothing else enters it, at the end of the block it leaves when that block goes nowhere else, and otherwise on a
small piece of code out of the way that the branch jumps to and that jumps on. All the stores of an edge come before
its loads, and a value split this way has only the one register, so the moves never overwrite each other.

It applies when the seven kept registers are taken over the value's life, the value is not a decimal, and the uses
and writes the register saves weigh more than the moves (each weighed as 32 to the power of the loops that hold it,
at most 4, a move by the shallower of its two blocks). A loop whose rare path grows a buffer or a list then keeps its
counter and its bounds in registers on the path it takes every time, and stores them only on the way into the call:

```spite
func count_digits(text: String): Integer {
    var digits = Buffer(0)
    var index = 0
    var counted = 0
    while index < text.length() {
        var code = text.byte_at(index)
        if code >= 48 and code <= 57 {
            digits.append(code)
            counted = counted + 1
        }
        index = index + 1
    }
    return counted
}
```

What a user can observe: nothing but time. A crash report reads each number from where its value lives in the block
the check was in, and the stack a crash report walks is the same.

## A number turned into a decimal waits for nothing before it

Turning a whole number into a `Float` or a `Double` (`cvtsi2ss`, `cvtsi2sd`) writes only the low part of its
decimal register and keeps the rest, so the processor waits for whatever last wrote that register, often the
previous conversion, before it starts. The register is cleared first (`xorps`), which the processor does at once
and which ends that wait: a loop that turns its counter into decimals several times (`step % 4` into a `Float`)
no longer runs its conversions one after another across passes.

## A value spilled outside a loop lives in a register inside it

A value no register is free for over its whole life, so that it would live in its frame slot everywhere, is split
by loop depth instead: it takes a register (a kept one, or a scratch one when nothing in those stretches calls) in
the blocks of the deepest loop where it is read or written, and its slot everywhere shallower. Where a path enters
those blocks the slot is loaded into the register, and where it leaves them the register is stored back, with the
moves placed as for [a value that leaves a scratch register around a
call](#a-value-leaves-a-scratch-register-only-around-a-call). It applies when the uses and writes the register
saves in the loop weigh more than the moves on its edges (each weighed as 32 to the power of the loops that hold
it), and not to a decimal or to a value live across a vector loop. A counter of an outer loop read in an inner
loop full of other values then costs one load at the inner loop's entry instead of one per use in each pass.
When the deepest loop does not pay or has no register free, each shallower loop that holds a use is tried in turn,
from the deepest to the outermost, so a value read in an outer loop but not in its inner one still gets a register
in the outer loop.

**When it does not apply:** a build that swaps code (`--hot-reload`, `--repl`, `--repl-port`), which splits no
value: a value with no register free over its whole life lives in its slot, and neither this nor [a value that leaves
a scratch register around a call](#a-value-leaves-a-scratch-register-only-around-a-call) runs (D3746). Such a build
also runs no low pass at all ([ARCHITECTURE.md](ARCHITECTURE.md#the-low-passes-in-order)).

**What a program can observe:** only the time; a crash report reads each number from where it lives in the block
the check was in.

## A value that barely uses a loop gives its register to one that does

A value that holds a kept register for its whole life, read once on the way into a hot loop and once after it,
keeps the register through the loop's body, where a value the loop reads every pass then lives in its frame slot.
When a spilled value is [split by loop depth](#a-value-spilled-outside-a-loop-lives-in-a-register-inside-it) and
no register is free over the blocks it would keep, one value alone in its way on a kept register is split instead:
it gives up the register in those blocks (stored on the way in, loaded on the way out) and the spilled value takes
it there, when what the spilled value's uses save, less its moves, weighs more than the holder's uses in those
blocks and its moves (each weighed as 32 to the power of the loops that hold it). Not for a parameter, a decimal, a
value already split, one that took its operand's register, or one live across a vector loop; on each edge the
stores come before the loads, so the two never overwrite each other.

**What a program can observe:** only the time.

## A result takes the register of the operand it ends

A copy, a whole-number arithmetic other than a division, or a decimal arithmetic, that writes a register written
only there and reads, as its left operand, a value whose life ends at that instruction (nothing reads it after, on
any path), takes that operand's register when nothing else holding the register is live with it. The operation is
then made in place (`subss xmm6, xmm3` instead of `movaps xmm7, xmm6` and `subss xmm7, xmm3`, `add rbx, 1` instead
of a move first, a copy that is no instruction at all), and one register fewer is live at that point.

A register written in several places (a variable whose writes stayed one value) gets the same hint from one of its
writes: the first, in the layout, whose left operand's life ends there and does not go on into another block. The
allocator still gives the register one place for its whole life, so the hint holds only when that place is free
wherever the register lives and the operand is not live with it anywhere else; the representation is not changed,
so the passes that need a register written once still see each register as it was. It does not
apply to an operand that is a constant, an operand split between a register and its slot, a value and an operand of
different kinds (a decimal and a whole number), or a scratch register over a stretch that calls. A checked
arithmetic made in place that overflows takes its operand back before the crash report reads it, as it did when
the two were one value.

**What a program can observe:** only the time.

## Each write of a variable is a value of its own

In the cleaning, once copies are [read through](#a-copy-is-read-through-wherever-it-still-holds) and a
`Float`'s narrowing masks are gone, every register a function writes more than once is renamed: each write makes a register
of its own, and where paths that hold different ones meet, a join at the head of the block picks the one of the
path taken (the static single assignment form, joins placed on the dominance frontiers where the variable is
still read). A join then becomes copies at the end of each block that leads into it, before its jump or branch: a copy
there is dead on the branch's other side, which no read of the join's register is reached through. A block of
their own on the edge, where [the allocator's split moves](#a-value-leaves-a-scratch-register-only-around-a-call)
go, would be laid after the last block and jump back, which the passes after it read as a loop. Last, each copy whose two sides are never live at the same
point (in a block, a value read for the last time where another is written does not meet it) makes them one
register again, and the registers left are numbered from the parameters up.

A variable is then as many registers as it has separate lives: `var line = first` read in one place and
`line = second` read in another, with nothing reading the first after the second is written, are two values the
allocator places apart, so one can live in a register while the other is spilled, or each can take the register
free where it lives. A loop's counter, written before the loop and at its end and read in it, joins at the loop's
head and is one register again, as before.

It leaves out a function that waits (its values live in its frame), one with a vector loop, and a register some path
reads before anything writes it.

**What a program can observe:** only the time.

## A join's copies go before the comparison its branch reads

A block that ends in a branch on a comparison made just before it (`index < limit`, then `if` on its answer) gets the
copies of the joins it leads into before that comparison, not between it and the branch, when no copy writes what
the comparison reads or reads what it writes. The comparison then stays beside its branch, so the two are one
compare and jump: a copy in between made the comparison's answer a register of its own, written with `setl` and
`movzx` on every pass of a loop and holding a register through it.

**What a program can observe:** only the time.

## A copy's two sides share a register while they hold one value

Two registers a copy joins are made one even when both are live after the copy, as long as that copy is the only
place their lives meet: from the copy on they hold one value until either is written again, so one register serves
both. A loop's sum (`sum = sum + index % 7`) is a new register at the addition, copied back to the loop's register
at the end of each pass and read once more after the loop; with the copy before the loop's branch both sides were
live after it, so the sum lived in two registers and was moved on every pass. Now the addition writes the loop's
register in place, as it did before every write became a value of its own.

It runs once, after every other pass has shaped the function and just before the last liveness, so the proofs and
passes that need a register written once (the ranges that drop an overflow check, the placement of objects) still
see the sum's two registers apart. It joins only a copy of a value an arithmetic wrote once (a number worked out,
never an object), only where neither side was already joined this way, and only when no other write of either falls where both are live, so a value is never given a register another
value still needs.

**What a program can observe:** only the time.

## A read of the program's data is one instruction

A 64-bit load from the start of a piece of the program's data (a singleton's slot), whose address is made just
before it and read nowhere else, is one `mov` relative to the instruction (`mov rbx, [rip+...]`), or one `movsd`
into a decimal register, instead of a `lea` of the address into a register and a load through it.

**What a program can observe:** only the time.

## A value read from a singleton that never changes is read again rather than spilled

A value loaded from a singleton's slot that nothing changes once the singleton is made (a singleton [the entry class
makes](#a-singleton-the-entry-class-makes-is-never-tested-again) or one made before a loop, read after it is made) costs nothing to read again: reading it
from the data is one instruction, the same as reading a frame slot. When the allocator has to spill a value, such a
value weighs only its load, so it goes before any value whose reads would each become a load of its slot. A value
spilled this way is never stored: its load is not made where it is written, and each read reads the data again (on a
path into a block where it has a register, the register is loaded from the data rather than the slot).

**What a program can observe:** only the time; a crash report reads such a value from the data.

## A decimal leaves its register only where it must

A decimal no decimal register is free for over its whole life is split as a whole number is: it lives in a
decimal register in every block where none of its stretches calls and in its frame slot where one does ([around
its calls](#a-value-leaves-a-scratch-register-only-around-a-call)), or in a decimal register in its deepest loop and
its slot outside ([by loop depth](#a-value-spilled-outside-a-loop-lives-in-a-register-inside-it)), when what the
register saves outweighs the moves. A register `xmm6` to `xmm15`, which a call keeps, may hold it over stretches
that call; `xmm3` to `xmm5` only over stretches that do not. On an edge where its homes differ it moves through
`rax` (`movd`/`movq` and a store, or a load and `movd`/`movq`), the stores of the edge before its loads. Not for a
decimal live across a vector loop.

**What a program can observe:** only the time.

## A decimal constant gives up its register to a value

A decimal constant (`0.001`, a `Vector3`'s `1.0`) lives in a decimal register like any decimal. When a value needs a
decimal register and none is free, a constant whose register is held across that value's life gives it up: every
read of the constant then writes it from an immediate into a scratch register (`mov eax, imm`, `movd`) right before
the instruction that reads it, which costs two instructions off the value's chain, where the value would otherwise
be moved out to a general register and back on every use.

## A decimal lives in a decimal register

A `Float` or `Double` value of a function that does not wait lives in one of the processor's decimal registers
(`xmm3` to `xmm15`) when every instruction that writes it and every one that reads it is decimal maths, a decimal
comparison or conversion, a copy, a constant, a load, a store, a call's argument or answer, or a return (a
parameter too: it is moved into its decimal register as the function starts). Decimal
maths then works on those registers directly (`addss xmm6, xmm7`), with no move through a whole-number register
on either side. `xmm3` to `xmm5` hold a value whose interval holds no call (nor anything that may call); `xmm6` to
`xmm15`, which the Windows x64 calling convention keeps across calls, are saved whole (16 bytes) in the frame by a
function that uses them and restored at each return. A value used anywhere else (a parameter, an operand of
whole-number maths or of an address, a branch's condition) keeps a whole-number register or its frame slot; a value
read where a whole number is needed (a store, an argument) is moved there at that point. A decimal left over when
the decimal registers run out keeps its frame slot, never a whole-number register that whole numbers would need:
decimal maths reads it straight from the slot (`movss xmm0, [rbp-40]`) and a `Double` is written straight back, one
instruction each way instead of two through `rax` (a `Float` is still written through `rax`, so the slot's high half
stays zero for whatever reads it whole).

A decimal constant read only by decimal maths is a value of its own in a decimal register rather than an immediate
moved in at each use, and [a loop](#what-a-loop-does-not-change-is-computed-before-it) makes it once, before it
starts. A decimal comparison read only by the branch after it is the branch: `ucomiss` and a jump on its flags. For
`<`, `<=`, `>` and `>=` that is one jump (a comparison with a NaN is false on either side, as unordered compares jump
neither `ja` nor `jae`); `==` and `!=` jump on the parity flag first, to the false side for `==` and to the true side
for `!=` (a NaN equals nothing, itself included), then on the zero flag, so they make no answer either.

```spite
func scaled_sum(values: List<Float>, shift: Float): Float {
    var total: Float = 0.0
    var index = 0
    while index < values.count() {
        total = total + (values[index] + shift) * 1.5 + 0.25
        index = index + 1
    }
    return total
}
```

`total` lives in a decimal register for the whole loop: each pass is two additions and a multiplication on decimal
registers, and the item is moved in once.

**What a program can observe:** nothing but time; a crash report reads a decimal from wherever it lives.

## A decimal operation on constants is its answer

A decimal arithmetic or comparison both of whose operands are constants (each register written once) is replaced by
its answer in the folding the cleaning runs, wherever it stands: a `Float` or `Double` worked out from known values
inside a loop, which the evaluation at the start does not reach, is one constant before the loop instead of an
operation on every pass. The answer is computed as the evaluation computes it, at the operation's width; an
operation whose answer would be `NaN`, a division by zero or the square root of a negative number is left for the
run.

**What a program can observe:** only the time.

## A decimal constant is read from the program's data

A decimal constant moved into a decimal register is one `movss` (or `movsd`) from a copy of its bits in the program's
data, read relative to the instruction, instead of a 64-bit immediate moved into `rax` and then into the register;
the program keeps one copy of each constant. Zero (`0.0`, all bits clear) is no read at all: `xorps` clears the
register, which the processor does without waiting on what the register held.

**What a program can observe:** only the time.

## A decimal is read and written straight from memory

A load whose value lives in a decimal register is one `movss` (or `movsd`) from memory into that register, and a
store of a value in a decimal register is one `movss` (or `movsd`) into memory, instead of a move through `rax` and
a `movd` on the way. It applies to a 32-bit load into a `Float`, a 64-bit load into either, a 32-bit store of
either (the low 32 bits) and a 64-bit store of a `Double`, which are exactly the bits the move through `rax` gave;
a byte-swapped load or store still passes through `rax`. In `particles` each attribute read and written in a pass
is one instruction instead of two, and the value never crosses between the two register files.

**What a program can observe:** only the time.

## A test a dominating test already made is not made again

A branch on a comparison of two registers each written once (or a parameter), whose writes come before an earlier
branch that compared the same two registers the same way or the opposite way, is decided while compiling when
every path to it went through one side of that earlier branch: the block that side enters has no other way in and
dominates the later branch. The later branch becomes a jump to the side the earlier answer gives (`<` true means
`>=` false), and the comparison is left unread and goes.

```spite
func read_twice(values: List<Integer>, at: Integer): Integer {
    crash values[at]
    return values[at] * 2
}
```

The read in the `return` tests `at` against the count again only if the count was read again in between; when it is
the same register (nothing wrote the list), the second test is the first one's answer and is not made.

A comparison made in another block than its branch, one that dominates the branch (its answer kept in a register
written once), decides the branch itself: the branch becomes a jump to the side the earlier answer gives, and the
comparison is left for its other readers. The comparisons that decide are the same.

A decimal comparison is answered by the same comparison of the same two decimals (the same width), on either side.
Only `==` and `!=` are each other's opposite for decimals: a `NaN` makes `<` and `>=` both false, so the false side
of `x < y` says nothing of a later `x >= y`.

It does not apply to a register written twice (a loop's counter: its value at the later test may be another pass's),
or to a function of more than 2000 blocks.

**What a program can observe:** only the time; the crash the first test makes is the same.

The proof is [in PROOFS.md](PROOFS.md#a-test-a-dominating-test-already-made-is-answered).

## A bound a signed test already proved is not tested again

A read or write of a list's item tests its index against the count unsigned (`index < count` with both read as
unsigned, so a negative index fails too). When that test comes on the true side of a signed `index < count` of the
same two values (the loop's own test, `while index < values.count()`), with nothing writing either value in between,
and the index is never negative, the test is always true and is left out: the read goes straight to the item. The
index is never negative when every write of it is a constant of zero or more, a copy of such a value, or the sum of
two such values that cannot wrap (checked, or proven not to overflow; the library's wrapping sums do not count). A
signed `index >= 0` or `index < 0` of such an index is decided too (a `List.set_at`'s own check). The same holds
after an unsigned test of the same two values that already passed: the true side of an unsigned `index < count`, or
the false side of an unsigned `index >= count` (the test a `crash values[pick]` makes before the read it proves),
whatever the sign of the index, so `crash values[pick]` then `values[pick]` tests the index once, also when the
branch reads that test's answer compared with zero. A read `values[at + k]` is proven the same way by a test of
`at + m` against the count, `k <= m`, with `at` never negative and not written in between: in
`while at + 2 < values.count()`, `values[at]`, `values[at + 1]` and `values[at + 2]` are read with no test.

The tests are looked for twice in each round of cleaning: once early, and once more after the loop's invariant loads
have moved out of it and equal loads have been merged, since a loop's count read in its test and again in the read
(`bucket.count()` and `bucket[at]`) are two loads until then.

```spite
func add_up(values: List<Float>): Float {
    var total = 0.0
    var index = 0
    while index < values.count() {
        total = total + values[index]
        index = index + 1
    }
    return total
}
```

`values[index]` compiles to the load alone: the loop's test already proved the index is inside the list.

**What a program can observe:** nothing but time; an index the tests cannot prove is still tested and still halts
with the same report.

## An attribute a loop only reads is read before it

[What a loop does not change](#what-a-loop-does-not-change-is-computed-before-it) moves a load without a region out
of a loop only when nothing in the loop writes memory. A load with a
[region](#an-attribute-a-loop-updates-lives-in-a-register-until-the-loop-ends) moves when every write in the loop is
a store with a region and none of them is to the load's own region: two regions never share memory, so a loop whose
only writes are items of numbers (`into[index] = from[index] * 1.5 + offset`) still reads its lists' counts and
storages once, before it starts.

Such a load moves from any block that every pass runs through (one that dominates the jump back), not only the
loop's first block, when nothing in the loop tests the object it reads from: the object then holds the same value,
and is valid, on every path into the loop, so reading it a pass early cannot fail where the loop would not have. A
loop that tests the object (`if holder != null`, a `crash` on it) keeps the load where it is.

In a program with threads, a region of a class that work on another thread may touch keeps its load in the loop,
whatever the loop writes: a loop waiting for another thread (`while station.pumped() < 1000`) must see each new
value. Such a class is one with a function that a `Parallel` reaches by any chain of calls, or whose attribute such a
function reads or writes; the passes of a loop that
[runs in bands](#a-loop-whose-passes-write-only-their-own-item-runs-in-bands) do not count, since each band touches
only its own elements.

**What a program can observe:** nothing but time.

## Loops and functions start on a 16-byte boundary

The generator pads with no-operation instructions (of up to eight bytes each) so that every function starts at an
address that is a multiple of 16, and every block a later block jumps back to (a loop's head) at a multiple of 32,
the width the processor fetches each cycle: a loop's first 32 bytes are one fetch, whatever comes before it. A loop's body is then
fetched and decoded the same way whatever code comes before it, so a change elsewhere in a program no longer moves
a hot loop across a fetch boundary and changes its time. The padding before a loop head runs once each time the loop
is entered from above. **What a program can observe:** the time, and an executable a few bytes larger per loop.

## A loop tests its condition at the bottom

A loop's head that only tests (up to three comparisons, loads and copies, then the branch) is written a second time
at the end of each block that jumps back to it, so a pass ends with the test and a jump straight to the body instead
of a jump to the head and the test there: one taken jump per pass instead of two. The copy is made only where no
value changes its register on the way into the head or out of it, and the head itself is still there for the first
pass.

    var index = 0
    while index < count {
        total = total + index
        index = index + 1
    }

ends each pass with `cmp index, count` and a `jl` back to the sum. **When it does not apply:** a head that computes
(arithmetic, a call) or that moves a value between registers on its edges still jumps back to the test at the top.
The block written right after such a head and entered from it (the body the copied test jumps back to) starts on a
16-byte boundary, as the head starts on a 32-byte one, so the jump that closes each pass lands at the start of a
fetch block; the padding runs once, on the way in from the head.
**What a program can observe:** the time, and an executable a few bytes larger per loop.

## A block that only stops the program is written after the function

The generator lays the blocks out along the likely path (see [Blocks are laid out along the likely
path](#blocks-are-laid-out-along-the-likely-path)), and a block that can only stop the program (the call to a
crash's cold report and the stop after it) is never on it: when one side of a branch is such a block, the other side
is written next, and every such block is written after all the others. The test that guards it is one branch that
is not taken while the program runs on.

    func round_total(values: List<Integer>, picks: List<Integer>, round: Integer): Long {
        var total: Long = 0
        var index = 0
        while index < picks.count() {
            var pick = picks[index] + round
            crash values[pick]
            total = total + values[pick]
            index = index + 1
        }
        return total
    }

runs its loop as one straight run with the bound test of `values[pick]` jumping out to the report. **What a program
can observe:** nothing but time.

## A checked 32-bit sum works in its target's register

A checked 32-bit `+`, `-` (signed or not) or signed `*` is made in 32 bits straight in its target's register, its
overflow (or carry) flag is the check, and a signed result is then sign-extended in place; an unsigned one is
already zero-extended by the 32-bit operation. No scratch register and no move are on the path. When the target's
register held the left operand, the report's path undoes the operation (and extends the operand again) first, so
the report prints the operands as they were.

    var total = 0
    var index = 0
    while index < count {
        total = total + values[index] - index
        index = index + 1
    }

is `add r, value`, `jo`, `movsxd r, r` per operation. Making it in 64 bits and testing the low half beside the
chain instead (an extension, a compare and a jump, off the chain) was measured: it halves the wait in a chain of
sums (`arithmetic_is_checked_in_every_build` 37.8 to 31.1 ms) but costs an instruction more per operation, which
made `a_proven_read_tests_only_its_bounds` 64.5 to 69.9 ms and `singletons_made_on_first_use_never_counted` 11.7 to
13.3, so it is not built. **When it does not apply:** a 32-bit unsigned `*` uses the general form; a product whose
target held its left operand, and a target with no register, are made in a scratch register and moved.
**What a program can observe:** nothing but time.

## Constants are immediates, and a compare is the branch

A register written once by a constant (and that is not a parameter) is never written: each use is the constant
itself, as an immediate operand (`add r, 7`, `cmp r, 300000000`, `mov dword [r + 4], 1`) or loaded into the
register that needs it. A comparison read only by the branch right after it is no value at all: the compare sets
the flags and the branch jumps on them; a branch on a comparison made just before it (with only plain copies in
between) also jumps on the flags. A comparison with zero is a `test`.

## An address sum is the addressing mode

A load or store whose address is a sum written only for it in the same block (`base + constant`,
`base + index`, or `base + index * 1, 2, 4 or 8` with the product written only for the sum) uses the x64
addressing mode instead: `movsxd r, dword [base + index*4 + 16]`, and the sum and the product are not computed.

## Dividing by a constant is a multiplication

A division or remainder by a constant that is neither 0 nor -1 drops the checks for both, which cannot fail. By a
power of two up to 2^30 it is a shift (signed: with the rounding toward zero that `/` has) or a mask; signed, by any
other divisor from 3 to 2^31 - 1, it is a multiplication by a magic number worked out while compiling, a shift and a
sign correction. A signed divisor from -2^31 + 1 to -2 divides by its size and negates the quotient (the remainder
is the same, since it takes the sign of what is divided). An unsigned number of 32 bits or fewer divided by any
other constant from 3 to 2^31 - 1 is multiplied by `2^63 / divisor + 1` worked out while compiling, keeping the top
of the 128-bit product: exact for every such number. An unsigned 64-bit number divided by a constant `d` from 3 to
2^63 - 1 that is not a power of two is multiplied by `m = 2^(64 + l) / d - 2^64 + 1`, where `2^l` is the power of two
just above `d` (worked out while compiling, by long division on two 32-bit halves so no step overflows): the top of the
product is `t`, and the quotient is `(t + (x - t) / 2) / 2^(l - 1)`, two shifts, an addition and a subtraction, exact
for every 64-bit `x` (the remainder is `x - quotient * d`); by a power of two above 2^30 it is a shift or a mask; by a
constant of 2^63 or more (written as a negative `Long`) the quotient is `x >= d`, one comparison, and the remainder
`x` less `d` when it is. A multiplication by a power of two that is not checked is a shift.

```spite
func Sums(): Long {
    var total: Long = 0
    var index: Long = 0
    while index < 1000 {
        total = total + index % 7
        index = index + 1
    }
    return total
}
```

`index % 7` is no `idiv`: a multiplication, two shifts, two additions and a subtraction.

## A number never negative divided by a power of two is a shift

A signed division by a power of two must round toward zero, so a shift alone is wrong for a negative number: the
generator writes four instructions where the sign is not known (and a real division for 2^31 and above). Where
[the range of a register](PROOFS.md#the-range-of-a-register) proves the number divided is never negative, the
pass `power_divisions` writes the division as one shift right and the remainder as one `and` with the power less
one, for every power from 2 to 2^62, with no check (neither can fail).

```spite
func half_of(value: Float): UnsignedShort {
    return value.to_half_precision()
}
```

`to_half_precision` takes the float's bits apart with `/` and `%` by powers of two: the bits of a `Float` are
never negative, and the parts are tested against their ranges before the later divisions, so each one is a shift
or a mask, and `pattern / 2147483648` is a shift instead of a 64-bit `idiv`.

When it does not apply: a number whose bounds are not known where it is divided (a parameter no test bounds, a
`Long` loaded from memory, a difference the bounds cannot keep above zero), or a power above 2^62. What a program can observe:
nothing but time (`tests/divisions_by_powers` pins the answers, negative numbers' among them).

## A division and a remainder of the same two numbers are one division

The processor's `div` and `idiv` answer the quotient and the remainder together. A division followed at once by the
remainder of the same two numbers (or a remainder followed by the division), of the same width and sign, with a
divisor that is not a constant, is one division: the quotient is written from `rax` and the remainder from `rdx`. A
divisor that is checked is tested for zero once (and, signed, for -1 once: the quotient negated, halting when it does
not fit, and the remainder zero); the division that stops names the one written first, which is the one that would
have stopped first.

```spite
func digits(value: Integer, base: Integer): Integer {
    crash base > 1
    var rest = value
    var total = 0
    while rest > 0 {
        var digit = rest % base
        rest = rest / base
        total = total + digit
    }
    return total
}
```

`rest % base` and `rest / base` are one `idiv` on each pass. **What a program can observe:** nothing but time.

The two need not be written one after the other: a pass before the generator moves the second of the pair up beside
the first when both are in one block, nothing between them writes either number or the first's target, nothing
between them reads or writes the second's target, and the second cannot halt on its own (it is unchecked, or the
first is checked and halts on the same divisor first). `var digit = rest % base` then `total = total + digit` then
`rest = rest / base` is one division too (SpiteSpec `tests/divisions_apart`). Measured on
`a_proven_divisor_is_not_checked` (`amount / parts + amount % parts`): 56.9 ms to 29.0 ms, against 29.9 ms for naive C.

**Not built:** a pair in two blocks.

## A remainder by a constant after its division is a multiplication back

A division by a constant is a multiplication by its reciprocal and a shift, and so is a remainder, followed by a
multiplication and a subtraction. When a division and a remainder of the same number by the same constant (neither 0
nor -1, so neither can halt) are in one block, moved beside each other as in
[the pair above](#a-division-and-a-remainder-of-the-same-two-numbers-are-one-division), the remainder is computed from
the quotient: `value - quotient * divisor`, one multiplication and one subtraction, neither checked, since the
product is never larger than the value and the difference is the exact remainder.

```spite
func clock(seconds: Integer): Integer {
    var minutes = seconds / 60
    var rest = seconds % 60
    return minutes * 100 + rest
}
```

`seconds % 60` is `seconds - minutes * 60`. **What a program can observe:** nothing but time (SpiteSpec
`tests/divisions_apart`).

## A proven divisor is not checked

A division or remainder whose divisor's [range](#arithmetic-a-range-proves-is-not-checked) holds neither 0 nor -1
(`crash parts > 0` before `amount / parts`) is lowered unchecked: the generator writes no zero test and no -1 path,
only the division. A division of 32-bit numbers divides in 32 bits (`cdq` and `idiv ecx`), which is faster than the
64-bit `idiv`, whether it is checked or not. A divisor that is an attribute (`self.count`, `config.parts`) tested
not zero is lowered unchecked too, until anything is called, any attribute assigned or a loop's next pass, which
could change it (`crash count > 0` then `total / count`).

What a user can observe: only time; a divisor the range cannot prove is tested as before and halts with the same
report.

```spite
func shares(amounts: List<Integer>, parts: Integer): Long {
    crash parts > 0
    var total: Long = 0
    var index = 0
    while index < amounts.count() {
        var amount = amounts[index]
        total = total + amount / parts + amount % parts
        index = index + 1
    }
    return total
}
```

## An unchecked 32-bit sum is one instruction

A 32-bit `+` or `-` the compiler has proven cannot overflow (`index = index + 1` under `while index < count`), and a
32-bit bit operation (`&`, `|`, `^`) of signed numbers, is computed in place in its target's register in 64 bits,
with no sign extension after it: a 32-bit number is held sign-extended (or zero-extended, unsigned), and the 64-bit
sum of two such numbers whose true sum fits in 32 bits is already that same extended number, as is any bit operation
of two sign-extended numbers. The library's wrapping sums (`_wrapping_sum`) are left alone, since they may wrap.

**What a program can observe:** nothing but time.

## Arithmetic checks cost one jump on the hot path

Checked `+`, `-` and `*` jump on the overflow (or carry, unsigned) flag to the code that writes the report, which
is written after the function's blocks, out of the path that runs. A 64-bit operation works in its target's
register directly, undoing itself in the report's path when it overwrote an operand the report prints; a 32-bit one
works in 32 bits in its target's register and its overflow flag is the check (see [A checked 32-bit sum works
in its target's register](#a-checked-32-bit-sum-works-in-its-targets-register)). A division's zero check jumps out the same way.

## A dictionary hashes a key once, cheaply

The library's `Dictionary` keeps its keys and its values in two lists, in the order the keys were first set, and
over them a table of slots: a power of two of them, each the position of an entry and 32 bits of its key's hash,
never more than half full. Every `get_at`, `set_at`, `contains` and `remove_at` hashes the key once and walks the
slots from the one the hash names; a slot whose hash bits differ is passed without reading its key, so a key is
compared only where its bits already match. Growing the table moves each slot by the bits it keeps, so no key is
hashed again, and an empty dictionary has no table.

A `String` key is hashed by its bytes, eight at a time (one exclusive or and one multiply each, then the bytes
left over), and two keys are compared eight bytes at a time.

```
func count_words(words: List<String>): Dictionary<String, Integer> {
    var counts = Dictionary<String, Integer>()
    var index = 0
    while index < words.count() {
        var word = words[index]
        var seen = counts[word]
        if seen {
            counts[word] = seen + 1
        } else {
            counts[word] = 1
        }
        index = index + 1
    }
    return counts
}
```

When it applies: every dictionary. When it does not: the work around it; a read written twice
(`if counts[word] { total = total + counts[word] }`) still looks the key up twice. What a user can observe: the
time, one more allocation for a dictionary's table once it holds a key, and `remove_at`, which takes time in
proportion to the table, as the documentation says. `keys()`, `values()` and `to_debug()` answer in insertion order
as before.

## A dictionary keyed by numbers hashes the numbers

A key that is not text (a whole number, a `Boolean`, an enum value, an object) is hashed from its bits by one
multiply by 6364136223846793005, with no `String` made for it: the library's `Dictionary._key_bits(key)` has no
body, and the compiler answers the key's own register, so an object is hashed by its identity. A `Float` or a
`Double` is hashed the same way once `0.0` and `-0.0` are one key and every not-a-number is one key, the first one
stored being the key `keys()` answers. The slot is the top bits of the product, so keys that differ only in their
high bits (addresses, `Long`s) still spread over the table.

```
func squares(): Dictionary<Integer, Integer> {
    var table = Dictionary<Integer, Integer>()
    var index = 0
    while index < 1000 {
        table[index * 7] = index * index
        index = index + 1
    }
    return table
}
```

When it applies: every dictionary whose key is not a `String`. What a user can observe: nothing but the time.

## A number read from bytes is one load

`Buffer`'s big-endian reads and writes (`read_integer_big_endian_at`, `write_long_big_endian_at` and the rest, of
every width, whole or decimal) are one load or one store of that width with the bytes swapped in the register
(`bswap`, or a rotate by eight for two bytes), as a little-endian one is one load. The library declares
`_read_integer_big_endian_at(at)` and the rest with no body, and the compiler writes each one; nothing is copied to
read a number, where before each read made a `Buffer` of the bytes reversed.

```
func identity_of(record: Buffer, at: Integer): Integer? {
    return record.read_integer_big_endian_at(at)
}
```

When it applies: every big-endian read or write of two bytes or more. When it does not: the public read is still a
call that tests the bounds and answers `null` outside them. What a user can observe: no allocation for a read,
under `--debug-memory`, and the time.

## A dictionary written out and only read by literal keys is folded

A local made from a dictionary literal whose keys are all text or all whole numbers written out, whose values are
all literals of one kind, and that its function only ever reads with a key written out (`points["gold"]`), is
never made: each read is the value written for that key. The read keeps its type, a `T?`, so
`crash points["gold"]` and `if` narrow it as they would; after the `crash`, the read is the value itself. The
dictionary is built first, as written, and the high pass `high_optimization_passes/folded_dictionaries` takes it
out, so what the program may say is the same with and without it. A test of whether a folded entry is there (the
`crash` above, and the report it would print) is decided there too, so only the branch it takes is left.

```
func points_for(golds: Integer, silvers: Integer): Integer {
    var points = {"gold": 50, "silver": 20}
    crash points["gold"]
    crash points["silver"]
    return golds * points["gold"] + silvers * points["silver"]
}
```

`points_for` makes no dictionary and hashes nothing. A read of a key the literal does not have is known to be
`null` (the proof `literal_dictionaries`), so a `crash` on it is a compile error, and the dictionary of such a read is
kept. When it does not apply: a key or a value that is not a literal (`-5` included), any other mention of the local
(a key in a variable, a write, `count()`, passing it), a dictionary held in an attribute, and the interactive builds (`--repl`,
`--repl-port`, `--development`, `--hot-reload`), which keep the dictionary a reader can inspect. What a user can
observe: no dictionary, no allocation and no hashing for the folded ones, and nothing else.

## A serializer's keys are folded into its code

A `JsonWriter` or `JsonReader` given a `keys` map written out where it is set
(`writer.keys = {MeshRecord.attributes['minimum_level_of_detail']: "min_lod"}`) holds no lookup at run time: each
attribute's copy of `write_attribute` and `read_attribute` reads `keys[attribute]` as the text the map gives it, or
as `null` for an attribute the map leaves out, and the copy of an attribute without a key never names the map. The
map itself is still made, and the serializer checks only that it is not empty, so a serializer of the same class
made without a map writes and reads the attributes' own names. Every map set on the same serializer class must be the
same, set before the serializer is compiled, and never changed through an index; otherwise the program does not
compile. What a user can observe: nothing but the keys.

A map made at run time (filled in a loop, answered by a function, or a literal with a computed key or text) cannot
be folded, so the compiler gives the serializer class a key table of its own: one hidden `String?` slot per public
attribute of the serialized class that holds a value, named `keys.<attribute>`, which no program can write, set
to `null` by the class's defaults. Where such a map is set, the compiler copies it, then fills each slot from the
copy once and halts when the map holds a key the table has no slot for; each attribute's copy of `write_attribute`
and `read_attribute` reads its slot instead of a constant, so a record costs what the folded case costs. A
serializer class whose maps are all written out has slots nothing reads, which `untouched_attributes` removes.
What a user can observe: nothing but the keys, and that the copy keeps the keys the map held when it was set.

## A type crosses into C as its struct, in the frame

A `type` passed to a foreign function is laid out as the C struct of its attributes, in a room of the calling
function's frame (on the heap in a function that waits, freed after the call), with each attribute at its C
alignment; the call passes the room's address, and C's writes are copied back into the object's attributes when it
returns. A list of numbers passes the address of its own storage, so C reads and writes the elements in place. A
text answer (`_as_text`) is copied into a new `String`; a null pointer stops the program naming the function. What a
user can observe: none of it allocates in an ordinary function, and the object C changed holds C's values after the
call.

## The scheduler is written only for a program that makes work

The scheduler, the handle's functions and the table of calls in a row are low functions the compiler writes,
only when the program makes a `Concurrent` or a `Parallel`; a program that makes neither carries none of them,
not even an import. The table of calls a frame started and has not seen finish holds no fixed number: it starts
empty, grows by doubling when a call is started and every slot holds an unfinished one, and each time a site is
reached the finished calls are let go and the rest moved down in one pass, so a frame that starts a one-second
fetch each frame at 60 frames a second keeps about 60 (#617). A program without such a site has no table.
A thread's loop is found by its id: the program's first thread compares one word, and only another thread takes
the lock that guards the list of loops.

    var first = Concurrent(slow_read)
    var answer: Integer = first

writes `_scheduler_start` and `_scheduler_wait_for` for this program, and `Spite.Work_of_Integer._settled` for the
join; `--low-ir` shows them.

## A `Parallel` runs on a thread the program keeps

A `Parallel` (and each band of a banded loop, which the compiler starts with the same work node) hands its work to the program's thread pool, which the lowering writes as three low functions
(`low_intermediary_representation/lowering/pool_writing.spite`): `_pool_submit` queues the work's block for a thread
of the pool that waits for work and wakes it, or, when no thread waits, starts a new one with the block;
`_pool_worker` is every pool thread's entry, which runs a block's work, marks it done, wakes the joiners, and then
takes the next queued block or waits for one; `_pool_join` waits until a block is done. The pool is one zeroed
block of the program's data (its lock, its two conditions, the count of waiting threads and the queue), so it is
made by nothing: it is empty until the first `Parallel`, and a program that makes no `Parallel` (and no helper
thread for a blocking call) carries none of it, imports no thread function and allocates nothing for one.

    var total = Parallel(sum_of_squares)
    var answer: Long = total

hands `sum_of_squares` to a waiting pool thread (or starts the first one), and joins it where `total` is read. The
pool grows instead of being a fixed size, so work never waits for a thread to come free: a `Parallel` that joins
another, or one that waits on a socket for good, cannot keep the rest from running. A pool thread keeps its
small-block lists between works, so the blocks one work frees serve the next. Queued work holds a waiting thread
for itself; a thread that finishes and finds it queued takes it and hands the hold back, so the waiting thread
still counts as waiting and the pool never grows past the work that runs at once (bands started over and over
once grew it past 1024 threads).

**What a program can observe:** the time. A `Parallel` costs a lock, a queue entry and a wake when a pool thread is
waiting, and the start of a thread only when none is; the threads the pool started wait until the program ends.
A thread that cannot be started stops the program, naming `CreateThread`.

## The thread primitives are instructions of their own

What runs at once, how work is split, the pool, the scheduler and their queues are decided once for every system
(D4431): the high passes choose what runs in parallel, and the shared lowering writes the pool and the scheduler.
What a system does differently is only the primitives they are made of, and each is an instruction of the low
representation (D4432), so `--low-ir` shows where a program goes parallel and what its threads wait on:

| instruction | `--low-ir` | Windows | Linux |
|---|---|---|---|
| `StartThread` | `r5 = a thread running _pool_worker(r3)` | `CreateThread` | `clone` on a stack of its own |
| `JoinThread` | `join the thread r5` | `WaitForSingleObject` | a futex wait on the thread's identity |
| `ThreadPrimitive` `lock`, `unlock` | `lock r4`, `unlock r4` | an SRW lock | a futex word |
| `wait_on_condition` | `wait on the condition r6, giving back the lock r4 while it waits` | `SleepConditionVariableSRW` | a futex sequence |
| `wake_one_on_condition`, `wake_all_on_condition` | `wake one thread waiting on the condition r6` | `WakeConditionVariable`, `WakeAllConditionVariable` | a futex wake |
| `let_the_thread_go` | `let the thread r5 go` | `CloseHandle` | the thread's region is given back once it ended |
| `clock_ticks`, `clock_frequency` | `the clock's ticks into r7` | `QueryPerformanceCounter`, `QueryPerformanceFrequency` | `clock_gettime` |
| `processor_count` | `r8 = how many processors run threads` | `GetActiveProcessorCount` | `sched_getaffinity` |
| `pause` | `pause this thread for r9 milliseconds` | `Sleep` | `nanosleep`, or `sched_yield` for 0 |

No system's function name appears in the low representation for them; each generator writes its own system's form
(`generators/windows_x64/system_names.spite` names Windows'; Linux answers them with system routines). The passes
treat a primitive as a call of the system: it reads its operands, may write memory and is never moved, folded or
removed.

    var total = Parallel(sum_of_squares)

shows, in `_pool_submit`, a `lock`, the queue's stores, a `wake one thread waiting on the condition` or a
`a thread running _pool_worker`, and an `unlock`; `_pool_worker` waits with `wait on the condition`.

**What a program can observe:** nothing; the same machine code is written as before (`spite_spec` test
`thread_primitives_are_named_in_the_low_ir` reads its own `--low-ir`).

## A singleton is made on first use, by a function of its own

A read of a singleton is a load of its slot and a test that it is made; making it (the claim of the slot, the wait
for another thread making it, the constructor, the record for its `drop()` at exit) is a function of its own,
`_make_<Class>$<slot>`, written once for each singleton and called only when the slot is empty. A function that
reads a singleton is then small enough to be [inlined](#small-functions-are-inlined), and with the singleton's
attribute [read in place](#attributes-nothing-writes-are-rebuilt-where-read) an object that held it holds nothing
but its numbers, so it lives in registers.

```spite
var rules = Rules()
var number = 0

func weight(): Integer {
    return number % 7 + rules.base
}
```

A loop that makes a `Visit` and asks its `weight()` makes no object, counts nothing and calls nothing once `Rules`
is made (`singletons_made_on_first_use_never_counted` went from 0.53 s to 0.016 s on two threads).

**What a program can observe:** nothing but time. A singleton read through an attribute is made at its first read
instead of when the object holding it is made, which nothing tells apart, since making it does nothing a program
sees; `--debug-memory` counts the same allocations. A fault while making it reports as before.

## A singleton that holds nothing is a static object

A singleton class of the program with no attributes, no `drop()`, no `back` references, and a constructor and
defaults that take nothing and do nothing (or none at all) is one object written into the executable's data: its
class number and a count that never reaches zero. A read of it is the address of that object: no slot to load, no
test that it is made, no making function, no allocation and nothing let go at exit. Its functions are called on
that object as on any other, and a test of its class reads the class number as before.

```spite
singleton

func doubled(value: Integer): Integer {
    return value * 2
}
```

`Doubler().doubled(21)` is the address of a constant object and a call (or, inlined, one addition).

The high pass `high_optimization_passes/static_singletons` records the classes (`HighProgram.static_singletons`),
and the lowering writes the object once per class in the data and its address wherever one is made.

**When it does not apply:** a singleton with an attribute (even one only its defaults set), a `drop()`, a
constructor that takes arguments or has any statement, the entry class, and every singleton in a `--development`,
`--repl`, `--repl-port` or `--hot-reload` build, which is made on first use as before.

**What a program can observe:** one allocation fewer under `--debug-memory` for each such singleton the program
uses. Nothing else: making it did nothing a program sees, and it is never let go.

## Thread safety for singletons, the cheapest safe form

In a program that makes a `Parallel`, every singleton the work a `Parallel` runs can reach (following calls from
each function a `Parallel` starts) is made safe for threads in the first of these forms that holds for what its
functions do. A singleton no such work reaches gets none of them, and a program without `Parallel` gets none at all.

1. **Nothing, when it never changes after it is made.** No function of its own but its constructor (and the
   attribute defaults run while it is made) assigns its attributes, no other class assigns them, no shape write
   can reach them, and every attribute is a number, a `Boolean`, an enum, a `String` nothing calls a function on,
   or another singleton. Its functions are compiled as in a program without threads, so a small one is inlined.
2. **Atomics, when what changes is whole numbers or `Boolean`s and each function touches that state once.** Every
   function but the constructor reads one attribute, or writes one, or updates one with `attribute = attribute + x`
   or `attribute = attribute - x` (`x` reading none of its attributes), outside any `while`, and does nothing else
   with `this`; no other class writes its attributes. A read is one load and a write one store, which are atomic
   for an aligned slot. An update is a loop around one compare-exchange: it loads the attribute, computes the new
   value with its overflow check, and stores it only if the slot still holds what it loaded, so an addition that
   does not fit halts before anything is written and no two threads lose an update. A singleton a counted loop in
   the work would [hold for the whole loop](#a-counted-loop-of-calls-to-one-singleton-takes-its-lock-once) takes
   the third form instead.
3. **Its own lock, otherwise.** Each function of the singleton that touches its changing state takes the
   singleton's lock for its whole call: one that reads only numbers, `Boolean`s and enums of its own that nothing
   assigns after the singleton is made, and calls nothing that touches more, runs unlocked. A whole number or
   `Boolean` attribute that each of the singleton's functions writes at most once, outside loops and not again
   through another of them, is never seen half changed, so another class reads it with no lock (its writes from
   another class still take the lock). Inside the singleton's own functions every attribute, atomic on its own or
   not, is a plain number: its reads, writes and `attribute = attribute + x` are plain loads, stores and additions,
   never a locked instruction, since the lock already keeps every other thread out and an aligned store of eight
   bytes or fewer is never seen half written by a reader past it. A read or write of a changing attribute from
   another class takes the lock around it (around the whole statement for a write), and a counted one is counted
   before the lock is let go. The lock is a word in the singleton's slot holding the thread that owns it, with a count of how
   deep that thread holds it: a call by the owning thread only adds one to the count, a free lock is claimed with
   one compare-exchange, and a held one is retried after giving the processor up. The thread is read from the
   thread's own block (`gs:[0x48]`), not asked of the system.

**What a program can observe:** only the time. A function that took the lock and one compiled in the first two
forms run as if alone: a reader sees a value from before or after a call, never one half-way through it, and
every update counts.

```spite
var counter = HitCounter()
var settings = Settings()

func run(): Integer {
    var index = 0
    while index < 1000000 {
        var step = settings.step_size()
        counter.record(step)
        index = index + 1
    }
    return index
}
```

With `Settings` only set in its constructor and `HitCounter.record` a single `hits = hits + amount`, `run` reads
the step in place and adds with one compare-exchange, where every call took two locks before. Measured on
`thread_safety_for_singletons_the_cheapest_safe_form` (four `Parallel`s running `run`).

**Not built:** the readers' side shared by functions that change nothing outside a counted loop, a call between
two locked functions going to the unlocked body, and the walk made again after tree shaking (form 1 decided over the
whole program as written out).

Which singletons keep a lock, and in which form, is decided by the high pass
`high_optimization_passes/singleton_locks`, which records it for the lowering.

## A singleton only function values of another shape reach takes no lock

Which singletons the work of a `Parallel` reaches is found by following calls from each function it starts. A call
through a function value could call any function the program takes as a value, so it is followed into every such
function that can flow into the value called ([PROOFS.md](PROOFS.md#a-call-through-a-function-value-reaches-what-flows-into-it)),
so never into one of another shape: a function taken as a value only for another shape of call
(`amounts.filter(ledger.is_large)` takes a `func(Integer): Boolean`, while the work calls a `func(): Integer`) is
not reached through it, and a singleton nothing else in the work reaches takes no lock. The flow is worked out from
the whole program before any call is followed, so the order the functions are read in changes nothing; where it
cannot follow the value, the call is followed into every function taken as a value with its shape, and into every
function taken as a value when none is taken with it.

```spite
var ledger = Ledger()

func run(steps: List<func(): Integer>): Integer {
    var total = 0
    var index = 0
    while index < steps.count() {
        var step = steps[index]
        crash step
        total = total + step()
        index = index + 1
    }
    var amounts = [4, 12, 30, 7]
    var large = amounts.filter(ledger.is_large)
    return total + large.count()
}
```

**What a program can observe:** only the time (SpiteSpec `tests/unshared_ledger`). **Not built:** a call through a
value is still followed into every function of its shape taken anywhere in the program, not only those that can flow
to it.

## While no task runs, a singleton's lock is claimed with a plain store

Every thread a `Parallel` (or a helper for a blocking call) starts is counted in one word from just before it
starts until its work has returned and let go of what it held. A call that takes a singleton's lock and finds the
lock free and that count zero claims the lock with a plain store instead of a compare-exchange: with no task in
flight the program's own thread is the only one running program code, so nothing can claim the lock at the same
moment. A task started while the call holds the lock (by the call itself or anything it calls) finds the lock
owned and waits for it as usual, so it never sees the singleton half-way through a call, and starting a thread
publishes the plain store to it. This replaces the stack of skipped locks the language describes: the lock is
still taken, only without the atomic instruction, so nothing needs to be taken again when a task starts.

**When it does not apply:** in a program that makes a `ForeignCallback`, since C may call one from a thread of its
own that is not counted; there every free lock is claimed with a compare-exchange.

**What a program can observe:** only the time. Counting a task is one atomic addition when the thread starts and
one when its work ends, made only in a program where some singleton takes a lock.

```spite
var tally = Tally()

func add_many(count: Integer): Integer {
    var worker = Worker()
    var first: Integer = Parallel(worker.run)
    var index = 0
    while index < count {
        index = tally.add(index)
    }
    return index + first
}
```

With `Worker.run` calling `tally.add` too, `Tally` takes a lock; once the `Parallel` has been waited for, each `tally.add` claims and frees `Tally`'s lock with plain loads and
stores (`while_no_task_runs_a_singletons_lock_is_skipped`).

## A counted loop of calls to one singleton takes its lock once

A `while` outside a singleton whose condition is `counter < bound` or `counter <= bound`, whose last statement is
`counter = counter + n` with `n` a positive whole number written out and that assigns the counter nowhere else,
holds the lock of one locked singleton for the whole loop when every call in it is a call to that singleton's
functions answering a number, a `Boolean`, an enum or nothing, or to a helper of a class that is not a singleton
which answers one of those and calls nothing, makes nothing, has no loop and calls nothing in C (a `weight_of(index)`
that only computes: `singletons_a_parallel_reaches_take_a_lock` went from 18 ms to 5.9 ms), and nothing in it but
local `var`s and assignments
of plain values, `if`s, plain `crash`es and arithmetic. None of the singleton's functions it calls, nor anything

functions answering a number, a `Boolean`, an enum, nothing, or an object of a class that holds only such values
and has no `drop()`, and nothing in it but local `var`s and assignments of those values, reads of their number
attributes, `if`s, plain `crash`es and arithmetic. Letting go of such an object while the lock is held frees its
memory and runs nothing of the program, so `var transform = transforms.at(row)` followed by
`total = total + transform.across` holds `Transforms`' lock once for the loop, and the inlined `at$unguarded`
reads the item with no count (`a_singletons_reading_functions_do_not_exclude_each_other`, eight `Parallel`s reading
one `Transforms`: 136 ms before, 6.7 ms after). None of the singleton's functions it calls, nor anything
they call, may wait, start work, call through a function value or take another singleton's lock. The lock is taken
before the loop's first test and let go after its last, and each call inside goes to the function's body compiled
without the lock (`<function>$unguarded`), which is small enough to be inlined where the locked one was not.

It cannot hang: the loop ends on its own (its counter only grows, and an addition that does not fit halts), it
takes no other lock while it holds this one, and it holds it across no wait.

**What a program can observe:** only the time. Other threads calling the singleton wait for the whole loop instead
of for each call, which is one of the orders they could already run in.

```spite
var tally = Tally()
var rounds = 0

func count_up(): Integer {
    var index = 0
    while index < rounds {
        tally.add(index % 3)
        index = index + 1
    }
    return rounds
}
```

Four `Parallel`s running `count_up` each take `Tally`'s lock once
(`a_counted_loop_of_calls_to_one_singleton_takes_its_lock_once`).

A call in the loop to a singleton that takes no lock (one that never changes after it is made, or that no thread
reaches) does not count as a second singleton, so a loop may read settings from one singleton while it updates
another. And a singleton that would be made safe with [atomics](#thread-safety-for-singletons-the-cheapest-safe-form)
is given its lock instead when a counted loop in the work a `Parallel` runs would hold it: one lock taken per loop
costs less than one compare-exchange per call. In `thread_safety_for_singletons_the_cheapest_safe_form` each of the
four workers adds `settings.step_size()` into `counter.record()` a million times; `HitCounter` was updated with a
compare-exchange on every call, four threads fighting over one cache line (144 ms); now each worker takes its lock
once and adds with plain loads and stores (8.4 ms).

**Not built:** a loop that is not counted testing the task count once before it starts.

## A counted loop of reads shares its singleton's lock

A counted loop that [holds a singleton's lock](#a-counted-loop-of-calls-to-one-singleton-takes-its-lock-once) and
calls only functions of it that write none of its state (no attribute of the singleton, of a class it reaches
through its attributes or their type parameters, nor their items, followed through every call they make and every
`drop()`; a write on a path that ends the program, such as the report a failed `crash` builds, does not count) and
reach no other locked function holds the lock shared: it adds one to the singleton's count of readers, and
when no thread owns the lock it runs, or it takes the one back and retries after giving the processor up. The
readers of one singleton then run at once, each loop on its own thread. A function that takes the lock to change
the singleton claims it as before and then waits until no reader is left, so a reader never sees it half-way
through a change and a change never runs beside a reader. A thread that already owns the lock (a reading loop
inside one of its changing calls) takes it again as the owner. The count of readers is a word of the singleton's
slot, and only a singleton some such loop reads makes its changing functions wait for it.

```spite
func run(): Integer {
    var total = 0
    var row = 0
    while row < rows {
        var transform = transforms.at(row)
        total = total + transform.across
        row = row + 1
    }
    return total
}
```

Eight `Parallel`s running `run` read `Transforms` together; `insert`, called between ticks, waits for them
(`a_singletons_reading_functions_do_not_exclude_each_other`).

**What a program can observe:** only the time: readers run in an order they could already run in, and nothing they
read changes while they run. **When it does not apply:** a loop that calls a function writing anything, or one
reaching another lock, takes the lock alone; a single call outside such a loop takes it alone too.

## A call that only changes a singleton waits for the join

A band never runs a call that only changes a singleton: it writes the call down, and the thread that started the
bands makes the calls after they all end, in the order of the list's positions, so the singleton sees exactly the
calls running in order makes (D2210, D2211). The first such call is every taken `fallback`: it calls
`Spite.Asserts.failed(site, streams)`, which keeps the ring of the last 32 fallback sites a crash report prints.
`Spite.Asserts` is written as a plain singleton; the compiler picks this form for it, and its source stays naive.

```spite
func settle() {
    var corner = corners.first()
    fallback corner
    total = total + corner.weight
}
```

`shapes.each_settle()` runs in bands even though `settle` takes a fallback. Before, the ring was one singleton
written under its lock by every band (a third of a banded self-build's processor time spun on that lock, #435).

**Which calls.** A call whose receiver is a singleton (made with no arguments), whose function answers nothing and
is not a constructor, and whose arguments, at most two, are each a text written in the source, a whole number, a
`Boolean` or an enum. The band proof ([a call that only changes a singleton waits for the join](PROOFS.md#a-call-that-only-changes-a-singleton-waits-for-the-join))
accepts such a call where it refuses any other use of a singleton, so no band can read what the call changes; a
pass the number rule bands calls no singleton but the fallback ring, through its `fallback`s. The functions are
listed in `HighProgram.deferred_functions`.

**What the compiler writes.** Each band chunk opens a log (`_log_room` and `_log_open`: a 24-byte room in the band's
frame that the thread's slot points at while the chunk runs) and closes it into the chunk's place of a table kept
with the band's claims (`_log_close`); a band that runs its pass several times (a counted loop of one banded pass)
keeps a log per round, so the replay goes round by round as the loop as written does. The call inside the open
log goes to a band copy of the pass (`<key>$logged`): every function a band reaches that can reach such a call, read
from the lowered calls (a call through a function value counts as reaching every function taken as a value), is
lowered a second time with its calls to those functions renamed to their copies, and the call itself becomes
`<key>$logged`, which appends the call (its number, the singleton and two words) to the thread's log; a call equal
to the last one only adds one to its count. Code outside bands calls the functions as written, with no test added,
and band code records with no test (`lowering/band_copies.spite`). After the split returns, the driver replays the
table in chunk order (`_log_replay`), calling the real function, which takes the singleton's lock if anything else
needs it, and frees the logs. A chunk that makes no such call allocates nothing. Logs are blocks of 4096 bytes; the
routines are written by `lowering/deferred_writing.spite`.

**Nested bands and the lock.** A replay made inside another band's chunk goes through the copy of the replay
(`_deferred_replay$logged`) and is itself written to that chunk's log, so the order still holds. Since a band never runs the function, the walk of [which singletons another thread
reaches](PROOFS.md#which-singletons-another-thread-reaches) stops at it from a band: a singleton only bands call
this way keeps no lock at all. **When it does not apply:** a `Parallel` or overlapped work runs its calls as
written, so a singleton they reach keeps its lock for every caller. The compiler's own build is such a case: its
overlapped work takes fallbacks, so `Spite.Asserts` keeps its lock there, taken only while another thread runs.

**What a program can observe:** the time. A `--trace-fallbacks` build prints each fallback site when the call is
replayed, so its lines come in the same order, all at once when the loop ends (D2211). A crash in a band reports
the ring as replayed so far: the fallbacks of the loop's positions before the crash may be missing from it (D1747
already lets a banded crash report a later position first).

## A loop whose passes write only their own item runs in bands

`orbits.each_advance()` on a `List` of a class of the program runs on several threads at once, one band of the
list for each processor, when every pass writes only its own element: the compiler reads `advance` (and every
function of the class it calls) and finds that it writes only number attributes of the element and its own locals,
reads only number attributes of the element, its locals and literals, and calls only functions of the class that
take and answer numbers. Nothing else may appear in it: no member call, no index, no text, no object made, no
`crash`, no `switch`. There is no parallel form to write: the program
writes `each_advance()`, and when the compiler cannot prove the pass, the loop is the loop as written (the high pass
`high_optimization_passes/banded_loops`).

```spite
var angle = 0.0
var speed = 0.0
var turns = 0

func Orbit(seed: Integer) {
    speed = seed % 17 + 1
}

func advance() {
    var step = 0
    while step < 1000 {
        angle = angle + speed * 0.001
        if angle > 6.28318 {
            angle = angle - 6.28318
            turns = turns + 1
        }
        step = step + 1
    }
}
```

`orbits.each_advance()` over 100 000 orbits cuts them into one band per processor; the program's own thread runs the
first band and waits for the others, so whatever comes after the loop (`orbits.sum_turns()`) runs after every pass,
as written.

A pass may also make what it works with. When the number rule refuses a pass, the compiler tries a wider one
([passes that write only what they alone reach](PROOFS.md#passes-that-write-only-what-they-alone-reach)): every
object and list the pass makes is its own, so it may write them, call any function on them (the library's
`List` functions among them) and keep them in any attribute of its element; it may read anything nothing in the
pass writes (a shared table, its element's other objects), and it writes nothing else. `shapes.each_settle()`,
where `settle` fills a fresh `List<Corner>` from a shared `Weights`, adds up the corners and keeps the list and the
sum in its shape, runs in bands. A pass may take `fallback`s, and call any singleton function that only changes
its singleton with numbers and texts written in the source: those calls
[wait for the join](#a-call-that-only-changes-a-singleton-waits-for-the-join). A pass that reads a singleton, calls
a function value or writes anything its element only points at runs in order.

**What the compiler writes.** The library's `each_advance()` is a plain loop calling `_each_range_advance(start, end)`
over the whole list. For a proven call the pass replaces it with `_each_range_advance$bands(least, times)` on the
list's class, and builds `_each_range_advance$split(start, end, bands, times)` and `_items_held_once$bands()` beside
it. All three are IR the compiler writes, never Spite source. The driver reads the list's count and the processor
count (an intrinsic the compiler declares itself), caps the bands at 64 and at the count, uses one band when the
count is under `least` or an item is held by more than one slot, and calls the split over the whole list. The split
given one band runs `_each_range_advance(start, end)` `times` times. Otherwise it halves the bands, starts
the upper half on the pool with the IR's own work node (the `into_handle` conversion, as `Parallel`'s lowering
does), runs the lower half itself, and joins (the `join` conversion); each band then takes chunks of the list until
none is left ([a band that finishes early takes the next chunk](#a-band-that-finishes-early-takes-the-next-chunk)).
Which loops may band is proven in `pass_weights.spite`.

**When it pays.** A band costs handing it to a thread of the [pool](#a-parallel-runs-on-a-thread-the-program-keeps)
(the start of one the first time), so the compiler weighs the pass while compiling: each statement 1,
a loop's body times its bound (the literal it is counted to, or the number a named constant nothing writes holds,
`while round < _rounds`, or else 8), a call what its function weighs (a pass the wider rule proves is weighed through
every function it reaches, the library's included). A pass that
weighs less than 256 never runs in bands (it is bound by memory, not by the processor). For a heavier pass the
compiler writes the smallest count at which the bands pay, the count times the weight reaching a million; the loop
compares the list's count with it when it starts and runs in order below it.

**Why some of it is at run time.** A list may hold one object twice, and two bands would then write it at once, so
above that count the loop first reads each element's reference count (one load per element) and runs in order when
any element is held anywhere else too. How many processors there are (`GetActiveProcessorCount`, at most 64), how
many elements the list holds and who else holds them are known only when the loop runs; which functions qualify,
what they weigh and the count they need are decided while compiling. A program with no such loop carries none of
it.

**What a program can observe:** the time, and the same output. A pass whose checked arithmetic overflows still
halts the program with the same message, but the frames it reports are those of its band (the function the band
runs and the library's `_each_range_` loop), and when several passes would overflow, the one reported may be another
than the first in the list's order. Not in `--hot-reload`, `--repl` or `--development` builds.

## A counted loop of one banded pass runs its count inside each band

```spite
func advance_ticks() {
    var tick = 0
    while tick < 10 {
        orbits.each_advance()
        tick = tick + 1
    }
}
```

A `while` whose body is only a call that [runs in bands](#a-loop-whose-passes-write-only-their-own-item-runs-in-bands)
and the step of its counter (an `Integer` counted by one up to a literal) starts the bands once: each band runs all
ten passes of its own elements, one element after another, and the counter ends at the bound, as the loop would
leave it. It is built as an `if tick < 10` that runs the passes `10 - tick` times and then sets `tick = 10`
(`high_optimization_passes/banded_loops/pass.spite`, which passes `10 - tick` as the driver's `times`).
Each pass writes only its own element and reads nothing another pass writes, so an element's ten passes in a row
leave every element as ten rounds over the list would. Below the count at which bands pay, or when an element is
held elsewhere too, the rounds run over the whole list one after another, as written.

**What a program can observe:** the time; a checked operation that overflows reports its band's frames, as in any
band.

## A loop over a list's positions whose passes write only what they alone reach runs in bands

```spite
func optimized(low: LoweredProgram) {
    var index = 0
    while index < low.lowered_functions.count() {
        var function = low.lowered_functions[index]
        if low.is_selected(function.key) {
            var pass = Pass(function)
            low.lowered_functions[index] = pass.transformed()
        }
        index = index + 1
    }
}
```

A `while` that counts a name up by one from where it stands to a list's `count()`, takes the item at that
position first and steps the name last, runs in bands when every pass writes only what it alone reaches. This is
the form of each of the compiler's own per-function passes: nothing is written for it, the loop is the loop as
written (`high_optimization_passes/banded_loops/position_loops.spite`).

**What has to hold.** The list is a library `List` of a class of the program, read through names the loop never
assigns. The body, through every function it calls, is proven by
[passes that write only what they alone reach](PROOFS.md#passes-that-write-only-what-they-alone-reach) with the
item as the band's own: it writes the item, anything it reaches through the item's attributes and lists, and
whatever it makes (a fresh `Pass` and its scratch lists), and its only write to anything else is the item's own
slot (`list[index] = answer`). It reads anything nothing in the loop writes (`low.is_selected`), assigns no name
declared outside it but the counter, returns nothing, and takes no `fallback`: the fallback ring is one object
under a lock, and bands taking fallbacks by the million wait on it (a test pass that takes one per element used 35
times the processor time of running in order), so a pass that takes one runs in order until each thread keeps a
ring of its own.

**What the compiler writes.** The loop's body moves, as it is, into `<function>$band<n>(start, end, ...)` on the
same class, one parameter for each name it reads from outside; `<function>$band<n>$band_split` halves the
bands as the [bands](#a-loop-whose-passes-write-only-their-own-item-runs-in-bands) do, starting the upper half
on the pool, and each band takes [chunks](#a-band-that-finishes-early-takes-the-next-chunk) of the positions; the loop is replaced by a driver that counts the list, caps the bands at the processors (at most 64)
and at the positions left, runs in order below the count at which the bands pay (the work per band reaching a
million, and never under 64 positions, since the weights of passes that call through lists are rough and a small
list called often would start bands by the thousand), and leaves the counter at the list's count, as the loop
would.

**Why some of it is at run time.** Whether two items share something one pass writes is known only when the loop
runs. The proof records which classes and attributes the passes write through the item; when there are any, the
driver first calls `<function>$band<n>$held_alone(start, end, ...)`, which walks every item, and everything
reachable from it along attributes and list items that can lead to what is written, and asks that each object is
held exactly once (`_item_held_once`, `_is_held_once`, one load each). Any object held twice runs the whole loop in
order. Only what can lead to a write is walked: a pass that writes only its blocks never walks the instructions.
Every class that walk would visit is read before any walk is built, so a loop whose walk would have to follow an
attribute it cannot walk (a union or a function value) runs in order instead.

**What a program can observe:** the time, and the same output and bytes. A pass that crashes reports its band's
frames; when several would crash, the one reported may be another than the first in the list's order. Not in
`--hot-reload`, `--repl` or `--development` builds, and not in the standard library.

**When it does not band**, `--optimization-report` lists the loop under "Loops run in order" with what refused it
(`` a loop over the positions of a `List<Shape>` runs in order: it writes into a `List<Integer>` it does not own (in
`List_of_Integer._reserve`, reached from `Worker.tallied`) ``). Only loops of this shape that weigh enough for bands are listed.

## A walk given a named function runs in bands

`particles.each(settle)`, `particles.each_with_index(place)`, `var energies = particles.map(measured)`,
`map_with_index`, and the same four on a `Range` (`(0..count - 1).each(show)`) run in bands when the compiler can
prove the calls independent, by the proof a [loop over a list's positions](#a-loop-over-a-lists-positions-whose-passes-write-only-what-they-alone-reach-runs-in-bands)
uses. There is no parallel form to write and nothing to declare: the program writes the walk, and when the proof
fails it runs in order, as written (D184, D1758; spite_compiler#777, #778).

```spite
var energies = particles.map(measured)
particles.each(settle)
```

**What has to hold.** The function passed is named where the walk is written (`measured`, `simulator.measure`),
not a local holding a function value, and it takes exactly the element (and the index, for the `_with_index`
forms) and answers exactly what the list collects. The walked list is a library `List` whose elements are a class
of the program or a number, or a `Range`. Each call of the function is then a pass of a loop over the positions,
and the whole position-loop rule applies to it: it writes only what it alone reaches, reads anything nothing in
the walk writes, takes no `fallback`, and weighs enough for bands.

**What the compiler writes** (`high_optimization_passes/banded_loops/passed_walks.spite`). The walk is written out
as that loop, in the high representation only: the list and the function's receiver are read once into names of
their own (`walk$list1`, `walk$receiver1`), as the call read them once, and each position reads its element
(`_read_value`, or for a range `_value_at`, `from + position * step`, a function the compiler writes on `Range`)
and calls the function directly. A `map` makes its answer list first and fills it to the walk's count with the
first element's answer, computed in order; each later position then writes its answer into its own slot
(`set_at`), the only write outside the pass the proof allows besides the walked list's own slot. That loop is
handed to the position-loop banding, and only when it bands does it replace the call; otherwise the call to the
library's `each` or the compiler's `_map_to_` stays exactly as it was.

**When it pays.** As for any loop over positions: the function must weigh 256 or more, and the walk runs in bands
only from the count at which the work per band reaches a million (and never under 64 elements). Below it the driver
runs the positions in order.

**What a program can observe:** the time, and the same output and the same list. A crash reports its band's frames,
and of two calls that would crash either may be the one reported. When it does not band, `--optimization-report`
lists the walk under "Loops run in order" with what refused it (`` a `map` over a `List<Shape>` runs in order: it
writes into a `List<Integer>` it does not own (in `List_of_Integer._reserve`, reached from `Worker.tallied`) ``).
Not in `--hot-reload`, `--repl` or `--development` builds, and not in the standard library.

## A fixed-point loop revisits only the passes whose inputs changed

Built in production builds (spite_compiler#421); a build that can be inspected (`--development`, `--hot-reload`,
`--repl`) or traces fallbacks runs the loop as written, so a debugging build shows every pass. A loop that repeats one
pass over a list until no pass changes anything

```spite
changed = true
while changed {
    changed = false
    studied.each(read_item)
}
```

runs, after the first round, only the passes whose own entries, or the entries of a callee they listed, changed
since they last ran (D2270). The program writes the loop; the compiler proves from the code, on every compilation,
that a skipped pass would read the same values and write nothing new ([the five obligations](PROOFS.md#a-pass-whose-inputs-did-not-change-is-skipped-in-a-fixed-point-loop)).

**What the compiler writes** (`high_optimization_passes/fixpoint_worklists`, right after the proof): in place of
the loop, a list of stale items and a round that walks the list in order. The first round runs every pass. A pass
runs when its item is stale; before it runs, its item leaves the stale list and the flag is cleared; when the pass
sets the flag, its own item and every item whose entry of a relation the proof used (an attribute
`Dictionary<item, List<item>>` the passes list callees in) holds it become stale. An item later in the list runs in
the same round, an earlier one in the next, as it would have in the loop as written; the rounds end when nothing is
stale, and the flag ends cleared. Who lists whom is read from the relations when a pass changes, so a callee listed
during the loop is followed too.

**Why the output is unchanged.** Every pass that runs, runs in list order, after the same passes the written loop
ran before it, with the same values; a skipped pass is one whose item and listed callees set no flag since it last
ran, so by obligations (1) and (4) nothing it reads changed and by (3) nothing it leaves behind is read, and it would
have written only what is already there. The written loop ends after a round where no pass set the flag; the
worklist ends when no pass is stale, which is that round with its no-op passes left out.

**What a program can observe:** nothing but time, and one line of the fallback ring: a pass that may take a
`fallback` (5) writes the ring when it runs, so after a round that skipped a pass the worklist adds
`spite.skipped<TAB><file>:<line><TAB><function>`, which a crash report prints in place of the repeated fallbacks
of the passes it skipped. `--optimization-report` lists under "Fixed-point loops that run every pass" each loop the
proof refuses, with the first refusal of each obligation that fails
(`` a fixed-point loop over `studied` runs every pass each round: (1) `CalleeFacts.read_callee` reads entries of
other items told apart from its own by their separator alone, and no proof shows a key never holds it ``), and in
a build that can be inspected each loop it would run as a worklist. Not for the standard library.

## A band that finishes early takes the next chunk

The passes of a banded loop are rarely even: the compiler's per-function passes over a list of functions spend most of
their time on a few large functions, and a band cut as one fixed slice of the list would leave its threads waiting
for the one that drew them. So no band owns a slice. The loop cuts what is left of the list into chunks, eight for
each band, and every band takes the next chunk not yet taken, runs its passes, and takes another until none is left;
a band whose chunks were light simply takes more of them. For `functions.each_lower()` over 1,000 functions on 32
bands, each chunk is 3 or 4 functions, and a band that drew the one huge function runs it while the others share the
rest.

**What the compiler writes.** The driver (the `$bands` function of a walk, or the block that replaces a loop over
positions) reserves eight bytes of its own frame, sets them to 0 and hands their address to the split (the
intrinsic `_claim_room`, a `FrameRoom` and a `Store` in the lowering), with the chunk size: the positions left
divided by eight times the bands, and at least one. The split halves the bands as before, but each band, instead of
running a slice, adds one to the claim count (`_claim_next`, a locked `xadd`, the `AtomicAdd` the counts use) and
runs the chunk it names, from the first position plus the chunk size times the count before the add, up to the next
chunk or the end of the list, then claims again, and stops at the first claim past the end. Every position is run by
exactly one band, since each claim answers a different count. The driver's frame lives until every band is joined,
so the claim count does too. With one band (a short list, an item held twice) the split runs the whole list in
order, as before, and claims nothing. Nothing of it is a library class or written in Spite source: it is the IR the
pass writes (`high_optimization_passes/banded_loops/band_functions.spite`, `position_loops.spite`) and two
intrinsics the lowering writes (`low_intermediary_representation/lowering/intrinsics.spite`).

**Why the output cannot change.** The proof that lets a loop band (each pass writes only its own item and what it
alone reaches, [passes that write only what they alone reach](PROOFS.md#passes-that-write-only-what-they-alone-reach))
already allows the passes to run in any order and at once; which band runs a position, and when, was never part of
what a program sees. A counted loop of one banded pass runs all its rounds over each chunk, as a band ran them over
its slice.

**When it pays.** A claim is one locked add, about as dear as a count of a shared object, and a band makes one per
chunk; eight chunks for each band are 8 locked adds per thread against at least the million units of work the bands
already ask for, and they leave at worst one eighth of a band's share, or the heaviest single pass, as the tail
the other threads wait for.

**What a program can observe:** the time. As in any band, a crash reports its band's frames, and of two passes that
would crash, either may be the one reported. Not in `--hot-reload`, `--repl` or `--development` builds.

## Independent calls in a row run at once

Two or more declarations in a row, each `var name = receiver.function(arguments)`, where every call is proven quiet
work (the proof [calls that share nothing written](PROOFS.md#calls-that-share-nothing-written)) and no argument
reads a name an earlier one of them declares, run at once: every call but the last is started on the
[pool](#a-parallel-runs-on-a-thread-the-program-keeps) with the IR's own work node (the `into_handle` conversion,
as the bands start theirs), the last runs on the calling thread, and each started one is joined (the `join`
conversion) right before the first statement that reads its name, or that holds a `return` or a `crash`, whichever
comes first; a call that may halt is joined right after the run, so nothing the program does after it shows before
its crash. Nothing is written in the program: the high pass `high_optimization_passes/overlapped_work` rewrites
`var left = mixer.blend(3)` into a handle local `left$running` and a `var left` that joins it.

```spite
func blend(seed: Integer): Double {
    var total: Double = 0.0
    var step: Double = seed
    var index = 0
    while index < 1_000_000 {
        total = total * 0.999999 + step
        index = index + 1
    }
    return total
}
```

`var left = mixer.blend(3)` then `var right = mixer.blend(5)` start `left` on a pool thread and run `right` on the
calling thread.

**When it pays.** Each call is weighed as the bands weigh a pass, on the high representation (`work_weights.spite`:
each statement 1, a loop's body times its bound, the literal it is counted to, the number a named constant nothing
writes holds, or 8, a call what its function weighs), and the run is overlapped only when every call weighs at least a million, the work the bands ask of each
band they start. Otherwise the run stays in order, as written.

**Why the output cannot change (spite_compiler#222, D1747).** Quiet work shows nothing but its halt: it prints
nothing, touches no file, socket or process, records no fallback (a fallback writes the fallback ring and goes on),
reads only its arguments and its own locals, writes only its own locals, and calls only quiet work through `this`.
It may halt: a `crash`, whole-number arithmetic that keeps its overflow or divisor check, and a narrowing of one
number into another. Its answer is a number, so what the program reads after the join is the value running in
order gives, and nothing that runs meanwhile can be seen by it or change it. When overlapped work crashes, the first
crash that happens stops the program at once ([the first crash stops every thread](#the-first-crash-stops-every-thread)),
so of two pieces of work that would both crash, either one's report may be the one printed. Anything the proof
cannot show runs in order.

**What a program can observe:** the time, threads the pool starts, and which of two crashing pieces of work
reports. Not in `--hot-reload`, `--repl` or `--development` builds, and not in the standard library.

## The first crash stops every thread

A program that runs threads (the pool, the bands, a foreign callback) halts once, with one report: the first thread
to crash claims a gate and every other thread that crashes after it sleeps until the program ends (D1747). The gate
is eight bytes of state named `crash.gate` and the compiler-written function `_crash_gate`
(`low_intermediary_representation/lowering/crash_gate_writing.spite`): it compares and exchanges the gate from zero
to the calling thread's identity, returns when it won or already holds it, and otherwise sleeps for good. Every way
a program halts enters it first: the shared stop routine, a stop with values, a library that cannot be opened, a
halt the compiler writes (`MachineWriting.halted`), and `Spite.Fault.crashed`, the first line of every crash report,
before any of the report is written. A program with no thread writes no gate and pays nothing.

## A singleton the entry class makes is never tested again

The entry class's attribute defaults run before any other code of the program: a singleton they make on every path
(`var counter = HitCounter()` in the entry file) is made before the entry function starts. Every function that
cannot run before those defaults end reads such a singleton's slot without testing that it is made, and the load of
the slot is known never to change, so it moves out of loops and is shared across calls and writes. When the
singleton never changes after it is made (no function but its constructor assigns its attributes), the loads of its
attributes are known never to change too; so is the load of any one attribute nothing assigns after its singleton is
made (a number, `Boolean`, enum or object, not a text), however its other attributes change, so `settings.limit` in
a loop that also calls `settings.add(...)` is read once before the loop.

The functions that may run before the defaults end are found by following calls and function addresses from what
the program's start calls up to and including the defaults, the fault handler and every singleton's destroy at
exit; any function one of them reaches keeps every test. A function value is called only through an address taken
by code that ran before, so following the addresses taken is enough.

```spite
var counter = HitCounter()
var settings = Settings()

func ThreadSafetyForSingletonsTheCheapestSafeForm() {
    var rounds = count_on_four(1000000)
    var name = settings.name()
    var total = counter.total()
    console.print(name, total, "after", rounds, "rounds")
}
```

`Worker.run`, which reads `settings` and `counter` a million times on each of four threads, tests neither: the
loop reads the step once before it starts and finds the counter's slot once.

**When it does not apply:** a singleton made only by some paths of the defaults, or not by the entry class at all
(then [made on first use](#a-singleton-is-made-on-first-use-by-a-function-of-its-own) as before), and every function
the defaults, the fault handler or a destroy can reach. **What a program can observe:** only the time.

A quiet singleton (its defaults and constructor only assign its own attributes from pure values, in a program with
no `drop()`) read in a loop is tested once before the loop instead: making it earlier cannot be seen, and once made
its slot never changes, so the loop reads the slot once. This is not done in a `--debug-memory` build, where making
a singleton a loop that never runs would have made counts one more allocation (`singletons_made_on_first_use_never_counted`
went from 15.5 ms to 13.9 ms).

## A chain of `filter_` steps runs as one loop

`lamps.filter_is_lit().sum_brightness()` makes no list in between: when a `List`'s member template is called on
the answer of a `filter_` template (or of a chain of them), the compiler writes one function on the first list's
class, `_fused_is_lit_then_sum_brightness`, from the last template's body with its loop's step wrapped in an `if`
per `filter_`, and calls that on the first list (the high pass `high_optimization_passes/fused_chains`).
The last step may be `filter_`, `count_`, `any_`, `all_`, `sum_`, `each_`, `map_` or `find_by_`. A `map_` may
stand in the middle too: `items.filter_is_active().map_owners().filter_is_adult().sum_age()` is one loop over
`items`, `_fused_is_active_to_owner_is_adult_then_sum_age`, that names each item's owner in the loop
(`var item = fused_item_0.owner`) and filters and sums it there, with no list of owners made. After a `map_` the
last step is `count_`, `any_`, `all_`, `sum_`, `each_` or `map_` (a `filter_` or `find_by_` there answers the mapped
class, so it runs on its own list). A program sees only the order: each element's members run before the next
element's.

```spite
var total = lamps.filter_is_lit().sum_brightness()
```

calls `is_lit` then `brightness` on the first lamp, then on the second (`tests/list_chain_order`), and allocates no
list for the filtered lamps.

Measured on `template_chains_run_as_one_loop`: 102 ms before the `map_` joined the loop, 35 ms after.

The steps the fused call replaced are not compiled when nothing else calls them
([below](#a-function-only-a-replaced-call-reached-is-not-compiled)).

The fused loop reads the first list in place, so a chain is fused only when no member its steps run can change
that list ([a fused chain leaves its first list](PROOFS.md#a-fused-chain-leaves-its-first-list)). A member that may
append to it, remove from it or write its items keeps the chain step by step, each step on its own copy as written,
and the optimisation report lists it under "Chains run step by step" (`tests/fused_chain_changes_its_list`).

**Not built:** a `filter_` or `find_by_` after a `map_`, a passed function (`filter(f)`), chains on a
`Dictionary`'s values.

## A function only a replaced call reached is not compiled

A high pass that replaces a call ([fused chains](#a-chain-of-filter_-steps-runs-as-one-loop),
[bands](#a-loop-whose-passes-write-only-their-own-item-runs-in-bands),
[folded dictionaries](#a-dictionary-written-out-and-only-read-by-literal-keys-is-folded)) leaves the function that
call reached built. The high pass `high_optimization_passes/unreached_functions` drops each such function nothing
else reaches (no call, no object made with it, no function value, no question asked about it, no call through a
shape of its name), and then each function it called that is a template's copy or of the same class, under the same
test, so the executable carries only code the program can run.

```spite
var lamps = List<Lamp>()

func total(): Integer {
    return lamps.filter_is_lit().sum_brightness()
}
```

compiles `_fused_is_lit_then_sum_brightness` and not `filter_is_lit`, which nothing else calls.

**When it does not apply:** a constructor, `drop`, `to_string`, `to_debug` and the functions the lowering calls by
name (`_read_value`, `_settled`, `_attribute_defaults`) are kept, and so is a function another class's function
called that nothing else reaches. A class whose objects only a dropped function made keeps its layout. **What a
program can observe:** a smaller executable, and nothing else.

## A count or a list of names makes no function

`.functions` lists the `equals` a class is given ([reflection.md](../spite_documentation/reflection.md#a-class-and-an-instance-of-it)),
and making that `equals` writes a function: its body compares every attribute, and the compiler compiles it. A folded
`Folder.functions.count()`, `count_name_starts_with("check")` or list of the functions' names only needs to know the
class is given one, so it counts it, or adds its name last, without making it. The function is made where a program
reaches it: a call, `==`, a lookup by the name `equals` (`Point.functions["equals"]`), a walk over `.functions`, a
pattern selection `equals` fits, and the tables a class keeps while running. A lookup by another name makes nothing.

**What a program can observe:** nothing but time and size. The compiler's own folder check counts the functions of
every class of the compiler; making their 580 given `equals` made the compiler's `--check` 6 times slower
(spite_compiler#674), mostly through [the set proof](#a-list-used-as-a-set-keeps-a-hash-index), which read their
list comparisons as writes.

## A listed equals is built when something calls it

Listing a class's functions where the program runs (`tested.functions.values()`, a `Spite.Class` class object, a walk
over `.functions`) lists the given `equals` with the others, so the listing names it and describes its one argument.
Its body is built only when something reaches the function itself: a call, `==` that calls it, a `need` of a fact about
it. A listing that only shows it, or a run-time call that stops because `equals` takes an argument, builds nothing.

The body compares every attribute, and comparing them makes the `equals` of each attribute's class, the list and
dictionary comparisons and their lookups. Built for every listed class, they were compiled though nothing called them,
and the reflection classes' own `equals` read every field of `Spite.FunctionDeclaration`, `Spite.Argument` and
`Spite.Class`, so [a reflection field nothing reads](#a-reflection-field-nothing-reads-has-no-slot) found every field
read and kept them all: render's `physics_check`, whose `Test` walks every test class's `.functions`, took 2.7 times
as long to build (spite_compiler#674).

**What a program can observe:** nothing but time and size. The listing, the `equals` a lookup by name answers and the
answer of `==` are the same.

## A list of lists cleared and filled with new lists keeps their room

```spite
func group() {
    buckets.clear()
    var made = 0
    while made < 32768 {
        var bucket = List<Order>()
        buckets.append(bucket)
        made = made + 1
    }
}
```

A `clear()` of a list of lists followed by a counted loop (the counter a whole number, or declared just before the
loop from a literal, counted by one up to a literal) whose body only makes a new empty list of the item class and
appends it is one call, `List._renew_lists(wanted)` (`high_intermediary_representation/building/loops.spite`;
the compiler writes the function itself in `building/held_once_forms.spite`, never the library, D1735): every item only this list holds is emptied in place and kept, its storage with
it, in the slot the loop would have filled with a new list; an item held anywhere else is replaced by a new list,
and the items past `wanted` are let go. The loop then appends nothing more than it would have, and its counter
ends at the bound. The next fill appends into lists that already have the room they grew to, so no list is made,
grown or freed again. It is built as `if made < 32768 { ... } else { buckets.clear() }`, so a loop that would not
run leaves the list cleared, as written.

**When it does not apply:** anything else between the `clear()` and the loop (but a `var` of a literal), a loop
that does more than make and append, a list made with arguments or of another class than the items, a list of a
union or a shape. **What a program can observe:** the time, and fewer allocations under `--debug-memory`. An item
is let go at the same moment as before (the items of each emptied list in order, then the items past `wanted`), so
every `drop()` runs in the same order; nothing else holds an item that is kept, so nothing can tell it from a new
one. Measured on `a_list_of_lists_filled_again_keeps_each_lists_room`.

## An object let go before anything reads it is never made

```spite
func run(entity_count: Integer) {
    var entity = 0
    while entity < entity_count {
        var row = $row_type()
        fill_attributes(row, entity)
        system.update_each(row)
        entity = entity + 1
    }
}
```

A row made with `$row_type()` holds a new object for each attribute of a class (`Entity()`, `Position()`, ...) until
something assigns it; once `fill_attributes` is inlined and the row lives in registers, each of those objects is
made, put in the row's register, and let go when the fill replaces it, with nothing reading it in between. Such an
object is never made: its register holds null instead, and the release that would have freed it finds null and
does nothing (`low_optimization_passes/unread_objects/pass.spite`).

**When it applies:** to an object whose class frees nothing but its own memory (no `drop()`, no attribute it lets
go), when every register that may hold it, along every path from where it is made, is only copied, retained,
tested for null by a release, counted down and freed by that release, or passed to `_release`, and nothing but its
class, its count and its attributes is written into it. An attribute may be written only through the register the
object was made in, written once, with a value that is not the object itself: those writes are left out with it,
since nothing reads them (a default object whose constructor sets numbers is never made either). A read of any
attribute, a store of it anywhere, a comparison with anything but null, a call that is passed it, or an answer of it
keeps it made. **What a program can observe:** fewer
allocations under `--debug-memory`, and time.

## An object that outlives the function is not counted in it

```spite
func fill_position(row: $row_type, rows: List<Integer>) {
    row.position = Column<Position>().values[rows[1]]
}
```

A singleton the entry class makes is read from its slot with a load the compiler knows never changes (see [a
singleton the entry class makes is never tested
again](#a-singleton-the-entry-class-makes-is-never-tested-again)); so is an attribute of one that never changes.
What such a load answers is held by the slot or the singleton for the whole run, so a function that keeps it in a
local need not count it: every retain of the register (and of its copies) and every release of it are left out
together, and the release's test for null jumps straight past it (`low_optimization_passes/unread_objects/pass.spite`).
`Column<Position>()` read once per entity in a loop costs a load, not a count up and a count down.

**When it applies:** when every register holding the value is written only by that load or by copies of it, and
nothing but a retain, a release, a copy, a comparison, a read through it, a store through it (not of its count) or
a call that is passed it uses it. Storing it, answering it, freeing it or touching its count any other way keeps
every count. **What a program can observe:** only the time. The count of a singleton never reaches zero while the
program runs, with or without these, so its `drop()` runs at the same moment.

## Who holds an object is decided while compiling

The compiler works out, for the whole program, who holds each object it counts, and lowers the counts from that
instead of counting every place that names it. It is one analysis over the high intermediate representation
(`high_intermediary_representation/ownership/`), used by the lowering:

- **Uses** counts the reads of a name in a value or a statement: every kind of value is walked, and a kind it
  cannot see into (a question about a function's parameters) counts as read many times, so it can only stop an
  optimisation, never allow one.
- **Taken parameters** is the summary of every function: which of its parameters it keeps. A parameter is *taken*
  when nothing assigns it and its last read in the function is a top-level statement that reads it once and keeps
  it: it is assigned to an attribute,
  written into a list's slot past its end (`_write_value(_length, value)`, which is how `append` keeps its value),
  returned, or handed to a parameter another function takes (followed to the end, and worked out again until
  nothing changes). Its class must free quietly: no `drop()` in it or in anything it holds (no union, shape,
  function value or handle among its attributes and type arguments), so that letting it go at another moment than
  before can never be seen. A function that waits, blocks, is taken as a value, is a shape's member, is answered for
  each kind of number, belongs to a singleton, the entry class or `Spite`, or has a variadic parameter takes nothing.
- **The lowering** then decides each count: see [an object handed to the place that keeps it is not
  counted](#an-object-handed-to-the-place-that-keeps-it-is-not-counted) and [an item written back to the slot it
  came from is not written](#an-item-written-back-to-the-slot-it-came-from-is-not-written).

**Nothing of it can fail silently.** After the whole program is lowered, every call of a function that takes a
parameter is counted against the calls that handed it its count; a call written another way (one the compiler
writes itself, outside the ordinary call) is a fault of the compiler, which crashes on
`hands_the_count_it_keeps`, and a constructor that stores into slots it expects empty, called on an
object made with its defaults, crashes it too. A pass after lowering that leaves out the counts of a steady value
keeps them for a value handed to a call that takes it.

**What a program can observe:** fewer counts, the same balance of allocations and frees under `--debug-memory`, and
time. Nothing of it runs at run time: it is all decided while compiling, and a program with no such function carries
nothing of it.

## An object handed to the place that keeps it is not counted

```spite
func one_round(round: Integer): Integer {
    var items = List<Item>()
    var index = 0
    while index < 50000 {
        var owner = Owner((index + round) % 90)
        var item = Item(index % 1000, owner)
        items.append(item)
        index = index + 1
    }
    return items.sum_price()
}
```

`Item(new_price, new_owner)` assigns `owner = new_owner` as the last thing it does with `new_owner`, and `append`
writes its value into the slot past the end, so both take their parameter (see [who holds an object is decided while
compiling](#who-holds-an-object-is-decided-while-compiling)). A call of a function that takes a parameter hands it a
count: an argument the caller made (a new object, an answer) is handed as it is and not let go after the call, any
other argument is counted once before it. The function holds what it is handed like a local: assigning it keeps
that count, so the attribute or the slot takes it without counting it again, and if it is not kept, the function
lets it go when it returns.

The same holds for a local: a name whose last read in its block is a place that keeps it (an attribute, a list's
slot, a name declared or assigned from it, the answer of the function, a parameter a call takes) hands its count to
that place and is not let go when its block ends. Above, `owner` is handed to `Item` and `item` to `append`, so the
loop counts neither: each object is made with its one count, the one its holder keeps.

An attribute that a constructor assigns first, and whose default the constructor's copy of the defaults leaves out
(see [defaults the constructor replaces are never made](#defaults-the-constructor-replaces-are-never-made)), holds
nothing yet: it is stored without reading what it held and letting that go. So does the slot past a `List`'s end
that `append` writes: a list lets go of every slot it shrinks past and grows with empty bytes, so that slot is empty,
and the write is a store, with no load of what it held, no comparison and no release. The copy of the defaults made for such a
constructor now makes the objects it holds with their own constructors' copies too, so a default replaced inside a
default (the texts of each `DynamicLibrary` a `File` holds) is never made either.

**When it applies:** to an object of a class that frees quietly, held by a local of its block (or a parameter, read
in the function's own block), read exactly once in a statement that runs its value once (a `var`, an assignment, an
attribute assignment, a call, a `return`) and nowhere after it in the block, when no uncounted name was read from
it, outside a function that waits. **When it does not:** a name read again later, read in a loop it was not
declared in, in a `while` condition or inside an `if`, a class with a `drop()` in what it holds, a back reference, a
union, a shape, a nullable value. Then the place counts what it keeps, as before.

A class frees quietly when it is no singleton, has no `drop()`, and every attribute and bound type it holds frees
quietly: a number, a `Boolean`, an enum, an object of a class that frees quietly, or a union whose every member
does (#716: a `Box` whose `parent: Holder?` is `union Holder { Box; Shelf }` frees as quietly as one whose parent is
`Shelf?`). A shape, a function value or a handle may hold anything, so a class holding one does not. Moving a `Box`
with `remove_at(0)` and `append` 2,000 times took 11.0 ms with the union attribute and 0.4 ms with `Shelf?`: the
union one counted the name, counted it again in `append`, and let it go through the cycle collector's due count.
Both now take 0.4 ms.

**What a program can observe:** the same balance of allocations and frees under `--debug-memory`, fewer
allocations where a default inside a default is no longer made, and time. An object is freed at the same moment or,
when its holder lets it go before the block of the name would have ended, earlier; nothing it holds has a `drop()`,
so that moment cannot be seen (`defaults_the_constructor_replaces_are_never_made`: 9.9 ms before, 9.1 ms after).

The parameters a function keeps are found by the high pass `high_optimization_passes/taken_parameters`, and the
slots a constructor fills with a fresh object by `high_optimization_passes/replaced_defaults`; both record them for
the lowering. A function taken as a value, and one the compiler writes, takes nothing, since a call through its
address hands it no count; so a call that compile-time evaluation or `direct_calls` turns direct from a known
address hands nothing over either, as the call through the address did
(`tests/a_function_taken_as_a_value_takes_nothing`).

## An item written back to the slot it came from is not written

```spite
func step() {
    var index = 0
    while index < particles.count() {
        var particle = particles[index]
        particle.left = particle.left + particle.speed
        particles[index] = particle
        index = index + 1
    }
}
```

`var particle = particles[index]` holds the item without counting it when nothing after it in its block can
replace the slot ([a name holding an item or an attribute is not
counted](#a-name-holding-an-item-or-an-attribute-is-not-counted)). A write `particles[index] = particle` of that
very name back into the very slot (the same list path, the same index, which nothing between assigns) is not such a
replacement: the slot holds that object already. So the name is not counted, and the write is left out with its
test of the index and its comparison of what the slot held, since the read proved the index and nothing between
changes the list's length or its items. The loop above reads two numbers, adds them and stores one
(`an_item_written_back_to_its_own_slot_is_not_written`: 99 ms before, 29 ms after).

**When it applies:** to `list[index] = name` (`set_at` of the library's `List`) after `var name = list[index]`
proven by a `crash`, in the same block or nested in an `if`, a `while` or a block after it (the index then never
assigned in the rest of the block), with the list read from a name not assigned again, `this` or attributes, the
index a name or a whole number, and nothing in the block after the read (but that write) that may write an item of
a list of that class, its length or an attribute on the list's path. **When it does not:** a write outside the
read's block, through another path or index, of another value, or after something that may write the list; then the write
is made, comparing what the slot holds as before.

**What a program can observe:** only the time.

## A counted loop over numbers runs eight at a time

A `while` loop that steps a counter by one up to a bound, and whose passes only read and write numbers at the
counter's place in lists of numbers (a `List<Float>`, a `List<Integer>`, a list of objects kept as one array per
attribute, any storage a pass reaches as `storage + counter * size`), runs most of its passes in the processor's
vector registers: eight 32-bit numbers (or four 64-bit ones) per instruction, with two or four such groups in flight
at once. The pass that finds them is `low_optimization_passes/vector_loops/pass.spite`; it puts a vector loop in front of the
loop, and the loop itself is left as it was to run whatever passes remain (fewer than one group, or all of them when
the vector loop cannot run). The generator writes the vector loop with AVX2 instructions
(`generators/x64/vector_kernels.spite`).

A `--hot-reload`, `--repl` or `--repl-port` build finds no vector loop, and skips the other passes of the last run
over every function (leaving out counted constants, releasing in place, paired divisions, the last shaping, live
values and copy coalescing): the vector search took 60 of the 141 seconds a hot-reload build of a 2D shooter took,
and the last live values 180 of the Theseus mockup's 690; such a build is made to start fast, not to run fast (D3624).

**When it applies:** the loop's test is `counter < bound`, signed, with a bound the loop does not change; its body is
one straight run of blocks whose only branches are the tests that halt the program (a list's bounds check), each a
test `counter < limit` on a limit the loop does not change; every value the body computes is a sum, difference,
product, quotient or square root of decimals, a sum, difference, product, `and`, `or`, `xor` or shift by a constant of
whole numbers that cannot overflow, a comparison, or a conversion of a whole number or a decimal to a decimal; it reads
and writes memory only at `counter * size` past a place the loop does not change, `size` being the width of what is
read; and no value it computes is read after the loop, except the counter and the sums of the next section.

**What runs at run time, and why:** a few tests each time the loop is entered, before any vector instruction. The
first takes the smallest of the bounds and halt tests, so the vector loop runs only passes that cannot halt, and goes
straight on to the loop as written when fewer than one group of passes is left (a list of six items costs four
instructions); the pass that would halt runs in the loop as written and halts there, naming what it names today. The
second reads one byte the program's start set from `cpuid`, whether the processor has AVX2 and the system saves its
registers; a processor without it runs the loop as written. The third, when the loop writes one list and reads
another, tests that the two do not overlap over the passes about to run, since only the run knows which lists the loop
was given: a loop that writes the list it reads at the same place needs no test, and one that does overlap runs as
written.

**What a program can observe:** only time. Every number is computed by the same operation in the same order as in the
loop as written, so it is the same to the last bit; a halt happens at the same pass with the same report. A program
that has no such loop carries nothing of this, not even the `cpuid` test.

```spite
func scale_list(from: List<Float>, into: List<Float>, offset: Float) {
    var index = 0
    while index < from.count() {
        into[index] = from[index] * 1.5 + offset
        index = index + 1
    }
}
```

## A call that writes back what the slot already holds is not made

```spite
func take(index: Integer) {
    at = index
    crash pages[at]
    open = pages[at]
}

func put_back() {
    pages[at] = open
}
```

A call of a function whose whole body writes one attribute back into a list's slot (`pages[at] = open`, all three
attributes of the receiver) is left out when the call before it, on the same receiver and in the same block, ended
with `open = pages[at]` proven by its `crash`: the slot already holds that very object (or number), the index is in
range, and nothing has changed since. `desk.take(index)`, then `desk.open.words = desk.open.words + 1`, then
`desk.put_back()` makes the first two and not the third. The compiler reads the bodies of both functions while
compiling and asks of everything between the two calls, followed through every call it can reach, whether it may
assign the list, the index, the held attribute or the receiver's path, write an item of a list of that class, or
change its length (by the rules of [an attribute a call cannot assign is passed without
counting](#an-attribute-a-call-cannot-assign-is-passed-without-counting)).

**When it applies:** to a call with no arguments of a function whose body is only `list[index] = held` (the
library `List`'s `set_at`, with the list, the index and the value all attributes of `this`), after a call in the
same block on the same receiver (a name not assigned again, `this`, a singleton, or attributes) of a function of
the same class that never returns early and whose last statement is `held = list[index]`, proven, on the same three
attributes. **When it does not:** a call in another block, on another receiver, after something that may write any
of them, or a write-back function that does anything else; the call is then made.

**What a program can observe:** only time. The write it leaves out stores the object the slot holds, which counts
nothing and lets nothing go, and its test of the index could not fail.

## An attribute that only holds an item of its holder's list is not counted

```spite
singleton

var pages = List<Page>()
var open = Page(0)
var at = 0

func take(index: Integer) {
    at = index
    crash pages[at]
    open = pages[at]
}
```

An attribute of a singleton that is only ever given an item of a list the same singleton holds (`open =
pages[at]`, proven by its `crash`) holds that item without counting it: the list holds it already, and nothing in
the program can make the list let it go while the attribute points at it. `take` then stores the item and
neither counts it nor lets go of what `open` held before, and the singleton lets go of `open` when it ends.

Its default is then never made either. The compiler proves that the default can never be read: every read of
`open` in the program comes after a write of it, in its own function or in every caller of that function (a call
of a function that always writes it, as `take` does, counts as a write), worked out over the whole program to a
fixed point. A function that may run first (the entry function, a constructor, the defaults, a function taken as
a value or reached through a shape) counts as having no write before it. The default `Page(0)` must be quiet (see
[defaults the constructor replaces are never made](#defaults-the-constructor-replaces-are-never-made)), so that not
making it cannot be seen. Here nothing it reads is new: a default `Page(flag)` whose constructor calls `given.raise()`
on the flag it is handed is made, since a call is quiet only on an object the making itself made
([PROOFS.md](PROOFS.md#a-quiet-value-changes-nothing-handed-in-and-never-halts)).

**When it applies:** to a non-nullable object attribute of a singleton of the program (not generic, not the entry
class) whose class frees quietly (no `drop()` in it or in what it holds), when every write of it outside its
default is `attribute = list[index]` in a function of the singleton, proven, all from the same list attribute of
the singleton; that list attribute is assigned only by its default; no function the program compiles writes or
forgets an item of a list of that class except `append` and `set_at`; every `set_at` on a list of that class is
`list[index] = attribute` on those two attributes; no shape writes a member of either name; the program makes no
work on other threads; and no reflection names either class. **When it does not:** the attribute is counted as
before.

**What a program can observe:** one allocation fewer under `--debug-memory` (the default), and time. Every object
is freed at the same moment as before: the list held each item the attribute pointed at for as long as it pointed
at it.

It is decided by the high pass `high_optimization_passes/lent_attributes`, which records each such attribute in the
layout.

## An object only its holder holds lives inside it

```spite
var price = 0
var owner = Owner(0)

func Item(new_price: Integer, new_owner: Owner) {
    price = new_price
    owner = new_owner
}
```

When an attribute's object can only ever be held by the one object that holds it, its bytes are laid inside the
holder: `Item` grows by the size of an `Owner` (its header and its numbers), `item.owner` is the address of that room
instead of a load, and writing it copies the numbers of the new `Owner` into the room and lets the new object go.
An `Owner` made only to be handed to `Item` is then made in registers (see [objects that never leave their function
live in registers or the frame](#objects-that-never-leave-their-function-live-in-registers-or-the-frame)), so making
an item is one allocation instead of two, and reading `item.owner.age` is one load from the item
(`defaults_the_constructor_replaces_are_never_made`: 9.1 ms before, 6.4 ms after, half the allocations;
`template_chains_run_as_one_loop`: 22.6 ms before, 18.2 ms after). The room's header holds the class and a count no
release brings to zero, so the code that reads an `Owner` is the code that reads any `Owner`.

The decision is made for the whole program while compiling (the high pass
`high_optimization_passes/embedded_attributes`),
from the functions the program can reach (a function made from a template only when something calls it):

- the held class is the program's own, holds only plain numbers (no object, text, nullable value or type argument),
  has no `drop()` and fills no shape; the holder is the program's own, not a singleton, the entry class or generic,
  and fills no shape;
- the attribute is written only by the holder's defaults with a new object of the class, or by a constructor,
  outside any `if` or loop, from a parameter it takes (see [an object handed to the place that keeps it is not
  counted](#an-object-handed-to-the-place-that-keeps-it-is-not-counted)) and reads nowhere else, when every call of
  that constructor hands it a new object: made in the call, or a local made in the same block and read only there;
- every read of the attribute is a part of it (`item.owner.age`, `item.owner.age = 3`, or a call of a function of
  the class that uses `this` only for its own attributes), or a name declared from it in a block that uses the name
  only that way and in which nothing can write the attribute, the list slot or any attribute on the path it was
  read through;
- no reflection names either class.

**When it does not apply:** anything else refuses the attribute, which stays a counted pointer as before: a read of
it kept anywhere (a list, another attribute, an answer), compared, passed to a function, copied with `copy()`, a
second holder for one object, a class with objects or texts in it.

**What a program can observe:** fewer allocations under `--debug-memory` (the object inside its holder is not one),
and time. Nothing can tell the room from a separate object: nothing else ever holds it, so nothing can see it outlive
its holder or be shared. If a write into the room is ever given an object that is not new, the compile stops with
"'...' holds its object inside it, but a value written into it is held elsewhere too: this is a fault of the
compiler".

The vector loop runs while `index` is below both `from.count()` and `into.count()` (the bound of the write's check),
sixteen items per pass; the loop as written finishes the last fifteen or fewer.

## A sum over a loop is kept in lanes

A loop of the last section that keeps a running total (`total = total + term`, or a chain of such additions and
subtractions into one variable read nowhere else in the loop) keeps one partial total per lane, starting at zero, and
adds the lanes and the total the loop started with once at its end. For whole numbers this is the same answer in any
order. A sum whose additions cannot overflow (the ranges of the first section prove it, such as a `Long` total of
`Integer` items) is added in lanes of its own width. A sum that keeps its overflow check is added in 64-bit lanes,
which cannot overflow, beside the sum of the terms' sizes; at the end, if the total it started with plus that sum of
sizes fits the total's type, no partial total along the way could have overflowed, and the sum is kept. Otherwise the
vector loop's work is thrown away and the loop as written runs every pass, halting where it would have halted. Such a
loop must not write memory, so throwing its work away loses nothing.

**What a program can observe:** only time.

## A decimal sum is split into lanes only where every partial sum is exact

Adding decimals in another order can change the answer, since each addition rounds. A decimal total is kept in lanes
only where the compiler proves, while compiling, that no addition rounds: every term is a multiple of one power of
two, `2^e`, no larger than a bound `B`, and the total the loop starts with is such a multiple too; then every partial
total, in any order, is a multiple of `2^e` no larger than the starting total plus `B` per pass, and while that is
below `2^24` multiples (`2^53` for a `Double`) every partial total is exact, so every order gives the same bits. The
bound becomes the most passes the vector loop may run; the loop as written runs the rest in order from the exact total
the vector loop reached, which is the total it would have reached itself.

The proof (`low_optimization_passes/vector_loops/exact_sums.spite`) follows every decimal through the whole program:
a literal is its own multiple and size; a whole number of a known range made a decimal is a multiple of one; a sum,
difference or product of two exact decimals is exact while it fits, with the multiple and size that follow; a
parameter holds what every call passes it; and a decimal read from a list holds what every write to a list of that
type, anywhere in the program, stored (and zero). A list filled from bytes, or written through anything the proof
cannot follow, proves nothing, and neither does a decimal a call answers.

The facts are found by rounds over the program, each function spread until its own facts stop changing, until a
round changes nothing (#425). They end, with no round limit: a fact only grows (from nothing, to a range, to
unknown), and a range that grows moves each end it widens out to the ladder `0, ±1, ±3, ±7, ..., ±(2^k - 1)`, or
lowers its exponent. An end moves out at most 61 times between two lowerings (a known range stays below `2^60`
multiples, so the magnitude of an end stays below `2^60`), the exponent lowers at most 60 times (each lowering at least doubles the largest multiple), and
there are finitely many registers, parameters and list types. A counter (`index = index + 1`) so reaches the whole
32-bit range in about 33 changes, and a register only 32-bit arithmetic writes holds that range at most.

**When it does not apply:** a term that may round (a division, a square root, a product too large to be exact, a
decimal read from a file), a starting total that may be `-0.0`, or a total the proof cannot follow keeps the loop's
order: the loop still runs in lanes if it has no such total, and runs as written if it has.

**What a program can observe:** only time; the answer is the same to the last bit.

```spite
func scaled_sum(values: List<Float>, shift: Float): Float {
    var total: Float = 0.0
    var index = 0
    while index < values.count() {
        total = total + (values[index] + shift) * 1.5 + 0.25
        index = index + 1
    }
    return total
}
```

With `values` filled by `(index % 64) * 0.25` and `shift` a whole number below 8, every term is a multiple of `0.125`
no larger than `34.375`, so up to 61007 passes run in lanes and every partial total is exact.

## Build settings are constants

A read of a `Build` field (`build.serve`, `build.target_operating_system`) is the field's value written into the
program: the value given on the command line (`--serve`, `--workers=3`), or else the field's declared default. A
condition on it is decided while compiling, so only the branch that applies is built, and nothing is read when the
program runs.

**When it applies:** to a `Boolean`, number or `String` field, read through a `Build` binding
(`var build = Build()`), whose value is given on the command line or whose default is a literal or arithmetic on
literals (`-3`, `0.5`, `2 * 60`, D1406) or another field of the same type (`var attempts = retries`, the other
field's constant, D1664), in every build but a `--hot-reload`, `--repl`, `--repl-port` or
`--development` one, where the program reads the field while it runs, so that a reload can change it. The
standard library's own reads of a field its own `Build` declares (`build.hot_reload` in `Reload`) stay constants
in those builds too (`tests/hot_reload_keeps_library_options`). A default
written as arithmetic is the expression itself in place of the read, which the evaluation of constants folds.

**When it does not apply:** a field whose default reads anything else (a call, another field) is read from the
singleton as before, since evaluating it at each read could run it more than once. Writing a field is refused
("'build.serve' is a setting decided while compiling ..."), since a read would never see the write
(`tests/build_constant_defaults`).

**What a program can observe:** only time and size: the branch not taken is not in the executable
(`tests/build_folding`).

```spite
var console = Console()
var build = Build()

func Serve() {
    if build.optimized {
        console.print("an optimized build")
    } else {
        console.print("an ordinary build")
    }
}
```

## Identical functions are folded into one

Once every other low pass has run, the compiler compares the functions it is about to write, instruction by
instruction and field by field, and keeps one of each group that is the same: two instances of a generic class over
classes of the same layout (`Column<Position>` and `Column<Velocity>` when both hold the same attributes), two classes
with the same helper, two versions of one package. Every call, function value and thread start then goes to the one
kept, and the others are not written. A call compares by the function it reaches once folded, and a call of the
function itself as "itself", so two functions that each call themselves fold together, and so do their callers in a
second round. An overflow check inlined from a function compares by the function it names once folded too, so two
typed copies that inlined two folded copies of `List.append` fold (`tests/typed_copies_alike_are_one`), and an
overflow there is reported in the kept copy.

**When it applies:** to every function of an ordinary build. Where the executable reports places (a native fault's
report or a crash's call lines), each function's place and each block's place are compared too, so only functions of
one place (the instances of one generic function) fold.

**When it does not:** a function that differs in an instruction, a constant, an offset, a data label or a class number
is kept; so is a function that can be resumed, one a proof left facts on, and the entry. The copies the compile-time
evaluation makes of one function for each known closure it is passed (`count_where$known0` to `$known19` for a
`count(is_current)` in an unrolled loop) fold back into one, and so do the free functions of classes that hold
nothing counted (`_free_Long`, `_free_Integer` and the rest). Two functions that only
call each other do not fold (folding goes by rounds from functions that are equal already). A `--hot-reload` build and
the REPL fold nothing, since each function there must be replaceable on its own.

**What a user can observe:** nothing a program prints. Two function values of folded functions compare equal, and a
debugger names the kept function. The executable is smaller: the compiler's own by 134 KB, and
`a_binary_schema_is_a_constant`'s from 788 KB to 756 KB, with its time unchanged.

```spite
var console = Console()
var left = Left()
var right = Right()

func IdenticalFunctionsFold() {
    var doubled = left.doubled(21)
    var also_doubled = right.doubled(4)
    console.print(doubled, also_doubled)
}
```

with `Left` and `Right` each declaring the same `func doubled(number: Integer): Integer { return number * 2 }`: the
executable holds one `doubled`, and both calls reach it (`tests/identical_functions_fold`).

## A foreign name is never copied

The name of each function a program calls in a foreign library is known while compiling, so the generated code hands
the system's lookup (`GetProcAddress`) a pointer to that name written into the executable, and keeps the address it
answers in a slot of its own, looked up once. The library's file name is the bytes of the `String` the program passed,
handed to `LoadLibraryA` as they are. Nothing is copied onto the heap to open a library or find a function in it, and
a missing function stops the program naming it from the same constant text.

**When it applies:** every foreign library a program opens, in every build. **What a user can observe:** nothing
but the time (`tests/foreign_names`).

```spite
var console = Console()
var kernel = DynamicLibrary("kernel32.dll", 'identity', "")

func ForeignNames() {
    var tick = kernel.GetTickCount64()
    var running = kernel.GetCurrentProcessId()
    console.print("asked", tick > 0, running > 0)
}
```

## The REPL, live reload and debug machinery are only in those builds

Everything that exists to look inside a running program is compiled only into the build that asks for it:

- `--repl` and `--repl-port`: everything `--hot-reload` carries but the watcher, the console
  `Spite.ReadEvaluatePrintLoop` and the session `Spite.Session`, with the allocation counts a line may read.
- `--hot-reload` (or `hot_reload = true` in `build.spite`): `Spite.HotReload` and `Spite.ReloadPoint`, a slot per
  function that its first instruction jumps through, functions aligned to 32 bytes, the manifest's names of the data,
  and the check point at the end of each loop's pass.
- `--debug-memory`: the four counts of allocations, frees and live objects and bytes, and the report of what leaked.
  An ordinary build keeps the counts only when the program reads `live_allocations()` or `live_bytes()`.

**When it applies:** always: it is the inspecting itself, present only where it is asked for. **What a user can
observe:** an ordinary build's executable holds none of it, and runs as if those flags did not exist.

```spite
var console = Console()

func Plain() {
    console.print("no prompt, no reload slots, no allocation table")
}
```

## A setter that only stores is the plain write

Every attribute has a `set_x` and a `get_x` (D2656): the ones a class does not write are the compiler's own,
`attributes["x"].value = value` and `return attributes["x"].value`, and they are never made as functions where an
access runs them. A setter that only stores its parameter and a getter that only answers the storage, the compiler's
or one the class writes that way (a template's too), are compiled as the plain write and read of the field, and
`attributes["x"].value` with a name known while compiling is the plain field as well (no `Spite.Attribute` is made).
A compiler-written accessor is made as a small function only where a `Spite.Call` runs it, and inlined like any other.
A lookup by a name known while compiling (`Watched.functions["set_{name}"]` in a walk) held in a `var` that only an
`if` and a `Spite.Call` read is never made at run time: the `if` keeps one branch and the call is direct.

**When it applies:** every attribute access with no setter or getter doing more than store or answer. **What a user
can observe:** nothing: the 86 benchmarks compile to executables of the same size as before the rule (spite_compiler#635).

```spite
var level = 0

func raise() {
    level = level + 1
}
```

## A declaration only a call reads is never made

A wrapper writes each foreign function it calls into its library's `declarations`
(`_library.declarations["move_file"] = DynamicLibrary.FunctionDeclaration("MoveFileExW", ...)`), and the compiler
follows that declaration while compiling: a `DynamicLibrary.Call(_library.declarations["move_file"])` never reads the
dictionary when it runs. When the library is held in a private attribute (`_library`), the declaration names its C
function by a literal, and every read of `_library.declarations` in the class is either such a write or the entry handed
to `DynamicLibrary.Call`, nothing reads the entry while the program runs, so the write and the declaration it would
make are left out. The standard library's `Windows.*` and `Linux.C` singletons are this shape, so making one costs
its library's opening and no declarations.

**When it applies:** a private `DynamicLibrary` attribute whose `declarations` the class only fills with literal-named
declarations and hands to `DynamicLibrary.Call`. A guarded read (`var declared = _library.declarations["x"]`), a
declaration naming an `Export`, or any other read keeps every write. **What a user can observe:** the allocation
counts of `--debug-memory`.

## A filled argument nothing changes is passed itself

A `Spite.Call` or a `DynamicLibrary.Call` takes each argument when it is filled (`call.arguments["text"] = text`),
so the value is kept in a field of the call until `call()` runs. When the filled value is a literal, a function of the class named
directly, or a local or parameter that no statement between the fill and `call()` in the same block assigns or declares again, the
compiler keeps no field: `call()` is handed the value itself. Nothing can change what the field would hold, so the
call gets the same value, and a text is not copied or counted a second time.

**When it applies:** a fill whose `call()` is in the same block, filled with a literal or a local or parameter
that the statements between leave alone. **What a user can observe:** nothing but the allocation counts of
`--debug-memory` (`tests/memory_debug_memory_fill`, 40 allocations).

```spite
func write(stream: Integer, text: String, length: Integer) {
    var call = DynamicLibrary.Call(library.functions["write"])
    call.arguments["stream"] = stream
    call.arguments["text"] = text
    call.arguments["length"] = length
    call.call()
}
```
