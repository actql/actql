///|
pub fn materialized_work_limit(selected : Int32?) -> Int32 {
  selected.unwrap_or(2147483647)
}

///|
#derive(Eq, Debug)
pub(all) struct ValueLimits {
  max_nodes : Int32
  max_text_bytes : Int32
  max_depth : Int32
  max_work : Int32
}

///|
#derive(Eq, Debug)
pub(all) struct ValueUsage {
  nodes : Int32
  text_bytes : Int32
  work : Int32
}

///|
#derive(Eq, Debug)
pub(all) enum CaptureIssue {
  InvalidCaptureLimits
  CaptureLimit
  NotValuesNode
  MissingParameter(String)
  InvalidCheckedRow
  NotRelationInput
  NotRelationOutput
  ScopedInputNotImplemented
  ConditionalInputRequiresPresence
  InputValue(Int32, @admitted.Issue)
  ClosedCapture
  ForeignCheckedValue(Int32, Int32)
  // Only a typed scalar length refusal whose strictly smaller bound is work.
  CaptureWorkLimit(Int32)
  // The bounded UTF8 probe proves only that demand exceeds this remaining
  // allowance. It does not scan again to invent a complete required length.
  CaptureWorkRefusal(Int32, Int32)
}

///|
#derive(Eq, Debug)
pub(all) enum CaptureOrigin {
  ValuesNode(Int32)
  SuppliedInput(Int32)
}

///|
priv struct ValueBudget {
  limits : ValueLimits
  mut nodes : Int32
  mut text : Int32
  mut work : Int32
  mut external_work : Int32
  mut retention : WorkspaceGrowth?
  after_reservation : (() -> Bool)?
  mut retention_funded : Int64
  mut storage_nodes : Int32
  mut reference_wire_nodes : Int64
  mut storage_text : Int32
  mut storage_bytes : Int64
  // Only a schema-proved reference-free managed receipt discards each payload
  // row. Semantic counters remain cumulative; this marks its physical scratch.
  mut row_scratch_start : (Int32, Int32)?
  mut row_scratch_peak : Int64
  mut row_scratch_storage : Int64
}

///|
fn value_budget(
  limits : ValueLimits,
  after_reservation~ : (() -> Bool)? = None,
) -> Result[ValueBudget, CaptureIssue] {
  if limits.max_nodes < 0 ||
    limits.max_text_bytes < 0 ||
    limits.max_depth < 0 ||
    limits.max_work < 0 {
    Err(InvalidCaptureLimits)
  } else {
    Ok({
      limits,
      nodes: 0,
      text: 0,
      work: 0,
      external_work: 0,
      retention: None,
      after_reservation,
      retention_funded: 0L,
      storage_nodes: 0,
      reference_wire_nodes: 0L,
      storage_text: 0,
      storage_bytes: 0L,
      row_scratch_start: None,
      row_scratch_peak: 0L,
      row_scratch_storage: 0L,
    })
  }
}

///|
fn remaining_value_work(b : ValueBudget) -> Int32 {
  b.limits.max_work - b.work - b.external_work
}

///|
fn charge_external_value_work(b : ValueBudget, units : Int32) -> Bool {
  if units < 0 || units > remaining_value_work(b) {
    return false
  }
  b.external_work += units
  true
}

///|
fn charge_node(
  b : ValueBudget,
  depth : Int32,
  storage~ : Int64? = None,
) -> Bool {
  match storage {
    None => charge_node_work(b, depth)
    Some(bytes) => charge_stored_node(b, depth, bytes)
  }
}

///|
fn charge_node_work(b : ValueBudget, depth : Int32) -> Bool {
  if depth > b.limits.max_depth ||
    b.nodes >= b.limits.max_nodes ||
    remaining_value_work(b) < 1 {
    return false
  }
  b.nodes += 1
  b.work += 1
  true
}

///|
fn charge_stored_node(b : ValueBudget, depth : Int32, bytes : Int64) -> Bool {
  if !charge_node_work(b, depth) {
    return false
  }
  b.storage_nodes += 1
  b.storage_bytes += bytes
  true
}

