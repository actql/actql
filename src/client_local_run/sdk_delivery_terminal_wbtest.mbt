///|
fn sdk_terminal_prepare(
  fixture : SDKReadFixture,
  encoding : LocalSDKPayloadEncoding,
  at : String,
  rows : Map[String, @host.ClientJournalPhysicalRow],
  cancelled~ : Bool = false,
) -> Result[LocalSDKDeliveryTerminal, LocalSDKDeliveryTerminalIssue[String]] {
  encoding.prepare_terminal_from_store(
    fixture.preflight,
    fixture.account,
    fixture.original,
    fixture.selection,
    "sha256:" + "a".repeat(64),
    fixture.owner,
    fixture.view,
    "answer",
    "jsonl",
    "sdk-read-original",
    at,
    16,
    (table, key) => Ok(rows.get(table + "|" + key)),
    () => Ok(()),
    cancelled~,
  )
}

///|
fn sdk_terminal_observe(
  fixture : SDKReadFixture,
  terminal : LocalSDKDeliveryTerminal,
  read : (String, String) -> Result[@host.ClientJournalPhysicalRow?, String],
  current : () -> Result[Unit, String],
) -> Result[Unit, LocalSDKDeliveryTerminalIssue[String]] {
  terminal.observe_from_store(
    fixture.preflight,
    fixture.account,
    fixture.original,
    fixture.selection,
    "sha256:" + "a".repeat(64),
    fixture.owner,
    fixture.view,
    "answer",
    "jsonl",
    "sdk-read-original",
    16,
    read,
    current,
  )
}

///|
fn sdk_terminal_saved_rows(
  rows : Map[String, @host.ClientJournalPhysicalRow],
  terminal : LocalSDKDeliveryTerminal,
) -> Unit {
  let contracts = [terminal.proposal.record]
  if terminal.proposal.receipt is Some(receipt) {
    contracts.push(receipt)
  }
  for contract in contracts {
    let cid = @publication.publication_contract_identity(contract)
    rows.set("publication_contract|" + cid, {
      key: cid,
      revision: 0L,
      body: @utf8.encode(@publication.publication_contract_json(contract)),
    })
  }
  rows.set("delivery_record_head|" + terminal.proposal.head_key, {
    key: terminal.proposal.head_key,
    revision: 1L,
    body: @utf8.encode(
      @publication.publication_contract_json(terminal.proposal.record),
    ),
  })
}

///|
test "SDK first delivery owns exactly one encoder and its terminal proposal" {
  let fixture = sdk_read_fixture()
  defer (fixture.cleanup)()
  let unconfirmed = sdk_payload_first_for_source(
    fixture,
    live_sdk_read_source(fixture.preflight, selection=fixture.selection),
  )
  assert_false(sdk_delivery_payload_progress(unconfirmed).begin_payload())
  let encoding = sdk_payload_encoding_fixture(fixture)
  let other = sdk_payload_encoding_fixture(fixture)
  let progress = sdk_delivery_payload_progress(encoding.first)
  assert_true(progress.begin_payload())
  assert_false(progress.begin_payload())
  assert_false(progress.retain_payload(other))
  assert_true(progress.retain_payload(encoding))
  assert_false(progress.retain_payload(encoding))

  encoding.feed(b"[{\"n\":1}]", true).unwrap() |> ignore
  encoding.confirm_chunk().unwrap() |> ignore
  let rows = sdk_payload_codec_rows(fixture)
  let terminal = sdk_terminal_prepare(
    fixture, encoding, "2026-10-13T00:00:06.000Z", rows,
  ).unwrap()
  assert_true(progress.payload_terminal() is None)
  assert_false(
    sdk_delivery_payload_progress(other.first).retain_payload_terminal(terminal),
  )
  assert_true(progress.retain_payload_terminal(terminal))
  assert_false(progress.retain_payload_terminal(terminal))
  assert_true(
    progress.payload_terminal() is Some(original) &&
    physical_equal(original, terminal),
  )
  progress.release_payload()
  assert_true(progress.payload_encoding() is None)
  assert_true(progress.payload_terminal() is None)
  assert_false(progress.begin_payload())
}

