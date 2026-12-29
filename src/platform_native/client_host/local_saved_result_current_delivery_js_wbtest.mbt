///|
#cfg(target="js")
async fn with_named_result_delivery_store(
  verify : async (
    NativeLocalJournalCapture,
    @publication_store.Store,
    NativeLocalStoreOperation,
    String,
    String,
  ) -> Unit,
  payload_capacity~ : Int64 = 65536L,
  read_retained_limit? : Int64,
  store_filesystem~ : @filesystem.LocalRootPrimitives = @node_filesystem.node_local_filesystem(),
) -> Unit {
  let (_, _, prepared) = source_policy_preparation()
  let connection = "actql-remote-host"
  let (capture, close, scope, wire) = open_source_policy_https_test(
    prepared,
    read=Some((connection, "result/answer")),
    read_retained_limit?,
  )
  defer close()
  let authority = "sha256:" + @sha.hex(b"current-result-store")
  let runtime = local_runtime_empty(None)
  runtime.ready = true
  defer runtime.close().unwrap()
  let host = capture.original_host().unwrap()
  let retained_runtime = host.packaged_runtime
  host.packaged_runtime = Some({
    current: runtime,
    installed_assets: (
      @host.client_local_product_assets(),
      native_values_work_test_installed_contracts(),
    ),
    files: [],
    pair: None,
    principal: "operator",
    connection,
    scope,
  })
  defer {
    host.packaged_runtime = retained_runtime
  }
  let parent = host.session.parent
  let name = @host.client_local_publication_results_directory()
  let owner = match parent.inspect_directory(name).unwrap() {
    Some(owner) => owner
    None => parent.create_directory(name).unwrap()
  }
  let route = prepare_native_local_original_store_operation(
    capture,
    runtime,
    PinnedJournal,
  ).unwrap()
  defer route.close_checked().unwrap()
  let store = capture
    .with_original_read(_ => {
      route.activate().unwrap()
      @publication_store.open_original_local_store_with_custody(
        CombinedJournal(route.combined_journal_original().unwrap()),
        Some(route.sqlite_original().unwrap()),
        host.session.parent_path + "/" + name,
        authority,
        payload_capacity,
        8L,
        payload_capacity,
        root_ownership=Some(owner),
        root_primitives=store_filesystem,
      ).unwrap()
    })
    .unwrap()
  defer assert_true(store.close().unwrap())
  verify(capture, store, route, authority, wire)
}

///|
#cfg(target="js")
async test "a named Result delivery finishes its admitted lease and the next Read uses the current Account" {
  with_named_result_delivery_store(verify_delivery_with_current_account)
}

///|
#cfg(target="js")
async test "the original Model Read returns before its physical response" {
  with_named_result_delivery_store((capture, _, _, _, _) => {
    let yield_read = @async.Semaphore::Semaphore(1, initial_value=0)
    let entered = @async.Semaphore::Semaphore(1, initial_value=0)
    let receive_model = @async.Semaphore::Semaphore(1, initial_value=0)
    let metadata = capture.lend_original_read_metadata().unwrap()
    @async.with_task_group(group => {
      let work = group.spawn(() => {
        capture.with_original_read_async(
          async fn(host) noraise {
            guard capture.async_read is Some(read) &&
              capture.original_resources is Some(original) else {
              return false
            }
            entered.release()
            yield_read.acquire()
            guard capture.return_async_model_read(original, host, read) is Ok(_) else {
              return false
            }
            receive_model.acquire()
            capture.enter_returned_async_model_read(read) is Ok(current) &&
            physical_equal(current, host)
          },
          retained_metadata=metadata,
        )
      })
      entered.acquire()
      assert_true(capture.original_read_is_entered())
      let waiter = group.spawn(() => {
        capture.wait_for_original_read_return(() => true)
      })
      yield_read.release()
      assert_true(waiter.wait() is Ok(_))
      assert_true(capture.with_original_read(_ => ()) is Ok(_))
      receive_model.release()
      assert_true(work.wait() is Ok(true))
    })
    assert_true(capture.return_original_read_metadata(metadata))
  })
}

///|
#cfg(target="js")
async test "failed Read return and Journal replacement refuse without another notification" {
  with_named_result_delivery_store((capture, _, route, _, _) => {
    let entered = @async.Semaphore::Semaphore(1, initial_value=0)
    let release = @async.Semaphore::Semaphore(1, initial_value=0)
    @async.with_task_group(group => {
      let read = group.spawn(() => {
        capture.with_original_read_async(async fn(_) noraise {
          entered.release()
          release.acquire()
        })
      })
      entered.acquire()
      assert_true(capture.original_read_is_entered())
      assert_true(
        capture.wait_for_original_read_return(() => false, abort=() => {
          Some(Closed)
        })
        is Err(Closed),
      )
      let waiting = @async.Semaphore::Semaphore(1, initial_value=0)
      let waiter = group.spawn(() => {
        waiting.release()
        capture.wait_for_original_read_return(() => true)
      })
      waiting.acquire()
      let receiver = route.receiver
      let original = capture.original_resources.unwrap()
      let ready = receiver.ready
      let issue = NativeLocalStoreOperationIssue::StoreOperationCapture(
        CustodyLost,
      )
      ignore(receiver.interrupt_business(original, issue))
      assert_true(waiter.wait() is Err(CustodyLost))
      assert_true(capture.original_read_is_entered())
      assert_true(
        capture.wait_for_original_read_return(() => true) is Err(CustodyLost),
      )
      receiver.primary = None
      receiver.ready = ready
      original.interrupted = false
      capture.read_operation_issue = None
      release.release()
      assert_true(read.wait() is Ok(_))
    })
  })
}

