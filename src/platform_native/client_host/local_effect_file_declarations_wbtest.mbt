///|
fn mock_write_pair(tuple : Bool) -> (@rows.RowDeclaration, Json, Json) {
  let key : Json = if tuple {
    { "kind": "tuple", "fields": ["site", "serial"] }
  } else {
    "id"
  }
  let schema : Json = if tuple {
    {
      "site": { "type": "string", "nullable": false },
      "serial": { "type": "int64", "nullable": false },
      "label": { "type": "string", "nullable": true },
    }
  } else {
    {
      "id": { "type": "string", "nullable": false },
      "label": { "type": "string", "nullable": true },
    }
  }
  let keys : Json = if tuple { [["site", "serial"]] } else { [["id"]] }
  let declaration = @rows.restore_relation_row_declaration(
    "ordered",
    "fixture",
    "fixture/0.1",
    local_project_mock_relation_input({
      "views": [
        {
          "resource": "records",
          "resource_kind": "record",
          "schema": schema,
          "facts": { "relation_keys": { "candidate_keys": keys } },
        },
      ],
    }).unwrap(),
    None,
  ).unwrap()
  let data : Json = [{ "resource": "records", "primary_identity": key }]
  let write : Json = {
    "resource": "records",
    "primary_identity": key,
    "aliases": ["target"],
    "permission": "fixture:write",
    "observe_permission": "fixture:read",
    "writable_fields": ["label"],
  }
  (declaration, data, write)
}

///|
test "Project Mock File checks operation and primary identity combinations" {
  for tuple in [false, true] {
    let (declaration, data, write) = mock_write_pair(tuple)
    guard write is Object(body) else { fail("write") }
    for operation in ["update", "create", "upsert", "delete"] {
      body["operation"] = Json::string(operation)
      if operation == "delete" {
        ignore(body.remove("writable_fields"))
      }
      let entry : Json = { "writes": [write], "data": data }
      let file = local_project_mock_write_declarations(entry, declaration)
      if (tuple && operation == "create") || (!tuple && operation == "upsert") {
        assert_true(file is Err(_))
      } else {
        assert_eq(file.unwrap()[0].operation, operation)
      }
    }
  }
}

///|
test "Project Mock shares one resource across operations and rejects repeats and mismatched keys" {
  let (declaration, data, write) = mock_write_pair(false)
  let removal : Json = {
    "operation": "delete",
    "resource": "records",
    "primary_identity": "id",
    "aliases": ["remove"],
    "permission": "fixture:delete",
    "observe_permission": "fixture:read",
  }
  let entry : Json = { "writes": [write, removal], "data": data }
  let file = local_project_mock_write_declarations(entry, declaration).unwrap()
  assert_eq(file.length(), 2)
  let duplicate : Json = { "writes": [write, write], "data": data }
  let mismatch : Json = {
    "writes": [write],
    "data": [{ "resource": "records", "primary_identity": "other" }],
  }
  for invalid in [duplicate, mismatch] {
    assert_true(
      local_project_mock_write_declarations(invalid, declaration)
      is Err(InvalidSpecification),
    )
  }
}

///|
test "an unresolved File result fences that physical target and keeps the independent member" {
  let entry =
    #|{"views":[{"resource":"records","resource_kind":"record","schema":{"id":{"type":"string","nullable":false},"label":{"type":"string","nullable":true}},"facts":{"relation_keys":{"candidate_keys":[["id"]]}}}],"data":[{"resource":"records","items_path":["rows"],"key_path":["keys"],"primary_identity":"id"}],"writes":[{"resource":"records","primary_identity":"id","aliases":["target"],"permission":"fixture:write","observe_permission":"fixture:read","writable_fields":["label"]}]}
  let catalog = "{\"connections\":{\"fixture\":" + entry + "}}"
  let row = (name : String, member_index : Int32, ordinal : Int32) => {
    let source = prepare_local_project_file_declaration(
      "fixture",
      "local-file",
      catalog,
      entry,
      "/fixed/" + name,
      previous_writable_sources=Some([]),
    ).unwrap()
    let installation = local_project_mock_write_installations(
        source,
        "sha256:" + "d".repeat(64),
        "sha256:" + "8".repeat(64),
      ).unwrap()[0]
    NativeLocalSavedEffectFileRow::{
      _retained_installation: installation,
      _retained_row_binding: installation.target_row().unwrap(),
      _retained_member_index: member_index,
      _retained_row_ordinal: ordinal,
      request_wire: "",
      request_cid: "",
      target_cid: "",
      outcome_template: "",
      identity: "",
      changes_wire: "",
      version: "",
    }
  }
  let rows = [
    row("first.json", 0, 0),
    row("first.json", 0, 1),
    row("first.json", 1, 0),
    row("independent.json", 2, 0),
  ]
  let visits = []
  let unknown = drive_original_file_effect_rows(rows, () => [].iter(), (
    position,
    _,
    predecessor,
  ) => {
    assert_true(predecessor is None)
    visits.push(position)
    if position == 0 {
      FileRowUnknown("original observation")
    } else {
      FileRowApplied
    }
  })
  assert_eq(visits, [0, 3])
  assert_eq(unknown, [(0, "original observation")])

  let stopped = []
  let _ : Array[(Int32, Unit)] = drive_original_file_effect_rows(
    rows,
    () => [].iter(),
    (position, _, _) => {
      stopped.push(position)
      stop_saved_effect_application_value("PartitionReturnUnavailable")
    },
  ) catch {
    SavedEffectApplicationInterrupted("PartitionReturnUnavailable") => []
    issue => raise issue
  }
  assert_eq(stopped, [0])
}
