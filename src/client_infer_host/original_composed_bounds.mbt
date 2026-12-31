///|
/// Intersect supplied bounds with the occurrence's admitted Host and, for a
/// physical Plan, its original execution contract. This only narrows DATA.
fn select_infer_execution_limits(
  occurrence : @publication_host.ClientInferOccurrence,
  physical_plan : @publication_host.ClientInferPlanGraph?,
  model : @model.ModelExecutionLimits,
) -> Result[@model.ModelExecutionLimits, Issue] {
  let (item_ceiling, request_ceiling) = match
    @publication_host.client_infer_occurrence_host_ceilings(occurrence) {
    Ok(value) => value
    Err(issue) => return Err(Capacity(issue))
  }
  if model.max_items < 0 || model.max_request_bytes < 0L {
    return Err(Model(@model.InvalidLimits))
  }
  let ledger = match physical_plan {
    Some(graph) => original_model_ledger_limits(graph, model)
    None => model.ledger
  }
  Ok({
    ..model,
    max_items: Int64::min(item_ceiling, model.max_items.to_int64()).to_int(),
    max_request_bytes: Int64::min(request_ceiling, model.max_request_bytes),
    ledger,
  })
}

///|
/// Read the selected consumer's input/Model/output bounds before a Run exists.
/// These are the same checked occurrence/Plan DATA used by execution, not a
/// resource grant or an authorization. The caller funds this selection and
/// retains its original result before allocating the complete physical frame.
pub fn prepared_composed_bounds(
  occurrence : @publication_host.ClientInferOccurrence,
  plan : @publication_host.ClientInferPlanGraph,
) -> Result[Limits, Issue] {
  if !@publication_host.client_infer_occurrence_matches_plan(occurrence, plan) {
    return Err(OriginalCapacity(@publication_host.ForeignInput))
  }
  let policy = @input.client_local_resource_policy()
  guard @input.client_local_materialized_row_ceiling(policy) is Some(input_rows) else {
    return Err(Model(@model.InvalidLimits))
  }
  let contract = @publication_host.client_infer_plan_graph_execution_contract(
    plan,
  )
  // Size the default component from the checked Plan and materialization
  // bound. The representable Ledger maxima are narrowed before use.
  let plan_items = Int64::min(
    input_rows.to_int64(),
    @publication_host.client_infer_plan_graph_item_maximum(plan),
  ).to_int()
  let defaults = infer_model_defaults(
    plan_items, 2147483647, 9223372036854775807L,
  )
  let model = match
    select_infer_execution_limits(occurrence, Some(plan), defaults) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let items = Int32::min(model.max_items, model.ledger.attempts)
  let component = model.ledger
  let task = @environment.model_execution_task(contract)
  // Startup retains the mapping and its identity workspace while attempts
  // and proofs are prepared on the same Model component.
  guard @input.client_local_preparation_initial_limits(policy) is Some(physical) &&
    @model.durable_model_attempt_retained_bytes(
      task,
      model.max_request_bytes + model.max_response_bytes,
    )
    is Some(per_item_retained) &&
    @model.durable_model_attempt_proof_bounds(task, items)
    is Some((proof_retained, proof_execution)) &&
    @relation.checked_preparation_add_product(
      proof_retained,
      per_item_retained,
      items.to_int64(),
    )
    is Some(item_retained) &&
    @relation.checked_preparation_add_product(
      component.retained_bytes +
      infer_mapping_live_value_bytes(items, physical.retained_bytes),
      item_retained,
      1L,
    )
    is Some(retained) &&
    @relation.checked_preparation_add_product(
      component.execution_bytes + infer_identity_wire_bytes.to_int64(),
      proof_execution,
      1L,
    )
    is Some(execution) else {
    return Err(Model(@model.InvalidLimits))
  }
  let retained_bytes = Int64::min(physical.retained_bytes, retained)
  let execution_bytes = Int64::min(physical.execution_bytes, execution)
  Ok(
    infer_execution_limits(input_rows, {
      ..model,
      max_items: items,
      max_work: infer_input_work,
      ledger: { ..component, holdings: items, retained_bytes, execution_bytes, },
    }),
  )
}

///|
/// Bind that same prepared occurrence/Plan to the actual original Run later.
/// No bounds selection, Ledger/Scope, provider, current callback or resource
/// quote is repeated here. Current authority remains at its existing owner.
pub fn check_original_composed_preparation(
  compiled : @publication_host.ClientCompiledRun,
  definition : @publication.PublicationContract,
  occurrence : @publication_host.ClientInferOccurrence,
  plan : @publication_host.ClientInferPlanGraph,
) -> Result[Unit, Issue] {
  if !@publication_host.client_infer_occurrence_matches_compiled_run(
      occurrence, compiled,
    ) ||
    !@publication_host.client_infer_occurrence_matches_plan(occurrence, plan) {
    return Err(OriginalCapacity(@publication_host.ForeignInput))
  }
  match
    @publication_host.check_client_compiled_run_definition(compiled, definition) {
    Err(_) =>
      return Err(
        OriginalCapacity(@publication_host.Read(@publication_host.ForeignRun)),
      )
    Ok(_) => ()
  }
  Ok(())
}

///|
/// Account for the fixed bounds records and the synchronous projection
/// scratch. The three Local policy reads each construct a byte pair, a Ledger
/// limits record, and its result carrier. The attempt/codec measure covers
/// the scalar inventory records and result carriers, without allocating their
/// prospective writer, Map, evidence payload, Scope, or Run Ledger.
/// Include the proof bound pair and the checked byte sums' result carriers.
pub fn prepared_composed_bounds_construction() -> @relation.PreparationRepresentationUnits {
  {
    record_headers: 20L + 3L * 3L + 16L + 6L,
    reference_slots: 32L + 3L + 5L + 6L,
    scalar_words: 78L + 3L * 9L + 52L + 2L,
    owned_utf16_units: 0L,
    owned_wire_bytes: 0L,
  }
}
