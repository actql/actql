///|
pub struct ClientNodeHostInitializationFlights {
  mut journal : NodeRunRequestPromise?
  mut journal_view : NodeRunRequestValue?
  mut journal_close : NodeRunRequestValue?
  mut journal_open_values : NodeRunRequestValue?
  mut journal_close_values : NodeRunRequestValue?
  mut journal_ownership : NodeRunRequestValue?
  mut values : NodeRunRequestPromise?
  mut values_close : (() -> NodeRunRequestValue)?
  mut values_publisher : NodeRunRequestValue?
  mut compute : NodeRunRequestPromise?
  mut values_attempted : Bool
}

///|
#export_name("clientNodeHostInitializationFlightsOpen")
pub fn client_node_host_initialization_flights_open() -> ClientNodeHostInitializationFlights {
  {
    journal: None,
    journal_view: None,
    journal_close: None,
    journal_open_values: None,
    journal_close_values: None,
    journal_ownership: None,
    values: None,
    values_close: None,
    values_publisher: None,
    compute: None,
    values_attempted: false,
  }
}

///|
#export_name("clientNodeInitializeHostJournal")
pub fn client_node_initialize_host_journal(
  owner : ClientNodeHostInitializationFlights,
  prepare : () -> NodeRunRequestPromise,
) -> NodeRunRequestPromise {
  if owner.journal is Some(active) {
    return active
  }
  // Keep the same carrier even if the supplier fails.
  let promise = node_run_request_defer(prepare)
  owner.journal = Some(promise)
  promise
}

///|
#export_name("clientNodeInitializeHostValues")
pub fn client_node_initialize_host_values(
  owner : ClientNodeHostInitializationFlights,
  can_open : Bool,
  can_close : Bool,
  matches_runtime : () -> Bool,
  retain_close : () -> Unit,
  prepare : () -> NodeRunRequestPromise,
  refuse : () -> NodeRunRequestPromise,
) -> NodeRunRequestPromise {
  if !can_open || owner.values_attempted || !can_close || !matches_runtime() {
    return refuse()
  }
  // Claim both children before construction can yield.
  owner.values_attempted = true
  retain_close()
  let promise = node_run_request_defer(prepare)
  owner.values = Some(promise)
  promise
}

///|
#export_name("clientNodeInitializeHostCompute")
pub fn client_node_initialize_host_compute(
  owner : ClientNodeHostInitializationFlights,
  prepare : () -> NodeRunRequestPromise,
) -> NodeRunRequestPromise {
  if owner.compute is Some(active) {
    return active
  }
  let promise = node_run_request_defer(prepare)
  owner.compute = Some(promise)
  promise
}

///|
#export_name("clientNodeHostInitializationValuesFlight")
pub fn client_node_host_initialization_values_flight(
  owner : ClientNodeHostInitializationFlights,
  missing : NodeRunRequestValue,
) -> NodeRunRequestValue {
  match owner.values {
    Some(promise) => host_initialization_promise_value(promise)
    None => missing
  }
}

///|
extern "js" fn host_initialization_promise_value(
  promise : NodeRunRequestPromise,
) -> NodeRunRequestValue = "promise => promise"

///|
#export_name("clientNodeFinishHostJournalInitialization")
pub fn client_node_finish_host_journal_initialization(
  owner : ClientNodeHostInitializationFlights,
) -> Unit {
  owner.journal = None
  owner.journal_view = None
  owner.journal_close = None
  owner.journal_open_values = None
  owner.journal_close_values = None
  owner.journal_ownership = None
  owner.values = None
  owner.values_close = None
  owner.values_publisher = None
}

///|
extern "js" fn host_journal_field(
  object : NodeRunRequestValue,
  key : String,
) -> NodeRunRequestValue = "(object, key) => object[key]"

///|
extern "js" fn host_journal_callable(value : NodeRunRequestValue) -> Bool = "value => typeof value === 'function'"

