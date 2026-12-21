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
pub(all) enum ClientCaptureSelectionIssue {
  Occurrences(@publication_host.ClientDirectAcquisitionOccurrenceIssue)
  Shape
  Route(ClientInstalledManagedRunIssue)
  Requirement(ClientLocalQueryIssue)
  Capacity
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
/// Select capacities from the original checked occurrence order. Providers
/// supply capacity for the chosen route and never choose a replacement input.
pub fn[Adapter, Capacity] select_client_capture_inputs(
  prepared : @publication_host.PreparedClientProgram,
  request : @publication_host.ClientRequestIdentity,
  query_time : @publication_host.ClientQueryTimePreparation?,
  contracts : ClientInstalledSequenceContracts,
  adapter_for : (String) -> Adapter,
  uses_native_query : (Adapter) -> Bool,
  read_query : (Adapter, @planning.QueryRequirement) -> Capacity?,
  read_whole : (Adapter, @sourceviews.SourceAcquisitionRoute) -> Capacity?,
) -> Result[Array[Capacity], ClientCaptureSelectionIssue] {
  let direct = match
    @publication_host.select_client_direct_acquisition_occurrences(
      prepared, 1000000,
    ) {
    Ok(value) => value
    Err(issue) => return Err(Occurrences(issue))
  }
  let count = @publication_host.client_direct_acquisition_occurrence_count(
    direct,
  )
  guard count > 0 &&
    count == @publication_host.prepared_client_acquisition_count(prepared) else {
    return Err(Shape)
  }
  let invocation = query_time.map(time => (time, request))
  let inputs : Array[Capacity] = []
  for slot in 0..<count {
    let (stage, input, _) = @publication_host.client_direct_acquisition_occurrence_at(
      direct, slot,
    ).unwrap()
    let route = match
      select_installed_source_input(prepared, request, stage, input) {
      Ok(value) => value
      Err(issue) => return Err(Route(issue))
    }
    guard selected_installed_source_input_ref(route) is Some(source_ref) else {
      return Err(Shape)
    }
    let adapter = adapter_for(source_ref)
    let selected = match route {
      @sourceviews.WholeInputRoute(_) => read_whole(adapter, route)
      @sourceviews.QueryRoute(_) => {
        let requirement = match
          prepare_capture_input_query_requirement(
            prepared,
            direct,
            slot,
            contracts,
            if uses_native_query(adapter) {
              Some(source_ref)
            } else {
              None
            },
            invocation,
          ) {
          Ok(value) => value
          Err(issue) => return Err(Requirement(issue))
        }
        read_query(adapter, requirement)
      }
    }
    guard selected is Some(value) else { return Err(Capacity) }
    inputs.push(value)
  }
  Ok(inputs)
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
