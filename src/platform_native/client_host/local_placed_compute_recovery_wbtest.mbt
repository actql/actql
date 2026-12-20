///|
async test "placed File compute queries its original attempt without resending" {
  let cid = "sha256:" + "a".repeat(64)
  let request = @remote_site.prepare_dispatch_request(
    "coordinator-a", cid, "task-a", 1, "dispatch-a", "site-a", 4, cid, "local", "local/1",
    "strategy/1", cid, cid, cid, cid, cid,
  ).unwrap()
  let identity = @remote_site.dispatch_request_identity(request)
  let site = @site.create_site("site-a", 4, cid, 4, 4, 1048576L, 1048576L).unwrap()
  let journal = @remote_site.create_site_dispatch_journal(
    site, "actql-remote-site/0.1",
  ).unwrap()
  let (_, record) = @remote_site.commit_dispatch_acceptance(
    @remote_site.prepare_dispatch_acceptance(journal, request).unwrap(),
    true,
  ).unwrap()
  let reply_body = @remote_site.remote_dispatch_reply_json(record).unwrap()
  let reply = @remote_site.admit_remote_dispatch_response_json(
    reply_body,
    request,
    @remote_site.DispatchReply,
  ).unwrap()
  let status_body = @remote_site.remote_dispatch_status_json(
    record,
    None,
    None,
    None,
  ).unwrap()
  let status = @remote_site.admit_remote_dispatch_response_json(
    status_body,
    request,
    @remote_site.StatusReply,
  ).unwrap()
  let calls : Array[String] = []
  let live = Ref(true)
  let lose_response = Ref(false)
  let stop_during_send = Ref(false)
  let observe_reply = Ref(Some(status))
  let run = async fn(body : String?) noraise {
    await_original_placed_file_compute(
      request,
      body,
      () => live.val,
      () => {
        calls.push("begin")
        Ok(())
      },
      async fn(wire : String) noraise {
        @async.pause()
        calls.push(wire)
        if stop_during_send.val {
          live.val = false
        }
        if lose_response.val {
          None
        } else {
          Some(reply)
        }
      },
      async fn(selected : @remote_site.DispatchRequest) noraise {
        @async.pause()
        calls.push(@remote_site.dispatch_request_identity(selected))
        observe_reply.val
      },
      response => {
        @remote_site.remote_dispatch_response_kind(response)
        is @remote_site.StatusReply
      },
    )
  }
  assert_true(
    run(Some("original")) is Ok(Some(value)) && physical_equal(value, reply),
  )
  assert_eq(calls, ["begin", "original"])
  calls.clear()
  lose_response.val = true
  assert_true(
    run(Some("original")) is Ok(Some(value)) && physical_equal(value, status),
  )
  assert_eq(calls, ["begin", "original", identity])
  calls.clear()
  assert_true(run(None) is Ok(Some(value)) && physical_equal(value, status))
  assert_eq(calls, [identity])
  calls.clear()
  observe_reply.val = None
  assert_true(run(Some("original")) is Ok(None))
  observe_reply.val = Some(status)
  assert_true(run(None) is Ok(Some(value)) && physical_equal(value, status))
  assert_eq(calls, ["begin", "original", identity, identity])
  calls.clear()
  observe_reply.val = Some(reply)
  assert_true(run(None) is Ok(None))
  assert_eq(calls, [identity])
  calls.clear()
  stop_during_send.val = true
  assert_true(run(Some("original")) is Err(Placement(@local.TaskNotCurrent)))
  assert_eq(calls, ["begin", "original"])
}