///|
#cfg(target="js")
async fn verify_delivery_with_current_account(
  capture : NativeLocalJournalCapture,
  store : @publication_store.Store,
  route : NativeLocalStoreOperation,
  authority : String,
  wire : String,
) -> Unit {
  let (evidence, request) = saved_result_chunk_inputs(capture, store, authority)
  let (_, material) = saved_result_chunk_ports(store, evidence, request)
  let account = Ref(
    @utf8.encode(wire.replace(old="\"delegate\"", new="\"allow\"")),
  )
  let admit = () => {
    capture
    .with_original_read(_ => {
      capture.admit_configured_https_result_read_in_original_read(
        request.principal_id,
        account.val,
        request.result_name,
      )
    })
    .unwrap()
  }
  admit().unwrap() |> ignore
  let copied_selection = {
    ..evidence.selected,
    result_name: request.result_name,
  }
  assert_false(physical_equal(copied_selection, evidence.selected))
  assert_true(
    (material.open)(copied_selection, request.format, evidence)
    is Err(SavedResultNativeStore(@publication_store.StateCollision)),
  )
  assert_false(route.pending_scope().unwrap())
  let framed_request = { ..request, chunk_bytes: 4096, }
  let (_, framed_material) = saved_result_chunk_ports(
    store, evidence, framed_request,
  )
  let framed = (framed_material.open)(
    evidence.selected,
    framed_request.format,
    evidence,
  ).unwrap()
  let frame = (framed.read)(0L, framed_request.chunk_bytes).unwrap().unwrap()
  assert_eq(frame.rows, 3L)
  assert_eq(frame.bytes, b"{\"n\":1}\n{\"n\":2}\n{\"n\":3}\n")
  assert_true((framed.read)(24L, framed_request.chunk_bytes).unwrap() is None)
  (framed.release)().unwrap()
  assert_false(route.pending_scope().unwrap())
  let lease = (material.open)(evidence.selected, request.format, evidence).unwrap()
  let prefix = (lease.read)(0L, 4).unwrap().unwrap()
  assert_eq(prefix.bytes, b"{\"n\"")
  // Only the named Result permission changes. The same Run stays readable.
  account.val = @utf8.encode(wire.replace(old="\"delegate\"", new="\"deny\""))
  capture
  .with_original_read(_ => {
    capture.admit_configured_https_run_read_in_original_read(
      request.principal_id,
      account.val,
    )
  })
  .unwrap()
  .unwrap()
  |> ignore
  let received = StringBuilder()
  received.write_string(@utf8.decode(prefix.bytes))
  let mut rows = prefix.rows
  let mut offset = prefix.bytes.length().to_int64()
  while (lease.read)(offset, 4).unwrap() is Some(chunk) {
    assert_true(chunk.bytes.length() > 0 && chunk.bytes.length() <= 4)
    received.write_string(@utf8.decode(chunk.bytes))
    rows += chunk.rows
    offset += chunk.bytes.length().to_int64()
  }
  assert_eq(received.to_string(), "{\"n\":1}\n{\"n\":2}\n{\"n\":3}\n")
  assert_eq(rows, 3L)
  (lease.release)().unwrap()
  assert_false(route.pending_scope().unwrap())
  assert_true(admit() is Err(RunReadDenied))
  assert_false(route.pending_scope().unwrap())
}

