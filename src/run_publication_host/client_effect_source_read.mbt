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
  guard client_effect_source_read_checkpoint(artifact) &&
    authenticate_effect_read_review_scope(
      request, artifact, authorization, wire, limits,
    )
    is Some(scope) &&
    @canonical.object_field_count(scope) == Some(6) &&
    @canonical.object_field(scope, "version") is Some(String(version)) &&
    version == EFFECT_SOURCE_READ_SCOPE_VERSION &&
    @canonical.object_field(scope, "principal_id") is Some(String(principal)) &&
    !principal.is_empty() &&
    @canonical.object_field(scope, "occurrence") is Some(occurrence) &&
    @canonical.object_field(occurrence, "task") is Some(Number(task)) &&
    task >= 0.0 &&
    task <= 2147483647.0 &&
    task == task.to_int().to_double() else {
    return None
  }
  Some({ ordinal: task.to_int(), principal, occurrence, })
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
  address : @strategy_view.SourceOccurrenceAddress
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
  decision : @strategy_view.SourceDecision,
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
    occurrences.checks.get(ordinal) is Some(original) &&
    physical_equal(original, decision.original) &&
    decision.direct_read_index() == Some(ordinal) &&
    decision.direct_opening_task() is Some(task) &&
    source.whole_input ==
    (decision.delivery
    is (@strategy_view.Supply(_) | @strategy_view.OrderedCandidate(_))) &&
    @checked.source_execution_subject(original) is selected &&
    source.coordinates == [selected.stage, selected.input, task] &&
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
    "stage": Json(selected.stage),
    "input": Json(selected.input),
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
    address: @strategy_view.DirectInput(
      stage=selected.stage,
      input=selected.input,
    ),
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
  self.source_continuation().map(original => original.active)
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
    self.review.source_continuation() is Some(original) &&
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
/// The Run's checked acquisition inventory and the identity of the bytes
/// read from its authenticated journal row. The Review saves only the CID.
pub struct ClientEffectSourceReadProgress {
  inventory : ClientRunSourceProgress
  priv original_cid : String
}

///|
pub fn read_client_effect_source_read_progress(
  wire : String,
  decisions : @strategy_view.BoundSourceDecisions,
  max_bytes : Int32,
  max_nodes : Int32,
  fund : (Int32, Int32, Int32) -> Bool,
) -> Result[ClientEffectSourceReadProgress, ClientRunSourceProgressIssue] {
  read_client_run_source_progress(wire, decisions, max_bytes, max_nodes, fund).bind(inventory => {
      effect_source_read_progress(wire, inventory)
    },
  )
}

///|
fn effect_source_read_progress(
  wire : String,
  inventory : ClientRunSourceProgress,
) -> Result[ClientEffectSourceReadProgress, ClientRunSourceProgressIssue] {
  guard @sha.text_hex(wire) is Ok(digest) else { return Err(InvalidOriginal) }
  Ok({ inventory, original_cid: "sha256:" + digest, })
}

///|
/// The actual Source read Review may need the body of an already received
/// occurrence. Its authenticated inventory advances in the same waiting
/// transaction that stores those bodies.
pub struct ClientSourceReviewProgressUpdate {
  priv before_cid : String
  priv after : ClientEffectSourceReadProgress
  priv approved : ClientRunSourceReadApproval?
  wire : String
}

///|
pub fn ClientEffectSourceReadProgress::retain_review_bodies(
  self : Self,
  bodies : Array[(@strategy_view.SourceOccurrenceAddress, String)],
  max_bytes : Int32,
  max_nodes : Int32,
  fund : (Int32, Int32, Int32) -> Bool,
) -> Result[
  (ClientEffectSourceReadProgress, ClientSourceReviewProgressUpdate?),
  ClientRunSourceProgressIssue,
] {
  guard !bodies.is_empty() else { return Ok((self, None)) }
  self.inventory
  .retain_received_bodies(bodies)
  .bind(inventory => {
    inventory
    .journal_wire(max_bytes, max_nodes, fund)
    .bind(wire => {
      effect_source_read_progress(wire, inventory).map(after => {
        (
          after,
          Some({ before_cid: self.original_cid, after, approved: None, wire, }),
        )
      })
    })
  })
}

///|
/// Preserve an approval before advancing to another Source question. This
/// update is valid only in the Write archiving that same signed checkpoint.
pub fn ClientEffectSourceReadProgress::retain_pending_review_answer(
  self : Self,
  previous : ClientEffectReadReview,
  checkpoint_cid : String,
  max_bytes : Int32,
  max_nodes : Int32,
  fund : (Int32, Int32, Int32) -> Bool,
) -> Result[
  (ClientEffectSourceReadProgress, ClientSourceReviewProgressUpdate),
  ClientRunSourceProgressIssue,
] {
  guard previous.source_occurrence() is Some(occurrence) &&
    valid_client_request_cid(checkpoint_cid) else {
    return Err(ForeignStart)
  }
  let approval : ClientRunSourceReadApproval = {
    checkpoint_id: previous.checkpoint_id,
    checkpoint_cid,
  }
  self.inventory
  .retain_read_approval(occurrence.address, approval)
  .bind(inventory => {
    inventory
    .journal_wire(max_bytes, max_nodes, fund)
    .bind(wire => {
      effect_source_read_progress(wire, inventory).map(after => {
        (
          after,
          {
            before_cid: self.original_cid,
            after,
            approved: Some(approval),
            wire,
          },
        )
      })
    })
  })
}

