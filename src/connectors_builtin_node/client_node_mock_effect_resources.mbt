///|
#export_name("clientOwnNodeMockEffectRuns")
pub fn client_own_node_mock_effect_runs() -> @mock_effect.MockEffectRunOwner {
  @mock_effect.mock_effect_run_owner()
}

///|
#export_name("clientInstallNodeMockEffectObservation")
pub fn client_install_node_mock_effect_observation(
  owner : @mock_effect.MockEffectRunOwner,
  observation : @mock_effect.MockEffectValue,
) -> Unit {
  owner.install_observation(observation)
}

///|
#export_name("clientRetireNodeMockEffectRuns")
pub fn client_retire_node_mock_effect_runs(
  owner : @mock_effect.MockEffectRunOwner,
) -> Unit {
  owner.retire()
}

///|
#export_name("clientRetainNodeMockEffectRun")
pub fn client_retain_node_mock_effect_run(
  owner : @mock_effect.MockEffectRunOwner,
  facts : @mock_effect.MockEffectValue,
  project_current : () -> Unit,
  publication_current : () -> Unit,
  bind : (
    @mock_effect.MockEffectValue,
    @mock_effect.MockEffectValue,
    @mock_effect.MockEffectValue,
  ) -> @mock_effect.MockEffectValue,
) -> Unit {
  owner.retain_if_installed(facts, project_current, publication_current, bind)
}

///|
#export_name("clientBindNodeMockEffectRun")
pub fn client_bind_node_mock_effect_run(
  owner : @mock_effect.MockEffectRunOwner,
  facts : @mock_effect.MockEffectValue,
  project_current : () -> Unit,
  publication_current : () -> Unit,
  bind : (
    @mock_effect.MockEffectValue,
    @mock_effect.MockEffectValue,
    @mock_effect.MockEffectValue,
  ) -> @mock_effect.MockEffectValue,
) -> @mock_effect.MockEffectValue {
  owner.bind_run(facts, project_current, publication_current, bind)
}

///|
#export_name("clientCheckNodeMockEffectRun")
pub fn client_check_node_mock_effect_run(
  owner : @mock_effect.MockEffectRunOwner,
  original : @mock_effect.MockEffectValue,
  project_current : () -> Unit,
  publication_current : () -> Unit,
) -> Unit {
  owner.require_current(original, project_current, publication_current)
}

///|
#export_name("clientNodeMockEffectRunLimits")
pub fn client_node_mock_effect_run_limits(
  owner : @mock_effect.MockEffectRunOwner,
  original : @mock_effect.MockEffectValue,
  project_current : () -> Unit,
  publication_current : () -> Unit,
) -> @mock_effect.MockEffectValue {
  owner.limits(original, project_current, publication_current)
}

///|
#export_name("clientNodeMockEffectWriteReference")
pub fn client_node_mock_effect_write_reference(
  owner : @mock_effect.MockEffectRunOwner,
  original : @mock_effect.MockEffectValue,
  namespace_id : String,
  scope : String,
  identity : (@mock_effect.MockEffectValue) -> String,
) -> @mock_effect.MockEffectValue {
  owner.write_reference(original, namespace_id, scope, identity)
}

///|
#export_name("clientRequireNodeMockEffectProfile")
pub fn client_require_node_mock_effect_profile(
  selected_profiles : Int32,
  injected_effect : Bool,
) -> Unit {
  @mock_effect.require_mock_effect_profile(selected_profiles, injected_effect)
}

///|
#export_name("clientNodeMockPublicationDeferred")
pub fn client_node_mock_publication_deferred(
  is_local : Bool,
  installed_mock : Bool,
) -> Bool {
  @mock_effect.mock_publication_deferred(is_local, installed_mock)
}
