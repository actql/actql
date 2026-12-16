///|
/// One checked Result occurrence, including its projection and publication
/// order. This is a logical selection, not a physical task or a Run claim.
pub struct ClientResultTransformation {
  owner : PreparedClientProgram
  result : Int32
  occurrence : @execution.ManagedResultOccurrence
  plan : ClientResultPlanIdentity
  definition : @publication.PublicationContract
}

///|
pub(all) enum ClientResultTransformationIssue {
  MissingResult
  Plan(ClientResultPlanIssue)
  Definition(@publication.ResultDefinitionIssue)
  Output(@execution.CompletedExportIssue)
}

///|
/// Select through the checked Program, never through a caller-authored schema,
/// order, Result name, or publication Definition.
pub fn prepare_client_result_transformation(
  owner : PreparedClientProgram,
  result : Int32,
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[ClientResultTransformation, ClientResultTransformationIssue] {
  guard @strategy.graph_result_occurrence(owner.graph, result)
    is Some(occurrence) else {
    return Err(MissingResult)
  }
  let plan = match
    issue_prepared_client_result_plan(
      owner, result, max_wire_bytes, max_nodes, max_depth,
    ) {
    Ok(value) => value
    Err(issue) => return Err(Plan(issue))
  }
  prepare_client_result_transformation_from_plan(
    owner, result, occurrence, plan,
  )
}

///|
fn prepare_client_result_transformation_from_plan(
  owner : PreparedClientProgram,
  result : Int32,
  occurrence : @execution.ManagedResultOccurrence,
  plan : ClientResultPlanIdentity,
) -> Result[ClientResultTransformation, ClientResultTransformationIssue] {
  let definition = match
    @publication.prepare_result_definition(
      prepared_client_identity(owner).program_definition_cid,
      client_result_plan_name(plan),
    ) {
    Ok(value) => @publication.result_definition_contract(value)
    Err(issue) => return Err(Definition(issue))
  }
  Ok({ owner, result, occurrence, plan, definition, })
}

///|
/// Resolve the Result from the original compiler-retained checked Program.
/// Composed Model children need no standalone pure Program handle; the same
/// Run/Invocation binding still has to retain and authorize their completion.
pub fn prepare_client_compiled_result_transformation(
  compiled : ClientCompiledRun,
  result : Int32,
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[ClientResultTransformation, ClientResultTransformationIssue] {
  guard @strategy.graph_result_occurrence(compiled.owner.graph, result)
    is Some(occurrence) else {
    return Err(MissingResult)
  }
  let originals = match compiled.compilation {
    Values(value) => value.plan.result_plans
    Tasks(value) => value.plan.plan.result_plans
    Effects(allowed) => allowed.compilation.compiled.plan.plan.result_plans
  }
  let plan = match
    client_material_result_plan(
      compiled.owner,
      result,
      originals,
      max_wire_bytes,
      max_nodes,
      max_depth,
      issue_prepared_client_result_plan,
    ) {
    Ok(plan) => plan
    Err(issue) => return Err(Plan(issue))
  }
  prepare_client_result_transformation_from_plan(
    compiled.owner,
    result,
    occurrence,
    plan,
  )
}

///|
pub fn client_result_transformation_plan(
  value : ClientResultTransformation,
) -> ClientResultPlanIdentity {
  value.plan
}

///|
/// Publication inventory readers preserve the actual checked Result selection.
/// A caller-supplied name or task number cannot replace this occurrence.
pub fn client_result_transformation_name(
  value : ClientResultTransformation,
) -> String {
  @execution.managed_result_occurrence_name(value.occurrence)
}

///|
pub fn client_result_transformation_task(
  value : ClientResultTransformation,
) -> Int32 {
  @strategy.graph_result_task(value.owner.graph, value.result).unwrap()
}

///|
pub fn client_result_transformation_definition(
  value : ClientResultTransformation,
) -> @publication.PublicationContract {
  value.definition
}

///|
pub fn client_result_transformation_matches(
  value : ClientResultTransformation,
  owner : PreparedClientProgram,
  result : Int32,
) -> Bool {
  physical_equal(value.owner, owner) && value.result == result
}

///|
/// Resumable use of the existing Result index-view transform. The caller keeps
/// its completed producer/managed bridge live until the returned export closes.
/// This handle grants neither execution authority nor a new retention hold.
pub struct ClientResultTransformationPreparation {
  occurrence : @execution.ManagedResultOccurrence
  definition : @publication.PublicationContract
  preparation : @execution.CompletedResultRelationExportPreparation
  limits : PublicationOutputExportLimits
}

///|
pub fn start_client_result_transformation(
  selection : ClientResultTransformation,
  output : @execution.CompletedOutput,
  limits : PublicationOutputExportLimits,
) -> Result[
  ClientResultTransformationPreparation,
  ClientResultTransformationIssue,
] {
  start_result_publication_export(
    output,
    selection.occurrence,
    selection.definition,
    limits,
  )
}

///|
/// The same Result view owner can prepare an exact captured occurrence without
/// an additional Client selection. The occurrence still supplies the checked
/// projection and total publication order; this is not an unselected row dump.
pub fn start_result_publication_export(
  output : @execution.CompletedOutput,
  occurrence : @execution.ManagedResultOccurrence,
  definition : @publication.PublicationContract,
  limits : PublicationOutputExportLimits,
) -> Result[
  ClientResultTransformationPreparation,
  ClientResultTransformationIssue,
] {
  @execution.start_completed_result_relation_export(
    output,
    occurrence,
    {
      max_fields: limits.max_result_fields,
      max_mapping_work: limits.max_result_mapping_work,
      max_order_work: limits.max_result_order_work,
      max_workspace_entries: limits.max_result_workspace_entries,
    },
    limits.max_rows,
    limits.values,
    limits.payload_wire,
    limits.logical_wire,
    limits.schema,
    limits.max_batch_bytes,
  )
  .map(preparation => { occurrence, definition, preparation, limits, })
  .map_err(issue => Output(issue))
}

///|
pub fn ClientResultTransformationPreparation::advance(
  self : ClientResultTransformationPreparation,
  quantum : Int32,
  before_metadata~ : ((@execution.ExecutionCapacity) -> Bool)? = None,
) -> Result[(Bool, Int32), ClientResultTransformationIssue] {
  @execution.advance_completed_result_relation_export(
    self.preparation,
    quantum,
    before_metadata~,
  ).map_err(issue => Output(issue))
}

///|
/// A transport must charge the existing view's observed progress before
/// interpreting a failed poll. No new Result view or accounting owner is made.
pub fn ClientResultTransformationPreparation::advance_progress(
  self : ClientResultTransformationPreparation,
  quantum : Int32,
) -> (Bool, Int32, ClientResultTransformationIssue?) {
  let (ready, work, issue) = @execution.advance_completed_result_relation_export_progress(
    self.preparation,
    quantum,
  )
  (ready, work, issue.map(issue => Output(issue)))
}

///|
/// Only a fully transformed view can enter the existing publication exporter.
/// Its receipt, logical CID, schema and ordering evidence are then derived from
/// that view by PublicationOutputExport, not from the untransformed producer.
pub fn ClientResultTransformationPreparation::finish(
  self : ClientResultTransformationPreparation,
) -> Result[PublicationOutputExport, ClientResultTransformationIssue] {
  @execution.finish_completed_result_relation_export_preparation(
    self.preparation,
  )
  .map(stream => {
    stream,
    retained: None,
    replay_values: self.limits.values,
    replay_wire: self.limits.payload_wire,
    max_batch_bytes: self.limits.max_batch_bytes,
    max_snapshot_workspace: self.limits.max_result_workspace_entries,
    definition: Some(self.definition),
    declared_fields: Some(
      @results.fields(
        @results.port_result(
          @execution.managed_result_occurrence_port(self.occurrence),
        ),
      ),
    ),
    receipt: None,
    evidence: None,
    artifact: None,
  })
  .map_err(issue => Output(issue))
}

///|
/// The receipt must be from this named Result view of the live generation
/// for the same Run definition. Matching rows or a matching CID are insufficient.
pub fn ClientResultTransformationPreparation::matches_serialization_export(
  self : ClientResultTransformationPreparation,
  exported : PublicationOutputExport,
  generation : ClientSerializationGeneration,
  definition : @publication.PublicationContract,
) -> Bool {
  guard generation.output is Some(completed) &&
    exported.receipt is Some(receipt) &&
    @publication.publication_contract_identity(generation.definition) ==
    @publication.publication_contract_identity(definition) else {
    return false
  }
  @execution.completed_result_export_preparation_matches_receipt(
    self.preparation,
    receipt,
    completed~,
  )
}

///|
/// Select the same prepared cursor before the receipt is available for the
/// final durable-binding check.
pub fn ClientResultTransformationPreparation::matches_pending_serialization_export(
  self : ClientResultTransformationPreparation,
  exported : PublicationOutputExport,
  generation : ClientSerializationGeneration,
  definition : @publication.PublicationContract,
) -> Bool {
  guard generation.output is Some(completed) &&
    @publication.publication_contract_identity(generation.definition) ==
    @publication.publication_contract_identity(definition) else {
    return false
  }
  @execution.completed_result_export_preparation_matches_stream(
    self.preparation,
    exported.stream,
    completed,
  )
}

///|
pub fn ClientResultTransformationPreparation::cancel(
  self : ClientResultTransformationPreparation,
) -> Bool {
  @execution.cancel_completed_result_relation_export(self.preparation)
}
