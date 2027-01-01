///|
// The captured Unit owns the original pins. Each view is keyed by its exact
// checked Result within those pins, even when two names share one Task.
priv struct NativeTaskResultInputExports {
  pins : @strategy.CapturedCompletedUnitResults
  views : Map[Int32, @local.LocalWholeUnitResultExport]
  mut returned : Bool
}

///|
priv struct NativeTaskResultInputs {
  first_receiver : Int32
  // One index over the checked receiving slots of this original Run.
  mut edges : (FixedArray[Int32], FixedArray[Int32])?
  units : Map[Int32, NativeTaskResultInputExports]
}

///|
// The checked graph has forward edges. Find the first pending actual Result
// receiver without borrowing capacity or constructing a receiving index.
fn native_first_task_result_receiver(
  run : @strategy.CapturedDAG,
) -> Result[Int32?, @local.LocalValuesExecutionIssue] {
  let graph = @strategy.captured_dag_graph(run)
  let mut first = @strategy.graph_task_count(graph)
  for index in 0..<@strategy.graph_data_count(graph) {
    let edge = @strategy.graph_data_at(graph, index).unwrap()
    let task = @strategy.data_edge_consumer(edge)
    if task < first && !@strategy.captured_task_completed(run, task) {
      match @strategy_view.graph_result_input_port(graph, index) {
        Ok(Some(_)) => first = task
        Ok(None) => ()
        Err(_) => return Err(UnsupportedGraph)
      }
    }
  }
  if first < @strategy.graph_task_count(graph) {
    Ok(Some(first))
  } else {
    Ok(None)
  }
}

///|
fn native_task_result_input_edges(
  graph : @strategy_view.CheckedDAG,
  fund : (@execution.ExecutionCapacity) -> Bool,
) -> (FixedArray[Int32], FixedArray[Int32])? {
  let tasks = @strategy.graph_task_count(graph)
  let mut slots = 0L
  for task in 0..<tasks {
    slots += @strategy.graph_task_input_count(graph, task).unwrap().to_int64()
  }
  // Both fixed arrays coexist until the original Run releases its readers.
  guard tasks < 2147483647 &&
    slots <= 2147483647L &&
    @shape.collection_construction_extent({
      records: 1L,
      record_references: 2L,
      record_words: 0L,
      reference_arrays: 0L,
      reference_items: 0L,
      scalar_arrays: 2L,
      scalar_items: tasks.to_int64() + 1L + slots,
      maps: 0L,
      map_entries: 0L,
    })
    is Some(layout) &&
    @execution.preparation_representation_cost({
      record_headers: layout.record_headers,
      reference_slots: layout.reference_slots,
      scalar_words: layout.scalar_words,
      owned_utf16_units: 0L,
      owned_wire_bytes: 0L,
    }).bind(bytes => @execution.execution_capacity(bytes, bytes))
    is Some(capacity) &&
    fund(capacity) else {
    return None
  }
  let offsets = FixedArray::make(tasks + 1, 0)
  for task in 0..<tasks {
    offsets[task + 1] = offsets[task] +
      @strategy.graph_task_input_count(graph, task).unwrap()
  }
  let edges = FixedArray::make(slots.to_int(), -1)
  for index in 0..<@strategy.graph_data_count(graph) {
    match @strategy_view.graph_result_input_port(graph, index) {
      Ok(None) => continue
      Err(_) => return None
      Ok(Some(_)) => ()
    }
    let edge = @strategy.graph_data_at(graph, index).unwrap()
    let task = @strategy.data_edge_consumer(edge)
    let slot = @strategy.data_edge_input(edge)
    guard task >= 0 &&
      task < tasks &&
      slot >= 0 &&
      slot < offsets[task + 1] - offsets[task] else {
      return None
    }
    let offset = offsets[task] + slot
    guard edges[offset] == -1 else { return None }
    edges[offset] = index
  }
  Some((offsets, edges))
}

///|
fn NativeTaskResultInputs::close(inputs : Self) -> Bool {
  let units = inputs.units
  inputs.edges = None
  let mut returned = true
  for _, unit in units {
    if unit.returned {
      continue
    }
    for _, view in unit.views {
      view.close()
    }
    unit.views.clear()
    unit.returned = @strategy.release_captured_completed_unit_results(unit.pins)
    returned = returned && unit.returned
  }
  if returned {
    units.clear()
  }
  returned
}

///|
fn NativeTaskResultInputs::new(
  run : @strategy.CapturedDAG,
) -> Result[NativeTaskResultInputs?, @local.LocalValuesExecutionIssue] {
  native_first_task_result_receiver(run).map(first => {
    first.map(first_receiver => { first_receiver, edges: None, units: Map([]), })
  })
}

///|
fn NativeTaskResultInputs::receives(inputs : Self, task : Int32) -> Bool {
  match inputs.edges {
    None => task == inputs.first_receiver
    Some((offsets, edges)) =>
      for offset in offsets[task]..<offsets[task + 1] {
        if edges[offset] >= 0 {
          break true
        }
      } nobreak {
        false
      }
  }
}