///|
test "placed File waits for evidence only while the exact attempt remains usable" {
  let cid = "sha256:" + "a".repeat(64)
  let request = @remote_site.prepare_dispatch_request(
    "coordinator-a", cid, "task-a", 1, "dispatch-a", "site-a", 4, cid, "local", "local/1",
    "strategy/1", cid, cid, cid, cid, cid,
  ).unwrap()
  let coordinator = @remote_site.create_coordinator_dispatch_journal(
    "coordinator-a",
  ).unwrap()
  let (_, saved) = @remote_site.commit_coordinator_dispatch_intent(
    @remote_site.prepare_coordinator_dispatch_intent(coordinator, request).unwrap(),
    true,
  ).unwrap()
  let site = @site.create_site("site-a", 4, cid, 4, 4, 1048576L, 1048576L).unwrap()
  let journal = @remote_site.create_site_dispatch_journal(
    site, "actql-remote-site/0.1",
  ).unwrap()
  let (_, record) = @remote_site.commit_dispatch_acceptance(
    @remote_site.prepare_dispatch_acceptance(journal, request).unwrap(),
    true,
  ).unwrap()
  let accept = fn() {
    let response = @remote_site.admit_remote_dispatch_response_json(
      @remote_site.remote_dispatch_status_json(record, None, None, None).unwrap(),
      request,
      @remote_site.StatusReply,
    ).unwrap()
    @remote_site.commit_coordinator_dispatch_transition(
      @remote_site.prepare_coordinator_response_observation(saved, response).unwrap(),
      true,
    ).unwrap()
    NativePlacedFileObservation::{ record: saved, response, }
  }
  let active = accept()
  assert_true(confirmed_placed_file_output(request, None) is Ok(None))
  assert_true(confirmed_placed_file_output(request, Some(active)) is Ok(None))
  let other_attempt = @remote_site.prepare_dispatch_request(
    "coordinator-a", cid, "task-a", 2, "dispatch-b", "site-a", 4, cid, "local", "local/1",
    "strategy/1", cid, cid, cid, cid, cid,
  ).unwrap()
  assert_true(
    confirmed_placed_file_output(other_attempt, Some(active))
    is Err(DispatchUnconfirmed),
  )

  @remote_site.commit_dispatch_transition(
    @remote_site.prepare_confirm_execution_cancelled(record).unwrap(),
    true,
  ).unwrap()
  let cancelled = accept()
  assert_true(
    confirmed_placed_file_output(request, Some(cancelled))
    is Err(DispatchUnavailable({ execution: Some(ExecutionCancelled), .. })),
  )
  assert_true(
    confirmed_placed_file_output(request, Some(active))
    is Err(DispatchUnavailable({ execution: Some(ExecutionCancelled), .. })),
  )
}

///|
async test "placed File observes the original Transfer until its receipt is available" {
  let transfer : NativePlacedFileTransferGate[String] = {
    state: TransferNotStarted,
    started: false,
    release_input: None,
  }
  let starts = Ref(0)
  let observations = Ref(0)
  let returned = Ref(0)
  let read_receipt = async fn() noraise {
    @async.pause()
    observations.val += 1
    if returned.val != 0 {
      return Err(TransferUnavailable)
    }
    if observations.val == 1 {
      Ok(None)
    } else {
      Ok(Some("original receipt"))
    }
  }
  let begin = async fn() noraise {
    @async.pause()
    starts.val += 1
    transfer.begin_input_loan(() => returned.val += 1)
    Ok(TransferWaiting(read_receipt))
  }
  assert_true(transfer.advance(begin) is Ok(None))
  assert_eq(observations.val, 0)
  assert_eq(returned.val, 0)
  assert_true(transfer.advance(begin) is Ok(None))
  assert_eq(returned.val, 0)
  assert_true(transfer.advance(begin) is Ok(Some("original receipt")))
  assert_eq(returned.val, 0)
  transfer.return_input_loan()
  assert_eq(returned.val, 1)
  assert_true(transfer.advance(begin) is Err(TransferUnavailable))
  assert_eq(starts.val, 1)
  assert_eq(observations.val, 2)
  assert_true(transfer.reclaim_input(() => true))
  assert_eq(returned.val, 1)
}

///|
async test "placed File keeps the failed Transfer input until the original stop is confirmed" {
  let transfer : NativePlacedFileTransferGate[String] = {
    state: TransferNotStarted,
    started: false,
    release_input: None,
  }
  let starts = Ref(0)
  let returned = Ref(0)
  let begin = async fn() noraise {
    @async.pause()
    starts.val += 1
    transfer.begin_input_loan(() => returned.val += 1)
    Ok(
      TransferWaiting(async fn() noraise {
        @async.pause()
        Err(DispatchUnconfirmed)
      }),
    )
  }
  assert_true(transfer.advance(begin) is Ok(None))
  assert_true(transfer.advance(begin) is Err(DispatchUnconfirmed))
  assert_false(transfer.reclaim_input(() => false))
  assert_eq(returned.val, 0)
  assert_true(transfer.advance(begin) is Err(TransferUnavailable))
  assert_eq(starts.val, 1)
  assert_true(transfer.reclaim_input(() => true))
  assert_eq(returned.val, 1)
}
