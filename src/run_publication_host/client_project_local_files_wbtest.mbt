///|
test "Local Project selects the original CSV single and multiple table declarations" {
  let one = "{\"version\":\"actql-connectors/0.1\",\"connections\":{\"local\":{\"connector\":\"local\",\"root\":\"./data\",\"tables\":{\"small\":{\"path\":\"small.csv\",\"key\":[\"id\"],\"columns\":{\"id\":\"int64\",\"name\":\"string\"}}}}}}"
  let original = admit_client_project_connections(one).unwrap()
  let selection = original
    .funded_local_files(0, 100, 2, _ => Ok(()), issue => issue)
    .unwrap()
  assert_eq(original.original_wire(), one)
  assert_eq(selection.root, "./data")
  assert_false(selection.content_version)
  assert_eq(selection.csv_tables.length(), 1)
  let table = selection.csv_tables[0]
  assert_eq(table.path, "small.csv")
  assert_eq(table.column_names, ["id", "name"])
  assert_eq(table.integer_columns, [true, false])
  assert_eq(table.keys, ["id"])
  assert_eq(
    table.view.schema_cid,
    "sha256:cb2f3b3b1ae90e17599f0ae3f8991a68796d8a94527353dbf832eb8eb4ebfe0c",
  )
  assert_eq(
    table.view.facts_wire,
    Some("{\"relation_keys\":{\"candidate_keys\":[[\"id\"]]}}"),
  )
  assert_true(
    original.funded_local_files(1, 100, 2, _ => Ok(()), issue => issue)
    is Err(InvalidLocalFilesConnection),
  )

  let two = "{\"version\":\"actql-connectors/0.1\",\"connections\":{\"local\":{\"connector\":\"local\",\"root\":\"./data\",\"tables\":{\"small\":{\"path\":\"small.csv\",\"key\":[\"id\"],\"columns\":{\"id\":\"int64\",\"name\":\"string\"}},\"other\":{\"path\":\"other.csv\",\"key\":[\"id\"],\"columns\":{\"id\":\"int64\",\"name\":\"string\"}}}}}}"
  let selection = admit_client_project_connections(two)
    .unwrap()
    .funded_local_files(0, 100, 2, _ => Ok(()), issue => issue)
    .unwrap()
  assert_eq(selection.csv_tables.map(table => table.view.resource), [
    "small", "other",
  ])
}

///|
test "Local Project refuses a selected invalid second CSV declaration" {
  let wire = "{\"version\":\"actql-connectors/0.1\",\"connections\":{\"local\":{\"connector\":\"local\",\"root\":\"./data\",\"tables\":{\"small\":{\"path\":\"small.csv\",\"key\":[\"id\"],\"columns\":{\"id\":\"int64\",\"name\":\"string\"}},\"other\":{\"path\":\"other.csv\",\"key\":[\"id\"],\"columns\":{\"id\":\"int64\",\"name\":\"invalid\"}}}}}}"
  let original = admit_client_project_connections(wire).unwrap()
  assert_true(
    original.funded_local_files(0, 100, 2, _ => Ok(()), issue => issue)
    is Err(CsvTable(InvalidLocalCsvColumns)),
  )
}

///|
test "Local Project refuses CSV paths outside the original root and invalid keys" {
  let selected = (path, key) => {
    let wire =
      $|{"version":"actql-connectors/0.1","connections":{"local":{"connector":"local","root":"./data","tables":{"small":{"path":"\{path}","key":\{key},"columns":{"id":"int64","name":"string"}}}}}}
    admit_client_project_connections(wire)
    .unwrap()
    .funded_local_files(0, 100, 2, _ => Ok(()), issue => issue)
  }
  for
    path in [
      "../small.csv", "/small.csv", "a//small.csv", "a/b/c/small.csv", "a\\u0000.csv",
    ] {
    assert_true(
      selected(path, "[\"id\"]") is Err(CsvTable(InvalidLocalCsvPath)),
    )
  }
  for key in ["[]", "[\"other\"]", "[\"id\",\"id\"]"] {
    assert_true(selected("small.csv", key) is Err(CsvTable(InvalidLocalCsvKey)))
  }
}

///|
test "Local Project uses the shared per-resource classification declaration" {
  let selected = classification => {
    let wire =
      $|{"version":"actql-connectors/0.1","connections":{"local":{"connector":"local","root":"./data","resourceClassifications":\{classification}}}}
    admit_client_project_connections(wire)
    .unwrap()
    .funded_local_files(0, 100, 2, _ => Ok(()), issue => issue)
  }
  let selection = selected(
    (
      #|{"files":"internal","contents":"restricted","small":"public"}
    ),
  ).unwrap()
  assert_eq(
    selection.resource_classifications.unwrap().get("files"),
    Some(@environment.Internal),
  )
  assert_eq(
    selection.resource_classifications.unwrap().get("contents"),
    Some(@environment.Restricted),
  )
  assert_eq(
    selection.resource_classifications.unwrap().get("small"),
    Some(@environment.Public),
  )
  assert_true(
    selected("{}").unwrap().resource_classifications.unwrap().is_empty(),
  )
  for
    invalid in [
      "null", "[]", "{\"files\":\"team-only\"}", "{\"\":\"internal\"}", "{\"files\":\"internal\",\"contents\":null}",
    ] {
    assert_true(selected(invalid) is Err(InvalidLocalFilesConnection))
  }
}