///|
fn[P] NativeTaskResultInputs::stage(
  inputs : Self,
  run : @strategy.CapturedDAG,
  owner : @local.ClientInstalledManagedRun,
  request : @host.ClientRequestIdentity,
  task : Int32,
  selected : @local.LocalTaskPreparation,
  quantum : Int32,
  max_rounds : Int32,
  backing : @resources.PreparationDependencyFunding[P],
  current : () -> Bool,
) -> Result[Unit, @local.LocalValuesExecutionIssue] {
  guard @local.local_task_preparation_matches(selected, run, task) else {
    return Err(Fenced)
  }
  guard current() else { return Err(Fenced) }
  guard @local.installed_unit_result_entry_limit(owner, request, run)
    is Some(entries) else {
    return Err(UnsupportedGraph)
  }
  let graph = @strategy.captured_dag_graph(run)
  let refusal : Ref[@local.LocalValuesExecutionIssue?] = Ref(None)
  let fund = capacity => {
    if !current() {
      refusal.val = Some(Fenced)
      return false
    }
    match
      backing.reserve(
        @execution.execution_capacity_retained_bytes(capacity),
        @execution.execution_capacity_execution_bytes(capacity),
      ) {
      Err(@resources.Resource(issue)) => {
        refusal.val = Some(Driver(Execution(Physical(issue))))
        false
      }
      Err(_) => {
        refusal.val = Some(UnsupportedGraph)
        false
      }
      Ok(_) =>
        if current() {
          true
        } else {
          refusal.val = Some(Fenced)
          false
        }
    }
  }
  if inputs.edges is None {
    inputs.edges = native_task_result_input_edges(graph, fund)
  }
  guard inputs.edges is Some((offsets, edges)) else {
    return Err(refusal.val.unwrap_or(UnsupportedGraph))
  }
  let units = inputs.units
  for offset in offsets[task]..<offsets[task + 1] {
    let index = edges[offset]
    if index < 0 {
      continue
    }
    let port = match @strategy_view.graph_result_input_port(graph, index) {
      Ok(None) => continue
      Ok(Some(value)) => value
      Err(_) => return Err(UnsupportedGraph)
    }
    let edge = @strategy.graph_data_at(graph, index).unwrap()
    guard @strategy.graph_task_unit_index(
        graph,
        @strategy.data_edge_producer(edge),
      )
      is Some(unit) else {
      return Err(UnsupportedGraph)
    }
    let original = match units.get(unit) {
      Some(value) => value
      None => {
        guard @checked.unit_publication_count(
            @strategy.graph_program(graph),
            unit,
          )
          is Some(count) &&
          count > 0 &&
          count <= entries &&
          native_whole_producer_controls(count) is Some(controls) &&
          fund(controls) else {
          return Err(refusal.val.unwrap_or(UnsupportedGraph))
        }
        let pins = match
          @strategy.pin_captured_completed_unit_results(
            run, unit, count, entries,
          ) {
          Ok(value) => value
          Err(issue) => return Err(Driver(Execution(issue)))
        }
        let value = { pins, views: Map([]), returned: false, }
        units[unit] = value
        value
      }
    }
    let result = match
      native_completed_unit_result_input_index(original.pins, port) {
      Ok(result) => result
      Err(@strategy.MissingOutput) => return Err(MissingOutput)
      Err(issue) => return Err(Driver(Execution(issue)))
    }
    let view = match original.views.get(result) {
      Some(value) => value
      None =>
        match
          @local.prepare_local_unit_result_export(
            selected,
            owner,
            request,
            unit,
            original.pins,
            result,
            quantum,
            max_rounds,
            fund,
          ) {
          Ok(value) => {
            original.views[result] = value
            value
          }
          Err(@local.Handoff(issue)) => return Err(Driver(Execution(issue)))
          Err(@local.ForeignOriginal) => return Err(Fenced)
          Err(@local.Capacity) =>
            return Err(refusal.val.unwrap_or(FinalizationLimit))
          Err(_) => return Err(MissingOutput)
        }
    }
    guard view.handoff() is Some(handoff) && current() else {
      return Err(Fenced)
    }
    match
      @strategy.retain_captured_completed_unit_result_input(
        handoff, index, entries, 65536,
      ) {
      Ok(_) => ()
      Err(issue) => return Err(Driver(Execution(issue)))
    }
  }
  Ok(())
}

///|
fn NativeClientValuesWork::stage_result_inputs(
  self : Self,
  owner : @local.ClientInstalledManagedRun,
  task : Int32,
  selected : @local.LocalTaskPreparation,
  inputs : NativeTaskResultInputs,
  quantum : Int32,
  max_rounds : Int32,
) -> Result[Unit, @local.LocalValuesExecutionIssue] {
  if !inputs.receives(task) {
    return Ok(())
  }
  guard self.dependency_funding() is Ok(backing) else {
    return Err(UnsupportedGraph)
  }
  inputs.stage(
    self.run,
    owner,
    self.start.request(),
    task,
    selected,
    quantum,
    max_rounds,
    backing,
    () => self.require_current() is Ok(_),
  )
}
