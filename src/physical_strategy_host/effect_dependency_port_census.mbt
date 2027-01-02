///|
// Checked shape DATA, not a pin, execution capability or new physical owner.
// The caller funds the actual Unit depth vector before census, then funds the
// returned counts/names before materializing requests or acquiring any pins.
struct CapturedEffectDependencyPortCensus {
  run : CapturedEffectRunDAG
  depths : Array[Int32]
  remaining : Int32
  results : Int32
  members : Int32
  tables : Int32
  name_units : Int64
}

///|
pub fn captured_effect_dependency_unit_count(
  run : CapturedEffectRunDAG,
) -> Int32 {
  @checked.unit_count(run.checked.computation.graph_value().program_value())
}

///|
pub fn census_captured_effect_dependency_ports(
  run : CapturedEffectRunDAG,
  max_work : Int32,
  max_depth : Int32,
  work : (Int32) -> Bool,
) -> Result[CapturedEffectDependencyPortCensus, RunIssue] {
  if run.captured.stopped {
    return Err(ForeignCandidate)
  }
  let value = run.checked.computation
  let (depths, remaining) = match
    effect_dependency_depth_inventory(value, max_work, max_depth, Some(work)) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let graph = value.graph_value()
  let program = graph.program_value()
  let incoming = @context.incoming_links_requirements(
    @context.program_incoming_gates_owner(@checked.incoming_gates(program)),
  )
  let wiring = @context.program_incoming_wiring(incoming)
  let mut results = 0
  let mut names = 0L
  for stage in 0..<depths.length() {
    if !work(1) {
      return Err(PreviewWorkLimit)
    }
    if depths[stage] < 0 {
      continue
    }
    guard @results.wiring_stage_at(wiring, stage) is Some(ports) else {
      return Err(ForeignCandidate)
    }
    let publications = @results.stage_port_publications(ports)
    let count = @ports.port_count(publications)
    if count > remaining - results {
      return Err(PreviewWorkLimit)
    }
    for index in 0..<count {
      if !work(1) {
        return Err(PreviewWorkLimit)
      }
      let port = @ports.port_at(publications, index).unwrap()
      names += @ports.name(@ports.port_result(port)).length().to_int64()
    }
    results += count
  }
  let members = value.graph_value().effect_members()
  let mut tables = 0
  for effect in members {
    if !work(1) {
      return Err(PreviewWorkLimit)
    }
    match effect.input {
      @graph.ResultPort(source) =>
        names += @execution.managed_result_occurrence_name(source.occurrence)
          .length()
          .to_int64()
      @graph.TablePort(_) => tables += 1
      @graph.NoRelation => ()
    }
  }
  let members = members.length()
  if results > 2147483647 - members || tables > 2147483647 - results - members {
    return Err(PreviewWorkLimit)
  }
  Ok({ run, depths, remaining, results, members, tables, name_units: names, })
}

///|
pub fn captured_effect_dependency_port_census_geometry(
  value : CapturedEffectDependencyPortCensus,
) -> (Int32, Int32, Int32, Int32, Int64) {
  (
    value.depths.length(),
    value.results,
    value.members,
    value.tables,
    value.name_units,
  )
}

///|
// All array/map/key and borrow/control construction has already been funded
// on the SAME original Run. Each original Result/Source/Table occurrence and
// pin is still acquired independently by its original holder. The admission
// owns every count mutation until the complete set is adopted.
// No physical owner is deduplicated by DATA identity.
pub fn pin_censused_captured_effect_sources(
  value : CapturedEffectDependencyPortCensus,
  configured_max_pins : Int32?,
  admission : CapturedEffectPinAdmission,
) -> Result[CapturedEffectInputs, RunIssue] {
  if value.run.captured.stopped {
    return Err(ForeignCandidate)
  }
  let actual = value.results + value.members + value.tables
  let selected = match configured_max_pins {
    Some(limit) if limit >= 0 => Int32::min(limit, actual)
    Some(_) => return Err(PreviewWorkLimit)
    None => actual
  }
  let ports = match
    materialize_effect_dependency_ports(
      value.run.checked.computation,
      value.depths,
      selected,
      value.remaining,
    ) {
    Ok(ports) => ports
    Err(issue) => return Err(issue)
  }
  if ports.length() != value.results {
    return Err(ForeignCandidate)
  }
  if !captured_effect_run_current(value.run.captured) {
    return Err(NotReady)
  }
  if !begin_captured_effect_pin_admission(admission, value.run) {
    return Err(ForeignCandidate)
  }
  pin_captured_effect_sources_with_ports(
    value.run,
    selected,
    ports,
    admission=Some(admission),
  ).map(inputs => {
    admission.inputs = Some(inputs)
    inputs
  })
}

///|
/// Which checked audience needs a Unit's retained Result ports. The physical
/// pin belongs to the Unit even if both audiences refer to the same port.
priv enum CheckedEffectResultUnitKind {
  EffectDependency
  EffectAndPublicRoot
  PublicResultDependency
  EffectAndPublicResultDependency
}

///|
struct CheckedEffectResultUnits {
  graph : CheckedDAG
  units : FixedArray[CheckedEffectResultUnitKind?]
}