///|
extern "js" fn host_journal_call(
  operation : NodeRunRequestValue,
  original : NodeRunRequestValue,
) -> NodeRunRequestValue = "(operation, original) => Reflect.apply(operation, original, [])"

///|
extern "js" fn host_journal_open_values(
  operation : NodeRunRequestValue,
  original : NodeRunRequestValue,
  args : NodeRunRequestValue,
) -> NodeRunRequestPromise = "(operation, original, args) => Reflect.apply(operation, original, args)"

///|
extern "js" fn host_initialization_result(
  value : NodeRunRequestValue,
) -> NodeRunRequestPromise = "value => Promise.resolve(value)"

///|
extern "js" fn host_initialization_then(
  value : NodeRunRequestValue,
  next : (NodeRunRequestValue) -> NodeRunRequestValue,
) -> NodeRunRequestPromise = "(value, next) => Promise.resolve(value).then(next)"

///|
extern "js" fn host_journal_object(value : NodeRunRequestValue) -> Bool = "value => value !== null && typeof value === 'object'"

///|
extern "js" fn host_journal_descriptor(
  object : NodeRunRequestValue,
  key : String,
) -> NodeRunRequestValue = "Object.getOwnPropertyDescriptor"

///|
extern "js" fn host_journal_owns(
  object : NodeRunRequestValue,
  key : String,
) -> Bool = "Object.hasOwn"

///|
extern "js" fn host_journal_false(value : NodeRunRequestValue) -> Bool = "value => value === false"

///|
extern "js" fn host_values_wrap_publisher(
  original : NodeRunRequestValue,
  open : () -> NodeRunRequestPromise,
) -> NodeRunRequestValue =
  #|(original, open) => Object.freeze({...original, async openPublisher() { return open(); }})

///|
#export_name("clientNodePrepareHostJournal")
pub fn client_node_prepare_host_journal(
  owner : ClientNodeHostInitializationFlights,
  prepare : () -> NodeRunRequestPromise,
  assert_current : () -> Unit,
  refuse : (String) -> NodeRunRequestValue,
) -> NodeRunRequestPromise {
  client_node_initialize_host_journal(owner, () => {
    host_initialization_then(host_initialization_promise_value(prepare()), original => {
      if host_initialization_nullish(original) {
        return refuse("HostJournalInstallationUnavailable")
      }
      // Keep the acquired original even if a method getter or currentness
      // check fails. The parent close still owns that exact acquisition.
      owner.journal_view = Some(original)
      let close = host_journal_field(original, "close")
      owner.journal_close = Some(close)
      if !host_journal_callable(close) {
        return refuse("HostJournalInstallationCleanupPending")
      }
      owner.journal_open_values = Some(
        host_journal_field(original, "openCanonicalValuesInstallation"),
      )
      owner.journal_close_values = Some(
        host_journal_field(original, "closeValuesJournal"),
      )
      owner.journal_ownership = Some(
        host_journal_field(original, "publicationOwnership"),
      )
      let current = host_journal_field(original, "assertCurrent")
      if !host_journal_callable(current) {
        return refuse("HostJournalPreparationUnavailable")
      }
      ignore(host_journal_call(current, original))
      assert_current()
      original
    })
  })
}

///|
#export_name("clientNodeHostJournalOriginal")
pub fn client_node_host_journal_original(
  owner : ClientNodeHostInitializationFlights,
  missing : NodeRunRequestValue,
) -> NodeRunRequestValue {
  owner.journal_view.unwrap_or(missing)
}

///|
#export_name("clientNodeHostJournalPublicationOwnership")
pub fn client_node_host_journal_publication_ownership(
  owner : ClientNodeHostInitializationFlights,
  refuse : (String) -> NodeRunRequestValue,
) -> NodeRunRequestValue {
  if owner.journal_view is Some(original) &&
    owner.journal_ownership is Some(publish) &&
    host_journal_callable(publish) {
    host_journal_call(publish, original)
  } else {
    refuse("HostJournalPreparationUnavailable")
  }
}

