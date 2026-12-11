///|
/// Reserved continuation, not another token. Its plan is consumed or cleared
/// before the original preparation's last borrower can release capacity.
struct ClientProgramCapture {
  publication : ClientProgramPublication
  mut plan : @publication.CapturedRunConstructionPlan?
  mut issuer : @publication.CapturedRunIssuancePreparation?
  mut validation : ClientProgramValidation?
  mut validation_retained : Int64
}

///|
fn clear_program_publication(value : ClientProgramPublication) -> Unit {
  // Fence before any original cancellation callback can reenter this same
  // controller. This cuts semantic aliases only, never its actual body borrow.
  value.retiring = true
  cancel_active_program_snapshot(value)
  value.run = None
  value.completed_snapshots.clear()
  if value.capture is Some(capture) {
    if capture.validation is Some(validation) {
      cancel_program_validation(validation)
    }
    if capture.plan is Some(plan) {
      @publication.cancel_capture_construction_plan(plan)
    }
    capture.plan = None
    if capture.issuer is Some(issuer) {
      issuer.cancel()
    }
    capture.issuer = None
    value.capture = None
  }
  value.publication_definition = None
  value.publication_invocation = None
  value.original = None
}

///|
/// Own the four inventories before measuring, fund their storage before copy,
/// then fund the exact original plan's constructor before returning its handle.
/// Only the fixed publication continuation supplies these nominal originals.
pub fn prepare_program_capture(
  value : ClientProgramPublication,
  definition : @publication.PublicationContract,
  invocation : @publication.PublicationContract,
  definitions : Array[@publication.PublicationContract],
  artifacts : Array[@publication.PublicationContract],
  manifest : @publication.PublicationContract,
  receipt : @publication.PublicationContract,
  snapshots : Array[@publication.CapturedResultSnapshot],
  authoring : @publication.RunEvidenceValue,
  models : Array[@publication.RunEvidenceValue],
) -> Result[ClientProgramCapture, ClientClosedValuesPreparationIssue] {
  prepare_program_capture_observing(
    value,
    definition,
    invocation,
    definitions,
    artifacts,
    manifest,
    receipt,
    snapshots,
    authoring,
    models,
    Array::length,
    Array::length,
    Array::at,
    Array::length,
    prepare_program_capture_array_plan,
  )
}

///|
/// The Node bridge borrows its original fixed inventories without copying them
/// before the existing owner admits the capture's storage and geometry.
pub fn prepare_program_capture_from_fixed_arrays(
  value : ClientProgramPublication,
  definition : @publication.PublicationContract,
  invocation : @publication.PublicationContract,
  definitions : FixedArray[@publication.PublicationContract],
  artifacts : FixedArray[@publication.PublicationContract],
  manifest : @publication.PublicationContract,
  receipt : @publication.PublicationContract,
  snapshots : FixedArray[@publication.CapturedResultSnapshot],
  authoring : @publication.RunEvidenceValue,
  models : FixedArray[@publication.RunEvidenceValue],
) -> Result[ClientProgramCapture, ClientClosedValuesPreparationIssue] {
  prepare_program_capture_observing(
    value,
    definition,
    invocation,
    definitions,
    artifacts,
    manifest,
    receipt,
    snapshots,
    authoring,
    models,
    FixedArray::length,
    FixedArray::length,
    FixedArray::at,
    FixedArray::length,
    @publication.prepare_original_effect_free_capture_plan_from_fixed_arrays,
  )
}

///|
fn prepare_program_capture_array_plan(
  definition : @publication.PublicationContract,
  invocation : @publication.PublicationContract,
  definitions : Array[@publication.PublicationContract],
  artifacts : Array[@publication.PublicationContract],
  manifest : @publication.PublicationContract,
  receipt : @publication.PublicationContract,
  snapshots : Array[@publication.CapturedResultSnapshot],
  authoring : @publication.RunEvidenceValue,
  models : Array[@publication.RunEvidenceValue],
) -> @publication.CapturedRunConstructionPlan? {
  @publication.prepare_original_effect_free_capture_plan(
    definition, invocation, definitions, artifacts, manifest, receipt, snapshots,
    authoring, models,
  )
}

