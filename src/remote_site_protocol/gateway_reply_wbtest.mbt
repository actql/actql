///|
test "one decoded reply selects only the original dispatch and earliest eligible control" {
  let target = decode_phase_request("target", 1)
  let other = decode_phase_request("other", 1)
  let record = decode_phase_accepted(target)
  let body = remote_dispatch_status_json(record, None, None, None).unwrap()
  let status = dispatch_reply_envelope(body).unwrap()
  let waiting : Array[(Int32, GatewayOperation, DispatchRequest)] = [
    (0, QueryDispatch, other),
    (1, SendDispatch(false), target),
    (2, SendDispatch(true), target),
    (3, ReleaseDispatch, target),
  ]
  assert_true(
    correlate_gateway_envelope(status, waiting)
    is Observe(2, SendDispatch(true), _),
  )
  waiting.push((4, CancelDispatch, target))
  assert_true(
    correlate_gateway_envelope(status, waiting)
    is Observe(3, ReleaseDispatch, _),
  )
  ignore(waiting.remove(3))
  waiting.push((5, QueryDispatch, target))
  assert_true(
    correlate_gateway_envelope(status, waiting) is Observe(4, CancelDispatch, _),
  )
  assert_true(
    correlate_gateway_reply(
      remote_dispatch_reply_json(record).unwrap(),
      waiting,
    )
    is Observe(1, SendDispatch(false), _),
  )
  let absence = remote_poll_not_seen_json(target).unwrap()
  assert_true(correlate_gateway_reply(absence, waiting) is NotSeen(5))
  assert_true(
    correlate_gateway_reply(absence, [(4, CancelDispatch, target)]) is Unmatched,
  )
  assert_true(
    correlate_gateway_reply(body, [(0, QueryDispatch, other)]) is Unmatched,
  )
  let maximum = absence + " ".repeat(4096 - absence.length())
  assert_true(correlate_gateway_reply(maximum, waiting) is NotSeen(5))
  for
    invalid in [
      maximum + " ",
      "{\"revision\":0," + absence[1:].to_owned(),
      "{\"revision\":0," + body[1:].to_owned(),
    ] {
    assert_true(correlate_gateway_reply(invalid, waiting) is Unmatched)
  }
}

///|
test "retained receipt loans are local to one gateway, site generation and original" {
  let borrow = gateway_retained_receipts()
  let release = borrow("site-a:1", "report-a").unwrap()
  assert_true(borrow("site-a:1", "report-a") is None)
  let other = borrow("site-a:1", "report-b").unwrap()
  borrow("site-a:2", "report-a").unwrap()()
  gateway_retained_receipts()("site-a:1", "report-a").unwrap()()
  release()
  let retry = borrow("site-a:1", "report-a").unwrap()
  release()
  assert_true(borrow("site-a:1", "report-a") is None)
  assert_true(borrow("site-a:1", "report-b") is None)
  retry()
  other()
}

///|
fn gateway_poll_candidate(
  request : GatewayPollRequest,
  peer_matches~ : Bool = true,
  observation_only~ : Bool = false,
  offered~ : Bool = false,
) -> GatewayPollCandidate {
  { request, peer_matches, observation_only, offered, }
}

///|
test "gateway poll preserves FIFO while Query and Cancel preempt only the exact Dispatch" {
  let target = decode_phase_request("target", 1)
  let other = decode_phase_request("other", 1)
  let send = gateway_poll_candidate(
    PollDispatch(SendDispatch(false), target, owned_work=true),
  )
  let query_other = gateway_poll_candidate(
    PollDispatch(QueryDispatch, other, owned_work=false),
  )
  let query_target = gateway_poll_candidate(
    PollDispatch(QueryDispatch, target, owned_work=false),
  )
  let cancel_target = gateway_poll_candidate(
    PollDispatch(CancelDispatch, target, owned_work=false),
  )
  let release = gateway_poll_candidate(
    PollDispatch(ReleaseDispatch, other, owned_work=false),
  )
  assert_true(gateway_poll_action([send, query_other]) is SpendOffer(0))
  assert_true(
    gateway_poll_action([send, release, query_target, query_other])
    is RepeatOffer(1),
  )
  assert_true(
    gateway_poll_action([send, cancel_target, query_target, release])
    is RepeatOffer(1),
  )
  assert_true(
    gateway_poll_action([send, query_target, cancel_target, release])
    is RepeatOffer(1),
  )
}

///|
test "gateway poll spends Work and admission offers and does not offer a retained observation" {
  let request = decode_phase_request("target", 1)
  let work = PollDispatch(SendDispatch(true), request, owned_work=true)
  let ordinary = PollDispatch(SendDispatch(false), request, owned_work=false)
  let output = PollOutput(owned_work=true)
  let absent = [
    gateway_poll_candidate(work, offered=true),
    gateway_poll_candidate(output, observation_only=true),
    gateway_poll_candidate(output, peer_matches=false),
    gateway_poll_candidate(PollAdmission, offered=true),
  ]
  assert_true(gateway_poll_action(absent) is IdlePoll)
  assert_true(
    gateway_poll_action([gateway_poll_candidate(output)]) is SpendOffer(0),
  )
  assert_true(
    gateway_poll_action([gateway_poll_candidate(PollAdmission)])
    is SpendOffer(0),
  )
  absent.push(gateway_poll_candidate(ordinary, offered=true))
  absent.push(gateway_poll_candidate(PollRepeated))
  assert_true(gateway_poll_action(absent) is RepeatOffer(4))
}
