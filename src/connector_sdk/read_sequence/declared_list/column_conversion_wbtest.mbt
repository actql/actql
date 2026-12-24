///|
fn column_conversion_fixture(
  body : Bytes,
  column : Column,
  nodes : Int32,
  text_bytes : Int32,
) -> Result[String, ListIssue] {
  let list : ListSpec[Unit] = {
    resource: "items",
    request: {
      path: "/items",
      operation: "read",
      fixed: [],
      size_arg: None,
      cursor_arg: None,
    },
    rows_at: Required(["items"]),
    cursor: Single,
    columns: [column],
    unique_key: None,
    errors: Map([]),
    envelope_fields: None,
    check_page: None,
    check_row: None,
  }
  read_response(list, (), body, {
    max_bytes: 4096,
    max_nodes: 128,
    max_depth: 8,
    max_rows: 2,
    max_cursor_bytes: 1,
    max_value_nodes: nodes,
    max_value_text_bytes: text_bytes,
  }).bind(page => rows_wire(page, [column.name][:], 4096, 128, 8))
}

///|
fn split_label_response(
  body : Bytes,
  nodes : Int32,
  text_bytes : Int32,
  nullable~ : Bool = true,
) -> Result[String, ListIssue] {
  column_conversion_fixture(
    body,
    {
      name: "labels",
      contract: @contract.array_contract(
        @contract.primitive(StringType, nullable=false),
        nullable~,
      ).unwrap(),
      source: SplitText(["labels"], separator=";"),
    },
    nodes,
    text_bytes,
  )
}

///|
test "declared text splitting preserves exact array items while charging their expanded extent" {
  let body = @utf8.encode(
    (
      #|{"items":[{"labels":";é;é;"}]}
    ),
  )
  assert_eq(
    split_label_response(body, 5, 4),
    Ok("[{\"labels\":[\"\",\"é\",\"é\",\"\"]}]"),
  )
  assert_eq(split_label_response(body, 4, 4), Err(BudgetExceeded))
  assert_eq(split_label_response(body, 5, 3), Err(BudgetExceeded))
  assert_eq(
    split_label_response(b"{\"items\":[{\"labels\":\"\"}]}", 1, 1),
    Ok("[{\"labels\":[]}]"),
  )
  assert_eq(
    split_label_response(b"{\"items\":[{\"labels\":null}]}", 1, 1),
    Ok("[{\"labels\":null}]"),
  )
  assert_eq(
    split_label_response(
      b"{\"items\":[{\"labels\":null}]}",
      1,
      1,
      nullable=false,
    ),
    Err(InvalidCell("labels")),
  )
  assert_eq(
    split_label_response(b"{\"items\":[{}]}", 1, 1),
    Ok("[{\"labels\":null}]"),
  )
  assert_eq(
    split_label_response(b"{\"items\":[{}]}", 1, 1, nullable=false),
    Err(InvalidCell("labels")),
  )
}

///|
test "declared text splitting counts the combined output of two original rows" {
  let body = b"{\"items\":[{\"labels\":\"a;a\"},{\"labels\":\";b\"}]}"
  assert_true(split_label_response(body, 6, 3) is Ok(_))
  assert_eq(split_label_response(body, 5, 3), Err(BudgetExceeded))
  assert_eq(split_label_response(body, 6, 2), Err(BudgetExceeded))
}

///|
fn decimal_token_response(
  body : String,
  max_text_bytes : Int32,
) -> Result[String, ListIssue] {
  column_conversion_fixture(
    @utf8.encode(body),
    {
      name: "amount",
      contract: @contract.decimal_contract(20, 2, nullable=true).unwrap(),
      source: NumberTokenDecimal(["amount"]),
    },
    2,
    max_text_bytes,
  )
}

///|
test "declared Decimal conversion uses the original Number token and refuses loss of precision" {
  let exact =
    #|{"items":[{"amount":900719925474099301e-2}]}
  assert_eq(
    decimal_token_response(exact, 19),
    Ok("[{\"amount\":\"9007199254740993.01\"}]"),
  )
  assert_eq(decimal_token_response(exact, 18), Err(BudgetExceeded))
  assert_eq(
    decimal_token_response("{\"items\":[{\"amount\":1e18}]}", 50),
    Err(DecimalOutOfRange("amount")),
  )
  assert_eq(
    decimal_token_response("{\"items\":[{\"amount\":1e-3}]}", 50),
    Err(DecimalBeyondScale("amount")),
  )
  assert_eq(
    decimal_token_response("{\"items\":[{\"amount\":\"1.00\"}]}", 50),
    Err(InvalidCell("amount")),
  )
  assert_eq(
    decimal_token_response("{\"items\":[{\"amount\":null}]}", 1),
    Ok("[{\"amount\":null}]"),
  )
  assert_eq(
    decimal_token_response("{\"items\":[{}]}", 1),
    Ok("[{\"amount\":null}]"),
  )
}

