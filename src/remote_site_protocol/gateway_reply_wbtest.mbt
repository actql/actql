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

///|
test "Work return and late status cannot retire a new loan of the same reader" {
  let absent = [-1]
  let queue = GatewayQueue::new(2.0, absent, absent)
  let request = decode_phase_request("target", 1)
  let cid = request.dispatch_request_cid
  let peer = [1]
  let ports : GatewayPorts[Array[Int32]] = {
    peer,
    work: [2],
    receive: [3],
    read: [4],
    direct: absent,
    admit: absent,
  }
  let add = fn(work, offer) {
    queue.add(
      Some(request),
      offer,
      { ..ports, work, },
      () => "unexpected",
      _ => (),
      _ => (),
    )
  }
  assert_eq(add(ports.work, DispatchOffer("input", Some("original"))), "")
  assert_eq(queue.poll(peer), Some("original"))
  assert_eq(queue.poll(peer), None)
  let reads = []
  queue.lend_current([1], cid, (_, current) => reads.push(current))
  queue.lend_current(peer, cid, (read, current) => {
    if physical_equal(read, ports.read) {
      reads.push(current)
    }
  })
  assert_eq(reads.length(), 1)
  queue.detach(ports.work, true)
  assert_true(reads[0]())
  assert_eq(
    add([5], DispatchOffer("input", Some("other"))),
    "OutboundDispatchMaterialsCollision",
  )
  queue.return_current(cid)
  let next = [6]
  assert_eq(add(next, DispatchOffer("input", None)), "")
  queue.detach(ports.work, false)
  assert_eq(queue.poll(peer), Some("original"))
  queue.lend_current(peer, cid, (_, current) => reads.push(current))
  assert_false(reads[0]())
  assert_true(reads[1]())
  assert_eq(
    add([7], DispatchOffer("other", None)),
    "OutboundDispatchBindingCollision",
  )
  assert_eq(add([8], QueryOffer), "")
  assert_eq(add([9], CancelOffer), "OutboundSiteGatewayCapacityExceeded")
  assert_eq(queue.size(), 2)
  let rejected = []
  assert_true(queue.withdraw(cid, work => rejected.push(work[0])))
  assert_eq(rejected, [6, 8])
  assert_false(reads[1]())
  assert_eq(queue.size(), 0)
  assert_eq(add([10], DispatchOffer("other", Some("new"))), "")
  queue.close()
  queue.drain(work => rejected.push(work[0]))
  assert_eq(rejected, [6, 8, 10])
  assert_eq(add([11], QueryOffer), "OutboundSiteGatewayClosed")
}

///|
test "cancel retires only its dispatch and query, retaining transfer custody and control" {
  let absent = [-1]
  let peer = [1]
  let coordinator = [2]
  let queue = GatewayQueue::new(6.0, absent, coordinator)
  let request = decode_phase_request("target", 1)
  let other = decode_phase_request("other", 1)
  let cancelled = []
  let add = fn(target, id, offer) {
    queue.add(
      Some(target),
      offer,
      {
        peer,
        work: [id],
        receive: [id],
        direct: absent,
        read: absent,
        admit: absent,
      },
      () => "control",
      _ => (),
      work => cancelled.push(work[0]),
    )
  }
  assert_eq(add(request, 1, DispatchOffer("input", None)), "")
  assert_eq(add(other, 2, DispatchOffer("other", Some("other"))), "")
  assert_eq(add(request, 3, QueryOffer), "")
  assert_eq(add(request, 4, OriginalTransfer("transfer")), "")
  assert_eq(add(request, 5, CancelOffer), "")
  assert_eq(cancelled, [1, 3])
  assert_eq(queue.size(), 3)
  assert_eq(add(request, 6, OriginalCurrent("challenge", "transfer")), "")
  assert_eq(queue.poll(peer), Some("other"))
  assert_eq(queue.poll(peer), Some("control"))
  let observations = []
  for source in [[1], peer] {
    queue.reply(
      source,
      "body",
      work => work[0] == 4,
      (work, receiver) => observations.push((work[0], receiver[0])),
      _ => (),
      (_, _, _, _, _, _) => (),
      owner => observations.push((-1, owner[0])),
    )
  }
  assert_eq(observations, [(-1, 2), (4, 4)])
  assert_true(queue.withdraw(request.dispatch_request_cid, _ => ()))
  assert_eq(queue.size(), 1)
}

