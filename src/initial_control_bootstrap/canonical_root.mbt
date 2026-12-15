///|
pub(all) enum CanonicalRootEntry {
  Directory(String)
  File(String)
  Other
}

///|
fn canonical_root_configuration_name(
  name : String,
  mock_account : String,
) -> Bool {
  if name == mock_account {
    return false
  }
  match name {
    "requests"
    | "checkpoints"
    | "state"
    | "publication"
    | "results"
    | "source"
    | "account"
    | "host-format.json"
    | "account-initialization.json" => false
    _ => true
  }
}

///|
pub fn admit_fresh_canonical_root(
  next : () -> CanonicalRootEntry?,
  state_directory : String,
  require_state : Bool,
  require_publication : Bool,
  mock_account : String,
  has_mock_account : Bool,
  configuration_names : FixedArray[String],
) -> Bool {
  let configuration = Set([])
  for name in configuration_names {
    if canonical_root_configuration_name(name, mock_account) {
      configuration.insert(name)
    }
  }
  let mut saw_publication = false
  let mut saw_state = false
  while next() is Some(entry) {
    match entry {
      Directory("publication") => saw_publication = true
      Directory(name) if require_state && name == state_directory =>
        saw_state = true
      Directory(name) if has_mock_account && name == mock_account => ()
      File(name) if configuration.contains(name) => ()
      _ => return false
    }
  }
  (!require_publication || saw_publication) && (!require_state || saw_state)
}

///|
pub fn admit_fresh_canonical_publication(
  next : () -> CanonicalRootEntry?,
  owner_artifact : (String) -> Bool,
) -> Bool {
  while next() is Some(entry) {
    match entry {
      File(name) if owner_artifact(name) => ()
      _ => return false
    }
  }
  true
}
