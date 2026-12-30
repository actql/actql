///|
// Real checked Catalog/Query and the existing Row Source owner. Transport and
// reference issuance remain deterministic fixtures, not public authorization
// or an adopted installed Node physical profile.
fn listing_report_acquisition_fixture(
  listing_bytes~ : Int64 = 32768L,
  listing_maximum~ : Int64 = 3L,
  listing_duration_ms~ : Int64? = Some(10000L),
) -> @row_source_host.RowAcquisition raise {
  let (declaration, _, _, _, _, _, requirement) = original_keyed_run_fixture(
    selector_free=true,
    listing_bytes~,
    listing_maximum~,
    listing_duration_ms~,
  )
  let facts = @planning.query_requirement_source_evidence_facts(requirement).unwrap()
  let view = @row_source_host.row_declaration_view(
    declaration,
    facts.source_ref,
  ).unwrap()
  let source = @row_source_host.prepare_declared_row_source(
    requirement, "content-fixture", view,
  ).unwrap()
  @row_source_host.prepare_declared_row_acquisition(
    source,
    "fixture-listing-report-capacity",
    original_row_query_contract_fixture,
    original_row_evidence_contract_fixture,
    read_limits=None,
  ).unwrap()
}

///|
test "checked listing refuses missing capacity and either shortage before the original attempt or input" {
  let acquisition = listing_report_acquisition_fixture()
  assert_true(@row_source_host.row_acquisition_is_listing(acquisition))
  assert_eq(
    @row_source_host.row_acquisition_listing_report_bounds(acquisition).unwrap(),
    (3L, 9L),
  )
  let retained = @row_source_host.row_acquisition_retained_capacity(acquisition)
  let execution = @row_source_host.row_acquisition_execution_capacity(
    acquisition,
  )
  // Original configuration binding adds H1/R2/W2 = 48 tariff bytes.
  // Small independent accounting units exercise addition/reservation only.
  // They are intentionally NOT supplied through a production installation.
  let declaration = @execution.execution_capacity(7L, 9L).unwrap()
  for shortage in 0..<3 {
    let ledger = @resources.create_ledger({
      planning_work: 0,
      attempts: 1,
      holdings: 1,
      transfer_bytes: 0L,
      retained_bytes: retained +
      7L +
      48L -
      (if shortage == 1 { 1L } else { 0L }),
      execution_bytes: execution +
      9L +
      48L -
      (if shortage == 2 { 1L } else { 0L }),
    }).unwrap()
    let before = @resources.ledger_usage(ledger)
    let confirmations = Ref(0)
    let verify = (_ : @row_source_host.RowAttempt) => {
      confirmations.val += 1
      true
    }
    assert_true(
      @row_source_host.start_accounted_listing_row_acquisition(
        acquisition,
        None,
        "missing-listing-capacity",
        verify,
        ledger,
        0L,
        0L,
      )
      is Err(@row_source_host.Physical(@resources.InvalidLimits)),
    )
    assert_eq(@resources.ledger_usage(ledger), before)
    let started = @row_source_host.start_accounted_listing_row_acquisition(
      acquisition,
      Some(declaration),
      "selected-listing-capacity",
      verify,
      ledger,
      0L,
      0L,
    )
    if shortage == 0 {
      let run = started.unwrap()
      assert_eq(@resources.ledger_usage(ledger).attempts, 0)
      assert_eq(@resources.ledger_usage(ledger).reserved_attempts, 1)
      assert_eq(
        @resources.ledger_usage(ledger).reserved_retention_bytes,
        retained + 7L + 48L,
      )
      assert_eq(
        @resources.ledger_usage(ledger).reserved_execution_bytes,
        execution + 9L + 48L,
      )
      @row_source_host.close_accounted_row_run(run).unwrap()
      assert_eq(@resources.ledger_usage(ledger).reserved_retention_bytes, 0L)
      assert_eq(@resources.ledger_usage(ledger).reserved_execution_bytes, 0L)
    } else {
      assert_true(
        if shortage == 1 {
          started is Err(@row_source_host.Physical(@resources.RetentionLimit))
        } else {
          started is Err(@row_source_host.Physical(@resources.ExecutionLimit))
        },
      )
      assert_eq(@resources.ledger_usage(ledger), before)
    }
    assert_eq(confirmations.val, 0)
  }
}

