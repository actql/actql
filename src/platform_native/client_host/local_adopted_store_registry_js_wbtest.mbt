///|
#cfg(target="js")
extern "js" fn adopted_store_registry_fixture(
  base : String,
  value : Int32,
) -> String =
  #|(base, value) => {
  #|  const crypto = process.getBuiltinModule("node:crypto");
  #|  const encode = value => value === null || typeof value !== "object" ? JSON.stringify(value)
  #|    : Array.isArray(value) ? "[" + value.map(encode).join(",") + "]"
  #|    : "{" + Object.keys(value).sort().map(key => JSON.stringify(key) + ":" + encode(value[key])).join(",") + "}";
  #|  const cid = value => "sha256:" + crypto.createHash("sha256").update(encode(value)).digest("hex");
  #|  const {evidence_bundle_cid, ...environment} = JSON.parse(base);
  #|  environment.contract_registry = Array.from({length: 60}, (_, index) => {
  #|    const body = {columns: Array(280).fill(value)};
  #|    const item = {schema: "actql.contract/0.1", id: "installed-column-" + index, version: "fixture/0.1", kind: "carrier_schema", body};
  #|    return {...item, cid: cid(item)};
  #|  }).sort((left, right) => cid(left).localeCompare(cid(right)));
  #|  environment.mapping_contracts = [{}];
  #|  return encode({...environment, evidence_bundle_cid: cid(environment)});
  #|}

///|
#cfg(target="js")
fn adopted_store_registry_fixture_environment(
  authored : String,
) -> @checked.CheckEnvironment raise {
  guard @json.parse(authored) is Object(fields) &&
    fields.get("evidence_bundle_cid") is Some(String(cid)) else {
    fail("Expected the fixture Environment CID")
  }
  @host.admit_local_relation_check_environment(authored, cid).unwrap()
}

///|
#cfg(target="js")
test "adopted Store registry borrows only the exact original from its current Read" {
  let packaged = @host.client_local_product_assets().environment
  let authored = adopted_store_registry_fixture(packaged, 1)
  let bytes = @utf8.encode(authored)
  let name = "environment.json"
  let (path, sources, _) = funded_adoption_settings_fixture(environment_bytes=2)
  let root = open_private_host_test_root(path~)
  let previous = root.inspect_file_generation(name).unwrap().unwrap()
  root.reclaim_file_generation(name, previous).unwrap()
  let generation = local_adoption_write(root, name, bytes).unwrap()
  root.close().unwrap()

  let environment = adopted_store_registry_fixture_environment(authored)
  let foreign = adopted_store_registry_fixture_environment(
    adopted_store_registry_fixture(packaged, 2),
  )
  for fresh in [true, false] {
    with_funded_adoption_settings(path, sources, fresh, (journal, issue) => {
      check_funded_adoption_settings_read(journal, issue, [(name, bytes)])
      let matched = journal
        .with_original_read(host => {
          let selected = host.session.settings.files
            .iter()
            .find_first(file => file.name == name)
            .unwrap()
          if selected.generation != generation ||
            selected.content_cid != "sha256:" + @sha.hex(bytes) {
            return false
          }
          let wire = @checked.checking_environment_wire(environment)
          let admitted = journal.prepare_adopted_store_registry_in_original_read(
            name, environment,
          )
          let substituted = journal.prepare_adopted_store_registry_in_original_read(
            name, foreign,
          )
          let missing = journal.prepare_adopted_store_registry_in_original_read(
            "missing.json", environment,
          )
          let ordinary = @environment.check_contract_registry(wire, {
            max_bytes: 1048576,
            max_nodes: 16384,
            max_depth: 32,
            max_members: 32768,
          })
          guard admitted is Ok(Some(registry)) &&
            ordinary is Err(BudgetExceeded) &&
            substituted is Err(CustodyLost) &&
            missing is Err(_) &&
            @environment.contract_registry_usage(registry).2 == 60 else {
            return false
          }
          physical_equal(
            @environment.contract_registry_environment(registry),
            wire,
          )
        })
        .unwrap()
      assert_true(matched)
    })
  }
}
