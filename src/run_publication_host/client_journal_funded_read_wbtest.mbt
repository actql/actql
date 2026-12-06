///|
priv struct JournalFundedReadFixture {
  events : Array[String]
  observed : Result[ClientJournalPhysicalHeader?, String]
  copied : Result[ClientJournalPhysicalRow, String]
  available : Int64
}

///|
let journal_funded_read_test_port : ClientJournalPhysicalPort[
  JournalFundedReadFixture,
  Unit,
  String,
] = {
  observe_read_stamp: _ => abort("unexpected read stamp"),
  read_row: (_, _) => abort("unexpected unbounded read"),
  observe_header: (store, _) => {
    store.events.push("header")
    store.observed
  },
  read_exact_body: (store, target, header) => {
    guard target is ReadAfter({ namespace_name: "original", key: "before", }) &&
      header
      is { key: "selected", revision: 9007199254740993L, body_bytes: 4L, } else {
      abort("changed original target or observed header")
    }
    store.events.push("body")
    store.copied
  },
  read_body_batch: None,
  match_exact_rows: None,
  insert: (_, _, _) => abort("unexpected insert"),
  compare_exchange: (_, _, _, _) => abort("unexpected CAS"),
  remove_exact: (_, _, _, _) => abort("unexpected remove"),
  capacity_usage: (_, _) => abort("unexpected capacity census"),
  read_capacity: (_, _) => abort("unexpected capacity read"),
  reserve_capacity: (_, _, _, _) => abort("unexpected reserve"),
  release_exact_capacity: (_, _, _) => abort("unexpected release"),
  grow_capacity: (_, _, _, _, _, _) => abort("unexpected grow"),
  transaction_step: (_, _) => abort("unexpected transaction step"),
  transaction_fenced: _ => abort("unexpected transaction state"),
  fence_transactions: _ => abort("unexpected fence"),
  find_run_definition_key: (_, _) => abort("unexpected definition search"),
  observe_evidence_usage: (_, _, _) => abort("unexpected evidence census"),
  read_schema: (_, _) => abort("unexpected schema read"),
  install_schema: (_, _, _) => abort("unexpected schema install"),
  clock: (_, _) => abort("unexpected clock"),
  random_bytes: (_, _) => abort("unexpected entropy"),
}

///|
fn fund_journal_read_test_header(
  store : JournalFundedReadFixture,
  _target : ClientJournalPhysicalReadTarget,
  header : ClientJournalPhysicalHeader,
  maximum : Int64,
) -> Result[Unit, String] {
  store.events.push("fund")
  if header.body_bytes > store.available || header.body_bytes > maximum {
    Err("one byte short")
  } else {
    Ok(())
  }
}

///|
test "funded Journal selection reaches exact row once in the original order" {
  let header : ClientJournalPhysicalHeader = {
    key: "selected",
    revision: 9007199254740993L,
    body_bytes: 4L,
  }
  let row : ClientJournalPhysicalRow = {
    key: header.key,
    revision: header.revision,
    body: b"body",
  }
  let store : JournalFundedReadFixture = {
    events: [],
    observed: Ok(Some(header)),
    copied: Ok(row),
    available: 4L,
  }
  let target = ReadAfter({ namespace_name: "original", key: "before", })
  let read = fn(source : JournalFundedReadFixture, maximum : Int64) {
    read_client_journal_funded_row(
      journal_funded_read_test_port, source, target, maximum, fund_journal_read_test_header,
    )
  }
  let result = read(store, 4L).unwrap().unwrap()
  assert_eq(result.key, row.key)
  assert_eq(result.revision, row.revision)
  assert_eq(result.body, row.body)
  assert_eq(store.events, ["header", "fund", "body"])
  store.events.clear()
  assert_true(read(store, 3L) is Err("one byte short"))
  assert_eq(store.events, ["header", "fund"])
  store.events.clear()
  assert_true(read({ ..store, observed: Ok(None), }, 4L) is Ok(None))
  assert_eq(store.events, ["header"])
  store.events.clear()
  assert_true(
    read({ ..store, observed: Err("snapshot refused"), }, 4L)
    is Err("snapshot refused"),
  )
  assert_eq(store.events, ["header"])
  store.events.clear()
  assert_true(
    read({ ..store, copied: Err("exact row changed"), }, 4L)
    is Err("exact row changed"),
  )
  assert_eq(store.events, ["header", "fund", "body"])
}
