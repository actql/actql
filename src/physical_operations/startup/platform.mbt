///|
pub fn compiled_platform_name(observed : Int32) -> String? {
  match observed {
    1 => Some("darwin-arm64")
    2 => Some("linux-x64-gnu")
    _ => None
  }
}

///|
pub fn node_files_platform_name(os : String, arch : String) -> String? {
  match (os, arch) {
    ("darwin", "arm64") => compiled_platform_name(1)
    ("darwin", "x64") => Some("darwin-x64")
    ("linux", "x64") => compiled_platform_name(2)
    _ => None
  }
}
