# compile_server

The compile server a `--hot-reload` or REPL run starts beside the program (`../../../HOT_RELOAD.md#a-compile-server-translates-a-changed-body-alone`).

`launch.spite` writes the batch file that starts the server and stops it when the program ends, `server.spite` builds
the program once, keeps it and answers on a local port, `client.spite` is a reload compile's question to it, and
`quick_reload.spite` translates the changed bodies alone, or answers `full`.