///|
#cfg(target="js")
async test "equal saved Results keep independent physical Reads through return" {
  let select = (
    capture : NativeLocalJournalCapture,
    store : @publication_store.Store,
    authority : String,
    wire : String,
  ) => {
    let (evidence, base) = saved_result_chunk_inputs(capture, store, authority)
    let request = { ..base, chunk_bytes: 32, }
    capture
    .with_original_read(_ => {
      capture.admit_configured_https_result_read_in_original_read(
        request.principal_id,
        @utf8.encode(wire.replace(old="\"delegate\"", new="\"allow\"")),
        request.result_name,
      )
    })
    .unwrap()
    .unwrap()
    |> ignore
    let (_, material) = saved_result_chunk_ports(store, evidence, request)
    (evidence, material)
  }
  let expected = b"{\"n\":1}\n{\"n\":2}\n{\"n\":3}\n"
  with_named_result_delivery_store((
    kept_capture,
    kept_store,
    kept_route,
    authority,
    wire,
  ) => {
    let (kept, kept_port) = select(kept_capture, kept_store, authority, wire)
    let kept_read = kept_route.receiver.original.unwrap()
    let kept_initial = kept_route.receiver.delivery_preparation_bytes
    let kept_lease = (kept_port.open)(kept.selected, "jsonl", kept).unwrap()
    defer @async.protect_from_cancel(() => {
      (kept_lease.release)().unwrap()
      assert_false(kept_route.pending_scope().unwrap())
    })
    let prefix = (kept_lease.read)(0L, 4).unwrap().unwrap()
    assert_true(prefix.bytes[:] == expected[:4])
    let kept_reserved = kept_route.receiver.delivery_preparation_bytes
    assert_true(kept_reserved > kept_initial)

    with_named_result_delivery_store((
      other_capture,
      other_store,
      other_route,
      authority,
      wire,
    ) => {
      let (other, other_port) = select(
        other_capture, other_store, authority, wire,
      )
      assert_false(
        physical_equal(other_route.receiver.original.unwrap(), kept_read),
      )
      assert_eq(
        other.selected.result_artifact_cid,
        kept.selected.result_artifact_cid,
      )
      assert_eq(
        other.selected.material_generation_cid,
        kept.selected.material_generation_cid,
      )
      assert_eq(other.selected.physical_sha256, kept.selected.physical_sha256)
      let other_initial = other_route.receiver.delivery_preparation_bytes
      assert_true(
        (other_port.open)(kept.selected, "jsonl", kept)
        is Err(SavedResultNativeBinding(Adoption(OriginalResourceScopePending))),
      )
      assert_eq(other_route.receiver.delivery_preparation_bytes, other_initial)
      assert_eq(kept_route.receiver.delivery_preparation_bytes, kept_reserved)
      assert_false(other_route.pending_scope().unwrap())
      assert_false(kept_route.pending_scope().unwrap())

      let other_lease = (other_port.open)(other.selected, "jsonl", other).unwrap()
      defer @async.protect_from_cancel(() => {
        (other_lease.release)().unwrap()
        assert_false(other_route.pending_scope().unwrap())
      })
      let other_prefix = (other_lease.read)(0L, 4).unwrap().unwrap()
      assert_eq(other_prefix.bytes, prefix.bytes)
      assert_true(
        other_route.receiver.delivery_preparation_bytes > other_initial,
      )
    })

    // The nested fixture has returned its Reader, Store, and original Host Read.
    assert_eq(kept_route.receiver.delivery_preparation_bytes, kept_reserved)
    assert_true(
      physical_equal(kept_route.receiver.original.unwrap(), kept_read),
    )
    let remainder = (kept_lease.read)(4L, 32).unwrap().unwrap()
    assert_true(remainder.bytes[:] == expected[4:])
    assert_eq(prefix.rows + remainder.rows, 3L)
    assert_true(
      (kept_lease.read)(expected.length().to_int64(), 32).unwrap() is None,
    )
  })
}

///|
#cfg(target="js")
async test "saved Result frames preserve an oversized UTF-8 row on its original Store lease" {
  with_named_result_delivery_store((capture, store, route, authority, wire) => {
    let (evidence, base_request) = saved_result_chunk_inputs(
      capture,
      store,
      authority,
      field="id",
      field_type="text",
      rows=[
        "{\"id\":\"1\"}", "{\"id\":\"2\"}", "{\"id\":\"界界界界界\"}", "{\"id\":\"4\"}",
      ],
    )
    let request = { ..base_request, chunk_bytes: 22, }
    capture
    .with_original_read(_ => {
      capture.admit_configured_https_result_read_in_original_read(
        request.principal_id,
        @utf8.encode(wire.replace(old="\"delegate\"", new="\"allow\"")),
        request.result_name,
      )
    })
    .unwrap()
    .unwrap()
    |> ignore
    let (_, material) = saved_result_chunk_ports(store, evidence, request)
    let lease = (material.open)(evidence.selected, request.format, evidence).unwrap()
    let first = (lease.read)(0L, 22).unwrap().unwrap()
    assert_eq(first.bytes, b"{\"id\":\"1\"}\n{\"id\":\"2\"}\n")
    assert_eq(first.rows, 2L)
    let prefix_workspace = route.receiver.delivery_preparation_bytes
    assert_true(prefix_workspace > 0L)
    let bytes = Buffer(capacity=58)
    bytes.write_bytesview(first.bytes[:])
    let mut rows = first.rows
    while (lease.read)(bytes.length().to_int64(), 22).unwrap() is Some(frame) {
      assert_true(frame.bytes.length() > 0 && frame.bytes.length() <= 22)
      bytes.write_bytesview(frame.bytes[:])
      rows += frame.rows
    }
    let expected = "{\"id\":\"1\"}\n{\"id\":\"2\"}\n{\"id\":\"界界界界界\"}\n{\"id\":\"4\"}\n"
    assert_eq(bytes.to_bytes(), @utf8.encode(expected))
    assert_eq(bytes.length(), 58)
    assert_eq(rows, 4L)
    assert_true(route.receiver.delivery_preparation_bytes > prefix_workspace)
    (lease.release)().unwrap()
    assert_false(route.pending_scope().unwrap())
  })
}

