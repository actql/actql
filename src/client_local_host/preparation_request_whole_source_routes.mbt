///|
/// A complete acquisition must be selected before Query lowering. A missing
/// checked occurrence is never a request for a complete acquisition.
#derive(Eq)
pub(all) enum ModelSourceRequirement {
  CheckedRoute
  CompleteInput
}

///|
/// Select the source at the original occurrence position. The retained
/// occurrence inventory belongs to this exact prepared program.
fn select_request_source_input_at(
  prepared : @publication_host.PreparedClientProgram,
  occurrences : @publication_host.ClientDirectAcquisitionOccurrences,
  position : Int32,
  demand : ModelSourceRequirement,
  requirement_for : ((
    @checked.SourceExecutionSubject,
    @planning.QuerySourceEvidenceFacts,
  ) -> ModelSourceRequirement?)?,
  before_selection : (ModelSourceRequirement) -> Unit raise ClientRequestProgramPlanIssue,
) -> @sourceviews.SourceAcquisitionRoute raise ClientRequestProgramPlanIssue {
  guard @publication_host.client_direct_acquisition_occurrences_match_program(
      occurrences, prepared,
    ) &&
    @publication_host.client_direct_acquisition_occurrence_at(
      occurrences, position,
    )
    is Some((stage, source_index, _)) &&
    @publication_host.client_direct_acquisition_binding_at(
      occurrences, position,
    )
    is Some(binding) else {
    raise Preparation(ForeignOriginal)
  }
  let requirement = if requirement_for is Some(select) {
    guard @publication_host.client_direct_acquisition_occurrence_subject(
        occurrences, position,
      )
      is Some(subject) &&
      @planning.selected_source_evidence_facts(subject.source) is Some(facts) &&
      select(subject, facts) is Some(requirement) else {
      raise Preparation(ForeignOriginal)
    }
    requirement
  } else {
    demand
  }
  before_selection(requirement)
  // The Direct inventory has already selected its checked Query or supply
  // port. Materialize that choice, unless the same receiver requires the
  // raw Source. A failed Query constructor cannot replace the choice.
  let graph = @publication_host.prepared_client_graph(prepared)
  let complete = installed_source_complete_input_required(
    prepared, stage, source_index, requirement,
  )
  let missing = SourceAcquisition(@publication_host.MissingRequests)
  let route = match (complete, binding) {
    (Some(reason), _) =>
      installed_complete_source_input(
        graph, stage, source_index, 1000000, reason,
      )
    (None, @publication_host.SupplyPort(_, _)) =>
      installed_complete_source_input(
        graph, stage, source_index, 1000000, missing,
      )
    (None, @publication_host.CaptureTask(_)) => {
      guard @context.program_identity_stage_requests(
          @checked.source_identity(@strategy.graph_program(graph)),
          stage,
        )
        is Some(requests) else {
        raise Installed(missing)
      }
      @sourceviews.derive_query_acquisition_shape(
        requests, source_index, 1000000,
      )
      .map(value => @sourceviews.QueryRoute(value))
      .map_err(issue => SourceRoute(@sourceviews.QueryShape(issue)))
    }
  }
  match route {
    Ok(value) => value
    Err(issue) => raise Installed(issue)
  }
}

///|
fn[I] reserve_request_whole_source_routes(
  owner : ClientRequestPreparation[I],
  input : I,
  request : @publication_host.ClientRequestIdentity,
  select_query~ : Bool = false,
  phase~ : ClientRequestPreparationPhase = ProgramPlanReserved,
) -> (
  @publication_host.ClientDirectAcquisitionOccurrences,
  Array[@sourceviews.SourceAcquisition],
) raise ClientRequestProgramPlanIssue {
  reserve_request_source_routes(
    owner,
    input,
    request,
    select_query,
    None,
    phase,
    retain=route => {
      match route {
        @sourceviews.WholeInputRoute(source) => Some(source)
        @sourceviews.QueryRoute(_) if select_query => None
        _ => raise Installed(Unsupported)
      }
    },
  )
}

