///|
/// The output to be supplied after its original attempt verifies completion.
pub struct CompletedSourcePort {
  task : Int32
  target : @pipeline.Target
  priv chain_index : Int32
}

///|
/// The same original Read can supply its input or verify ordered completion.
/// Its attempt chooses before sending the ordered request. The prefix is a
/// plan until that exact request's reception evidence verifies it.
pub struct OrderedSourceCandidate {
  supply : ArrayView[LocalInputSlot]
  output : CompletedSourcePort
  prefix : @query.CompletedPrefix
  take : @query.CheckedOrderedSourceTake
}

///|
/// Physical placement of one acquisition. Supply can feed several checked
/// ports without duplicating the acquisition or its owner. Lookup delivers to
/// one checked Join on the original left dependency.
pub enum SourceDelivery {
  Completed(CompletedSourcePort, @query.CompletedPrefix)
  Supply(ArrayView[LocalInputSlot])
  OrderedCandidate(OrderedSourceCandidate)
  Lookup(LocalInputSlot, @checked.KeyedExecution, @acquisition.KeyedSourceFacts)
}

///|
/// One original occurrence. The provider prefilter is only a candidate
/// reduction; it never removes the authored Filter from receipt/Host work.
/// A decision carries no physical connection or permission to read.
pub struct SourceDecision {
  original : @checked.SourceExecution
  delivery : SourceDelivery
  priv read : BoundSourceRead
  query_placement : @query.SourceQueryPlacement
  stopped_by : @query.SourceDecisionStop
}

///|
/// Proof of the original read admitted to this occurrence. The route
/// witnesses identity after binding; it never chooses a delivery again.
priv enum BoundSourceRead {
  BoundDirect(
    Int32,
    @acquisition.SourceAcquisitionRoute,
    ArrayView[Int32],
    ArrayView[@environment.SourcePushdownStepDecision],
  )
  BoundLookup
}

///|
/// The original execution requirements, independent of the delivery port.
/// The RowRun's verified receipt and attempt are separate from this plan.
pub(all) enum PlannedSourceRead {
  QueryRead(
    @acquisition.QueryAcquisition,
    @query.CheckedSourcePushdown,
    @query.SourceQueryPlacement,
  )
  OriginalRead(@acquisition.SourceAcquisition, @query.CheckedSourcePushdown)
  KeyedRead
}

///|
/// The occurrence index is local to this checked Program. Keeping the nominal
/// original as well prevents an equal coordinate from satisfying another Plan.
pub(all) struct SourceDecisionInput {
  occurrence : Int32
  original : @checked.SourceExecution
  read_plan : PlannedSourceRead
}

///|
pub(all) enum SourceDecisionIssue {
  SourceDecisionInvalidLimits
  SourceDecisionWorkLimit
  SourceDecisionsNotBound
  SourceDecisionsAlreadyBound
  SourceProjectionCannotBind
  ForeignSourceDecision(Int32)
  ForeignDirectSourceReads
  DuplicateSourceDecision(Int32)
  MissingSourceDecision(Int32)
  ForeignSourcePort(Int32)
  ForeignLookupLeft(Int32)
  UnsupportedLookupDependency(Int32)
  ForeignLookupResultEdge
}

///|
priv enum SourceDecisionState {
  SourceDecisionsPending
  SourceDecisionsReady(BoundSourceDecisions)
  SourceDecisionsProjected(BoundSourceDecisions)
  SourceDecisionsUnboundProjection
}

///|
/// A single record per acquisition and a reverse index borrowed by its
/// receiving Tasks. The index stores ordinal references, never a second read.
struct BoundSourceDecisions {
  entries : Array[SourceDecision]
  by_direct : FixedArray[Int32]
  by_subject : Map[(Int32, Int32), Int32]
  by_task : Map[Int32, Array[Int32]]
  lookup_left : Map[Int32, Array[Int32]]
}

///|
/// A fully bound plan with no acquisitions is different from a graph whose
/// source ports have not yet been bound. Only the former can begin execution.
pub fn CheckedDAG::bound_source_decisions(
  self : Self,
) -> Result[BoundSourceDecisions, SourceDecisionIssue] {
  match self.source_decisions {
    SourceDecisionsPending => Err(SourceDecisionsNotBound)
    SourceDecisionsReady(decisions) | SourceDecisionsProjected(decisions) =>
      Ok(decisions)
    SourceDecisionsUnboundProjection => Err(SourceProjectionCannotBind)
  }
}

