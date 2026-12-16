name = "actql/actql"

version = "0.0.1"

license = "Apache-2.0"

source = "src"

preferred_target = "js"

supported_targets = "+js+wasm+native"

import {
  "actql/sqlite_binding@0.0.1",
  "mizchi/sqlite@0.3.2",
  "moonbitlang/x@0.5.10",
}

// The pinned test linker chooses CJS before applying module flags. Keep the
// existing Node imports and import.meta boundary in one ESM artifact.

options(
  "link-flags": [ "-js-format", "esm" ],
)
