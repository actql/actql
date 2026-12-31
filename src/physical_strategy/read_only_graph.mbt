// Read-only projections retain the exact checked owner; no mutable collection escapes.

///|
pub fn CheckedDAG::program_value(self : CheckedDAG) -> @checked.CheckedProgram {
  self.program
}

///|
pub fn CheckedDAG::source_free_root_value(self : CheckedDAG) -> Bool {
  self.source_free_root
}

///|
/// Original capture positions assigned by the checked splitter. Execution
/// uses the completion positions of the bound Source deliveries.
pub fn CheckedDAG::captured_prefix_value(self : CheckedDAG) -> Int32 {
  self.captured_prefix
}

///|
pub fn CheckedDAG::original_tasks_count(self : CheckedDAG) -> Int32 {
  self.original_tasks.length()
}

///|
pub fn CheckedDAG::original_tasks_at(
  self : CheckedDAG,
  index : Int32,
) -> Int32? {
  self.original_tasks.get(index)
}

///|
pub fn CheckedDAG::original_tasks_iter(self : CheckedDAG) -> Iter[Int32] {
  self.original_tasks.iter()
}

///|
pub fn CheckedDAG::original_task_count_value(self : CheckedDAG) -> Int32 {
  self.original_task_count
}

///|
pub fn CheckedDAG::owners_count(self : CheckedDAG) -> Int32 {
  self.owners.length()
}

///|
pub fn CheckedDAG::owners_at(
  self : CheckedDAG,
  index : Int32,
) -> @lower.BoundPrepared? {
  self.owners.get(index)
}

///|
pub fn CheckedDAG::owners_iter(self : CheckedDAG) -> Iter[@lower.BoundPrepared] {
  self.owners.iter()
}

///|
pub fn CheckedDAG::stage_tasks_count(self : CheckedDAG) -> Int32 {
  self.stage_tasks.length()
}

///|
pub fn CheckedDAG::stage_tasks_iter_at(
  self : CheckedDAG,
  index : Int32,
) -> Iter[Int32]? {
  checked_graph_rows_iter_at(self.stage_tasks, index)
}

///|
pub fn CheckedDAG::targets_count(self : CheckedDAG) -> Int32 {
  self.targets.length()
}

///|
/// The original output target before a Source delivery selects its port.
pub fn CheckedDAG::targets_at(
  self : CheckedDAG,
  index : Int32,
) -> @pipeline.Target?? {
  self.targets.get(index)
}

///|
pub fn CheckedDAG::targets_iter(self : CheckedDAG) -> Iter[@pipeline.Target?] {
  self.targets.iter()
}

///|
pub fn CheckedDAG::input_counts_count(self : CheckedDAG) -> Int32 {
  self.task_inputs.length()
}

///|
pub fn CheckedDAG::input_counts_at(self : CheckedDAG, index : Int32) -> Int32? {
  graph_task_input_count(self, index)
}

///|
pub fn CheckedDAG::input_counts_iter(self : CheckedDAG) -> Iter[Int32] {
  self.task_inputs.iter().map(inputs => inputs.length())
}

///|
pub fn CheckedDAG::data_count(self : CheckedDAG) -> Int32 {
  self.data.length()
}

///|
pub fn CheckedDAG::data_at(self : CheckedDAG, index : Int32) -> DataEdge? {
  self.data.get(index)
}

///|
pub fn CheckedDAG::data_iter(self : CheckedDAG) -> Iter[DataEdge] {
  self.data.iter()
}

///|
pub fn CheckedDAG::supplied_slots_count(self : CheckedDAG) -> Int32 {
  if self.source_decisions is SourceDecisionsReady(_) {
    self.supplied_slots_iter().count()
  } else {
    self.supplied_slots.length()
  }
}

///|
pub fn CheckedDAG::supplied_slots_at(
  self : CheckedDAG,
  index : Int32,
) -> LocalInputSlot? {
  if self.source_decisions is SourceDecisionsReady(_) {
    if index < 0 {
      None
    } else {
      self.supplied_slots_iter().nth(index)
    }
  } else {
    self.supplied_slots.get(index)
  }
}

///|
pub fn CheckedDAG::supplied_slots_iter(
  self : CheckedDAG,
) -> Iter[LocalInputSlot] {
  let logical = self.supplied_slots.iter()
  guard self.source_decisions is SourceDecisionsReady(decisions) else {
    return logical
  }
  // The bound table owns the Direct ports. A held-result projection keeps
  // its own local slots and cannot turn those original ports into new reads.
  let direct = decisions.entries
    .iter()
    .flat_map(entry => {
      match entry.delivery {
        Supply(slots) | OrderedCandidate({ supply: slots, .. }) => slots.iter()
        _ => Iter::empty()
      }
    })
  logical.concat(
    direct.filter(port => {
      !self.supplied_slots.any(original => physical_equal(original, port))
    }),
  )
}

