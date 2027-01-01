///|
/// Host-selected limits for checking and lowering one Effect-free document.
/// They do not grant execution, publication or retained storage.
pub(all) struct ClientProgramPreparationLimits {
  checking : @checked.CheckLimits
  lowering : @lower.Limits
  max_parameters : Int32
  max_parameter_name_bytes : Int32
  max_tasks : Int32
  max_graph_work : Int32
  // Selected Local Values execution envelope; None retains ordinary demand.
  values_max_rows : Int32?
}

///|
pub(all) enum ClientProgramPreparationIssue {
  Syntax(@syntax.SyntaxError)
  EffectNotSupported(String)
  ValuesProfileUnsupported
  NeedsInputs(@checked.InputRequests)
  Check(@checked.CheckDiagnostic)
  MissingCheckedStage(Int32)
  MissingStageIdentity(Int32)
  Lowering(@lower.Issue)
  Binding(@lower.BindingIssue)
  Graph(@strategy.GraphIssue)
  DebugGraph(@strategy.DebugTaskGraphIssue)
  DebugProfileUnsupported
  DebugGraphConstructionOverflow
}

///|
/// The checked graph owns the declared Result inventory. This value is a
/// preparation, not a durable Run acceptance or a physical Site selection.
struct PreparedClientProgram {
  graph : @strategy.CheckedDAG
  check_environment_cid : String
  source : @syntax.Program
  local_values_max_rows : Int32
  checked_row_ceiling : Int32?
  local_meters_inner_join : Bool
  local_metered_result_names : Set[String]?
  sequence_preparation_demand : @lower.SequencePreparationDemand
  infer_inputs : Array[CheckedInferInput]
  mut local_normalization : ClientLocalNormalizationState
  full_sequences : Array[ClientFullSequence]
  task_pipeline_inputs : Array[ClientTaskPipelineRetained]
  mut compiler_contracts : ClientCompilerContracts?
}

///|
/// Trusted Local configuration for an already checked source-free Values
/// owner. This preserves the Program and its checker bindings; it does not
/// grant execution or increase cell, value, work, byte or ledger budgets.
/// Other execution profiles keep their existing bounds.
pub fn with_prepared_client_values_row_limit(
  value : PreparedClientProgram,
  max_rows : Int32,
) -> PreparedClientProgram? {
  if !client_values_row_limit_supported(value.graph, max_rows) {
    return None
  }
  Some({
    ..value,
    local_values_max_rows: max_rows,
    checked_row_ceiling: Some(max_rows),
    local_meters_inner_join: false,
    local_metered_result_names: None,
    full_sequences: [],
    task_pipeline_inputs: [],
  })
}

///|
fn client_values_row_limit_supported(
  graph : @strategy.CheckedDAG,
  max_rows : Int32,
) -> Bool {
  // Rows are an explicit finite Host policy, not a product ceiling inferred
  // from a different unit (cells). Authored cell demand and actual resources
  // remain independently checked by lowering and the original capacity plan.
  if max_rows < 1 ||
    @strategy.graph_task_count(graph) != 1 ||
    client_graph_uses_graph_carrier(graph) {
    return false
  }
  guard @strategy.graph_task_owner(graph, 0) is Some(owner) else {
    return false
  }
  let prepared = @lower.bound_preparation(owner)
  let pipeline = @lower.pipeline(prepared)
  if !@pipeline.starts_with_values(pipeline) {
    return false
  }
  for step in 0..<@pipeline.step_count(pipeline) {
    if @lower.node_at(prepared, step) is Some(node) &&
      @lower.payload(node) is @lower.Infer(_) {
      return false
    }
  }
  true
}

///|
pub fn prepared_client_values_sequence_limits(
  value : PreparedClientProgram,
) -> @lower.SequenceLimits {
  let original = client_standard_values_sequence_limits()
  client_sequence_limits_with_selected_demand(
    value.sequence_preparation_demand,
    original,
    value.sequence_preparation_demand.full_sequence_steps,
    value.local_values_max_rows,
    Int32::max(
      original.max_cells,
      value.sequence_preparation_demand.authored_literal_cells,
    ),
  )
}

///|
/// The graph retains the original bound pipeline for this exact task. Its
/// cached node count is the full sequence's actual step inventory, even when
/// this task consumes only one step. No graph/node walk or new check runs.
pub fn prepared_client_values_task_sequence_limits(
  value : PreparedClientProgram,
  task : Int32,
) -> @lower.SequenceLimits? {
  guard @strategy.graph_task_owner(value.graph, task) is Some(owner) else {
    return None
  }
  let original = client_standard_values_sequence_limits()
  Some(
    client_sequence_limits_with_selected_demand(
      value.sequence_preparation_demand,
      original,
      @lower.node_count(@lower.bound_preparation(owner)),
      value.local_values_max_rows,
      Int32::max(
        original.max_cells,
        value.sequence_preparation_demand.authored_literal_cells,
      ),
    ),
  )
}

///|
/// Full lowering of the same original task. Runtime registry, contexts,
/// query-time binding, capacity and permission remain separate obligations.
pub fn prepare_prepared_client_full_sequence(
  value : PreparedClientProgram,
  task : Int32,
  limits : @lower.SequenceLimits,
) -> Result[@lower.PreparedSequence, ClientValuesPipelineIssue] {
  prepared_client_full_sequence(value, task, limits)
}

///|
fn prepared_client_full_sequence(
  value : PreparedClientProgram,
  task : Int32,
  limits : @lower.SequenceLimits,
  prepare~ : (@lower.BoundPrepared, @lower.SequenceLimits) -> Result[
    @lower.PreparedSequence,
    @lower.SequenceIssue,
  ] = @lower.prepare_sequence,
) -> Result[@lower.PreparedSequence, ClientValuesPipelineIssue] {
  guard @strategy.graph_task_owner(value.graph, task) is Some(owner) else {
    return Err(MissingTask)
  }
  let mut slot = None
  for index, retained in value.full_sequences {
    if physical_equal(@lower.sequence_owner(retained.sequence), owner) {
      if client_full_sequence_limits_match(retained.limits, limits) {
        return Ok(retained.sequence)
      }
      slot = Some(index)
      break
    }
  }
  let sequence = match prepare(owner, limits) {
    Ok(sequence) => sequence
    Err(issue) => return Err(Sequence(issue))
  }
  if !physical_equal(@lower.sequence_owner(sequence), owner) {
    return Err(MissingTask)
  }
  let retained = { limits, sequence, }
  if slot is Some(index) {
    value.full_sequences[index] = retained
  } else {
    // Every split task retains its original owner's full sequence. A changed
    // limit set replaces the entry for that owner without growing the cache.
    value.full_sequences.push(retained)
  }
  Ok(sequence)
}

///|
priv struct ClientFullSequence {
  limits : @lower.SequenceLimits
  sequence : @lower.PreparedSequence
}

///|
fn client_full_sequence_limits_match(
  first : @lower.SequenceLimits,
  second : @lower.SequenceLimits,
) -> Bool {
  first.max_steps == second.max_steps &&
  first.max_rows == second.max_rows &&
  first.max_cells == second.max_cells &&
  first.max_bindings == second.max_bindings &&
  first.max_name_bytes == second.max_name_bytes &&
  first.expressions == second.expressions
}

///|
pub fn prepared_client_values_max_rows(value : PreparedClientProgram) -> Int32 {
  value.local_values_max_rows
}

///|
/// A checked or explicitly selected bound excludes the Local Values default
/// used when an acquired input has no closed cardinality proof.
pub fn prepared_client_checked_row_ceiling(
  value : PreparedClientProgram,
) -> Int32? {
  value.checked_row_ceiling
}

///|
/// Only the ordinary closed Local route may select a metered output envelope.
pub fn prepared_client_meters_inner_join(value : PreparedClientProgram) -> Bool {
  value.local_meters_inner_join
}

///|
/// Quote every Result independently. The exact writer must enforce the same
/// byte ceiling at write time for both quoted and deferred payloads.
pub fn prepared_client_result_payload_quote(
  prepared : PreparedClientProgram?,
  result_name : String,
  exact_writer : Bool,
  max_bytes : Double,
) -> Double {
  if exact_writer &&
    prepared is Some(owner) &&
    owner.local_metered_result_names is Some(names) &&
    names.contains(result_name) {
    0.0
  } else {
    max_bytes
  }
}

///|
/// A checked Graph input needs the task compiler; the direct Values compiler
/// only represents Relation inputs. This reads the admitted owner, not source
/// text or a caller-supplied mode flag.
pub fn prepared_client_uses_graph_carrier(
  value : PreparedClientProgram,
) -> Bool {
  client_graph_uses_graph_carrier(value.graph)
}

///|
/// A lowered Graph producer can feed an internal task edge even when the
/// authored pipeline has no Graph input. Inspect the original task target.
pub fn prepared_client_has_graph_task_output(
  value : PreparedClientProgram,
) -> Bool {
  let graph = value.graph
  for task in 0..<@strategy.graph_task_count(graph) {
    if @strategy.graph_task_owner(graph, task) is Some(owner) &&
      @strategy.graph_task_target(graph, task) is Some(target) &&
      @lower.preparation_carrier_at(@lower.bound_preparation(owner), target)
      is Some(carrier) &&
      @carrier.kind(carrier) == GraphKind {
      return true
    }
  }
  false
}

///|
fn client_graph_uses_graph_carrier(graph : @strategy.CheckedDAG) -> Bool {
  for task in 0..<@strategy.graph_task_count(graph) {
    guard @strategy.graph_task_owner(graph, task) is Some(owner) else {
      continue
    }
    let pipeline = @lower.pipeline(@lower.bound_preparation(owner))
    for input in 0..<@pipeline.input_count(pipeline) {
      if @pipeline.input_at(pipeline, input) is Some((_, carrier)) &&
        @carrier.kind(carrier) == GraphKind {
        return true
      }
    }
  }
  false
}

///|
/// The same checked Stage lowering is used by Effect-free and Effectful
/// computations. This does not admit an Effect or grant physical execution.
pub(all) enum ClientStageOwnerIssue {
  MissingCheckedStage(Int32)
  MissingStageIdentity(Int32)
  Lowering(@lower.Issue)
  Binding(@lower.BindingIssue)
}

///|
/// Checked identity components of one prepared Program. Request admission
/// additionally binds scope, authority, grants, owner and durability; these
/// two CIDs alone are not a complete Client request fingerprint.
#derive(Eq, Debug)
pub(all) struct ClientProgramIdentity {
  program_definition_cid : String
  parameter_values_cid : String
}

