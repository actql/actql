///|
// These independently authored inputs pin the original Catalog, Mapping and
// target schema. The common Values host owns execution and all Result pins.
fn notion_original_execution() -> (
  @strategy.CapturedEffectRunDAG,
  @strategy.CapturedEffectInputs,
  @client_local_host.LocalValuesExecution,
) raise {
  let prefix =
    #|{"command_contracts":[],"connector_capabilities":[],"connector_catalogs":[{"catalog_cid":"sha256:16af648d9098bbeea442a6e1effb5feeed3e5d882b341e86f5d95ff86ec44485","commands":[],"connector_id":"notion","connector_version":"fixture","contracts":[],"schema":"actql.connector_catalog/0.1","source_views":[]}],"connector_manifest":{"connectors":[{"connector":"notion","connector_id":"notion","connector_version":"fixture"}],"version":"actql-connectors/0.1"},"contract_registry":[],
  let mapping =
    #|{"connector_manifest_cid":"sha256:ccdfb98851b6634e16c16abeeba92830c095afde416c153b53fa2d7e0c685c36","conversions":[],"mapping_contract_cid":"sha256:a82497e7bc6d0e0f7d159a5b650e19ef1203ca2b5cdfbde86e8548c919611ab8","mapping_ref":"mapping:notion.fixture.v1","permission_rules":[{"effect_kind":"update","permissions":["scope:write"],"selector_class":"id","write_fields":["Amount","End","Plain","Start"]}],"primary_identity":"Id","required_fields":[],"required_permissions":[],"resource_identity_cid":"sha256:bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb","row_mapping":{"Amount":{"field":"amount","null_behavior":"reject"},"End":{"field":"end","null_behavior":"write_null"},"Plain":{"field":"plain","null_behavior":"reject"},"Start":{"field":"start","null_behavior":"reject"}},"schema":"actql.mapping_contract/0.1","target_ref":"connector://notion/pages","target_schema":{"additional_properties":false,"fields":{"Amount":{"nullable":false,"precision":20,"scale":2,"type":"decimal"},"End":{"nullable":true,"type":"date"},"Id":{"nullable":false,"type":"string"},"Plain":{"nullable":false,"type":"string"},"Start":{"nullable":false,"type":"date"}},"nullable":false,"type":"object"},"target_schema_identity":"sha256:fa87f47ff197b647873f2da040ee50dce2ff6e7d26a51e1d607a78328bbdfc48","version":"fixture","writable_fields":["Amount","End","Plain","Start"]}
  let document =
    #|{"version":"actql/0.1","id":"notion-original-property-values","stages":[{"id":"values","inputs":{},"steps":[{"values":{"schema":{"id":{"type":"string","nullable":false},"amount":{"type":"decimal","precision":20,"scale":2,"nullable":false},"end":{"type":"date","nullable":true},"plain":{"type":"string","nullable":false},"start":{"type":"date","nullable":false}},"rows":[{"id":"one","amount":"9007199254740993.25","start":"2024-02-29","end":null,"plain":"2024-02-29"},{"id":"two","amount":"-9007199254740993.25","start":"2024-03-01","end":"2024-03-02","plain":"2024-03-01"}]},"as":"selected"}],"results":{"out":{"from":"selected","fields":["plain","end","id","start","amount"]}},"effects":{"save":{"update":{"target":"connector://notion/pages","mapping":"mapping:notion.fixture.v1","from":{"result":"out"},"id":"id","set":{"Amount":{"field":"amount"},"End":{"field":"end"},"Plain":{"field":"plain"},"Start":{"field":"start"}}}}}}],"results":{"published":{"from":{"stage":"values","result":"out"}}}}
  let (program, environment, limits) = local_mapped_effect_fixture(
    document, prefix, mapping,
  )
  let prepared = @publication_host.prepare_client_effect_computation(
    program,
    Json,
    environment,
    None,
    [],
    limits,
  ).unwrap()
  checked_original_effect_execution(prepared)
}

///|
fn notion_original_catalog() -> @property_catalog.NotionDataSourceCatalog {
  let limits : @property_catalog.NotionDatabaseLimits = {
    max_bytes: 8192,
    max_nodes: 512,
    max_depth: 16,
    max_data_sources: 8,
    max_properties: 8,
    max_identity_bytes: 128,
    max_name_bytes: 128,
  }
  let db =
    #|{"object":"database","id":"db","data_sources":[{"id":"other","name":"Main"},{"id":"selected","name":"Main"}]}
  let source =
    #|{"object":"data_source","id":"selected","parent":{"type":"database_id","database_id":"db"},"properties":{"Budget":{"id":"amount%3Aid","name":"Budget","type":"number","number":{}},"Period":{"id":"date%3Aid","name":"Period","type":"date","date":{}},"Notes":{"id":"text%3Aid","name":"Notes","type":"rich_text","rich_text":{}}}}
  @property_catalog.project_notion_data_source(
    @property_catalog.project_notion_database(@utf8.encode(db), limits).unwrap(),
    1,
    @utf8.encode(source),
    limits,
  ).unwrap()
}

