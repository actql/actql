///|
/// This binding retains the original Run and selected installer role. The
/// fact chooses the recheck route and never supplies a current decision.
pub fn NativeLocalReadPolicyBinding::installed_original_result_read_selected(
  self : NativeLocalReadPolicyBinding,
) -> Bool {
  self.account_purpose is InstalledOriginalResultRead(_, _)
}

///|
/// Check the exact admitted selection for a delivery lookup before any sink
/// opens. Receiver custody is checked separately when the delivery starts.
pub fn NativeLocalReadPolicyBinding::authorize_selected_result_lookup(
  self : NativeLocalReadPolicyBinding,
  original : @host.ClientRequestIdentity,
  request : @result_access.NativeResultAccessRequest,
  observed_at : String,
) -> Result[Unit, NativeLocalReadBindingIssue] {
  if !self.installed_original_result_read_selected() {
    return Err(SelectionMismatch)
  }
  self.require_request_selection(original, request, observed_at)
}

///|
/// Check the current explicit selection before the existing Result owner
/// resolves a payload. Possession of an attempt or a saved grant is not allow.
pub fn NativeLocalReadPolicyBinding::authorize_read_request(
  self : NativeLocalReadPolicyBinding,
  original : @host.ClientRequestIdentity,
  request : @result_access.NativeResultAccessRequest,
  observed_at : String,
  max_output_bytes~ : Int64? = None,
) -> Result[Unit, NativeLocalReadBindingIssue] {
  self
  .read_authorized_run(original, request, observed_at, max_output_bytes~)
  .map(_ => ())
}

///|
fn NativeLocalReadPolicyBinding::read_authorized_run(
  self : NativeLocalReadPolicyBinding,
  original : @host.ClientRequestIdentity,
  request : @result_access.NativeResultAccessRequest,
  observed_at : String,
  max_output_bytes~ : Int64? = None,
) -> Result[NativeClientRunRecord, NativeLocalReadBindingIssue] {
  let facts : @result_access.NativeResultReadFacts = {
    request,
    public_index_entry_cid: "",
    result_manifest_cid: "",
    result_artifact_cid: "",
    result_definition_cid: "",
    material_generation_cid: "",
    observed_at,
  }
  fn resolve(
    authorize : () -> Result[Unit, NativeLocalReadBindingIssue],
    reads : NativeClientJournalReadAccess?,
  ) -> Result[NativeClientRunRecord, NativeLocalReadBindingIssue] {
    if max_output_bytes is Some(limit) &&
      (limit < 1 || limit > self.selection.max_bytes) {
      return Err(SelectionMismatch)
    }
    if self.require_receiver(facts).bind(_ => authorize()) is Err(issue) {
      return Err(issue)
    }
    let record = match
      self.host.journal.lookup_with_reads(original, true, reads~) {
      Ok(Retained(value)) => value
      Ok(UnresolvedHistory) => return Err(Journal(CustodyLost))
      Err(issue) => return Err(Journal(issue))
    }
    if @publication.publication_contract_identity(record.definition) !=
      request.run_definition_cid {
      return Err(Journal(ForeignRun))
    }
    self.require_receiver(facts).map(_ => record)
  }
  match self.capture {
    None =>
      resolve(
        () => self.require_request_selection(original, request, observed_at),
        None,
      )
    Some(capture) =>
      read_binding_with_material_in_original_read(capture, (
        host,
        material,
        operations,
      ) => {
        guard physical_equal(host, self.host) else {
          return Err(SelectionMismatch)
        }
        read_binding_in_journal_snapshot(host.journal, operations.reads, () => {
          resolve(
            () => {
              self.require_request_in_snapshot(
                original,
                request,
                observed_at,
                material,
                operations.reads,
              )
            },
            Some(operations.reads),
          )
        })
      })
  }
}

///|
/// Authorize the table's stdout selection before its material delivery starts.
pub fn NativeLocalReadPolicyBinding::authorize_table_output_at_start(
  self : NativeLocalReadPolicyBinding,
  original : @host.ClientRequestIdentity,
  request : @result_access.NativeResultAccessRequest,
  observed_at : String,
) -> Result[Unit, NativeLocalReadBindingIssue] {
  guard self.material_receiver is Some(_) else {
    return Err(AuthorizationDenied)
  }
  match (self.selection.sink, self.table_stdout) {
    (Material, None) if self.selection.purpose == "cli-table" => Ok(())
    (SDKRows, Some((stdout, _))) =>
      stdout.authorize_read_request(
        original,
        { ..request, purpose: stdout.selection.purpose, },
        observed_at,
        max_output_bytes=Some(self.selection.max_bytes),
      )
    _ => Err(AuthorizationDenied)
  }
}
