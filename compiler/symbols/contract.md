# symbols

The classes of the program, read a class at a time as names ask for them.

- `symbols.spite`: the entry, `Symbols(map, folder, flags)`; its `run` answers a `symbol_table.spite`.
- `mention_reading.spite`: a class read whose mentions still wait to be read (`../ARCHITECTURE.md#mentioned-classes-are-read-from-a-stack`).
- `build_condition.spite`: which build conditions hold.
- `library_names.spite` and `machinery_names.spite`: the library functions and classes the compiler knows by name.
- `preloads.spite`, `preloaded_volume.spite` and `volume_table.spite`: the volumes the program's `preload` lines make, and their files as the sorted table the lowering lays out.
- `desugaring.spite`: hands a class just read to its desugar, with the tags whose class declares `set_children` (their children are made where a brace places them, spite_compiler#707), after marking the attributes that hold a singleton.
- `singleton_attributes.spite`: marks each attribute whose class is a singleton (its declared type, else the class its default makes), which the file order groups first (spite_compiler#765).
- `files_on_disk.spite`: the folder name as the disk spells it, and whether a listed file is still on disk when its class is read, so a file another process moved or removed after the listing is left out instead of stopping the compile (spite_compiler#814); `SPITE_MOVE_BEFORE_READING` names a file the compile moves away just before reading it, standing in for that process in spite_spec's test `a_file_moved_during_the_compile_is_left_out`.
- `live_watches.spite`: after every class is read, the watcher lists of spite_compiler#675 (D2755): the classes whose attributes a live piece reads get a hidden `Observer<String>` their setters tell, and each piece its watching functions.
- `live_holds.spite`: for `live_watches.spite`, the pieces that read through a local (roots starting with `%`, D4500): the call after each line giving the local a value that listens to what it holds while the piece runs, the letting go at the start of each run, and the hearing that runs the piece again.
- `repetition.spite` and `repeated_declarations.spite`: the unions and types two classes declare alike.
- `loaded_mentions.spite`: before the unneeded-load fix, scans every file of every loaded folder nothing read yet for the names it writes, so a `load` stays while any file `--check` checks names it (spite_compiler#808).

`SymbolTable.read_the_standard_library()` adds the folder of the system compiled for, from the library
`command_line` chose (`Mapping.StandardLibrary`), as the first root after the program's, before the entry is read.
A `load` of that library is not followed: `validators/mapping/library_load` answers it fixable and
`fixes/symbols/library_load` removes it; a `load` of another library is that rule's mistake.

It reads each class through `abstract_syntax_tree`; what it finds wrong goes to `validators/abstract_syntax_tree` and `validators/mapping`.