///|
fn[D, S, M] prepare_program_capture_observing(
  value : ClientProgramPublication,
  definition : @publication.PublicationContract,
  invocation : @publication.PublicationContract,
  definitions : D,
  artifacts : D,
  manifest : @publication.PublicationContract,
  receipt : @publication.PublicationContract,
  snapshots : S,
  authoring : @publication.RunEvidenceValue,
  models : M,
  contract_count : (D) -> Int32,
  snapshot_count : (S) -> Int32,
  snapshot_at : (S, Int32) -> @publication.CapturedResultSnapshot,
  model_count : (M) -> Int32,
  prepare_plan : (
    @publication.PublicationContract,
    @publication.PublicationContract,
    D,
    D,
    @publication.PublicationContract,
    @publication.PublicationContract,
    S,
    @publication.RunEvidenceValue,
    M,
  ) -> @publication.CapturedRunConstructionPlan?,
) -> Result[ClientProgramCapture, ClientClosedValuesPreparationIssue] {
  guard publication_original_body(value) is Some(prepared) &&
    value.publication_definition is Some(original_definition) &&
    physical_equal(original_definition, definition) &&
    value.publication_invocation is Some(original_invocation) &&
    physical_equal(original_invocation, invocation) else {
    return Err(ForeignOriginal)
  }
  if value.capture_started ||
    value.snapshot_starting ||
    value.snapshot is Some(_) {
    return Err(WrongPhase)
  }
  guard value.run is Some(run) else { return Err(ForeignOriginal) }
  let expected = @strategy.graph_result_count(@strategy.captured_dag_graph(run))
  if snapshot_count(snapshots) != expected ||
    value.completed_snapshots.length() != expected {
    return Err(WrongPhase)
  }
  for index in 0..<expected {
    if !physical_equal(
        snapshot_at(snapshots, index),
        value.completed_snapshots[index],
      ) {
      return Err(ForeignOriginal)
    }
  }
  value.capture_started = true
  let slots = contract_count(definitions).to_int64() +
    contract_count(artifacts).to_int64() +
    snapshot_count(snapshots).to_int64() +
    model_count(models).to_int64()
  // Four copied Array wrapper/backing pairs; conservative8+2L backing per
  // inventory, no row/value copying. Fixed Plan/inputs616 are already reserved.
  let arrays = 480L + 16L * slots
  if arrays > 9223372036854775807L - value.retained_quote {
    return Err(Policy)
  }
  let array_retained = value.retained_quote + arrays
  match
    reserve_program_publication_growth(
      value.holder,
      prepared,
      array_retained,
      value.execution_quote,
    ) {
    Err(issue) => return Err(issue)
    Ok(_) => value.retained_quote = array_retained
  }
  guard publication_original_body(value) is Some(_) else {
    return Err(ForeignOriginal)
  }
  let current_slots = contract_count(definitions).to_int64() +
    contract_count(artifacts).to_int64() +
    snapshot_count(snapshots).to_int64() +
    model_count(models).to_int64()
  if current_slots > slots || snapshot_count(snapshots) != expected {
    return Err(WrongPhase)
  }
  for index in 0..<expected {
    if !physical_equal(
        snapshot_at(snapshots, index),
        value.completed_snapshots[index],
      ) {
      return Err(ForeignOriginal)
    }
  }
  guard prepare_plan(
      definition, invocation, definitions, artifacts, manifest, receipt, snapshots,
      authoring, models,
    )
    is Some(plan) else {
    return Err(Policy)
  }
  let capture : ClientProgramCapture = {
    publication: value,
    plan: Some(plan),
    issuer: None,
    validation: None,
    validation_retained: 0L,
  }
  value.capture = Some(capture)
  guard @publication.capture_construction_layout_facts(plan)
    is Some(
      (bytes, all_nodes, depth, nodes, results, fields, max_fields, model_count),
    ) &&
    publication_capture_constructor_layout(
      bytes,
      nodes,
      depth,
      results,
      fields,
      max_fields,
      model_count,
      row_key_nodes=if value.sealed_replay {
        // Canonical emitters hold only the current replayed object. Every
        // member key consumes at least one byte in that same admitted row.
        value.replay_row_bytes
      } else if value.snapshot_prequoted {
        0
      } else {
        all_nodes - nodes
      },
    )
    is Some(layout) &&
    @execution.preparation_representation_cost(layout.retained) is Some(r) &&
    @execution.preparation_representation_cost(layout.temporary) is Some(quoted) &&
    @execution.checked_preparation_add_product(
      quoted,
      value.replay_workspace,
      2L,
    )
    is Some(e) else {
    return Err(Policy)
  }
  if r > 9223372036854775807L - array_retained ||
    e > 9223372036854775807L - publication_projection_execution {
    return Err(Policy)
  }
  match reserve_publication_constructor(value, r, e) {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  guard publication_original_body(value) is Some(_) else {
    return Err(ForeignOriginal)
  }
  Ok(capture)
}

///|
pub fn start_program_capture(
  capture : ClientProgramCapture,
) -> Result[ClientProgramCapture, ClientClosedValuesPreparationIssue] {
  let value = capture.publication
  guard publication_original_body(value) is Some(_) &&
    value.capture is Some(original) &&
    physical_equal(original, capture) &&
    capture.plan is Some(plan) else {
    return Err(ForeignOriginal)
  }
  guard publication_original_body(value) is Some(prepared) else {
    return Err(ForeignOriginal)
  }
  match
    reserve_program_publication_phase(
      value.holder,
      prepared,
      value.retained_quote,
      value.execution_quote,
    ) {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  guard publication_original_body(value) is Some(_) &&
    value.capture is Some(current_capture) &&
    physical_equal(current_capture, capture) &&
    capture.plan is Some(current_plan) &&
    physical_equal(current_plan, plan) else {
    return Err(ForeignOriginal)
  }
  capture.plan = None
  match @publication.start_planned_captured_run(plan) {
    Some(preparation) => {
      capture.issuer = Some(preparation)
      Ok(capture)
    }
    None => Err(WrongPhase)
  }
}

///|
pub fn advance_program_capture(
  capture : ClientProgramCapture,
  quantum : Int32,
) -> Result[(Bool, Int32), ClientClosedValuesPreparationIssue] {
  guard publication_original_body(capture.publication) is Some(_) &&
    capture.publication.capture is Some(original) &&
    physical_equal(original, capture) else {
    return Err(ForeignOriginal)
  }
  match refresh_publication_original(capture.publication) {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  guard capture.publication.capture is Some(current) &&
    physical_equal(current, capture) &&
    capture.issuer is Some(issuer) else {
    return Err(ForeignOriginal)
  }
  issuer.advance(quantum).map_err(issue => PublicationCapture(issue))
}

///|
pub fn finish_program_capture(
  capture : ClientProgramCapture,
) -> Result[
  @publication.PublicationContract,
  ClientClosedValuesPreparationIssue,
] {
  guard publication_original_body(capture.publication) is Some(_) &&
    capture.publication.capture is Some(original) &&
    physical_equal(original, capture) else {
    return Err(ForeignOriginal)
  }
  match refresh_publication_original(capture.publication) {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  guard capture.publication.capture is Some(current) &&
    physical_equal(current, capture) &&
    capture.issuer is Some(issuer) else {
    return Err(ForeignOriginal)
  }
  issuer.finish_retained().map_err(issue => PublicationCapture(issue))
}

///|
pub fn cancel_program_capture(capture : ClientProgramCapture) -> Unit {
  if capture.validation is Some(validation) {
    cancel_program_validation(validation)
  }
  if capture.plan is Some(plan) {
    @publication.cancel_capture_construction_plan(plan)
  }
  capture.plan = None
  if capture.issuer is Some(issuer) {
    issuer.cancel()
  }
  capture.issuer = None
}

///|
pub fn program_capture_limits(
  capture : ClientProgramCapture,
) -> Result[(Int32, Int32, Int32), ClientClosedValuesPreparationIssue] {
  match refresh_publication_original(capture.publication) {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  guard capture.issuer is Some(issuer) &&
    @publication.captured_run_preparation_limits(issuer) is Some(limits) else {
    return Err(WrongPhase)
  }
  Ok(limits)
}
