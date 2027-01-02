///|
pub(all) struct ClientInstalledCapturePlanSources {
  queries : Array[ClientInstalledCaptureCapacity]
  whole : Array[ClientInstalledWholeSourceCapacity]
}

///|
/// The Request's checked acquisition inventory and its original Content owner.
/// Only a component that owns Direct acquisition is attached to Source quotes.
pub struct ClientInstalledSourceSelection {
  direct : @publication_host.ClientDirectAcquisitionOccurrences
  priv terminal : @publication_host.ClientSerializationPlanGraph?
  priv serialization : @publication_host.ClientSerializationPlanGraph?
}

///|
fn select_installed_capture_sources(
  prepared : @publication_host.PreparedClientProgram,
  terminal : @publication_host.ClientSerializationPlanGraph?,
  select : () -> Result[
    @publication_host.ClientDirectAcquisitionOccurrences,
    ClientInstalledManagedRunIssue,
  ],
) -> Result[ClientInstalledSourceSelection, ClientInstalledManagedRunIssue] {
  if terminal is Some(component) {
    guard @publication_host.client_serialization_plan_matches_program(
      component, prepared,
    ) else {
      return Err(ForeignOriginal)
    }
    if @publication_host.client_serialization_plan_direct_occurrences(
        component, prepared,
      )
      is Some(direct) {
      return Ok({ direct, terminal, serialization: terminal, })
    }
  }
  select().map(direct => { direct, terminal, serialization: None, })
}

///|
pub type ClientInstalledCapturePlanInvocation = (
  @publication_host.ClientQueryTimePreparation,
  @publication_host.ClientRequestIdentity,
  @publication_host.ClientCompiledRun,
  @publication.PublicationContract,
)

///|
/// The installed Source owners have already chosen and funded each input.
/// These constructors retain those originals without opening another Source
/// or falling back from a rejected Query to a whole input.
pub fn prepare_installed_capture_plan_for_sources(
  prepared : @publication_host.PreparedClientProgram,
  request : @publication_host.ClientRequestIdentity,
  sources : ClientInstalledCapturePlanSources,
  transport : Array[Int64],
  scratch : Array[Int64],
  contracts : ClientInstalledSequenceContracts,
  values : String,
  fragment : String?,
  ordered : String?,
  retained_output~ : Bool,
  provider_factory~ : (@execution.ExecutionCapacity) -> Array[
    @local.ManagedProvider,
  ],
  query_time~ : @publication_host.ClientQueryTimePreparation? = None,
  invocation~ : ClientInstalledCapturePlanInvocation? = None,
  compute_engine~ : @connector.CapabilityDescription? = None,
) -> Result[ClientInstalledManagedCapturePlan, ClientInstalledManagedRunIssue] {
  let selection = match
    select_installed_capture_sources(prepared, None, () => {
      installed_direct_occurrences_owned(Pure(prepared))
    }) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  prepare_installed_capture_plan_for_sources_owned(
    prepared,
    request,
    selection,
    sources,
    transport,
    scratch,
    contracts,
    values,
    fragment,
    ordered,
    retained_output,
    provider_factory,
    query_time,
    invocation,
    compute_engine,
    None,
  )
}

///|
fn prepare_installed_capture_plan_for_sources_owned(
  prepared : @publication_host.PreparedClientProgram,
  request : @publication_host.ClientRequestIdentity,
  selection : ClientInstalledSourceSelection,
  sources : ClientInstalledCapturePlanSources,
  transport : Array[Int64],
  scratch : Array[Int64],
  contracts : ClientInstalledSequenceContracts,
  values : String,
  fragment : String?,
  ordered : String?,
  retained_output : Bool,
  provider_factory : (@execution.ExecutionCapacity) -> Array[
    @local.ManagedProvider,
  ],
  query_time : @publication_host.ClientQueryTimePreparation?,
  invocation : ClientInstalledCapturePlanInvocation?,
  compute_engine : @connector.CapabilityDescription?,
  terminal : ClientInstalledContentProvider?,
) -> Result[ClientInstalledManagedCapturePlan, ClientInstalledManagedRunIssue] {
  if !sources.whole.is_empty() && query_time is Some(selected) {
    guard invocation is Some((original, original_request, compiled, definition)) &&
      physical_equal(original, selected) &&
      physical_equal(original_request, request) &&
      @publication_host.client_query_time_preparation_context_for_run(
        original, prepared, compiled, definition, request,
      )
      is Ok(_) else {
      return Err(ForeignOriginal)
    }
  }
  guard (match (selection.terminal, terminal) {
    (Some(expected), Some(original)) =>
      physical_equal(expected, original.output_bounds.component)
    (None, None) => true
    _ => false
  }) else {
    return Err(ForeignOriginal)
  }
  let direct = selection.direct
  let source_capacities = match
    installed_source_plan_capacities(
      sources.queries,
      sources.whole,
      Some(direct),
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  prepare_installed_managed_capture_plan_owned(
    prepared,
    request,
    sources.queries,
    transport,
    scratch,
    contracts,
    values,
    fragment,
    ordered,
    BuiltModels([]),
    source_capacities,
    direct_occurrences=Some(direct),
    source_serialization=selection.serialization,
    retained_output~,
    prepare_providers=_ => {
      Ok(installed_content_provider_factory(provider_factory, terminal))
    },
    content=match terminal {
      Some(original) => BoundPureContent(original.output_bounds)
      None => NoEffectContent
    },
    query_time~,
    whole_sources=sources.whole,
    compute_engine~,
  )
}
