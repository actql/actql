///|
const EFFECT_SOURCE_READ_SCOPE_VERSION = "actql-effect-source-read-scope/0.1"

///|
/// Recognize a sealed Source read before selecting its original custodian.
pub fn client_effect_source_read_checkpoint(
  artifact : @checkpoint.SealedCheckpoint,
) -> Bool {
  let checkpoint = artifact.checkpoint
  source_read_identity_matches(artifact) &&
  checkpoint.phase == @checkpoint.Preflight &&
  checkpoint.requirements == [@checkpoint.InvocationScopeApproved]
}

///|
priv struct ClientEffectSourceReviewScope {
  ordinal : Int32
  principal : String
  occurrence : @canonical.CanonicalValue
}

///|
/// Authenticate the saved Source question without issuing a permit. The
/// checked occurrence and current Account are needed separately at entry.
fn admit_client_effect_source_read_scope(
  request : ClientRequestIdentity,
  artifact : @checkpoint.SealedCheckpoint,
  authorization : ClientEffectCheckpointAuthorization,
  wire : String,
  limits : @checkpoint.WireLimits,
) -> ClientEffectSourceReviewScope? {
  let checkpoint = artifact.checkpoint
  guard client_effect_source_read_checkpoint(artifact) &&
    checkpoint.subject is @checkpoint.RunUnit(unit_id~, run_definition_cid~, ..) &&
    authorization.decision_subject_cid == checkpoint.required_artifact_cid &&
    authorization.requested_claims == checkpoint.requirements &&
    @scalar.admit_utf8_length(wire, limits.max_wire_bytes) is Ok(_) &&
    @sha.text_hex(wire) is Ok(digest) &&
    "sha256:" + digest == checkpoint.review_projection_cid &&
    requested_effect_stop_value(wire, limits) is Ok(review) &&
    @canonical.object_field_count(review) == Some(3) &&
    @canonical.object_field(review, "configuration_cid")
    is Some(String(configuration)) &&
    authorization.configuration_cid == Some(configuration) &&
    @canonical.object_field(review, "context_cid") is Some(String(context)) &&
    valid_client_request_cid(context) &&
    @canonical.object_field(review, "scope") is Some(scope) &&
    @canonical.object_field_count(scope) == Some(6) &&
    @canonical.object_field(scope, "version") is Some(String(version)) &&
    version == EFFECT_SOURCE_READ_SCOPE_VERSION &&
    @canonical.object_field(scope, "run_definition_cid")
    is Some(String(scope_definition)) &&
    scope_definition == run_definition_cid &&
    @canonical.object_field(scope, "authority_scope_cid")
    is Some(String(authority_scope)) &&
    authority_scope == client_request_authority_scope_cid(request) &&
    @canonical.object_field(scope, "unit_id") is Some(String(scope_unit)) &&
    scope_unit == unit_id &&
    @canonical.object_field(scope, "principal_id") is Some(String(principal)) &&
    !principal.is_empty() &&
    @canonical.object_field(scope, "occurrence") is Some(occurrence) &&
    @canonical.object_field(occurrence, "task") is Some(Number(task)) &&
    task >= 0.0 &&
    task <= 2147483647.0 &&
    task == task.to_int().to_double() else {
    return None
  }
  let cid = @canonical.cid_value(
    scope,
    limits.max_wire_bytes,
    limits.max_nodes,
    limits.max_depth,
  ) catch {
    _ => return None
  }
  if cid == checkpoint.required_artifact_cid {
    Some({ ordinal: task.to_int(), principal, occurrence, })
  } else {
    None
  }
}

///|
/// The parent unit is supplied by the restored compilation. A Source
/// question belongs to its own acquisition within that unit.
fn matches_client_effect_source_read_review(
  request : ClientRequestIdentity,
  materials : ClientEffectRunMaterials,
  artifact : @checkpoint.SealedCheckpoint,
  authorization : ClientEffectCheckpointAuthorization,
  wire : String,
) -> Bool {
  admit_client_effect_source_read_scope(
    request,
    artifact,
    authorization,
    wire,
    client_checkpoint_journal_limits(),
  ).map_or(false, scope => {
    client_effect_source_review_matches_run(materials, artifact, scope.ordinal)
  })
}