///|
test "SDK terminal validates the staged revisions of its exact proposal" {
  let fixture = sdk_read_fixture()
  defer (fixture.cleanup)()
  let encoding = sdk_payload_encoding_fixture(fixture)
  let rows = sdk_payload_codec_rows(fixture)
  encoding.feed(b"[{\"n\":1}]", true).unwrap() |> ignore
  encoding.confirm_chunk().unwrap() |> ignore
  let terminal = sdk_terminal_prepare(
    fixture, encoding, "2026-10-13T00:00:06.000Z", rows,
  ).unwrap()
  let mut current_count = 0
  let mut revoked = false
  let validate = (staged : Array[@host.ClientJournalPhysicalStagedMutation]) => {
    current_count = 0
    terminal.validate_applied_for_source(
      live_sdk_read_source(fixture.preflight, selection=fixture.selection),
      fixture.account,
      fixture.original,
      fixture.selection,
      "sha256:" + "a".repeat(64),
      fixture.owner,
      fixture.view,
      "answer",
      "jsonl",
      "sdk-read-original",
      16,
      staged,
      () => {
        current_count += 1
        if revoked && current_count == 2 {
          Err("revoked")
        } else {
          Ok(())
        }
      },
    )
  }
  let applied : Array[@host.ClientJournalPhysicalStagedMutation] = [
    AppliedMutation(0L),
    AppliedMutation(0L),
    AppliedMutation(1L),
  ]
  assert_true(validate(applied) is Ok(_))
  assert_eq(current_count, 2)
  revoked = true
  assert_true(validate(applied) is Err(Query("revoked")))
  revoked = false
  assert_true(
    validate([AppliedMutation(0L), AppliedMutation(1L)]) is Err(ChangedOriginal),
  )
  assert_true(
    validate([AppliedMutation(0L), AppliedMutation(1L), AppliedMutation(0L)])
    is Err(ChangedOriginal),
  )
  assert_true(
    validate([
      RetainedExactMutation(0L),
      AppliedMutation(0L),
      AppliedMutation(1L),
    ])
    is Err(ChangedOriginal),
  )
  assert_false(terminal.confirm_storage_write())
  current_count = 0
  assert_true(
    terminal.validate_storage_write(() => validate(applied), ChangedOriginal)
    is Err(ChangedOriginal),
  )
  assert_eq(current_count, 0)
  let mut confirmed_during_offer = false
  let mut reentered = Ok(0)
  let offered : Result[Int32, String] = terminal.offer_storage_write(
    () => {
      confirmed_during_offer = terminal.confirm_storage_write()
      reentered = terminal.offer_storage_write(() => Ok(8), "duplicate")
      Ok(7)
    },
    "duplicate",
  )
  assert_eq(offered, Ok(7))
  assert_false(confirmed_during_offer)
  assert_eq(reentered, Err("duplicate"))
  assert_false(terminal.confirm_storage_write())
  let mut confirmed_during_validation = false
  assert_true(
    terminal.validate_storage_write(
      () => {
        confirmed_during_validation = terminal.confirm_storage_write()
        validate(applied)
      },
      ChangedOriginal,
    )
    is Ok(_),
  )
  assert_false(confirmed_during_validation)
  assert_true(terminal.confirm_storage_write())
  assert_false(terminal.confirm_storage_write())
  current_count = 0
  assert_true(
    terminal.validate_storage_write(() => validate(applied), ChangedOriginal)
    is Err(ChangedOriginal),
  )
  assert_eq(current_count, 0)
  let other = sdk_delivery_terminal(
    terminal.first,
    terminal.proposal.receipt,
    terminal.proposal.record,
    terminal.disposition,
  )
  assert_eq(other.offer_storage_write(() => Ok(7), "duplicate"), Ok(7))
  assert_true(
    other.validate_storage_write(() => validate(applied), ChangedOriginal)
    is Err(ChangedOriginal),
  )
  assert_false(other.confirm_storage_write())
  current_count = 0
  assert_true(
    other.validate_storage_write(() => validate(applied), ChangedOriginal)
    is Err(ChangedOriginal),
  )
  assert_eq(current_count, 0)
}

