///|
const CLIENT_RUN_EXECUTION_DECISION_NAMESPACE : String = "client_run_execution_decisions"

///|
#derive(Eq, Debug)
pub(all) enum ClientRunExecutionDecisionIssue {
  ForeignOriginal
  InvalidOriginal
  CapacityExceeded
}

///|
/// The validated attempt evidence of one original Run. The point observation
/// that supplies this value still owns authorization and Current.
pub struct ClientRunExecutionDecision {
  definition_cid : String
  task : Int32
  attempt : Int32
  value : @canonical.CanonicalValue
}

///|
/// A changed Run row can still carry the same immutable originals. Decode
/// its outer state without reopening the retained compiler or policy packets.
pub fn refresh_client_run_execution_decision_parent(
  original : ClientRetainedRunJournalRow,
  row : ClientJournalPhysicalRow,
  fund : (ClientRunJournalConstruction) -> Result[
    Unit,
    ClientJournalDecodingIssue,
  ],
) -> Result[ClientRetainedRunJournalRow, ClientRunExecutionDecisionIssue] {
  guard row.key == original.row.key &&
    row.revision > original.row.revision &&
    decode_client_run_journal_row_with_retained_identity(
      original.row.body,
      original.original.request,
      original.original.definition,
      require_retained_identity=true,
      before_construction=Some(fund),
    )
    is Ok((before, policy, observation)) &&
    decode_client_run_journal_row_with_retained_identity(
      row.body,
      original.original.request,
      original.original.definition,
      require_retained_identity=true,
      before_construction=Some(fund),
    )
    is Ok((after, next_policy, next_observation)) &&
    after.physical_start_claimed &&
    !after.cancellation_requested() &&
    after.checkpoint == before.checkpoint &&
    after.publication_binding == before.publication_binding &&
    after.publication_policy_originals == before.publication_policy_originals &&
    after.effect_material_originals == before.effect_material_originals &&
    after.task_materials_cid == before.task_materials_cid &&
    policy == next_policy &&
    observation == next_observation else {
    return Err(ForeignOriginal)
  }
  Ok({ row, original: original.original, })
}

///|
pub fn client_run_execution_decision_point(
  request : ClientRequestIdentity,
  task : Int32,
  attempt : Int32,
) -> ClientJournalPhysicalKey {
  let scope = client_request_scope_cid(request)
  {
    namespace_name: CLIENT_RUN_EXECUTION_DECISION_NAMESPACE,
    key: "\{scope}:\{task}:\{attempt}",
  }
}

///|
fn decode_run_execution_decision(
  wire : String,
  definition_cid : String,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  fund_wire~ : ((Int32) -> Bool)? = None,
) -> Result[ClientRunExecutionDecision, ClientRunExecutionDecisionIssue] {
  guard @scalar.admit_utf8_length(wire, max_bytes) is Ok(bytes) else {
    return Err(CapacityExceeded)
  }
  if fund_wire is Some(fund) && !fund(bytes) {
    return Err(CapacityExceeded)
  }
  guard @publication.parse_interactive_run_control_shape(
      "run_execution_attempt", wire, bytes, max_nodes, max_depth,
    )
    is Ok(value) &&
    @canonical.object_field(value, "task") is Some(Number(task)) &&
    @canonical.object_field(value, "attempt") is Some(Number(attempt)) &&
    @canonical.object_field(value, "candidates") is Some(Array(candidates)) else {
    return Err(InvalidOriginal)
  }
  let mut selected = false
  for index in 0..<@canonical.array_count(candidates) {
    let candidate = @canonical.array_at(candidates, index).unwrap()
    if @canonical.object_field(candidate, "state") is Some(String("selected")) {
      if selected {
        return Err(InvalidOriginal)
      }
      selected = true
    }
  }
  if !selected {
    return Err(InvalidOriginal)
  }
  Ok({ definition_cid, task: task.to_int(), attempt: attempt.to_int(), value, })
}