///|
test "actual empty listing capture keeps encoding allowance until the same Row child cleanup" {
  let acquisition = listing_report_acquisition_fixture()
  let retained = @row_source_host.row_acquisition_retained_capacity(acquisition)
  let execution = @row_source_host.row_acquisition_execution_capacity(
    acquisition,
  )
  let body = @utf8.encode(
    "{\"items\":[],\"request_token\":null,\"next_token\":null}",
  )
  let ledger = @resources.create_ledger({
    planning_work: 0,
    attempts: 1,
    holdings: 1,
    transfer_bytes: body.length().to_int64(),
    retained_bytes: retained + 7L + 48L,
    execution_bytes: execution + 9L + 48L + 4096L,
  }).unwrap()
  let run = @row_source_host.start_accounted_listing_row_acquisition(
    acquisition,
    @execution.execution_capacity(7L, 9L),
    "empty-listing-postcapture",
    _ => true,
    ledger,
    body.length().to_int64(),
    4096L,
  ).unwrap()
  let references = Ref(0)
  let issuer = @admitted.bind_reference_issuer(
    (_, _) => {
      references.val += 1
      false
    },
    _ => false,
  )
  @row_source_host.begin_row_run(run, 4096, 3, 3, reference_issuer=Some(issuer)).unwrap()
  let foreign = listing_report_acquisition_fixture()
  assert_true(
    @row_source_host.borrow_row_run_responses(run, foreign)
    is Err(@row_source_host.ForeignDeclaration),
  )
  let original_borrow = @row_source_host.borrow_row_run_responses(
    run, acquisition,
  ).unwrap()
  @row_source_host.check_row_run_response_borrow_current(original_borrow).unwrap()
  @row_source_host.begin_row_run_listing_request(run, None, 0L).unwrap()
  @row_source_host.begin_row_run_listing_page(run, body, 0L).unwrap()
  let mut complete = false
  for _ in 0..<10000 {
    match @row_source_host.advance_row_run_listing_page(run, 1, 0L).unwrap() {
      @row_source_host.ListingPageContinue(_) => ()
      @row_source_host.ListingPageComplete(rows~, ..) => {
        assert_eq(rows, 0)
        complete = true
        break
      }
    }
  }
  assert_true(complete)
  @row_source_host.finish_row_run(run).unwrap()
  @row_source_host.begin_row_capture(run).unwrap()
  complete = false
  for _ in 0..<10000 {
    if @row_source_host.advance_row_capture(run, 1).unwrap().0 {
      complete = true
      break
    }
  }
  assert_true(complete)
  let capture = @row_source_host.capture_row_run(run).unwrap()
  assert_eq(
    @query.captured_source_row_count(
      @row_source_host.row_capture_source(capture).unwrap(),
    ),
    Some(0),
  )
  let postcapture = @resources.ledger_usage(ledger)
  // Original 22404096 + two independently authored canonical [] wires.
  assert_eq(postcapture.held_bytes, 22404100L)
  assert_eq(
    postcapture.reserved_retention_bytes,
    retained + 7L + 48L - 22404100L,
  )
  assert_eq(postcapture.reserved_execution_bytes, execution + 9L + 48L + 4096L)
  assert_eq(references.val, 0)
  // The next asynchronous evidence phase still owns its original allowance.
  assert_true(
    @resources.reserve_capacity(ledger, 0L, 1L)
    is Err(@resources.ExecutionLimit),
  )
  assert_eq(@resources.ledger_usage(ledger), postcapture)
  @row_source_host.close_accounted_row_run(run).unwrap()
  assert_true(@row_source_host.row_capture_source(capture) is Err(_))
  assert_true(
    @row_source_host.check_row_run_response_borrow_current(original_borrow)
    is Err(@row_source_host.InvalidState),
  )
  let retired = @resources.ledger_usage(ledger)
  assert_eq(retired.held_bytes, 0L)
  assert_eq(retired.reserved_retention_bytes, 0L)
  assert_eq(retired.reserved_execution_bytes, 0L)
  assert_eq(retired.attempts, 1)
}

