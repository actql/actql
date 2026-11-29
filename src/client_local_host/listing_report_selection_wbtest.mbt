///|
// Checked Catalog/Query and actual existing Row capture state. Physical read,
// reference issuance and declaration sizes remain deterministic fixtures; this
// is not installed Source authorization or a normal report-capacity supplier.
priv struct ListingReportSelectionFixture {
  prepared : @publication_host.PreparedClientProgram
  acquisition : @row_source_host.RowAcquisition
  requirement : @planning.QueryRequirement
  run : @row_source_host.RowRun
  capture : @row_source_host.RowSourceCapture
  ledger : @resources.Ledger
}

///|
fn listing_report_fixture_body(row_count : Int) -> (Array[String], Bytes) {
  let resources = Array::makei(row_count, index => {
    let digits = index.to_string()
    original_keyed_child_resource(0).replace(
      old="d".repeat(64),
      new="0".repeat(64 - digits.length()) + digits,
    )
  })
  let items = resources.mapi((index, resource) => {
    let key = "original-" + index.to_string()
    "{\"media_type\":null,\"modified_at\":null,\"name\":\"" +
    key +
    "\",\"path\":\"" +
    key +
    "\",\"resource\":" +
    resource +
    ",\"size_bytes\":8,\"version\":\"v1\"}"
  })
  let body = @utf8.encode(
    "{\"items\":[" +
    items.join(",") +
    "],\"request_token\":null,\"next_token\":null}",
  )
  (resources, body)
}

///|
fn listing_report_selection_fixture(
  accounted : Bool,
  reports_selected : Bool,
  row_count? : Int = 0,
  execution_slack? : Int64 = 0L,
) -> ListingReportSelectionFixture raise {
  let (declaration, prepared, _, _, _, _, requirement) = original_keyed_run_fixture(
    selector_free=true,
    listing_maximum=Int64::max(3L, row_count.to_int64()),
    listing_bytes=if row_count == 0 { 32768L } else { 65536L },
  )
  let facts = @planning.query_requirement_source_evidence_facts(requirement).unwrap()
  let view = @row_source_host.row_declaration_view(
    declaration,
    facts.source_ref,
  ).unwrap()
  let source = @row_source_host.prepare_declared_row_source(
    requirement, "content-fixture", view,
  ).unwrap()
  let acquisition = @row_source_host.prepare_declared_row_acquisition(
    source, "fixture-explicit-listing-selection", original_row_query_contract_fixture,
    original_row_evidence_contract_fixture,
  ).unwrap()
  let (resources, body) = listing_report_fixture_body(row_count)
  let page_limit = if row_count == 0 { 4096 } else { 65536 }
  let row_limit = Int::max(3, row_count)
  let provider = if row_count == 0 {
    @execution.execution_capacity(7L, 9L).unwrap()
  } else {
    @row_source_host.row_listing_canonical_report_capacity(row_count).unwrap()
  }
  let extra_r = if reports_selected {
    @execution.execution_capacity_retained_bytes(provider) + 48L
  } else {
    0L
  }
  let extra_e = if reports_selected {
    @execution.execution_capacity_execution_bytes(provider) + 48L
  } else {
    0L
  }
  let retained = @row_source_host.row_acquisition_retained_capacity(acquisition)
  let execution = @row_source_host.row_acquisition_execution_capacity(
    acquisition,
  )
  let ledger = @resources.create_ledger({
    planning_work: 0,
    attempts: 1,
    holdings: 1,
    transfer_bytes: body.length().to_int64(),
    retained_bytes: retained +
    extra_r +
    (if row_count == 0 { 0L } else { 12000000L }),
    execution_bytes: execution +
    page_limit.to_int64() +
    extra_e +
    execution_slack,
  }).unwrap()
  let run = if reports_selected {
    assert_true(accounted)
    @row_source_host.start_accounted_listing_row_acquisition(
      acquisition,
      Some(provider),
      "explicit-report-profile",
      _ => true,
      ledger,
      body.length().to_int64(),
      page_limit.to_int64(),
    ).unwrap()
  } else if accounted {
    @row_source_host.start_accounted_row_acquisition(
      acquisition,
      "ordinary-resolved-listing",
      _ => true,
      ledger,
      body.length().to_int64(),
      page_limit.to_int64(),
    ).unwrap()
  } else {
    @row_source_host.start_row_acquisition(
      acquisition,
      "ordinary-unaccounted-listing",
      _ => true,
    ).unwrap()
  }
  let issuer = @admitted.bind_reference_issuer(
    (_, wire) => {
      if row_count == 0 {
        abort("empty listing must not issue references")
      }
      resources.contains(wire)
    },
    wire => {
      if row_count == 0 {
        abort("empty listing must not observe references")
      }
      resources.contains(wire)
    },
  )
  @row_source_host.begin_row_run(
    run,
    page_limit,
    row_limit,
    row_limit,
    reference_issuer=Some(issuer),
  ).unwrap()
  let capture = finish_listing_report_fixture(run, body, row_count)
  { prepared, acquisition, requirement, run, capture, ledger, }
}

