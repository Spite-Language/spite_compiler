# mapping

The program's folders: which class file each name reaches.

- `mapping.spite`: the entry, `Mapping(folder)`; its `run` answers a `folder_map.spite`.
- `mapped_folder.spite`, `class_file.spite` and `library_file.spite`: a folder, a class file and a library file of the map.
- `standard_library.spite`: the singleton holding the library's folder and system, chosen once by `command_line`;
  it says whether a path is the library's and shows a library file by its place in the library (D2242).
  `loaded_library.spite` is what `validators/mapping/library_load` is handed about a `load`.
- `shown_paths.spite`: the singleton every root of the map is added to; it names a file in a crash site by its root's
  folder and its place inside it (a library file as `standard_library.spite` shows it), never where the build ran.
- `packages.spite` and `pinned_copy.spite`: the package a path belongs to and the copy of a git-pinned one.
- `folder_map.spite`'s `makes_a_class` is the one place that says whether a folder is a class: every root is one,
  given an implied class when it holds no file of its own (the program's entry class is its root, D2669, D2676);
  the library's folders are none (D2679).
  the library's `spite/` folder is the implied namespace `Spite`: its classes keep the keys they had
  (`StandardLibrary.key_of`, [ARCHITECTURE.md](../ARCHITECTURE.md#a-class-of-the-library-keeps-its-key)), and
  `join_the_library_reopenings` joins only a root's own `spite/` folder to it, so a file of that folder named like `String` reopens it
  while a root file named like a library class is the root's own class (spite_compiler#706); and `join_an_earlier_roots_reopenings` gives a loaded root's folder named like
  a root loaded before it that root's name, so a mod's folder named like the program reopens its classes (D2678).
- `names.spite`: the last segment of a path, and the one right spelling of a name.
- `misnamed.spite`: a file or folder of the program not named in snake_case that has one right spelling; the map
  notes it instead of refusing it and names its classes by the right spelling, and `fixes/symbols/misnamed_path` renames it.
- `unread_settings_file.spite`: a file at the program's root named like `Environment` or `Build`, which is the program's own
  class and so reads no setting; the map notes it, `validators/mapping/root_settings_file` decides whether it can move
  (it cannot when `spite/` already holds that file), and `fixes/symbols/root_settings_file` moves it to `spite/` (D3531).

What it finds wrong is handed to the rules of `validators/mapping`.
