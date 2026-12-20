///|
extern "js" fn create_direct_sender_test_directory() -> String =
  #| () => {
  #|   const fs = process.getBuiltinModule('node:fs');
  #|   const path = process.getBuiltinModule('node:path');
  #|   const parent = fs.realpathSync(process.getBuiltinModule('node:os').tmpdir());
  #|   const directory = fs.mkdtempSync(path.join(parent, 'actql-direct-sender-'));
  #|   for (const name of ['sender.sqlite', 'receiver.sqlite']) {
  #|     fs.writeFileSync(path.join(directory, name), '', {flag: 'wx', mode: 0o600});
  #|   }
  #|   return directory;
  #| }

///|
extern "js" fn remove_direct_sender_test_directory(path : String) -> Unit = "(path) => process.getBuiltinModule('node:fs').rmSync(path, {recursive: true})"

///|
fn open_direct_sender_test_journal(
  path : String,
) -> (@sqlite.Database, @journal.Journal) {
  let database = @node.open_node_local_journal(path, true, 65536L).unwrap()
  database.begin_immediate().unwrap()
  database.initialize_local_journal_catalog().unwrap()
  database.commit().unwrap()
  let journal = @journal.borrow_pinned_transfer_journal(
    database,
    8,
    4096,
    1024L,
    max_destination_readers=4L,
  ).unwrap()
  (database, journal)
}

///|
fn direct_sender_reply(
  result : Result[
    @transfer.RemoteTransferRecord,
    NativeRemoteTransferClientIssue,
  ],
) -> Result[@http.NativeHttpResponse, @http.NativeHttpIssue] {
  result
  .map(record => @http.NativeHttpResponse::{
    status: 200,
    body: @utf8.encode(@transfer.remote_transfer_reply_json(record).unwrap()),
    headers: [],
  })
  .map_err(_ => @http.InvalidRequest)
}