///|
fn client_effect_source_review_matches_run(
  materials : ClientEffectRunMaterials,
  artifact : @checkpoint.SealedCheckpoint,
  ordinal : Int32,
) -> Bool {
  let definition = materials.run_definition
  guard artifact.checkpoint.subject
    is @checkpoint.RunUnit(run_id~, unit_id~, run_definition_cid~) else {
    return false
  }
  @publication.run_definition_run_id(definition) == Ok(run_id) &&
  run_definition_cid == @publication.publication_contract_identity(definition) &&
  unit_id ==
  client_effect_compilation_unit_id(materials.compilation) +
  "-source-" +
  ordinal.to_string()
}

///|
struct ClientEffectSourceReadOccurrence {
  request : ClientRequestIdentity
  allowed : ClientEffectAllowedRun
  definition : @publication.PublicationContract
  ordinal : Int32
  source_ref : String
  account_tuple : @authorization.AccessTuple
  run_id : String
  descriptor : Json
}

///|
/// Issue the existing Source scope from the checked acquisition. The public
/// physical tuple identifies the installed reader. The Account tuple remains
/// the one the installed Host evaluates for that Source.
pub fn prepare_client_effect_source_read_occurrence(
  request : ClientRequestIdentity,
  allowed : ClientEffectAllowedRun,
  definition : @publication.PublicationContract,
  occurrences : ClientDirectAcquisitionOccurrences,
  ordinal : Int32,
  source : ClientSourceAcquisitionOriginal,
  physical_tuple : @authorization.AccessTuple,
  physical_binding : Json,
  physical_policy : Json,
  account_tuple : @authorization.AccessTuple,
) -> Result[ClientEffectSourceReadOccurrence, ClientEffectReadIssue] {
  let prepared = allowed.compilation.owner
  guard occurrences.program is DirectEffect(original) &&
    physical_equal(prepared, original) &&
    prepared_client_effect_request_scope(prepared, request) is Ok(_) &&
    bind_client_effect_compiled_run(prepared, allowed, definition) is Ok(_) &&
    @publication.run_definition_run_id(definition) is Ok(run_id) &&
    client_direct_acquisition_occurrence_at(occurrences, ordinal)
    is Some((stage, input, task)) &&
    client_direct_acquisition_binding_at(occurrences, ordinal) is Some(binding) &&
    source.whole_input == (binding is SupplyPort(_, _)) &&
    source.coordinates == [stage, input, task] &&
    client_direct_acquisition_occurrence_subject(occurrences, ordinal)
    is Some(selected) &&
    @planning.selected_source_evidence_facts(selected.source) is Some(facts) &&
    source.source_ref == facts.source_ref &&
    source.source_contract_cid == facts.source_contract_cid &&
    source.carrier_schema_contract_cid == facts.carrier_schema_contract_cid &&
    source.source_data_policy_cid == facts.source_data_policy_cid &&
    source.data_classification == facts.data_classification &&
    source.source_view_contract_cid == facts.source_view_contract_cid &&
    source_acquisition_original_json(source) is Some(_) &&
    physical_tuple.principal == account_tuple.principal &&
    !account_tuple.principal.is_empty() &&
    !account_tuple.connection.is_empty() &&
    !account_tuple.resource.is_empty() &&
    !physical_tuple.connection.is_empty() &&
    !physical_tuple.resource.is_empty() &&
    account_tuple.operation == "read" &&
    physical_tuple.operation == "read" &&
    client_source_acquisition_read_tuple_cid(physical_tuple) ==
    Some(source.read_tuple_cid) &&
    client_effect_read_cid(physical_binding) ==
    Some(source.physical_binding_cid) else {
    return Err(InvalidMaterial)
  }
  let checked_source : Map[String, Json] = {
    "sourceRef": Json(source.source_ref),
    "sourceContractCid": Json(source.source_contract_cid),
    "carrierSchemaContractCid": Json(source.carrier_schema_contract_cid),
    "sourceDataPolicyCid": Json(source.source_data_policy_cid),
    "dataClassification": Json(source.data_classification),
    "sourceViewContractCid": Json(source.source_view_contract_cid),
  }
  if source.whole_input {
    checked_source["sourceInput"] = Json::array([
      Json(source.selection_cids[0]),
      Json(source.selection_cids[1]),
    ])
  } else {
    checked_source["requirementCid"] = Json(source.selection_cids[0])
    checked_source["inputContractCid"] = Json(source.selection_cids[1])
    checked_source["outputContractCid"] = Json(source.selection_cids[2])
  }
  let fields : Map[String, Json] = {
    "stage": Json(stage),
    "input": Json(input),
    "task": Json(ordinal),
    "checkedSource": Json::object(checked_source),
    "readTuple": {
      "connection": Json(physical_tuple.connection),
      "resource": Json(physical_tuple.resource),
      "operation": Json(physical_tuple.operation),
    },
    "physicalBinding": physical_binding,
    "physicalPolicy": physical_policy,
    "installationBinding": {
      "connectorId": Json(source.connector_id),
      "connectorRegistration": Json(source.connector_registration),
      "connectorRevision": Json(source.connector_revision),
      "bindingCid": Json(source.binding_cid),
    },
  }
  Ok({
    request,
    allowed,
    definition,
    ordinal,
    source_ref: source.source_ref,
    account_tuple,
    run_id,
    descriptor: Json::object(fields),
  })
}