///|
fn charge_text(
  b : ValueBudget,
  text : String,
  accounted~ : Bool = false,
) -> Bool {
  let available = Int32::min(
    b.limits.max_text_bytes - b.text,
    remaining_value_work(b),
  )
  guard @scalar.utf8_length_within(text, available) is Some(size) else {
    return false
  }
  debit_measured_text(b, text, accounted, size)
  true
}

///|
fn debit_measured_text(
  b : ValueBudget,
  text : String,
  accounted : Bool,
  size : Int32,
) -> Unit {
  b.text += size
  b.work += size
  b.storage_text += size
  if !accounted {
    b.storage_bytes += estimated_text_storage_bytes(text.length())
  }
}

///|
/// Preserve the original single UTF-8 admission and successful debit. A work
/// diagnosis is available only when that original LimitExceeded selected the
/// strictly smaller work allowance. Ties, malformed input and text stay generic.
fn charge_text_issue(
  b : ValueBudget,
  text : String,
  accounted~ : Bool = false,
) -> CaptureIssue? {
  let text_remaining = b.limits.max_text_bytes - b.text
  let work_remaining = remaining_value_work(b)
  let available = Int32::min(text_remaining, work_remaining)
  match @scalar.admit_utf8_length(text, available) {
    Ok(size) => {
      debit_measured_text(b, text, accounted, size)
      None
    }
    Err(@scalar.LimitExceeded) if work_remaining < text_remaining =>
      Some(CaptureWorkRefusal(b.limits.max_work, work_remaining))
    Err(_) => Some(CaptureLimit)
  }
}

///|
priv enum MeasureFrame {
  Read(@admitted.Value, Int32)
  ArrayNext(@admitted.FrozenArray[@admitted.Value], Int32, Int32)
  ObjectNext(@admitted.FrozenArray[(String, @admitted.Value)], Int32, Int32)
}

///|
/// O(depth) traversal space, no elements() copies or UTF-8 output allocation.
/// Counts logical occurrences even when immutable backing values are shared.
fn measure(value : @admitted.Value, depth : Int32, b : ValueBudget) -> Bool {
  // These admitted scalars have a single node charge and no content to visit.
  match value {
    @admitted.Null
    | @admitted.Boolean(_)
    | @admitted.Number(_)
    | @admitted.Signed64(_) =>
      return charge_stored_node(
        b,
        depth,
        estimated_admitted_value_storage_bytes(value),
      )
    _ => ()
  }
  let stack = [Read(value, depth)]
  while stack.pop() is Some(frame) {
    match frame {
      Read(value, depth) => {
        let storage = estimated_admitted_value_storage_bytes(value)
        if value is @admitted.JsonData(_) {
          b.storage_bytes += storage
        } else if !charge_stored_node(b, depth, storage) {
          return false
        }
        match value {
          @admitted.JsonData(payload) => stack.push(Read(payload, depth))
          @admitted.Null
          | @admitted.Boolean(_)
          | @admitted.Number(_)
          | @admitted.Signed64(_) => ()
          @admitted.Text(s) | @admitted.Date(s) | @admitted.Timestamp(s) =>
            if !charge_text(b, s, accounted=true) {
              return false
            }
          @admitted.Binary(bytes) =>
            if !charge_text(b, @admitted.bytes_wire_text(bytes), accounted=true) {
              return false
            }
          @admitted.Decimal(d) =>
            if !charge_text(b, d.coefficient, accounted=true) {
              return false
            }
          @admitted.Array(items) => {
            if @admitted.element_count(items) > b.limits.max_nodes - b.nodes {
              return false
            }
            if @admitted.element_count(items) > 0 {
              if depth >= b.limits.max_depth {
                return false
              }
              stack.push(ArrayNext(items, 0, depth + 1))
            }
          }
          @admitted.Object(items) => {
            if @admitted.element_count(items) > b.limits.max_nodes - b.nodes {
              return false
            }
            if @admitted.element_count(items) > 0 {
              if depth >= b.limits.max_depth {
                return false
              }
              stack.push(ObjectNext(items, 0, depth + 1))
            }
          }
          @admitted.Vector(items) => {
            let count = @admitted.element_count(items)
            if count > b.limits.max_nodes - b.nodes ||
              count > remaining_value_work(b) ||
              (count > 0 && depth >= b.limits.max_depth) {
              return false
            }
            b.nodes += count
            b.storage_nodes += count
            b.work += count
          }
          @admitted.Reference(reference) =>
            if !@admitted.reference_available(reference) ||
              !charge_text(
                b,
                @admitted.reference_wire(reference),
                accounted=true,
              ) {
              return false
            }
        }
      }
      ArrayNext(items, index, depth) =>
        if @admitted.element_at(items, index) is Some(child) {
          if index + 1 < @admitted.element_count(items) {
            stack.push(ArrayNext(items, index + 1, depth))
          }
          stack.push(Read(child, depth))
        }
      ObjectNext(items, index, depth) =>
        if @admitted.element_at(items, index) is Some((name, child)) {
          if !charge_text(b, name) {
            return false
          }
          if index + 1 < @admitted.element_count(items) {
            stack.push(ObjectNext(items, index + 1, depth))
          }
          stack.push(Read(child, depth))
        }
    }
  }
  true
}

