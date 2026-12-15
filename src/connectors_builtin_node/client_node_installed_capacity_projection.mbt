///|
#external
type NodeInstalledCapacityValue

///|
extern "js" fn NodeInstalledCapacityValue::is_array(self : Self) -> Bool = "Array.isArray"

///|
extern "js" fn NodeInstalledCapacityValue::items(
  self : Self,
) -> FixedArray[Self] = "value => value"

///|
extern "js" fn NodeInstalledCapacityValue::has_slot(
  self : Self,
  index : Int32,
) -> Bool = "(value, index) => index in value"

///|
extern "js" fn NodeInstalledCapacityValue::nonnegative_bigint(
  self : Self,
) -> Bool = "value => typeof value === 'bigint' && value >= 0n"

///|
extern "js" fn NodeInstalledCapacityValue::above_count_max(
  self : Self,
  maximum : Int32,
) -> Bool = "(value, maximum) => value > BigInt(maximum)"

///|
extern "js" fn NodeInstalledCapacityValue::count(self : Self) -> Double = "Number"

///|
extern "js" fn invalid_installed_capacity_quote() -> FixedArray[
  NodeInstalledCapacityValue,
] =
  #|() => { const code = "InvalidHostRuntimeResult"; throw Object.assign(new Error(code), {code}); }

///|
fn installed_capacity_quote_values(
  raw : NodeInstalledCapacityValue,
  model : Bool,
) -> FixedArray[NodeInstalledCapacityValue] {
  guard raw.is_array() else { return invalid_installed_capacity_quote() }
  let values = raw.items()
  let size = if model { 15 } else { 6 }
  guard values.length() == size else {
    return invalid_installed_capacity_quote()
  }
  for slot in 0..<size {
    if raw.has_slot(slot) && !values[slot].nonnegative_bigint() {
      return invalid_installed_capacity_quote()
    }
  }
  for slot in 0..<size {
    if (slot < 3 || slot >= 12) &&
      raw.has_slot(slot) &&
      values[slot].above_count_max(2147483647) {
      return invalid_installed_capacity_quote()
    }
  }
  values
}

///|
#external
type NodeInstalledRunCapacity

///|
#external
type NodeInstalledModelBudget

///|
extern "js" fn installed_run_capacity(
  planning_work : Double,
  attempts : Double,
  holdings : Double,
  transfer_bytes : NodeInstalledCapacityValue,
  retained_bytes : NodeInstalledCapacityValue,
  execution_bytes : NodeInstalledCapacityValue,
) -> NodeInstalledRunCapacity =
  #|(planningWork, attempts, holdings, transferBytes, retainedBytes, executionBytes) =>
  #|  Object.freeze({planningWork, attempts, holdings, transferBytes, retainedBytes, executionBytes})

///|
extern "js" fn installed_model_budget(
  bootstrap_retained_bytes : NodeInstalledCapacityValue,
  bootstrap_execution_bytes : NodeInstalledCapacityValue,
  read_retained_bytes : NodeInstalledCapacityValue,
  read_execution_bytes : NodeInstalledCapacityValue,
  model_retained_bytes : NodeInstalledCapacityValue,
  model_execution_bytes : NodeInstalledCapacityValue,
  max_reservations : Double,
  max_holdings : Double,
  max_delegations : Double,
) -> NodeInstalledModelBudget =
  #|(bootstrapRetainedBytes, bootstrapExecutionBytes, readRetainedBytes, readExecutionBytes,
  #| modelRetainedBytes, modelExecutionBytes, maxReservations, maxHoldings, maxDelegations) =>
  #|  Object.freeze({bootstrapRetainedBytes, bootstrapExecutionBytes, readRetainedBytes, readExecutionBytes,
  #|    modelRetainedBytes, modelExecutionBytes, maxReservations, maxHoldings, maxDelegations})

///|
fn project_installed_run_capacity(
  values : FixedArray[NodeInstalledCapacityValue],
) -> NodeInstalledRunCapacity {
  installed_run_capacity(
    values[0].count(),
    values[1].count(),
    values[2].count(),
    values[3],
    values[4],
    values[5],
  )
}