///|
pub fn ClientEffectSourceReadOccurrence::review(
  self : Self,
  configuration_cid : String,
  continuation : ClientEffectSourceReadContinuation,
) -> Result[ClientEffectReadReview, ClientEffectReadIssue] {
  guard valid_client_request_cid(configuration_cid) &&
    continuation.active.matches(self) &&
    @sha.text_hex(continuation.wire) is Ok(digest) else {
    return Err(InvalidMaterial)
  }
  let allowed = self.allowed
  let parent_unit = client_effect_compilation_unit_id(allowed.compilation)
  let unit_id = parent_unit + "-source-" + self.ordinal.to_string()
  let definition_cid = @publication.publication_contract_identity(
    self.definition,
  )
  guard client_effect_allowed_unit_definition_cid(allowed, parent_unit)
    is Ok(unit_definition_cid) else {
    return Err(InvalidMaterial)
  }
  let context_cid = client_request_authority_scope_cid(self.request)
  let tuple = self.account_tuple
  prepare_effect_read_review(
    {
      subject: SourceReadSubject(self.source_ref, Some(continuation)),
      request: self.request,
      allowed,
      definition: self.definition,
      run_id: self.run_id,
      definition_cid,
      unit_id,
      prepared_invocation_cid: @publication.run_evidence_value_identity(
        allowed.prepared,
      ),
      unit_definition_cid,
      continuation: continuation.wire,
      continuation_cid: "sha256:" + digest,
    },
    tuple,
    {
      "version": Json(EFFECT_SOURCE_READ_SCOPE_VERSION),
      "run_definition_cid": Json(definition_cid),
      "unit_id": Json(unit_id),
      "authority_scope_cid": Json(context_cid),
      "principal_id": Json(tuple.principal),
      "occurrence": self.descriptor,
    },
    configuration_cid,
    context_cid,
    scope => @checkpoint.effect_source_read_checkpoint_id(self.run_id, scope),
  )
}

///|
pub fn ClientEffectReadReview::source_occurrence(
  self : Self,
) -> ClientEffectSourceReadOccurrence? {
  self.source_prefix().map(original => original.active)
}

///|
pub fn ClientEffectSourceReadOccurrence::source_ref(self : Self) -> String {
  self.source_ref
}

///|
/// Check the same ordered Source and current Account under the original
/// request. An answer to a Target or a different occurrence cannot pass.
pub fn ClientEffectReadPermit::current_for_source(
  self : Self,
  occurrence : ClientEffectSourceReadOccurrence,
  account : @authorization.AdmittedAccountConfiguration,
  tuple : @authorization.AccessTuple,
  at : String,
) -> Bool {
  guard tuple == occurrence.account_tuple &&
    self.review.source_prefix() is Some(original) &&
    self.approval is Some(_) &&
    original.active.matches(occurrence) else {
    return false
  }
  self.current_for_bound_read(account, occurrence.account_tuple, at)
}

///|
fn ClientEffectSourceReadOccurrence::matches(self : Self, other : Self) -> Bool {
  self.ordinal == other.ordinal &&
  self.request == other.request &&
  self.account_tuple == other.account_tuple &&
  self.descriptor == other.descriptor &&
  physical_equal(self.definition, other.definition) &&
  physical_equal(self.allowed.compilation, other.allowed.compilation)
}

///|
const EFFECT_BOUND_SOURCE_CONTINUATION_VERSION = "actql-acquired-effect-bound-continuation/0.1"

