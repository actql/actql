///|
using @duckdb_host {type CaptureConfiguration, configured_capture_owner}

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
    Some(task) =>
      self.acquired_sources.iter().find_first(source => source.task == task)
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
// The acquisition can retain fields and rows outside any projected Result.
// Use the original acquisition allowances for its evidence scan.
pub(all) struct ResidentSourceIdentityLimits {
  max_rows : Int32
  values : @execution.ValueLimits
  payload_wire : @execution.RowWireLimits
  logical_wire : @execution.RowWireLimits
  schema : @execution.RelationSchemaIdentityLimits
}

///|
fn resident_source_identity_limits(
  setup : CaptureConfiguration,
  requirement : @planning.QueryRequirement,
) -> ResidentSourceIdentityLimits {
  let (values, measurement, row_bytes, records) = match
    configured_capture_owner(setup) {
    Native(setup) => {
      let limits = @duckdb_host.configured_native_host_limits(setup)
      let completion = limits.completion
      (
        limits.retention,
        completion.receipts,
        completion.max_retained_wire_bytes,
        completion.records,
      )
    }
    Broad(setup) => {
      let limits = @duckdb_host.configured_broad_host_limits(setup)
      let completion = limits.completion
      (
        completion.execution.rows.output_values,
        completion.retention.measurement,
        completion.retention.retained_wire_bytes,
        completion.records,
      )
    }
  }
  let payload = {
    ..measurement,
    max_bytes: Int32::min(measurement.max_bytes, row_bytes),
  }
  {
    max_rows: @planning.query_requirement_guards(requirement).max_rows,
    values,
    payload_wire: payload,
    logical_wire: {
      ..payload,
      max_bytes: Int64::min(2147483647L, payload.max_bytes.to_int64() + 28L).to_int(),
      max_nodes: Int64::min(2147483647L, payload.max_nodes.to_int64() + 2L).to_int(),
      max_depth: Int64::min(2147483647L, payload.max_depth.to_int64() + 1L).to_int(),
    },
    schema: {
      max_fields: records.max_fields,
      max_bytes: records.max_bytes,
      max_nodes: records.max_nodes,
      max_depth: records.max_depth,
    },
  }
}

///|
fn resident_source_publication_limits(
  original : ResidentAcquiredSourceCapture,
  result : @host.PublicationOutputExportLimits,
) -> @host.PublicationOutputExportLimits {
  let limits = resident_source_identity_limits(
    original.setup,
    original.requirement,
  )
  {
    ..result,
    max_rows: limits.max_rows,
    values: limits.values,
    payload_wire: limits.payload_wire,
    logical_wire: limits.logical_wire,
    schema: limits.schema,
  }
}

///|
pub fn ResidentOpenedSourceInput::query_identity_limits(
  self : Self,
) -> ResidentSourceIdentityLimits {
  resident_source_identity_limits(
    self.evidence.setup,
    self.evidence.requirement,
  )
}

///|
/// The checked preparation and its eventual opened acquisition share the
/// same identity limits. Restoring a receipt does not require another open.
pub fn ResidentPhysicalSourceInput::query_identity_limits(
  self : Self,
) -> ResidentSourceIdentityLimits {
  resident_source_identity_limits(self.setup, self.requirement())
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
  let issue_evidence = issue_resident_acquired_query_evidence(
    original, identity, logical, authority_scope_cid, policy_cid, captured_at,
  )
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
  Ok({ evidence, logical, source_ref, source_contract_cid, policy_cid, })
}

///|
fn issue_resident_acquired_query_evidence(
  original : ResidentAcquiredSourceCapture,
  identity : @query.CapturedSourceRelationIdentity,
  logical : @publication.RunEvidenceValue,
  scope : String,
  policy : String,
  captured_at : String,
  context? : @duckdb_host.NativeSourceEvidenceContext,
  before_body? : (Int32, Int32, Int32) -> Bool,
) -> Result[
  @publication.RunEvidenceValue,
  @duckdb_host.NativeSourceEvidenceIssue,
] {
  let admitted = match context {
    Some(value) => Ok(value)
    None =>
      @duckdb_host.prepare_native_source_evidence_context(original.requirement)
  }
  admitted.bind(context => {
    match original.capture {
      NativeReceipt(receipt) =>
        @duckdb_host.issue_native_host_source_evidence(
          receipt,
          context,
          identity,
          logical,
          scope,
          policy,
          captured_at,
          before_body?,
        )
      BroadReceipt(receipt) =>
        @duckdb_host.issue_broad_host_source_evidence(
          receipt,
          context,
          identity,
          logical,
          scope,
          policy,
          captured_at,
          before_body?,
        )
    }
  })
}

///|
pub fn ResidentOpenedSourceInput::query_publication_limits(
  self : Self,
  result : @host.PublicationOutputExportLimits,
) -> @host.PublicationOutputExportLimits {
  resident_source_publication_limits(self.evidence, result)
}

///|
pub fn ResidentOpenedSourceInput::query_publication_evidence(
  self : Self,
  identity : @query.CapturedSourceRelationIdentity,
  logical : @publication.RunEvidenceValue,
  scope : String,
  policy : String,
  captured_at : String,
  context? : @duckdb_host.NativeSourceEvidenceContext,
  before_body? : (Int32, Int32, Int32) -> Bool,
) -> Result[
  @publication.RunEvidenceValue,
  ResidentSourcePublicationObservationIssue,
] {
  issue_resident_acquired_query_evidence(
    self.evidence,
    identity,
    logical,
    scope,
    policy,
    captured_at,
    context?,
    before_body?,
  ).map_err(issue => Evidence(issue))
}
