///|
// Borrowed originals of the checked Lookup. The captured Sources, task
// output and Model Scope keep their original cleanup duties.
priv struct ClientComposedKeyedOriginal {
  origin : ClientComposedKeyedOrigin
  compiled : ClientCompiledRun
  definition : @publication.PublicationContract
  keyed : ClientKeyedAcquisition
  sources : Array[@query.CapturedInputSource]
  captures : @row_host.RowCapturedInputs
  sequence : @execution.GeneratedSequence
  inputs : Array[(Int32, Int32, @execution.ProducerRead)]
  direct_output : @execution.CompletedOutput
  host : @strategy.CapturedEffectRunDAG?
  host_sources : Array[ClientDirectSourceOriginal]
}

///|
pub fn select_client_effect_composed_model_keyed_acquisition(
  prepared : PreparedClientEffectComputation,
  plan : ClientInferPlanGraph,
) -> Result[ClientKeyedAcquisition?, ClientKeyedAcquisitionIssue] {
  guard client_infer_occurrence_matches_effect(plan.occurrence, prepared) else {
    return Err(ForeignPipeline)
  }
  if client_infer_plan_native_keyed_acquisition(plan) is Some(original) {
    guard client_keyed_acquisition_matches_effect_program(original, prepared) &&
      checked_keyed_source_original(plan.owner, Some(plan.occurrence), 1000000)
      is Ok(Some((checked, _))) &&
      physical_equal(checked, original.check) else {
      return Err(ForeignPipeline)
    }
    return Ok(Some(original))
  }
  select_client_effect_model_keyed_acquisition(prepared, plan.occurrence)
}

///|
/// Select the same checked keyed occurrence before the first Model Plan. The
/// returned original is retained by that Plan; no rows, read or grant is issued.
pub fn select_client_effect_model_keyed_acquisition(
  prepared : PreparedClientEffectComputation,
  occurrence : ClientInferOccurrence,
) -> Result[ClientKeyedAcquisition?, ClientKeyedAcquisitionIssue] {
  guard client_infer_occurrence_matches_effect(occurrence, prepared) else {
    return Err(ForeignPipeline)
  }
  select_client_model_keyed_acquisition(KeyedEffect(prepared), occurrence)
}

///|
/// Bind the native Lookup component to the Pure Model's actual input.
pub fn select_client_pure_model_keyed_acquisition(
  prepared : PreparedClientProgram,
  occurrence : ClientInferOccurrence,
) -> Result[ClientKeyedAcquisition?, ClientKeyedAcquisitionIssue] {
  guard client_infer_occurrence_matches(occurrence, prepared) &&
    !@strategy.graph_program_has_effects(prepared.graph) else {
    return Err(ForeignPipeline)
  }
  select_client_model_keyed_acquisition(KeyedPure(prepared), occurrence)
}

///|
fn select_client_model_keyed_acquisition(
  owner : ClientKeyedProgramOwner,
  occurrence : ClientInferOccurrence,
) -> Result[ClientKeyedAcquisition?, ClientKeyedAcquisitionIssue] {
  if client_infer_composed_source_origin(occurrence) is Some(origin) &&
    client_infer_occurrence_coordinates(origin) !=
    client_infer_occurrence_coordinates(occurrence) {
    return Ok(None)
  }
  match checked_keyed_source_coordinates(occurrence.owner, Some(occurrence)) {
    Err(issue) => Err(issue)
    Ok(None) => Ok(None)
    Ok(Some((stage, input, join))) =>
      prepare_client_keyed_acquisition_owned(
        owner,
        occurrence.owner,
        stage,
        input,
        1000000,
        Some(join),
      ).map(value => Some(value))
  }
}

///|
fn checked_keyed_source_original(
  owner : PreparedClientProgram,
  consumer : ClientInferOccurrence?,
  max_work : Int32,
) -> Result[
  (@checked.SourceExecution, @checked.KeyedExecution)?,
  ClientKeyedAcquisitionIssue,
] {
  let receiving = match consumer {
    None => None
    Some(model) => {
      guard client_infer_occurrence_matches(model, owner) else {
        return Err(ForeignPipeline)
      }
      Some((model.task, model.step))
    }
  }
  let selected = checked_keyed_source_at_operation(owner, receiving, max_work)
  if consumer is Some(model) &&
    selected is Ok(Some((check, binding))) &&
    binding.stage != model.stage &&
    client_infer_composed_source_origin(model) is Some(original) &&
    client_infer_occurrence_coordinates(original) !=
    client_infer_occurrence_coordinates(model) {
    // An imported Model Result carries the already admitted Lookup evidence.
    // It cannot become a fresh Source request for its downstream Model.
    return checked_keyed_source_at_operation(
      owner,
      Some((original.task, original.step)),
      max_work,
    ).bind(prior => {
      if prior is Some((original_check, _)) &&
        physical_equal(original_check, check) {
        Ok(None)
      } else {
        selected
      }
    })
  }
  selected
}

///|
fn checked_keyed_source_at_operation(
  owner : PreparedClientProgram,
  receiving : (Int32, Int32)?,
  max_work : Int32,
) -> Result[
  (@checked.SourceExecution, @checked.KeyedExecution)?,
  ClientKeyedAcquisitionIssue,
] {
  let checked = @strategy.graph_program(owner.graph)
  let mut selected = None
  let count = @checked.source_execution_count(checked)
  if count > max_work {
    return Err(WorkLimit)
  }
  let mut lineage = None
  for index in 0..<count {
    let check = @checked.source_execution_at(checked, index).unwrap()
    guard @checked.source_execution_kind(check)
      is @checked.KeyedRequest(binding) else {
      continue
    }
    if receiving is Some((task, step)) {
      let original = match lineage {
        Some(value) => value
        None =>
          match
            client_keyed_operation_lineage(
              owner.graph,
              task,
              step,
              max_work - count,
            ) {
            Ok(Some(value)) => {
              lineage = Some(value)
              value
            }
            Ok(None) => return Ok(None)
            Err(@strategy.GraphIssue::WorkLimit) => return Err(WorkLimit)
            Err(_) => return Err(ForeignPipeline)
          }
      }
      let subject = @checked.source_execution_subject(check)
      if !original.reaches_step(
          subject.stage,
          @acquisition.keyed_join_step(binding.join),
        ) {
        continue
      }
      guard @strategy_view.graph_checked_source_lookup_port(owner.graph, check)
        is Some(_) else {
        return Err(ForeignPipeline)
      }
    }
    if selected is Some(_) {
      return Err(AmbiguousKeyedJoin)
    }
    selected = Some((check, binding))
  }
  Ok(selected)
}

