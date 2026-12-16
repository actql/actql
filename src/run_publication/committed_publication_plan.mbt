///|
/// The same live validated preparation and admitted schema rows as the
/// existing commit. This plan can offer rows but cannot make them visible.
struct CommittedPublicationPlan {
  original : PublicationCommitStoreRows
  head : CommittedPublicationHead
  head_row : (String, Bytes)
  limits : CommittedPublicationLimits
}

///|
/// Exact row expectations for the just-staged attempt. Only the approved
/// original inputs are retained, with no Store or publisher authority.
struct CommittedPublicationConfirmation {
  inputs : PublicationCommitInputs
  schemas : Array[(String, Bytes)]
  head : CommittedPublicationHead
  head_row : (String, Bytes)
  limits : CommittedPublicationLimits
}

///|
/// Admission does not hold the live publication view. The Store owns its
/// lifetime and retains it only under the original Store mark after return.
struct AdmittedCommittedPublication {
  head : CommittedPublicationHead
}

///|
/// The selected projection is bound to an admitted publication. The Host
/// separately binds its original Read and physical Store before egress.
struct CommittedResultSelection {
  record : CommittedResultRecord
  schema : (String, @json.CanonicalValue)?
}

///|
pub fn PublicationCommitStoreRows::prepare_committed_publication(
  self : PublicationCommitStoreRows,
  request : PublicationRequestContext,
  context_cid : String,
  limits : CommittedPublicationLimits,
  effect_retention~ : PublicationContract? = None,
) -> Result[CommittedPublicationPlan, CommittedPublicationIssue] {
  prepare_committed_publication_head(
    self.preparation,
    self.view,
    request,
    context_cid,
    effect_retention,
  ).bind(head => {
    committed_publication_head_row(head, limits).map(head_row => {
      original: self,
      head,
      head_row,
      limits,
    })
  })
}

///|
pub fn CommittedPublicationPlan::head_row(
  self : CommittedPublicationPlan,
) -> (String, Bytes) {
  self.head_row
}

///|
fn prepare_committed_publication_head(
  preparation : PublicationCommitPreparation,
  view : PublicationCommitReadView,
  request : PublicationRequestContext,
  context_cid : String,
  effect_retention : PublicationContract?,
) -> Result[CommittedPublicationHead, CommittedPublicationIssue] {
  let inputs = match preparation.read_view_inputs(view) {
    Ok(value) => value
    Err(issue) => return Err(CommittedPublicationValidation(issue))
  }
  let index = inputs.index_entry
  let chain = inputs.computation
  guard valid_contract_cid(context_cid) &&
    request.publication_request_cid == inputs.request.identity &&
    request.run_definition_cid == chain.run_definition.identity &&
    contract_string(index, "namespace_id") is Some(namespace_id) &&
    contract_string(index, "authority_scope_cid") is Some(authority_scope_cid) &&
    contract_string(index, "committed_at") is Some(committed_at) &&
    request.namespace_id == namespace_id &&
    request.authority_scope_cid == authority_scope_cid else {
    return Err(CommittedPublicationOriginal)
  }
  let retention = if inputs.bindings.is_empty() {
    guard preparation.effect_without_results(view) else {
      return Err(CommittedPublicationOriginal)
    }
    effect_retention
  } else {
    inputs.retentions.get(0)
  }
  guard retention is Some(retention) &&
    committed_metadata(retention) is Some(metadata) else {
    return Err(CommittedPublicationRetention)
  }
  Ok({
    root: {
      namespace_id,
      authority_scope_cid,
      run_definition_cid: chain.run_definition.identity,
      index_cid: index.identity,
      invocation_cid: chain.invocation.identity,
      manifest_cid: chain.manifest.identity,
    },
    receipt_cid: chain.receipt.identity,
    capture_cid: chain.captured_run.identity,
    request_cid: inputs.request.identity,
    attempt_cid: inputs.attempt.identity,
    committed_at,
    result_count: inputs.bindings.length(),
    metadata,
    context_cid,
  })
}

