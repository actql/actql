///|
priv enum StateRootSelection {
  Explicit(String)
  Home
  Invalid
}

///|
fn select_state_root(supplied : String?) -> StateRootSelection {
  match supplied {
    None => Home
    Some("") => Invalid
    Some(path) => Explicit(path)
  }
}

///|
pub(all) enum StateRootIssue {
  InvalidStateDirectory
  HomeUnavailable
}

///|
pub fn native_absolute_path(path : String) -> Bool {
  if !path.has_prefix("/") ||
    path.length() < 2 ||
    path.length() > 4096 ||
    path.has_suffix("/") ||
    path.contains("\u{0000}") {
    return false
  }
  let parts = path.split("/").to_array()
  for index in 1..<parts.length() {
    if parts[index].is_empty() || parts[index] == "." || parts[index] == ".." {
      return false
    }
  }
  true
}

///|
pub fn native_state_location(
  supplied : String?,
  home : String?,
) -> Result[(String, String), StateRootIssue] {
  match select_state_root(supplied) {
    Home =>
      match home {
        Some(path) if native_absolute_path(path) => Ok((path, ".actql-local"))
        _ => Err(HomeUnavailable)
      }
    Invalid => Err(InvalidStateDirectory)
    Explicit(path) => {
      if !native_absolute_path(path) || path.contains("\\") {
        return Err(InvalidStateDirectory)
      }
      let parts = path.split("/").to_array()
      let directory_name = parts[parts.length() - 1].to_owned()
      if directory_name.length() > 128 {
        return Err(InvalidStateDirectory)
      }
      let mut parent_path = ""
      for index in 1..<(parts.length() - 1) {
        parent_path += "/" + parts[index].to_owned()
      }
      Ok(
        (if parent_path.is_empty() { "/" } else { parent_path }, directory_name),
      )
    }
  }
}

///|
pub fn node_state_location(
  supplied : String?,
  resolve_path : (String) -> String,
  resolve_home : (String) -> String,
) -> String? {
  match select_state_root(supplied) {
    Explicit(path) => Some(resolve_path(path))
    Home => Some(resolve_home(".local/share/actql"))
    Invalid => None
  }
}