///|
pub fn CheckedDAG::control_count(self : CheckedDAG) -> Int32 {
  self.control.length()
}

///|
pub fn CheckedDAG::control_at(self : CheckedDAG, index : Int32) -> ControlEdge? {
  self.control.get(index)
}

///|
pub fn CheckedDAG::control_iter(self : CheckedDAG) -> Iter[ControlEdge] {
  self.control.iter()
}

///|
pub fn CheckedDAG::operations_count(self : CheckedDAG) -> Int32 {
  self.operations.length()
}

///|
pub fn CheckedDAG::operations_iter_at(
  self : CheckedDAG,
  index : Int32,
) -> Iter[TaskOperationRequirement]? {
  checked_graph_rows_iter_at(self.operations, index)
}

///|
pub fn CheckedDAG::numeric_count(self : CheckedDAG) -> Int32 {
  self.numeric.length()
}

///|
pub fn CheckedDAG::numeric_iter_at(
  self : CheckedDAG,
  index : Int32,
) -> Iter[TaskNumericObservation]? {
  checked_graph_rows_iter_at(self.numeric, index)
}

///|
pub fn CheckedDAG::results_count(self : CheckedDAG) -> Int32 {
  self.results.length()
}

///|
pub fn CheckedDAG::results_at(
  self : CheckedDAG,
  index : Int32,
) -> CheckedResultOccurrence? {
  self.results.get(index)
}

///|
pub fn CheckedDAG::results_iter(
  self : CheckedDAG,
) -> Iter[CheckedResultOccurrence] {
  self.results.iter()
}

///|
pub fn CheckedEffectComputationDAG::candidate_value(
  self : CheckedEffectComputationDAG,
) -> @checked.EffectProgramStaticCandidate {
  self.candidate
}

///|
pub fn CheckedEffectComputationDAG::graph_value(
  self : CheckedEffectComputationDAG,
) -> CheckedDAG {
  self.graph
}

///|
pub fn CheckedEffectComputationDAG::sources_count(
  self : CheckedEffectComputationDAG,
) -> Int32 {
  self.graph.effect_members.length()
}

///|
pub fn CheckedEffectComputationDAG::sources_at(
  self : CheckedEffectComputationDAG,
  index : Int32,
) -> CheckedEffectSourcePort?? {
  self.graph.effect_members
  .get(index)
  .map(effect => {
    match effect.input {
      ResultPort(port) => Some(port)
      TablePort(_) | NoRelation => None
    }
  })
}

///|
pub fn CheckedEffectComputationDAG::sources_iter(
  self : CheckedEffectComputationDAG,
) -> Iter[CheckedEffectSourcePort?] {
  self.graph.effect_members
  .iter()
  .map(effect => {
    match effect.input {
      ResultPort(port) => Some(port)
      TablePort(_) | NoRelation => None
    }
  })
}

///|
pub fn CheckedEffectComputationDAG::table_sources_count(
  self : CheckedEffectComputationDAG,
) -> Int32 {
  self.graph.effect_members.length()
}

///|
pub fn CheckedEffectComputationDAG::table_sources_at(
  self : CheckedEffectComputationDAG,
  index : Int32,
) -> CheckedEffectTableInputPort?? {
  self.graph.effect_members
  .get(index)
  .map(effect => {
    match effect.input {
      TablePort(port) => Some(port)
      ResultPort(_) | NoRelation => None
    }
  })
}

///|
pub fn CheckedEffectComputationDAG::table_sources_iter(
  self : CheckedEffectComputationDAG,
) -> Iter[CheckedEffectTableInputPort?] {
  self.graph.effect_members
  .iter()
  .map(effect => {
    match effect.input {
      TablePort(port) => Some(port)
      ResultPort(_) | NoRelation => None
    }
  })
}

///|
pub fn CheckedDAG::stage_tasks_count_at(
  self : CheckedDAG,
  index : Int32,
) -> Int32? {
  checked_graph_rows_count_at(self.stage_tasks, index)
}

///|
fn[T] checked_graph_rows_iter_at(
  rows : Array[Array[T]],
  index : Int32,
) -> Iter[T]? {
  rows.get(index).map(row => row.iter())
}

///|
fn[T] checked_graph_rows_count_at(
  rows : Array[Array[T]],
  index : Int32,
) -> Int32? {
  rows.get(index).map(row => row.length())
}
