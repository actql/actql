///|
pub(all) struct FileReaderGeneration[Identity, Size] {
  device : Identity
  inode : Identity
  size : Size
}

///|
/// Reopen the named file under the caller's existing owner. Only a regular
/// descriptor matching the retained generation can leave the open boundary.
pub fn[Original, Metadata, Identity : Eq, Size : Eq, Failure] reopen_exact_file(
  expected : FileReaderGeneration[Identity, Size],
  open : () -> Result[Original, Failure],
  observe : (Original) -> Result[
    (FileReaderGeneration[Identity, Size]?, Metadata),
    Failure,
  ],
  mismatch : (Original) -> Failure,
) -> Result[Metadata, Failure] {
  let original = match open() {
    Ok(original) => original
    Err(error) => return Err(error)
  }
  let (generation, metadata) = match observe(original) {
    Ok(observation) => observation
    Err(error) => return Err(error)
  }
  guard generation is Some(actual) &&
    expected.device == actual.device &&
    expected.inode == actual.inode &&
    expected.size == actual.size else {
    return Err(mismatch(original))
  }
  Ok(metadata)
}
