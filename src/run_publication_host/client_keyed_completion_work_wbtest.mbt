///|
// A canonical candidate and explicit codec-fixture issuer, not a Store ACK.
fn keyed_completion_content() -> String {
  let binding : @publication.GeneratedContentBinding = {
    content_store_id: "fixture",
    content_store_cid: "sha256:" + "1".repeat(64),
    workspace_scope_cid: "sha256:" + "2".repeat(64),
    storage_scope: "workspace",
    retention_class: "fixture",
    expires_at: None,
    availability_evidence_cid: "sha256:" + "3".repeat(64),
    effective_data_policy_cid: "sha256:" + "4".repeat(64),
    data_classification: "internal",
    issuer_contract_cid: "sha256:" + "5".repeat(64),
    capture_authority_cid: "sha256:" + "6".repeat(64),
  }
  let candidate = @publication.prepare_captured_content_reference(
    binding,
    "application/pdf",
    "sha256:e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855",
    0,
    { max_bytes: 4096, max_nodes: 256, max_depth: 32, max_text_units: 4096, },
  ).unwrap()
  @publication.captured_content_reference_wire(candidate)
}

///|
priv enum KeyedObservedBudget {
  RequestBudget(Int32)
  WireResponseBudget(Int32)
  DurationBudget
}