///|
test "declared Decimal text retains exact optional fixed-scale values" {
  let column : Column = {
    name: "amount",
    contract: @contract.decimal_contract(38, 10, nullable=true).unwrap(),
    source: DecimalText(["properties", "amount"]),
  }
  let original =
    #|{"items":[{"properties":{"amount":"9007199254740993.01"}}]}
  let expected =
    #|[{"amount":"9007199254740993.0100000000"}]
  assert_eq(
    column_conversion_fixture(@utf8.encode(original), column, 1, 27),
    Ok(expected),
  )
  assert_eq(
    column_conversion_fixture(@utf8.encode(original), column, 1, 26),
    Err(BudgetExceeded),
  )
  let blank = b"{\"items\":[{\"properties\":{\"amount\":\"\"}}]}"
  assert_eq(column_conversion_fixture(blank, column, 1, 0), Err(InvalidLimits))
  assert_eq(
    column_conversion_fixture(blank, column, 1, 1),
    Ok("[{\"amount\":null}]"),
  )
  assert_eq(
    column_conversion_fixture(
      blank,
      {
        ..column,
        contract: @contract.with_nullability(column.contract, false),
      },
      1,
      1,
    ),
    Err(InvalidCell("amount")),
  )
  assert_eq(
    column_conversion_fixture(
      b"{\"items\":[{\"properties\":{\"amount\":\"0.00000000001\"}}]}", column, 1,
      27,
    ),
    Err(DecimalBeyondScale("amount")),
  )
}

///|
test "declared Timestamp conversion reserves canonical output before lending original spelling" {
  let calls = Ref(0)
  let column : Column = {
    name: "changed",
    contract: @contract.primitive(TimestampType, nullable=true),
    source: TimestampText(["changed"], project=text => {
      calls.val += 1
      if text.length() == 28 && text.has_suffix("+0000") {
        Some(text[:23].to_owned() + "Z")
      } else {
        None
      }
    }),
  }
  let original = b"{\"items\":[{\"changed\":\"2026-01-02T03:04:05.123+0000\"}]}"
  assert_eq(
    column_conversion_fixture(original, column, 1, 23),
    Err(BudgetExceeded),
  )
  assert_eq(calls.val, 0)
  assert_eq(
    column_conversion_fixture(original, column, 1, 24),
    Ok("[{\"changed\":\"2026-01-02T03:04:05.123Z\"}]"),
  )
  assert_eq(calls.val, 1)
  for
    original in [
      b"{\"items\":[{\"changed\":\"2026-01-02T03:04:05.123Z\"}]}", b"{\"items\":[{\"changed\":\"2026-01-02T03:04:05.123+0100\"}]}",
      b"{\"items\":[{\"changed\":\"2026-01-02T03:04:05+0000\"}]}", b"{\"items\":[{\"changed\":\"2026-02-30T03:04:05.123+0000\"}]}",
    ] {
    assert_eq(
      column_conversion_fixture(original, column, 1, 24),
      Err(InvalidCell("changed")),
    )
  }
  assert_eq(
    column_conversion_fixture(b"{\"items\":[{\"changed\":null}]}", column, 1, 1),
    Ok("[{\"changed\":null}]"),
  )
  assert_eq(
    column_conversion_fixture(b"{\"items\":[{}]}", column, 1, 1),
    Ok("[{\"changed\":null}]"),
  )
}