///|
// Existing checked publication and actual framer/serializer/sink/issuance.
// Typed Store double only: no SQLite COMMIT, real Wasm, SDK sink or Run finish.
test "SDK terminal proposal requires explicit sink completion and is not saved success" {
  let fixture = sdk_read_fixture()
  defer (fixture.cleanup)()
  let encoding = sdk_payload_encoding_fixture(fixture)
  let rows = sdk_payload_codec_rows(fixture)
  assert_eq(encoding.feed(b"[{\"n\":1}]", true), Ok(b"{\"n\":1}\n"))
  assert_true(
    sdk_terminal_prepare(fixture, encoding, "2026-10-13T00:00:06.000Z", rows)
    is Err(Encoding(Sink(DeliverySinkSourceIncomplete))),
  )
  assert_eq(encoding.confirm_chunk(), Ok(8L))
  let terminal = sdk_terminal_prepare(
    fixture, encoding, "2026-10-13T00:00:06.000Z", rows,
  ).unwrap()
  guard @json.parse(
      @publication.publication_contract_json(terminal.proposal.record),
    )
    is Object(body) else {
    fail("Expected original terminal record")
  }
  assert_eq(body.get("confirmed_byte_count"), Some(@json.parse("8")))
  assert_eq(body.get("state"), Some(@json.to_json("succeeded")))
  assert_eq(body.get("sequence"), Some(@json.parse("1")))
  assert_eq(
    body.get("observed_at"),
    Some(@json.to_json("2026-10-13T00:00:06.000Z")),
  )
  assert_eq(
    body.get("delivered_sha256"),
    Some(@json.to_json(sdk_payload_expected_delivery_hash)),
  )
  let read : (String, String) -> Result[@host.ClientJournalPhysicalRow?, String] = (
    table,
    key,
  ) => Ok(rows.get(table + "|" + key))
  let record_key = @publication.publication_contract_identity(
    terminal.proposal.record,
  )
  let record_body = @utf8.encode(
    @publication.publication_contract_json(terminal.proposal.record),
  )
  let mutations = terminal
    .storage_mutations_from_store(read, () => Ok(()))
    .unwrap()
  let receipt = terminal.proposal.receipt.unwrap()
  let receipt_key = @publication.publication_contract_identity(receipt)
  let receipt_body = @utf8.encode(
    @publication.publication_contract_json(receipt),
  )
  assert_eq(
    mutations.map(row => {
      (
        row.target.namespace_name,
        row.target.key,
        row.expected_revision,
        row.body,
      )
    }),
    [
      ("publication_contract", receipt_key, None, receipt_body),
      ("publication_contract", record_key, None, record_body),
      (
        "delivery_record_head",
        terminal.proposal.head_key,
        Some(0L),
        record_body,
      ),
    ],
  )
  assert_true(
    sdk_terminal_observe(fixture, terminal, read, () => Ok(()))
    is Err(UnresolvedOriginal),
  )
  let cached = sdk_terminal_prepare(
    fixture, encoding, "2026-10-13T00:00:07.000Z", rows,
  ).unwrap()
  assert_eq(
    @publication.publication_contract_json(cached.proposal.record),
    @publication.publication_contract_json(terminal.proposal.record),
  )
}