///|
fn exercise_generic_keyed_dependency_collection(
  count : Int32,
  lookup_decoded_bytes? : Int32,
  observed_budget? : KeyedObservedBudget,
  quantum~ : Int32 = 31,
  work_limit~ : Int32 = 1000000,
  borrowed_responses~ : Bool = false,
  versions? : Array[Int32],
  saved_capture~ : Ref[String?]? = None,
) -> (String, Int64)? raise {
  let rows = versions.unwrap_or_else(() => Array::makei(count, index => index))
  assert_eq(rows.length(), count)
  let expected_responses = if versions is Some(_) { 2 } else { count }
  let resources = Array::makei(count, index => {
    if versions is Some(_) {
      return keyed_work_resource()
    }
    let cid = "sha256:" +
      @sha.text_hex("component-file:" + index.to_string()).unwrap()
    keyed_work_resource().replace(old="sha256:" + "d".repeat(64), new=cid)
  })
  let listing = "[" +
    rows
    .mapi((row, version) => {
      "{\"path\":\"file-" +
      version.to_string() +
      ".txt\",\"resource\":" +
      resources[row] +
      ",\"version\":\"v" +
      version.to_string() +
      "\"}"
    })
    .join(",") +
    "]"
  let (lookup, cleanup, declaration) = keyed_work_original_fixture(
    listing,
    count,
    work_limit,
    completion=true,
    lookup_total_bytes?=observed_budget.bind(budget => {
      match budget {
        RequestBudget(limit) | WireResponseBudget(limit) => Some(limit)
        DurationBudget => None
      }
    }),
    lookup_decoded_bytes?,
    resources=Some(resources),
  )
  let children : Array[@row_host.RowRun] = []
  defer {
    for child in children {
      @row_host.close_accounted_row_run(child) |> ignore
    }
    cleanup() |> ignore
  }
  let content = keyed_completion_content()
  let issuer = @values.bind_reference_issuer(
    (_, wire) => resources.contains(wire) || wire == content,
    _ => true,
  )
  let keyed = lookup.left.acquisition
  guard lookup.left.composed is Some(original) &&
    original.origin is SourceEffectOrigin(parent) else {
    fail("original parent")
  }
  let binding = @publication.publication_contract_identity(parent.definition) +
    "/1"
  if saved_capture.bind(slot => slot.val) is Some(saved) {
    let attempts = @resources.ledger_usage(lookup.ledger).attempts
    let decode : @execution.RetainedRowDecodeLimits = {
      max_bytes: 1000000,
      max_nodes: 100000,
      max_depth: 100,
      max_text_bytes: 1000000,
    }
    let restore = (received_binding, left_completed) => {
      restore_client_effect_keyed_source_capture(
        lookup,
        received_binding,
        saved,
        parent.request,
        left_completed,
        "2026-11-15T00:00:03.000Z",
        decode,
        issuer,
        () => true,
        (_, _, _) => true,
      )
    }
    let left_completed = "2026-11-15T00:00:01.000Z"
    assert_true(
      restore(binding + "-foreign", left_completed) is Err(ForeignLeft),
    )
    assert_true(
      restore(binding, "2026-11-15T00:00:02.001Z") is Err(ForeignLeft),
    )
    match restore(binding, left_completed) {
      Ok(_) => ()
      Err(Assembly(reason)) => fail("restored keyed completion: " + reason)
      Err(LookupLimit(reason)) => fail("restored keyed limit: " + reason)
      Err(ForeignLeft) => fail("restored keyed original mismatch")
      Err(_) => fail("could not admit the stored keyed rows")
    }
    let read = finish_client_keyed_lookup_input(lookup).unwrap()
    assert_eq(
      @execution.supplied_relation_read_row_count(read),
      expected_responses,
    )
    assert_eq(lookup.accepted, count)
    assert_eq(@resources.ledger_usage(lookup.ledger).attempts, attempts)
    return Some((client_keyed_lookup_input_identity(lookup).unwrap(), 0L))
  }
  if saved_capture is Some(_) {
    start_client_keyed_lookup_request_plan(lookup).unwrap()
    for row in 0..<count {
      prepare_client_keyed_lookup_planned_request(lookup, row).unwrap()
    }
    finish_client_keyed_capture_request_plan(lookup, 1000000, 100000, 100).unwrap()
    // The received right rows are reordered by the original key set.
    assert_eq(lookup.planned_order, Some([1, 0]))
  }
  let visits = Ref(0)
  let loans = Ref(0)
  let active = Ref(false)
  let permitted = Ref(true)
  let return_confirmed = Ref(true)
  let child_limits : @row_host.RowKeyedLimits = {
    page: { max_bytes: 4096, max_nodes: 1000, max_depth: 32, max_rows: 1, },
    retention: {
      max_work: 100000,
      max_nodes: 2000,
      max_text_bytes: 32768,
      max_depth: 32,
    },
    request: {
      max_work: 100000,
      max_pairs: 10,
      values: { max_nodes: 2000, max_depth: 32, max_text_bytes: 32768, },
    },
    wire: {
      max_bytes: 8192,
      max_nodes: 2000,
      max_columns: 10,
      max_order_work: 100000,
      max_depth: 32,
    },
  }
  for row, version in rows {
    let request = if saved_capture is Some(_) {
      client_keyed_lookup_planned_request(lookup, row).unwrap()
    } else {
      keyed_work_request(lookup, row)
    }
    let existing = find_client_keyed_lookup_response(lookup, request).unwrap()
    if existing >= 0 {
      let usage = client_keyed_lookup_usage(lookup.left)
      reuse_client_keyed_lookup_response(lookup, request, existing).unwrap()
      assert_eq(request.attempts, 0L)
      assert_eq(client_keyed_lookup_usage(lookup.left), usage)
      continue
    }
    let selected = @row_host.prepare_keyed_row_acquisition(
      client_keyed_acquisition_owner(keyed),
      client_keyed_acquisition_facts(keyed),
      request.request,
      declaration,
      child_limits,
    ).unwrap()
    let child = match
      @row_host.start_accounted_keyed_row_acquisition(
        selected,
        "component-keyed-response",
        _ => {
          if active.val {
            visits.val += 1
          }
          true
        },
        lookup.ledger,
        8192L,
        4096L,
        _ => true,
      ) {
      Ok(value) => value
      Err(@row_host.Physical(issue)) =>
        fail("keyed child row=\{row} physical=\{@debug.to_string(issue)}")
      Err(_) => fail("keyed child row=\{row} nonphysical refusal")
    }
    children.push(child)
    let prefix = "[{\"content\":" +
      content +
      ",\"media_type\":\"application/pdf\",\"path\":\"file-" +
      version.to_string() +
      ".txt"
    let suffix = "\",\"resource\":" +
      resources[row] +
      ",\"version\":\"v" +
      version.to_string() +
      "\"}]"
    let padding = if lookup_decoded_bytes is Some(_) {
      "x".repeat(4096 - @utf8.encode(prefix + suffix).length())
    } else {
      ""
    }
    let response = @utf8.encode(prefix + padding + suffix)
    if lookup_decoded_bytes is Some(_) {
      assert_eq(response.length(), 4096)
    }
    let sent_bytes = match observed_budget {
      Some(RequestBudget(_)) => 4096L
      Some(DurationBudget) => 7L
      _ => 0L
    }
    let now = match observed_budget {
      Some(DurationBudget) if row == 0 => {
        // Spend the first Request's three-send allowance. The second Request
        // has a fresh attempt count while still sharing the elapsed budget.
        observe_client_keyed_request_attempt(request, sent_bytes, 100L).unwrap()
        observe_client_keyed_request_attempt(request, sent_bytes, 100L).unwrap()
        100L
      }
      Some(DurationBudget) => {
        assert_eq(request.attempts, 0L)
        assert_eq(
          client_keyed_request_remaining_ms(request, 30100L).unwrap(),
          0L,
        )
        30100L
      }
      _ => 0L
    }
    match observe_client_keyed_request_attempt(request, sent_bytes, now) {
      Ok(_) => ()
      Err(LookupLimit("total_request_bytes")) if observed_budget
        is Some(RequestBudget(32767)) => {
        assert_eq(row, 7)
        assert_eq(lookup.left.request_bytes, 32768L)
        assert_true(
          observe_client_keyed_request_attempt(request, 1L, 0L)
          is Err(LookupLimit("total_request_bytes")),
        )
        assert_eq(lookup.left.request_bytes, 32768L)
        assert_true(parent.generic.unwrap().bodies is None)
        return None
      }
      Err(_) => fail("keyed request accounting rejected the admitted boundary")
    }
    if observed_budget is Some(DurationBudget) && row == 1 {
      // The send at the inclusive boundary is recorded. The original clock
      // then makes the late return fail and fences any further sends.
      let (_, _, _, wire, decoded, _) = client_keyed_lookup_usage(lookup.left)
      assert_true(wire > 0L && decoded > 0L)
      assert_true(
        finish_client_keyed_request_io(request, 30101L)
        is Err(LookupLimit("duration_ms")),
      )
      assert_false(request.io_complete)
      assert_true(
        observe_client_keyed_request_attempt(request, 1L, 30102L)
        is Err(LookupLimit("duration_ms")),
      )
      assert_eq(
        client_keyed_lookup_usage(lookup.left),
        (2L, 4L, 28L, wire, decoded, 30001L),
      )
      assert_true(parent.generic.unwrap().bodies is None)
      return None
    }
    @row_host.begin_keyed_row_run(child, reference_issuer=Some(issuer)).unwrap()
    let wire_bytes = if observed_budget is Some(WireResponseBudget(_)) {
      4096L
    } else {
      response.length().to_int64()
    }
    match
      observe_client_keyed_response(
        request,
        wire_bytes,
        response.length().to_int64(),
        now,
      ) {
      Ok(_) => ()
      Err(LookupLimit("total_response_wire_bytes")) if observed_budget
        is Some(WireResponseBudget(32767)) => {
        assert_eq(row, 7)
        assert_eq(lookup.left.response_bytes, 32768L)
        assert_true(
          observe_client_keyed_request_attempt(request, 1L, 0L)
          is Err(LookupLimit("total_response_wire_bytes")),
        )
        assert_eq(lookup.left.response_bytes, 32768L)
        assert_true(parent.generic.unwrap().bodies is None)
        return None
      }
      Err(LookupLimit("total_response_decoded_bytes")) if lookup_decoded_bytes ==
        Some(49151) => {
        assert_eq(request.row, 11)
        assert_eq(lookup.left.decoded_bytes, 49152L)
        let attempts = lookup.left.attempts
        assert_true(
          observe_client_keyed_request_attempt(request, 0L, 0L)
          is Err(LookupLimit("total_response_decoded_bytes")),
        )
        assert_eq(lookup.left.attempts, attempts)
        assert_true(parent.generic.unwrap().bodies is None)
        for opened in children {
          @row_host.close_accounted_row_run(opened).unwrap()
        }
        children.clear()
        assert_true(cleanup())
        return None
      }
      Err(LookupLimit(reason)) =>
        fail(
          "response row=\{row} limit=\{reason} work=\{client_keyed_lookup_input_work(lookup)}",
        )
      Err(_) => fail("response row=\{row} other refusal")
    }
    @row_host.begin_row_run_keyed_page(child, response).unwrap()
    while @row_host.advance_row_run_keyed_page(child, 31).unwrap()
          is @row_host.KeyedPageContinue(..) {

    }
    @row_host.finish_row_run(child).unwrap()
    let capture = @row_host.retain_keyed_row_run(child).unwrap()
    finish_client_keyed_request_io(request, now).unwrap()
    begin_client_keyed_lookup_response(
      lookup,
      request,
      @row_host.keyed_row_capture_read(capture).unwrap(),
      capture=Some(capture),
    ).unwrap()
    while !advance_client_keyed_lookup_input(lookup, quantum).unwrap() {

    }
  }
  match observed_budget {
    Some(RequestBudget(32768)) => assert_eq(lookup.left.request_bytes, 32768L)
    Some(WireResponseBudget(32768)) =>
      assert_eq(lookup.left.response_bytes, 32768L)
    Some(_) => fail("an over-budget lookup reached publication")
    None => ()
  }
  if lookup_decoded_bytes is Some(limit) {
    assert_eq(
      limit,
      49152,
      msg="the one-byte-short Run must stop before publication",
    )
    assert_eq(lookup.left.decoded_bytes, 49152L)
  }
  if borrowed_responses {
    let borrow = (observe : () -> Unit) => {
      loans.val += 1
      if active.val || !permitted.val {
        return false
      }
      active.val = true
      defer {
        active.val = false
      }
      observe()
      return_confirmed.val
    }
    assert_true(bind_client_effect_keyed_response_read(parent, lookup, borrow))
    assert_false(bind_client_effect_keyed_response_read(parent, lookup, borrow))
  }
  let before = client_keyed_lookup_input_work(lookup)
  let result = finish_client_effect_keyed_generic_publication_input(
    parent, lookup, "2026-11-15T00:00:02.000Z", 1000000, 100000, 100,
  )
  let stage = match result {
    Ok(_) => "complete"
    Err(LookupLimit(reason)) => "lookup_limit:" + reason
    Err(Assembly(reason)) => "assembly:" + reason
    Err(_) => "other_refusal"
  }
  let input_work = lookup.work.to_int64() +
    lookup.input
    .map(value => @execution.admitted_input_work(value).to_int64())
    .unwrap_or(0L)
  println(
    "KEYED_COMPLETION work_before=\{before} work_after=\{client_keyed_lookup_input_work(lookup)} input_work=\{input_work} identity_work=\{lookup.identity_work} input_bound=1000000 stage=\{stage}",
  )
  assert_eq(lookup.rows, count)
  assert_eq(lookup.accepted, count)
  assert_eq(children.length(), expected_responses)
  assert_eq(lookup.left.attempts, expected_responses.to_int64())
  assert_eq(
    @execution.supplied_relation_read_row_count(result.unwrap()),
    expected_responses,
  )
  let completion = (
    client_keyed_lookup_input_identity(lookup).unwrap(),
    client_keyed_lookup_input_work(lookup),
  )
  if saved_capture is Some(slot) {
    let writer = @encode.writer(1000000, 100000, 100)
    assert_true(
      emit_client_effect_keyed_source_capture(lookup, binding, writer),
    )
    slot.val = Some(@encode.finish(writer))
  }
  let state = parent.generic.unwrap()
  assert_true(physical_equal(state.lookup, lookup))
  assert_true(state.bodies is Some(bodies) && !bodies.is_empty())
  assert_true(input_work <= 1000000L)
  assert_true(lookup.identity_work <= 1000000L)
  if borrowed_responses {
    let read = result.unwrap()
    visits.val = 0
    loans.val = 0
    assert_true(@execution.supplied_relation_read_available(read))
    assert_eq(loans.val, 1)
    assert_eq(visits.val, count)
    assert_false(active.val)
    permitted.val = false
    assert_false(@execution.supplied_relation_read_available(read))
    assert_eq(loans.val, 2)
    assert_eq(visits.val, count)
    permitted.val = true
    return_confirmed.val = false
    assert_false(@execution.supplied_relation_read_available(read))
    assert_eq(loans.val, 3)
    assert_eq(visits.val, 2 * count)
    return_confirmed.val = true
    @row_host.close_accounted_row_run(children.pop().unwrap()).unwrap()
    assert_false(@execution.supplied_relation_read_available(read))
    assert_eq(loans.val, 4)
    // The closed response must fail without visiting its current callback.
    // The ordering of the other independent retained responses is immaterial.
    assert_true(visits.val >= 2 * count && visits.val < 3 * count)
    assert_false(active.val)
  }
  for child in children {
    @row_host.close_accounted_row_run(child).unwrap()
  }
  children.clear()
  assert_true(cleanup())
  assert_true(state.bodies is None)
  let usage = @resources.ledger_usage(lookup.ledger)
  assert_eq(usage.reserved_retention_bytes, 0L)
  assert_eq(usage.reserved_execution_bytes, 0L)
  assert_eq(usage.held_bytes, 0L)
  Some(completion)
}