///|
priv enum SteppedMeasureFrame {
  SteppedRead(@admitted.Value, Int32)
  SteppedScalar(Int64)
  SteppedText(String)
  SteppedTextNext(String, Int32)
  SteppedArrayNext(@admitted.FrozenArray[@admitted.Value], Int32, Int32)
  SteppedObjectNext(
    @admitted.FrozenArray[(String, @admitted.Value)],
    Int32,
    Int32,
  )
}

///|
priv struct SteppedValueMeasure {
  frames : Array[SteppedMeasureFrame]
  workspace : RowWorkspace
  mut workspace_failed : Bool
  mut reference_unavailable : Bool
}

///|
priv enum SteppedMeasurePoll {
  SteppedMeasureContinue
  SteppedMeasureComplete
  SteppedMeasureLimit
  SteppedMeasureWorkspaceLimit
}

///|
fn push_stepped_measure(
  cursor : SteppedValueMeasure,
  frame : SteppedMeasureFrame,
) -> Bool {
  if !reserve_slots(cursor.workspace, 1) {
    cursor.workspace_failed = true
    return false
  }
  cursor.frames.push(frame)
  true
}

///|
fn start_stepped_measure_result(
  value : Value,
  workspace : RowWorkspace,
) -> SteppedValueMeasure? {
  if !reserve_slots(workspace, 1) {
    return None
  }
  let frame = match value {
    Captured(value) => SteppedRead(value, 2)
    Text(text) => SteppedText(text)
    Null | Boolean(_) | Number(_) =>
      SteppedScalar(estimated_runtime_value_storage_bytes(value))
  }
  Some({
    frames: [frame],
    workspace,
    workspace_failed: false,
    reference_unavailable: false,
  })
}

///|
// Only the same operation's completed, empty cursor may begin another value.
// Each active frame still owns a live workspace slot before it is appended.
fn restart_completed_stepped_measure(
  cursor : SteppedValueMeasure,
  value : Value,
) -> Bool {
  if !cursor.frames.is_empty() || cursor.workspace_failed {
    return false
  }
  if !reserve_slots(cursor.workspace, 1) {
    cursor.workspace_failed = true
    return false
  }
  cursor.reference_unavailable = false
  cursor.frames.push(
    match value {
      Captured(value) => SteppedRead(value, 2)
      Text(text) => SteppedText(text)
      Null | Boolean(_) | Number(_) =>
        SteppedScalar(estimated_runtime_value_storage_bytes(value))
    },
  )
  true
}

///|
fn clear_stepped_measure(cursor : SteppedValueMeasure) -> Unit {
  release_slots(cursor.workspace, cursor.frames.length())
  cursor.frames.clear()
}

