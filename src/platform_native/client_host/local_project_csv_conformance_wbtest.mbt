///|
#cfg(target="js")
async test "installed project CSV answers the common acquisition cases" {
  check_project_csv_acquisition(b"id,score\n3,4\n2,-2\n1,4\n", None)
}

///|
#cfg(target="js")
async test "CSV Query filters all rows beyond the former 100 and 256 row boundaries" {
  let records = Array::makei(301, i => i.to_string() + "," + i.to_string())
  check_project_csv_acquisition(
    @utf8.encode("id,score\n" + records.join("\n") + "\n"),
    Some(records.length()),
  )
}

///|
#cfg(target="js")
async test "CSV Query retains every selected value across a wide filtered scan" {
  let extra = Array::makei(16, i => "c" + i.to_string())
  let header = "id,grp,tag,amount," + extra.join(",")
  let padding = Array::makei(16, i => (98 + i).to_string()).join(",")
  for count in [1000, 2155, 2156, 100000] {
    let records = Array::makei(count, i => {
      let id = i + 1
      "\{id},\{id % 128},tag,\{id * 8}," + padding
    })
    check_project_csv_acquisition(
      @utf8.encode(header + "\n" + records.join("\n") + "\n"),
      Some(count),
      wide=Some(extra),
    )
  }
}

///|
#cfg(target="js")
async fn check_project_csv_acquisition(
  body : Bytes,
  count : Int32?,
  wide~ : Array[String]? = None,
) -> Unit {
  let (path, opening, custody) = product_staging_test_roots(
    name="csv-conformance",
  )
  let root = local_adoption_open_private_root(
    path,
    custody,
    root_opening=opening,
  ).unwrap()
  root.create_directory("data").unwrap() |> ignore
  let data = root.open_child("data").unwrap()
  local_adoption_write(data, "records.csv", body).unwrap() |> ignore
  data.close().unwrap()
  let connections = if wide is Some(names) {
    let fields = names.map(name => "\"" + name + "\":\"int64\"").join(",")
    (
      $|{"version":"actql-connectors/0.1","connections":{"local":{"connector":"local","root":"./data","tables":{"records":{"path":"records.csv","columns":{"id":"int64","grp":"int64","tag":"string","amount":"int64",\{fields}},"key":["id"]}}}}}
    )
  } else {
    (
      #|{"version":"actql-connectors/0.1","connections":{"local":{"connector":"local","root":"./data","tables":{"records":{"path":"records.csv","columns":{"id":"int64","score":"int64"},"key":["id"]}}}}}
    )
  }
  let catalog = @host.admit_client_project_connections(connections)
    .unwrap()
    .local_files(0, project_file_listing_limits.max_path_bytes, 32)
    .unwrap()
    .prepare_catalog_specification(path + "/data", project_file_listing_limits)
    .unwrap()
    .issue()
    .unwrap()
  let view = catalog.declaration.views
    .iter()
    .find_first(v => v.resource == "records")
    .unwrap()
  let (journal, close, base) = open_conformance_journal(
    path, opening, root, "local", "records",
  )
  defer close()
  let (site, check) = journal
    .with_original_read(host => {
      let account = journal.configuration_in_original_read().unwrap()
      let check = @host.prepare_funded_client_project_local_file_check(
        base,
        [catalog],
        account,
        "operator",
        units => journal.fund_project_read_construction(units, true),
        _ => (),
      ).unwrap()
      (
        native_project_csv_sources(
          journal,
          {
            check,
            catalogs: [{ catalog, content_version: false, }],
            account,
            standard_account: None,
          },
          "operator",
          host.session.root_primitives,
        ),
        check,
      )
    })
    .unwrap()
  if count is Some(size) {
    if wide is Some(_) {
      assert_true(
        check_wide_query(
          journal,
          site,
          check.environment,
          check.prepared,
          "local.records",
          size,
        )
        is (SiteReadFailure(FileReadLimit(TransferLimit)), _),
      )
      return
    }
    for index, start in [0, 256] {
      let rows = installed_acquisition_rows(
        journal,
        site,
        check.environment,
        check.prepared,
        "SELECT score FROM local.records WHERE score >= " + start.to_string(),
        index,
      ).unwrap()
      let expected = Array::makei(size - start, i => {
        "{\"score\":\"" + (start + i).to_string() + "\"}"
      })
      rows.sort()
      expected.sort()
      assert_eq(rows, expected)
    }
    let sql = "SELECT score FROM local.records WHERE score >= 0"
    let short = installed_acquisition_rows(
      journal,
      site,
      check.environment,
      check.prepared,
      sql,
      2,
      transfer=Some(body.length().to_int64() - 1L),
    )
    assert_true(
      short is Err((SiteReadFailure(FileReadLimit(TransferLimit)), _)),
    )
    // Keep the request and selected input intact, reserving the remaining
    // retention on its own ledger until the physical read returns.
    let constrained = {
      ..site,
      read: async fn(input) noraise {
        let ledger = input.ledger
        let usage = @resources.ledger_usage(ledger)
        let free = @resources.ledger_limits(ledger).retained_bytes -
          usage.held_bytes -
          usage.reserved_retention_bytes
        let held = @resources.reserve_capacity(ledger, free, 0L).unwrap()
        defer @resources.settle_capacity(ledger, held).unwrap()
        (site.read)(input)
      },
    }
    let limited = installed_acquisition_rows(
      journal,
      constrained,
      check.environment,
      check.prepared,
      sql,
      3,
    )
    assert_true(
      limited is Err((SiteReadFailure(FileReadLimit(RetentionLimit)), _)),
    )
    return
  }
  check_installed_acquisition(
    journal,
    site,
    view.source_ref,
    check.environment,
    check.prepared,
    "local.records",
    nullable=false,
  )
}

///|
#cfg(target="js")
test "an admitted CSV row ceiling reaches the same Site refusal as the saved Run" {
  let failure = project_csv_response_failure(@rows.Csv(LocalCsvRowsLimit))
  guard site_read_work_issue(Some(failure)) is SiteReadFailure(original) else {
    fail("missing CSV row refusal")
  }
  assert_eq(original.diagnostic(), failure.diagnostic())
  assert_eq(original.diagnostic().0, "ACTQL_E_SOURCE_ROW_LIMIT")
}

///|
#cfg(target="js")
test "Project CSV preserves file, field and page byte limits on the original Site refusal" {
  let row = @utf8.encode("id,name\n1," + "a".repeat(PROJECT_CSV_PAGE_BYTES))
  guard @rows.encode_local_csv_page(
      row,
      ["id", "name"],
      [true, false],
      ["id"],
      row.length(),
      row.length(),
      1,
      PROJECT_CSV_PAGE_BYTES,
    )
    is Err(LocalFilesPageBytesLimit) else {
    fail("expected the original CSV page limit")
  }
  let issues : Array[@rows.LocalCsvPageIssue] = [
    LocalCsvBytesLimit,
    LocalCsvFieldLimit,
    LocalFilesPageBytesLimit,
  ]
  for issue in issues {
    let failure = project_csv_response_failure(@rows.Csv(issue))
    guard site_read_work_issue(Some(failure)) is SiteReadFailure(original) else {
      fail("missing CSV capacity refusal")
    }
    assert_eq(original.diagnostic(), failure.diagnostic())
    assert_eq(original.diagnostic().0, "ACTQL_E_EXECUTION_LIMIT")
    assert_true(
      original.diagnostic().1.contains(@rows.local_csv_page_issue_code(issue)),
    )
  }
}