///|
fn prepare_committed_result_record(
  head : CommittedPublicationHead,
  definition : PublicationContract,
  artifact : PublicationContract,
  binding : PublicationContract,
  retention : PublicationContract,
) -> Result[CommittedResultRecord, CommittedPublicationIssue] {
  guard contract_string(definition, "result_name") is Some(result_name) &&
    contract_string(definition, "program_definition_cid")
    is Some(program_definition_cid) &&
    committed_result_artifact(artifact.value) is Some(art) else {
    return Err(CommittedPublicationOriginal)
  }
  let completeness = match contract_string(artifact, "actual_completeness") {
    Some("complete") => CompleteResult
    Some("partial") => PartialResult
    _ => return Err(CommittedPublicationOriginal)
  }
  let result = match
    project_committed_result_binding(
      head.root.run_definition_cid,
      head.root.invocation_cid,
      result_name,
      art,
      binding,
    ) {
    Ok(value) => value
    Err(issue) => return Err(CommittedPublicationDelivery(issue))
  }
  if committed_metadata(retention) != Some(head.metadata) {
    return Err(CommittedPublicationRetention)
  }
  Ok({
    root: head.root,
    result,
    program_definition_cid,
    completeness,
    retention,
    context_cid: head.context_cid,
  })
}

///|
/// Derive each private record from the live plan. The existing contract and
/// schema rows precede these rows, and the head stays the last offer.
fn[E] visit_commit_input_result_records(
  inputs : PublicationCommitInputs,
  head : CommittedPublicationHead,
  limits : CommittedPublicationLimits,
  invalid : (CommittedPublicationIssue) -> E,
  consume : (String, String, Bytes) -> Result[Unit, E],
) -> Result[Unit, E] {
  let chain = inputs.computation
  let definitions = Map::from_array(
    chain.definitions.map(contract => (contract.identity, contract)),
  )
  let artifacts : Map[String, PublicationContract] = Map([])
  for artifact in chain.artifacts {
    guard contract_string(artifact, "result_definition_cid") is Some(key) else {
      return Err(invalid(CommittedPublicationOriginal))
    }
    artifacts[key] = artifact
  }
  let retentions = Map::from_array(
    inputs.retentions.map(contract => (contract.identity, contract)),
  )
  for binding in inputs.bindings {
    guard contract_string(binding, "result_definition_cid") is Some(id) &&
      definitions.get(id) is Some(definition) &&
      artifacts.get(id) is Some(artifact) &&
      contract_string(binding, "effective_retention_policy_cid")
      is Some(retention_id) &&
      retentions.get(retention_id) is Some(retention) else {
      return Err(invalid(CommittedPublicationOriginal))
    }
    let record = match
      prepare_committed_result_record(
        head, definition, artifact, binding, retention,
      ) {
      Ok(value) => value
      Err(issue) => return Err(invalid(issue))
    }
    let offered = committed_result_record_key(
        head.root.index_cid,
        record.result.result_name,
        limits,
      )
      .bind(key => record.encode(limits).map(body => (key, body)))
      .map_err(invalid)
      .bind(row => {
        let (key, body) = row
        consume(COMMITTED_RESULT_RECORD_NAMESPACE, key, body)
      })
    if offered is Err(issue) {
      return Err(issue)
    }
  }
  Ok(())
}

///|
fn[E] visit_committed_result_records(
  preparation : PublicationCommitPreparation,
  view : PublicationCommitReadView,
  head : CommittedPublicationHead,
  limits : CommittedPublicationLimits,
  invalid : (CommittedPublicationIssue) -> E,
  consume : (String, String, Bytes) -> Result[Unit, E],
) -> Result[Unit, E] {
  let checked = () => {
    preparation
    .read_view_inputs(view)
    .map_err(issue => invalid(CommittedPublicationValidation(issue)))
  }
  checked()
  .bind(inputs => {
    visit_commit_input_result_records(inputs, head, limits, invalid, consume)
  })
  .bind(_ => checked().map(_ => ()))
}

