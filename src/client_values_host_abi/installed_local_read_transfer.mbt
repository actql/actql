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
  let loan = match
    self.acquire_read_transfer(
      connection, https, subject, scope, result_name, decide,
    ) {
    Ok(value) => value
    Err(issue) => return Err(refuse(issue))
  }
  defer ignore(loan.release())
  observe(loan.transfer)
}

///|
priv struct InstalledLocalReadLoan {
  journal : @installed_host.NativeLocalJournalCapture
  metadata : @installed_host.NativeLocalReadMetadata?
  transfer : @installed_host.NativeLocalReadTransfer?
}

///|
fn InstalledLocalReadLoan::release(self : Self) -> Bool {
  match self.metadata {
    Some(metadata) => self.journal.return_original_read_metadata(metadata)
    None => true
  }
}

///|
fn installed_read_return_result(
  returned : Bool,
) -> Result[Unit, InstalledLocalRuntimeIssue] {
  if returned {
    Ok(())
  } else {
    Err(Adoption(OriginalResourceScopePending))
  }
}

///|
async fn InstalledLocalRuntime::acquire_read_transfer(
  self : Self,
  connection : @host.ClientLocalConnectionLease?,
  https : (String, () -> Bytes?)?,
  subject : String,
  scope : String?,
  result_name : String?,
  decide : NodeConfiguredSourceDecision,
) -> Result[InstalledLocalReadLoan, InstalledLocalRuntimeIssue] noraise {
  guard self.journal is Some(journal) &&
    !(connection is Some(lease) && !lease.is_open()) else {
    return Err(Adoption(Closed))
  }
  guard decide.host_answer() is Some(answer) else {
    return Ok({ journal, metadata: None, transfer: None, })
  }
  guard journal.lend_original_read_metadata() is Some(metadata) else {
    return Err(Adoption(OriginalResourceScopePending))
  }
  let mut return_on_exit = true
  defer (if return_on_exit {
    ignore(journal.return_original_read_metadata(metadata))
  })
  let result = self.select_read_transfer(
    journal, connection, https, subject, scope, result_name, metadata, answer,
  )
  return_on_exit = false
  match result {
    Ok(transfer) => Ok({ journal, metadata: Some(metadata), transfer, })
    Err(issue) =>
      installed_operation_with_return(
        Err(issue),
        installed_read_return_result(
          journal.return_original_read_metadata(metadata),
        ),
      )
  }
}

///|
async fn InstalledLocalRuntime::select_read_transfer(
  self : Self,
  journal : @installed_host.NativeLocalJournalCapture,
  connection : @host.ClientLocalConnectionLease?,
  https : (String, () -> Bytes?)?,
  subject : String,
  scope : String?,
  result_name : String?,
  metadata : @installed_host.NativeLocalReadMetadata,
  answer : @installed_host.NativeLocalSourceHostAnswer,
) -> Result[
  @installed_host.NativeLocalReadTransfer?,
  InstalledLocalRuntimeIssue,
] noraise {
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
    Err(AccountChangedInPlace) => return Err(denied)
    Err(issue) => return Err(Adoption(issue))
    Ok(None) => return Ok(None)
    Ok(Some(read)) => read
  }
  while transfer.pending() is Some(request) {
    let reply = answer(request)
    guard self.journal is Some(actual) &&
      physical_equal(journal, actual) &&
      !(connection is Some(lease) && !lease.is_open()) else {
      return Err(denied)
    }
    match
      self
      .with_installed_source_control_read(journal => {
        transfer.receive_in_original_read(journal, reply)
      })
      .bind(result => result) {
      Err(AccountChangedInPlace) => return Err(denied)
      Err(issue) => return Err(Adoption(issue))
      Ok(_) => ()
    }
  }
  Ok(Some(transfer))
}

///|
async fn[T, E] InstalledPublicationStatusOwner::with_authorized_run(
  self : Self,
  reference : InstalledLocalRunRef,
  decide : NodeConfiguredSourceDecision,
  refuse : (InstalledLocalRuntimeIssue) -> E,
  observe : async (InstalledPublicationStatusOwner) -> Result[T, E],
) -> Result[T, E] {
  let (original, connection, https) = self.read_authorization_context()
  original.with_read_transfer(
    connection,
    https,
    reference.definition_cid,
    Some(reference.scope),
    None,
    decide,
    refuse,
    transfer => observe(self.with_selected_transfer(transfer)),
  )
}

///|
fn InstalledPublicationStatusOwner::read_authorization_context(
  self : Self,
) -> (
  InstalledLocalRuntime,
  @host.ClientLocalConnectionLease?,
  (String, () -> Bytes?)?,
) {
  match self {
    LocalStatus(lease, _) => (lease.original, Some(lease.connection), None)
    ConfiguredHttpsStatus(runtime, principal, account, _) =>
      (runtime, None, Some((principal, account)))
  }
}

///|
fn InstalledPublicationStatusOwner::with_selected_transfer(
  self : Self,
  transfer : @installed_host.NativeLocalReadTransfer?,
) -> Self {
  match self {
    LocalStatus(lease, _) => LocalStatus(lease, transfer)
    ConfiguredHttpsStatus(original, principal, account, _) =>
      ConfiguredHttpsStatus(original, principal, account, transfer)
  }
}