///|
test "SDK terminal observes actual saved receipt after lost ACK without proposing replay" {
  let fixture = sdk_read_fixture()
  defer (fixture.cleanup)()
  let encoding = sdk_payload_encoding_fixture(fixture)
  let rows = sdk_payload_codec_rows(fixture)
  encoding.feed(b"[{\"n\":1}]", true).unwrap() |> ignore
  encoding.confirm_chunk().unwrap() |> ignore
  let terminal = sdk_terminal_prepare(
    fixture, encoding, "2026-10-13T00:00:06.000Z", rows,
  ).unwrap()
  sdk_terminal_saved_rows(rows, terminal)
  let terminal_key = "publication_contract|" +
    @publication.publication_contract_identity(terminal.proposal.record)
  let receipt_key = "publication_contract|" +
    @publication.publication_contract_identity(
      terminal.proposal.receipt.unwrap(),
    )
  let head_key = "delivery_record_head|" + terminal.proposal.head_key
  let reads : Array[String] = []
  let read : (String, String) -> Result[@host.ClientJournalPhysicalRow?, String] = (
    table,
    key,
  ) => {
    let point = table + "|" + key
    reads.push(point)
    Ok(rows.get(point))
  }
  assert_true(
    sdk_terminal_observe(fixture, terminal, read, () => Ok(())) is Ok(_),
  )
  for point in [head_key, receipt_key, terminal_key] {
    assert_eq(reads.filter(value => value == point).length(), 1)
  }
  reads.clear()
  let cold = sdk_delivery_observe(fixture, read, () => Ok(())).unwrap()
  assert_eq(cold.action, @publication.DeliveryConfirmSucceededRecord)
  for point in [head_key, receipt_key, terminal_key] {
    assert_eq(reads.filter(value => value == point).length(), 1)
  }
  let original_terminal = rows[terminal_key]
  let original_receipt = rows[receipt_key]
  let original_head = rows[head_key]
  let extents : Array[(String, Int32)] = []
  fn observe_bounded() -> Result[
    (@publication.PublicationContract, @publication.PublicationContract?),
    @host.ClientPublicationDeliveryRecordIssue[String],
  ] {
    @host.observe_client_publication_delivery_record(
      cold.attempt,
      original_head,
      65536,
      8192,
      64,
      (table, key, bound) => {
        let point = table + "|" + key
        extents.push((point, bound))
        Ok(rows.get(point))
      },
      require_streaming_original=true,
    )
  }
  assert_true(observe_bounded() is Ok((_, Some(_))))
  assert_eq(extents, [
    (receipt_key, 65536),
    (terminal_key, original_head.body.length()),
  ])
  rows.remove(receipt_key)
  assert_true(observe_bounded() is Err(MissingReceipt))
  rows.set(receipt_key, original_receipt)
  rows.remove(terminal_key)
  assert_true(observe_bounded() is Err(MissingRecord))
  assert_true(
    sdk_terminal_observe(fixture, terminal, read, () => Ok(()))
    is Err(Observation(MissingOriginal)),
  )
  assert_true(
    sdk_delivery_observe(fixture, read, () => Ok(())) is Err(MissingOriginal),
  )
  rows.set(terminal_key, { ..original_terminal, revision: 1L, })
  assert_true(
    sdk_terminal_observe(fixture, terminal, read, () => Ok(()))
    is Err(Observation(ChangedOriginal)),
  )
  rows.set(terminal_key, original_terminal)
  rows.set(receipt_key, { ..original_receipt, revision: 1L, })
  assert_true(
    sdk_terminal_observe(fixture, terminal, read, () => Ok(()))
    is Err(Observation(ChangedOriginal)),
  )
  rows.set(receipt_key, original_receipt)
  let uncanonical = @utf8.encode(
    @publication.publication_contract_json(terminal.proposal.record) + " ",
  )
  rows.set(head_key, { ..original_head, body: uncanonical, })
  rows.set(terminal_key, { ..original_terminal, body: uncanonical, })
  assert_true(
    sdk_delivery_observe(fixture, read, () => Ok(())) is Err(ChangedOriginal),
  )
  rows.set(head_key, original_head)
  rows.set(terminal_key, original_terminal)
  assert_true(
    terminal.storage_mutations_from_store(read, () => Ok(()))
    is Err(UnresolvedOriginal),
  )
  assert_true(
    sdk_terminal_prepare(fixture, encoding, "2026-10-13T00:00:07.000Z", rows)
    is Err(Current(ChangedOriginal)),
  )
}