///|
test "listing supplier cannot change an ordinary checked Source into a listing attempt" {
  let (prepared, _, _, _) = original_prefix_execution_fixture(source=true)
  let ordinary = original_row_acquisition_fixture(
    original_row_requirement(prepared),
  )
  assert_false(@row_source_host.row_acquisition_is_listing(ordinary))
  let ledger = @resources.create_ledger({
    planning_work: 0,
    attempts: 1,
    holdings: 1,
    transfer_bytes: 0L,
    retained_bytes: @row_source_host.row_acquisition_retained_capacity(ordinary) +
    7L,
    execution_bytes: @row_source_host.row_acquisition_execution_capacity(
      ordinary,
    ) +
    9L,
  }).unwrap()
  let before = @resources.ledger_usage(ledger)
  assert_true(
    @row_source_host.start_accounted_listing_row_acquisition(
      ordinary,
      @execution.execution_capacity(7L, 9L),
      "foreign-listing-supplier",
      _ => abort("foreign Source must not reach transport"),
      ledger,
      0L,
      0L,
    )
    is Err(@row_source_host.Source(@row_source_host.ForeignSource)),
  )
  assert_eq(@resources.ledger_usage(ledger), before)
}

///|
test "failed listing retires the one attempt and preserves both physical page charges" {
  let first = @utf8.encode(
    "{\"items\":[],\"request_token\":null,\"next_token\":\"next\"}",
  )
  let rejected = @utf8.encode(
    "{\"items\":[],\"request_token\":\"next\",\"next_token\":\"third\"}",
  )
  let received = first.length().to_int64() + rejected.length().to_int64()
  let acquisition = listing_report_acquisition_fixture(
    listing_bytes=received - 1L,
  )
  let ledger = @resources.create_ledger({
    planning_work: 0,
    attempts: 1,
    holdings: 1,
    transfer_bytes: received,
    retained_bytes: @row_source_host.row_acquisition_retained_capacity(
      acquisition,
    ) +
    7L +
    48L,
    execution_bytes: @row_source_host.row_acquisition_execution_capacity(
      acquisition,
    ) +
    9L +
    48L +
    4096L,
  }).unwrap()
  let run = @row_source_host.start_accounted_listing_row_acquisition(
    acquisition,
    @execution.execution_capacity(7L, 9L),
    "failed-listing-original",
    _ => true,
    ledger,
    received,
    4096L,
  ).unwrap()
  let issuer = @admitted.bind_reference_issuer((_, _) => false, _ => false)
  @row_source_host.begin_row_run(run, 4096, 3, 3, reference_issuer=Some(issuer)).unwrap()
  @row_source_host.begin_row_run_listing_request(run, None, 0L).unwrap()
  @row_source_host.begin_row_run_listing_page(run, first, 1L).unwrap()
  assert_true(
    @row_source_host.advance_row_run_listing_page(run, 1000, 1L)
    is Ok(@row_source_host.ListingPageComplete(rows=0, ..)),
  )
  @row_source_host.begin_row_run_listing_request(run, Some("next"), 2L).unwrap()
  assert_true(
    @row_source_host.begin_row_run_listing_page(run, rejected, 3L)
    is Err(@row_source_host.Source(@row_source_host.ListingLimit(ListingBytes))),
  )
  assert_true(
    @row_source_host.begin_row_run_listing_request(run, Some("third"), 4L)
    is Err(_),
  )
  @row_source_host.close_accounted_row_run(run).unwrap()
  let usage = @resources.ledger_usage(ledger)
  assert_eq(usage.attempts, 1)
  assert_eq(usage.transferred_bytes, received)
  assert_false(@resources.ledger_usage_has_pending_resources(usage))
}

