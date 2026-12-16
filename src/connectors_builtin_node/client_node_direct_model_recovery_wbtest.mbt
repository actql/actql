///|
extern "js" fn direct_recovery_test_receipt(
  receipt : ClientNodeDirectModelInputReceipt,
) -> String = "r => [r.ownerId, r.cid, r.runId, r.runDefinitionCid].join(':')"

///|
extern "js" fn direct_recovery_test_reason(
  actual : @node_journal.HostError,
  original : @node_journal.HostError,
) -> Bool = "(actual, original) => actual === original"

///|
fn direct_recovery_test_handle(
  scope : String,
) -> ClientNodeDirectModelInputHandle = "%identity"

///|
fn direct_recovery_test_scope(
  handle : ClientNodeDirectModelInputHandle,
) -> String = "%identity"

///|
async test "direct Model recovery authenticates every input and releases the retained inputs" {
  for fault in ["none", "read", "retain", "dispatch"] {
    let events = []
    let seen_failure = Ref(false)
    let first = Bytes::make(1, 20)
    let second = Bytes::make(1, 21)
    let original = @node_journal.type_error("original")
    let result = @node_journal.await_action(
      () => {
        client_run_node_direct_model_recovery("definition", {
          begin: () => events.push("begin"),
          prepare: () => {
            Some({
              run_id: "run",
              locations: [
                { scope_cid: "first", input_cid: "first-content", },
                { scope_cid: "second", input_cid: "second-content", },
              ],
              read_input: receipt => {
                let identity = direct_recovery_test_receipt(receipt)
                events.push(identity)
                if identity == "model-run:first-content:run:definition" {
                  @js_async.Promise::from_async(() => first)
                } else if fault == "read" {
                  @node_journal.abort_write(original)
                  panic()
                } else {
                  @js_async.Promise::from_async(() => second)
                }
              },
              retain_input: (scope, _, body) => {
                events.push("retain " + scope + " " + body[0].to_string())
                if scope == "second" && fault == "retain" {
                  @node_journal.abort_write(original)
                }
                direct_recovery_test_handle(scope)
              },
              release_input: input => {
                events.push("release " + direct_recovery_test_scope(input))
              },
              report_input_failure: cause => {
                events.push(
                  if direct_recovery_test_reason(cause, original) {
                    "reported original"
                  } else {
                    "reported replacement"
                  },
                )
              },
              run: held => {
                events.push(
                  "dispatch " +
                  direct_recovery_test_scope(held[0]) +
                  " " +
                  direct_recovery_test_scope(held[1]),
                )
                if fault == "dispatch" {
                  @node_journal.abort_write(original)
                }
                @js_async.Promise::from_async(() => ())
              },
            })
          },
          close: cause => {
            seen_failure.val = direct_recovery_test_reason(cause, original)
            events.push("close")
          },
        })
      },
      cause => cause,
      @node_journal.type_error("test rejection was not delivered"),
    )
    assert_eq(seen_failure.val, fault != "none")
    assert_eq(first[0], 0)
    assert_eq(second[0], if fault == "read" { 21 } else { 0 })
    let prefix = [
      "begin", "model-run:first-content:run:definition", "retain first 20", "model-run:second-content:run:definition",
    ]
    let expected = match fault {
      "read" => ["reported original", "release first", "close"]
      "retain" =>
        ["retain second 21", "reported original", "release first", "close"]
      _ =>
        [
          "retain second 21", "dispatch first second", "release first", "release second",
          "close",
        ]
    }
    assert_eq(events, prefix + expected)
    if fault == "dispatch" {
      guard result is Err(cause) else { fail("the dispatch failure was lost") }
      assert_true(direct_recovery_test_reason(cause, original))
    } else {
      assert_true(result is Ok(_))
    }
  }
}