///|
pub fn ClientSourceReviewProgressUpdate::retains_pending_answer(
  self : Self,
  artifact : @checkpoint.SealedCheckpoint,
) -> Bool {
  self.approved is Some(approval) &&
  approval.checkpoint_id == artifact.checkpoint.checkpoint_id &&
  approval.checkpoint_cid == artifact.checkpoint_cid
}

///|
pub fn ClientSourceReviewProgressUpdate::matches_before(
  self : Self,
  wire : String,
) -> Bool {
  @sha.text_hex(wire) is Ok(digest) && "sha256:" + digest == self.before_cid
}

///|
pub fn ClientEffectSourceReadContinuation::matches_body_update(
  self : Self,
  update : ClientSourceReviewProgressUpdate,
) -> Bool {
  self.matches_source_progress(update.after.inventory)
}

///|
/// This Review authorizes one original acquisition. It commits to the Run's
/// current Source inventory without storing a second list of Sources.
pub struct ClientEffectSourceReadContinuation {
  priv active : ClientEffectSourceReadOccurrence
  priv submission_cid : String
  priv progress : ClientRunSourceProgress
  wire : String
  interval : (String, String)?
}

///|
pub fn ClientEffectSourceReadOccurrence::ordinal(self : Self) -> Int32 {
  self.ordinal
}

///|
/// Compare with the authenticated inventory in the Write that saves the
/// Review, or in the original Read that lends the received bodies.
pub fn ClientEffectSourceReadContinuation::matches_source_progress(
  self : Self,
  original : ClientRunSourceProgress,
) -> Bool {
  self.progress.positions.length() == original.positions.length() &&
  self.progress.positions
  .iter()
  .all(item => original.positions.get(item.0) == Some(item.1))
}

///|
fn ClientEffectSourceReadContinuation::advances(
  self : Self,
  previous : Self?,
) -> Bool {
  guard previous is Some(original) else { return true }
  guard self.active.request == original.active.request &&
    physical_equal(self.active.definition, original.active.definition) &&
    physical_equal(
      self.active.allowed.compilation,
      original.active.allowed.compilation,
    ) &&
    self.active.account_tuple.principal ==
    original.active.account_tuple.principal &&
    self.submission_cid == original.submission_cid &&
    self.progress.positions.length() == original.progress.positions.length() &&
    (
      self.progress.observe(original.active.address) is Ok(Received(_)) ||
      self.progress.pending_read_approval(original.active.address) is Some(_)
    ) else {
    return false
  }
  if original.interval is Some((start, completed)) {
    guard self.interval is Some((next_start, next_completed)) &&
      start == next_start &&
      @publication.trusted_clock_not_before(Some(completed), next_completed) else {
      return false
    }
  }
  for (address, position) in original.progress.positions {
    guard self.progress.positions.get(address) is Some(actual) else {
      return false
    }
    match (position, actual) {
      (UnopenedSource, _) => ()
      _ if actual == position => ()
      _ => return false
    }
  }
  true
}