///|
test "direct output loan expires on observation only, withdrawal or replacement" {
  let absent = [-1]
  let peer = [1]
  let queue = GatewayQueue::new(2.0, absent, [7])
  let request = decode_phase_request("target", 1)
  let ports : GatewayPorts[Array[Int32]] = {
    peer,
    work: [2],
    receive: [3],
    direct: [4],
    read: absent,
    admit: absent,
  }
  let add = fn(work, observe) {
    queue.add(
      Some(request),
      OutputOffer("wire", "payload", "transfer", observe),
      { ..ports, work, },
      () => "wire",
      _ => (),
      _ => (),
    )
  }
  let loans = []
  let borrow = fn() {
    queue.direct(peer, (_, transfer, observation, current) => {
      loans.push((transfer, observation, current))
      true
    })
  }
  assert_eq(add(ports.work, false), "")
  assert_eq(borrow(), 404)
  assert_eq(queue.poll(peer), Some("wire"))
  assert_eq(borrow(), 200)
  assert_true((loans[0].2)())
  assert_eq(add([5], true), "")
  assert_false((loans[0].2)())
  assert_eq(borrow(), 200)
  assert_true(loans[1].1)
  assert_true((loans[1].2)())
  assert_true(queue.withdraw(request.dispatch_request_cid, _ => ()))
  assert_eq(add([6], true), "")
  assert_false((loans[1].2)())
  assert_eq(borrow(), 200)
  assert_eq(loans[2].0, "transfer")
  queue.close()
  assert_false((loans[2].2)())
}

///|
test "late acceptance never authorizes status on a replacement and the Work precedes the Coordinator" {
  let peer = [0]
  let absent = [-1]
  let queue = GatewayQueue::new(2.0, absent, [9])
  let request = decode_phase_request("target", 1)
  let record = decode_phase_accepted(request)
  let reply = remote_dispatch_reply_json(record).unwrap()
  let status = remote_dispatch_status_json(record, None, None, None).unwrap()
  let register = fn(work, receiver) {
    queue.add(
      Some(request),
      DispatchOffer("input", None),
      {
        peer,
        work,
        receive: receiver,
        direct: absent,
        read: absent,
        admit: absent,
      },
      () => "original",
      _ => (),
      _ => (),
    )
  }
  let owners = []
  let returns = []
  let receive = fn(body) {
    queue.reply(
      peer,
      body,
      _ => false,
      (_, _) => (),
      _ => (),
      (work, operation, response, _, receiver, original) => {
        owners.push((work[0], receiver[0], original))
        returns.push(() => queue.delivery(work, operation, response, None))
      },
      receiver => owners.push((-1, receiver[0], false)),
    )
  }
  let first = [1]
  let second = [2]
  let receiver = [3]
  assert_eq(register(first, receiver), "")
  assert_eq(register([4], [3]), "OutboundObservationReceiverCollision")
  receive(reply)
  queue.detach(first, true)
  assert_eq(register(second, receiver), "")
  assert_true(returns[0]() is AwaitExecution)
  receive(status)
  receive(reply)
  assert_true(returns[1]() is AwaitExecution)
  receive(status)
  queue.detach(second, false)
  assert_eq(register([5], absent), "")
  receive(reply)
  assert_eq(owners, [
    (1, 3, true),
    (-1, 9, false),
    (2, 3, true),
    (2, 3, true),
    (5, 9, false),
  ])
}
