///|
/// Select the cut belonging to this Run and invocation scope. The point
/// carries the original private wire bound and supplies no dispatch authority.
pub fn ClientRunJournalRowOriginal::resource_cut_target(
  self : ClientRunJournalRowOriginal,
  scope : @publication.BoundModelInvocationScope,
) -> ClientJournalPhysicalBodyTarget? {
  let (run, _, _) = self.decoded
  let (_, definition_cid, _) = @publication.model_invocation_scope_run(scope)
  guard @publication.publication_contract_identity(run.definition) ==
    definition_cid else {
    return None
  }
  let request_cid = client_request_scope_cid(run.request)
  let scope_cid = @publication.model_invocation_scope_cid(scope)
  Some({
    key: {
      namespace_name: CLIENT_MODEL_RESOURCE_CUT_NAMESPACE,
      key: request_cid + ":" + scope_cid,
    },
    max_body_bytes: CLIENT_MODEL_RESOURCE_CUT_MAX_WIRE_BYTES.to_int64(),
  })
}

///|
/// The original encrypted holding follows the same Run and Model scope as its
/// cut. Its reference is separate because the holding precedes the cut Link.
pub fn ClientRunJournalRowOriginal::resource_state_target(
  self : Self,
  scope : @publication.BoundModelInvocationScope,
  holding_cid : String,
) -> ClientJournalPhysicalKey? {
  guard @publication.valid_contract_cid(holding_cid) &&
    self.resource_cut_target(scope) is Some(cut) else {
    return None
  }
  Some({ ..cut.key, key: cut.key.key + ":" + holding_cid, })
}

///|
/// Project a cut from the Run and the ordered Model evidence taken in the same
/// Read. The caller must still guard the exact records on the matching Write.
pub fn ClientRunJournalRowOriginal::resource_cut_data(
  self : Self,
  row : ClientJournalPhysicalRow,
  scope : @publication.BoundModelInvocationScope,
  fixed_input_receipt_cid : String,
  slots : FixedArray[@publication.ModelJournalCutSlot],
  fund : (Int64) -> Bool,
) -> Json? {
  let (run, _, _) = self.decoded
  guard row.key == client_request_scope_cid(run.request) &&
    row.body == self.body &&
    row.revision >= 0L &&
    row.revision < 9007199254740991L &&
    self.resource_cut_target(scope) is Some(_) &&
    run.dispatch_reserved &&
    run.physical_start_claimed &&
    !run.cancellation_requested() else {
    return None
  }
  let mut continuation : @publication.ModelJournalCutContinuation? = None
  if run.checkpoint is Some(wire) {
    guard fund(wire.length().to_int64() * 6L) &&
      decode_client_checkpoint_journal_row(
        wire,
        run.definition,
        client_checkpoint_journal_limits(),
      )
      is Ok(checkpoint) else {
      return None
    }
    if checkpoint.state.status == @publication.Resuming {
      guard checkpoint.resume_intent_id is Some(intent_id) &&
        checkpoint.resume_intent is Some(intent) &&
        intent.state is @checkpoint.ResumeClaimed &&
        checkpoint.resolution_cid is Some(resolution_cid) &&
        intent.generation > 0L else {
        return None
      }
      continuation = Some({
        checkpoint_cid: checkpoint.artifact.checkpoint_cid,
        intent_id,
        claimant: intent.claimant,
        generation: intent.generation,
        resolution_cid,
      })
    }
  }
  guard fund(slots.length().to_int64() * 2048L + 4096L) else { return None }
  // On the combined Journal run_version is the exact Run row's revision + 1.
  @publication.model_journal_cut_json(
    scope,
    fixed_input_receipt_cid,
    row.revision + 1L,
    continuation,
    slots,
  )
}

///|
pub(all) enum ClientModelResourceCutPhase {
  CutLinked
  CutPrepared
  CutAttempted
  CutConfirmed
}

