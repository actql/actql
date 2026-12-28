///|
/// Owner database files are internal to a Publication Store, not user files.
pub fn is_publication_store_owner_artifact(name : String) -> Bool {
  let owner = ".actql-publication-owner.sqlite3"
  let journal = owner + "-journal"
  guard name.length() == owner.length() || name.length() == journal.length() else {
    return false
  }
  let folded = name.to_lower()
  folded == owner || folded == journal
}

///|
/// The exact user path is relative to the already adopted Project Root.
pub fn project_file_write_path_components(path : String) -> Array[String]? {
  guard !path.is_empty() && @scalar.utf8_length_within(path, 4096) is Some(_) else {
    return None
  }
  let components = []
  for part in path.split("/") {
    let name = part.to_owned()
    guard components.length() < 128 && valid_project_file_write_component(name) else {
      return None
    }
    components.push(name)
  }
  Some(components)
}

///|
/// One internal basename in the destination directory. A generated staging
/// name is valid here; reserving it from users is the physical writer's job.
pub fn valid_project_file_write_temporary_name(name : String) -> Bool {
  !name.contains("/") && valid_project_file_write_component(name)
}

///|
fn valid_project_file_write_component(name : String) -> Bool {
  !name.is_empty() &&
  name != "." &&
  name != ".." &&
  !name.contains("\u0000") &&
  !is_publication_store_owner_artifact(name) &&
  @scalar.utf8_length_within(name, 1024) is Some(_)
}
