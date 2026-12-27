///|
#cfg(target="js")
async test "a named Result delivery finishes its admitted lease and the next Read uses the current Account" {
  let (_, _, prepared) = source_policy_preparation()
  let connection = "actql-remote-host"
  let (capture, close, scope, wire) = open_source_policy_https_test(
    prepared,
    read=Some((connection, "result/answer")),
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
        65536L,
        8L,
        65536L,
        root_ownership=Some(owner),
        root_primitives=@node_filesystem.node_local_filesystem(),
      ).unwrap()
    })
    .unwrap()
  defer assert_true(store.close().unwrap())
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
