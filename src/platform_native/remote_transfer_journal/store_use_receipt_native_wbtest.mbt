///|
#cfg(target="native")
test "a completed Store download reopens with only the receipt for both original Site generations" {
  let library = @sqlite.load_library(
    @env.get_env_var("ACTQL_TEST_NATIVE_SQLITE_LIBRARY").unwrap(),
  ).unwrap()
  let root = @env.get_env_var("ACTQL_TEST_NATIVE_SQLITE_ROOT").unwrap()
  let path = root + "/store-use-receipt.sqlite3"
  let open = () => open_journal(library, path, 262144L, 1, 4096, 5L).unwrap()
  let transfer = (source, destination) => {
    @transfer.prepare_request(
      "coordinator",
      "original-transfer",
      @transfer.TransferStore,
      "source",
      source,
      "destination",
      destination,
      "material",
      journal_manifest(),
      5L,
      2000000000000L,
      journal_cid("4"),
      journal_cid("5"),
      journal_cid("6"),
    ).unwrap()
  }
  let request = transfer(1, 2)
  let use_id = "download-a"
  let original = @transfer.prepare_store_use(request, use_id).unwrap()
  let first = open()
  let (admission, record) = first.accept_store_use(request, use_id).unwrap()
  assert_eq(admission, NewTransfer)
  first
  .commit_store_use_transition(
    @transfer.prepare_store_use_start(record).unwrap(),
  )
  .unwrap()
  first
  .commit_store_use_transition(
    @transfer.prepare_store_use_progress(record, 1, 5L).unwrap(),
  )
  .unwrap()
  for prior in [transfer(0, 2), transfer(1, 1)] {
    let foreign = @transfer.prepare_destination_receipt(
      prior, "destination-material",
    ).unwrap()
    assert_true(
      @transfer.prepare_store_use_complete(record, foreign)
      is Err(@transfer.InvalidTransfer),
    )
    let stale = @transfer.prepare_store_use(prior, use_id).unwrap()
    assert_true(
      first.require_store_use(stale) is Err(Physical(@sqlite.NotFound)),
    )
    assert_eq(
      @transfer.store_use_record_projection(
        first.require_store_use(original).unwrap(),
      ),
      ["2", "1", "0", "1", "5", "0", ""],
    )
  }
  let receipt = @transfer.prepare_destination_receipt(
    request, "destination-material",
  ).unwrap()
  first
  .commit_store_use_transition(
    @transfer.prepare_store_use_complete(record, receipt).unwrap(),
  )
  .unwrap()
  first
  .commit_store_use_transition(
    @transfer.prepare_store_use_cleanup(record).unwrap(),
  )
  .unwrap()
  assert_true(first.close())

  let reopened = open()
  let (again, recovered) = reopened.accept_store_use(request, use_id).unwrap()
  assert_eq(again, ExistingTransfer)
  assert_eq(@transfer.store_use_record_projection(recovered), [
    "4",
    "2",
    "1",
    "1",
    "5",
    "1",
    @transfer.destination_receipt_cid(receipt),
  ])
  assert_true(
    @transfer.prepare_store_use_start(recovered)
    is Err(@transfer.InvalidTransfer),
  )
  assert_true(
    @transfer.prepare_store_use_cleanup(recovered)
    is Err(@transfer.InvalidTransfer),
  )
  assert_true(reopened.close())
}