///|
#export_name("clientNodeOpenHostJournalValues")
pub fn client_node_open_host_journal_values(
  owner : ClientNodeHostInitializationFlights,
  args : NodeRunRequestValue,
  matches_runtime : () -> Bool,
  assert_current : () -> Unit,
  refuse : (String) -> NodeRunRequestValue,
) -> NodeRunRequestPromise {
  let unavailable = () => {
    host_initialization_result(refuse("HostResultPublicationUnavailable"))
  }
  guard owner.journal_view is Some(original) &&
    owner.journal_open_values is Some(open) &&
    owner.journal_close_values is Some(close) else {
    return unavailable()
  }
  client_node_initialize_host_values(
    owner,
    host_journal_callable(open),
    host_journal_callable(close),
    matches_runtime,
    () => owner.values_close = Some(() => host_journal_call(close, original)),
    () => {
      assert_current()
      host_initialization_then(
        host_initialization_promise_value(
          host_journal_open_values(open, original, args),
        ),
        values => {
          assert_current()
          host_values_wrap_publisher(values, () => {
            assert_current()
            host_initialization_then(
              host_journal_call(
                host_journal_field(values, "openPublisher"),
                values,
              ),
              publisher => {
                owner.values_publisher = Some(publisher)
                publisher
              },
            )
          })
        },
      )
    },
    unavailable,
  )
}

///|
#export_name("clientNodeCloseHostJournalValues")
pub fn client_node_close_host_journal_values(
  owner : ClientNodeHostInitializationFlights,
  refuse : (String) -> NodeRunRequestValue,
) -> NodeRunRequestValue {
  guard owner.values_close is Some(close) else {
    return canonical_host_undefined()
  }
  host_initialization_promise_value(
    host_initialization_then(close(), observation => {
      if !host_journal_false(host_journal_field(observation, "pending")) {
        return refuse("InstalledHostJournalCleanupPending")
      }
      owner.values_close = None
      owner.values_publisher = None
      canonical_host_undefined()
    }),
  )
}

///|
#export_name("clientNodeAssertHostValuesPublication")
pub fn client_node_assert_host_values_publication(
  owner : ClientNodeHostInitializationFlights,
  code : String,
  refuse : (String) -> NodeRunRequestValue,
) -> Unit {
  guard owner.values_publisher is Some(publisher) &&
    !node_run_request_missing(publisher) else {
    ignore(refuse(code))
    return
  }
  ignore(
    host_journal_call(
      host_journal_field(publisher, "authorityInScope"),
      publisher,
    ),
  )
}

///|
#export_name("clientNodeCloseHostJournal")
pub fn client_node_close_host_journal(
  owner : ClientNodeHostInitializationFlights,
  refuse : (String) -> NodeRunRequestValue,
) -> NodeRunRequestPromise {
  guard owner.journal_view is Some(original) else {
    return node_run_request_idle()
  }
  let close = match owner.journal_close {
    Some(operation) if !host_initialization_nullish(operation) => operation
    _ => {
      let operation = host_journal_field(original, "close")
      owner.journal_close = Some(operation)
      operation
    }
  }
  let pending = () => refuse("HostJournalInstallationCleanupPending")
  if !host_journal_callable(close) {
    return host_initialization_result(pending())
  }
  host_initialization_then(host_journal_call(close, original), observation => {
    if !host_journal_object(observation) {
      return pending()
    }
    let field = host_journal_descriptor(observation, "pending")
    if node_run_request_missing(field) ||
      !host_journal_owns(field, "value") ||
      !host_journal_false(host_journal_field(field, "value")) {
      return pending()
    }
    client_node_finish_host_journal_initialization(owner)
    canonical_host_undefined()
  })
}

///|
#export_name("clientNodeFinishHostComputeInitialization")
pub fn client_node_finish_host_compute_initialization(
  owner : ClientNodeHostInitializationFlights,
) -> Unit {
  owner.compute = None
}

