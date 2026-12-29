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