///|
pub fn BoundSourceDecisions::at(self : Self, index : Int32) -> SourceDecision? {
  self.entries.get(index)
}

///|
/// Borrow the bound decision for a structural Source item. Several Lookup
/// steps may share that item, and their individual decisions remain in entries.
pub fn BoundSourceDecisions::for_subject(
  self : Self,
  subject : @checked.SourceExecutionSubject,
) -> SourceDecision? {
  guard self.by_subject.get((subject.stage, subject.input)) is Some(index) &&
    self.entries.get(index) is Some(decision) &&
    physical_equal(
      @checked.source_execution_subject(decision.original),
      subject,
    ) else {
    return None
  }
  Some(decision)
}

///|
pub fn BoundSourceDecisions::receiving(
  self : Self,
  original_task : Int32,
) -> ArrayView[Int32]? {
  self.by_task.get(original_task).map(entries => entries[:])
}

///|
/// Open the binding of an existing Direct read slot in its admitted inventory
/// order. The slot identifies the same entry used by the receiving Tasks.
pub fn BoundSourceDecisions::direct(
  self : Self,
  occurrence : Int32,
) -> Result[SourceDecision, SourceDecisionIssue] {
  self.direct_entry(occurrence).map(entry => entry.1)
}

///|
/// Retain the original acquisition ordinal with this Direct read. Lookup and
/// independent future captures do not change the ordinal of a saved receipt.
pub fn BoundSourceDecisions::direct_entry(
  self : Self,
  occurrence : Int32,
) -> Result[(Int32, SourceDecision), SourceDecisionIssue] {
  guard self.by_direct.get(occurrence) is Some(ordinal) &&
    self.entries.get(ordinal) is Some(original) else {
    return Err(ForeignDirectSourceReads)
  }
  Ok((ordinal, original))
}

///|
pub fn CheckedDAG::direct_source_decision(
  self : Self,
  occurrence : Int32,
) -> Result[SourceDecision, SourceDecisionIssue] {
  self.bound_source_decisions().bind(decisions => decisions.direct(occurrence))
}

