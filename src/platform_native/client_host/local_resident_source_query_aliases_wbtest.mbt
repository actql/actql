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
    },
  ]
  let configuration = (reference : String) => {
    let body : Json = {
      "query_aliases": [
        {
          "name": "fixture.records",
          "source_ref": Json::string(reference),
          "schema_contract_cid": Json::string(view.carrier_schema_cid),
        },
      ],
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
  for disclosed in [true, false] {
    let checked_refs = []
    let (prepared, _) = native_local_resident_source_publication(
      environment,
      aliases,
      Some(reference => {
        checked_refs.push(reference)
        disclosed
      }),
    ).unwrap()
    let result = @source_publication.lower_prepared_published_query(
      prepared,
      environment,
      "SELECT id FROM fixture.records",
      @frontend.Sql,
      None,
    )
    assert_eq(checked_refs, [view.source_ref])
    if disclosed {
      let (lowered, _) = result.unwrap()
      assert_true(lowered.program is Some(_))
    } else {
      assert_true(result is Err(Frontend(_)))
    }
  }
}