///|
/// Saved acquisition prefix. The pending occurrence is the first one without
/// a capture. Neither this value nor the encrypted bodies grant a read.
pub struct ClientEffectSourceReadContinuation {
  priv active : ClientEffectSourceReadOccurrence
  priv occurrences : ArrayView[ClientEffectSourceReadOccurrence]
  priv submission_cid : String
  wire : String
  priv capture_cids : Array[String]
  interval : (String, String)?
}

///|
pub fn ClientEffectSourceReadContinuation::captures(
  self : Self,
) -> ArrayView[String] {
  self.capture_cids[:]
}

///|
fn ClientEffectSourceReadContinuation::advances(
  self : Self,
  previous : Self?,
) -> Bool {
  guard previous is Some(original) else { return true }
  guard self.active.ordinal > original.active.ordinal &&
    self.submission_cid == original.submission_cid &&
    self.capture_cids[:original.capture_cids.length()] ==
    original.capture_cids[:] else {
    return false
  }
  if original.interval is Some((start, completed)) {
    guard self.interval is Some((next_start, next_completed)) &&
      start == next_start &&
      @publication.trusted_clock_not_before(Some(completed), next_completed) else {
      return false
    }
  }
  for index in 0..<=original.active.ordinal {
    if !self.occurrences[index].matches(original.occurrences[index]) {
      return false
    }
  }
  true
}

///|
pub fn issue_client_effect_source_read_continuation(
  occurrences : Array[ClientEffectSourceReadOccurrence],
  submission_cid : String,
  capture_cids : Array[String],
  interval : (String, String)?,
) -> Result[ClientEffectSourceReadContinuation, ClientEffectReadIssue] {
  let pending = capture_cids.length()
  guard occurrences.get(pending) is Some(active) &&
    valid_client_request_cid(submission_cid) &&
    capture_cids.all(valid_client_request_cid) else {
    return Err(InvalidMaterial)
  }
  match interval {
    None if pending != 0 => return Err(InvalidMaterial)
    Some((start, end)) if pending == 0 ||
      !@publication.trusted_clock_not_before(Some(start), end) =>
      return Err(InvalidMaterial)
    _ => ()
  }
  let limits = client_checkpoint_journal_limits()
  // Each occurrence has an object, the checked Source, the tuple and two
  // physical bindings even before any variable data is encoded.
  guard occurrences.length() <= limits.max_nodes / 5 else {
    return Err(CapacityExceeded)
  }
  let entries = []
  let request = active.request
  for index, occurrence in occurrences {
    guard occurrence.ordinal == index &&
      occurrence.request == request &&
      physical_equal(occurrence.definition, active.definition) &&
      physical_equal(occurrence.allowed.compilation, active.allowed.compilation) &&
      occurrence.account_tuple.principal == active.account_tuple.principal else {
      return Err(InvalidMaterial)
    }
    let item : Map[String, Json] = { "scope": occurrence.descriptor }
    if capture_cids.get(index) is Some(cid) {
      item["capture_cid"] = Json(cid)
    }
    entries.push(Json::object(item))
  }
  guard client_effect_read_value({
      "version": Json(EFFECT_BOUND_SOURCE_CONTINUATION_VERSION),
      "run_definition_cid": Json(
        @publication.publication_contract_identity(active.definition),
      ),
      "unit_id": Json(
        client_effect_compilation_unit_id(active.allowed.compilation),
      ),
      "submission": effect_read_submission(
        request,
        submission_cid,
        active.account_tuple.principal,
      ),
      "pending_task": Json(pending),
      "capture_started_at": interval.map_or(Json::null(), pair => Json(pair.0)),
      "capture_completed_at": interval.map_or(Json::null(), pair => Json(pair.1)),
      "sources": Json::array(entries),
    })
    is Some(body) else {
    return Err(CapacityExceeded)
  }
  let wire = @canonical.stringify_value(
    body,
    limits.max_wire_bytes,
    limits.max_nodes,
    limits.max_depth,
  ) catch {
    _ => return Err(CapacityExceeded)
  }
  Ok({
    active,
    occurrences: occurrences[:],
    submission_cid,
    wire,
    capture_cids: capture_cids.copy(),
    interval,
  })
}