///|
/// Use the original task index from the full DAG even inside a retained view.
pub fn CheckedDAG::task_source_decisions(
  self : Self,
  task : Int32,
) -> Result[ArrayView[Int32], SourceDecisionIssue] {
  let decisions = match self.bound_source_decisions() {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  match self.original_tasks.get(task) {
    Some(original) => Ok(decisions.receiving(original).unwrap_or([]))
    None => Err(ForeignSourcePort(task))
  }
}

///|
/// Only original acquisitions on this Lookup's left data lineage. An empty
/// view means the left depends on local computation or an admitted input.
pub fn BoundSourceDecisions::lookup_left_acquisitions(
  self : Self,
  acquisition : Int32,
) -> ArrayView[Int32]? {
  self.lookup_left.get(acquisition).map(entries => entries[:])
}

///|
/// This dense slot belongs to the original Direct read inventory validated
/// at binding. A Lookup has no location in that inventory.
pub fn SourceDecision::direct_read_index(self : Self) -> Int32? {
  match self.read {
    BoundDirect(index, _, _, _) => Some(index)
    BoundLookup => None
  }
}

///|
/// The Task that opens the Direct read. Whole data can also feed the other
/// receiving ports in the same decision without owning another read.
pub fn SourceDecision::direct_opening_task(self : Self) -> Int32? {
  match self.delivery {
    Completed(port, _) => Some(port.task)
    Supply(ports) | OrderedCandidate({ supply: ports, .. }) =>
      ports.get(0).map(port => port.consumer)
    Lookup(_, _, _) => None
  }
}

///|
/// Borrow the original Query that supplies this bound occurrence.
pub fn SourceDecision::query_acquisition(
  self : Self,
) -> @acquisition.QueryAcquisition? {
  match self.read {
    BoundDirect(_, @acquisition.QueryRoute(query), _, _) => Some(query)
    _ => None
  }
}

///|
/// A fresh acquisition for the same coordinate cannot stand in for the
/// original after a Query's completion has been bound.
pub fn SourceDecision::matches_query_read(
  self : Self,
  original : @acquisition.QueryAcquisition,
) -> Bool {
  self.query_acquisition() is Some(query) && physical_equal(query, original)
}

///|
/// Whole and ordered reception use the same borrowed Whole original.
pub fn SourceDecision::matches_whole_read(
  self : Self,
  original : @acquisition.SourceAcquisition,
) -> Bool {
  self.read is BoundDirect(_, @acquisition.WholeInputRoute(source), _, _) &&
  physical_equal(source, original)
}

///|
/// The original Whole read's full fallback delivery, in checked port order.
pub fn SourceDecision::whole_read_ports(
  self : Self,
  original : @acquisition.SourceAcquisition,
) -> ArrayView[LocalInputSlot]? {
  guard self.matches_whole_read(original) else { return None }
  match self.delivery {
    Supply(ports) | OrderedCandidate({ supply: ports, .. }) => Some(ports)
    _ => None
  }
}

///|
fn source_decisions_for_projection(
  original : CheckedDAG,
) -> SourceDecisionState {
  match original.source_decisions {
    SourceDecisionsReady(decisions) | SourceDecisionsProjected(decisions) =>
      SourceDecisionsProjected(decisions)
    SourceDecisionsPending | SourceDecisionsUnboundProjection =>
      SourceDecisionsUnboundProjection
  }
}

///|
/// Retained and construction bytes for binding the supplied decision set.
/// Original requests and physical slots are borrowed. The indexed records
/// also retain the assessed chain that derives each receiving task's suffix.
pub fn source_decision_binding_extent(
  graph : CheckedDAG,
  inputs : ArrayView[SourceDecisionInput],
) -> (Int64, Int64)? {
  let entries = inputs.length().to_int64()
  let mut whole = 0L
  let mut chains = 0L
  let mut chain_steps = 0L
  let mut assessed_steps = 0L
  let mut lookups = 0L
  let mut ordered = 0L
  for input in inputs {
    match input.read_plan {
      QueryRead(_, assessment, _) | OriginalRead(_, assessment) => {
        chains += 1L
        chain_steps += assessment.original_unary_steps().length().to_int64()
        assessed_steps += assessment.operations.length().to_int64()
      }
      KeyedRead => lookups += 1L
    }
    if input.read_plan is OriginalRead(_, assessment) {
      whole += 1L
      if @query.checked_ordered_source_take(assessment) is Some(_) {
        ordered += 1L
      }
    }
  }
  let ports = if whole == 0L {
    0L
  } else {
    graph.task_inputs.fold(init=0L, (total, inputs) => {
      total + inputs.length().to_int64()
    })
  }
  let links = entries - whole + ports
  let receivers = Int64::min(graph.owners.length().to_int64(), links)
  let arrays = 1L + whole + receivers + 2L * chains + lookups
  guard @execution.checked_preparation_add_product(
      entries + ports + links + chain_steps + assessed_steps,
      lookups,
      entries,
    )
    is Some(items) else {
    return None
  }
  let (sites, edges) = source_lookup_trace_extent(graph, lookups)
  let (tasks, result_edges) = if lookups == 0L {
    (0L, 0L)
  } else {
    (graph.owners.length().to_int64(), graph.data.length().to_int64())
  }
  let temporary_keys = 2L * entries + ports + lookups + 2L * result_edges
  // At most one retained coordinate per decision; shared Lookups reuse it.
  let indexed = receivers + lookups + entries
  guard @shape.reference_array_retained_extent(arrays, 8L * arrays + 2L * items)
    is Some(array) &&
    @shape.map_retained_extent(3L, 24L + 4L * indexed, indexed) is Some(map) &&
    @shape.add_collection_construction_extents(array, map) is Some(retained) &&
    @shape.collection_construction_extent({
      records: 1L + sites + edges + temporary_keys + entries,
      record_references: 0L,
      record_words: 2L * (1L + sites + edges + temporary_keys + entries),
      reference_arrays: arrays + 1L,
      reference_items: items + edges + 1L,
      scalar_arrays: 1L,
      scalar_items: tasks,
      maps: 9L + (if lookups == 0L { 0L } else { 1L }),
      map_entries: receivers +
      (if lookups == 0L { 0L } else { chains }) +
      4L * entries +
      2L * lookups +
      sites +
      result_edges +
      ports,
    })
    is Some(construction) else {
    return None
  }
  // The graph copy, Ready case and table; each decision, its delivery,
  // checked output/target or borrowed-view wrappers, prefix and stop.
  // A supplied port can also retain its original Step operand coordinate.
  // An ordered candidate keeps the same supplied input ports plus the
  // ordered recipe, output and planned prefix.
  // Each Direct also holds a read record and a route wrapper borrowing
  // the supplied acquisition. The declaration and its owners aren't copied.
  // Both occurrence indexes hold only ordinals into the same decision array.
  // The subject index retains a two-word coordinate key per entry.
  // The bound observations retain the step, operation and outcome, not
  // the expression and request construction scratch from assessment.
  let headers = 4L +
    10L * entries +
    2L * chains +
    3L * ports +
    3L * ordered +
    assessed_steps
  let references = 20L +
    15L * entries +
    3L * chains +
    4L * ports +
    7L * ordered +
    2L * assessed_steps
  let words = 4L +
    11L * entries +
    4L * chains +
    6L * ports +
    4L * ordered +
    3L * assessed_steps
  guard @execution.preparation_representation_cost({
      record_headers: retained.record_headers + headers,
      reference_slots: retained.reference_slots + references,
      scalar_words: retained.scalar_words + words,
      owned_utf16_units: 0L,
      owned_wire_bytes: 0L,
    })
    is Some(retained_bytes) &&
    @execution.preparation_representation_cost({
      // The bounded binder has one live search/result and work counter.
      record_headers: construction.record_headers + headers + 12L,
      reference_slots: construction.reference_slots + references + 12L,
      scalar_words: construction.scalar_words + words + 16L,
      owned_utf16_units: 0L,
      owned_wire_bytes: 0L,
    })
    is Some(construction_bytes) else {
    return None
  }
  Some((retained_bytes, construction_bytes))
}

///|
pub fn SourceDecision::reader(self : Self) -> @acquisition.ResolvedInput {
  @checked.source_execution_subject(self.original).source
}

///|
/// Observation reads the evaluated operations of this same planned receipt.
pub fn SourceDecision::pushdown_steps(
  self : Self,
) -> ArrayView[@environment.SourcePushdownStepDecision] {
  match self.read {
    BoundDirect(_, _, _, steps) => steps
    BoundLookup => []
  }
}

///|
/// Borrow all candidate reductions from the original assessment. An exact
/// Filter still counts as a prefilter for Query receipt computation because
/// that receiver checks the original Filter again. The attempt proves which
/// requests were actually sent.
pub fn SourceDecision::prefilter_steps(self : Self) -> Iter[Int32] {
  self
  .pushdown_steps()
  .iter()
  .filter_map(step => {
    match (step.operation, step.decision, self.delivery) {
      (Filter, Prefilter, _) | (Filter, Exact, Completed(_, _)) =>
        Some(step.step)
      _ => None
    }
  })
}

///|
/// Only a required completion shortens the planned chain. An ordered
/// candidate keeps the original input route until the attempt proves its
/// actual completion. A Lookup still needs both original Join inputs.
pub fn SourceDecision::residual_unary_steps(self : Self) -> ArrayView[Int32] {
  guard self.read is BoundDirect(_, _, chain, _) else { return [] }
  match self.delivery {
    Completed(port, _) => chain[port.chain_index + 1:]
    _ => chain
  }
}

///|
/// Bind the complete set against one unchanged graph, then expose its Task
/// index. Input order cannot choose a winner or change the acquisition order.
pub fn bind_source_decisions(
  graph : CheckedDAG,
  inputs : ArrayView[SourceDecisionInput],
  direct_reads : ArrayView[@checked.SourceExecution],
  max_work : Int32,
) -> Result[CheckedDAG, SourceDecisionIssue] {
  if max_work < 0 {
    return Err(SourceDecisionInvalidLimits)
  }
  match graph.source_decisions {
    SourceDecisionsPending => ()
    SourceDecisionsReady(_) | SourceDecisionsProjected(_) =>
      return Err(SourceDecisionsAlreadyBound)
    SourceDecisionsUnboundProjection => return Err(SourceProjectionCannotBind)
  }
  let work = Ref(max_work)
  let by_occurrence : Map[Int32, SourceDecisionInput] = Map([])
  let by_read : Map[(Int32, Int32), Int32] = Map([])
  let entries : Array[SourceDecision] = []
  let by_direct = FixedArray::make(direct_reads.length(), -1)
  let by_subject : Map[(Int32, Int32), Int32] = Map([])
  let by_task : Map[Int32, Array[Int32]] = Map([])
  let supplied : Map[(Int32, Int32), Unit] = Map([])
  let mut direct_count = 0
  try {
    guard direct_reads.length() <= inputs.length() else {
      return Err(ForeignDirectSourceReads)
    }
    for index, read in direct_reads {
      carrier_work(work)
      let subject = @checked.source_execution_subject(read)
      let site = (subject.stage, subject.input)
      if by_read.contains(site) {
        return Err(ForeignDirectSourceReads)
      }
      by_read[site] = index
    }
    for input in inputs {
      carrier_work(work)
      guard @checked.source_execution_at(graph.program, input.occurrence)
        is Some(original) &&
        physical_equal(original, input.original) &&
        is_source_decision_original(original) else {
        return Err(ForeignSourceDecision(input.occurrence))
      }
      if by_occurrence.contains(input.occurrence) {
        return Err(DuplicateSourceDecision(input.occurrence))
      }
      by_occurrence[input.occurrence] = input
    }
    for index in 0..<@checked.source_execution_count(graph.program) {
      carrier_work(work)
      let original = @checked.source_execution_at(graph.program, index).unwrap()
      if !is_source_decision_original(original) {
        continue
      }
      let input = by_occurrence.get(index)
      if checked_direct_source_has_no_receiving_use(graph.program, original) {
        guard input is None else { return Err(ForeignSourcePort(index)) }
        continue
      }
      guard input is Some(input) else {
        return Err(MissingSourceDecision(index))
      }
      guard bind_source_delivery(graph, input, inputs.length(), work)
        is Some((delivery, stopped_by)) else {
        return Err(ForeignSourcePort(index))
      }
      let entry = entries.length()
      let (selected, query_placement) = match input.read_plan {
        QueryRead(query, assessment, placement) =>
          (Some((@acquisition.QueryRoute(query), assessment)), placement)
        OriginalRead(source, assessment) =>
          (
            Some((@acquisition.WholeInputRoute(source), assessment)),
            UnspecifiedQueryPlacement,
          )
        KeyedRead => (None, UnspecifiedQueryPlacement)
      }
      let read = match selected {
        None => BoundLookup
        Some((route, assessment)) => {
          let subject = @checked.source_execution_subject(original)
          guard by_read.get((subject.stage, subject.input)) is Some(index) &&
            physical_equal(direct_reads[index], original) else {
            return Err(ForeignDirectSourceReads)
          }
          by_direct[index] = entry
          direct_count += 1
          BoundDirect(
            index,
            route,
            assessment.original_unary_steps(),
            @query.checked_source_pushdown_steps(assessment)[:],
          )
        }
      }
      let subject = @checked.source_execution_subject(original)
      let coordinates = (subject.stage, subject.input)
      if by_subject.get(coordinates) is Some(prior) {
        // Only repeated Lookup uses share one CarrierResponse. Each still
        // owns its own acquiring step and the same structural Lookup reason.
        guard read is BoundLookup &&
          entries[prior].read is BoundLookup &&
          physical_equal(
            @checked.source_execution_subject(entries[prior].original),
            subject,
          ) else {
          return Err(ForeignSourceDecision(index))
        }
      } else {
        by_subject[coordinates] = entry
      }
      entries.push({ original, delivery, read, stopped_by, query_placement, })
      match delivery {
        Completed(port, _) => index_source_receiver(by_task, port.task, entry)
        Supply(slots) | OrderedCandidate({ supply: slots, .. }) =>
          for slot in slots {
            carrier_work(work)
            guard index_source_input(by_task, supplied, slot, entry) else {
              return Err(ForeignSourcePort(index))
            }
          }
        Lookup(port, _, _) => {
          carrier_work(work)
          guard index_source_input(by_task, supplied, port, entry) else {
            return Err(ForeignSourcePort(index))
          }
        }
      }
    }
    guard direct_count == direct_reads.length() else {
      return Err(ForeignDirectSourceReads)
    }
    let lookup_left = if direct_count == entries.length() {
      Map([])
    } else {
      match bind_source_lookup_dependencies(graph, entries, by_direct, work) {
        Ok(dependencies) => dependencies
        Err(issue) => return Err(issue)
      }
    }
    Ok({
      ..graph,
      source_decisions: SourceDecisionsReady({
        entries,
        by_direct,
        by_subject,
        by_task,
        lookup_left,
      }),
    })
  } catch {
    CarrierWorkStop => Err(SourceDecisionWorkLimit)
  }
}

///|
fn index_source_input(
  by_task : Map[Int32, Array[Int32]],
  supplied : Map[(Int32, Int32), Unit],
  slot : LocalInputSlot,
  entry : Int32,
) -> Bool {
  let site = (slot.consumer, slot.input)
  if supplied.contains(site) {
    return false
  }
  supplied[site] = ()
  index_source_receiver(by_task, slot.consumer, entry)
  true
}

///|
fn index_source_receiver(
  by_task : Map[Int32, Array[Int32]],
  task : Int32,
  entry : Int32,
) -> Unit {
  match by_task.get(task) {
    Some(entries) => if entries.last() != Some(entry) { entries.push(entry) }
    None => by_task[task] = [entry]
  }
}

///|
fn is_source_decision_original(check : @checked.SourceExecution) -> Bool {
  checked_source_occurrence_address(check) is Some(_)
}

///|
fn bind_source_delivery(
  graph : CheckedDAG,
  selected : SourceDecisionInput,
  source_count : Int32,
  work : Ref[Int32],
) -> (SourceDelivery, @query.SourceDecisionStop)? raise CarrierWorkStop {
  let subject = @checked.source_execution_subject(selected.original)
  let stage = subject.stage
  guard @context.program_identity_stage_requests(subject.owner, stage)
    is Some(requests) &&
    graph.stage_tasks.get(stage).bind(tasks => tasks.get(0)) is Some(owner_task) &&
    graph.owners.get(owner_task) is Some(owner) else {
    return None
  }
  match
    (@checked.source_execution_kind(selected.original), selected.read_plan) {
    (@checked.CarrierResponse, QueryRead(query, assessment, _)) => {
      guard physical_equal(
          requests,
          @acquisition.query_acquisition_owner(query),
        ) &&
        subject.input == @acquisition.query_acquisition_source_index(query) &&
        assessment.matches_owner(owner) &&
        assessment.matches_query(query) &&
        @query.query_receipt_completed_prefix(query) is Some(prefix) else {
        return None
      }
      guard bind_query_source_port(graph, stage, assessment, prefix, work)
        is Some(port) else {
        return None
      }
      Some((Completed(port, prefix), assessment.stopped_by()))
    }
    (@checked.CarrierResponse, OriginalRead(source, assessment)) => {
      guard physical_equal(
          requests,
          @acquisition.source_acquisition_owner(source),
        ) &&
        subject.input == @acquisition.source_acquisition_source_index(source) &&
        assessment.matches_owner(owner) &&
        assessment.matches_source(source) else {
        return None
      }
      guard @acquisition.source_acquisition_input(source)
        is @pipeline.Input(input) &&
        checked_whole_source_ports(graph, subject, input, work) is Some(ports) else {
        return None
      }
      let supply = ports[:]
      if @query.checked_ordered_source_take(assessment) is Some(take) {
        guard take.completed_prefix() is Some(prefix) else { return None }
        match
          bind_completed_source_port(graph, stage, assessment, prefix, work) {
          ForeignCompletion => return None
          InteriorCompletion =>
            return Some(
              (Supply(supply), @query.Residual(ImplementationUnavailable)),
            )
          CompletionPort(output) => {
            if !ordered_source_delivery_supported(
                graph, source_count, supply, output, work,
              ) {
              return Some(
                (Supply(supply), @query.Residual(ImplementationUnavailable)),
              )
            }
            return Some(
              (
                OrderedCandidate({ supply, output, prefix, take, }),
                assessment.stopped_by(),
              ),
            )
          }
        }
      }
      Some((Supply(supply), assessment.stopped_by()))
    }
    (@checked.KeyedRequest(binding), KeyedRead) =>
      bind_lookup_source_delivery(graph, subject, binding, work).map(delivery => {
        (delivery, @query.LookupBoundary)
      })
    _ => None
  }
}

///|
/// Apply the v0.0.3 completion scope after verifying the original Source and
/// both of its ports. Unsupported completion keeps the same Whole input.
fn ordered_source_delivery_supported(
  graph : CheckedDAG,
  source_count : Int32,
  supply : ArrayView[LocalInputSlot],
  output : CompletedSourcePort,
  work : Ref[Int32],
) -> Bool raise CarrierWorkStop {
  guard source_count == 1 &&
    supply.length() == 1 &&
    ordered_source_output_stop(supply, output, work) is None &&
    !graph_program_has_effects(graph) else {
    return false
  }
  for stage in 0..<graph.stage_tasks.length() {
    carrier_work(work)
    guard graph.stage_tasks[stage].get(0).bind(task => graph.owners.get(task))
      is Some(owner) else {
      return false
    }
    let prepared = @lower.bound_preparation(owner)
    for step in 0..<@pipeline.step_count(@lower.pipeline(prepared)) {
      carrier_work(work)
      guard @lower.node_at(prepared, step) is Some(node) else { return false }
      if @lower.payload(node) is (@lower.Infer(_) | @lower.Serialize(_)) {
        return false
      }
    }
  }
  true
}

///|
/// Both ports have already matched the nominal Source and their checked
/// positions. An ordered receipt can replace only its own receiving Task.
fn ordered_source_output_stop(
  supply : ArrayView[LocalInputSlot],
  output : CompletedSourcePort,
  work : Ref[Int32],
) -> @query.SourceDecisionStop? raise CarrierWorkStop {
  carrier_work(work, amount=supply.length())
  if supply.all(port => port.consumer == output.task) {
    None
  } else {
    Some(Residual(ImplementationUnavailable))
  }
}

///|
/// A captured Task borrows the original Query result even when its authored
/// Stage continues beyond that result. A Task with a checked terminal port
/// still requires the exact same target.
fn bind_query_source_port(
  graph : CheckedDAG,
  stage : Int32,
  assessment : @query.CheckedSourcePushdown,
  prefix : @query.CompletedPrefix,
  work : Ref[Int32],
) -> CompletedSourcePort? raise CarrierWorkStop {
  guard checked_source_completion_port(graph, stage, assessment, prefix, work)
    is Some(port) &&
    (
      graph_stage_target_task(graph, stage, port.target) == Some(port.task) ||
      (graph.is_capture_task(port.task) && graph.targets[port.task] is None)
    ) else {
    return None
  }
  Some(port)
}

///|
priv enum SourceCompletionBinding {
  ForeignCompletion
  InteriorCompletion
  CompletionPort(CompletedSourcePort)
}

///|
fn bind_completed_source_port(
  graph : CheckedDAG,
  stage : Int32,
  assessment : @query.CheckedSourcePushdown,
  prefix : @query.CompletedPrefix,
  work : Ref[Int32],
) -> SourceCompletionBinding raise CarrierWorkStop {
  guard checked_source_completion_port(graph, stage, assessment, prefix, work)
    is Some(port) else {
    return ForeignCompletion
  }
  let { task, target, .. } = port
  if graph_stage_target_task(graph, stage, target) == Some(task) {
    return CompletionPort(port)
  }
  // A verified operation can precede this Task's real output. No ordered
  // receipt can complete the Task if it still owes those operations.
  let terminal = match graph.targets[task] {
    Some(_) as selected => selected
    None =>
      @lower.preparation_output_target(
        @lower.bound_preparation(graph.owners[task]),
      )
  }
  if terminal is Some(@pipeline.Step(last)) &&
    last > prefix.at_receipt &&
    graph_stage_target_task(graph, stage, @pipeline.Step(last)) == Some(task) {
    return InteriorCompletion
  }
  ForeignCompletion
}

///|
fn checked_source_completion_port(
  graph : CheckedDAG,
  stage : Int32,
  assessment : @query.CheckedSourcePushdown,
  prefix : @query.CompletedPrefix,
  work : Ref[Int32],
) -> CompletedSourcePort? raise CarrierWorkStop {
  let step = prefix.at_receipt
  guard graph_stage_operation_task(graph, stage, step) is Some(task) &&
    assessment.matches_owner(graph.owners[task]) else {
    return None
  }
  for chain_index, original in assessment.original_unary_steps() {
    carrier_work(work)
    if original == step {
      return Some({ task, target: @pipeline.Step(step), chain_index, })
    }
  }
  None
}

///|
fn bind_lookup_source_delivery(
  graph : CheckedDAG,
  subject : @checked.SourceExecutionSubject,
  binding : @checked.KeyedExecution,
  work : Ref[Int32],
) -> SourceDelivery? raise CarrierWorkStop {
  guard checked_lookup_receiving_coordinate(graph, subject, binding)
    is Some((task, step, source_input)) else {
    return None
  }
  carrier_work(work, amount=graph.task_inputs[task].length())
  guard lookup_source_receiving_port(graph, task, step, source_input)
    is Some({ input, operation_input, .. }) else {
    return None
  }
  let facts = @acquisition.keyed_rows_facts(
    @acquisition.lookup_bounds_rows(binding.bounds),
  )
  guard @acquisition.keyed_facts_at(facts, binding.index) is Some(facts) &&
    physical_equal(@acquisition.keyed_source_join(facts), binding.join) &&
    checked_source_port(
      graph, subject, task, source_input, input, operation_input, work,
    )
    is Some(port) else {
    return None
  }
  Some(Lookup(port, binding, facts))
}

///|
/// One authored Lookup coordinate for planning and the physical binder.
fn checked_lookup_receiving_coordinate(
  graph : CheckedDAG,
  subject : @checked.SourceExecutionSubject,
  binding : @checked.KeyedExecution,
) -> (Int32, Int32, Int32)? {
  let identity = @checked.source_identity(graph.program)
  let stage = subject.stage
  let step = @acquisition.keyed_join_step(binding.join)
  guard physical_equal(subject.owner, identity) &&
    binding.stage == stage &&
    subject.input == @acquisition.keyed_join_input(binding.join) &&
    @context.program_identity_stage_requests(identity, stage) is Some(requests) &&
    @acquisition.pipeline_request_at(requests, subject.input)
    is Some(@acquisition.Keyed(mode, request)) &&
    subject.request is @acquisition.Keyed(original_mode, original_request) &&
    physical_equal(mode, original_mode) &&
    physical_equal(request, original_request) &&
    physical_equal(@acquisition.keyed_join_request(binding.join), request) &&
    @checked.unit_pipeline(graph.program, stage) is Some(pipeline) &&
    graph_stage_operation_task(graph, stage, step) is Some(task) &&
    @pipeline.step_at(pipeline, step) is Some(join) &&
    join.operation
    is @pipeline.Join(right=@pipeline.Input(source_input), checked~) &&
    physical_equal(checked, @acquisition.keyed_join_operation(binding.join)) &&
    @pipeline.lookup(
      pipeline,
      @acquisition.declaration(subject.source).input_name,
    ) ==
    Some(@pipeline.Input(source_input)) &&
    graph_task_owner(graph, task) is Some(owner) &&
    @lower.node_at(@lower.bound_preparation(owner), step) is Some(lowered) &&
    @lower.node_input_target(lowered, 0) ==
    Some(@acquisition.keyed_join_left(binding.join)) &&
    @lower.node_input_target(lowered, 1) == Some(@pipeline.Input(source_input)) else {
    return None
  }
  Some((task, step, source_input))
}

///|
/// Reuse the supplied slots emitted by the splitter. Check each Task's
/// original declarations or operation operands exactly once.
fn checked_whole_source_ports(
  graph : CheckedDAG,
  subject : @checked.SourceExecutionSubject,
  source_input : Int32,
  work : Ref[Int32],
) -> Array[LocalInputSlot]? raise CarrierWorkStop {
  let stage = subject.stage
  guard graph.stage_tasks.get(stage) is Some(tasks) else { return None }
  let mut previous = -1
  for task in tasks {
    carrier_work(work)
    if previous != task {
      carrier_work(work, amount=graph.task_inputs[task].length())
    }
    previous = task
  }
  let slots = stage_declared_source_ports(graph, stage, source_input).collect()
  for port in slots {
    guard checked_source_port(
        graph,
        subject,
        port.consumer,
        source_input,
        port.input,
        port.operation_input,
        work,
      )
      is Some(_) else {
      return None
    }
  }
  for slot in graph.supplied_slots {
    carrier_work(work)
    if slot.source_input != source_input {
      continue
    }
    carrier_work(work, amount=tasks.length())
    if !tasks.contains(slot.consumer) {
      continue
    }
    carrier_work(work, amount=slots.length())
    if !slots.any(original => physical_equal(original, slot)) {
      return None
    }
  }
  guard !slots.is_empty() else { return None }
  Some(slots)
}

///|
fn checked_source_port(
  graph : CheckedDAG,
  subject : @checked.SourceExecutionSubject,
  consumer : Int32,
  source_input : Int32,
  input : Int32,
  operation_input : (Int32, Int32)?,
  work : Ref[Int32],
) -> LocalInputSlot? raise CarrierWorkStop {
  let origin = match operation_input {
    Some((step, operand)) => @execution.OperationOperand(step, operand)
    None => @execution.DeclaredInput(source_input)
  }
  guard graph_task_input_origin_at(graph, consumer, input) == Some(origin) &&
    @checked.unit_input_completeness(graph.program, subject.stage, source_input)
    is Some({ binding: @checked.Source(check), .. }) &&
    physical_equal(subject, @checked.source_execution_subject(check)) else {
    return None
  }
  for edge in graph.data {
    carrier_work(work)
    if edge.consumer == consumer && edge.input == input {
      return None
    }
  }
  let mut selected = None
  for slot in graph.supplied_slots {
    carrier_work(work)
    if slot.consumer == consumer && slot.input == input {
      guard selected is None &&
        slot.source_input == source_input &&
        slot.operation_input == operation_input else {
        return None
      }
      selected = Some(slot)
    }
  }
  match selected {
    Some(_) => selected
    // The logical graph owns this input even when the physical reader has
    // not supplied any data. Binding records a port and no live ownership.
    None => Some({ consumer, input, source_input, operation_input, })
  }
}
