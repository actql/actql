///|
fn effect_program(replacement : String) -> @stage_syntax.Program raise {
  parsed(
    source().replace(old="    create: {create: {}}", new=replacement),
    format=Yaml,
  )
}

///|
fn effect_header_error(
  program : @stage_syntax.Program,
) -> @stage_syntax.EffectHeaderIssueKind raise {
  match @stage_syntax.collect_effect_headers(program, 16, 16) {
    Err(issue) => @stage_syntax.effect_header_issue_kind(issue)
    Ok(_) => fail("expected Effect header rejection")
  }
}

///|
test "tuple selector headers retain their Result and accept repeated Result fields" {
  let pairs = "[{target_field: site, result_field: cell}, {target_field: serial, result_field: cell}]"
  for operation in ["update", "delete", "upsert"] {
    let selector = if operation == "upsert" {
      "key_tuple"
    } else {
      "match_tuple"
    }
    let changes = if operation == "delete" {
      ""
    } else {
      ", set: {state: {literal: ready}}"
    }
    let program = effect_program(
      "    create: {" +
      operation +
      ": {target: crm, mapping: mapping:crm.records.v1, from: {result: rows}, " +
      selector +
      ": " +
      pairs +
      changes +
      "}}",
    )
    let checked = @stage_syntax.collect_effect_headers(program, 1, 100).unwrap()
    let header = @stage_syntax.effect_header_at(checked, 0).unwrap()
    assert_eq(@stage_syntax.effect_header_source_result(header), Some("rows"))
    assert_eq(@stage_syntax.effect_header_kind(header), operation)
    assert_true(
      @stage_syntax.collect_effect_headers(
        program,
        1,
        @stage_syntax.effect_headers_work(checked) - 1,
      )
      is Err(_),
    )
  }
}

///|
test "tuple selector headers refuse duplicate target fields, singleton, and mixed selectors" {
  let pair = "{target_field: s, result_field: r}"
  let prefix = "    create: {delete: {target: crm, mapping: mapping:crm.records.v1, from: {result: rows}, "
  for
    selector in [
      "match_tuple: [" + pair + "]",
      "match_tuple: [" + pair + ", {target_field: s, result_field: q}]",
      "match_tuple: [" + pair + ", {target_field: n, result_field: q}], id: r",
    ] {
    assert_eq(
      effect_header_error(effect_program(prefix + selector + "}}")),
      InvalidBody,
    )
  }
  let both = effect_program(
    "    create: {upsert: {target: crm, mapping: mapping:crm.records.v1, from: {result: rows}, key: r, key_tuple: [" +
    pair +
    ", {target_field: n, result_field: q}], set: {state: {literal: ready}}}}",
  )
  assert_eq(effect_header_error(both), InvalidBody)
}

///|
fn table_header_fixture(metadata : String) -> @stage_syntax.Program raise {
  effect_program(
    "    create: {store: {target: crm, mapping: mapping:crm.store.v1, from: {result: rows}, table_write: " +
    metadata +
    "}}",
  )
}

///|
test "Table write headers retain fixed intent action and physical binding" {
  let metadata = "{intent: create_or_replace, action: create, expected_table: null, mapping_cid: 'sha256:" +
    "a".repeat(64) +
    "', capability_cid: 'sha256:" +
    "b".repeat(64) +
    "', installation_binding_cid: 'sha256:" +
    "c".repeat(64) +
    "'}"
  let program = table_header_fixture(metadata)
  let headers = @stage_syntax.collect_effect_headers(program, 1, 100).unwrap()
  let header = @stage_syntax.effect_header_at(headers, 0).unwrap()
  assert_true(@stage_syntax.effect_header_table_write(header) is Some(_))
  assert_eq(
    @stage_syntax.effect_header_contract_ref(header),
    "mapping:crm.store.v1",
  )
  let work = @stage_syntax.effect_headers_work(headers)
  assert_true(work >= 6)
  assert_true(@stage_syntax.collect_effect_headers(program, 1, work) is Ok(_))
  assert_true(
    @stage_syntax.collect_effect_headers(program, 1, work - 1) is Err(_),
  )
  for
    invalid in [
      metadata.replace(old="action: create", new="action: replace"),
      metadata.replace(old="expected_table: null", new="expected_table: {}"),
      metadata.replace(old="intent: create_or_replace", new="intent: upsert"),
      metadata.replace(old="capability_cid:", new="unknown:"),
      metadata.replace(old="sha256:" + "b".repeat(64), new="sha256:invalid"),
    ] {
    assert_eq(effect_header_error(table_header_fixture(invalid)), InvalidBody)
  }
}