///|
fn finish_listing_report_fixture(
  run : @row_source_host.RowRun,
  body : Bytes,
  row_count : Int,
) -> @row_source_host.RowSourceCapture raise {
  @row_source_host.begin_row_run_listing_request(run, None, 0L).unwrap()
  @row_source_host.begin_row_run_listing_page(run, body, 0L).unwrap()
  let mut complete = false
  for _ in 0..<10000 {
    match @row_source_host.advance_row_run_listing_page(run, 64, 0L).unwrap() {
      @row_source_host.ListingPageContinue(_) => ()
      @row_source_host.ListingPageComplete(rows~, ..) => {
        assert_eq(rows, row_count)
        complete = true
        break
      }
    }
  }
  assert_true(complete)
  @row_source_host.finish_row_run(run).unwrap()
  @row_source_host.begin_row_capture(run).unwrap()
  complete = false
  let quantum = if row_count == 0 { 1 } else { 64 }
  for _ in 0..<10000 {
    if @row_source_host.advance_row_capture(run, quantum).unwrap().0 {
      complete = true
      break
    }
  }
  assert_true(complete)
  @row_source_host.capture_row_run(run).unwrap()
}

///|
test "large listing funds the authenticated companion set on its original completed Row" {
  let row_count = 101
  let foreign = listing_report_selection_fixture(true, false)
  let foreign_source = @row_source_host.row_capture_source(foreign.capture).unwrap()
  defer @row_source_host.close_accounted_row_run(foreign.run).unwrap()
  let mut peak = 12000000L
  for control in 0..<4 {
    let fixture = listing_report_selection_fixture(
      true,
      true,
      row_count~,
      execution_slack=peak - (if control == 2 { 1L } else { 0L }),
    )
    let before = @resources.ledger_usage(fixture.ledger)
    let source = @row_source_host.row_capture_source(fixture.capture).unwrap()
    let offered = []
    let mut receives = 0
    let mut received_peak = 0L
    let mut borrower : @row_source_host.RowListingEvidenceLoan? = None
    let result = listing_selection_evidence(fixture, true, max_rows=row_count, receive_listing_pages=loan => {
      let (parent, count) = @row_source_host.row_listing_evidence_loan_original(
        loan, source,
      ).unwrap()
      if @row_source_host.row_listing_evidence_loan_original(
          loan, foreign_source,
        )
        is Some(_) {
        abort("foreign Row borrowed the listing packet")
      }
      let page_at = index => {
        @row_source_host.row_listing_evidence_loan_page(loan, index)
      }
      receives += 1
      received_peak = @resources.ledger_usage(fixture.ledger).reserved_execution_bytes -
        before.reserved_execution_bytes
      borrower = Some(loan)
      let wire = @publication.run_evidence_value_json(parent)
      if !wire.contains("\"row_count\":101") ||
        count != 3 ||
        page_at(-1) is Some(_) ||
        page_at(count) is Some(_) {
        abort("incomplete original report packet")
      }
      for ordinal in 0..<count {
        let page = page_at(ordinal).unwrap()
        let first = (ordinal * 41).to_string()
        if !@publication.run_evidence_value_json(page).contains(
            "\"first_row_ordinal\":" + first + ",",
          ) ||
          !wire.contains(@publication.run_evidence_value_identity(page)) {
          abort("incorrect original report occurrence or parent identity")
        }
        offered.push(@publication.run_evidence_value_identity(page))
      }
      if control == 3 {
        if !(@row_source_host.close_accounted_row_run(fixture.run)
          is Err(@row_source_host.InvalidState)) ||
          page_at(0) is Some(_) {
          abort("a reentrant close released or lent the active packet")
        }
      }
      Ok(())
    })
    let after = @resources.ledger_usage(fixture.ledger)
    if control < 2 {
      assert_true(result is Ok(_))
      assert_eq(receives, 1)
      assert_eq(offered.length(), 3)
      assert_true(
        @row_source_host.row_listing_evidence_loan_page(borrower.unwrap(), 0)
        is None,
      )
      assert_true(
        after.reserved_retention_bytes > before.reserved_retention_bytes,
      )
      let retained = after.reserved_retention_bytes -
        before.reserved_retention_bytes
      assert_eq(
        after.reserved_execution_bytes - before.reserved_execution_bytes,
        retained,
      )
      assert_true(received_peak > retained)
      if control == 0 {
        peak = received_peak
      } else {
        assert_eq(received_peak, peak)
      }
    } else if control == 2 {
      assert_true(
        result is Err(@row_source_host.Physical(@resources.ExecutionLimit)),
      )
      assert_eq(receives, 0)
      assert_true(borrower is None)
    } else {
      assert_true(
        result
        is Err(
          @row_source_host.SourceEvidence(
            @row_source_host.ObservationUnavailable
          )
        ),
      )
      assert_eq(receives, 1)
      assert_eq(offered.length(), 3)
      assert_true(
        @row_source_host.row_listing_evidence_loan_page(borrower.unwrap(), 0)
        is None,
      )
      assert_eq(
        after.reserved_execution_bytes - before.reserved_execution_bytes,
        peak,
      )
    }
    assert_eq(after.attempts, before.attempts)
    assert_eq(after.transferred_bytes, before.transferred_bytes)
    @row_source_host.close_accounted_row_run(fixture.run).unwrap()
    let retired = @resources.ledger_usage(fixture.ledger)
    assert_eq(retired.reserved_retention_bytes, 0L)
    assert_eq(retired.reserved_execution_bytes, 0L)
  }
}

