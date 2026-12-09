///|
fn sealed_replay_test_store_path(
  shared_root : String,
  token : String,
) -> String {
  // Other publication tests open the shared root itself and require it empty.
  let separator = shared_root.rev_find("/").unwrap()
  let parent = shared_root.unsafe_substring(
    start=0,
    end=Int32::max(1, separator),
  )
  let root = @filesystem.open_root(parent).unwrap()
  root.create_directory(token).unwrap() |> ignore
  root.close().unwrap()
  parent + "/" + token
}

///|
test "sealed Relation replay preserves the captured Run wire and CID" {
  guard @env.get_env_var("ACTQL_TEST_NATIVE_SQLITE_LIBRARY")
    is Some(library_path) &&
    @env.get_env_var("ACTQL_TEST_NATIVE_STORE_ROOT") is Some(parent) else {
    return
  }
  let token = "sealed-capture-parity-" + @env.now().to_string()
  let authority = publication_test_cid(token + "-authority")
  let store = @store.open_store(
    @sqlite.load_library(library_path).unwrap(),
    sealed_replay_test_store_path(parent, token),
    authority,
    262144L,
    8L,
    65536L,
  ).unwrap()
  let (evidence, _, _) = publication_test_fixture(store, authority, token)
  let rows = "[{\"value\":7}]"
  let request = @payload.prepare_publication_payload_request(
    authority,
    publication_test_cid(token + "-sealed-attempt"),
    publication_test_cid(token + "-sealed-material"),
    @publication.publication_contract_identity(evidence.definitions[0]),
    publication_test_logical_cid(rows),
    publication_test_cid(token + "-sealed-schema"),
    publication_test_cid(token + "-sealed-order"),
    @execution.ordered_rows_canonical_contract_cid(),
    65536L,
    1L,
  ).unwrap()
  let writer = store.begin_payload(request).unwrap()
  writer.append(@utf8.encode(rows)).unwrap()
  let original = writer.seal().unwrap()
  let cancellation : NativeSaveCancellation = {
    observe: None,
    cadence: @publication_host.client_save_cancellation_cadence(),
  }
  let replayed : Array[Byte] = []
  replay_sealed_relation(store, original, cancellation, chunk => {
    for byte in chunk {
      replayed.push(byte)
    }
    Ok(())
  }).unwrap()
  assert_eq(Bytes::from_array(replayed), @utf8.encode(rows))
  let wire = @publication.publication_contract_json(evidence.captured_run)
  assert_true(wire.contains("\"result_payloads\":{"))
  assert_true(
    wire.contains(
      "\"physical_sha256\":\"" + @sha.hex(Bytes::from_array(replayed)) + "\"",
    ),
  )
  assert_false(wire.contains(rows))
  let cid = @publication.publication_contract_identity(evidence.captured_run)
  guard @publication.admit_stored_publication_contract(
      "captured_run", cid, wire, 65536, 4096, 32,
    )
    is Ok(Some(checked)) else {
    abort("replayed captured Run did not admit at the original CID")
  }
  assert_eq(@publication.publication_contract_identity(checked), cid)
  store.close().unwrap() |> ignore
}

