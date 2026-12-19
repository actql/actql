///|
/// Shape only. Effect callers must also retain their bound Effect Run owner;
/// this projection neither admits a dispatch nor authorizes an Effect write.
fn resident_linear_computation_graph(graph : @strategy.CheckedDAG) -> Bool {
  @strategy.graph_result_count(graph) == 1 &&
  @strategy.graph_result_task(graph, 0) ==
  Some(@strategy.graph_task_count(graph) - 1) &&
  resident_linear_task_graph(graph)
}

///|
/// The physical in-process owner supports the same sequence of tasks
/// independently of which checked occurrences are selected for publication.
fn resident_linear_task_graph(graph : @strategy.CheckedDAG) -> Bool {
  let count = @strategy.graph_task_count(graph)
  if count < 1 ||
    @strategy.graph_task_target(graph, 0) is Some(_) ||
    @strategy.graph_data_count(graph) != count - 1 {
    return false
  }
  let incoming = Array::make(count, false)
  for index in 0..<@strategy.graph_data_count(graph) {
    guard @strategy.graph_data_at(graph, index) is Some(edge) else {
      return false
    }
    let consumer = @strategy.data_edge_consumer(edge)
    if consumer < 1 ||
      consumer >= count ||
      incoming[consumer] ||
      @strategy.data_edge_producer(edge) != consumer - 1 ||
      @strategy.data_edge_input(edge) != 0 {
      return false
    }
    incoming[consumer] = true
  }
  for task in 1..<count {
    if !incoming[task] ||
      @strategy.graph_task_input_count(graph, task) != Some(1) ||
      @strategy.graph_task_target(graph, task) is None {
      return false
    }
  }
  for index in 0..<@strategy.graph_control_count(graph) {
    guard @strategy.graph_control_at(graph, index) is Some(edge) else {
      return false
    }
    let consumer = @strategy.control_edge_consumer(edge)
    if consumer < 1 ||
      consumer >= count ||
      @strategy.control_edge_predecessor(edge) != consumer - 1 {
      return false
    }
  }
  true
}

///|
fn resident_prepared_task_index(
  prepared : @host.PreparedClientProgram,
  task_key : String,
) -> Int32? {
  guard @host.prepared_client_task_index_for_node(prepared, task_key)
    is Some(task) &&
    @host.issue_prepared_client_task_fragment(
      prepared,
      task,
      @host.client_standard_values_sequence_limits(),
      1000000,
      100000,
      100,
    )
    is Ok(_) else {
    return None
  }
  Some(task)
}

///|
priv struct ResidentRetainedTaskSelection {
  projection : @strategy.RetainedTaskProjection
  source : @host.ClientAcquisitionTaskInput
}

///|
// Follow data ancestry only. A control predecessor cannot supply Source rows
// or stand in for a Source occurrence already owned by this producer.
fn resident_retained_source(
  prepared : @host.PreparedClientProgram,
  graph : @strategy.CheckedDAG,
  producer : Int32,
) -> @host.ClientAcquisitionTaskInput? {
  let acquisition_count = @host.prepared_client_acquisition_count(prepared)
  if producer < acquisition_count {
    return @host.prepare_client_acquisition_task_input(prepared, producer).to_option()
  }
  let count = @strategy.graph_task_count(graph)
  let incoming : Array[Array[Int32]] = Array::makei(count, _ => [])
  for index in 0..<@strategy.graph_data_count(graph) {
    guard @strategy.graph_data_at(graph, index) is Some(edge) else {
      return None
    }
    incoming[@strategy.data_edge_consumer(edge)].push(
      @strategy.data_edge_producer(edge),
    )
  }
  let seen = Array::make(count, false)
  seen[producer] = true
  let mut source = None
  for task = producer; task >= 0; task = task - 1 {
    if !seen[task] {
      continue
    }
    if task < acquisition_count {
      if source is Some(_) {
        return None
      }
      source = Some(task)
    }
    for predecessor in incoming[task] {
      seen[predecessor] = true
    }
  }
  source.bind(task => {
    @host.prepare_client_acquisition_task_input(prepared, task).to_option()
  })
}

///|
// The current transfer contract supplies one original producer. The checked
// projection also refuses controls whose completion this input cannot prove.
fn resident_retained_task_selection(
  prepared : @host.PreparedClientProgram,
  task : Int32,
) -> ResidentRetainedTaskSelection? {
  let graph = @host.prepared_client_graph(prepared)
  guard @strategy.prepare_retained_task_projection(graph, task)
    is Ok(projection) &&
    @strategy.graph_captured_prefix(
      @graph.retained_task_projection_graph(projection),
    ) ==
    1 &&
    resident_retained_source(
      prepared,
      graph,
      @strategy.retained_task_projection_producer(projection),
    )
    is Some(source) else {
    return None
  }
  Some({ projection, source, })
}

