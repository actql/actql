///|
#cfg(target="js")
priv enum MetadataVerificationCase {
  MissingBinding
  RevokedBeforeVerification
  AwaitingReturn
  Verified
}

///|
#cfg(target="js")
async test "a metadata verification needs the original current read and its physical return" {
  let provider = installed_json_source_reader_capacity(
    [4, 6, 3, 4, 2, 3, 2, 2, 5, 7, 8, 2, 9, 10, 11, 4],
    1,
    3,
  ).unwrap()
  let schema = b"{\"revision\":\"one\"}"
  let page = b"{\"entries\":[{\"id\":1,\"key\":\"one\"}],\"more\":false,\"cursor\":null}"
  for
    scenario in [
      MissingBinding,
      RevokedBeforeVerification,
      AwaitingReturn,
      Verified,
    ] {
    let plan = effect_operation_source_plan_fixture(
      whole_inputs=true,
      provider=Some(provider),
    )
    let (input, initial, ledger, capacity) = effect_parent_test_preparation(
      plan,
      prepared_installed_effect_managed_requirements(plan),
    )
    let owner = begin_preparation_owned_installed_effect_managed_run(
      initial,
      input,
      capacity,
      plan.prepared,
      plan.request,
      plan,
    ).unwrap()
    let (declaration, _) = plan.whole_sources[0].unwrap()
    let (read, original, acquisition, source) = begin_installed_effect_managed_whole_source_read(
      owner,
      plan.prepared,
      plan.request,
      declaration,
      0,
    ).unwrap()
    let limits = installed_json_source_reader_policy(0, 0).unwrap().limits
    let projected : InstalledProjectedHttpRead = {
      columns: ["id"],
      column_contract: index => {
        @row_source_host.row_input_acquisition_column_contract(
          acquisition, index,
        )
      },
      limits,
      bounds: installed_projected_read_bounds(limits, 2),
    }
    let list = {
      ..fixture_declared_http_list().list,
      columns: [
        @list.column("id", NumberType, ["id"], nullable=false),
        @list.column("key", StringType, ["key"], nullable=false),
      ],
      unique_key: Some("key"),
    }
    let metadata : InstalledHttpListObservation = {
      request: { operation: "schema", path: "/schema", body: b"", },
      observe: reply => {
        if @decode.nonempty_text_field(reply.root, "revision") is Some("one") {
          Ok(())
        } else {
          Err(InvalidResponse)
        }
      },
    }
    let codec = prepared_http_list_codec(
      projected,
      prepare_installed_http_list(
        metadata.request,
        AdoptedColumns(list, metadata.observe),
        verification=Some(AfterEveryPage(metadata)),
      ),
    )
    let current = Ref(true)
    let returned = Ref(false)
    let sent = []
    let before = @resources.ledger_usage(ledger)
    let result = capture_installed_http_source(
      OriginalWholeRead(read, original, acquisition, source),
      ledger,
      "original-metadata-verification",
      {
        page: { max_bytes: 128, max_nodes: 64, max_depth: 8, max_rows: 1, },
        max_rows: 1,
        max_pages: 1,
        max_responses: 3,
        transfer_bytes: 384L,
        execution_bytes: 2048L,
      },
      Pages(codec),
      request => {
        if request.operation == "schema" {
          if scenario is MissingBinding {
            return None
          }
          // The original page has arrived. The subsequent verification
          // cannot inherit the authority of the first schema request.
          if scenario is RevokedBeforeVerification && sent.length() == 2 {
            current.val = false
          }
        }
        Some({
          operation: request.operation,
          verb: Get,
          path: request.path,
          headers: [],
          response_headers: [],
          body: request.body,
          max_request_bytes: 0,
          max_response_bytes: 128,
        })
      },
      (request, ordinal, enter, charge) => {
        guard enter() else { return Err("physical entry refused") }
        sent.push(request.path)
        if scenario is Verified && ordinal == 2 {
          returned.val = true
        }
        let body = if request.path == "/schema" { schema } else { page }
        guard charge(body) is Ok(receipt) else { return Err("body refused") }
        Ok(
          (
            {
              response: {
                response: { accepted: true, status: 200, headers: [], body, },
                use_cid: "original-\{ordinal}",
              },
              retry_after: None,
              observed_at_ms: 1L,
              authorised_until_ms: 99L,
            },
            receipt,
          ),
        )
      },
      () => returned.val,
      () => current.val,
      _ => Err("unexpected retry"),
      () => true,
    )
    let rows = "/v1/entries?page_size=1"
    let (requests, attempts, expected_bytes) = match scenario {
      MissingBinding => {
        assert_true(result is Err(InvalidRequest))
        ([], 0, 0)
      }
      RevokedBeforeVerification => {
        assert_true(result is Err(SourceNotCurrent))
        (["/schema", rows], 1, schema.length() + page.length())
      }
      AwaitingReturn => {
        assert_true(result is Err(Row(Evidence(UnverifiedTransport))))
        (["/schema", rows, "/schema"], 1, 2 * schema.length() + page.length())
      }
      Verified => {
        guard result is Ok(capture) else {
          fail("the original verification failed")
        }
        let accepted = @row_source_host.row_capture_original_read(capture).unwrap()
        assert_eq(@execution.supplied_relation_read_row_count(accepted), 1)
        (["/schema", rows, "/schema"], 1, 2 * schema.length() + page.length())
      }
    }
    if !(scenario is Verified) {
      let held = read.run.unwrap()
      let usage = @resources.ledger_usage(ledger)
      assert_true(usage.live_reservations > 0)
      assert_true(@row_source_host.capture_row_run(held) is Err(InvalidState))
      assert_true(
        retire_installed_source_read(read)
        is Err(Acquisition(Evidence(UnverifiedTransport))),
      )
      assert_true(retire_installed_managed_run(owner) is Err(CleanupPending))
      assert_true(read.run is Some(same) && physical_equal(same, held))
      assert_eq(
        @resources.ledger_usage(ledger).live_reservations,
        usage.live_reservations,
      )
    }
    returned.val = true
    retire_installed_source_read(read).unwrap()
    retire_installed_managed_run(owner).unwrap()
    assert_true(read.run is None)
    assert_eq(sent, requests)
    let after = @resources.ledger_usage(ledger)
    assert_eq(after.live_reservations, 0)
    assert_eq(after.held_bytes, 0L)
    assert_eq(after.reserved_attempts, 0)
    assert_eq(after.attempts, before.attempts + attempts)
    assert_eq(
      after.transferred_bytes - before.transferred_bytes,
      expected_bytes.to_int64(),
    )
  }
}
