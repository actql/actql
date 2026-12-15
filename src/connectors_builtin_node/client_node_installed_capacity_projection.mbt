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
