///|
pub fn native_local_project_absolute_path(
  directory : String,
  selected : String,
  ordinary_file~ : Bool = false,
  ordinary_directory~ : Bool = false,
) -> String? {
  if (directory != "/" && !@startup.native_absolute_path(directory)) ||
    (!ordinary_file && directory.contains("\\")) ||
    selected.is_empty() ||
    selected.length() > 4096 ||
    (!ordinary_file && selected.contains("\\")) ||
    selected.contains("\u{0000}") {
    return None
  }
  let combined = if selected.has_prefix("/") {
    selected
  } else {
    directory + "/" + selected
  }
  let parts : Array[String] = []
  for part in combined.split("/") {
    match part {
      "" | "." => ()
      ".." => {
        if parts.is_empty() {
          return None
        }
        ignore(parts.pop())
      }
      _ => parts.push(part.to_owned())
    }
  }
  let absolute = "/" + parts.join("/")
  if !(ordinary_file && ordinary_directory && absolute == "/") &&
    !@startup.native_absolute_path(absolute) {
    return None
  }
  Some(absolute)
}

///|
// Resolve a file locator inside the original Root without opening it.
pub fn native_local_input_file_location(
  root : String,
  selected : String,
  ordinary_file~ : Bool = true,
) -> (String, String)? {
  guard !selected.is_empty() &&
    !selected.has_suffix("/") &&
    native_local_project_absolute_path(root, selected, ordinary_file~)
    is Some(absolute) &&
    @utf8.encode(absolute).length() <= 4096 else {
    return None
  }
  let parts = absolute.split("/").to_array()
  let name = parts[parts.length() - 1].to_owned()
  let parent = absolute[:absolute.length() - name.length() - 1].to_owned()
  Some((if parent.is_empty() { "/" } else { parent }, name))
}

///|
pub(all) enum NativeLocalProjectSelectionIssue {
  ProjectConfiguration
  ProjectProfile
}

///|
/// Resolve the same observed Project document and explicit/default profile
/// for CLI and installed Hosts. Frontends still select their own transport.
pub fn native_local_select_project_metadata(
  wire : String,
  profile : String?,
) -> Result[
  (@host.ClientProjectConfiguration, String?, Bool),
  NativeLocalProjectSelectionIssue,
] {
  guard @host.admit_client_project_configuration(wire) is Ok(metadata) else {
    return Err(ProjectConfiguration)
  }
  let named = metadata.has_named_profiles()
  metadata
  .resolve_named_profile(profile, 65536)
  .map(pair => (pair.0, pair.1, named))
  .map_err(_ => ProjectProfile)
}

///|
pub fn native_local_project_parent(directory : String) -> String? {
  if directory == "/" {
    return None
  }
  native_local_project_absolute_path(
    directory,
    "..",
    ordinary_file=true,
    ordinary_directory=true,
  )
}
