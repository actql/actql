///|
pub(all) enum ResidentSourcePublicationObservationIssue {
  Unavailable
  Identity(@query.CapturedSourceIssue)
  Logical(@host.ClientCapturedSourceLogicalIssue)
  Evidence(@duckdb_host.NativeSourceEvidenceIssue)
}

///|
/// Evidence from one actual, still retained acquisition. Original requirement,
/// schema validation and result receipt custody remain with the existing Source
/// owner. This is neither a public Result nor a durable restoration handle.
struct ResidentSourcePublicationObservation {
  evidence : @publication.RunEvidenceValue
  logical : @publication.RunEvidenceValue
  source_ref : String
  source_contract_cid : String
  policy_cid : String
  capture : @query.CapturedInputSource
  identity : @query.CapturedSourceRelationIdentity
  requirement : @planning.QueryRequirement
}

///|
pub fn resident_source_publication_observation_values(
  value : ResidentSourcePublicationObservation,
) -> (
  @publication.RunEvidenceValue,
  @publication.RunEvidenceValue,
  String,
  String,
  String,
) {
  (
    value.evidence,
    value.logical,
    value.source_ref,
    value.source_contract_cid,
    value.policy_cid,
  )
}

///|
/// The caller supplies the original acquisition completion time and current
/// Source authority. No provider query is opened, no Policy is invented or
/// weakened, and no publication permission is inferred from the capture.
pub fn ResidentSourceCompute::source_publication_observation(
  self : ResidentSourceCompute,
  authority_scope_cid : String,
  captured_at : String,
  limits : @host.PublicationOutputExportLimits,
  task? : Int32,
) -> Result[
  ResidentSourcePublicationObservation,
  ResidentSourcePublicationObservationIssue,
] {
  let selected = match task {
    Some(index) =>
      self.acquired_sources.get(index).filter(source => source.task == index)
    None =>
      match self.acquired_sources {
        [source] => Some(source)
        _ => None
      }
  }
  guard selected is Some(original) else { return Err(Unavailable) }
  self.observe_acquired_source_for_publication(
    original, authority_scope_cid, captured_at, limits,
  )
}

///|
/// Project the original Source observations in checked task order.
pub fn ResidentSourceCompute::source_publication_observations(
  self : ResidentSourceCompute,
  authority_scope_cid : String,
  captured_at : String,
  limits : @host.PublicationOutputExportLimits,
) -> Result[
  Array[ResidentSourcePublicationObservation],
  ResidentSourcePublicationObservationIssue,
] {
  let observations = []
  for original in self.acquired_sources {
    match
      self.observe_acquired_source_for_publication(
        original, authority_scope_cid, captured_at, limits,
      ) {
      Ok(value) => observations.push(value)
      Err(issue) => return Err(issue)
    }
  }
  Ok(observations)
}

///|
/// Use these retained observations to bind the formal invocation, including
/// each checked acquisition occurrence and its own source data policy.
pub fn issue_resident_source_publication_invocation(
  compiled : @host.ClientCompiledRun,
  definition : @publication.PublicationContract,
  observations : Array[ResidentSourcePublicationObservation],
  authority_scope_cid : String,
  capture_started_at : String,
  capture_completed_at : String,
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[
  (
    Array[@publication.RunEvidenceValue],
    Array[String],
    String,
    @publication.RunEvidenceValue,
    @publication.PublicationContract,
  ),
  @publication.RunEvidenceValueIssue,
] {
  if observations is [source] {
    return @host.issue_client_compiled_task_invocation(
      compiled,
      definition,
      @publication.run_evidence_value_json(source.evidence),
      @publication.run_evidence_value_json(source.logical),
      source.source_ref,
      source.source_contract_cid,
      authority_scope_cid,
      source.policy_cid,
      capture_started_at,
      capture_completed_at,
      max_wire_bytes,
      max_nodes,
      max_depth,
    ).map(issued => {
      (
        [source.evidence],
        [@query.captured_source_relation_logical_cid(source.identity)],
        source.policy_cid,
        issued.0,
        issued.1,
      )
    })
  }
  guard @host.client_compiled_run_publication_data_policy_cid(compiled)
    is Some(policy) else {
    return Err(
      @publication.RunEvidenceReferenceMismatch("publication_data_policy"),
    )
  }
  let sources = observations.map(observation => observation.evidence)
  let logical = observations.map(observation => observation.logical)
  @host.issue_client_compiled_captured_invocation(
    compiled,
    definition,
    observations.map(observation => observation.capture),
    observations.map(observation => observation.identity),
    observations.map(observation => observation.requirement),
    sources,
    logical,
    None,
    authority_scope_cid,
    policy,
    capture_started_at,
    capture_completed_at,
    max_wire_bytes,
    max_nodes,
    max_depth,
  ).map(result => {
    // Derivation identifies a set of input relations. Each occurrence above
    // still has its own original capture, logical record and Source evidence.
    let input_relations : Array[String] = []
    let seen : Set[String] = Set([])
    for observation in observations {
      let cid = @query.captured_source_relation_logical_cid(
        observation.identity,
      )
      if !seen.contains(cid) {
        seen.insert(cid)
        input_relations.push(cid)
      }
    }
    (sources, input_relations, policy, result.0, result.1)
  })
}

///|
fn ResidentSourceCompute::observe_acquired_source_for_publication(
  self : ResidentSourceCompute,
  original : ResidentAcquiredSourceCapture,
  authority_scope_cid : String,
  captured_at : String,
  limits : @host.PublicationOutputExportLimits,
) -> Result[
  ResidentSourcePublicationObservation,
  ResidentSourcePublicationObservationIssue,
] {
  guard !self.stopping &&
    !self.source_closed.val &&
    @planning.query_requirement_source_evidence_facts(original.requirement)
    is Some(facts) else {
    return Err(Unavailable)
  }
  let context = match
    @duckdb_host.prepare_native_source_evidence_context(original.requirement) {
    Ok(value) => value
    Err(issue) => return Err(Evidence(issue))
  }
  let captured = original.source
  let identity = match
    @query.identify_captured_source_relation(
      captured,
      limits.max_rows,
      limits.values,
      limits.payload_wire,
      limits.logical_wire,
      limits.schema,
      limits.max_batch_bytes,
    ) {
    Ok(value) => value
    Err(issue) => return Err(Identity(issue))
  }
  let logical = match
    @host.issue_captured_source_input_logical(
      @strategy.captured_dag_graph(self.run),
      captured,
      identity,
      original.requirement,
      task=original.task,
    ) {
    Ok(value) => value
    Err(issue) => return Err(Logical(issue))
  }
  let policy_cid = @planning.query_source_evidence_fact_values(facts)[3]
  let issue_evidence = match original.capture {
    NativeReceipt(receipt) =>
      @duckdb_host.issue_native_host_source_evidence(
        receipt, context, identity, logical, authority_scope_cid, policy_cid, captured_at,
      )
    BroadReceipt(receipt) =>
      @duckdb_host.issue_broad_host_source_evidence(
        receipt, context, identity, logical, authority_scope_cid, policy_cid, captured_at,
      )
  }
  let evidence = match issue_evidence {
    Ok(value) => value
    Err(issue) => return Err(Evidence(issue))
  }
  if self.stopping || self.source_closed.val {
    return Err(Unavailable)
  }
  let (source_ref, source_contract_cid) = @planning.query_requirement_source(
    original.requirement,
  )
  Ok({
    evidence,
    logical,
    source_ref,
    source_contract_cid,
    policy_cid,
    capture: captured,
    identity,
    requirement: original.requirement,
  })
}
