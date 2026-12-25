# Spite: the whole language on one page

Everything here is enforced by the compiler. When it rejects something it says what to write instead, and it
never warns: it errors or it is fine. A file that does not read or parse lists every such mistake in it as
`path:line: error: message` (its spelling first; once it spells right, every syntax mistake, one for each broken
statement or declaration); the other errors come as `path:line: error: message (in Class.function)`, each printed as
soon as it is found and the whole list every time (no cut-off); the same mistake again elsewhere is one short line
ending `(as above)`, errors a fix resolved are named in one `void: <places>` line, and the last line counts what is
left (`3 errors`); a hot reload's answer does the same across saves (`3 errors, 2 from before: <places>`, or
`no errors`), and a REPL line's answer always has them in full. A later stage
waits for the earlier one to be clean, so fix the list and compile again. Every compile first rewrites your files into the one
style (`formatted path` is printed), so what you read back may differ from what you wrote (a UTF-8 byte order mark at the
very start of a file is removed with a `fixed:` line; one anywhere else is an error). A file must be UTF-8: a byte that is not, such as a Latin-1 `é` a script saved, is an error at its line naming the byte, its offset in the file and its column, so write files from scripts as UTF-8. Where a mistake has
exactly one fix the compiler makes it and prints `fixed: ...`. A file you save while a compile (or a hot reload) runs
is never overwritten by its fix: the compiler leaves it (`note: it changed while it was being compiled, so it is left
as it is ...`) and the next compile or reload reads your text. A file you move or delete while a compile runs is left
out of that compile, as if it was never there. A statement shape the compiler refuses but cannot fix (a walk in
markup) is told with the rest of the errors in one compile. The list is under
[the compiler fixes](#the-compiler-fixes-what-has-one-fix).
The [documentation](https://github.com/mortaro/spite/blob/master/README.md) has a page for
each part of the language; this page is the working set.

Code blocks are fenced as `gdscript` only so GitHub colours them: GitHub has no Spite highlighter yet. Every
one of them is Spite, not GDScript: write `.spite` files.

## Run it

Run every command in the program's folder (`cd program`): the compiler builds the folder it runs in, and nothing
is given by position.

```
spite                                   the development build, run: reloads every save, listens for lines on a free port it prints
spite --release                         the optimised build, run: what you ship and measure (every pass, no port, no swap)
spite --connect --command="..."         send a line to the program a plain spite runs in this folder (it finds the port)
spite --debug-memory                    print the allocation balance at the end; writes <name>.classes (object number, class); a block written after its free stops it (the program wrote memory after freeing it)
spite --repl                            run with a console of Spite lines (a REPL)
spite --repl-port=4000                  listen on that port, and stay up after the constructor returns until a line ends it
spite --validate-unreached              check the code nothing reaches too: every file and function, called or not (builds nothing, keeps an old executable; with --build it also builds)
spite --build                           build .spite/build/program.exe without running it (--release --build: the optimised one) (on Linux: .spite/build/program, no ending, already executable)
spite --validate-unreached --optimization-report=report.md   list what was not optimised (heap objects, lists, copies, overflow checks, text literals still made, loops kept out of bands, lookups that walk their parents, links to a parent and whether they can be lost), each with its line and why, linked relative to the report (absolute when on another drive); with --validate-unreached it runs every optimisation but the machine code, so it lists what a build would, except that the heap objects, lists and copies are the ones a line may let go: only a build says which it really made on the heap, and it also lists every drop place (what goes and why)
spite --low-ir                          also write .spite/build/program.low_ir.txt; each drop, free and retain ends with | site: the name, line and why (scope end, overwrite, last use, the proof that frees it); threads show as named instructions (a thread running _pool_worker, lock, unlock, wait on the condition, wake, pause), never a system's function
spite --machine-code --build             also write .spite/build/program.machine_code.txt: the bytes of every function in hexadecimal, each beside the low instruction (as --low-ir writes it) they were made from
spite --high-ir                         also write .spite/build/program.high_ir.txt: each function as the compiler holds it; a folded operation reads (6 folded from cut subtract 1), a check it dropped (index add 1, proven to fit)
spite --final-classes=.spite/final --validate-unreached   write every class as it ended up, merged, in the project's folder structure (as written, summed: markup kept as written, plus the setters the compiler adds, as they are; a program class where its file sits, a class loaded from outside under its root's folder, the library's classes whole under `library/` and the program's patches to them at the top)
spite --final-classes=.spite/final --desugar --validate-unreached   the same with no markup and no sugar: tags as calls, live blocks as `_live_*` members, a choice inside a choice of tags as one `if` per branch with a `chose_<line>` flag, operators as the calls they make (`a.sum(b)`, `not a.equals(b)`, `a.get_at(x)`, `a.set_at(x, v)`, `a.negated`) and each attribute's generated `set_x`/`get_x` printed as functions; without --final-classes, --desugar is an error (both are Build fields: `var desugar = true` beside `var final_classes = ...` in spite/build.spite does the same)
spite --player-count=2                  a field the program's spite/build.spite declares (kebab-case)
```

**Iterate on the running program, not by rebuilding**. Start it once with a plain `spite` (the development build:
hot reload, and lines on the first free port from 41000, held from the first try so programs started together never
share one, printed and written to `.spite/build/<name>.repl_port`)
and keep it running. It ends when its constructor returns, unless a client is connected then; `spite
--repl-port=4000` stays up after the constructor until a line calls `Program().exit(0)`. The port belongs to that run:
a run the program starts of its own executable (each test `Test` runs apart) goes on without it (on a given port
saying `spite: another run of this program serves ...`); a given port another program holds stops the start with
`error: the REPL could not listen on 127.0.0.1:4000, which another program holds: build with another --repl-port`.
The listener has no authentication, on `127.0.0.1` only; a connection opening like a browser's request is closed. Save a file, then send a line of Spite: `spite --connect --command="..."` (in the folder; `--connect=4000` from anywhere)
first swaps in every save the watcher has seen, then runs the line in the program and answers one JSON line, the
value and its class or the compiler's error; objects keep their state. A line sent while the constructor still runs
waits at each check point until every attribute of the program it reads (through the program's functions it calls)
is set, one that may be `null` and starts `null` counting as set once it holds a value; if the constructor returns
first, it answers `'snapshot' is not set yet at this point` instead of running. A line is ordinary code: an expression
answers its value, a statement runs, `program` is the entry instance and its members are named bare, and a `var`
or `func` stays for later lines. Ask instead of printing (`World().player.health`, `goblin.roar()`,
`Monster.attributes`); there are no commands and no breakpoints. A line meets every rule the program's own code
meets (privacy, no call inside an argument, a `T?` narrowed before use, names), and its error names the line as
typed instead of a file and line: `values._swap(): error: '_swap' is private to 'Values': ...`. A line has no
file, so it reaches a singleton by its name. A reload that
adds, removes, renames or retypes an attribute moves the live objects in place (refused only when a class outgrows
the room its objects have), and one that changes a constructor's tags assembles its running components again, each
tag taking back its object; a reload that changes an enum's values other than by adding new ones last (a value's
number included) is refused, the program keeping all of its old code: end it and start it again. A save that changes function bodies, defaults or adds a private attribute or a private function is translated alone (a save of the same bytes answers `unchanged`) by a compile server the run starts beside the program (`game.compile_server`), in seconds, and proved right after the swap (a refusal is printed on the program's console until a save fixes it); any other save is compiled in full by the server, which then builds again, while the program goes on with its old code (it says `spite: the save is compiled in full, ...` once, and a newer save made meanwhile replaces the answer; the program never starts a compiler;
before the server listens a save waits, `spite: the compile server is not listening yet, so the save reloads once it
listens`, and a line waits for it). A line whose reload is refused (a save that does not compile, or that changes
what a reload cannot take) answers `{"ok":false,"error":"..."}` with the compiler's words, never nothing. Reflection
follows a reload: `Psd.call_declarations`, `Hero.functions` and the other reflected source facts answer the new
source, even through an object the program already held. When the program ends, however it ends, its server ends with it. Until then it keeps working after the
shell that started the run is closed. A line that crashes stops only that line: its answer is `the line crashed, and
the program goes on:` and the report, and the program goes on from the check point where the line ran. A save whose
new code crashes right after the swap (until the loop that swapped comes round again) is reported, its swap taken
back (`spite: the new code crashed right after the reload, so the program goes on with the code it ran before: save
again to reload`), and the program goes on from that check point with its old code; the next save swaps in as usual. Another run of the same program started meanwhile never takes the crashed code. A run with nothing changed starts the last build at once; otherwise its first build prints a line per phase
(`spite --hot-reload: building (41 s)`; only on a terminal, never piped), and while it builds a count every 10 s
(`building, 5120 functions built, 312 waiting, last Game.Hero.update (95 s)`), so a long one is not mistaken for a stall. A development build accepts every
program a release build accepts and proves what it proves before the program starts, so it refuses what a release build refuses
(its fixes restart the compile as a release build's do, so it tells the same fixes, the ones a first fix exposes included); a save (or a line) that breaks a proof code in another,
unchanged file rests on is refused the same way, the answer naming that file: change it too, or start again. A
line or save that calls a function the program never called compiles it then, but a save that first calls `Program().live_allocations()` or `live_bytes()` in a `--hot-reload` build that never counted them is refused: start it again. A `--debug-memory` run still balances
after reloads: what new code brings in is freed at exit. Use `--validate-unreached` only for the code nothing reaches yet
or for a program that cannot stay running, and run the tests before calling the work done. Measure speed only on
`spite --release` (no `--debug-memory`); `--release` with `--hot-reload`, `--repl` or `--repl-port` is refused, and a
Linux build made on Windows is always the optimised one: `--optimized` only sets
`Build.optimized` and does not make the program faster. A field of the program's `spite/build.spite` that no flag sets is
read from its variable (`PLAYER_COUNT=2`), then from a `.env` line in the folder. `--target-operating-system=linux`
writes a static ELF64 Linux executable (System V, threads and fault reports as on Windows, `--build` or `--validate-unreached`
only from Windows; a compiler built for Linux runs, hot-reloads and serves the REPL there as on Windows); a `.dll` is refused while compiling; a self-contained `.so` opens through Spite's own loader and one built on the C library through the system's dynamic linker, both called with the System V convention; files, folders, processes, sockets, time zones, secure random and decimal reading run on raw system calls, no libc; a compiler built for Linux builds for Linux when no target is given, itself included; `--target-operating-system=mac` is refused up front, no Mac executable is written yet
([compiler.md](https://github.com/mortaro/spite/blob/master/documentation/compiler.md#linux-builds)). Every answer is one JSON line. The
REPL is in [repl.md](https://github.com/mortaro/spite/blob/master/documentation/repl.md).

A program lives in its own folder, and `spite` run in it runs it. Every program has the standard library with no
`load` line: the compiler reads the folder of the system it compiles for (`windows`, or `--target-operating-system`'s),
which loads `common` itself, from the library built into the compiler's executable (`spite_standard_library://`) or the folder
`--standard-library-path=<folder>` names (relative to the program's folder; `Build.standard_library_path`, a `Path`).
A flag naming no folder or a folder without `common` and the system's folder is an error. A `load` of the library in use
(`load "../spite_standard_library/windows"`, from older programs) is removed with a `fixed:` line, and a `load` of
another library is an error naming `--standard-library-path=` instead. Errors and crash reports name a library file
`spite_standard_library://common/spite/list.spite`, the same on every machine. `load` is for the program's own packages, and `game/`'s every sub folder is a
class whose own file is the one named like it (`game/engine/renderer/shader.spite` is `Engine.Renderer.Shader`, and
`game/engine/physics/physics.spite` is the class `Engine.Physics` itself; a folder with no such file is an empty
class, `Engine.Renderer()` makes an empty object). The entry class is the program's root: `game/game.spite` is
`Game`, and the program's classes are nested in it (`Game.Engine.Renderer`, its `name_with_outer_classes`), written
without the prefix since a bare name looks from the inside out. Every class of the standard library is nested in `Spite`
(`Spite.String`, `Spite.Class`, its `name_with_outer_classes` too), and `Spite` is reached last, so it is written
`String` and `Class` where nothing nearer has the name (`Spite.Class` is rewritten to `Class` there, with a `fixed:`
line, in the program's own files) and `Spite.Color` where the program's own `Color` is nearer: the nearest class wins. A file or folder named like a
library class is the program's own (`game/string.spite` is `Game.String`, `game/color/` is `Game.Color`), and so is the class of
a program or loaded folder named like one: in a program `json`, `Json` is its own class and `Spite.Json` the library's; with a loaded folder `color`,
`Color` is the library's and `Color.Shade` the folder's; the
library's class is reopened only from a loaded folder named `spite`: the one beside the program's folder
(`repo/game/` the program, `repo/spite/string.spite`, `repo/spite/class.spite`, `repo/spite/build.spite`,
`repo/spite/environment.spite`), which the entry loads with `load "../spite"`, and one inside a loaded folder
(`patches/spite/` in a loaded `patches/`). A `spite/` inside the program's folder is a folder like any other: the
compiler moves it to `../spite/` and adds the `load` (or rewrites a `load "spite"` already there), with `fixed:` lines,
and refuses when `../spite/` already holds a file of that name, when other programs sit beside the program's folder
(the `spite/` there would reopen the library for them too), or when the program's folder is its repository's top (move the source down: `repo/game/game/`
beside `repo/game/spite/`). Several programs in one folder share the `spite/` beside them; a package reopens the
library from a `spite/` beside its own folder, which it loads. A call the library's class lacks while a root file is
named like it says to move that file to `../spite/`. Every loaded folder is a root class
named after it: `weather/weather.spite` is `Weather` and `weather/forecast.spite` `Weather.Forecast`, and a loaded `package/` without
`package.spite` gets an implied plain class `Package`, so `package/engine/renderer.spite` is `Package.Engine.Renderer`,
written `Engine.Renderer` where nothing nearer has `Engine`; a repository's source folder named like it (`framework/framework/ui/text_field.spite`, loaded as `framework`) is written and named `Framework.Ui.TextField`, in `name_with_outer_classes`, test names and errors too; the standard library's folders make no root class. Nesting is naming only: a nested class holds
no object of its outer class, reads none of its attributes, and privacy is unchanged. Inside a class, every class
around it lends its names bare: in `framework/button.spite`, `Component` is `Framework.Component` and `Shade` the enum
`framework/framework.spite` declares. A bare name looks in the class's own `enum`/`union`/`type`, then each outer
class nearest first (its nested classes and declarations) up to its root, then the library's root class `Spite`, which
declares `Nothing` (no name of yours hides it) and holds every class of the library (`Class`, `String`), then the
other loaded roots' classes. A package's file never reaches into the program loading it: in `kit/pipe.spite`, bare
`Function` is `Kit.Function` or else `Spite.Function`, never the program's own `Game.Function`. A
class holds one member per name: an `enum`, `union` or `type` named like a class nested in it is an error (`'Framework.Component'
is both the enum 'Component' this class declares and the class of 'framework/component.spite': ... rename one of
them`); case keeps attributes and functions apart from classes and types. `Framework.Framework.Component` is
rewritten to `Framework.Component` with a `fixed:` line. A file and a folder of one
name side by side (`engine/renderer.spite` beside `engine/renderer/`) is an error, since a dotted name means one
thing. A class that hides another class visible from a class around it (`Physics.Plugin` beside a root
`Plugin`) is an error naming both; a class named like a standard-library class is not (`Geometry.Vector3` beside the
library's `Vector3` is fine, and hides it inside `Geometry`). A loaded root's folder named like another loaded root
(`framework/projectile/` beside a loaded `projectile/`) reopens that root, so `Framework.Projectile.Spot` written
anywhere is that hiding error, naming both folders and suggesting nothing: give the folder a name no root has. Three or more classes in one folder whose names start with the
same whole word (`HighBlock`, `HighFunction`, `HighValue`) are moved by the compiler into the folder `high/` and named
`Block`, `Function`, `Value` (only the program's own classes written in files count, so `spite/function.spite` reopening
`Function` is fine, a move or rename also rewrites the comment links, `load`s and markdown page links it changes and counts them in its line (`...; 3 links and 1 load follow it`), and folders never count: `network_client/`, `network_server/`, `network_shared/` side by side are
fine). `load "folder"` inside a function loads another package (it takes literal text: a
folder path relative to the file, never absolute, or `repository@commit/folder` for a pinned repository, never a folder
on another computer (`//server/share`, `file://server/share@...`); only its last
folder, the root and its class, must be snake_case); a file at the same dotted path
reopens the class: same-named functions, attributes and enums replace (an enum declared again is its whole new
list of values), the rest are added; a replacing attribute keeps its type and a replacing function or constructor its exact signature, parameters (count, order, names, types) and answer, an error at the reopening's line even when nothing uses the class, naming a library class's declaration (`'_place_of' answers a Path where the class first declares it, at spite_standard_library://common/spite/volume.spite:20, and this reopening makes it answer an Integer: a reopening replaces a function's body, never what it answers, so give the new function a name of its own`; a changed parameter is `'hit' takes (damage: Integer) where the class first declares it, and this reopening makes it take (damage: String): a reopening replaces a function's body, never what it takes, so give the new function a name of its own`, and for a constructor `... a reopening replaces a constructor's body, never what it takes, so build the class from another value with a conversion of its own, named 'Hero' with one parameter named 'from'`); a class that writes no constructor has the one the compiler makes, `Hero()`, so a reopening's `func Hero(starting_level: Integer)` changes it (`'Hero' takes nothing where the class first declares it, since its first file writes no constructor and the compiler makes 'Hero()', and this reopening makes it take (starting_level: Integer): ...`) and a written `func Hero()` replaces it; a cast constructor the class lacks (`func Hero(from: String): Hero?`) is new and may be added; a reopening may not name a local, parameter or attribute like any function of the class. A reopening of a reflection class (`Class`, `Function`, the other `Spite` classes describing the program) adds functions but cannot declare one the class has, by its library name or the name read (`get_is_singleton`, `is_singleton`, `name`): `'is_singleton' is a reflection function of Spite.Class, and reflection functions cannot be replaced`. A file of the program is a class of the program's root (`game/world.spite` is `Game.World`),
never a reopening of a loaded folder's class, and a file directly in a loaded root is
that root's own class (`mods/monster.spite` is `Mods.Monster`); a loaded folder reopens another root's class through
a folder named like that root, `mods/game/monster.spite` for `Game.Monster` and `mods/package/monster.spite` for
`Package.Monster`, or by being a folder named like that root (`load "patches/package"` after `load "package"`: any
number of loaded folders named alike are one root): put a replacement in a folder loaded after the one it replaces,
since the last load wins, with no error, also between two versions of one package (a member it does not declare
stays; a replaced function still keeps its signature and an attribute its type, between versions too; one file still
declares each name once, `'Physics3D.World' declares 'describe' twice: ...`). Load order is the order the `load` lines
are met: the program's own folders first, then its `load`s top to bottom, each loaded folder's own `load`s right
after it, the standard library always before all of them. A folder matches in
either order (a patch loaded first still reopens the package's class and loses where both declare a name), a loaded
folder named like the program reopens its classes, the entry class too, and a loaded folder named `spite`
(`load "../spite"`, `load "x/spite"`) reopens the standard library. Two `load`s of folders one inside the other are an error
(load only the outer one). A `load` under an `if` must be decidable from `Build` fields and literals, and a `load`
inside a `while` or `switch` is an error. A folder some file names in a `load` is a package of its own, never also a
class of the folder around it. `Build` follows the same order: a loaded package may reopen it in its own `spite/build.spite` and declare
fields (read and set by flag like the program's), and where it and the program's `spite/build.spite` declare one field the
package's declaration stays, a flag setting it either way, so a package names its fields after itself
(`assets_cooked`, never `production`). A repository pinned with
`load "../engine@6c7dca9/core"` is the root class `Core`, and two commits of one repository are that one root: where
both declare one name the commit loaded last wins (the program settles it another way by loading a folder of its own
named like the root after both, `load "patches/core"`; a file at its root is its own root's class). A pin writes only the folder it
names into `.spite/git/`, with what its files load or link to in that commit; a program that asks for `.source_files` gets whole commits. Nothing that came with a program runs while it compiles: git works only in its own copy of a repository in the user's folder, and a copy is believed only with this machine's seal (otherwise fetched again); a package fetched from the internet can't pin a path or `file://`. A package opens the files
beside its own source through `class.source_files` (or `$item_type.source_files`, or `Recipe.source_files` for a
class by name), a `List<File>` of every file that declares or reopens the class, and a folder's class's
`.source_directories` a `List<Directory>` (empty for a file's class): absolute paths on the machine that built it, never a path relative to where
the program runs.
`preload "assets"` is written like `load` (literal text on its own line, relative to the file, under an `if` only on
`Build` fields) and carries a folder's whole tree, or one file (`preload "assets/logo.png"`), local or pinned in git
(`preload "../art@a3f2c91/textures"`), in the executable as read-only data. Read it through a singleton beside the
attributes, `var assets = Volume("assets")`, named by the last folder exactly as spelled on disk (never class-cased):
`assets.file("levels/first.txt")` and `assets.directory("levels")` answer the usual `File` and `Directory`, whose path
says the volume, `assets://levels/first.txt` (`File(that path)` is the same file; a plain path is always the disk).
`entries()`, `read_as_string()`, `read_as_buffer()` (binary), `byte_count()` and `exists` read it; every writer answers
its failure (`false`, `null`), and `Process`, its `working_directory` and `FileSystemWatcher` refuse a volume path.
`Path` knows the form: rooted, `parent` stops at `assets://`, `is_on_a_volume`. Errors: a missing path (load's
words), two folders making one volume name, a one-letter name or `https`, `http`, `ssh`, `git`, `file` (`rename the
folder`), `Volume("x")` with nothing preloaded as `x`, a literal `File("x://...")` naming no volume, and a `preload`
no `Volume` reads. A preloaded folder leaves out names starting with `.`.
A name that resolves to no class is `unknown type 'X'`, with `did you mean
'Component.Eye'?` when a class ends the same way: an environment's folder (`server/`) is not part of the name. With
exactly one such class, the compiler writes it in your file for you (`fixed:`), in a type, in a call and in an
attribute's default (`Server.Component.Eye()` becomes `Component.Eye()`, `var request = Request()` becomes
`Http.Request()`); in a loaded folder's file, which is never rewritten, it stays the error. A name written with
codegen values (`Node<Item>`) is written only as a class taking as many; a renamed library class is never written in
for you. A fix that would leave the file as it was stops the compile with
`this fix leaves the file as it was, so it is not made again and the compile stops: ...` instead of restarting.
A program's settings and arguments reach it as typed, from bash, PowerShell or `cmd` alike:
`/Game/Legacy/` stays `/Game/Legacy/`, so do not work around Git for Windows' path rewriting.

## A file is a class

```gdscript
var name = ""
var health = 10
var target: Monster? = null
var friends = List<Monster>()

func Monster(starting_name: String) {
    name = starting_name
}

func hurt(amount: Integer) {
    health = health - amount
}

func is_alive(): Boolean {
    return health > 0
}
```

- The file name is the class name (`monster.spite` is `Monster`). A file holds declarations only, in this
  order: a `singleton` line, `generic $name` lines, enums, unions, types, variables holding singletons
  (`var console = Console()`), public variables, private variables (`_name`), each group with a default before
  those without one, the constructor, cast constructors, preset constructors, public functions, then private functions (`a file holds
  declarations and nothing else` for a statement at file level). One blank line stands between two groups of
  variables that both have some, none inside a group. A class of another system's library (`Windows.Kernel32` in a
  Linux build) counts as that library makes it, so a file is grouped the same for every target. A file in the wrong order is put back in order by the compiler
  (`fixed: ... moved it up, since a file is ordered`), stable inside each group, comments moving with their function;
  a file the program loads from past its folder is grouped too when it is in the program's repository (the nearest
  folder at or above the program holding `.git`; a stale `.git` pointer counts as none), which also takes the fixes found after building (a needless check, a loop a member
  template replaces, a renamed member) as the program's own files do, and a file outside it (another repository, a package, the library) is never refused over its order;
  the library's `Buffer`, `ForeignCallback` and `Spite.*` classes keep their attributes as written because the
  compiler lays them out as written. Every `var` has a default value (`a variable is given its value where it is
  declared, so write '=' and the value`), except an attribute the constructor gives a value on every path (below).
  Defaults are given in the order their reads need, not the written order: a default reading or writing another
  attribute (directly or through a function of its object it calls) runs after that attribute's default, so a public
  default may read a private attribute below it, in any file of the class, and nothing is moved or refused for the
  order. A circle, or a default reading or writing its own attribute, is an error (`the default of '_first' reads
  '_second', whose default reads '_first': the defaults are given in the order their reads need, and these need each
  other in a circle, ...`, `writes` where it only writes). Reflection (`.attributes`, `.functions`) and what follows
  it (the JSON and byte conversions) follow the written order after the rewrite. A
  name starting with `_` is private to its class, for reads and writes alike (`'_hidden' is private to 'Secret'`).
- The function named like the class is the constructor. Do not write an empty one: a class without a constructor
  is made from its defaults, and `func Monster() { }` is an error (`has an empty constructor: delete it`).
- The entry class needs one: a program whose entry has functions, no constructor and only idle attributes (literals,
  `Console()`) never runs anything, and building it is an error (`nothing in this program ever runs: ...`). No other
  name starts a program, `main` and `constructor` included. `--validate-unreached` does not ask, since a folder others load needs none.
- A constructed object is kept and used: `Report(text)` written as a statement of its own is an error. A class
  whose construction is the whole point is a function instead (`report(text)` on the class that needs it).
- A program is a folder, and it starts by constructing the class of the file named after the folder
  (`game/game.spite` is `Game`). That constructor takes no arguments: settings come from `Environment()` and
  `Build()` below. Every value on the command line is named (`--player=value`, a bare `--verbose`) and is read
  only as the `Environment` or `Build` attribute it sets, never by its text or its position.
- `return` is always written. The return type is written `(): Type`. No return type means it returns `Nothing`,
  so `return 1` there is `'one' answers nothing, so 'return' takes no value`.
- Only `while` exists. There is no `for`, `break` or `continue`: an early exit is part of the loop's condition.
  Prefer the member templates below.
- There is no `self.`: members are read by name and functions called by name. `this` is the instance itself,
  only for handing it to something (`registry.record(this)`); `this.name` and `this.helper()` are errors.
- One function per name, no overloading (`'Shop' declares 'price' twice`): an argument is cast to the
  parameter's type. The last parameter may be
  `...values: List<Type>`, and the caller writes the values one by one (passing a whole list there is an error;
  `...words: String`, not typed as a `List`, is `'...words' receives the arguments as a list: write '...words: List<Type>'`).
- A call is never passed straight into another call: compute it first into a named `var` and pass the name,
  `var token_text = source.slice(start, end)`. The error: `'text.slice(0, 1)' is called inside an argument of
  'console.print': compute it first into a named 'var' and pass the name`. The holes of a text are not
  arguments: `"{names.count} names"` is fine.
- A constructor is not an argument either, on any line: make the object on a line of its own and pass its name,
  `var token = Token("number", token_text)`, then `tokens.append(token)`. The error:
  `'Bundle.CounterButton(screen.id)' is constructed inside an argument of 'world.create_entity_from_bundle': a
  constructor call is never an argument, so make it first on a line of its own, 'var counter_button =
  Bundle.CounterButton(screen.id)', and pass 'counter_button'`. That goes for `Label(Font())` and
  `buffers.set(List<String>())` too. A constructor read at once is fine (`Order().total`). Passed
  directly as an argument of a statement, the compiler makes it first itself, named for its class (`fixed:`), unless
  that name is taken in the function or the class; the error then names the first free name, `label_2`.
- The two branches of an `if`/`else` never compute the same call (`'measure(2)' is computed in both branches`):
  compute it once before the `if`. An operator, or a call by an operator's name (`at.sum(1)`), does not count.
- An `if`/`else` never sits directly inside a branch of another `if`/`else`: move the inner decision into a
  function named for what it decides, or use one `switch` when both test which member of a union or which value
  of an enum a value is. A
  flat `else if` chain (any length within the file's 1200 statements, like a `switch`), and an `if` with no `else`, are fine
  (an `else` holding only such an `if` is formatted into the chain: `} else { if other { } }` becomes `} else if other { }`). The error: `this 'if'/'else' is inside a branch of
  another 'if'/'else': move it into a function named for what it decides`. Markup is the exception: an inner
  `if`/`else` whose branches place tags (a tag standing, given to a `var` or returned anywhere inside a branch) is
  allowed, in a constructor's assembly, among a tag's or a wrapper's children and in a function returning tags
  (`if themed { if disabled { <Label text="greyed" /> } else { <Label text="lit" /> } } else { <Label text="plain" /> }`);
  one that only chooses a value is still the error. Each tag is its own object: a live run that stays in a branch
  takes back its tags' objects, one that leaves it drops them, and coming back makes new ones.
- An `if` whose body is only another `if`, neither with an `else`, is an error: write one condition,
  `if modified and size { ... }`.

## Names, comments, unused things

- A variable, parameter or attribute never has the name of a function of its class: `var stem = file_stem(path)`,
  never `var file_stem = file_stem(path)` (`the variable 'file_stem' has the name of a function of this class`).
- `snake_case` for variables, attributes, parameters, functions and enum values; `PascalCase` for classes,
  enums, unions and types; never a single letter except the axis names `x`, `y`, `z`, `w`; never an abbreviation
  (`message` not `msg`, `index` not `idx`, `value` not `val`). An enum, union or type named in the wrong case (`enum job_kind`) is renamed `JobKind` in its file. A local or parameter with one right spelling is renamed in the file (`fixed: 'msg' abbreviated, ...; renamed it 'message'`, `myValue` to `my_value`); the rest are errors: `the variable 'n' is a single letter`,
  `'temp_file' abbreviates 'temp', which could mean 'temporary' or 'temperature': write the word you mean`. The language's own
  type names follow the rule: `Integer`, `Boolean`, never `Int`, `Bool`. File and folder names are snake_case too: one of the program's own with one right spelling is renamed on the disk with every `load` naming it (`fixed: the folder 'BadFolder' was not named in snake_case, ...; renamed it 'bad_folder'`, `ToolHelper.spite` to `tool_helper.spite`); capitals in a row are one word, so `HTTPHelper.spite` becomes `http_helper.spite` and `x_y_plot.spite` (class `XYPlot`) becomes `xy_plot.spite`, and `XYPlot` written names the class of `xy_plot.spite` (`XyPlot`); a taken new name (compared without case), a library or pinned file, or a `load` that only runs through the folder stays the error. The program's own folder is never renamed, nor its entry file named after it; `x_y.spite` beside `xy.spite` is refused, since both name `Xy`.
- A function whose whole body answers a same-named member of an attribute a caller can reach is an error (`'get_name' only answers 'owner.name': remove it, and write 'token.owner.name' where it is called`), and so is a `get_` function reading another object's stored attribute under any name (`lefts.count`; a getter that works its answer out, `name.upper_case`, is not one). An attribute private with no getter (`_connection`), a differently named question (`is_atomic`), a call passing anything but its own parameters, and the functions the language calls by name (`equals`, `drop`) are allowed.
- A local that is never read is an error (`'total' is never read: remove it`); one never assigned whose value is a
  literal or a name is removed by the compiler (`fixed: ... removed it`), and so is one whose value was worked out
  while compiling when a fix took out all that read it. One whose written type converts its value stays as written with no
  error when the conversion does more than work out its answer (`var north: Gate? = "north"` runs `Gate(from: String)`, which
  prints, assigns, may `crash` or holds a number that may not fit); a conversion that only works out its answer goes with the name. Assigning is not reading, and no
  spelling silences it. A parameter the signature needs but the body ignores is named `_name` (`the parameter
  'amount' is never read: remove it, or name it '_amount' if the signature needs it`); a `_name` that is read is
  renamed `name` in the file, with a `fixed:` line. A walked class used only as a type argument (`Box<part>()`) is read. The parameters of an operator function, of a one-parameter
  `set_<attribute>` and of a template over members need no `_`. An unread parameter of a function that replaces another by reopening is renamed `_name` for you (`fixed:`), since a replacing function keeps its parameters; the `_` does not count when the two are compared. A function nobody calls is never reported as unused; `--validate-unreached` compiles and checks it, outside a generic class, so a mistake in it is an error there, while `--build`, a run and a development build check and fix only what the program reaches (a mistake in an uncalled function waits until something calls it). A file nothing names is not checked or formatted by `--build` or a run, in the program or a loaded package (a mistake in it waits until something names it), yet the `load`s it writes still apply, so the skip never changes what builds; `--validate-unreached` reads, checks and formats every file of the program's folder and its packages, and a `--repl` session reads them all, and a reflection walk reads only the classes its next step keeps (`Part.nested_classes["Wheel"]`, `Class.instances["Wheel"]`, `[n]`, `first` and `is_empty` read no further than their answer; `count`, `last`, `map_names()`, `filter` and `each` read them all). A use inside a branch a codegen test rules out (`if $slot_type == Entity { ... }`) still counts, so
  a parameter only that branch reads is not unused in the other instantiations.
- An attribute nothing reads is an error too (`the attribute 'world' is never read: remove it`). A private `_name` attribute is checked too. A member of a `type` nothing reads is never an error: like a public function, a `type` may be there for other packages. So is an attribute of a class that a `type` the class fits names, whether the program passes the class as that type or only asks `.satisfies_type(Named)`: removing it would change the answer.
  Its name written in `attributes["..."]` (`Tag.attributes["label"]`, `attributes["_open"]` in its own class) counts as a read, so it is kept.
  Assigning it is not reading it, and a read counts only for its own class: `tag.label` reads `Tag.label`, not
  the entry's `label`, in a function nobody calls too, and the standard library's `x.filled_bytes` reads no program class's `filled_bytes`. In a generic class's function nobody calls, `first.label` reads `label` only of the classes that template can reach: the classes its copies are made for (`Shelf<Box>`), the classes its file names, and the classes those hold or answer. A public attribute of a folder the program `load`s is not checked, since
  code the program does not load may read it, except a singleton binding (`var world = World()`), which is an
  error unread anywhere: a class that needs the singleton binds it itself (`the attribute 'world' is never read: remove it, or read something of it if what making it does must stay`: removing it also removes what its making does, adding wrappers for one). A template over a `Attribute` counts only when it reads the value
  (`x.attributes[attribute].value`). An attribute kept as a marker that a walk inspects through `attribute.name` or
  `attribute.class` is unused, so say what the marker means some other way. A function nobody calls still
  reads what it names, except one of the standard library's: `other.red` in an uncalled `Color.equals` reads no `red` of yours.
  A call `chore.job()` is never a read of an attribute `job` holding a value, only of an attribute holding a function, and `names.count` reads the computed attribute `count`.
- A write to an object only this function holds, never read after it, is an error (`'made.count' is written here
  and 'made' is never read after it: 'made' is a 'Tally' only this function holds, so the write is lost when it is
  let go. ...`). The object is one a constructor, `copy()` or a function that always answers a new one made: an own
  function, another object's (`maker.make()`), or one answering a local it made and only reads or writes through
  (`var made = Tally()`, `made.count = 1`, `return made`); a later `made = Tally()` counts too. A write inside a
  `while` to a local made outside it is judged when the loop only writes that local and nothing after the loop
  names it, and so is `first = 3` in a loop to a local read from a list item. A read anywhere in the loop, a call
  through the local, or handing it on keeps the write.
- The words other languages use for things Spite writes differently (`none`, `nil`, `undefined`, `self`,
  `new`, `import`, `require`, `elif`) are errors wherever they appear, naming the Spite form (where the Spite form is
  the one meaning, `nil` as a value, `self.name`, `new Monster(`, `} elif`, the compiler writes it with a `fixed:` line), so none of them
  can name a variable or a parameter either: `var none: Long = 0` says to write `null`. Pick another name
  (`no_handle`, `empty`). `load` is reserved too: it always loads a package, so a function that loads something
  says what (`load_texture`). So are `type` and `singleton`, never a name even after a `.`: a kind of thing
  is `kind`, the one object is `instance`.
- A number is plain digits with `_` between digits for reading (`1_000_000`, `0.000_01`); there is no exponent
  (`2.5e3` is rewritten to `2_500.0` with a `fixed:` line, a misplaced `_` dropped the same way).
- `class`, `attributes`, `functions` and `instances` never name an attribute or a function (nor a
  `get_`/`set_` one): reflection gives every object those members, and the JSON and byte conversions and every attribute walk read
  through `value.attributes`. The error suggests the class's name in front (`table_attributes`). A local may use
  them.
- No name is taken by a language beneath Spite: `short`, `default`, `register`, `static`, `unsigned`,
  `stdout`, `near`, `far` and `pascal` are ordinary names for a variable, attribute, parameter or function, and
  so are `allocate`, `make`, `retain` and `release`. Do not rename around C. (`int`, `char`, `bool`, `min` and
  `max` are still errors, as abbreviations.)
- A function body holds no empty lines: the blank line is where a second function wants to be, so name the part
  below it and call it. The formatter (and so every compile) deletes one you write.
- A file holds at most 1200 statements, its file content budget: more is an error (`this file holds 1201 statements, over its file content budget of 1200: ...`), with no way to lift it; it is told alone (no fix is written and the file's other mistakes wait), and a file of any length (an `else if` chain of thousands of links) gets it, never a crash. Every statement counts as one at any depth, and so does a class-level `var`; a statement spread over many lines is one. Comments, blank lines, closing braces, function headers, the entries of an enum, union or type, and the cases of a `switch` (the `switch` itself is one) count nothing, so an enum or an exhaustive switch over it can be any size. Get back within it by cleaning up, not by cutting the file at the number: group state into an object, and give each concern a file of its own.
- A comment is one line, right above a function or at the top of the file (the class's heading; one anywhere else
  between declarations is moved there), and nothing but a link to a markdown heading:
  `# notes.md#why-this-exists` (relative to the folder of the file it is in, like `load`; the file and the heading must exist; anchors as GitHub makes them, a repeated heading's second one `#details-1`). One inside a function or inside an `enum`, `union` or `type` body is an error. A link may be absolute, `# https://github.com/mortaro/spite/blob/master/documentation/style.md#comments-are-links`: the page after `/blob/master/` is checked where its folder (under a folder of the repository's name) is found beside the file's folder or one above it, and not checked where there is none; any other absolute link is an error. The standard library's comments are checked too and are absolute only (a relative one there is an error); a package's comments are not checked, so their links never stop a build.
  Anything else, including `//` and `/* */`, is an error. If the code already says it, do not write it.

## The compiler fixes: what has one fix

A mistake with exactly one fix is not an error: the compiler writes the fix into your file, prints
`path:line: fixed: ...` and compiles the fixed file, so read the file back before editing it again. Each `fixed:`
line is a change it made: two fixes in one statement are both made. It fixes:

- declarations out of the file's order, and a union or `type` that two classes of a folder declare alike (moved to
  the folder's class, see Values);
- a path naming a folder and then its own file: `Framework.Framework.Component` becomes `Framework.Component` (`'...'
  names 'Framework' twice, and a folder is its own class: wrote 'Framework.Component'`);
- a class of the file's own folder written through it, anywhere a name is written (a construction, a type, a
  generic argument, a member read, a tag): inside `sidebar/`, `Sidebar.Picker()` becomes `Picker()`,
  `Sidebar.Picker.Mode` becomes `Picker.Mode` and `<Sidebar.ClassPicker />` becomes `<ClassPicker />`; the path stays
  when the class declares that plain name itself, for a standard-library class beside a program class of that name (`Spite.Function` beside your own `Function`) and for a class of
  a folder around it (`Game.Picker` inside `game/sidebar/`);
- a local or parameter name with one right spelling (camelCase, a doubled `_`, an abbreviation with one expansion, a
  read `_name`), and a keyword one letter off at the start of a line (`retrun`);
- a local or attribute nothing reads whose value and every write do nothing, and statements after a `return`;
- a `Float` or `Integer` written beside a literal that says it (`var grow: Float = 0.0`), and the `<...>` of a
  construction its literal arguments decide (`Vector3<Float>(1.2, 1.3, 1.8)`), see Values;
- a `load` of the standard library in use (its system folder or `common`), which is removed: every program has it;
- a line ending in `\r\n` or a lone `\r`: a Spite file ends every line with `\n`, and the whole file is written
  back that way;
- a check on a proven value (`fallback`, `crash` or `if`), a local copied only to narrow (every use names the source, a
  copy of a copy included: `var receiver = call.inner` then `var source = receiver.inner` leaves `call.inner.inner`), an `if` that only returns
  what `fallback` answers, and an `if` or `while` the compiler decides while compiling (an `if` always true becomes its
  body; a `while` always false goes). A local taken from a narrowed path is proven too (`crash thing.store`,
  `var held = thing.store`: `if held` loses its `if`). A fixed check or decided `if` rests on what was narrowed:
  when a call or a loop's next pass takes that narrowing back, the compile fails on it and leaves those lines as
  written.

A mistake whose fix is a choice stays an error. Fixes are written only inside the namespace the compile uses as its
root: the program's folder and the `spite/` beside it. A loaded package's or loaded folder's file, a repository pinned
to a commit and the standard library are never rewritten, formatted or renamed: a mistake with one fix there is the
error, naming that file and line, and the package's own compile (`--validate-unreached` in its folder) fixes it. What the compiler
would remove only because of this program's reach (a copy or a check kept across any call, or read through a getter,
since what a call reaches depends on the program; a check of a value proven present only because this program never
stores `null` there) stays in the package with no error, since another program loading it may need it; optimising it
is invisible. So a loaded file is judged the same by a small check and by the whole game; a copy with no call before
its read is the error everywhere.

## Values

- Numbers: `Integer` (32 bit, the default), `Long`, `Tiny`, `Short`, `Byte`, `UnsignedShort`, `UnsignedInteger`,
  `UnsignedLong`, `Float` (the default for decimals), `Double`. A decimal is always written with its point, never
  as a whole number: `speed * 2.0`, `half_of(4.0)`, `Vector3(1.0, 2.5, 0.0)`, `1.0..2.5` (a whole number where a
  `Float` or `Double` is meant is rewritten with `fixed:`; generic code and a walk's copy per attribute keep their `0`). `Boolean`. `String` (double quotes only; escapes
  `\n`, `\t`, `\r`, `\\`, `\"` and `\{` for a literal brace, in any order: `"\\\{"` is a backslash and a brace; a
  text inside a hole keeps its own escapes and holes). One character is a `Rune`: `text[index]` is the `Rune?` starting
  at byte `index` (`null` out of range or inside a character), `rune.unicode` its Unicode number (`"é"` is 233),
  `Rune(233)` makes one (halting outside Unicode or on a surrogate), `String(from: rune)` its text
  (`var character: String = rune`), which is how it prints and sits in `"[{rune}]"`; `==` compares runes, and a text compared with a rune casts through `Rune(from: String)` (one character;
  other text, empty, several characters or bytes that are no UTF-8, is `null`, never a halt), so a one-character test is `letter == "/"` (also when `letter` is a `Rune?`).
- A `String` is immutable: no function writes into a text, every member answers a new one. A text is an
  object, so `second = first` names the same one, and `second = "{second}A"` gives `second` a new text, `first`
  unchanged. Build text by assigning the name again: `text = "{text}{piece}"`, `text = text + piece`, one character
  `text = "{text}{Rune(code)}"`; a join starting with the name it is stored into appends in place while nothing else
  holds the text. Bytes become text with `buffer.read_as_string()` (`null` unless UTF-8).
- No cast syntax: the right side is cast toward the left. `"age {3}"` is `"age 3"`; `var total: Integer = "12"` reads
  it while compiling. A value meeting another class is cast through that class's cast constructor, `func Color(from: String): Color?`
  declared in `Color` (only a function named after a class is one: `func distance(from: Integer): Integer` is an ordinary
  function), wherever it meets it (argument, `return`, assignment): `var paint: Color? = text` calls
  it, and the cast answers what the cast constructor answers (a `T?` is narrowed before a plain `T`); a generic class's
  cast constructor names its filled self (`func Wrapper(from: $held): Wrapper<$held>?`). A cast constructor may take a `type`, or
  name generic arguments that are `type`s (`func String(from: List<Printable?>)`), and then converts every value that
  meets them, compiled per class; one written for the class exactly comes first, and a class meeting two `type`s that
  each have one is an error naming both. A literal at that place
  (text with no hole, a number with its sign) is worked out while compiling in every build: `var paint: Color = "#ff8000"`
  needs no narrowing, one that answers `null` is a compile error (`the literal "x" does not convert: 'Color(from: String)'
  answers null for it`), a `T?` holding one is proven present so a check of it is refused, and a cast constructor that needs a
  run (asks the system, prints, a singleton) or past the step budget for the program's own literals stays a `T?` (only
  literals the program wrote spend it, so the answer never depends on where its folder sits; the library's literals
  and the paths the compiler writes, such as `source_files`, are always worked out on their own); a local holding a
  literal is not one. `Color` and `Path` are the pseudo literals: write one as its text wherever the class is wanted
  (`var tomato: Color = "#ff6347"`, `saves.joined("notes/today.txt")`, a default, a `return`, an item of a `List<Color>`), and a text that
  arrives while running into a `Color?` or `Path?`
  ([Pseudo literals](https://github.com/mortaro/spite/blob/master/documentation/values_and_types.md#pseudo-literals)). A cast constructor is never
  called by name (`Color("#ff8000")`, `Integer(text)` and `Float(count)` are errors: write the value where the class is
  wanted), and a class with no such cast constructor is an error naming it (`IpAddress declares no
  'IpAddress(from: Point)'`). A class has three kinds of constructors ([constructor, cast constructor and preset constructor](https://github.com/mortaro/spite/blob/master/documentation/classes_and_files.md#constructors-cast-constructors-and-preset-constructors)): its constructor, a cast constructor (`func X(from: Y): X?`, always its class's `?`, which the compiler writes when it is missing, after `: X` or with no answer on a function that returns values; `func X(from: Y) {` returning nothing is an error at its own line, since a constructor names its parameter otherwise; one with no `null` path needs no narrowing; `String`, `Boolean` and `Buffer` cast constructors may answer plainly, since a value's text, truth and bytes always exist) and a
  preset constructor (`func Pi(): Float`, called `Float.Pi()`: one `return` of literals, `null` included, other preset constructors or a constructor call on them; folded while compiling only when that constructor reads nothing, so `Random.Unpredictable()`, `return Random(null)`, seeds from `Cryptography.SecureRandom` at each call). Anything with a `String(from: X)` (numbers, `Boolean`, enums, a class the program gives one in its reopen of `String`) casts to text wherever a
  `String` is wanted: `label.text = clicks`, `show(clicks)`, `return clicks`, `names[badge]` on a `Dictionary<String, V>` (a whole number given as its key is cast to its text: `scores[7]` is
  `scores["7"]`). So a
  text of one hole and nothing else, `"{clicks}"`, is rewritten to the direct form (`fixed:`); elsewhere name the text first,
  `var clicks_text: String = clicks`. Arithmetic is done in the left side's type, so write the wider operand first: `total * count` with a `Long`
  `total`, never `count * total`, which is an error (so is an `Integer` plus a `Float`); a literal on the right that
  fits is fine. A constant that overflows `Integer` (`65536 * 65536`) is an error: write the number. A comparison is
  a call on its left side (`==`/`!=` `equals`, `<`/`>` `less_than`/`greater_than`), so the right side goes into the
  left's type like any argument and the wider number goes on the left: `total > count` with a `Long` `total`,
  `color_type == encoded[0]` with an `Integer` `color_type` (a missing byte equals nothing). Written the other way
  (`count < total`, `progress > -0.5`), the compiler swaps the sides with a `fixed:` line when the swapped form fits;
  where it cannot rewrite (both sides call something, a library or generic line) the error names both fixes, narrow
  by hand on its own line or swap the sides. Where neither order fits (an `UnsignedInteger` or `UnsignedLong` beside a
  signed number) it is the assignment's error alone: narrow one side first (`var converted: UnsignedLong? = value`). Nothing wraps silently: `+ - *`, unary
  `-` and the smallest signed value `/ -1` that do not fit their type halt naming the line in every build, signed
  and unsigned alike (the check is left out where the ranges of local numbers prove the answer fits: a `Long` total
  of `Integer` terms over a list, a remainder, a clamped value, a value bounded by a named number nothing writes, or worked out from such ones (`var _bound = _hundred * 2`),
  such as `floor.minimum(_hundred)` or `fallback amount < _thousand`, an unsigned or never negative number shifted right by a written count: `wide.shifted_right(32)` of an `UnsignedLong` fits an `UnsignedInteger`). A value put into a narrower number goes through its cast, which is `null` when it does not fit: `var small: Tiny? = count` is `null` for 300, and `var small: Tiny = count`, `take(count)` with a `Tiny` parameter or `return count` from a `Tiny` function is a compile error unless the ranges prove it fits (`if count <= largest { }`, a `Long` too, one side at a time; a clamp `if count > largest { count = largest }`; a named number nothing writes); write `var converted: Tiny? = count` on its own line and narrow that (a number written there that does not fit is a compile error; where the ranges prove it fits, the `crash`, `fallback` or `if` on it costs nothing in the executable). A number that may be null (`Short?`) is 0 when null only on its own line, `var zeroed: Integer = pair`; in arithmetic, a comparison, an argument or a `return` it is narrowed first. A whole number into a decimal just works. A decimal into a whole number (fraction dropped toward zero, so `-128.5` into a `Tiny` is `-128`) or a `Double` into a `Float` is written only on its own line, declared `T?` (`var whole: Integer? = reading`, `null` for `nan`, infinity or a whole part out of range): passing or returning it is an error. Each number class declares its cast from each of the other nine (`func Tiny(from: Integer): Tiny?`, no body: the compiler makes it one machine conversion), and a number meeting another number class goes through it like any class's cast constructor; it is never called by name. Where wrapping is the point (a hash), call
  `a.wrapping_sum(b)`, `a.wrapping_subtract(b)` or `a.wrapping_multiply(b)`, which keep the low bits. A whole number divided by zero (`/` or `%`) halts naming the line, and a divisor written as zero is an error; after `fallback divisor != 0` the check is gone. Floats keep infinity and not-a-number.
  An integer literal is an `Integer`: `var big = 3000000000` is an error (`does not fit in an Integer ... store it
  in a wider type`); write `var big: Long = 3000000000`. `%` on a `Float`/`Double` keeps the left side's sign
  (`-7.5 % 2.0` is `-1.5`). A decimal prints its shortest round-trip digits (`0.1`, `1e+21`, `1e-05`, `1e+51`), with an exponent below `0.0001` and from `1e+17` up (`1e+09` for a `Float`), and `inf` / `nan`.
- A `var` may redeclare a name in the same scope, with a new type: `fallback content.class == String` then
  `var content = content.trimmed` turns a `String?` into a `String`. The right side reads the old binding, then the old
  value is dropped. A shadowed name never read is removed with `fixed:`. A `var` never shadows a function it can see.
- Bits are functions on the whole numbers, never symbols: `value.shifted_left(count)`, `shifted_right(count)`
  (arithmetic on a signed type, logical on an unsigned one), `bits_and(mask)`, `bits_or(mask)`,
  `bits_exclusive_or(mask)`, `bits_inverted`, `one_bits`, `leading_zero_count`, `trailing_zero_count`.
  They work in the receiver's type, and a mask wider than the receiver is a compile error (in the standard library
  too; a literal that fits is fine): widen the receiver first. A count of the width or more shifts everything out,
  a negative one halts. Do not fake them with `/` and `%` by powers of two.
- Write the literal, not its type: `var grow = 0.0`, `var count = 0`. A `Float` or `Integer` written beside a literal
  that already says it is removed with a `fixed:` line (`var grow: Float = 0.0` becomes `var grow = 0.0`,
  `var scale: Float = 1` becomes `var scale = 1.0`), on attributes and locals; a type that says more stays (`Long`,
  `Double`, `T?`, a `type` or a union). The same goes for the `<...>` of a construction whose literal arguments decide
  every codegen value: `Vector3<Float>(1.2, 1.3, 1.8)` becomes `Vector3(1.2, 1.3, 1.8)`, while `List<Integer>()`,
  `Pair<String, Long>("Aria", 42)` and a construction with a non-literal argument keep theirs. Neither fix is written
  in a generic class, a walk's copy, a file holding markup or the standard library.
- A decimal literal beside a `Float` is a `Float` (`tenth == 0.1` is `true` after `var tenth = 0.1`). The
  last bits of a decimal result are never a promise: loops may fuse multiply-adds and reorder sums, except a loop
  that compares decimals with `==` or `!=`.
- Maths is functions on the numbers too, every name in full, never a `Math` class: on a `Float` or `Double`
  `square_root`, `arc_sine`, `arc_cosine`, `arc_tangent` (on a `Float` the arcs are functions that make a `Radians`, `ratio.arc_sine()`),
  `rise.arc_tangent_over(run)` (C's `atan2(rise, run)`), `power(exponent)`, `exponential`, `logarithm`
  (natural), `logarithm_base_2`, `logarithm_base_10`, `floor`, `ceiling`, `rounded`, `truncated`,
  `absolute`, `minimum(other)`, `maximum(other)`, `clamp(low, high)`, `is_finite`, `is_infinite`,
  `is_not_a_number`, and on a `Float` `distance_to(other)` (closeness is `a.distance_to(b) < tolerance`, no
  `is_near`), `linear_interpolate(target, amount)` and `sign`; on a whole number `absolute`, `minimum`, `maximum`,
  `clamp`, and `divided_rounding_up(by)` on an `Integer`. Angles are `Radians` and `Degrees` (one `Float`,
  `amount`; each converts to the other, so either is taken where the other is wanted): `sine`, `cosine` and
  `tangent` are the angle's and a `Double`'s, never a `Float`'s (`var angle = Radians(value)`, then
  `angle.sine`); vectors, matrices and quaternions take their angles as numbers in radians. `square_root` is one instruction and
  the rest are the standard library's own Spite code, the same bits on every system (no C runtime); do not write your own `sine` or square root from a series. Constants come from preset constructors, called on the
  class: `Float.Pi()`, `Float.Tau()`, `EulerNumber()`, `Infinity()`, `NotANumber()`, `Largest()`, `Smallest()` (the most
  negative), and `Integer.Largest()`, `Long.Smallest()` and so on (`angle.Pi` is rewritten to `Float.Pi()`,
  `fixed:`, while a value's read on the class, `Float.square_root`, is an error). Nothing halts: `(-1.0).square_root` is
  `nan`, and `nan` passes on through `minimum`, `maximum` and `clamp` (`nan.minimum(0.0)` is `nan`).
- Everything that is not a number, a `Boolean` or an enum value is a reference: passing, assigning and storing share
  the same object. `copy()` copies one level, `deep_copy()` all the way down (through unions and `type` shapes by
  the class each value holds; a union value has `deep_copy()` too; all new objects in the original's shape (texts, enum values, singletons and classes held as a `Class` are shared): an object reached twice (two attributes, a list and an attribute, a union, a cycle) is one new object in the copy, back references included, and so is a list or dictionary two objects share; on a `String` both answer a new text; a class that declares its own `deep_copy()` is copied through it wherever a
  deep copy reaches it); inside a class, a bare `copy()` or `deep_copy()` copies the object itself; the place an object has in a tree is never copied: a branch's `deep_copy()` has everything below it, no `parent` and is its own `root`, a `copy()` has no parent and no children, and nobody listening to the original hears either; a declared `Observer` attribute is shared by `copy()` like any object it holds, so its subscribers hear both, and starts with nobody in a `deep_copy()` or its own `copy()`. `drop()` runs when the last reference goes (a singleton's at the end of the program: the program's own newest first, each before the singletons it uses), and can't keep `this` (a store of it, of a function bound to it or of a list holding it, or a call that keeps it, is an error naming `copy()`: `var kept = copy()` then keep `kept`; reading it or passing it to a call that only reads it is fine): the object's own first, then what it holds (list items in order, then attributes in declared order), each with all it alone holds; freeing takes no stack per level however deep a structure is and wherever its depth is (first child, `left`, last link), so depth never decides how to build one (only a structure deep through function values still takes stack per level). Two objects that refer to each other (`parent.adopt(child)` where `Child(name, this)` stores the parent, and the parent keeps the child) are plain references: the compiler picks the back reference from how the program links them (an object a function makes, like `leaf = Leaf(this)` in a constructor, is the one pointing back, so `leaf` keeps its count), reads it as `null` once its object is freed, and frees the cycle (the owner's list may hold a union or `type` the child is in; a function two classes name is followed when the receiver's class is known); two objects made side by side and linked directly to each other are freed when neither leaves the function that made them (the later one points back; linked both ways through one attribute, `first.partner = second` beside `second.partner = first`, the compiler clears the slot that closed the cycle right before the names go, so that object's `drop()` reads `null`; a pair where one is reached through an attribute of an object the function made, `last.first`, and the other is held by an outer-block `var` is freed the same way, even when another function links them, while nothing the function made leaves it and that function is called nowhere else: the one reached through the attribute points back); an attribute whose default names its own class's function (`var act: Function<Nothing> = rest`) holds its object without a count when the program only calls it, narrows it, sets it to `null` or hands it to `subscribe`/`unsubscribe` of a `List`, `Dictionary` or `Observer` the class holds (a call through it holds the object for the call, and `copy()`/`deep_copy()` bind the copy's value to the copy); a cycle it cannot read this way is freed by a count that knows it (a store into an object nothing else holds yet, like a node a function fills before handing it on, never counts as closing one), at a drop point (the one that lets it go while such objects are few, later as they grow, at the latest once they have grown fourfold; every `drop()` of the cycle before any of its memory; in a program running work on threads too, at a drop point where no other thread runs the program's code), for example: such a pair where one of them leaves its function or that another function links (`first.join(second)`) other than as above, a pair a function that calls itself links the other way one attribute deeper (a function calling itself one attribute deeper each call, `pair_down(link.next, second)`, otherwise links a pair like any other), a back attribute that is not `T?` unless no child outlives its parent (each child made by its parent with `Child(name, this)` and kept only in its list, used only while that parent is held by `this`, a parameter or an outer-block local never assigned again, never returned, stored elsewhere, copied or handed to a function value, and no `drop()` of either class reading the list or the back attribute; then the parent's `drop()` runs and then its children's in list order), or a union or `type` one with a class that does not keep the child (a back attribute holding a union or a `type` is freed the same way when every class it may hold keeps the child; for a `type` that is every class declaring all its members). A back reference holds no count, so after a call that may free its object (`child.parent.leave()`), prove it again (`crash child.parent`) before reading it; an old proof halts at run time naming the attribute.
- `var item = list[index]` names the stored item: `item.x = 1` writes it, but `item = made` only renames the local,
  and an assignment nothing reads after is an error, also for a local a function answered with the item through any
  number of calls (`var found = top.of_level_5(0)`); replace an item with `list[index] = made`. Writing back
  `list[index] = item` after changing it costs nothing when nothing between can change the slot.
- An assignment runs its value before it reads its target: in `items[position] = moved()` a `moved()` that sets
  `position` moves where the value lands, and `boxes[next].amount = refill()` reads `boxes[next]` after `refill()`, in
  a state machine too. A proof of the target that the value's call may take back is refused there: name the object
  first (`var target = keeper.target`, then `target.body = made()`).
- `List<T>`: `[1, 2, 3]` (where another type is wanted a list or dictionary literal is its own type first, converted like a named one: `var json: Json = ["a"]`, `var json: Json = {"a": 1}`, `var bytes: Buffer = ["a"]`; `[]` there is an error; where a union is wanted a list, dictionary or object literal, an empty one too, becomes the only member it fits, `var content: Content = [1, 2]`; where more fit, the one of exactly its own type; else an error naming the members), `append`, `prepend`, `insert`, `remove_at`, `remove(value)` (the first element `==` `value`; nothing happens when none is), `remove_last`, `remove_first`, `first`,
  `last` (both a `T?`, `null` on an empty list, like `[]`: `var first = names.first` then `crash first`), `count`, `contains` (compares with `==`, so on a list of a class it asks the class's `equals`, the given one
  comparing attributes; to search by one member use `any(f)` or `find_by_<member>`; a list of texts or whole numbers only
  appended to, searched, compared with `==` and read gets a hash index from the compiler (a small one costs what a plain search costs), so `if not seen.contains(name) {
  seen.append(name) }` is how to write a set, never a `Dictionary` kept beside it; a list only appended to, taken from with `remove_first`, counted and peeked at is a queue whose `remove_first` moves nothing, so write a queue as a plain list, never with an index of your own; a list only appended to, counted, cleared and taken from by a scan for the smallest key (`if step.cost < held.cost { chosen = index }`, then `list.remove_at(chosen)`; whole-number or `Float` keys, `nan` included, `<=`, a kept key, a key read through a function, or ties broken by a whole-number attribute such as `or entry.key == held.key and entry.node < held.node`) is kept as a heap, and so is a `Dictionary<Node, Float>` taken from by a scan of `keys()` for the smallest value then `remove_at(best)`, where writing a node again is the decrease of its cost; so write a priority queue as that scan, never as a heap of your own), `index_of` (an `Integer?`, compared
  like `contains`), `is_empty`, `clear`, `reverse`,
  `join` (text, numbers, `Boolean` and enum values all join), never `add` or `pop`. `list[index]` is a `T?` (out of range gives nothing), and `crash names[index]` narrows it like a path,
  and so does `crash glyphs[code - 32]`, or any index with no call in it, with no copy into a local first;
  `crash names.count == 3` (or `>= 3`, or `> 2`) proves `names[0]` to `names[2]`, so does
  `var names = ["a", "b", "c"]`, `crash not names.is_empty` proves `names[0]` (a list's, never a dictionary's),
  as `if` and `while not names.is_empty` do for their body until it takes an item,
  and `while index < names.count` proves `names[index]` in the loop body, so the compiler deletes a `crash names[index]`
  inside that loop and prints a `fixed:` line). `[]` calls `get_at(index)`, which is only ever called through `[]`:
  `names.get_at(0)` is an error naming `names[0]` (passing `counts.get_at` as a value is fine). Every `[]` answers a `T?`, but for a `get_at` answering its own class (`Json`'s `json["key"]` is a `Json`). A
  list also has `remove_swapping(index)`; how much room it keeps is the compiler's.
  `Dictionary<Key, Value>` (insertion order) names its key type, then its value type:
  `Dictionary<String, Integer>()`, `Dictionary<Integer, Monster>()`, `Dictionary<Player, Party>()`; one type
  argument is an error. `dictionary["key"] = value`, `contains(key)`, `remove_at(key)` (nothing happens when the key is absent), `count`, `is_empty`, `clear`, `keys()` (a `List<Key>`),
  `values()`, `dictionary["key"]` (a `Value?`, through `get_at` like every `[]`, like `list[index]`: `inventory["shield"] == 0` is false for an absent
  key). Any number, `Boolean`, `String`, enum or object can be a key: numbers by value (key by the number
  itself, `created_layouts[entity]` in a `Dictionary<Integer, Layout>`, never by text made from it), an object
  by identity (one object, one key; the dictionary holds it), even though `==` compares attributes. A class that declares `equals` cannot be a key
  (key by what `equals` compares); nor can a nullable, a union, a `type`, a function value or a value class. A dictionary literal writes its
  entries, `{"cactus": "cacti", "foot": "feet"}` or `{1: 1, 2: 4}` (keyed `String` or `Integer` unless declared);
  a key written twice is an error, and an empty one is `{}` where its type is declared
  (`var scores: Dictionary<String, Integer> = {}`), `Dictionary<Key, Value>()` elsewhere. A list or a dictionary shows as text when its items do (`[1, 2]`, `{ada: 36}`), in
  `console.print`, a hole and a `String` place; `list.join(", ")` leaves the brackets out, and `console.debug(list)` shows any list, text items quoted (`["Bo"]`). All write a null item of a `List<T?>` (or a null value of a
  `Dictionary<K, V?>`) as `null`: `[null, 4]`.
- `Observer<Value>` tells who subscribed: `subscribe(function)` and `unsubscribe(function)` take a
  `Function<Value, Nothing>` (subscribing the same function of an equal instance twice is once; two function
  values are `==` when they name one function bound to equal instances), `notify(value)` calls each in the order they
  subscribed. A watched field holds its own, private and named after it (`var _helmet_observer = Observer<Helmet>()`),
  told after the field changes. `list.subscribe(function)` takes a `Function<ListChange<T>, Nothing>`: a
  `ListChange<T>` has `kind` (`'appended'`, `'inserted'`, `'set'`, `'removed'`, `'cleared'`, `'rewritten'` for
  `reverse`/`truncate`/`remove_where`), `index` and `item` (`T?`); a dictionary's is a `DictionaryChange<Key, Value>`
  (`'added'`, `'set'`, `'removed'`, `'cleared'`, with `key` and `value`). An observer type no code subscribes to costs
  nothing: its `notify` calls and its field are left out, so never guard a `notify` by hand. A list's or
  dictionary's observer is made at its first `subscribe`. A subscribed function
  never keeps its object alive, however it reached `subscribe` (a `Row` may hold the list it subscribed to); the link
  of a freed reader goes at the next `notify`, when a `subscribe`/`unsubscribe` meets it, or at the walk a `subscribe`
  makes whenever the links doubled. `subscribe` and `unsubscribe` cost the same on average however many are
  subscribed (an equal one is found by a hash, not by comparing with every link). A reader that also keeps its own
  function value (`act = given` in `keep(given)` called as `keep(changed)`, or `acts.append(changed)` into a list it
  holds) is freed while the program only calls, narrows, stores, clears or subscribes that attribute (for the list:
  `append`/`insert`/`count`/`is_empty`/`clear`, items called directly or kept in a local only narrowed and
  subscribed) and never copies the class; any other use keeps the count, and the count that knows the cycle frees it.
- A chain of templates, `teams.filter_active().map_leads().sum_age()`, runs as one loop with no list in between,
  element by element: each element's members run before the next element's, even ones that print, and that order is the rule.
  Your own template on `List` joins when it answers something and is one loop over every item that asks nothing else of
  the list. `each_` answers nothing: `teams.filter_active().each_grow()` asks every team first, then grows them.
- To remove many elements, never call `remove_at` or `remove_swapping` in a loop: `creatures.remove_where_dead()`
  or `numbers.remove_where(is_odd)` removes every one the test is true for in one pass and keeps the rest in
  order (never on a chain or a `Dictionary`). `truncate(count)` drops the tail. When the test is not a function of the element (a mask of
  rows), walk the rows, `swap(row, kept)` each one that stays, then `truncate(kept)`.
- `List<T>` is the only list. Whether a list keeps its items inline is the
  compiler's choice, never yours: an item read from a list is the item itself, so
  `var velocity = velocities[index]` then `velocity.across = 3.0` writes the item every other name sees, and the
  item may be kept, passed, returned and read after the list grows.
- A row of list items for a system: `var row: Moving = {position: positions[index], velocity:
  velocities[index]}` (`Moving` a `type`), then `mover.update_each(row)`. Its attributes are the items themselves, so
  `moving.position.left = 3.0` writes the list's item.
- A generic runner builds the same row with a walk: `var row = $row_type()`, then on the next line
  `fill_attributes(row, index)` whose template is `crash columns.attributes[attribute].value[index]` and then the line
  `row.attributes[attribute].value = columns.attributes[attribute].value[index]`: a `[]` read answers a `T?` and a row holds
  items, so the template states each read with a `crash` line before the fill. The compiler writes those checks
  and the literal in its place.
- Over sparse sets (each entity at a different place in each column), the runner first walks the attributes to
  fill `found: List<Integer>` with each one's place, then the fill template reads each attribute from its own
  generic singleton, after a `crash` line for each read (the places arrive as the parameter `rows`): `crash
  rows[attribute.index]`, `var stored_row = rows[attribute.index]`, `crash
  Column<attribute.class>().values[stored_row]`, then `row.attributes[attribute].value =
  Column<attribute.class>().values[stored_row]`. An index never holds another `[]` read. Choose
  per attribute with an `if` on `attribute.class == Entity` or `attribute.class.has_function("note")` (both decided while
  compiling), each branch one such line: `Entity(entity)`, or a reference column's value
  (`ReferenceColumn<attribute.class>().at(rows[attribute.index])`, after `crash rows[attribute.index]`) is counted
  for the row. Keep the index
  expression to parameters, `attribute.index` and whole numbers; work anything else out before the walk. The
  places may live in another object: pass its list straight in (`fill_attributes(row, matcher.rows)`) or read
  `matcher.rows[attribute.index]` into the line's `var` (its items are numbers in a `List`), and never copy them into a
  list of the runner's first.
- In a generic class that keeps values of a type it does not know (an engine's `Column<$component_type>`), use
  `List<$component_type>()`: one column class serves every component, and the walked row's line is
  `Column<attribute.class>().values[stored_row]` (after `var stored_row = found[attribute.index]`) for all of them.
- A system may take components as arguments (`update_each(position: Position, velocity: Velocity)`); the runner
  passes them with `system.phase_each(made_arguments(found))` on a line of its own, where `made_argument(argument:
  Argument, rows: List<Integer>): argument.class` is `crash rows[argument.index]`, `var
  stored_row = rows[argument.index]`, `crash Column<argument.class>().values[stored_row]` and `return
  Column<argument.class>().values[stored_row]` (an `if` on `argument.class == Entity` may choose another
  line, such as `return Entity(entity)`). The template's `Argument` parameter must be a word of its name (`made_argument(argument: ...)`), or
  it has no plural.
- `null` is only for `T?`: `var target: Monster = null` is an error; write `var target: Monster? = null`
  for none yet, or `var target = Monster()` for a default. In a generic class write `var system = $system_type()`,
  in a template `var made = argument.class()`, and a local a walk fills is `var row = $row_type()` then
  `fill_attributes(row, ...)`. An attribute the constructor gives a value on every path has no default:
  `var target: Pet` (and `var held: $held_type` in a generic class), below the attributes with a default; a path that
  leaves it without a value is an error naming the path, and so is anything that reads it first: a line of the
  constructor before it is given, a function of the class the constructor calls before then, `this` handed out
  before then, or another attribute's default. A default that only names a function of the class
  (`var act: Function<Nothing> = rest`) reads nothing; what calls or hands on `act` reads what `rest` reads.
  A reopening that replaces the constructor must fill the attributes
  without a default of every file of the class; one of a library class it leaves without a value is an error at
  that constructor, naming the library's declaration (`the attribute is declared at spite_standard_library://...`). A default the constructor always replaces that makes
  nothing else (a literal, `null` for a `T?`, an empty `List`/`Dictionary`) and no other default reads, directly or
  through a function of the class it calls or names, is removed by a `fixed:` line; one like `Pet()` stays and runs, and `= null` on a type without `?` stays an error.
- `null` assigned, passed, appended or answered where a type without `?` is wanted is a compile error too, never a
  default (`0`, `false`, `""`, an enum's first value, an object of a class or a `type`): `'null' is given where a
  Crate is needed, and a Crate never holds null: write 'Crate?' where none is a real answer, otherwise give it a real
  Crate`.
- To hand one stored component to a caller, return it straight from the singleton's storage: `func of(entity:
  Integer): $component_type?` ending `return column.values[row]`. The caller gets the stored item, so
  `layout.order = 3` writes the column; never return `.copy()` for this, since writes to a copy are lost.
- A runner that treats systems of one row and of several differently asks `if phase.arguments.count == 1 { }`
  of each `phase: FunctionDeclaration` it walks (`var phases = $system_type.functions.filter_name_ends_with("_each")`,
  then `phases.each(run_phase)`),
  or of one function, `$system_type.functions["update_each"]` narrowed first. It is decided while compiling, so the branch for the other arity is
  never compiled: a `Stream<$system_type, argument.class>` that calls `system.phase_each(row)` is made only for
  one-row systems. With a pattern whose functions take different counts, ask inside the walk instead.
- `fallback` and `crash` on a compile-time question fold like `if`: `fallback $slot_type == Entity` then `return
  value.id`, in a function returning `Integer?`, compiles for every `Slot<T>`, answering `null` where `T` is not
  `Entity`, with no run-time test (in one returning `Integer`, write `if $slot_type != Entity { return 0 }`);
  `crash $component_type.has_function("update")` halts every call in an instance whose type does not fit.
- `if $kind.function_waits("fetch") { made.rest() }` (and `function_writes_parameter`, `$kind.is_stateful`) keeps only
  the branch the class takes too, so the other may call what the class lacks; the copy is built after the rest of the
  program, since the answer reads every built function.
- Do not hand-optimise: the compiler folds `Build` fields and codegen tests, fuses chains, appends to text in
  place, puts short-lived buffers in the frame, computes two `Float`s side by side in an object at once where both get the same
  calculation (never write lanes or intrinsics by hand), keeps only the branch a constant every call passes takes and shakes
  out what is unused, on its own. Every such optimisation,
  and what it could ever change that you see, is in [optimizations.md](https://github.com/mortaro/spite/blob/master/documentation/optimizations.md).
- On a list or dictionary of a class or of text: `filter_<member>()`, `count_<member>()`, `any_`, `all_` (a `Boolean` member),
  `sum_<member>()` (a number), `sort_by_<member>()`, `find_by_<member>(value)` (a `T?`),
  `find_index_by_<member>(value)` (an `Integer?`, on a list, never a dictionary), `map_<members>()`,
  `each_<member>()` (a function that answers nothing). On a list of a union, `filter_<classes>()` keeps one member class and answers a
  list of it: `entries.filter_files()` is a `List<File>`, and `count_files()`, `any_directories()`, `all_files()`
  and `remove_where_directories()` take a member class the same way. A member is an attribute or a function that takes nothing; text has them too
  (`names.map_upper_cases()`, `names.filter_is_empty()`, `names.sort_by_length()`). A member that does
  not fit is an error naming what the template needs: `count_stars()` on a number member says `but 'count_' needs
  it to return Boolean (to add up a numeric member use 'sum_stars')`, and `each_size()` on an attribute says
  `'each_' needs it to be a function`.
- The yes-or-no ones (`filter_`, `count_`, `any_`, `all_`, `remove_where_`) also take a value of the enum of the
  one member typed with it: `posts.filter_published()` keeps the posts whose `stage == 'published'`. Two members
  whose enums list the value, or a member of that name, is an error. A question member `is_alive` may be asked as
  `filter_alive()`, `count_alive()` and so on when the class has no member `alive`. `map_` takes the plural
  (`map_names`; a call to `map_name` is rewritten `map_names` for you, `fixed:`), the plural `plural` spells (`String`'s computed attribute) (`map_people` for `person`, never
  `map_persons`), and two members with one plural are an error: rename one. A template of your own answering
  `List<member.class>` is declared in the plural too (`collect_members(member: ...)`). Over a list of a union, a name that
  is both a member class and an attribute every member has (`count_wheels`) is an error: rename one.
- A `while` that only walks a list doing what one of these does (`var index = 0`, `while index <
  items.count`, `total = total + items[index].price`, `index = index + 1`) is rewritten to
  `var total = items.sum_price()` for you (`fixed: this 'while' walked every element of 'items' only to add up
  'price'; wrote 'var total = items.sum_price()'`; the counter, the `0` or empty list it filled and a `return` it
  answers go with it; in a generic class or a walk it stays the error). Adding up the items themselves (`total = total + prices[index]`) becomes `var total: Integer = prices.sum()`: write that form, since `sum()` is `null` for an empty list and the typed place makes it 0. A `while` that can only run
  once (it leaves the function on every path, or a local flag or counter surely ends it) is rewritten to an `if`. The same goes for a `while` that only passes each element to one function of yours:
  `say_hello(names[index])` is `names.each(say_hello)`, and likewise `filter`, `count`, `sum_by`, `find`,
  `any` and `all`, on a list of anything, numbers and text included. Keep `while` for loops that need the index,
  pass more than the element, or walk state. A call that casts the element at its parameter (`show(index)` with
  `show(text: String)`) hands over the element's text, not the element, so that loop stays as written. Only one statement between reading the element and stepping is
  recognised, so `var label = item.name` then `labels.append(label)` is left alone: write `items.map_names()` yourself.
- A template sees only the element and the list, never your class: `names.each_say_hello()` looks for a member
  `say_hello` of each name; with this class's `say_hello` there, the compiler rewrites it `names.each(say_hello)`
  (`fixed:`). To call a function of yours with each element, pass it: `names.each(say_hello)`,
  `names.filter(is_short)`, and `any`, `all`, `count`, `find` (the first element it is true
  for, a `T?`), `sort_by` and `sum_by` the same way (`sum_by` totals in the number class its function answers,
  `Float`, `Long` or `Integer`, and a function answering anything else, a `T?` included, is refused; `sort_by`
  takes a function answering any number and sorts by that class's own keys), on a list of anything (a `Dictionary` takes only `each`, `filter` and `sum_by`,
  through its values; ask `dictionary.values().any(f)` for the others), chained with the member
  templates or not (`people.filter_active().each(greeter.greet)`). The function takes the element as its only
  argument and is bound to its instance: `greeter.greet` is `greeter`'s, and a library value's works the same:
  `keys.filter(counts.contains)`, `words.filter(greeting.contains)`, and each may be held too (`var check =
  greeting.contains` keeps its own copy of the text). `counts.get_at` answers `T?`, so it cannot order a
  `sort_by`: pass a function of yours that narrows it. A function that needs more than the element
  (`print_statement(statement, depth)`) keeps its `while`. `names.map(shout)` collects what a function of yours
  answers for each element, in order (`List<R>`, `R` what it answers; one answering nothing is an error), and
  `map_with_index(f)` / `each_with_index(f)` hand it the index too, from 0 (`f(name, index)`). A member of the
  element is still collected with `map_<members>()`, and a value computed from the element alone can be a read-only
  attribute (`get_double()`) collected with `map_doubles()`. A value that needs more than the element and its index
  is collected by a `while`. Ranges: `Range(from, to, step)` is the numbers from `from`, `step` apart, `to`
  included when the walk lands on it (`Range(0, 10, 5)` is 0, 5, 10; `Range(3, 1, -1)` is 3, 2, 1); it is generic
  over `Number` (`Range(0.0, 2.0, 0.5)` is a `Range<Float>`, `1.0..2.5` too, `1..3` a
  `Range<Integer>`; `count` stays an `Integer`); one that
  cannot reach `to` is empty (`Range(0, -1, 1)`); a step of 0 written out is an error, computed it halts. `from..to`
  is `Range(from, to, 1)`, both ends included (`1..3` is 1, 2, 3; `0..count - 1` the indices of `count` elements,
  `..` looser than arithmetic, tighter than comparisons); a written `Range(a, b, 1)` is rewritten to `a..b`
  (`fixed:`). A range has `each`, `map`, `filter`, `count`, `sum()`, `any`, `all`, `find`, `contains`, `first`,
  `last`, `is_empty`, `reversed()`, `to_list()`, `each_with_index`, `map_with_index`; write `(1..count).each(show)` (a `(` calls only on the line of what it follows, so a line starting with `(` is a statement of its own, as one starting with `[` is).
  The fixer rewrites a counter `while` whose body is one call of your function with the element (`each`), with the
  element and the counter (`each_with_index`), or `var x = f(element)` then `made.append(x)` into a list made empty
  just before (`var made = list.map(f)`, `map_with_index`), and a counter over numbers the same way into
  `(from..to).each(f)` / `.map(f)`; nothing wider. `map_` on a `Boolean` member (`map_is_alive()`)
  is an error naming `filter_`, `count_`, `any_` and `all_`. `Monster.is_alive` is no function value (a class is
  its `Class` object already, so `Monster.class` is an error too, and has no `is_alive`): pass an instance's, `monster.is_alive`.
  Two function values compare with `==` as the same function bound to equal instances (the instance's `==`, a number or a
  text by its value): `ada.heard == also_ada.heard` when `ada == also_ada`, never for two different functions; so
  `handlers.index_of(bob.heard)`, `contains` and `handlers.remove(bob.heard)` find and unsubscribe a handler in a
  `List<Function<Integer, Nothing>>`, inside a generic class too, and a given `equals` compares a function
  value attribute the same way. Comparing keeps nothing alive.
- `enum`, `union` and `type` declarations take no `=`, one entry per line, no commas:

  ```gdscript
  enum Job {
      'knight'
      'mage'
  }
  ```

- An enum's values are single quoted and resolve from where they are used. A reopening file that declares the
  enum again replaces it: its list is all the values the enum has, so adding one means restating the rest. An enum is a class, and `Course.values` lists its values
  in order, an ordinary list: `Course.values.each(list_course)` calls `list_course(course: Course)` once per value,
  unrolled while compiling (`$value_type.values` in a generic). Text becomes a value only as a `Course?`:
  `var course: Menu.Course? = name`; a cast constructor is never called by name.
  An enum named as a value, or `value.class` on one of its values, is its `Enum` (`.owner`, and `.values`, its
  `EnumValue` declarations by name, each with `.name` and `.number`).
  An enum, a union and a type are always declared inside a class: a file holding only one of its own name is an error. An enum's values may be given numbers with `=` on their lines
  (`'admin' = 99`), every value or none: an enum that numbers some values and not others is a compile error, and two
  values with one number are an error. Number them only where a C library, a file format or the network fixes the
  numbers; unnumbered values count from 0.
- A union is declared in the class that consumes it. One name and content declared by two classes of a root is moved
  by the compiler to the class of the lowest folder holding both (`farm/farm.spite`, the class `Farm`, its file
  created if missing), and every use is rewritten: plain `Pet` in every class inside that folder, `Farm.Pet` outside
  it. Any other class names a union or `type` through the class that declares it: `Sibling.Pet` in the
  same folder, `Folder.Class.Pet` from anywhere else; bare only in the declaring class and the classes nested in it;
  written bare elsewhere it is an error naming that
  path (`'Pet' is declared by the class 'Shelter' and belongs to it: outside that class, name it through the class,
  'Shelter.Pet'`); it compiles exactly as a copy declared in the class would. A union value fits another
  union when all its members are members of it, and a caller passes the member value itself; a `Gitty?` fits a `Place?`
  (a member's `T?` into the union's `T?`) with no narrowing, a plain `Place` only once narrowed. Unions with the same
  members are one type inside a generic (`List<A.Pet>` is `List<B.Pet>`).
- A `type` or a `union` makes no object: `Tag("favourite")` is an error (`'Tag' is a type, so it makes no object: ...`). Make an object of a class that fits it.
- `union Enemy { Player Monster }`, written one member per line: `switch enemy { Player: ... Monster: { ... } }`
  must cover every member and narrows `enemy` inside each case; a function or attribute every member has can be
  used on the union directly: a class's own getter runs, and enums of the classes' own are read by name (`animal.mood == 'calm'`
  whichever number each gives it; one enum must list all the values, and the types must fit one of them, else it is
  refused: use a `switch`). A `type`'s enum attribute is met by a class's enum whose values it all lists. Any class is a member, `String`, a number and `Boolean` included: the
  compiler keeps the class with the value, so `switch`, class comparisons and narrowing work on them as on objects. A class written with its
  codegen values (`Crate<Rope>`, `List<Integer>`) is a class of its own and a member like any other: `switch` cases name
  it with its values (`Crate<Rope>: ...`), tell `Crate<Rope>` from `Crate<Lamp>`, narrow to that copy and need a case
  each. A `type` is never a member
  either, refused at its line (`'Named' cannot be a member of union 'Placed': a union lists classes, and 'Named' is a
  type, a shape a class fits; ...`): list the classes that fit, or take the `type` itself where any class that fits
  will do, since a function taking one is copied for each class. A union lists classes directly: another union
  as a member, bare or `Shelf.Stored`, is refused at its line (`'Inner' cannot be a member of union 'Outer': a union
  lists classes directly, and 'Inner' is a union; list the classes of 'Inner' in 'Outer' themselves`). Every member mistake (an
  unknown name too) is reported at the member's line, and every union is checked, even in a generic class nothing makes.
- A `type` declares a shape (`label: String` and `render: Function<Integer, String>`, one per line, with `Function<Nothing>` for no answer and never a call form `render(Integer): String`, which the compiler rewrites; a function of the class or an attribute holding such a function meets it, and `item.render(12)` calls either; a required function
  naming the *types* it takes and never the names) and accepts any class, or
  object literal `{ label: "x" }`, with those attributes and functions, typed as the `type` says (where the place wants
  a class instead, `var point: Point = { x: 1, y: 2 }` makes a `Point` and sets each field, through its setter if
  any; its constructor must take no arguments). One rule decides
  every fit (a value given, a member's type, a `generic` constraint, `satisfies_type`): if the
  contract matches it fits, numbers included (`Integer` fits `type Measured { absolute: Integer }` through its getter),
  an enum value fits `Printable` (its text is its name), a union fits when each class does. To admit only some classes write
  a `union`, not a `type`. A member nothing in the program reads is never an error: the `type` may be there for other packages. An attribute member is also met by a getter with no parameters answering its type
  (`get_part(): Part` beside a private `_part` meets `part: Part`) unless the program writes the member through the
  `type` (refused, naming the setter it lacks); a function held in an attribute member is called through the `type`
  (`listener.on_ring(3)` after `fallback listener.on_ring`). A `T?` fits a `type` that asks only for
  a text, as `Printable` does (`String(from: Null)` is `null`), a `T?` of a `type` included:
  `console.print(attribute.value)` and a hole on any `T?` (`"[{name}]"` with a `String?`, a number, an enum, a class, a `union` or a `type`) show `null` when it holds none (a `T?` is `T` or `Null`, and a function every member of a union has is called on it directly); any other function of `T` (`text[0].unicode`) and any other `type` need it narrowed or proven present
  first (`this value may be null (it is a Rock?), but a Singer is needed: ...`). A `type` with `?` takes any `T?`
  whose `T` fits, kept as it is (`var held: Component? = maybe_label()`, a `List<Component?>` item, a `render():
  Component?` answering a `Label?`). A value held as any `type`
  shows its class's text in a hole, `console.print` or a `String` place (a class without one is refused there), and
  a `type` or constraint that wants "has a text" is `Console.Printable`.
  `console.debug(driver)` is library code over reflection, compiled per class it is given,
  showing a text quoted, a list item by item and a dictionary (any value with `keys()` and `values()`, `Console.Description.Keyed`)
  entry by entry with text quoted inside (`["Bo"]`, `{"gold": 2}`), another value with a `String(from:)` as its text, and any
  other object as `Holder { mounted: 0 }`.
- Every place names what it holds: an attribute, parameter, answer, local, type member and generic argument
  is a class, a union of classes, a `type` of the functions and attributes it is used through, or a `$name`. There is
  no type of every class; `Class.instances` lists the classes of the program. For any object write the `type` of what the code uses: every value (numbers, enums, function values)
  has its class, so `type Shown { class: Class }` takes any object and says so; a function
  taking it is still compiled per class, and a `List<Shown>` keeps each item's class.
- `Nothing` is the language's own empty union, declared in the library's root class `Spite` (which
  every class falls back to last, so no name of yours hides it) and named plainly: the
  answer of a function with no answer. `var held: Nothing` is an error (`'held' is declared 'Nothing', ...`). Any
  other empty `type` or `union` is refused: `'type Held' lists no members, so it says nothing of what its values are:
  list the functions and attributes they are used through, or name their class, or a union of their classes` and
  `'union Hollow' lists no members, so no value of it can exist: list the classes it holds; only the language's own
  'Nothing' is declared empty`.
- The library's reflection names what it holds too (no union only the compiler fills): `attribute.value` of a
  `Attribute<Value>` is a `Value`, and what would answer a value of no nameable type is refused (an instance's
  attributes listed as a value, arguments of a `Call` of a run-time declaration; `part()` of a run-time class
  answers a `Console.Shown`). Printing or a
  hole on a value of a `type` goes through the compiler's `Printable`, which a class fits when `String(from:)` exists for
  it: a null one shows `null`, and a class without one is refused (`'Crate' does not fit type 'Printable': a value
  shows as text through String(from: Crate), and there is none; ...`).
- A function of your program whose parameter is a `union`, a `type` or a generic holding one is
  compiled once per argument type each call hands it (a `Cat` for `named: Named`, a `List<Health>` for
  `items: List<Shown>`), with no test of the class while running; copies whose machine code comes out the same are
  one. Each copy is checked as written for its types, and a mistake there names the copy and the call:
  `a Chain cannot be used where a Link? is needed: ..., in its copy for (Link, Chain) that the call at line 10 in
  Zoo.Zoo makes`. So `link(node, other)` writing
  `node.next = other` through `type Node { next: Node? }` compiles for two `Link`s and is refused for a `Link` and a
  `Chain`; a class naming itself (`var parent: Person?`) needs nothing. The body is also checked as written for the
  declared type, so it uses only what the `type` or union offers. A value known only while running (an item of a
  `List<Named>`) reaches the function as written, and writing a member through it needs every class that fits to
  hold the member's own type: `'CatKeeper' does not fit type 'Keeper': this program assigns 'pet' through the type,
  which can store a Zoo.Named there, but attribute 'pet' is a Cat`. Library functions, a generic class's functions and constructors are copied
  the same way, and a variadic parameter when every value given is of one class (`shout("a", "b")` calls a copy taking a `List<String>`; mixed classes reach it as written); a cast constructor meets only the exact class it names and a preset constructor takes no argument, so neither has a copy; a parameter the body assigns or copies into an untyped
  local (`var current = node`) keeps its declared type in every copy. A copy calling a function already copied on
  the way to it with bigger types (a recursion that wraps its argument in a list) calls it as written, so copies end.
- `Number` is the `type` every number class is, declared by the `Spite` root class: `sum`, `subtract`, `multiply`,
  `divide`, `remainder`, `minimum`, `maximum` taking and answering a number, `absolute`, and `equals`, `less_than`,
  `greater_than` answering a `Boolean`. Every number class (`Tiny` to `Double`, not `Boolean`) fits it, and so may a
  class of your own (a custom math library). Write number code generic over it (`generic $number_type: Number`, as
  `Vector2`/`Vector3`/`Vector4` are) or take a `Number` parameter (`func larger_of(first: Number, second: Number)`),
  copied per number class it is given, so nothing is boxed; a class may still declare a narrower `type` listing only
  what it uses. A function passed where a `Function<T, Number>` is wanted may answer any number class (`sort_by`).
  Ask `$value_type.satisfies_type(Number)` (never ten comparisons) to tell a number apart in a walk. There is no
  `is_number`: Spite code asks what a class can do, never how it is stored.
  Inside a `type`, its own name in a member means the `type` (any value fitting it), not the class being checked:
  `type Component { render: Function<Component?> }` is met by `render(): Component?` answering any other
  component, and by a `render(): Card?` answering a class that fits. A function's parameters must be exactly the
  member's: `greet(friend: Cat)` does not meet `greet: Function<Named, String>` (a caller may hand it a `Dog`),
  nor `scaled(factor: Integer?)` a member taking an `Integer`; a parameter typed by the `type`'s own name is met by
  the `type` or by the class itself (`sum(other: Fixed)` meets `Measure`'s `sum`). A `type` given to a constrained
  `generic` is checked like a class: it must have each member of the constraint, typed the same way.

## Nothing, null, and failure

- **Anything that can go wrong silently is a bug**. Write every failure loud: a compile error where the
  compiler can know, a `crash` naming its cause where only the run can. Never let a caller get a default it cannot
  tell from a real answer, lose a write, skip a step, leak or hang. When a function cannot answer, its result says
  so (`T?`, or an empty list), or it returns a value you chose on purpose, or it crashes because a caller broke the
  rule ([failure.md](https://github.com/mortaro/spite/blob/master/documentation/failure.md#nothing-fails-silently)).
- A call that answers a value is never a line of its own: use the answer (keep, pass, return or compare it), or at
  least `fallback file.write_string(text)` to carry on without it or `crash file.write_string(text)` when its absence
  is a bug (`answers a 'Boolean' and drops it`). Only a function that answers nothing is called as a statement. A walk
  counts too: `speeds.each_described()` where `described` answers a value `drops each answer`; collect with
  `speeds.map_described()`, or walk a member that answers nothing.
- `crash` and `fallback` take a condition and never a message: the report names the file and line and shows
  the values there. Never add a clause only to get text printed (`crash found or name == ""`).
  A crash report's trail lists the fallbacks taken (`spite.fallback`) and, after a fixed-point loop a production
  build runs as a worklist, a `spite.skipped` line for a round that left out passes whose inputs had not changed.
- `Monster?` is a value that may be `null`. It must be narrowed before use: `if target { }` (with `else`),
  `fallback target`, `crash target`, `while target { }`, or `switch target { Monster: ... Null: ... }`. One
  `fallback a.b.c` narrows the whole path. `null` is the one instance of the library's `Null` singleton (a `T?` is a
  `T` or `Null`, still a null pointer or flag in memory). `null` is never compared against: `value == null` is an error.
  `value.class == Null` works but is rewritten (`fixed:`) to `if not value` in an `if` or `while`; write that form. Two `T?` values compare without narrowing, and two missing ones are equal.
  Narrow the name or the path itself (`fallback target`, `fallback target.weapon`), never a local copied from it,
  which is an error (rewritten with a `fixed:` line in a program's own file). A local read past a call handed anything on
  the copied path, as an argument or the receiver (`clean(crate)` or `crate.clean()` after `var lid = crate.lid`), keeps a
  value and stays as written in every program, whatever the call reaches; a call handed only the local (`clean(lid)`), or only
  `this` (an own `clean()` after `var lid = this.lid`), is followed like any call. Only a path with no call in it narrows: after `if thing.pop().held`, a second `thing.pop().held`
  calls again and is still a `T?`, so write `var held = thing.pop().held` and narrow `held` (a local holding a call's
  answer is not a copy). A getter path (`thing.reading`, `hero.best.life`: every getter on it, the middle ones too) narrows while `get_reading` only reads, until a call or a
  write may assign what it reads; a getter that may write anything is refused on its second read
  (`'thing.reading' calls 'get_reading' again here, and 'get_reading' may change what it answers, ...: hold it once
  with 'var held = thing.reading' and narrow 'held'`). A member of a `type` (`fighter.life`) narrows as on a class,
  asking every class given to the `type`; where one answers it with a getter, `var life = fighter.life` is never a copy
  made to narrow and stays. Comparing needs no narrowing: `target.name == "rat"` needs `target` narrowed, but
  `maybe_name == "rat"` is simply false when it is null. After an `if` (with or without `else`, or a chain) a path is
  what every way reaching the next line proved, the same type on each, a way that returns or halts left out:
  `if name.class == Null { name = "none" }` leaves `name` a `String`, and so does an assignment proven again in the
  block; a way that only learns more takes nothing away (after `crash fighter`, `if fighter.class == Golem { }` leaves
  `fighter` proven); a loop's body hands nothing on. A branch's end lets go of its locals: a proof made in it after its
  local's older holder let go (`var kept = holder.items`, then `swap_items()`, then `crash keeper.current`) is
  refused after the `if` when a `drop()` that may run there could undo it; a local of numbers or texts changes nothing.
- A write or a call that may assign an earlier attribute of a proven path undoes the proof whatever it writes
  (`alias.shelf = empty` after `fallback rack.shelf.item`). A write through another object to the last attribute
  undoes it only when the value could break it (`alias.item = null` does, `alias.item = other` does not). A new
  object stays out of this only until it is stored, copied, passed, called on or returned: fill it first.
- After a proof is undone, a `fallback`, `crash` or `if` on the same path is a new proof: it stays in the file,
  tests the value at run time and narrows again. With nothing undoing the proof between, the same check is a repeat
  and the compiler removes it.
- A write or a call in a branch that always leaves (a `return`, a bare `crash`) does not reach what follows the
  branch, so the proof below it stands, a write to the narrowed path itself included (`rack.shelf.item = null`,
  `return`). In a loop no next pass reads it either. A branch that may fall through still undoes it, and inside the
  branch a read after the write is refused.
- A call in a condition counts like one on the line before the next read: after `if rack.item and clear(rack)`,
  `fallback clear(rack)` or `crash rack.item and clear(rack)`, reading `rack.item` is refused when `clear` may write
  it. A side after the call is proven after it: `if clear(rack) and rack.item { rack.item.number }` stands.
- A call between a proof and a read undoes the proof when the called code (followed all the way down) may assign
  an attribute the proof reads or shrink a list it reads (`'items[0]' was proven before line 9, where 'trim(...)' may shrink what it reads, ...`; through other functions it names them, `'item_outer_height(...)', through 'Game.counted' and 'Game.trim', may shrink ...`, and so does a call that may assign, a function value by the attribute that holds it and where the program set it (`'pause(...)', through 'on_pause' (set to 'Program.close_stream' at program/program.spite:6) and 'Streams.close', may assign '_stream' again`; the function held in 'on_pause' when nothing in the program sets it), told once per call however many reads follow it, which is how a package's proof refused only beside some program points at that program's code); that holds however the call's answer is used, `fallback items.remove_first()` and `if trimmed { }` included. Prove it again after such a call, or read what you need
  before it. A call that cannot reach the object keeps the proof: an attribute a call may assign is counted only when
  what the call is handed (receiver, arguments) or a singleton it makes holds an object of that attribute's class, so
  a call that appends to a list it made itself or to a list of another type leaves a proven `items.last` alone. A call that cannot change it keeps the proof (what a failed `crash`'s report does on the way out never counts; its condition does), and so does a constructor's write through an attribute only its own default makes a new object (`var workshop = Workshop()`, then `workshop.hero = this`, a setter's write included). Calling a function value reaches only the functions that can flow into what it calls (the local, parameter, attribute, list or generic class like an observer's subscribers it was stored in, over the whole program), so a subscriber that cannot write what was proven keeps the proof; where the value cannot be followed it reaches every function taken as a value with its signature (every function value when none is taken with it); a function subscribed only to a `List` or `Dictionary` the compiler can follow (through attributes, public or not, locals, parameters and answers, never stored as an item of another collection, read through a `type` or converted, as a live piece's list is) is reached only by the changes made on that list, wherever in the program, never by an `append` on another list of the same type elsewhere; a function value handed to a function that never calls it (the `==` of two function values, an observer's `unsubscribe`) counts as nothing there; a function value handed to a function that only calls it counts as called where it is handed, whatever holds it, so one read from an attribute and handed so (`apply(this.listener)`) undoes a proof the listener may change and a read past it is refused (`'this.thing' was proven before line 12, where 'apply(...)', which reaches 'Clearer.clear', may assign 'thing' again, ...`); a call into C reaches only the functions handed to a `ForeignCallback` and what they reach.
  A `drop()` that may run counts at every call, unless no object of its class ever leaves the functions that make it (made straight into a local, never stored, passed, returned, tested or called on, its class holding only numbers, enums, texts and singletons): then it counts only in those functions, so a function nobody calls that lets go of such an object undoes no proof elsewhere.
  An assignment over an object (`shrinker = null`, `holder.x = other`) lets go of what it overwrites, so it counts like a call that runs those drops (`'registry.names[0]' was proven before line 17, where the assignment, letting go of what it overwrites, runs 'Game.Shrinker.drop', which may shrink what it reads, ...`): read first, or prove it again after the assignment.
  A call earlier in the same statement counts the same way (`var sum = clear_count(rack) + rack.item.number` is refused; read first, `rack.item.number + clear_count(rack)`, or hold it in a `var` before the call), and so does a getter that writes. A write or call in a `then` does not undo a proof for its `else`.
  A list proof also falls to a shrink through anything that may be the same list: a local (`var alias = items`, `alias.clear()`), a parameter, a call or write that gives the attribute a new list (`shelf.renew()`), and a count kept in a `var` before such a call (`var total = items.count`, `trimmed`, `while index < total` is refused). A list made in the function, or a `copy()`, counts only once it is stored or passed.
  What was proven below an item (`items[0].life`) also falls when another item may stand there: after `insert`, `prepend`, `reverse`, a write into the list (`items[1] = other`, a dictionary's too) or a shrink, here, in a call, through another name or a function value (`'friends[0].life' was proven before line 9, where 'reverse(...)' may put another item in 'friends[0]', ...`). `append` keeps it. To keep the item you checked, hold it: `var friend = friends[0]`.
  Everything a path is read through counts, not only its end: in `friends[cursor.index].life` a write of `cursor.index` or `cursor` (here, through another name, in a call, a function value or started work) undoes the proof, so do a write of `hero.friend` for `hero.friend.alive` (a getter) and a change of what a class's own `get_at` reads for `grid[0]`. A loop's next pass counts: `index = index + 1` undoes a `friends[index]` proven before the loop, so prove it inside. A write of anything else keeps the proof.
- A `T?` number of any width is narrowed before arithmetic, a comparison, a store or a call: `total + pair` with a `Short?` `pair` is an error (`this value may be null (it is a Short?), but an Integer is needed: ...`), and so is `-pair`. A `Short?` widens into an `Integer?` keeping its null. Only `==` and `!=` need no narrowing.
- Every proof the compiler makes (narrowing, proven `[]` reads, a proven divisor, frame objects,
  singleton locks) is listed in [proofs.md](https://github.com/mortaro/spite/blob/master/documentation/proofs.md), with when it does **not** apply. Read its "Which proofs
  apply to my code" first: where a proof does not hold, you write the check yourself.
- A `switch` is over a union, a `T?`, an enum or a `Boolean`, and names every member or value: there is no `_:`,
  so a member added later is an error at every switch until it has a case. A member is its whole class, not its last name: a union holding `First.Item` and `Second.Item` needs both cases (`this switch over 'Held' has no case for Second.Item: ...`). Cases may share a one-line body
  (`Cat: walk()` and `Dog: walk()`); when all but one share it, the compiler writes `if value.class == Fish { swim() } else { walk() }` for you (`fixed:`), unless the shared body reads the switched value, which stays a `switch`. A case written twice with the same body loses the second (`fixed:`); with different bodies it is an error. A `_:` case is rewritten where one form fits: one case returning `true` and `_:` returning `false` becomes `return value.class == Fish`, one case and `_:` that both return an `if` returning early, then what `_:` did, and a `_:` after cases naming every member or value goes (`fixed:`); any other `_:` is an error, whose words name the form to write: every value with a case of its own.
  Value cases are `'red': return 30` or `true:`/`false:`, and a `Boolean` needs both (`this switch over 'count > 2' has no case for false: ...`); for one of them write an `if`. A `switch` over a number or a text is an error: choose with
  `if`s. A case is one statement (a call, an assignment, a `return` or a `crash`), on its line or alone in `{ }`; two
  statements are `this case runs 2 statements: ... move them into a function named for what they do`, and a case is one line, so it opens no `if`, `while` or `switch` with lines inside (`the 'if' this case opens spans several lines: a case is one line, so move the 'if' into a function named for what it does and call it here`). A switch over
  a `T?` needs a `Null:` case (`this switch over 'target' has no case for Null`). Three `if`s in a row that each compare one name with one of its enum values and only return become that `switch` for you (`fixed:`) when they name every value (a `return` or `crash` after them goes) or when one statement after them, or their `else`, can be the case of each value they leave out; otherwise they are an error that
  writes the switch, naming the values left to choose for. An `else if` chain of three is the same.
  The subject runs once however many cases there are, whatever it holds (a call, a chain through a call, an index, a getter). A subject holding a call narrows nothing in its cases, since writing it again calls again: `var held = thing.pop().target`, then `switch held`.
- A condition that is not a `Boolean` is the cast `Boolean(from: value)`: `""`, an empty list or dictionary, `0` and
  `null` are false (emptiness is `type Sized { is_empty: Boolean }` with `func Boolean(from: Sized)`, so a program's
  own collection with `is_empty` is false when empty with nothing written); any other class is false only when null. A program gives its class a false value by reopening
  `Boolean` (`spite/boolean.spite`: `func Boolean(from: Inventory): Boolean`), and that cast may only read. So
  `if count` on an `Integer?` is false for `0`: ask presence alone with `count.class == Integer` (also `held.class == $item_type`
  in generic code, or `value.class == Console.Shown` on a `Console.Shown?`: presence for the type it is held as).
- `value.class == Monster` is a class test (false for `null`), and `if value.class == Monster { }` narrows `value` inside. An `or` of
  class tests of one value (`if value.class == Monster or value.class == Player { }`, through a union or a `type` too) compiles the block
  once per class, each copy narrowed to its class, so a use is refused only where one of them does not fit, in that
  class's own words; the `else` narrows nothing. A number (or an enum value) has no header, so its class test is
  answered from its type while compiling: `count.class == Integer` is `true`, and as an `if` it is a decided condition the compiler removes.
  A test for a class the value can never hold (`letter.class == String` on a `Rune` or a `Rune?`, `!=` too) is refused: remove it.
  A `.class` known while compiling of something holding a call (`thing.pop().class == Thing`, `count.class.name`)
  still makes the call once; only the answer folds.
  In a generic class, `value.class == $wanted_type` tests for the class the codegen value is bound to; `.class` against a
  union or a `type` (written out or bound to `$wanted_type`) is never `==`, since a class is never a type: where some
  copy binds `$wanted_type` to one, `item.class == $wanted_type` is rewritten to
  `item.class.satisfies_type($wanted_type)` (which a class binding answers the same as `==`).
- A class is not a type, so it is never compared with one: `value.class.satisfies_type(Named)` asks whether the class
  fits `Named`, and a value held as a `type` or a union (`value: Component`) is narrowed by it, so inside
  `if value.class.satisfies_type(AnyCustom) { }` it reads as that type (`value.key`); the `else` narrows nothing. Each
  copy of the function (one per argument class, a generic class's copies included) folds it; a value known only at run
  time compares its class with the fitting classes that reach it. A union none of whose members fits is an error.
  `value.class == AnyCustom` (or `!=`) is rewritten to it with a `fixed:` line in an `if`, `while`, `fallback`,
  `return` or local's value, and refused naming it elsewhere, in generic classes and walks too, and also in code no
  copy builds (a branch every copy rules out, an uncalled function taking a `type`, a generic class nothing makes). A `switch` case is a class, never a type (`'Named' is a
  type, so it is not a case: ...`), and a value of a `type`, `?` or not (`Component?`), is not switched on: write `if` tests. Ask it of a named
  value: `first_shown().class.satisfies_type(...)` is refused, so hold the answer in a local first.
- A generic class's bare name is never a class, so `value.class == Custom` is refused: name a copy (`Custom<Glow>`), or
  match any copy with `value.class.shares_same_generic_template(Custom<Bloom>)` (true when both are copies of the same
  generic class, whatever each was given; false for a class that is not a copy), or ask `satisfies_type` of a `type`
  the copies fulfil.
- A `T?` the compiler proves present is a `T` already: a local every assignment of which cannot be null, an
  attribute of your class whose default and every assignment cannot be null, the answer of your function every
  `return` of which cannot be null. Read it with nothing written; a `fallback`, `crash` or `if` on it is `is already
  narrowed by the proof that every value it can hold is present`. A `T?` parameter and what the library answers are
  narrowed as usual.
- Proving what is already proven is a mistake too, also as one side of an `and`, which the compiler takes out: `fallback` on a value that cannot be null here (`so 'fallback' on it
  proved nothing; removed the check`, any local that cannot be null, a copy included), and `crash list[index]` inside `while index < list.count` (`'list[index]'
  was already proven by the loop condition 'index < list.count', so this 'crash' proved nothing; removed it`), and `crash found.class == String` after
  `if found.class != String { return }`. The compiler deletes such a `crash` or `fallback` line, or
  replaces such an `if` with the code it runs, and prints `fixed: ...`; in a `while` condition, or a side of an `and`/`or`, it stays an error. A `while` condition is a new proof when its body may change what it tests (`fallback root` then `while root and steps < 3 { walk(root) }` with a `walk` that may null `root` stands). A
  local nothing reads whose value is a literal or a name is deleted the same way.
- A `Boolean?` is not a condition (`which would only test that it is there, not that it is true`): narrow it
  first, or compare it `== true`. The exceptions are `fallback flag` and `crash flag`, which mean the flag is there
  and `true` (as on a `Boolean`), so `crash flags[index]` on a `List<Boolean?>` halts on `false` as well as on a
  missing element: a missing flag is never a yes, and the line checks the same on a `Boolean` and a `Boolean?`. There
  is no `flag != null`: to test that it is there alone, `crash flag == true or flag == false`
  ([failure.md](../../documentation/failure.md#crash-on-a-boolean-halts-on-false-too)).
- There are no exceptions and no error values. Three outcomes only:
  - the compiler can know it: a compile error;
  - absence is fine: `fallback condition` ends the function when the condition is false, answering what the answer
    type builds with no arguments: nothing, `null` for a `T?`, `0`, `false`, `""`, an empty `List`/`Dictionary`, or
    the object of a class made without arguments. It is never allowed in a constructor (`'fallback' is not allowed
    in a constructor`: take resolved values, or `crash`). Where the answer type builds nothing (an enum, a class
    whose constructor takes arguments, a singleton) it is an error (`'fallback' returns what the answer type
    builds with no arguments, and a Day has none`): make the result `Day?`, or `crash`. A caller that must tell
    "missing" from a real `0` or `""` gets a function answering a `T?`. An `if` with no `else` that only returns
    that same value (`if x { return null }`, `{ return 0 }`, `{ return "" }`, `{ return }`) or is the last
    statement and only checks a value is there is rewritten by the compiler into the `fallback` (`fixed: ...`); an
    order is turned around only where both sides are whole numbers (`fallback count >= 0 and count <= limit`, a second
    `fixed:` line once the types are known); one comparing a decimal stays whole under `not` (`fallback not (scaled >
    limit)`), since NaN fails every comparison. An
    `if` with no `else` that ends in `return` proves the opposite of its condition after it: `if not found { return -1
    }` narrows `found`, `if index >= names.count { return "" }` proves `names[index]`;
  - absence is a bug: `crash condition` halts with
    `spite: the program stopped at path:line in Class.function, site <id> (name=value, ...)`, the path named from
    the program's folder (`shop/orders/cart.spite`), a loaded package's folder or `spite_standard_library://`, never
    where it was built, the function and the values the ones you wrote (a crash inside a tag's block names the
    constructor), followed by the
    fallbacks that failed before it (each with `returned=` what its function gave back: `nothing`, `null`, `0`, `false`, `""`, `empty` or `Point()`;
    its `earlier=` and `repeated=` counts are `Long`s, so a run taking billions of fallbacks never overflows them)
    and the call chain as `spite.frame` lines, innermost first (walked with the unwind data, so a stop in or under a
    resumable function also lists the line whose wait stepped it; a function the compiler writes is named by what it stands for: a getter or setter at its attribute, a tag, brace or attribute default as the constructor at its own line, once however many functions it became, otherwise its class's file and line 1; one that stands for nothing written is left out; a crash inside `drop()` lists the line that let the object go, the same in both builds). Every name and call the condition read is there with its value, whatever its
    shape: `crash record or cooked.count > 2` reports `record is null, cooked.count=1`; a part an `and` or `or`
    skipped is left out. Then come the other texts, numbers and enums in scope (parameters, locals, the object's
    attributes). The condition is not on the line: open the line it names; the position identifies each value, and
    `grep <id> program.crashes` finds a fallback's condition. A bare `crash` marks a branch that cannot happen (`crash false` is formatted to it).
    A failed narrowing names what is absent instead of a value: `clip.keys[start + 9] is missing: index 11990,
    count 11500`, `scores[key] is missing: key "bea"`, `rig.skeleton is null`. Read it as an index past the end or
    a key never set, not as a zero. An element or a key's value that is there and null is `flags[1] is null`, and a
    `Boolean?` there and `false` (a `crash` needs it there and `true`) shows its value: `flags[0]=false`. A
    `fallback` taken prints nothing as it fails; it shows up only in a crash's trace, unless the program is built with `--trace-fallbacks`, which prints each one as it fails.
- A condition on a `T?` is false for `null` and otherwise tests the value's cast (`0`, `0.0`, `""`, an empty
  collection are false), and a passing one narrows. Presence alone is `value.class == T`: `crash keys[index].class == Double` passes on
  `0.0`, `if count.class == Integer` runs on `0`.
- Reading a number from text answers a `T?`: `var read: Integer? = text` is an `Integer?`, `null` for `"forty two"`,
  `"12abc"`, `""` or a number the type cannot hold, so narrow it (`crash count.class == Integer` where the text is yours, `if`/`fallback`
  where it came from outside). `var age: Integer = text` is an error; `var age: Integer? = text` reads it, and a literal is read while compiling
  (`var age: Integer = "42"`; `"forty two"` is a compile error).
- Text is read as an enum value the same way: `var mood: Cat.Mood? = text`, `null` when no value is spelled that
  way, and a literal is decided while compiling (`var mood: Cat.Mood = "calm"`); `var mood: Mood = text` is an error, and `var mood: Mood? = text` reads it.
- A function that declares a result ends every path with a `return` (or a bare `crash`): a path that reaches the
  closing `}` is an error naming it (`'sign_of' answers a String, but when 'value < 0' is false (line 12, an 'if'
  with no 'else') it reaches its end without a 'return'`); in a generic class it names the instance that falls off
  (`but in Marker<Label> it reaches its end`). An `if`/`else` whose branches both return, and a `switch`
  that covers every case and whose cases all return (or `crash`), end the path (`Monster:` and `Null:` both
  returning, in either order); an `if` with no `else` and any `while` do not (`while true` is an
  error), so write the last `return` after them, `return null` included.
- A native fault (a null read or an illegal instruction inside a foreign library, a stack overflow) is never
  silent either: the program prints `spite.fault<TAB>kind<TAB>path:line<TAB>Class<TAB>function<TAB>...`, then
  `spite.function` (the faulting function, bare when the fault is outside Spite code, `-` in code the compiler wrote for itself; `A or B (they share this code)` where folded functions share it) and `spite.caller` lines,
  innermost first (the first is the Spite function that called the faulting code; resumable functions included), and ends; also at exit, after `Console`'s turn (the report makes it again). `-	-	-` in the place means the fault is outside
  Spite: `at=` names the library and offset, `foreign=` the C function the faulting thread is in (each thread its own; in a callback, the call that called back), and `from=` the
  Spite line that called it (start there). A C++ exception thrown out of a foreign call into a callback and caught further out is
  reported as `code=0xe06d7363` with that `foreign=` call: Spite has no exceptions, so catch it on the library's side. `stack-overflow` with `repeated=` on a frame is a recursion that never
  stops (a frame holds only as many slots as values are live at once, however many values its function made; a development build's frames are bigger, so it reserves 1 GiB of stack instead of 64 MiB). The line in `path:line` is where the function starts, not the faulting line
  ([failure.md](https://github.com/mortaro/spite/blob/master/documentation/failure.md#what-a-native-fault-reports)).
  A fault a foreign library catches itself (`__try`/`__except`, or its own handler, as graphics drivers do) is left
  to it and the call returns normally; only a fault no library takes is reported
  ([failure.md](https://github.com/mortaro/spite/blob/master/documentation/failure.md#a-fault-a-foreign-library-catches-itself)).
- A test is a function named `test` or `test_...` that takes nothing and crashes when wrong, in a class of a
  folder of its own (the entry class's functions are not found). A test program loads the project and runs
  `var tester = Test(Checks)` (a `Class`, the folder's; it runs the classes nested in it, then those nested in
  them, recursively) then `tester.run()`: each class is built with its constructor (the setup) and each test
  runs in a run of its own, printing `pass`/`fail` per test and a count, exiting 1 when any fails; `SPITE_TEST=<Class>.<test>`
  runs one ([testing.md](https://github.com/mortaro/spite/blob/master/documentation/testing.md)).
  A package keeps its own tests in a folder of its own (`pkg/pkg/tests/`); a check program in another folder
  runs them with `Test(Pkg.Tests)` alone: naming a folder's class keeps its `load`; a build checks the package files
  something names, and `--validate-unreached` checks every file of the program and its packages.

## Metaprogramming

- Every class is an instance of `Class`. A class's members are declarations (`FunctionDeclaration`,
  `AttributeDeclaration`, no value); an instance's are bound (`Function`, and `Attribute<Value>` with a typed
  `.value`, `.instance`, the walked object, only in a walk). Members are ordinary lists, so "for every attribute" is a walk:
  `Monster.attributes.each(describe)` with `func describe(attribute: AttributeDeclaration)`, unrolled while compiling into
  one call per attribute, each copy typed by its attribute, a test of a value's class decided in each (`if
  attributes[attribute].value.class == Boolean` builds its branch only in the `Boolean` copies) (a function of another object handed a constant,
  `helper.describe(attribute)`, is compiled once for it too, however deep the calls go). In the copy for a class
  written at the call (`closest(this, Camera)` with `wanted: Class`), `value.class == wanted` proves `value` a
  `Camera`, and when every non-`null` `return` is a local or parameter so proven (no write between), the call answers
  `Camera?` for a declared `Piece?` (`Camera` for `Piece`); otherwise, and for a class known only while running, the
  declared answer ([reflection.md](../../documentation/reflection.md#a-class-compared-is-proven)). A `type` written at the call to a
  function's one `Type` parameter makes a copy too, where `value.class.satisfies_type(wanted)` proves `value` of
  that type, so `closest(this, Zoomed)` answers `Zoomed?` (the type asked for, not the declared one) when every
  non-`null` return is so proven ([reflection.md](../../documentation/reflection.md#a-type-asked-is-proven)). A copy made per argument type keeps
  what it proved the same way: in the copy for a `List<Crate>`, a returned `items[0]` or a returned retyped parameter
  makes the call answer `Crate?` for a declared `Console.Shown?`, when every non-`null` return agrees
  ([reflection.md](../../documentation/reflection.md#an-answer-keeps-what-was-proven)). A member by name is `[]` and answers a `T?`
  (`Runner.functions["run_each"]`); a selection is a member template (`Runner.functions.filter_name_ends_with("_each")`).
  `var walked = Runner.functions.filter(walks_each)` then `walked.each(run)` compiles `run` only for the functions
  whose `walks_each` copy is not a constant `false` (`function.name` is known in each copy), so a function the
  filter refuses may take arguments `run` could not handle.
  A name is selected, never built from text known only while running (holes known while compiling, `functions["set_{attribute.name}"]`, are a name written in the code). A line that only binds a singleton (`var console = Console()`)
  is no attribute: `.attributes`, a walk, `.index`, `.reads`, `.writes`, `.functions`'s `get_`/`set_` and `is_stateful`
  pass over it, and `attributes["console"]` is an error; a function that changes a singleton still makes its class stateful. A walk sees private `_` attributes and
  reads and writes them through the walked attribute; a serializer skips them with
  `if not attribute.name.starts_with("_")`, which folds. So do
  `attribute.name == "health"` and `attribute.class == List<Integer>`, which compares the generic arguments too
  (`List<String>` is false; `attribute.class == List` is any list), so the branch not taken is never compiled.
  `attribute.class.satisfies_type(Number)` folds the same way: whether the class can stand in for a type, given by
  name (a `type`, a union, a class, or `Number`, the root class's type of a number's operators, which
  every number class `Byte` to `Double` and a program's own number class with them satisfy). On a named value's class known only at run time (`held.class.satisfies_type(Named)`)
  it is tested while running against the fitting classes; on the class of something holding a call it is a compile
  error: hold the value in a local first. A test folds however it is
  written: inline, in `and`/`or`/`not`, behind a `fallback`, or through a function of the same class whose body is one
  `return` (`if is_sized(part)` with `return part.satisfies_type(Sized)`), read with the arguments in place of its
  parameters, so such a helper decides which `Reader<part>` copies a walk makes, as the inline
  test does.
  [reflection.md](https://github.com/mortaro/spite/blob/master/documentation/reflection.md#a-function-that-answers-a-question-while-compiling) A number's, `Boolean`'s, `String`'s, `List`'s or `Dictionary`'s `.attributes` is empty, and naming one of their attributes (`List<Integer>.attributes["_length"]`) is an error while compiling.
  The walked attribute is an object of its declared class, not text: its members fold, and used whole it is that
  class's object (`Monster.attributes["health"]`, or the instance's `Attribute`), so a hole or a `String`
  parameter shows its name, a copy or a list keeps it, `.attributes`/`.functions` list its own, `"health" == attribute`
  compares its name, and `attribute[0]`, `+`, `<` or `attribute.upper_case` is that class's
  error (`a Spite.AttributeDeclaration has no attribute or function 'upper_case'`), so write
  `attribute.name.upper_case`. A template's attribute parameter and an attribute handed on to another function
  are the same object. Every template parameter is its declaration object when used whole: a function template's
  `phase` is `Mover.functions["update_each"]`, an attribute template's member that is a function
  (`describe_urgent()` over `func urgent()`) is that `FunctionDeclaration`, and a member of a `type` or a
  union is a `AttributeDeclaration` made for it (`.name`, `.index` among the type's members, `.class`);
  `.name` is the text, and a function handed a walked attribute gets one copy per class (or type or union) and attribute;
  a function declaration or argument a template hands on gets a copy for that template's member, and an argument
  template one copy per function it fills, so two classes sharing a member name never share a copy. A template that would make a function
  the class already has is an error.
- A **template** is a function with a parameter that is a word of its name, typed by what it ranges over:
  `AttributeDeclaration`, `FunctionDeclaration` or `Argument` (the class is never written on the type:
  the body says it). `func show_attribute(attribute: AttributeDeclaration, label:
  Label)` answers `show_text(label)` and `show_copies(label)`, reading the member as
  `label.attributes[attribute].value` (`label[attribute]` is `label.get_at(attribute)`, as every `[ ]` is; a member that is a function taking nothing is called); the class walked is the class of
  the value the body reads it on (read on several classes, the attributes they all have; read on a value held as a
  `type` and on a class, each class filling the type gets a copy over its attributes the class has too). `func set_attribute(attribute: AttributeDeclaration, value: attribute.class) {
  attributes[attribute].value = value }` makes `person.age = 2` and `person.name = "x"` work. An exact function
  always wins. A parameter that is not a word of its name makes an ordinary function a walk calls, and a template
  whose only parameter is its word's (`show_function(function: FunctionDeclaration)`), handed to `each` over a
  class's `.functions` or a function's `.arguments`, known while compiling or only at run time, is that walk's walker.
- A template over **functions**: `func run_phase_each(phase: FunctionDeclaration, amount: Integer) {
  system.phase_each(amount) }` ranges over the functions of `system`'s class that fit `<phase>_each` (the template's
  name from the word on is the pattern, never a call; the call in the body says the class); `run_phases_each(2)` runs it for every one in the order they were made,
  `run_render_each(2)` for one. Inside, `phase.name`, `phase.hole` (the text, a `String`, in place of `phase`) and `phase.index`.
  A name that fits nothing is an error listing the functions that fit. A template over **arguments**: `func
  made_argument(argument: Argument, start: Integer): argument.class`, called as its plural spread into a call,
  `system.update_each(made_arguments(start))`, once for each argument of `update_each`. A plain walker over arguments
  may leave the word out of its name (`describe_taken`), but then it is no template: the plural of
  `streamed_row(argument: Argument, ...)` is refused, naming `streamed_argument` to write. Another name with the hole
  word is filled: in the copy for `update_all`, `system.phase_each(...)` calls `update_each`, refused when the class has none, and refused as naming two functions when the class also has a `phase_each` of its own (rename it or the parameter). `Attribute` and `Function` (bound to an object, with
  `declaration`, `value`, `instance`) make no template. A folder or an enum is walked as plain code, unrolled while
  compiling: `Shop.nested_classes.each(make)` with `make(part: Class)`, `Phase.values.each(run)` with `run(phase: Phase)`.
  So are `Class.instances.each(bind)` (one copy per class of the program, so a library finds an application's
  components with `if part.has_function("render") { Binding<part>() }` and no registration line, wherever it is reached, a test's helper included; a run-time `Call` of such a walker halts;
  folders' classes are listed too, so `folder.nested_classes.each(bind)` inside a copy folds per nested class).
  A walk written with a folder class's dotted name, `System.nested_classes.each(walker)`, also walks every other
  folder class whose dotted name ends in `.System`.
  A class written as an argument makes the callee's copy for it, on any object:
  `window.register_classes(Theme)` folds the walk inside. In a copy, `part` is a type, `part()` makes one, and
  `value.class == part` narrows `value` (`value.render()`). A walked declaration handed to another function,
  `describe(attribute, "x")`, makes that function's copy for it. A filter over such a list runs at run time.
  A `Class` known only at run time, called with no arguments (`part()`, an attribute `kind()`, `thing.class()`,
  `argument.class()`), makes an object of it, a `Console.Shown` (the type every class fits); a walk over classes
  makes the walked class itself. `if part == Rock` leaves `part` a `Class` (`part.name`): `part.weight` is refused, and
  `var made = part()` with `if made.class == Rock` reads it from an object.
- A call built before it runs: `var call = Call(MoveSystem.functions["run_each"], system)` (a declaration named
  in the code and an instance of its class, the only way to build one), `call.arguments["position"] = value`, a typed
  field of the class the compiler makes for that declaration, then `call.call()`: the direct call, answering the
  function's declared type. With a declaration known only while running (`value.class.functions[name]`) the call fills
  no arguments: `call.call()` runs a function taking none on an instance of its class (halting otherwise) and drops its
  answer, and `call.arguments` on it is refused.
  There is no `call_with`. A name built from holes whose values are known while compiling is a name written in the
  code: in a walk over attributes, `var setter = Watched.functions["set_{attribute.name}"]`, `if setter` keeps its
  branch and `Call(setter, kept)` is the direct `kept.set_label(...)`. Every attribute has a `set_` (the
  compiler's own where the class writes none), so such an `if` always holds and its `else` is never compiled; a
  compiler-written one has a declaration like a written one, so its `var` is read like any other (`setter.name`).
- A member named in the code of a class the compiler knows is known while compiling: `Shelf.attributes["count"].name` and `.index`, and `List<Integer>.functions["append"].name` after `crash List<Integer>.functions["append"]` (or through a `var` given it once) are constants in the generated code, with no lookup at run time, and that `crash` costs nothing; in hot-reload and REPL builds the `crash` and an attribute's `.index` stay a lookup.
- A private attribute is named by text only inside its own class, from any of its functions (`attributes["_shown"]`, `other.attributes["_shown"]`); outside, `tag.attributes["_shown"]` is refused as private to `Tag`.
- `Whisper.attributes["to"]` names an attribute as a value: a class's `.attributes` is a `Dictionary<String,
  AttributeDeclaration>`, an object's answer `Attribute<Value>` (`.value`, `.declaration`) by a name written in the code, a declaration
  or a walk, and a literal key naming no such attribute is a compile error, on a class and an instance alike; an
  object's attributes listed as a value (`var attributes = held.attributes`, `.keys()`, a run-time name) are refused.
  `troll.attributes[health]` with a declaration (`var health = Monster.attributes["health"]`, never reassigned) always answers troll's `Attribute<Integer>`: read `.value` for the field, which has the field's own type (`troll.attributes[health].value` is an `Integer`, a plain read of `troll.health`), as does `.value` off a literal name the class declares and off a `Attribute` kept in a `var` given once from either (`var bound = troll.attributes[health]`, the field as it was when kept). Another class's
  declaration is a compile error naming both classes, and one the compiler cannot tie to a class is refused, as is a
  run-time name: walk the attributes instead. Inside its own class an instance is indexed bare,
  `attributes[health]` (never `this.attributes[...]`), under the same checks. A walk or a template means the same:
  `x.attributes[attribute]` is x's `Attribute`, and `x.attributes[attribute].value` reads and writes the
  field (`copy.attributes[attribute].value = price.attributes[attribute].value`), compiled as a plain read or write of
  it; only the walked declaration does that, and any other key in the copy is indexed as anywhere else; `copy.attributes[attribute] = ...` is a compile error, since an instance's attributes are never replaced. A walk
  hands its function what the parameter is typed: `troll.attributes.each(f)` gives a `Attribute<Integer>` parameter
  each bound attribute holding an `Integer` (a union or a `type` names several; none fitting is an error), and a
  `AttributeDeclaration` one every declaration, as `Monster.attributes.each(f)` does. A bare `Attribute` is
  refused: no function takes an attribute of any value. The walker can be another object's function,
  `troll.attributes.each(printer.show)` (compiled per attribute in `Printer`, run on `printer`), a union value walks
  the attributes of the member it holds (one copy per member, under a class test), and a value held as a `type`
  (a parameter, or one narrowed by `value.class.satisfies_type(Styling)`) walks the attributes of the class it holds
  (one copy per class that reaches the type). A walk that cannot run says what is wrong with it: the walked value
  may be `null` (prove it first), or the walker takes more than one parameter, something other than a
  `Spite.Attribute<...>` or `AttributeDeclaration`, or one that may be `null`.
- Questions are get-only attributes, folded on a constant: `Loader.functions["load_each"]` (narrow it), then
  `.is_resumable` (it can reach a wait), `.arguments[1].is_mutated` (it changes what argument 1 is given, through a function value like `into.append` too),
  `.arguments.count`, `.reads` and `.writes` (the `AttributeDeclaration`s it reads and writes, through every call however deep: its own class's first in declaration order, then other program classes' by class name; `render.reads` of `Nameplate` names `Character.health` read in `character.describe()`; a function handed to a call counts as called; calling a function value kept in an attribute, a list or a variable counts every function that can be in it, and isn't a write of what holds it; a function that calls its own parameter leaves that to whoever hands it over; no standard library attributes), `.calls` and `.called_by` (the program's `FunctionDeclaration`s its own code calls directly, and those whose own code calls it, each once, its own class's first; a function handed to a call counts as called, and so does every function a called function value can hold; a listed one is asked again from its class's `.functions`; carried in the executable only when read while running), `.wrappers` (the wrappers a package added while compiling, the first to run first; [Function wrappers](#function-wrappers)), `.source_file()`
  (the `File` a function or an attribute is written in: a program file by its whole path with `/` and no `.` or `..`, a library file as `spite_standard_library://common/spite/double.spite` however the library was given) and `.source_line` (a function's, the line of its `func`; for a reopened function the reopening's file and line, the version the program runs); a class's `.call_declarations` (a `List<Spite.CallDeclaration>`, every construction of it the program's own source writes in a function it builds, one per place, ordered by file path then line, never the standard library's: `.name` (the constructor's, or the class's simple name `Box` when it writes none), `.source_file()`, `.source_line`, `.function_declaration` (the `FunctionDeclaration` it calls, for a construction the constructor the program runs, a reopening's included) and `.arguments`, each a `Spite.CallDeclaration.Argument` with `.name`, `.index`, `.class`, `.is_computed` and `.value`, the literal as text, which halts when computed; `Framework.Psd.call_declarations.each(cook)` lists every PSD path a program names; a `CallDeclaration` is a call as written, never run, apart from `Spite.Call`; carried only when read); `.fingerprint` on a class and on a function declaration (a `Long` that names it for good, kept between builds and between programs that load one folder: the 64-bit FNV-1a hash of the UTF-8 bytes of `.name_with_outer_classes`, and for a function that, a `.` and its `.name`, offset basis `0xcbf29ce484222325`, prime `0x100000001b3`, the 64 bits read as a `Long`; `String.fingerprint` is 3707695340013835517; a number in the code on a class or walked declaration known while compiling, a field only when read while running; two names of one program with one fingerprint are a compile error naming both; a rename or a move gives a new one, so saved fingerprints migrate like any rename); `Loader.is_stateful`,
  `Vector3<Float>.is_list` (a generic class is named with its codegen values), `Monster.is_singleton`. `.returns` is exactly the declared answer: a `Class` (`Integer?` too), a `Union` (a union, and `Nothing`, the
  empty union, for a function that answers nothing, never `null`) or a `Type`; read `.name` on any, compare with `== Integer` or `== Nothing`; only `.outer_class` and a bound attribute's `.value` can be `null`. A reflection field the program never reads costs nothing: it has no slot and is not built, so reading more of a class is what pays; a write to it still runs a call or a making that does something. A class's `.generics` is a
  `Dictionary<String, Class>` of its `generic` lines by name without the `$`
  (`numbers.class.generics["element_type"]` of a `List<Integer>` is `Integer`); there is no `.element_type` on a class. [reflection.md](https://github.com/mortaro/spite/blob/master/documentation/reflection.md)
- In a copy (a generic class, a walk, a function copied for the `Class` or `type` a call hands it), a test that copy
  decides (`wanted.class == Class`) leaves out the branch it rules out in that copy
  alone: the source keeps both, and no `fixed:` line removes a test only one copy decides. [reflection.md](https://github.com/mortaro/spite/blob/master/documentation/reflection.md#a-class-or-a-type-in-one-parameter)
- In a generic class, `if $value_type == List { }` (also `Dictionary`, `Null` for any `T?`, `Enum` for any enum,
  or an exact class) is decided while compiling, and `$value_type.element_type` names what the type holds. Against a
  `type` or a union ask instead: `if $value_type.satisfies_type(Named) { }` (`$value_type == Named`, and a walk's
  `attribute.class == Named`, are rewritten to it with a `fixed:` line, or refused where no rewrite fits); a class
  compared with a codegen value stays `==` (`value.class == $item_type`). A union answers too:
  `Pet.satisfies_type(Named)`, `Shop.unions["Pet"].satisfies_type(Named)` and `$value_type.satisfies_type(Named)`
  bound to `Pet` are true when every class of the union fits, folded while compiling; a `Union` known only at
  run time (a walk's parameter) is refused. A value held as such a union reads the type's members already
  (`pet.name`), and `pet.class.satisfies_type(Named)` folds to `true`. It is
  tested the same way (`else if $value_type.element_type == Float`) in any branch of a chain. Only
  what the taken branch reaches is compiled (helper functions, and the code after a chain whose branch returns),
  so keep one generic class with a helper per kind, not one class per kind.
- Names, classes and counts over known classes fold (`Part.name`, `Part.nested_classes.count`, `Part.Axle.attributes.count`, `Part.nested_classes.map_names().contains("X")`, `Part.nested_classes.first`, `Part.nested_classes[0]`, `Part.nested_classes["X"]`, `folder.name_with_outer_classes.starts_with("Y.")`, `Part.Axle.outer_class`, `Class.instances.each(check)`), so a `crash` on them is decided. An item that is not there (`Part.nested_classes["Nope"]`, `[n]` past the end) is read at run time. A class object is a fixed object of the executable, so reading one (`Monster`, `value.class`) allocates nothing, unless a `drop()` at exit can reach it or the build keeps everything. A class object an attribute holds folds the same when only its class's defaults give it (`var held: Class = Monster`, never assigned again: `keeper.held.name`). A name over a class's `.functions` or `.attributes` does not fold, unless it is in a `var` read only by an `if` and a `Call`: `Part.Axle.functions["spun"]` reads its class's table at run time (a `T?`, narrow it) and `Part.Axle.attributes["turns"]` too (already a `T`); only a missing name folds, a function to `null` (its `if` keeps one branch), an attribute to a compile error. In each copy of a walk a lookup by a name the copy knows (written, or `"authorize_{function.name}"`) over the walked class's `.functions` or `.attributes` (the walk's parameter, `function.owner_class`, a class handed in) is decided, there or missing, attributes included: `fallback part.functions["interest_gold"]` keeps the rest only for the classes that have it. So are `has_function(...)`, `functions.any_name_starts_with(...)`, `count_name_starts_with(...)` and `functions.filter(is_rule)` (a one-`return` filter) asked `is_empty()` or `count()`.
- `fallback`/`crash` on such a condition folds too. A `crash` that folds to false refuses the build
  (`'crash ...' always halts: its condition is decided while compiling and is false`, naming the instance, as
  `Slot<List<String>>`) when the function reaches it every time it runs and the program reaches the function; one
  under an `if`, `while` or `switch` case only the run decides is left to the run. A function that `.functions` only lists isn't reached by that; one that
  `troll.functions["roar"]` and `call_function()` call is judged only when every path from the program's start gets there. Write a library's rules as
  `crash $row_type.functions["update_each"]` and a class that breaks one fails the build.
- A getter with no setter makes a read-only attribute: `get_fahrenheit()` answers `.fahrenheit`, and assigning
  it is an error.
- `person.age = 1` calls `set_age(1)` and `person.age` calls `get_age()` when the class has them, with or without
  an attribute named `age` (`get_id()` and `set_id(value)` over a private `_id` make a checked `.id`). Inside the
  class it is the same, the constructor included: a bare `age = 1` runs `set_age(1)` and a bare `age` runs
  `get_age()`, `other.age` too. Every attribute has both: where the class writes no `set_age`/`get_age` (and no
  template `set_attribute`/`get_attribute`, which answers inside the class too), the compiler writes
  `set_age(value) { attributes["age"].value = value }` and `get_age() { return attributes["age"].value }`, which
  `has_function("set_age")` and `argument_count` see like written ones (`.functions` lists the written ones, each
  attribute's `get_` and `set_`, a template's `set_attribute` standing in included, and
  the given `equals`). A setter
  that only stores its parameter and a getter that only answers the storage, the compiler's or the class's, compile to
  the plain write and read. `attributes["age"].value` (`other.attributes["age"].value`) is the storage: the one write
  that runs no setter, the one read that runs no getter. Inside `set_age`/`get_age` a bare `age` is refused (it would
  run itself again) and fixed to `attributes["age"].value`; there `get_age()`/`set_age(v)` is how one accessor runs
  the other, and elsewhere a bare `set_age(v)` is refused (write `age = v`), while the bare name as a value is a
  function value like any other, the compiler's setter included: `loader.on_load = _set_body`. A function value fits
  where another is needed when each of its parameters is the needed one or its `T?` and its answer is the same
  (`_set_body` of a `Body?` where a `Function<Body, Nothing>` is needed, a held or nullable value or a markup
  prop too; `.name`, `.instance` and `==` stay the named function's); never the other way. A call there
  (`_set_body(null)`) is refused as a call naming its answer: a function value is written without its arguments. A default is the storage's starting
  value and runs no setter. A function whose every path calls itself again, directly or through others (two setters
  that write each other's attribute), is a compile error at the call: return before it on some path (an `if`, a
  `fallback`, a `crash`, the right side of `and`/`or`, or a call that may end the program counts). A
  private attribute's are private: `_open = true` runs `_set_open(true)`, `_open` runs `_get_open()`.
- Operators are functions a class may define: `sum`, `subtract`, `multiply`, `divide`, `remainder`, `equals`,
  `less_than`, `greater_than`, `get_negated` (read `negated`), `get_at(index)`, `set_at(index, value)`. Without `equals`, a class is
  given one, listed in `.functions` like a written one (`List<Integer>.functions["equals"]`), comparing every attribute in declaration order with its own `==` (private ones included, back
  references too, but never who listens: an `Observer` attribute is left out; a cycle answers `true` for a pair already being compared, so it never loops; an object
  always equals itself; a `List` compares its items in order, a `Dictionary` its values key by key; singletons
  and enums compare as before; a value typed by a `type` or a union, in an attribute or written
  `a == b`, compares through the class it holds: the same class calls that class's `equals`, different classes are
  not equal, two `null`s are equal, `null` never equals a value; such a value goes on the left, `held == circle`,
  and `circle == held` is swapped to it with a `fixed:` line). `a === b` asks for the very
  same object and `a !== b` for not (no function; on one class, a `type`, a function value (the same function on the very same
  instance) or a union of classes with no narrowing, a `T?` side needing none: two missing are the same, one missing never is); use it as little as possible, since it
  stops the compiler sharing a copy with its original. `===` on a number, `Boolean`, `String` or enum
  is the error `'===' asks whether two names hold the very same object, and a 'Integer' is a value, not
  an object: compare it with '=='`; two classes that are never one object are refused too, and so is a `type`
  beside a class without its members (`lamp.tree_node.parent === holder.tree_node`: `parent` is an object that stands in the tree, and a `TreeNode` is none), and
  `a.is_same_instance(b)` written is rewritten to `a === b` for you (`fixed: 'a.is_same_instance(b)' is what '===' calls; wrote 'a === b'`). `a == b` is `a.equals(b)`: the right side casts to what `equals` takes (the class itself when it has no
  `equals`) like any argument, so `price == "10"` needs `func Price(from: String): Price?` and without it is the error
  `a String cannot be used where a Price is needed: ... Price declares no 'Price(from: String)'`, never a silent
  `false`; a text is no exception. Where only the swapped form casts (a `Tag` with a `String(from: Tag)` and no
  `Tag(from: String)` compared with `"cost"`) the refusal names the fixes: `'"cost" == tag'`, or comparing its text
  (`var tag_text: String = tag`, then `tag_text == "cost"`). `a[x]` calls `get_at(x)`, which must answer a `T?` (`func get_at(index: Integer): Integer?`, `null` when
  nothing is there); a plain `T` is an error. A read through your own class is narrowed by what you write (`crash
  shelf[0]`): a loop over `shelf.count` proves nothing about it. A value of a `type` that names `get_at`/`set_at`
  (`get_at: Function<Integer, String?>`), or of a union whose classes all have it, is indexed the same way. The operator is the only way to call its function:
  `a.sum(b)` is an error saying `write 'a + b'`, and `person.get_age()` / `person.set_age(3)` say to write
  `person.age` / `person.age = 3`; inside the class a bare `set_turns(3)` or `_set_open(true)` is refused the same
  way, except in a constructor, in the other accessor of that attribute, or where a local named `turns` hides it. Only a function passed as a value (`run_callback(point.get_x)`) is written by name.
  Functions the compiler calls have fixed shapes: `func drop()`, `func equals(other: ThisClass): Boolean`, `less_than`/`greater_than(other: ThisClass): Boolean`; another
  signature is an error that writes the one it must have. A value's text is
  `String(from: X)` on `String`: every library one is written in `common/spite/string.spite` (numbers, `Boolean`,
  `Rune`, reflection classes, `Null`, which answers every null shown), each calling its class's private `_as_text()`;
  a program gives its class a text in its reopen of `String` (`spite/string.spite`); no function name makes one.
  `console.debug` is library code over reflection, and shows a function value by its function's name (`[tell]`).
- Codegen values: `generic $key_type` and `generic $value_type`, one per line at the top of `pair.spite`, and
  `Pair<String, Integer>("a", 1)` supplies them in that order; a codegen value is a type, never a literal
  (`Weapon<Integer, true>` is an error: pass `true` to the constructor, and the compiler splits the class by the
  values its objects are made with and decides the branch in each copy); `Pair("a", 1)` may leave them out when the constructor's
  arguments say them (through `$T`, `$T?`, `List<$T>`, `Dictionary<$K, $T>` or a function value). The constructor
  lists none: `func Pair(key: $key_type, value: $value_type)`. `$` is for generics only: a `$name` with no `generic` line is
  an error. Only a generic class takes a type in `<>`: an enum, a union, a `type`, a number or a codegen value written
  with one is an error (`'Phase' is not a generic class, so it takes no type in '<>': write 'Phase' alone`), and the compiler removes the `<...>` for you (`fixed:`), after a codegen value in a generic class too. The entry
  class is never generic (`'Game' is the entry class and declares 'generic $item_type'`): put what needs `generic`
  lines in a class the entry class makes. A function never has codegen values of its own (`func pick<$value_type>(...)` is an error): a
  function that takes any object takes a `type` of what it uses (`type Shown { class: Class }`). `if $value_type == Integer { }` is decided at compile time. `generic $item_type: Console.Printable` accepts
  only classes that fit that `type`, here those with a `String(from:)` (a function value never fits; a `T?` fits when its `T` does and the `type` needs
  only a text, which null has as `null`, so `Shelf<String?>` prints a null item as `null`); any other is an error where the class is
  named, not inside the generic. An enum, a `union` or a `type` is named outside its class through that class
  (`Player.Job`, `Shelter.Pet`, `generic $item_type: Console.Printable`), never bare outside the declaring class and
  the classes nested in it. An enum of a folder's class (`game/game.spite` in a folder `game/` inside the program) is
  `Game.Job` outside, plain `Job` inside `game/`; `Game.Job` when only `game/player.spite` declares `Job` is an error
  naming `Game.Player.Job`. One value per `generic` line, at the top of the file
  after any `singleton` line: `generic $a, $b` becomes a line for each (`fixed:`), and a `generic` line inside a function is an error.
- Settings: reopen `Environment` in `spite/environment.spite`, in the `spite/` beside the program's folder that the
  entry loads with `load "../spite"`, with one `var` per setting and a literal
  default (`var serve = false`; a root `environment.spite` or `build.spite` reads nothing, so the compiler moves it to
  `../spite/` with a `fixed:` line and adds the load, or refuses it when `../spite/` already holds one), then bind `var environment = Environment()` and read `environment.serve`. The
  value comes from `--serve=true` (or bare `--serve` for a `Boolean`) on the executable's command line,
  kebab-case like the compiler's flags (`game.exe --player-name=x` sets `environment.player_name`; `spite` itself
  refuses it and runs the program with no flags), else the `SERVE` environment variable, else a `.env`
  file loaded with `environment.load_from_file(".env")` (answers `false` when it cannot be read), else the
  default. The text is autocast to the setting's type (`Boolean`, `Integer` or any number, `String`, an enum `var mood: Mood =
  'calm'`, or any class with `func Color(from: String): Color?`); a setting of another type (`var tags = List<String>()`) is a compile error. A value not of the setting's type stops the program
  with an error naming the setting and exit code 1. A setter written in `spite/environment.spite` (`func set_workers(value: Integer)`) runs
  for the value that was given, in the order the settings are declared, never for a default.
  A setting named like a `Build` field is a compile error naming both. A program given any argument makes
  `Environment()` before its entry starts, so an undeclared flag is refused even where nothing else makes it.
  In a `--hot-reload` build, a save of `spite/environment.spite` that gives a setting a new default reads every setting
  again the same way (the command line it started with, the environment, a loaded `.env`, the new default).
- Build settings: reopen `Build` in `spite/build.spite`, beside `environment.spite` and loaded by the same `load "../spite"`, then `var build = Build()` and `build.serve`. A `Build` field is decided when compiling (`spite --serve=true`, else the `SERVE` variable, else a `SERVE=` line of the `.env` file in the folder built, else its default) and is a constant in the program, so `if build.serve { }`
  keeps only one branch, and so do an `if` and a `switch` on an enum. A field takes every type a setting of `Environment` takes: a `Boolean`, any number, a `String`, one value of an enum
  (`var mood: Mood = 'calm'`, given as `--mood=angry`), any class with a `from: String` conversion (`var paint: Color = "#ffffff"`, given as `--paint=#ff0000`);
  another type is a compile error where it is declared, and a value that does not fit is a compile error naming what to write; in a `--hot-reload` build the program's own reads of a field are made while it runs, and
  the standard library's stay constants. The compiler's own options (`optimized`, `debug_memory`, `check`, `build`, ...) and
  `build.target_operating_system` are `Build` fields too; `target_operating_system`, `operating_system` and `program` cannot be declared in a program's or a package's `spite/build.spite` (the target is the flag's, the others the compiler's). A package's own `spite/build.spite` adds fields the same way. A flag is kebab-case (`--debug-memory`) and sets the
  snake_case field; an unknown flag is an error. A `Build` default may be arithmetic on literals or another field
  (`var attempts: Integer = retries`); the compiler's own options take only a literal. There is no `format` option: every compile formats.
- Reflection: `value.class` (a `Class`: `.name` (always the short name, however the class was reached; `.name_with_outer_classes` is the dotted one, on `Enum`, `Union` and `Type` too), `.outer_class` (a `Class?`, the folder's class it sits in, `null` at a program's root; narrow it before
  reading its members: `fallback value.class.outer_class.outer_class` narrows the path itself and its prefixes for the rest of
  the block), `.nested_classes` (a `List<Class>`: the folder's files' classes, its own file left out, then its
  sub-folders' classes; empty for a file's class), `.source_directories`, `.functions` (the class a program starts with lists its own like any other), and `.enums`, `.unions` (each with `.members`) and `.types`, all keyed by name; a `type` named where a `Type` is wanted is its value, `var kind: Type = Shown`, held, passed and compared like a `Class` but never made, and its `.attributes` lists each member the type requires as a `AttributeDeclaration` (`.name`, `.class`), walked like a class's (`Shown.attributes.each(show)`, `$row_type.attributes` with `$row_type` bound to a type)),
  `value.attributes[...]`, an `Attribute<Value>` reached by a written name, a declaration or a walk, never listed as a value
  (`.name`, `.class`, `.value` typed by what the attribute holds; `attribute.value = given`,
  which is `set_value(given)`, writes the instance's field even when the object is only held through a `type`, by the assignment
  rules it desugars to, judged at that line with the assignment's words (a class with a `String(from:)` and an
  enum into a `String` field too; the value read from an attribute keeps its class but not its range, so a decimal or a wider number into a
  plain whole-number field is refused, even a written `2.5` or `3`, and into a `T?` field it is `null` when it does
  not fit; a value that may be null into a field that is not nullable is refused unless the field is a number, where
  null is 0; a cast constructor answering `T?` into a plain `T` field is refused); a class reaching `given` that no
  cast constructor of the attribute's class takes (the one `.attributes["name"]` names, or the walked one) is a compile error at that line, and the program stops at run time only on a pairing the compiler
  cannot see (a write reaching several attributes given what one takes and another does not, or a `null` into one
  that is neither nullable nor a number; a program built with a prompt or hot reload); a value written into an attribute read only at run time joins the classes the compiler fills there, so printing it needs `String(from:)` only for the classes written there), `value.functions` (`.name`, `.declaration` with its `.arguments` and `.returns`, `call_function()` for
  functions that take nothing, a returned value dropped; on one that takes arguments it halts), a function named without calling it (`shouter.shout`, a
  `Function<String, String>` bound to `shouter`, called as `change(text)`; a nullable one held in an attribute is narrowed through its path like any value: `fallback button.on_press` then `button.on_press()`), and
  `Class.instances` (every class of the program and the packages it loads, from beside its folder too, not the standard library's; a generic class as each copy its code writes with named classes, `Custom<Glow>` reached or not and `Custom<$T>` inside another copy, with `.name` `Custom<Glow>` (its key: `instances["Custom<Glow>"]`; the generic `Custom` is no key, `instances["Custom"]` is `null`, and `var held: Class = Custom` is refused as taking its classes), `.name_with_outer_classes` with the outer classes too and `.generics` its classes, and made at run time like any class (`found()`); not an inferred copy nor one a walk makes), keyed by name (`Nothing.members` is empty). `class`, bare inside a class's function, is the class
  of the instance it answers on, and a class name reads its own class object: `Monster.name` is `"Monster"`.
  A bound `Function` answers only `.name`, `.instance` (the object it runs on: of its class for a function value named in the code, a `Console.Shown?` compared with `===` for one read from an attribute or a list; one listed by `.functions` has none; an `Enum`, a `Union` or a `Type` has `.owner`, a class, instead), `.declaration` and `call_function()`: ask `.arguments`,
  `.returns`, `.reads` and the rest of `function.declaration` (`a Spite.Function has no 'returns' of its own`). A function value is a `Function` and fits any `type` whose members it has (`Shown`): read only at
  run time (a `Function<Nothing>?` attribute through `fresh.attributes`) it answers the same declaration, name and
  instance as where it was named: `.name` is always its declaration's name. A walk
  over `Monster.attributes` hands `AttributeDeclaration`s and a walk over `troll.attributes` hands
  `Attribute`s; a parameter of the other kind is an error. Neither lists the state the compiler writes for a class's
  tags, in any build. A declaration answers `.owner_class`, the class that
  declares the attribute or function (`Shelf<Box>` for a generic copy, the reopened class for a reopening's function), beside `.class`, the class it holds; a bound attribute
  answers it through `.declaration.owner_class`, and an attribute typed by a union or a `type` answers a `Spite.Class` named after it (`Readout`, `Labeled`). An object literal made for a `type` reports that type as its `.class` (`var shown: Labeled = {label: "a"}`, then `shown.class` is `Labeled`); one with nothing to say its type is named by its members, `{ x: Integer, y: Integer }`.
- A class whose file starts with a `singleton` line has one instance: `Journal()` always returns it. A
  singleton whose constructor takes arguments has one instance per literal argument list: `Channel(1)` is the same
  object everywhere, `Channel(2)` a second one, and a non-literal argument is an error. A singleton is bound as an attribute (`var journal = Journal()` beside the
  others) and used through the name. `Journal().record(entry)`, `Build().program`, `keep(Console())` and
  `return Console()` are fixed for you (`fixed:`): the compiler binds it once beside the attributes, `var console =
  Console()`, and uses that name, unless the name is taken by something else, which stays the error (`'Console' is a
  singleton: bind it once beside the attributes`); a binding inside a function (`var build = Build()`) moves beside
  the attributes the same way. A binding nothing reads is an error, even in a loaded package, except in a function added to a value class (`String`, a number, `List`, `Dictionary`, `Buffer`), which
  binds it as a local `var`, made the first time that line runs. A number class holds nothing but its value: beside its room (`var _buffer = Buffer(8)`) and its named numbers, any attribute it reads or writes is an error naming the attribute (`'_digits' is a List<Integer> kept in Double, and a Double is only the 8 bytes of its value, so it carries nothing beside them: keep the List<Integer> in a singleton class and bind that singleton as a local where it is used`); a number it writes is a local. At exit singletons are destroyed newest first (`drop()`, then what they hold is let go), except that one goes before every singleton it, or anything it holds, uses in a `drop()`, so a `drop()` may use any singleton; only singletons using each other on their way out halt, naming the circle; their memory goes back only after the last collection at exit, so a cycle that collection frees may still hold one. Write no lock for one: work the compiler runs at once never
  shares a singleton one of them writes. Singletons whose attributes bind each other, even through an ordinary object
  (`World` binds `Column<Entity>`, which makes an `Entity`, which binds `World`; a literal default makes its class,
`var home: Path = "home"`), are allowed while no default or
  constructor on the circle reads the attribute that closes it (directly or through a function of its class); one that
  reads is an error naming the circle (`singletons initialise each other in a circle`): read it later, or bind one of
  them in the class that uses both. A circle closed by an object that a constructor makes on a line that always runs is
  the same error, read or not; under a condition it halts when it runs. Ordinary
  objects whose defaults, or constructor lines before any `if`/`while`/`switch`/`return`/`fallback`/`crash`, make
  each other in a circle are an error too (`'Flow' makes 'Grid', which makes 'Flow': objects that make each other in a
  circle never finish being made, ...`): leave one `null` until it is set, make it under a condition, or hand it in
  through a constructor.
- Memory and threads belong to the compiler: a program never names an address, an allocator,
  where an object lives, or the live instances of a class (`Program().live_allocations()` and `live_bytes()` only count
  the blocks not yet freed and their bytes). A class that needs room for bytes holds a `Buffer`; a
  container of your own is written over a `List` or a `Buffer`. Only `--debug-memory` reports leaks, from outside the
  program. How a text is held is the compiler's too: a short text a function keeps to itself allocates nothing, a
  literal is made once in the program's data and never counted (and so is an attribute's list of constant numbers that
  nothing changes, one list for every object), `==` between texts that only ever hold literals (through
  names, parameters, attributes, list items and dictionary values) compares two addresses, a dictionary whose keys are only
  ever literals hashes their addresses, `text.split(separator).contains(word)` makes no list, and an
  interpolation only compared (`key == "r{index}"`, `line.contains("r{index} ")`) makes no text, so write the plain
  join or split and never reshape code to make fewer texts.

### Function wrappers

- A package adds a wrapper while compiling, in a function of its `singleton` class:
  `function.wrappers.append(logged)`, with `function` a function declaration known while compiling (a walk's parameter
  over `Class.functions` or `Door.functions["open"]`; a function value has no wrappers) and `logged` a function of that singleton named bare. The append writes nothing into the
  program; one in code nothing reaches adds nothing, and the same wrapper twice is added once. A list of your own
  named `wrappers` (`box.wrappers.append(3)` on a `Box`) is an ordinary list.
- `func logged(wrapped: Function, call: Call<T>): wrapped.returns`, with `T` any class or `type` the wrapped class
  fits. It is compiled once per wrapped function: `wrapped` is the wrapped function bound to the call's object
  (`wrapped.instance`, `wrapped.name`, `wrapped.declaration`; calling it, `wrapped(amount * 2)`, runs the next wrapper or
  the body with those arguments), `call.arguments["amount"]` reads or replaces an argument, `call.call()` runs the next
  wrapper or the body and answers what it answers. Not calling on skips the call; answering something else changes the answer. For functions
  that answer nothing, a branch `if wrapped.returns == Nothing` runs `call.call()` and returns.
- Every call runs through the wrappers: direct, through a function value, a `Call` or a walk. The first in
  `.wrappers` (a `List<Function>` of the wrapper functions) runs first, in the order the compiler reached the appends.
  Constructors are never wrapped. There are no decorators or annotations: only code adds wrappers. A wrapper
  nothing wraps is never compiled, and an unwrapped function costs nothing more.
- A wrapper hands the arguments on one by one with a template over arguments spread into `wrapped(...)`:
  `wrapped(passed_arguments(call))` with `func passed_argument(argument: Argument, call: Call<T>): argument.class`
  is one copy per argument of each wrapped function (none for a function without arguments); a function handed `call`
  is compiled for it, so `call.arguments[argument.name]` and `call.call()` work inside.
- Refused at the append: inside an `if`, `while` or `switch` (pick with a `fallback` before it), after a `fallback`
  the compiler does not decide (in the function or a walk that reaches it: it would wrap everything), outside a
  singleton, on a function value, a wrapper without that signature, a target the wrapped class does not fit, a wrapper
  appended to itself.

## Markup: JSX

- The compiler turns tags into ordinary statements before it resolves a name; nothing later knows they were tags,
  and a function with tags builds to the same program as the same function written by hand. A component is built
  from its constructor, and the code there whose result reaches a tag runs again when what it reads is written.
  [markup.md](https://github.com/mortaro/spite/blob/master/documentation/markup.md)
- A tag stands after `return` or `var name =` (or on its own line in a constructor, below). `return <View padding={24} wrap><Text content="Face" /></View>`
  is `var view_1 = View()`, `view_1.padding = 24` (through `set_padding` when there is one), `view_1.wrap = true`,
  `var text_1 = Text()`, `text_1.content = "Face"`, `view_1.children = [text_1]`, `return view_1`: the tag first,
  attributes in the order written, then each child built the same way in order, then the children set at once as one list, always a list, even for one child. A tag never takes constructor arguments, and is never an argument.
- In a constructor that takes no arguments a tag may also stand on its own line. At the top level it stands under the
  component, in the order written, so a component holds several top-level tags with no fragment. The tags written inside a
  tag are the children passed to it, handed over once as one more attribute, `tag.children = tag_children`, through
  `set_children` when declared (see the children below). A tag in an `if`, `while` or `switch` belongs to the tag around the
  block. Inside such a tag, a line among the children starting with `if `, `while `, `switch ` or
  `var ` is that statement, run in its place (text starting a line with one of those words is read as code: put it in
  an attribute). A live piece only reads: a brace or block that
  assigns an attribute, writes through one or changes a list it holds (in its lines or a function it calls) is
  refused (`... a live piece only reads: it writes in 'count = count + 1'`). A tag on its own line elsewhere, and a statement
  among the children of a tag after `return` or `var name =`, are refused. A `switch` case holding one tag
  (`'box': <Cube />`, `'box': return <Cube size={2} />`) is one statement.
- In such a constructor, code whose result reaches a tag is live: it runs again when something it read is written,
  and nothing else in the constructor does. A brace a top-level tag sets runs again, called from the
  setter of each attribute of the component it reads (written where the class has none); a local it reads joins it
  with every top-level line that gave it a value before the tag. It also follows another object's attributes
  (`{item.name}`, `{item.owner.title}`: only the program's classes some piece reads get a hidden `Observer<String>`
  their setters tell, and the piece moves its subscription when `item` holds another object; so too in a file read
  late, a class only `Test(Tests)` makes, whose object's class was resolved first; a chain may pass a value that may be
  missing (`hero.life.points` with `var hero: Body?`, narrowed as usual) or an object held as a `type`, whose writes are
  heard for each class given to it), a `List` or
  `Dictionary` through `subscribe` (`{items.count}`), and what a function of the class it calls reads (a computed
  attribute read by name, `shown_color` with `get_shown_color()` and no attribute, is a call of its getter). An
  attribute with no written type gets the setter too, typed as the attribute is, from its default's signatures (`var
  order = ["red"]` is a `List<String>`, `var full = Thing.Full()` what `Full` answers), and a write runs the pieces. An `if`,
  `while` or `switch` that writes tags (top level, or among a top-level tag's children) is a live block: it runs again
  as a whole and its tags take their place among the parent's children again (among a tag's children, the whole
  list is handed to it again through its `children`), each matched to the last run's objects
  by `key` (an ordinary attribute the class declares; `===` for a class, `==` for a value; of two equal keys the one
  made first is taken first) or else by position; a matched object keeps its state, new ones are made, missing ones
  taken out of the tree; what stays in its place is not touched, so one more row costs one placing. A write runs the pieces it reaches inside the write, before the next line, in every
  program (no frame, no flush): a read right after it sees the new value, and ten writes in a row run the pieces ten
  times, except in a loop of writes where the compiler proves no one could tell (the pieces only store plain values
  and the loop reads none of them), which runs them once after the loop. A live block of a component finishes before
  it or another block of the component runs again: if placing its tags changes what one reads (also when a child
  calls a function that writes an attribute), that one runs right after it, once per change. A brace among the
  children (`{rows()}`, a call returning a tag or a `List` of tags) is live the same way, replaced as a whole; the
  tags it returns keep their own live braces. While a brace or live block runs, every tag it makes, in the block or in
  a function it calls at any depth (`{badge()}` with `return <Badge text={title} />`), takes back the object the
  same tag made on that piece's last run, by `key` or else by position and depth, so a row keeps its state and is not
  made again; called where no piece runs, the function makes new objects. The compiler keeps them in a private
  `_taken_<tag>` (`Spite.Taken<Row>`) of the object whose function holds the tag, and asks `Spite.Taking` which piece
  runs (both library classes; the compiler writes only the members that vary).
  A local that is not a chain of attributes, and a parameter or local of a function the piece calls
  (`var found = items[index]`, `var held = hero.belonging_at(slot)`), is followed by the object it holds on each run,
  so writing that object's attributes runs the piece, and nothing else does. A list held by a local, a parameter or
  an answer is heard itself (`var pods = hero.pods`, then `pods.count`), and an item read from a list is a read of that item
  however it is written (`pods[index].size`, `pods.sum_size()`, `pods.filter(is_big)`). So are a tree node reached that way (`hero.tree_node.find_all_children(Pod)`, through a `type` too: a child
  placed, taken out or moved runs the piece once, and only a move that can change what it reads: `tree_node.parent` and the other
  lookups upward hear no move below it, `tree_node.children()` only its own children, `tree_node.index` and `siblings()` what is placed beside it), the objects a lookup found (`pod.size`), and what a function or
  getter of another object reads (`hero.total`), as long as it only reads: one that writes, asks a singleton or calls something
  the compiler cannot follow keeps a note saying what may be missed. An object shown as text (`"{pod}"`, `"{pods}"`,
  `text={pod}`) hears what its `String(from:)` reads. A member of a
  call answering a number, text or `Boolean` (`points_left().absolute`) reads only the call. A read the compiler
  cannot follow (a member of a call answering an object, a call through a function value) makes the piece run on
  every write of the component and prints a note with its place, which does not stop the build. A live piece is read at the lines it
  was written on, so an error inside a `{expression}` or a live `while` names the line written and the constructor (`(in Shelf.Shelf)`), never one the compiler made; an error elsewhere whose way goes through tags says `the markup at shelf.spite:6`. A `{list}` on its own
  line at the top level of a constructor that assembles tags is a child of `this`, as inside a tag: a list's entries
  are attached in order between the tags around it, live the same way, and the formatter keeps it on one line.
  [markup.md](https://github.com/mortaro/spite/blob/master/documentation/markup.md#a-brace-runs-again-when-what-it-reads-is-written)
  [markup.md](https://github.com/mortaro/spite/blob/master/documentation/markup.md#a-local-is-followed-by-what-it-holds)
  [markup.md](https://github.com/mortaro/spite/blob/master/documentation/markup.md#a-live-block-among-the-children)
  [markup.md](https://github.com/mortaro/spite/blob/master/documentation/markup.md#a-constructor-assembles-its-tags)
- Everything a tag places stands in a tree, and `child.tree_node` is its place there, readable from outside for any class. A class
  that looks around itself declares `var tree_node: TreeNode<Stage.Piece>`, with no value: the compiler gives it before the
  constructor, and `tree_node.parent` is already known there for an object a tag makes. The type is what the tree holds (a
  `type`, a union or a class, by its full name); a tag whose class does not fit it is an error, and so is a class of one tree
  inside another. A class that never looks around declares nothing and can stand in any tree it fits. Never assign
  `tree_node`. A `type` may list `tree_node: TreeNode<Stage.Piece>`, and every class with its other members that the program places in a tree fits it (as a tag, in a brace's list, with `append_child`, or handed over where the type is asked for); an ordinary class doesn't. An object holds what stands below it, not what is above: once nobody holds the top of a tree, a part still held is the top of its own (`parent` null). Lookups answer the objects themselves (`===` keeps one identity): `parent`, `children()`,
  `root`, `index` (`Integer?`), `siblings()`, `next`, `previous`, `inside_tree`, `has_child(other)` (anywhere below), `find_child_by_key(text)`
  answer the tree's type; `find_first_parent(Kind)` (from the parent up), `find_first_child(Kind)` answer `Kind?`, and
  `find_all_parents(Kind)`, `find_direct_children(Kind)`, `find_all_children(Kind)` (anywhere below) a `List<Kind>` in tree order, for a class or a `type` written at
  the call (they take `TreeNode.Wanted`, the union of `Class` and `Type`, and each call is compiled for its kind with the
  other branch left out; a class known only while running cannot make the list: error). Build a
  tree by hand with `append_child(child)`, `insert_child(child, index)`, `remove_from_parent()`, `remove_children(start, count)` (up to `count`
  children from `start` on); a placed child is moved; placing an object
  under itself halts. Placement is proven while compiling: where every tag placing a class has `Kind` above it up to
  the top, `tree_node.find_first_parent(Kind)` read by that class is proven present (no check; a `crash` on it is "already proven");
  the steps follow the tags as written (a `<Body />` inside `Arena`'s `<Transform>` goes up through the tags placing
  `Arena`, whatever other `Transform`s are placed elsewhere),
  and a tag whose holder is a root (placed by no tag, or made by code) is `'Gun' is placed here with no Camera above
  it, and Gun.aim reads tree_node.find_first_parent(Camera)`; it stays `Kind?` when the class or one above it is made by code,
  placed or removed by hand, placed by a live block, or the lookup is read while the object (or one it is placed under)
  is made, through any function its making reaches (another object's, a function value); a proof that turned out
  wrong halts at the read, `spite: 'tree_node.find_first_parent(Camera)' was proven present by where its class is placed, but it
  found nothing there: ...`, never a read through `null`. A proven
  `find_first_parent(Kind)` whose `Kind` is the same number of parents up from every placement is read as that many parents (no
  walk); write the lookup plainly, and `--optimization-report` lists under "Lookups that walk their parents" each one
  that still walks and why.
- What a class takes inside its tag it declares, `var children = List<Stage.Piece>()` (any element type: `List<Row>()`,
  `List<String>()`), and `{children}` in its constructor is where they stand:
  `func Orbit() { <Camera>{children}</Camera> }`. `children` is what it was given; `tree_node.children()` is what stands
  directly under it (the camera). Children in a tag whose class declares none, or never uses them, are an error, and so
  is `{children}` with nothing declared. The passed objects are made once, where they are written (props and locals of the writer),
  and held by the list: a brace in an `if` that goes and comes back places the same objects with their state. Held but not
  placed, one has `tree_node.parent == null`. Two `{children}` only where one stands at a time (`if`/`else`, `switch` cases).
  `{children}` inside `<Camera>` proves `find_first_parent(Camera)` for every child passed there (not from a brace in a live
  block, nor when the class writes its own `children`).
- A list in a brace is placed and followed: `{items}`, `{store.items}`, `{visible_items()}`. `append`, `insert`, `remove_at`,
  `clear`, a sort or a new list in the attribute changes the tree at once, and entries that stay are not touched. Build no
  `while` that only writes `{item}`. `null` places nothing.
  [markup.md](https://github.com/mortaro/spite/blob/master/documentation/markup.md#a-list-in-a-brace-is-followed)
  [markup.md](https://github.com/mortaro/spite/blob/master/documentation/markup.md#the-children-a-tag-is-passed)
  [markup.md](https://github.com/mortaro/spite/blob/master/documentation/markup.md#a-tree-the-language-keeps)
- `name="text"` (a text literal, with its cast constructors), `name='value'` (an enum value), `name={expression}`, and a bare
  `name` for `true`. An unknown attribute, or a class whose constructor takes parameters, is the ordinary error. An
  error about one attribute (through a setter or a lowercase tag's parameter) names the attribute's line, as an error about
  one argument of a call written over several lines names that argument's line; one about the whole tag names the
  tag's line.
- Every child is checked when the program is built, against the element type of `children` and against the tree it stands in.
- A default a tag assigns at once is never made: `var children = List<Component>()` costs nothing on a tag that sets
  its children, unless the class sets them through `set_children`, a call that may read the default.
  [optimizations.md](https://github.com/mortaro/spite/blob/master/documentation/optimizations.md#a-default-replaced-right-after-its-making-is-never-made)
- `{expression}` as a child stands in its place among the nested tags; a call is held in a local first (`badge_6` for
  `badge()`), and a list puts in each entry. `<View children={buttons} />` is the same as a tag holding only `{buttons}`. A
  child the file shows is a `Boolean` is an error (write an `if`), and so is a tag setting `children=` and holding children.
- A tag whose body is text and no tag gets one `String` child, spaces collapsed and trimmed: `<Label>{count} items</Label>`
  is `label.children = ["{count} items"]`, so its `children` must take a `String` (`List<String>`), else an error naming
  the tag. A body of holes alone whose values are text, numbers or `Boolean`s (`<Ui.Text>{name}</Ui.Text>`,
  `{first}{last}`) is one `String` child the same way; a hole holding a piece of the tree stays a child. Text beside
  nested tags is still the `content` attribute. No `{` or `<` in text.
- A lowercase tag `<health_bar filled={health} missing={missing} />` calls `health_bar(health, missing)` of the
  same file, attributes matched to parameters by name, so the parameters are the tag's props (`func weapon(grade:
  Integer)` is `<weapon grade={1} />`) and each value converts to its parameter's type as in the call written by hand
  (`grade="3"`, `tint="#ff8000"` for a `Color`, `rarity='rare'`). A lowercase tag takes no children: nested tags
  or `{expression}` inside it are an error, so such a function builds what it holds itself; a parameter named
  `children` is an ordinary one (`children={parts}`). A missing parameter or an attribute naming none is an error at
  the tag naming the function and parameter.
- Generated locals are `<tag in snake case>_<line>` (`view_3`), so crash reports and `locals` read like the code.
  The formatter rewrites tags into one style (`<Ui.Image />` with one space before `/>`, `<Ui.Text>` with none before `>`); a fix found after building is written in a file holding tags too, inside a function that holds tags as well when its statement holds no tag (a statement holding a tag, and a guarding `if` that would move tags, keep the error); a loop a member template replaces, and the local it then only returns, is written even there, into the file as it is written, tags and all.
- A component is built from its constructor, once: there is no `render()` that runs again, no second tree to compare with and
  no fragment, and a function named `render` is an ordinary one. Children repeat with a plain
  `while` among the children, a live block matched by `key` or position. In a
  `--hot-reload` or `--repl` build every attribute, brace and block a constructor's tags hold is live, and a reload
  runs them all again on the running components, so a saved `width={60}` resizes them in place; a saved tag added,
  or removed assembles the running components again, each tag taking back the object it made by its `key`, or without one by
  its count among the keyless tags of its class inside the tag around it (a tag wrapped in another one, or taken out of one, keeps its object), and a reload
  that runs a wrapper's brace again (the writer's save, the wrapper's save or its assembly) has each passed tag take
  back the object it made, so passed children keep their state too; every followed public attribute has
  its setter there, read or not, so a body that stops reading one still reloads as a body. Never write a `jsx_`, `_live_` or
  `_passed_` name.

## Built in classes

Each class has a page with every function of it. What follows the table is only what goes wrong most often without it.

| Page | Classes |
|---|---|
| [text.md](https://github.com/mortaro/spite/blob/master/standard_library/documentation/text.md) | `String`, `Rune` |
| [numbers.md](https://github.com/mortaro/spite/blob/master/standard_library/documentation/numbers.md) | every number class, `Boolean` |
| [list.md](https://github.com/mortaro/spite/blob/master/standard_library/documentation/list.md) | `List`, `ListChange` |
| [dictionary.md](https://github.com/mortaro/spite/blob/master/standard_library/documentation/dictionary.md) | `Dictionary`, `DictionaryChange` |
| [range.md](https://github.com/mortaro/spite/blob/master/standard_library/documentation/range.md) | `Range` |
| [observer.md](https://github.com/mortaro/spite/blob/master/standard_library/documentation/observer.md) | `Observer` |
| [json.md](https://github.com/mortaro/spite/blob/master/standard_library/documentation/json.md) | `Json` |
| [time.md](https://github.com/mortaro/spite/blob/master/standard_library/documentation/time.md) | `Clock`, `Instant`, `Duration`, `Period`, `Date`, `Time`, `DateTime`, `TimeZone`, `TimeZones` |
| [random.md](https://github.com/mortaro/spite/blob/master/standard_library/documentation/random.md) | `Random`, `Random.Bag` |
| [console.md](https://github.com/mortaro/spite/blob/master/standard_library/documentation/console.md) | `Console`, `Console.Styled`, `Console.Look` |
| [program.md](https://github.com/mortaro/spite/blob/master/standard_library/documentation/program.md) | `Program`, `Environment`, `Build`, `Reload` |
| [files.md](https://github.com/mortaro/spite/blob/master/standard_library/documentation/files.md) | `File`, `Path`, `Directory`, `LockedFile`, `FileSystemWatcher` (which files changed), `Volume`, `GitPath` |
| [processes.md](https://github.com/mortaro/spite/blob/master/standard_library/documentation/processes.md) | `Process` |
| [network.md](https://github.com/mortaro/spite/blob/master/standard_library/documentation/network.md) | `IpAddress`, `Tcp`, `Udp`, `Tls` |
| [web.md](https://github.com/mortaro/spite/blob/master/standard_library/documentation/web.md) | `Http`, `WebSocket` |
| [window.md](https://github.com/mortaro/spite/blob/master/standard_library/documentation/window.md) | `Window` |
| [bytes.md](https://github.com/mortaro/spite/blob/master/standard_library/documentation/bytes.md) | `Buffer`, `Base64` |
| [compression.md](https://github.com/mortaro/spite/blob/master/standard_library/documentation/compression.md) | `Gzip`, `Zlib`, `Deflate` |
| [cryptography.md](https://github.com/mortaro/spite/blob/master/standard_library/documentation/cryptography.md) | `Cryptography.Sha256`, `.SecureRandom`, `.Argon2` |
| [testing.md](https://github.com/mortaro/spite/blob/master/standard_library/documentation/testing.md) | `Test`, `Benchmark` |
| [vectors.md](https://github.com/mortaro/spite/blob/master/standard_library/documentation/vectors.md) | `Vector2`, `Vector3`, `Vector4`, `Radians`, `Degrees` |
| [matrices.md](https://github.com/mortaro/spite/blob/master/standard_library/documentation/matrices.md) | `Matrix3`, `Matrix4`, `Quaternion` |
| [shapes.md](https://github.com/mortaro/spite/blob/master/standard_library/documentation/shapes.md) | `Ray`, `RayHit`, `AxisAlignedBox`, `Plane`, `Frustum` |
| [color.md](https://github.com/mortaro/spite/blob/master/standard_library/documentation/color.md) | `Color` |
| [curves_and_noise.md](https://github.com/mortaro/spite/blob/master/standard_library/documentation/curves_and_noise.md) | `Easing`, `CubicBezier`, `Noise` |
| [tree.md](https://github.com/mortaro/spite/blob/master/standard_library/documentation/tree.md) | `TreeNode` |
| [reflection.md](https://github.com/mortaro/spite/blob/master/standard_library/documentation/reflection.md) | `Class`, `Attribute`, `Function`, their declarations, `Call`, `CallDeclaration`, `Enum`, `Union`, `Type` |
| [foreign_libraries.md](https://github.com/mortaro/spite/blob/master/standard_library/documentation/foreign_libraries.md) | `DynamicLibrary`, its C classes, `ForeignCallback` |

`Console()` (`print`, `error`, `debug`, `read_line(): String?`, and `write(stream, end, ...values)` under `print` and `error`: `console.write('output', "", "name? ")` is a prompt with no line break, a `Console.Stream` being `'output'` or `'error'`; `is_a_terminal(stream)`; a value with a look is `Console.Styled(value, look)`, a `Console.Look` with `color`/`background` (`Color?`), `bold` and `underline`, shown in color only on a terminal and plain in its text, in files and in pipes, an inner `Styled` changing only what it sets; each value printed is its text, `String(from: X)`, so
a class prints once the program's `spite/string.spite` declares `func String(from: Game.Monster): String`, and `debug` shows any value's state, a class as
`Name { attribute: value }`, through reflection), `File(path)` (a path is a `Path`, and text casts into it wherever one is wanted: a literal needs nothing, `File("data.txt")`, and `File("")` is a compile error; computed text is a `Path?` narrowed first, `var level: Path? = "{folder}/forest.txt"`, `crash level`, `File(level)`, since empty text and text holding a zero byte are not paths; `Directory`, `File` and `Process.working_directory` take one, and `path.name`, `extension`, `parent`, `is_rooted` and `joined(other)` ask it (a `parent` or `joined` path is handed to the system as its tidied text, so a `Directory` made from `path.parent()` opens the parent; the parent of a path ending in `..` climbs once more: `..` gives `../..`; a path of any length works, past Windows' 260 characters too, handed over there in the long `\\?\` form, except as a process's working directory); `GitPath` is a pinned place in a repository, kept apart so it cannot reach `File`: `var engine: GitPath = "github.com/example/engine@a3f2c91/core"`, with `repository`, `commit`, `folder` (empty for none), `is_local`, `is_remote`, `is_a_url`, and `null` for a commit that is not 7 to 40 lowercase hexadecimal digits, no repository, or a folder outside it; `file_name`, `read_as_string(): String?`, `write_string(text)`,
`append_string(text)`, `byte_count()`, `last_written()`, `exists`, `remove`, `move_to(path)`: renames or moves, `false` when something is already there; bytes are a `Buffer`: `read_as_buffer(): Buffer?` (the whole file; read or mapped is the compiler's choice), `read_buffer_at(position, count): Buffer?` for a file too big for one buffer, `write_buffer(buffer)`, `append_buffer(buffer): Long?` where they start), a write the system refuses (a lock, a full disk) answers `false` and the old content stays, `lock(): LockedFile?` waits its turn until `unlock()` (lock a file beside the shared one, `scores.lock` for `scores.txt`: Windows refuses every read and write of the locked file itself, its holder's too, Linux doesn't), `is_executable` (read and set: on Linux `true` adds execute where read is allowed, like `chmod +x`, `false` removes it; on Windows always `false`), `Directory(path)` (`path`, `folder_name`, `entries(): List<Directory.Entry>?` (`null` when the folder cannot be opened; each entry a `Directory` or a `File`, switched on;
one kind is `entries.filter_files()` or `filter_directories()`, never a helper of its own), `exists`, `create`, `remove()` (an empty folder, or a link to one as a link), `remove_all()` (everything inside, then the folder; a link, the
folder itself or one inside, is removed, never followed; both `false` when something stays), `move_to(path)`),
`Process(command, arguments)` (`run(): Integer?`, `null` when the command could not start; `read_output_as_string(): String?` or `read_output_as_buffer(): Buffer?`, `null` before a run: standard output only, `with_errors = true` adds the error stream, `keeps_errors_apart = true` reads it apart through `read_errors_as_string()`; `time_limit = Duration(...)` stops the child past it, `run()` answering `null` and `was_stopped` true; each argument reaches the child whole and never starts a second command, `-key=value with spaces` as `-key="value with spaces"` on Windows, where a program file starts with no shell and `cmd.exe` text has `^` before each shell character (always the `cmd.exe` of the folder `GetSystemDirectoryW` names, never one lying in a folder); `run()` is `null` for what cannot be handed over as written: a NUL, a line end through `cmd.exe`, a `"` or `%` to a `.bat`/`.cmd`, through `cmd.exe` a variable name starting with a space or `^` or a `.bat` path with two `%`, a variable name empty or holding `=` (on Linux and macOS any name but letters, digits and `_`), a `working_directory` that does not exist; `working_directory` and `environment_variables["NAME"] = "value"` set for the child alone, the variables as its environment), `Program()` (`exit(code)`, `sleep(duration)`,
`environment(name): String?`, `executable_path(): String?`, `working_directory(): String?`). The library halts only on the program's own mistakes where the answer has no `null` or `false` to give (writing outside a buffer, an index outside a list); a call that answers `T?` or `Boolean` answers `null` or `false` for a position, count or port no data could hold (`read_string_at`, `read_buffer_at`, `random_buffer(-1)`, `connect(address, 70000)`), so a number read from outside never stops the program; what the outside world does is an answer (`T?` or `Boolean`): a file, a folder, a lock, a process, a line of input that is not UTF-8, the system refusing a call, random bytes not given (`Cryptography.SecureRandom().random_buffer(count): Buffer?`), the machine's zone (`zones.system(): TimeZone?`), and the program decides with `fallback` or `crash`. `Console` is a singleton: `Console()` is the same instance everywhere, bound once
as `var console = Console()`.
`print`, `error` and `debug` write their line out at once, so a log redirected to a file shows every line as it
happens; `write` waits for the next line end, the next `read_line()` or the exit. There is no `flush()`: lines from
two threads never split each other, and everything is out before an exit, a crash report or a read. A line ends
with `\n` alone on every system, Windows' console and redirected output included (no `\r\n`); `read_line()` takes either.
An address is an `IpAddress` (IPv4 or IPv6 only, the port a number beside it): `var read: IpAddress = "::1"` (a literal address is read while compiling)
reads one from text or resolves a host name (`var read: IpAddress? = "example.com"`, its first address, IPv4 first, keeping
the name for HTTP's `host`; `null` when neither), `"example.com".resolve_ip_addresses(): List<IpAddress>` gives every
address (IPv4 first), its text (`String(from:)`) is written as RFC 5952 does, `==` compares; no constructor and no network call
takes text, so a program writes the literal (`var read: IpAddress = "127.0.0.1"`) or narrows a read `IpAddress?` and passes the `IpAddress`.
Text has no `to_integer()` or `to_float()`, and there is no `to_ip_address()`: each is a cast constructor,
`var count: Integer? = text`, `var address: IpAddress? = text`. `split("")` splits text into characters, and
`runes` answers them as a `List<Rune>`; `last_index_of(text)` is the last start, an `Integer?`. `snake_case`,
`camel_case` and `pascal_case` respell a text's words (`"total_count".camel_case` is `totalCount`, `.pascal_case`
`TotalCount`, `"TotalCount".snake_case` `total_count`); words end at `_`, `-`, `.` and spaces (dropped, so `"_kit"`
is `kit`), before a capital after a small letter or digit, and before the last capital of a run a small letter follows
(`"HTTPHelper"` is `http_helper`, `httpHelper`, `HttpHelper`); a digit never starts a word (`vector_2d` is `Vector2d`).
Reflection has no casing of its own: `attribute.name` is the name as written, and `attribute.name.camel_case` in a
walk is worked out while compiling.
TCP is `Tcp.Server()` (`listen_locally(port)`, `listen_everywhere(port)`, `listen_at(address, port)`,
`accept(): Tcp.Connection?`) and `Tcp.Client()` (`connect(address, port)`, `connect_locally(port)`); a client and a `Tcp.Connection` talk alike: lines
(`read_line(): String?`, `write_line(text)`), text (`read_as_string(): String?`, `null` for bytes that are not UTF-8, waiting only for the rest of a character the network cut at the end; `write_string(text)`) or bytes as a
`Buffer` (`read_as_buffer(): Buffer?`, a fresh buffer of what arrived, `write_buffer(buffer)`). Every read waits:
there is no `_now` read. A peer that hung up is not an error: `closed` turns `true`, reads answer `null` and
writes send nothing. `read_line()` ends the connection and answers `null` past 64 MiB without a line end. On a connection a stranger opened, set `connection.idle_limit = Duration(5, 'seconds')` (`null`, the
default, waits for ever): a read then answers `null` and closes when nothing comes for that long or a line drips in, a write
when nothing is taken; `Tcp.Client`, `Tls.Connection` and `Http.Client` have the same `idle_limit` (for `Http.Client`, `send` answers `null` when the server is silent that long or the whole answer takes longer than the limit and a millisecond a byte). `remote_address: IpAddress` and `remote_port` name the peer (they stay after a close; a client that
never connected halts on them). TLS is the same shape through the system's own TLS (Schannel on Windows, 1.3
where the system has it): `Tls.Server()` takes a `certificate: Tls.Certificate` before it listens and
`accept(): Tls.Connection?` answers each client as it connects and shakes hands on that connection's first read or
write (a failed one closes only that connection); `Tls.Client()` has `connect(address, port)` (checking the
certificate against the name the `IpAddress` was read from, or the address itself), `connect_locally(port)` (checks
`localhost`), `trust(certificate)` for a self-signed one (exactly that certificate; an authority given there vouches for nothing it signed), and `refusal: String`, why the last connect answered
`false`; then both talk exactly as TCP does. A certificate is `Tls.Certificate()` then
`make_self_signed("localhost"): Boolean`, or read from PEM, `var read: Tls.Certificate? = text` (certificates and a
PKCS#8 `PRIVATE KEY`); its text (`String(from:)`) is the certificate alone. On Windows its key is in the running
user's own store, or with nobody signed in (ssh, a service) in the machine's store readable by that user and the
administrators; a key a killed program left goes at the next certificate. A handshake needs both ends at once, so one
program serving itself starts both from a frame loop.
**Bytes are a `Buffer`**, never a `List<Byte>`: the type is a compile error written or made (a literal of `Byte`
items, except `var bytes = [a, b]`, which is rewritten to `Buffer()` and appends, a call answering one such as `map_<plural>` over a `Byte` attribute or `keys()` of a `Dictionary<Byte, ...>`,
a generic class of yours bound to `Byte` that keeps a list of it), and a list has no byte functions (calling one is a compile
error naming `Buffer`). A `Buffer` is still a run of bytes (`filled_bytes` for its size and `reserved_bytes` for its room; `is_empty`, `buffer[index]`, `append(byte)`, `truncate(count)`,
`clear()`, `copy()`; it has no `each` or other list templates, so walk it with a `while` and an index) and adds:
made with `Buffer()` (how much room it keeps is the compiler's; memory a foreign function writes into is a room
declared with it, never a `Buffer` sized by hand, see [foreign_libraries.md](../../documentation/foreign_libraries.md#rooms)),
a byte order named in every number of two bytes or more (`_little_endian` or `_big_endian` after the number, like
`read_integer_big_endian_at(position)`; `byte` and `tiny` have none),
no reading or writing position: every read is `read_<number>_at(position): <number>?` and a walk keeps its own `var at = 0`; `slice(start)` is the bytes from `start` on, `null` for a start outside them (`fallback rest.class == Buffer` first), so a value inside a message reads from where it starts
(`tiny`, `short`, `unsigned_short`, `integer`, `unsigned_integer`, `long`,
`unsigned_long`, `float`, `double`, each with its order; one byte is `buffer[position]`), `append_<number>(value)`,
`write_<number>_at(position, value)` (halts outside), `read_buffer_at(position, count): Buffer?`,
`append_buffer(other, start, count)`, `write_buffer_at(position, other, start, count)` (halts outside; overlapping runs
of one buffer are safe), `append_string(text)` (its UTF-8 bytes), `read_string_at(position, count): String?` and
`read_as_string(): String?`; `a == b` compares bytes, and a `Buffer` attribute becomes bytes
by value (its count, then its bytes). Prove `_at` reads
instead of narrowing each: `crash body + 13 <= bytes.count` proves every read inside those 13 bytes, a loop `while position + 15 <
bytes.count` stepping `position = position + 16` reads each record with no test, and `crash height * stride <=
pixels.count` proves `pixels[row * stride + column]` inside `while row < height` and `while column < stride`.
Memory a C library hands out (a mapped GPU buffer) is a `Buffer` over it, cast from a `DynamicLibrary.CMemory`
(see Bindings below); otherwise a program never reads or writes bytes at an address: a `File`,
a `Tcp.Connection` and a value's bytes are a `Buffer`.
**Bytes that may be text are one holder with two reads**: `read_as_string(): String?` (`null` when not UTF-8) and
`read_as_buffer()`, on a `File`, a `Tcp.Connection`, a `WebSocket.Message`, a datagram, an HTTP body and a `Process`'s
output, so nothing that carries bytes forces them through a `String`.
`Udp.Server()` opens on a known port with `open_locally(port)`, `open_everywhere(port)`, or `open_at(address, port)`, and `Udp.Client()` on a port the system picks with `open()`; both send one `Buffer` datagram per `send_to(address, port, buffer)` and receive one `Udp.Datagram?` per `receive()` (`read_as_string()`, `read_as_buffer()`, `sender_address: IpAddress`, `sender_port`); `Http.Server` (`next_request(): Http.Request?`, `respond(request, response)`) and `Http.Client` (`send(address, port, request): Http.Response?`, whose `host` line carries the port unless it is 80, or is the `host` the request set) speak HTTP/1.1 and keep connections alive on their own; a message whose method, path, header name or value could not stand in its line (a line end, a control character, a space in the path) is never sent (`send` answers `null`, `respond` `false`, `WebSocket.Client.connect` `false`), so outside text needs no cleaning before `set_header`; a slow or silent client holds up nobody (`next_request` answers the first request that is whole; a connection silent for `idle_limit` is closed), and overlong lines (414), headers (431) or bodies and ambiguous lengths (400) are refused by the server itself, so a program adds no limits of its own; a body is bytes, `read_body_as_string(): String?`, `read_body_as_buffer()`, `write_body_string(text)`, `write_body_buffer(buffer)`.
`Window(title, width, height)` opens a hidden desktop window (user32 on Windows, Wayland with xdg-shell on Linux): `show()`, `minimize()`, `resize(w, h)`, `close()`, `title` (settable), get-only `width`, `height`, `scale`, `is_open`, `native_window`/`native_instance` (Windows: HWND/HINSTANCE) or `native_display`/`native_surface` (Linux: `wl_display*`/`wl_surface*`) for a Vulkan surface; on Linux sizes are in the desktop's pixels and `scale_changed` keeps them, `scan_code` is the Linux key code, and key repeat is done by the library; `events()` never waits and `wait_for_events()` waits, both answering `List<Window.Event>` whose `kind` is `'resized'`, `'scale_changed'`, `'close_asked'` (the window stays until `close()`), `'focus_gained'`/`'focus_lost'`, `'pointer_moved'`, `'pointer_pressed'`/`'pointer_released'` (`button`, `x`, `y`), `'wheel_turned'` (`delta_x`, `delta_y` in notches), `'key_pressed'`/`'key_released'` (`key: Window.Key` such as `'letter_a'`, `'digit_1'`, `'escape'`, plus `scan_code`, `is_repeat`), `'text_typed'` (`text`) or `'pointer_moved_by'` (raw `delta_x`, `delta_y` while `lock_pointer()` holds the pointer).
WebSocket (RFC 6455, `ws`) is a folder's class: a server is `var sockets = WebSocket.Server(http)` over the program's own
`Http.Server`; in the program's HTTP loop, `if sockets.asks_to_upgrade(request)` then
`sockets.accept(request): WebSocket.Connection?` (`null` after it refused a malformed upgrade itself), and every other
request is answered with `http.respond`. A client is `WebSocket.Client()` with `connect(address, port, request): Boolean`.
Both sides have `send_string(text)`, `send_buffer(buffer)`, `send_ping(buffer)` and `receive(): WebSocket.Message?`,
whose `is_text`, `read_as_string(): String?` and `read_as_buffer()` read it. Pings are answered by itself and the latest pong is `last_pong`. `null` from `receive()`
means the connection ended: `close_code` says how (`1000` a normal close, `1002` a broken frame, `1006` no close at
all), so a protocol violation is never silent. `close()` sends the close and `receive()` keeps answering until the
peer's close arrives.
Hashes and secrets are under `Cryptography`: `Cryptography.Sha256()` (`hash(bytes)`, `hmac(key, message)`),
`Cryptography.SecureRandom()` (`random_buffer(count): Buffer?`) and `Cryptography.Argon2()` (`hash(password): String?`,
`verify(password, stored): Boolean?`, `derive(...)`); a bare `Sha256()` is written with its namespace (`fixed:`). An
Argon2 call is a wait like a sleep: it runs on the pool while other work (connections, frames) goes on.
A program never says what runs at once: call the function itself. The compiler runs independent calls in a row at once (only `var name = attribute.function(numbers)` declarations
whose functions only compute a number; blocking IO runs on the pool's helper threads),
an `each_<member>()` walk in bands when it proves each pass
touches only its own element and what it made, and a `while index < list.count` loop that takes `list[index]`
first and steps `index` last in bands when each pass writes only its item, what the item alone reaches, what it
made and its own slot (checked held once when it runs); a pass that adds to or takes from the walked list runs as written, new items included; `list.each(f)`, `list.map(f)`, their `_with_index` forms and
the same on a `Range` (`(0..count - 1).each(f)`) run in bands by that rule when `f` is named at the call (not a `var`
holding a function), and `map` still answers in order (each of these walks, `each_<member>()` too, is known by its loop, so a `List` or `Range` reopening that writes
the same loop under its own name bands too); a pass may take `fallback`s and call a singleton's
function that answers nothing with at most two numbers, enums or texts written in the source (a band writes those
calls down and they run after the loop, in the list's order, so a pass that also reads such a singleton runs in
order); a `while` pass may also write attributes of the
object that holds the loop when it writes each before reading it (each band works on a copy, and the band with the
last position writes them back; one a pass may skip must be read only by the passes); a pass may read the other
items when no pass changes one, read a singleton it names (bands run only when that singleton is already made as
the loop starts), call a singleton that remembers answers by key in a list or dictionary only it uses (under its
lock), read files, and append to a list its function made and never hands on, or a list parameter it only appends to (each chunk gathers
its own, joined in order after the loop); a short list whose items hide their work from the compiler (an inner loop to `parts.count`)
runs its first item alone and measures it, so a few heavy items run in bands too, in a loop, an `each(f)` or an `each_<member>()`; a light pass
that touches only its item runs in as many bands as its items pay for, so a hundred particles run in order and a million on every processor; bands take small chunks of the list in turn, so uneven
passes balance across the threads; what it runs at once prints what running in order prints, and the first crash stops
the program; threads that wait for each other forever (a singleton's lock held while its holder waits for work whose
thread wants that lock) stop it too, with a report naming the lock; singletons whose locks cross (each calls the other
while it holds its own, from two threads) get one lock, so they never lock up. A loop in a singleton's function that holds its lock runs its bands under that lock when its passes
only read the singleton; it runs in order when a pass would take a lock that may be held while the loop runs (a
function holding it reaches the loop; reading a singleton's changing attribute from another class takes it), or changes that singleton, so it never hangs; a lock no holder of which
reaches the loop, such as the one a failing `fallback` reports under, keeps the bands.
Counts are atomic only in code a band or other work runs; the code around the bands counts plainly.
There is no lock, atomic or thread-local class to name: keep per-thread data in locals and shared data
in singletons, written plainly: the compiler gives each singleton the cheapest safe form for how threads use it
(no lock, atomics, calls made in order after a loop, a lock), and `--optimization-report` names it. There is no
`async`/`await`: a function
that reads, sleeps or waits is an ordinary function, and the compiler suspends it there when something else can
run ([concurrency.md](https://github.com/mortaro/spite/blob/master/documentation/concurrency.md)), wherever the
wait is written (an `and`, a function value, a constructor), keeping the written order: in `count + bump()`,
`count` is read before `bump()` waits.
`$system_type.functions["update_each"].is_resumable` is decided while compiling (and `phase.is_resumable` for each
function a walk visits): `true` when the function can reach a wait. A system never says that it does IO. A wait in a frame does not hold the frame: in everything a `while` that sleeps on a
`Program` reaches (itself or through its own class's functions), the nearest call around a wait that answers nothing
(`report.fetch()`, `socket.listen()`, `client.connect_to(port)`, any receiver, a singleton included, any
arguments) is started by the compiler as a state machine of its own. It waits where the wait is written, goes on
with the answer, and finishes in a later frame. A wait with no such call around it
(`var answer = server.ask(question)` in the loop, a library call, an answer nobody reads) makes the rest of its
block, up to the frame's sleep, the piece.
There is no limit on how many from one call site are unfinished at once (the room grows and is let go as they
finish), and all of them finish before the program ends. What follows a call, in its function and in every
function that calls it on any object, always sees what the call changed (`save()` then `load()`, `store.begin(job)`
then `job.loans.count`): the rest of the frame's block goes into a later frame with it. Only the body of the frame loop itself
polls (`while report.text.is_empty { … }`, or a flag set for the call on the next line): there only a line that mentions an
object the call was handed goes with it. When a line after the wait writes what an `if` or `fallback` on the way to it asks (`started = true` under `if not started`, `is_loaded = true` under `fallback not is_loaded`),
the frame waits for the call, so it starts once; a flag set before the wait doesn't hold the frame, and the frame loop's own condition counts only when a line of the loop's own body changes it (`while rounds < 3` with `rounds = rounds + 1` after the wait is three passes and three calls). A piece waits in place, and the frame with it, when
that rest can't move (it returns, or sets a name declared before the wait), when it would let a non-counted loop
spin, or when a value read before a wait is written back; `--optimization-report` lists each under "Waits that hold
the frame", naming both functions. Write the IO plainly where it is used.
`update.arguments[1].is_mutated` (with `var update = $system_type.functions["last_each"]` narrowed by `crash update`)
is decided while compiling the same way: `true` when the function, or anything it calls, changes what its argument
number 1 (from 0) is given or anything reached through it (handing it to `each(f)` or another function value
counts only when `f` writes that parameter; storing it, as in `kept.append(row.counter)`, is not a change, but a
write through what holds it later in the same function is); an engine writes `crash not update.arguments[1].is_mutated`
to make a system that breaks its rule a compile error
([metaprogramming.md](https://github.com/mortaro/spite/blob/master/documentation/metaprogramming.md#asking-a-question-while-compiling)).
`Json` is one class holding `value`, a union of `Double`, `String`, `Boolean`, `List<Json>` and
`Dictionary<String, Json>` (`null` for JSON null); there are no serializer classes and no `to_json()`. Any value
converts to one and back: `var json: Json = order` (the compiler writes `Json(from: X)` from the public attributes in
declaration order, a list as an array, an enum as its name, every number as a `Double`, a union as the member it
holds) and `var read: Order? = json` (made without arguments, each public attribute filled from the key with its name
or its camelCase or PascalCase spelling, `buyPrice` into `buy_price`, so never rename attributes to match foreign
JSON; an attribute whose class writes a setter for it is filled through that setter, in the order the attributes are declared, so write the setter to keep a wrong value from outside within limits, never to crash on it; one whose key is missing keeps its default with no setter run; unknown keys skipped, missing ones keep their defaults, one that does not convert makes the whole read `null`, as
does a `Json` holding no object; a class made with arguments, or whose first cast constructor takes a number, `Boolean`, text, list or
dictionary, is read through its first cast constructor instead: `func Version(from: String)` reads a JSON text). `json.text` writes JSON text (`json.pretty_text` spread over lines) and `var json: Json? = text` reads it (`Json(from: String)`; `Json()` is empty and a text is held by writing `json.value = text`),
`null` on text that is not one whole value (`{} x`, a missing brace, `1e999`, nesting deeper than 1,000): `crash` it when bad text is a bug, `fallback` for text from outside. Lookups chain
like JavaScript: `json["player"]["name"]` and `json[0]` answer a `Json`, never a `Json?`, whose `value` is `null` for a
missing key, an index out of range or a lookup on the wrong kind, so narrow once at the end
(`if json["player"]["name"].value.class == String`). `Boolean`, the numbers, `String`, `List<T>` and `Dictionary<String, T>`
convert from a `Json` answering their `?`, so `var alive: Boolean? = json["player"]["alive"]` needs no `.value`
(each class's own cast constructor decides: a number takes a text through its cast constructor from `String`, `"12"` is `12` and
`"abc"` null; a `String` takes a number as its text, `3` is `"3"`; a `Boolean` only `true`/`false`; whole numbers take
only a whole value; a list or dictionary converts each element). A class with special needs
writes `func Temperature(from: Json): Temperature?` in its own class, and `func Json(from: Circle): Json?` in the
program's reopen of `Json` (`spite/json/json.spite` beside the program, since `Json` is a library folder,
`load "../spite"`), used wherever a `Circle` is written. A `Float` or `Double`, and whatever holds one (a list, a dictionary, a class with a
decimal attribute), converts to `Json?`: `null` when a decimal is infinity or not-a-number, so write
`var json: Json? = order` and narrow it; a value holding no decimal converts to a plain `Json`. `json.value = speed` stores `null`
for such a number ([json.md](https://github.com/mortaro/spite/blob/master/standard_library/documentation/json.md#make-one)).
**Between Spite programs, and for files a Spite program reads back, use bytes instead**: `var bytes: Buffer = order`
and `var read: Order? = bytes`, `null` on bytes that are not exactly one `Order`; many values are one
value, a `List<T>` or a class holding them;
a quarter of JSON's size and much faster, with no keys, so both ends must be built from the same
classes. An enum crosses as its number (its `=` number, else its place from 0; 1 byte when every number is 0 to 255,
2 when 0 to 65 535, else 4 signed; a number no value has fails the read), so a numbered enum's bytes survive values
added or reordered; a `Class` crosses as its `.fingerprint` (8 bytes) and is read back as the class among
`Class.instances` with that fingerprint (the program's own classes; any other fingerprint fails the read), so
`buff: Class`, a `List<Class>` of worn parts and a bare `Class` (`var read: Class? = bytes`) cross between builds and releases; a value held through a `type` of
attributes crosses as the attributes the `type` asks for, in its order, and reads back as the `type`'s own object
(`.class` is the `type`); a `type` asking for a function is refused, and JSON refuses any `type`. An attribute
holding another object crosses as a copy of it: naming an object the other end has is the program's (a number it
gives the object). A class whose constructor takes arguments is read from bytes when the constructor only stores each
parameter (numbers, text, enum values) in a public attribute of its own, one line each in parameter order, with no
setter of the class's own (`Vector3<Float>` in a list, `Color`): it is made through that constructor with the values
read; any other such class is refused ([json.md](https://github.com/mortaro/spite/blob/master/documentation/json.md#values-that-cross-between-programs)).
A socket's or a file's bytes are a `Buffer` already, read the same way; single numbers at positions are the `Buffer`'s
own reads. Splitting a stream into messages is the protocol's job, and so is checking that both ends' classes match: send
`Message.attributes_fingerprint` first and compare. It is a `Long` known while compiling that changes when a public attribute is
added, removed, renamed, moved or gets another type, or when a class, enum, union or `type` inside does, at any depth; not for
functions, defaults, private attributes, a rename of the class itself, another build, system or compiler version; also readable
from a `Class` held in a value ([reflection.md](https://github.com/mortaro/spite/blob/master/documentation/reflection.md#a-second-number-changes-with-the-attributes)). Attributes
named `_...` and singletons are left out of both. A function value anywhere in what they convert,
a `type` for JSON and a `type` asking for a function for bytes, and a union for reading either or for bytes, is a
compile error at the attribute, once for each, naming the line that converts (`owner.spite:7: 'Owner.pet' is the union Pet, ...`):
make it private (`_pet`), which leaves it out, or convert a class without it. An attribute of the library or of a loaded package is
told at your converting line instead. `Json.Value` as an attribute is refused too: type it `Json`; and a `Json` attribute of a class
that crosses as bytes: hold its `text`.
Measure with `clock.elapsed()` (`var clock = Clock()` beside the attributes, a singleton), the monotonic clock: a `Duration`; subtract two readings (`clock.elapsed() - started`). Every wait is a `Duration` too: `var frame_time = Duration(16, 'milliseconds')`, then `program.sleep(frame_time)`.
To time one function, `var benchmark = Benchmark(work)` calls `work` (no arguments, passed by name) once between two
readings: `benchmark.answer` is what it answered (a `Benchmark<Nothing>` for one that answers nothing) and
`benchmark.duration` a `Duration` (`benchmark.duration.total('microseconds')`). There is no `clock.benchmark(...)`.
Time is stored as an `Instant` and nothing else: `clock.now()`, or `Instant(since_1970)` with
`var since_1970 = Duration(1710054000, 'seconds')`.
`Duration(90, 'minutes')` is exact time (no days: `Duration(1, 'days')` is an error); `Period(1, 'months')` is
calendar time, added to a `Date` or a `DateTime` and never to an `Instant`, and never compared with `<`;
`Date(year, month, day)` is a calendar date, `Time(hour, minute, second, nanosecond)` a clock reading and
`DateTime(date, time)` both, none of them an instant. A zone only shows or
reads a local reading: `var zones = TimeZones()`, `zones.find("America/New_York"): TimeZone?`, `zones.utc`,
`zones.fixed_offset(duration)` (`TimeZone(identifier, offset)` makes only fixed offsets), then `instant.to_date_time_in(zone)`, `instant.to_string_in(zone)` and
`local.to_instant_in(zone, 'compatible')` (or `'earlier'`/`'later'`, always written); `zone.identifier` is its
IANA identifier. Text reads ISO 8601 through each type's cast constructor (`var read: Instant? = "2024-03-10T07:00:00Z"`,
`Date?`, `Duration?`, ...) and its text, `String(from:)`, writes it. `Date(2023, 2, 29)` halts, so read outside text
with `var read: Date? = text`, which answers `null`, as a leap second and a bracketed zone that disagrees with the offset
do ([time.md](https://github.com/mortaro/spite/blob/master/standard_library/documentation/time.md)).
`DynamicLibrary()` is a plain class: `load_file(path)` opens a native library and answers whether it opened (`LoadLibrary`/`dlopen`), `file_name` and `handle` say what is open, `drop()` closes it, and `exports()` is a `List<DynamicLibrary.Export>` (`name`, `address`) read from the file's export table on first read (on Linux the shared object's defined symbols, empty for the system calls `Linux.Kernel` holds; one that needs `libc.so.6` is opened through the system's own dynamic linker, its calls running at once on every thread and free to call back into Spite), searched with `exports.find_by_name(...)`. A wrapper's constructor loads the file and writes each function it calls into `declarations`, a `Dictionary<String, DynamicLibrary.FunctionDeclaration>`: `c_runtime.declarations["length_of"] = DynamicLibrary.FunctionDeclaration("strlen", [DynamicLibrary.Argument("text", DynamicLibrary.CString)], DynamicLibrary.CSize)`, the key the Spite name, then the C name or an `Export`, C's arguments in order (`DynamicLibrary.Argument(name, class)`) and its answer. An entry is a description, never callable: `var call = DynamicLibrary.Call(c_runtime.declarations["length_of"])`, `call.arguments["text"] = text` (cast to the declared class when filled, taken as for a `Call`), `return call.call()`. The compiler follows the declarations written into `declarations` while compiling, types `call.arguments` by them and makes each call one direct call through the address looked up at that call's first run (a missing function halts there, naming it and the file); one name written with two declarations is a compile error, and an entry written only on some paths (in an `if`, a loop, or outside the constructor) is read into a variable and guarded before `DynamicLibrary.Call` takes it. A declaration naming an `Export` (from `exports`, or `DynamicLibrary.Export(name, address)` for an address C hands out) calls through that address. C's types are the C classes, each made by a cast with no `null` path and cast back: `CString`, `CWideString` (Windows), `CBool` (4 bytes), `CInt`, `CLong` (32 bits on Windows, 64 on Linux), `CSize`, `CPointer`, back into `String`, `Boolean`, `Integer`, `Long`; a plain number, `String`, `Buffer`, a list of numbers or a number-only `type` (by address, `null` as `NULL`; by value as `DynamicLibrary.CValue<T>`, in a register when 1, 2, 4 or 8 bytes, else through a copy's address, and an answer declared `CValue<T>` is a new `T`) still crosses as before; a `type` passed by address may also hold another `type` inline, a `T?` as a pointer to it, `String` (`char*`), `CWideString` (`wchar_t*`), `Buffer`, a list of numbers or a number C class, laid out by C's alignment, with C's writes coming back into its numbers and the structs it reaches (`Buffer(from: wide)` gives a `CWideString`'s UTF-16 bytes); a C enum is a Spite enum with every value numbered, an unlisted answer halting at the call. Memory C writes into is a room, `DynamicLibrary.CBuffer(size)` (set `count` to what C wrote, then cast into `Buffer` or `String`) or `DynamicLibrary.CWideBuffer(size)` (Windows), with the retry for a short room written in Spite. `c_runtime.strlen(...)` by its C name is a compile error whose words write the declaration. The standard library declares its system calls in public singletons, one per library, in each system's folder: `Windows.Kernel32`, `Windows.Ucrt`, `Windows.Ws2`, `Windows.Bcrypt`, `Windows.Icu`, `Windows.Secur32`, `Windows.Crypt32`, `Windows.Ncrypt`, `Linux.Kernel`, `Linux.Ssl` and `Linux.Crypto`, each with Spite-named functions (`Windows.Kernel32().move_file(from, to, 0)`); every library class reaches the system through them, and a program naming `Windows.` builds only for Windows. In an optimised build a call whose file every Windows has (`kernel32.dll`, `user32.dll`, `bcrypt.dll`, `ws2_32.dll`, `ucrtbase.dll`, ...) is bound in the import table, with no lookup at run time; `icu.dll` and your own libraries stay lazy. The standard library's
`windows/`, `linux/` and `mac/` folders reopen the classes each system changes ([foreign_libraries.md](https://github.com/mortaro/spite/blob/master/documentation/foreign_libraries.md#each-operating-system-reopens-what-it-changes)).
C calls back into Spite without any C written: a function value given as a foreign call's argument is a C function
pointer for that call only (`call.arguments["compare"] = ascending` for a `qsort` declared with a `Function<Long, Long, Integer>` argument); a function C keeps or calls from its
own thread is handed over as `var handler = ForeignCallback(owner.function, 'context_last')` (or `'context_first'`),
passing `handler.address` as the pointer and `handler.context` as C's user data, or `'no_context'` for a function
of a singleton when C gives none (a window procedure; the singleton tells objects apart by the handle C passes). A
callback takes and returns only numbers, `Boolean` (a 32-bit `BOOL`) and addresses as a `Long`; a callback cannot take text
yet, so text C passes arrives as its address, a `Long`, kept or handed back to C (a `String` parameter is a compile error). Keep the `ForeignCallback` in an attribute of the object that owns the C
registration and unregister in its `drop()`: C may call only while it is kept, and a call after the drop halts
naming the function. A callback made from the object's own function (`ForeignCallback(report, 'context_last')`) and kept only in its own attributes, read only for `.address` and `.context`, does not keep that object alive, so the object, its `drop()` included, is freed like any other; handed anywhere else it keeps its owner alive. `copy()` or `deep_copy()` of an object holding a `ForeignCallback` (own attributes, a type argument such as `List<ForeignCallback>`; for `deep_copy()` also any class it reaches) is a compile error naming the class and attribute ("a copy of Listener would share the C registration in '_ticking': ..."): make another object instead. A handed-over function of an ordinary object
may reach only its own value attributes, its locals and singletons. A COM-style table of functions is filled on the C side: hand the library each `'no_context'` `ForeignCallback`'s
`address` (a declared `set_voice_started`, its argument filled with `started.address`). Memory C hands out (such as a mapped Vulkan buffer) is a `DynamicLibrary.CMemory` carrying its size: `DynamicLibrary.CMemory(size)` passed where C writes the address (`void**`), or a `CPointer` answer cast into one with its `size` set; `var bytes: Buffer? = memory` casts it into a `Buffer` over C's memory (`null` for a null pointer), read and written in place, never freed or grown, a write past its size halting. There are no headers: a C constant is a numbered enum or the number, and a C struct is a `type`. A
struct's size is `PointPair.size`, a `Long`, only on a number-only `type`, whose layout and padding you declare in
C's order; nothing checks it against C. A `Buffer` crosses by address too.
Game maths ([its pages](https://github.com/mortaro/spite/blob/master/standard_library/documentation/README.md)): `Vector2`, `Vector3`, `Vector4` are generic over a number class taken from their
parts, `Vector3(1.0, 2.0, 3.0)` a `Vector3<Float>` and `Vector2(5, 1)` a `Vector2<Integer>` (never `Vector3i`), written
`Vector3<Float>` where a type is named; every member answers the vector's own class (whole numbers truncate).
Read as `x`, `y`, `z`, `w`, with `+ - * /` part by part, `scaled(factor)`,
`dot`, `cross`, `length`, `length_squared`, `normalized()`, `distance_to`, `distance_squared_to`, `linear_interpolate(target, amount)`. `Matrix4<Float>()` and
`Quaternion<Float>()` (or `<Double>`, never a whole-number class; always written, nothing infers it) are the identity and are set in place: `matrix.set_transform(translation, rotation, scale)` (the one-value setters are assignments: `matrix.translation =
offset`, `matrix.scale = factor`, `matrix.rotation = rotation`),
`set_perspective(field_of_view, aspect, near, far)` (Vulkan: y down, depth 0 to 1), `set_look_at`,
`rotation.set_axis_angle(axis, angle)`, `set_euler(angles, 'xyz')`; `a * b` applies `b` first;
`reset_to_identity()`, `set_orthographic(...)`, `matrix.transform_point(point)`, `transform_direction(direction)`,
`project_point(point)`, `translation_part()`, `scale_part()`, `rotation_part()`, `normal_matrix()` (a `Matrix3`),
`rotation.rotate(vector)`, `inverse()` a `Matrix4?`. `Matrix3<Float>()` has `reset_to_identity()`,
`set_rotation(quaternion)`, `a * b`, `transform(vector)`, `transposed()`, `determinant` and `inverse()` (a `Matrix3?`). Matrices are column-major,
parts `column_0_row_0` to `column_3_row_3`, and `matrix.set_at(column, row, value)` sets one (outside 0 to 3 halts). Each answer is a new object, so one step per line:
`var moved = velocity.scaled(delta)` then `position = position + moved`. Culling and picking: `AxisAlignedBox(lowest,
highest)` (also `AxisAlignedBox.Empty()` to grow with `including`, `var around: AxisAlignedBox? = points` from a
list, `expanded(margin)`, `closest_point(point)`), `Plane()` with `set_point_normal`, `Frustum()` set with
`frustum.from_view_projection = matrix` then `intersects_box`/`intersects_sphere`, and `Ray(origin, direction)` whose
`hit_plane` and `hit_triangle` answer a `Float?` distance, `null` for a miss, and `hit_box(box)` and
`hit_sphere(center, radius)` a `RayHit?` with `along` and the outward `normal` (`hit_box` hits along a face a ray
runs on, a floor it starts on included). Vectors: `Vector2.cross` (a number), `perpendicular()`, `rotated(angle)`
(radians, a number), `Vector3.largest_component`, `smallest_component`, `vector[index]`, and
`point.closest_point_on_segment(start, end)` on both; planes, boxes, rays and frustums take `Float` only (a `Vector3<Double>`
is refused). Colours: `Color(0.2, 0.5, 0.9, 1.0)` holds `red`, `green`, `blue`, `alpha` from 0 to 1, its one
constructor (all four always: `Color(r, g, b)` is an error); text becomes one only through a cast constructor, `var read: Color? = text`, a `Color?` (a literal needs no narrowing, `var read: Color = "#ff6347"`) (also `rgb()`, `rgba()`, `hsl()`,
`hsla()` and CSS names; `null` for text naming none, so `crash` it), written with `to_hexadecimal_string()`, `to_rgb_string()`, `to_hsl_string()` (each clamps every channel, alpha too, to 0 to 1), converted with
`to_linear()` and `to_standard_rgb()`; `luminance` (of the channels as they are, so a linear colour's),
`scaled(factor)` (red, green, blue; alpha kept) and `a * b` channel by channel. Animation and shading: `CubicBezier(start, first_handle, second_handle, end)`
with `y_at_x(x)`, `var easing = Easing()` then `easing.in_out_cubic(amount)` and the rest, `Noise(seed)` (an `UnsignedInteger` seed) with
`gradient_2d(x, y)` and `interleaved_gradient`, `Random(seed)` for dice (xoshiro256\*\* seeded through SplitMix64,
the same sequence for a `Long` seed on every machine and library version; `Random(null)` or `Random.Unpredictable()`
seeds from `Cryptography.SecureRandom`; not for secrets, which come from `Cryptography.SecureRandom`) with `seed` (writing it restarts), `state()`
(a 32-byte `Buffer` to save and restore), `float()`, `float_between(low, high)` (`[low, high)`),
`integer_between(low, high)` (both ends, crashes when `low > high`), `chance(probability)`, `normal(mean,
deviation)`, `weighted_index(weights)`, `distinct_indices(count, total)`, `order(count)`, `child()`, `direction_2d()`,
`direction_3d()`, `point_in_circle(radius)`, `point_in_sphere(radius)` and `rotation()`; it answers positions and a list
is read with its own `[]` (`crates[dice.integer_between(0, last)]`, no `pick` on `List`), or
`random_list_item(items)` answers one item of any list, as the list's own item class (a `Crate?` for a
`List<Crate>`, `null` when empty); `Random.Bag<T>` with `items`,
`random`, `draw(): T?` and `left` draws each item once per refill, `value.to_half_precision()` / `bits.half_precision_to_float()`
for 16-bit floats. A number's raw bits are `Float.bits: UnsignedInteger` and `Double.bits: Long`, and back
`UnsignedInteger.bits_as_float` and `Long`'s or `UnsignedLong`'s `bits_as_double`, and the same width with the
other signedness is `bits_as_unsigned` on a signed number and `bits_as_signed` on an unsigned one (storing a
signed number in an unsigned type is a narrowing: refused unless proven, `null` in a `T?` for a negative one); they cost nothing (a C union), so use them rather than writing a value
into memory to read its bytes.
Every class here, the numbers and `List` included, is a Spite file in `common/spite/`, and a program's file of the
same name in the loaded `spite/` folder beside the program reopens it: `spite/list.spite` adds a member template (its items are `this[index]`; `dictionary.spite` one over a dictionary's values,
`member: AttributeDeclaration`, read on a `$value_type`), `spite/integer.spite` a function on every `Integer`.

A statement is one line: anything after it on the same line (after a `return` value, a call, or the `}` that
closes an `if`, `while` or `switch`) is a parse error (`'attribute' is left over after the end of the statement`),
never a second statement. `return` converts to the function's type, so a local declared only to be returned on
the next line (`var twice: Long = amount * 2` then `return twice`) is an error: write
`return amount * 2`. A local zeroing a number that may be null (`var place: Long = places[1]`, `return place`) stays, since zeroing is written only on its own line. A decimal into a whole number (or a `Double` into a `Float`) is never that case: it is written
on its own line into a `T?` (`var whole: Integer? = scaled.rounded`, `crash whole`, `return whole`), and a plain
`var whole: Integer = scaled.rounded` is the narrowing error `this value is a Float, which may not fit in an Integer`,
unless the value is a local a holding condition bounds on both sides (`var rounded = scaled.rounded`, then inside
`if rounded >= smallest and rounded <= largest { }` the plain `var whole: Integer = rounded` compiles).

## Bindings: a library from another language

Bind a mature library (compression, a database, a codec, physics, a graphics API) instead of rewriting it; rewrite
only what is small or what the program is about. Anything with a C ABI binds the same way: C as it is, C++ functions
under `extern "C"` (a method becomes a function taking the object's address), Rust `#[no_mangle] pub extern "C" fn`
in a `cdylib`, Zig `export fn` in a dynamic library, Go `//export` with `-buildmode=c-shared`.

- One class wraps the library and is the only code that touches its `DynamicLibrary`. Only Spite shapes leave it:
  full-word snake_case names, `T?` instead of a null handle or a "not found" code, an object that holds the handle and
  releases it in `drop()`, `String` for text.
- A C status or enum becomes a Spite enum the binding writes, with Spite names, each value mapped to its C number;
  the mapping is `if`s on the number ending in a bare `crash`, so a number it does not list halts at the boundary:

  ```gdscript
  func packing_of(code: Integer): Packing {
      if code == 0 {
          return 'packed'
      }
      if code == 1 {
          return 'output_too_small'
      }
      crash
  }
  ```

- What crosses: numbers, `Boolean`, enum values, text, lists of numbers and number-only `type`s (by address, or by
  value as a type describing the library says), a handle as a `Long`, a function as a `ForeignCallback`. What cannot:
  a class instance, exceptions and panics (catch them on the library's side and answer a status), generics (export
  one function per type), a union past its first member, varargs, function-like macros, and memory another runtime owns (give it back through
  the library's own function, in `drop()`).
  [foreign_libraries.md](https://github.com/mortaro/spite/blob/master/documentation/foreign_libraries.md#libraries-written-in-other-languages)

## Habits from other languages that Spite rejects

Almost every one of these is a compile error naming the Spite form (the middle column is the start of what the
compiler says), so it will not pass silently; but each costs a round trip, and this table is cheaper to read than
to rediscover. The rows marked *silent* compile, and do something you did not mean.

| Written elsewhere | The compiler says | Written in Spite |
|---|---|---|
| `days / 146097`, `x * 3.14159` inside a function | `the number 146097 does not say what it means: declare a private attribute that names it, like 'var _what_it_means = 146097', and write the name here` / `the number 3.14159 is Float.Pi() or Double.Pi()` | `var _days_in_400_years = 146097` beside the attributes, then `days / _days_in_400_years`; `Float.Pi()` (a whole number of three or more digits that is not a power of ten or two, or a decimal that is a preset constructor; a number compared inside a `crash` of a `test` or `test_...` function, `crash boxes.count == 1001`, stands as written, and so does a number that is a tag attribute's whole value, `width={146}` or `attack_speed={1.2}`, since the prop names it, while `width={146 * scale}` still needs a name; numbers in code the compiler writes itself, such as a `--hot-reload` build's live piece numbers, are never refused; a private attribute read only as one prop's whole value is inlined into the brace for you, `fixed:`; a decimal that is the preset constructor digit for digit in the class it is built as, `3.1415927` as a `Float`, is rewritten to `Float.Pi()` for you, `fixed:`) |
| `a && b`, `a \|\| b`, `!a` | fixed for you (`fixed: Spite writes 'and' as a word, and has no '&&'; wrote 'and'`) | `a and b`, `a or b`, `not a` |
| `a << 3`, `a >> 3`, `a & mask`, `a \| mask`, `a ^ mask`, `~a` | fixed for you (`fixed:`) when two plain operands make the whole value of a `var`, an assignment or a `return`; elsewhere `Spite has no '<<': bits are functions on the whole numbers` (each names its function) | `a.shifted_left(3)`, `a.shifted_right(3)`, `a.bits_and(mask)`, `a.bits_or(mask)`, `a.bits_exclusive_or(mask)`, `a.bits_inverted` |
| `x.sqrt()`, `x.sin()`, `x.atan2(y)`, `x.pow(y)`, `x.abs()`, `a.min(b)`, `x.ceil()`, `x.isnan()`, ... | renamed for you on a number (`fixed: Float has no function 'sqrt': Spite spells it 'square_root', since no name is abbreviated; renamed it`) | every name in full: `square_root`, `sine`, `cosine`, `tangent` (an angle's: `Radians(x).sine` for a `Float`), `arc_sine`, `arc_cosine`, `arc_tangent`, `power(y)`, `exponential`, `logarithm`, `logarithm_base_2`, `logarithm_base_10`, `absolute`, `minimum(b)`, `maximum(b)`, `ceiling`, `truncated`, `is_not_a_number`, `is_infinite`, `is_finite`; `floor`, `rounded` and `clamp(low, high)` keep their names |
| `Math.atan2(y, x)`, `atan2f(y, x)` | `'Math' is not a local, an attribute or a function of ...` | `y.arc_tangent_over(x)`: the angle of the point `(x, y)` |
| `Math.sqrt(x)`, `Math.PI` | `'Math' is not a local, an attribute or a function of ...` | `x.square_root`, `Float.Pi()` |
| `sqrt(x)`, `sqrtf(x)`, `pow(x, y)` | `this class has no function 'sqrt'` | `x.square_root`, `x.power(y)` |
| `M_PI`, `f32::consts::PI`, `FLT_MAX`, `INT_MAX`, `INFINITY`, `NAN` | `'M_PI' is not a local, an attribute or a function of ...` | `Float.Pi()` (`Double.Pi()` for the 64-bit one), `Float.Largest()`, `Integer.Largest()`, `Float.Infinity()`, `Float.NotANumber()` |
| `Float.pi`, `Float.pi()` | `the class Float answers only its presets, Pi(), Tau(), ..., and 'pi' is not one of them` | `Float.Pi()` |
| `Float.square_root` | `'Float.square_root' reads an attribute of a value on the class: ... so read 'square_root' of a Float, like 'value.square_root', ...` | `x.square_root` |
| `Float.Pi`, `angle.Pi` | fixed for you (`fixed:`); where it cannot be rewritten `'Float.Pi' is a preset of 'Float', so it is called: write 'Float.Pi()'` | `Float.Pi()` |
| `count++`, `count += 1` | fixed for you on a plain name or path (`fixed: Spite has no '++'; wrote 'count = count + 1'`); on anything else `Spite has no '+=': write 'count = count + value'` | `count = count + 1` |
| `condition ? a : b` | written as an `if` for you (`fixed:`) when `a` and `b` are plain values making the whole value of a `var`, an assignment or a `return`; elsewhere `'?' is left over after the end of the statement: a statement is one line` | an `if` with an `else`, or a function that returns one or the other |
| `int`, `Int`, `bool`, `Bool` | `unknown type 'Int'`; `'int' abbreviates 'int', which could mean 'integer' or 'internal'` | `Integer`, `Boolean`: no name is abbreviated, the language's own included |
| `x.to_int()`, `int(text)`, `Integer.parse(text)`, `Integer(text)` | `an Integer has no attribute or function 'to_int'` / `'Integer(text)' calls a conversion by name, and the compiler applies a conversion only where a value meets the class it makes` | `var number: Integer? = text`, then narrow it; `var wide: Float = count` for a number that fits |
| `LocalDate`, `PlainDate`, `NaiveDate` | `unknown type 'LocalDate'` | `Date`, `Time`, `DateTime`: a calendar reading with no zone |
| `let x = 1`, `const x = 1` | fixed for you (`fixed: Spite has no 'let'; wrote 'var'`) | `var value = 1`: every `var` has a default, and there is no `const` |
| `var total: Integer` | `a variable is given its value where it is declared, so write '=' and the value` (a local); for an attribute the constructor never gives a value, `the attribute 'total' has no default, so the constructor gives it its value, but the constructor never gives it one: ...` | `var total = 0`, or an attribute the constructor gives a value on every path |
| `new Monster()` | fixed for you (`fixed: there is no 'new' in Spite, ...; wrote 'Monster('`) | `Monster()` |
| `this.name`, `self.name`, `this.helper()` | fixed for you, unless a local or parameter has the name: then `a class reads its own attributes and calls its own functions by name: write 'name', not 'this.name'` | `name`, `helper()`; `this` only passes the object itself (`registry.append(this)`) |
| `import`, `require`, `load("folder")` | on a line of their own inside a function, fixed for you to `load "folder"`; elsewhere `there are no imports` | `load "folder"`, a keyword on its own line inside a function; `import "folder"` or `require "folder"` alone on a line inside a function is rewritten to it (`fixed:`) |
| `elif` | fixed for you after a `}` (`fixed: Spite has no 'elif'; wrote 'else if'`) | `else if` |
| `class Monster { }` | `there is no 'class' keyword: a file is a class` | nothing: the file *is* the class |
| `func greet(name: String = "world")` | `a parameter is declared 'name: Type', and found '='` | a second function, or an attribute holding the value |
| `func one() { return 1 }` | `'one' answers nothing, so 'return' takes no value` | `func one(): Integer { return 1 }` |
| `print(value)` | `this class has no function 'print'` | `var console = Console()` beside the attributes, then `console.print(value)` |
| `Console().print(value)`, `Build().program` | `'Console' is a singleton: bind it once beside the attributes` | `var console = Console()`, `var build = Build()`, then `console.print(value)`, `build.program` |
| `Report(text)` as a statement, to "do" something | `'Report(text)' makes a 'Report' and drops it` | a function (`report(text)`) on the class that needs it |
| `toString()`, `__str__`, `Display` | (nothing calls it) | `func String(from: Game.Monster): String` in the program's `spite/string.spite`, which `console.print`, text holes and `String` places apply |
| `console.log(object)`, `dbg!`, `__repr__`, `{:?}` | | `console.debug(value)`: library code over reflection; a class's text is its `String(from:)` |
| `"hello " + name` | `text written down is not joined with '+'` | `"hello {name}"`; two values still join with `+` |
| `label.text = "{clicks}"`, to turn a value into text | fixed for you where the place wants a text, and kept where it takes a `Path`, a union or a generic value (`fixed: '"{clicks}"' was a text of one value and nothing else; assigned the value directly, 'label.text = clicks'`); a call in the hole that would become an argument stays the error, saying to compute it first into a named `var` | `label.text = clicks`: a value casts to text where text is wanted; `var clicks_text: String = clicks` elsewhere |
| `"hello ${name}"` | *silent*: prints `hello $` and the name | `"hello {name}"` |
| `'hello'` for text | `'hello' in single quotes is an enum value literal, and text is wanted here: text is always written in double quotes` | `"hello"`: single quotes are enum values only |
| `flags.bits_and(mask)` with a wider `mask` | `'flags.bits_and(mask)' works in a Byte, since a bitwise function takes its receiver's type` | widen the receiver first: `var wide: Long = flags` |
| `var held: $held_type = null` | `the attribute 'held' is declared '$held_type', not '$held_type?', so it never holds null: ...` | `var held: $held_type` with no default when the constructor gives it its value; `$held_type?` for none yet |
| `var target: Pet` the constructor fills on one side of an `if` only | `the attribute 'target' has no default, so the constructor gives it its value, but the 'if' at line 5 gives it one on one side only: ...` | give it a value on every path, or write a default |
| `var target: Pet` read in the constructor before it is given | `the attribute 'target' has no default, so the constructor gives it its value, but line 5 reads it before it has one: ...` | give it its value first, or write a default |
| `for item in list` | `Spite has no 'for': Spite has only the 'while' loop` | `each_<member>()`, `map_`/`filter_<member>()`, `list.each(function)`, `list.map(function)` or `each_with_index`/`map_with_index` with a function of yours, `(0..count - 1).each(function)` for numbers; `while index < list.count` when the body needs more |
| `break`, `continue` | `Spite has no 'break': a loop stops in its own condition` | the loop's own condition: `while index < count and not found` |
| `list.add(x)`, `list.pop()` | `List has no method 'add', which does not say where` | `append`/`prepend`, `remove_last()`/`remove_first()` |
| `Heap<Node>`, `&Node` | `unknown type 'Heap'`; `&Node` is fixed for you to `Node` | `Node`: every class is a reference already |
| `if value do name { }` | `Spite has no 'do'` | `if value { }`: the name itself is narrowed inside |
| `items.map(item => item * 2)` | `expected a value and found '='` | no lambdas: pass a function of yours, `items.map(doubled)` with `func doubled(item: Integer): Integer`, or give the element's class a read-only attribute, `get_double()`, and write `items.map_doubles()` |
| `value == null`, `value != null`, `value === null` | `'null' is not a value to compare against or pass around` | `if value.class == T { } else { }`, `fallback value.class == T`, `crash value.class == T`, or `switch` |
| `price == "cost"` (a `Price` with no cast from text) | `a String cannot be used where a Price is needed: a value is cast to the class a place wants through that class's conversion, and Price declares no 'Price(from: String)'` | compare what you mean (`price.label == "cost"`), or declare `func Price(from: String): Price?` |
| `Thread(...)`, `task.wait()`, `await task` | `unknown type 'Thread'` | call the function itself |
| `new Date()`, `DateTime.Now`, `datetime.now()` | | `clock.now()`, an `Instant`; shown through a zone from `TimeZones()`, never stored as a local reading |
| `timestamp + 86400000` for tomorrow | *silent*: wrong across a daylight-saving change | `instant.to_date_time_in(zone) + Period(1, 'days')`, then `tomorrow.to_instant_in(zone, 'compatible')` |
| `text[0].unicode` | `'text[0]' may be missing, since every '[ ]' answers a 'T?'` | `crash text[0]` first (its text needs none, `"[{text[0]}]"`: `null` has a text too): `text[index]` is the `Rune` of the character at that byte, `null` out of range or inside one |
| `// comment`, `/* comment */` | `Spite has no '//': a comment is one line starting with '#' and holding a link to a heading` (`'/* */'` the same) | nothing, or `# docs/page.md#section` on its own line outside a function |
| `;` at the end of a line | fixed for you (removed, with a `fixed:` line) | nothing |
| `var memory = Memory()`, an allocator | `unknown type 'Memory'` | nothing: the compiler places memory; a container of your own is written over a `List` or a `Buffer` ([memory.md](https://github.com/mortaro/spite/blob/master/documentation/memory.md)) |
| `--repl_port=4000` | `'--repl_port' is written '--repl-port'` | kebab-case flags; the `Build` field behind it stays `repl_port` |
| `spite -- --player-count=2` | `'--' is not a separator` | `spite --player-count=2`: Build flags sit beside the compiler's |
| `spite --player_count=2` | `'--player_count' is written '--player-count'` | flags are kebab-case on the command line |
| `spite --player-name=ada` for an `Environment` setting | `'--player-name' is not a compiler option` | `game.exe --player-name=ada`, or `PLAYER_NAME=ada spite` |
| `spite game` | `'game' is given by position` | `cd game` then `spite` |
| renaming `short`, `static` or `near` because C takes them | | the name you meant: Spite reserves nothing for C |

Text is written with its values inside it: `"hello {name}"`, where `{ }` holds one value of any type and
`\{` is a brace meant literally.
