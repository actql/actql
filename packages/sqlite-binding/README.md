# SQLite binding

The internal `actql/sqlite_binding` package opens a database through the fork
revision in `source.json`. The build stages the matching Git tree in an isolated
Moon workspace and resolves the fork from that local workspace member.

Use the pinned ActQL MoonBit and Node toolchains. Run `moon update` if the Moon
registry index has not been initialized.

```sh
python3 scripts/test-sqlite-binding.py --target js
python3 scripts/test-sqlite-binding.py --target native --sqlite-archive /path/to/sqlite-amalgamation-3510300.zip
```

Both targets run the same database test through `actql/sqlite_binding.open`.
The Native build uses the archive pin in the existing SQLite component source
manifest to verify the archive, source and header before compiling. The test
checks the source ID and compile options from the linked executable. Use
`--output` with a new directory to retain the verified workspace and Native
static archive.
