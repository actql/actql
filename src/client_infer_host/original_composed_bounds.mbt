///|
// The same ordinary selection used by execution. These are finite bounds DATA,
// not numerical physical coefficients, an operational issuer or a byte loan.
fn select_infer_execution_limits(
  occurrence : @publication_host.ClientInferOccurrence,
  plan : @publication_host.ClientInferPlanGraph?,
  limits : Limits,
  source : Source,
) -> Result[Limits, Issue] {
  let (ceiling, request_ceiling) = match
    @publication_host.client_infer_occurrence_host_ceilings(occurrence) {
    Ok(value) => value
    Err(issue) => return Err(Capacity(issue))
  }
  if limits.model.max_items < 0 || limits.model.max_request_bytes < 0L {
    return Err(Model(@model.InvalidLimits))
  }
  let limits = {
    ..limits,
    model: {
      ..limits.model,
      max_items: Int64::min(ceiling, limits.model.max_items.to_int64()).to_int(),
      max_request_bytes: Int64::min(
        request_ceiling,
        limits.model.max_request_bytes,
      ),
    },
  }
  Ok(
    if source is Physical(_) && plan is Some(graph) {
      {
        ..limits,
        model: {
          ..limits.model,
          ledger: original_model_ledger_limits(graph, limits.model),
        },
      }
    } else {
      limits
    },
  )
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
  let (host_items, request_bytes) = match
    @publication_host.client_infer_occurrence_host_ceilings(occurrence) {
    Ok(ceiling) => ceiling
    Err(issue) => return Err(Capacity(issue))
  }
  let policy = @input.client_local_resource_policy()
  guard @input.client_local_materialized_row_ceiling(policy) is Some(input_rows) else {
    return Err(Model(@model.InvalidLimits))
  }
  let contract = @publication_host.client_infer_plan_graph_execution_contract(
    plan,
  )
  let attempts = Int64::min(
    2147483647L,
    @environment.model_execution_ceiling(contract, TotalAttempts),
  ).to_int()
  let items = Int64::min(
    Int64::min(host_items, input_rows.to_int64()),
    Int64::min(
      @publication_host.client_infer_plan_graph_item_maximum(plan),
      attempts.to_int64(),
    ),
  ).to_int()
  let request_bytes = Int64::min(request_bytes, standard_model_request_bytes)
  let limits = infer_execution_limits(
    input_rows,
    items,
    attempts,
    request_bytes,
    @environment.model_execution_ceiling(contract, TotalWireBytes),
  )
  let component = limits.model.ledger
  let task = @environment.model_execution_task(contract)
  guard @input.client_local_preparation_initial_limits(policy) is Some(physical) &&
    @model.durable_model_attempt_retained_bytes(
      task,
      request_bytes + limits.model.max_response_bytes,
    )
    is Some(per_item_retained) &&
    @model.durable_model_attempt_proof_retained_bytes(task)
    is Some(per_item_proof) else {
    return Err(Model(@model.InvalidLimits))
  }
  let retained_bytes = Int64::min(
    physical.retained_bytes,
    component.retained_bytes +
    items.to_int64() * (per_item_retained + per_item_proof),
  )
  Ok({
    ..limits,
    model: {
      ..limits.model,
      max_work: limits.input.max_work,
      ledger: { ..component, retained_bytes, },
    },
  })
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
pub fn prepared_composed_bounds_construction() -> @relation.PreparationRepresentationUnits {
  {
    record_headers: 20L + 3L * 3L + 16L,
    reference_slots: 32L + 3L + 5L,
    scalar_words: 78L + 3L * 9L + 52L,
    owned_utf16_units: 0L,
    owned_wire_bytes: 0L,
  }
}
