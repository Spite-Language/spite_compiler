# Hot reload

Save a file of a running program: the program compiles it again, writes the functions whose machine code changed
into a block of new code, and swaps them in where it already pauses, at a loop's check point or at the REPL's
prompt. Objects and singletons stay. What a reload may change is the language's rule, in
[`repl.md`](https://github.com/Spite-Language/spite_documentation/blob/master/repl.md) ("What a reload can change"),
and how it works is in [How it works](https://github.com/Spite-Language/spite_documentation/blob/master/repl.md#how-it-works).

A build without `--hot-reload` carries none of this: no slot, no manifest, no watcher, no reload code. The flag
implies `--development`, an inspectable build.

Target: a changed function reloads in well under 0.1 s of swapping, after the compile it waits for (the original:
1.7 s, most of it a C compiler run).

## The parts

1. **Slots.** In a `--hot-reload` build every function starts with `jmp [slot]`, six bytes, and its body follows.
   The slot is eight bytes of the executable's data that the loader leaves holding the body's address. Every call,
   every function value and every thread entry still names the function's start, so all of them follow a swap: a
   reload writes the new body's address into the slot. Functions are aligned to 32 bytes in such a build, so a
   function's code does not depend on where it lands. Other builds call directly and pay nothing.
2. **The manifest**, `<program>.reload_host` beside the executable: for every function its start, its slot and a
   digest of its machine code; for every piece of state the code reaches (a singleton's record, a static object,
   the counts, the scheduler's state) its name and address; every system function the executable imports with the
   address of its entry; the digest of the shared routines (allocating, freeing, stopping); every class's id and
   layout; every enum's values; and a digest of each of the program's files. A reload compiles against it.
3. **The reloader**, `Spite.HotReload`, library Spite (`spite_standard_library/common/spite/hot_reload.spite`, and
   `windows/spite/hot_reload.spite` for the room, the compiler's run and the swap), which the start of the program
   starts through `Spite.ReloadPoint`. That class is the one part the compiler writes for the build
   (`.spite/build/spite/reload_point.spite`), since it is what varies: the program's folder, the compiler's path, the
   build's flags and the folders to watch, as plain values handed to `start`, and in a REPL build the session and
   the console ([Lines typed at the REPL](#lines-typed-at-the-repl)). A suite test builds the library's class without the flag
   (`tests/hot_reload_library_is_built_without_the_flag`). It watches the program's folders with
   `FileSystemWatcher`, and a check point asks it whether a saved file waits, waiting for a file still being
   written to settle (`settled_changes`). A check point is one load of a flag a helper thread raises every 25 ms; it
   ends every loop of the program's own code but the live pieces the desugarer writes (`_live_*`, which a reload
   runs again itself, so a reload never lands inside one), sits just before and after each call from it into a library function
   that waits, the same waits started work moves on at (`Waits.reaches_a_wait`: `Console.read_line`, `File` reads,
   writes and `lock`, sockets), and runs inside `Program.sleep`, which the
   helper wakes. Then it runs the compiler that built the program with the program's own flags and
   `--reload-at=<address>`, and swaps in what comes back.
4. **The reload compile**, `spite <folder> <flags> --executable-path=<program> --reload-at=<address>`: it reads the
   manifest, compiles the program, and compares the digest of every function's machine code with the manifest's.
   A digest leaves out the four bytes of every reference that leaves the function and puts in its place what it
   names (`call Hero.grow`, `state singleton.World`, `import Sleep`, the text a constant holds), so a function
   whose code is the same compiles to the same digest wherever it lands. A foreign call's site, the number a fault report reads back as `foreign=` and `from=`, is a number worked out from that text, not its place in the compile, for the same reason. Every function whose digest changed, and
   every function the running program lacks, is written into `<program>.reload_<n>`, laid out at the given address,
   with every reference resolved against the running program: a call to a function the program has goes to its
   start (and so through its slot), state the program holds is the program's, and new state and constants are
   copied in. It prints `rebuilt Hero`, `removed Hero.grow` for a function the program has and the new code does
   not, `library <path>` and `manifest <path>`, or `unchanged`, or `no code the program runs changed, so nothing
   was rebuilt`.
5. **The swap.** The program commits the room at the address (it reserved 256 MB at its image's base plus 1 GB the
   first time, so every reference reaches it with 32 bits), copies the code in, flushes the instruction cache,
   writes each changed function's slot, and makes the new manifest the running one. A library is never unloaded: a
   call already running finishes on the old code, and values the old code made stay valid.
6. **The ends.** A reload never swaps `_start`, so in such a build `_start` calls `_ends`, an ordinary function
   with a slot that ends every piece the program holds at exit (the `to_debug` guard's table, the singletons, the
   callback table). A reload that brings a piece in changes `_ends` and swaps it, so the piece is ended too
   (`tests/hot_reload_frees_a_piece_it_brings_in`), and a later reload whose program no longer has the piece still
   ends the one the running program has (`tests/repl_line_after_a_shown_object_frees_its_guard`). Other builds end the pieces in `_start` itself. Before `_start` lets go of the reload point, it forgets it (`stop_the_check_points`), and a check point that finds no reload point calls nothing, so a `drop()` that runs while the program ends, and loops or sleeps, reaches no freed reload state (spite_compiler#804, `tests/hot_reload_ends_with_a_drop_that_waits`).

## The manifest

One line a fact, tab-separated: `generation`, `text` (the address of the code), `routines` (the digest of the
shared routines), `function <key> <start> <slot> <digest> <class>`, `state <name> <address>`, `import <name>
<address>` and `library <name> <address>` (the C runtime's), `class <key> <id> <layout>`, `enum <key> <values>` (each `name=number`),
`file <path> <digest>`. The classes the compiler makes for itself (a function value's `Spite.FunctionValue`) are
`class` lines too, with `-` for a layout, so a reload keeps their ids (spite_compiler#691). A reload writes the next one beside it as `<program>.reload_pending`; the program renames it
over `reload_host` once the code is swapped in, so the manifest always describes the code the program runs.

State is matched by name, never by place: each piece of data the lowering makes for state is named where it is made
(`singleton.<class>`, `static.<class>`, `slot.<function>`, `memory.allocations`, `scheduler`, ...). Data that is
neither named state nor a constant (a callback's per-site room) is refused by name when changed code reaches it.

## A reload is refused when

The program keeps all of its code, and the answer says why:

- the program does not compile, with the compiler's error;
- a class the program holds objects of has other attributes or other places for them (its objects would be read
  through a layout they do not have), or an enum's values change other than by adding new ones last (a value's
  number included: the answer names both numbers);
- the shared routines are compiled differently (the program starts using threads, say);
- changed code reaches state that has no name;
- the room kept for new code is full or cannot be reserved;
- a function writes more or fewer object literals of one layout than the running program's.

Class ids are seeded from the manifest, so a class keeps the id its objects carry, and a new class takes the next
one after the largest. The compiler's own classes are seeded too: before, a reload that added a class gave it the
running function values' id, so its free routines let those go without letting go of their objects.
An object literal's class is keyed by what does not move when code is added around it: the class and function
that write it, its attributes' names and types in order, and its place among the literals of that same layout in
that function (`Object_<digest>_<n>`). A reload that adds a literal before another therefore leaves the running
literal's id with the literal that made its objects, instead of handing it to whichever literal now comes first.
A reload that changes how many literals of one layout a function writes is refused, since it could not say which
literal the running objects came from.

## System functions a reload adds

Changed code may call a system function the running program never imported (a lock, a thread's wait). The reload
library gives each such function an eight-byte cell in its data, and its calls go through the cell as the
executable's own calls go through its import table. After the slot writes the library lists the cells: a count,
then for each the cell's address and the names of its system library (`kernel32.dll`, or `ucrtbase.dll` for the C
runtime) and of the function. The swap fills each cell with `LoadLibraryA` and `GetProcAddress` before it writes any
slot, and refuses the reload, naming both, when the system lacks the function. The manifest then lists the cell as
that function's `import` (or `library`) line, so a later reload calls through it too. A program that never reloads
pays nothing: its calls go through its import table as before.

## Crash reports inside reloaded code

A fault report names its place (file, line, class, function) from the place table: one entry for each run of code
that comes from one line, in order of address, closed by an entry at the end of the code that names no place. An
entry is eight bytes, the run's start in the low half and where its place text sits, counted from the first entry, in
the high half; each distinct text is written once after the entries ([each text a crash report reads is written once](OPTIMIZATIONS.md#each-text-a-crash-report-reads-is-written-once)).
The table's second eight bytes hold the address of the newest reload's place record, zero until the program reloads.

A reload library carries a place record for the code it copies: the record before it (the running record when the
reload was compiled, which the manifest keeps as the state `table.places.reload`), where its code starts and ends,
and the entries of every function it copies at their new offsets. One more slot write makes it the newest. The
fault handler walks the records from the newest and reads the table of the one whose code holds the address; an
address in no record and past the executable's code names no place instead of the last function written. The
`spite.function` and `spite.caller` lines name a reloaded frame from the same record (its class and function, as
the place names them), since `<program>.functions` knows only the executable's code, and `at=` gives
`reload+0x<offset>` from the start of that record's code.

A record also holds, after where its code ends, the address of its own call table (zero when the program keeps
none), in the executable's call table's layout with offsets from the record's code: one entry for each call the
copied functions make. A crash report's `spite.frame` lines read the executable's call table for a return address in
the executable and the record's for one in a reload library, so a report through code a reload or a first call wrote
names every frame, as the release build's does (spite_compiler#866).

## Lines typed at the REPL

A `--repl` build carries the parts above without the watcher (`--repl --hot-reload` adds it): `Spite.ReloadPoint`
then also holds the session `Spite.Session` and the console `Spite.ReadEvaluatePrintLoop`
(`spite_standard_library/common/spite/read_evaluate_print_loop.spite`, and `windows/spite/` for reading the input
without waiting). The start of the program hands the entry instance to the session and starts the console, every
check point asks the console whether a whole line waits, and once the constructor returns the console reads and
runs lines until the input ends. A typed line's value is shown through `Console.Debuggable`, and a null through
`Null`'s own functions (D4370), so a build with a session counts `Null` among the classes it makes
(`Builder.make_what_a_shown_null_needs`): a line that shows a nullable value then makes no class the program never
made, and the compile server answers it without a full compile (`tests/repl_shows_a_new_class_without_a_compile`).

Each line is a reload. The console writes `<program>.reload_session`: a `var\t<name>\t<type>` line for each
`var` the session keeps, `func\t<count>` and that many lines for each typed function, `load\t<path>` for a file
being loaded, and `line\t<count>` with the line. The compile reads it and writes `Spite.Session`
(`building/reload/session.spite`) as two files of one class, both digested in the manifest like program files.
`.spite/build/spite/session.spite` is the compiler's own code, exempt from the rules like the library: the session
holds one attribute, the entry instance, so its layout never changes: each of the entry's
attributes has a `get_`/`set_` pair reading it through `program`, each of its functions a function calling it, so
a line names them bare; each kept `var` has a `get_`/`set_` pair over `_loop.kept` and `_loop.keep`, which the
compiler builds as a read and a write of a singleton it writes for the name and the class
(`.spite/build/spite/kept_<name>_as_<Class>.spite`, `Reload.KeptValues`), so a kept value has its own type. `.spite/build/spite/typed_lines.spite` is what the person typed,
checked as program code by every rule (`Mapping.LibraryFile.is_typed_lines`; it is never rewritten), and an error in
it names the typed line as its place (`Diagnostics.TypedLines`): the typed functions, and `run_line(): String?`,
which is the line, `var line_value = <line>` and `return "{line_value}"` for an expression, the statements and a `keep` of
each `var` declared at its top for anything else. An expression that answers nothing is run as a statement there.
The compile's answer tells the type of each such `var` (`session var\t<name>\t<type>`, `outputs/session_facts.spite`),
which the console writes into the next session. A line that does not compile leaves the session file as it was.
What each call may write counts `run_line` as writing anything (`Assignments.is_the_typed_line`): a later line may
write any attribute at a check point, so no code is built on the line written now writing less, and the compile
server can answer the next line without the program's facts growing.

Without the watcher a line is compiled against the files as the program loaded them: a program file whose digest
differs from the manifest's, and that the line does not `load`, refuses the line, naming the file.

## A line that only calls a function

A line such as `shot("intro", 2)` names a function of the entry class and hands it only literals. It needs no new
code, so it compiles nothing (D3741). Every build with a session writes, in `Spite.Session`, `answer_a_line()` (what the
console runs for each line), and for each function of the entry whose parameters are all `String`, `Integer`, `Long`,
`Float`, `Double` or `Boolean` a `_quick_<name>(call)` that reads the arguments from text and calls it, except a getter or a setter by its name
(`get_shots()`, `set_shots(3)`): a line writes the attribute instead, so such a line is compiled and refused with
the fix it names, as a full compile refuses it. The manifest
lists those functions (`quick <name> <kinds> <answer>`). The line's compile (`CommandLine.QuickCall`) starts by
reading the manifest and the session: when no program file differs from its digest, the session loads nothing, the
line is one call of such a function with literals of the kinds its parameters take, and no typed name hides it, it
writes `<program>.reload_call` (the name, then one argument a line) and answers `unchanged` with the line's
`session value`, without mapping or building anything. `answer_a_line` finds the file, removes it and runs the call;
without it, it runs `run_line` as before. Any other line, and a line compile that falls through, removes a file left
behind, so a stale call never runs.

A line also waits for what it reads (spite_compiler#738, D3940). `HighIntermediaryRepresentation.LineReads` walks
`run_line`, or the entry function a quick call names, and the entry's own functions they call, and lists the entry
attributes read there that may be `null` and are declared `null` or without a value. A compiled line carries them as
`session reads <names>`, and the manifest's quick line as a fifth field the quick call prints the same way.
`answer_a_line()` first asks `_unset_read()`, which tests each name through `_is_set(name)` (an `if` on the program's
attribute, written for every such attribute); one still `null` makes it call `_loop.hold(name)` and answer nothing,
before it reads a `reload_call`. `Spite.ReadEvaluatePrintLoop` then keeps the line, runs it again at each check point
(reading no other line meanwhile), and once the program serves (its constructor returned) answers
`'<name>' is not set yet at this point` instead.

## A reload writes only the functions whose lowered code changed

A build that swaps code runs no low pass (D3746), so a function's machine code follows from its lowered code alone.
Every such build digests each lowered function (`UnchangedFunctions`: the printed low representation, its flags and
its place) and the manifest keeps the digest (`lowered <key> <digest>`). A reload still builds and lowers the whole
program, then leaves out of the emission every function whose digest equals the running one: the program already
runs that code, so only the rest is allocated, emitted and compared. A call into a function left out is resolved
through the manifest like any call into the running program (`Fixups.fix_a_call` leaves it to the reload library),
and a function written again whose `$alone` copy the program runs gets that copy written again too.

A development start (DEVELOPMENT_BUILDS.md, "How a start runs today") digests every function too, also those it
leaves to their first call, and the manifest marks those `waiting <key>`. A reload leaves out a waiting function
whose digest is unchanged, so it keeps its stub; a first call writes a waiting function whatever its digest
(`UnchangedFunctions.writes_the_waiting`). A function a reload library writes is no longer waiting.

## A fix in a development build restarts the compile

A build that fixes a file (D1833) runs itself again, so what it builds is the file as written, and a fix the first
fix exposes (a walk rewritten into `items.count(is_cheap)` leaves `total` declared only to be returned) or a refusal
of the fixed code is told as a release build tells it. A `--hot-reload`, `--repl` or reload compile does the same
(D4600, under D4530; it replaced D3747's going on with what the first compile built, which told only the first
round). Only the compile server, which serves until the program ends, writes a fix and goes on: its next reload reads
the fixed file.

## A changed default reaches the objects already made

A build that swaps code can reach every live object with its class number: a REPL build keeps every allocation in the
live list (`memory.live`, as `--debug-memory` does), and a `--hot-reload` build finds them in the allocator's own chunks
([OPTIMIZATIONS.md](OPTIMIZATIONS.md#a-hot-reload-build-finds-its-objects-in-the-allocators-chunks)). The manifest lists every literal default of a scalar or enum attribute of the
program's own classes (`default <Class.attribute> <bits> <bytes>`: a whole number, a decimal's bits, a `Boolean` or
an enum value's number) and every text literal default of a `String` attribute (`default <Class.attribute> text
<the literal as written>`). A reload whose compile finds such a default changed writes `_reload_settle`: once per reload (it keeps
the generation it settled in the state `reload.settled`), it walks every live object and, in each one of the class,
writes the new default into the attribute when the attribute still holds the old one; a value the program wrote
stays (D3742). A changed text default is compared by content: the reload lowers
`<Class>._attribute_defaults$reload_texts`, which for each changed text writes the new default when the attribute
equals the old text, and `_reload_settle` calls it on every live object of the class (D3750).
`Spite.HotReload.reload_now` calls it right after it swaps the code in and before `Reload.rebuilt`
hears of the reload, through the library's body-less `_settle_the_reload()`, which the lowering turns into a call of
`_reload_settle` in a build that swaps code and into nothing in any other. A build or a reload that changes no default writes it empty.

## A reload refreshes what reflection answers

A reflection object (`Psd` as a `Spite.Class`, its `call_declarations`, a `Spite.Enum`) is made the first time the
program asks for it, by its fill function `<kind>._fill_<described>`, and kept in the named state
`singleton.<kind>:<described>` (spite_compiler#806). A reload whose compile lowers a fill whose digest differs from the
running one has `_reload_settle` fill that object again in place, once, when its slot holds a made object: the
constructor runs again on it, so every reference the program holds answers the new source. An object the program
never asked for is made from the new fill when it first asks. The compile server does the same for a changed body: it
forgets the constructions the rebuilt functions wrote (`CallDeclarations.Notes.forget_the_calls_of`), notes them again
as it builds them, fills again every reflection object of a class of a changed file or whose constructions changed,
and swaps in each fill whose built code changed; a new fill that asks reflection of anything the running program
never described goes `full`.

## A reload moves objects to new attributes

In a build that swaps code every object of a program class is made with room to spare: its size is what its
attributes take plus as much again (at least 64 bytes), and `^back@<offset>` in the manifest's layout keeps the
place of its back word. A reload lays such a class out from the running layout (`Layout.lay_out_to_move`): an
attribute of the same name and type keeps its place, a new or retyped one takes the place of one that went, or the
next free place, and the size stays the running one, so every live object already has the room. A back word keeps
its running place too, the one several classes share (a `parent` typed by a union) included
(`Layout.running_shared_back_offset`). Only when the new
attributes do not fit is the reload refused, naming the class (D3743). For each class whose layout changed the
reload compiles `<Class>._attribute_defaults$reload_fill`, the class's defaults for the new attributes alone, and
`_reload_settle` walks every live object: in each one of the class it clears the new places and calls that function
on it, so a new attribute holds its default and every kept one keeps its value. A removed attribute's value is not
released. A change to the compiler's own generated attributes (the `_live_*` state of the tags of an assembly) moves
the objects like any other change when the class assembles again
([A reload that changes the tags](#a-reload-that-changes-the-tags)); for any other class it is still refused: the new
state would start empty while the objects the old tags made stay placed, so the tags would be made a second time
beside them (the Theseus login drew each field twice).

## A reload that changes the tags

In a build that swaps code, the desugarer (`abstract_syntax_tree/markup`) writes a constructor that assembles tags
(its statements from the first tag on are tags, braces, blocks that write tags, `var`s and assignments to them, and
none before it is a `var` but those right before the first tag, which move with the tags: Slop's `Hero` works out
`var facing` first) as two functions: the constructor keeps what comes before the first tag and calls
`_live_assemble()`, which holds the rest and sets `_live_shape`, a number worked out from the constructor's text. Each
tag outside a live block takes its object from `_live_again_<name>()`, which answers the object the tag's handle
`_live_site_<name>` holds, or makes one. A tag is named by its path (`panel_tag_2_caption_1`), so a tag keeps its
handle when tags are added elsewhere. `_live_reloaded`, which every reload calls, compares `_live_shape` with the
number the new code carries: when they differ, `_live_reassemble()` takes the component's own children out, sets the
counts of its live blocks to zero and runs `_live_assemble()` again, so every tag takes back its object (with its
state), a new tag makes one, and an object no tag takes back stays out of the tree; when they match it runs the
pieces as before. The reload's new or removed `_live_*` attributes move the objects in place
([A reload moves objects to new attributes](#a-reload-moves-objects-to-new-attributes)), and the validator lets a class
holding `_live_reassemble` take them (D3749).

A wrapper's brace runs the writer's `_children_of_<tag>` maker again whenever a reload hands the children again or
runs the wrapper's pieces, so in a build that swaps code each tag the maker makes takes back its object
(spite_compiler#751, D3941): a tag at the top of the passed children calls `_passed_again_<name>(placed_under)`, which
answers the object it made last time for the same place (`_passed_unders_<name>`) while that object is out of the tree
(the brace took its set out just before), and a tag inside another calls `_passed_again_<name>(<holder>)`, which
answers the object it made inside the holder taken back; otherwise it makes one. `_live_reassemble()` first takes out
the children each region placed in an owner a tag takes back, last region first, so a wrapper assembled again holds
its passed children once.

In a build that swaps code, every public attribute a brace could read gets its generated setter (`set_<name>`), even
when no brace reads it now; a plain build writes one only for an attribute a brace reads. So a body edit that stops
reading a public attribute, or starts reading it again (`shown_status` returning a text instead of `status`), changes
no class's functions and the compile server translates the body alone instead of answering full (D3944). Each
generated or written setter of such a class calls `_live_written("<name>")`, which runs through `_live_run(index)`
every piece `_live_reads(index, name)` says reads that attribute now. `_live_run` can call every piece whatever is
read, so what a setter may write stays the same across such an edit (the server answers full when a rebuilt function
may write more than before) and only `_live_reads`'s body changes (the three functions are written by
`compiler/abstract_syntax_tree/markup/written_dispatch.spite` from what `live_pieces.spite` says each piece reads). A private attribute keeps its setter
only while a brace reads it, so adding one stays a quick reload (a new function is not); an edit that makes a brace
stop or start reading a private attribute adds or removes `_set_<name>` and answers full.

## A proof follows what the pieces read now

`_live_run` can call every piece of its class, so through `_live_written` every setter of a class with pieces could
reach every piece, and a piece writes the attributes of the tags it holds. A proof that asks what a call may assign
would then see a setter write far more than the plain build's setter, which calls only the pieces that read its
attribute, and refuse a program the plain build accepts (Slop's heroes_live: `Holder.report_cards` proves
`on_changed`, then an `append` reaches `Hero.set_level`, whose plain setter never runs the piece that writes the
holder's `on_changed`; spite_compiler#727, D3945). So the proofs read a call `_live_written("<name>")` as calls of the
pieces `_live_reads` says read `<name>` now (`HighIntermediaryRepresentation.PiecesReadNow`, used by
`Assignments.read_for_narrowings`: the narrowings kept across calls and the copies made to narrow), exactly the reach
of the plain build's setter. The generated code keeps the dispatch, and the study the optimisations and the compile
server keep (`high.assignments`) keeps its every-piece reach, since lowered code stays across swaps while every proof
runs again after each swap ([The checks run after the swap](#the-checks-run-after-the-swap)): a save that makes a
piece read more is judged then.

## A build that swaps code translates each function on its own

A build that swaps code is a plain translation (spite_compiler#727): what the code of one function is must follow
from its own text and the declarations it reads, never from what another function's body does, so that a reload
can translate a changed function alone. Every study whose answer would carry a fact from one body into another's
code gives its general answer instead (the plan's `translates_alone`, `compiler/build_plan`, which registers the
passes below differently or not at all): no parameter is taken without a count
(`taken_parameters`), no object is embedded in or lent to its holder (`embedded_attributes`, `lent_attributes`),
no list stores its items inline (`inline_items`), no chain is fused and no loop banded (`fused_chains`,
`banded_loops`), no making leaves out a default by what the code after it writes (`replaced_defaults` keeps only
what each constructor leaves out, [asked again on every reload](#a-reload-asks-again-which-defaults-a-constructor-leaves-out)), and no attribute counts as one nothing writes
(`numbers_nothing_writes` of the range proof stays: it decides which conversions a program may write). The passes that were already off in such a build stay off. The
program behaves as the plain build; it only runs slower.

Some facts are the language's meaning and still read every body: which functions wait (`Waits`, so which become
resumable and which singletons are locked), what each call may write (`Assignments`), which classes can close a
cycle, and what reflection and `Function` facts answer. A reload therefore still builds the whole program.

## A compile server translates a changed body alone

A `spite --hot-reload` (or REPL) run that starts the program also starts a compile server beside it
(`CommandLine.CompileServer.Launch`): it writes `<program>.compile_server.cmd` beside the executable, which runs the
compiler with the build's flags and `--compile-server=<id>` in the background with nothing on the console, and again
three seconds after each time it ends (at most 1000 times), until `<program>.compile_server_stop_<id>` exists. The
server (`CommandLine.CompileServer.Server`) first checks that every program file on disk is the one the running
manifest digests (a save that is not swapped in yet, or that does not compile, makes it end at once and try again
later), then builds the program once as a reload would, leaving the typed line of the session out and every typed function
the running program's `typed_lines.spite` does not hold (`Builder.without_new_functions`), keeps what it
built, lowers the whole program once for the facts its shared routines rest on, listens on the first free local port
from 47300 and writes `<port> <id>` into `<program>.compile_server`. A server that finds a program file that differs
from the running manifest (the session's generated `session.spite` and `typed_lines.spite` included) builds nothing: it listens at once and compiles every reload in full
([A full answer is compiled by the server](#a-full-answer-is-compiled-by-the-server)). When the program ends, the server
either rests for the next run of the same build or ends
([A program started again reuses its compile server](#a-program-started-again-reuses-its-compile-server)); a run of
another build stops the server an earlier run left. However the program ends, killed included, the server learns it
(spite_compiler#740, D3853): the run also starts `<program>.compile_server_watch.ps1` (PowerShell, hidden), which
waits for the program's process and, once it is gone, tells the server; a server that does not rest, or does not
answer, gets the stop file and its process (`--compile-server=<id>` on its command line) is stopped. Each answer is logged in
`<program>.compile_server.log` (`answered <first line> in <ms> ms`, `translated <keys>` for the functions the server
built again and `spent` with the time of each step), which is how the spec test sees that only the changed function
was translated.

A reload compile (`--reload-at`) first asks the server (`CommandLine.CompileServer.Client`): it sends `reload <address>`
and prints what the server answers up to `end`, the same lines a reload prints. When the server answers `full`, or no
server listens, the compile goes on as before, and the server ends so the batch file starts a fresh one, which builds
what the program then runs. The run starts the batch file and the watcher through PowerShell's `Start-Process
-WindowStyle Hidden`, so both have a console of their own: a server, and the compiler it starts for a full answer,
keep working after the shell that started the run is gone (spite_compiler#739).

The server answers a reload itself (`CommandLine.CompileServer.QuickReload`) when
- every file of the program it built has the digest the running manifest holds (it built what the program runs),
- the session holds no typed line, or only a line that calls a function of the entry with literals
  ([A line that only calls a function](#a-line-that-only-calls-a-function): the client writes `<program>.reload_call`
  once the server answered), and the typed code is left out of the comparison,
- a fresh parse and resolution of the program finds each class of the changed files with the attributes, function
  signatures and enums (each enum's values, in order, with their numbers) it had when the server built it, or with private attributes or
  [private functions](#a-new-private-function-is-swapped-in) added (each function is paired
  with the one of the same signature). A changed default takes the new declaration into the kept class, builds the
  class's defaults again (the reload settles the objects already made, as a full reload does) and builds again every
  function of the program that names a changed public attribute, without the range proof (the checks after the swap
  prove them; the manifest keeps the number the running program was proven with, so a reload that puts the default
  back is proven as before). An added private attribute joins the kept class and is laid out from the
  running layout (`Layout.lay_out_to_move`); one that does not fit in the running objects goes `full`. A changed enum
  goes `full` too, so the one rule of an enum's values (new ones only last, every number kept;
  `Validators.CommandLine.HotReload.check_enum_values`) judges it on one path, never a copy of it here,
- every function built from a changed file, built again in the kept program from its new declaration, either prints
  the same as before once its numbers, texts and lines are left out
  (`Printers.HighIntermediaryRepresentation.Printer.masks_constants`), or, when it calls, reads, writes or makes other
  things, the whole-program studies run again on the kept program with the new functions and keep their answers
  (`QuickReload.keeps_the_program_facts`): the same functions wait, the same singletons are locked, shared, atomic or
  steady, the same work is started, no function becomes a function value, and no rebuilt function may write an
  attribute it could not write before (new attributes aside). The new answers then replace the kept ones. New code that
  asks what a function does, or makes a class the program never made, goes `full`.

It then lowers only those functions (and what the lowering writes for the whole program), leaves out of the reload
every function whose lowered digest the program already runs and keeps every function it did not lower as running
(`UnchangedFunctions.keep_what_was_not_lowered`), and writes the reload library and the manifest as a reload compile
does (`Outputs.written_reload`). A changed body therefore reloads without building, proving or lowering the rest of
the program. Anything else is answered `full`.

## The program asks the compile server itself

A running `--hot-reload` program asks the resident compile server directly (spite_compiler#753, D3943): on a save or a
typed line, `Spite.HotReload.asked_the_server` reads the server's port from `<program>.compile_server`, writes
`<program>.compile_server_asks` (so running checks stop) and sends `program <address> id=<id>` over a `Tcp.Client`,
with the id the port file names beside the port: a server with another id (one that took a port a server of another
program left) answers `elsewhere` and the program waits for its own. The server
does what the relay compiler did before it: a line that only calls a function is answered `unchanged` with its call
file and its `session value`/`session reads` (`QuickCall.asks`), a session that loads a file answers `full`, a typed
line is taken by the server, and every answer line comes back on the connection up to `end`; the program swaps as
before. No `cmd.exe` and no second compiler start per save, so a save no longer depends on the console the program
was started from (spite_compiler#739). The program never starts a compiler (spite_compiler#753, D4161): a `full`
answer is compiled by the server ([A full answer is compiled by the server](#a-full-answer-is-compiled-by-the-server)),
and while no server listens (the first start, a server starting again after a full answer) a save waits: a
program a run started says once `spite: the compile server is not listening yet, so the save reloads once it
listens`, goes on with the code it has, and reloads at the first check point that finds `<program>.compile_server`
again. A typed line cannot go on without its code, so it waits at its check point, asking every 100 ms for up to ten
minutes.

## A program started alone starts its compile server

A run (`spite --hot-reload`, a REPL run) hands the program the id of the server it started in the environment
variable `SPITE_COMPILE_SERVER`, and such a program only waits for that server. A program started alone (its
executable run directly, as the spec runner does) has no run to start one: the first time it needs a server and
none listens, it writes `<program>.compile_server_alone.cmd`, which runs the compiler that built it with the build's
flags and `--compile-server=<id>` (the time in milliseconds and a count, so a stop file an earlier server left never
stops it), starts it in the background and waits at that check point until it answers, as a typed line does
(`_start_a_server_when_alone`, again whenever its server ended without answering): such a program has no one watching it, so a save it saw is taken before it goes on. That is the resident server, not a
compile per save, and it starts again only once a started server has answered and gone (a full answer ends it). A
server whose id `<program>.compile_server_watch.ps1` does not name writes and starts the watcher itself
(`Launch.watch_the_program_for`), so it ends with the program (a run's server may rest instead, see [A program started again reuses its compile server](#a-program-started-again-reuses-its-compile-server)).

## A full answer is compiled by the server

When a program's question cannot be answered by translating the changed bodies alone, the server compiles it in
full itself (`Server.answered_in_full`, D4161): it takes its port out of `<program>.compile_server` (so the compile
it starts does not ask it), runs its own compiler with the build's flags, `--executable-path` and `--reload-at` in the
program's folder (the reload compile a program started before, now a child of the server's own console), and sends
its lines up to `end`. A compile that fails sends `stopped <status>` first, so the program refuses the reload with the
compiler's words; the server then writes its port again and keeps listening. A compile that succeeds ends the
server, and the batch file starts a fresh one that builds what the program now runs. The log says
`answered full in <ms> ms ... compiled by the server's own compiler (<why>): status <status>`.

## A question that ends the server is answered in full

The server writes the address it is answering into `<program>.compile_server_answering` before it works on a
question and removes it once it answered. A server that ends while answering (a fault in the quick path) leaves it
behind; the program then gets no answer, so it does not give up on the save or the line: it waits for a server as
when none listens (a program alone starts one again) and asks again. The next server finds the same address in the
file and answers that question in full with its own compiler (`Server.ended_answering`), which takes or refuses it
as a full compile does, so a question that breaks the quick path still gets the full compile's answer.

## A hot-reload build says how far it is

The first build of a `--hot-reload`, `--repl` or `--repl-port` run (and of such a `--build`) prints one line on the
error stream as it enters each phase, with the seconds since the compile started: `spite --hot-reload: reading the
program (0 s)`, then `resolving names`, `building`, `proving`, `cleaning the built code`, `lowering`, `noting what a
reload compares` and `writing the executable` (`Diagnostics.Progress`, spite_compiler#803). While it builds, a line
at most every 10 seconds says how many functions are built, how many wait and the last one built
(`spite --hot-reload: building, 5120 functions built, 312 waiting, last Game.Hero.update (95 s)`), so a stuck build
can be told from a slow one, and a build that keeps making new functions shows which (spite_compiler#857). A big program's first build
takes minutes, and without these lines it looks stalled. A `--check`, a plain build, the compile server and the compile
it runs for a reload print none: a check answers in one report, and a reload's answer is the program's to show.
On a terminal every line is printed; redirected to a file or a pipe, only the phases entered after the first 5
seconds are, so a small program's build (and a test that prints the compiler's errors) reads the same each time.

## A failing answer never ends or restarts the server

A compile stops at its first mistake outside a check, runs itself again for a fix it wrote (D1833) and runs a round per
failing check (`Diagnostics.Rounds`); each of those starts the same command line again. In the server that command
line is the server's own, so a second server would start and the first would wait on it forever with the program's
question unanswered (spite_compiler#805). The server therefore never does either: it goes on after a fix like any
build that swaps code (`Fixes.go_on_after_a_fix`), a failure while it builds the program ends it as a plain mistake
does (`Gathering.serves`, no rounds; the batch file starts it again), and a failure while it answers a question is
gathered (`Gathering.answers_a_question`, as `goes_on` gathers) so the answer goes `full`: the compile the server
runs for it writes the fix and answers the compiler's words, which the program hands to a waiting REPL line as
`{"ok":false,...}`. A typed line the server never answers is refused with words too
(`the compile server did not answer, so the line was not compiled`), never left waiting. A fix the server would write
into a file edited since it read it is not written (`Fixes.leave_a_changed_file_to_the_next_reload`, spite_compiler#807):
the file keeps the newer save, which reloads like any other, instead of the server reading the program again.

## A crash in a line or a swap leaves the program running

A REPL line that crashes, and a reload whose new code crashes right after the swap, are reported and the program goes
on (spite_compiler#742, D4160). A build that swaps code keeps two rescue records in its data, `crash.rescue_line` and
`crash.rescue_swap` (named state, so a reload reaches the running ones): each holds whether it is armed, the thread
that armed it, the stack pointer and the address to go on at, and the registers a call keeps (`rbx`, `rbp`, `rsi`,
`rdi`, `r12` to `r15`, `xmm6` to `xmm15`). Every way a crash ends the program (the stop routine, a stop written in
place, a library that cannot be opened, a native fault after its report) calls the routine `_crash_rescue` instead
of `ExitProcess` in such a build (`RuntimeRoutines.exit_after_a_crash`). It takes the armed record of the crashing
thread whose stack pointer is the deepest, opens the crash gate the thread holds (`crash.gate`, so other threads go
on), disarms it, puts the kept registers back and goes on at its address; with no such record it ends the program
as before. Other builds write none of this: their code is unchanged (identity).

- **A line.** `Spite.ReadEvaluatePrintLoop` runs each line through the body-less `_crashed_calling(_run_the_line_now)`,
  which the lowering turns into a call of the routine `_rescued_call`: it keeps the registers in `crash.rescue_line`,
  arms it and calls the function value; it answers `false` when the call returns and `true` when a crash came back to
  it. The crash report is what a plain run prints; in such a build the report the compiler writes for a crash calls
  `Spite.Fault._crashed_for_a_rescue` and `_frames_for_a_rescue` (`Reports.report_name`), which print it as `crashed` and
  `frames` do and also keep it in `Spite.HotReload._crash_report`. The line's answer is then `ok: false` with
  `the line crashed, and the program goes on:` and the report on the REPL port, and `the line crashed, and the
  program goes on` on the console under the report; the program goes on from the check point the line ran at.
  A native fault (a division by zero) is rescued the same way; its report is printed but not kept for the answer.
  A stack overflow uses up the stack's guard page, so both resumptions call `_rearm_the_stack_guard`
  (`StackGuardWriting`) once the stack is back where the record was armed: it calls the C library's `_resetstkoflw`,
  which puts the guard page back under the committed stack, above the thread's 64 KB stack guarantee, so the next
  overflow in the same run is reported and rescued too.
- **A swap.** The check point that ends a pass of a loop of the program's own code calls the routine
  `_rescued_check_point` instead of the check point (a resumable function's does not; `Statements.call_the_reload_check_point`
  writes `_rescued_check_point`): it ends the window of an earlier swap when it is reached at the same depth or
  above (the loop came round), keeps the registers, the caller's frame (`rbp`) and its own return address in
  `crash.rescue_entry`, and calls the check point. A save is swapped in only there: a check point elsewhere (inside `Program.sleep`, around a call
  that waits, in the library) leaves the save for the next one and raises the check point's flag again
  (`_rescues_a_swap_here()`, `_raise_the_check_point()`), at most 20 times, after which it swaps it in unguarded.
  When that check point swaps in saved code, `Spite.HotReload` calls the body-less `_rescue_the_swap()`, which copies
  the entry record into `crash.rescue_swap` and arms it with that frame, and the swap keeps each slot's running
  address (`_put_back_slots`, `_put_back_values`) and the running manifest as `<program>.reload_before`. The window
  lasts until the loop comes round to that check point or the function holding it returns (its every return compares
  the record with its frame and disarms it). A
  crash in the window (the live pieces a reload runs again included) comes back to the routine, which writes its
  kept return address back (the calls made since returned through that stack word), marks the record and calls the
  check point again: `_crashed_after_the_swap()` answers `true` there, and
  `Spite.HotReload._put_back_the_swap` writes the running addresses back into the slots, puts `reload_before` back as
  the running manifest and says `spite: the new code crashed right after the reload, so the program goes on with the
  code it ran before: save again to reload`. The program then goes on after that check point with the code it ran
  before. What the crashed code already wrote stays written. The compile server built the new code, so the next
  save is compiled in full.

## A compile server answers a typed line

A typed REPL line that is not a quick call is answered by the server too. The client asks `reload <address>
typed`; the server reads the session, writes `Spite.Session` from it again (`Building.Reload.Session`), and when its
`session.spite` is the one the server built (the same kept `var`s and typed functions), the line keeps no `var`, and
it loads no file, it parses the new `typed_lines.spite` alone, pairs `run_line` with the kept one and translates it
as a changed body (`QuickReload.took_the_typed_line`). The answer carries the line's `session value` as a full compile's
does; an answer to a save or a quick call carries none, though the kept `run_line` is the last typed line's. Any other line (a `var` kept for later lines, a new typed function, a `load`) is answered `full` and compiled as
before. A typed line is held to the rules a full compile holds it to
([below](#a-typed-line-is-checked-on-what-it-built)); a line they refuse is answered `full`, so the server's own
compiler gives the refusal a full compile gives (`the checks refuse the typed line`). A line that cannot be built (a name nothing declares) is gathered, not
crashed on: the building goes on with a stand-in value and the server refuses it
([below](#a-mistake-in-a-typed-line-is-answered-by-the-server)). A changed body
or line that hands a class to a `type` that never held it (a `String` or an enum shown through `Debuggable`, say)
dispatches again ([below](#a-type-that-holds-a-new-class-dispatches-again)).

## A mistake in a typed line is answered by the server

A typed line the full compile would refuse (a name or a member nothing declares, a number too large for a Long, a
call with the wrong arguments) is refused by the server itself, without a compile: the building goes on past the
mistake while gathering (every builder that told a mistake stands in with `Values.unbuilt` or returns, instead of
crashing on what the mistake left missing), and when the first mistake gathered sits on the typed line
(`QuickReload.the_typed_line_was_refused`, its `typed_line` set from the session's shown lines), the server answers
`stopped 1` and that mistake's listing as the full compile prints it, then keeps listening
(`refusal_of_the_typed_line`). The program shows it as it shows a refused full compile. A mistake anywhere else,
or one only the checks after the swap find, is still answered `full`. A saved file the server reads again
(`QuickReload.fresh_model`) goes on past its mistakes the same way: a type nothing declares stands in as `nothing`
(`NameResolution.Types.unresolved`), the gathered mistake answers `full`, and the server keeps listening.

## A typed line is checked on what it built

Before it answers a typed line, the server proves what building the line recorded, not the whole program
(`SwapChecks.checked_the_line`): the recorded sites (the present values, the proven checks, the loop narrowings,
the guards, the lost writes and the literal conversions) and the narrowed reads that this answer's building added,
the ones past the counts taken before it built (`sites_before`, `reads_before`), and the rules after building on the
line's own fresh walk alone (`check_the_typed_walk`: a call inside an argument, a range's step, an unused name), so a
typed line is refused as a full compile refuses it. A refusal there is answered `full`.
The rules after building on every other file's walk (the line's fresh one is in the list,
`QuickReload.take_a_fresh_walk`) and the whole program's checks then run after the answer, as for a save
([below](#the-checks-run-after-the-swap)), and a refusal they find is printed on the program's console. On Theseus
the whole checks took 64-70% of a typed line's 11-17 s (spite_compiler#784).

## A type that holds a new class dispatches again

When building a changed body or a typed line hands a class to a `type` that never held it (`Context.fillers_added`
moved: a typed `names[0]` shows a `String` through the session's `_loop.shown_value(Console.Debuggable)`), the
functions that call through that type were lowered with a dispatch over the classes it held. The server counts each
type's classes before it builds (`GrownTypes.count_the_fillers`), and when a type grew it lowers again, beside the
rebuilt functions, every built function that calls through it (`dispatches_again`, `asks_a_grown_shape`: a
`ShapeCall` on that type among its values, read from the representation, spite_compiler#842); their built code is unchanged, so no study runs
for them. A type with an attribute among its members is answered `full`, since its attributes may be laid out
for the classes it held.

## A reload reaches only what the running program has

A quick answer swaps code into the running program, so everything that code makes or calls has to be there already
or be written in the same reload. Building the new code can add a class the program never had: a typed `names[0]`
shows a `String?` through `Console.Debuggable`, which adds `Spite.Absent` for the absent case. Before lowering, the
server lays out every class of the program that has no layout yet and gives it the next class id
(`QuickReload.lay_out_the_new_classes`, `Layout.lay_out_a_new_class`), as a full build would. After lowering, every
call of a written function must go to a function the reload writes or the program runs
(`WrittenFunctions.first_unwritten_call`, the check a full build crashes on). A call to a function the server built
but the program's build left out (nothing called it) lowers that function too, and so on for what it calls
(`QuickReload.wrote_the_reload`); a call that still goes nowhere is answered `full`, naming the function, instead of
ending the server while it answers.

## A save of the same bytes is unchanged

A reload asked when no program file differs from the digest the server kept, and no file of the program's folders
is one the server never built (`QuickReload.adds_a_file` maps the folders again), answers `unchanged`: nothing is
built, lowered or swapped, and no checks run after it, unless a newer question stopped the last ones. A new file
answers `full`.

## A new private function is swapped in

A changed file that adds a function whose name starts with `_`, and changes nothing else of the class's shape, is
answered quickly, as an added private attribute is: the new declaration is read into the kept class
(`NameResolution.Reading.read_function`), and the functions that call it build it as any function they reach. It has
no kept text, so the whole-program studies run again for it
([The studies read only the rebuilt functions again](#the-studies-read-only-the-rebuilt-functions-again)), and the
reload writes it as a function the running program lacks. A removed or retyped private function still goes `full`.

## A reload asks again which defaults a constructor leaves out

A build that swaps code leaves out the defaults each constructor replaces
([OPTIMIZATIONS.md](OPTIMIZATIONS.md#defaults-the-constructor-replaces-are-never-made)): a naive build that made them
all made a whole resolver for each of the compiler's helper objects (spite_compiler#802). A development build is
instant (D4433), and a naive program that makes what it never reads is not: it decides this as the plain build does,
a default only left-out defaults read included ([below](#a-reload-makes-a-default-it-reads-again)). A constructor leaves out a default it writes before anything reads
its object, when the default's value is a constant or makes an ordinary object (no singleton, no `drop`) whose
defaults and constructor change nothing but that object and never stop the program, and no default that stays reads
it. A making that reading as written cannot judge (a list literal appends to the list it makes,
`var names = ["common", "windows"]`, and the append tells the list's observer) is run to its end on what it makes
([OPTIMIZATIONS.md](OPTIMIZATIONS.md#a-making-that-runs-to-its-end-on-what-it-makes-is-quiet)); a singleton it
reaches is never left out, its first use is kept where the default was; and the rounds go on until no constructor
leaves out more, since a helper's `Context(no_program, no_resolver)` is quiet only once `Context` itself leaves its
resolver out. Option (b) of D4433, the shape of the code alone in one round, left all three out: `Program()` or a
list literal in a helper's defaults kept every object that holds the helper whole, and the naive compiler made a whole
`Context` and resolver for each variable it built, taking over 170 s for a test it had built in 37 (spite_compiler#854).
The program behaves the same in both builds.

What a constructor leaves out rests on the bodies of the classes its defaults make, so every quick answer asks the
rule again over the kept program with the rebuilt functions in place (`QuickReload.keeps_the_left_out_defaults`,
a few milliseconds). The defaults each constructor runs instead (`<constructor>$defaults`) are lowered with every
answer and swapped when their code changed. When a constructor now leaves out other defaults, it is lowered again
too if it was rebuilt; when it was not, or when the set of constructors that leave defaults out changes (the code
that makes their objects calls the other defaults), the answer is `full`.

## A reload makes a default it reads again

A build that swaps code also leaves out a default only left-out defaults read
([OPTIMIZATIONS.md](OPTIMIZATIONS.md#a-default-only-left-out-defaults-read-is-never-made)): a helper's
`var no_program = Model.ProgramModel()`, read only by the `Context(no_program, no_resolver)` its constructor replaces,
is never made, and its slot holds null. Without it the naive compiler made a `ProgramModel` and a resolver for each
helper it made and compiled console_error in 67-72 s where hr9's took 34 s; with it, 35 s (spite_compiler#854). Which attributes
anything reads is studied once over the whole program (`HighProgram.read_attributes`); a quick answer adds what its
rebuilt functions read and asks the rule again, so a reload costs what it rebuilds.

The manifest lists each attribute left out this way (`unread <Class.attribute>`). When a reload or a typed line reads
one of them, it is no longer left out: the reload lowers `<Class>._attribute_defaults$reload_fill` with that
attribute's default, as for [a new attribute](#a-reload-moves-objects-to-new-attributes), and `_reload_settle` makes
it in every live object of the class before the new code runs, so the code that now reads it finds what the plain
build would have made.

## The studies read only the rebuilt functions again

When a rebuilt function calls, reads, writes or makes other things, the server checks that the program's
whole-program answers stay. What each call may write is kept between answers: the server reads only the rebuilt
functions again into the kept study (`Assignments.read_again`: each one's calls and writes take the place of the
old ones, and every reach is worked out afresh when asked), instead of reading every body of the program. Which
functions wait is kept the same way (`Waits.keeps_its_answers_with`): a rebuilt function that no started work
reaches (through `start`, `Parallel` or a function value a started function calls), that takes no function as a
value, starts and hands on nothing new, writes no singleton's
attribute itself and waits exactly when it waited before cannot change which functions wait or which singletons are
locked, shared, atomic or steady, so the kept study takes its new calls and nothing else is studied. Any other
rebuilt function has the whole program studied again, as before.

## A function built the same is not lowered again

The server builds again every function of a changed file, but lowers only those whose built code changed: the
printed high representation with its constants, and the line of every statement, compared with what the server
kept (`QuickReload.changed_once_built`). The log's `lowered` line names them. An answer that changes a default or
adds an attribute lowers every function it built again, since what a function's code holds then rests on more than
its own text (the range a default gives an attribute nothing writes, the new layout). A save that changes one function of a
file therefore lowers that function alone; a function whose lines moved is lowered again, so its place table stays
right. A function the running program does not have is lowered whatever its text
(`QuickReload.runs_in_the_program`): the server kept the text of every function it built, also of those the
program's build left out because nothing called them (a session's `get_names` before a typed line reads `names`).

## A run starts from the kept build

A build that swaps code keeps, beside the manifest, `<program>.build_host` (the manifest as built) and
`<program>.build_key` (a digest of the compiler that built it and the build's flags). A `spite --hot-reload` or REPL
run first looks at them (`CommandLine.CompileServer.KeptBuild`): when the executable is there, the compiler and the
flags are the same, and every program file the kept manifest lists has the digest it lists (the session's files and
anything else the build wrote under `.spite/` aside), the run
puts the kept manifest back as the running one and starts the executable at once, without mapping or building
anything, and starts the compile server beside it as after a build, or takes the one its last run left resting
([A program started again reuses its compile server](#a-program-started-again-reuses-its-compile-server)). Any other run builds as before.
`<program>.build_kept` says which it did, on every such run: `started the kept build`, or `built again:` and why
(there is no kept build, the kept build has no key or no manifest, the compiler changed, the flags differ, or the
first file that changed; `tests/hot_reload_says_why_it_built_again`). The standard
library is installed with the compiler, so a new compiler is the only way it changes.

## A development build proves after the program starts

The build that starts a `--hot-reload`, `--repl` or `--repl-port` program leaves out the proofs that only judge the
program (`PROOFS.md#a-development-build-proves-after-the-program-starts`), so the program starts as soon as it is
translated (D4439, under D4433). The compile server proves them once it has built the program it holds
(`Server.judged_at_the_start`), and logs `proved after the start in <ms> ms` with what it found. A refusal is printed
on the program's console at its next check point, as the checks after a swap are: `spite: the proofs after the start
refuse the program now running (a save that fixes it clears this):` and the compiler's own listing. The program keeps
running; the next save that compiles is checked after its swap, and when those checks pass the server prints
`spite: the checks after the swap pass again`. A program started alone proves once its server starts (its first save
or typed line). So a `--hot-reload` build accepts what `--check` accepts once the server has checked, without the
start waiting for it. A reload's own compile (`full`) and `--check` prove everything before they answer.

## A program started again reuses its compile server

A run started again on the same build does not wait for a fresh server (D4438): the first typed line of a kept
build on Theseus waited 75 s for a new server to build the whole program. When its program ends, the run (or the
watcher, for a killed run) writes `<program>.compile_server_asks` (so running checks stop) and sends `ended`. A server
that still holds the kept build, the one `<program>.build_host` and `<program>.build_key` describe, answers
`resting <n>` and keeps listening; any other server answers `ending`, writes its stop file and ends. A server holds the
kept build when it started on it (the running manifest was the kept one) and no answer since changed a program file
or handed a type a class it never held (a typed line that only builds the session's line function leaves it as
built). Resting, it forgets the text of every typed function it built (`QuickReload.forget_the_typed_lines`), so the
next session's lines are lowered and compared with what the new program runs, never with the last session's.

The next run of the same build, a kept start or a build that wrote the same manifest and key, first sends
`take <mark>` to the server the port file names (`Launch.takes_a_resting_server`), where the mark is the digest of
`<program>.build_host` and of `<program>.build_key`. A resting server whose own mark is the same answers `taken`, and
the run hands the program that server's id and starts a watcher for it. Any other answer (`busy`) means another
build: the run stops that server and starts a new one, as before. The log says `resting <n> after its program
ended`, `taken by a run of the same build after rest <n>`, or `ended with its program: it holds other code than the
kept build`.

A resting server ends by itself after a quiet while: the watcher waits 300 seconds (`Launch._quiet_seconds`, short
because a server holds the whole program in memory) and sends `quiet <n>`; a server still in rest `<n>` answers
`ending` and ends (`ended after a quiet while with no program`), and one a run took since answers `busy` and stays
with its new program. A program started alone (the spec runner's) keeps the old watcher: its server ends with it.
`tests/hot_reload_run_again_takes_the_resting_server` and `tests/hot_reload_server_rests_after_a_killed_run` show
it.

## The checks run after the swap

The server's quick answer swaps code in without proving it (decision 3 of spite_compiler#727, D3850). Right after it
has sent the answer, the server runs every proof over the program it keeps, the rebuilt functions in place
(`SwapChecks.checked_after_the_swap`), and logs `checked after the swap in <ms> ms` with what it found. A refusal
(a check the proofs find, a local nothing reads, a lost write) is printed on the program's console at its next check
point (the server appends it to `<program>.compile_server_says`, which `Spite.HotReload` prints and removes, since the
server has a console of its own): `spite: the checks after the swap refuse the code now running`
and the compiler's own listing. The code stays swapped in; the next quick answer runs the checks again, and when they
pass the server prints `spite: the checks after the swap pass again`. The checks never hold the next answer: a
reload compile writes `<program>.compile_server_asks` before it connects, the server looks for it after each proof,
and when it is there it stops the checks (`checks after the swap stopped ... for a newer answer` in the log),
answers, and runs every check again after that answer, so the newer code is proven with the older. A reload that goes `full` compiles and proves the
whole program as before, so it refuses or clears the code itself. A refusal that makes the translation impossible
(parse, resolution, building) still refuses the swap at once: the server answers `full`.

A rebuilt function's literal conversions (`var _hint_color: Color = "#ebe4cd59"`) are proven before lowering
(`LiteralConversions.prove_the_new`, spite_compiler#750, D3942): a site whose conversion and literal an earlier site
already holds takes that site's answer, since the kept program's bodies have been optimised and lowered since and the
evaluator would give up on them; a new pair is evaluated, and the log's `spent` line counts the new ones it could not
evaluate. So the checks after the swap accept what the plain build accepts.

## A development build runs no optimisation pass

A build that swaps code runs no low pass over any function, the standard library's included (D3746, D4433: a
development build is a plain translation and answers at once; only a release build takes the time to optimise).
D3751's cleaning of the library functions after the digests is gone with it: it cost about a tenth of a first build
(4 s of 37 on Slop's hot_reload_check) for library code that runs fast enough unoptimised while a program is being
written. The digest is of the lowered code, so a reload compares unoptimised code and leaves out every function the
program already runs.

## A development build keeps each value in its own frame slot

A build that swaps code gives every value of a function its own frame slot and finds no lives
(`Allocation.keep_each_value_in_its_slot`, set by the emitter for `program.hot_reload`), as a resumable function
always has: no register allocation, no live sets, no shared slots (D4439, spite_compiler#810). The live sets were sets
of register and block pairs, and an unoptimised generated body of a big program (a slice of 69 pods) grew one past
268 million entries. Each instruction now reads its operands from the frame and writes its answer back, so
development code runs slower than before; a release build allocates registers as it did. The frame holds one slot per
value, so a very long function takes a big frame: the prologue still touches each page as it lowers the stack.

## Not built yet

What the issues list: a first build that is not the whole program (a run with changed files still builds everything
before the port opens; the kept build only covers a run with nothing changed), the compile server answering a typed
REPL line that keeps a `var` or adds a typed function (it is compiled in full), an edit that removes or retypes an attribute, changes a
signature or an enum, or removes a private function, taking the server's path (it goes `full`), an object default reaching the objects already made, a reload held while a
`Concurrent` waits inside a function it swaps, a REPL `var` of a `union`, a `type`
or a function, `load` of a file outside the program's folders, the scratchpad REPL of a folder with no program, the
studies kept for a rebuilt function that takes a function as a value (it studies which functions wait again,
about 2.4 s on Theseus), and the lowering of an answer (about 0.9 s on Theseus, mostly the routines the lowering
writes for the whole program).
