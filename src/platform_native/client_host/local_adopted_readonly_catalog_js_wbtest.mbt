///|
#cfg(target="js")
extern "js" fn adopted_readonly_catalog_fixture(
  environments_wire : String,
) -> String =
  #|(environmentsWire) => {
  #|  const crypto = process.getBuiltinModule("node:crypto");
  #|  const encode = value => value === null || typeof value !== "object" ? JSON.stringify(value)
  #|    : Array.isArray(value) ? "[" + value.map(encode).join(",") + "]"
  #|    : "{" + Object.keys(value).sort().map(key => JSON.stringify(key) + ":" + encode(value[key])).join(",") + "}";
  #|  const cid = value => "sha256:" + crypto.createHash("sha256").update(encode(value)).digest("hex");
  #|  const sources = JSON.parse(environmentsWire).map(source => JSON.parse(source));
  #|  const {evidence_bundle_cid, ...body} = sources[0];
  #|  for (const key of ["connector_catalogs", "connector_capabilities", "contract_registry", "schema_snapshots", "source_views"]) {
  #|    body[key] = sources.flatMap(source => source[key]).sort((left, right) => cid(left).localeCompare(cid(right)));
  #|  }
  #|  body.mapping_contracts = [];
  #|  body.connector_manifest = {version: "actql-connectors/0.1",
  #|    connectors: sources.flatMap(source => source.connector_manifest.connectors).sort((left, right) => cid(left).localeCompare(cid(right)))};
  #|  return encode({...body, evidence_bundle_cid: cid(body)});
  #|}

///|
#cfg(target="js")
test "an oversized adopted read-only Site Catalog is kept without preparing Store commands" {
  let packaged = @host.client_local_product_assets().environment
  let connector = "readonly0"
  let authored = adopted_readonly_catalog_fixture(
    Json::array(
      Array::makei(6, index => {
        Json::string(
          large_catalog_environment_wire(
            packaged,
            runtime_catalog_fixture_declaration("readonly\{index}", 480),
            false,
            false,
          ),
        )
      }),
    ).stringify(),
  )
  let bytes = @utf8.encode(authored)
  guard @json.parse(authored) is Object(fields) &&
    fields.get("evidence_bundle_cid") is Some(String(evidence)) else {
    fail("Expected the fixture Environment identity")
  }
  let wire = @environment.read(
    bytes,
    evidence,
    @host.client_check_environment_wire_limits(bytes.length()),
  ).unwrap()
  let environment = @host.admit_local_relation_check_environment_from_wire(wire).unwrap()
  let file_name = "environment.json"
  assert_eq(@environment.member_count(wire, MappingContracts), 0)
  assert_true(
    @source_publication.adopted_store_catalog_extent_limits(wire) is Some(_),
  )
  let (path, sources, _) = site_runtime_operator_fixture(
    authored, connector, "{}",
  )
  let settings = row_source_policy_settings(
    "connector://readonly0/records", "operator",
  )
  with_funded_adoption_settings(path, sources, true, (journal, issue) => {
    check_funded_adoption_settings_read(journal, issue, [(file_name, bytes)])
    journal.session.operator_settings = Some(
      (settings, file_name, @environment.cid(wire)),
    )
    let (read_only, same_wire, same_contents) = journal
      .with_original_read(host => {
        let prepared = journal
          .prepare_adopted_site_catalogs_in_original_read(
            file_name, environment,
          )
          .unwrap()
        let catalog = prepared.original_catalog.unwrap()
        let read_only = prepared.store_commands is None &&
          prepared.original_registry is None
        let same_wire = physical_equal(
          @environment.contract_registry_environment(
            @environment.catalog_registry(catalog),
          ),
          wire,
        )
        let file = host.session.settings.files
          .iter()
          .find_first(file => file.name == file_name)
          .unwrap()
        journal.installed_source_check_wire = Some({
          file,
          wire,
          catalog: Some(catalog),
        })
        let received = journal
          .installed_source_catalog_in_original_read(environment)
          .unwrap()
          .unwrap()
        let same_contents = file.content_cid == "sha256:" + @sha.hex(bytes) &&
          physical_equal(received, catalog)
        (read_only, same_wire, same_contents)
      })
      .unwrap()
    assert_true(read_only)
    assert_true(same_wire)
    assert_true(same_contents)
  })
}
