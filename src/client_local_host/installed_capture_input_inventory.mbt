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
pub fn selected_installed_source_input_ref(
  route : @sourceviews.SourceAcquisitionRoute,
) -> String? {
  let facts = match route {
    @sourceviews.QueryRoute(query) =>
      @planning.query_acquisition_source_evidence_facts(query)
    @sourceviews.WholeInputRoute(original) =>
      @planning.source_acquisition_evidence_facts(original)
  }
  facts.map(value => value.source_ref)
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
      (
        owner.phase == ProgramPlanReserved ||
        (
          owner.phase == ContentPlanReserved &&
          owner.program_compilation
          is Some(@publication_host.Tasks(compilation)) &&
          compilation.serialization is Some(_)
        )
      ) &&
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

///|
pub(all) enum ClientInstalledProviderCapture {
  Query(ClientInstalledCaptureCapacity)
  Whole(ClientInstalledWholeSourceCapacity)
}

///|
pub(all) struct ClientInstalledProviderCaptureQuote {
  capture : ClientInstalledProviderCapture
  transfer_bytes : Int64
  execution_bytes : Int64
}

///|
/// Assemble the selected provider quotes in checked occurrence order. The
/// captured Plan must use one acquisition form throughout its input prefix.
pub fn assemble_installed_capture_inventory(
  count : Int32,
  quote : (Int32) -> ClientInstalledProviderCaptureQuote?,
) -> Result[ClientInstalledCaptureInventory, ClientInstalledManagedRunIssue] {
  guard count > 0 && quote(0) is Some(first) else { return Err(Unsupported) }
  let sources : ClientInstalledCapturePlanSources = match first.capture {
    Query(value) => CaptureQueries([value])
    Whole(value) => CaptureWholeInputs([value])
  }
  let transfer = [first.transfer_bytes]
  let execution = [first.execution_bytes]
  for index in 1..<count {
    guard quote(index) is Some(value) else { return Err(Unsupported) }
    match (sources, value.capture) {
      (CaptureQueries(items), Query(capacity)) => items.push(capacity)
      (CaptureWholeInputs(items), Whole(capacity)) => items.push(capacity)
      _ => return Err(Unsupported)
    }
    transfer.push(value.transfer_bytes)
    execution.push(value.execution_bytes)
  }
  Ok((sources, transfer, execution))
}
