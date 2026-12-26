///|
// Use the installed Source's original Form for both the presentation of the
// approved rows and the conditional requests that will receive their replies.
fn installed_delete_pair() -> (
  RecordDeleteMapping,
  @installed_effect.InstalledEffectMutationCodec,
) {
  let source = installed_kintone_adoption("12", (_, _) => true)
  let profile = kintone_source_read_profile(source.profile).unwrap()
  let declaration = kintone_source_declaration(source, profile, source.origin).unwrap()
  let contract = record_delete_mapping(
    prepare_record_delete_mapping(declaration, "inquiries", profile.declaration).unwrap(),
  )
  let effect = installed_kintone_cursor(
    (
      #|{"version":"actql-installed-kintone-effect/0.1","connectorId":"kintone","sourceProfilePath":"/adopted/source.json","writes":[{"resource":"inquiries","kind":"delete"}]}
    ),
  )
  let original = admit_kintone_installed_mutation_original(
    effect,
    "/adopted/source.json",
    source,
    "form",
    "delete",
    {
      resource: "inquiries",
      mapping_ref: contract.mapping_ref,
      mapping_cid: contract.mapping_cid,
    },
  ).unwrap()
  guard original.mapping is Delete(mapping) else {
    abort("missing DELETE registration")
  }
  (mapping, original.mutation_codec().unwrap())
}

///|
// The input lists the larger ID first. Common issues the row identities and
// dispatch order. The second guard is SHA-256 of ["12","9007199254740992","19"].
fn delete_pair_preview(
  mapping : RecordDeleteMapping,
) -> @publication.EffectPreviewIdentity raise {
  let draft = @json.parse(delete_outcome_template(mapping))
  guard draft is Object(root) &&
    root["effects"] is Array(effects) &&
    effects[0] is Object(effect) &&
    effect["changes"] is Array(changes) &&
    effect["row_order"] is Array(order) else {
    fail("missing DELETE member")
  }
  let placeholder = Json("sha256:" + "5".repeat(64))
  changes.push({
    "after": { "state": "absent" },
    "before": {
      "state": "present",
      "value": { "$id": "9007199254740992", "Subject": "another original" },
    },
    "intended_changes": { "state": "not_applicable" },
    "row_idempotency_key": Json("sha256:" + "6".repeat(64)),
    "row_preview_cid": placeholder,
    "target_guard": {
      "state": "version",
      "version_cid": "sha256:6270c6a1a2f2353d6609a25a33baa953ce851c32ec5f871cd71d3b39b036572e",
    },
    "target_row_identity": "9007199254740992",
  })
  order.push(placeholder)
  effect["count"] = Json(2)
  effect["max_items"] = Json(2)
  author_delete_outcome_preview(draft.stringify())
}

///|
fn delete_pair_targets() -> Array[(String, Bytes)] {
  let smaller =
    #|{"records":[{"$id":{"type":"__ID__","value":"9007199254740992"},"$revision":{"type":"__REVISION__","value":"19"},"Subject":{"type":"SINGLE_LINE_TEXT","value":"another original"}}],"totalCount":null}
  [
    ("9007199254740992", @utf8.encode(smaller)),
    ("9007199254740993", @utf8.encode(delete_original_record_page_wire())),
  ]
}