///|
test "synchronous Project listing return drains all reports only after original transport ACK" {
  for count in [101, 257] {
    check_listing_transport_return(count)
  }
}

///|
fn check_listing_transport_return(count : Int32) -> Unit raise {
  let acquisition = listing_report_acquisition_fixture(
    listing_bytes=1000000L,
    listing_maximum=count.to_int64(),
  )
  let rows = Array::makei(count, index => {
    let name = "row-" + index.to_string() + ".jsonl"
    let reference : Json = {
      "$actql_ref": "resource",
      "authority_scope_cid": "sha256:" + "b".repeat(64),
      "boundary_cid": "sha256:" + "c".repeat(64),
      "identity_cid": "sha256:" + @sha.hex(@utf8.encode(name)),
      "provider_identity_cid": "sha256:" + "a".repeat(64),
      "provider_namespace": "file-fixture",
      "resource_kind": "file",
      "version": "actql-resource-ref/0.1",
    }
    (
      {
        "resource": reference,
        "name": name,
        "path": name,
        "version": "v1",
        "media_type": Json::null(),
        "size_bytes": 9,
        "modified_at": Json::null(),
      } : Json)
  })
  let body = @utf8.encode(
    (
      {
        "items": rows,
        "request_token": Json::null(),
        "next_token": Json::null(),
      } : Json).stringify(),
  )
  let extent = body.length().to_int64()
  let report = @row_source_host.row_listing_report_inventory(
    count.to_int64(),
    extent,
    extent,
  )
  let capacity = @row_source_host.row_acquisition_listing_capacity(
    acquisition, report,
  ).unwrap()
  let ledger = @resources.create_ledger({
    planning_work: 0,
    attempts: 1,
    holdings: 1,
    transfer_bytes: extent,
    retained_bytes: @execution.execution_capacity_retained_bytes(capacity),
    execution_bytes: @execution.execution_capacity_execution_bytes(capacity) +
    extent,
  }).unwrap()
  let run = @row_source_host.start_accounted_listing_row_acquisition(
    acquisition,
    report,
    "project-listing-return",
    _ => true,
    ledger,
    extent,
    extent,
  ).unwrap()
  let issuer = @admitted.bind_reference_issuer((_, _) => true, _ => true)
  @row_source_host.begin_row_run(
    run,
    body.length(),
    count,
    count,
    reference_issuer=Some(issuer),
  ).unwrap()
  let original = @row_source_host.borrow_row_run_responses(run, acquisition).unwrap()
  let stopped = Ref(false)
  @row_source_host.bind_row_run_response_borrow_cleanup(original, () => {
    stopped.val
  }).unwrap()
  @row_source_host.begin_row_run_listing_request(run, None, 0L).unwrap()
  @row_source_host.begin_row_run_listing_page(run, body, 0L).unwrap()
  let mut accepted = 0
  for _ in 0..<10000 {
    match @row_source_host.advance_row_run_listing_page(run, 64, 0L).unwrap() {
      @row_source_host.ListingPageContinue(_) => ()
      @row_source_host.ListingPageComplete(rows~, ..) => {
        accepted = rows
        break
      }
    }
  }
  assert_eq(accepted, count)
  @row_source_host.finish_row_run(run).unwrap()
  assert_true(
    @row_source_host.close_accounted_row_run(run)
    is Err(@row_source_host.Evidence(@row_source_host.UnverifiedTransport)),
  )
  let pending = @resources.ledger_usage(ledger)
  assert_true(pending.reserved_execution_bytes > 0L)
  assert_eq(pending.attempts, 1)
  stopped.val = true
  @row_source_host.close_accounted_row_run(run).unwrap()
  let settled = @resources.ledger_usage(ledger)
  assert_false(@resources.ledger_usage_has_pending_resources(settled))
  assert_eq(settled.attempts, 1)
  assert_eq(settled.transferred_bytes, extent)
}
