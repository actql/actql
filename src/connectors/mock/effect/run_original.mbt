///|
#external
pub type MockEffectValue

///|
#external
priv type MockEffectRunIndex

///|
extern "js" fn mock_effect_undefined() -> MockEffectValue = "() => undefined"

///|
extern "js" fn MockEffectValue::missing(self : Self) -> Bool = "value => value === undefined"

///|
extern "js" fn mock_effect_same(
  left : MockEffectValue,
  right : MockEffectValue,
) -> Bool = "(left, right) => left === right"

///|
extern "js" fn mock_effect_token() -> MockEffectValue = "() => Object.freeze({})"

///|
extern "js" fn mock_effect_resource_error(code : String) -> MockEffectValue = "code => Object.assign(new Error(code), {code})"

///|
extern "js" fn mock_effect_foreign_binding() -> MockEffectValue =
  #|() => Object.assign(new Error('ForeignInstalledMockEffectRun', {
  #|  cause: new Error('combined Mock effect readmission proof'),
  #|}), {code: 'ForeignInstalledMockEffectRun'})

///|
extern "js" fn mock_effect_throw(cause : MockEffectValue) -> Unit = "cause => { throw cause; }"

///|
extern "js" fn mock_effect_attempt(
  action : () -> Unit,
  succeeded : () -> Result[Unit, MockEffectValue],
  failed : (MockEffectValue) -> Result[Unit, MockEffectValue],
) -> Result[Unit, MockEffectValue] = " (action, succeeded, failed) => { try { action(); return succeeded(); } catch (cause) { return failed(cause); } }"

///|
extern "js" fn mock_effect_prepared(facts : MockEffectValue) -> MockEffectValue = "facts => facts.prepared"

///|
extern "js" fn mock_effect_compilation(
  facts : MockEffectValue,
) -> MockEffectValue = "facts => facts.compilation"

///|
extern "js" fn mock_effect_allowed(facts : MockEffectValue) -> MockEffectValue = "facts => facts.allowed"

///|
extern "js" fn mock_effect_definition(
  facts : MockEffectValue,
) -> MockEffectValue = "facts => facts.definition"

///|
extern "js" fn mock_effect_identity(facts : MockEffectValue) -> MockEffectValue = "facts => facts.identity"

///|
extern "js" fn mock_effect_recovered(
  facts : MockEffectValue,
) -> MockEffectValue = "facts => facts.recovered"

///|
extern "js" fn mock_effect_recovered_identity(
  facts : MockEffectValue,
) -> MockEffectValue = "facts => facts.identity ?? facts.requestIdentity"

///|
priv struct MockEffectRun {
  prepared : MockEffectValue
  compilation : MockEffectValue
  allowed : MockEffectValue
  definition : MockEffectValue
  identity : MockEffectValue
  token : MockEffectValue
  mut limits : MockEffectValue
  mut failure : MockEffectValue
}

///|
extern "js" fn mock_effect_run_index() -> MockEffectRunIndex = "() => new Map()"

///|
extern "js" fn mock_effect_original_index() -> MockEffectRunIndex = "() => new WeakMap()"

///|
extern "js" fn MockEffectRunIndex::select(
  self : Self,
  key : MockEffectValue,
  found : (MockEffectRun) -> MockEffectRun?,
  absent : () -> MockEffectRun?,
) -> MockEffectRun? = "(index, key, found, absent) => { const run = index.get(key); return run === undefined ? absent() : found(run); }"

///|
fn MockEffectRunIndex::read(
  self : Self,
  key : MockEffectValue,
) -> MockEffectRun? {
  self.select(key, run => Some(run), () => None)
}

///|
extern "js" fn MockEffectRunIndex::write(
  self : Self,
  key : MockEffectValue,
  run : MockEffectRun,
) -> Unit = "(index, key, run) => { index.set(key, run); }"

///|
extern "js" fn MockEffectRunIndex::size(self : Self) -> Int32 = "index => index.size"

///|
extern "js" fn MockEffectRunIndex::clear(self : Self) -> Unit = "index => index.clear()"

///|
extern "js" fn mock_effect_observation_valid(
  observation : MockEffectValue,
) -> Bool =
  #|observation => typeof observation.limits === 'function' &&
  #|  typeof observation.statusFor === 'function' && typeof observation.closeFor === 'function'