///|
test "Kintone DELETE correlates both approved rows in dispatch order and refuses a batch acknowledgement for either row" {
  let (mapping, _) = installed_delete_pair()
  let preview = delete_pair_preview(mapping)
  let limits = delete_preview_limits()
  let values = delete_preview_values()
  let targets = delete_pair_targets()
  let requests = targets.map(pair => {
    let (id, page) = pair
    prepare_record_delete_target_read(
      mapping,
      id,
      page,
      delete_record_page_limits(),
      values,
      limits,
    ).unwrap().1
  })
  let batch = @catalog.prepare_record_delete_request(
    requests.map(request => @catalog.record_delete_request_targets(request)[0]),
    limits,
  ).unwrap()
  let acknowledge = request => {
    @catalog.project_record_delete_acknowledgement(
      request, 200, b"{}", 8192, 1000, 16,
    ).unwrap()
  }
  // A valid provider acknowledgement for these very targets still has no
  // individual receipt, even with the same Mapping and the same reply bytes.
  let both = acknowledge(batch)
  for index, request in requests {
    let change = 1 - index
    let row = @publication.effect_preview_row_identity(preview, 0, change).unwrap()
    assert_eq(
      @publication.effect_preview_ordered_row_correlation_wire(
        preview, 0, index,
      ),
      Some(Json(targets[index].0).stringify()),
    )
    let project = (sent, reply, ordinal) => {
      project_record_delete_preview_outcome(
        mapping, sent, reply, preview, 0, ordinal, values, limits,
      )
    }
    let single = acknowledge(request)
    let outcome = project(request, single, index).unwrap()
    assert_eq(record_delete_preview_outcome_row_cid(outcome), row)
    assert_true(project(request, single, change) is Err(ForeignPreview))
    assert_true(
      project(batch, both, index) is Err(Response(@catalog.UncorrelatedResult)),
    )
    assert_true(
      project(request, both, index)
      is Err(Response(@catalog.UncorrelatedResult)),
    )
  }
}

///|
// Reopen the installed codec from a new adoption, with the two saved requests
// as the only dispatch material. The raw success bodies are identical.
test "installed Kintone DELETE restores each saved revision and refuses the other approved request or target" {
  let fund = (_, _) => true
  let (mapping, active) = installed_delete_pair()
  let preview = delete_pair_preview(mapping)
  let targets = delete_pair_targets()
  let rows : Array[@installed_effect.InstalledEffectApprovedRow] = []
  let requests = []
  let ack : @io.Response = {
    accepted: true,
    status: 200,
    headers: [],
    body: b"{}",
  }
  for index, (id, bytes) in targets {
    let selector = @publication.effect_preview_ordered_row_correlation_wire(
      preview, 0, index,
    ).unwrap()
    let candidate = active.prepare_candidate("", selector, fund).unwrap()
    let observe = candidate.checks[1].project
    let read = bytes => {
      observe({ response: { ..ack, body: bytes, }, use_cid: "", })
    }
    assert_true(read(targets[1 - index].1) is None)
    guard read(bytes) is Some(Before(_, guard_cid, Some(target))) else {
      fail("missing original DELETE target")
    }
    assert_eq(
      Some(guard_cid),
      @publication.effect_preview_row_guard_version_cid(preview, 0, 1 - index),
    )
    let approved : @installed_effect.InstalledEffectApprovedRow = {
      value_wire: "",
      selector_wire: selector,
      dispatch_key_cid: "sha256:" +
      (if index == 0 { "7" } else { "8" }).repeat(64),
      target_recovery_wire: Some(target),
      saved_request_wire: None,
    }
    let delivery = active
      .prepare_delivery(active.binding, approved, fund)
      .unwrap()
    let revision = if index == 0 { "19" } else { "9007199254740994" }
    let expected =
      $|{"app":"12","ids":["\{id}"],"revisions":["\{revision}"]}
    assert_eq(delivery.request.operation, "kintone:records:delete")
    assert_eq(delivery.request.body, @utf8.encode(expected))
    assert_eq(delivery.original.logical_cid, candidate.logical_cid)
    requests.push(delivery.original.request_cid)
    rows.push({ ..approved, saved_request_wire: Some(delivery.recovery_wire), })
  }
  assert_true(requests[0] != requests[1])
  let (_, cold) = installed_delete_pair()
  for index, row in rows {
    let restore = row => cold.prepare_delivery(active.binding, row, fund)
    let other = rows[1 - index]
    for
      changed in [
        { ..row, target_recovery_wire: other.target_recovery_wire, },
        { ..row, saved_request_wire: other.saved_request_wire, },
        { ..row, dispatch_key_cid: other.dispatch_key_cid, },
      ] {
      assert_true(restore(changed) is Err(InvalidConfiguration))
    }
    let held = restore(row).unwrap()
    assert_eq(held.original.request_cid, requests[index])
    let project = reply => (held.project)(row.dispatch_key_cid, reply)
    assert_eq(project(ack), Some({ "state": "applied", "result": {} }))
    assert_true(project({ ..ack, status: 409, }) is None)
    assert_true(project({ ..ack, body: b"{\"accepted\":true}", }) is None)
  }
}
