# outputs

Every text and file the compiler writes once the program is built.

- `outputs.spite`: the entry, `Outputs(command_line, symbols, model)`; its `run` writes the texts, then runs the generator and writes the executable.
- `final_classes.spite` and `final_classes_folder.spite`: the merged classes `--final-classes` writes; a class with no file (one the compiler makes for itself) is not printed, and each printed file has its class paths shortened by the `own_namespace` fix, so the printed program builds without a `fixed:` line.
- `desugared_file.spite`: a copy of a merged class file with its operators written as the calls they make and its attributes' generated accessors added, which `--final-classes --desugar` prints.
- `reload_facts.spite`: the classes and frames a reload host is told.
- `session_facts.spite`: the type of each `var` a REPL line declares, which the reload's answer tells the REPL.
- `relative_paths.spite`: the link from one folder to another.

It writes what the printers answer and the generator's bytes; it decides no error.