///|
fn notion_mapping_field(
  row : @strategy.CapturedEffectCheckedProposalRow,
  index : Int32,
  expected : String,
) -> @admitted.CheckedValue raise {
  let (name, value) = @strategy.captured_effect_checked_proposal_row_field_at(
    row, index,
  ).unwrap()
  assert_eq(name, expected)
  value
}

///|
fn notion_mapping_row(
  plan : @strategy.CapturedEffectProposalPlan,
  exported : @strategy.CapturedEffectLocalResultExport,
  original : @execution.CompletedOutputExportOriginalRow,
) -> @strategy.CapturedEffectCheckedProposalRow {
  @strategy.project_captured_effect_checked_proposal_row(
    plan,
    exported,
    original,
    10,
    100000,
    { max_nodes: 100, max_depth: 16, max_text_bytes: 1000, },
  ).unwrap()
}

///|
test "checked Notion Mapping writes preserve exact Decimal and nullable ranges from their own Result occurrence" {
  let (captured, inputs, execution) = notion_original_execution()
  let (owner, exported, stream) = checked_original_export(
    captured,
    inputs,
    execution,
    max_batch_bytes=Some(4096),
  )
  let plan = @strategy.prepare_captured_effect_proposal_plan(
    inputs, 0, 10, 100000,
  ).unwrap()
  let other = @strategy.prepare_captured_effect_proposal_plan(
    inputs, 0, 10, 100000,
  ).unwrap()
  let source = notion_original_catalog()
  let foreign = notion_original_catalog()
  let limits : @property_catalog.NotionPropertyWriteLimits = {
    max_bytes: 65536,
    max_nodes: 4096,
    max_depth: 16,
    max_properties: 4,
    max_items: 100,
    max_text_units: 10000,
    max_work: 100000,
  }
  let expected = [
    (
      #|{"properties":{"amount%3Aid":{"number":9007199254740993.25},"date%3Aid":{"date":{"start":"2024-02-29","end":null}}}}
    ),
    (
      #|{"properties":{"amount%3Aid":{"number":-9007199254740993.25},"date%3Aid":{"date":{"start":"2024-03-01","end":"2024-03-02"}}}}
    ),
  ]
  let escaped = []
  for index, bytes in expected {
    let (wire, original) = @execution.next_completed_output_export_original_row(
        stream, 1000, 64, 10000,
      )
      .unwrap()
      .unwrap()
    assert_eq(
      @execution.completed_output_export_original_row_index(original),
      index,
    )
    let row = notion_mapping_row(plan, exported, original)
    let same = notion_mapping_row(other, exported, original)
    let id = @strategy.captured_effect_checked_proposal_row_selector(row).unwrap()
    let expected_id = if index == 0 { "one" } else { "two" }
    assert_true(id.value is @admitted.Text(value) && value == expected_id)
    assert_eq(
      @strategy.captured_effect_checked_proposal_row_field_count(row),
      Some(4),
    )
    let amount = notion_mapping_field(row, 0, "Amount")
    let end = notion_mapping_field(row, 1, "End")
    let plain = notion_mapping_field(row, 2, "Plain")
    let start = notion_mapping_field(row, 3, "Start")
    let number = @property_catalog.prepare_notion_property_write(
      source, 0, amount, limits,
    ).unwrap()
    let period = @property_catalog.prepare_notion_date_range_property_write(
      source, 1, start, end, limits,
    ).unwrap()
    assert_true(
      @property_catalog.prepare_notion_property_write(source, 1, plain, limits)
      is Err(InvalidValue(_)),
    )
    assert_true(
      @property_catalog.notion_property_write_matches(number, source, 0, amount),
    )
    assert_true(
      @property_catalog.notion_date_range_property_write_matches(
        period, source, 1, start, end,
      ),
    )
    assert_false(
      @property_catalog.notion_property_write_matches(
        number,
        source,
        0,
        notion_mapping_field(same, 0, "Amount"),
      ),
    )
    assert_false(
      @property_catalog.notion_date_range_property_write_matches(
        period,
        source,
        1,
        notion_mapping_field(same, 3, "Start"),
        end,
      ),
    )
    assert_false(
      @property_catalog.notion_date_range_property_write_matches(
        period,
        source,
        1,
        start,
        notion_mapping_field(same, 1, "End"),
      ),
    )
    assert_true(
      @property_catalog.notion_page_properties_write_wire(
        foreign,
        [number],
        limits,
      )
      is Err(ForeignOriginal),
    )
    assert_true(
      @property_catalog.notion_page_properties_write_wire(
        source,
        [number, number],
        limits,
      )
      is Err(DuplicateProperty("amount%3Aid")),
    )
    assert_eq(
      @property_catalog.notion_page_properties_write_wire(
        source,
        [number, period],
        limits,
      ).unwrap(),
      bytes,
    )
    let expected_decimal = if index == 0 {
      "9007199254740993.25"
    } else {
      "-9007199254740993.25"
    }
    assert_true(wire.contains("\"amount\":\"" + expected_decimal + "\""))
    @strategy.retire_captured_effect_checked_proposal_row(same)
    escaped.push(row)
  }
  assert_true(
    @execution.next_completed_output_export_original_row(
      stream, 1000, 64, 10000,
    )
    is Ok(None),
  )
  @execution.finish_completed_output_export(stream).unwrap() |> ignore
  @strategy.finish_captured_effect_proposal_plan(plan, 2).unwrap()
  @strategy.cancel_captured_effect_proposal_plan(other)
  for row in escaped {
    assert_true(
      @strategy.captured_effect_checked_proposal_row_field_at(row, 0) is None,
    )
    @strategy.retire_captured_effect_checked_proposal_row(row)
  }
  owner.close()
  values_effect_export_test_close(captured, inputs, execution)
}

