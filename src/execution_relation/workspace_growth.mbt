///|
/// An attempt-local attachment to the existing task's workspace reservation.
/// It owns no capacity or execution permission. The caller must grow that SAME
/// reservation before returning success; the original task owns all cleanup.
priv struct WorkspaceGrowth {
  initial_slots : Int32
  initial_live : Int64
  live_ceiling : Int64
  reserve : (Int64) -> Result[Unit, WorkspaceGrowthIssue]
  reserve_retained : ((Int64, Int64) -> Result[Unit, WorkspaceGrowthIssue])?
  output_origin : OutputWorkspaceOriginal?
  mut slots : Int32
  mut logical : Int64
  mut value_nodes : Int64
  mut text : Int64
  mut measured : Int64
  mut serialization_bytes : Int64
  mut funded : Int64
  mut retained_funded : Int64
  // None preserves the full prepaid output recipe. Some meters cumulative
  // retained output DATA on this same task, without returning prior charges.
  mut retained_outputs : Int64?
  mut busy : Bool
  mut failed : Bool
  mut budget_refused : Bool
}

///|
#derive(Eq, Debug)
pub(all) enum WorkspaceGrowthIssue {
  WorkspaceUnavailable
  // Only a pre-mutation byte-budget refusal may permit a smaller request.
  WorkspaceBudgetUnavailable
}

///|
fn workspace_required_bytes(
  growth : WorkspaceGrowth,
  slots : Int32,
  logical : Int64,
  value_nodes : Int64,
  text : Int64,
  measured : Int64,
  retained : Int64,
) -> Int64? {
  // The generic initial recipe already owns slots and wire for its prepaid
  // live values. Observed backing can use the unused part of that same quote.
  // Measured Text constructors retain their separate backing reservation.
  let unused_nodes = Int64::max(0L, growth.initial_live - value_nodes)
  let unused_wire = Int64::max(0L, growth.initial_live - logical)
  guard execution_capacity_inventory_add(0L, ValueNodeSlots, unused_nodes, 1)
    is Some(prepaid_nodes) &&
    execution_capacity_inventory_add(
      prepaid_nodes,
      CanonicalWireBytes,
      unused_wire,
      1,
    )
    is Some(unused_prepaid) &&
    execution_capacity_inventory_add(
      0L,
      CursorRootSlots,
      Int32::max(0, slots - growth.initial_slots).to_int64(),
      1,
    )
    is Some(slots_bytes) &&
    execution_capacity_inventory_add(
      slots_bytes,
      ValueNodeSlots,
      Int64::max(0L, value_nodes - growth.initial_live),
      1,
    )
    is Some(values_bytes) &&
    execution_capacity_inventory_add(
      values_bytes,
      CanonicalWireBytes,
      Int64::max(0L, logical - growth.initial_live),
      1,
    )
    is Some(generic) &&
    execution_capacity_inventory_add(
      generic,
      QuotedBytes,
      Int64::max(0L, measured - unused_prepaid),
      1,
    )
    is Some(working) &&
    execution_capacity_inventory_add(working, QuotedBytes, text, 1)
    is Some(transient) &&
    execution_capacity_inventory_add(transient, QuotedBytes, retained, 1)
    is Some(output) &&
    checked_preparation_add_product(output, growth.serialization_bytes, 1L)
    is Some(extra) else {
    return None
  }
  Some(extra)
}

///|
let workspace_slot_bytes : Int64 = execution_capacity_unit_bytes(
  CursorRootSlots,
)

///|
let workspace_node_bytes : Int64 = execution_capacity_unit_bytes(ValueNodeSlots)

///|
let workspace_wire_bytes : Int64 = execution_capacity_unit_bytes(
  CanonicalWireBytes,
)

///|
let workspace_quoted_bytes : Int64 = execution_capacity_unit_bytes(QuotedBytes)

///|
let workspace_funding_safe_count : Int64 = 9223372036854775807L /
  (
    workspace_slot_bytes +
    workspace_node_bytes +
    workspace_wire_bytes +
    4L * workspace_quoted_bytes
  )