///|
test "an exact streaming read keeps the Native immutable-row requirement" {
  let fixture = sdk_read_fixture()
  defer (fixture.cleanup)()
  let first = sdk_payload_codec_first(fixture)
  let streaming_key = @publication.publication_contract_identity(
    first.streaming,
  )
  let head : @host.ClientJournalPhysicalRow = {
    key: @publication.publication_contract_identity(first.attempt),
    revision: 0L,
    body: @utf8.encode(@publication.publication_contract_json(first.streaming)),
  }
  let points : Array[(String, String, Int32)] = []
  let read : (String, String, Int32) -> Result[
    @host.ClientJournalPhysicalRow?,
    String,
  ] = (table, key, extent) => {
    points.push((table, key, extent))
    Err("same original Read stopped")
  }
  assert_true(
    @host.observe_client_publication_delivery_record(
      first.attempt,
      head,
      65536,
      8192,
      64,
      read,
    )
    is Ok((_, None)),
  )
  assert_true(points.is_empty())
  assert_true(
    @host.observe_client_publication_delivery_record(
      first.attempt,
      head,
      65536,
      8192,
      64,
      read,
      require_streaming_original=true,
    )
    is Err(Read("same original Read stopped")),
  )
  assert_eq(points, [
    (
      @publication.PUBLICATION_STORE_CONTRACT_NAMESPACE,
      streaming_key,
      head.body.length(),
    ),
  ])
}

///|
test "saved delivery refuses a missing immutable streaming record under the original head" {
  let fixture = sdk_read_fixture()
  defer (fixture.cleanup)()
  let first = sdk_payload_codec_first(fixture)
  let rows = sdk_delivery_saved_rows(fixture)
  let attempt_cid = @publication.publication_contract_identity(first.attempt)
  let record_cid = @publication.publication_contract_identity(first.streaming)
  let head_key = "delivery_record_head|" + attempt_cid
  let record_key = "publication_contract|" + record_cid
  let head = rows[head_key]
  let record = rows[record_key]
  assert_eq(head.revision, 0L)
  assert_eq(record.revision, 0L)
  assert_eq(head.body, record.body)
  let points : Array[(String, String, Int32)] = []
  fn observe() -> Result[
    (@publication.PublicationContract, @publication.PublicationContract?),
    @host.ClientPublicationDeliveryRecordIssue[String],
  ] {
    @host.observe_client_publication_delivery_record(
      first.attempt,
      head,
      65536,
      8192,
      64,
      (namespace_name, key, maximum) => {
        points.push((namespace_name, key, maximum))
        Ok(rows.get(namespace_name + "|" + key))
      },
      require_streaming_original=true,
    )
  }
  let (streaming, receipt) = observe().unwrap()
  assert_eq(@publication.publication_contract_identity(streaming), record_cid)
  assert_true(receipt is None)
  rows.remove(record_key)
  points.clear()
  assert_true(observe() is Err(MissingRecord))
  assert_eq(points, [
    (
      @publication.PUBLICATION_STORE_CONTRACT_NAMESPACE,
      record_cid,
      head.body.length(),
    ),
  ])
}