///|
/// Read the sealed prefix for custody operations which need no permission to
/// reacquire a Source. Execution also rebinds it to the checked occurrences.
pub fn read_client_effect_source_capture_prefix(
  artifact : @checkpoint.SealedCheckpoint,
  wire : String,
) -> Result[(Array[String], (String, String)?), ClientEffectReadIssue] {
  read_client_effect_source_prefix(artifact, wire).map(value => {
    (value.0, value.1)
  })
}

///|
fn read_client_effect_source_prefix(
  artifact : @checkpoint.SealedCheckpoint,
  wire : String,
) -> Result[
  (Array[String], (String, String)?, @canonical.CanonicalValue),
  ClientEffectReadIssue,
] {
  let limits = client_checkpoint_journal_limits()
  guard client_effect_source_read_checkpoint(artifact) &&
    @scalar.admit_utf8_length(wire, limits.max_wire_bytes) is Ok(_) &&
    @sha.text_hex(wire) is Ok(digest) &&
    "sha256:" + digest == artifact.checkpoint.continuation_state_cid &&
    requested_effect_stop_value(wire, limits) is Ok(saved) &&
    @canonical.object_field_count(saved) == Some(8) &&
    @canonical.object_field(saved, "version") is Some(String(version)) &&
    version == EFFECT_BOUND_SOURCE_CONTINUATION_VERSION &&
    @canonical.object_field(saved, "run_definition_cid")
    is Some(String(definition)) &&
    artifact.checkpoint.run_definition_cid() == Some(definition) &&
    @canonical.object_field(saved, "pending_task") is Some(Number(pending)) &&
    pending >= 0.0 &&
    @canonical.object_field(saved, "sources") is Some(Array(rows)) &&
    pending < @canonical.array_count(rows).to_double() &&
    pending == pending.to_int().to_double() &&
    @canonical.array_at(rows, pending.to_int()) is Some(next) &&
    @canonical.object_field(next, "scope") is Some(next_scope) &&
    @canonical.object_field(next, "capture_cid") is None else {
    return Err(InvalidMaterial)
  }
  let captures = []
  for index in 0..<pending.to_int() {
    guard @canonical.array_at(rows, index) is Some(entry) &&
      @canonical.object_field(entry, "capture_cid") is Some(String(cid)) &&
      valid_client_request_cid(cid) else {
      return Err(InvalidMaterial)
    }
    captures.push(cid)
  }
  let interval = match
    (
      @canonical.object_field(saved, "capture_started_at"),
      @canonical.object_field(saved, "capture_completed_at"),
    ) {
    (Some(String(start)), Some(String(end))) => Some((start, end))
    (Some(Null), Some(Null)) => None
    _ => return Err(InvalidMaterial)
  }
  Ok((captures, interval, next_scope))
}

///|
/// Rebuild the prefix binding with the currently adopted checked occurrences
/// and the original submitted intent. Capture CIDs only come from the saved
/// continuation. Its Checkpoint seals the complete original bytes.
pub fn restore_client_effect_source_read_continuation(
  occurrences : Array[ClientEffectSourceReadOccurrence],
  submission_cid : String,
  artifact : @checkpoint.SealedCheckpoint,
  wire : String,
) -> Result[ClientEffectSourceReadContinuation, ClientEffectReadIssue] {
  guard read_client_effect_source_capture_prefix(artifact, wire)
    is Ok((captures, interval)) else {
    return Err(InvalidMaterial)
  }
  issue_client_effect_source_read_continuation(
    occurrences, submission_cid, captures, interval,
  ).bind(restored => {
    if restored.wire == wire {
      Ok(restored)
    } else {
      Err(InvalidMaterial)
    }
  })
}

///|
pub fn ClientEffectReadReview::source_reference(self : Self) -> String? {
  match self.owner.subject {
    SourceReadSubject(reference, _) => Some(reference)
    TargetReadSubject(_) => None
  }
}

///|
/// Name and revision retained in the issued Source scope. Read admission
/// selects the same checked view and supplies its current Account tuple.
pub(all) struct ClientEffectSourceSigningBinding {
  source_ref : String
  source_contract_cid : String
  registration : String
  binding_cid : String
  physical_connection : String
  physical_resource : String
}

