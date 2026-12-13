///|
struct PublicationCommitStoreRows {
  preparation : PublicationCommitPreparation
  view : PublicationCommitReadView
  schemas : Array[(String, Bytes)]
}

///|
/// Empty inventories may complete only on the admitted final Effect chain.
pub fn PublicationCommitPreparation::effect_without_results(
  self : Self,
  view : PublicationCommitReadView,
) -> Bool {
  guard self.read_view_inputs(view) is Ok(inputs) &&
    self.checked_effectful_receipt is Some(receipt) &&
    physical_equal(receipt, inputs.computation.receipt) else {
    return false
  }
  inputs.bindings.is_empty() && inputs.computation.definitions.is_empty()
}

///|
pub fn PublicationCommitStoreRows::effect_without_results(self : Self) -> Bool {
  self.preparation.effect_without_results(self.view)
}

///|
/// Borrow the single retention contract issued for the captured results.
pub fn PublicationCommitStoreRows::captured_result_retention(
  self : Self,
  accepts_policy : (String) -> Bool,
) -> Result[PublicationContract, CommittedPublicationIssue] {
  let inputs = self.preparation.read_view_inputs(self.view)
  guard inputs is Ok(original) &&
    original.retentions is [retention] &&
    contract_string(retention, "effective_data_policy_cid") is Some(policy) &&
    accepts_policy(policy) else {
    return Err(CommittedPublicationRetention)
  }
  Ok(retention)
}

///|
/// Emit admitted contracts and schemas before the visibility point. The
/// Store retains each immutable row using its own physical write scope.
pub fn[E] retain_publication_store_materials(
  contracts : Int32,
  contract_at : (Int32) -> Result[PublicationContract, E],
  schemas : Int32,
  schema_at : (Int32) -> Result[(String, Bytes), E],
  retain : (PublicationStoreWindowKind, String, Bytes) -> Result[Unit, E],
  retain_contract? : (PublicationContract) -> Result[Bool, E],
) -> Result[Unit, E] {
  for ordinal in 0..<contracts {
    let contract = match contract_at(ordinal) {
      Ok(contract) => contract
      Err(issue) => return Err(issue)
    }
    if retain_contract is Some(write) {
      match write(contract) {
        Ok(true) => continue
        Ok(false) => ()
        Err(issue) => return Err(issue)
      }
    }
    if retain(
        ContractWire,
        contract.identity,
        @utf8.encode(publication_contract_json(contract)),
      )
      is Err(issue) {
      return Err(issue)
    }
  }
  for ordinal in 0..<schemas {
    let (cid, body) = match schema_at(ordinal) {
      Ok(row) => row
      Err(issue) => return Err(issue)
    }
    if retain(ResultSchemaWire, cid, body) is Err(issue) {
      return Err(issue)
    }
  }
  Ok(())
}

///|
/// Check schema wires against the caller's admitted schema limits. Keep the
/// authenticated rows with their live view for the Write and its read-back.
pub fn PublicationCommitPreparation::prepare_store_commit_rows(
  self : PublicationCommitPreparation,
  view : PublicationCommitReadView,
  schemas : Array[String],
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[PublicationCommitStoreRows, PublicationCommitIssue] {
  self.prepare_store_commit_rows_observing(
    view,
    schemas,
    max_wire_bytes,
    max_nodes,
    max_depth,
    Array::length,
    Array::at,
  )
}

///|
/// The Node Store borrows its schema wires throughout the same checked view.
pub fn PublicationCommitPreparation::prepare_store_commit_rows_from_fixed_schemas(
  self : PublicationCommitPreparation,
  view : PublicationCommitReadView,
  schemas : FixedArray[String],
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[PublicationCommitStoreRows, PublicationCommitIssue] {
  self.prepare_store_commit_rows_observing(
    view,
    schemas,
    max_wire_bytes,
    max_nodes,
    max_depth,
    FixedArray::length,
    FixedArray::at,
  )
}

///|
fn[S] PublicationCommitPreparation::prepare_store_commit_rows_observing(
  self : PublicationCommitPreparation,
  view : PublicationCommitReadView,
  schemas : S,
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  schema_count : (S) -> Int32,
  schema_at : (S, Int32) -> String,
) -> Result[PublicationCommitStoreRows, PublicationCommitIssue] {
  let inputs = match self.read_view_inputs(view) {
    Ok(inputs) => inputs
    Err(issue) => return Err(issue)
  }
  let count = schema_count(schemas)
  if count != inputs.bindings.length() {
    return Err(CommitReferenceMismatch("store.schemas"))
  }
  let rows = []
  for ordinal in 0..<count {
    let schema = schema_at(schemas, ordinal)
    let binding = inputs.bindings[ordinal]
    guard contract_string(binding, "result_schema_cid") is Some(cid) &&
      validate_result_schema_wire(
        cid, schema, max_wire_bytes, max_nodes, max_depth,
      )
      is Ok(_) else {
      return Err(CommitReferenceMismatch("store.schema"))
    }
    rows.push((cid, @utf8.encode(schema)))
  }
  Ok({ preparation: self, view, schemas: rows, })
}

///|
/// The trusted Store visits material and schemas before the sole no-overwrite
/// visibility point, after checking payload, deletion, capacity and publisher.
pub fn[E] PublicationCommitStoreRows::visit(
  self : PublicationCommitStoreRows,
  invalid : (PublicationCommitIssue) -> E,
  visit : (PublicationStoreWindowKind, String, Bytes) -> Result[Unit, E],
) -> Result[Unit, E] {
  let preparation = self.preparation
  let view = self.view
  let inputs = match preparation.read_view_inputs(view) {
    Ok(inputs) => inputs
    Err(issue) => return Err(invalid(issue))
  }
  let chain = inputs.computation
  let (key, pointer) = match
    publication_store_index_row(
      inputs.index_entry,
      chain.max_wire_bytes,
      chain.max_nodes,
      chain.max_depth,
    ) {
    Ok(value) => value
    Err(_) => return Err(invalid(CommitEncoding))
  }
  if self.visit_materials(invalid, visit) is Err(issue) {
    return Err(issue)
  }
  if preparation.read_view_inputs(view) is Err(issue) {
    return Err(invalid(issue))
  }
  visit(ScopeIndexPointer, key, pointer)
}

///|
fn[E] PublicationCommitStoreRows::visit_materials(
  self : PublicationCommitStoreRows,
  invalid : (PublicationCommitIssue) -> E,
  visit : (PublicationStoreWindowKind, String, Bytes) -> Result[Unit, E],
  retain_contract? : (PublicationContract) -> Result[Bool, E],
) -> Result[Unit, E] {
  let preparation = self.preparation
  let view = self.view
  let count = match preparation.view_count(view) {
    Ok(value) => value
    Err(issue) => return Err(invalid(issue))
  }
  retain_publication_store_materials(
    count,
    ordinal => preparation.view_contract(view, ordinal).map_err(invalid),
    self.schemas.length(),
    ordinal => Ok(self.schemas[ordinal]),
    visit,
    retain_contract?,
  )
}
