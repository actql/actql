///|
/// Select the source at the original occurrence position. The retained
/// occurrence inventory belongs to this exact prepared program.
pub fn select_request_source_input_at(
  prepared : @publication_host.PreparedClientProgram,
  request : @publication_host.ClientRequestIdentity,
  occurrences : @publication_host.ClientDirectAcquisitionOccurrences,
  position : Int32,
  select_whole~ : ((String, String) -> Bool)? = None,
) -> @sourceviews.SourceAcquisitionRoute raise ClientRequestProgramPlanIssue {
  select_prepared_request_source_input_at(
    prepared,
    request,
    occurrences,
    position,
    select_whole,
    _ => (),
  )
}

///|
fn select_prepared_request_source_input_at(
  prepared : @publication_host.PreparedClientProgram,
  request : @publication_host.ClientRequestIdentity,
  occurrences : @publication_host.ClientDirectAcquisitionOccurrences,
  position : Int32,
  select_whole : ((String, String) -> Bool)?,
  before_selection : (Bool) -> Unit raise ClientRequestProgramPlanIssue,
) -> @sourceviews.SourceAcquisitionRoute raise ClientRequestProgramPlanIssue {
  guard @publication_host.client_direct_acquisition_occurrences_match_program(
      occurrences, prepared,
    ) &&
    @publication_host.client_direct_acquisition_occurrence_at(
      occurrences, position,
    )
    is Some((stage, source_index, _)) else {
    raise Preparation(ForeignOriginal)
  }
  let whole_model = if select_whole is Some(select) {
    guard @publication_host.client_direct_acquisition_occurrence_subject(
        occurrences, position,
      )
      is Some(subject) &&
      @planning.selected_source_evidence_facts(subject.source) is Some(facts) else {
      raise Preparation(ForeignOriginal)
    }
    select(facts.source_ref, facts.source_contract_cid)
  } else {
    false
  }
  before_selection(whole_model)
  match
    select_installed_source_input(
      prepared,
      request,
      stage,
      source_index,
      whole_model~,
    ) {
    Ok(route) => route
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
    query_if_unforced=false,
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
  select_whole : ((String, String) -> Bool)?,
  phase : ClientRequestPreparationPhase,
  query_if_unforced~ : Bool,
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
  let identity = @publication_host.prepared_client_identity(prepared)
  if identity.program_definition_cid !=
    @publication_host.client_request_program_cid(request) ||
    identity.parameter_values_cid !=
    @publication_host.client_request_parameters_cid(request) {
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
  let direct = match
    (if phase == ModelPlanReserved || phase is PortableModelMetadataIssued(_) {
      request_model_direct_occurrences_owned(owner, input)
    } else {
      installed_direct_occurrences_owned(Pure(prepared))
    }) {
    Err(issue) => raise Installed(issue)
    Ok(value) => value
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
  let sources : Array[Route] = []
  let mut query_backed = select_query
  let fund_selection = fn(whole_model) raise ClientRequestProgramPlanIssue {
    if query_if_unforced && !whole_model && !query_backed {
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
  for index in 0..<count {
    let route = select_prepared_request_source_input_at(
      prepared, request, direct, index, select_whole, fund_selection,
    )
    if retain(route) is Some(original) {
      sources.push(original)
    }
  }
  (direct, sources)
}
