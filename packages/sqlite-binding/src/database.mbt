///|
pub fn open(path : String) -> @sqlite.Database? {
  @sqlite.Database::open(path)
}

///|
/// Open the regular file already selected or created by Local's file owner.
/// SQLite must refuse a missing file even if it disappeared after selection.
pub fn open_local_journal(path : String) -> @sqlite.Database? {
  guard path.has_prefix("/") && !path.contains("\u{0000}") else { return None }
  let uri = StringBuilder()
  uri.write_string("file://")
  let hex = "0123456789ABCDEF"
  for byte in @utf8.encode(path) {
    let value = byte.to_int()
    if (value >= 65 && value <= 90) ||
      (value >= 97 && value <= 122) ||
      (value >= 48 && value <= 57) ||
      value == 45 ||
      value == 46 ||
      value == 47 ||
      value == 95 ||
      value == 126 {
      uri.write_char(value.unsafe_to_char())
    } else {
      uri.write_char('%')
      uri.write_char(hex[value >> 4].to_int().unsafe_to_char())
      uri.write_char(hex[value & 15].to_int().unsafe_to_char())
    }
  }
  uri.write_string("?mode=rw")
  @sqlite.Database::open(uri.to_string())
}

///|
/// Observe the same DatabaseSync's close state in the pinned Node binding.
/// A missing physical observation does not acknowledge close.
#cfg(target="js")
pub extern "js" fn node_local_journal_is_closed(
  database : @sqlite.Database,
) -> Bool = "database => database.db?.isOpen === false"
