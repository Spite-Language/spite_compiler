# abstract_syntax_tree

The step from a file's text to its tree, once per class file.

- `abstract_syntax_tree.spite`: the entry, `AbstractSyntaxTree(path, namespace, text)`; its `run` lexes, parses and answers a `Shapes.SourceFile`, and `again` makes one with the same settings for a
  fixed text. `text_reading.spite` reads a written text back for a fix that checks what it wrote.
- `tokens`: what the lexer answers, and the `Unreadable` pieces it could not read as a token.
- `lexer`: the text as tokens; what starts no token is kept as an `Unreadable` and the lexer reads on.
- `parser`: the tokens as a tree; what does not continue the grammar is kept as a `Shapes.Unfit` and the parser reads
  on at the next safe point. A text's holes are read by a parser of their own, kept as a `Hole`.
- `shapes`: the tree, data only (declarations, expressions, statements, types), and the `Unfit` pieces.
- `walk`: the walks over a tree that rules and fixes share.
- `markup`: tags (JSX, D2300). `desugar` (after the file's reading fixes are written) hands the tree to
  `validators/abstract_syntax_tree/markup`, then `Desugarer` replaces every tag with the statements it stands for, so no
  stage after this one meets a tag. `VisibleTypes` reads what the file declares; `Children` splits a tag's children into
  runs. The parser keeps a tag on its `return` or `var` statement (`markup`); the lexer marks a tag's tokens
  (`is_markup`). `StandingBraces` marks, right after parsing, a one-line `{value}` at the top of a constructor that
  writes tags (`is_a_brace`), which the printer keeps and the desugar attaches; `SourceLines` tells
  `Diagnostics.GeneratedLines` the source line of each generated line of a live piece, where an error is shown.
  `TakenSites` writes what a tag outside a constructor does to take back its last object while a piece runs; the two
  classes it asks, `Spite.Taking` and `Spite.Taken<T>`, are library code (`spite_standard_library/common/spite/`),
  named as the formatter writes them (`taking_class`, `taken_class`, chosen by `Symbols.Desugaring`). `HeldReads` keeps, while
  `LivePieces` reads a called function, its parameters and the locals it makes itself, so a member of any other local
  is followed by what the local holds (root `%<function>:<name>`, D4500); `ReloadMembers` writes the members a hot
  reload build listens and reassembles with.
- `default_guard`, `names`, `unused_names`: what a rule of `validators/abstract_syntax_tree` and its fix, or that rule alone, read in a tree; a rule's folder holds only the rule.

The tree holds what was written and where; it decides no error (the rules of `validators/abstract_syntax_tree` do,
`spelling` and `syntax` from the tokens and the kept pieces as soon as a file is lexed and parsed, and
`file_content_budget` from the tree right after, so a file over it is walked no further) and writes no text
(`printers/spite` does).