///|
fn committed_publication_head_row(
  head : CommittedPublicationHead,
  limits : CommittedPublicationLimits,
) -> Result[(String, Bytes), CommittedPublicationIssue] {
  let root = head.root
  let key = match
    publication_index_scope_storage_key(
      root.namespace_id,
      root.authority_scope_cid,
      root.run_definition_cid,
      limits.wire_bytes,
      limits.nodes,
      limits.depth,
    ) {
    Ok(key) => key
    Err(_) => return Err(CommittedPublicationBounds)
  }
  head.encode(limits).map(body => (key, body))
}

///|
/// Stage the original audit materials once and offer the new head last.
pub fn[E] CommittedPublicationPlan::visit_store_rows(
  self : CommittedPublicationPlan,
  invalid : (CommittedPublicationIssue) -> E,
  consume : (String, String, Bytes) -> Result[Unit, E],
  retain_contract? : (PublicationContract) -> Result[Bool, E],
) -> Result[Unit, E] {
  self.original
  .visit_materials(
    issue => invalid(CommittedPublicationValidation(issue)),
    (kind, key, body) => consume(kind.namespace_name(), key, body),
    retain_contract?,
  )
  .bind(_ => {
    visit_committed_result_records(
      self.original.preparation,
      self.original.view,
      self.head,
      self.limits,
      invalid,
      consume,
    ).bind(_ => {
      let (key, body) = self.head_row
      consume(PUBLICATION_STORE_INDEX_NAMESPACE, key, body)
    })
  })
}

///|
/// Insert once. Only an immutable existing row can be accepted after a
/// conditional insert affected no rows. The head is always create-once.
pub fn[E] CommittedPublicationPlan::apply(
  self : CommittedPublicationPlan,
  invalid : (CommittedPublicationIssue) -> E,
  index_conflict : E,
  insert : (String, String, Bytes) -> Result[Bool, E],
  existing : (String, String, Bytes) -> Result[Unit, E],
  retain_contract? : (PublicationContract) -> Result[Bool, E],
) -> Result[Unit, E] {
  self.visit_store_rows(
    invalid,
    (namespace_name, key, body) => {
      insert(namespace_name, key, body).bind(inserted => {
        if inserted {
          Ok(())
        } else if namespace_name == PUBLICATION_STORE_INDEX_NAMESPACE {
          Err(index_conflict)
        } else {
          existing(namespace_name, key, body)
        }
      })
    },
    retain_contract?,
  )
}

///|
/// Retain just the expectations before returning the validated checker. A
/// physical owner can compare these after its enclosing Write has returned.
pub fn CommittedPublicationPlan::confirmation(
  self : Self,
) -> Result[CommittedPublicationConfirmation, CommittedPublicationIssue] {
  let inputs = match
    self.original.preparation.read_view_inputs(self.original.view) {
    Ok({ origin: OwnedInputs, .. } as inputs) => inputs
    Ok(_) => return Err(CommittedPublicationOriginal)
    Err(issue) => return Err(CommittedPublicationValidation(issue))
  }
  Ok({
    inputs,
    schemas: self.original.schemas,
    head: self.head,
    head_row: self.head_row,
    limits: self.limits,
  })
}