///|
test "SDK terminal refuses absent head partial contracts and query or current failure" {
  let fixture = sdk_read_fixture()
  defer (fixture.cleanup)()
  let encoding = sdk_payload_encoding_fixture(fixture)
  let rows = sdk_payload_codec_rows(fixture)
  encoding.feed(b"[{\"n\":1}]", true).unwrap() |> ignore
  encoding.confirm_chunk().unwrap() |> ignore
  let terminal = sdk_terminal_prepare(
    fixture, encoding, "2026-10-13T00:00:06.000Z", rows,
  ).unwrap()
  assert_true(
    terminal.storage_mutations_from_store((_, _) => Err("query-failed"), () => {
      Ok(())
    })
    is Err(Query("query-failed")),
  )
  let absent : (String, String) -> Result[
    @host.ClientJournalPhysicalRow?,
    String,
  ] = (_, _) => Ok(None)
  assert_true(
    terminal.storage_mutations_from_store(absent, () => Ok(()))
    is Err(MissingOriginal),
  )
  let read : (String, String) -> Result[@host.ClientJournalPhysicalRow?, String] = (
    table,
    key,
  ) => Ok(rows.get(table + "|" + key))
  assert_true(
    terminal.storage_mutations_from_store(read, () => Err("revoked"))
    is Err(Query("revoked")),
  )
  sdk_terminal_saved_rows(rows, terminal)
  assert_true(
    sdk_terminal_observe(fixture, terminal, (_, _) => Err("lookup-failed"), () => {
      Ok(())
    })
    is Err(Observation(Observation("lookup-failed"))),
  )
  rows.remove(
    "publication_contract|" +
    @publication.publication_contract_identity(
      terminal.proposal.receipt.unwrap(),
    ),
  )
  |> ignore
  assert_true(
    sdk_terminal_observe(fixture, terminal, read, () => Ok(()))
    is Err(Observation(MissingOriginal)),
  )
}

///|
test "SDK terminal rejects changed successor generation and retains original expiry" {
  let fixture = sdk_read_fixture()
  defer (fixture.cleanup)()
  let encoding = sdk_payload_encoding_fixture(fixture)
  let rows = sdk_payload_codec_rows(fixture)
  encoding.feed(b"[{\"n\":1}]", true).unwrap() |> ignore
  encoding.confirm_chunk().unwrap() |> ignore
  assert_true(
    sdk_terminal_prepare(fixture, encoding, "2026-10-15T00:00:00.000Z", rows)
    is Err(Current(Store(Preparation(Expired)))),
  )
  let terminal = sdk_terminal_prepare(
    fixture, encoding, "2026-10-13T00:00:06.000Z", rows,
  ).unwrap()
  sdk_terminal_saved_rows(rows, terminal)
  rows.set("delivery_record_head|" + terminal.proposal.head_key, {
    key: terminal.proposal.head_key,
    revision: 2L,
    body: @utf8.encode(
      @publication.publication_contract_json(terminal.proposal.record),
    ),
  })
  assert_true(
    sdk_terminal_observe(
      fixture,
      terminal,
      (table, key) => Ok(rows.get(table + "|" + key)),
      () => Ok(()),
    )
    is Err(Observation(ChangedOriginal)),
  )
  assert_true(
    sdk_delivery_observe(
      fixture,
      (table, key) => Ok(rows.get(table + "|" + key)),
      () => Ok(()),
    )
    is Err(ChangedOriginal),
  )
}