///|
test "generic captured 101 Ref lookup completes dependency closure within the original work bound" {
  let ordinary = exercise_generic_keyed_dependency_collection(101).unwrap()
  let installed = exercise_generic_keyed_dependency_collection(
    101,
    work_limit=2147483647,
  ).unwrap()
  assert_eq(installed, ordinary)
}

///|
test "generic captured single Ref lookup settles its genuine unmeasured collection" {
  exercise_generic_keyed_dependency_collection(1) |> ignore
}

///|
test "generic captured lookup borrows a repeated exact Resource version without another physical child" {
  // The first and third left occurrences must share one right input.
  exercise_generic_keyed_dependency_collection(3, versions=[0, 1, 0]).unwrap()
  |> ignore
}

///|
test "Effect Lookup replays distinct admitted rows for repeated original keys without opening a response" {
  let saved : Ref[String?] = Ref(None)
  let live = exercise_generic_keyed_dependency_collection(
    3,
    versions=[1, 0, 1],
    saved_capture=Some(saved),
  ).unwrap()
  let restored = exercise_generic_keyed_dependency_collection(
    3,
    versions=[1, 0, 1],
    saved_capture=Some(saved),
  ).unwrap()
  assert_eq(restored.0, live.0)
}

///|
test "generic captured keyed response stops before publication one decoded byte over the original budget" {
  exercise_generic_keyed_dependency_collection(12, lookup_decoded_bytes=49151)
  |> ignore
}

