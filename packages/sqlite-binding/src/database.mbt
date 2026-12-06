///|
pub fn open(path : String) -> @sqlite.Database? {
  @sqlite.Database::open(path)
}