///|
test "SDK cancelled terminal preserves only confirmed prefix and same original head" {
  let fixture = sdk_read_fixture()
  defer (fixture.cleanup)()
  let encoding = sdk_payload_encoding_fixture(fixture)
  let rows = sdk_payload_codec_rows(fixture)
  encoding.sink.offer(b"{\"n\":1}\n", false).unwrap()
  assert_eq(encoding.confirm_chunk(), Ok(8L))
  encoding.sink.offer(b"{\"n\":2}\n", true).unwrap()
  let at = "2026-10-13T00:00:06.000Z"
  let terminal = sdk_terminal_prepare(
    fixture,
    encoding,
    at,
    rows,
    cancelled=true,
  ).unwrap()
  assert_true(terminal.proposal.receipt is None)
  assert_true(encoding.confirm_chunk() is Err(Sink(DeliverySinkClosed)))
  assert_true(
    sdk_terminal_prepare(fixture, encoding, at, rows) is Err(ChangedOriginal),
  )
  let cached = sdk_terminal_prepare(
    fixture,
    encoding,
    "2026-10-13T00:00:07.000Z",
    rows,
    cancelled=true,
  ).unwrap()
  assert_true(physical_equal(terminal, cached))
  guard @json.parse(
      @publication.publication_contract_json(terminal.proposal.record),
    )
    is Object(body) else {
    fail("Expected original cancelled record")
  }
  assert_eq(body.get("state"), Some(@json.to_json("cancelled")))
  assert_eq(body.get("sequence"), Some(@json.parse("1")))
  assert_eq(body.get("confirmed_byte_count"), Some(@json.parse("8")))
  assert_eq(body.get("possible_unconfirmed_max_bytes"), Some(@json.parse("8")))
  assert_eq(body.get("exposure"), Some(@json.to_json("unknown_additional")))
  assert_true(body.get("result_delivery_receipt_cid") is None)
  let read : (String, String) -> Result[@host.ClientJournalPhysicalRow?, String] = (
    table,
    key,
  ) => Ok(rows.get(table + "|" + key))
  let record_key = @publication.publication_contract_identity(
    terminal.proposal.record,
  )
  let record_body = @utf8.encode(
    @publication.publication_contract_json(terminal.proposal.record),
  )
  let mutations = terminal
    .storage_mutations_from_store(read, () => Ok(()))
    .unwrap()
  assert_eq(
    mutations.map(row => {
      (
        row.target.namespace_name,
        row.target.key,
        row.expected_revision,
        row.body,
      )
    }),
    [
      ("publication_contract", record_key, None, record_body),
      (
        "delivery_record_head",
        terminal.proposal.head_key,
        Some(0L),
        record_body,
      ),
    ],
  )
  assert_true(
    sdk_terminal_observe(fixture, terminal, read, () => Ok(()))
    is Err(UnresolvedOriginal),
  )
  let refused : Result[Unit, String] = terminal.offer_storage_write(
    () => Err("original return lost"),
    "duplicate",
  )
  assert_eq(refused, Err("original return lost"))
  assert_eq(
    cached.offer_storage_write(() => Ok(()), "duplicate"),
    Err("duplicate"),
  )
  assert_false(terminal.confirm_storage_write())
  sdk_terminal_saved_rows(rows, terminal)
  assert_true(
    sdk_terminal_observe(fixture, terminal, read, () => Ok(())) is Ok(_),
  )
  assert_true(
    terminal.storage_mutations_from_store(read, () => Ok(()))
    is Err(UnresolvedOriginal),
  )
}

///|
test "shared failed delivery uses exactly its original terminal record and head CAS" {
  let fixture = sdk_read_fixture()
  defer (fixture.cleanup)()
  let first = sdk_payload_first_for_source(
    fixture,
    live_sdk_read_source(fixture.preflight, selection=fixture.selection),
  )
  let state = @publication.delivery_failure_terminal_state(
    @publication.prepare_delivery_failure_terminal(false),
  )
  let terminal = @publication.issue_delivery_record(
    first.attempt,
    Some(first.streaming),
    state,
    0,
    "exact",
    None,
    None,
    None,
    None,
    "2026-10-13T00:00:06.000Z",
    [],
    65536,
    8192,
    64,
  ).unwrap()
  let record_key = @publication.publication_contract_identity(terminal)
  let head_key = @publication.publication_contract_identity(first.attempt)
  let body = @utf8.encode(@publication.publication_contract_json(terminal))
  let proposal = @publication.publication_store_terminal_proposal(
    first.attempt,
    first.streaming,
    terminal,
    None,
  )
  assert_true(proposal.matches(terminal, None))
  assert_false(proposal.matches(first.streaming, None))
  assert_false(proposal.matches(terminal, Some(terminal)))
  assert_eq(
    proposal.streaming_head(),
    (
      head_key,
      0L,
      @utf8.encode(@publication.publication_contract_json(first.streaming)),
    ),
  )
  assert_eq(proposal.mutations(), [
    ("publication_contract", record_key, None, body),
    ("delivery_record_head", head_key, Some(0L), body),
  ])
}