///|
extern "js" fn mock_effect_measure_limits(
  limits : MockEffectValue,
  observation : MockEffectValue,
  token : MockEffectValue,
) -> MockEffectValue = "(limits, observation, token) => Reflect.apply(limits, observation, [token])"

///|
extern "js" fn mock_effect_limit_method(
  observation : MockEffectValue,
) -> MockEffectValue = "observation => observation.limits"

///|
pub struct MockEffectRunOwner {
  priv runs : MockEffectRunIndex
  priv mut originals : MockEffectRunIndex
  mut observation : MockEffectValue
  mut limits : MockEffectValue
}

///|
pub fn mock_effect_run_owner() -> MockEffectRunOwner {
  {
    runs: mock_effect_run_index(),
    originals: mock_effect_original_index(),
    observation: mock_effect_undefined(),
    limits: mock_effect_undefined(),
  }
}

///|
pub fn MockEffectRunOwner::install_observation(
  self : Self,
  observation : MockEffectValue,
) -> Unit {
  if !mock_effect_observation_valid(observation) {
    mock_effect_throw(
      mock_effect_resource_error("InstalledMockEffectResourcesUnavailable"),
    )
  }
  self.observation = observation
  self.limits = mock_effect_limit_method(observation)
}

///|
pub fn MockEffectRunOwner::retire(self : Self) -> Unit {
  self.runs.clear()
  self.originals = mock_effect_original_index()
  self.observation = mock_effect_undefined()
  self.limits = mock_effect_undefined()
}

///|
fn MockEffectRunOwner::assert_original(
  self : Self,
  token : MockEffectValue,
  project_current : () -> Unit,
  publication_current : () -> Unit,
) -> MockEffectRun? {
  project_current()
  publication_current()
  let selected = self.originals.read(token)
  guard selected is Some(retained) &&
    mock_effect_same(retained.token, token) &&
    self.runs.read(retained.prepared) is Some(run) &&
    physical_equal(run, retained) else {
    mock_effect_throw(
      mock_effect_resource_error("ForeignInstalledMockEffectRun"),
    )
    return None
  }
  if !retained.failure.missing() {
    mock_effect_throw(retained.failure)
  }
  selected
}

///|
fn MockEffectRunOwner::retain(
  self : Self,
  facts : MockEffectValue,
  identity : MockEffectValue,
  project_current : () -> Unit,
  publication_current : () -> Unit,
  bind : (MockEffectValue, MockEffectValue, MockEffectValue) -> MockEffectValue,
) -> MockEffectValue {
  project_current()
  let prepared = mock_effect_prepared(facts)
  let compilation = mock_effect_compilation(facts)
  let allowed = mock_effect_allowed(facts)
  let definition = mock_effect_definition(facts)
  guard !self.observation.missing() &&
    !prepared.missing() &&
    !compilation.missing() &&
    !allowed.missing() &&
    !definition.missing() &&
    !identity.missing() else {
    mock_effect_throw(
      mock_effect_resource_error("InstalledMockEffectResourcesUnavailable"),
    )
    return mock_effect_undefined()
  }
  if self.runs.read(prepared) is Some(retained) {
    self.assert_original(retained.token, project_current, publication_current)
    |> ignore
    if !mock_effect_same(retained.compilation, compilation) ||
      !mock_effect_same(retained.allowed, allowed) ||
      !mock_effect_same(retained.definition, definition) ||
      !mock_effect_same(retained.identity, identity) {
      mock_effect_throw(
        mock_effect_resource_error("ForeignInstalledMockEffectRun"),
      )
    }
    return retained.token
  }
  if self.runs.size() == 4096 {
    mock_effect_throw(mock_effect_resource_error("InstalledMockEffectRunLimit"))
  }
  let token = mock_effect_token()
  let run = {
    prepared,
    compilation,
    allowed,
    definition,
    identity,
    token,
    limits: mock_effect_undefined(),
    failure: mock_effect_undefined(),
  }
  self.runs.write(prepared, run)
  self.originals.write(token, run)
  match
    mock_effect_attempt(
      () => {
        bind(prepared, allowed, definition) |> ignore
        run.limits = mock_effect_measure_limits(
          self.limits,
          self.observation,
          token,
        )
        self.assert_original(token, project_current, publication_current)
        |> ignore
      },
      () => Ok(()),
      cause => Err(cause),
    ) {
    Ok(_) => ()
    Err(cause) => {
      run.failure = cause
      mock_effect_throw(cause)
    }
  }
  token
}