///|
#cfg(target="js")
async test "saved Result grows the same physical Read above one and sixteen MiB" {
  let mib = 1048576
  with_named_result_delivery_store(
    (capture, store, route, authority, wire) => {
      let first = "{\"n\":\"" + "a".repeat(mib) + "\"}"
      let second = "{\"n\":\"" + "b".repeat(16 * mib) + "\"}"
      let expected = @utf8.encode(first + "\n" + second + "\n")
      let (evidence, base) = saved_result_chunk_inputs(
        capture,
        store,
        authority,
        field_type="text",
        max_body_bytes=expected.length() + 1,
        rows=[first, second],
      )
      let request = {
        ..base,
        chunk_bytes: 65536,
        max_output_bytes: Some(expected.length().to_int64()),
      }
      capture
      .with_original_read(_ => {
        capture.admit_configured_https_result_read_in_original_read(
          request.principal_id,
          @utf8.encode(wire.replace(old="\"delegate\"", new="\"allow\"")),
          request.result_name,
        )
      })
      .unwrap()
      .unwrap()
      |> ignore
      let (_, port) = saved_result_chunk_ports(
        store,
        evidence,
        request,
        max_row_bytes=second.length() + 1,
      )
      let lease = (port.open)(evidence.selected, request.format, evidence).unwrap()
      defer @async.protect_from_cancel(() => {
        (lease.release)().unwrap()
        assert_false(route.pending_scope().unwrap())
      })
      let original = route.receiver.original.unwrap()
      let mut offset = 0
      let mut rows = 0L
      while true {
        let chunk = match (lease.read)(offset.to_int64(), request.chunk_bytes) {
          Ok(Some(chunk)) => chunk
          Ok(None) => break
          Err(issue) => {
            let reason = match issue {
              SavedResultNativeStore(@publication_store.Delivery(issue)) =>
                @debug.to_string(issue)
              SavedResultNativeStore(@publication_store.RowFrame(issue)) =>
                @debug.to_string(issue)
              SavedResultNativeStore(@publication_store.Database(_)) =>
                "Store workspace or physical read refused"
              _ => "Saved Result read refused"
            }
            fail(reason + " at byte " + offset.to_string())
          }
        }
        let end = offset + chunk.bytes.length()
        assert_true(end > offset && end <= expected.length())
        assert_true(chunk.bytes[:] == expected[offset:end])
        offset = end
        rows += chunk.rows
        assert_true(physical_equal(route.receiver.original.unwrap(), original))
      }
      assert_eq(rows, 2L)
      assert_eq(offset, expected.length())
    },
    payload_capacity=18L * 1048576L,
  )
}

///|
#cfg(target="js")
async test "saved Result reserves its original delivery workspace exactly before opening a Reader" {
  let mib = 1048576L
  let frame = 262144
  let schema = "{\"n\":{\"nullable\":false,\"type\":\"integer\"}}"
  let payload_bytes = 25
  let expected = b"{\"n\":1}\n{\"n\":2}\n{\"n\":3}\n"
  let (quote, _, _) = native_local_result_delivery_preparation_capacity(
    payload_bytes,
    frame,
    schema.length() + 1,
    32,
  ).unwrap()
  // The fixture reserves one MiB for the bootstrap and one for its consumer
  // before the first delivery quote. Its execution limit is independent.
  for shortage in [0L, 1L] {
    let observing = Ref(false)
    let opened = Ref(0)
    let reads = Ref(0)
    let returned = Ref(0)
    let descriptor = Ref(None)
    let filesystem = @node_filesystem.node_local_filesystem()
    let store_filesystem : @filesystem.LocalRootPrimitives = {
      ..filesystem,
      open_read: path => {
        (filesystem.open_read)(path).map(fd => {
          if observing.val && path.contains("/payload-") {
            opened.val += 1
            descriptor.val = Some(fd)
          }
          fd
        })
      },
      read_at: (fd, offset, length) => {
        if descriptor.val == Some(fd) {
          reads.val += 1
        }
        (filesystem.read_at)(fd, offset, length)
      },
      close: fd => {
        (filesystem.close)(fd).map(_ => {
          if descriptor.val == Some(fd) {
            returned.val += 1
            descriptor.val = None
          }
        })
      },
    }
    with_named_result_delivery_store(
      (capture, store, route, authority, wire) => {
        let (evidence, base) = saved_result_chunk_inputs(
          capture, store, authority,
        )
        assert_eq(evidence.schema, schema)
        assert_eq(evidence.selected.byte_count, payload_bytes.to_int64())
        let request = { ..base, chunk_bytes: frame, }
        capture
        .with_original_read(_ => {
          capture.admit_configured_https_result_read_in_original_read(
            request.principal_id,
            @utf8.encode(wire.replace(old="\"delegate\"", new="\"allow\"")),
            request.result_name,
          )
        })
        .unwrap()
        .unwrap()
        |> ignore
        let (_, port) = saved_result_chunk_ports(store, evidence, request)
        let original = route.receiver.original.unwrap()
        assert_eq(route.receiver.delivery_preparation_bytes, 0L)
        observing.val = true
        let result = (port.open)(evidence.selected, request.format, evidence)
        if shortage == 1L {
          assert_true(
            result is Err(SavedResultNativeStore(OperationRouting(_, _))),
          )
          assert_true(
            route.receiver.primary
            is Some(
              StoreOperationResources(
                @arena.Read(
                  @arena.Domain(Accounting(Resource(RetentionLimit)))
                  | @arena.Read(@resources.Resource(@resources.RetentionLimit)),
                ),
              ),
            ),
          )
          assert_true(route.pending_scope().unwrap())
          assert_true(store.reconcile_original_return().unwrap())
          assert_false(store.reconcile_original_return().unwrap())
          assert_eq((opened.val, reads.val, returned.val), (0, 0, 0))
          assert_false(route.pending_scope().unwrap())
        } else {
          let lease = result.unwrap()
          defer @async.protect_from_cancel(() => {
            (lease.release)().unwrap()
            assert_eq((opened.val, returned.val), (1, 1))
            assert_false(route.pending_scope().unwrap())
          })
          assert_eq((opened.val, reads.val), (1, 0))
          let prefix = (lease.read)(0L, 4).unwrap().unwrap()
          assert_true(
            (port.open)(evidence.selected, request.format, evidence)
            is Err(SavedResultNativeStore(@publication_store.CleanupPending)),
          )
          assert_eq(opened.val, 1)
          let suffix = (lease.read)(4L, 32).unwrap().unwrap()
          assert_true(prefix.bytes[:] == expected[:4])
          assert_true(suffix.bytes[:] == expected[4:])
          assert_eq(prefix.rows + suffix.rows, 3L)
          assert_true(
            (lease.read)(expected.length().to_int64(), 32).unwrap() is None,
          )
          assert_true(reads.val > 0)
        }
        assert_eq(route.receiver.delivery_preparation_bytes, quote)
        assert_true(physical_equal(route.receiver.original.unwrap(), original))
      },
      read_retained_limit=2L * mib + quote - shortage,
      store_filesystem~,
    )
  }
}

