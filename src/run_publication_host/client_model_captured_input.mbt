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
  original : ClientLocalNodeModelJournalOriginal,
) -> ClientJournalPhysicalKey {
  {
    namespace_name: "client_runs",
    key: client_request_scope_cid(original.request),
  }
}

///|
/// The fixed input belongs to the Run that has already claimed physical start.
pub fn client_model_captured_input_matches_run(
  original : ClientLocalNodeModelJournalOriginal,
  run_id : String,
  run_definition_cid : String,
  row : ClientJournalPhysicalRow,
  fund : (ClientRunJournalConstruction) -> Result[
    Unit,
    ClientJournalDecodingIssue,
  ],
) -> Bool {
  let definition = original.definition
  @publication.run_definition_run_id(definition) is Ok(actual_id) &&
  actual_id == run_id &&
  @publication.publication_contract_identity(definition) == run_definition_cid &&
  client_model_original_claim(original, row, fund) is Some(current) &&
  !current.cancellation_requested()
}

///|
/// The same durable physical-start claim owns captured inputs and the
/// private evidence produced by that Run.
pub fn client_model_claim_matches_run(
  original : ClientLocalNodeModelJournalOriginal,
  row : ClientJournalPhysicalRow,
  fund : (ClientRunJournalConstruction) -> Result[
    Unit,
    ClientJournalDecodingIssue,
  ],
) -> Bool {
  client_model_original_claim(original, row, fund) is Some(_)
}

///|
fn client_model_original_claim(
  original : ClientLocalNodeModelJournalOriginal,
  row : ClientJournalPhysicalRow,
  fund : (ClientRunJournalConstruction) -> Result[
    Unit,
    ClientJournalDecodingIssue,
  ],
) -> ClientRunJournalEncoding? {
  let { request, definition, publication, .. } = original
  guard row.key == client_request_scope_cid(request) &&
    decode_client_run_journal_row_with_retained_identity(
      row.body,
      request,
      definition,
      require_retained_identity=true,
      before_construction=Some(fund),
    )
    is Ok((current, _, _)) &&
    current.publication_binding == Some(publication.body) &&
    current.dispatch_reserved &&
    current.physical_start_claimed else {
    return None
  }
  Some(current)
}

///|
pub fn client_model_run_evidence_address(
  original : ClientLocalNodeModelJournalOriginal,
  role : String,
  slot : Int32,
) -> String? {
  @publication.model_private_holding_cid(
    original.definition,
    original.publication.authority_cid,
    role,
    slot,
  )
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
/// Use the restored Run's accepted publisher with the same Model journal
/// original used by initial execution.
pub fn ClientLocalNodeValuesPublicationOriginal::model_journal_original(
  self : Self,
  publication : ClientLocalNodeValuesPublicationBinding,
) -> ClientLocalNodeModelJournalOriginal? {
  guard self.model_compiled is Some(compiled) &&
    physical_equal(self.definition, publication.definition) &&
    self.binding == publication.body else {
    return None
  }
  Some({
    compiled,
    request: self.request,
    definition: self.definition,
    publication,
  })
}

///|
/// The Effect companion of the physical start already owns the admitted
/// Definition and compiler. Borrow them for the same Model storage path.
pub fn ClientLocalNodeValuesStartStep::effect_model_journal_original(
  self : Self,
  compiled : ClientCompiledRun,
) -> ClientLocalNodeModelJournalOriginal? {
  let { request, definition, publication, companion, .. } = self.pending
  guard self.physical &&
    companion is Effect(materials) &&
    compiled.compilation is Effects(allowed) &&
    physical_equal(allowed, materials.allowed) &&
    physical_equal(definition, materials.run_definition) &&
    client_compiled_run_has_infers(compiled) else {
    return None
  }
  Some({ compiled, request, definition, publication, })
}

///|
pub fn ClientEffectCaptureOriginal::model_journal_original(
  self : Self,
  compiled : ClientCompiledRun,
) -> ClientLocalNodeModelJournalOriginal? {
  guard compiled.compilation is Effects(allowed) &&
    physical_equal(allowed, self.materials.allowed) &&
    client_compiled_run_has_infers(compiled) else {
    return None
  }
  Some({
    compiled,
    request: self.request,
    definition: self.materials.run_definition,
    publication: self.publication,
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
    @publication.valid_contract_cid(self.run_definition_cid) else {
    return None
  }
  @publication.private_evidence_aad("captured_input", self.cid)
}

///|
pub fn client_model_captured_input_key(
  definition_cid : String,
  input_cid : String,
) -> String {
  "captured-input:" + definition_cid + ":" + input_cid
}