///|
// Ignore prepaid credit when proving that the existing reservation is enough.
// Keep every term, including the unused prepaid subtotal in the exact quote,
// representable. Larger inputs still use the original checked calculation.
fn workspace_already_funded(
  growth : WorkspaceGrowth,
  slots : Int32,
  logical : Int64,
  value_nodes : Int64,
  text : Int64,
  measured : Int64,
  retained : Int64,
) -> Bool {
  if growth.initial_slots < 0 ||
    growth.initial_live < 0L ||
    growth.initial_live > workspace_funding_safe_count ||
    slots.to_int64() > workspace_funding_safe_count ||
    logical > workspace_funding_safe_count ||
    value_nodes > workspace_funding_safe_count ||
    text > workspace_funding_safe_count ||
    measured > workspace_funding_safe_count ||
    retained > workspace_funding_safe_count ||
    growth.serialization_bytes > workspace_funding_safe_count {
    return false
  }
  let upper_bound = Int32::max(0, slots - growth.initial_slots).to_int64() *
    workspace_slot_bytes +
    Int64::max(0L, value_nodes - growth.initial_live) * workspace_node_bytes +
    Int64::max(0L, logical - growth.initial_live) * workspace_wire_bytes +
    text * workspace_quoted_bytes +
    measured * workspace_quoted_bytes +
    retained * workspace_quoted_bytes +
    growth.serialization_bytes * workspace_quoted_bytes
  upper_bound <= growth.funded
}

///|
fn grow_workspace_slots(
  growth : WorkspaceGrowth,
  slots : Int32,
  after_reservation : (() -> Bool)?,
) -> Bool {
  // This changes only the count backed by the task's prepaid structural
  // slots. The new and previous structural contributions are both zero.
  // Initial scalar usage is zero. Other live usage can increase only through
  // grow_workspace and release can only make the exact request smaller.
  if !growth.failed &&
    !growth.busy &&
    growth.slots >= 0 &&
    growth.slots <= growth.initial_slots &&
    slots >= 0 &&
    slots <= growth.initial_slots &&
    growth.initial_live >= 0L &&
    growth.initial_live <= workspace_funding_safe_count &&
    growth.logical >= 0L &&
    growth.value_nodes >= 0L &&
    growth.text >= 0L &&
    growth.measured >= 0L {
    growth.slots = slots
    true
  } else {
    grow_workspace(growth, slots, growth.logical, after_reservation~)
  }
}