///|
#cfg(target="js")
async test "same-size saved Result rows fund their observed structure before serialization" {
  let dense_value = "[" + Array::make(65536, "0").join(",") + "]"
  let escaped = "x\\\"[{},]"
  let text_units = dense_value.length() - 2
  let text_value = "\"" +
    escaped.repeat(text_units / escaped.length()) +
    "x".repeat(text_units % escaped.length()) +
    "\""
  let to_row = value => "{\"n\":{\"$json\":" + value + "}}"
  let dense = to_row(dense_value)
  let text = to_row(text_value)
  let malformed = to_row("\"\\ud800" + "x".repeat(text_units - 6) + "\"")
  assert_eq(dense.length(), text.length())
  assert_eq(text.length(), malformed.length())
  let frame = 1024
  let row_limit = dense.length() + 1
  let body = @publication.durable_result_row_limits(row_limit, 8)
  let limits : @source.ParseLimits = {
    max_input_bytes: body.wire_bytes,
    max_nodes: body.nodes,
    max_depth: body.depth,
  }
  let (dense_shape, _) = @source.preflight_json_source_with_width(
    dense,
    limits,
    data_keys=true,
  ).unwrap()
  let (text_shape, _) = @source.preflight_json_source_with_width(
    text,
    limits,
    data_keys=true,
  ).unwrap()
  assert_eq(text_shape.input_bytes, dense_shape.input_bytes)
  assert_true(text_shape.node_upper < 10 && dense_shape.node_upper > 65536)
  let (dense_cost, _, _) = @local.saved_result_observed_text_cost(
    dense_shape, limits,
  ).unwrap()
  let (text_cost, _, _) = @local.saved_result_observed_text_cost(
    text_shape, limits,
  ).unwrap()
  assert_true(text_cost < dense_cost)
  let construction = @local.result_read_frame_cost(row_limit, frame).unwrap() +
    dense_cost

  let select = (
    capture : NativeLocalJournalCapture,
    store : @publication_store.Store,
    authority : String,
    wire : String,
    row : String,
  ) => {
    let (evidence, base) = saved_result_chunk_inputs(
      capture,
      store,
      authority,
      field_type="json",
      max_body_bytes=row_limit + 1,
      rows=[row],
    )
    let request = { ..base, chunk_bytes: frame, }
    capture
    .with_original_read(_ => {
      capture.admit_configured_https_result_read_in_original_read(
        request.principal_id,
        @utf8.encode(wire.replace(old="\"delegate\"", new="\"allow\"")),
        request.result_name,
      )
    })
    .unwrap()
    .unwrap()
    |> ignore
    let (_, port) = saved_result_chunk_ports(
      store,
      evidence,
      request,
      max_row_bytes=row_limit,
    )
    (port.open)(evidence.selected, request.format, evidence).unwrap()
  }
  let retained = (route : NativeLocalStoreOperation) => {
    let original = route.receiver.original.unwrap()
    // The standard fixture starts this Read with 1 MiB of bootstrap and 1 MiB
    // of consumer retention. Hold the original metadata and opening quote too.
    2L * 1048576L +
    original.metadata_retained() +
    route.receiver.delivery_preparation_bytes +
    route.receiver.publication_preparation_bytes
  }
  let observed_base = Ref(0L)
  with_named_result_delivery_store(
    (capture, store, route, authority, wire) => {
      let lease = select(capture, store, authority, wire, dense)
      observed_base.val = retained(route)
      (lease.release)().unwrap()
      assert_false(route.pending_scope().unwrap())
    },
    payload_capacity=1048576L,
  )

  for (row, shortage) in [(dense, 0L), (text, 1L), (dense, 1L), (malformed, 0L)] {
    with_named_result_delivery_store(
      (capture, store, route, authority, wire) => {
        let lease = select(capture, store, authority, wire, row)
        defer @async.protect_from_cancel(() => {
          (lease.release)().unwrap()
          assert_false(route.pending_scope().unwrap())
        })
        assert_eq(retained(route), observed_base.val)
        let original = route.receiver.original.unwrap()
        if shortage == 1L && row == dense {
          assert_true(
            (lease.read)(0L, frame)
            is Err(SavedResultNativeStore(OperationRouting(_, _))),
          )
          assert_true(
            route.receiver.primary
            is Some(
              StoreOperationResources(
                @arena.Read(@arena.Domain(Accounting(Resource(RetentionLimit)))),
              ),
            ),
          )
          assert_true(route.pending_scope().unwrap())
        } else if row == malformed {
          assert_true(
            (lease.read)(0L, frame)
            is Err(
              SavedResultNativeStore(
                @publication_store.Delivery(
                  @publication.DeliverySerializationInvalidRow,
                ),
              ),
            ),
          )
        } else {
          let expected = @utf8.encode(row + "\n")
          let mut offset = 0
          let mut rows = 0L
          while (lease.read)(offset.to_int64(), frame).unwrap() is Some(chunk) {
            let end = offset + chunk.bytes.length()
            assert_true(end > offset && end <= expected.length())
            assert_true(chunk.bytes[:] == expected[offset:end])
            if offset == 0 {
              assert_true(
                (lease.read)(0L, frame)
                is Err(
                  SavedResultNativeStore(@publication_store.StateCollision),
                ),
              )
              assert_false(route.pending_scope().unwrap())
            }
            rows += chunk.rows
            offset = end
          }
          assert_eq(offset, expected.length())
          assert_eq(rows, 1L)
        }
        assert_true(physical_equal(route.receiver.original.unwrap(), original))
      },
      payload_capacity=1048576L,
      read_retained_limit=observed_base.val + construction - shortage,
    )
  }
}

