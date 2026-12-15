///|
#external
pub type NodeFileEffectValue

///|
#external
priv type NodeFileEffectIndex

///|
extern "js" fn node_file_effect_absent() -> NodeFileEffectValue = "() => undefined"

///|
extern "js" fn NodeFileEffectValue::missing(self : Self) -> Bool = "value => value === undefined"

///|
extern "js" fn NodeFileEffectValue::get(
  self : Self,
  key : String,
) -> NodeFileEffectValue = "(value, key) => value[key]"

///|
extern "js" fn node_file_effect_same(
  left : NodeFileEffectValue,
  right : NodeFileEffectValue,
) -> Bool = "(left, right) => left === right"

///|
extern "js" fn node_file_effect_object(value : NodeFileEffectValue) -> Bool = "value => typeof value === 'object' && value !== null"

///|
extern "js" fn node_file_effect_callable(value : NodeFileEffectValue) -> Bool = "value => typeof value === 'function'"

///|
extern "js" fn node_file_effect_truthy(value : NodeFileEffectValue) -> Bool = "value => Boolean(value)"

///|
extern "js" fn node_file_effect_token() -> NodeFileEffectValue = "() => Object.freeze({})"

///|
extern "js" fn node_file_effect_index() -> NodeFileEffectIndex = "() => new Map()"

///|
extern "js" fn node_file_effect_weak_index() -> NodeFileEffectIndex = "() => new WeakMap()"

///|
extern "js" fn select_node_file_effect_run(
  index : NodeFileEffectIndex,
  key : NodeFileEffectValue,
  found : (NodeLocalFileEffectRun) -> NodeLocalFileEffectRun?,
  absent : () -> NodeLocalFileEffectRun?,
) -> NodeLocalFileEffectRun? = "(index, key, found, absent) => { const item = index.get(key); return item === undefined ? absent() : found(item); }"

///|
fn NodeFileEffectIndex::read_run(
  self : Self,
  key : NodeFileEffectValue,
) -> NodeLocalFileEffectRun? {
  select_node_file_effect_run(self, key, item => Some(item), () => None)
}

///|
extern "js" fn NodeFileEffectIndex::write_run(
  self : Self,
  key : NodeFileEffectValue,
  value : NodeLocalFileEffectRun,
) -> Unit = "(index, key, value) => { index.set(key, value); }"

///|
extern "js" fn select_node_file_effect_journal_run(
  index : NodeFileEffectIndex,
  key : NodeFileEffectValue,
  found : (NodeLocalFileEffectJournalRun) -> NodeLocalFileEffectJournalRun?,
  absent : () -> NodeLocalFileEffectJournalRun?,
) -> NodeLocalFileEffectJournalRun? = "(index, key, found, absent) => { const item = index.get(key); return item === undefined ? absent() : found(item); }"

///|
extern "js" fn NodeFileEffectIndex::write_journal_run(
  self : Self,
  key : NodeFileEffectValue,
  value : NodeLocalFileEffectJournalRun,
) -> Unit = "(index, key, value) => { index.set(key, value); }"

///|
extern "js" fn NodeFileEffectIndex::clear(self : Self) -> Unit = "index => index.clear()"

///|
extern "js" fn NodeFileEffectIndex::size(self : Self) -> Int32 = "index => index.size"

///|
extern "js" fn node_file_effect_natural(value : NodeFileEffectValue) -> Int32? = "value => Number.isSafeInteger(value) && value >= 0 && value <= 2147483647 ? value : undefined"

///|
extern "js" fn node_file_effect_shape_field(
  shape : NodeFileEffectValue,
  index : Int32,
) -> NodeFileEffectValue = "(shape, index) => shape['_' + index]"

///|
extern "js" fn node_file_effect_limits(
  original : NodeFileEffectValue,
  rows : Int32,
  members : Int32,
) -> NodeFileEffectValue = "(original, maxRows, maxEffects) => Object.freeze({...original, maxRows, maxEffects})"

///|
extern "js" fn node_file_effect_limit_keys(
  limits : NodeFileEffectValue,
) -> FixedArray[String] = "limits => Object.keys(limits)"

///|
extern "js" fn node_file_effect_recovered(
  facts : NodeFileEffectValue,
) -> NodeFileEffectValue = "facts => facts.recovered ?? facts"

