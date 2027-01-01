///|
priv struct LocalInputFileLocation {
  root : String
  name : String
}

///|
// Resolve only operator-selected input metadata. The original Root/Reader
// supplies generation, byte limits and cleanup; this path grants no authority.
fn local_input_file_location(
  root : String,
  selected : String,
) -> LocalInputFileLocation raise ClientStop {
  if selected.is_empty() || selected.has_suffix("/") {
    stop("InvalidLocalInputPath")
  }
  let directory = try {
    let base = if root.has_prefix("/") {
      "/"
    } else {
      let current = @env.current_dir().unwrap_or_else(() => {
        stop("LocalInputDirectoryUnavailable")
      })
      current
    }
    local_project_absolute_path(
      base,
      root,
      ordinary_file=true,
      ordinary_directory=true,
    )
  } catch {
    ClientStop(_) => stop("InvalidLocalInputPath")
  }
  guard @local_host.native_local_input_file_location(directory, selected)
    is Some((root, name)) else {
    stop("InvalidLocalInputPath")
  }
  { root, name, }
}
