///|
test "Effect Preview compares the proposed value and target before a request is sealed" {
  let fields = (field : EffectRowRequestField) => {
    match field {
      RequestValue | ApprovedAfter => "same value"
      RequestTarget => "wrong target"
      ApprovedTarget => "original target"
      ApprovedIntended | MappedValue | MappedTarget =>
        abort("unrelated field checked")
    }
  }
  assert_true(effect_row_preview_matches("create", () => true, fields))
  assert_false(effect_row_preview_matches("update", () => true, fields))
  assert_false(
    effect_row_preview_matches("delete", () => true, _ => {
      abort("target inspected for a deletion with a value")
    }),
  )
}

///|
test "Effect request compares the approved field for its operation" {
  let has_value = () => true
  let fields = (field : EffectRowRequestField) => {
    match field {
      RequestValue | ApprovedIntended => "body"
      ApprovedAfter => "other"
      RequestTarget | ApprovedTarget => "target"
      MappedValue | MappedTarget => abort("unrelated field checked")
    }
  }
  assert_true(
    effect_row_request_matches(
      "command",
      "request",
      Some("request"),
      has_value,
      fields,
    ),
  )
  assert_false(
    effect_row_request_matches(
      "update",
      "request",
      Some("request"),
      has_value,
      fields,
    ),
  )
  assert_false(
    effect_row_request_matches(
      "delete",
      "request",
      Some("request"),
      has_value,
      fields,
    ),
  )
}

///|
test "Effect request rejects a foreign CID before reading payload or target" {
  assert_false(
    effect_row_request_matches(
      "command",
      "other",
      Some("request"),
      () => abort("foreign payload inspected"),
      _ => abort("foreign canonical field read"),
    ),
  )
}

///|
test "Effect create compares only its approved value and delete compares only its target" {
  let create = (field : EffectRowRequestField) => {
    match field {
      RequestValue | ApprovedAfter => "body"
      _ => abort("create read an unrelated field")
    }
  }
  assert_true(
    effect_row_request_matches(
      "create",
      "request",
      Some("request"),
      () => true,
      create,
    ),
  )
  let delete = (field : EffectRowRequestField) => {
    match field {
      RequestTarget | ApprovedTarget => "target"
      _ => abort("delete read an unrelated field")
    }
  }
  assert_true(
    effect_row_request_matches(
      "delete",
      "request",
      Some("request"),
      () => false,
      delete,
    ),
  )
  let foreign_target = (field : EffectRowRequestField) => {
    match field {
      ApprovedTarget => "other target"
      _ => delete(field)
    }
  }
  assert_false(
    effect_row_request_matches(
      "delete",
      "request",
      Some("request"),
      () => false,
      foreign_target,
    ),
  )
}

///|
test "Effect mapped rows use the same value and target comparison as the Preview" {
  let field = (key : EffectRowRequestField) => {
    match key {
      RequestValue | MappedValue => "value"
      RequestTarget => "selected"
      MappedTarget => "foreign"
      _ => abort("read a Preview field in mapped input")
    }
  }
  assert_true(
    effect_row_mapped_request_matches("create", () => true, () => true, field),
  )
  assert_false(
    effect_row_mapped_request_matches("update", () => true, () => true, field),
  )
  assert_false(
    effect_row_mapped_request_matches("delete", () => false, () => true, _ => {
      abort("deletion with a mapped value read another field")
    }),
  )
}

///|
test "Effect request admission preserves exact Unicode values and target selectors" {
  let original_value = @json.stringify_value(
    @json.from_json({ "Name": "é\r\nx" }, 8, 2, 128, data_keys=true),
    128,
    8,
    2,
  )
  let normalized_value = @json.stringify_value(
    @json.from_json({ "Name": "é\r\nx" }, 8, 2, 128, data_keys=true),
    128,
    8,
    2,
  )
  let original_target = @json.stringify_value(
    @json.from_json("éa00000000000001", 8, 2, 128, data_keys=true),
    128,
    8,
    2,
  )
  let normalized_target = @json.stringify_value(
    @json.from_json("éa00000000000001", 8, 2, 128, data_keys=true),
    128,
    8,
    2,
  )
  for
    (value, target, expected) in [
      (original_value, original_target, true),
      (normalized_value, original_target, false),
      (original_value, normalized_target, false),
    ] {
    let field = (role : EffectRowRequestField) => {
      match role {
        RequestValue => value
        RequestTarget => target
        MappedValue | ApprovedAfter => original_value
        MappedTarget | ApprovedTarget => original_target
        ApprovedIntended => abort("used Command value for an Update")
      }
    }
    assert_eq(
      effect_row_mapped_request_matches("update", () => true, () => true, field),
      expected,
    )
    assert_eq(
      effect_row_request_matches(
        "update",
        "request",
        Some("request"),
        () => true,
        field,
      ),
      expected,
    )
  }
}