///|
/// Restore a signing subject from the original sealed holdings. This does
/// not construct the checked physical occurrence or a dispatch permit.
pub fn restore_client_effect_source_signing_review(
  request : ClientRequestIdentity,
  materials : ClientEffectRunMaterials,
  original : ClientCheckpointJournalRecord,
  continuation : String,
  wire : String,
  current_tuple : (ClientEffectSourceSigningBinding) -> @authorization.AccessTuple?,
) -> Result[ClientEffectReadReview, ClientEffectReadIssue] {
  let definition = materials.run_definition
  let artifact = original.artifact
  let limits = client_checkpoint_journal_limits()
  let checkpoint = artifact.checkpoint
  guard materials.request == Some(request) &&
    original.effect_authorization
    is Some({ authorities: [reviewer], .. } as gate) &&
    admit_client_effect_source_read_scope(request, artifact, gate, wire, limits)
    is Some({ ordinal: slot, principal, occurrence, }) &&
    read_client_effect_source_prefix(artifact, continuation)
    is Ok((prefix, _, pending_scope)) &&
    prefix.length() == slot &&
    checkpoint.subject
    is @checkpoint.RunUnit(run_id~, unit_id~, run_definition_cid~) &&
    client_effect_source_review_matches_run(materials, artifact, slot) &&
    select_client_effect_direct_acquisition_occurrences(
      materials.prepared,
      client_standard_effect_computation_limits().effects.max_work,
    )
    is Ok(direct) &&
    client_direct_acquisition_occurrence_subject(direct, slot) is Some(selected) &&
    @planning.selected_source_evidence_facts(selected.source) is Some(facts) &&
    canonical_effect_source_scope_equal(pending_scope, occurrence, limits) &&
    @canonical.object_field(occurrence, "checkedSource") is Some(source) &&
    @canonical.object_field(source, "sourceRef") is Some(String(reference)) &&
    reference == facts.source_ref &&
    @canonical.object_field(source, "sourceContractCid")
    is Some(String(contract)) &&
    contract == facts.source_contract_cid &&
    @canonical.object_field(occurrence, "installationBinding")
    is Some(installation) &&
    @canonical.object_field(installation, "connectorRegistration")
    is Some(String(registration)) &&
    @canonical.object_field(installation, "bindingCid")
    is Some(String(binding_cid)) &&
    @canonical.object_field(occurrence, "readTuple") is Some(physical) &&
    @canonical.object_field(physical, "connection")
    is Some(String(physical_connection)) &&
    @canonical.object_field(physical, "resource")
    is Some(String(physical_resource)) &&
    @canonical.object_field(physical, "operation") is Some(String("read")) &&
    current_tuple({
      source_ref: facts.source_ref,
      source_contract_cid: facts.source_contract_cid,
      registration,
      binding_cid,
      physical_connection,
      physical_resource,
    })
    is Some(tuple) &&
    tuple.principal == principal &&
    tuple.operation == "read" &&
    gate.configuration_cid is Some(configuration_cid) &&
    client_effect_allowed_unit_definition_cid(
      materials.allowed,
      client_effect_compilation_unit_id(materials.compilation),
    )
    is Ok(unit_definition_cid) else {
    return Err(InvalidMaterial)
  }
  let context_cid = client_request_authority_scope_cid(request)
  let review : ClientEffectReadReview = {
    checkpoint_id: checkpoint.checkpoint_id,
    tuple,
    scope_cid: checkpoint.required_artifact_cid,
    configuration_cid,
    context_cid,
    wire,
    review_cid: checkpoint.review_projection_cid,
    owner: {
      subject: SourceReadSubject(facts.source_ref, None),
      request,
      allowed: materials.allowed,
      definition,
      run_id,
      definition_cid: run_definition_cid,
      unit_id,
      prepared_invocation_cid: @publication.run_evidence_value_identity(
        materials.allowed.prepared,
      ),
      unit_definition_cid,
      continuation,
      continuation_cid: checkpoint.continuation_state_cid,
    },
  }
  review
  .signing_subject(original, reviewer, continuation, wire)
  .map(_ => review)
}

///|
fn canonical_effect_source_scope_equal(
  saved : @canonical.CanonicalValue,
  proposed : @canonical.CanonicalValue,
  limits : @checkpoint.WireLimits,
) -> Bool {
  let original = @canonical.cid_value(
    saved,
    limits.max_wire_bytes,
    limits.max_nodes,
    limits.max_depth,
  ) catch {
    _ => return false
  }
  (@canonical.cid_value(
    proposed,
    limits.max_wire_bytes,
    limits.max_nodes,
    limits.max_depth,
  ) ==
  original) catch {
    _ => false
  }
}
