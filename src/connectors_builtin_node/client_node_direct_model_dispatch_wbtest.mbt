///|
fn test_direct_model_stop_proof(
  value : String,
) -> ClientNodeStoppedModelSettlement = "%identity"

///|
fn test_direct_model_stop_original(
  value : String,
) -> @publication_host.ClientLocalNodeModelJournalOriginal = "%identity"

///|
extern "js" fn test_direct_model_cleanup_wrapper(
  cause : @node_journal.HostError,
) -> @node_journal.HostError = "cause => Object.assign(new Error('pending'), {primaryFailure: cause, cleanupPending: true})"

///|
extern "js" fn test_direct_model_cyclic_wrapper() -> @node_journal.HostError = "() => { const failure = new Error('cycle'); failure.primaryFailure = failure; return failure; }"

///|
extern "js" fn test_direct_model_link_failure(
  outer : @node_journal.HostError,
  primary : @node_journal.HostError,
) -> Unit = "(outer, primary) => { outer.primaryFailure = primary; }"

///|
extern "js" fn test_direct_model_stop_code(
  cause : @node_journal.HostError,
) -> String = "cause => cause.code"

///|
async test "direct Model recovery keeps the exact pending stop failure" {
  let owner = client_own_node_direct_model_dispatch()
  guard @node_journal.attempt(() => {
      (owner.reject_saved_stop)(test_direct_model_stop_proof("prior"))
    })
    is Err(prior) else {
    fail("the prior settlement did not stop execution")
  }
  let proof = test_direct_model_stop_proof("settlement")
  guard @node_journal.attempt(() => (owner.reject_saved_stop)(proof))
    is Err(saved) else {
    fail("the recorded settlement did not stop execution")
  }
  let unavailable = node_publication_plain_error("test rejection was lost")
  let wrapped = test_direct_model_cleanup_wrapper(saved)
  let cycle = test_direct_model_cyclic_wrapper()
  test_direct_model_link_failure(prior, saved)
  for cause in [prior, cycle, wrapped] {
    let result = @node_journal.await_value(
      () => {
        (owner.execute)(
          () => {
            @node_journal.abort_write(cause)
            panic()
          },
          () => false,
        )
      },
      error => error,
      unavailable,
    )
    guard result is Err(received) else { fail("the refusal was swallowed") }
    assert_true(same_direct_model_failure(received, cause))
  }
  assert_false((owner.returns_after_stop)(prior))
  assert_false((owner.returns_after_stop)(cycle))
  assert_false((owner.returns_after_stop)(saved))
  assert_true((owner.returns_after_stop)(wrapped))
}

///|
async test "direct Model cancellation retries only after a confirmed absent stop write" {
  let owner = client_own_node_direct_model_dispatch()
  let original = test_direct_model_stop_original("original")
  (owner.retain_original)(original)
  let unavailable = node_publication_plain_error("test rejection was lost")
  let unknown = node_publication_plain_error("lost stop acknowledgement")
  let execute = @node_journal.await_value(
    () => {
      (owner.execute)(
        () => @js_async.Promise::from_async(() => restored_undefined()),
        () => true,
      )
    },
    error => error,
    unavailable,
  )
  assert_true(execute is Ok(_))
  for response in ["unknown", "absent", "confirmed"] {
    let events = []
    let result = @node_journal.await_action(
      () => {
        (owner.observe_stop)([], {
          observe: () => {
            @js_async.Promise::from_async(() => events.push("observe"))
          },
          begin: () => events.push("begin"),
          commit: (_, _, _) => {
            events.push("commit")
            match response {
              "unknown" => {
                @node_journal.abort_write(unknown)
                restored_undefined()
              }
              "absent" => restored_value(false)
              _ => restored_value(true)
            }
          },
          close: _ => events.push("close"),
        })
      },
      cause => cause,
      unavailable,
    )
    assert_eq(events, ["begin", "commit", "close"])
    assert_eq((owner.retry_stop)(), response == "absent")
    match response {
      "unknown" => {
        guard result is Err(cause) else { fail("the unknown Write was lost") }
        assert_true(same_direct_model_failure(cause, unknown))
      }
      "absent" => {
        guard result is Err(cause) else {
          fail("the absent Write was accepted")
        }
        assert_eq(
          test_direct_model_stop_code(cause),
          "ModelStopWriteNotCommitted",
        )
      }
      _ => assert_true(result is Ok(_))
    }
  }
}
