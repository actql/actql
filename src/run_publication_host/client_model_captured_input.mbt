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
  let definition = first.original.definition
  @publication.run_definition_run_id(definition) is Ok(actual_id) &&
  actual_id == run_id &&
  @publication.publication_contract_identity(definition) == run_definition_cid &&
  client_model_original_claim(first, row, fund) is Some(current) &&
  !current.cancellation_requested()
}

///|
/// The same durable physical-start claim owns captured inputs and the
/// private evidence produced by that Run.
pub fn client_model_claim_matches_run(
  first : ClientLocalNodeValuesFirstWrite,
  row : ClientJournalPhysicalRow,
  fund : (ClientRunJournalConstruction) -> Result[
    Unit,
    ClientJournalDecodingIssue,
  ],
) -> Bool {
  client_model_original_claim(first, row, fund) is Some(_)
}

///|
fn client_model_original_claim(
  first : ClientLocalNodeValuesFirstWrite,
  row : ClientJournalPhysicalRow,
  fund : (ClientRunJournalConstruction) -> Result[
    Unit,
    ClientJournalDecodingIssue,
  ],
) -> ClientRunJournalEncoding? {
  let { request, definition, infer_materials, .. } = first.original
  guard infer_materials is Some(_) &&
    row.key == client_request_scope_cid(request) &&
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
    current.physical_start_claimed else {
    return None
  }
  Some(current)
}

///|
pub fn client_model_run_evidence_address(
  first : ClientLocalNodeValuesFirstWrite,
  role : String,
  slot : Int32,
) -> String? {
  guard first.original.infer_materials is Some(_) else { return None }
  @publication.model_private_holding_cid(
    first.original.definition,
    first.publication.authority_cid,
    role,
    slot,
  )
}

///|
pub fn client_model_definition_is_original(
  first : ClientLocalNodeValuesFirstWrite,
  definition : @publication.PublicationContract,
) -> Bool {
  first.original.infer_materials is Some(_) &&
  physical_equal(first.original.definition, definition)
}

///|
pub struct ClientLocalNodeModelJournalOriginal {
  compiled : ClientCompiledRun
  request : ClientRequestIdentity
  definition : @publication.PublicationContract
  publication : ClientLocalNodeValuesPublicationBinding
}

///|
/// The first Write already matched the retained compiler and Run definition.
pub fn client_model_journal_original(
  first : ClientLocalNodeValuesFirstWrite,
) -> ClientLocalNodeModelJournalOriginal? {
  guard first.original.infer_materials is Some(original) else { return None }
  Some({
    compiled: original.compiled,
    request: original.request,
    definition: original.definition,
    publication: first.publication,
  })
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