///|
extern "js" fn node_file_effect_identity(
  facts : NodeFileEffectValue,
) -> NodeFileEffectValue = "facts => facts.identity ?? facts.requestIdentity"

///|
priv struct NodeLocalFileEffectRun {
  prepared : NodeFileEffectValue
  request_id : String
  definition_wire : String
  original : NodeFileEffectValue
  limits : NodeFileEffectValue
}

///|
priv struct NodeLocalFileEffectJournalRun {
  original : NodeFileEffectValue
  require_current : () -> Unit
}

///|
pub struct NodeLocalFileEffectOwner {
  priv runs : NodeFileEffectIndex
  priv mut originals : NodeFileEffectIndex
  priv journal_runs : NodeFileEffectIndex
}

///|
#export_name("clientOwnNodeLocalFileEffectRuns")
pub fn client_own_node_local_file_effect_runs() -> NodeLocalFileEffectOwner {
  {
    runs: node_file_effect_index(),
    originals: node_file_effect_weak_index(),
    journal_runs: node_file_effect_weak_index(),
  }
}

///|
#export_name("clientRetireNodeLocalFileEffectRuns")
pub fn client_retire_node_local_file_effect_runs(
  owner : NodeLocalFileEffectOwner,
) -> Unit {
  owner.runs.clear()
  owner.originals = node_file_effect_weak_index()
}

///|
fn fail_node_local_file_effect(code : String) -> Unit {
  @node_journal.abort_write(@node_journal.coded_error(code))
}

///|
#export_name("clientKeepNodeLocalFileEffectJournalRun")
pub fn client_keep_node_local_file_effect_journal_run(
  owner : NodeLocalFileEffectOwner,
  installed : Bool,
  original : NodeFileEffectValue,
  require_current : () -> Unit,
) -> Unit {
  if installed {
    let prepared = original.get("prepared")
    if !node_file_effect_object(prepared) {
      fail_node_local_file_effect("ForeignInstalledLocalFileEffectRun")
      return
    }
    owner.journal_runs.write_journal_run(prepared, {
      original,
      require_current,
    })
  }
}

///|
pub(all) struct NodeLocalFileEffectPorts {
  project_current : () -> Unit
  publication_current : () -> Unit
  request_id : (NodeFileEffectValue) -> String
  definition_wire : (NodeFileEffectValue) -> String
  authority_scope : (NodeFileEffectValue) -> String
  bind : (NodeFileEffectValue, NodeFileEffectValue, NodeFileEffectValue) -> NodeFileEffectValue
  base_limits : () -> NodeFileEffectValue
  plan_shape_available : () -> Bool
  read_shape : (NodeFileEffectValue) -> NodeFileEffectValue
}

///|
fn NodeLocalFileEffectOwner::assert_original(
  self : Self,
  original : NodeFileEffectValue,
  project_current : () -> Unit,
  publication_current : () -> Unit,
) -> NodeLocalFileEffectRun? {
  project_current()
  publication_current()
  let retained : NodeLocalFileEffectRun? = self.originals.read_run(original)
  guard retained is Some(run) &&
    self.runs.read_run(run.prepared) is Some(selected) &&
    physical_equal(run, selected) else {
    fail_node_local_file_effect("ForeignInstalledLocalFileEffectRun")
    return None
  }
  retained
}

///|
#export_name("clientCheckNodeLocalFileEffectRun")
pub fn client_check_node_local_file_effect_run(
  owner : NodeLocalFileEffectOwner,
  original : NodeFileEffectValue,
  project_current : () -> Unit,
  publication_current : () -> Unit,
) -> Unit {
  owner.assert_original(original, project_current, publication_current)
  |> ignore
}

///|
#export_name("clientNodeLocalFileEffectRunLimits")
pub fn client_node_local_file_effect_run_limits(
  owner : NodeLocalFileEffectOwner,
  original : NodeFileEffectValue,
  project_current : () -> Unit,
  publication_current : () -> Unit,
) -> NodeFileEffectValue {
  owner
  .assert_original(original, project_current, publication_current)
  .map(run => run.limits)
  .unwrap_or(node_file_effect_absent())
}