///|
#cfg(target="js")
async test "one saved row above the metadata limit uses the same geometry in all text formats" {
  with_named_result_delivery_store((capture, store, route, authority, wire) => {
    let array = "[" + Array::make(9000, "0").join(",") + "]"
    let value = "{\"$json\":" + array + "}"
    let row = "{\"n\":" + value + "}"
    let row_bytes = @utf8.encode(row).length()
    let (evidence, base) = saved_result_chunk_inputs(
      capture,
      store,
      authority,
      field_type="json",
      max_body_bytes=row_bytes + 64,
      rows=[row],
    )
    let account = Ref(
      @utf8.encode(wire.replace(old="\"delegate\"", new="\"allow\"")),
    )
    let admit = () => {
      capture
      .with_original_read(_ => {
        capture.admit_configured_https_result_read_in_original_read(
          base.principal_id,
          account.val,
          base.result_name,
        )
      })
      .unwrap()
    }
    for
      (format, expected) in [
        ("json", "[" + row + "]"),
        ("jsonl", row + "\n"),
        ("csv", "\"n\"\n\"" + value.replace_all(old="\"", new="\"\"") + "\"\n"),
      ] {
      admit().unwrap() |> ignore
      let request = {
        ..base,
        format,
        chunk_bytes: 4096,
        limits: { ..base.limits, nodes: 8192, },
      }
      let (_, port) = saved_result_chunk_ports(
        store,
        evidence,
        request,
        max_row_bytes=row_bytes - 1,
      )
      let short = (port.open)(evidence.selected, format, evidence).unwrap()
      let mut offset = 0L
      while true {
        match (short.read)(offset, request.chunk_bytes) {
          Err(SavedResultNativeStore(@publication_store.RowFrame(_))) => break
          Ok(Some(chunk)) => {
            assert_eq(chunk.rows, 0L)
            offset += chunk.bytes.length().to_int64()
          }
          _ => fail("The original row must be refused at one byte short.")
        }
      }
      (short.release)().unwrap()
      assert_false(route.pending_scope().unwrap())
      let wire_limit = @utf8.encode(expected).length()
      let (_, port) = saved_result_chunk_ports(
        store,
        evidence,
        request,
        max_row_bytes=row_bytes + 64,
      )
      let present = (port.open)(evidence.selected, format, evidence).unwrap()
      let bytes = Buffer(capacity=wire_limit)
      let mut rows = 0L
      while true {
        match (present.read)(bytes.length().to_int64(), request.chunk_bytes) {
          Ok(Some(chunk)) => {
            bytes.write_bytesview(chunk.bytes[:])
            rows += chunk.rows
          }
          Ok(None) => break
          Err(issue) => {
            (present.release)().unwrap()
            let detail = match issue {
              SavedResultNativeStore(@publication_store.Delivery(issue)) =>
                @debug.to_string(issue)
              SavedResultNativeStore(@publication_store.RowFrame(issue)) =>
                @debug.to_string(issue)
              _ => "The saved Store read did not complete."
            }
            fail("Read " + format + ": " + detail)
          }
        }
      }
      (present.release)().unwrap()
      assert_eq(rows, 1L)
      assert_eq(bytes.to_bytes(), @utf8.encode(expected))
      assert_false(route.pending_scope().unwrap())
    }
    account.val = @utf8.encode(wire.replace(old="\"delegate\"", new="\"deny\""))
    assert_true(admit() is Err(RunReadDenied))
    assert_false(route.pending_scope().unwrap())
  })
}

