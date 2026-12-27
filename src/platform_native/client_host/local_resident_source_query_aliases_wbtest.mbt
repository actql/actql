///|
test "resident Source adoption retains an optional per-Source acquisition policy" {
  let configuration = (policy : String) => {
    let header =
      #|{"source_ref":"connector://fixture/main/records#v",
      #|"source_contract_cid":"sha256:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa",
      #|"database_file":"records.duckdb","schema":"main","table":"records","memory_bytes":16777216
    let text = header + policy + "}"
    let cursor = native_local_operator_settings_cursor(None, text)
    let original = @decode.open_object(cursor).unwrap()
    let engine = @native_engine.installed_native_source_engine("duckdb").unwrap()
    local_resident_source_binding(original, engine, @utf8.encode(text), None)
  }
  assert_true(configuration("").acquisition_planning is None)
  assert_true(
    configuration(
      ",\"acquisition_planning\":{\"priority\":[\"broadQuery\",\"nativeQuery\"],\"policy\":\"priority\"}",
    ).acquisition_planning
    is Some(_),
  )
  let invalid = Ok(
    configuration(
      ",\"acquisition_planning\":{\"priority\":[\"broadQuery\",\"broadQuery\"],\"policy\":\"priority\"}",
    ),
  ) catch {
    issue => Err(issue)
  }
  assert_true(
    invalid
    is Err(
      NativeLocalOperatorSettingsIssue(
        "InvalidLocalResidentSourceAcquisitionPlanning",
      ),
    ),
  )
}

///|
test "adopted resident Source query aliases use the selected view and current read visibility" {
  let declaration = relation_snapshot_fixture_declaration()
  let view = declaration.views[0]
  let bindings : Array[NativeLocalResidentSourceBinding] = [
    {
      source_ref: view.source_ref,
      source_contract_cid: view.view_cid,
      database_file: "records.duckdb",
      memory_bytes: 16777216L,
      database_schema: "main",
      table: "records",
      acquisition_planning: None,
    },
  ]
  let configuration = (reference : String) => {
    let body : Json = {
      "query_aliases": ["fixture.records", "fixture.copy_records"].map(name => {
        "name": Json::string(name),
        "source_ref": Json::string(reference),
        "schema_contract_cid": Json::string(view.carrier_schema_cid),
      }),
    }
    let cursor = native_local_operator_settings_cursor(None, body.stringify())
    @decode.closed_object(cursor, ["query_aliases"]).unwrap()
  }
  let aliases = local_resident_source_query_aliases(
    configuration(view.source_ref),
    bindings,
    None,
  )
  let foreign = Ok(
    local_resident_source_query_aliases(
      configuration("connector://other/main/records#v"),
      bindings,
      None,
    ),
  ) catch {
    issue => Err(issue)
  }
  assert_true(
    foreign
    is Err(
      NativeLocalOperatorSettingsIssue("InvalidLocalResidentSourceQueryAlias"),
    ),
  )

  let (wire, cid) = relation_snapshot_fixture_environment(declaration)
  let environment = @host.admit_client_check_environment(
    wire,
    cid,
    { text_time: false, veca: false, },
    { rela: true, sga: false, tea: false, calendar: false, text_rank: false, },
  ).unwrap()
  let names = ["fixture.records", "fixture.copy_records"]
  // Visibility may change between checks of aliases for the same binding.
  for
    permissions in [[true, true], [false, false], [true, false], [false, true]] {
    let checked_refs = []
    let members = []
    append_native_local_source_aliases(members, aliases, entry => {
      checked_refs.push((entry.name, entry.source_ref))
      permissions[checked_refs.length() - 1]
    })
    assert_eq(checked_refs, names.map(name => (name, view.source_ref)))
    let (prepared, _) = native_local_source_publication_from_members(
      environment,
      members,
      Some([]),
    ).unwrap()
    for index, name in names {
      let result = @source_publication.lower_prepared_published_query(
        prepared,
        environment,
        "SELECT id FROM " + name,
        @frontend.Sql,
        None,
      )
      if permissions[index] {
        let (lowered, _) = result.unwrap()
        assert_true(lowered.program is Some(_))
      } else {
        assert_true(result is Err(Frontend(_)))
      }
    }
  }
}
