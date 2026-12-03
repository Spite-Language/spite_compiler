# printers

Every text the compiler writes from a representation. A printer is a folder holding one class,
`Printer(input)`, that answers `text(): String`.

## What a printer may do

- Read the one representation it is given, and nothing else.
- Answer text.

## What a printer never does

- Change what it is given.
- Write a file: the entry writes what a printer answers, where the settings say.
- Decide what is an error: that is a validator's ([`../ARCHITECTURE.md`](../../ARCHITECTURE.md#validators)).

And the other way round: no representation has a function that writes it as text. A text that is an identity
and not something shown (the key of a type, the name of a monomorphised instance) belongs to the step that
owns it, not to a printer.

## The printers

| Folder | It takes | It writes |
|---|---|---|
| `diagnostics` | a `Diagnostics.Report` | each problem as `file:line: error: text (in Class.function)`, each fix as `file:line: fixed: text (in Class.function)`, and each note as `note: text` |
| `spite` | a statement, an expression, a declaration, a whole `SourceFile` (`Printer`), or the `WrittenOperation` of a high operation (`WrittenOperationPrinter`) | the code as Spite; a file in the one layout, declarations in the enforced order, lines over 120 columns broken, with its heading and its functions' comments |
| `high_intermediary_representation` | one `HighFunction` | the function and its statements, one a line with its fields (`--high-ir`, into `.spite/build/<name>.high_ir.txt`) |
| `low_intermediary_representation` | the name of a class and its `LowFunction`s | each function and its instructions, one a line (`--low-ir`, into `.spite/build/<name>.low_ir.txt`) |

| `final_class` | a class's merged `SourceFile` and the link to each file that supplied a declaration | the class as Spite, each attribute and function under a `#` link to its file (`--final-classes=folder`) |
| `instantiated_class` | one `ClassModel` of a generic instantiation | the instantiation as a `type` with the members it has |

To come: `machine_code`.

## The format of the two representations

They are for people reading what a pass did, and nothing reads them back, so they may change with any commit.
The high one writes a value the way Spite would, with every operation in parentheses so the order is seen, and a
call with the class that owns it: `ExitCode.double_value(this; (total add index))`. A call whose class the builder
could not tell says so: `reset(this), its class unknown`. An operation shows what lowering does with it: one the
ranges proof folded is its number with the source after it, `(6 folded from cut subtract 1)`, and one it proved
safe says which check it dropped, `(index add 1, proven to fit)` or `(total divide count, divisor proven)`. The low one writes `rN` for a virtual register and `pN`
for a place in the frame, and a jump names the index of the instruction it goes to. Both end each line (an
instruction, a statement, a `function` line) with ` | ` and every field of what it shows, found by a walk over its
attributes, so a field a copy forgets shows; the high one writes a value it holds as its own fields in braces
(`Field<$field_type>` picks how each class of field is written).