///|
test "Effect headers preserve every source occurrence and local policy" {
  let declarations =
    #|    create: {create: {target: crm, mapping: mapping:crm.create.v1, payload: {}, max_items: {$param: cap}}}
    #|    update: {update: {target: crm, mapping: mapping:crm.update.v1, from: {result: rows}, id: record_id, set: {state: {literal: ready}}, on_item_failure: continue}}
    #|    upsert: {upsert: {target: crm, mapping: mapping:crm.upsert.v1, from: {result: rows}, key: external_id, set: {state: {field: state}}}}
    #|    delete: {delete: {target: crm, mapping: mapping:crm.delete.v1, ids: [one]}}
    #|    command: {command: {from: {result: rows}, target: {field: resource}, contract: command:crm.invoke.v1, input: {}}}
    #|    store: {store: {target: crm, mapping: mapping:crm.store.v1, from: {result: rows}}}
  let program = effect_program(declarations)
  let inventory = @stage_syntax.collect_effect_headers(program, 6, 8).unwrap()
  assert_eq(@stage_syntax.effect_header_count(inventory), 6)
  assert_eq(@stage_syntax.effect_headers_work(inventory), 8)
  let first = @stage_syntax.effect_header_at(inventory, 0).unwrap()
  assert_eq(@stage_syntax.effect_header_stage(first), 0)
  assert_eq(@stage_syntax.effect_header_id(first), "create")
  assert_eq(@stage_syntax.effect_header_kind(first), "create")
  assert_eq(@stage_syntax.effect_header_source_result(first), None)
  assert_eq(@stage_syntax.effect_header_failure_policy(first), "halt")
  let second = @stage_syntax.effect_header_at(inventory, 1).unwrap()
  assert_eq(@stage_syntax.effect_header_id(second), "update")
  assert_eq(@stage_syntax.effect_header_source_result(second), Some("rows"))
  assert_eq(@stage_syntax.effect_header_failure_policy(second), "continue")
  assert_eq(
    @stage_syntax.effect_header_contract_ref(second),
    "mapping:crm.update.v1",
  )
  assert_eq(
    @stage_syntax.effect_header_id(
      @stage_syntax.effect_header_at(inventory, 5).unwrap(),
    ),
    "store",
  )
  assert_true(@stage_syntax.effect_header_at(inventory, 6) is None)
}

///|
test "Effect header collection is bounded before retaining another member" {
  let declarations =
    #|    create: {create: {target: crm, mapping: mapping:crm.create.v1, payload: {}}}
    #|    update: {update: {target: crm, mapping: mapping:crm.update.v1, ids: [one], set: {state: {literal: ready}}}}
  let program = effect_program(declarations)
  assert_eq(
    @stage_syntax.effect_header_issue_kind(
      @stage_syntax.collect_effect_headers(program, 1, 3).unwrap_err(),
    ),
    BudgetExceeded,
  )
  assert_eq(
    @stage_syntax.effect_header_issue_kind(
      @stage_syntax.collect_effect_headers(program, 2, 1).unwrap_err(),
    ),
    BudgetExceeded,
  )
  let metadata = effect_program(
    "    create: {meta: {note: present}, create: {target: crm, mapping: mapping:crm.create.v1, payload: {}}}",
  )
  assert_eq(
    @stage_syntax.effect_header_issue_kind(
      @stage_syntax.collect_effect_headers(metadata, 1, 1).unwrap_err(),
    ),
    BudgetExceeded,
  )
  assert_eq(
    @stage_syntax.effect_headers_work(
      @stage_syntax.collect_effect_headers(metadata, 1, 2).unwrap(),
    ),
    2,
  )
}

///|
test "Effect member identity retains its exact Stage occurrence" {
  let first = effect_program(
    "    create: {create: {target: crm, mapping: mapping:crm.create.v1, payload: {}}}",
  )
  let program = parsed(
    source()
    .replace(
      old="    create: {create: {}}",
      new="    create: {create: {target: crm, mapping: mapping:crm.create.v1, payload: {}}}",
    )
    .replace(
      old="    children: {from: parents}",
      new="    children: {from: parents}\n  effects:\n    create: {create: {target: crm, mapping: mapping:crm.create.v1, from: {result: children}}}",
    ),
    format=Yaml,
  )
  assert_eq(
    @stage_syntax.effect_header_count(
      @stage_syntax.collect_effect_headers(first, 2, 2).unwrap(),
    ),
    1,
  )
  let inventory = @stage_syntax.collect_effect_headers(program, 2, 2).unwrap()
  assert_eq(@stage_syntax.effect_header_count(inventory), 2)
  assert_eq(
    @stage_syntax.effect_header_stage(
      @stage_syntax.effect_header_at(inventory, 0).unwrap(),
    ),
    0,
  )
  let second = @stage_syntax.effect_header_at(inventory, 1).unwrap()
  assert_eq(@stage_syntax.effect_header_stage(second), 1)
  assert_eq(@stage_syntax.effect_header_id(second), "create")
  assert_eq(@stage_syntax.effect_header_source_result(second), Some("children"))
}