///|
#export_name("clientNodeProjectInstalledRunCapacity")
pub fn client_node_project_installed_run_capacity(
  raw : NodeInstalledCapacityValue,
  current : () -> Unit,
) -> NodeInstalledRunCapacity {
  let values = installed_capacity_quote_values(raw, false)
  current()
  project_installed_run_capacity(values)
}

///|
#export_name("clientNodeProjectInstalledModelCapacity")
pub fn client_node_project_installed_model_capacity(
  raw : NodeInstalledCapacityValue,
  current : () -> Unit,
  retain_budget : (NodeInstalledModelBudget) -> Unit,
) -> NodeInstalledRunCapacity {
  let values = installed_capacity_quote_values(raw, true)
  current()
  // The original Model retains this budget before its Run can use the quote.
  retain_budget(
    installed_model_budget(
      values[6],
      values[7],
      values[8],
      values[9],
      values[10],
      values[11],
      values[12].count(),
      values[13].count(),
      values[14].count(),
    ),
  )
  project_installed_run_capacity(values)
}

///|
extern "js" fn NodeInstalledCapacityValue::nullish(self : Self) -> Bool = "value => value == null"

///|
extern "js" fn NodeInstalledCapacityValue::fits_retained_limit(
  self : Self,
) -> Bool = "value => typeof value === 'bigint' && value >= 0n && value <= 9223372036854775807n"

///|
fn installed_retained_limits(
  raw : NodeInstalledCapacityValue,
) -> FixedArray[NodeInstalledCapacityValue] {
  guard raw.is_array() else { return invalid_installed_capacity_quote() }
  let values = raw.items()
  guard values.length() == 9 else { return invalid_installed_capacity_quote() }
  for slot in 0..<9 {
    if raw.has_slot(slot) && !values[slot].fits_retained_limit() {
      return invalid_installed_capacity_quote()
    }
  }
  for slot in 6..<9 {
    if raw.has_slot(slot) && values[slot].above_count_max(2147483647) {
      return invalid_installed_capacity_quote()
    }
  }
  values
}

///|
#external
type NodeInstalledModelPhysicalRead

///|
extern "js" fn NodeInstalledModelPhysicalRead::absent(self : Self) -> Bool = "value => value === undefined"

///|
extern "js" fn NodeInstalledModelPhysicalRead::read_retained(
  self : Self,
) -> NodeInstalledCapacityValue = "value => value.nodeInstallation.layout.retained_bytes"

///|
extern "js" fn NodeInstalledModelPhysicalRead::read_execution(
  self : Self,
) -> NodeInstalledCapacityValue = "value => value.nodeInstallation.layout.execution_bytes"

///|
extern "js" fn NodeInstalledModelPhysicalRead::model_retained(
  self : Self,
) -> NodeInstalledCapacityValue = "value => value.modelRetainedBytes"

///|
extern "js" fn NodeInstalledModelPhysicalRead::model_execution(
  self : Self,
) -> NodeInstalledCapacityValue = "value => value.modelExecutionBytes"

///|
extern "js" fn NodeInstalledModelPhysicalRead::max_reservations(
  self : Self,
  count : Double,
) -> Double = "(value, count) => Math.max(count, value.bootstrap.maxReservations)"

///|
extern "js" fn NodeInstalledModelPhysicalRead::max_holdings(
  self : Self,
  count : Double,
) -> Double = "(value, count) => Math.max(count, value.bootstrap.maxHoldings)"

///|
extern "js" fn NodeInstalledModelPhysicalRead::max_delegations(
  self : Self,
  count : Double,
) -> Double = "(value, count) => Math.max(count, value.bootstrap.maxDelegations)"

///|
extern "js" fn unavailable_installed_model_plan() -> Unit =
  #|() => { const code = "NodeManagedRunRuntimeUnavailable"; throw Object.assign(new Error(code), {code}); }

///|
pub(all) struct NodeRetainedModelCapacityPorts {
  selected_bounds : () -> NodeInstalledCapacityValue
  prepare_bounds : () -> NodeInstalledCapacityValue
  retain_bounds : (NodeInstalledCapacityValue) -> Unit
  retained_limits : () -> NodeInstalledCapacityValue
  read_installation : () -> NodeInstalledModelPhysicalRead
  capture_plan_available : () -> Bool
  source_free_plan_available : () -> Bool
  retain_budget : (NodeInstalledModelBudget) -> Unit
}