///|
fn checked_keyed_source_coordinates(
  owner : PreparedClientProgram,
  consumer : ClientInferOccurrence?,
) -> Result[(Int32, Int32, Int32)?, ClientKeyedAcquisitionIssue] {
  checked_keyed_source_original(
    owner,
    consumer,
    client_standard_program_preparation_limits().max_graph_work,
  ).map(value => {
    value.map(pair => {
      let subject = @checked.source_execution_subject(pair.0)
      (subject.stage, subject.input, @acquisition.keyed_join_step(pair.1.join))
    })
  })
}

///|
/// Check whether this Model reads the exact declared Lookup occurrence.
/// This borrows no Provider, row, Scope, or right to send.
pub fn client_infer_occurrence_matches_keyed_source(
  occurrence : ClientInferOccurrence,
  keyed : ClientKeyedAcquisition,
) -> Bool {
  let owner = occurrence.owner
  client_keyed_plan_program_matches(keyed, owner) &&
  checked_keyed_source_original(owner, Some(occurrence), 1000000)
  is Ok(Some((check, _))) &&
  physical_equal(check, keyed.check)
}

///|
/// Check and lowering consult the same source coordinates. A signed lookup
/// borrows one declared listing and the content view of that same original.
pub type ClientModelLookupSelection = (String, String, String, String) -> Bool

///|
fn checked_model_sources_fit_capture(
  program : @checked.CheckedProgram,
  selected : ClientModelLookupSelection?,
) -> Bool {
  let count = @checked.source_execution_count(program)
  if count > 1000000 {
    return false
  }
  // Match each keyed occurrence to the original listing of its content
  // view. Sibling inputs and imported result edges do not select the owner.
  let mut remaining = 1000000 - count
  for index in 0..<count {
    let check = @checked.source_execution_at(program, index).unwrap()
    guard @checked.source_execution_kind(check) is @checked.KeyedRequest(_) else {
      continue
    }
    guard selected is Some(select) else { return false }
    let content = @checked.source_execution_subject(check)
    let right = @environment.data_policy_source(
      @environment.source_view_data_policy(
        content.response_policy.authoritative,
      ),
    )
    let r = @acquisition.selected_cid(content.source)
    let mut found = false
    for direct in 0..<count {
      guard remaining > 0 else { return false }
      remaining -= 1
      let origin = @checked.source_execution_at(program, direct).unwrap()
      let left = @checked.source_execution_subject(origin)
      if @checked.source_execution_kind(origin) is @checked.CarrierResponse &&
        left.request is @acquisition.Direct(_, _) &&
        select(
          @environment.data_policy_source(
            @environment.source_view_data_policy(
              left.response_policy.authoritative,
            ),
          ),
          @acquisition.selected_cid(left.source),
          right,
          r,
        ) {
        found = true
        break
      }
    }
    if !found {
      return false
    }
  }
  true
}

///|
pub fn client_model_sources_fit_direct_capture(
  occurrences : ArrayView[ClientInferOccurrence],
  lookup~ : ClientModelLookupSelection? = None,
) -> Bool {
  guard occurrences.get(0) is Some(first) &&
    occurrences
    .iter()
    .all(value => client_infer_occurrence_matches(value, first.owner)) else {
    return false
  }
  checked_model_sources_fit_capture(
    @strategy.graph_program(first.owner.graph),
    lookup,
  )
}

///|
/// Immutable source identity for selecting an already-installed file reader
/// before the Request constructs its checked acquisition/Plan holders.
pub fn client_infer_occurrence_keyed_source_identity(
  occurrence : ClientInferOccurrence,
) -> (String, String)? {
  guard checked_keyed_source_original(
      occurrence.owner,
      Some(occurrence),
      1000000,
    )
    is Ok(Some((original, _))) else {
    return None
  }
  let subject = @checked.source_execution_subject(original)
  let policy = @environment.source_view_data_policy(
    subject.response_policy.authoritative,
  )
  Some(
    (
      @environment.data_policy_source(policy),
      @acquisition.selected_cid(subject.source),
    ),
  )
}

///|
fn client_keyed_left_single_source_matches(
  left : ClientKeyedLeftRead,
  source : @query.CapturedInputSource,
) -> Bool {
  left.composed is None &&
  left.source is Some(original) &&
  physical_equal(original, source)
}

///|
// The physical file locator may borrow the exact listing among the original
// prefix inputs. It still validates that listing's issued Resource/version.
fn client_keyed_left_source_matches(
  left : ClientKeyedLeftRead,
  source : @query.CapturedInputSource,
) -> Bool {
  if client_keyed_left_single_source_matches(left, source) {
    return true
  }
  left.source is None &&
  left.composed is Some(original) &&
  physical_equal(original.keyed, left.acquisition) &&
  original.sources.any(value => physical_equal(value, source)) &&
  client_composed_keyed_original_current(original)
}

