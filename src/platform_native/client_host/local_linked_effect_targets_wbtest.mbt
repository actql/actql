///|
fn linked_effect_fixture_mapping(
  declaration : @rows.RowDeclaration,
) -> @rows.RowMapping {
  @rows.prepare_row_delete_mapping(
    declaration,
    "records",
    "id",
    "records.delete",
    {
      max_bytes: 1000000,
      max_nodes: 100000,
      max_depth: 100,
      max_views: 1,
      max_fields: 2,
    },
  ).unwrap()
}

///|
test "only a visible Mapping from the same Site and exact row view supplies a SQL write alias" {
  let declaration = relation_snapshot_fixture_declaration()
  let mapping = linked_effect_fixture_mapping(declaration)
  let wire = @host.client_local_product_assets().environment
  guard @json.parse(wire) is Object(fields) &&
    fields.get("evidence_bundle_cid") is Some(String(evidence)) else {
    fail("expected an admitted Check Environment")
  }
  let base = @host.admit_local_relation_check_environment(
    wire,
    evidence,
    graph=false,
  ).unwrap()
  let targets : Map[String, Bool] = Map([])
  let selected = []
  let environment = native_local_file_check_environment(
    base,
    [],
    None,
    linked=[(declaration, [mapping.body])],
    observe_linked_mapping=Some((index, cid, target) => {
      selected.push((index, cid))
      targets[target] = true
    }),
  ).unwrap()
  assert_eq(selected, [(0, mapping.mapping_cid)])
  let view = declaration.views[0]
  let entry : NativeLocalSourceQueryAlias = {
    name: "fixture.records",
    source_ref: view.source_ref,
    view_cid: view.view_cid,
    schema_cid: view.carrier_schema_cid,
  }
  let source_profile = "actql-fixture-source-profile/0.1"
  let site : NativeLocalHttpsSiteSelection = {
    profile_wire: "{}",
    profile_version: Some(source_profile),
    query_aliases: [entry],
    connector_id: Some(declaration.connector_id),
    site_file: "site.json",
  }
  assert_true(
    site.has_original_write_view("site.json", source_profile, declaration),
  )
  assert_false(
    site.has_original_write_view("other.json", source_profile, declaration),
  )
  assert_false(
    site.has_original_write_view("site.json", "other-profile", declaration),
  )
  let different_view = {
    ..site,
    query_aliases: [{ ..entry, view_cid: evidence, }],
  }
  assert_false(
    different_view.has_original_write_view(
      "site.json", source_profile, declaration,
    ),
  )
  let absent = { ..site, query_aliases: [], }
  assert_false(
    absent.has_original_write_view("site.json", source_profile, declaration),
  )
  let resolve = (
    query : NativeLocalSourceQueryAlias,
    original : NativeLocalHttpsSiteSelection,
  ) => query.linked_target(original, "site.json", declaration, targets)
  let target = resolve(entry, site).unwrap()
  assert_eq(target, "connector://" + declaration.connector_id + "/records")
  assert_true(resolve(entry, { ..site, site_file: "foreign.json", }) is None)
  assert_true(
    resolve(entry, { ..site, connector_id: Some("foreign"), }) is None,
  )
  assert_true(
    resolve({ ..entry, source_ref: "connector://other/records#records", }, site)
    is None,
  )
  assert_true(resolve({ ..entry, view_cid: evidence, }, site) is None)
  assert_true(resolve({ ..entry, schema_cid: evidence, }, site) is None)
  assert_true(
    entry.linked_target(site, site.site_file, declaration, Map([])) is None,
  )
  let identity = (scope : String, cids : Array[String]) => {
    native_local_row_effect_installation(
      declaration,
      evidence,
      scope,
      view.view_cid,
      "fixture",
      cids.map(cid => Json::string(cid)),
    ).unwrap()
  }
  let (binding, owner) = identity(view.carrier_schema_cid, [mapping.mapping_cid])
  assert_not_eq(binding, identity(evidence, [mapping.mapping_cid]).0)
  assert_not_eq(
    identity(evidence, [mapping.mapping_cid, view.view_cid]).0,
    identity(evidence, [view.view_cid, mapping.mapping_cid]).0,
  )
  let update = native_local_update_alias(entry.name, target, binding, owner.0)
  for enabled in [false, true] {
    let (published, _) = native_local_file_publication(
      environment,
      [entry.publication_member()],
      if enabled {
        [update]
      } else {
        []
      },
    ).unwrap()
    let lowered = @source_publication.lower_prepared_published_query(
      published,
      environment,
      "SELECT id FROM fixture.records |> ASSERT UNIQUE BY (id) |> RESULT deleted |> EFFECT DELETE fixture.records ID id;",
      @frontend.Sql,
      None,
      public_primary=true,
    )
    if enabled {
      assert_true(lowered.unwrap().0.program is Some(_))
    } else {
      assert_true(
        lowered
        is Err(Frontend(QueryLowering(UpdateTargetBinding(UnresolvedTarget)))),
      )
    }
  }
}
