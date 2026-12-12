# development

What a development start decides that no other build does
([DEVELOPMENT_BUILDS.md](../../DEVELOPMENT_BUILDS.md#what-is-written-whole-at-the-start), spite_compiler#866). It reads
the lowered program and changes only which functions are left to their first call; the code of every function is the
code any build of the same plan writes.

- `link.spite`: `Development.Link(low)` notes, for every lowered function, what it calls, takes the address of and
  starts a thread on (`callees`). `run(profile, reloader_start, buildable)` writes whole the compiler's own functions,
  the fault reports, the reloader (`Spite.ReloadPoint`, `Spite.HotReload`) with its check point, the first-call answer, what runs before the entry and what `_start` calls before the reload
  point starts, with the start profile's functions and everything they reach; every other function the server can
  build again is listed in `compiled_on_first_call`.

The compile server runs it (`../command_line/compile_server/first_calls.spite`), and the Windows emitter writes the
listed functions as a call of the first-call stub (`../generators/windows_x64/first_calls.spite`).
