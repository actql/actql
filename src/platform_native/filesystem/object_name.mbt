///|
#cfg(any(target="native", target="js"))
fn check_writer_creation_input(
  name : String,
  max_bytes : Int64,
  ordinary : Bool,
) -> Result[Unit, NativeWriterOpenFailure] {
  let valid = if ordinary {
    valid_file_component(name)
  } else {
    valid_object_name(name)
  }
  if !valid {
    Err({ original_issue: InvalidName, writer: None, })
  } else if max_bytes < 0L {
    Err({ original_issue: InvalidLimit, writer: None, })
  } else {
    Ok(())
  }
}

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

///|
let project_file_store_staging_prefix = ".actql-store-"

///|
pub fn is_project_file_store_staging_path(path : String) -> Bool {
  let start = path.rev_find("/").map(index => index + 1).unwrap_or(0)
  guard path[start:].strip_prefix(project_file_store_staging_prefix)
    is Some(digest) &&
    digest.length() == 64 else {
    return false
  }
  digest
  .iter()
  .all(character => {
    ('0' <= character && character <= '9') ||
    ('a' <= character && character <= 'f') ||
    ('A' <= character && character <= 'F')
  })
}

///|
pub fn project_file_store_staging_name(dispatch_key_cid : String) -> String {
  project_file_store_staging_prefix + dispatch_key_cid[7:].to_owned()
}