///|
/// Bind new attempt evidence to the actual original Run row. The caller's
/// existing mutation owner supplies the limits and executes this plan in its
/// fenced Write. An ambiguous acknowledgement can use matches_successor.
pub fn prepare_client_run_execution_decision_write(
  parent : ClientRetainedRunJournalRow,
  attempt_wire : String,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  fund_record~ : ((Int64) -> Bool)? = None,
) -> Result[ClientJournalPhysicalWritePlan, ClientRunExecutionDecisionIssue] {
  let definition_cid = @publication.publication_contract_identity(
    parent.original.definition,
  )
  let framing_bytes = 66 + definition_cid.length()
  if max_bytes <= framing_bytes {
    return Err(CapacityExceeded)
  }
  let decision = match
    decode_run_execution_decision(
      attempt_wire,
      definition_cid,
      max_bytes - framing_bytes,
      max_nodes,
      max_depth,
      fund_wire=fund_record.map(fund => {
        wire_bytes => fund(wire_bytes.to_int64() + framing_bytes.to_int64())
      }),
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let point = client_run_execution_decision_point(
    parent.original.request,
    decision.task,
    decision.attempt,
  )
  let payload = definition_cid + "\n" + attempt_wire
  guard @sha.text_hex(payload) is Ok(digest) else {
    return Err(InvalidOriginal)
  }
  Ok({
    guards: [{ namespace_name: "client_runs", row: parent.row, }],
    mutations: [
      {
        target: point,
        expected_revision: None,
        body: @utf8.encode(digest + "\n" + payload),
      },
    ],
    exact_replacement: None,
  })
}

///|
/// Decode an actual stored attempt, with the parent's Definition CID and the
/// attempt coordinates checked against the read's original key.
pub fn read_client_run_execution_decision(
  parent : ClientRetainedRunJournalRow,
  row : ClientJournalPhysicalRow,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[ClientRunExecutionDecision, ClientRunExecutionDecisionIssue] {
  decode_client_run_execution_decision_record(
    parent.original.request,
    parent.original.definition,
    row,
    max_bytes,
    max_nodes,
    max_depth,
  )
}

///|
fn decode_client_run_execution_decision_record(
  request : ClientRequestIdentity,
  original_definition : @publication.PublicationContract,
  row : ClientJournalPhysicalRow,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[ClientRunExecutionDecision, ClientRunExecutionDecisionIssue] {
  if row.body.length() > max_bytes {
    return Err(CapacityExceeded)
  }
  guard row.revision == 0L else { return Err(InvalidOriginal) }
  let body = @utf8.decode(row.body) catch { _ => return Err(InvalidOriginal) }
  let definition_cid = @publication.publication_contract_identity(
    original_definition,
  )
  guard body.split("\n").to_array() is [digest, definition, wire] &&
    digest.length() == 64 &&
    @sha.text_hex(body.unsafe_substring(start=65, end=body.length()))
    is Ok(expected) &&
    digest == expected else {
    return Err(InvalidOriginal)
  }
  guard definition == definition_cid else { return Err(ForeignOriginal) }
  let decision = match
    decode_run_execution_decision(
      wire.to_owned(),
      definition_cid,
      max_bytes - 66 - definition_cid.length(),
      max_nodes,
      max_depth,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  guard row.key ==
    client_run_execution_decision_point(
      request,
      decision.task,
      decision.attempt,
    ).key else {
    return Err(ForeignOriginal)
  }
  Ok(decision)
}

///|
pub(all) enum ClientRunExecutionDecisionReadIssue[E] {
  Observation(E)
  InvalidDecision(ClientRunExecutionDecisionIssue)
}

///|
pub(all) enum ClientRunExecutionDecisionRange {
  RunDecisions
  TaskDecisions(Int32)
}

///|
/// A single authorized Journal snapshot supplies the headers and exact bodies.
/// Once the key leaves this Run's prefix, its body is never acquired. The
/// existing observation budgets cap aggregate retained bytes and output nodes.
pub fn[E] read_client_run_execution_attempts(
  request : ClientRequestIdentity,
  definition : @publication.PublicationContract,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  range~ : ClientRunExecutionDecisionRange,
  next : (String, String) -> Result[ClientJournalPhysicalHeader?, E],
  read : (ClientJournalPhysicalKey, Int64) -> Result[
    ClientJournalPhysicalRow?,
    E,
  ],
) -> Result[
  Array[ClientRunExecutionDecision],
  ClientRunExecutionDecisionReadIssue[E],
] {
  let namespace_name = CLIENT_RUN_EXECUTION_DECISION_NAMESPACE
  let run_prefix = client_request_scope_cid(request) + ":"
  let prefix = match range {
    RunDecisions => run_prefix
    TaskDecisions(task) => run_prefix + task.to_string() + ":"
  }
  let mut after = prefix
  let mut remaining = max_bytes.to_int64()
  let decisions : Array[ClientRunExecutionDecision] = []
  while true {
    let header = match next(namespace_name, after) {
      Ok(None) => break
      Ok(Some(value)) => value
      Err(issue) => return Err(Observation(issue))
    }
    if header.key[:].lexical_compare(after[:]) <= 0 {
      return Err(InvalidDecision(InvalidOriginal))
    }
    if !header.key.has_prefix(prefix) {
      break
    }
    if header.body_bytes <= 0L || header.body_bytes > remaining {
      return Err(InvalidDecision(CapacityExceeded))
    }
    let row = match
      read({ namespace_name, key: header.key, }, header.body_bytes) {
      Ok(Some(value)) if value.key == header.key &&
        value.revision == header.revision &&
        value.body.length().to_int64() == header.body_bytes => value
      Ok(_) => return Err(InvalidDecision(InvalidOriginal))
      Err(issue) => return Err(Observation(issue))
    }
    match
      decode_client_run_execution_decision_record(
        request,
        definition,
        row,
        remaining.to_int(),
        max_nodes,
        max_depth,
      ) {
      Ok(decision) => decisions.push(decision)
      Err(issue) => return Err(InvalidDecision(issue))
    }
    remaining -= header.body_bytes
    after = header.key
  }
  decisions.sort_by((left, right) => {
    let comparison = left.task.compare(right.task)
    if comparison != 0 {
      comparison
    } else {
      left.attempt.compare(right.attempt)
    }
  })
  Ok(decisions)
}

///|
pub fn emit_client_run_execution_attempts(
  writer : @encode.Writer,
  decisions : Array[ClientRunExecutionDecision],
) -> Unit raise @encode.EncodeFailure {
  @encode.begin_array(writer)
  for decision in decisions {
    @canonical.emit_value(decision.value, writer)
  }
  @encode.end_array(writer)
}

///|
pub fn client_run_execution_attempts_wire(
  decisions : Array[ClientRunExecutionDecision],
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  fund_output~ : ((Int32, Int32, Int32) -> Bool)? = None,
) -> Result[String?, ClientRunExecutionDecisionIssue] {
  if decisions.is_empty() {
    return Ok(None)
  }
  encode_client_execution_decision(
    max_bytes,
    max_nodes,
    max_depth,
    writer => emit_client_run_execution_attempts(writer, decisions),
    fund_output,
  ).map(wire => Some(wire))
}

///|
fn encode_client_execution_decision(
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  emit : (@encode.Writer) -> Unit raise @encode.EncodeFailure,
  fund_output : ((Int32, Int32, Int32) -> Bool)?,
) -> Result[String, ClientRunExecutionDecisionIssue] {
  try {
    if fund_output is Some(fund) {
      let measure = @encode.measuring_writer(max_bytes, max_nodes, max_depth)
      emit(measure)
      let (bytes, nodes, depth) = @encode.finish_measurement_usage(measure)
      if !fund(bytes, nodes, depth) {
        return Err(CapacityExceeded)
      }
    }
    let writer = @encode.writer(max_bytes, max_nodes, max_depth)
    emit(writer)
    Ok(@encode.finish(writer))
  } catch {
    @encode.OutputLimit => Err(CapacityExceeded)
    _ => Err(InvalidOriginal)
  }
}