///|
fn grow_workspace(
  growth : WorkspaceGrowth,
  slots : Int32,
  logical : Int64,
  value_nodes~ : Int64? = None,
  text~ : Int64? = None,
  measured~ : Int64? = None,
  retained~ : Int64? = None,
  after_reservation~ : (() -> Bool)? = None,
  quote~ : (WorkspaceGrowth, Int32, Int64, Int64, Int64, Int64, Int64) -> Int64? = workspace_required_bytes,
) -> Bool {
  let value_nodes = value_nodes.unwrap_or(growth.value_nodes)
  let text = text.unwrap_or(growth.text)
  let measured = measured.unwrap_or(growth.measured)
  let requested_retained = retained
  let retained = requested_retained.unwrap_or(
    growth.retained_outputs.unwrap_or(0L),
  )
  if growth.failed ||
    growth.busy ||
    slots < 0 ||
    logical < 0L ||
    value_nodes < 0L ||
    text < 0L ||
    measured < 0L ||
    retained < growth.retained_outputs.unwrap_or(0L) {
    growth.failed = true
    return false
  }
  let retained_covered = growth.reserve_retained is None ||
    retained <= growth.retained_funded
  let extra = if retained_covered &&
    workspace_already_funded(
      growth, slots, logical, value_nodes, text, measured, retained,
    ) {
    // A covered request only needs the existing threshold for the decision
    // below. An increase still uses the exact demand.
    growth.funded
  } else {
    guard quote(growth, slots, logical, value_nodes, text, measured, retained)
      is Some(extra) else {
      growth.failed = true
      return false
    }
    extra
  }
  if extra > growth.funded || !retained_covered {
    // Fund a bounded page, not every small row. This is spare backing on the
    // same original task, not extra semantic permission or spent usage.
    let remainder = extra % 16384L
    let spare = if growth.retained_outputs is Some(_) &&
      remainder != 0L &&
      extra < growth.live_ceiling {
      Int64::min(16384L - remainder, growth.live_ceiling - extra)
    } else {
      0L
    }
    let minimum = Int64::max(extra, growth.funded)
    let preferred = Int64::max(extra + spare, minimum)
    let minimum_retained = Int64::max(retained, growth.retained_funded)
    let remainder = minimum_retained % 16384L
    let preferred_retained = if growth.reserve_retained is Some(_) &&
      remainder != 0L &&
      minimum_retained <= 9223372036854775807L - (16384L - remainder) {
      minimum_retained + 16384L - remainder
    } else {
      minimum_retained
    }
    let reserve = fn(bytes, retained_bytes) {
      let result = match growth.reserve_retained {
        Some(reserve) => reserve(bytes, retained_bytes)
        None => (growth.reserve)(bytes)
      }
      if after_reservation is Some(check) && !check() {
        // A paid reservation stays with its original Task when its input
        // ceases to be current during the callback.
        if result is Ok(_) {
          growth.funded = bytes
          growth.retained_funded = retained_bytes
        }
        Err(WorkspaceUnavailable)
      } else {
        result
      }
    }
    growth.busy = true
    let result = reserve(preferred, preferred_retained)
    let (result, funded, retained_funded) = if result
      is Err(WorkspaceBudgetUnavailable) &&
      (preferred > minimum || preferred_retained > minimum_retained) &&
      !growth.failed {
      // The callback promises no reservation/current/resource mutation for
      // this specific refusal. Every other error is terminal, never retried.
      (reserve(minimum, minimum_retained), minimum, minimum_retained)
    } else {
      (result, preferred, preferred_retained)
    }
    growth.busy = false
    if result is Err(_) || growth.failed {
      growth.budget_refused = !growth.failed &&
        result is Err(WorkspaceBudgetUnavailable)
      growth.failed = true
      return false
    }
    growth.funded = funded
    growth.retained_funded = retained_funded
  }
  // Fund only the largest simultaneous extent. Keep the funded reservation
  // through task cleanup even when the current extent subsequently shrinks.
  if requested_retained is Some(_) &&
    growth.retained_outputs is Some(previous) &&
    retained != previous {
    growth.retained_outputs = requested_retained
  }
  growth.slots = slots
  growth.logical = logical
  growth.value_nodes = value_nodes
  growth.text = text
  growth.measured = measured
  true
}

///|
/// Attach only at actual task start, after original current/claim admission.
/// Explicit execution limits remain enforcement ceilings. This attachment
/// funds actual logical values, Text and output growth on the same Task; it
/// does not turn a selected structural workspace limit into a prepaid hint.
pub fn bind_generated_workspace_growth(
  generated : GeneratedSequence,
  limits : SequenceExecutionLimits,
  live_ceiling : Int64,
  reserve : (Int64) -> Result[Unit, WorkspaceGrowthIssue],
  meter_retained_outputs~ : Bool = false,
  reserve_retained~ : ((Int64, Int64) -> Result[Unit, WorkspaceGrowthIssue])? = None,
  prepaid_operation_slots~ : Int32? = None,
  track_output_origin~ : Bool = false,
) -> Result[GeneratedSequence, SequenceRunIssue] {
  let initial_slots = prepaid_operation_slots.unwrap_or(
    limits.rows.operation_entries,
  )
  if initial_slots < 0 ||
    initial_slots > limits.rows.operation_entries ||
    live_ceiling < 0L ||
    generated.working is Some(_) ||
    (reserve_retained is Some(_) && !meter_retained_outputs) {
    return Err(InvalidLimits)
  }
  let mut initial_live = 0L
  for context in generated.contexts {
    if !capacity_uses_fragment_step(
        generated,
        @lower.kernel_step(context.kernel),
      ) {
      continue
    }
    let selected = select_generated_sequence_step(
      generated,
      @lower.kernel_step(context.kernel),
    )
    if selected
      .map(selected => {
        bounded_leaf_fragment_capacity(selected, context, limits) is None
      })
      .unwrap_or(true) {
      initial_live = Int64::max(
        initial_live,
        context.limits.max_live_value_bytes,
      )
    }
  }
  Ok({
    ..generated,
    working: Some({
      initial_slots,
      initial_live,
      live_ceiling,
      reserve,
      reserve_retained,
      output_origin: if track_output_origin {
        Some({ token: Ref(()), })
      } else {
        None
      },
      slots: 0,
      logical: 0L,
      value_nodes: 0L,
      text: 0L,
      measured: 0L,
      serialization_bytes: 0L,
      funded: 0L,
      retained_funded: 0L,
      retained_outputs: if meter_retained_outputs {
        Some(0L)
      } else {
        None
      },
      busy: false,
      failed: false,
      budget_refused: false,
    }),
  })
}

