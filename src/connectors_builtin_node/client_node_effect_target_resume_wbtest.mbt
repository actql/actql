///|
test "Target resume rejects changed bytes in an otherwise readable continuation" {
  let original = b"{\"pending_target\":0}"
  let cid = "sha256:" + @sha.hex(original)
  assert_true(
    decode_node_target_continuation(original, cid)
    is Ok("{\"pending_target\":0}"),
  )
  assert_true(
    decode_node_target_continuation(b"{\"pending_target\":1}", cid)
    is Err(Changed),
  )
}

///|
fn table_capture(continuation : String) -> Bool {
  node_effect_is_table_capture(
    node_effect_capture_provider_version(continuation),
  )
}

///|
test "only an admitted Table continuation selects physical Effect capture" {
  let table =
    #|{"version":"actql-installed-effect-continuation/0.1","provider":{"version":"actql-installed-table-continuation/0.1"}}
  assert_true(table_capture(table))
  assert_false(
    table_capture(
      table.replace(
        old="actql-installed-table-continuation/0.1",
        new="actql-installed-row-continuation/0.1",
      ),
    ),
  )
  assert_false(
    table_capture(
      table.replace(
        old="actql-installed-effect-continuation/0.1",
        new="actql-other-continuation/0.1",
      ),
    ),
  )
  assert_false(
    table_capture(
      (
        #|{"version":"actql-installed-effect-continuation/0.1","provider":{"version":"actql-installed-table-continuation/0.1","version":"actql-installed-row-continuation/0.1"}}
      ),
    ),
  )
}

///|
async test "Target resume retains its workspace through dispatch cleanup after the original failure" {
  let calls = []
  let cleanup : Ref[(() -> Unit)?] = Ref(None)
  let failure = @node_journal.coded_error("Target resume failed")
  let closed_with_original = Ref(false)
  let result = @node_journal.await_value(
    () => {
      client_run_node_target_read_workspace({
        begin: () => calls.push("begin"),
        stop: () => calls.push("stop"),
        close: cause => {
          closed_with_original.val = physical_equal(cause, failure)
          calls.push("close")
        },
        run: (flight, release) => {
          calls.push("run")
          flight.client_retain_node_approved_read_workspace()
          cleanup.val = Some(() => {
            flight.client_release_node_approved_read_after_cleanup(
              true, release,
            )
          })
          @js_async.Promise::from_async(() => reject_node_query(failure))
        },
      })
    },
    cause => cause,
    @node_journal.coded_error("unexpected Target resume outcome"),
  )
  guard result is Err(cause) else { fail("expected the Target resume failure") }
  assert_true(physical_equal(cause, failure))
  assert_eq(calls, ["begin", "run", "stop"])
  guard cleanup.val is Some(settle) else {
    fail("missing Target resume cleanup")
  }
  settle()
  settle()
  assert_eq(calls, ["begin", "run", "stop", "close"])
  assert_true(closed_with_original.val)
}
