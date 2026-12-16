///|
pub(all) struct SqliteCatalogEntry {
  kind : String
  name : String
  table : String
  ddl : String
}

///|
pub(all) struct SqliteCatalog {
  application_id : Int32
  query : String
  definitions : Array[SqliteCatalogEntry]
  read_order : FixedArray[Int32]
  seed : String
}

///|
/// Both backends select entries in the generated binary name order. A bad
/// column or a surplus row cannot satisfy the original expected inventory.
pub fn SqliteCatalog::matches(
  self : SqliteCatalog,
  next : () -> Int32,
  matches : (SqliteCatalogEntry) -> Bool,
) -> Int32 {
  for index in self.read_order {
    let entry = self.definitions[index]
    match next() {
      100 => if !matches(entry) { return 20 }
      101 => return 20
      status => return status
    }
  }
  match next() {
    100 => 20
    101 => 0
    status => status
  }
}

///|
pub fn SqliteCatalog::initialize(
  self : SqliteCatalog,
  blank_application_id : () -> Bool,
  empty : (String) -> Bool,
  execute : (String) -> Bool,
  application_first~ : Bool,
) -> Bool {
  guard blank_application_id() && empty(self.query) else { return false }
  let app_id = "PRAGMA main.application_id = " + self.application_id.to_string()
  if application_first && !execute(app_id) {
    return false
  }
  for entry in self.definitions {
    if !execute(entry.ddl) {
      return false
    }
  }
  if !application_first {
    return execute(app_id + ";" + self.seed)
  }
  self.seed == "" || execute(self.seed)
}

///|
pub fn local_sqlite_catalog(role : String) -> SqliteCatalog {
  match role {
    "combined" => combined_sqlite_catalog()
    "publication" => publication_sqlite_catalog()
    _ => ordinary_sqlite_catalog()
  }
}

///|
/// Physical publication owner files are not connector data.
pub const PUBLICATION_OWNER_FILENAME : String = ".actql-publication-owner.sqlite3"

///|
pub fn is_publication_owner_file(name : String) -> Bool {
  let journal = PUBLICATION_OWNER_FILENAME + "-journal"
  guard name.length() == PUBLICATION_OWNER_FILENAME.length() ||
    name.length() == journal.length() else {
    return false
  }
  let folded = name.to_lower()
  folded == PUBLICATION_OWNER_FILENAME || folded == journal
}