///|
/// The previously checked parked link and the phase this Write is attempting.
/// The combined Journal owns the durable record built from these inputs.
pub(all) struct ClientModelResourceCutTransition {
  phase : ClientModelResourceCutPhase
  operation_id : String
  linked_cut_wire : String
  resource_state_cid : String
}

///|
fn ClientModelResourceCutPhase::revision(self : Self) -> Int64 {
  match self {
    CutLinked => 0L
    CutPrepared => 1L
    CutAttempted => 2L
    CutConfirmed => 3L
  }
}

///|
priv struct ClientModelResourceCutRecord {
  phase : ClientModelResourceCutPhase
  scope_cid : String
  definition_cid : String
  operation_id : String
  linked_cut_wire : String
  resource_state_cid : String?
}

///|
fn write_client_model_resource_cut_record(
  writer : @encode.Writer,
  scope : @publication.BoundModelInvocationScope,
  transition : ClientModelResourceCutTransition,
  link : String,
) -> Unit raise @encode.EncodeFailure {
  let (run_id, definition_cid, _) = @publication.model_invocation_scope_run(
    scope,
  )
  let boundary = @publication.model_invocation_scope_boundary(scope)
  let phase = match transition.phase {
    CutLinked => "ready"
    CutPrepared => "prepared"
    CutAttempted => "attempted"
    CutConfirmed => "confirmed"
  }
  @encode.begin_object(writer)
  @encode.key(writer, "operation_id")
  @encode.string_value(writer, transition.operation_id)
  @encode.key(writer, "identity")
  @encode.begin_object(writer)
  @encode.key(writer, "runId")
  @encode.string_value(writer, run_id)
  @encode.key(writer, "runDefinitionCid")
  @encode.string_value(writer, definition_cid)
  @encode.key(writer, "preparedInvocationCid")
  @encode.string_value(
    writer,
    @publication.model_invocation_scope_prepared_cid(scope),
  )
  @encode.key(writer, "scopeCid")
  @encode.string_value(writer, @publication.model_invocation_scope_cid(scope))
  @encode.key(writer, "providerBindingCid")
  @encode.string_value(
    writer,
    @publication.model_invocation_scope_provider_cid(scope),
  )
  @encode.key(writer, "inputArtifactCid")
  @encode.string_value(
    writer,
    @publication.model_invocation_scope_input_cid(scope),
  )
  @encode.key(writer, "taskIndex")
  @encode.number_value(writer, boundary.task_index.to_double())
  @encode.key(writer, "strategyRevision")
  @encode.number_value(writer, boundary.strategy_revision.to_double())
  @encode.end_object(writer)
  @encode.key(writer, "linked_cut_wire")
  @encode.string_value(writer, link)
  @encode.key(writer, "request_binding")
  if transition.phase is CutLinked {
    @encode.null_value(writer)
  } else {
    @encode.begin_object(writer)
    @encode.key(writer, "operation_id")
    @encode.string_value(writer, transition.operation_id)
    @encode.key(writer, "resource_state_cid")
    @encode.string_value(writer, transition.resource_state_cid)
    @encode.end_object(writer)
  }
  @encode.key(writer, "phase")
  @encode.string_value(writer, phase)
  @encode.end_object(writer)
}

///|
fn encode_client_model_resource_cut_record(
  scope : @publication.BoundModelInvocationScope,
  transition : ClientModelResourceCutTransition,
  link : String,
  fund : (Int64) -> Bool,
) -> Bytes? {
  try {
    let meter = @encode.measuring_writer(
      CLIENT_MODEL_RESOURCE_CUT_MAX_WIRE_BYTES,
      32,
      4,
    )
    write_client_model_resource_cut_record(meter, scope, transition, link)
    let bytes = @encode.finish_measurement(meter)
    // The writer's UTF-16 buffer and finished text can overlap the byte copy.
    guard fund(5L * bytes.to_int64()) else { return None }
    let writer = @encode.writer(bytes, 32, 4)
    write_client_model_resource_cut_record(writer, scope, transition, link)
    Some(@utf8.encode(@encode.finish(writer)))
  } catch {
    _ => None
  }
}

