///|
test "checked Mapping and Command targets select the declared HTTP Effect operation" {
  assert_true(
    select_installed_http_effect_mapping(
      "github", "create", "connector://gh-fixture/issue_comments",
    )
    is Some(("issue_comment.create", Create(_))),
  )
  assert_true(
    select_installed_http_effect_mapping(
      "hubspot", "update", "connector://crm/contacts",
    )
    is Some(("record.update", LinkedMutation(_))),
  )
  assert_true(
    select_installed_http_effect_mapping(
      "gcs", "delete", "connector://bucket/objects",
    )
    is Some(("object.delete", SavedMutation(_))),
  )
  assert_true(
    select_installed_http_effect_mapping(
      "salesforce", "update", "connector://crm/Test_Record__c",
    )
    is Some(("record.update", PublishedMutation(_))),
  )
  assert_true(
    select_installed_http_effect_mapping("sheets", "command", "sheet_range")
    is Some(("range.command", PublishedMutation(_))),
  )
  assert_true(
    select_installed_http_effect_mapping(
      "sheets", "command", "connector://sheet-book/range_target",
    )
    is None,
  )
  assert_true(
    select_installed_http_effect_mapping(
      "github", "create", "connector://gh-fixture/issues",
    )
    is None,
  )
  assert_true(
    select_installed_http_effect_mapping(
      "github", "update", "connector://gh-fixture/issue_comments",
    )
    is None,
  )
  assert_true(
    select_installed_http_effect_mapping(
      "github", "create", "https://gh-fixture/issue_comments",
    )
    is None,
  )
}

///|
test "Notion property conversion cannot select a physical page write" {
  assert_true(
    select_installed_http_effect_mapping(
      "notion", "update", "connector://notion/pages",
    )
    is None,
  )
  assert_true(
    select_installed_http_effect_mapping(
      "notion", "create", "connector://notion/pages",
    )
    is None,
  )
  assert_true(installed_create_registration("notion") is None)
}

///|
test "GCS upload and compose cannot borrow the registered object DELETE" {
  for kind in ["create", "update", "upsert", "command"] {
    assert_true(
      select_installed_http_effect_mapping(
        "gcs", kind, "connector://bucket/objects",
      )
      is None,
    )
  }
  for command in ["upload", "compose"] {
    assert_true(
      select_installed_http_effect_mapping("gcs", "command", command) is None,
    )
  }
  assert_true(installed_create_registration("gcs") is None)
}

///|
test "Kintone UPDATE and conditional UPSERT retain distinct registered operations" {
  let target = "connector://kintone/records"
  assert_true(
    select_installed_http_effect_mapping("kintone", "update", target)
    is Some(("record.update", LinkedMutation(_))),
  )
  assert_true(
    select_installed_http_effect_mapping("kintone", "upsert", target)
    is Some(("record.upsert", LinkedMutation(_))),
  )
}

///|
test "Sheets restores one profile and selects append and range by their own targets" {
  guard installed_published_effect_mutation("sheets") is Some(profile) else {
    fail("missing shared Sheets profile")
  }
  assert_eq(profile.write_fields, ["sources", "rangeCommand"])
  let rows = "connector://book/append_rows"
  guard select_installed_http_effect_mapping("sheets", "create", rows)
    is Some(("row.append", PublishedMutation(append))) &&
    select_installed_http_effect_mapping("sheets", "command", "sheet_range")
    is Some(("range.command", PublishedMutation(command))) else {
    fail("missing Sheets Mapping")
  }
  assert_eq(append.source_profile, profile.source_profile)
  assert_eq(command.source_profile, profile.source_profile)
  assert_true(
    select_installed_http_effect_mapping("sheets", "command", rows) is None,
  )
  assert_true(
    select_installed_http_effect_mapping(
      "sheets", "create", "connector://book/sheet_range",
    )
    is None,
  )
}

///|
test "only the registered row writer owns the standard saved row format" {
  let wire = installed_http_effect_saved_row_wire_kind
  assert_true(installed_http_effect_accepts_saved_row_wire("create", wire))
  assert_true(
    installed_http_effect_owns_saved_row_wire("github", "create", wire),
  )
  assert_false(
    installed_http_effect_accepts_saved_row_wire("create", "unregistered"),
  )
  assert_false(installed_http_effect_accepts_saved_row_wire("delete", wire))
  assert_false(
    installed_http_effect_owns_saved_row_wire("github", "update", wire),
  )
  assert_false(
    installed_http_effect_owns_saved_row_wire("salesforce", "create", wire),
  )
  assert_false(
    installed_http_effect_owns_saved_row_wire("unregistered", "create", wire),
  )
}
