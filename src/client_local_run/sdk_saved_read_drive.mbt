///|
/// Select the complete bounded SDK body window before any physical copy.
/// Request positions have three u32 extents; the shared physical port owns
/// response geometry. The adapter still funds its own transport buffers.
pub fn local_sdk_ordered_body_window(
  coordinates : Array[(String, String, Int32)],
) -> (FixedArray[@host.ClientJournalPhysicalBodyTarget], Int32, Int32)? {
  let mut request_bytes = 0
  let mut key_bytes = 0L
  let mut body_bytes = 0L
  for (namespace_name, key, extent) in coordinates {
    guard extent >= 0 && extent <= 524288 else { return None }
    let table_size = @utf8.encode(namespace_name).length()
    let key_size = @utf8.encode(key).length()
    let request_extent = 12L + table_size.to_int64() + key_size.to_int64()
    guard request_extent <= (8192 - request_bytes).to_int64() else {
      return None
    }
    request_bytes += request_extent.to_int()
    key_bytes += key_size.to_int64()
    body_bytes += extent.to_int64()
  }
  guard @host.client_journal_physical_body_response_extent(
      coordinates.length(),
      key_bytes,
      body_bytes,
    )
    is Some(response_bytes) &&
    response_bytes <= 524288L else {
    return None
  }
  let targets : FixedArray[@host.ClientJournalPhysicalBodyTarget] = FixedArray::makei(
    coordinates.length(),
    index => {
      let (namespace_name, key, extent) = coordinates[index]
      { key: { namespace_name, key, }, max_body_bytes: extent.to_int64(), }
    },
  )
  Some((targets, request_bytes, response_bytes.to_int()))
}

///|
/// Lend one ordered physical window within the caller's synchronous operation.
/// No body is acquired until its first intended key is requested. Keep the
/// first load outcome even after a refusal. The leading namespace, when
/// selected, has its own physical reader and does not advance the body cursor.
pub fn[E] local_sdk_ordered_body_reader(
  targets : FixedArray[@host.ClientJournalPhysicalBodyTarget],
  load : () -> Result[FixedArray[Result[@host.ClientJournalPhysicalRow?, E]], E],
  unavailable : E,
  leading~ : (String, (String) -> Result[@host.ClientJournalPhysicalRow?, E])? = None,
) -> (String, String) -> Result[@host.ClientJournalPhysicalRow?, E] {
  let mut window = None
  let mut ordinal = 0
  (namespace_name, key) => {
    if window is None && leading is Some((name, read)) && name == namespace_name {
      return read(key)
    }
    guard ordinal < targets.length() &&
      targets[ordinal].key.namespace_name == namespace_name &&
      targets[ordinal].key.key == key else {
      return Err(unavailable)
    }
    let observed = match window {
      Some(observed) => observed
      None => {
        let observed = load()
        window = Some(observed)
        observed
      }
    }
    match observed {
      Err(issue) => Err(issue)
      Ok(rows) => {
        guard ordinal < rows.length() else { return Err(unavailable) }
        let row = rows[ordinal]
        ordinal += 1
        row
      }
    }
  }
}
