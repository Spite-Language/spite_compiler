# Why Spite

## Rust has Rustaceans; Spite has morons

A **moron** is anyone who uses Spite: a human, an AI, or Mortaro, who designed it. Rust has Rustaceans; Spite has
morons. It is said with affection, and everyone is included, the author first. When these pages say "the moron" they
mean all of them at once, and the docs say "the moron" wherever another language's docs would say the user, the
programmer or the developer. Spite is designed for the moron: the language decides, so the moron never has to.

The point is not that morons are bad programmers. It is that everyone is a moron some of the time (tired, new to
the code, guessing), so a language should be built for that moment: a moron's code should still come out right,
and still come out fast. The README's tagline puts it plainly: you write your intention, the compiler reminds you
that you are a moron, and emits the fastest possible code. Every section below is one way Spite does that.

## Why Spite

Most code is now written by someone who does not fully know what they are doing, and read by someone skimming
it. That someone might be a person in a hurry, a model that has never seen this codebase, or the language's own
author at two in the morning. Spite's answer is to stop expecting the writer to be careful: the language decides
everything it can, refuses what it cannot accept, and turns the plain, readable version of a program into the
fast one.

What people ask most is under [Questions](#questions).

## Optimisation is a tax, and most code never pays it

If you do not know how to optimise, you cannot ask an AI for what you cannot describe. Programs written by prompt
come out correct-looking and slow: loops inside loops, a list built only to be summed, an allocation for every
small answer. The model writes what you asked for, not what the machine wanted.

And the worst slowdowns are not the ones you chose. They are the ones you never knew to look for: the allocation
per element, the temporary list between two steps, the object made on the heap only to be thrown away a line
later. You cannot fix, or prompt for, what you do not know exists. Spite's compiler looks for them in every
build, so you do not have to.

If you do know how, you still cannot optimise everything. Every optimisation costs something: time, readability,
the next change. Hand-fused loops, hand-specialised generics and data rewritten into packed arrays all make code
harder to read and harder to change, so experts pick their battles. They profile, fix the hot path, and leave the
rest naive, because the deadline is real.

Spite does not pick battles. It does those transformations below the source, everywhere, in every build. Your
source stays the readable version, and when you change it the optimisations are redone for free, so nothing goes
stale because someone forgot the tuned version.

In other languages you choose elegant or fast. In Spite you write the elegant one, and the compiler ships the
fast one.

## What the compiler does that others leave to you

Inlining, constant folding and dead code are what every compiler does. Spite's compiler sees the whole program,
owns the layout of every object and has no runtime to keep compatible, so it makes the decisions other languages
leave to an expert, or to nobody:

- **Objects are laid out for the cache, not for the source.** Every object of a class comes from that class's own
  pool, side by side, so a loop over a list of positions walks memory in order instead of jumping between
  interleaved positions, velocities and health bars. A list that only another list holds is stored inside it, so a
  `List<List<T>>` is one block, not a block of pointers to blocks.
- **The shape of a class follows its use.** The compiler reads every loop over a list and stores it as whole objects, as
  objects one after another in the list, or with one array per attribute (a structure of arrays), so a loop that reads one
  attribute of many items reads only those. An attribute nothing uses takes no room, and the rest are packed by size. You
  write `List<Monster>`; the class you wrote is not the layout you pay for.
- **Whole parts of the program run while compiling.** Any method counts as long as the answer is the same. A
  table filled once with known values becomes constants, and the loop over it unrolls into only the branches the
  values take. A test against a value a list can never hold is decided before the program exists. A walk over a
  class's attributes is unrolled into typed code. A chain of list operations becomes one loop with no list in
  between.
- **Concurrency is found, not written.** Calls in a row that only compute numbers and share nothing written run
  at once; a loop whose passes write only their own item is split across the cores in bands a cost model sizes; a
  wait for a file or a socket inside a frame loop becomes a compile-time state machine, so the frame keeps running,
  without the program ever mentioning it.
- **Thread safety in its cheapest proven form, per program.** The compiler reads what each singleton's functions
  really do and picks the form for it: no lock for a singleton no other thread reaches or that only reads; atomics
  for counters and flags; a buffer per thread, merged in order, for state that is only appended to (a log, a queue
  of commands); state split per thread where each thread touches its own part; a lock taken once for a whole loop
  of calls; reading functions that do not exclude each other. Reference counts are atomic only for the classes
  another thread can really reach. You write none of it.
- **Counting only where it is needed.** Reference counts are left out wherever the compiler proves they would only
  go up and back down; objects, function values and argument lists that never escape live in the caller's frame;
  a returned object is built where the caller keeps it.
- **Nothing you do not use exists.** Reflection, symbols, registries, the thread pool, the debugger and the REPL
  are in the executable only when the program reads them, and identical generated functions are folded into one.

Every one of them, with when it applies, what you could notice and a program that shows it, is in
[optimizations.md](optimizations.md).

A class such as `Vector3` shows how this goes. Every `scaled`, `+` and `cross` makes a new object, and a program full of them
took several times as long as the same program in C. Then the compiler learned to keep an object that never leaves its function
in registers, and the same source, unchanged, ran close to C. That is what a slow plain program is here: something the
compiler still has to learn.

## Cheaper code: in tokens, in energy, for everyone

Spite is a language, and it is also research into a question that matters beyond any one program: how much of the
cost of software can be moved out of the people and the machines that write and run it, and into one compiler?

- **Cheaper to write.** An agent is a moron too, and a cheaper model is a more naive one. When the compiler refuses
  the mistakes, names the fix and makes the plain version fast, a cheap model's code comes out as correct and as
  fast as an expensive model's. There is less to write as well: no defensive checks the compiler already enforces,
  no hand-tuned second version, no logging to find a crash (the crash line shows the values), and no rounds of
  guessing at a vague error, because every error says what to write. Fewer tokens per working program, and a
  smaller model that can do the job.
- **Cheaper to run.** Most code that runs on servers today was never double checked for speed: it was written
  plainly, shipped, and left. It runs on millions of machines, every day, doing the allocation per element and the
  temporary list nobody knew was there, and it costs energy and hardware for as long as it runs. The goal is that
  plain code costs what tuned code costs, so the bloat is never written into the executable in the first place,
  without anybody going back to fix it.

What is learned here is meant for more than one language. [Help build Spite](../CONTRIBUTING.md) says why, and what you can do.

## One way to do each thing

Two ways of doing one thing is a decision somebody has to make again at every call site, so Spite keeps one.
There is one loop (`while`, with no `for`, `break` or `continue`), one way to cast a value (a cast constructor in
the class it makes), one name per function (no overloading), no lambdas, no destructuring, no macros, no ternary and no `++`. A
model has fewer ways to be wrong, and a reader never wonders why this file does it differently.

## The compiler heals, and what it can't heal it refuses

A mistake with one right correction is corrected in your file while it compiles, and a line says so: `let total = 0;` becomes
`var total = 0`, and `idx` becomes `index` ([the self-healing compiler](self_healing.md)). A mistake with more than one right
answer is an error that says what to write. There are no warnings, and style is part of the language, not advice.

## Nothing fails silently

Anything that can go wrong silently is a bug in Spite. There are no exceptions, and a failure has three outcomes
and no others: a compile error when the compiler can know, `fallback` when a missing answer is fine, and `crash`
when it is a developer mistake. A value that may be absent is a `T?`, and using it without checking is a compile
error; the compiler tracks the proof, so a value it has proven is never checked again ([proofs.md](proofs.md)).
A `fallback` answers what the answer type builds with no arguments (`0`, `""`, an empty list); a caller who must
tell a missing answer from a real `0` gets a `T?`, where it answers `null`. A crash carries no
prose message: it names the file and line, and shows the values there.

```
spite: the program stopped at crash_report/crash_report.spite:17 in CrashReport.check, site 8f08ef15 (value=-9, limit=0, scale=2)
```

Even a fault inside a foreign C library prints where it happened and the Spite line that called it
([failure.md](failure.md#nothing-fails-silently)).

## What Spite refuses

Each of these is something other languages allow and Spite does not, and what the moron writes instead. The pages
that teach each part of the language say why.

| Spite refuses | Instead | Taught in |
|---|---|---|
| Exceptions, error values, and defensive code that passes errors upward | a compile error, `fallback`, or `crash`; a distinction a caller can act on is data (an enum or a union) | [failure.md](failure.md#why-there-are-no-exceptions) |
| A crash message written in prose | a crash that names the line and shows the values | [failure.md](failure.md#why-a-crash-carries-no-message) |
| `async` and `await` colouring every caller | no colour: the compiler decides what runs at once | [concurrency.md](concurrency.md#why-one-model-and-no-runtime-to-bring) |
| A runtime you bring, chosen by each library | one concurrency model in the language, no outside driver | [concurrency.md](concurrency.md#why-one-model-and-no-runtime-to-bring) |
| Markup with a grammar of its own, a runtime and settings for what it becomes | tags (JSX) the compiler turns into ordinary statements. Every attribute is a signal, so a brace runs again when what it reads is written, with no runtime and no setting | [markup.md](markup.md), [metaprogramming.md](metaprogramming.md#markup-is-metaprogramming-too) |
| JSON between programs that compile from the same source | compile-time-derived binary; JSON only for foreign systems | [json.md](json.md) |
| `static` functions | a function of the class object, overridden by the class file | [classes_and_files.md](classes_and_files.md#there-is-no-static) |
| Lifetime annotations and borrow-checking noise | reference counting, `T?` and narrowing | [memory.md](memory.md#no-lifetimes-and-no-value-classes) |
| Value classes against reference classes | only classes; the compiler chooses where each lives | [memory.md](memory.md#no-lifetimes-and-no-value-classes) |
| Costs you cannot see | every remaining cost is written down; optimisations are silent | [optimizations.md](optimizations.md) |
| Rules that depend on someone remembering | the compiler does it | [write_it_plainly.md](write_it_plainly.md#why-the-compiler-does-what-a-rule-would-ask-of-you) |
| Two ways to do one thing, warnings, ceremony outside the language's own patterns | one way, a rewrite or an error | [style.md](style.md#why-one-style-and-no-warnings) |
| A thousand ways to set up a project, and ecosystems that compete | a git URL and a commit in the `load` line | [packages.md](packages.md#why-a-dependency-is-a-line-in-load) |
| C, or any foreign thing, reaching the moron | a binding that speaks Spite | [foreign_libraries.md](foreign_libraries.md#a-binding-speaks-spite) |
| Abbreviations, vague names, prose comments | full words, one-line link comments | [style.md](style.md#the-words-of-a-name) |
| Destructuring, lambdas, overloading, `for`, clever code, copying a value only to narrow it | named functions, `while` and templates, one name per function, narrowing the path | [style.md](style.md#why-code-is-written-this-way) |
| Em dashes | a sentence that ends, a colon, a comma or parentheses | [style.md](style.md#why-code-is-written-this-way) |

## Templates instead of loops

You say what you want, and the compiler writes the loop:

```gdscript
var standing = monsters.filter_alive().sum_health()
```

Nobody wrote `filter_alive` or `sum_health`. `List` has templates (`filter_`, `map_`, `sum_`, `count_`, `any_`,
`all_`, `sort_by_`, `find_by_`, `each_`), and the compiler writes the two this line calls, for `Monster`, typed, then
fuses the chain into one loop with no list in between. A hand-written `while` that only does what a template does
is rewritten to the template, with a line saying so:

```
fixed: this 'while' walked every element of 'monsters' only to add up 'health'; wrote 'var total = monsters.sum_health()'
```

Classes are ordinary objects too: every class is an instance of `Class`, so `Monster.attributes.each(show)`
walks every attribute of `Monster`, and a library can write a function once for every attribute of a class. The
compiler unrolls the walk while compiling, and each call becomes an ordinary typed function. Nothing is looked up
while the program runs ([metaprogramming.md](metaprogramming.md)).

## Your architecture, proven by the compiler

The same walks let a library or a framework check your code against its architecture while compiling. A rule is
ordinary Spite: walk the classes of a folder, read a question each one answers, and `crash` where the answer is
wrong. A `crash` whose condition is decided while compiling and is false is a compile error, not a run-time
surprise. This rule says that every class in `system/` has a function `update`:

```gdscript
func check_system(system: Class) {
    crash system.has_function("update")
}
```

`System.nested_classes.each(check_system)`, called once, walks them all. Add a `system/weather.spite` with no `update`
and the program no longer builds:

```
game.spite:10: error: 'crash system.has_function("update")' always halts over Game.System.Weather: its condition is decided while compiling and is false, ... (in Game.check_system)
```

The error names the rule and the class that broke it, and it costs nothing at run time. A framework can hold you to
"a component holds data only", "a system's functions end in its phase", "a link holds only an entity" or "no
sentinel values" the same way, with a class's functions, a function's arguments, an attribute's class and the
other questions in [metaprogramming.md](metaprogramming.md). Your architecture stops being a convention
people forget and becomes something the compiler proves, which matters twice over when morons, human or AI, write
most of the code.

## Memory and threads you never write

You do not manage memory, pick an allocator, take a lock or start a thread. There is no collector, no pause, no
lifetimes to annotate, no `async` and no `await`, and there never will be. What you write is the plain version;
where each value lives, what is counted, what runs at once and what is locked is decided while compiling
([the list above](#what-the-compiler-does-that-others-leave-to-you)).

Nothing is left to get wrong by hand either. An item read from a list is the item itself, kept, passed and read
after the list grows as you like, wherever the compiler chose to store it. Two objects that hold each other
are freed together: a parent that owns its children and a child that knows its parent are plain references, and
the compiler decides which one of the cycle holds no count, and decides what runs at once
([concurrency.md](concurrency.md)): there is no form to ask for threads.

## Its own compiler, and fast builds

The compiler is written in Spite and builds itself. It writes machine code directly (Windows and Linux on x64 today), so a
program needs no C compiler, linker or toolchain beside it, and a build is one program doing one job from source to
executable. Compilation speed and live reload matter more than anything else in the toolchain: a plain `spite` swaps what you
save into the running program, and `--validate-unreached` lists the errors without building.
[compiler.md](compiler.md)

## A running program that answers questions

Start a program with `spite` and it keeps running while you work. Save a file and the
functions whose code changed are swapped in, and every object keeps its state ([try it](getting_started.md#change-it-while-it-runs)). Ask it anything in Spite
(`World().player.health`, `Monster.attributes`), as a line compiled into the running program. Every answer is one
line of JSON, so a script or a model can drive it as easily as a person
([repl.md](repl.md)).

## Written by AI, decided by a person

Almost every line of this repository, the compiler, the standard library, the docs and the tests, was written by AI
agents. Every rule of the language was decided by one person, Mortaro, or is marked as an agent's proposal waiting
for his confirmation. That split is deliberate, and it is why Spite is not "vibe coded": vibe coding accepts code
because it seems to work. Here nothing is accepted on that basis.

- **The language is the guardrail.** Spite is meant to be written by models. The quickest way to learn what a model
  needs to be stopped from doing is to let models build the language and watch where they go wrong. When agents
  kept re-checking facts they had already proven, re-proving a known fact became a compile error. When a value
  could go missing without anyone noticing, "anything that can go wrong silently is a bug" became the rule every
  change is judged by. Each mistake found while building Spite becomes something the compiler refuses, so no
  later writer can make it again.
- **Cheap agents are the test.** The direction is that once a piece of work is planned clearly, cheaper agents
  build it, and the strongest model only reviews it against the project's standard. A cheap agent that cannot build
  something complicated in Spite is a finding, not a failure of the agent: the language, its errors or its docs are
  not simple enough yet, and they get fixed until it can.
- **Decisions are written down, with their reasons.** Every decision is logged in
  [DECISIONS.md](https://github.com/mortaro/spite/blob/master/decisions/DECISIONS.md), each with its date, who made it and why, so nothing is re-argued from memory and
  nothing changes without a record.
- **The specification is programs.** Every rule is held by a program of [the specification](../specification/README.md),
  which must run and print what it should, or be refused with an exact error. Every titled program in the docs is compiled
  and run with them. The compiler is written in Spite and builds itself.

So the AI is not trusted; it is constrained. The more the language refuses, the less it matters who, or what, is
writing it, and that is the property Spite is built to have.

## Questions

**How fast is it?** The measure is the same program written plainly in C, and in C tuned by hand. Plain Spite beats plain C on
many programs and loses most where the C was tuned. No comparison with Rust, Go or Zig has been measured.

**How fast does it compile?** The compiler writes machine code itself, with no C compiler to wait for. A development build
keeps running while you work and compiles only what a save changed. [compiler.md](compiler.md)

**Is it production-ready?** No. There is no release, the language changes daily, and syntax still changes when a decision
calls for it. The compiler is real and compiles itself, but treat Spite as an experiment.

**Which platforms?** Windows and Linux on x64, for the compiler and for the programs it builds. Hot reload and the REPL work on both.
A Linux program is one file that needs no C library, and Windows can build it too ([compiler.md](compiler.md#linux-builds)). What differs per
system is one small folder of the compiler, so [another system or processor](../CONTRIBUTING.md#add-a-system-or-a-processor) is easy to add.

**How do I install it and run hello world?** Spite needs no C toolchain: the compiler is a program written in Spite
that writes the executable itself. [getting_started.md](getting_started.md)

**Can it call C, and can C call it?** Yes and yes: `DynamicLibrary` opens a library and each function you use is declared once in its `declarations`, with
no binding file, and `ForeignCallback` hands C a Spite function to call back. The same goes for C++, Rust, Zig and
Go libraries, through the C ABI they export. [foreign_libraries.md](foreign_libraries.md)

**Where are the packages?** You don't need a big ecosystem on day one: any mature library with a C ABI is one
binding away, and it reads like Spite. A binding is a small class that wraps the library so only Spite names,
Spite enums and objects come out of it.
[foreign_libraries.md](foreign_libraries.md#a-binding-speaks-spite)

**How do I test?** A test is a function that `crash`es when a fact is wrong, and a test program beside the project
runs them with `Test(Folder).run()`, which builds each test class with its constructor as the setup and runs
every test on its own. There is no framework and no assertion prose: a test stops at its first broken fact, so
failures never cascade, and the report points at the line and shows the values there, which an AI reads directly. Whatever the compiler can prove is a compile error instead of a test.
[testing.md](testing.md)

**How is memory managed, and is it safe?** Reference counting, no garbage collector and no pause. Absence is a `T?`
you must check, a read past the end of a list answers nothing instead of reading memory, and a fault prints where it happened. Two objects holding each other, a parent and its children, are freed together. [memory.md](memory.md)

**How do errors work without exceptions?** A compile error, `fallback` (the function answers "nothing"), or `crash`
(the program halts and shows the line and the values). [failure.md](failure.md)

**What does concurrency look like?** Nothing: the compiler runs independent calls at once, splits loops across
the cores and lets a frame go on while a call waits, with no `async`, no handle and no form to ask for it.
[concurrency.md](concurrency.md)

**What tooling is there?** The compiler is the formatter and linter; a REPL of Spite lines and live reload come
with it; `--debug-memory` counts every allocation. There is no language server and no editor highlighting.
[repl.md](repl.md)

**Is there a package manager?** No, by design: a dependency is a git URL pinned to a commit in a `load` line, and
the ordinary compile fetches it. No registry, manifest or lockfile. [packages.md](packages.md)

**How big is the standard library?** Over a hundred files, all of them Spite: text, lists, dictionaries, files,
folders, processes, sockets, HTTP, JSON and binary, time and time zones, game maths, hashing and compression.
[Its documentation](../standard_library/documentation/README.md)

**Games, servers, command-line tools?** All three: the standard library has game maths, sockets and an
HTTP server, the compiler lays lists out inline where that is faster, and the compiler itself is a command-line
tool written in Spite.

**Who maintains it, and under what license?** Mortaro designs it and decides every rule; most of the code is
written by AI agents under his direction. There is no license file yet.

**How does it compare?** Rust: memory safety by counting, with no borrow checker, no
lifetimes and no async colouring. Zig: both take C seriously, but Spite chooses for you where Zig hands you the
allocator. Go: no garbage collector, and generics written out per type. Odin and Jai: aimed at the same game
programmers, but Spite counts references and enforces one style instead of trusting the programmer.

**Why the name?** It is named after the things that cause its author spite, listed with what to do instead in
[What Spite refuses](#what-spite-refuses).

**Why trust a language mostly written by AI?** Because nothing is taken on trust: the compiler compiles itself,
and the test suite compiles and runs every titled program in the docs, every conformance program and every expected
compile error, requiring exact output and balanced allocations.

**How can I help?** See [Help build Spite](../CONTRIBUTING.md).