///|
pub fn borrow_client_original_composed_keyed_ledger(
  scope : ClientModelReadScope,
  compiled : ClientCompiledRun,
  definition : @publication.PublicationContract,
  plan : ClientInferPlanGraph,
  keyed : ClientKeyedAcquisition,
  sources : Array[@query.CapturedInputSource],
  captures : @row_host.RowCapturedInputs,
  prefix~ : @resources.Reservation? = None,
) -> Result[@resources.Ledger, ClientModelReadPreparationIssue] {
  let owner = plan.owner
  guard plan.direct_sources() is Some(direct) &&
    client_captured_source_originals(captures) is Some(originals) &&
    sources.length() == originals.length() else {
    return Err(ForeignRun)
  }
  guard client_model_origin_matches(scope.origin, compiled, definition, plan) &&
    client_compiled_run_matches(compiled, owner) &&
    check_client_compiled_run_definition(compiled, definition) is Ok(_) &&
    keyed.program is KeyedEffect(effect) &&
    compiled.compilation is Effects(allowed) &&
    physical_equal(allowed.compilation.owner, effect) &&
    client_infer_occurrence_matches_keyed_source(plan.occurrence, keyed) &&
    @strategy.graph_keyed_model_plan_inputs_complete(
      owner.graph,
      plan.task,
      plan.source_ordinal,
    ) &&
    sources.length() == client_direct_acquisition_occurrence_count(direct) else {
    return Err(ForeignRun)
  }
  let identity = @checked.source_identity(@strategy.graph_program(owner.graph))
  for slot, source in sources {
    guard client_direct_acquisition_occurrence_at(direct, slot)
      is Some((stage, input, task)) &&
      @strategy.graph_task_owner(owner.graph, task) is Some(preparation) &&
      @query.captured_source_matches(source, identity, preparation) &&
      @row_host.row_captured_inputs_source_at(captures, slot) is Some(actual) &&
      physical_equal(source, actual) else {
      return Err(ForeignRun)
    }
    if (
        originals[slot] is QuerySourceOriginal(_) &&
        !(client_direct_acquisition_binding_at(direct, slot)
        is Some(CaptureTask(selected)) &&
        selected == task)
      ) ||
      !client_keyed_source_origin_matches(
        owner,
        stage,
        input,
        task,
        source,
        originals[slot],
      ) {
      return Err(ForeignRun)
    }
  }
  // Liveness can reenter. The actual census after those callbacks owns the
  // loan; no usage snapshot or successful quote can replace this witness.
  if !@resources.original_ledger_preparation_available(scope.identity) ||
    !@row_host.row_captured_inputs_borrowed_available(captures, scope.ledger) ||
    (
      prefix is Some(original) &&
      !@resources.original_borrowed_reservation_available(
        scope.identity,
        scope.ledger,
        original,
      )
    ) {
    return Err(Resource(@resources.ChangedOriginalState))
  }
  Ok(scope.ledger)
}

///|
pub fn retain_client_original_composed_keyed_captures(
  scope : ClientModelReadScope,
  compiled : ClientCompiledRun,
  definition : @publication.PublicationContract,
  plan : ClientInferPlanGraph,
  keyed : ClientKeyedAcquisition,
  rows : Array[@row_host.RowSourceCapture],
) -> Result[
  (
    @resources.Ledger,
    @row_host.RowCapturedInputs,
    Array[@query.CapturedInputSource],
  ),
  ClientModelReadPreparationIssue,
] {
  guard client_model_origin_matches(scope.origin, compiled, definition, plan) &&
    @row_host.retain_row_captured_inputs(rows, scope.ledger, 100000)
    is Some(captures) else {
    return Err(ForeignRun)
  }
  let sources = []
  for row in rows {
    match @row_host.row_capture_source(row) {
      Ok(source) => sources.push(source)
      Err(_) => return Err(ForeignRun)
    }
  }
  borrow_client_original_composed_keyed_ledger(
    scope, compiled, definition, plan, keyed, sources, captures,
  ).map(ledger => (ledger, captures, sources))
}

///|
// Actual adopted Run inputs may share their Ledger with retained preparation
// and fixed control originals. Borrow each exact Row pair, not a pristine
// whole-Ledger census. Checked Source/graph/Scope binding remains above.
pub fn borrow_client_original_composed_keyed_captures(
  scope : ClientModelReadScope,
  compiled : ClientCompiledRun,
  definition : @publication.PublicationContract,
  plan : ClientInferPlanGraph,
  keyed : ClientKeyedAcquisition,
  rows : Array[@row_host.RowSourceCapture],
) -> Result[
  (
    @resources.Ledger,
    @row_host.RowCapturedInputs,
    Array[@query.CapturedInputSource],
  ),
  ClientModelReadPreparationIssue,
] {
  guard client_model_origin_matches(scope.origin, compiled, definition, plan) &&
    @row_host.borrow_row_captured_inputs(rows, scope.ledger, 100000)
    is Some(captures) else {
    return Err(ForeignRun)
  }
  let sources = []
  for row in rows {
    match @row_host.row_capture_source(row) {
      Ok(source) => sources.push(source)
      Err(_) => return Err(ForeignRun)
    }
  }
  borrow_client_original_composed_keyed_ledger(
    scope, compiled, definition, plan, keyed, sources, captures,
  ).map(ledger => (ledger, captures, sources))
}

///|
fn client_composed_keyed_original_current(
  value : ClientComposedKeyedOriginal,
) -> Bool {
  match value.origin {
    SourceEffectOrigin(_) =>
      return client_effect_keyed_composed_original_current(value)
    SourceReadOrigin(prepared, run, _, _) =>
      return client_compiled_run_matches(value.compiled, prepared) &&
        client_keyed_acquisition_matches_program(value.keyed, prepared) &&
        client_source_keyed_composed_prefix_current(value, run)
    ModelOrigin(_, _) => ()
  }
  let scope = client_composed_keyed_original_model_scope(value).unwrap()
  let plan = client_composed_keyed_original_model_plan(value).unwrap()
  client_model_origin_matches(
    scope.origin,
    value.compiled,
    value.definition,
    plan,
  ) &&
  client_composed_keyed_original_prefix_available(value) &&
  client_composed_keyed_original_output(value) is Some(_) &&
  value.host
  .map(host => {
    let run = @strategy.captured_effect_run_dag(host)
    let graph = @strategy.captured_dag_graph(run)
    guard client_keyed_acquisition_coordinates(value.keyed)
      is Some((_, task, _)) &&
      bound_client_keyed_source_port(value.keyed, graph)
      is Some((ordinal, _, decisions)) &&
      decisions.lookup_left_acquisitions(ordinal) is Some(left) else {
      return false
    }
    client_composed_keyed_host_inputs_match(
      host,
      plan,
      task,
      scope.ledger,
      left,
      value.sources,
      value.host_sources,
      value.inputs,
    )
  })
  .unwrap_or(true) &&
  value.sources.all(@query.captured_source_available) &&
  @row_host.row_captured_inputs_borrowed_available(value.captures, scope.ledger) &&
  @resources.original_ledger_inventory_available(scope.identity)
}

///|
fn client_keyed_left_available(left : ClientKeyedLeftRead) -> Bool {
  @execution.producer_read_available(left.read) &&
  (match (left.source, left.composed) {
    (Some(_), None) => true
    (None, Some(original)) => client_composed_keyed_original_current(original)
    _ => false
  })
}