///|
fn resident_retained_task_index(
  materials : @host.ClientRunMaterials,
  request : @remote.DispatchRequest,
) -> (Int32, ResidentRetainedTaskSelection)? {
  guard resident_checked_task_index(materials, request) is Some(task) &&
    resident_retained_task_selection(materials.prepared, task)
    is Some(selection) else {
    return None
  }
  Some((task, selection))
}

///|
fn resident_retained_source_matches(
  selection : ResidentRetainedTaskSelection,
  configured : (String, String),
) -> Bool {
  (selection.source.source_ref, selection.source.source_contract_cid) ==
  configured
}

///|
fn resident_checked_task_index(
  materials : @host.ClientRunMaterials,
  request : @remote.DispatchRequest,
) -> Int32? {
  guard materials.compilation is @host.Tasks(compilation) &&
    @host.bind_client_task_run(
      materials.prepared,
      compilation,
      materials.admission,
      materials.run_definition,
    )
    is Ok(bound) else {
    return None
  }
  let (definition, task_key) = @remote.dispatch_request_task_scope(request)
  if definition != bound.run_definition_cid {
    return None
  }
  resident_prepared_task_index(materials.prepared, task_key)
}

///|
// The task coordinate is from the admission of these same Run materials.
fn resident_retained_task_route_at(
  materials : @host.ClientRunMaterials,
  request : @remote.DispatchRequest,
  binding : @remote.RemoteInputBinding,
  task : Int32,
  max_referenced_bytes : Int64,
) -> Result[@host.ClientRetainedTaskRoute, ResidentHostIssue] {
  guard materials.compilation is @host.Tasks(compilation) else {
    return Err(Refused(@resident.UnsupportedTask))
  }
  let edge = match
    @host.prepare_client_retained_input_edge(
      materials.prepared,
      compilation,
      materials.admission,
      materials.run_definition,
      task,
      0,
    ) {
    Ok(value) => value
    Err(_) => return Err(Refused(@resident.ForeignSource))
  }
  @host.admit_client_retained_task_route(
    binding, edge, request, 1048576, 65536, 1048576, max_referenced_bytes,
  ).map_err(_ => Refused(@resident.ForeignSource))
}

///|
/// Rebuild historical completed-task material. This does not grant a new
/// consumer dispatch admission or replace its live incoming Transfer owner.
fn admit_resident_chain_materials(
  admission : ResidentRunAdmission,
  request : @remote.DispatchRequest,
  body : String,
  binding : @remote.RemoteInputBinding,
  at : String,
) -> Result[
  (@host.ClientRunMaterials, @host.ClientRetainedTaskRoute?),
  @resident.ResidentDispatchRefusal,
] {
  let materials = match rebuild_materials(admission, request, body) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  match resident_retained_task_index(materials, request) {
    Some((task, selection)) => {
      guard admission.source is Some(configured) &&
        resident_retained_source_matches(selection, configured) &&
        resident_retained_task_route_at(
          materials, request, binding, task, 9223372036854775807L,
        )
        is Ok(route) else {
        return Err(@resident.ForeignSource)
      }
      @resident.check_resident_materials_current(materials, at).map(_ => {
        (materials, Some(route))
      })
    }
    _ =>
      admit_rebuilt_resident_materials(
        admission, request, materials, binding, at,
      ).map(rebuilt => (rebuilt, None))
  }
}

///|
/// Non-authorizing routing: the selected live holder must still re-admit the
/// consumer against its actual journal, Transfer custody and current grants.
pub fn resident_retained_consumer_producer_identity(
  admission : ResidentRunAdmission,
  dispatch : @remote.RemotePollDispatch,
  at : String,
) -> Result[String, ResidentHostIssue] {
  let request = @remote.remote_poll_dispatch_request(dispatch)
  let binding = @remote.remote_poll_dispatch_input_binding(dispatch)
  guard @remote.remote_poll_dispatch_run_materials(dispatch) is Some(body) else {
    return Err(EnvelopeMissing)
  }
  let route = match
    admit_resident_chain_materials(admission, request, body, binding, at) {
    Ok((_, Some(route))) => route
    Ok((_, None)) => return Err(Refused(@resident.UnsupportedTask))
    Err(issue) => return Err(Refused(issue))
  }
  Ok(
    @remote.dispatch_request_identity(
      @host.client_retained_task_route_producer_dispatch(route),
    ),
  )
}
