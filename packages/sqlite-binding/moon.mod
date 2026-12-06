name = "actql/sqlite_binding"

version = "0.0.1"

source = "src"

supported_targets = "native+js"

import {
  "mizchi/sqlite@0.3.2",
}

options(
  "link-flags": [ "-js-format", "esm" ],
)
