///|
#cfg(target="js")
extern "js" fn large_catalog_environment_wire(
  base : String,
  declaration : String,
  model : Bool,
  dense_member : Bool,
) -> String =
  #|(base, wire, model, denseMember) => {
  #|  const crypto = process.getBuiltinModule("node:crypto");
  #|  const encode = value => value === null || typeof value !== "object" ? JSON.stringify(value)
  #|    : Array.isArray(value) ? "[" + value.map(encode).join(",") + "]"
  #|    : "{" + Object.keys(value).sort().map(key => JSON.stringify(key) + ":" + encode(value[key])).join(",") + "}";
  #|  const cid = value => "sha256:" + crypto.createHash("sha256").update(encode(value)).digest("hex");
  #|  const members = values => values.map(value => JSON.parse(value)).sort((left, right) => cid(left).localeCompare(cid(right)));
  #|  const {evidence_bundle_cid, ...original} = JSON.parse(base);
  #|  const declaration = JSON.parse(wire);
  #|  const catalog = JSON.parse(declaration.catalog);
  #|  const contracts = [...declaration.contracts];
  #|  if (denseMember) {
  #|    const contract = {values: Array(4200).fill(0)};
  #|    contracts.push(encode(contract));
  #|    catalog.contracts.push(contract);
  #|    const {catalog_cid, ...body} = catalog;
  #|    catalog.catalog_cid = cid(body);
  #|  }
  #|  const environment = {...original, connector_catalogs: [catalog],
  #|    connector_capabilities: members(declaration.evidence_capabilities),
  #|    contract_registry: members(contracts), schema_snapshots: members(declaration.evidence_schemas),
  #|    source_views: members(declaration.view_bodies),
  #|    connector_manifest: {version: "actql-connectors/0.1", connectors: [JSON.parse(declaration.manifest_entry)]}};
  #|  if (model) environment.model_task_contracts = [{connector_id: "models/fixture"}];
  #|  return encode({...environment, evidence_bundle_cid: cid(environment)});
  #|}

///|
#cfg(target="js")
fn runtime_catalog_fixture_declaration(
  connector : String,
  columns : Int32,
) -> String {
  let schema : @rows.RowViewSpec = {
    resource: "records",
    resource_kind: "record",
    fields: Array::makei(columns, index => {
      name: "field_\{index}_" + "x".repeat(235),
      value_type: "string",
      nullable: true,
    }),
  }
  let generated = @rows.generate_row_declaration(
    connector,
    connector,
    connector + "/0.1",
    [schema],
    {
      max_bytes: 262144,
      max_nodes: 6144,
      max_depth: 20,
      max_views: 1,
      max_fields: 480,
    },
  ).unwrap()
  @rows.row_declaration_original_json(generated)
}

///|
#cfg(target="js")
test "a generated wide Source catalog borrows its exact original on warm and cold Runtime reads" {
  let connector = "wide_fixture"
  let packaged = @host.client_local_product_assets().environment
  let authored = large_catalog_environment_wire(
    packaged,
    runtime_catalog_fixture_declaration(connector, 480),
    false,
    false,
  )
  guard @json.parse(authored) is Object(fields) &&
    fields.get("evidence_bundle_cid") is Some(String(cid)) else {
    fail("Expected original catalog evidence")
  }
  let wire = @host.admit_client_check_environment_wire(authored, cid).unwrap()
  let catalog = @environment.member_at(wire, ConnectorCatalogs, 0).unwrap()
  let (bytes, _) = @environment.member_usage(catalog)
  assert_true(bytes >= 131073)
  let (path, sources, _) = funded_adoption_settings_fixture(environment_bytes=2)
  let root = open_private_host_test_root(path~)
  let name = "environment.json"
  let previous = root.inspect_file_generation(name).unwrap().unwrap()
  root.reclaim_file_generation(name, previous).unwrap()
  let body = @utf8.encode(authored)
  let generation = local_adoption_write(root, name, body).unwrap()
  root.close().unwrap()
  for fresh in [true, false] {
    with_funded_adoption_settings(path, sources, fresh, (journal, issue) => {
      check_funded_adoption_settings_read(journal, issue, [(name, body)])
      let outcome = journal
        .with_original_read(host => {
          let selected = host.session.settings.files
            .iter()
            .find_first(file => file.name == name)
            .unwrap()
          let same_original = selected.generation == generation &&
            selected.content_cid == "sha256:" + @sha.hex(body)
          journal.with_original_journal_queries((_, queries) => {
            let operations = queries.operation_access()
            let owner = if fresh { Some(wire) } else { None }
            let compare = (operations, connector) => {
              local_runtime_configured_site_projection(
                authored,
                body.length(),
                owner,
                packaged,
                operations,
                None,
                false,
                [],
                [connector],
              )
            }
            let matched = compare(operations, connector)
            let mismatched = compare(operations, "foreign-fixture")
            Ok((same_original, matched is Ok(true), mismatched is Ok(false)))
          })
        })
        .unwrap()
        .unwrap()
      assert_eq(outcome, (true, true, true))
    })
  }
}
