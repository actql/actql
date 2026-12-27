///|
#cfg(target="js")
test "Runtime borrows the exact Check Environment on each original Journal Read" {
  let base = @host.client_local_product_assets().environment
  let selected = runtime_operator_fixture(
    runtime_with_explicit_relation_ceiling(base, "100000"),
  )
  let foreign = runtime_operator_fixture(
    runtime_with_explicit_relation_ceiling(base, "100001"),
  )
  let changed_members = runtime_operator_fixture(
    selected.replace(
      old="\"command_contracts\":[]",
      new="\"command_contracts\":[{}]",
    ),
  )
  let read = fn(text : String) raise {
    guard @json.parse(text) is Object(fields) &&
      fields.get("evidence_bundle_cid") is Some(String(cid)) &&
      fields.get("host_policy_profile") is Some(Object(policy)) else {
      fail("Expected a selected Check Environment and policy")
    }
    (
      @host.admit_client_check_environment_wire(text, cid).unwrap(),
      policy.get("capacity").unwrap(),
    )
  }
  let (checked, capacity) = read(selected)
  let (changed_policy, other_capacity) = read(foreign)
  let (changed_inventory, _) = read(changed_members)

  let (path, sources, _) = funded_adoption_settings_fixture()
  let root = open_private_host_test_root(path~)
  let name = "environment.json"
  let previous = root.inspect_file_generation(name).unwrap().unwrap()
  root.reclaim_file_generation(name, previous).unwrap()
  let original = @utf8.encode(selected)
  let initial_generation = local_adoption_write(root, name, original).unwrap()
  root.close().unwrap()

  for fresh in [true, false] {
    with_funded_adoption_settings(path, sources, fresh, (journal, open_issue) => {
      assert_true(open_issue is None)
      let outcome = journal
        .with_original_read(host => {
          let file = host.session.settings.files
            .iter()
            .find_first(file => file.name == name)
            .unwrap()
          (
            journal.selected_configuration_in_original_read(name) is Ok(body) &&
            body == original &&
            file.generation == initial_generation,
            local_runtime_check_environment_is_original(checked, file),
            local_runtime_check_environment_is_original(changed_policy, file),
            local_runtime_check_environment_is_original(changed_inventory, file),
            local_runtime_checked_capacity_matches(checked, capacity),
            local_runtime_checked_capacity_matches(checked, other_capacity),
            local_runtime_checked_capacity_matches(changed_inventory, capacity),
          )
        })
        .unwrap()
      assert_eq(outcome, (true, true, false, false, true, false, true))
    })
  }
}
