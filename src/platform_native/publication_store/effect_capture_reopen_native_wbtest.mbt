///|
#cfg(target="native")
async test "private Effect Capture COMMIT preserves its exact custody for an unconfirmed stop" {
  if @env.get_env_var("ACTQL_TEST_EFFECT_CAPTURE_COLD_ROOT") is Some(root) {
    let saved = name => @env.get_env_var(name).unwrap()
    let library = @sqlite.load_library(
      saved("ACTQL_TEST_NATIVE_SQLITE_LIBRARY"),
    ).unwrap()
    let authority = saved("ACTQL_TEST_EFFECT_CAPTURE_COLD_STORE")
    let run = @publication.admit_stored_publication_contract(
        "run_definition",
        saved("ACTQL_TEST_EFFECT_CAPTURE_COLD_RUN_CID"),
        saved("ACTQL_TEST_EFFECT_CAPTURE_COLD_RUN"),
        65536,
        4096,
        32,
      )
      .unwrap()
      .unwrap()
    let captured_wire = saved("ACTQL_TEST_EFFECT_CAPTURE_COLD_WIRE")
    let captured_cid = saved("ACTQL_TEST_EFFECT_CAPTURE_COLD_CID")
    let holding = @publication.effect_computation_record_holding_cid(
      run, authority,
    ).unwrap()
    let record_limit = @string.parse_int64(
      saved("ACTQL_TEST_EFFECT_CAPTURE_COLD_RECORD_LIMIT"),
    )
    let store = open_store(library, root, authority, 65536L, 8L, record_limit).unwrap()
    let crypto = store_private_result_test_crypto().unwrap()
    let key = Bytes::makei(32, index => index.to_byte())
    let observed : Result[Result[String, Unit], NativePublicationStoreIssue] = store.observe_effect_capture(
      run,
      captured_cid,
      crypto,
      _ => Ok(key),
      standalone_publication_read_entry(),
    )
    let capture = store.database.read("effect_capture_custody", holding)
    if @env.get_env_var("ACTQL_TEST_EFFECT_CAPTURE_COLD_HOLDING_HASH")
      is Some(hash) {
      assert_eq(observed.unwrap().unwrap(), captured_wire)
      let row = capture.unwrap()
      assert_eq(
        row.revision.to_string(),
        saved("ACTQL_TEST_EFFECT_CAPTURE_COLD_HOLDING_REV"),
      )
      assert_eq(@sha.hex(row.body), hash)
    } else {
      assert_true(observed is Err(Database(@sqlite.NotFound)))
      assert_true(capture is Err(@sqlite.NotFound))
    }
    let usage = store.capacity_usage().unwrap()
    assert_eq(
      usage.reserved_bytes.to_string(),
      saved("ACTQL_TEST_EFFECT_CAPTURE_COLD_RESERVED_BYTES"),
    )
    assert_eq(
      usage.reserved_objects.to_string(),
      saved("ACTQL_TEST_EFFECT_CAPTURE_COLD_RESERVED_OBJECTS"),
    )
    for index in 0..<2 {
      let part = store.database.read(
        effect_capture_parts_namespace,
        "effect-capture:" + holding + ":" + index.to_string(),
      )
      match
        @env.get_env_var(
          "ACTQL_TEST_EFFECT_CAPTURE_COLD_PART_" + index.to_string(),
        ) {
        Some(digest) => {
          let row = part.unwrap()
          assert_eq(row.revision, 0L)
          assert_eq(@sha.hex(row.body), digest)
        }
        None => assert_true(part is Err(@sqlite.NotFound))
      }
    }
    let generation = saved("ACTQL_TEST_EFFECT_CAPTURE_COLD_RESULT")
    let owner = store.database
      .read(EFFECT_RESULT_OWNER_NAMESPACE, generation)
      .unwrap()
    assert_eq(
      owner.revision.to_string(),
      saved("ACTQL_TEST_EFFECT_CAPTURE_COLD_RESULT_REV"),
    )
    assert_eq(
      @sha.hex(owner.body),
      saved("ACTQL_TEST_EFFECT_CAPTURE_COLD_RESULT_HASH"),
    )
    let file = store.inspect_payload(generation).unwrap().object_name
    assert_eq(file, saved("ACTQL_TEST_EFFECT_CAPTURE_COLD_RESULT_FILE"))
    let physical = store.root.inspect_generation(file).unwrap().unwrap()
    assert_eq(
      physical.device.to_string(),
      saved("ACTQL_TEST_EFFECT_CAPTURE_COLD_RESULT_DEVICE"),
    )
    assert_eq(
      physical.inode.to_string(),
      saved("ACTQL_TEST_EFFECT_CAPTURE_COLD_RESULT_INODE"),
    )
    assert_eq(
      physical.size.to_string(),
      saved("ACTQL_TEST_EFFECT_CAPTURE_COLD_RESULT_SIZE"),
    )
    let run_row = store.database
      .read("client_runs", saved("ACTQL_TEST_EFFECT_CAPTURE_COLD_RUN_KEY"))
      .unwrap()
    assert_eq(
      run_row.revision.to_string(),
      saved("ACTQL_TEST_EFFECT_CAPTURE_COLD_RUN_REV"),
    )
    assert_eq(
      @sha.hex(run_row.body),
      saved("ACTQL_TEST_EFFECT_CAPTURE_COLD_RUN_HASH"),
    )
    private_result_test_crash(store)
    crypto.close_checked().unwrap()
    println("Observed the original Effect Capture and sibling Result")
    return
  }
  for
    (committed, split) in [
      (false, false),
      (true, false),
      (false, true),
      (true, true),
    ] {
    let label = "effect-capture-cut-" +
      committed.to_string() +
      "-" +
      split.to_string()
    let (store, authority, library, root) = native_payload_fixture(
      label, 65536L,
    ).unwrap()
    let fixture = native_commit_fixture(store, authority, label)
    let run = fixture.run_definition
    let run_cid = @publication.publication_contract_identity(run)
    let run_id = @publication.run_definition_run_id(run).unwrap()
    let request = private_result_test_request(fixture, label)
    let run_key = @run_host.client_request_scope_cid(request)
    let checkpoint = private_result_test_checkpoint(run, run_id)
    let run_body = private_result_test_run_wire(request, run, checkpoint, None)
    let captured = fixture.captured_run
    let captured_cid = @publication.publication_contract_identity(captured)
    let captured_wire = @publication.publication_contract_json(captured)
    let record_limit = if split {
      let geometry = store
        .effect_capture_custody_construction(captured_wire)
        .unwrap()
      let smaller = geometry.envelope_bytes.to_int64() - 1L
      assert_true(run_body.length().to_int64() <= smaller)
      assert_true(store.close().unwrap())
      smaller
    } else {
      65536L
    }
    let store = if split {
      open_store(library, root, authority, 65536L, 8L, record_limit).unwrap()
    } else {
      store
    }
    let run_revision = store.database
      .insert("client_runs", run_key, run_body)
      .unwrap()
    let crypto = store_private_result_test_crypto().unwrap()
    let key = Bytes::makei(32, index => index.to_byte())
    let body = b"[{\"value\":7}]"
    let holding = @publication.effect_computation_record_holding_cid(
      run, authority,
    ).unwrap()
    let snapshot = @publication.admit_captured_result_snapshot(
      fixture.definitions[0],
      fixture.artifacts[0],
      "[{\"value\":7}]",
      ["value"],
      65536,
      4096,
      64,
    ).unwrap()
    let payload = effect_result_payload_request(
      store,
      holding,
      captured,
      snapshot,
      fixture.orderings[0],
      native_payload_cid("capture-cut-codec"),
    ).unwrap()
    let generation = @payload.publication_payload_material_identity(payload)
    store
    .with_write(write => {
      register_private_result_intent(
        write,
        payload,
        run_cid,
        (run_key, checkpoint.checkpoint_cid),
      ).bind(_ => {
        persist_private_result_payload(store, write, payload, crypto, key, body)
      })
    })
    .unwrap()
    let result_owner = store.database
      .read(EFFECT_RESULT_OWNER_NAMESPACE, generation)
      .unwrap()
    let result_file = store.inspect_payload(generation).unwrap().object_name
    let result_generation = store.root
      .inspect_generation(result_file)
      .unwrap()
      .unwrap()
    let capture = prepare_private_effect_custody(
      store, holding, "effect_capture", captured_cid, captured_wire, "effect_capture_custody",
      "effect-capture", "retired", crypto, key,
    ).unwrap()
    let previous = store.capacity_usage().unwrap()
    // The Capture owns this COMMIT. Cut its reply before or after SQLite
    // applies it, leaving the independently sealed Result's original in place.
    legacy_test_effect_capture_fail_commit_after(
      store.database.legacy_sqlite_original().unwrap(),
      0,
      if committed {
        1
      } else {
        0
      },
    )
    assert_true(
      store.with_write(write => capture.persist(write))
      is Err(
        Database(@sqlite.Physical(_))
        | PrivateCaptureRollback(Database(@sqlite.Physical(_)), _),
      ),
    )
    let retained_capture = store.database.read(
      "effect_capture_custody", holding,
    )
    assert_eq(retained_capture is Ok(_), committed)
    let bytes = if committed {
      capture.envelope.length().to_int64() + (if split { 72L } else { 0L })
    } else {
      0L
    }
    let objects = if committed { if split { 3L } else { 1L } } else { 0L }
    let post = store.capacity_usage().unwrap()
    assert_eq(post.reserved_bytes, previous.reserved_bytes + bytes)
    assert_eq(post.reserved_objects, previous.reserved_objects + objects)
    let part_digests : Array[String] = []
    for index in 0..<2 {
      let part = store.database.read(
        effect_capture_parts_namespace,
        "effect-capture:" + holding + ":" + index.to_string(),
      )
      if committed && split {
        let row = part.unwrap()
        assert_eq(row.revision, 0L)
        assert_eq(
          row.body.length().to_int64(),
          if index == 0 {
            record_limit
          } else {
            1L
          },
        )
        part_digests.push(@sha.hex(row.body))
      } else {
        assert_true(part is Err(@sqlite.NotFound))
      }
    }
    private_result_test_crash(store)
    crypto.close_checked().unwrap()
    let environment : Map[String, String] = {
      "ACTQL_TEST_EFFECT_CAPTURE_COLD_ROOT": root,
      "ACTQL_TEST_EFFECT_CAPTURE_COLD_STORE": authority,
      "ACTQL_TEST_EFFECT_CAPTURE_COLD_RECORD_LIMIT": record_limit.to_string(),
      "ACTQL_TEST_EFFECT_CAPTURE_COLD_RESERVED_BYTES": post.reserved_bytes.to_string(),
      "ACTQL_TEST_EFFECT_CAPTURE_COLD_RESERVED_OBJECTS": post.reserved_objects.to_string(),
      "ACTQL_TEST_EFFECT_CAPTURE_COLD_RUN_CID": run_cid,
      "ACTQL_TEST_EFFECT_CAPTURE_COLD_RUN": @publication.publication_contract_json(
        run,
      ),
      "ACTQL_TEST_EFFECT_CAPTURE_COLD_WIRE": captured_wire,
      "ACTQL_TEST_EFFECT_CAPTURE_COLD_CID": captured_cid,
      "ACTQL_TEST_EFFECT_CAPTURE_COLD_RESULT": generation,
      "ACTQL_TEST_EFFECT_CAPTURE_COLD_RESULT_REV": result_owner.revision.to_string(),
      "ACTQL_TEST_EFFECT_CAPTURE_COLD_RESULT_HASH": @sha.hex(result_owner.body),
      "ACTQL_TEST_EFFECT_CAPTURE_COLD_RESULT_FILE": result_file,
      "ACTQL_TEST_EFFECT_CAPTURE_COLD_RESULT_DEVICE": result_generation.device.to_string(),
      "ACTQL_TEST_EFFECT_CAPTURE_COLD_RESULT_INODE": result_generation.inode.to_string(),
      "ACTQL_TEST_EFFECT_CAPTURE_COLD_RESULT_SIZE": result_generation.size.to_string(),
      "ACTQL_TEST_EFFECT_CAPTURE_COLD_RUN_KEY": run_key,
      "ACTQL_TEST_EFFECT_CAPTURE_COLD_RUN_REV": run_revision.to_string(),
      "ACTQL_TEST_EFFECT_CAPTURE_COLD_RUN_HASH": @sha.hex(run_body),
    }
    for index, digest in part_digests {
      environment["ACTQL_TEST_EFFECT_CAPTURE_COLD_PART_" + index.to_string()] = digest
    }
    if retained_capture is Ok(row) {
      environment["ACTQL_TEST_EFFECT_CAPTURE_COLD_HOLDING_HASH"] = @sha.hex(
        row.body,
      )
      environment["ACTQL_TEST_EFFECT_CAPTURE_COLD_HOLDING_REV"] = row.revision.to_string()
    }
    for _ in 0..<2 {
      let child = @async.with_timeout(30000, () => {
        @process.run(
          @env.args()[0],
          ["effect_capture_reopen_native_wbtest.mbt:0-1"],
          extra_env=environment,
          stdout=Collect,
          stderr=Collect,
        )
      })
      assert_eq(child.exit_code, 0, msg=child.stderr_text())
      let response = child.stdout_text()
      assert_true(
        response
        .split("\n")
        .any(line => {
          line == "Observed the original Effect Capture and sibling Result"
        }),
        msg=response,
      )
    }
  }
}
