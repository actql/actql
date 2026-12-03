///|
/// Match the already admitted AQLP index and contract rows in their original
/// order. The physical caller lends one returned result inside its live Read.
/// Other namespaces and rows beyond the exact-copy bound use their own point.
pub fn[E] compare_local_sdk_saved_fence_rows(
  fences : Array[(String, String, Int64, Bytes)],
  read : (String, String) -> Result[@host.ClientJournalPhysicalRow?, E],
  compare_publication : ((
    Int32,
    () -> Array[@host.ClientJournalPhysicalExactRow],
  ) -> Result[Bool, E])?,
  changed : E,
) -> Result[Unit, E] {
  let mut index = 0
  while index < fences.length() {
    if compare_publication is Some(compare) {
      let (count, size) = local_sdk_saved_publication_fence_prefix(
        fences, index,
      )
      if count > 1 {
        let start = index
        let borrow = () => {
          let rows : Array[@host.ClientJournalPhysicalExactRow] = []
          for ordinal in start..<(start + count) {
            let (namespace_name, key, revision, body) = fences[ordinal]
            rows.push({ namespace_name, row: { key, revision, body, }, })
          }
          rows
        }
        match compare(size, borrow) {
          Err(issue) => return Err(issue)
          Ok(false) => return Err(changed)
          Ok(true) => {
            index += count
            continue
          }
        }
      }
    }
    let (namespace_name, key, revision, body) = fences[index]
    match read(namespace_name, key) {
      Ok(Some(row)) if row.key == key &&
        row.revision == revision &&
        row.body == body => ()
      Err(issue) => return Err(issue)
      _ => return Err(changed)
    }
    index += 1
  }
  Ok(())
}

///|
fn local_sdk_saved_publication_fence_prefix(
  fences : Array[(String, String, Int64, Bytes)],
  start : Int32,
) -> (Int32, Int32) {
  let mut count = 0
  let mut size = 0
  for index in start..<Int32::min(start + 16, fences.length()) {
    let (namespace_name, key, revision, body) = fences[index]
    let pointer = namespace_name ==
      @publication.PUBLICATION_STORE_INDEX_NAMESPACE
    let contract = namespace_name ==
      @publication.PUBLICATION_STORE_CONTRACT_NAMESPACE
    if !contract &&
      !(pointer &&
      index == start &&
      body.length() == @publication.PUBLICATION_STORE_CONTRACT_POINTER_BYTES) {
      break
    }
    let header = 24 + namespace_name.length() + 71
    if key.length() != 71 ||
      !key.iter().all(character => character.to_int() < 128) ||
      revision < 0L ||
      body.length() > 16384 - size - header {
      break
    }
    size += header + body.length()
    count += 1
  }
  (count, size)
}