///|
// Share the finite UTF-16 walk; each owner keeps its own existing charges.
fn step_bounded_text_measure(
  text : String,
  position : Int32,
  charge : (Int32) -> Bool,
) -> Int32? {
  let mut index = position
  let end = position + Int32::min(64, text.length() - position)
  while index < end {
    let unit = text[index].to_int()
    let mut units = 1
    let width = if unit < 0x80 {
      1
    } else if unit < 0x800 {
      2
    } else if unit >= 0xd800 && unit <= 0xdbff {
      if index + 1 >= text.length() {
        return None
      }
      let trailing = text[index + 1].to_int()
      if trailing < 0xdc00 || trailing > 0xdfff {
        return None
      }
      units = 2
      4
    } else if unit >= 0xdc00 && unit <= 0xdfff {
      return None
    } else {
      3
    }
    if !charge(width) {
      return None
    }
    index += units
  }
  Some(index)
}

///|
fn charge_stepped_measure_text(
  text : String,
  position : Int32,
  budget : ValueBudget,
) -> Int32? {
  step_bounded_text_measure(text, position, width => {
    if width > budget.limits.max_text_bytes - budget.text ||
      width > remaining_value_work(budget) {
      false
    } else {
      budget.text += width
      budget.work += width
      budget.storage_text += width
      true
    }
  })
}

///|
fn step_stepped_measure_text(
  cursor : SteppedValueMeasure,
  text : String,
  position : Int32,
  budget : ValueBudget,
) -> Bool {
  guard charge_stepped_measure_text(text, position, budget) is Some(index) else {
    return false
  }
  index == text.length() ||
  push_stepped_measure(cursor, SteppedTextNext(text, index))
}

///|
fn step_stepped_measure_text_start(
  cursor : SteppedValueMeasure,
  text : String,
  budget : ValueBudget,
) -> Bool {
  let available = Int32::min(
    budget.limits.max_text_bytes - budget.text,
    remaining_value_work(budget),
  )
  if text.length() > available {
    return false
  }
  if text.length() <= 64 {
    charge_text(budget, text, accounted=true)
  } else {
    push_stepped_measure(cursor, SteppedTextNext(text, 0))
  }
}

///|
priv enum SteppedAdmittedValueCharge {
  MeasuredAdmittedValue
  MeasureAdmittedText(String)
  MeasureReferenceText(String)
  DescendAdmittedJson(@admitted.Value)
  DescendAdmittedArray(@admitted.FrozenArray[@admitted.Value])
  DescendAdmittedObject(@admitted.FrozenArray[(String, @admitted.Value)])
  AdmittedMeasureLimit
  AdmittedReferenceUnavailable
}

///|
fn charge_stepped_admitted_text(
  budget : ValueBudget,
  text : String,
  reference~ : Bool = false,
) -> SteppedAdmittedValueCharge {
  if text.length() <= 64 {
    if charge_text(budget, text, accounted=true) {
      MeasuredAdmittedValue
    } else {
      AdmittedMeasureLimit
    }
  } else if reference {
    MeasureReferenceText(text)
  } else {
    MeasureAdmittedText(text)
  }
}

///|
/// Charge the admitted node and select any borrowed data that still needs
/// advancing. Semantic depth excludes a JSON transport wrapper. The caller
/// determines whether the children are measured or emitted in its own cursor.
fn charge_stepped_admitted_value(
  budget : ValueBudget,
  value : @admitted.Value,
  depth : Int32,
) -> SteppedAdmittedValueCharge {
  let storage = estimated_admitted_value_storage_bytes(value)
  if value is @admitted.JsonData(payload) {
    budget.storage_bytes += storage
    return DescendAdmittedJson(payload)
  }
  if !charge_stored_node(budget, depth, storage) {
    return AdmittedMeasureLimit
  }
  match value {
    @admitted.Null
    | @admitted.Boolean(_)
    | @admitted.Number(_)
    | @admitted.Signed64(_) => MeasuredAdmittedValue
    @admitted.Text(text) | @admitted.Date(text) | @admitted.Timestamp(text) =>
      charge_stepped_admitted_text(budget, text)
    @admitted.Binary(bytes) =>
      charge_stepped_admitted_text(budget, @admitted.bytes_wire_text(bytes))
    @admitted.Decimal(decimal) =>
      charge_stepped_admitted_text(budget, decimal.coefficient)
    @admitted.Array(items) => {
      let count = @admitted.element_count(items)
      if count == 0 {
        MeasuredAdmittedValue
      } else if count <= budget.limits.max_nodes - budget.nodes &&
        depth < budget.limits.max_depth {
        DescendAdmittedArray(items)
      } else {
        AdmittedMeasureLimit
      }
    }
    @admitted.Object(items) => {
      let count = @admitted.element_count(items)
      if count == 0 {
        MeasuredAdmittedValue
      } else if count <= budget.limits.max_nodes - budget.nodes &&
        depth < budget.limits.max_depth {
        DescendAdmittedObject(items)
      } else {
        AdmittedMeasureLimit
      }
    }
    @admitted.Vector(items) => {
      let count = @admitted.element_count(items)
      if count > budget.limits.max_nodes - budget.nodes ||
        count > remaining_value_work(budget) ||
        (count > 0 && depth >= budget.limits.max_depth) {
        AdmittedMeasureLimit
      } else {
        budget.nodes += count
        budget.storage_nodes += count
        budget.work += count
        MeasuredAdmittedValue
      }
    }
    @admitted.Reference(reference) =>
      if @admitted.reference_available(reference) {
        // Each reference costs one semantic value. Its retained wire can
        // expand into several encoder nodes during the same bounded traversal.
        budget.reference_wire_nodes += @admitted.reference_wire_nodes(reference).to_int64() -
          1L
        charge_stepped_admitted_text(
          budget,
          @admitted.reference_wire(reference),
          reference=true,
        )
      } else {
        AdmittedReferenceUnavailable
      }
    @admitted.JsonData(_) => MeasuredAdmittedValue
  }
}