///|
/// A byte reservation refusal survives only if the original growth finished
/// with that cause. A callback fence cannot supply the budget witness.
pub fn generated_workspace_budget_refused(sequence : GeneratedSequence) -> Bool {
  sequence.working is Some(workspace) && workspace.budget_refused
}

///|
/// Lend the started Task's reservation to its original serialization child.
/// The quote coholds the measured input with ordinary evaluation workspace.
/// Keeping it on the attachment also covers the Content owner's return.
pub fn fund_generated_serialization_workspace(
  generated : GeneratedSequence,
  bytes : Int64,
  current : () -> Bool,
) -> Bool {
  guard generated_sequence_step_count(generated) == 1 &&
    generated_sequence_step_at(generated, 0)
    is Some(@lower.SerializationBoundary(_)) &&
    generated.working is Some(growth) &&
    bytes >= 0L &&
    !growth.busy &&
    !growth.failed &&
    growth.serialization_bytes == 0L else {
    return false
  }
  growth.serialization_bytes = bytes
  grow_workspace(
    growth,
    growth.slots,
    growth.logical,
    after_reservation=Some(current),
  ) &&
  current()
}

///|
/// Project a checked component segment onto the current task sequence. The
/// selected task supplies its own narrowed limits, numeric ports, and
/// workspace attachment. The previously checked segment supplies only its
/// original contained coordinates and output selection.
pub fn borrow_generated_component_workspace(
  current : GeneratedSequence,
  segment : GeneratedSequence,
  prepaid_model_prefix~ : Bool = false,
) -> GeneratedSequence? {
  let owner = generated_sequence_owner(current)
  let count = generated_sequence_step_count(segment)
  guard current.working is Some(_) &&
    segment.working is None &&
    physical_equal(owner, generated_sequence_owner(segment)) &&
    physical_equal(current.contracts, segment.contracts) &&
    physical_equal(current.query_time, segment.query_time) &&
    count > 0 else {
    return None
  }
  let prefix_end = if segment.selected_steps is None &&
    segment.selected_prefix_end is None {
    // The compiler can lower the Model input only to its last Relation
    // step. It then needs no GeneratedSequence selector of its own. Bind
    // that form only at the adjacent checked Infer boundary of this Task.
    guard @lower.sequence_step(current.sequence, count)
      is Some(@lower.InferBoundary(boundary)) &&
      boundary == count &&
      @lower.node_at(@lower.bound_preparation(owner), count - 1)
      is Some(terminal) &&
      segment.retained_ids.length() == 1 &&
      segment.retained_ids[0] == @lower.node_id(terminal) else {
      return None
    }
    Some(count - 1)
  } else {
    segment.selected_prefix_end
  }
  // The separately quoted literal Model prefix paid its complete output
  // retention and working peak at Task entry. Keep the metered attachment on
  // the whole Task for Model output. Seeing a prefix alone grants no backing.
  if prepaid_model_prefix {
    guard segment.selected_steps is None &&
      prefix_end == Some(count - 1) &&
      @lower.sequence_step(current.sequence, count)
      is Some(@lower.InferBoundary(boundary)) &&
      boundary == count else {
      return None
    }
  }
  // Both selectors expose the original step coordinates in increasing
  // order. Match them without re-generating or renumbering the sequence.
  let mut selected = 0
  for index in 0..<generated_sequence_step_count(current) {
    if generated_sequence_step_index_at(current, index) ==
      generated_sequence_step_index_at(segment, selected) {
      selected += 1
      if selected == count {
        return Some({
          ..current,
          selected_steps: segment.selected_steps,
          selected_prefix_end: prefix_end,
          retained_ids: segment.retained_ids,
          working: if prepaid_model_prefix {
            None
          } else {
            current.working
          },
        })
      }
    }
  }
  None
}

///|
fn working_row_workspace(
  generated : GeneratedSequence,
  initial : Int32,
) -> RowWorkspace {
  // A Fragment's value-byte ceiling has a different subject and unit. It
  // cannot enlarge the caller's explicit per-operation entry ceiling.
  { ..row_workspace(initial), growth: generated.working, }
}