///|
test "generic captured keyed response prepares publication at exactly the original decoded budget" {
  exercise_generic_keyed_dependency_collection(12, lookup_decoded_bytes=49152)
  |> ignore
}

///|
test "generic keyed requests share the original cumulative request byte budget" {
  exercise_generic_keyed_dependency_collection(
    8,
    observed_budget=RequestBudget(32768),
  )
  |> ignore
  exercise_generic_keyed_dependency_collection(
    8,
    observed_budget=RequestBudget(32767),
  )
  |> ignore
}

///|
test "generic keyed replies share the original cumulative response wire budget" {
  exercise_generic_keyed_dependency_collection(
    8,
    observed_budget=WireResponseBudget(32768),
  )
  |> ignore
  exercise_generic_keyed_dependency_collection(
    8,
    observed_budget=WireResponseBudget(32767),
  )
  |> ignore
}

///|
test "keyed requests share an inclusive elapsed budget across original captures" {
  assert_true(
    exercise_generic_keyed_dependency_collection(
      2,
      observed_budget=DurationBudget,
    )
    is None,
  )
}

///|
test "keyed assembly retains the same rows identity and logical work across quanta" {
  let fine = exercise_generic_keyed_dependency_collection(2, quantum=1).unwrap()
  assert_true(fine.1 > 0L)
  for quantum in [7, 64] {
    assert_eq(
      exercise_generic_keyed_dependency_collection(2, quantum~).unwrap(),
      fine,
    )
  }
}

///|
test "keyed retained response availability checks one original loan and every child" {
  for count in [2, 10, 100] {
    let ordinary = exercise_generic_keyed_dependency_collection(count).unwrap()
    let borrowed = exercise_generic_keyed_dependency_collection(
      count,
      borrowed_responses=true,
    ).unwrap()
    assert_eq(borrowed, ordinary)
  }
}