///|
#export_name("clientNodeRetainInstalledModelBudget")
pub fn client_node_retain_installed_model_budget(
  source_count : Int32,
  ports : NodeRetainedModelCapacityPorts,
) -> Unit {
  let selected = (ports.selected_bounds)()
  (ports.retain_bounds)(
    if selected.nullish() {
      (ports.prepare_bounds)()
    } else {
      selected
    },
  )
  let limits = installed_retained_limits((ports.retained_limits)())
  let physical = (ports.read_installation)()
  if physical.absent() {
    (ports.retain_budget)(
      installed_model_budget(
        limits[0],
        limits[1],
        limits[2],
        limits[3],
        limits[4],
        limits[5],
        limits[6].count(),
        limits[7].count(),
        limits[8].count(),
      ),
    )
    return
  }
  guard source_count != 2 &&
    (if source_count == 1 {
      (ports.capture_plan_available)()
    } else {
      (ports.source_free_plan_available)()
    }) else {
    return unavailable_installed_model_plan()
  }
  // The installed Node layout supplies the read and Model byte envelopes.
  // Each count must cover both the bootstrap census and the checked census.
  (ports.retain_budget)(
    installed_model_budget(
      limits[0],
      limits[1],
      physical.read_retained(),
      physical.read_execution(),
      physical.model_retained(),
      physical.model_execution(),
      physical.max_reservations(limits[6].count()),
      physical.max_holdings(limits[7].count()),
      physical.max_delegations(limits[8].count()),
    ),
  )
}

///|
#external
type NodeInstalledSourceCapacityInput

///|
extern "js" fn NodeInstalledSourceCapacityInput::views(
  self : Self,
) -> FixedArray[NodeInstalledCapacityValue] = "value => JSON.parse(value.wire).views"

///|
extern "js" fn NodeInstalledCapacityValue::source_ref(
  self : Self,
) -> NodeInstalledCapacityValue = "view => view.source_ref"

///|
extern "js" fn NodeInstalledCapacityValue::same_source_ref(
  self : Self,
  other : Self,
) -> Bool = "(left, right) => left === right"

///|
extern "js" fn NodeInstalledCapacityValue::source_ref_is_string(
  self : Self,
) -> Bool = "value => typeof value === 'string'"

///|
extern "js" fn NodeInstalledSourceCapacityInput::declaration(
  self : Self,
) -> NodeInstalledCapacityValue = "value => value.declaration"

///|
extern "js" fn NodeInstalledSourceCapacityInput::csv_transport(
  self : Self,
  source_ref : NodeInstalledCapacityValue,
) -> NodeInstalledCapacityValue = "(value, ref) => value.csvTransports[ref]"

///|
extern "js" fn NodeInstalledCapacityValue::transfer_bytes(
  self : Self,
) -> NodeInstalledCapacityValue = "value => value.transferBytes"

///|
extern "js" fn NodeInstalledCapacityValue::execution_bytes(
  self : Self,
) -> NodeInstalledCapacityValue = "value => value.executionBytes"

///|
extern "js" fn NodeInstalledSourceCapacityInput::page_bytes(
  self : Self,
) -> NodeInstalledCapacityValue = "value => BigInt(value.limits.maxPageBytes)"

///|
extern "js" fn NodeInstalledSourceCapacityInput::max_pages(
  self : Self,
) -> NodeInstalledCapacityValue = "value => BigInt(value.limits.maxPages)"

///|
extern "js" fn NodeInstalledCapacityValue::multiply_bytes(
  self : Self,
  other : Self,
) -> NodeInstalledCapacityValue = "(left, right) => left * right"

///|
extern "js" fn installed_source_byte_value(
  bytes : Int64,
) -> NodeInstalledCapacityValue = "bytes => bytes"

///|
extern "js" fn installed_source_count_is_number(value : Double) -> Bool = "value => typeof value === 'number'"

