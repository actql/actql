///|
test "declared subtable projects the adopted record fields and exact original identity" {
  let form =
    #|{"revision":"7","properties":{"lines":{"code":"lines","type":"SUBTABLE","fields":{"subject":{"code":"subject","type":"SINGLE_LINE_TEXT"},"memo":{"code":"memo","type":"MULTI_LINE_TEXT"}}}}}
  let original = project_form_fields(
    @utf8.encode(form),
    "12",
    form_test_limits(),
  ).unwrap()
  let body = @utf8.encode(
    (
      #|{"records":[{"$id":{"type":"__ID__","value":"9007199254740993"},"$revision":{"type":"__REVISION__","value":"9"},"lines":{"type":"SUBTABLE","value":[{"id":"9007199254740997","value":{"subject":{"type":"SINGLE_LINE_TEXT","value":"東京"},"memo":{"type":"MULTI_LINE_TEXT","value":"a\r\nb"}}}]}}],"totalCount":null}
    ),
  )
  let provider_page = project_record_page(body, original, ["lines"], {
    max_bytes: 4096,
    max_nodes: 128,
    max_depth: 16,
    max_rows: 2,
    max_columns: 4,
    max_cells: 10,
    max_table_rows: 2,
  }).unwrap()
  let checked = project_checked_record_page(provider_page, None, {
    max_columns: 4,
    max_name_bytes: 128,
    max_nodes: 32,
    max_depth: 16,
    max_text_bytes: 128,
  }).unwrap()
  let old = checked_record_rows(checked)[0]
  let list : @list.ListSpec[Unit] = {
    resource: "inquiries",
    request: {
      path: "/k/v1/records.json",
      operation: "kintone:records:read",
      fixed: [],
      size_arg: None,
      cursor_arg: None,
    },
    rows_at: Required(["records"]),
    cursor: Single,
    columns: [
      { name: "$id", contract: old[0].contract, source: At(["$id", "value"]), },
      {
        name: "lines",
        contract: old[1].contract,
        source: ArrayElements(
          ["lines", "value"],
          ObjectFields(
            [],
            Map([
              ("id", At(["id"])),
              ("subject", At(["value", "subject", "value"])),
              ("memo", At(["value", "memo", "value"])),
            ]),
          ),
        ),
      },
    ],
    unique_key: Some("$id"),
    errors: Map([]),
    envelope_fields: None,
    check_page: None,
    check_row: None,
  }
  let limits : @list.DecodeLimits = {
    max_bytes: 4096,
    max_nodes: 128,
    max_depth: 16,
    max_rows: 2,
    max_cursor_bytes: 32,
    max_value_nodes: 6,
    max_value_text_bytes: 55,
  }
  let selected = @list.read_response(list, (), body, limits).unwrap()
  assert_eq(@list.row_count(selected), 1)
  assert_eq(@list.page_keys(selected)[0], "9007199254740993")
  let writer = @encode.writer(4096, 128, 16)
  @encode.begin_array(writer)
  @encode.begin_object(writer)
  @encode.key(writer, "lines")
  @admitted.emit_checked_wire_value(old[1], writer)
  @encode.end_object(writer)
  @encode.end_array(writer)
  assert_eq(
    @list.rows_wire(selected, ["lines"][:], 4096, 128, 16).unwrap(),
    @encode.finish(writer),
  )
  assert_true(
    @list.read_response(list, (), body, { ..limits, max_value_nodes: 5, })
    is Err(BudgetExceeded),
  )
  assert_true(
    @list.read_response(list, (), body, { ..limits, max_value_text_bytes: 54, })
    is Err(BudgetExceeded),
  )
}