///|
test "a checked Mapping never projects a partial Decimal row from a small export batch" {
  let (captured, inputs, execution) = notion_original_execution()
  let (owner, _, stream) = checked_original_export(
    captured,
    inputs,
    execution,
    max_batch_bytes=Some(64),
  )
  assert_true(
    @execution.next_completed_output_export_original_row(
      stream, 1000, 64, 10000,
    )
    is Err(Wire(Encoding(@encode.OutputLimit))),
  )
  assert_true(@execution.finish_completed_output_export(stream) is Err(Closed))
  owner.close()
  values_effect_export_test_close(captured, inputs, execution)
}

///|
async test "returning captured Mapping inputs across an await fences the next row and publication" {
  let (captured, inputs, execution) = notion_original_execution()
  let (owner, exported, stream) = checked_original_export(
    captured,
    inputs,
    execution,
    max_batch_bytes=Some(4096),
  )
  let next = @strategy.prepare_captured_effect_proposal_plan(
    inputs, 0, 10, 100000,
  ).unwrap()
  let finish = @strategy.prepare_captured_effect_proposal_plan(
    inputs, 0, 10, 100000,
  ).unwrap()
  let (_, original) = @execution.next_completed_output_export_original_row(
      stream, 1000, 64, 10000,
    )
    .unwrap()
    .unwrap()
  let row = notion_mapping_row(next, exported, original)
  let pending = notion_mapping_row(finish, exported, original)
  assert_true(@strategy.captured_effect_checked_proposal_row_available(row))
  assert_eq(@strategy.captured_effect_proposal_plan_staged_rows(next), Some(2))
  @async.pause()
  @strategy.release_captured_effect_inputs(inputs) |> ignore
  // The relation stream still has its own token. Neither a second borrow nor
  // an attempted completion of the first row may escape as a proposal.
  assert_true(
    @execution.completed_output_export_original_row_available(original),
  )
  assert_true(owner.captured_export() is None)
  assert_true(
    @strategy.captured_effect_checked_proposal_row_field_at(row, 0) is None,
  )
  assert_true(
    @strategy.captured_effect_checked_proposal_row_selector(pending) is None,
  )
  assert_true(
    @strategy.finish_captured_effect_proposal_plan(finish, 1) is Err(NotReady),
  )
  assert_true(
    @strategy.project_captured_effect_checked_proposal_row(
      next,
      exported,
      original,
      10,
      100000,
      { max_nodes: 100, max_depth: 16, max_text_bytes: 1000, },
    )
    is Err(NotReady),
  )
  assert_true(
    @strategy.prepare_captured_effect_proposal_plan(inputs, 0, 10, 100000)
    is Err(InvalidMember),
  )
  @strategy.retire_captured_effect_checked_proposal_row(row)
  @strategy.retire_captured_effect_checked_proposal_row(pending)
  @execution.cancel_completed_output_export(stream)
  owner.close()
  values_effect_export_test_close(captured, inputs, execution)
}