///|
#external
type NodeInstalledSourceCapacityInputs

///|
extern "js" fn installed_source_capacity_inputs(
  declarations : FixedArray[NodeInstalledCapacityValue],
  transfers : FixedArray[NodeInstalledCapacityValue],
  executions : FixedArray[NodeInstalledCapacityValue],
) -> NodeInstalledSourceCapacityInputs = "(declarations, transfers, executions) => ({declarations, transfers, executions})"

///|
extern "js" fn installed_source_preparation_mismatch() -> NodeInstalledSourceCapacityInputs =
  #|() => { const code = "InstalledSourcePreparationMismatch"; throw Object.assign(new Error(code), {code}); }

///|
#export_name("clientNodeCollectInstalledSourceCapacityInputs")
pub fn client_node_collect_installed_source_capacity_inputs(
  raw_count : Double,
  configured : Bool,
  prepare : () -> (Int32) -> NodeInstalledCapacityValue,
  sources : () -> FixedArray[NodeInstalledSourceCapacityInput],
) -> NodeInstalledSourceCapacityInputs {
  guard installed_source_count_is_number(raw_count) &&
    raw_count >= 1.0 &&
    raw_count <= 32.0 else {
    return installed_source_preparation_mismatch()
  }
  let count = raw_count.to_int()
  guard count.to_double() == raw_count else {
    return installed_source_preparation_mismatch()
  }
  let read_source_ref = prepare()
  let declarations : Array[NodeInstalledCapacityValue] = []
  let transfers : Array[NodeInstalledCapacityValue] = []
  let executions : Array[NodeInstalledCapacityValue] = []
  for stage in 0..<count {
    let source_ref = read_source_ref(stage)
    // Match the checked occurrence, retaining repeated occurrences and
    // rejecting an ambiguous installed declaration.
    let mut selected = None
    let mut matches = 0
    for source in sources() {
      for view in source.views() {
        if source_ref.same_source_ref(view.source_ref()) {
          matches += 1
          selected = Some(source)
          break
        }
      }
    }
    guard matches == 1 && selected is Some(source) else {
      return installed_source_preparation_mismatch()
    }
    declarations.push(source.declaration())
    // Mock capture reads one complete bounded document. Configured Sources
    // retain their transport quote or the existing page envelope.
    if configured {
      let transport = if source_ref.source_ref_is_string() {
        Some(source.csv_transport(source_ref))
      } else {
        None
      }
      let transfer = transport.bind(value => {
        if value.nullish() {
          None
        } else {
          Some(value.transfer_bytes())
        }
      })
      transfers.push(
        match transfer {
          Some(bytes) if !bytes.nullish() => bytes
          _ => source.max_pages().multiply_bytes(source.page_bytes())
        },
      )
      let execution = transport.bind(value => {
        if value.nullish() {
          None
        } else {
          Some(value.execution_bytes())
        }
      })
      executions.push(
        match execution {
          Some(bytes) if !bytes.nullish() => bytes
          _ => source.page_bytes()
        },
      )
    } else {
      let document_bytes = installed_source_byte_value(1048576L)
      transfers.push(document_bytes)
      executions.push(document_bytes)
    }
  }
  installed_source_capacity_inputs(
    FixedArray::from_array(declarations),
    FixedArray::from_array(transfers),
    FixedArray::from_array(executions),
  )
}

///|
extern "js" fn NodeInstalledCapacityValue::capture_kind(self : Self) -> String = "value => value.kind"

///|
extern "js" fn NodeInstalledCapacityValue::capture_capacity(
  self : Self,
) -> NodeInstalledCapacityValue = "value => value.capacity"

///|
#external
type NodeInstalledComputeQuoteInputs

///|
extern "js" fn installed_compute_quote_inputs(
  capacities : FixedArray[NodeInstalledCapacityValue],
  transfers : FixedArray[NodeInstalledCapacityValue],
  executions : FixedArray[NodeInstalledCapacityValue],
) -> NodeInstalledComputeQuoteInputs = "(capacities, transfers, executions) => ({capacities, transfers, executions})"