///|
fn listing_selection_evidence(
  fixture : ListingReportSelectionFixture,
  reports_required : Bool,
  max_rows? : Int = 3,
  receive_listing_pages? : (@row_source_host.RowListingEvidenceLoan) -> Result[
    Unit,
    @row_source_host.RowHostIssue,
  ],
) -> Result[@publication.RunEvidenceValue, @row_source_host.RowHostIssue] {
  let source = @row_source_host.row_capture_source(fixture.capture).unwrap()
  let limits = original_keyed_content_workspace().export_limits
  let payload = if max_rows == 3 {
    limits.payload_wire
  } else {
    {
      ..limits.payload_wire,
      max_bytes: 200000,
      max_nodes: 30000,
      max_order_work: 100000,
    }
  }
  let logical_limits = if max_rows == 3 {
    limits.logical_wire
  } else {
    {
      ..limits.logical_wire,
      max_bytes: 200000,
      max_nodes: 30000,
      max_order_work: 100000,
    }
  }
  let identity = @query.identify_captured_source_relation(
    source,
    max_rows,
    limits.values,
    payload,
    logical_limits,
    limits.schema,
    limits.max_batch_bytes,
  ).unwrap()
  let logical = @publication_host.issue_captured_source_input_logical(
    @publication_host.prepared_client_graph(fixture.prepared),
    source,
    identity,
    fixture.requirement,
  ).unwrap()
  let facts = @planning.query_requirement_source_evidence_facts(
    fixture.requirement,
  ).unwrap()
  let policy = @planning.query_source_evidence_fact_values(facts)[3]
  let authority = "sha256:" + "2".repeat(64)
  if reports_required {
    @row_source_host.issue_row_listing_source_evidence(
      fixture.acquisition,
      fixture.capture,
      identity,
      logical,
      authority,
      policy,
      "2026-10-14T00:00:01.000Z",
      receive_listing_pages?,
    )
  } else {
    @row_source_host.issue_row_source_evidence(
      fixture.acquisition,
      fixture.capture,
      identity,
      logical,
      authority,
      policy,
      "2026-10-14T00:00:01.000Z",
    )
  }
}

