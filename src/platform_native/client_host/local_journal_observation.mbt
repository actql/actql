///|
/// Lend this adopted Journal to one optional physical observation connection.
/// The installed port sees the selected file only inside this acquisition. The
/// cleanup receiver is retained before opening, including on an unknown reply.
pub fn NativeLocalJournalCapture::lend_observation_journal(
  self : Self,
  open : (String, Int64?, () -> Bool) -> Bool,
  close : () -> Bool,
) -> Bool {
  guard !self.closing &&
    self.original_resources is Some(resources) &&
    self.opening is JournalAcquired(host) &&
    host.combined_adoption is Some(_) &&
    resources.observation_close is None else {
    return false
  }
  guard resources.stage(@arena.HostRead, () => {
      host
      .check_binding_read_prefix(retained_runtime=true)
      .bind(_ => host.check_database_file_original())
    })
    is Ok(_) else {
    return false
  }
  let current = () => {
    !self.closing &&
    host.check_binding_read_prefix(retained_runtime=true) is Ok(_) &&
    host.check_database_file_original() is Ok(_)
  }
  resources.observation_close = Some(close)
  let max_database_bytes = if host.configured_https_policy is Some(_) {
    Some(@host.CONFIGURED_HTTPS_JOURNAL_STORAGE_BYTES)
  } else {
    None
  }
  resources.stage(@arena.HostSqlite, () => {
    Ok(
      open(
        host.session.state_path + "/" + host.session.journal_filename(),
        max_database_bytes,
        current,
      ),
    )
  })
  is Ok(true)
}