///|
/// Compare the complete frozen plan without reopening the validator's live
/// view. Compare revision zero and the exact body within the original Read.
pub fn[E] CommittedPublicationConfirmation::compare(
  self : Self,
  invalid : (CommittedPublicationIssue) -> E,
  exact : (String, String, Bytes) -> Result[Unit, E],
) -> Result[Unit, E] {
  let bad_input = issue => invalid(CommittedPublicationValidation(issue))
  let count = match self.inputs.store_row_contract_count() {
    Ok(count) => count
    Err(issue) => return Err(bad_input(issue))
  }
  retain_publication_store_materials(
    count,
    ordinal => self.inputs.store_row_contract(ordinal).map_err(bad_input),
    self.schemas.length(),
    ordinal => Ok(self.schemas[ordinal]),
    (kind, key, body) => exact(kind.namespace_name(), key, body),
  )
  .bind(_ => {
    visit_commit_input_result_records(
      self.inputs,
      self.head,
      self.limits,
      invalid,
      exact,
    )
  })
  .bind(_ => {
    let (key, body) = self.head_row
    exact(PUBLICATION_STORE_INDEX_NAMESPACE, key, body)
  })
}

///|
pub(all) enum CommittedPublicationAcknowledgement {
  CommitReported
  CommitRecovered
}

///|
/// Stage one publication in the original write. A lost reply is confirmed
/// only when that attempt's complete plan matches in the original read.
pub fn[E] CommittedPublicationPlan::commit(
  self : CommittedPublicationPlan,
  invalid : (CommittedPublicationIssue) -> E,
  index_conflict : E,
  write : (
    (
      (String, String, Bytes) -> Result[Bool, E],
      (String, String, Bytes) -> Result[Unit, E],
    ) -> Result[Unit, E],
  ) -> PublicationPublisherPhysicalCommit[
    CommittedPublicationAcknowledgement,
    E,
  ],
  read : (((String, String, Bytes) -> Result[Unit, E]) -> Result[Unit, E]) -> Result[
    Unit,
    E,
  ],
) -> Result[CommittedPublicationAcknowledgement, E] {
  confirm_publication_store_commit(
    write((insert, existing) => {
      self.apply(invalid, index_conflict, insert, existing)
    }),
    confirm_attempt=Some(() => {
      read(existing => self.visit_store_rows(invalid, existing)).map(_ => {
        CommitRecovered
      })
    }),
  )
}

///|
/// Reopen uses the fully checked audit view to compare the stored head and
/// every Result record. Each operation validates the schema it actually uses
/// when selecting its record. Keep this admission only after the physical
/// Read returns with its original mark.
pub fn[E] PublicationCommitPreparation::admit_stored_publication(
  self : PublicationCommitPreparation,
  view : PublicationCommitReadView,
  request : PublicationRequestContext,
  context_cid : String,
  limits : CommittedPublicationLimits,
  invalid : (CommittedPublicationIssue) -> E,
  read : (String, String, Int64) -> Result[Bytes?, E],
) -> Result[AdmittedCommittedPublication, E] {
  let head = match
    prepare_committed_publication_head(self, view, request, context_cid, None) {
    Ok(head) => head
    Err(issue) => return Err(invalid(issue))
  }
  let compare = (namespace_name, key, expected : Bytes) => {
    read(namespace_name, key, expected.length().to_int64()).bind(actual => {
      if actual == Some(expected) {
        Ok(())
      } else {
        Err(invalid(CommittedPublicationOriginal))
      }
    })
  }
  visit_committed_result_records(self, view, head, limits, invalid, compare)
  .bind(_ => {
    committed_publication_head_row(head, limits)
    .map_err(invalid)
    .bind(row => {
      let (key, expected) = row
      compare(PUBLICATION_STORE_INDEX_NAMESPACE, key, expected)
    })
  })
  .map(_ => { head, })
}

///|
/// Once the corresponding original Store mark is admitted, select one Result
/// without retaining or rebuilding the full publication. The record and
/// any requested schema are read from the same snapshot as the admitted head.
pub fn AdmittedCommittedPublication::select(
  self : AdmittedCommittedPublication,
  request : PublicationRequestContext,
  context_cid : String,
  exact_result_name : String,
  record : CommittedResultRecord,
  schema : Bytes?,
  limits : CommittedPublicationLimits,
) -> Result[CommittedResultSelection, CommittedPublicationIssue] {
  self.head.select_result(
    request, context_cid, exact_result_name, record, schema, limits,
  )
}