///|
fn read_client_model_resource_cut_record(
  body : Bytes,
  scope : @publication.BoundModelInvocationScope?,
) -> ClientModelResourceCutRecord? {
  let maximum = CLIENT_MODEL_RESOURCE_CUT_MAX_WIRE_BYTES
  guard body.length() > 0 &&
    body.length() <= maximum &&
    @source.parse_json_bytes_preserving(body, {
      max_input_bytes: maximum,
      max_nodes: 32,
      max_depth: 4,
    })
    is Ok(source) &&
    @decode.admit(source, {
      max_nodes: 32,
      max_depth: 4,
      max_string_bytes: maximum,
      max_total_string_bytes: maximum,
    })
    is Ok(cursor) &&
    @decode.closed_object(cursor, [
      "operation_id", "identity", "linked_cut_wire", "request_binding", "phase",
    ])
    is Ok(fields) &&
    @decode.lookup(fields, "identity").bind(identity => {
      @decode.closed_object(identity, [
        "runId", "runDefinitionCid", "preparedInvocationCid", "scopeCid", "providerBindingCid",
        "inputArtifactCid", "taskIndex", "strategyRevision",
      ]).to_option()
    })
    is Some(identity) &&
    client_checkpoint_text(fields, "operation_id") is Some(operation_id) &&
    !operation_id.is_empty() &&
    client_checkpoint_text(fields, "linked_cut_wire") is Some(linked_cut_wire) &&
    !linked_cut_wire.is_empty() &&
    @decode.lookup(fields, "request_binding") is Some(binding) else {
    return None
  }
  guard client_checkpoint_text(identity, "runId") is Some(run_id) &&
    !run_id.is_empty() &&
    client_checkpoint_text(identity, "runDefinitionCid") is Some(definition_cid) &&
    client_checkpoint_text(identity, "preparedInvocationCid")
    is Some(prepared_cid) &&
    client_checkpoint_text(identity, "scopeCid") is Some(scope_cid) &&
    client_checkpoint_text(identity, "providerBindingCid") is Some(provider_cid) &&
    client_checkpoint_text(identity, "inputArtifactCid") is Some(input_cid) &&
    [definition_cid, prepared_cid, scope_cid, provider_cid, input_cid].all(
      @publication.valid_contract_cid,
    ) &&
    @decode.lookup(identity, "taskIndex").bind(index => {
      @decode.safe_integer(index).to_option()
    })
    is Some(task_index) &&
    task_index >= 0L &&
    @decode.lookup(identity, "strategyRevision").bind(revision => {
      @decode.safe_integer(revision).to_option()
    })
    is Some(strategy_revision) &&
    strategy_revision >= 0L else {
    return None
  }
  if scope is Some(scope) {
    let (original_run, original_definition, _) = @publication.model_invocation_scope_run(
      scope,
    )
    let boundary = @publication.model_invocation_scope_boundary(scope)
    guard run_id == original_run &&
      definition_cid == original_definition &&
      prepared_cid == @publication.model_invocation_scope_prepared_cid(scope) &&
      scope_cid == @publication.model_invocation_scope_cid(scope) &&
      provider_cid == @publication.model_invocation_scope_provider_cid(scope) &&
      input_cid == @publication.model_invocation_scope_input_cid(scope) &&
      task_index == boundary.task_index &&
      strategy_revision == boundary.strategy_revision else {
      return None
    }
  }
  let phase = match client_checkpoint_text(fields, "phase") {
    Some("ready") => CutLinked
    Some("prepared") => CutPrepared
    Some("attempted") => CutAttempted
    Some("confirmed") => CutConfirmed
    _ => return None
  }
  if phase is CutLinked {
    guard @decode.is_null(binding) else { return None }
    return Some({
      phase,
      scope_cid,
      definition_cid,
      operation_id,
      linked_cut_wire,
      resource_state_cid: None,
    })
  }
  guard @decode.closed_object(binding, ["operation_id", "resource_state_cid"])
    is Ok(request) &&
    client_checkpoint_text(request, "operation_id") == Some(operation_id) &&
    client_checkpoint_text(request, "resource_state_cid")
    is Some(resource_state_cid) &&
    @publication.valid_contract_cid(resource_state_cid) else {
    return None
  }
  Some({
    phase,
    scope_cid,
    definition_cid,
    operation_id,
    linked_cut_wire,
    resource_state_cid: Some(resource_state_cid),
  })
}