///|
// Internal first frontier of the Whole-domain entry. It leaves Selecting on
// success so the enclosing entry MUST still reserve the observed RowInput and
// evidence-member constructor before returning to its Host caller. No capacity
// or physical start token is returned by this Source-original selection.
fn[I, Route] reserve_request_source_routes(
  owner : ClientRequestPreparation[I],
  input : I,
  request : @publication_host.ClientRequestIdentity,
  select_query : Bool,
  requirement_for : ((
    @checked.SourceExecutionSubject,
    @planning.QuerySourceEvidenceFacts,
  ) -> ModelSourceRequirement?)?,
  phase : ClientRequestPreparationPhase,
  retain~ : (@sourceviews.SourceAcquisitionRoute) -> Route? raise ClientRequestProgramPlanIssue,
) -> (@publication_host.ClientDirectAcquisitionOccurrences, Array[Route]) raise ClientRequestProgramPlanIssue {
  guard owner.phase == phase &&
    owner.input is Some(original) &&
    physical_equal(original, input) &&
    owner.program_capacity is Some(_) &&
    owner.compiled_program is Some(prepared) &&
    owner.program_domain_quote is None &&
    !owner.program_body_attempted else {
    raise Preparation(WrongPhase)
  }
  guard installed_source_request_matches(prepared, request) else {
    raise Preparation(ForeignOriginal)
  }
  let graph = @publication_host.prepared_client_graph(prepared)
  // Complete-input occurrences need not form a captured prefix or own
  // distinct compute tasks. The existing selector visits every checked Source
  // execution, so that original scalar count also bounds its output inventory.
  let bound = @checked.source_execution_count(@strategy.graph_program(graph))
  guard bound > 0 &&
    installed_direct_occurrences_layout(@strategy.graph_captured_prefix(graph))
    is Some((old_retained, old_execution)) &&
    installed_direct_occurrences_layout(bound)
    is Some((new_retained, new_execution)) &&
    request_whole_source_observer_bytes() is Some(observer) else {
    raise Preparation(Policy)
  }
  // Extend the SAME already-funded selector slot, rather than charge a second
  // selector or credit any completed scratch/GC/child return as free capacity.
  let selector = Int64::max(
    Int64::max(0L, new_retained - old_retained),
    Int64::max(0L, new_execution - old_execution),
  )
  guard @execution.checked_preparation_add_product(selector, observer, 1L)
    is Some(additional) else {
    raise Preparation(Policy)
  }
  owner.phase = Selecting
  reserve_request_domain_graph_construction(owner, input, prepared, additional)
  let (direct, demand) = match phase {
    ContentPlanReserved => {
      let component = match owner.program_domain_compilation_inputs {
        Some(RequestSerializationGraph(_, _, _, component))
        | Some(RequestSerializationCompilation(_, _, _, component)) => component
        _ => raise Preparation(ForeignOriginal)
      }
      guard @publication_host.client_serialization_plan_direct_occurrences(
          component, prepared,
        )
        is Some(direct) else {
        raise Installed(ForeignOriginal)
      }
      (
        direct,
        installed_serialization_source_requirement(prepared, component, direct),
      )
    }
    _ => {
      let selected = if phase == ModelPlanReserved {
        request_model_direct_occurrences_owned(owner, input)
      } else {
        installed_direct_occurrences_owned(Pure(prepared))
      }
      match selected {
        Err(issue) => raise Installed(issue)
        Ok(value) => (value, CheckedRoute)
      }
    }
  }
  let count = @publication_host.client_direct_acquisition_occurrence_count(
    direct,
  )
  guard count > 0 &&
    count <= bound &&
    request_whole_source_route_scan_count(prepared, direct) is Some(scans) &&
    request_whole_source_route_frontier_bytes(count, scans, select_query~)
    is Some(bytes) else {
    raise Preparation(Policy)
  }
  reserve_request_domain_graph_construction(owner, input, prepared, bytes)
  let mut query_backed = select_query
  let fund_selection = fn(requirement) raise ClientRequestProgramPlanIssue {
    if requirement_for is Some(_) &&
      requirement is CheckedRoute &&
      !query_backed {
      guard request_whole_source_route_frontier_bytes(
          count,
          scans,
          select_query=true,
        )
        is Some(with_query) &&
        with_query >= bytes else {
        raise Preparation(Policy)
      }
      reserve_request_domain_graph_construction(
        owner,
        input,
        prepared,
        with_query - bytes,
      )
      query_backed = true
    }
  }
  let sources = collect_request_source_routes(
    prepared, direct, demand, requirement_for, fund_selection, retain,
  )
  (direct, sources)
}

///|
/// Visit checked occurrences in their original order, including uncaptured
/// supply ports. The owner funds construction before each checked selection.
fn[Route] collect_request_source_routes(
  prepared : @publication_host.PreparedClientProgram,
  direct : @publication_host.ClientDirectAcquisitionOccurrences,
  demand : ModelSourceRequirement,
  requirement_for : ((
    @checked.SourceExecutionSubject,
    @planning.QuerySourceEvidenceFacts,
  ) -> ModelSourceRequirement?)?,
  before_selection : (ModelSourceRequirement) -> Unit raise ClientRequestProgramPlanIssue,
  retain : (@sourceviews.SourceAcquisitionRoute) -> Route? raise ClientRequestProgramPlanIssue,
) -> Array[Route] raise ClientRequestProgramPlanIssue {
  let count = @publication_host.client_direct_acquisition_occurrence_count(
    direct,
  )
  let sources = []
  for index in 0..<count {
    let route = select_request_source_input_at(
      prepared, direct, index, demand, requirement_for, before_selection,
    )
    if retain(route) is Some(original) {
      sources.push(original)
    }
  }
  sources
}

///|
fn model_source_query_count(
  routes : Array[@sourceviews.SourceAcquisitionRoute],
) -> Int32 {
  routes.iter().filter(route => route is @sourceviews.QueryRoute(_)).count()
}
