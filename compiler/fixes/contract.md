# fixes

What the compiler changes in a program's own files instead of refusing them, and the restart that follows.

- `fixes.spite`: the writer, `Fixes.Fixes`; its `run` writes each file a fix changed through `printers/spite` and restarts
  the compile on the fixed files. It keeps the text the compile first read of each file it may write (`note_the_read`),
  and `save` reads the file again just before writing: a file that no longer holds that text was edited meanwhile, so
  `Validators.CommandLine.UnchangedFile` answers a note, the file is left as it is, its `fixed:` lines are not told, and
  the compile restarts to read it again (D3341); a file with no read text kept is never written, and the compile
  server (`leave_a_changed_file_to_the_next_reload`) leaves the new text to the next reload instead of restarting (#807). `SPITE_EDIT_BEFORE_WRITING` names a file whose text the first compile
  writes over the file just before that read, standing in for an editor in spite_spec's test `a_file_edited_during_the_compile_is_kept`.
- `move.spite`: a file or folder `run` renames once every file is written, through a passing name when only the case changes.
- `later_change.spite`, `renaming.spite`: what `fixes.spite` does for a fix found while the proofs still read the blocks, a statement replaced (by statements the fix wrote, then statements moved out of it, which leave their old block) or a name renamed; a rename only changes names, every use of the name included, a path an earlier rename wrote from it too, and the tree it leaves is for printing.
- `tokens`, `abstract_syntax_tree`, `symbols`, `after_building`: the layers, by when their facts exist.

A layer holds one folder per rule, `<rule>/fix.spite` with the class `Fix`, and reaches them through its entry: `tokens/every_fix.spite`, `abstract_syntax_tree/every_fix.spite`, `symbols/every_fix.spite` or `after_building/every_fix.spite`.
A fix changes the representation it is given and answers a `fixed:` problem for each change; it writes no file. A later change says whether it was made (`was_made`: its line was still in its block), and `run` tells only the problems of the changes made, so a fix whose statement another fix moved away waits for the next compile.
Its rule's validator decides whether the fix can be done, and the fix acts on that answer (`is_fixable()`) and only rewrites (D2005): no function here answers a `Boolean`, and what a fix needs to rewrite it asks its rule. `compiler_rules_are_validators` refuses a fixer that decides.
The step that asked the rule tells what it answers a mistake (`answer.tell()`, or `Context.tell` after building), right after asking, as it does for every rule; neither a rule nor a fix stops the compile.