///|
test "Effect headers enforce the authored Mapping and Command ref grammar" {
  let valid : Array[String] = [
    "mapping:a.v0", "mapping:crm.opportunity/sub_type-1.v25", "command:crm.invoke.v1",
    "command:.internal.v0",
  ]
  for reference in valid {
    let body = if reference.has_prefix("command:") {
      "    create: {command: {from: {result: rows}, target: {field: resource}, contract: " +
      reference +
      ", input: {}}}"
    } else {
      "    create: {create: {target: crm, mapping: " +
      reference +
      ", payload: {}}}"
    }
    assert_eq(
      @stage_syntax.effect_header_count(
        @stage_syntax.collect_effect_headers(effect_program(body), 1, 2).unwrap(),
      ),
      1,
    )
  }
  let invalid : Array[String] = [
    "mapping:.hidden.v1", "mapping:crm.v", "mapping:crm.v1x", "mapping:crmé.v1",
    "mapping:crm space.v1", "mapping:crm.v-1", "command:.v1", "command:crm.v", "command:crm@x.v1",
  ]
  for reference in invalid {
    let body = if reference.has_prefix("command:") {
      "    create: {command: {from: {result: rows}, target: {field: resource}, contract: " +
      reference +
      ", input: {}}}"
    } else {
      "    create: {create: {target: crm, mapping: " +
      reference +
      ", payload: {}}}"
    }
    assert_eq(effect_header_error(effect_program(body)), InvalidBody)
  }
}

///|
test "Effect headers reject malformed alternatives without granting execution" {
  let valid = "    create: {create: {target: crm, mapping: mapping:crm.create.v1, payload: {}}}"
  let null_literal = effect_program(
    "    create: {update: {target: crm, mapping: mapping:crm.update.v1, ids: [one], set: {state: {literal: null}}}}",
  )
  assert_eq(
    @stage_syntax.effect_header_count(
      @stage_syntax.collect_effect_headers(null_literal, 1, 2).unwrap(),
    ),
    1,
  )
  assert_eq(
    @stage_syntax.effect_header_issue_kind(
      @stage_syntax.collect_effect_headers(null_literal, 1, 1).unwrap_err(),
    ),
    BudgetExceeded,
  )
  let cases : Array[(String, @stage_syntax.EffectHeaderIssueKind)] = [
    (
      "    create: {create: {target: crm, mapping: mapping:crm.create.v1, payload: {}, from: {result: rows}}}",
      InvalidSourceResult,
    ),
    (
      "    create: {create: {target: crm, mapping: mapping:crm.create.v1, from: {result: absent}}}",
      InvalidSourceResult,
    ),
    (
      "    create: {create: {target: crm, mapping: mapping:crm.create.v1, payload: {}, on_item_failure: halt}}",
      InvalidFailurePolicy,
    ),
    (
      "    create: {create: {target: crm, mapping: mapping:crm.create.v1, payload: {}, max_items: 0}}",
      InvalidMaxItems,
    ),
    (
      "    create: {create: {target: crm, mapping: mapping:crm.create.v1, payload: {}, max_items: {$param: ''}}}",
      InvalidMaxItems,
    ),
    (
      "    create: {create: {target: crm, mapping: mapping:crm.create.v1, payload: {}}, update: {}}",
      InvalidKind,
    ),
    (
      "    create: {meta: {actql_hidden: true}, create: {target: crm, mapping: mapping:crm.create.v1, payload: {}}}",
      InvalidDeclaration,
    ),
    (
      "    create: {update: {target: crm, mapping: mapping:crm.update.v1, ids: [one], set: {state: ready}}}",
      InvalidBody,
    ),
    (
      "    create: {update: {target: crm, mapping: mapping:crm.update.v1, ids: [one], set: {state: {literal: ready, field: source}}}}",
      InvalidBody,
    ),
    (
      "    create: {update: {target: crm, mapping: mapping:crm.update.v1, ids: [one], set: {state: {field: source}}}}",
      InvalidSourceResult,
    ),
    (
      "    create: {command: {from: {result: rows}, target: {field: resource}, contract: command:crm.invoke.v1, input: {value: true}}}",
      InvalidBody,
    ),
  ]
  assert_eq(
    @stage_syntax.effect_header_issue_kind(
      @stage_syntax.collect_effect_headers(effect_program(valid), -1, 1).unwrap_err(),
    ),
    InvalidLimits,
  )
  for (effect, expected) in cases {
    assert_eq(effect_header_error(effect_program(effect)), expected)
  }
}
