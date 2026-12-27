///|
#external
pub type WorkersFiniteJsValue

///|
#external
priv type PreparationReferences

///|
#external
priv type ExecutionReferences

///|
priv struct WorkersFiniteOriginalRun {
  authorization : WorkersFiniteJsValue
  mut release : (() -> Bool)?
  mut released : Bool
}

///|
extern "js" fn new_preparation_references() -> PreparationReferences = "() => new WeakSet()"

///|
extern "js" fn register_preparation(
  references : PreparationReferences,
  preparation : WorkersFiniteJsValue,
) -> Unit = "(references, preparation) => { references.add(preparation); }"

///|
extern "js" fn contains_preparation(
  references : PreparationReferences,
  preparation : WorkersFiniteJsValue,
) -> Bool = "(references, preparation) => references.has(preparation)"

///|
extern "js" fn new_execution_references() -> ExecutionReferences = "() => new WeakMap()"

///|
extern "js" fn register_execution(
  references : ExecutionReferences,
  setup : WorkersFiniteJsValue,
  original : WorkersFiniteOriginalRun,
) -> Unit = "(references, setup, original) => { references.set(setup, original); }"

///|
extern "js" fn lookup_execution(
  references : ExecutionReferences,
  setup : WorkersFiniteJsValue,
  some : (WorkersFiniteOriginalRun) -> WorkersFiniteOriginalRun?,
  none : () -> WorkersFiniteOriginalRun?,
) -> WorkersFiniteOriginalRun? =
  #|(references, setup, some, none) => {
  #|  const execution = references.get(setup);
  #|  return execution === undefined ? none() : some(execution);
  #|}

///|
fn find_execution(
  references : ExecutionReferences,
  setup : WorkersFiniteJsValue,
) -> WorkersFiniteOriginalRun? {
  lookup_execution(references, setup, execution => Some(execution), () => None)
}

///|
extern "js" fn same_finite_reference(
  current : WorkersFiniteJsValue,
  original : WorkersFiniteJsValue,
) -> Bool = "(current, original) => current === original"

///|
extern "js" fn finite_reference(value : WorkersFiniteJsValue) -> Bool = "value => value !== null && typeof value === 'object'"

///|
extern "js" fn finite_method(
  object : WorkersFiniteJsValue,
  name : String,
) -> Bool = "(object, name) => typeof object[name] === 'function'"

///|
extern "js" fn finite_protected_site(
  authorization : WorkersFiniteJsValue,
  site : String,
) -> Bool = "(authorization, site) => authorization.isProtectedSite(site) === true"

///|
extern "js" fn finite_callable(value : WorkersFiniteJsValue) -> Bool = "value => typeof value === 'function'"

///|
extern "js" fn finite_identity_is_string(value : String) -> Bool = "value => typeof value === 'string'"

///|
extern "js" fn finite_type_error(message : String) -> Unit = "message => { throw new TypeError(message); }"

///|
pub struct WorkersFiniteRunOwner {
  priv preparations : PreparationReferences
  priv start : @host.ClientInProcessRunStart
  priv executions : ExecutionReferences
}

///|
#export_name("workersFiniteRunOwner")
pub fn workers_finite_run_owner() -> WorkersFiniteRunOwner {
  {
    preparations: new_preparation_references(),
    start: @host.client_in_process_run_start(),
    executions: new_execution_references(),
  }
}

///|
#export_name("workersFiniteRememberPreparation")
pub fn workers_finite_remember_preparation(
  owner : WorkersFiniteRunOwner,
  preparation : WorkersFiniteJsValue,
) -> Unit {
  register_preparation(owner.preparations, preparation)
}

///|
fn require_protected_finite_gate(authorization : WorkersFiniteJsValue) -> Unit {
  if !finite_reference(authorization) ||
    !finite_method(authorization, "authorize") ||
    !finite_method(authorization, "cover") ||
    !finite_method(authorization, "isProtectedSite") ||
    !finite_protected_site(authorization, "in-process-default") {
    finite_type_error("WorkersFiniteProtectedAuthorizationRequired")
  }
}

///|
/// A failed open can already have charged the original Run's Ledger.
/// Reserve that Run before calling the existing checked execution owner.
#export_name("workersFiniteOpenOwnedRun")
pub fn workers_finite_open_owned_run(
  owner : WorkersFiniteRunOwner,
  preparation : WorkersFiniteJsValue,
  definition : WorkersFiniteJsValue,
  authorization : WorkersFiniteJsValue,
  identify : () -> String,
  open : () -> WorkersFiniteJsValue,
) -> WorkersFiniteJsValue {
  require_protected_finite_gate(authorization)
  if !contains_preparation(owner.preparations, preparation) ||
    !finite_reference(definition) {
    finite_type_error("InvalidWorkersFiniteInstallation")
  }
  let identity = identify()
  if !finite_identity_is_string(identity) {
    finite_type_error("InvalidWorkersFiniteInstallation")
  }
  match owner.start.reserve(identity) {
    Ok(ReserveDispatch) => ()
    Ok(ReconcileReservedDispatch) =>
      finite_type_error("WorkersFiniteRunAlreadyOpened")
    Err(_) => finite_type_error("InvalidWorkersFiniteInstallation")
  }
  let setup = open()
  register_execution(owner.executions, setup, {
    authorization,
    release: None,
    released: false,
  })
  setup
}

///|
#export_name("workersFiniteCheckUsage")
pub fn workers_finite_check_usage(
  owner : WorkersFiniteRunOwner,
  setup : WorkersFiniteJsValue,
) -> Unit {
  match find_execution(owner.executions, setup) {
    Some(_) => ()
    _ => finite_type_error("InvalidWorkersFiniteInstallation")
  }
}

///|
#export_name("workersFiniteStartOwnedRun")
pub fn workers_finite_start_owned_run(
  owner : WorkersFiniteRunOwner,
  setup : WorkersFiniteJsValue,
  authorization : WorkersFiniteJsValue,
  consumer : WorkersFiniteJsValue,
) -> Unit {
  require_protected_finite_gate(authorization)
  match find_execution(owner.executions, setup) {
    Some(original) if same_finite_reference(
        original.authorization,
        authorization,
      ) => {
      if !finite_callable(consumer) {
        finite_type_error("A scoped consumer is required")
      }
      if !owner.start.claim() {
        finite_type_error("WorkersFiniteExecutionAlreadyStarted")
      }
    }
    _ => finite_type_error("InvalidWorkersFiniteInstallation")
  }
}

///|
#export_name("workersFiniteReleaseOriginal")
pub fn workers_finite_release_original(
  owner : WorkersFiniteRunOwner,
  setup : WorkersFiniteJsValue,
) -> Bool {
  match find_execution(owner.executions, setup) {
    Some(original) if !original.released && original.release is Some(release) => {
      original.released = release()
      original.released
    }
    Some(original) => original.released
    None => false
  }
}

///|
#export_name("workersFiniteOriginalReleased")
pub fn workers_finite_original_released(
  owner : WorkersFiniteRunOwner,
  setup : WorkersFiniteJsValue,
) -> Bool {
  find_execution(owner.executions, setup)
  .map(original => original.released)
  .unwrap_or(false)
}

///|
fn finite_host_reference(
  setup : @builtin.ConfiguredComputeHost[@strategy.RunIssue],
) -> WorkersFiniteJsValue = "%identity"
