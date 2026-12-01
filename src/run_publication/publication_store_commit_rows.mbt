///|
/// Loan the exact immutable metadata from a fully validated commit view.
/// The trusted Store calls this only in the original physical Write after
/// independently checking payload, deletion, capacity and publisher facts.
/// Material and schemas precede the sole no-overwrite visibility point.
pub fn PublicationCommitPreparation::visit_store_commit_rows(
  self : PublicationCommitPreparation,
  view : PublicationCommitReadView,
  schemas : Array[String],
  visit : (String, String, Bytes, Bool) -> Bool,
) -> Result[Unit, PublicationCommitIssue] {
  let inputs = match self.read_view_inputs(view) {
    Ok(inputs) => inputs
    Err(issue) => return Err(issue)
  }
  let chain = inputs.computation
  if schemas.length() != inputs.bindings.length() {
    return Err(CommitReferenceMismatch("store.schemas"))
  }
  // Validate the entire schema inventory against the already checked
  // binding order before opening its first physical row callback.
  let schema_wires = schemas.copy()
  let schema_cids = []
  for ordinal, schema in schema_wires {
    let binding = inputs.bindings[ordinal]
    guard contract_string(binding, "result_schema_cid") is Some(cid) &&
      validate_result_schema_wire(
        cid,
        schema,
        chain.max_wire_bytes,
        chain.max_nodes,
        chain.max_depth,
      )
      is Ok(_) else {
      return Err(CommitReferenceMismatch("store.schema"))
    }
    schema_cids.push(cid)
  }
  let (key, pointer) = match
    publication_store_index_row(
      inputs.index_entry,
      chain.max_wire_bytes,
      chain.max_nodes,
      chain.max_depth,
    ) {
    Ok(value) => value
    Err(_) => return Err(CommitEncoding)
  }
  let count = match self.view_count(view) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  for ordinal in 0..<count {
    let contract = match self.view_contract(view, ordinal) {
      Ok(value) => value
      Err(issue) => return Err(issue)
    }
    if !visit(
        PUBLICATION_STORE_CONTRACT_NAMESPACE,
        contract.identity,
        @utf8.encode(contract.wire),
        false,
      ) {
      return Err(CommitReferenceMismatch("store.contract"))
    }
  }
  for ordinal, schema in schema_wires {
    if !visit(
        PUBLICATION_STORE_SCHEMA_NAMESPACE,
        schema_cids[ordinal],
        @utf8.encode(schema),
        false,
      ) {
      return Err(CommitReferenceMismatch("store.schema"))
    }
  }
  if self.read_view_inputs(view) is Err(issue) {
    return Err(issue)
  }
  if !visit(PUBLICATION_STORE_INDEX_NAMESPACE, key, pointer, true) {
    return Err(CommitReferenceMismatch("store.index"))
  }
  Ok(())
}