///|
async fn direct_sender_cooperative_case(
  lost_commit : Bool,
  cold~ : Bool = false,
  reject_second~ : Bool = false,
) -> Unit {
  let path = create_direct_sender_test_directory()
  defer remove_direct_sender_test_directory(path)
  let (sender_database, sender) = open_direct_sender_test_journal(
    path + "/sender.sqlite",
  )
  defer (if !cold { sender_database.close_checked().unwrap() })
  let (receiver_database, receiver) = open_direct_sender_test_journal(
    path + "/receiver.sqlite",
  )
  defer receiver_database.close_checked().unwrap()
  let root = @filesystem.open_root_in_current_read_context_with_custody(
    path,
    1024,
    private_root=true,
    primitives=@node.node_local_filesystem(),
  ).unwrap()
  defer root.close().unwrap()
  let chunks = [b"alpha", b"beta"]
  let request = native_direct_request(chunks)
  let projection = @transfer.request_projection(request)
  let reads = Ref(0)
  let stops = Ref(0)
  let source = prepare_transfer_chunk_source(
    projection[6],
    projection[7],
    index => {
      reads.val += 1
      Ok(chunks[index])
    },
    () => {
      stops.val += 1
      Ok(())
    },
    () => {
      stops.val += 1
      Ok(())
    },
  ).unwrap()
  let origin = "https://retained-test.invalid"
  let (base, occurrence) = direct_destination_paths(request).unwrap()
  let base = origin + base
  let occurrence = origin + occurrence
  let trace : Array[(@http.NativeHttpMethod, String)] = []
  let cancellations = Ref(0)
  let http : NativeDirectTransferHttpExchange = async fn(call) noraise {
    @async.sleep(1)
    trace.push((call.verb, call.url))
    if call.verb == @http.Post && call.url == base {
      return direct_sender_reply(
        admit_durable_direct_destination(receiver, request, 1024L, 8L),
      )
    }
    if call.verb == @http.Put && call.url == occurrence + "/chunks/0" {
      return direct_sender_reply(
        write_durable_direct_destination_chunk(
          receiver,
          root,
          request,
          0,
          call.body,
        ).bind(_ => receiver.require(request).map_err(issue => Durable(issue))),
      )
    }
    if call.verb == @http.Put && call.url == occurrence + "/chunks/1" {
      if !lost_commit {
        return Err(@http.Transport("copy interrupted"))
      }
      return direct_sender_reply(
        write_durable_direct_destination_chunk(
          receiver,
          root,
          request,
          1,
          call.body,
        ).bind(_ => receiver.require(request).map_err(issue => Durable(issue))),
      )
    }
    if call.verb == @http.Post && call.url == occurrence + "/commit" {
      guard commit_durable_direct_destination(receiver, root, request) is Ok(_) else {
        return Err(@http.InvalidRequest)
      }
      return Err(@http.Transport("commit reply lost"))
    }
    if call.verb == @http.Get && call.url == occurrence {
      return direct_sender_reply(
        receiver.require(request).map_err(issue => Durable(issue)),
      )
    }
    if call.verb == @http.Post && call.url == base + "/receipt" {
      let observe = call.headers.any(header => {
        header.name == "actql-transfer-observe-material" && header.value == "1"
      })
      return match
        advance_direct_destination(
          receiver,
          root,
          request,
          Some(1791200000000L),
          ObserveDirectDestinationReceipt(observe),
        ) {
        Ok(DirectDestinationBody(body)) =>
          Ok({ status: 200, body, headers: [], })
        Ok(DirectDestinationReleased(body)) =>
          Ok({ status: 410, body, headers: [], })
        Err(_) => Ok({ status: 404, body: b"", headers: [], })
      }
    }
    if call.verb == @http.Post && call.url == occurrence + "/cancel" {
      cancellations.val += 1
      if cancellations.val == 1 {
        return Err(@http.Transport("cancel reply unavailable"))
      }
      return direct_sender_reply(
        cancel_durable_direct_destination(receiver, root, request),
      )
    }
    Err(@http.InvalidRequest)
  }
  let funded : Array[Int64] = []
  let send = send_durable_direct_transfer_from_source_cooperative(
    sender,
    origin,
    request,
    source,
    http,
    () => true,
    before_chunk=bytes => {
      if reject_second && !funded.is_empty() {
        return Err(Physical(@http.CapacityExceeded))
      }
      funded.push(bytes)
      Ok(())
    },
  )
  guard send is Err(failure) else {
    fail("the physical interruption was hidden")
  }
  assert_eq(reads.val, 2)
  assert_eq(stops.val, 1)
  let expected = [(@http.Post, base), (@http.Put, occurrence + "/chunks/0")]
  if reject_second {
    assert_eq(funded, [5L])
    assert_true(
      transfer_send_failure_issue(failure) is Physical(@http.CapacityExceeded),
    )
  } else {
    expected.push((@http.Put, occurrence + "/chunks/1"))
    assert_eq(funded, [5L, 4L])
  }
  if lost_commit {
    assert_true(transfer_send_failure_issue(failure) is ReconciliationRequired)
    assert_false(transfer_send_failure_cleanup_pending(failure))
    assert_true(
      @transfer.direct_transfer_progress(sender.require(request).unwrap())
      is @transfer.DirectTransferSourceSettled,
    )
    expected.push((@http.Post, occurrence + "/commit"))
    let (confirmed, receipt) = if cold {
      assert_true(sender.close())
      sender_database.close_checked().unwrap()
      let database = @node.open_node_local_journal(
        path + "/sender.sqlite",
        false,
        65536L,
      ).unwrap()
      defer database.close_checked().unwrap()
      let recovered = @journal.borrow_pinned_transfer_journal(
        database,
        8,
        4096,
        1024L,
        max_destination_readers=4L,
      ).unwrap()
      defer ignore(recovered.close())
      let record = recovered.require(request).unwrap()
      let revision = @transfer.record_revision(record)
      // The authenticated request can return after this Work has lost
      // authority. Its observation must leave the sender's revision intact.
      let current = Ref(true)
      let revoked_during_receipt : NativeDirectTransferHttpExchange = async fn(
        call,
      ) noraise {
        let reply = http(call)
        current.val = false
        reply
      }
      assert_true(
        reconcile_settled_direct_destination_receipt_cooperative(
          recovered,
          revoked_during_receipt,
          origin,
          record,
          () => current.val,
        )
        is Err(ReconciliationRequired),
      )
      assert_eq(
        @transfer.record_revision(recovered.require(request).unwrap()),
        revision,
      )
      let result = reconcile_settled_direct_destination_receipt_cooperative(
        recovered,
        http,
        origin,
        record,
        () => true,
      ).unwrap()
      assert_eq(
        @transfer.record_revision(recovered.require(request).unwrap()),
        revision + 1,
      )
      expected.push((@http.Post, base + "/receipt"))
      result
    } else {
      let confirmed = reconcile_durable_direct_transfer_from_source_cooperative(
        sender,
        origin,
        request,
        source,
        http,
        () => true,
      ).unwrap()
      expected.push((@http.Get, occurrence))
      let receipt = read_direct_destination_receipt_cooperative(
        http,
        origin,
        request,
        () => true,
      ).unwrap()
      (confirmed, receipt)
    }
    assert_true(@transfer.record_is_destination_committed(confirmed))
    let receiver_receipt = observe_committed_direct_destination_receipt(
      receiver, request,
    ).unwrap()
    assert_eq(
      @transfer.destination_receipt_cid(receipt),
      @transfer.destination_receipt_cid(receiver_receipt),
    )
    expected.push((@http.Post, base + "/receipt"))
    let current = async fn() noraise {
      observe_direct_destination_material_cooperative(http, origin, request, () => {
        true
      })
    }
    let (live, released) = current().unwrap()
    let receipt_cid = @transfer.destination_receipt_cid(receipt)
    assert_eq(@transfer.destination_receipt_cid(live), receipt_cid)
    assert_false(released)
    let cleanup = recover_durable_direct_destination_cleanup(
      receiver, root, request, receipt_cid,
    ).unwrap()
    assert_true(reclaim_durable_destination_material(cleanup).unwrap())
    let (retired, released) = current().unwrap()
    assert_eq(@transfer.destination_receipt_cid(retired), receipt_cid)
    assert_true(released)
    expected.push((@http.Post, base + "/receipt"))
    expected.push((@http.Post, base + "/receipt"))
    if !cold {
      assert_true(
        reconcile_settled_direct_destination_receipt_cooperative(
          sender,
          http,
          origin,
          confirmed,
          () => true,
          require_live=true,
        )
        is Err(ReconciliationRequired),
      )
      expected.push((@http.Post, base + "/receipt"))
    }
  } else {
    assert_true(transfer_send_failure_cleanup_pending(failure))
    assert_true(retry_transfer_send_failure_cleanup_cooperative(failure))
    assert_false(transfer_send_failure_cleanup_pending(failure))
    assert_true(
      @transfer.direct_transfer_cleanup_confirmed(
        sender.require(request).unwrap(),
      ),
    )
    assert_true(
      @transfer.direct_transfer_cleanup_confirmed(
        receiver.require(request).unwrap(),
      ),
    )
    expected.push((@http.Post, occurrence + "/cancel"))
    expected.push((@http.Post, occurrence + "/cancel"))
  }
  assert_eq(trace, expected)
  assert_eq(reads.val, 2)
  assert_eq(stops.val, 1)
  if !cold {
    assert_true(sender.close())
  }
  assert_true(receiver.close())
}

///|
async test "cooperative direct sender reconciles a lost commit by exact GET" {
  direct_sender_cooperative_case(true)
}

///|
async test "cooperative direct sender retries cancellation without copying again" {
  direct_sender_cooperative_case(false)
}

///|
async test "cooperative direct sender restores the settled occurrence without opening the source" {
  direct_sender_cooperative_case(true, cold=true)
}

///|
async test "cooperative direct sender funds each verified chunk before upload" {
  direct_sender_cooperative_case(false, reject_second=true)
}