///|
extern "js" fn installed_whole_source_preparation_required() -> NodeInstalledComputeQuoteInputs =
  #|() => { const code = "InstalledWholeSourceRequestPreparationRequired"; throw Object.assign(new Error(code), {code}); }

///|
#export_name("clientNodeCollectInstalledComputeQuoteInputs")
pub fn client_node_collect_installed_compute_quote_inputs(
  inputs : FixedArray[NodeInstalledCapacityValue],
) -> NodeInstalledComputeQuoteInputs {
  // Whole input belongs to the original Request Plan, not the independent
  // Query-only quote. Refuse before projecting any capacity.
  for input in inputs {
    if input.capture_kind() != "query" {
      return installed_whole_source_preparation_required()
    }
  }
  let count = inputs.length()
  installed_compute_quote_inputs(
    FixedArray::makei(count, i => inputs[i].capture_capacity()),
    FixedArray::makei(count, i => inputs[i].transfer_bytes()),
    FixedArray::makei(count, i => inputs[i].execution_bytes()),
  )
}

///|
#external
type NodeInstalledSourceOccurrence

///|
extern "js" fn NodeInstalledCapacityValue::nonnegative_safe_integer(
  self : Self,
) -> Bool = "value => Number.isSafeInteger(value) && value >= 0"

///|
extern "js" fn NodeInstalledCapacityValue::is_slot(
  self : Self,
  slot : Int32,
) -> Bool = "(value, slot) => value === slot"

///|
extern "js" fn NodeInstalledCapacityValue::coordinate_at(
  self : Self,
  slot : Double,
) -> Self = "(value, slot) => value[slot]"

///|
extern "js" fn NodeInstalledCapacityValue::coordinate_missing(
  self : Self,
) -> Bool = "value => value === undefined"

///|
extern "js" fn installed_source_occurrence(
  stage : NodeInstalledCapacityValue,
  input : NodeInstalledCapacityValue,
  task : NodeInstalledCapacityValue,
) -> NodeInstalledSourceOccurrence = "(stage, input, task) => Object.freeze({stage, input, task})"

///|
extern "js" fn installed_source_occurrence_with_compute(
  stage : NodeInstalledCapacityValue,
  input : NodeInstalledCapacityValue,
  task : NodeInstalledCapacityValue,
  compute_task : NodeInstalledCapacityValue,
) -> NodeInstalledSourceOccurrence = "(stage, input, task, computeTask) => Object.freeze({stage, input, task, computeTask})"

///|
extern "js" fn installed_source_occurrence_mismatch() -> NodeInstalledSourceOccurrence =
  #|() => { const code = "InstalledSourcePreparationMismatch"; throw Object.assign(new Error(code), {code}); }

///|
#export_name("clientNodeProjectInstalledDirectSourceOccurrence")
pub fn client_node_project_installed_direct_source_occurrence(
  raw : NodeInstalledCapacityValue,
  count : () -> Double,
  slot : Double,
) -> NodeInstalledSourceOccurrence {
  guard raw.is_array() else { return installed_source_occurrence_mismatch() }
  let coordinates = raw.items()
  guard coordinates.length().to_double() == count() else {
    return installed_source_occurrence_mismatch()
  }
  for index in 0..<coordinates.length() {
    if !raw.has_slot(index) {
      continue
    }
    let coordinate = coordinates[index]
    guard coordinate.is_array() else {
      return installed_source_occurrence_mismatch()
    }
    let values = coordinate.items()
    guard values.length() == 4 && values[2].is_slot(index) else {
      return installed_source_occurrence_mismatch()
    }
    for item in 0..<4 {
      if coordinate.has_slot(item) && !values[item].nonnegative_safe_integer() {
        return installed_source_occurrence_mismatch()
      }
    }
  }
  let coordinate = raw.coordinate_at(slot)
  guard !coordinate.coordinate_missing() else {
    return installed_source_occurrence_mismatch()
  }
  let values = coordinate.items()
  if values[2].same_source_ref(values[3]) {
    installed_source_occurrence(values[0], values[1], values[2])
  } else {
    installed_source_occurrence_with_compute(
      values[0],
      values[1],
      values[2],
      values[3],
    )
  }
}