///|
/// Assemble the SAME completed composed prefix on its retained Model Scope.
/// The original left already owns this private tuple. No caller Ledger,
/// copied Scope, reconstructed binding or new admission can replace it.
pub fn start_client_original_composed_keyed_lookup_input(
  left : ClientKeyedLeftRead,
  max_bytes : Int32,
  max_work : Int32,
) -> Result[ClientKeyedLookupInput, ClientKeyedRequestIssue] {
  guard left.source is None &&
    left.composed is Some(original) &&
    physical_equal(left.acquisition, original.keyed) &&
    client_composed_keyed_original_current(original) else {
    return Err(ForeignLeft)
  }
  // The legacy optional entrance authenticates exactly ONE captured child.
  // This composed left already authenticates its ordered MULTIPLE Sources,
  // completed producers and same recorded prefix above. Reusing the single-
  // child shape would refuse this genuine two-Source inventory. Keep that
  // other entrance unchanged; the existing allocator still debits this exact
  // retained Scope Ledger and preserves every consumed attempt on failure.
  start_client_keyed_lookup_input_owned(
    left,
    client_composed_keyed_original_ledger(original),
    max_bytes,
    max_work,
    None,
  )
}

///|
pub fn client_composed_keyed_lookup_matches_model_parent(
  lookup : ClientKeyedLookupInput,
  compiled : ClientCompiledRun,
  definition : @publication.PublicationContract,
  plan : ClientInferPlanGraph,
  ledger : @resources.Ledger,
) -> Bool {
  lookup.left.source is None &&
  lookup.left.composed is Some(original) &&
  physical_equal(original.compiled, compiled) &&
  physical_equal(original.definition, definition) &&
  client_composed_keyed_original_model_plan(original) is Some(model_plan) &&
  physical_equal(model_plan, plan) &&
  physical_equal(lookup.ledger, ledger) &&
  physical_equal(client_composed_keyed_original_ledger(original), ledger) &&
  physical_equal(original.keyed, lookup.left.acquisition) &&
  !lookup.closed &&
  client_composed_keyed_original_current(original)
}

///|
pub fn client_composed_keyed_request_matches_model_parent(
  request : ClientKeyedRequest,
  compiled : ClientCompiledRun,
  definition : @publication.PublicationContract,
  plan : ClientInferPlanGraph,
  ledger : @resources.Ledger,
) -> Bool {
  client_keyed_request_matches_acquisition(request, request.left.acquisition) &&
  request.assembly_accounting is Some(lookup) &&
  physical_equal(request.left, lookup.left) &&
  lookup.selected_request is Some(selected) &&
  physical_equal(selected, request) &&
  lookup.selected_index == Some(-1) &&
  request.row == keyed_lookup_next_original_row(lookup) &&
  request.attempts == 0L &&
  !request.io_complete &&
  lookup.completed is None &&
  lookup.copying is None &&
  lookup.preparation is None &&
  client_composed_keyed_lookup_matches_model_parent(
    lookup, compiled, definition, plan, ledger,
  ) &&
  lookup.left.composed is Some(original) &&
  @row_host.row_captured_inputs_borrowed_available(original.captures, ledger) &&
  client_composed_keyed_original_prefix_available(original) &&
  client_composed_keyed_reservation_available(original, lookup.reservation)
}

///|
// An already-entered child retains this SAME assembly/left/Scope identity
// after its selected slot advances or its IO attempt is observed. This does
// not authorize another request or another physical attempt.
pub fn client_composed_keyed_request_retained_model_parent(
  request : ClientKeyedRequest,
  compiled : ClientCompiledRun,
  definition : @publication.PublicationContract,
  plan : ClientInferPlanGraph,
  ledger : @resources.Ledger,
) -> Bool {
  client_keyed_request_matches_acquisition(request, request.left.acquisition) &&
  request.assembly_accounting is Some(lookup) &&
  physical_equal(request.left, lookup.left) &&
  client_composed_keyed_lookup_matches_model_parent(
    lookup, compiled, definition, plan, ledger,
  )
}

///|
// Once the checked Lookup JOIN task commits, its execution reads are gone. A ContentRef
// already issued for this response still borrows the confirmed holding and
// the original Source inventory. This check never selects a new request.
pub fn client_composed_keyed_content_matches_model_parent(
  request : ClientKeyedRequest,
  compiled : ClientCompiledRun,
  definition : @publication.PublicationContract,
  plan : ClientInferPlanGraph,
  ledger : @resources.Ledger,
) -> Bool {
  if request.left.composed is Some(original) &&
    request.assembly_accounting is Some(lookup) &&
    client_keyed_lookup_task_completed(lookup) {
    return request.io_complete &&
      physical_equal(lookup.left, request.left) &&
      physical_equal(original.compiled, compiled) &&
      physical_equal(original.definition, definition) &&
      physical_equal(lookup.ledger, ledger) &&
      client_composed_keyed_original_model_plan(original) is Some(selected) &&
      physical_equal(selected, plan) &&
      client_composed_keyed_retained_observation_sources_match(
        lookup,
        plan.occurrence,
        slot => client_keyed_source_at(original, original.sources, slot),
      )
  }
  client_composed_keyed_request_retained_model_parent(
    request, compiled, definition, plan, ledger,
  )
}

///|
// Actual completed-left length, not a checked estimate or the later Model
// output count. Repeated keys use existing rows without allocating a second
// physical child; one row can select at most its one original request slot.
pub fn client_composed_keyed_request_model_rows(
  request : ClientKeyedRequest,
  compiled : ClientCompiledRun,
  definition : @publication.PublicationContract,
  plan : ClientInferPlanGraph,
  ledger : @resources.Ledger,
) -> Int32? {
  guard client_composed_keyed_request_retained_model_parent(
    request, compiled, definition, plan, ledger,
  ) else {
    return None
  }
  let rows = @execution.producer_read_row_count(request.left.read)
  guard request.row >= 0 &&
    request.row < rows &&
    client_composed_keyed_request_retained_model_parent(
      request, compiled, definition, plan, ledger,
    ) else {
    return None
  }
  Some(rows)
}

///|
fn client_keyed_original_source_inventory_matches(
  original : ClientComposedKeyedOriginal,
  source_at : (Int32) -> @query.CapturedInputSource?,
) -> Bool {
  for rank, source in original.sources {
    let slot = client_keyed_native_direct_index(original, rank)
    guard slot.bind(source_at) is Some(actual) && physical_equal(actual, source) else {
      return false
    }
  }
  true
}

