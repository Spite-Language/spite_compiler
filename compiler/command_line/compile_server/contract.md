# compile_server

The compile server a `--hot-reload` or REPL run starts beside the program (`../../../HOT_RELOAD.md#a-compile-server-translates-a-changed-body-alone`).

`launch.spite` writes the batch file that starts the server, lets it rest for the next run of the same build or stops it when the program ends, and takes a resting one (`../../../HOT_RELOAD.md#a-program-started-again-reuses-its-compile-server`), `kept_build.spite` starts the kept build and marks it, `server.spite` builds
the program once, keeps it and answers on a local port, `client.spite` is a reload compile's question to it, and
`quick_reload.spite` translates the changed bodies alone, or answers `full`; `swap_checks.spite` runs the checks after a
swap and the checks of a typed line, and lists what a check refuses (the proofs after the start too);
`grown_types.spite` finds the functions to lower again when a type holds a new class.
