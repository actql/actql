///|
extern "js" fn query_fixture_value() -> NodeQueryValue = "() => ({})"

///|
extern "js" fn query_fixture_async_value(
  value : NodeQueryValue,
) -> @js_async.Promise[NodeQueryValue] = "value => Promise.resolve(value)"

///|
extern "js" fn query_fixture_async_bool(
  value : Bool,
) -> @js_async.Promise[Bool] = "value => Promise.resolve(value)"

///|
async test "query status releases readers in reverse order after retaining the original failure" {
  let calls = []
  let state = client_own_node_query_status(
    {
      check_abort: () => (),
      read_connection: () => true,
      write_connection: () => false,
      authorize: () => query_fixture_async_bool(true),
      authorize_current: () => true,
      denied: () => panic(),
    },
    false,
    false,
  )
  let result = query_fixture_value()
  for name in ["first", "second"] {
    client_keep_node_query_reader(state, {
      close: () => {
        calls.push(name)
        query_fixture_async_value(result)
      },
      pending: () => false,
    })
  }
  let cause = @node_journal.coded_error("fixture read unavailable")
  let returned = @node_journal.await_value(
    () => {
      client_read_node_query_status(state, {
        read: () => {
          calls.push("read")
          @js_async.Promise::from_async(() => reject_node_query(cause))
        },
        finish: () => calls.push("finish"),
        pending: _ => panic(),
      })
    },
    found => found,
    @node_journal.coded_error("unexpected reader outcome"),
  )
  guard returned is Err(found) else { fail("expected original refusal") }
  assert_true(physical_equal(found, cause))
  assert_eq(calls, ["read", "second", "first", "finish"])
  assert_eq(state.readers.length(), 0)
}

///|
extern "js" fn query_fixture_hold(
  value : NodeQueryValue,
  bind : (() -> Unit) -> Unit,
) -> @js_async.Promise[NodeQueryValue] = "(value, bind) => new Promise(resolve => bind(() => resolve(value)))"

///|
async test "cold query debug admits one reopen and releases the original before the next live resume" {
  let state = client_own_node_query_debug()
  let calls = Ref(0)
  let result = query_fixture_value()
  let release : Ref[(() -> Unit)?] = Ref(None)
  let try_resume = () => {
    client_resume_node_query_debug(
      state,
      "original",
      () => false,
      () => panic(),
      () => {
        calls.val += 1
        query_fixture_hold(result, finish => release.val = Some(finish))
      },
    )
  }
  let first = try_resume()
  let second = @node_journal.await_value(
    try_resume,
    cause => cause,
    @node_journal.coded_error("unexpected duplicate outcome"),
  )
  guard second is Err(_) else { fail("expected duplicate refusal") }
  assert_eq(calls.val, 1)
  guard release.val is Some(finish) else { fail("expected original reopen") }
  finish()
  let completed = first.wait()
  assert_true(physical_equal(completed, result))
  let next = client_resume_node_query_debug(
    state,
    "original",
    () => true,
    () => query_fixture_async_value(result),
    () => panic(),
  ).wait()
  assert_true(physical_equal(next, result))
}

///|
test "query metadata checks the selected generation before reusing the same object" {
  let owner = client_own_node_query_metadata()
  let checks = Ref(0)
  let generation = () => {
    checks.val += 1
    false
  }
  let payload = query_fixture_value()
  assert_true(client_node_query_metadata_current(owner, () => true, generation))
  assert_eq(checks.val, 0)
  let first = client_read_node_query_metadata(owner, () => true, () => payload)
  let second = client_read_node_query_metadata(owner, () => true, () => panic())
  assert_true(physical_equal(first, payload))
  assert_true(physical_equal(second, payload))
  assert_false(
    client_node_query_metadata_current(owner, () => true, generation),
  )
  assert_eq(checks.val, 1)
  let measured : Array[String] = []
  let extent = client_node_query_explanation_extent(
    "aé",
    Some("日"),
    None,
    None,
    Some("x"),
    None,
    None,
    wire => {
      measured.push(wire)
      match wire {
        "x" => 1.0
        "aé" | "日" => 3.0
        _ => panic()
      }
    },
  )
  assert_eq(measured, ["x", "aé", "日"])
  assert_eq(extent.contextBytes, 1.0)
  assert_eq(extent.storedBytes, 213.0)
}

///|
extern "js" fn query_fixture_found_run(
  reference : NodeQueryValue,
) -> NodeQueryValue = "reference => ({kind: 'found', ref: reference})"

///|
async test "acquisition inspection reads the run reference returned by request lookup" {
  let reference = query_fixture_value()
  let checks = Ref(0)
  client_inspect_node_query_acquisition(
    () => query_fixture_async_value(query_fixture_found_run(reference)),
    original => {
      if !physical_equal(original, reference) {
        panic()
      }
      checks.val += 1
      false
    },
    _ => panic(),
  ).wait()
  |> ignore
  assert_eq(checks.val, 1)
}
