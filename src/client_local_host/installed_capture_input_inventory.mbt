///|
priv enum ClientCaptureInputState[T] {
  Waiting
  Collecting
  Complete(T)
  Returned
}

///|
/// Temporary constructor inventory on the caller's existing reservation.
/// Entries are immutable Source admission data. Physical reads and cleanup
/// stay on their original Request and provider.
struct ClientCaptureInputInventory[T] {
  mut state : ClientCaptureInputState[T]
}

///|
pub(all) enum ClientCaptureInputIssue[E] {
  CaptureInputUnavailable
  CaptureInputChanged
  CaptureInputRead(E)
}

///|
pub fn[T] client_capture_input_inventory() -> ClientCaptureInputInventory[T] {
  { state: Waiting, }
}

///|
/// Reuse the exact completed inventory while the caller's generation is
/// current. An interrupted collection publishes no partial inventory.
pub fn[T, E] collect_client_capture_inputs(
  owner : ClientCaptureInputInventory[T],
  current : () -> Bool,
  collect : () -> Result[T, E],
) -> Result[T, ClientCaptureInputIssue[E]] {
  guard current() else { return Err(CaptureInputChanged) }
  match owner.state {
    Complete(inputs) => Ok(inputs)
    Collecting | Returned => Err(CaptureInputUnavailable)
    Waiting => {
      owner.state = Collecting
      preparation_module_call(
        () => {
          let inputs = match collect() {
            Err(issue) => return Err(CaptureInputRead(issue))
            Ok(inputs) => inputs
          }
          guard current() else { return Err(CaptureInputChanged) }
          owner.state = Complete(inputs)
          Ok(inputs)
        },
        () => if owner.state is Collecting { owner.state = Waiting },
      )
    }
  }
}

///|
/// Drop the constructor's alias after handoff or retirement. The completed
/// Plan owns any Source data it retained. A retired inventory cannot reopen.
pub fn[T] return_client_capture_inputs(
  owner : ClientCaptureInputInventory[T],
) -> Bool {
  if owner.state is Collecting {
    return false
  }
  owner.state = Returned
  true
}

///|
/// Use the already admitted contract bodies and original invocation.
pub fn prepare_capture_input_query_requirement(
  prepared : @publication_host.PreparedClientProgram,
  occurrences : @publication_host.ClientDirectAcquisitionOccurrences,
  slot : Int32,
  contracts : ClientInstalledSequenceContracts,
  source_ref : String?,
  invocation : (
    @publication_host.ClientQueryTimePreparation,
    @publication_host.ClientRequestIdentity,
  )?,
) -> Result[@planning.QueryRequirement, ClientLocalQueryIssue] {
  let original = contracts.original
  prepare_local_query_occurrence_requirement(
    prepared,
    occurrences,
    slot,
    contracts,
    original.values_body,
    original.fragment_body,
    original.ordered_body,
    duckdb_source_ref=source_ref,
    invocation~,
  )
}

///|
/// Native File construction stays inside the already reserved Request
/// scope. Both sides of the construction must still name that same input.
pub fn[I, T, E] collect_request_native_capture_inputs(
  owner : ClientRequestPreparation[I],
  input : I,
  prepared : @publication_host.PreparedClientProgram,
  collect : () -> Result[T, E],
) -> Result[T, ClientCaptureInputIssue[E]] {
  let inventory = client_capture_input_inventory()
  let result = collect_client_capture_inputs(
    inventory,
    () => {
      owner.phase == ProgramPlanReserved &&
      owner.input is Some(original) &&
      physical_equal(original, input) &&
      owner.compiled_program is Some(program) &&
      physical_equal(program, prepared)
    },
    collect,
  )
  ignore(return_client_capture_inputs(inventory))
  result
}