///|
test "declared Object conversion checks the complete original member set before bounded construction" {
  let text = @contract.primitive(StringType, nullable=true)
  let decimal = @contract.decimal_contract(7, 2, nullable=false).unwrap()
  let column : Column = {
    name: "location",
    contract: @contract.object_contract(
      [("zip", text), ("latitude", decimal)],
      nullable=true,
      max_fields=2,
      max_name_bytes=11,
    ).unwrap(),
    source: ObjectFields(
      ["location"],
      Map([
        ("zip", At(["postalCode"])),
        ("latitude", NumberTokenDecimal(["lat"])),
      ]),
    ),
  }
  let exact = b"{\"items\":[{\"location\":{\"lat\":1.23e1,\"postalCode\":\"X\"}}]}"
  assert_eq(
    column_conversion_fixture(exact, column, 3, 17),
    Ok("[{\"location\":{\"latitude\":\"12.30\",\"zip\":\"X\"}}]"),
  )
  assert_eq(
    column_conversion_fixture(exact, column, 2, 17),
    Err(BudgetExceeded),
  )
  assert_eq(
    column_conversion_fixture(exact, column, 3, 16),
    Err(BudgetExceeded),
  )
  for
    body in [
      b"{\"items\":[{\"location\":{\"lat\":1.23e1}}]}", b"{\"items\":[{\"location\":{\"lat\":1.23e1,\"postalCode\":\"X\",\"extra\":0}}]}",
    ] {
    assert_eq(
      column_conversion_fixture(body, column, 3, 17),
      Err(InvalidCell("location")),
    )
  }
  assert_eq(
    column_conversion_fixture(
      b"{\"items\":[{\"location\":{\"lat\":1.23e1,\"postalCode\":null}}]}", column,
      3, 16,
    ),
    Ok("[{\"location\":{\"latitude\":\"12.30\",\"zip\":null}}]"),
  )
  assert_eq(
    column_conversion_fixture(
      b"{\"items\":[{\"location\":{\"lat\":null,\"postalCode\":\"X\"}}]}", column,
      3, 17,
    ),
    Err(InvalidCell("latitude")),
  )
  assert_eq(
    column_conversion_fixture(b"{\"items\":[{}]}", column, 1, 1),
    Ok("[{\"location\":null}]"),
  )
}

///|
test "declared array composes original object paths under one expanded value budget" {
  let text = @contract.primitive(StringType, nullable=false)
  let item = @contract.object_contract(
    [("id", text), ("one", text), ("two", text)],
    nullable=false,
    max_fields=3,
    max_name_bytes=8,
  ).unwrap()
  let column : Column = {
    name: "rows",
    contract: @contract.array_contract(item, nullable=false, max_items=Some(2L)).unwrap(),
    source: ArrayElements(
      ["entries"],
      ObjectFields(
        [],
        Map([
          ("id", At(["id"])),
          ("one", At(["body", "a"])),
          ("two", At(["body", "b"])),
        ]),
      ),
    ),
  }
  let original = b"{\"items\":[{\"entries\":[{\"id\":\"A\",\"body\":{\"a\":\"1\",\"b\":\"2\"}},{\"id\":\"B\",\"body\":{\"a\":\"3\",\"b\":\"4\"}}]}]}"
  assert_eq(
    column_conversion_fixture(original, column, 9, 22),
    Ok(
      "[{\"rows\":[{\"id\":\"A\",\"one\":\"1\",\"two\":\"2\"},{\"id\":\"B\",\"one\":\"3\",\"two\":\"4\"}]}]",
    ),
  )
  assert_eq(
    column_conversion_fixture(original, column, 8, 22),
    Err(BudgetExceeded),
  )
  assert_eq(
    column_conversion_fixture(original, column, 9, 21),
    Err(BudgetExceeded),
  )
  assert_eq(
    column_conversion_fixture(b"{\"items\":[{\"entries\":[]}]}", column, 1, 1),
    Ok("[{\"rows\":[]}]"),
  )
  assert_eq(
    column_conversion_fixture(
      b"{\"items\":[{\"entries\":[{\"id\":\"A\",\"body\":{\"a\":\"1\"}}]}]}", column,
      9, 22,
    ),
    Err(InvalidCell("rows")),
  )
}

///|
test "preserving read distinguishes original field keys and seeks from the exact final key" {
  let list : ListSpec[Unit] = {
    resource: "items",
    request: {
      path: "/rows",
      operation: "read",
      fixed: [],
      size_arg: None,
      cursor_arg: None,
    },
    rows_at: Required(["items"]),
    cursor: Single,
    columns: [
      column("id", StringType, ["id"], nullable=false),
      column("original", StringType, ["e\u0301"], nullable=false),
      column("other", StringType, ["é"], nullable=false),
    ],
    unique_key: Some("id"),
    errors: Map([]),
    envelope_fields: None,
    check_page: None,
    check_row: None,
  }
  let limits : DecodeLimits = {
    max_bytes: 2048,
    max_nodes: 32,
    max_depth: 8,
    max_rows: 2,
    max_cursor_bytes: 32,
    max_value_nodes: 12,
    max_value_text_bytes: 256,
  }
  let seek : OrderedSeek = {
    page_size: 2,
    prior: None,
    key_path: ["id"],
    strictly_after: (value, prior) => value > prior,
  }
  let original =
    #|{"items":[{"id":"9007199254740992","e\u0301":"decomposed","é":"composed"},{"id":"9007199254740993","e\u0301":"second","é":"other"}]}
  let full = read_response(
    list,
    (),
    @utf8.encode(original),
    limits,
    keys=PreserveKeys,
    seek=Some(seek),
  ).unwrap()
  assert_eq(full.next_cursor, Some("9007199254740993"))
  assert_eq(
    rows_wire(full, ["original", "other"][:], 256, 32, 8).unwrap(),
    "[{\"original\":\"decomposed\",\"other\":\"composed\"},{\"original\":\"second\",\"other\":\"other\"}]",
  )
  assert_true(read_response(list, (), @utf8.encode(original), limits) is Err(_))
  let continued = { ..seek, prior: full.next_cursor, }
  assert_eq(
    read_response(
      list,
      (),
      b"{\"items\":[]}",
      limits,
      keys=PreserveKeys,
      seek=Some(continued),
    ).unwrap().next_cursor,
    None,
  )
  assert_true(
    read_response(
      list,
      (),
      @utf8.encode(original),
      limits,
      keys=PreserveKeys,
      seek=Some(continued),
    )
    is Err(InvalidCursor),
  )
}

