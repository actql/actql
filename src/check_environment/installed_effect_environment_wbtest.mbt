///|
fn installed_effect_fixture_wire(connector : String) -> WireEnvironment {
  let preimage =
    $|{"command_contracts":[],"connector_capabilities":[],"connector_catalogs":[{"connector_id":"\{connector}","connector_version":"fixture"}],"connector_manifest":{"connectors":[{"connector":"fixture","connector_id":"\{connector}","connector_version":"fixture"}],"version":"actql-connectors/0.1"},"contract_registry":[],"host_policy_profile":{},"mapping_contracts":[],"model_task_contracts":[],"schema_snapshots":[],"source_views":[],"version":"actql-check-environment/0.1"}
  let identity = "sha256:" + @sha.hex(@utf8.encode(preimage))
  let text = preimage.replace(
    old="\"host_policy_profile\"",
    new="\"evidence_bundle_cid\":\"" + identity + "\",\"host_policy_profile\"",
  )
  read(@utf8.encode(text), identity, declaration_limits().bodies).unwrap()
}

///|
test "installed Effect projection keeps the adopted Model and existing connector on the new wire" {
  let limits = declaration_limits()
  let original = installed_effect_fixture_wire("original")
  let task = project_task_normalized("model-task:retained")
  let (text, identity, _) = project_public_model_task_environment(
    original,
    [task],
    limits,
  ).unwrap()
  let adopted = read(@utf8.encode(text), identity, limits.bodies).unwrap()
  let (seed, seed_cid) = project_installed_effect_environment(
    adopted,
    None,
    limits.bodies,
  ).unwrap()
  let seed = read(@utf8.encode(seed), seed_cid, limits.bodies).unwrap()
  assert_eq(member_count(seed, ModelTaskContracts), 0)
  assert_eq(member_count(seed, ConnectorCatalogs), 0)
  assert_true(connector_manifest(seed) is None)
  let declaration = installed_effect_fixture_wire("effect")
  let (text, identity) = project_installed_effect_environment(
    adopted,
    Some(declaration),
    limits.bodies,
  ).unwrap()
  let composite = read(@utf8.encode(text), identity, limits.bodies).unwrap()
  let manifest = check_connector_manifest(composite, limits.bodies).unwrap()
  let connectors = manifest.entries.map(entry => entry.connector_id)
  connectors.sort()
  assert_eq(connectors, ["effect", "original"])
  let tasks = check_model_tasks(composite, limits).unwrap()
  assert_true(physical_equal(model_tasks_environment(tasks), composite))
  assert_eq(
    model_task_identity(
      resolve_model_task(tasks, "model-task:retained").unwrap(),
    ).2,
    task.task_cid,
  )
  let (_, duplicate_cid) = project_installed_effect_environment(
    composite,
    Some(declaration),
    limits.bodies,
  ).unwrap()
  assert_eq(duplicate_cid, identity)
}
