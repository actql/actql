///|
pub(all) struct ClientModelCapturedInputReceipt {
  owner_id : String
  cid : String
  run_id : String
  run_definition_cid : String
}

///|
pub fn client_model_captured_input_extent(wire : String) -> Int32? {
  let extent : @publication.PrivateEvidenceExtent = @publication.ModelInput
  @scalar.utf8_length_within(wire, extent.limit())
}

///|
pub fn client_model_captured_input_run_key(
  first : ClientLocalNodeValuesFirstWrite,
) -> ClientJournalPhysicalKey {
  {
    namespace_name: "client_runs",
    key: client_request_scope_cid(first.original.request),
  }
}

///|
/// The fixed input belongs to the Run that has already claimed physical start.
pub fn client_model_captured_input_matches_run(
  first : ClientLocalNodeValuesFirstWrite,
  run_id : String,
  run_definition_cid : String,
  row : ClientJournalPhysicalRow,
  fund : (ClientRunJournalConstruction) -> Result[
    Unit,
    ClientJournalDecodingIssue,
  ],
) -> Bool {
  let { request, definition, infer_materials, .. } = first.original
  infer_materials is Some(_) &&
  row.key == client_request_scope_cid(request) &&
  @publication.run_definition_run_id(definition) is Ok(actual_id) &&
  actual_id == run_id &&
  @publication.publication_contract_identity(definition) == run_definition_cid &&
  decode_client_run_journal_row_with_retained_identity(
    row.body,
    request,
    definition,
    require_retained_identity=true,
    before_construction=Some(fund),
  )
  is Ok((current, _, _)) &&
  current.publication_binding == Some(first.publication.body) &&
  current.dispatch_reserved &&
  current.physical_start_claimed &&
  !current.cancellation_requested()
}

///|
pub fn client_model_captured_input_receipt(
  run_id : String,
  run_definition_cid : String,
  body : Bytes,
) -> ClientModelCapturedInputReceipt {
  {
    owner_id: "model-" + run_id,
    cid: "sha256:" + @sha.hex(body),
    run_id,
    run_definition_cid,
  }
}

///|
pub fn ClientModelCapturedInputReceipt::aad(self : Self) -> Bytes? {
  guard self.owner_id == "model-" + self.run_id &&
    @publication.valid_contract_cid(self.cid) &&
    @publication.private_evidence_aad("captured_input", self.run_definition_cid)
    is Some(aad) else {
    return None
  }
  Some(aad + b"\x00" + @utf8.encode(self.run_id))
}