///|
#cfg(target="js")
async test "saved delivery keeps its schema bound when the row fits exactly" {
  with_named_result_delivery_store((capture, store, route, authority, _) => {
    let row = "{\"n\":1}"
    let row_bytes = @utf8.encode(row).length()
    let (evidence, base) = saved_result_chunk_inputs(
      capture,
      store,
      authority,
      rows=[row],
    )
    let schema_bytes = @utf8.encode(evidence.schema).length()
    assert_true(schema_bytes > row_bytes)
    // The existing formatted-record bound includes the JSONL newline.
    // JSON brackets and the CSV header also count toward the separate total.
    for
      (format, expected, delivery_row_bytes) in [
        ("json", "[" + row + "]", row_bytes),
        ("jsonl", row + "\n", row_bytes + 1),
        ("csv", "\"n\"\n1\n", row_bytes),
      ] {
      let output = @utf8.encode(expected)
      assert_true(schema_bytes > delivery_row_bytes)
      let request = {
        ..base,
        format,
        max_output_bytes: Some(output.length().to_int64()),
        limits: { ..base.limits, wire_bytes: schema_bytes, },
      }
      let (_, port) = saved_result_chunk_ports(
        store,
        evidence,
        request,
        max_row_bytes=delivery_row_bytes,
      )
      let exact = (port.open)(evidence.selected, format, evidence).unwrap()
      let actual = Buffer(capacity=output.length())
      let mut rows = 0L
      while true {
        match (exact.read)(actual.length().to_int64(), request.chunk_bytes) {
          Ok(Some(chunk)) => {
            actual.write_bytesview(chunk.bytes[:])
            rows += chunk.rows
          }
          Ok(None) => break
          Err(issue) => {
            (exact.release)().unwrap()
            let detail = match issue {
              SavedResultNativeStore(@publication_store.Delivery(issue)) =>
                @debug.to_string(issue)
              SavedResultNativeStore(@publication_store.RowFrame(issue)) =>
                @debug.to_string(issue)
              _ => "The exact Store read did not complete."
            }
            fail("Read " + format + ": " + detail)
          }
        }
      }
      assert_eq(actual.to_bytes(), output)
      assert_eq(rows, 1L)
      (exact.release)().unwrap()
      assert_false(route.pending_scope().unwrap())

      let (_, port) = saved_result_chunk_ports(
        store,
        evidence,
        request,
        max_row_bytes=row_bytes - 1,
      )
      let short = (port.open)(evidence.selected, format, evidence).unwrap()
      let mut offset = 0L
      while true {
        match (short.read)(offset, request.chunk_bytes) {
          Err(SavedResultNativeStore(@publication_store.RowFrame(_))) => break
          Ok(Some(chunk)) => {
            assert_eq(chunk.rows, 0L)
            offset += chunk.bytes.length().to_int64()
          }
          _ => fail("Expected the saved row bound to reject one missing byte.")
        }
      }
      (short.release)().unwrap()
      assert_false(route.pending_scope().unwrap())

      let output_limit = output.length().to_int64() - 1L
      let short_output = { ..request, max_output_bytes: Some(output_limit), }
      let (_, port) = saved_result_chunk_ports(
        store,
        evidence,
        short_output,
        max_row_bytes=delivery_row_bytes,
      )
      let limited = (port.open)(evidence.selected, format, evidence).unwrap()
      let mut offset = 0L
      while true {
        match (limited.read)(offset, request.chunk_bytes) {
          Err(SavedResultNativeStore(@publication_store.DeliveryLimit)) => break
          Ok(Some(chunk)) => {
            offset += chunk.bytes.length().to_int64()
            assert_true(offset <= output_limit)
          }
          _ => fail("Expected the delivery bound to reject one missing byte.")
        }
      }
      (limited.release)().unwrap()
      assert_false(route.pending_scope().unwrap())

      let short_schema = {
        ..request,
        limits: { ..request.limits, wire_bytes: schema_bytes - 1, },
      }
      let (_, port) = saved_result_chunk_ports(
        store,
        evidence,
        short_schema,
        max_row_bytes=row_bytes,
      )
      assert_true(
        (port.open)(evidence.selected, format, evidence)
        is Err(
          SavedResultNativeStore(
            @publication_store.Delivery(
              @publication.DeliverySerializationInvalidSchema,
            ),
          ),
        ),
      )
      assert_false(route.pending_scope().unwrap())
    }
  })
}