///|
test "the common array projection checks principal fields and preserves selected codes" {
  let contract = @contract.array_contract(
    @contract.primitive(StringType, nullable=false),
    nullable=false,
  ).unwrap()
  let source = ArrayElements(
    ["records"],
    ObjectText([], field="code", companion="name"),
  )
  let column : Column = { name: "members", contract, source, }
  let valid =
    #|{"items":[{"records":[{"code":"α","name":"A"},{"code":"α","name":""}]}]}
  assert_eq(
    column_conversion_fixture(@utf8.encode(valid), column, 3, 4),
    Ok("[{\"members\":[\"α\",\"α\"]}]"),
  )
  for
    invalid in [
      b"{\"items\":[{\"records\":[{\"code\":\"a\"}]}]}", b"{\"items\":[{\"records\":[{\"code\":\"\",\"name\":\"A\"}]}]}",
      b"{\"items\":[{\"records\":[{\"code\":\"a\",\"name\":false}]}]}",
    ] {
    assert_eq(
      column_conversion_fixture(invalid, column, 3, 4),
      Err(InvalidCell("members")),
    )
  }
}

///|
test "a nested opaque token is admitted under its UTF-8 byte bound" {
  let position = RequiredNestedToken(
    parent_at=["paging", "next"],
    field_name="after",
  )
  let root = fn(token : String) {
    admit_response(
      @utf8.encode("{\"paging\":{\"next\":{\"after\":\"" + token + "\"}}}"),
      1024,
      30,
      8,
    ).unwrap().root
  }
  let boundary = "界".repeat(64)
  assert_eq(read_cursor(root(boundary), position, 192), Ok(Some(boundary)))
  assert_eq(read_cursor(root(boundary), position, 191), Err(BudgetExceeded))
  let supplementary = "😀".repeat(32) + "a"
  assert_eq(
    read_cursor(root(supplementary), position, 192),
    Ok(Some(supplementary)),
  )
  for
    (body, expected) in [
      (b"{}", Ok(None)),
      (b"{\"paging\":{\"next\":{}}}", Err(InvalidCursor)),
      (b"{\"paging\":{\"next\":null}}", Err(InvalidCursor)),
      (b"{\"paging\":{\"next\":{\"after\":\"\"}}}", Err(InvalidCursor)),
    ] {
    let input = admit_response(body, 1024, 30, 8).unwrap()
    assert_eq(read_cursor(input.root, position, 192), expected)
  }
}

///|
test "nullable calendar text uses the original Date contract and the fixed-width reservation" {
  let column : Column = {
    name: "day",
    contract: @contract.primitive(DateType, nullable=true),
    source: ScalarText(["day"], Temporal(text => Some(text))),
  }
  let body = b"{\"items\":[{\"day\":\"2026-12-24\"}]}"
  assert_eq(
    column_conversion_fixture(body, column, 1, 10),
    Ok("[{\"day\":\"2026-12-24\"}]"),
  )
  assert_eq(column_conversion_fixture(body, column, 1, 9), Err(BudgetExceeded))
  assert_eq(
    column_conversion_fixture(b"{\"items\":[{\"day\":\"\"}]}", column, 1, 1),
    Ok("[{\"day\":null}]"),
  )
  assert_eq(
    column_conversion_fixture(
      b"{\"items\":[{\"day\":\"2026-02-30\"}]}", column, 1, 10,
    ),
    Err(InvalidCell("day")),
  )
}
