///|
fn client_journal_read_stamp_word(word : Double) -> UInt32? {
  guard word >= 0.0 && word <= 4294967295.0 else { return None }
  let integer = word.to_uint()
  if integer.to_double() == word {
    Some(integer)
  } else {
    None
  }
}

///|
fn client_journal_read_stamp_identity(
  device_low : Double,
  device_high : Double,
  inode_low : Double,
  inode_high : Double,
) -> @publication_host.ClientJournalPhysicalDatabaseIdentity? {
  guard client_journal_read_stamp_word(device_low) is Some(device_low) &&
    client_journal_read_stamp_word(device_high) is Some(device_high) &&
    client_journal_read_stamp_word(inode_low) is Some(inode_low) &&
    client_journal_read_stamp_word(inode_high) is Some(inode_high) else {
    return None
  }
  Some({
    device: @publication_host.client_journal_physical_join_word64({
      low: device_low,
      high: device_high,
    }),
    inode: @publication_host.client_journal_physical_join_word64({
      low: inode_low,
      high: inode_high,
    }),
  })
}

///|
#export_name("clientBindJournalPhysicalConnection")
pub fn client_bind_journal_physical_connection(
  device_low : Double,
  device_high : Double,
  inode_low : Double,
  inode_high : Double,
) -> Result[@publication_host.ClientJournalPhysicalConnection, Unit] {
  guard client_journal_read_stamp_identity(
      device_low, device_high, inode_low, inode_high,
    )
    is Some(identity) else {
    return Err(())
  }
  Ok(@publication_host.bind_client_journal_physical_connection(identity))
}

///|
#export_name("clientObserveJournalPhysicalReadStamp")
pub fn client_observe_journal_physical_read_stamp(
  original : @publication_host.ClientJournalPhysicalConnection,
  device_low : Double,
  device_high : Double,
  inode_low : Double,
  inode_high : Double,
  data_version_raw : Double,
) -> Result[@publication_host.ClientJournalPhysicalReadStamp, Unit] {
  guard data_version_raw >= -2147483648.0 && data_version_raw <= 2147483647.0 else {
    return Err(())
  }
  let raw = data_version_raw.to_int64()
  guard raw.to_double() == data_version_raw &&
    @publication_host.client_journal_physical_data_version(raw)
    is Some(data_version) &&
    client_journal_read_stamp_identity(
      device_low, device_high, inode_low, inode_high,
    )
    is Some(identity) &&
    original.observe_read_stamp(identity, data_version) is Some(stamp) else {
    return Err(())
  }
  Ok(stamp)
}
