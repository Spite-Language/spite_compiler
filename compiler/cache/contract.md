# cache

The machine-wide store of what a build learns, shared by every build plan and every program on the machine
(spite_compiler#865, step 3 of [DEVELOPMENT_BUILDS.md](../../DEVELOPMENT_BUILDS.md#2-the-cache)). It is not a stage:
it sits at a stage boundary, where a stage would run on an input it already ran on, and the stage never knows
whether its output came from here. No stage tests the build mode to use it, and no plan skips it.

- `cache.spite`: the singleton store, `Cache`. `command_line` opens it once with its root, the running compiler's
  path and the program's folder; the compiler's tree, `<root>/<compiler digest>/`, is made on first use. `entry(key)`
  answers an entry's bytes or `null`; `keep(key, bytes)` writes one; `record_of(early_key)` and
  `keep_record(early_key, record)` do the same for records. Nothing else writes in the tree.
- `command_line/cache_root.spite` (in `command_line`, the only reader of the environment) chooses the root:
  `SPITE_CACHE` when set (tests point it at a folder of their own), else `%LOCALAPPDATA%\Spite\cache` on Windows,
  `$XDG_CACHE_HOME/spite` or `$HOME/.cache/spite` elsewhere. Without one, the store is off and every stage runs.
- `compiler_digest.spite`: the SHA-256 of the running compiler's executable, which names its tree, so a new
  compiler starts a new tree and never reads an entry another compiler wrote. It is hashed once per compiler file and
  remembered in `<root>/compilers/` under its path, size and modified time.
- `key.spite`: a key is the SHA-256 of the stage's name, its output format's version and every input it declares,
  each written with its length. `hexadecimal.spite` writes a digest as text.
- `seal.spite`: every entry and record ends with its length and a 64-bit digest of its bytes; `opened` answers
  `null` for a file that is short, long or changed, which the store renames into the `temporary` folder and removes, so the stage runs again and
  the entry is written again. A cache can never make a build wrong; at worst it is not used.
- `byte_writing.spite` and `byte_reading.spite`: counts as LEB128, numbers zigzagged, texts written once and then
  named by their place, a flag per optional value.
- `record.spite`: the questions an entry asked about other units and the digest of each answer, kept under the early
  key (the key without the answers). The format lands with the store; step 6 is the first to write records.
- `file_digests.spite`: `.spite/file_digests` in the program's folder, `digest, size, modified time, path` per file
  read from disk, so an unchanged file is not hashed again. Only a file last written over two seconds before the store
  opened is remembered: its text was read after that write and no later write happened (it would have moved the
  time), so the size and time always name the text that was hashed; any other file is hashed on every read.
- `sweep.spite` and `stored_entry.spite`: once a day (`<root>/swept`), the trees of compilers unused for 30 days
  (their `last_used`), memos and temporary files past their age, and, past 8 GB in this compiler's tree, its oldest
  entries down to 6 GB. Everything is renamed into the `temporary` folder before it is removed, so a reader never meets half a
  file; a session that loses an entry to the sweep builds it again.
- `folders.spite`: makes a folder, touches a file, removes one.
- `file_reading.spite` and `file_entry/`: the file entry, below.

## A cache folder can be sent

A cache folder copied to another path or machine and named by `SPITE_CACHE` is reused whole (D4556): no key or
entry holds an absolute path or anything of the machine, and the compilers memo is only a shortcut keyed by the
compiler's own path, so on another machine the compiler is hashed once. Only a stage whose output differs per system
(machine code, system calls) will put the target in its key; the file entry puts none. A compiler's tree is named by
its executable's digest, so a Windows and a Linux compiler of one source keep two trees until a compiler knows a
digest of its own source. `scripts/cache_moves_with_its_folder.sh` checks a moved folder; the store's root is chosen
in `command_line/cache_root.spite` alone, so a store in the program's `.spite/` would be a change there.

## The tree of one compiler

    objects/ab/abcdef0123...        one file per entry, named by its key; never changed once written
    records/cd/cdef4567...          one file per early key
    temporary/<session>-<n>         files being written, then renamed to their key
    last_used                       written by every session that opens the tree; the sweep reads its time

A writer writes into the tree's `temporary` folder, then renames the file to its key, failing if the name exists (`File.move_to`:
`MoveFileExW` without replacing on Windows; on Linux `rename` replaces it with the same bytes, which a reader cannot
tell apart). If the name exists, another session wrote the same entry first and the writer removes its copy. Two
sessions that need the same entry both build it once. No lock is taken anywhere.

## The file entry

`file_reading.spite`'s `tree_of(parsing, is_on_disk)` is where the reading of one text happens, for every caller of
`AbstractSyntaxTree.run` that reads a class (`symbols/symbol_table.spite`, `model/scalars.spite`, the compile
server's `command_line/compile_server/quick_reload.spite`). Its key is the stage `file`, format 1, the class's namespace, the class the reading
may fix and the class whose budget it checks (both empty when it does neither), whether it keeps comments, and the
digest of the text. The text's path is not in the key: a stored path is written as "the file's own path" and read
back as the path being read, so the same Slop file loaded by two games, from two folders, is one entry.

The entry holds what `run` answers: the tree (`abstract_syntax_tree/shapes`, every attribute, in the order each
class declares them) and the tokens, after lexing, parsing and the per-file marks (`StandingBraces`), before
desugaring and before any question about another class. `file_entry/tree_writing.spite` writes it and
`file_entry/tree_reading.spite` reads it back attribute for attribute; a shape that gains an attribute gains a line
in each, and the format's version in `file_reading.spite` goes up. An entry is written only when reading raised
nothing (`Diagnostics.Gathering.raised` unchanged: no problem added, told or not, and no check failed) and fixed
nothing, so a hit stands for a reading that told nothing; a text with a mistake is read again on every build and
tells its mistakes as before.

Desugaring and the file checks ask other classes (whether a class is a singleton, which tags take children), so they
run after the entry on every build; they become entries with recorded answers in step 6. The declaration index of
spite_compiler#872 (the classes, parents, shapes, attributes and signatures a file declares) will be the file
entry's next part, read without the tree: it goes ahead of the tree with its length, and the format's version goes
up, so a build that needs only the index (which classes a walk or a `Class.instances` filter can reach, D4580's static
reach of the generic copies made before start) reads it and skips the rest of the entry.
