///|
pub(all) enum NativeLocalCancellationPublicationIssue {
  Installation(NativeClientRunJournalIssue)
  Binding(NativeLocalAdoptionIssue)
}

///|
/// Select cancellation for the original Run on its already opened Store.
pub fn NativeLocalJournalCapture::bind_original_cancellation_publication(
  self : Self,
  principal : String,
  connection : String,
  request : @host.ClientRequestIdentity,
  store : @publication_store.Store,
  namespace_id : String,
  max_wire_bytes : Int32,
  https_write~ : NativeLocalConfiguredHttpsWrite? = None,
) -> Result[Unit, NativeLocalCancellationPublicationIssue] {
  install_native_client_cancellation_publication(
    store, namespace_id, max_wire_bytes, 8192, 64,
  )
  .map_err(issue => NativeLocalCancellationPublicationIssue::Installation(issue))
  .bind(publication => {
    self
    .bind_installed_publication_in_original_read(
      principal,
      connection,
      request,
      publication,
      https_write~,
    )
    .map_err(issue => NativeLocalCancellationPublicationIssue::Binding(issue))
  })
}

///|
/// Bind only the original admitted Run under the same captured Submit Account
/// and actual Journal transaction, before first start. No Store/read grant is
/// issued and a different retained binding is not replaced.
pub fn NativeLocalJournalCapture::bind_installed_publication_in_original_read(
  self : NativeLocalJournalCapture,
  principal : String,
  connection : String,
  request : @host.ClientRequestIdentity,
  publication : NativeClientCancellationPublication,
  https_write~ : NativeLocalConfiguredHttpsWrite? = None,
) -> Result[Unit, NativeLocalAdoptionIssue] {
  self.with_current_adoption_material_in_original_read((
    host,
    _material,
    operations,
  ) => {
    let authority = match
      self.original_publication_submit_authority(
        host, principal, connection, request, https_write,
      ) {
      Ok(value) => value
      Err(issue) => return Err(Journal(issue))
    }
    host.journal
    .bind_installed_publication_with_operations(
      request,
      publication,
      () => authority.current_for(host.journal, request),
      operations,
    )
    .map_err(issue => Journal(issue))
  })
}

///|
/// Retain an actual Store observation from this same original publisher. The
/// existing independent RunRead Account, reference/request join, CAS and
/// terminal current checks remain with their existing Owners.
pub fn NativeLocalJournalCapture::retain_observed_run_state_in_original_read(
  self : NativeLocalJournalCapture,
  principal : String,
  connection : String,
  reference : NativeClientSubmissionReference,
  request : @host.ClientRequestIdentity,
  observed : NativeLocalObservedRunState,
  now : Double,
) -> Result[NativeClientSavedRunState, NativeLocalAdoptionIssue] {
  self.retain_run_state_on_capture(
    principal,
    connection,
    reference,
    request,
    observed,
    now,
    None,
  )
}

///|
fn NativeLocalJournalCapture::retain_run_state_on_capture(
  self : NativeLocalJournalCapture,
  principal : String,
  connection : String,
  reference : NativeClientSubmissionReference,
  request : @host.ClientRequestIdentity,
  observed : NativeLocalObservedRunState,
  now : Double,
  settlement : NativeLocalEffectPublicationSettlement?,
) -> Result[NativeClientSavedRunState, NativeLocalAdoptionIssue] {
  guard observed.publisher.authority.capture is Some(capture) &&
    physical_equal(capture, self) &&
    observed.publisher.operation is Some(operation) &&
    physical_equal(operation.receiver.capture, self) else {
    return Err(Journal(ForeignRun))
  }
  self.with_current_adoption_material_in_original_read((
    host,
    _material,
    operations,
  ) => {
    host
    .retain_submitted_run_state_with_operations(
      self.crypto,
      principal,
      connection,
      reference,
      request,
      observed,
      now,
      operations~,
      capture=Some(self),
      settlement~,
    )
    .map_err(issue => Journal(issue))
  })
}