///|
fn CommittedPublicationHead::select_result(
  self : CommittedPublicationHead,
  request : PublicationRequestContext,
  context_cid : String,
  exact_result_name : String,
  record : CommittedResultRecord,
  schema : Bytes?,
  limits : CommittedPublicationLimits,
) -> Result[CommittedResultSelection, CommittedPublicationIssue] {
  let head = self
  if !head.has_results() ||
    !head.matches_request(request, context_cid) ||
    record.context_cid != head.context_cid ||
    record.root != head.root ||
    record.result.result_name != exact_result_name {
    return Err(CommittedPublicationOriginal)
  }
  if committed_metadata(record.retention) != Some(head.metadata) {
    return Err(CommittedPublicationRetention)
  }
  guard schema is Some(schema) else { return Ok({ record, schema: None, }) }
  if schema.length() > limits.wire_bytes {
    return Err(CommittedPublicationBounds)
  }
  let schema = @utf8.decode(schema) catch {
    _ => return Err(CommittedPublicationWire)
  }
  read_result_schema_wire(
    record.schema_cid(),
    schema,
    limits.wire_bytes,
    limits.nodes,
    limits.depth,
  )
  .map_err(issue => CommittedPublicationDelivery(issue))
  .map(value => { record, schema: Some((schema, value)), })
}

///|
fn CommittedPublicationHead::matches_request(
  self : Self,
  request : PublicationRequestContext,
  context_cid : String,
) -> Bool {
  self.context_cid == context_cid &&
  self.request_cid == request.publication_request_cid &&
  self.root.namespace_id == request.namespace_id &&
  self.root.authority_scope_cid == request.authority_scope_cid &&
  self.root.run_definition_cid == request.run_definition_cid
}

///|
/// The exact committed head and accepted retention must still permit disclosing
/// the presence or absence of metadata for this request.
pub fn CommittedPublicationHead::check_retained_metadata(
  self : Self,
  request : PublicationRequestContext,
  context_cid : String,
  retention : PublicationContract,
  observed_at : String,
) -> Result[Unit, CommittedPublicationIssue] {
  self
  .metadata_deletion_due(request, context_cid, retention, observed_at)
  .bind(due => if due { Err(CommittedPublicationRetention) } else { Ok(()) })
}

///|
/// Select expiry only after the committed head matches the caller's original
/// publication request and the admitted metadata policy. This does not acquire
/// a deletion fence or authorize a physical removal.
pub fn CommittedPublicationHead::metadata_deletion_due(
  self : Self,
  request : PublicationRequestContext,
  context_cid : String,
  retention : PublicationContract,
  observed_at : String,
) -> Result[Bool, CommittedPublicationIssue] {
  if !self.matches_request(request, context_cid) {
    return Err(CommittedPublicationOriginal)
  }
  if committed_metadata(retention) != Some(self.metadata) ||
    !valid_timestamp(observed_at) {
    return Err(CommittedPublicationRetention)
  }
  Ok(observed_at >= self.metadata.delete_by)
}

///|
pub fn CommittedResultSelection::issue_manifest_grant(
  self : CommittedResultSelection,
  terms : PublicationReadGrantTerms,
  limits : CommittedPublicationLimits,
) -> Result[PublicationContract, DeliveryIssuanceIssue] {
  issue_manifest_grant_to(self.record.root.delivery_grant_root(), terms, limits)
}

///|
pub fn CommittedResultSelection::issue_result_grant(
  self : CommittedResultSelection,
  formats : FixedArray[String],
  terms : PublicationReadGrantTerms,
  egress_admission_cid : String,
  limits : CommittedPublicationLimits,
) -> Result[PublicationContract, DeliveryIssuanceIssue] {
  if formats.length() == 0 || terms.max_bytes < 0 || terms.max_uses < 1 {
    return Err(DeliveryIssuanceInvalidLimit)
  }
  let result = self.record.result
  issue_result_grant_to(
    self.record.root.delivery_grant_root(),
    [{ name: result.result_name, artifact_cid: result.result_artifact_cid, }],
    formats.iter().collect(),
    terms,
    egress_admission_cid,
    limits,
  )
}