///|
test "sealed Relation replay bounds chunks and checks the original generation and cancellation" {
  guard @env.get_env_var("ACTQL_TEST_NATIVE_SQLITE_LIBRARY")
    is Some(library_path) &&
    @env.get_env_var("ACTQL_TEST_NATIVE_STORE_ROOT") is Some(parent) else {
    return
  }
  let token = "sealed-capture-bounds-" + @env.now().to_string()
  let authority = publication_test_cid(token + "-authority")
  let store = @store.open_store(
    @sqlite.load_library(library_path).unwrap(),
    sealed_replay_test_store_path(parent, token),
    authority,
    262144L,
    8L,
    65536L,
  ).unwrap()
  let prefix = "[{\"value\":\""
  let rows = prefix +
    "a".repeat(SEALED_RELATION_CHUNK_BYTES - prefix.length() - 1) +
    "😀\"},{\"value\":\"" +
    "b".repeat(SEALED_RELATION_CHUNK_BYTES) +
    "\"}]"
  let canonical = @utf8.encode(rows)
  let physical_cid = "sha256:" + @sha.hex(canonical)
  let logical_cid = publication_test_cid(
    "{\"sort\":\"relation\",\"value\":" + rows + "}",
  )
  let request = @payload.prepare_publication_payload_request(
    authority,
    publication_test_cid(token + "-attempt"),
    publication_test_cid(token + "-material"),
    publication_test_cid(token + "-definition"),
    logical_cid,
    publication_test_cid(token + "-schema"),
    publication_test_cid(token + "-order"),
    @execution.ordered_rows_canonical_contract_cid(),
    canonical.length().to_int64(),
    2L,
  ).unwrap()
  let writer = store.begin_payload(request).unwrap()
  writer.append(canonical).unwrap()
  let original = writer.seal().unwrap()
  assert_eq(original.physical_digest, physical_cid)
  assert_true(original.logical_relation_cid != physical_cid)
  let cancellation : NativeSaveCancellation = {
    observe: None,
    cadence: @publication_host.client_save_cancellation_cadence(),
  }
  let chunks : Array[Int32] = []
  let replayed : Array[Byte] = []
  replay_sealed_relation(store, original, cancellation, chunk => {
    chunks.push(chunk.length())
    for byte in chunk {
      replayed.push(byte)
    }
    Ok(())
  }).unwrap()
  assert_eq(chunks, [
    SEALED_RELATION_CHUNK_BYTES,
    SEALED_RELATION_CHUNK_BYTES,
    canonical.length() - 2 * SEALED_RELATION_CHUNK_BYTES,
  ])
  assert_eq(Bytes::from_array(replayed), canonical)
  let wrong = {
    ..original,
    generation: { ..original.generation, size: original.generation.size + 1L, },
  }
  assert_true(
    replay_sealed_relation(store, wrong, cancellation, _ => Ok(()))
    is Err(Store(@store.StateCollision)),
  )
  let observations = Ref(0)
  let stopping : NativeSaveCancellation = {
    observe: Some(() => {
      observations.val += 1
      Ok(observations.val == 3)
    }),
    cadence: @publication_host.client_save_cancellation_cadence(),
  }
  let emitted = Ref(0)
  assert_true(
    replay_sealed_relation(store, original, stopping, _ => {
      emitted.val += 1
      Ok(())
    })
    is Err(SaveCancelled),
  )
  assert_eq(emitted.val, 1)
  store.reclaim_payload(original.material_generation_cid).unwrap()
  assert_true(store.inspect_payload(original.material_generation_cid) is Err(_))

  let wrong_logical_request = @payload.prepare_publication_payload_request(
    authority,
    publication_test_cid(token + "-other-attempt"),
    publication_test_cid(token + "-other-material"),
    original.result_definition_cid,
    publication_test_cid(token + "-wrong-logical-cid"),
    original.result_schema_cid,
    original.ordering_evidence_cid,
    original.durable_codec_cid,
    original.generation.size,
    original.row_count,
  ).unwrap()
  let writer = store.begin_payload(wrong_logical_request).unwrap()
  writer.append(canonical).unwrap()
  let wrong_logical = writer.seal().unwrap()
  assert_eq(wrong_logical.physical_digest, physical_cid)
  assert_true(
    replay_sealed_relation(store, wrong_logical, cancellation, _ => Ok(()))
    is Err(Store(@store.DigestMismatch)),
  )
  store.reclaim_payload(wrong_logical.material_generation_cid).unwrap()
  store.close().unwrap() |> ignore
}

///|
test "capture replay releases its Store pin after cancellation with partial rows" {
  guard @env.get_env_var("ACTQL_TEST_NATIVE_SQLITE_LIBRARY")
    is Some(library_path) &&
    @env.get_env_var("ACTQL_TEST_NATIVE_STORE_ROOT") is Some(parent) else {
    return
  }
  let token = "sealed-capture-cancel-" + @env.now().to_string()
  let authority = publication_test_cid(token + "-authority")
  let store = @store.open_store(
    @sqlite.load_library(library_path).unwrap(),
    sealed_replay_test_store_path(parent, token),
    authority,
    524288L,
    8L,
    262144L,
  ).unwrap()
  let first = "{\"value\":7}"
  let wire = "[" + first + ",{\"value\":\"" + "a".repeat(150000) + "\"}]"
  let bytes = @utf8.encode(wire)
  let material = publication_test_cid(token + "-material")
  let request = @payload.prepare_publication_payload_request(
    authority,
    publication_test_cid(token + "-attempt"),
    material,
    publication_test_cid(token + "-definition"),
    publication_test_cid("{\"sort\":\"relation\",\"value\":" + wire + "}"),
    publication_test_cid(token + "-schema"),
    publication_test_cid(token + "-order"),
    @execution.ordered_rows_canonical_contract_cid(),
    bytes.length().to_int64(),
    2L,
  ).unwrap()
  let writer = store.begin_payload(request).unwrap()
  writer.append(bytes).unwrap()
  let seal = writer.seal().unwrap()
  let stop = Ref(false)
  let capture : SealedResultCapture = {
    store,
    seal: Ref(Some(seal)),
    cancellation: {
      observe: Some(() => Ok(stop.val)),
      cadence: @publication_host.client_save_cancellation_cadence(),
    },
    row_bytes: 150032,
    depth: 16,
  }
  let pass = capture.open()
  assert_true(pass.poll() is Ok(@publication.ReplayProgress))
  match pass.poll().unwrap() {
    @publication.ReplayRow(row) => assert_eq(row, first)
    _ => fail("Expected the first sealed row")
  }
  stop.val = true
  assert_true(pass.poll() is Err(_))
  pass.close()
  stop.val = false
  let later = capture.open()
  assert_true(later.poll() is Ok(@publication.ReplayProgress))
  match later.poll().unwrap() {
    @publication.ReplayRow(row) => assert_eq(row, first)
    _ => fail("Expected the same first sealed row on the next pass")
  }
  later.close()
  store.reclaim_payload(material).unwrap()
  assert_true(store.inspect_payload(material) is Err(_))
  store.close().unwrap() |> ignore
}