///|
pub fn client_composed_keyed_lookup_sources_match(
  lookup : ClientKeyedLookupInput,
  occurrence : ClientInferOccurrence,
  sources : Array[@query.CapturedInputSource],
) -> Bool {
  guard lookup.left.composed is Some(original) else { return false }
  client_composed_keyed_lookup_source_ports_match(lookup, occurrence, slot => {
    client_keyed_source_at(original, sources, slot)
  })
}

///|
fn client_composed_keyed_lookup_source_ports_match(
  lookup : ClientKeyedLookupInput,
  occurrence : ClientInferOccurrence,
  source_at : (Int32) -> @query.CapturedInputSource?,
) -> Bool {
  guard lookup.left.source is None &&
    lookup.left.composed is Some(original) &&
    physical_equal(original.keyed, lookup.left.acquisition) &&
    physical_equal(
      lookup.ledger,
      client_composed_keyed_original_ledger(original),
    ) &&
    client_composed_keyed_original_model_plan(original) is Some(original_plan) &&
    client_infer_occurrence_matches_plan(occurrence, original_plan) &&
    client_keyed_original_source_inventory_matches(original, source_at) &&
    client_composed_keyed_original_current(original) else {
    return false
  }
  true
}

///|
// The already-admitted observation is retained provenance, never an
// execution read of the earlier keyed prefix. Its original Scope, response
// holding and Source custody must still be retained after that task commits.
fn client_composed_keyed_retained_observation_sources_match(
  lookup : ClientKeyedLookupInput,
  occurrence : ClientInferOccurrence,
  source_at : (Int32) -> @query.CapturedInputSource?,
) -> Bool {
  guard !lookup.closed &&
    lookup.left.lookup_issue is None &&
    lookup.left.source is None &&
    lookup.left.composed is Some(original) &&
    physical_equal(original.keyed, lookup.left.acquisition) &&
    physical_equal(
      lookup.ledger,
      client_composed_keyed_original_ledger(original),
    ) &&
    client_composed_keyed_original_model_plan(original) is Some(original_plan) &&
    client_infer_occurrence_matches_keyed_source(occurrence, original.keyed) &&
    client_keyed_original_source_inventory_matches(original, source_at) &&
    lookup.identity is Some(_) &&
    lookup.holding is Some(holding) &&
    !@resources.reservation_open(lookup.reservation) &&
    @resources.holding_available(lookup.ledger, holding) else {
    return false
  }
  if original.origin is SourceReadOrigin(prepared, run, index, _) {
    let graph = @strategy.captured_dag_graph(run)
    return client_compiled_run_matches(original.compiled, prepared) &&
      check_client_compiled_run_definition(
        original.compiled,
        original.definition,
      )
      is Ok(_) &&
      bound_client_keyed_source_port(original.keyed, graph)
      is Some((port, _, _)) &&
      port == index &&
      lookup.native_completion is Some(_)
  }
  guard original.host is Some(host) &&
    client_composed_keyed_original_model_scope(original) is Some(scope) &&
    client_composed_keyed_retained_scope_current(
      scope,
      original.compiled,
      original.definition,
      original_plan,
      lookup.ledger,
      holding,
    ) else {
    return false
  }
  let run = @strategy.captured_effect_run_dag(host)
  let graph = @strategy.captured_dag_graph(run)
  guard bound_client_keyed_source_port(original.keyed, graph)
    is Some((ordinal, _, decisions)) &&
    decisions.lookup_left_acquisitions(ordinal) is Some(left) &&
    client_composed_keyed_host_source_inventory_match(
      host,
      original_plan,
      lookup.ledger,
      left,
      original.sources,
      original.host_sources,
    ) else {
    return false
  }
  // Source current callbacks may reenter retirement. Retain this SAME holding
  // and original scope afterwards, without asking a consumed port for a read.
  !lookup.closed &&
  lookup.left.lookup_issue is None &&
  lookup.holding.map(actual => physical_equal(actual, holding)).unwrap_or(false) &&
  client_composed_keyed_retained_scope_current(
    scope,
    original.compiled,
    original.definition,
    original_plan,
    lookup.ledger,
    holding,
  )
}

///|
/// Reuse the physical receipt of this Lookup after its receiving task commits.
/// The consumed prefix's execution borrow may be gone, while the original
/// Scope and Source owners still hold the Lookup observation.
fn client_composed_keyed_completed_input_matches(
  lookup : ClientKeyedLookupInput,
  host : @strategy.CapturedEffectRunDAG,
  task : Int32,
  slot : Int32,
  completed : ClientKeyedNativeCompletion,
  occurrence : ClientInferOccurrence,
  source_at : (Int32) -> @query.CapturedInputSource?,
) -> Bool {
  guard lookup.left.composed is Some(original) &&
    original.host is Some(owner) &&
    physical_equal(owner, host) &&
    lookup.read is Some(read) else {
    return false
  }
  @strategy.captured_effect_completed_input_matches(host, task, slot, read, custody_current=() => {
    client_composed_keyed_retained_observation_sources_match(
      lookup, occurrence, source_at,
    ) &&
    lookup.read is Some(current_read) &&
    physical_equal(current_read, read) &&
    client_keyed_lookup_native_completion(lookup) is Some(current) &&
    physical_equal(current, completed)
  })
}

///|
fn client_keyed_lookup_task_completed(lookup : ClientKeyedLookupInput) -> Bool {
  guard lookup.left.composed is Some(original) &&
    client_keyed_acquisition_coordinates(original.keyed) is Some((_, task, _)) else {
    return false
  }
  match original.origin {
    SourceReadOrigin(_, run, _, Some(_)) =>
      @strategy.captured_task_completed(run, task)
    _ =>
      original.host
      .map(host => {
        @strategy.captured_task_completed(
          @strategy.captured_effect_run_dag(host),
          task,
        )
      })
      .unwrap_or(false)
  }
}

///|
fn client_model_keyed_observation_sources_match(
  lookup : ClientKeyedLookupInput,
  occurrence : ClientInferOccurrence,
  sources : Array[@query.CapturedInputSource],
) -> Bool {
  guard lookup.left.composed is Some(original) else { return false }
  client_model_keyed_observation_source_ports_match(lookup, occurrence, slot => {
    client_keyed_source_at(original, sources, slot)
  })
}

