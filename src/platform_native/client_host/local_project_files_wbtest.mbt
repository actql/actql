///|
test "Project file Media Type uses the last path suffix" {
  let cases = [
    ("a.txt", "text/plain"),
    ("docs/readme.MD", "text/markdown"),
    ("a.csv", "text/csv"),
    ("a.json", "application/json"),
    ("rows.JSONL", "application/x-ndjson"),
    ("a.pdf", "application/pdf"),
    ("a.PNG", "image/png"),
    ("a.jpg", "image/jpeg"),
    ("photo.jpeg", "image/jpeg"),
    ("a.xml", "application/xml"),
    ("txt", "application/octet-stream"),
    ("directory.json/file", "application/octet-stream"),
    ("file.constructor", "application/octet-stream"),
    ("__proto__", "application/octet-stream"),
    ("file.", "application/octet-stream"),
    ("a.unknown", "application/octet-stream"),
  ]
  for case in cases {
    assert_eq(project_file_media_type(case.0), case.1)
  }
}

///|
test "a mixed Project Check publishes the File and HTTP aliases of the same environment" {
  let declaration = relation_snapshot_fixture_declaration()
  let view = declaration.views[0]
  let (wire, cid) = relation_snapshot_fixture_environment(declaration)
  let environment = @host.admit_client_check_environment(
    wire,
    cid,
    { text_time: false, veca: false, },
    { rela: true, sga: false, tea: false, calendar: false, text_rank: false, },
  ).unwrap()
  let publication = name => {
    let source_alias = NativeLocalSourceQueryAlias::{
      name,
      source_ref: view.source_ref,
      view_cid: view.view_cid,
      schema_cid: view.carrier_schema_cid,
    }
    native_local_source_publication_from_members(
      environment,
      [source_alias.publication_member()],
      None,
    )
  }
  let (file, file_wire) = publication("local.events").unwrap()
  let (http, http_wire) = publication("http.records").unwrap()
  let (mixed, _) = native_local_request_source_publication(
    environment,
    None,
    project=(environment, http, http_wire),
    project_file=Some((environment, file, file_wire)),
  ).unwrap()
  for query in ["SELECT id FROM local.events", "SELECT id FROM http.records"] {
    assert_true(
      @source_publication.lower_prepared_published_query(
        mixed,
        environment,
        query,
        @frontend.Sql,
        None,
      )
      is Ok(_),
    )
  }
  assert_true(
    native_local_request_source_publication(
      environment,
      None,
      project=(environment, http, http_wire),
      project_file=Some((environment, file, http_wire)),
    )
    is Err(Environment),
  )
}

///|
test "a Project Check retains the declared File aliases visible to the same reader" {
  let declaration = relation_snapshot_fixture_declaration()
  let view = declaration.views[0]
  let (wire, cid) = relation_snapshot_fixture_environment(declaration)
  let environment = @host.admit_client_check_environment(
    wire,
    cid,
    { text_time: false, veca: false, },
    { rela: true, sga: false, tea: false, calendar: false, text_rank: false, },
  ).unwrap()
  let project_alias = NativeLocalSourceQueryAlias::{
    name: "project.records",
    source_ref: view.source_ref,
    view_cid: view.view_cid,
    schema_cid: view.carrier_schema_cid,
  }
  let (project, project_wire) = native_local_source_publication_from_members(
    environment,
    [project_alias.publication_member()],
    None,
  ).unwrap()
  let declared = native_local_project_file_sources(
    [
      {
        _retained_provider_namespace: "fixture",
        _retained_connection: "installed",
        _retained_entry: {
          "query_aliases": [
            { "name": "installed.records", "resource": "records" },
          ],
        },
        _retained_scope_cid: cid,
        _retained_declaration: declaration,
        _retained_files: [],
        _retained_rows: [],
        _retained_writes: [],
      },
    ],
    None,
  )
  assert_true(
    native_local_request_source_publication(
      environment,
      Some(declared),
      project=(environment, project, project_wire + "\n"),
    )
    is Err(Environment),
  )
  for visible in [true, false] {
    let observations = []
    let (prepared, _) = native_local_request_source_publication(
      environment,
      Some(declared),
      project=(environment, project, project_wire),
      https_visibility=Some((connection, resource) => {
        observations.push((connection, resource))
        visible
      }),
    ).unwrap()
    let check = query => {
      @source_publication.lower_prepared_published_query(
        prepared,
        environment,
        query,
        @frontend.Sql,
        None,
      )
    }
    assert_true(check("SELECT id FROM project.records") is Ok(_))
    assert_eq(check("SELECT id FROM installed.records") is Ok(_), visible)
    assert_eq(observations, [("installed", "records")])
  }
}
