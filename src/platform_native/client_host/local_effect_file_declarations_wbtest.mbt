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
test "Project Mock SDK and File keep their operation and identity boundaries" {
  for tuple in [false, true] {
    let (declaration, data, write) = mock_write_pair(tuple)
    guard write is Object(body) else { fail("write") }
    for operation in ["update", "create", "upsert", "delete"] {
      body["operation"] = Json::string(operation)
      if operation == "delete" {
        ignore(body.remove("writable_fields"))
      }
      let entry : Json = { "writes": [write], "data": data }
      let sdk = @rows.prepare_project_mock_write_declarations(
        entry, declaration,
      )
      let file = local_project_mock_write_declarations(entry, declaration)
      if !tuple && (operation == "update" || operation == "delete") {
        assert_eq(sdk.unwrap()[0].mapping.body, file.unwrap()[0].mapping.body)
      } else {
        assert_true(sdk is Err(InvalidSpecification))
      }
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
  let sdk = @rows.prepare_project_mock_write_declarations(entry, declaration).unwrap()
  let file = local_project_mock_write_declarations(entry, declaration).unwrap()
  assert_eq(file.length(), 2)
  assert_eq(sdk.length(), 2)
  for i in 0..<2 {
    assert_eq(sdk[i].mapping.mapping_cid, file[i].mapping.mapping_cid)
    assert_eq(sdk[i].writable_fields, file[i].writable_fields)
    assert_eq(sdk[i].aliases, file[i].aliases)
  }
  let duplicate : Json = { "writes": [write, write], "data": data }
  let mismatch : Json = {
    "writes": [write],
    "data": [{ "resource": "records", "primary_identity": "other" }],
  }
  for invalid in [duplicate, mismatch] {
    assert_true(
      @rows.prepare_project_mock_write_declarations(invalid, declaration)
      is Err(InvalidSpecification),
    )
    assert_true(
      local_project_mock_write_declarations(invalid, declaration)
      is Err(InvalidSpecification),
    )
  }
}
