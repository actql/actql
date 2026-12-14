///|
#external
pub type ClientNodeCaptureInput

///|
#external
pub type ClientNodeCaptureAdapter

///|
#external
pub type ClientNodeCaptureGeneration

///|
#external
pub type ClientNodeCaptureObservation

///|
extern "js" fn ClientNodeCaptureObservation::registered(
  self : Self,
) -> ClientNodeCaptureGeneration = "(value) => value.registered"

///|
extern "js" fn ClientNodeCaptureObservation::profile(
  self : Self,
) -> ClientNodeCaptureGeneration = "(value) => value.profile"

///|
extern "js" fn ClientNodeCaptureObservation::runtime(
  self : Self,
) -> ClientNodeCaptureGeneration = "(value) => value.runtime"

///|
extern "js" fn ClientNodeCaptureObservation::closed(self : Self) -> Bool = "(value) => value.closed"

///|
extern "js" fn ClientNodeCaptureObservation::failed(self : Self) -> Bool = "(value) => value.failed"

///|
extern "js" fn capture_input_capacity_valid(
  value : ClientNodeCaptureInput,
) -> Bool =
  #|value => value?.capacity !== undefined &&
  #|  typeof value.transferBytes === 'bigint' &&
  #|  typeof value.executionBytes === 'bigint'

///|
extern "js" fn ClientNodeCaptureInput::transfer_bytes(self : Self) -> Int64 = "(value) => value.transferBytes"

///|
extern "js" fn ClientNodeCaptureInput::execution_bytes(self : Self) -> Int64 = "(value) => value.executionBytes"

///|
extern "js" fn capture_input_whole(value : ClientNodeCaptureInput) -> Bool =
  #|value => value.wholeInput === true

///|
extern "js" fn capture_input_view(
  kind : String,
  value : ClientNodeCaptureInput,
) -> ClientNodeCaptureInput =
  #|(kind, value) => Object.freeze({
  #|  kind, capacity: value.capacity, transferBytes: value.transferBytes, executionBytes: value.executionBytes
  #|})

///|
extern "js" fn freeze_capture_input_views(
  inputs : FixedArray[ClientNodeCaptureInput],
) -> FixedArray[ClientNodeCaptureInput] = "Object.freeze"

///|
extern "js" fn raise_capture_input_failure(code : String) -> Unit =
  #|code => { throw Object.assign(new Error(code), {code}); }

///|
extern "js" fn raise_capture_occurrence_issue(
  cause : @publication_host.ClientDirectAcquisitionOccurrenceIssue,
) -> Unit =
  #|cause => { throw Object.assign(new Error('MoonBitHostFailure', {cause}), {code: 'MoonBitHostFailure'}); }

///|
extern "js" fn raise_capture_route_issue(
  cause : @client_local_host.ClientInstalledManagedRunIssue,
) -> Unit =
  #|cause => { throw Object.assign(new Error('MoonBitHostFailure', {cause}), {code: 'MoonBitHostFailure'}); }

///|
extern "js" fn raise_capture_requirement_issue(
  cause : @client_local_host.ClientLocalQueryIssue,
) -> Unit =
  #|cause => { throw Object.assign(new Error('MoonBitHostFailure', {cause}), {code: 'MoonBitHostFailure'}); }

///|
#export_name("clientProgramCaptureInputInventory")
pub fn client_program_capture_input_inventory() -> @client_local_host.ClientCaptureInputInventory[
  FixedArray[ClientNodeCaptureInput],
] {
  @client_local_host.client_capture_input_inventory()
}

///|
#export_name("clientProgramReturnCaptureInputInventory")
pub fn client_program_return_capture_input_inventory(
  owner : @client_local_host.ClientCaptureInputInventory[
    FixedArray[ClientNodeCaptureInput],
  ],
) -> Unit {
  if !@client_local_host.return_client_capture_inputs(owner) {
    raise_capture_input_failure("InstalledSourcePreparationCleanupPending")
  }
}

