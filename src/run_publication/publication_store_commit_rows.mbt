///|
struct PublicationCommitStoreRows {
  preparation : PublicationCommitPreparation
  view : PublicationCommitReadView
  schemas : Array[(String, Bytes)]
}

///|
/// Emit admitted contracts and schemas before the visibility point. The
/// Store retains each immutable row using its own physical write scope.
pub fn[E] retain_publication_store_materials(
  contracts : Int32,
  contract_at : (Int32) -> Result[PublicationContract, E],
  schemas : Int32,
  schema_at : (Int32) -> Result[(String, Bytes), E],
  retain : (String, String, Bytes) -> Result[Unit, E],
) -> Result[Unit, E] {
  for ordinal in 0..<contracts {
    if contract_at(ordinal).bind(contract => {
        retain(
          PUBLICATION_STORE_CONTRACT_NAMESPACE,
          contract.identity,
          @utf8.encode(contract.wire),
        )
      })
      is Err(issue) {
      return Err(issue)
    }
  }
  for ordinal in 0..<schemas {
    if schema_at(ordinal).bind(row => {
        let (cid, body) = row
        retain(PUBLICATION_STORE_SCHEMA_NAMESPACE, cid, body)
      })
      is Err(issue) {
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
pub fn PublicationCommitStoreRows::visit(
  self : PublicationCommitStoreRows,
  visit : (String, String, Bytes, Bool) -> Bool,
) -> Result[Unit, PublicationCommitIssue] {
  let preparation = self.preparation
  let view = self.view
  let inputs = match preparation.read_view_inputs(view) {
    Ok(inputs) => inputs
    Err(issue) => return Err(issue)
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
    Err(_) => return Err(CommitEncoding)
  }
  let count = match preparation.view_count(view) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  if retain_publication_store_materials(
      count,
      ordinal => preparation.view_contract(view, ordinal),
      self.schemas.length(),
      ordinal => Ok(self.schemas[ordinal]),
      (namespace_name, cid, body) => {
        if visit(namespace_name, cid, body, false) {
          Ok(())
        } else {
          let target = if namespace_name == PUBLICATION_STORE_CONTRACT_NAMESPACE {
            "store.contract"
          } else {
            "store.schema"
          }
          Err(CommitReferenceMismatch(target))
        }
      },
    )
    is Err(issue) {
    return Err(issue)
  }
  if preparation.read_view_inputs(view) is Err(issue) {
    return Err(issue)
  }
  if !visit(PUBLICATION_STORE_INDEX_NAMESPACE, key, pointer, true) {
    return Err(CommitReferenceMismatch("store.index"))
  }
  Ok(())
}