///|
pub fn prepared_client_identity(
  value : PreparedClientProgram,
) -> ClientProgramIdentity {
  let source = @checked.source_identity(@strategy.graph_program(value.graph))
  {
    program_definition_cid: @context.program_identity_definition_cid(source),
    parameter_values_cid: @context.program_identity_parameter_values_cid(source),
  }
}

///|
/// Return the semantic identity already sealed by the ordinary checker.
/// Publication may use it to bind a Compiled Plan, but this identity alone
/// does not authorize execution or attest to a physical executable plan.
pub fn prepared_client_program_semantics_cid(
  value : PreparedClientProgram,
) -> String {
  let source = @checked.source_identity(@strategy.graph_program(value.graph))
  @program_refs.program_definition_semantics_cid(
    @context.program_identity_definition(source),
  )
}

///|
pub(all) enum ClientIdentityMaterialIssue {
  MissingStage
  Encoding
}

///|
/// Emit the accepted, annotation-free AQL document retained with the checked
/// Program. A saved Plan must still replan this document with exact bindings.
pub fn emit_prepared_client_semantic_program(
  value : PreparedClientProgram,
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[String, ClientIdentityMaterialIssue] {
  let writer = @encode.writer(max_wire_bytes, max_nodes, max_depth) catch {
    _ => return Err(Encoding)
  }
  @syntax.emit_metadata_stripped_program(value.source, writer) catch {
    _ => return Err(Encoding)
  }
  let body = @encode.finish(writer) catch { _ => return Err(Encoding) }
  Ok(body)
}

///|
/// Emit the Program Definition sealed by the checker, not a reconstruction
/// from the caller's document. This is private compilation material and does
/// not authorize a Run or establish an Executable Plan.
pub fn emit_prepared_client_program_definition(
  value : PreparedClientProgram,
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[String, ClientIdentityMaterialIssue] {
  let source = @checked.source_identity(@strategy.graph_program(value.graph))
  let writer = @encode.writer(max_wire_bytes, max_nodes, max_depth) catch {
    _ => return Err(Encoding)
  }
  @program_refs.emit_program_definition(
    @context.program_identity_definition(source),
    writer,
  ) catch {
    _ => return Err(Encoding)
  }
  let body = @encode.finish(writer) catch { _ => return Err(Encoding) }
  Ok(body)
}

///|
/// Emit the annotation-free Program Semantics behind the checked Definition.
/// Its CID is already bound into that Definition, and no Host input may
/// replace the stage inventory or semantic references here.
pub fn emit_prepared_client_program_semantics(
  value : PreparedClientProgram,
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[String, ClientIdentityMaterialIssue] {
  let source = @checked.source_identity(@strategy.graph_program(value.graph))
  let definition = @context.program_identity_definition(source)
  let writer = @encode.writer(max_wire_bytes, max_nodes, max_depth) catch {
    _ => return Err(Encoding)
  }
  @program_refs.emit_program_semantics(
    @program_refs.program_definition_semantics(definition),
    writer,
  ) catch {
    _ => return Err(Encoding)
  }
  let body = @encode.finish(writer) catch { _ => return Err(Encoding) }
  Ok(body)
}

///|
/// Emit one checked Stage Semantics body by its declared stage ordinal.
pub fn emit_prepared_client_stage_semantics(
  value : PreparedClientProgram,
  stage : Int32,
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[String, ClientIdentityMaterialIssue] {
  let source = @checked.source_identity(@strategy.graph_program(value.graph))
  guard @context.program_identity_stage_at(source, stage) is Some(stage_owner) else {
    return Err(MissingStage)
  }
  let writer = @encode.writer(max_wire_bytes, max_nodes, max_depth) catch {
    _ => return Err(Encoding)
  }
  @program_refs.emit_stage_semantics(
    @program_refs.stage_definition_semantics(
      @context.stage_identity_definition(stage_owner),
    ),
    writer,
  ) catch {
    _ => return Err(Encoding)
  }
  let body = @encode.finish(writer) catch { _ => return Err(Encoding) }
  Ok(body)
}

///|
pub fn prepared_client_check_environment_cid(
  value : PreparedClientProgram,
) -> String {
  value.check_environment_cid
}

///|
/// Admit publication authority only when it names the exact checked source
/// and effective Parameter Values of this prepared Client Program.
pub fn admit_prepared_client_run_publication(
  value : PreparedClientProgram,
  template : @publication.RunEvidenceValue,
  prepared : @publication.RunEvidenceValue,
  authorization : @publication.RunEvidenceValue,
  compiled_plan : @publication.PublicationContract,
) -> Result[
  @publication.RunPublicationAdmission,
  @publication.RunPublicationAdmissionIssue,
] {
  let identity = prepared_client_identity(value)
  if @publication.publication_contract_effect_target_selections_cid(
      compiled_plan,
    )
    is Some(_) {
    return Err(@publication.RunAdmissionCheckedProgramMismatch)
  }
  @publication.admit_checked_run_publication(
    template,
    prepared,
    authorization,
    compiled_plan,
    identity.program_definition_cid,
    identity.parameter_values_cid,
    prepared_client_program_semantics_cid(value),
    prepared_client_check_environment_cid(value),
  )
}

///|
pub fn prepared_client_graph(
  value : PreparedClientProgram,
) -> @strategy.CheckedDAG {
  value.graph
}

///|
pub(all) enum ClientRunOpenIssue {
  Ledger(@resources.LedgerIssue)
  Run(@strategy.RunIssue)
}

///|
/// Open an admitted source-free preparation in the existing checked task
/// lifecycle. The Host must durably admit a Client request before starting
/// physical work; opening this in-memory task owner is not that admission.
pub fn open_prepared_source_free_client_run(
  value : PreparedClientProgram,
  limits : @resources.LedgerLimits,
) -> Result[@strategy.CapturedDAG, ClientRunOpenIssue] {
  let ledger = match @resources.create_ledger(limits) {
    Ok(value) => value
    Err(issue) => return Err(Ledger(issue))
  }
  @strategy.open_source_free_dag(value.graph, ledger).map_err(issue => {
    Run(issue)
  })
}

///|
/// Open the same checked task lifecycle over one verified acquired source.
/// The physical adapter retains the capture; this does not issue a Run or
/// authorize an external read.
pub fn open_prepared_captured_client_run(
  value : PreparedClientProgram,
  source : @query.CapturedInputSource,
  limits : @resources.LedgerLimits,
) -> Result[@strategy.CapturedDAG, ClientRunOpenIssue] {
  let ledger = match @resources.create_ledger(limits) {
    Ok(value) => value
    Err(issue) => return Err(Ledger(issue))
  }
  @strategy.open_source_inputs_dag(value.graph, [source], ledger).map_err(issue => {
    Run(issue)
  })
}

///|
pub fn prepared_client_result_count(value : PreparedClientProgram) -> Int32 {
  @strategy.graph_result_count(value.graph)
}

///|
pub fn prepared_client_result_name(
  value : PreparedClientProgram,
  index : Int32,
) -> String? {
  @strategy.graph_result_name(value.graph, index)
}

///|
pub(all) enum ClientPublicationLimitScope {
  Rows
  Bytes
}

///|
#derive(Eq, Debug)
pub(all) enum ClientPublicationLimitIssue {
  MissingPublication
  Encoding
}

///|
fn client_publication_limit_claim(
  publication : @checked.PublicationExecution,
  scope : ClientPublicationLimitScope,
) -> @capacity.LimitClaim? {
  match scope {
    Rows => @checked.publication_rows(publication)
    Bytes => Some(@checked.publication_bytes(publication))
  }
}

///|
/// Emit the already checked publication limit for one Unit Result. Its
/// subject, witnesses, effective maximum and self CID come from the common
/// capacity owner. Unit ordinals are private compiler coordinates, not public
/// Result selection or a new Host policy decision.
pub fn emit_prepared_client_publication_limit(
  value : PreparedClientProgram,
  unit : Int32,
  index : Int32,
  scope : ClientPublicationLimitScope,
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[String, ClientPublicationLimitIssue] {
  let program = @strategy.graph_program(value.graph)
  guard @checked.unit_publication_at(program, unit, index) is Some(publication) else {
    return Err(MissingPublication)
  }
  guard client_publication_limit_claim(publication, scope) is Some(claim) else {
    return Err(MissingPublication)
  }
  let writer = @encode.writer(max_wire_bytes, max_nodes, max_depth) catch {
    _ => return Err(Encoding)
  }
  @capacity.emit_limit(claim, writer) catch {
    _ => return Err(Encoding)
  }
  let body = @encode.finish(writer) catch { _ => return Err(Encoding) }
  Ok(body)
}

///|
pub(all) enum ClientTaskAoAStepsIssue {
  MissingTask
  Sequence(@lower.SequenceIssue)
  Encoding
}

///|
/// Emit the bounded, parameter-bound AoA steps from the checked task owner.
/// These bytes are compilation material, not an Executable Plan or Run grant.
pub fn emit_prepared_client_task_aoa_steps(
  value : PreparedClientProgram,
  task : Int32,
  limits : @lower.SequenceLimits,
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[String, ClientTaskAoAStepsIssue] {
  let sequence = match
    prepare_prepared_client_full_sequence(value, task, limits) {
    Ok(result) => result
    Err(Sequence(issue)) => return Err(Sequence(issue))
    Err(_) => return Err(MissingTask)
  }
  let writer = @encode.writer(max_wire_bytes, max_nodes, max_depth) catch {
    _ => return Err(Encoding)
  }
  emit_client_sequence_steps(
    sequence,
    0,
    @lower.sequence_count(sequence),
    {
      max_body_bytes: max_wire_bytes,
      max_body_nodes: max_nodes,
      max_body_depth: max_depth,
    },
    writer,
    compiler_contracts=value.compiler_contracts,
  ) catch {
    _ => return Err(Encoding)
  }
  let steps = @encode.finish(writer) catch { _ => return Err(Encoding) }
  Ok(steps)
}

///|
pub(all) enum ClientTaskPipelineIssue {
  MissingTask
  MissingOutput
  UnsupportedCarrier
  Sequence(@lower.SequenceIssue)
  Encoding
}

///|
/// The checked interval supplies the original terminal operation.
fn client_task_output_step(
  graph : @strategy.CheckedDAG,
  task : Int32,
  count : Int32,
) -> Int32? {
  guard @strategy.graph_task_interval(graph, task) is Some(interval) &&
    interval.first >= 0 &&
    interval.first < interval.end &&
    interval.end <= count else {
    return None
  }
  Some(interval.end - 1)
}

///|
fn client_task_input_label(slot : Int32) -> String {
  "input_" + slot.to_string()
}

///|
/// Resolve a physical output against its checked owner. An empty preparation
/// has a receiving input port, not a fabricated operation or output node.
fn client_task_output_target(
  graph : @strategy.CheckedDAG,
  task : Int32,
) -> @pipeline.Target? {
  guard @strategy.graph_task_owner(graph, task) is Some(owner) else {
    return None
  }
  let prepared = @lower.bound_preparation(owner)
  if @lower.node_count(prepared) == 0 {
    return @strategy.graph_task_target(graph, task).bind(target => {
      match target {
        @pipeline.Input(_) =>
          @lower.preparation_carrier_at(prepared, target).map(_ => target)
        _ => None
      }
    })
  }
  client_task_output_step(graph, task, @lower.node_count(prepared)).map(step => {
    @pipeline.Step(step)
  })
}

///|
fn client_task_target_port(
  prepared : @lower.Prepared,
  target : @pipeline.Target,
) -> String? {
  match target {
    @pipeline.Input(index) =>
      @pipeline.input_at(@lower.pipeline(prepared), index).map(input => input.0)
    @pipeline.Step(index) => @lower.node_at(prepared, index).map(@lower.node_id)
  }
}

///|
/// Emit the checked AoA pipeline of one task, including its declared input
/// ports. A source input remains an input port; this does not claim that its
/// physical acquisition, barrier, or Run observation has been admitted.
priv struct ClientTaskPipelineInput {
  owner : @lower.BoundPrepared
  sequence : @lower.PreparedSequence
  end_step : Int32
  output : String
  selected : Int32?
  prefix_end : Int32?
  ports : ClientFragmentPorts
  first_sequence_step : Int32
  sequence_end : Int32
  mut emission : ClientTaskPipelineEmission?
  compiler_contracts : ClientCompilerContracts?
}

///|
fn client_task_pipeline_forwards_input(input : ClientTaskPipelineInput) -> Bool {
  input.selected is Some(_) && input.first_sequence_step == input.sequence_end
}

///|
fn client_task_pipeline_projection_start(
  input : ClientTaskPipelineInput,
) -> Int32? {
  match input.ports {
    CheckedTask(_, _) =>
      if client_fragment_has_operation_inputs(input.ports) {
        Some(input.first_sequence_step)
      } else {
        None
      }
    Operand(step) => Some(step)
    Declared => input.prefix_end.map(_ => 0)
  }
}

///|
fn client_task_pipeline_projection_workspace(
  input : ClientTaskPipelineInput,
) -> (Int64, Int64, Int64, Int64)? {
  guard !client_task_pipeline_forwards_input(input) &&
    client_task_pipeline_projection_start(input) is Some(first) else {
    return Some((0L, 0L, 0L, 0L))
  }
  let mut nodes = 0L
  for step in first..<(input.end_step + 1) {
    guard @lower.sequence_canonical_node_count(input.sequence, step)
      is Some(count) else {
      return None
    }
    nodes += count.to_int64()
  }
  let mut ports = 0L
  let mut labels = 0L
  for slot in 0..<client_fragment_input_count(input.owner, input.ports) {
    if client_fragment_input_origin(input.ports, slot)
      is Some(OperationOperand(_, _)) {
      ports += 1L
      labels += client_task_input_label(slot).length().to_int64()
    }
  }
  // The node map borrows existing IDs. The operand map can contain one key
  // tuple, one bucket and one operand tuple per port. Equal keys share a
  // bucket, but every rewritten slot owns its original label.
  guard @shape.collection_construction_extent({
      records: 1L + 2L * ports,
      record_references: 4L + 2L * ports,
      record_words: 2L * ports,
      reference_arrays: ports,
      reference_items: ports,
      scalar_arrays: 0L,
      scalar_items: 0L,
      maps: 2L,
      map_entries: nodes + ports,
    })
    is Some(extent) else {
    return None
  }
  Some(
    (extent.record_headers, extent.reference_slots, extent.scalar_words, labels),
  )
}

///|
priv struct ClientTaskPipelineEmission {
  max_wire_bytes : Int32
  max_nodes : Int32
  max_depth : Int32
  steps : ClientSequenceEmission
}

///|
fn client_task_pipeline_emission(
  input : ClientTaskPipelineInput,
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  prepare~ : (@lower.PreparedSequence, Int32, Int32, @execution.RegistryLimits) -> ClientSequenceEmission raise @encode.EncodeFailure = prepare_client_sequence_steps,
) -> ClientSequenceEmission raise @encode.EncodeFailure {
  if input.emission is Some(retained) &&
    retained.max_wire_bytes == max_wire_bytes &&
    retained.max_nodes == max_nodes &&
    retained.max_depth == max_depth {
    return retained.steps
  }
  let physical : @execution.RegistryLimits = {
    max_body_bytes: max_wire_bytes,
    max_body_nodes: max_nodes,
    max_body_depth: max_depth,
  }
  let steps = match input.compiler_contracts {
    Some(original) =>
      prepare_client_sequence_steps_owned(
        input.sequence,
        input.first_sequence_step,
        input.sequence_end,
        physical,
        Some(original),
      )
    None =>
      prepare(
        input.sequence,
        input.first_sequence_step,
        input.sequence_end,
        physical,
      )
  }
  // The ordered-reference work and registered contract belong to this exact
  // sequence/range and codec profile, not to another Program or new bounds.
  input.emission = Some({ max_wire_bytes, max_nodes, max_depth, steps, })
  steps
}

///|
priv struct ClientTaskPipelineRetained {
  task : Int32
  limits : @lower.SequenceLimits
  input : ClientTaskPipelineInput
}

///|
fn retain_client_task_pipeline_input(
  original : PreparedClientProgram,
  task : Int32,
  limits : @lower.SequenceLimits,
  prepared : Result[ClientTaskPipelineInput, ClientTaskPipelineIssue],
) -> Result[ClientTaskPipelineInput, ClientTaskPipelineIssue] {
  let input = match prepared {
    Ok(input) => input
    Err(issue) => return Err(issue)
  }
  let retained = { task, limits, input, }
  for index in 0..<original.task_pipeline_inputs.length() {
    if original.task_pipeline_inputs[index].task == task {
      original.task_pipeline_inputs[index] = retained
      return Ok(input)
    }
  }
  // One successful selection per original graph task. Changed limits replace
  // it; a failed preparation cannot overwrite an earlier successful selection.
  original.task_pipeline_inputs.push(retained)
  Ok(input)
}

///|
pub fn emit_prepared_client_task_pipeline(
  value : PreparedClientProgram,
  task : Int32,
  limits : @lower.SequenceLimits,
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[String, ClientTaskPipelineIssue] {
  construct_prepared_client_task_pipeline(
    value, task, limits, max_wire_bytes, max_nodes, max_depth,
  ).map(original => original.wire)
}

///|
// The canonical reader already admitted this exact body before its original
// final stringify. Retaining that SAME immutable value avoids parsing our own
// wire again at Fragment construction. This private per-call data is neither
// a foreign-wire admission nor a grant; it is not cached on a Program or Run.
priv struct ClientTaskPipelineConstruction {
  wire : String
  body : @canonical.CanonicalValue
  ports : ClientFragmentPorts
}

///|
fn construct_prepared_client_task_pipeline(
  value : PreparedClientProgram,
  task : Int32,
  limits : @lower.SequenceLimits,
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[ClientTaskPipelineConstruction, ClientTaskPipelineIssue] {
  let input = match
    prepare_prepared_client_task_pipeline_input(value, task, limits) {
    Ok(input) => input
    Err(issue) => return Err(issue)
  }
  construct_client_task_pipeline(input, max_wire_bytes, max_nodes, max_depth)
}

///|
/// Measure the actual initial Task pipeline writer, before canonical admission
/// and selected-task projection. This is not the final projected wire size or
/// a grant for lowering, parsing, projection or their overlapping live bodies.
/// The same original task/limits retain the selected sequence for construction.
pub fn measure_prepared_client_task_pipeline_input(
  value : PreparedClientProgram,
  task : Int32,
  limits : @lower.SequenceLimits,
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[(Int32, Int32, Int32), ClientTaskPipelineIssue] {
  let input = match
    prepare_prepared_client_task_pipeline_input(value, task, limits) {
    Ok(input) => input
    Err(issue) => return Err(issue)
  }
  measure_client_task_pipeline_input(
    input, max_wire_bytes, max_nodes, max_depth,
  ).map(value => value.usage)
}

///|
fn measure_client_task_pipeline_input(
  input : ClientTaskPipelineInput,
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  source_selection~ : Array[Int32]? = None,
) -> Result[ClientMeasuredCompilationGeometry, ClientTaskPipelineIssue] {
  try {
    let writer = @encode.construction_measuring_writer(
      max_wire_bytes, max_nodes, max_depth,
    )
    emit_client_task_pipeline_input_body(
      input,
      max_wire_bytes,
      max_nodes,
      max_depth,
      writer,
      source_selection~,
    )
    Ok(finish_client_compilation_measurement(writer))
  } catch {
    _ => Err(Encoding)
  }
}

///|
/// Initial writer geometry and a bound on the final selected pipeline. The
/// initial extent is exact. Projected bytes are an upper bound; nodes/depth
/// retain the same structural counts. Neither tuple admits a pipeline or
/// replaces the original constructor's canonical, reference or codec checks.
pub fn measure_prepared_client_task_pipeline_construction(
  value : PreparedClientProgram,
  task : Int32,
  limits : @lower.SequenceLimits,
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[
  ((Int32, Int32, Int32), (Int32, Int32, Int32)),
  ClientTaskPipelineIssue,
] {
  let input = match
    prepare_prepared_client_task_pipeline_input(value, task, limits) {
    Ok(input) => input
    Err(issue) => return Err(issue)
  }
  measure_client_task_pipeline_construction(
    input, max_wire_bytes, max_nodes, max_depth,
  ).map(pair => (pair.0.usage, pair.1.usage))
}

///|
// SAME original selected pipeline measurement for ordinary tasks and private
// Content/Model prefix constructors. No pipeline wire or identity is issued.
fn measure_client_task_pipeline_construction(
  input : ClientTaskPipelineInput,
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  source_selection~ : Array[Int32]? = None,
) -> Result[
  (ClientMeasuredCompilationGeometry, ClientMeasuredCompilationGeometry),
  ClientTaskPipelineIssue,
] {
  let initial = match
    measure_client_task_pipeline_input(
      input,
      max_wire_bytes,
      max_nodes,
      max_depth,
      source_selection~,
    ) {
    Ok(geometry) => geometry
    Err(issue) => return Err(issue)
  }
  guard !client_task_pipeline_forwards_input(input) &&
    client_task_pipeline_projection_start(input) is Some(first) else {
    // The preserving canonical reader changes object order, not this emitted
    // structure, keys, scalar text or already canonical Number encodings.
    return Ok((initial, initial))
  }
  try {
    let retained = client_task_pipeline_emission(
      input, max_wire_bytes, max_nodes, max_depth,
    )
    let slice_writer = @encode.measuring_writer(
      max_wire_bytes, max_nodes, max_depth,
    )
    emit_prepared_client_sequence_range(
      retained,
      first,
      input.end_step + 1,
      slice_writer,
    )
    let slice = @encode.finish_measurement_usage(slice_writer)
    let label_bytes = if client_fragment_has_operation_inputs(input.ports) {
      let count = client_fragment_input_count(input.owner, input.ports)
      if count == 0 {
        0
      } else {
        let label = @encode.measuring_writer(
          max_wire_bytes, max_nodes, max_depth,
        )
        @encode.string_value(label, client_task_input_label(count - 1))
        @encode.finish_measurement(label)
      }
    } else {
      0
    }
    // Every replaced reference is a String value node. Count all slice nodes
    // as a conservative occurrence bound, even if most are other payloads;
    // no old reference length is subtracted. Generated labels are ASCII and
    // the largest input ordinal has the longest exact encoded label.
    let step_bytes_upper = if label_bytes == 0 {
      slice.0.to_int64()
    } else {
      guard @execution.checked_preparation_add_product(
          slice.0.to_int64(),
          slice.1.to_int64(),
          label_bytes.to_int64(),
        )
        is Some(bytes) else {
        return Err(Encoding)
      }
      bytes
    }
    let empty = @encode.measuring_writer(max_wire_bytes, max_nodes, max_depth)
    @encode.begin_array(empty)
    @encode.end_array(empty)
    let empty_steps = @encode.finish_measurement_usage(empty)
    let header_writer = @encode.measuring_writer(
      max_wire_bytes, max_nodes, max_depth,
    )
    match
      emit_client_task_pipeline_body(
        input,
        true,
        empty_steps,
        emit_client_task_pipeline_measurement,
        header_writer,
        source_selection~,
      ) {
      Ok(_) => ()
      Err(issue) => return Err(issue)
    }
    let header = @encode.finish_measurement_usage(header_writer)
    // Any successful final writer already satisfies its selected codec bound.
    // Clamp only the sizing bound for its subtree to the exact shared header's
    // remaining byte room. This does not alter admission or a Resource policy.
    let step_room = max_wire_bytes.to_int64() -
      header.0.to_int64() +
      empty_steps.0.to_int64()
    let steps_upper = (
      Int64::min(step_room, step_bytes_upper).to_int(),
      slice.1,
      slice.2,
    )
    let writer = @encode.measuring_writer(max_wire_bytes, max_nodes, max_depth)
    match
      emit_client_task_pipeline_body(
        input,
        true,
        steps_upper,
        emit_client_task_pipeline_measurement,
        writer,
        source_selection~,
      ) {
      Ok(_) =>
        Ok(
          (
            initial,
            unknown_client_compilation_geometry(
              @encode.finish_measurement_usage(writer),
            ),
          ),
        )
      Err(issue) => Err(issue)
    }
  } catch {
    _ => Err(Encoding)
  }
}

///|
fn prepare_prepared_client_task_pipeline_input(
  value : PreparedClientProgram,
  task : Int32,
  limits : @lower.SequenceLimits,
) -> Result[ClientTaskPipelineInput, ClientTaskPipelineIssue] {
  guard @strategy.graph_task_owner(value.graph, task) is Some(owner) else {
    return Err(MissingTask)
  }
  for retained in value.task_pipeline_inputs {
    if retained.task == task &&
      physical_equal(retained.input.owner, owner) &&
      client_full_sequence_limits_match(retained.limits, limits) {
      return Ok(retained.input)
    }
  }
  let prepared = @lower.bound_preparation(owner)
  guard @strategy.graph_task_interval(value.graph, task) is Some(interval) &&
    client_task_output_target(value.graph, task) is Some(target) &&
    client_task_target_port(prepared, target) is Some(output) else {
    return Err(MissingOutput)
  }
  let sequence = if interval.first == 0 &&
    interval.end == @lower.node_count(prepared) {
    prepare_prepared_client_full_sequence(value, task, limits).map_err(issue => {
      match issue {
        ClientValuesPipelineIssue::Sequence(issue) =>
          ClientTaskPipelineIssue::Sequence(issue)
        _ => ClientTaskPipelineIssue::MissingTask
      }
    })
  } else {
    @lower.prepare_sequence_for_task_interval(
      owner,
      interval.first,
      interval.end,
      limits,
    ).map_err(issue => ClientTaskPipelineIssue::Sequence(issue))
  }
  retain_client_task_pipeline_input(
    value,
    task,
    limits,
    sequence.map(sequence => {
      owner,
      sequence,
      end_step: interval.end - 1,
      output,
      selected: None,
      prefix_end: None,
      ports: CheckedTask(value.graph, task),
      first_sequence_step: interval.first,
      sequence_end: interval.end,
      emission: None,
      compiler_contracts: value.compiler_contracts,
    }),
  )
}

///|
/// The caller chooses a checked output before preparing pure computation.
/// Acquisition steps after that output must not enter its AoA fragment.
fn prepare_client_task_pipeline_input(
  owner : @lower.BoundPrepared,
  end_step : Int32,
  output : String,
  selected : Int32?,
  prefix_end : Int32?,
  acquisition_prefix : Bool,
  limits : @lower.SequenceLimits,
  original_input~ : Int32? = None,
  infer_boundary~ : Int32? = None,
  serialization_input~ : (@lower.PreparedSerialization, Int32?)? = None,
  completed_serialization~ : (Int32, Int32)? = None,
  serialization_boundary~ : Int32? = None,
  preparation~ : (PreparedClientProgram, Int32)? = None,
) -> Result[ClientTaskPipelineInput, ClientTaskPipelineIssue] {
  let prepared_sequence = if completed_serialization
    is Some((producer, terminal)) {
    guard serialization_input is None &&
      infer_boundary is None &&
      selected is Some(step) &&
      producer < step &&
      step <= terminal &&
      end_step == step else {
      return Err(Encoding)
    }
    @lower.prepare_serialization_consumer_sequence(
      owner, producer, terminal, limits,
    )
  } else if serialization_input is Some((barrier, producer)) {
    if !physical_equal(@lower.serialization_owner(barrier), owner) ||
      @lower.serialization_step(barrier) != end_step ||
      @pipeline.serialization_sort(@lower.serialization_checked(barrier))
      is None ||
      infer_boundary is Some(_) ||
      (selected is Some(step) && step != end_step) {
      return Err(Encoding)
    }
    @lower.prepare_serialization_input_sequence(barrier, limits, producer~)
  } else if infer_boundary is Some(step) {
    guard selected is Some(operation) &&
      operation == end_step &&
      operation > step &&
      @lower.node_at(@lower.bound_preparation(owner), step) is Some(producer) &&
      @lower.payload(producer) is @lower.Infer(_) else {
      return Err(Encoding)
    }
    if serialization_boundary == Some(operation) {
      @lower.prepare_sequence_with_infer_boundary(
        owner,
        step,
        limits,
        serialization=serialization_boundary,
        terminal=Some(end_step),
      )
    } else {
      @lower.prepare_sequence_for_task_interval(
        owner,
        operation,
        operation + 1,
        limits,
      )
    }
  } else if acquisition_prefix {
    @lower.prepare_sequence_prefix(owner, end_step, limits, original_input~)
  } else if preparation is Some((original, task)) {
    guard @strategy.graph_task_owner(original.graph, task) is Some(selected) &&
      physical_equal(selected, owner) else {
      return Err(MissingTask)
    }
    // Reuse the SAME full lowering already retained by this Program/module.
    // Selected acquisition, Model and Content prefixes stay on their distinct
    // branches above; an equal owner or different limits cannot supply it.
    match prepare_prepared_client_full_sequence(original, task, limits) {
      Ok(sequence) => Ok(sequence)
      Err(Sequence(issue)) => Err(issue)
      Err(_) => return Err(MissingTask)
    }
  } else {
    @lower.prepare_sequence(owner, limits)
  }
  let sequence = match prepared_sequence {
    Ok(value) => value
    Err(issue) => return Err(Sequence(issue))
  }
  // A borrowed predecessor is a boundary marker, so the body and its
  // measurement start at the operation that consumes its checked port.
  let (first_sequence_step, sequence_end) = if infer_boundary is Some(_) ||
    completed_serialization is Some(_) ||
    (serialization_input is Some(_) && selected is Some(_)) {
    guard selected is Some(step) else { return Err(Encoding) }
    (step, step + 1)
  } else {
    (0, @lower.sequence_count(sequence))
  }
  Ok({
    owner,
    sequence,
    end_step,
    output,
    selected,
    prefix_end,
    ports: client_fragment_ports(selected),
    first_sequence_step,
    sequence_end,
    emission: None,
    compiler_contracts: preparation.bind(pair => pair.0.compiler_contracts),
  })
}

///|
fn construct_client_task_pipeline_prefix(
  owner : @lower.BoundPrepared,
  end_step : Int32,
  output : String,
  selected : Int32?,
  prefix_end : Int32?,
  acquisition_prefix : Bool,
  limits : @lower.SequenceLimits,
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  infer_boundary~ : Int32? = None,
  serialization_input~ : (@lower.PreparedSerialization, Int32?)? = None,
  completed_serialization~ : (Int32, Int32)? = None,
  serialization_boundary~ : Int32? = None,
  preparation~ : (PreparedClientProgram, Int32)? = None,
) -> Result[ClientTaskPipelineConstruction, ClientTaskPipelineIssue] {
  let input = match
    prepare_client_task_pipeline_input(
      owner,
      end_step,
      output,
      selected,
      prefix_end,
      acquisition_prefix,
      limits,
      infer_boundary~,
      serialization_input~,
      completed_serialization~,
      serialization_boundary~,
      preparation~,
    ) {
    Ok(input) => input
    Err(issue) => return Err(issue)
  }
  construct_client_task_pipeline(input, max_wire_bytes, max_nodes, max_depth)
}

///|
fn emit_client_task_pipeline_measurement(
  measurement : (Int32, Int32, Int32),
  writer : @encode.Writer,
) -> Unit raise @encode.EncodeFailure {
  @encode.emit_measurement(writer, measurement)
}

///|
fn[T] emit_client_task_pipeline_body(
  input : ClientTaskPipelineInput,
  projected : Bool,
  steps : T,
  emit_steps : (T, @encode.Writer) -> Unit raise @encode.EncodeFailure,
  writer : @encode.Writer,
  source_selection~ : Array[Int32]? = None,
) -> Result[Unit, ClientTaskPipelineIssue] raise @encode.EncodeFailure {
  let prepared = @lower.bound_preparation(input.owner)
  @encode.begin_object(writer)
  @encode.key(writer, "output")
  @encode.string_value(writer, input.output)
  @encode.key(writer, "sources")
  @encode.begin_object(writer)
  let ports = if projected || input.ports is CheckedTask(_, _) {
    input.ports
  } else {
    Declared
  }
  for slot in 0..<client_fragment_input_count(input.owner, ports) {
    guard client_fragment_input_origin(ports, slot) is Some(origin) else {
      return Err(UnsupportedCarrier)
    }
    if source_selection is Some(indices) && !indices.contains(slot) {
      continue
    }
    guard client_task_fragment_input(prepared, slot, origin)
      is Some((name, carrier)) else {
      return Err(if projected { UnsupportedCarrier } else { Encoding })
    }
    @encode.key(writer, name)
    @encode.begin_object(writer)
    @encode.key(writer, "sort")
    @encode.string_value(writer, client_task_carrier_sort(carrier))
    @encode.end_object(writer)
  }
  @encode.end_object(writer)
  @encode.key(writer, "steps")
  emit_steps(steps, writer)
  @encode.key(writer, "version")
  @encode.string_value(writer, "aoa-pipeline/0.1")
  @encode.end_object(writer)
  Ok(())
}

///|
fn emit_client_task_pipeline_initial_steps(
  input : (ClientTaskPipelineInput, Int32, Int32, Int32),
  writer : @encode.Writer,
) -> Unit raise @encode.EncodeFailure {
  emit_prepared_client_sequence_steps(
    client_task_pipeline_emission(input.0, input.1, input.2, input.3),
    writer,
  )
}

///|
fn emit_client_task_pipeline_input_body(
  input : ClientTaskPipelineInput,
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  writer : @encode.Writer,
  source_selection~ : Array[Int32]? = None,
) -> Unit raise @encode.EncodeFailure {
  match
    emit_client_task_pipeline_body(
      input,
      client_task_pipeline_forwards_input(input),
      (input, max_wire_bytes, max_nodes, max_depth),
      emit_client_task_pipeline_initial_steps,
      writer,
      source_selection~,
    ) {
    Ok(_) => ()
    Err(_) => raise @encode.InvalidStructure
  }
}

///|
priv struct ClientTaskPipelineProjection {
  prepared : @lower.Prepared
  included : Map[String, Int32]
  remap : Map[(Int32, String), Array[(Int32, String)]]
  step_values : @canonical.FrozenArray[@canonical.CanonicalValue]
}

///|
fn client_original_operand_wire(
  prepared : @lower.Prepared,
  step : Int32,
  operand : Int32,
) -> String? {
  guard @lower.node_at(prepared, step) is Some(node) &&
    @lower.node_input_target(node, operand) is Some(target) else {
    return None
  }
  match target {
    @pipeline.Input(input) => @lower.input_id(prepared, input)
    @pipeline.Step(producer) =>
      @lower.node_at(prepared, producer).map(@lower.node_id)
  }
}

///|
fn emit_client_task_pipeline_projected_steps(
  input : ClientTaskPipelineProjection,
  writer : @encode.Writer,
) -> Unit raise @encode.EncodeFailure {
  @encode.begin_array(writer)
  let mut emitted = 0
  for node in @canonical.array_values(input.step_values) {
    guard @canonical.object_field(node, "id") is Some(@canonical.String(id)) else {
      raise @encode.InvalidStructure
    }
    guard input.included.get(id) is Some(step) else { continue }
    emitted += 1
    if input.remap.is_empty() {
      @canonical.emit_value(node, writer)
      continue
    }
    guard @canonical.object_fields(node) is Some(fields) else {
      raise @encode.InvalidStructure
    }
    @encode.begin_object(writer)
    for (key, field) in fields {
      @encode.key(writer, key)
      if key == "in" {
        guard field is @canonical.Array(refs) else {
          raise @encode.InvalidStructure
        }
        @encode.begin_array(writer)
        let references = @canonical.array_values(refs)
        for index, reference in references {
          guard reference is @canonical.String(name) else {
            raise @encode.InvalidStructure
          }
          let resolved = match input.remap.get((step, name)) {
            None =>
              if input.included.contains(name) {
                Some(name)
              } else {
                None
              }
            Some([(_, port)]) => Some(port)
            Some(ports) => {
              // A repeated authored operand can use its original position
              // only when the emitted node uses exactly the authored list.
              guard @lower.node_at(input.prepared, step) is Some(original) &&
                references.length() == @lower.node_input_count(original) else {
                raise @encode.InvalidStructure
              }
              for ordinal, value in references {
                guard value is @canonical.String(original_name) &&
                  client_original_operand_wire(input.prepared, step, ordinal) ==
                  Some(original_name) else {
                  raise @encode.InvalidStructure
                }
              }
              ports
              .iter()
              .find_first(port => port.0 == index)
              .map(port => port.1)
            }
          }
          guard resolved is Some(port) else { raise @encode.InvalidStructure }
          @encode.string_value(writer, port)
        }
        @encode.end_array(writer)
      } else {
        @canonical.emit_value(field, writer)
      }
    }
    @encode.end_object(writer)
  }
  if emitted != input.included.length() {
    raise @encode.InvalidStructure
  }
  @encode.end_array(writer)
}

///|
fn construct_client_task_pipeline(
  input : ClientTaskPipelineInput,
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  source_selection~ : Array[Int32]? = None,
) -> Result[ClientTaskPipelineConstruction, ClientTaskPipelineIssue] {
  let { owner, sequence, end_step, .. } = input
  let writer = @encode.writer(max_wire_bytes, max_nodes, max_depth) catch {
    _ => return Err(Encoding)
  }
  try {
    emit_client_task_pipeline_input_body(
      input,
      max_wire_bytes,
      max_nodes,
      max_depth,
      writer,
      source_selection~,
    )
    let raw = @encode.finish(writer)
    guard parse_plan_identity_value(raw, max_wire_bytes, max_nodes, max_depth)
      is Some(body) else {
      return Err(Encoding)
    }
    guard !client_task_pipeline_forwards_input(input) &&
      client_task_pipeline_projection_start(input) is Some(first_step) else {
      let wire = @canonical.stringify_value(
        body, max_wire_bytes, max_nodes, max_depth,
      )
      return Ok({ wire, body, ports: input.ports, })
    }
    let prepared = @lower.bound_preparation(owner)
    let included : Map[String, Int32] = Map([])
    for step in first_step..<(end_step + 1) {
      guard @lower.sequence_canonical_node_count(sequence, step)
        is Some(node_count) else {
        return Err(Encoding)
      }
      for occurrence in 0..<node_count {
        guard @lower.sequence_canonical_node_at(sequence, step, occurrence)
          is Some(node) else {
          return Err(Encoding)
        }
        included[node.id] = step
      }
    }
    let remap : Map[(Int32, String), Array[(Int32, String)]] = Map([])
    for slot in 0..<client_fragment_input_count(owner, input.ports) {
      guard client_fragment_input_origin(input.ports, slot)
        is Some(OperationOperand(step, operand)) else {
        continue
      }
      guard client_original_operand_wire(prepared, step, operand) is Some(name) else {
        return Err(Encoding)
      }
      let coordinate = (step, name)
      let ports = remap.get_or_init(coordinate, () => [])
      ports.push((operand, client_task_input_label(slot)))
    }
    guard @canonical.object_field(body, "steps")
      is Some(@canonical.Array(step_values)) else {
      return Err(Encoding)
    }
    let task_writer = @encode.writer(max_wire_bytes, max_nodes, max_depth)
    match
      emit_client_task_pipeline_body(
        input,
        true,
        { prepared, included, remap, step_values, },
        emit_client_task_pipeline_projected_steps,
        task_writer,
        source_selection~,
      ) {
      Ok(_) => ()
      Err(issue) => return Err(issue)
    }
    let task_raw = @encode.finish(task_writer)
    guard parse_plan_identity_value(
        task_raw, max_wire_bytes, max_nodes, max_depth,
      )
      is Some(task_body) else {
      return Err(Encoding)
    }
    let wire = @canonical.stringify_value(
      task_body, max_wire_bytes, max_nodes, max_depth,
    )
    Ok({ wire, body: task_body, ports: input.ports, })
  } catch {
    _ => Err(Encoding)
  }
}

///|
pub(all) enum ClientValuesPipelineIssue {
  MissingTask
  Sequence(@lower.SequenceIssue)
  NotSingleValues
  Encoding
}

///|
/// Emit the checked source-free Values pipeline for the first product
/// compilation path. Its identity still needs complete Plan bindings.
pub fn emit_prepared_client_values_pipeline(
  value : PreparedClientProgram,
  task : Int32,
  limits : @lower.SequenceLimits,
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[String, ClientValuesPipelineIssue] {
  emit_client_values_pipeline_graph(
    value.graph,
    task,
    limits,
    max_wire_bytes,
    max_nodes,
    max_depth,
    preparation=Some(value),
  )
}

///|
fn emit_client_values_pipeline_graph(
  graph : @strategy.CheckedDAG,
  task : Int32,
  limits : @lower.SequenceLimits,
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  preparation~ : PreparedClientProgram? = None,
) -> Result[String, ClientValuesPipelineIssue] {
  // The enclosing original funds this measuring pass before construction.
  // Materialization is bounded by the exact usage of this same serializer;
  // measurement neither creates a new grant nor retains another wire.
  let (bytes, nodes, depth) = match
    measure_client_values_pipeline_graph(
      graph,
      task,
      limits,
      max_wire_bytes,
      max_nodes,
      max_depth,
      preparation~,
    ) {
    Err(issue) => return Err(issue)
    Ok(usage) => usage
  }
  let writer = @encode.writer(bytes, nodes, depth) catch {
    _ => return Err(Encoding)
  }
  match
    emit_client_values_pipeline_into(
      graph,
      task,
      limits,
      max_wire_bytes,
      max_nodes,
      max_depth,
      writer,
      preparation~,
    ) {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  let body = @encode.finish(writer) catch { _ => return Err(Encoding) }
  Ok(body)
}

///|
/// One serializer serves measurement and materialization. The caller retains
/// the same checked preparation and supplies its funded encoding envelope.
fn emit_client_values_pipeline_into(
  graph : @strategy.CheckedDAG,
  task : Int32,
  limits : @lower.SequenceLimits,
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  writer : @encode.Writer,
  preparation~ : PreparedClientProgram? = None,
) -> Result[Unit, ClientValuesPipelineIssue] {
  guard @strategy.graph_task_owner(graph, task) is Some(owner) else {
    return Err(MissingTask)
  }
  let sequence = match preparation {
    Some(value) => {
      if !physical_equal(value.graph, graph) {
        return Err(MissingTask)
      }
      match prepare_prepared_client_full_sequence(value, task, limits) {
        Ok(result) => result
        Err(issue) => return Err(issue)
      }
    }
    None =>
      match @lower.prepare_sequence(owner, limits) {
        Ok(result) => result
        Err(issue) => return Err(Sequence(issue))
      }
  }
  guard @lower.sequence_step(sequence, 0) is Some(@lower.ValuesStep(_)) &&
    @lower.node_at(
      @lower.bound_preparation(owner),
      @lower.sequence_count(sequence) - 1,
    )
    is Some(output) else {
    return Err(NotSingleValues)
  }
  try {
    @encode.begin_object(writer)
    @encode.key(writer, "output")
    @encode.string_value(writer, @lower.node_id(output))
    @encode.key(writer, "sources")
    @encode.begin_object(writer)
    @encode.end_object(writer)
    @encode.key(writer, "steps")
    emit_client_sequence_steps(
      sequence,
      0,
      @lower.sequence_count(sequence),
      {
        max_body_bytes: max_wire_bytes,
        max_body_nodes: max_nodes,
        max_body_depth: max_depth,
      },
      writer,
      compiler_contracts=preparation.bind(value => value.compiler_contracts),
    )
    @encode.key(writer, "version")
    @encode.string_value(writer, "aoa-pipeline/0.1")
    @encode.end_object(writer)
  } catch {
    _ => return Err(Encoding)
  }
  Ok(())
}

///|
/// Measure the original pipeline without retaining a second wire. This is
/// not authority to enlarge the envelope or to compile a different owner.
pub fn measure_prepared_client_values_pipeline(
  value : PreparedClientProgram,
  task : Int32,
  limits : @lower.SequenceLimits,
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[(Int32, Int32, Int32), ClientValuesPipelineIssue] {
  measure_client_values_pipeline_graph(
    value.graph,
    task,
    limits,
    max_wire_bytes,
    max_nodes,
    max_depth,
    preparation=Some(value),
  )
}

///|
fn measure_client_values_pipeline_graph(
  graph : @strategy.CheckedDAG,
  task : Int32,
  limits : @lower.SequenceLimits,
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  preparation~ : PreparedClientProgram? = None,
) -> Result[(Int32, Int32, Int32), ClientValuesPipelineIssue] {
  let writer = @encode.measuring_writer(max_wire_bytes, max_nodes, max_depth) catch {
    _ => return Err(Encoding)
  }
  match
    emit_client_values_pipeline_into(
      graph,
      task,
      limits,
      max_wire_bytes,
      max_nodes,
      max_depth,
      writer,
      preparation~,
    ) {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  Ok(@encode.finish_measurement_usage(writer)) catch {
    _ => Err(Encoding)
  }
}

///|
/// Canonical AoA identity of one checked source-free Values pipeline. This
/// identifies the fragment body, not the complete Executable Plan or Run.
pub struct ClientValuesAoAIdentity {
  wire : String
  cid : String
}

///|
priv struct ClientValuesAoAParts {
  identity : ClientValuesAoAIdentity
  body : @canonical.CanonicalValue
}

///|
pub(all) enum ClientValuesAoAIdentityIssue {
  Pipeline(ClientValuesPipelineIssue)
  NoncanonicalPipeline
  Encoding
}

///|
pub fn client_values_aoa_identity_wire(
  value : ClientValuesAoAIdentity,
) -> String {
  value.wire
}

///|
pub fn client_values_aoa_identity_cid(
  value : ClientValuesAoAIdentity,
) -> String {
  value.cid
}

///|
pub(all) enum ClientValuesUnitSourceIssue {
  Pipeline(ClientValuesAoAIdentityIssue)
  UnsupportedSource
  Encoding
}

///|
/// Issue unit-form source material only for the checked, source-free,
/// single-stage Values path. The checked AoA identity is required first so
/// this extraction cannot silently stand in for a different task. The
/// resulting source is not an Executable Plan or a Run authorization.
pub fn emit_prepared_client_values_unit_source(
  value : PreparedClientProgram,
  task : Int32,
  limits : @lower.SequenceLimits,
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[String, ClientValuesUnitSourceIssue] {
  if task != 0 || @strategy.graph_task_count(value.graph) != 1 {
    return Err(UnsupportedSource)
  }
  match
    issue_prepared_client_values_aoa_identity(
      value, task, limits, max_wire_bytes, max_nodes, max_depth,
    ) {
    Ok(_) => ()
    Err(issue) => return Err(Pipeline(issue))
  }
  let writer = @encode.writer(max_wire_bytes, max_nodes, max_depth) catch {
    _ => return Err(Encoding)
  }
  let emitted = @syntax.emit_source_free_unit_program(value.source, writer) catch {
    _ => return Err(Encoding)
  }
  if !emitted {
    return Err(UnsupportedSource)
  }
  let body = @encode.finish(writer) catch { _ => return Err(Encoding) }
  Ok(body)
}

///|
pub(all) enum ClientValuesOutputSchemaIssue {
  Pipeline(ClientValuesAoAIdentityIssue)
  MissingCheckedOutput
  Identity(@execution.RelationSchemaIdentityIssue)
}

///|
/// Identify the checked Relation output schema of the same source-free Values
/// task. A Plan compiler must validate its output-port contract against this
/// schema; the CID alone is not a complete fragment or Plan.
pub fn issue_prepared_client_values_output_schema(
  value : PreparedClientProgram,
  task : Int32,
  sequence_limits : @lower.SequenceLimits,
  schema_limits : @execution.RelationSchemaIdentityLimits,
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[@execution.RelationSchemaIdentity, ClientValuesOutputSchemaIssue] {
  match
    issue_prepared_client_values_aoa_identity(
      value, task, sequence_limits, max_wire_bytes, max_nodes, max_depth,
    ) {
    Ok(_) => ()
    Err(issue) => return Err(Pipeline(issue))
  }
  guard @strategy.graph_task_owner(value.graph, task) is Some(owner) &&
    @lower.node_at(
      @lower.bound_preparation(owner),
      @pipeline.step_count(@lower.pipeline(@lower.bound_preparation(owner))) - 1,
    )
    is Some(node) else {
    return Err(MissingCheckedOutput)
  }
  match
    @execution.identify_relation_schema(
      @lower.node_output_schema(node),
      schema_limits,
    ) {
    Ok(identity) => Ok(identity)
    Err(issue) => Err(Identity(issue))
  }
}

///|
pub(all) enum ClientTaskOutputSchemaIssue {
  Fragment(ClientTaskFragmentIssue)
  MissingCheckedOutput
  Identity(@execution.RelationSchemaIdentityIssue)
}

///|
/// Schema of the exact checked Result port, including any publication
/// projection. This is metadata, not evidence that its transform executed.
pub fn issue_prepared_client_result_schema(
  value : PreparedClientProgram,
  result : Int32,
  limits : @execution.RelationSchemaIdentityLimits,
) -> Result[@execution.RelationSchemaIdentity, ClientTaskOutputSchemaIssue] {
  guard @strategy.graph_result_occurrence(value.graph, result)
    is Some(occurrence) &&
    @strategy.graph_result_task(value.graph, result) is Some(task) &&
    @strategy.graph_task_owner(value.graph, task) is Some(owner) &&
    physical_equal(
      owner,
      @execution.managed_result_occurrence_owner(occurrence),
    ) else {
    return Err(MissingCheckedOutput)
  }
  @execution.identify_relation_schema(
    @results.port_schema(@execution.managed_result_occurrence_port(occurrence)),
    limits,
  ).map_err(issue => Identity(issue))
}

///|
/// Reparse the owner-emitted pipeline under the pinned canonical JSON rules
/// before exposing its logical CID to a compiler. No caller-supplied AoA body
/// or claimed CID enters this operation.
pub fn issue_prepared_client_values_aoa_identity(
  value : PreparedClientProgram,
  task : Int32,
  limits : @lower.SequenceLimits,
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[ClientValuesAoAIdentity, ClientValuesAoAIdentityIssue] {
  issue_client_values_aoa_identity_graph(
    value.graph,
    task,
    limits,
    max_wire_bytes,
    max_nodes,
    max_depth,
    preparation=Some(value),
  )
}

///|
fn issue_client_values_aoa_identity_graph(
  graph : @strategy.CheckedDAG,
  task : Int32,
  limits : @lower.SequenceLimits,
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  preparation~ : PreparedClientProgram? = None,
) -> Result[ClientValuesAoAIdentity, ClientValuesAoAIdentityIssue] {
  issue_client_values_aoa_parts_graph(
    graph,
    task,
    limits,
    max_wire_bytes,
    max_nodes,
    max_depth,
    preparation~,
  ).map(parts => parts.identity)
}

///|
fn issue_client_values_aoa_parts_graph(
  graph : @strategy.CheckedDAG,
  task : Int32,
  limits : @lower.SequenceLimits,
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  preparation~ : PreparedClientProgram? = None,
) -> Result[ClientValuesAoAParts, ClientValuesAoAIdentityIssue] {
  let wire = match
    emit_client_values_pipeline_graph(
      graph,
      task,
      limits,
      max_wire_bytes,
      max_nodes,
      max_depth,
      preparation~,
    ) {
    Ok(body) => body
    Err(issue) => return Err(Pipeline(issue))
  }
  guard parse_plan_identity_value(wire, max_wire_bytes, max_nodes, max_depth)
    is Some(body) else {
    return Err(NoncanonicalPipeline)
  }
  match
    finish_client_values_aoa_identity(
      wire, body, max_wire_bytes, max_nodes, max_depth,
    ) {
    Ok(identity) => Ok({ identity, body, })
    Err(issue) => Err(issue)
  }
}

///|
// The immutable tree is still needed by Plan construction. Compare its exact
// canonical text and compute that same text's identity in one bounded stream.
// Provisional text is not an identity until the original writer completes.
fn finish_client_values_aoa_identity(
  wire : String,
  body : @canonical.CanonicalValue,
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  emit~ : (@canonical.CanonicalValue, @encode.Writer) -> Unit raise @encode.EncodeFailure = @canonical.emit_value,
) -> Result[ClientValuesAoAIdentity, ClientValuesAoAIdentityIssue] {
  try {
    let writer = @encode.buffered_hashing_writer(
      max_wire_bytes, max_nodes, max_depth, max_wire_bytes,
    )
    emit(body, writer)
    let canonical = @encode.drain_hash_output(writer)
    if canonical != wire {
      return Err(NoncanonicalPipeline)
    }
    let cid = "sha256:" + @encode.finish_hash(writer)
    Ok({ wire, cid, })
  } catch {
    _ => Err(Encoding)
  }
}

///|
pub(all) enum ClientValuesAoAAdmissionIssue {
  CheckedPipeline(ClientValuesAoAIdentityIssue)
  InvalidPipeline
  PipelineMismatch
  CidMismatch
  Encoding
}

///|
/// Recheck saved AoA material against the same prepared Program. Key order in
/// the saved JSON is not semantic, but rows, typed values and step order are.
pub fn admit_prepared_client_values_aoa_identity(
  value : PreparedClientProgram,
  task : Int32,
  saved_wire : String,
  claimed_cid : String,
  limits : @lower.SequenceLimits,
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[Unit, ClientValuesAoAAdmissionIssue] {
  let expected = match
    issue_prepared_client_values_aoa_identity(
      value, task, limits, max_wire_bytes, max_nodes, max_depth,
    ) {
    Ok(identity) => identity
    Err(issue) => return Err(CheckedPipeline(issue))
  }
  guard parse_plan_identity_value(
      saved_wire, max_wire_bytes, max_nodes, max_depth,
    )
    is Some(saved) else {
    return Err(InvalidPipeline)
  }
  let canonical = @canonical.stringify_value(
    saved, max_wire_bytes, max_nodes, max_depth,
  ) catch {
    _ => return Err(Encoding)
  }
  if canonical != expected.wire {
    return Err(PipelineMismatch)
  }
  if claimed_cid != expected.cid {
    return Err(CidMismatch)
  }
  Ok(())
}

///|
pub(all) enum ClientTaskSequenceIssue {
  MissingTask
  EmptyTask
  Sequence(@lower.SequenceIssue)
  Generated(@execution.SequenceRunIssue)
}

///|
/// Compile the exact checked task owner for an installed Local realization.
/// Runtime expression contexts and registered contracts remain explicit
/// adapter inputs; this does not select a Site or grant execution.
pub fn prepare_client_task_sequence(
  value : PreparedClientProgram,
  task : Int32,
  contracts : @execution.RegisteredRelationContracts,
  contexts : Array[@execution.FragmentRuntimeContext],
  limits : @lower.SequenceLimits,
  max_work : Int32,
  max_entries : Int32,
  prepared_sequence~ : @lower.PreparedSequence? = None,
) -> Result[@execution.GeneratedSequence, ClientTaskSequenceIssue] {
  let prepared_sequence = match prepared_sequence {
    Some(sequence) => Some(sequence)
    None =>
      match prepare_prepared_client_full_sequence(value, task, limits) {
        Ok(sequence) => Some(sequence)
        Err(Sequence(issue)) => return Err(Sequence(issue))
        Err(_) => return Err(MissingTask)
      }
  }
  prepare_client_task_sequence_graph(
    value.graph,
    task,
    contracts,
    contexts,
    limits,
    max_work,
    max_entries,
    prepared_sequence~,
  )
}

///|
/// One lowering path for Effect-free and Effectful checked computations.
/// The caller must retain the graph's original checked Program owner.
fn prepare_client_task_sequence_graph(
  graph : @strategy.CheckedDAG,
  task : Int32,
  contracts : @execution.RegisteredRelationContracts,
  contexts : Array[@execution.FragmentRuntimeContext],
  limits : @lower.SequenceLimits,
  max_work : Int32,
  max_entries : Int32,
  prepared_sequence~ : @lower.PreparedSequence? = None,
) -> Result[@execution.GeneratedSequence, ClientTaskSequenceIssue] {
  guard @strategy.graph_task_owner(graph, task) is Some(owner) else {
    return Err(MissingTask)
  }
  let sequence = match prepared_sequence {
    Some(result) => {
      if !physical_equal(@lower.sequence_owner(result), owner) {
        return Err(MissingTask)
      }
      result
    }
    None =>
      match @lower.prepare_sequence(owner, limits) {
        Ok(result) => result
        Err(issue) => return Err(Sequence(issue))
      }
  }
  guard client_task_output_target(graph, task) is Some(target) else {
    return Err(EmptyTask)
  }
  // Physical retained IDs and authored AoA source names are distinct domains.
  let id = match target {
    @pipeline.Input(index) =>
      @lower.input_id(@lower.bound_preparation(owner), index)
    @pipeline.Step(index) =>
      @lower.node_at(@lower.bound_preparation(owner), index).map(@lower.node_id)
  }
  guard id is Some(id) else { return Err(EmptyTask) }
  match
    @execution.prepare_generated_sequence(
      contracts,
      sequence,
      contexts,
      [id],
      max_work,
      max_entries,
    ) {
    Ok(generated) => Ok(generated)
    Err(issue) => Err(Generated(issue))
  }
}

///|
/// Lower only the Stages sealed by the same checked Program. A caller cannot
/// substitute a pipeline, parameter binding, profile, or owner at this step.
fn prepare_client_stage_owners(
  checked : @checked.CheckedProgram,
  limits : @lower.Limits,
  max_parameters~ : Int32,
  max_parameter_name_bytes~ : Int32,
  lowering_work_out~ : Ref[Int64]? = None,
) -> Result[Array[@lower.BoundPrepared], ClientStageOwnerIssue] {
  let identity = @checked.source_identity(checked)
  let selected = @checked.selected_expression_profiles(checked)
  let expressions = @checked.expression_closure(checked)
  let owners : Array[@lower.BoundPrepared] = []
  for stage in 0..<@checked.unit_count(checked) {
    guard @checked.unit_pipeline(checked, stage) is Some(pipeline) else {
      return Err(MissingCheckedStage(stage))
    }
    let preparation = match @lower.prepare(pipeline, limits) {
      Ok(value) => value
      Err(issue) => return Err(Lowering(issue))
    }
    if lowering_work_out is Some(observed) {
      observed.val += @lower.usage(preparation).work.to_int64()
    }
    guard @context.program_identity_stage_at(identity, stage) is Some(source) else {
      return Err(MissingStageIdentity(stage))
    }
    let parameters = @parameters.bound_values(
      @context.stage_identity_parameter_values(source),
    )
    let owner = match
      @lower.bind_parameters(
        preparation,
        Some(parameters),
        max_parameters~,
        max_name_bytes=max_parameter_name_bytes,
        expression_profiles={
          text_time: selected.text_time,
          veca: selected.veca,
        },
      ) {
      Ok(value) => value
      Err(issue) => return Err(Binding(issue))
    }
    let owner = match expressions {
      None => owner
      Some(closure) if @context.expression_closure_count(closure) == 0 => owner
      Some(closure) =>
        match
          @lower.bind_program_expression_closure(
            owner,
            closure,
            stage,
            limits.max_work,
          ) {
          Ok(value) => value
          Err(issue) => return Err(Binding(issue))
        }
    }
    owners.push(owner)
  }
  Ok(owners)
}

///|
/// Use the ordinary parser and semantic checker. Every lowered owner is
/// derived from that same CheckedProgram; callers cannot inject a parallel
/// graph, Result list or effect-free claim.
pub fn prepare_effect_free_client_program(
  document : String,
  format : @syntax.Format,
  environment : @checked.CheckEnvironment,
  supplied : @decode.Cursor?,
  limits : ClientProgramPreparationLimits,
  source_catalog~ : @checked.PreparedSourceCatalog? = None,
) -> Result[PreparedClientProgram, ClientProgramPreparationIssue] {
  let parsed = match @syntax.parse(document, limits.checking.input, format~) {
    Ok(value) => value
    Err(issue) => return Err(Syntax(issue))
  }
  prepare_parsed_effect_free_client_program(
    parsed,
    environment,
    supplied,
    limits,
    source_catalog~,
  )
}

///|
/// Continue from the ordinary parser's owned Program. A source frontend may
/// select this owner before semantic checking; an Effectful Program must not
/// be checked here and then retried under the Effect owner.
pub fn prepare_parsed_effect_free_client_program(
  parsed : @syntax.Program,
  environment : @checked.CheckEnvironment,
  supplied : @decode.Cursor?,
  limits : ClientProgramPreparationLimits,
  source_catalog~ : @checked.PreparedSourceCatalog? = None,
) -> Result[PreparedClientProgram, ClientProgramPreparationIssue] {
  for stage in @syntax.stages(parsed) {
    if !@syntax.effect_names(stage).is_empty() {
      return Err(EffectNotSupported(stage.id))
    }
  }
  let checked = match
    @checked.check_parsed(
      parsed,
      environment,
      supplied,
      limits.checking,
      source_catalog~,
    ) {
    Checked(value) => value
    NeedsInputs(requests) => return Err(NeedsInputs(requests))
    Rejected(diagnostic) => return Err(Check(diagnostic))
  }
  // The Effect restriction ran before checking, preserving its original
  // refusal precedence. Continue this exact result, without another scan/check.
  compile_effect_free_checked_client_program(
    checked,
    limits.lowering,
    max_parameters=limits.max_parameters,
    max_parameter_name_bytes=limits.max_parameter_name_bytes,
    max_tasks=limits.max_tasks,
    max_graph_work=limits.max_graph_work,
    values_max_rows=limits.values_max_rows,
  )
}

///|
/// Compile the original completed check without parsing, input/evidence
/// admission or semantic checking again. Lowering binds the original checked
/// Parameter values to its own expressions. Source, Environment and Result
/// inventory come only from that original. The caller funds graph coexistence
/// before entry; this function does not create a Resource owner or admit a Run.
/// Effect preparations still require their separate original candidate path.
pub fn prepare_checked_effect_free_client_program(
  checked : @checked.CheckedProgram,
  lowering : @lower.Limits,
  max_parameters~ : Int32,
  max_parameter_name_bytes~ : Int32,
  max_tasks~ : Int32,
  max_graph_work~ : Int32,
  values_max_rows~ : Int32? = None,
) -> Result[PreparedClientProgram, ClientProgramPreparationIssue] {
  prepare_checked_effect_free_client_program_owned(
    checked,
    lowering,
    max_parameters~,
    max_parameter_name_bytes~,
    max_tasks~,
    max_graph_work~,
    values_max_rows~,
  )
}

///|
/// The SAME compiler, with work of each completed original lowering pass.
/// This is a known prefix, not complete binding/Graph or late-failure Usage.
/// No parser, checker, lowering pass or Plan is repeated to obtain it.
pub fn observe_prepare_checked_effect_free_client_program(
  checked : @checked.CheckedProgram,
  lowering : @lower.Limits,
  max_parameters~ : Int32,
  max_parameter_name_bytes~ : Int32,
  max_tasks~ : Int32,
  max_graph_work~ : Int32,
  values_max_rows~ : Int32? = None,
  calls_out~ : Ref[Int64]? = None,
  execution_profile~ : ClientExecutionProfile = Normal,
) -> (Result[PreparedClientProgram, ClientProgramPreparationIssue], Int64) {
  let work = Ref(0L)
  let result = prepare_checked_effect_free_client_program_owned(
    checked,
    lowering,
    max_parameters~,
    max_parameter_name_bytes~,
    max_tasks~,
    max_graph_work~,
    values_max_rows~,
    lowering_work_out=Some(work),
    calls_out~,
    execution_profile~,
  )
  (result, work.val)
}

///|
fn prepare_checked_effect_free_client_program_owned(
  checked : @checked.CheckedProgram,
  lowering : @lower.Limits,
  max_parameters~ : Int32,
  max_parameter_name_bytes~ : Int32,
  max_tasks~ : Int32,
  max_graph_work~ : Int32,
  values_max_rows~ : Int32? = None,
  lowering_work_out~ : Ref[Int64]? = None,
  calls_out~ : Ref[Int64]? = None,
  execution_profile~ : ClientExecutionProfile = Normal,
) -> Result[PreparedClientProgram, ClientProgramPreparationIssue] {
  // The checker already refused nonempty Effects on its Pure path. Read its
  // retained classification instead of copying/scanning every Stage again.
  // Only an Effect candidate needs its original Stage for the typed refusal.
  if @checked.checked_program_has_effects(checked) {
    for stage in @syntax.stages(@checked.checked_source_program(checked)) {
      if !@syntax.effect_names(stage).is_empty() {
        return Err(EffectNotSupported(stage.id))
      }
    }
  }
  compile_effect_free_checked_client_program(
    checked,
    lowering,
    max_parameters~,
    max_parameter_name_bytes~,
    max_tasks~,
    max_graph_work~,
    values_max_rows~,
    lowering_work_out~,
    calls_out~,
    execution_profile~,
  )
}

///|
fn compile_effect_free_checked_client_program(
  checked : @checked.CheckedProgram,
  lowering : @lower.Limits,
  max_parameters~ : Int32,
  max_parameter_name_bytes~ : Int32,
  max_tasks~ : Int32,
  max_graph_work~ : Int32,
  values_max_rows~ : Int32? = None,
  lowering_work_out~ : Ref[Int64]? = None,
  calls_out~ : Ref[Int64]? = None,
  execution_profile~ : ClientExecutionProfile = Normal,
) -> Result[PreparedClientProgram, ClientProgramPreparationIssue] {
  if calls_out is Some(observed) {
    observed.val += 1L
  }
  let owners = match
    prepare_client_stage_owners(
      checked,
      lowering,
      max_parameters~,
      max_parameter_name_bytes~,
      lowering_work_out~,
    ) {
    Ok(value) => value
    Err(issue) =>
      return Err(
        match issue {
          MissingCheckedStage(stage) => MissingCheckedStage(stage)
          MissingStageIdentity(stage) => MissingStageIdentity(stage)
          Lowering(issue) => Lowering(issue)
          Binding(issue) => Binding(issue)
        },
      )
  }
  let sequence_preparation_demand = match
    client_sequence_preparation_demand(owners, max_graph_work) {
    Ok(value) => value
    Err(issue) => return Err(Graph(issue))
  }
  let graph = if execution_profile == Debug {
    match
      @strategy.prepare_checked_debug_dag(
        checked,
        owners,
        max_tasks,
        max_graph_work,
        captured_prefix=client_program_acquisition_prefix(checked),
        source_free_root=true,
      ) {
      Ok(graph) => graph
      Err(issue) => return Err(DebugGraph(issue))
    }
  } else {
    match
      @strategy.prepare_checked_dag(
        checked,
        owners,
        max_tasks,
        max_graph_work,
        captured_prefix=client_program_acquisition_prefix(checked),
        source_free_root=owners.length() > 0 &&
          @pipeline.starts_with_selected_local_generator(
            @lower.pipeline(@lower.bound_preparation(owners[0])),
          ),
      ) {
      Ok(graph) => graph
      Err(issue) => return Err(Graph(issue))
    }
  }
  if values_max_rows is Some(max_rows) &&
    !client_values_row_limit_supported(graph, max_rows) {
    return Err(ValuesProfileUnsupported)
  }
  let row_inventory = if values_max_rows is None {
    client_closed_owner_rows(owners, graph, max_graph_work)
  } else {
    None
  }
  let infer_inputs = match prepare_checked_infer_inputs(graph) {
    Ok(inputs) => inputs
    Err(issue) => return Err(Graph(issue))
  }
  Ok({
    graph,
    infer_inputs,
    sequence_preparation_demand,
    check_environment_cid: @environment.cid(
      @checked.checked_environment(checked),
    ),
    source: @checked.checked_source_program(checked),
    local_normalization: NormalizationNotIssued,
    full_sequences: [],
    task_pipeline_inputs: [],
    compiler_contracts: None,
    // A closed sequence can carry its checked demand directly to the
    // owned capacity plan. Sources without a closed proof still use their
    // existing receiving envelope until their captured-input quote is selected.
    checked_row_ceiling: match values_max_rows {
      Some(max_rows) => Some(max_rows)
      None =>
        row_inventory.bind(value => if value.1 { None } else { Some(value.0) })
    },
    local_values_max_rows: match values_max_rows {
      Some(max_rows) => max_rows
      None =>
        Int32::max(
          sequence_preparation_demand.authored_literal_rows,
          row_inventory
          .map(value => value.0)
          .unwrap_or(client_standard_values_sequence_limits().max_rows),
        )
    },
    local_meters_inner_join: row_inventory is Some((_, true, _)),
    local_metered_result_names: row_inventory.bind(value => value.2),
  })
}

///|
/// Infer the admitted contiguous Direct prefix from checked requests.
/// The graph owner still validates independence, coverage, and topology.
fn client_program_acquisition_prefix(
  program : @checked.CheckedProgram,
) -> Int32 {
  let mut prefix = 0
  for stage in 0..<@checked.unit_count(program) {
    // Classify only the existing independent Direct Stage shape. A checked
    // declaration with no use remains in the adoption inventory.
    let pipeline = @checked.unit_pipeline(program, stage).unwrap()
    let mut direct = 0
    let mut independent = true
    for input in 0..<@pipeline.input_count(pipeline) {
      guard @checked.unit_input_completeness(program, stage, input)
        is Some({ binding: @checked.Source(original), .. }) &&
        @checked.source_execution_subject(original).request
        is @acquisition.Direct(_, _) else {
        independent = false
        break
      }
      if !@strategy_view.checked_direct_source_has_no_receiving_use(
          program, original,
        ) {
        direct += 1
        if direct > 1 {
          break
        }
      }
    }
    if !independent || direct != 1 {
      break
    }
    prefix += 1
  }
  // The existing single/source-free entrance chooses its own zero-root
  // treatment. This function adds no interleaved acquisition scheduler.
  if prefix == 0 {
    1
  } else {
    prefix
  }
}

///|
/// A checked task declaration is not an installed Model runtime. Apply the
/// same requirement to the original checked Program before reporting or
/// selecting a pure local Run.
pub fn client_program_model_runtime_available(
  program : @checked.CheckedProgram,
  model_installed : Bool,
) -> Bool {
  model_installed || client_program_model_tasks_available(program, _ => false)
}

///|
/// Read the Model Tasks retained by the original checked computation.
pub fn client_program_model_tasks_available(
  program : @checked.CheckedProgram,
  selected : (@environment.ModelTaskContract) -> Bool,
  direct_sources_only~ : Bool = false,
  lookup~ : ClientModelLookupSelection? = None,
) -> Bool {
  // Check has no lowered graph yet. Consult the same Source inventory
  // as Plan construction, only when the Program actually contains INFER.
  let mut check_sources = direct_sources_only
  for stage in 0..<@checked.unit_count(program) {
    let pipeline = @checked.unit_pipeline(program, stage).unwrap()
    for index in 0..<@pipeline.step_count(pipeline) {
      if @pipeline.step_at(pipeline, index).unwrap().operation
        is @pipeline.Infer(infer) {
        if check_sources {
          guard checked_model_sources_fit_capture(program, lookup) else {
            return false
          }
          check_sources = false
        }
        if !selected(@infer.model_task(infer)) {
          return false
        }
      }
    }
  }
  true
}

///|
/// The ordinary local plan acquires its independent Direct inputs before
/// Compute. A later Direct Source has neither a producer edge nor a supplied
/// read. Model and serialization plans own their input binding separately.
pub fn client_program_requires_staged_direct_sources(
  program : @checked.CheckedProgram,
) -> Bool {
  let source_count = @checked.source_execution_count(program)
  if @checked.checked_program_has_effects(program) || source_count == 0 {
    return false
  }
  let prefix = client_program_acquisition_prefix(program)
  let mut late_direct = false
  for index in 0..<source_count {
    let source = @checked.source_execution_at(program, index).unwrap()
    if @checked.source_execution_kind(source) is @checked.CarrierResponse {
      let subject = @checked.source_execution_subject(source)
      if subject.stage >= prefix &&
        subject.request is @acquisition.Direct(_, _) &&
        !@strategy_view.checked_direct_source_has_no_receiving_use(
          program, source,
        ) {
        late_direct = true
        break
      }
    }
  }
  if !late_direct {
    return false
  }
  for stage in 0..<@checked.unit_count(program) {
    let pipeline = @checked.unit_pipeline(program, stage).unwrap()
    for step in 0..<@pipeline.step_count(pipeline) {
      match @pipeline.step_at(pipeline, step).unwrap().operation {
        @pipeline.Infer(_) | @pipeline.Serialize(_) => return false
        _ => ()
      }
    }
  }
  true
}

///|
/// Borrow the selected artifact policy from this preparation's SAME checked
/// owner, including copied Values views. Never substitute a standard profile.
pub fn prepared_client_artifact_limits(
  value : PreparedClientProgram,
) -> (Int32, Int32, Int32) {
  @checked.checked_program_artifact_limits(@strategy.graph_program(value.graph))
}
