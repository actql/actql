///|
pub(all) enum ClientCapturedSourceLogicalIssue {
  ForeignPrepared
  ForeignIdentity
  ForeignRequirement
  Encoding(@encode.EncodeFailure)
  Evidence(@publication.RunEvidenceValueIssue)
  Admission(@publication.SourceInputLogicalIssue)
}

///|
/// Issue the logical input from the exact measured capture and checked task.
/// The existing source owner proves acquisition completion; this identity
/// grants neither physical source access nor permission to restart it.
pub fn issue_captured_source_input_logical(
  graph : @strategy.CheckedDAG,
  source : @query.CapturedInputSource,
  identity : @query.CapturedSourceRelationIdentity,
  requirement : @planning.QueryRequirement,
  task~ : Int32 = 0,
  before_body? : (Int32, Int32, Int32) -> Bool,
) -> Result[@publication.RunEvidenceValue, ClientCapturedSourceLogicalIssue] {
  let program = @checked.source_identity(@strategy.graph_program(graph))
  guard graph.is_capture_task(task) &&
    @strategy.graph_task_owner(graph, task) is Some(source_owner) &&
    @query.captured_source_matches(source, program, source_owner) else {
    return Err(ForeignPrepared)
  }
  if !@query.captured_source_relation_identity_matches_source(identity, source) {
    return Err(ForeignIdentity)
  }
  guard @strategy.graph_task_owner(graph, task) is Some(owner) else {
    return Err(ForeignPrepared)
  }
  if !physical_equal(@planning.query_requirement_program(requirement), program) ||
    !physical_equal(
      @query.query_sequence_owner(
        @planning.query_material_owner(
          @planning.query_requirement_material(requirement),
        ),
      ),
      owner,
    ) {
    return Err(ForeignRequirement)
  }
  let rows = @query.captured_source_relation_logical_cid(identity)
  let schema = @query.captured_source_relation_schema_cid(identity)
  let source_contract = @planning.query_requirement_source(requirement).1
  seal_client_source_input_logical(rows, schema, source_contract, before_body?)
}

///|
/// A complete original Source input is not a completed Compute task. Bind it
/// to the same checked task owner without requiring or fabricating a Query
/// residual/captured Step. The Source owner supplies completion and liveness.
pub fn issue_captured_whole_source_input_logical(
  graph : @strategy.CheckedDAG,
  source : @query.CapturedInputSource,
  identity : @query.CapturedSourceRelationIdentity,
  acquisition : @acquisition.SourceAcquisition,
  task~ : Int32 = 0,
  before_body? : (Int32, Int32, Int32) -> Bool,
) -> Result[@publication.RunEvidenceValue, ClientCapturedSourceLogicalIssue] {
  issue_source_acquisition_logical(
    graph,
    source,
    identity,
    acquisition,
    task,
    allow_ordered=false,
    before_body,
  )
}

///|
/// The logical relation for an exclusive ordered acquisition is only the
/// published Take. Its original table has no exported row identity.
pub fn issue_selected_source_logical(
  graph : @strategy.CheckedDAG,
  source : @query.CapturedInputSource,
  identity : @query.CapturedSourceRelationIdentity,
  acquisition : @acquisition.SourceAcquisition,
  task~ : Int32 = 0,
) -> Result[@publication.RunEvidenceValue, ClientCapturedSourceLogicalIssue] {
  issue_source_acquisition_logical(
    graph,
    source,
    identity,
    acquisition,
    task,
    allow_ordered=true,
    None,
  )
}