///|
pub fn CommittedResultSelection::issue_attempt(
  self : CommittedResultSelection,
  grant : PublicationContract,
  format : String,
  attempt_id : String,
  requested_at : String,
  limits : CommittedPublicationLimits,
) -> Result[PublicationContract, DeliveryIssuanceIssue] {
  let result = self.record.result
  issue_delivery_attempt_to(
    self.record.root.delivery_grant_root(),
    grant,
    result.result_name,
    Some(result.result_artifact_cid),
    format,
    attempt_id,
    requested_at,
    limits,
  )
}

///|
pub fn CommittedResultSelection::issue_attempt_in_scope(
  self : Self,
  grant : PublicationContract,
  scope : DeliveryAttemptLookupScope,
  format : String,
  observed_at : String,
  limits : CommittedPublicationLimits,
) -> Result[PublicationContract, DeliveryIssuanceIssue] {
  let root = self.record.root
  if (root.namespace_id, root.authority_scope_cid, root.run_definition_cid) !=
    (scope.namespace_id, scope.authority_scope_cid, scope.run_definition_cid) ||
    self.record.result.result_name != scope.result_name ||
    contract_string(grant, "principal_id") != Some(scope.principal_id) ||
    contract_string(grant, "purpose") != Some(scope.purpose) {
    return Err(DeliveryIssuanceReferenceMismatch("delivery_scope"))
  }
  self.issue_attempt(grant, format, scope.attempt_id, observed_at, limits)
}

///|
/// Transfer the selected sealed-generation references and their bounds together.
pub fn CommittedResultSelection::material(self : Self) -> CommittedResultRead {
  self.record.result
}

///|
/// The index and Manifest were validated together in the original read.
pub fn CommittedResultSelection::publication_identities(
  self : Self,
) -> (String, String) {
  let root = self.record.root
  (root.index_cid, root.manifest_cid)
}

///|
pub fn CommittedResultSelection::material_schema(self : Self) -> String? {
  self.schema.map(schema => schema.0)
}

///|
pub fn CommittedResultSelection::retention_clock_contract_cid(
  self : Self,
) -> Result[String, DeliveryIssuanceIssue] {
  result_retention_clock_contract_cid(self.record.retention)
}

///|
pub fn CommittedResultSelection::metadata_retained_at(
  self : Self,
  observed_at : String,
) -> Bool {
  result_metadata_retention_state(self.record.retention, observed_at)
  is Ok("retained")
}

///|
pub fn CommittedResultSelection::read_available_at(
  self : Self,
  observed_at : String,
) -> Result[Bool, DeliveryIssuanceIssue] {
  retention_interval_state(self.record.retention, observed_at).map(state => {
    state == "available"
  })
}

///|
/// Use the exact selected Result's retention contract. A caller must still
/// bind the original Store and revalidate custody before deleting the payload.
pub fn CommittedResultSelection::payload_deletion_due(
  self : Self,
  observed_at : String,
) -> Result[Bool, DeliveryIssuanceIssue] {
  retention_interval_state(self.record.retention, observed_at).map(state => {
    state == "delete_due"
  })
}

///|
/// Compare the complete retained wire after applying the Run's adopted Source
/// policy to the original retention envelope when one was selected.
pub fn CommittedResultSelection::matches_retention(
  self : Self,
  retention : PublicationContract,
  limits : CommittedPublicationLimits,
  data_policy_cid? : String,
) -> Bool {
  let expected = match data_policy_cid {
    None => Ok(retention)
    Some(cid) =>
      issue_result_retention_for_data_policy(
        retention,
        cid,
        limits.wire_bytes,
        limits.nodes,
        limits.depth,
      )
  }
  expected is Ok(original) && self.record.retention.wire == original.wire
}
