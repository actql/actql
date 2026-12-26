///|
/// Hold the selected Account and decision metadata across the callback and
/// the whole observation. The Journal itself is returned before calling out.
async fn[T, E] InstalledLocalRuntime::with_read_transfer(
  self : Self,
  connection : @host.ClientLocalConnectionLease?,
  https : (String, () -> Bytes?)?,
  subject : String,
  scope : String?,
  result_name : String?,
  decide : NodeConfiguredSourceDecision,
  refuse : (InstalledLocalRuntimeIssue) -> E,
  observe : async (@installed_host.NativeLocalReadTransfer?) -> Result[T, E],
) -> Result[T, E] {
  guard self.journal is Some(journal) &&
    !(connection is Some(lease) && !lease.is_open()) else {
    return Err(refuse(Adoption(Closed)))
  }
  guard decide.host_answer() is Some(answer) else { return observe(None) }
  guard journal.lend_original_read_metadata() is Some(metadata) else {
    return Err(refuse(Adoption(OriginalResourceScopePending)))
  }
  defer ignore(journal.return_original_read_metadata(metadata))
  let denied = InstalledLocalRuntimeIssue::Adoption(
    Journal(AuthorizationDenied),
  )
  let transfer = match
    self
    .with_installed_source_control_read(
      journal => {
        journal.prepare_read_transfer_in_original_read(
          subject, scope, result_name, https,
        )
      },
      retained_metadata=metadata,
    )
    .bind(reply => reply) {
    Err(AccountChangedInPlace) => return Err(refuse(denied))
    Err(issue) => return Err(refuse(Adoption(issue)))
    Ok(None) => return observe(None)
    Ok(Some(read)) => read
  }
  while transfer.pending() is Some(request) {
    let reply = answer(request)
    guard self.journal is Some(actual) &&
      physical_equal(journal, actual) &&
      !(connection is Some(lease) && !lease.is_open()) else {
      return Err(refuse(denied))
    }
    match
      self
      .with_installed_source_control_read(journal => {
        transfer.receive_in_original_read(journal, reply)
      })
      .bind(result => result) {
      Err(AccountChangedInPlace) => return Err(refuse(denied))
      Err(issue) => return Err(refuse(Adoption(issue)))
      Ok(_) => ()
    }
  }
  observe(Some(transfer))
}

///|
async fn[T, E] InstalledPublicationStatusOwner::with_authorized_run(
  self : Self,
  reference : InstalledLocalRunRef,
  decide : NodeConfiguredSourceDecision,
  refuse : (InstalledLocalRuntimeIssue) -> E,
  observe : async (InstalledPublicationStatusOwner) -> Result[T, E],
) -> Result[T, E] {
  let (original, connection, https) = match self {
    LocalStatus(lease, _) => (lease.original, Some(lease.connection), None)
    ConfiguredHttpsStatus(runtime, principal, account, _) =>
      (runtime, None, Some((principal, account)))
  }
  original.with_read_transfer(
    connection,
    https,
    reference.definition_cid,
    Some(reference.scope),
    None,
    decide,
    refuse,
    transfer => {
      let owner = match self {
        LocalStatus(lease, _) => LocalStatus(lease, transfer)
        ConfiguredHttpsStatus(_, principal, account, _) =>
          ConfiguredHttpsStatus(original, principal, account, transfer)
      }
      observe(owner)
    },
  )
}