///|
pub fn issue_client_effect_source_read_continuation(
  active : ClientEffectSourceReadOccurrence,
  submission_cid : String,
  snapshot : ClientEffectSourceReadProgress,
  interval : (String, String)?,
) -> Result[ClientEffectSourceReadContinuation, ClientEffectReadIssue] {
  let progress = snapshot.inventory
  guard progress.observe(active.address) is Ok(NotStarted) &&
    progress.pending_read_approval(active.address) is None &&
    !progress
    .occurrences()
    .any(item => {
      item.1 is StartedUnconfirmed(_) || item.1 is ReceivedWithoutBody
    }) &&
    valid_client_request_cid(submission_cid) else {
    return Err(InvalidMaterial)
  }
  let has_receipts = progress
    .occurrences()
    .any(item => {
      item.0 is @strategy_view.DirectInput(_) && item.1 is Received(_)
    })
  match interval {
    None if has_receipts => return Err(InvalidMaterial)
    Some((start, end)) if !has_receipts ||
      !@publication.trusted_clock_not_before(Some(start), end) =>
      return Err(InvalidMaterial)
    _ => ()
  }
  let limits = client_checkpoint_journal_limits()
  guard client_effect_read_value({
      "version": Json(EFFECT_BOUND_SOURCE_CONTINUATION_VERSION),
      "run_definition_cid": Json(
        @publication.publication_contract_identity(active.definition),
      ),
      "unit_id": Json(
        client_effect_compilation_unit_id(active.allowed.compilation),
      ),
      "submission": effect_read_submission(
        active.request,
        submission_cid,
        active.account_tuple.principal,
      ),
      "occurrence": active.descriptor,
      "source_progress_cid": Json(snapshot.original_cid),
      "capture_started_at": interval.map_or(Json::null(), pair => Json(pair.0)),
      "capture_completed_at": interval.map_or(Json::null(), pair => Json(pair.1)),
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
  Ok({ active, submission_cid, progress, wire, interval, })
}

///|
fn read_client_effect_source_continuation(
  artifact : @checkpoint.SealedCheckpoint,
  wire : String,
) -> Result[
  (Int32, (String, String)?, @canonical.CanonicalValue),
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
    @canonical.object_field(saved, "source_progress_cid") is Some(String(cid)) &&
    valid_client_request_cid(cid) &&
    @canonical.object_field(saved, "occurrence") is Some(scope) &&
    @canonical.object_field(scope, "task") is Some(Number(ordinal)) &&
    ordinal >= 0.0 &&
    ordinal <= 2147483647.0 &&
    ordinal == ordinal.to_int().to_double() else {
    return Err(InvalidMaterial)
  }
  let interval = match
    (
      @canonical.object_field(saved, "capture_started_at"),
      @canonical.object_field(saved, "capture_completed_at"),
    ) {
    (Some(String(start)), Some(String(end))) if @publication.trusted_clock_not_before(
        Some(start),
        end,
      ) => Some((start, end))
    (Some(Null), Some(Null)) => None
    _ => return Err(InvalidMaterial)
  }
  Ok((ordinal.to_int(), interval, scope))
}

///|
/// Select the authenticated occurrence from current adoption, and verify its
/// exact original Run inventory against the saved commitment.
pub fn restore_client_effect_source_read_continuation(
  select_occurrence : (Int32) -> ClientEffectSourceReadOccurrence?,
  submission_cid : String,
  progress : ClientEffectSourceReadProgress,
  artifact : @checkpoint.SealedCheckpoint,
  wire : String,
) -> Result[ClientEffectSourceReadContinuation, ClientEffectReadIssue] {
  guard read_client_effect_source_continuation(artifact, wire)
    is Ok((ordinal, interval, _)) &&
    select_occurrence(ordinal) is Some(active) &&
    active.ordinal == ordinal else {
    return Err(InvalidMaterial)
  }
  issue_client_effect_source_read_continuation(
    active, submission_cid, progress, interval,
  ).bind(restored => {
    if restored.wire == wire {
      Ok(restored)
    } else {
      Err(InvalidMaterial)
    }
  })
}

///|
pub fn ClientEffectSourceReadContinuation::occurrence(
  self : Self,
) -> ClientEffectSourceReadOccurrence {
  self.active
}

///|
pub fn ClientEffectReadReview::source_reference(self : Self) -> String? {
  match self.owner.subject {
    SourceReadSubject(reference, _) | ParkedSourceReadSubject(reference, _) =>
      Some(reference)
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
    read_client_effect_source_continuation(artifact, continuation)
    is Ok((pending, _, pending_scope)) &&
    pending == slot &&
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
/// A parked grant must address this exact checked occurrence and the signed
/// checkpoint archived by the same Run's progress transition.
pub fn ClientEffectSourceReadOccurrence::restore_parked_review(
  self : Self,
  approval : ClientRunSourceReadApproval,
  materials : ClientEffectRunMaterials,
  closed : ClientEffectClosedOriginal,
  continuation : String,
  wire : String,
) -> Result[ClientEffectReadReview, ClientEffectReadIssue] {
  let original = closed.checkpoint
  guard closed.request == self.request &&
    closed.current is None &&
    approval.checkpoint_id == original.artifact.checkpoint.checkpoint_id &&
    approval.checkpoint_cid == original.artifact.checkpoint_cid &&
    read_client_effect_source_continuation(original.artifact, continuation)
    is Ok((ordinal, _, saved)) &&
    ordinal == self.ordinal &&
    client_effect_read_value(self.descriptor) is Some(proposed) &&
    canonical_effect_source_scope_equal(
      saved,
      proposed,
      client_checkpoint_journal_limits(),
    ) else {
    return Err(InvalidMaterial)
  }
  restore_client_effect_source_signing_review(
    self.request,
    materials,
    original,
    continuation,
    wire,
    _ => Some(self.account_tuple),
  ).map(review => {
    ..review,
    owner: {
      ..review.owner,
      subject: ParkedSourceReadSubject(self.source_ref, approval),
    },
  })
}

///|
/// The parked review has already been bound to the checked occurrence.
/// No active resume owner is supplied by this retained signed answer.
pub fn ClientEffectReadPermit::current_for_parked_source(
  self : Self,
  account : @authorization.AdmittedAccountConfiguration,
  tuple : @authorization.AccessTuple,
  at : String,
) -> Bool {
  self.review.owner.subject is ParkedSourceReadSubject(_, _) &&
  self.approval is Some(_) &&
  tuple == self.review.tuple &&
  self.current_for_bound_read(account, tuple, at)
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