///|
test "ordinary accounted listing retains its original settlement and evidence scope without report adoption" {
  let fixture = listing_report_selection_fixture(true, false)
  let captured = @resources.ledger_usage(fixture.ledger)
  assert_eq(captured.attempts, 1)
  // Both listing shapes keep the settled response Work scalar with the Row.
  assert_eq(captured.held_bytes, 22404100L + 8L)
  assert_true(
    @row_source_host.row_capture_response_work(fixture.capture) is Some(_),
  )
  assert_eq(captured.reserved_retention_bytes, 0L)
  assert_eq(captured.reserved_execution_bytes, 0L)
  let ordinary = listing_selection_evidence(fixture, false).unwrap()
  assert_false(
    @publication.run_evidence_value_json(ordinary).contains(
      "\"file_listing_reports\"",
    ),
  )
  assert_true(
    listing_selection_evidence(fixture, true)
    is Err(
      @row_source_host.SourceEvidence(@row_source_host.ObservationUnavailable)
    ),
  )
  assert_eq(@resources.ledger_usage(fixture.ledger), captured)
  @row_source_host.close_accounted_row_run(fixture.run).unwrap()
  assert_true(
    @row_source_host.row_capture_response_work(fixture.capture) is None,
  )
  assert_eq(@resources.ledger_usage(fixture.ledger).held_bytes, 0L)
}

///|
test "ordinary unaccounted listing evidence cannot be promoted to an empty report profile" {
  let fixture = listing_report_selection_fixture(false, false)
  let before = @resources.ledger_usage(fixture.ledger)
  assert_eq(before.attempts, 0)
  let ordinary = listing_selection_evidence(fixture, false).unwrap()
  assert_false(
    @publication.run_evidence_value_json(ordinary).contains(
      "\"file_listing_reports\"",
    ),
  )
  assert_true(
    listing_selection_evidence(fixture, true)
    is Err(
      @row_source_host.SourceEvidence(@row_source_host.ObservationUnavailable)
    ),
  )
  assert_eq(@resources.ledger_usage(fixture.ledger), before)
  @row_source_host.close_row_run(fixture.run)
  assert_true(@row_source_host.row_capture_source(fixture.capture) is Err(_))
}

///|
test "explicit report listing keeps its extra reservation and issues actual empty correlation only while live" {
  let fixture = listing_report_selection_fixture(true, true)
  let captured = @resources.ledger_usage(fixture.ledger)
  assert_eq(captured.attempts, 1)
  // Both listing shapes keep the settled response Work scalar with the Row.
  assert_eq(captured.held_bytes, 22404100L + 8L)
  assert_true(
    @row_source_host.row_capture_response_work(fixture.capture) is Some(_),
  )
  assert_true(captured.reserved_retention_bytes > 0L)
  assert_true(captured.reserved_execution_bytes > 0L)
  let report = listing_selection_evidence(fixture, true).unwrap()
  assert_true(
    @publication.run_evidence_value_json(report).contains(
      "\"file_listing_reports\":{\"row_count\":0,\"rows\":[]}",
    ),
  )
  let with_recipient = listing_selection_evidence(fixture, true, receive_listing_pages=_ => {
    abort("inline evidence must not lend pages")
  }).unwrap()
  assert_eq(
    @publication.run_evidence_value_json(with_recipient),
    @publication.run_evidence_value_json(report),
  )
  assert_eq(@resources.ledger_usage(fixture.ledger), captured)
  @row_source_host.close_accounted_row_run(fixture.run).unwrap()
  assert_true(
    @row_source_host.row_capture_response_work(fixture.capture) is None,
  )
  assert_true(@row_source_host.row_capture_source(fixture.capture) is Err(_))
  let retired = @resources.ledger_usage(fixture.ledger)
  assert_eq(retired.held_bytes, 0L)
  assert_eq(retired.reserved_retention_bytes, 0L)
  assert_eq(retired.reserved_execution_bytes, 0L)
}