///|
fn advance_stepped_measure_result(
  cursor : SteppedValueMeasure,
  budget : ValueBudget,
) -> SteppedMeasurePoll {
  guard cursor.frames.pop() is Some(frame) else {
    return SteppedMeasureComplete
  }
  release_slots(cursor.workspace, 1)
  let valid = match frame {
    SteppedScalar(storage) => charge_stored_node(budget, 2, storage)
    SteppedText(text) =>
      charge_stored_node(budget, 2, estimated_text_storage_bytes(text.length())) &&
      step_stepped_measure_text_start(cursor, text, budget)
    SteppedTextNext(text, index) =>
      step_stepped_measure_text(cursor, text, index, budget)
    SteppedRead(value, depth) =>
      match charge_stepped_admitted_value(budget, value, depth) {
        MeasuredAdmittedValue => true
        MeasureAdmittedText(text) | MeasureReferenceText(text) =>
          step_stepped_measure_text_start(cursor, text, budget)
        DescendAdmittedJson(payload) =>
          push_stepped_measure(cursor, SteppedRead(payload, depth))
        DescendAdmittedArray(items) =>
          push_stepped_measure(cursor, SteppedArrayNext(items, 0, depth + 1))
        DescendAdmittedObject(items) =>
          push_stepped_measure(cursor, SteppedObjectNext(items, 0, depth + 1))
        AdmittedMeasureLimit => false
        AdmittedReferenceUnavailable => {
          cursor.reference_unavailable = true
          false
        }
      }
    SteppedArrayNext(items, index, depth) =>
      if @admitted.element_at(items, index) is Some(child) {
        (
          index + 1 >= @admitted.element_count(items) ||
          push_stepped_measure(
            cursor,
            SteppedArrayNext(items, index + 1, depth),
          )
        ) &&
        push_stepped_measure(cursor, SteppedRead(child, depth))
      } else {
        false
      }
    SteppedObjectNext(items, index, depth) =>
      if @admitted.element_at(items, index) is Some((name, child)) {
        budget.storage_bytes += estimated_text_storage_bytes(name.length())
        (
          index + 1 >= @admitted.element_count(items) ||
          push_stepped_measure(
            cursor,
            SteppedObjectNext(items, index + 1, depth),
          )
        ) &&
        push_stepped_measure(cursor, SteppedRead(child, depth)) &&
        step_stepped_measure_text_start(cursor, name, budget)
      } else {
        false
      }
  }
  if !valid {
    if cursor.workspace_failed {
      SteppedMeasureWorkspaceLimit
    } else {
      SteppedMeasureLimit
    }
  } else if cursor.frames.is_empty() {
    SteppedMeasureComplete
  } else {
    SteppedMeasureContinue
  }
}