///|
#cfg(target="js")
test "the original Result binding funds its first metadata before selecting a delivery" {
  let filesystem = @node_filesystem.node_local_filesystem()
  let crypto = @crypto.bind_local_crypto(@node_filesystem.node_local_crypto()).unwrap()
  defer crypto.close_checked().unwrap()
  let mib = 1048576L
  let policy_limits = @local.client_local_preparation_initial_limits(
    @local.client_local_resource_policy(),
  ).unwrap()
  let (budget, limits) = @arena.installed_local_read_budget(
    policy_limits,
    8L * mib,
  )
  // The selected Read must cohold its bootstrap, workspace and consumer
  // execution reservations before the first Result metadata is admitted.
  let available = limits.execution_bytes -
    budget.bootstrap_execution -
    budget.workspace_execution -
    budget.read_execution
  for shortage in [0L, 1L] {
    let (parent, _, _) = product_staging_test_roots()
    exercise_initial_recovery_open(
      parent + "/sdk-installation",
      parent,
      filesystem,
      @local_journal.open_host_journal,
      (opened, capture, _, _) => {
        assert_true(opened is Ok(None))
        let capture = capture.unwrap()
        let host = capture.original_host().unwrap()
        with_expired_review_store_for_test(
          capture,
          "sha256:" + "1".repeat(64),
          (store, _) => {
            seed_answered_review_for_expiry_test(
              capture,
              store,
              "sha256:" + "1".repeat(64),
            )
            |> ignore
            let (policy, run) = capture
              .with_original_read(_ => {
                let policy = capture
                  .bind_adopted_sdk_run_policy_in_original_read()
                  .unwrap()
                let (principal, connection) = policy.subjects()
                let run = capture
                  .lookup_submitted_run_original_by_id_in_original_read(
                    principal, connection, "answered-review",
                  )
                  .unwrap()
                  .unwrap()
                (policy, run)
              })
              .unwrap()
            let read = prepare => {
              capture.bind_requested_original_result_read_in_original_read(
                policy,
                run,
                None,
                "local",
                "answer",
                5000.0,
                prepare,
              )
            }
            let quote = Ref(None)
            let ordinary = capture
              .with_original_read(_ => {
                read((retained, execution) => {
                  if quote.val is None {
                    quote.val = Some(retained)
                  }
                  capture.fund_saved_result_read_metadata(retained, execution)
                })
              })
              .unwrap()
            assert_true(
              ordinary
              is Err(
                Adoption(Journal(PublicationObservation(RecoveryRequired))),
              ),
            )
            let original = capture.original_resources.unwrap()
            let run_key = @host.client_request_scope_cid(run.request())
            let before_run = host.database.read("client_runs", run_key).unwrap()
            let before = host.database.read_data_version().unwrap()
            let first = Ref(None)
            let attempts = Ref(0)
            let result = Ref(None)
            let released = Ref(false)
            let pressure_funded = Ref(false)
            ignore(
              capture.with_original_read(_ => {
                // Install pressure after ordinary Read admission, under a
                // separate metadata owner on this same physical receiver.
                let active = original.metadata_read
                let pressure = original.lend_metadata()
                original.metadata_read = Some(pressure)
                pressure_funded.val = capture.fund_saved_result_read_metadata(
                  available -
                  original.metadata_retained() -
                  quote.val.unwrap() +
                  shortage,
                  0L,
                )
                original.metadata_read = active
                result.val = Some(
                  read((retained, execution) => {
                    let funded = capture.fund_saved_result_read_metadata(
                      retained, execution,
                    )
                    if attempts.val == 0 {
                      first.val = Some((retained, funded))
                      if funded {
                        released.val = original.return_metadata(pressure)
                      }
                    }
                    attempts.val += 1
                    funded
                  }),
                )
                if !released.val {
                  released.val = original.return_metadata(pressure)
                }
              }),
            )
            assert_true(pressure_funded.val)
            assert_true(released.val)
            assert_eq(first.val, Some((quote.val.unwrap(), shortage == 0L)))
            if shortage == 0L {
              assert_true(
                result.val
                is Some(
                  Err(
                    Adoption(Journal(PublicationObservation(RecoveryRequired))),
                  ),
                ),
              )
            } else {
              assert_eq(attempts.val, 1)
              assert_true(
                result.val is Some(Err(Adoption(OriginalResourceScopePending))),
              )
            }
            assert_false(capture.original_read_is_entered())
            assert_true(original.metadata_read is None)
            assert_true(original.active_phase is None)
            assert_true(original.read.physical_control_scope_clear())
            assert_eq(host.database.read_data_version().unwrap(), before)
            let after_run = host.database.read("client_runs", run_key).unwrap()
            assert_eq(
              (after_run.revision, after_run.body),
              (before_run.revision, before_run.body),
            )
          },
        )
      },
      crypto~,
    )
  }
}
