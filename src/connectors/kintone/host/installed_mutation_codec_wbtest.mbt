///|
test "installed Kintone mutations bind the adopted Form and retain exact conditional writes" {
  let fund = (_, _) => true
  let form =
    #|{"revision":"7","properties":{"Subject":{"code":"Subject","type":"SINGLE_LINE_TEXT","expression":"","required":true},"Key":{"code":"Key","type":"SINGLE_LINE_TEXT","expression":"","unique":true,"required":true}}}
  let source = installed_kintone_profile.replace(
    old="[\"Subject\"]",
    new="[\"Subject\",\"Key\"]",
  )
  let adoption = installed_kintone_adoption("12", fund, profile=source, form~)
  let profile = kintone_source_read_profile(adoption.profile).unwrap()
  let declaration = kintone_source_declaration(
    adoption,
    profile,
    adoption.origin,
  ).unwrap()
  let sources : Array[@rows.RowMappingSource] = [
    { target: "Subject", field: "Subject", null_behavior: "reject", },
  ]
  let resource = "inquiries"
  let update = record_update_mapping(
    prepare_record_update_mapping(
      declaration,
      resource,
      sources,
      profile.declaration,
    ).unwrap(),
  )
  let delete = record_delete_mapping(
    prepare_record_delete_mapping(declaration, resource, profile.declaration).unwrap(),
  )
  let upsert = record_key_upsert_mapping(
    prepare_record_key_upsert_mapping(
      declaration,
      resource,
      "Key",
      sources,
      profile.declaration,
    ).unwrap(),
  )
  let source_path = "/adopted/source.json"
  let observed : @io.Response = {
    accepted: true,
    status: 200,
    headers: [],
    body: b"{\"records\":[{\"$id\":{\"type\":\"__ID__\",\"value\":\"9007199254740993\"},\"$revision\":{\"type\":\"__REVISION__\",\"value\":\"9007199254740994\"},\"Key\":{\"type\":\"SINGLE_LINE_TEXT\",\"value\":\"original-key\"},\"Subject\":{\"type\":\"SINGLE_LINE_TEXT\",\"value\":\"before\"}}],\"totalCount\":\"1\"}",
  }
  let form_reply = { ..observed, body: @utf8.encode(form), }
  for
    (kind, mapping, write, verb) in [
      (
        "update", update, "{\"resource\":\"inquiries\",\"fields\":[\"Subject\"]}",
        "PUT",
      ),
      (
        "delete", delete, "{\"resource\":\"inquiries\",\"kind\":\"delete\"}", "POST",
      ),
      (
        "upsert", upsert, "{\"resource\":\"inquiries\",\"kind\":\"upsert\",\"key\":\"Key\",\"fields\":[\"Subject\"]}",
        "PUT",
      ),
    ] {
    let effect = installed_kintone_cursor(
      (
        $|{"version":"actql-installed-kintone-effect/0.1","connectorId":"kintone","sourceProfilePath":"\{source_path}","writes":[\{write}]}
      ),
    )
    let selection : @installed_effect.InstalledEffectMappingSelection = {
      resource,
      mapping_ref: mapping.mapping_ref,
      mapping_cid: mapping.mapping_cid,
    }
    let open = selected => {
      admit_kintone_installed_mutation_original(
        effect, source_path, adoption, "form", kind, selected,
      )
    }
    let codec = open(selection).unwrap().mutation_codec().unwrap()
    let missing = { ..selection, mapping_cid: "sha256:" + "a".repeat(64), }
    assert_true(open(missing) is Err(InvalidConfiguration))
    let value = if kind == "delete" { "" } else { "{\"Subject\":\"after\"}" }
    let selector = if kind == "upsert" {
      "\"original-key\""
    } else {
      "\"9007199254740993\""
    }
    let candidate = codec.prepare_candidate(value, selector, fund).unwrap()
    assert_eq(candidate.checks.length(), 3)
    assert_eq(candidate.checks[0].resource, "form")
    assert_eq(candidate.checks[1].resource, resource)
    assert_eq(candidate.checks[2].resource, "form")
    assert_true(candidate.checks[1].role is Target)
    let changed_role = {
      ..codec,
      target_read_recipes: codec.target_read_recipes.map(check => {
        if check.role is Target {
          { ..check, role: TargetOrNotFound, }
        } else {
          check
        }
      }),
    }
    assert_true(
      changed_role.prepare_candidate(value, selector, fund)
      is Err(InvalidConfiguration),
    )
    let changed_resource = {
      ..codec,
      target_read_recipes: codec.target_read_recipes.map(check => {
        if check.role != Metadata {
          { ..check, resource: "form", }
        } else {
          check
        }
      }),
    }
    assert_true(
      changed_resource.prepare_candidate(value, selector, fund)
      is Err(InvalidConfiguration),
    )
    assert_eq(
      candidate.checks[0].request.path,
      "/k/guest/5/v1/app/form/fields.json",
    )
    assert_true(
      (candidate.checks[0].project)({ response: form_reply, use_cid: "", })
      is Some(Verified),
    )
    let changed_form = {
      ..form_reply,
      body: @utf8.encode(form.replace(old="\"7\"", new="\"8\"")),
    }
    assert_true(
      (candidate.checks[2].project)({ response: changed_form, use_cid: "", })
      is None,
    )
    guard (candidate.checks[1].project)({ response: observed, use_cid: "", })
      is Some(Before(_, _, Some(target))) else {
      fail("missing target original")
    }
    let approved : @installed_effect.InstalledEffectApprovedRow = {
      value_wire: value,
      selector_wire: selector,
      dispatch_key_cid: "sha256:" + "b".repeat(64),
      target_recovery_wire: Some(target),
      saved_request_wire: None,
    }
    let delivery = codec
      .prepare_delivery(codec.binding, approved, fund)
      .unwrap()
    let cold = open(selection).unwrap().mutation_codec().unwrap()
    let restored = cold
      .prepare_delivery(
        codec.binding,
        { ..approved, saved_request_wire: Some(delivery.recovery_wire), },
        fund,
      )
      .unwrap()
    assert_eq(restored.original.logical_cid, candidate.logical_cid)
    assert_eq(restored.original.request_cid, delivery.original.request_cid)
    assert_eq(restored.request.verb.name(), verb)
    assert_true(restored.original.body.contains("9007199254740994"))
    assert_eq(restored.request.path, "/k/guest/5/v1/records.json")
    assert_true(
      cold.prepare_delivery(
        codec.binding,
        { ..approved, target_recovery_wire: None, },
        fund,
      )
      is Err(InvalidConfiguration),
    )
    if kind == "upsert" {
      let absent = {
        ..observed,
        body: b"{\"records\":[],\"totalCount\":\"0\"}",
      }
      guard (candidate.checks[1].project)({ response: absent, use_cid: "", })
        is Some(Absent(Some(target))) else {
        fail("missing checked absence")
      }
      let insert = { ..approved, target_recovery_wire: Some(target), }
      assert_eq(
        cold.prepare_delivery(codec.binding, insert, fund).unwrap().request.operation,
        "kintone:records:create",
      )
      assert_true(
        cold.prepare_delivery(
          codec.binding,
          { ..insert, saved_request_wire: Some(delivery.recovery_wire), },
          fund,
        )
        is Err(InvalidConfiguration),
      )
      let incomplete = {
        ..absent,
        body: b"{\"records\":[],\"totalCount\":\"1\"}",
      }
      assert_true(
        (candidate.checks[1].project)({ response: incomplete, use_cid: "", })
        is None,
      )
    }
  }
}
