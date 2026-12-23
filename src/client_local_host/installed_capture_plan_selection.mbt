///|
pub(all) enum ClientInstalledCapturePlanSources {
  CaptureQueries(Array[ClientInstalledCaptureCapacity])
  CaptureWholeInputs(Array[ClientInstalledWholeSourceCapacity])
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
  runtime_admission~ : Bool = false,
  meter_materialized_data~ : Bool = false,
) -> Result[ClientInstalledManagedCapturePlan, ClientInstalledManagedRunIssue] {
  match sources {
    CaptureQueries(capacities) =>
      prepare_installed_managed_capture_plan(
        prepared,
        request,
        capacities,
        transport,
        scratch,
        contracts,
        values,
        fragment,
        ordered,
        retained_output~,
        provider_factory~,
        query_time~,
        runtime_admission~,
        meter_materialized_data~,
      )
    CaptureWholeInputs(capacities) =>
      match query_time {
        None =>
          prepare_installed_managed_whole_sources_plan(
            prepared,
            request,
            capacities,
            transport,
            scratch,
            contracts,
            values,
            fragment,
            ordered,
            retained_output~,
            provider_factory~,
            runtime_admission~,
            meter_materialized_data~,
          )
        Some(_) =>
          prepare_installed_managed_whole_sources_plan_at_query_time(
            prepared,
            request,
            capacities,
            transport,
            scratch,
            contracts,
            values,
            fragment,
            ordered,
            invocation,
            retained_output~,
            provider_factory~,
            runtime_admission~,
            meter_materialized_data~,
          )
      }
  }
}