///|
// Existing output budgets supply complete cumulative usage before a row is
// transferred into persistent storage. Each budget retains its funded peak;
// all buffers compose on the same task attachment through original cleanup.
fn output_retention_required_bytes(nodes : Int32, text : Int32) -> Int64? {
  execution_capacity_inventory_add(0L, ValueNodeSlots, nodes.to_int64(), 1).bind(node_bytes => {
      execution_capacity_inventory_add(
        node_bytes,
        DecodedTextBytes,
        text.to_int64(),
        1,
      )
    },
  )
}

///|
/// Price observed occurrences and conservatively price opaque premeasured
/// occurrences whose representation is not carried by the existing input.
fn measured_output_retention_bytes(
  budget : ValueBudget,
  nodes : Int32,
  text : Int32,
) -> Int64? {
  if budget.storage_nodes > nodes || budget.storage_text > text {
    // Some transient scanners reuse the logical counters for a smaller
    // scope. A sample from a different scope cannot reduce that quote.
    return output_retention_required_bytes(nodes, text)
  }
  output_retention_required_bytes(
    nodes - budget.storage_nodes,
    text - budget.storage_text,
  ).bind(bytes => {
    checked_preparation_add_product(bytes, budget.storage_bytes, 1L)
  })
}

///|
fn mark_output_scratch_start(budget : ValueBudget) -> Unit {
  budget.row_scratch_start = Some((budget.nodes, budget.text))
  budget.row_scratch_storage = measured_output_retention_bytes(
    budget,
    budget.nodes,
    budget.text,
  ).unwrap_or(9223372036854775807L)
}

///|
fn fund_output_retention(
  budget : ValueBudget,
  nodes : Int32,
  text : Int32,
  measured~ : ValueBudget? = None,
  measured_bytes~ : Int64? = None,
) -> Bool {
  guard budget.retention is Some(growth) &&
    growth.retained_outputs is Some(total) else {
    return true
  }
  let sizing = measured.unwrap_or(budget)
  let copies = if budget.row_scratch_start is Some((start_nodes, start_text)) &&
    (start_nodes != 0 || start_text != 0) {
    2L
  } else {
    1L
  }
  let total_bytes = match measured_bytes {
    Some(bytes) => Some(bytes)
    None => measured_output_retention_bytes(sizing, nodes, text)
  }
  guard total_bytes is Some(total_bytes) &&
    total_bytes >= budget.row_scratch_storage else {
    growth.failed = true
    return false
  }
  // The first row has no previous admission-owned backing. After that,
  // Array.clear may retain the previous Native row: keep TWO largest rows,
  // including a large first row followed by a smaller one. Original producer
  // and import charges stay separate; no funded peak is returned or reset.
  let row_bytes = total_bytes - budget.row_scratch_storage
  let peak = if budget.row_scratch_start is Some(_) {
    Int64::max(row_bytes, budget.row_scratch_peak)
  } else {
    row_bytes
  }
  guard checked_preparation_add_product(0L, peak, copies) is Some(required) else {
    growth.failed = true
    return false
  }
  let required = if budget.row_scratch_start is Some(_) {
    Int64::max(required, budget.retention_funded)
  } else {
    required
  }
  guard !growth.failed &&
    !growth.busy &&
    required >= budget.retention_funded &&
    required - budget.retention_funded <= 9223372036854775807L - total else {
    growth.failed = true
    return false
  }
  let next = total + (required - budget.retention_funded)
  if !grow_workspace(
      growth,
      growth.slots,
      growth.logical,
      retained=Some(next),
      after_reservation=budget.after_reservation,
    ) {
    return false
  }
  budget.retention_funded = required
  budget.row_scratch_peak = peak
  true
}

///|
/// Identity of the exact metered output attachment. No resource handle or
/// callback is retained by this witness.
struct OutputWorkspaceOriginal {
  token : Ref[Unit]
}

///|
pub fn generated_output_workspace_original(
  sequence : GeneratedSequence,
) -> OutputWorkspaceOriginal? {
  sequence.working.bind(growth => growth.output_origin)
}

///|
pub fn same_output_workspace_original(
  left : OutputWorkspaceOriginal,
  right : OutputWorkspaceOriginal,
) -> Bool {
  physical_equal(left.token, right.token)
}
