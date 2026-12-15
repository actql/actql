///|
#external
type NodeManagedComputeOriginal

///|
extern "js" fn NodeManagedComputeOriginal::missing(self : Self) -> Bool = "value => value === undefined"

///|
extern "js" fn NodeManagedComputeOriginal::nullish(self : Self) -> Bool = "value => value == null"

///|
extern "js" fn NodeManagedComputeOriginal::field(
  self : Self,
  key : String,
) -> Self = "(value, key) => value[key]"

///|
extern "js" fn NodeManagedComputeOriginal::set(
  self : Self,
  key : String,
  value : Self,
) -> Unit = "(target, key, value) => { target[key] = value; }"

///|
extern "js" fn NodeManagedComputeOriginal::owns(
  self : Self,
  key : String,
) -> Bool = "Object.hasOwn"

///|
extern "js" fn NodeManagedComputeOriginal::same(
  self : Self,
  other : Self,
) -> Bool = "(left, right) => left === right"

///|
extern "js" fn NodeManagedComputeOriginal::closed(self : Self) -> Bool = "run => Boolean(run.closed)"

///|
extern "js" fn NodeManagedComputeOriginal::lookup(
  self : Self,
  prepared : Self,
) -> Self = "(runs, prepared) => runs.get(prepared)"

///|
extern "js" fn NodeManagedComputeOriginal::count(self : Self) -> Int32 = "liveRuns => liveRuns.size"

///|
extern "js" fn managed_compute_prepare_keys() -> NodeManagedComputeOriginal = "() => new WeakMap()"

///|
extern "js" fn managed_compute_live_records() -> NodeManagedComputeOriginal = "() => new Set()"

///|
pub(all) struct NodeManagedRunInventory {
  runs : NodeManagedComputeOriginal
  live : NodeManagedComputeOriginal
}

///|
/// Both indexes hold the same original as the installation. The weak index
/// lets Request identity be checked without extending a Run's physical holding.
#export_name("clientNodeManagedRunInventory")
pub fn client_node_managed_run_inventory(
  record : NodeManagedComputeOriginal,
  installation : NodeManagedComputeOriginal,
) -> NodeManagedRunInventory {
  let runs = record.field("computeRuns")
  let runs = if runs.nullish() {
    let created = managed_compute_prepare_keys()
    record.set("computeRuns", created)
    created
  } else {
    runs
  }
  let live = record.field("computeLiveRuns")
  let live = if live.nullish() {
    let created = managed_compute_live_records()
    record.set("computeLiveRuns", created)
    created
  } else {
    live
  }
  installation.set("computeRuns", runs)
  { runs, live, }
}

///|
extern "js" fn managed_compute_refusal(
  code : String,
) -> NodeManagedComputeOriginal = "code => { throw Object.assign(new Error(code), {code}); }"

///|
extern "js" fn managed_compute_original_failure(
  run : NodeManagedComputeOriginal,
) -> NodeManagedComputeOriginal = "run => { throw run.failure; }"

///|
extern "js" fn managed_plan_original_fields(
  original : NodeManagedComputeOriginal,
) -> FixedArray[String] = "Object.keys"

///|
#export_name("clientNodeReuseManagedPlan")
pub fn client_node_reuse_managed_plan(
  inventory : NodeManagedRunInventory,
  prepared : NodeManagedComputeOriginal,
  expected : NodeManagedComputeOriginal,
  missing : NodeManagedComputeOriginal,
  refusal : String,
  check : (NodeManagedComputeOriginal) -> Unit,
) -> NodeManagedComputeOriginal {
  let prior = inventory.runs.lookup(prepared)
  if prior.missing() {
    if inventory.live.count() == 4096 {
      return managed_compute_refusal("InstalledComputeRunLimit")
    }
    return missing
  }
  if prior.owns("failure") {
    return managed_compute_original_failure(prior)
  }
  if prior.closed() {
    return managed_compute_refusal(refusal)
  }
  for field in managed_plan_original_fields(expected) {
    if !prior.field(field).same(expected.field(field)) {
      return managed_compute_refusal(refusal)
    }
  }
  check(prior)
  prior
}