///|
fn project_node_file_effect_limits(
  ports : NodeLocalFileEffectPorts,
  runtime : NodeFileEffectValue,
  prepared : NodeFileEffectValue,
  identity : NodeFileEffectValue,
  managed : NodeFileEffectValue,
) -> NodeFileEffectValue {
  let base = (ports.base_limits)()
  if managed.missing() {
    return base
  }
  guard node_file_effect_same(managed.get("runtime"), runtime) &&
    node_file_effect_same(managed.get("prepared"), prepared) &&
    node_file_effect_same(managed.get("request"), identity) &&
    !node_file_effect_truthy(managed.get("closed")) &&
    node_file_effect_callable(managed.get("controlConstruction")) &&
    (ports.plan_shape_available)() else {
    fail_node_local_file_effect("ForeignInstalledLocalFileEffectRun")
    return node_file_effect_absent()
  }
  let shape = (ports.read_shape)(managed)
  let rows = node_file_effect_shape_field(shape, 0)
  let bounded_rows = node_file_effect_natural(rows)
  guard (rows.missing() || bounded_rows is Some(_)) &&
    node_file_effect_natural(node_file_effect_shape_field(shape, 1))
    is Some(members) &&
    members >= 1 else {
    fail_node_local_file_effect("InstalledLocalFileEffectResourcesUnavailable")
    return node_file_effect_absent()
  }
  let maximum_rows = bounded_rows
    .map(count => {
      Int64::min(2147483647L, count.to_int64() * members.to_int64()).to_int()
    })
    .unwrap_or(2147483647)
  node_file_effect_limits(base, maximum_rows, members)
}

///|
#export_name("clientBindNodeLocalFileEffectRun")
pub fn client_bind_node_local_file_effect_run(
  owner : NodeLocalFileEffectOwner,
  facts : NodeFileEffectValue,
  runtime : NodeFileEffectValue,
  scope : String,
  ports : NodeLocalFileEffectPorts,
) -> NodeFileEffectValue {
  (ports.project_current)()
  (ports.publication_current)()
  let actual = node_file_effect_recovered(facts)
  let prepared = actual.get("prepared")
  let allowed = actual.get("allowed")
  let definition = actual.get("definition")
  let identity = node_file_effect_identity(actual)
  guard !prepared.missing() &&
    !allowed.missing() &&
    !definition.missing() &&
    !identity.missing() else {
    fail_node_local_file_effect("InstalledLocalFileEffectResourcesUnavailable")
    return node_file_effect_absent()
  }
  let request_id = (ports.request_id)(identity)
  let definition_wire = (ports.definition_wire)(definition)
  let journal = select_node_file_effect_journal_run(
    owner.journal_runs,
    prepared,
    item => Some(item),
    () => None,
  )
  guard (ports.authority_scope)(identity) == scope &&
    journal is Some(selected) &&
    node_file_effect_same(selected.original.get("identity"), identity) &&
    node_file_effect_same(selected.original.get("allowed"), allowed) &&
    node_file_effect_same(selected.original.get("definition"), definition) else {
    fail_node_local_file_effect("ForeignInstalledLocalFileEffectRun")
    return node_file_effect_absent()
  }
  (selected.require_current)()
  (ports.bind)(prepared, allowed, definition) |> ignore
  let limits = project_node_file_effect_limits(
    ports,
    runtime,
    prepared,
    identity,
    facts.get("managedEffect"),
  )
  let existing : NodeLocalFileEffectRun? = owner.runs.read_run(prepared)
  let original = match existing {
    Some(run) => {
      guard run.request_id == request_id &&
        run.definition_wire == definition_wire &&
        node_file_effect_limit_keys(limits).all(key => {
          node_file_effect_same(limits.get(key), run.limits.get(key))
        }) else {
        fail_node_local_file_effect("ForeignInstalledLocalFileEffectRun")
        return node_file_effect_absent()
      }
      run.original
    }
    None => {
      if owner.runs.size() == 4096 {
        fail_node_local_file_effect("InstalledLocalFileEffectRunLimit")
      }
      let original = node_file_effect_token()
      let retained : NodeLocalFileEffectRun = {
        prepared,
        request_id,
        definition_wire,
        original,
        limits,
      }
      owner.runs.write_run(prepared, retained)
      owner.originals.write_run(original, retained)
      original
    }
  }
  owner.assert_original(
    original,
    ports.project_current,
    ports.publication_current,
  )
  |> ignore
  original
}