///|
pub(all) enum ClientModelResourceCutWriteIssue {
  InvalidCutOriginal
  CutResumeClaimStale
}

///|
/// Preserve the exact linked wire and invalidation request across the existing
/// sequence of Writes. The caller supplies the current Run and existing lease
/// from this Write, as for the Model Entry, and proves the parked original.
pub fn prepare_client_model_resource_cut_write(
  run_row : ClientJournalPhysicalRow,
  run_original : ClientRunJournalRowOriginal,
  scope : @publication.BoundModelInvocationScope,
  previous : ClientJournalPhysicalRow?,
  next : ClientModelResourceCutTransition,
  resume_claim : (ClientModelResumeLease, Int64)?,
  fund : (Int64) -> Bool,
  cut_originals~ : FixedArray[ClientJournalPhysicalExactRow] = [],
  cut_absences~ : FixedArray[ClientJournalPhysicalKey] = [],
) -> Result[ClientJournalPhysicalWritePlan, ClientModelResourceCutWriteIssue] {
  let (run, _, _) = run_original.decoded
  let run_key = client_request_scope_cid(run.request)
  guard run_row.key == run_key &&
    run_row.revision >= 0L &&
    run_row.body == run_original.body &&
    run.dispatch_reserved &&
    run.physical_start_claimed &&
    !run.cancellation_requested() &&
    @publication.valid_contract_cid(next.resource_state_cid) &&
    !next.operation_id.is_empty() &&
    !next.linked_cut_wire.is_empty() &&
    run_original.resource_cut_target(scope) is Some(target) else {
    return Err(InvalidCutOriginal)
  }
  if resume_claim is Some((lease, at_ms)) &&
    !lease.permits_entry(
      run,
      @publication.model_invocation_scope_cid(scope),
      at_ms,
    ) {
    return Err(CutResumeClaimStale)
  }
  let exact = [{ namespace_name: "client_runs", row: run_row, }]
  for row in cut_originals {
    exact.push(row)
  }
  let guards = FixedArray::from_array(exact)
  guard encode_client_model_cut_link(next, guards, cut_absences, fund)
    is Some((link, retained)) &&
    encode_client_model_resource_cut_record(scope, next, link, bytes => {
      fund(retained + bytes)
    })
    is Some(next_body) else {
    return Err(InvalidCutOriginal)
  }
  match previous {
    None => {
      guard next.phase is CutLinked else { return Err(InvalidCutOriginal) }
      Ok({
        guards,
        mutations: [
          { target: target.key, expected_revision: None, body: next_body, },
        ],
        exact_replacement: None,
      })
    }
    Some(prior) => {
      guard prior.key == target.key.key &&
        read_client_model_resource_cut_record(prior.body, Some(scope))
        is Some(before) &&
        before.phase.revision() == prior.revision &&
        next.phase.revision() == prior.revision + 1L &&
        before.operation_id == next.operation_id &&
        before.linked_cut_wire == link &&
        (
          before.phase is CutLinked ||
          before.resource_state_cid == Some(next.resource_state_cid)
        ) else {
        return Err(InvalidCutOriginal)
      }
      Ok({
        guards,
        mutations: [],
        exact_replacement: Some({
          original: { namespace_name: target.key.namespace_name, row: prior, },
          revision: next.phase.revision(),
          body: next_body,
        }),
      })
    }
  }
}
