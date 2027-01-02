///|
/// Bind the real fixture inventory before admitting any receipt. A test may
/// only have received a subset of the planned reads at this point.
fn test_bound_source_receivers(
  direct : ClientDirectAcquisitionOccurrences,
  received : (Int32) -> @acquisition.SourceAcquisitionRoute?,
) -> @strategy_view.BoundSourceDecisions raise {
  let owner = match direct.program {
    DirectPure(prepared) => prepared
    DirectEffect(prepared) => client_effect_program_view(prepared)
  }
  let graph = owner.graph
  let reads : Array[@strategy_view.PlannedSourceRead] = []
  let sequence = run_materials_limits().sequence
  for index, _ in direct.checks {
    let (stage, input, task) = client_direct_acquisition_occurrence_at(
      direct, index,
    ).unwrap()
    let route = match received(index) {
      Some(original) => original
      None =>
        match direct.bindings[index] {
          CaptureTask(_) =>
            @acquisition.QueryRoute(
              prepare_client_query_acquisition(owner, stage, input).unwrap(),
            )
          SupplyPort(_, _) =>
            @acquisition.WholeInputRoute(
              prepare_client_source_acquisition(owner, stage, input).unwrap(),
            )
        }
    }
    let assessment = @planning.assess_checked_source_pushdown(
      route,
      @strategy.graph_task_owner(graph, task).unwrap(),
      None,
      {
        work: 1000000,
        bindings: 100,
        name_bytes: 20000,
        expression: sequence.expressions,
      },
    ).unwrap()
    reads.push(
      match route {
        @acquisition.QueryRoute(query) =>
          @strategy_view.QueryRead(query, assessment, UnspecifiedQueryPlacement)
        @acquisition.WholeInputRoute(whole) =>
          @strategy_view.OriginalRead(whole, assessment)
      },
    )
  }
  guard plan_client_source_decisions(direct, reads[:], 1000000) is Ok(plan) &&
    plan.bind() is Ok(graph) &&
    graph.bound_source_decisions() is Ok(decisions) else {
    fail("fixture Source decisions must bind to the checked original")
  }
  decisions
}

///|
fn test_admit_client_infer_composed_sources(
  occurrence : ClientInferOccurrence,
  captures : Array[@query.CapturedInputSource],
  identities : Array[@query.CapturedSourceRelationIdentity],
  requirements : Array[@planning.QueryRequirement],
  logicals : Array[@publication.RunEvidenceValue],
  evidence : Array[@publication.RunEvidenceValue],
  authority_scope_cid : String,
  started_at : String,
  completed_at : String,
  keyed~ : ClientKeyedLookupObservation? = None,
) -> Result[ClientInferComposedSources, ClientInferCallScopeIssue] {
  let direct = match
    select_client_direct_acquisition_occurrences(occurrence.owner, 1000000) {
    Ok(value) => value
    Err(_) => return Err(ForeignInput)
  }
  let decisions = test_bound_source_receivers(direct, slot => {
    requirements
    .get(slot)
    .map(requirement => {
      ClientInferSourceOriginal::Query(requirement).retained_route()
    })
  }) catch {
    _ => return Err(ForeignInput)
  }
  admit_client_infer_composed_sources(
    occurrence,
    decisions,
    captures,
    identities,
    requirements,
    logicals,
    evidence,
    authority_scope_cid,
    started_at,
    completed_at,
    keyed~,
  )
}

///|
fn test_admit_client_infer_composed_whole_sources(
  occurrence : ClientInferOccurrence,
  captures : Array[@query.CapturedInputSource],
  identities : Array[@query.CapturedSourceRelationIdentity],
  originals : Array[@acquisition.SourceAcquisition],
  logicals : Array[@publication.RunEvidenceValue],
  evidence : Array[@publication.RunEvidenceValue],
  authority_scope_cid : String,
  started_at : String,
  completed_at : String,
  keyed~ : ClientKeyedLookupObservation? = None,
) -> Result[ClientInferComposedSources, ClientInferCallScopeIssue] {
  let direct = match
    select_client_direct_acquisition_occurrences(occurrence.owner, 1000000) {
    Ok(value) => value
    Err(_) => return Err(ForeignInput)
  }
  let decisions = test_bound_source_receivers(direct, slot => {
    originals.get(slot).map(whole => @acquisition.WholeInputRoute(whole))
  }) catch {
    _ => return Err(ForeignInput)
  }
  admit_client_infer_composed_whole_sources(
    occurrence,
    decisions,
    captures,
    identities,
    originals,
    logicals,
    evidence,
    authority_scope_cid,
    started_at,
    completed_at,
    keyed~,
  )
}

///|
fn test_admit_client_infer_composed_sources_owned(
  occurrence : ClientInferOccurrence,
  captures : Array[@query.CapturedInputSource],
  identities : Array[@query.CapturedSourceRelationIdentity],
  originals : Array[ClientInferSourceOriginal],
  logicals : Array[@publication.RunEvidenceValue],
  evidence : Array[@publication.RunEvidenceValue],
  authority_scope_cid : String,
  started_at : String,
  completed_at : String,
  keyed~ : ClientKeyedLookupObservation? = None,
) -> Result[ClientInferComposedSources, ClientInferCallScopeIssue] {
  let direct = match
    select_client_direct_acquisition_occurrences(occurrence.owner, 1000000) {
    Ok(value) => value
    Err(_) => return Err(ForeignInput)
  }
  let decisions = test_bound_source_receivers(direct, slot => {
    originals.get(slot).map(original => original.retained_route())
  }) catch {
    _ => return Err(ForeignInput)
  }
  admit_client_infer_composed_sources_owned(
    occurrence,
    decisions,
    captures,
    identities,
    originals,
    logicals,
    evidence,
    authority_scope_cid,
    started_at,
    completed_at,
    keyed~,
  )
}

///|
fn test_admit_client_infer_source_receipts(
  occurrence : ClientInferOccurrence,
  receipts : Map[Int32, ClientInferSourceReceipt],
  authority_scope_cid : String,
  started_at : String,
  completed_at : String,
  keyed~ : ClientKeyedLookupObservation? = None,
) -> Result[ClientInferComposedSources, ClientInferCallScopeIssue] {
  let direct = match
    select_client_direct_acquisition_occurrences(occurrence.owner, 1000000) {
    Ok(value) => value
    Err(_) => return Err(ForeignInput)
  }
  let decisions = test_bound_source_receivers(direct, slot => {
    receipts.get(slot).map(receipt => receipt.original.retained_route())
  }) catch {
    _ => return Err(ForeignInput)
  }
  admit_client_infer_source_receipts(
    occurrence,
    decisions,
    receipts,
    authority_scope_cid,
    started_at,
    completed_at,
    keyed~,
  )
}
