///|
fn keyed_listing_pages_fixture() -> (
  @publication.RunEvidenceValue,
  Array[@publication.RunEvidenceValue],
) {
  let scope = "sha256:" + "c".repeat(64)
  let contract = "sha256:" + "b".repeat(64)
  let evidence = "sha256:" + "e".repeat(64)
  let logical = @publication.seal_run_evidence_value(
    "source_input_logical", "{\"version\":\"actql-source-input-logical/0.1\",\"completeness\":\"complete\",\"logical_relation_cid\":\"sha256:dddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddd\",\"relation_schema_cid\":\"sha256:eeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee\",\"source_contract_cid\":\"sha256:bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\",\"ordering_evidence\":{\"stable\":false,\"keys\":[]}}",
    4096, 128, 16,
  ).unwrap()
  let fields : @publication.CompletedSourceObservationBody = {
    input: logical,
    source_ref: "connector://source/main/files#listing",
    source_contract_cid: contract,
    schema_evidence_cid: evidence,
    capability_evidence_cid: evidence,
    authority_scope_cid: scope,
    source_data_policy_cid: evidence,
    data_classification: "internal",
    source_view_contract_cid: evidence,
    observed_at: "2026-10-13T00:00:00.000Z",
    snapshot_ref: "sha256:" + "f".repeat(64),
  }
  let rows : Array[@publication.CompletedFileListingReportRow] = Array::makei(
    42,
    ordinal => {
      row_ordinal: ordinal,
      resource_ref_cid: "sha256:" + "a".repeat(64),
      version: Some("é-" + ordinal.to_string()),
      reported_media_type: Some("Text/plain"),
      media_type: Some("text/plain"),
    },
  )
  let pages = [
    @publication.seal_completed_file_listing_report_page(fields, 0, 0, 41, rows).unwrap(),
    @publication.seal_completed_file_listing_report_page(
      fields, 1, 41, 42, rows,
    ).unwrap(),
  ]
  let parent = @publication.issue_completed_file_listing_paged_observation(
    fields,
    rows.length(),
    pages,
    fn(_) -> Result[Unit, Unit] { Ok(()) },
  ).unwrap()
  (parent, pages)
}

///|
// This fixture exercises the recipient's actual lookup reservation and
// memory handoff. The production entry's Row loan checks are separate.
test "staged listing originals use the lookup's exact capacity and reject foreign receipt" {
  let (parent, pages) = keyed_listing_pages_fixture()
  let mut needed = 0L
  for control in 0..<4 {
    let (lookup, cleanup) = keyed_wire_usage_fixture()
    guard lookup.left.acquisition.program is KeyedEffect(prepared) else {
      fail("expected original Effect lookup")
    }
    let request = prepare_client_effect_request_identity(
      prepared,
      "sha256:" + "c".repeat(64),
      "listing-custody-request",
      source_free_caller_input_intent_cid(),
    ).unwrap()
    let state = keyed_lookup_source_metadata_state(lookup, request).unwrap()
    let basis = lookup.execution_bytes
    let usage = @resources.ledger_usage(lookup.ledger)
    let blocker = if control == 1 || control == 2 {
      let available = @resources.ledger_limits(lookup.ledger).execution_bytes -
        usage.reserved_execution_bytes
      Some(
        @resources.reserve_capacity(
          lookup.ledger,
          0L,
          available - needed + (if control == 2 { 1L } else { 0L }),
        ).unwrap(),
      )
    } else {
      None
    }
    let mut peak = 0L
    let result = retain_client_keyed_listing_pages(
      lookup,
      state,
      0,
      parent,
      pages.length(),
      index => pages.get(if control == 3 { 1 - index } else { index }),
      () => {
        peak = lookup.execution_bytes - basis
        true
      },
      16384,
      256,
      16,
    )
    if control < 2 {
      let marker = result.unwrap()
      let receipt = client_keyed_listing_stage_for_parent(
          lookup,
          0,
          parent,
          Some(marker),
        )
        .unwrap()
        .unwrap()
      assert_true(physical_equal(receipt.pages[0], pages[0]))
      assert_true(physical_equal(receipt.pages[1], pages[1]))
      assert_true(peak > lookup.execution_bytes - basis)
      if control == 0 {
        needed = peak
      } else {
        assert_eq(peak, needed)
      }
      let other = @publication.admit_run_evidence_value(
        "source_evidence",
        @publication.run_evidence_value_json(parent),
        16384,
        256,
        16,
      ).unwrap()
      assert_true(
        client_keyed_listing_stage_for_parent(lookup, 0, other, Some(marker))
        is Err(Assembly("foreign_listing_page_stage")),
      )
      assert_true(
        client_keyed_listing_stage_for_parent(lookup, 1, parent, Some(marker))
        is Err(Assembly("foreign_listing_page_stage")),
      )
      assert_true(
        retain_client_keyed_listing_pages(
          lookup,
          state,
          0,
          parent,
          pages.length(),
          _ => None,
          () => false,
          16384,
          256,
          16,
        )
        is Err(Assembly("claimed_listing_pages")),
      )
    } else {
      assert_true(
        if control == 2 {
          result is Err(Physical(@resources.ExecutionLimit))
        } else {
          result is Err(Assembly("foreign_listing_pages"))
        },
      )
      assert_true(state.staged_listing is None)
      assert_eq(peak, 0L)
    }
    assert_eq(state.sources.length(), 0)
    assert_eq(lookup.left.attempts, 0L)
    if blocker is Some(token) {
      @resources.settle_capacity(lookup.ledger, token).unwrap()
    }
    assert_true(cleanup())
    if control < 2 {
      assert_false(result.unwrap().live)
    }
  }
}
