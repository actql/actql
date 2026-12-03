///|
/// Select the already adopted SDK receiver for this exact original Result.
/// The existing stdout selection remains the independent presentation check.
pub fn NativeLocalReadPolicyBinding::for_sdk_table(
  self : NativeLocalReadPolicyBinding,
  policy : NativeLocalRunPolicyBinding,
) -> Result[NativeLocalReadPolicyBinding, NativeLocalReadBindingIssue] {
  guard self.capture is Some(_) &&
    self.run_policy_original is Some(_) &&
    self.selection.sink == Stdout &&
    self.table_stdout is None &&
    self.material_receiver is None &&
    self.file_destination is None &&
    self.file.name == policy.read_file.name &&
    self.file.body == policy.read_file.body &&
    self.scope == policy.scope &&
    physical_equal(self.host, policy.host) &&
    policy.sdk_read is Some(sdk) &&
    self.selection.result_names is [name] &&
    @publication.local_sdk_result_read_selection_accepts_name(sdk, name) else {
    return Err(SelectionMismatch)
  }
  let (principal, connection, purpose, _, format, bytes, uses) = @publication.local_sdk_result_read_selection_parameters(
    sdk,
  )
  let cid = @publication.local_sdk_result_read_selection_cid(sdk)
  guard principal == self.principal &&
    connection == self.connection &&
    cid == policy.read_selection_cid &&
    cid == self.file.content_cid &&
    purpose == "python-local-read" &&
    format == "jsonl" &&
    uses == 1 &&
    bytes > 0 &&
    bytes <= self.selection.max_bytes &&
    @publication.local_sdk_result_read_selection_uses_installed_result_authority(
      sdk,
    ) ==
    self.installed_original_result_read_selected() else {
    return Err(SelectionMismatch)
  }
  self
  .require_current()
  .map(_ => {
    ..self,
    selection: {
      ..self.selection,
      purpose,
      formats: [format],
      sink: SDKRows,
      max_bytes: bytes,
      max_uses: uses,
    },
    selection_cid: cid,
    table_stdout: Some((self, sdk)),
  })
}

///|
/// Admit the actual same-Store material workspace after current independent
/// Account and selected Material policy checks. The resulting opaque receiver
/// still cannot open a payload without the ordinary read admission/session.
pub fn NativeLocalReadPolicyBinding::prepare_material_receiver(
  self : NativeLocalReadPolicyBinding,
  original : @host.ClientRequestIdentity,
  store : @publication_store.Store,
  request : @result_access.NativeResultAccessRequest,
  receiver_cid : String,
  observed_at : String,
  max_rows : Int32,
  max_row_bytes : Int32,
  max_fields : Int32,
  chunk_bytes : Int32,
) -> Result[
  @result_access.NativeResultMaterialReceiver,
  NativeLocalReadBindingIssue,
] {
  let selected = match self.selection.sink {
    Material => self.selection.purpose == "cli-table"
    SDKRows =>
      self.table_stdout is Some(_) &&
      self.selection.purpose == "python-local-read" &&
      store.uses_stamped_publication_reads()
    _ => false
  }
  if !selected ||
    self.material_receiver is Some(_) ||
    self.material_original is Some(_) ||
    self.selection.max_uses != 1 {
    return Err(MaterialUnavailable)
  }
  let (facts, policy_cid) = match
    self.prepare_destination_facts(original, store, request, observed_at) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let policy_cids = match
    self.selected_policy_cids(original, facts, policy_cid) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let receiver = match
    @result_access.prepare_native_result_material_receiver(
      store,
      request,
      receiver_cid,
      self.selection.max_bytes,
      max_rows,
      max_row_bytes,
      max_fields,
      chunk_bytes,
      8192,
      64,
      policy_cids,
    ) {
    Ok(value) => value
    Err(_) => return Err(MaterialUnavailable)
  }
  // Retain before the final fallible current check. No replacement workspace
  // or read attempt is constructed by a failed return or cleanup retry.
  self.material_receiver = Some(receiver)
  let identity = receiver.identity()
  self.material_original = Some({
    receiver_cid: identity.receiver_cid,
    result_schema_cid: identity.result_schema_cid,
    ordering_evidence_cid: identity.ordering_evidence_cid,
  })
  self.require_request(original, facts).map(_ => receiver)
}