///|
fn client_keyed_source_at(
  original : ClientComposedKeyedOriginal,
  sources : Array[@query.CapturedInputSource],
  slot : Int32,
) -> @query.CapturedInputSource? {
  if physical_equal(sources, original.sources) {
    for rank, source in original.sources {
      if client_keyed_native_direct_index(original, rank) == Some(slot) {
        return Some(source)
      }
    }
    None
  } else {
    sources.get(slot)
  }
}

///|
fn client_model_keyed_observation_source_ports_match(
  lookup : ClientKeyedLookupInput,
  occurrence : ClientInferOccurrence,
  source_at : (Int32) -> @query.CapturedInputSource?,
) -> Bool {
  if client_keyed_lookup_task_completed(lookup) {
    client_composed_keyed_retained_observation_sources_match(
      lookup, occurrence, source_at,
    )
  } else {
    client_composed_keyed_lookup_source_ports_match(
      lookup, occurrence, source_at,
    ) &&
    client_keyed_lookup_input_identity(lookup) is Some(_)
  }
}

///|
// Exact existing response holding on its original live Model census. This is
// only retained provenance: zero bytes do not erase a live holding, and a
// foreign Ledger or released holding cannot replace this original obligation.
fn client_composed_keyed_retained_scope_current(
  scope : ClientModelReadScope,
  compiled : ClientCompiledRun,
  definition : @publication.PublicationContract,
  plan : ClientInferPlanGraph,
  ledger : @resources.Ledger,
  holding : @resources.Holding,
) -> Bool {
  physical_equal(scope.ledger, ledger) &&
  @resources.holding_available(ledger, holding) &&
  client_model_read_scope_live(scope, compiled, definition, plan)
}

///|
// Same-package Source closure borrows a Root only through the lookup that
// consumed that exact provider result. A matching Source observation alone
// cannot discharge its pending enclosing Stage.
fn client_composed_keyed_lookup_has_source_producer(
  lookup : ClientKeyedLookupInput,
  occurrence : ClientInferOccurrence,
  source_at : (Int32) -> @query.CapturedInputSource?,
  slot : Int32,
) -> Bool {
  // Immutable correspondence here; the admission's final keyed boundary below
  // the Source callbacks checks the whole live lookup once. Do not repeat that
  // callbackful whole-inventory check for every source in this same walk.
  guard lookup.left.composed is Some(original) &&
    client_composed_keyed_original_model_plan(original) is Some(original_plan) &&
    (
      client_infer_occurrence_matches_plan(occurrence, original_plan) ||
      (
        client_keyed_lookup_task_completed(lookup) &&
        client_infer_occurrence_matches_keyed_source(occurrence, original.keyed)
      )
    ) &&
    client_keyed_original_source_inventory_matches(original, source_at) else {
    return false
  }
  if original.origin is SourceReadOrigin(_, run, index, _) {
    guard @strategy.captured_dag_graph(run).bound_source_decisions()
      is Ok(decisions) &&
      decisions.lookup_left_acquisitions(index) is Some(left) &&
      source_at(slot) is Some(source) else {
      return false
    }
    return left.any(acquisition => {
      decisions
      .at(acquisition)
      .map(decision => {
        decision.direct_read_index() == Some(slot) &&
        client_bound_direct_source_matches(run, decision, source)
      })
      .unwrap_or(false)
    })
  }
  guard original.host is Some(host) &&
    source_at(slot) is Some(source) &&
    client_keyed_source_at(original, original.sources, slot) is Some(actual) &&
    physical_equal(source, actual) &&
    original_plan.direct_sources() is Some(direct) &&
    client_direct_acquisition_occurrence_at(direct, slot) is Some((_, _, task)) else {
    return false
  }
  @strategy.captured_task_completed(
    @strategy.captured_effect_run_dag(host),
    task,
  )
}

///|
pub fn client_composed_keyed_lookup_sources(
  lookup : ClientKeyedLookupInput,
  occurrence : ClientInferOccurrence,
) -> Array[@query.CapturedInputSource]? {
  guard lookup.left.composed is Some(original) &&
    client_composed_keyed_lookup_sources_match(
      lookup,
      occurrence,
      original.sources,
    ) &&
    client_keyed_lookup_input_identity(lookup) is Some(_) else {
    return None
  }
  Some(original.sources.copy())
}

///|
/// Match the single original Result port retained by the direct Host input
/// entrance. Its complete Source ancestry is checked independently by the
/// enclosing lookup; ancestry count is not the managed producer-port count.
/// This immutable comparison performs no availability callback or new borrow.
pub fn client_composed_keyed_lookup_result_input_matches(
  lookup : ClientKeyedLookupInput,
  occurrence : ClientInferOccurrence,
  read : @execution.ProducerRead,
) -> Bool {
  guard !lookup.closed &&
    lookup.left.lookup_issue is None &&
    lookup.left.composed is Some(original) &&
    original.host is Some(_) &&
    original.inputs.length() == 1 &&
    client_composed_keyed_original_model_plan(original) is Some(original_plan) &&
    client_infer_occurrence_matches_plan(occurrence, original_plan) else {
    return false
  }
  @execution.producer_read_same_binding(read, original.inputs[0].2)
}

///|
/// Match the actual producer retained by this keyed lookup, not the raw
/// acquisition before its checked filter/projection. Equal rows, target or
/// logical identity cannot replace the original completed occurrence.
pub fn client_composed_keyed_lookup_source_read_matches(
  lookup : ClientKeyedLookupInput,
  occurrence : ClientInferOccurrence,
  slot : Int32,
  read : @execution.ProducerRead,
) -> Bool {
  guard !lookup.closed &&
    lookup.left.lookup_issue is None &&
    lookup.left.composed is Some(original) &&
    client_composed_keyed_original_model_plan(original) is Some(original_plan) &&
    client_infer_occurrence_matches_plan(occurrence, original_plan) &&
    client_keyed_source_at(original, original.sources, slot) is Some(source) else {
    return false
  }
  @query.captured_source_matches_segment_input(source, read)
}

