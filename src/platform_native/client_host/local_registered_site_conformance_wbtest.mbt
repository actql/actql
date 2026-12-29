///|
#cfg(target="js")
async test "adopted issues answer the common acquisition cases" {
  check_registered_acquisition(@acquisition.issues())
}

///|
#cfg(target="js")
async test "adopted jobs answer the common acquisition cases" {
  check_registered_acquisition(@acquisition.jobs())
}

///|
#cfg(target="js")
async test "adopted statements answer the common acquisition cases" {
  check_registered_acquisition(@acquisition.statements())
}

///|
#cfg(target="js")
async test "adopted objects answer the common acquisition cases" {
  check_registered_acquisition(@acquisition.objects())
}

///|
#cfg(target="js")
async test "adopted grid answer the common acquisition cases" {
  check_registered_acquisition(@acquisition.grid())
}

///|
#cfg(target="js")
async test "adopted records answer the common acquisition cases" {
  check_registered_acquisition(@acquisition.records())
}

///|
#cfg(target="js")
async fn check_registered_acquisition(fixture : @acquisition.Case) -> Unit {
  let registration = @http_sources.installed_http_source_registration(
    @http_sources.installed_http_source_profile_version(fixture.name),
  ).unwrap()
  let (path, opening, custody) = product_staging_test_roots(
    name=fixture.name + "-conformance",
  )
  let root = local_adoption_open_private_root(
    path,
    custody,
    root_opening=opening,
  ).unwrap()
  let (journal, close, base) = open_conformance_journal(
    path,
    opening,
    root,
    fixture.connection,
    fixture.resource,
  )
  defer close()
  let environment = match fixture.store {
    Some(store) => acquisition_store_environment(store)
    None => base
  }
  let (original, account) = journal
    .with_original_read(_ => {
      let account = journal.configuration_in_original_read().unwrap()
      let fund = (r, e) => journal.fund_saved_result_read_metadata(r, e)
      let cursor = text => {
        native_local_operator_settings_cursor(Some(fund), text) catch {
          _ => abort("invalid profile")
        }
      }
      let reader = registration.reader.prepare().unwrap()
      let site_cursor = cursor(fixture.site)
      let site = @local.admit_installed_http_source_site_with_fields(
        site_cursor,
        registration.site_version,
        registration.site_fields,
        origin=reader.origin,
      ).unwrap()
      let profile_cursor = cursor(fixture.profile)
      let profile = @local.installed_http_source_profile(
        profile_cursor,
        origin_units=site.origin.length(),
      )
      let site_fields = adopted_http_source_site_field_values(
        site_cursor,
        registration.site_fields,
      )
      let files = Map([])
      if registration.selected_files is Some(select) {
        for path in select(profile).unwrap() {
          let wire = fixture.files.get(path).unwrap()
          files[path] = @local.InstalledHttpSourceSelectedFile::{
            wire,
            cursor: cursor(wire),
          }
        }
      }
      let admitted = (reader.admit)(
        {
          profile,
          origin: site.origin,
          site_fields,
          files,
          project_store_command: Some((target, mapping, project) => {
            @source_publication.prepare_adopted_published_store_command(
              environment, target, mapping, project,
            )
          }),
          fund,
        },
        { principal: "operator", site, managed_root: None, },
      ).unwrap()
      let original = finish_native_local_http_source_preparation(admitted, {
        registration,
        site,
        profile,
        profile_cursor,
        project_signer: None,
        selected_site_file: None,
        installation: None,
        principal: "operator",
        revision: registration.site_version,
        max_ca_bytes: None,
        site_fields,
        discovery_files: [],
        account: () => Ok(account),
      }).unwrap()
      (original, account)
    })
    .unwrap()
  assert_eq(original.describe.connection, fixture.connection)
  let check = @host.prepare_funded_client_project_read_check(
    base,
    [original],
    entry => {
      query_alias: "dock",
      connection: entry.describe.connection,
      declaration: entry.definition.declaration,
      short_listing_alias: false,
    },
    _ => account,
    "operator",
    _ => Ok(()),
    issue => issue,
  ).unwrap()
  check_adopted_http_acquisition(
    journal,
    original,
    check,
    fixture.resource,
    fixture.requests,
    fixture.respond,
    queries=Some(fixture.queries),
    input_format=fixture.input_format,
    whole=fixture.whole,
    score_type=fixture.score_type,
  )
}

///|
/// Restore the same published Store command and Mapping used for admission.
/// The query still borrows the reader declaration, never a synthetic Store.
#cfg(target="js")
fn acquisition_store_environment(
  store : (String, String, String),
) -> @checked.CheckEnvironment raise {
  let (original, catalog, mapping) = store
  guard @json.parse(@host.client_local_product_assets().environment)
    is Object(fields) &&
    @json.parse(original) is Object(declared) &&
    @json.parse(catalog) is Object(upload) else {
    fail("invalid published Store")
  }
  for name, value in upload {
    declared[name] = value
  }
  ignore(fields.remove("evidence_bundle_cid"))
  for
    (name, key) in [
      ("command_contracts", "command_bodies"),
      ("connector_capabilities", "evidence_capabilities"),
      ("contract_registry", "contracts"),
      ("schema_snapshots", "evidence_schemas"),
      ("source_views", "view_bodies"),
    ] {
    guard declared.get(key) is Some(Array(values)) else { fail(key) }
    let entries = []
    for value in values {
      guard value is String(wire) else { fail(key) }
      entries.push(
        ("sha256:" + @sha.hex(@utf8.encode(wire)), @json.parse(wire)),
      )
    }
    entries.sort_by((left, right) => left.0.compare(right.0))
    fields[name] = Json::array(entries.map(pair => pair.1))
  }
  guard declared.get("catalog") is Some(String(wire)) &&
    declared.get("manifest_entry") is Some(String(manifest)) else {
    fail("missing Store catalog")
  }
  fields["connector_catalogs"] = Json::array([@json.parse(wire)])
  fields["mapping_contracts"] = Json::array([@json.parse(mapping)])
  fields["connector_manifest"] = {
    "version": "actql-connectors/0.1",
    "connectors": [@json.parse(manifest)],
  }
  let body = @canonical.from_json(
    Json::object(fields),
    100000,
    64,
    1048576,
    data_keys=true,
  )
  let cid = @canonical.cid_value(body, 1048576, 100000, 64)
  let environment = @canonical.stringify_value(
    @canonical.object_with_string_field(body, "evidence_bundle_cid", cid).unwrap(),
    1048576,
    100000,
    64,
  )
  @host.admit_local_relation_check_environment(environment, cid).unwrap()
}
