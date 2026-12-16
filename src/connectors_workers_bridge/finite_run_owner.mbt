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
  execution : WorkersFiniteExecutionOwner,
) -> Unit = "(references, setup, execution) => { references.set(setup, execution); }"

///|
extern "js" fn lookup_execution(
  references : ExecutionReferences,
  setup : WorkersFiniteJsValue,
  some : (WorkersFiniteExecutionOwner) -> WorkersFiniteExecutionOwner?,
  none : () -> WorkersFiniteExecutionOwner?,
) -> WorkersFiniteExecutionOwner? =
  #|(references, setup, some, none) => {
  #|  const execution = references.get(setup);
  #|  return execution === undefined ? none() : some(execution);
  #|}

///|
fn find_execution(
  references : ExecutionReferences,
  setup : WorkersFiniteJsValue,
) -> WorkersFiniteExecutionOwner? {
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
priv struct WorkersFiniteExecutionOwner {
  authorization : WorkersFiniteJsValue
  mut started : Bool
}

///|
pub struct WorkersFiniteRunOwner {
  priv preparations : PreparationReferences
  priv mut definition_cid : String?
  priv executions : ExecutionReferences
}

///|
#export_name("workersFiniteRunOwner")
pub fn workers_finite_run_owner() -> WorkersFiniteRunOwner {
  {
    preparations: new_preparation_references(),
    definition_cid: None,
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
  if !finite_identity_is_string(identity) || identity.is_empty() {
    finite_type_error("InvalidWorkersFiniteInstallation")
  }
  if owner.definition_cid is Some(prior) {
    finite_type_error(
      if prior == identity {
        "WorkersFiniteRunAlreadyOpened"
      } else {
        "InvalidWorkersFiniteInstallation"
      },
    )
  }
  owner.definition_cid = Some(identity)
  let setup = open()
  register_execution(owner.executions, setup, { authorization, started: false, })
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
      if original.started {
        finite_type_error("WorkersFiniteExecutionAlreadyStarted")
      }
      original.started = true
    }
    _ => finite_type_error("InvalidWorkersFiniteInstallation")
  }
}
