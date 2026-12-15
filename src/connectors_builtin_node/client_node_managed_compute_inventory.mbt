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
extern "js" fn NodeManagedComputeOriginal::contains(
  self : Self,
  run : Self,
) -> Bool = "(liveRuns, run) => liveRuns.has(run)"

///|
extern "js" fn NodeManagedComputeOriginal::count(self : Self) -> Int32 = "liveRuns => liveRuns.size"

///|
extern "js" fn managed_compute_prepare_keys() -> NodeManagedComputeOriginal = "() => new WeakMap()"

///|
extern "js" fn managed_compute_live_records() -> NodeManagedComputeOriginal = "() => new Set()"

///|
extern "js" fn managed_compute_keep(
  runs : NodeManagedComputeOriginal,
  live : NodeManagedComputeOriginal,
  prepared : NodeManagedComputeOriginal,
  run : NodeManagedComputeOriginal,
) -> Unit = "(runs, liveRuns, prepared, run) => { runs.set(prepared, run); liveRuns.add(run); }"

///|
extern "js" fn managed_compute_record(
  runtime : NodeManagedComputeOriginal,
  prepared : NodeManagedComputeOriginal,
  request : NodeManagedComputeOriginal,
  manager : NodeManagedComputeOriginal,
  source_profile : NodeManagedComputeOriginal,
) -> NodeManagedComputeOriginal =
  #|(runtime, prepared, request, manager, sourceProfile) => ({runtime, prepared, request, manager,
  #| sourceProfile, original: undefined, admission: undefined, value: undefined, closed: false})

///|
extern "js" fn managed_compute_refusal(
  code : String,
) -> NodeManagedComputeOriginal = "code => { throw Object.assign(new Error(code), {code}); }"

///|
extern "js" fn managed_compute_remember_failure(
  run : NodeManagedComputeOriginal,
  error : @node_journal.HostError,
) -> Unit = "(run, error) => { run.failure = error; }"

///|
extern "js" fn managed_compute_original_failure(
  run : NodeManagedComputeOriginal,
) -> NodeManagedComputeOriginal = "run => { throw run.failure; }"

///|
pub(all) struct NodeManagedComputePreparationPorts {
  assert_current : () -> Unit
  check : (NodeManagedComputeOriginal, NodeManagedComputeOriginal) -> Unit
  prepare : (NodeManagedComputeOriginal) -> NodeManagedComputeOriginal
}

///|
fn same_managed_compute_request(
  run : NodeManagedComputeOriginal,
  runtime : NodeManagedComputeOriginal,
  prepared : NodeManagedComputeOriginal,
  request : NodeManagedComputeOriginal,
  manager : NodeManagedComputeOriginal,
  profile : NodeManagedComputeOriginal,
) -> Bool {
  !run.closed() &&
  run.field("runtime").same(runtime) &&
  run.field("prepared").same(prepared) &&
  run.field("request").same(request) &&
  run.field("manager").same(manager) &&
  run.field("sourceProfile").same(profile)
}

///|
#export_name("clientNodePrepareManagedComputeWithInventory")
pub fn client_node_prepare_managed_compute_with_inventory(
  record : NodeManagedComputeOriginal,
  installation : NodeManagedComputeOriginal,
  expected_runtime : NodeManagedComputeOriginal,
  runtime : NodeManagedComputeOriginal,
  prepared : NodeManagedComputeOriginal,
  request : NodeManagedComputeOriginal,
  manager : NodeManagedComputeOriginal,
  profile : NodeManagedComputeOriginal,
  ports : NodeManagedComputePreparationPorts,
) -> NodeManagedComputeOriginal {
  guard expected_runtime.same(runtime) && !manager.missing() else {
    return managed_compute_refusal("ForeignInstalledComputePreparation")
  }
  (ports.assert_current)()
  let runs = record.field("computeRuns")
  let runs = if runs.nullish() {
    let created = managed_compute_prepare_keys()
    record.set("computeRuns", created)
    created
  } else {
    runs
  }
  // The weak Prepared index does not duplicate the live records' custody.
  let live = record.field("computeLiveRuns")
  let live = if live.nullish() {
    let created = managed_compute_live_records()
    record.set("computeLiveRuns", created)
    created
  } else {
    live
  }
  installation.set("computeRuns", runs)
  let original = runs.lookup(prepared)
  if !original.missing() {
    if original.owns("failure") {
      return managed_compute_original_failure(original)
    }
    guard same_managed_compute_request(
      original, runtime, prepared, request, manager, profile,
    ) else {
      return managed_compute_refusal("ForeignInstalledComputeRun")
    }
    let value = original.field("value")
    (ports.check)(original, value)
    if original.owns("failure") {
      return managed_compute_original_failure(original)
    }
    (ports.assert_current)()
    if original.owns("failure") {
      return managed_compute_original_failure(original)
    }
    guard record.field("computeRuns").same(runs) &&
      runs.lookup(prepared).same(original) &&
      record.field("computeLiveRuns").same(live) &&
      live.contains(original) &&
      same_managed_compute_request(
        original, runtime, prepared, request, manager, profile,
      ) &&
      original.field("value").same(value) else {
      return managed_compute_refusal("ForeignInstalledComputeRun")
    }
    return value
  }
  let run = managed_compute_record(runtime, prepared, request, manager, profile)
  guard live.count() != 4096 else {
    return managed_compute_refusal("InstalledComputeRunLimit")
  }
  managed_compute_keep(runs, live, prepared, run)
  match @node_journal.attempt(() => (ports.prepare)(run)) {
    Ok(value) => value
    Err(error) => {
      managed_compute_remember_failure(run, error)
      managed_compute_original_failure(run)
    }
  }
}