///|
/// Match a supplied Whole Source port to the SAME retained capture. A Source
/// that already executed a checked producer must still supply that producer's
/// Result through the existing RelationRead path, never its earlier raw input.
pub fn client_composed_keyed_lookup_source_supplied_read_matches(
  lookup : ClientKeyedLookupInput,
  occurrence : ClientInferOccurrence,
  slot : Int32,
  read : @execution.SuppliedRelationRead,
) -> Bool {
  guard !lookup.closed &&
    lookup.left.lookup_issue is None &&
    lookup.left.composed is Some(original) &&
    client_composed_keyed_original_model_plan(original) is Some(original_plan) &&
    client_infer_occurrence_matches_plan(occurrence, original_plan) &&
    client_keyed_source_at(original, original.sources, slot) is Some(source) &&
    @query.captured_source_original_input_read(source) is Some(expected) &&
    @execution.supplied_relation_read_same_binding(read, expected) &&
    @execution.supplied_relation_read_available(read) else {
    return false
  }
  // The original Source/read current callbacks can reenter cleanup. They
  // cannot leave this returned port usable after retiring the lookup owner.
  !lookup.closed && lookup.left.lookup_issue is None
}

///|
/// Match only the actual predecessor reads of this original Effect DAG. The
/// complete direct Source inventory remains independently retained; one joined
/// Result input is not recast as one of those raw Source observations.
pub fn client_composed_keyed_host_inputs_match(
  host : @strategy.CapturedEffectRunDAG,
  plan : ClientInferPlanGraph,
  task : Int32,
  ledger : @resources.Ledger,
  acquisitions : ArrayView[Int32],
  sources : Array[@query.CapturedInputSource],
  originals : Array[ClientDirectSourceOriginal],
  inputs : Array[(Int32, Int32, @execution.ProducerRead)],
) -> Bool {
  let run = @strategy.captured_effect_run_dag(host)
  !inputs.is_empty() &&
  client_composed_keyed_host_source_inventory_match(
    host, plan, ledger, acquisitions, sources, originals,
  ) &&
  inputs.all(input => {
    let (step, port, read) = input
    if @strategy.captured_keyed_prefix_input_matches(
        run, task, step, port, read,
      ) {
      return true
    }
    // The Direct input was lent at the Lookup Task's receiving port.
    // Its downstream Model scope authenticates the inventory, while the
    // checked Lookup Task still owns the actual operation and slot.
    let graph = @strategy.captured_dag_graph(run)
    guard @strategy.graph_task_owner(graph, task) is Some(owner) &&
      @strategy_view.graph_task_operation_receiving_slot(
        graph, task, owner, step, port,
      )
      is Some(slot) &&
      @execution.producer_read_matches_operation_input(read, owner, step, port) else {
      return false
    }
    sources.any(source => {
      @query.captured_source_matches_segment_input(source, read) &&
      @strategy.captured_source_input_original_matches(run, task, slot, source)
    })
  })
}

///|
pub fn client_captured_source_originals(
  captures : @row_host.RowCapturedInputs,
) -> Array[ClientDirectSourceOriginal]? {
  let originals = []
  for slot in 0..<@row_host.row_captured_inputs_count(captures) {
    if @row_host.row_captured_inputs_source_original_at(captures, slot)
      is Some(original) {
      originals.push(WholeSourceOriginal(original))
    } else if @row_host.row_captured_input_requirement_at(captures, slot)
      is Some(requirement) {
      originals.push(QuerySourceOriginal(requirement))
    } else {
      return None
    }
  }
  Some(originals)
}

///|
fn client_keyed_source_origin_matches(
  owner : PreparedClientProgram,
  stage : Int32,
  input : Int32,
  task : Int32,
  source : @query.CapturedInputSource,
  original : ClientDirectSourceOriginal,
) -> Bool {
  match original {
    WholeSourceOriginal(acquisition) =>
      client_source_acquisition_matches_program(
        owner, stage, input, acquisition,
      ) &&
      @query.captured_source_matches_input_acquisition(source, acquisition)
    QuerySourceOriginal(requirement) => {
      let sequence = @planning.query_material_owner(
        @planning.query_requirement_material(requirement),
      )
      @strategy.graph_task_owner(owner.graph, task) is Some(preparation) &&
      client_query_requirement_matches_program(owner, stage, input, requirement) &&
      physical_equal(@query.query_sequence_owner(sequence), preparation) &&
      @query.captured_source_matches_query(source, sequence)
    }
  }
}

///|
// The original Source slots remain custody after a consumer commits and clears
// its execution-read cache. This observes the same Source owners, not another
// keyed read or a reconstructed Result.
fn client_composed_keyed_host_source_inventory_match(
  host : @strategy.CapturedEffectRunDAG,
  plan : ClientInferPlanGraph,
  ledger : @resources.Ledger,
  acquisitions : ArrayView[Int32],
  sources : Array[@query.CapturedInputSource],
  originals : Array[ClientDirectSourceOriginal],
) -> Bool {
  let run = @strategy.captured_effect_run_dag(host)
  guard @strategy.captured_effect_run_matches_preparation(
      host,
      run,
      plan.owner.graph,
    ) &&
    physical_equal(@strategy.captured_dag_ledger(run), ledger) &&
    plan.direct_sources() is Some(direct) &&
    @strategy.captured_dag_graph(run).bound_source_decisions() is Ok(decisions) &&
    acquisitions.length() == sources.length() &&
    originals.length() == sources.length() else {
    return false
  }
  for rank, source in sources {
    guard acquisitions.get(rank).bind(index => decisions.at(index))
      is Some(decision) &&
      decision.direct_read_index() is Some(slot) &&
      client_direct_acquisition_occurrence_at(direct, slot)
      is Some((stage, input, task)) &&
      originals.get(rank) is Some(original) &&
      client_keyed_source_origin_matches(
        plan.owner,
        stage,
        input,
        task,
        source,
        original,
      ) &&
      client_bound_direct_source_matches(run, decision, source) else {
      return false
    }
  }
  true
}

///|
/// Only the exact DAG that supplied the prefix's original completed reads can
/// consume this lookup. Equal compilation, rows or Source CIDs are insufficient.
pub fn client_composed_keyed_lookup_matches_host(
  lookup : ClientKeyedLookupInput,
  host : @strategy.CapturedEffectRunDAG,
) -> Bool {
  lookup.left.composed
  .map(original => {
    original.host.map(actual => physical_equal(actual, host)).unwrap_or(false) &&
    client_composed_keyed_original_current(original)
  })
  .unwrap_or(false)
}

///|
fn client_composed_keyed_original_prefix_available(
  original : ClientComposedKeyedOriginal,
) -> Bool {
  match original.origin {
    SourceReadOrigin(_, _, _, _) => true
    _ =>
      original.host is Some(_) &&
      client_composed_keyed_original_identity(original) is Some(identity) &&
      @resources.original_ledger_inventory_available(identity)
  }
}

