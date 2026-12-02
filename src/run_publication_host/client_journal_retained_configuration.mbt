///|
/// Compare the selected configuration in original order. When the caller has
/// already checked the manifest on the same Read, compare only the files.
/// Every group is funded before building its guard array. File bodies are
/// already owned by the selected configuration and are borrowed for comparison.
pub fn[Store, Config, E] check_client_journal_retained_configuration(
  match_exact_rows : ((Store, Array[ClientJournalPhysicalExactRow]) -> Result[
    Bool,
    E,
  ])?,
  store : Store,
  config : Config,
  manifest : Bytes?,
  file_count : Int32,
  max_positions : Int32,
  file_original : (Config, Int32) -> (String, Bytes),
  fund : (Store, Int32) -> Result[Unit, E],
  refused : E,
) -> Result[Unit, E] {
  guard file_count >= 0 &&
    file_count < 2147483647 &&
    max_positions > 0 &&
    match_exact_rows is Some(compare) else {
    return Err(refused)
  }
  let manifest_count = if manifest is Some(_) { 1 } else { 0 }
  let count = file_count + manifest_count
  let mut start = 0
  while start < count {
    let positions = Int32::min(max_positions, count - start)
    match fund(store, positions) {
      Err(issue) => return Err(issue)
      Ok(_) => ()
    }
    let guards = Array(capacity=positions)
    for position in start..<(start + positions) {
      let (key, body) = match manifest {
        Some(original) if position == 0 =>
          (CLIENT_LOCAL_SETTINGS_MANIFEST_KEY, original)
        _ => {
          let (name, body) = file_original(config, position - manifest_count)
          (CLIENT_LOCAL_SETTINGS_FILE_KEY_PREFIX + name, body)
        }
      }
      guards.push({
        namespace_name: CLIENT_LOCAL_SETTINGS_NAMESPACE,
        row: { key, revision: 0L, body, },
      })
    }
    match compare(store, guards) {
      Err(issue) => return Err(issue)
      Ok(false) => return Err(refused)
      Ok(true) => start += positions
    }
  }
  Ok(())
}
