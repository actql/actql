///|
fn valid_object_name(name : String) -> Bool {
  if name.length() == 0 || name.length() > 128 || name == "." || name == ".." {
    return false
  }
  for character in name.iter() {
    if !((character >= 'a' && character <= 'z') ||
      (character >= 'A' && character <= 'Z') ||
      (character >= '0' && character <= '9') ||
      character == '-' ||
      character == '_' ||
      character == '.') {
      return false
    }
  }
  true
}

///|
// An ordinary path's basename, not an internal Store object identifier. Keep
// exact Unicode and whitespace; the actual filesystem decides its name limit.
// Traversal, separators and NUL cannot name one child of this original Root.
#cfg(any(target="native", target="js"))
fn valid_file_component(name : String) -> Bool {
  if name.is_empty() || name == "." || name == ".." {
    return false
  }
  for character in name.iter() {
    if character == '/' || character.to_int() == 0 {
      return false
    }
  }
  true
}
