# spite_compiler

The Spite compiler, written in Spite. It writes Windows machine code directly: no C anywhere. The language is
specified in [spite_spec](https://github.com/Spite-Language/spite_spec) and [spite_documentation](https://github.com/Spite-Language/spite_documentation), the standard library is [spite_standard_library](https://github.com/Spite-Language/spite_standard_library), and the tests are
[spite_spec](https://github.com/Spite-Language/spite_spec).

## Build it

Clone the repositories side by side under one folder, under their own names:

    gh repo clone Spite-Language/spite_compiler
    gh repo clone Spite-Language/spite_standard_library
    gh repo clone Spite-Language/spite_spec

Put the latest release's `spite.exe` and `spite.functions` in `spite_compiler/.spite/`; that is the installed
compiler. Then

    bash spite_compiler/scripts/bootstrap.sh

builds the source with the installed compiler until two builds write the same bytes, and installs that compiler as
`spite_compiler/.spite/spite.exe`, keeping the one before it as `spite.exe.replaced<N>` (`ARCHITECTURE.md`, "How the
compiler is built"). Day to day the compiler builds itself, run in its program's folder, `compiler/` (the compiler builds the folder it runs in; `spite/` beside
it holds the compiler's settings, which `compiler/compiler.spite` loads with `load "../spite"`):

    cd compiler
    ../.spite/spite.exe --build --executable-path=../.spite/spite_next.exe

The compiler carries every class it adds to a program inside its own executable (`ARCHITECTURE.md`), so a release
is `spite.exe` and its `.functions` file. Only Mortaro publishes one, with `scripts/release.sh` (D1761).

## Run it

    cd <program folder>
    spite
    spite --high-ir --low-ir

`spite` is this repository's `.spite/spite.exe`. Nothing is given by position: the compiler builds the folder it
runs in, and every value is a named setting. The executable goes to `<program>/.spite/build/<name>.exe`, and its exit code is what the entry constructor
answers. `--high-ir` and `--low-ir` also write the program's representations beside it, `<name>.high_ir.txt` and
`<name>.low_ir.txt`.

Every program has the standard library with no `load` line: the one `spite.exe` carries inside it (the clone beside
this one, preloaded when the compiler is built), or the folder `--standard-library-path=<folder>` names. There is no launcher:

    func ExitCode(): Integer {

## Test it

From the clone of [spite_spec](https://github.com/Spite-Language/spite_spec) beside this one:

    (cd runner && ../../spite_compiler/.spite/spite.exe --build)
    runner/.spite/build/runner.exe
    runner/.spite/build/runner.exe --tests=tests/sum

## Read next

`ARCHITECTURE.md` (how it is put together), the [issues](https://github.com/Spite-Language/spite_compiler/issues) (what is left), `HOT_RELOAD.md`, and each folder's
`contract.md`.