///|
pub(all) struct NodeCanonicalHostOpen {
  retained_checkpoints : Bool
  retained_effect_root : Bool
  remote : Bool
  has_source_paths : Bool
}

///|
extern "js" fn host_initialization_nullish(value : NodeRunRequestValue) -> Bool = "value => value == null"

///|
extern "js" fn canonical_host_undefined() -> NodeRunRequestValue = "() => undefined"

///|
extern "js" fn canonical_host_text(text : String) -> NodeRunRequestValue = "text => text"

///|
extern "js" fn canonical_host_retained_source(
  source : NodeRunRequestValue,
  connection : String,
  scope : String,
) -> NodeRunRequestValue =
  #|(source, connection, httpsScope) => ({...source, profile: 'retained-checkpoints', connection, httpsScope})

///|
extern "js" fn canonical_host_standard_source(
  source : NodeRunRequestValue,
  subjects : NodeRunRequestValue,
) -> NodeRunRequestValue =
  #|(source, subjects) => ({...source, profile: 'standard', subjects})

///|
extern "js" fn canonical_host_configured_source(
  source : NodeRunRequestValue,
  scope : NodeRunRequestValue,
) -> NodeRunRequestValue =
  #|(source, httpsScope) => ({...source, profile: 'configured', httpsScope})

///|
extern "js" fn canonical_host_retain_other_scope(
  source : NodeRunRequestValue,
  scope : String,
) -> Unit = "(source, scope) => { source.retainedOtherTransportScope = scope; }"

///|
extern "js" fn canonical_host_retain_source(
  source : NodeRunRequestValue,
  scope : String,
) -> Unit = "(source, scope) => { source.retainedSourceAdoption = {authorityScopeCid: scope}; }"

///|
extern "js" fn canonical_host_copy_account(
  account : NodeRunRequestValue,
) -> NodeRunRequestValue = "account => ({...account})"

///|
extern "js" fn canonical_host_site_key(
  account : NodeRunRequestValue,
) -> NodeRunRequestValue = "account => account.siteKey"

///|
extern "js" fn canonical_host_set_site_key(
  account : NodeRunRequestValue,
  key : NodeRunRequestValue,
) -> Unit = "(account, key) => { account.siteKey = key; }"

///|
extern "js" fn canonical_host_set_authorization(
  source : NodeRunRequestValue,
  account : NodeRunRequestValue,
) -> Unit = "(source, account) => { source.currentAuthorization = account; }"

///|
#export_name("clientNodeOpenCanonicalHost")
pub fn client_node_open_canonical_host(
  input : NodeCanonicalHostOpen,
  source : NodeRunRequestValue,
  account : NodeRunRequestValue,
  scope : String,
  connection : () -> String,
  with_subjects : ((NodeRunRequestValue) -> NodeRunRequestPromise) -> NodeRunRequestPromise,
  open : (NodeRunRequestValue) -> NodeRunRequestPromise,
) -> NodeRunRequestPromise {
  if input.retained_checkpoints {
    return open(canonical_host_retained_source(source, connection(), scope))
  }
  if node_run_request_missing(account) {
    return with_subjects(subjects => {
      open(canonical_host_standard_source(source, subjects))
    })
  }
  let https_scope = if input.remote {
    canonical_host_text(scope)
  } else {
    canonical_host_undefined()
  }
  let request = canonical_host_configured_source(source, https_scope)
  if input.retained_effect_root {
    canonical_host_retain_other_scope(request, scope)
    if !input.remote && input.has_source_paths {
      canonical_host_retain_source(request, scope)
    }
  }
  let authorization = canonical_host_copy_account(account)
  let key = canonical_host_site_key(account)
  canonical_host_set_site_key(
    authorization,
    if host_initialization_nullish(key) {
      canonical_host_text("actql-remote-host")
    } else {
      key
    },
  )
  canonical_host_set_authorization(request, authorization)
  open(request)
}
