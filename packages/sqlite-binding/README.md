# SQLite binding

The internal `actql/sqlite_binding` package opens a database through the fork
revision recorded by the `vendor/sqlite` Git submodule. The checked-in
`moon.work` resolves `mizchi/sqlite` from that local module. The build checks
the Git link, the initialized checkout, and the commit recorded in `source.json`.

Use the pinned ActQL MoonBit and Node toolchains. Run `moon update` if the Moon
registry index has not been initialized.

```sh
git submodule update --init --depth 1 -- packages/sqlite-binding/vendor/sqlite
moon -C packages/sqlite-binding test --target js
python3 scripts/test-sqlite-binding.py --target native --sqlite-archive /path/to/sqlite-amalgamation-3510300.zip
```

Both targets run the same database test through `actql/sqlite_binding.open`.
The Native build verifies the archive, source and header before compiling with
the static options in the SQLite component recipe. The test checks the linked
source ID and compile options. Use `--output` with a new directory to retain
the verified workspace and Native static archive.

To consume the binding from the product module, include this module and its
`vendor/sqlite` submodule as local workspace members alongside the ActQL root
module. Import `actql/sqlite_binding` from the consuming MoonBit package.
