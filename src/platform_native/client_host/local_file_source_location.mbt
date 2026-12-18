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
) -> (String, String)? {
  guard !selected.is_empty() &&
    !selected.has_suffix("/") &&
    native_local_project_absolute_path(root, selected, ordinary_file=true)
    is Some(absolute) &&
    @utf8.encode(absolute).length() <= 4096 else {
    return None
  }
  let parts = absolute.split("/").to_array()
  let name = parts[parts.length() - 1].to_owned()
  let parent = absolute[:absolute.length() - name.length() - 1].to_owned()
  Some((if parent.is_empty() { "/" } else { parent }, name))
}