///|
fn issue_source_acquisition_logical(
  graph : @strategy.CheckedDAG,
  source : @query.CapturedInputSource,
  identity : @query.CapturedSourceRelationIdentity,
  acquisition : @acquisition.SourceAcquisition,
  task : Int32,
  before_body : ((Int32, Int32, Int32) -> Bool)?,
  allow_ordered~ : Bool,
) -> Result[@publication.RunEvidenceValue, ClientCapturedSourceLogicalIssue] {
  let program = @checked.source_identity(@strategy.graph_program(graph))
  guard task >= 0 &&
    @strategy.graph_task_owner(graph, task) is Some(owner) &&
    @query.captured_source_matches(source, program, owner) else {
    return Err(ForeignPrepared)
  }
  let matches = if allow_ordered {
    @query.captured_source_matches_selected_acquisition(source, acquisition)
  } else {
    @query.captured_source_matches_input_acquisition(source, acquisition)
  }
  guard matches else { return Err(ForeignPrepared) }
  if !@query.captured_source_relation_identity_matches_source(identity, source) {
    return Err(ForeignIdentity)
  }
  guard @planning.source_acquisition_evidence_facts(acquisition) is Some(facts) else {
    return Err(ForeignRequirement)
  }
  seal_client_source_input_logical(
    @query.captured_source_relation_logical_cid(identity),
    @query.captured_source_relation_schema_cid(identity),
    facts.source_contract_cid,
    before_body?,
  )
}

///|
/// The callers prove their live capture tuple before sharing this wire codec.
/// No row, Source, task completion or custody owner is reconstructed here.
fn seal_client_source_input_logical(
  rows : String,
  schema : String,
  source_contract : String,
  before_body? : (Int32, Int32, Int32) -> Bool,
) -> Result[@publication.RunEvidenceValue, ClientCapturedSourceLogicalIssue] {
  let order = "{\"stable\":false,\"keys\":[]}"
  if before_body is Some(reserve) {
    let (bytes, nodes, depth) = @publication.measure_run_evidence_body(
      "source_input_logical",
      4096,
      128,
      16,
      writer => {
        emit_client_source_input_logical(writer, rows, schema, source_contract)
      },
    ) catch {
      issue => return Err(Encoding(issue))
    }
    if !reserve(bytes, nodes, depth) {
      return Err(Encoding(@encode.OutputLimit))
    }
  }
  let writer = @encode.writer(4096, 128, 16) catch {
    issue => return Err(Encoding(issue))
  }
  emit_client_source_input_logical(writer, rows, schema, source_contract) catch {
    issue => return Err(Encoding(issue))
  }
  let body = @encode.finish(writer) catch {
    issue => return Err(Encoding(issue))
  }
  let evidence = match
    @publication.seal_run_evidence_value(
      "source_input_logical", body, 4096, 128, 16,
    ) {
    Ok(value) => value
    Err(issue) => return Err(Evidence(issue))
  }
  match
    @publication.admit_completed_source_input_logical(
      evidence, rows, schema, source_contract, order, 4096, 128, 16,
    ) {
    Ok(_) => Ok(evidence)
    Err(issue) => Err(Admission(issue))
  }
}

///|
fn emit_client_source_input_logical(
  writer : @encode.Writer,
  rows : String,
  schema : String,
  source_contract : String,
) -> Unit raise @encode.EncodeFailure {
  @encode.begin_object(writer)
  @encode.key(writer, "version")
  @encode.string_value(writer, "actql-source-input-logical/0.1")
  @encode.key(writer, "logical_relation_cid")
  @encode.string_value(writer, rows)
  @encode.key(writer, "relation_schema_cid")
  @encode.string_value(writer, schema)
  @encode.key(writer, "source_contract_cid")
  @encode.string_value(writer, source_contract)
  @encode.key(writer, "completeness")
  @encode.string_value(writer, "complete")
  @encode.key(writer, "ordering_evidence")
  @encode.begin_object(writer)
  @encode.key(writer, "stable")
  @encode.bool_value(writer, false)
  @encode.key(writer, "keys")
  @encode.begin_array(writer)
  @encode.end_array(writer)
  @encode.end_object(writer)
  @encode.end_object(writer)
}

///|
/// Result derivation refers to distinct relation identities. The Run's
/// separately retained Source evidence still records every capture occurrence.
pub fn client_result_input_relation_cids(
  identities : Iter[@query.CapturedSourceRelationIdentity],
) -> Array[String] {
  let result = []
  let seen : Set[String] = Set([])
  for identity in identities {
    let cid = @query.captured_source_relation_logical_cid(identity)
    if !seen.contains(cid) {
      seen.insert(cid)
      result.push(cid)
    }
  }
  result
}
