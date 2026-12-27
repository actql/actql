///|
fn fixture_local_csv_page(
  data : String,
  max_bytes~ : Int32 = 256,
  max_field_bytes~ : Int32 = 40,
  max_rows~ : Int32 = 3,
  max_page_bytes~ : Int32 = 1024,
) -> Result[String, LocalCsvPageIssue] {
  encode_local_csv_page(
    @utf8.encode(data),
    ["id", "name"],
    [true, false],
    ["id"],
    max_bytes,
    max_field_bytes,
    max_rows,
    max_page_bytes,
  )
}

///|
test "Local CSV yields original #3740 rows and exact canonical Int64 text" {
  assert_eq(
    fixture_local_csv_page("id,name\n1,A\n2,B\n3,C\n"),
    Ok(
      "[{\"id\":\"1\",\"name\":\"A\"},{\"id\":\"2\",\"name\":\"B\"},{\"id\":\"3\",\"name\":\"C\"}]",
    ),
  )
  assert_eq(
    fixture_local_csv_page(
      "\uFEFFname,id\r\n\"A, \"\"quoted\"\"\r\nline\",-9223372036854775808\r\n,9223372036854775807",
    ),
    Ok(
      "[{\"name\":\"A, \\\"quoted\\\"\\r\\nline\",\"id\":\"-9223372036854775808\"},{\"name\":\"\",\"id\":\"9223372036854775807\"}]",
    ),
  )
  assert_eq(fixture_local_csv_page("id,name\n"), Ok("[]"))
  assert_eq(
    fixture_local_csv_page("id,name\n1,"),
    Ok("[{\"id\":\"1\",\"name\":\"\"}]"),
  )
}

///|
test "Local CSV rejects bad width header quoting encoding and exact key values" {
  for
    pair in [
      ("id,id\n1,A", InvalidLocalCsvHeader),
      ("id,other\n1,A", InvalidLocalCsvHeader),
      ("id,name\n1,A,", InvalidLocalCsvWidth),
      ("id,name\n1", InvalidLocalCsvWidth),
      ("id,name\n1,\"A", InvalidLocalCsvQuote),
      ("id,name\n1,\"A\"x", InvalidLocalCsvSeparator),
      ("id,name\r1,A", InvalidLocalCsvSeparator),
      ("id,name\n1,\u0000", InvalidLocalCsvValue),
      ("id,name\n9223372036854775808,A", InvalidLocalCsvInt64),
      ("id,name\n-0,A", InvalidLocalCsvInt64),
      ("id,name\n01,A", InvalidLocalCsvInt64),
      ("id,name\n1,A\n1,B", DuplicateLocalCsvKey),
    ] {
    assert_eq(fixture_local_csv_page(pair.0), Err(pair.1))
  }
  assert_eq(
    encode_local_csv_page(
      b"id,name\n1,\xff",
      ["id", "name"],
      [true, false],
      ["id"],
      256,
      40,
      3,
      1024,
    ),
    Err(InvalidLocalCsvEncoding),
  )
}

///|
test "Local CSV uses independent exact raw record and JSON output limits" {
  let data = "id,name\n1,ABCD"
  assert_true(
    fixture_local_csv_page(
      data,
      max_bytes=data.length(),
      max_field_bytes=4,
      max_rows=1,
    )
    is Ok(_),
  )
  assert_eq(
    fixture_local_csv_page(data, max_bytes=data.length() - 1),
    Err(LocalCsvBytesLimit),
  )
  assert_eq(
    fixture_local_csv_page(data + "E", max_field_bytes=4),
    Err(LocalCsvFieldLimit),
  )
  assert_eq(
    fixture_local_csv_page(data + "\n2,E", max_rows=1),
    Err(LocalCsvRowsLimit),
  )
  let escaped = "id,name\n1,😀\n2,\t"
  let wire = "[{\"id\":\"1\",\"name\":\"😀\"},{\"id\":\"2\",\"name\":\"\\t\"}]"
  let extent = @utf8.encode(wire).length()
  assert_eq(fixture_local_csv_page(escaped, max_page_bytes=extent), Ok(wire))
  assert_eq(
    fixture_local_csv_page(escaped, max_page_bytes=extent - 1),
    Err(LocalFilesPageBytesLimit),
  )
}

///|
test "Local CSV reserves measured key growth before a later page and returns the growth overlap" {
  // Two one-row pages with exact UTF-16 keys ["é"] and ["😀"].
  let body = @utf8.encode("key\né\n😀\n")
  let first_units = 5L
  let both_units = 11L
  let first_peak = local_csv_key_map_bytes(1L, first_units, None).unwrap()
  let second_peak = local_csv_key_map_bytes(2L, both_units, None).unwrap()
  let other_workspace = body.length().to_int64() + 4096L
  for short in [0L, 1L] {
    let ledger = @resources.create_ledger({
      planning_work: 0,
      attempts: 1,
      holdings: 0,
      transfer_bytes: body.length().to_int64(),
      retained_bytes: 0L,
      execution_bytes: other_workspace + second_peak - short,
    }).unwrap()
    let reservation = @resources.reserve_attempt(
      ledger,
      body.length().to_int64(),
      0L,
      other_workspace,
    ).unwrap()
    let pages : Array[String] = []
    let amounts : Array[Int64] = []
    let result = visit_local_csv_pages(
      body,
      ["key"],
      [false],
      ["key"],
      body.length(),
      body.length(),
      2,
      64,
      1,
      wire => {
        pages.push(wire)
        amounts.push(@resources.ledger_usage(ledger).reserved_execution_bytes)
        Ok(())
      },
      issue => "CSV: " + local_csv_page_issue_code(issue),
      measure_keys=bytes => {
        let needed = other_workspace + bytes
        let (_, reserved) = @resources.reservation_capacity_amounts(
          ledger, reservation,
        ).unwrap()
        if needed >= reserved {
          @resources.grow_execution_reservation_capacity(
            ledger, reservation, 0L, needed,
          ).map_err(_ => "capacity")
        } else {
          @resources.reduce_execution_reservation(ledger, reservation, needed).map_err(_ => {
              "return"
            },
          )
        }
      },
    )
    assert_eq(pages[0], "[{\"key\":\"é\"}]")
    assert_true(amounts[0] < other_workspace + first_peak)
    assert_true(amounts[0] > other_workspace)
    if short == 0L {
      assert_eq(result, Ok(2))
      assert_eq(pages[1], "[{\"key\":\"😀\"}]")
      assert_true(amounts[1] < other_workspace + second_peak)
      assert_true(amounts[1] > amounts[0])
    } else {
      assert_eq(result, Err("capacity"))
      assert_eq(pages.length(), 1)
      assert_eq(
        @resources.ledger_usage(ledger).reserved_execution_bytes,
        amounts[0],
      )
    }
    @resources.settle_reservation(ledger, reservation).unwrap()
    assert_eq(@resources.ledger_usage(ledger).reserved_execution_bytes, 0L)
  }
}