///|
pub fn MockEffectRunOwner::retain_if_installed(
  self : Self,
  facts : MockEffectValue,
  project_current : () -> Unit,
  publication_current : () -> Unit,
  bind : (MockEffectValue, MockEffectValue, MockEffectValue) -> MockEffectValue,
) -> Unit {
  if !self.observation.missing() {
    self.retain(
      facts,
      mock_effect_identity(facts),
      project_current,
      publication_current,
      bind,
    )
    |> ignore
  }
}

///|
pub fn MockEffectRunOwner::bind_run(
  self : Self,
  facts : MockEffectValue,
  project_current : () -> Unit,
  publication_current : () -> Unit,
  bind : (MockEffectValue, MockEffectValue, MockEffectValue) -> MockEffectValue,
) -> MockEffectValue {
  let recovered = mock_effect_recovered(facts)
  if !recovered.missing() {
    return self.retain(
      recovered,
      mock_effect_recovered_identity(recovered),
      project_current,
      publication_current,
      bind,
    )
  }
  let identity = mock_effect_identity(facts)
  guard self.runs.read(mock_effect_prepared(facts)) is Some(run) &&
    mock_effect_same(run.compilation, mock_effect_compilation(facts)) &&
    mock_effect_same(run.identity, identity) else {
    mock_effect_throw(
      mock_effect_resource_error("ForeignInstalledMockEffectRun"),
    )
    return mock_effect_undefined()
  }
  self.assert_original(run.token, project_current, publication_current)
  |> ignore
  let allowed = mock_effect_allowed(facts)
  if !mock_effect_same(run.definition, mock_effect_definition(facts)) ||
    (!allowed.missing() && !mock_effect_same(run.allowed, allowed)) {
    mock_effect_throw(mock_effect_foreign_binding())
  }
  run.token
}

///|
pub fn MockEffectRunOwner::require_current(
  self : Self,
  original : MockEffectValue,
  project_current : () -> Unit,
  publication_current : () -> Unit,
) -> Unit {
  self.assert_original(original, project_current, publication_current) |> ignore
}

///|
pub fn MockEffectRunOwner::limits(
  self : Self,
  original : MockEffectValue,
  project_current : () -> Unit,
  publication_current : () -> Unit,
) -> MockEffectValue {
  guard self.assert_original(original, project_current, publication_current)
    is Some(run) &&
    !run.limits.missing() else {
    mock_effect_throw(
      mock_effect_resource_error("InstalledMockEffectResourcesUnavailable"),
    )
    return mock_effect_undefined()
  }
  run.limits
}

///|
extern "js" fn mock_effect_no_correlation() -> MockEffectValue = "() => ({})"

///|
extern "js" fn mock_effect_write_reference(
  namespace_id : String,
  scope : String,
  cid : String,
) -> MockEffectValue = "(namespaceId, authorityScopeCid, runDefinitionCid) => ({namespaceId, authorityScopeCid, runDefinitionCid})"

///|
pub fn MockEffectRunOwner::write_reference(
  self : Self,
  original : MockEffectValue,
  namespace_id : String,
  scope : String,
  identity : (MockEffectValue) -> String,
) -> MockEffectValue {
  guard self.originals.read(original) is Some(run) &&
    mock_effect_same(run.token, original) else {
    return mock_effect_no_correlation()
  }
  let result = Ref(mock_effect_no_correlation())
  mock_effect_attempt(
    () => {
      result.val = mock_effect_write_reference(
        namespace_id,
        scope,
        identity(run.definition),
      )
    },
    () => Ok(()),
    cause => Err(cause),
  )
  |> ignore
  result.val
}

///|
pub fn require_mock_effect_profile(
  selected_profiles : Int32,
  injected_effect : Bool,
) -> Unit {
  if selected_profiles != 0 || injected_effect {
    mock_effect_throw(
      mock_effect_resource_error("InstalledMockEffectProfileConflict"),
    )
  }
}

///|
pub fn mock_publication_deferred(
  is_local : Bool,
  installed_mock : Bool,
) -> Bool {
  is_local && installed_mock
}