///|
/// Combine the existing Effect dependency closure and the checked public
/// Result closure once. Constructing this table grants no physical access.
pub fn checked_effect_result_units(
  value : CheckedEffectComputationDAG,
  max_work : Int32,
  max_depth : Int32,
) -> Result[CheckedEffectResultUnits, RunIssue] {
  let graph = value.graph_value()
  let (depths, remaining) = match
    effect_dependency_depth_inventory(value, max_work, max_depth, None) {
    Err(issue) => return Err(issue)
    Ok(depths) => depths
  }
  let exports = graph_result_count(graph)
  if depths.length() > remaining || exports > remaining - depths.length() {
    return Err(PreviewWorkLimit)
  }
  let units = FixedArray::make(depths.length(), None)
  for unit, depth in depths {
    if depth >= 0 {
      units[unit] = Some(EffectDependency)
    }
    depths[unit] = -1
  }
  let mut last_publication = -1
  for index in 0..<exports {
    guard graph_result_task(graph, index) is Some(task) &&
      graph_task_unit_index(graph, task) is Some(unit) &&
      units.get(unit) is Some(original) else {
      return Err(ForeignCandidate)
    }
    // The existing Effect issuer already publishes a shared root. Require
    // its early evidence only if another publication Unit consumes it.
    if original is Some(EffectDependency | EffectAndPublicRoot) {
      units[unit] = Some(EffectAndPublicRoot)
      continue
    }
    units[unit] = Some(PublicResultDependency)
    depths[unit] = 0
    last_publication = Int32::max(last_publication, unit)
  }
  // Every inter-Unit data edge is an original Result binding. In descending
  // Unit order its receiver has already been visited, even when a split
  // producer's individual Tasks are not adjacent in the graph's data table.
  // Reuse the depth workspace and the checked output views.
  let mut work = remaining - depths.length() - exports
  for unit = last_publication - 1; unit >= 0; unit = unit - 1 {
    guard graph.stage_tasks_iter_at(unit) is Some(tasks) else {
      return Err(ForeignCandidate)
    }
    let mut previous_task = -1
    let mut depth = depths[unit]
    for task in tasks {
      if work == 0 {
        return Err(PreviewWorkLimit)
      }
      work -= 1
      if task == previous_task {
        continue
      }
      previous_task = task
      guard graph_task_output_ports(graph, task) is Some(ports) else {
        return Err(ForeignCandidate)
      }
      for port in ports {
        if work == 0 {
          return Err(PreviewWorkLimit)
        }
        work -= 1
        guard port is @graph.TaskDataOutput(edge) else { continue }
        guard graph_task_unit_index(graph, edge.consumer) is Some(receiver) &&
          depths.get(receiver) is Some(receiving_depth) &&
          receiver >= unit else {
          return Err(ForeignCandidate)
        }
        if receiver == unit || receiving_depth < 0 {
          continue
        }
        if receiving_depth >= max_depth {
          return Err(PreviewWorkLimit)
        }
        depth = Int32::max(depth, receiving_depth + 1)
      }
    }
    if depth >= 0 {
      depths[unit] = depth
      units[unit] = Some(
        if units[unit] is Some(EffectDependency | EffectAndPublicRoot) {
          EffectAndPublicResultDependency
        } else {
          PublicResultDependency
        },
      )
    }
  }
  Ok({ graph, units, })
}

///|
pub fn CheckedEffectResultUnits::matches(
  self : Self,
  graph : CheckedDAG,
) -> Bool {
  physical_equal(self.graph, graph)
}

///|
/// The capture also owns an execution view with bound Source decisions.
/// Unit selection belongs to the exact checked graph admitted for this Run.
pub fn CheckedEffectResultUnits::matches_run_original(
  self : Self,
  run : CapturedEffectRunDAG,
) -> Bool {
  self.matches(run.checked.computation.graph_value())
}

///|
pub fn CheckedEffectResultUnits::requires_results(
  self : Self,
  unit : Int32,
) -> Bool {
  self.units.get(unit) is Some(Some(_))
}

///|
/// Whether the Unit's evidence must be issued at completion for publication.
pub fn CheckedEffectResultUnits::requires_public_result_evidence(
  self : Self,
  unit : Int32,
) -> Bool {
  self.units.get(unit)
  is Some(Some(PublicResultDependency | EffectAndPublicResultDependency))
}

///|
/// The existing Effect proposal can coexist with the early Unit evidence.
pub fn CheckedEffectResultUnits::shares_effect_and_public_result_evidence(
  self : Self,
  unit : Int32,
) -> Bool {
  self.units.get(unit) is Some(Some(EffectAndPublicResultDependency))
}

///|
pub fn CheckedEffectResultUnits::has_results(self : Self) -> Bool {
  self.units.any(unit => unit is Some(_))
}

///|
pub fn checked_captured_effect_result_units(
  run : CapturedEffectRunDAG,
  max_work : Int32,
  max_depth : Int32,
) -> Result[CheckedEffectResultUnits, RunIssue] {
  checked_effect_result_units(run.checked.computation, max_work, max_depth)
}
