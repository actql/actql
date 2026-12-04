///|
let reference : @client_sdk.RunReference = {
  namespace_id: "scope",
  authority_scope_cid: "authority",
  run_definition_cid: "definition",
}

///|
fn body(revision : Int64, id~ : String = "original") -> Json {
  {
    "version": "actql-run-state/0.1",
    "run_id": Json(id),
    "revision": Json(revision.to_double()),
    "status": "succeeded",
    "updated_at": "2026-10-16T00:00:00.000Z",
    "next_action": { "kind": "none" },
    "result_available": false,
    "result_availability": {},
  }
}

///|
async fn observe(
  view : @client_sdk.RunObservation,
  request : @client_sdk.RunObservationRequest,
  json : Json,
) -> Result[Json, @client_sdk.RunObservationIssue[String]] {
  view.observe(request, _ => Ok({ json, presentation: json, }), () => None)
}

///|
test "wait request admits only a bounded selector and an exact safe revision" {
  let request = @client_sdk.make_wait_request(
    reference, "until", 9007199254740991.0,
  )
  guard request is Ok(Wait(original, options)) else {
    fail("missing wait body")
  }
  assert_eq(original.namespace_id, reference.namespace_id)
  assert_eq(options.until(), Some("until"))
  assert_eq(options.since(), Some(9007199254740991.0))
  let bad_revisions : Array[Json] = ["7", -1, 7.5, 9007199254740992.0, true]
  for bad in bad_revisions {
    assert_true(
      @client_sdk.make_wait_request(reference, null, bad)
      is Err(InvalidWaitInput),
    )
  }
  let bad_selectors : Array[Json] = ["", "\u007f", 7, true]
  for bad in bad_selectors {
    assert_true(
      @client_sdk.make_wait_request(reference, bad, null)
      is Err(InvalidWaitInput),
    )
  }
}

///|
async test "the common single reply controls readiness and keeps one admitted Run" {
  let view = @client_sdk.RunObservation::new()
  assert_true(observe(view, Status(reference), body(7L)) is Ok(_))
  assert_true(
    observe(view, Reconcile(reference), body(8L, id="foreign"))
    is Err(StaleObservation),
  )
  let wait = @client_sdk.make_wait_request(reference, null, 7).unwrap()
  assert_true(
    observe(view, wait, body(7L)) is Err(InvalidRunState(MalformedRunState)),
  )
  assert_true(observe(view, wait, body(8L)) is Ok(_))
  assert_true(
    observe(view, Reconcile(reference), body(7L)) is Err(StaleObservation),
  )
}

///|
async test "the shared Host schema decides received Run rejection precedence" {
  let view = @client_sdk.RunObservation::new()
  let request = @client_sdk.Status(reference)
  assert_true(
    observe(view, request, null) is Err(InvalidRunState(MalformedRunState)),
  )
  assert_true(
    observe(view, request, { "version": "", "status": "future" })
    is Err(InvalidRunState(MalformedRunState)),
  )
  assert_true(
    observe(view, request, { "version": "future", "status": "future" })
    is Err(InvalidRunState(RunStateContractMismatch)),
  )
  assert_true(
    observe(view, request, {
      "version": "actql-run-state/0.1",
      "status": "future",
    })
    is Err(InvalidRunState(UnknownRunState)),
  )
  assert_true(
    observe(view, request, {
      "version": "actql-run-state/0.1",
      "status": "running",
    })
    is Err(InvalidRunState(MalformedRunState)),
  )
  assert_true(observe(view, request, body(7L)) is Ok(_))
}

///|
async test "a cancelled wait cannot dispatch and only interruptible transport failure is remapped" {
  let view = @client_sdk.RunObservation::new()
  let wait = @client_sdk.make_wait_request(reference, null, null).unwrap()
  let mut exchanges = 0
  let mut interruption : @client_sdk.ClientAbort? = Some(TimedOut)
  fn exchange() -> Result[
    @client_sdk.ClientReply[Json],
    @client_sdk.ClientReplyIssue[String],
  ] {
    exchanges += 1
    interruption = Some(Aborted)
    Err(@client_sdk.TransportFailure(InterruptedOrUnconfirmed("cause")))
  }
  assert_true(
    view.observe(wait, _ => exchange(), () => interruption)
    is Err(WaitInterrupted(TimedOut)),
  )
  assert_eq(exchanges, 0)
  interruption = None
  assert_true(
    view.observe(wait, _ => exchange(), () => interruption)
    is Err(WaitInterrupted(Aborted)),
  )
  assert_eq(exchanges, 1)
  assert_true(
    view.observe(Status(reference), _ => exchange(), () => interruption)
    is Err(ReplyFailure(TransportFailure(InterruptedOrUnconfirmed("cause")))),
  )
  assert_eq(exchanges, 2)
  interruption = None
  assert_true(
    view.observe(
      wait,
      _ => {
        interruption = Some(Aborted)
        let result : Result[
          @client_sdk.ClientReply[Json],
          @client_sdk.ClientReplyIssue[String],
        ] = Err(TransportFailure(TransportFailed("ClientTransportUnknown")))
        result
      },
      () => interruption,
    )
    is Err(
      ReplyFailure(TransportFailure(TransportFailed("ClientTransportUnknown"))),
    ),
  )
}