///|
#export_name("clientProgramReadCaptureInputInventory")
pub fn client_program_read_capture_input_inventory(
  owner : @client_local_host.ClientCaptureInputInventory[
    FixedArray[ClientNodeCaptureInput],
  ],
  prepared : @publication_host.PreparedClientProgram,
  request : @publication_host.ClientRequestIdentity,
  query_time : @publication_host.ClientQueryTimePreparation?,
  read_contracts : () -> @client_local_host.ClientInstalledSequenceContracts,
  run : ClientNodeCaptureGeneration,
  profile : ClientNodeCaptureGeneration,
  runtime : ClientNodeCaptureGeneration,
  observe : () -> ClientNodeCaptureObservation,
  adapter_for : (String) -> ClientNodeCaptureAdapter,
  uses_native_query : (ClientNodeCaptureAdapter) -> Bool,
  read_query : (ClientNodeCaptureAdapter, @planning.QueryRequirement) -> ClientNodeCaptureInput,
  read_whole : (
    ClientNodeCaptureAdapter,
    @acquisition.SourceAcquisitionRoute,
    @client_local_host.ClientInstalledSequenceContracts,
  ) -> ClientNodeCaptureInput,
) -> FixedArray[ClientNodeCaptureInput] {
  let result = @client_local_host.collect_client_capture_inputs(
    owner,
    () => {
      let observed = observe()
      physical_equal(run, observed.registered()) &&
      physical_equal(profile, observed.profile()) &&
      physical_equal(runtime, observed.runtime()) &&
      !observed.closed() &&
      !observed.failed()
    },
    () => {
      let contracts = read_contracts()
      let direct = match
        @publication_host.select_client_direct_acquisition_occurrences(
          prepared, 1000000,
        ) {
        Ok(value) => value
        Err(issue) => {
          raise_capture_occurrence_issue(issue)
          return Err(())
        }
      }
      let count = @publication_host.client_direct_acquisition_occurrence_count(
        direct,
      )
      guard count > 0 &&
        count == @publication_host.prepared_client_acquisition_count(prepared) else {
        raise_capture_input_failure("InstalledSourcePreparationMismatch")
        return Err(())
      }
      let invocation = query_time.map(time => (time, request))
      let inputs : Array[ClientNodeCaptureInput] = []
      for slot in 0..<count {
        let (stage, input, _) = @publication_host.client_direct_acquisition_occurrence_at(
          direct, slot,
        ).unwrap()
        let route = match
          @client_local_host.select_installed_source_input(
            prepared, request, stage, input,
          ) {
          Ok(route) => route
          Err(issue) => {
            raise_capture_route_issue(issue)
            return Err(())
          }
        }
        guard client_program_selected_source_input_ref(route)
          is Some(source_ref) else {
          raise_capture_input_failure("InstalledSourcePreparationMismatch")
          return Err(())
        }
        let adapter = adapter_for(source_ref)
        // Physical JavaScript ports return the object directly, using
        // undefined for a refused capacity.
        let (kind, value) = match route {
          @acquisition.WholeInputRoute(_) =>
            ("whole-input", read_whole(adapter, route, contracts))
          @acquisition.QueryRoute(_) => {
            let requirement = match
              @client_local_host.prepare_capture_input_query_requirement(
                prepared,
                stage,
                input,
                contracts,
                if uses_native_query(adapter) {
                  Some(source_ref)
                } else {
                  None
                },
                invocation,
              ) {
              Ok(value) => value
              Err(issue) => {
                raise_capture_requirement_issue(issue)
                return Err(())
              }
            }
            ("query", read_query(adapter, requirement))
          }
        }
        guard capture_input_capacity_valid(value) &&
          value.transfer_bytes() >= 0L &&
          value.execution_bytes() >= 0L &&
          (kind != "whole-input" || capture_input_whole(value)) else {
          raise_capture_input_failure("InstalledSourceCapacityUnavailable")
          return Err(())
        }
        inputs.push(capture_input_view(kind, value))
      }
      Ok(freeze_capture_input_views(FixedArray::from_array(inputs)))
    },
  )
  match result {
    Ok(inputs) => inputs
    Err(_) => {
      raise_capture_input_failure("ForeignInstalledComputeRun")
      []
    }
  }
}