///|
fn client_composed_keyed_reservation_available(
  original : ClientComposedKeyedOriginal,
  reservation : @resources.Reservation,
) -> Bool {
  let ledger = client_composed_keyed_original_ledger(original)
  match client_composed_keyed_original_identity(original) {
    Some(identity) =>
      @resources.original_borrowed_reservation_available(
        identity, ledger, reservation,
      )
    None => @resources.reservation_available(ledger, reservation)
  }
}

///|
// Keep the original producer live for the complete Lookup receipt.
fn client_composed_keyed_original_output(
  original : ClientComposedKeyedOriginal,
) -> @execution.CompletedOutput? {
  guard original.inputs is [(_, _, read)] &&
    @execution.producer_read_matches_completed_output(
      read,
      original.direct_output,
    ) else {
    return None
  }
  Some(original.direct_output)
}

///|
pub(all) enum ClientModelKeyedLeftPreparationIssue {
  LeftInstalledOwner
  LeftRunInputs(ClientModelReadPreparationIssue)
  LeftProducer
}

///|
/// Borrow the Lookup Task's completed left input from the checked receiving
/// operand. The Model scope authenticates this use of its Source evidence.
pub fn prepare_client_original_composed_keyed_host_input_left(
  scope : ClientModelReadScope,
  compiled : ClientCompiledRun,
  definition : @publication.PublicationContract,
  plan : ClientInferPlanGraph,
  keyed : ClientKeyedAcquisition,
  row_at : (Int32) -> @row_host.RowCapturedInput?,
  host : @strategy.CapturedEffectRunDAG,
  sequence : @execution.GeneratedSequence,
  max_entries : Int32,
  max_name_bytes : Int32,
  borrow_managed : @strategy.CapturedManagedRelationRead?,
) -> Result[ClientKeyedLeftRead, ClientModelKeyedLeftPreparationIssue] {
  let run = @strategy.captured_effect_run_dag(host)
  let graph = @strategy.captured_dag_graph(run)
  guard client_model_origin_matches(scope.origin, compiled, definition, plan) &&
    client_compiled_run_matches(compiled, plan.owner) &&
    check_client_compiled_run_definition(compiled, definition) is Ok(_) &&
    keyed.program is KeyedEffect(effect) &&
    compiled.compilation is Effects(allowed) &&
    physical_equal(effect, allowed.compilation.owner) &&
    client_infer_occurrence_matches_keyed_source(plan.occurrence, keyed) &&
    @strategy.captured_effect_run_matches_preparation(
      host,
      run,
      plan.owner.graph,
    ) &&
    physical_equal(@strategy.captured_dag_ledger(run), scope.ledger) &&
    bound_client_keyed_source_port(keyed, graph)
    is Some((ordinal, _, decisions)) &&
    decisions.lookup_left_acquisitions(ordinal) is Some(left) else {
    return Err(LeftProducer)
  }
  let rows = Array(capacity=left.length())
  for acquisition in left {
    guard decisions
      .at(acquisition)
      .bind(decision => decision.direct_read_index())
      .bind(row_at)
      is Some(row) else {
      return Err(LeftRunInputs(ForeignRun))
    }
    rows.push(row)
  }
  let sources = rows.filter_map(@row_host.row_captured_input_source)
  guard sources.length() == rows.length() &&
    @row_host.borrow_row_captured_input_originals(
      rows,
      scope.ledger,
      max_entries,
    )
    is Some(captures) &&
    client_captured_source_originals(captures) is Some(originals) &&
    @row_host.row_captured_inputs_borrowed_available(captures, scope.ledger) &&
    @resources.original_ledger_preparation_available(scope.identity) else {
    return Err(LeftRunInputs(ForeignRun))
  }
  prepare_bound_client_keyed_left(
    ModelOrigin(scope, plan),
    compiled,
    definition,
    keyed,
    captures,
    sources,
    originals,
    run,
    Some(host),
    index => row_at(index).bind(@row_host.row_captured_input_source),
    sequence,
    max_entries,
    max_name_bytes,
    borrow_managed,
  ).map_err(_ => LeftProducer)
}

///|
fn prepare_bound_client_keyed_left(
  origin : ClientComposedKeyedOrigin,
  compiled : ClientCompiledRun,
  definition : @publication.PublicationContract,
  keyed : ClientKeyedAcquisition,
  captures : @row_host.RowCapturedInputs,
  sources : Array[@query.CapturedInputSource],
  originals : Array[ClientDirectSourceOriginal],
  run : @strategy.CapturedDAG,
  host : @strategy.CapturedEffectRunDAG?,
  source_at : (Int32) -> @query.CapturedInputSource?,
  sequence : @execution.GeneratedSequence,
  max_entries : Int32,
  max_name_bytes : Int32,
  borrow_managed : @strategy.CapturedManagedRelationRead?,
) -> Result[ClientKeyedLeftRead, ClientKeyedRequestIssue] {
  let graph = @strategy.captured_dag_graph(run)
  guard client_keyed_acquisition_coordinates(keyed) is Some((_, _, join)) &&
    physical_equal(@execution.generated_sequence_owner(sequence), keyed.owner) &&
    bound_client_keyed_source_port(keyed, graph) is Some((acquisition, _, _)) &&
    @strategy.borrow_bound_keyed_left_input(
      run,
      acquisition,
      source_at,
      max_entries,
      max_name_bytes,
      borrow_managed~,
    )
    is Ok(read) &&
    @execution.producer_read_original_output(read) is Some(output) else {
    return Err(ForeignLeft)
  }
  let original : ClientComposedKeyedOriginal = {
    origin,
    compiled,
    definition,
    keyed,
    sources,
    captures,
    // The original sequence supplies contract data for the right-side receipt.
    sequence,
    inputs: [(join, 0, read)],
    direct_output: output,
    host,
    host_sources: originals,
  }
  guard client_composed_keyed_original_current(original) else {
    return Err(ForeignLeft)
  }
  Ok({
    acquisition: keyed,
    source: None,
    composed: Some(original),
    read,
    requests: 0L,
    attempts: 0L,
    request_bytes: 0L,
    response_bytes: 0L,
    decoded_bytes: 0L,
    started_ms: None,
    observed_ms: 0L,
    lookup_issue: None,
    assembly_started: false,
  })
}
