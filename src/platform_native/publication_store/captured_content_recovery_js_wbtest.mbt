///|
#cfg(target="js")
fn captured_recovery_store(
  path : String,
  authority : String,
  initialize~ : Bool,
  route~ : (Int32) -> Int32 = _ => 0,
  pending~ : () -> Bool = () => false,
  payload_bytes~ : Int64 = 64L,
  max_objects~ : Int64 = 4L,
  record_bytes~ : Int64 = 65536L,
  run : (Store) -> Unit raise,
) -> Unit raise {
  let primitives = {
    ..@node_filesystem.node_local_filesystem(),
    open_advisory_lock: None,
  }
  let parent = @filesystem.open_root_in_current_read_context_with_custody(
    path,
    128,
    private_root=true,
    primitives~,
  ).unwrap()
  defer parent.close().unwrap()
  let filename = @run_host.client_local_journal_database_filename()
  if initialize {
    parent.create_directory("results").unwrap() |> ignore
    parent.create_writer("journal-stage", 0L).unwrap().seal(filename).unwrap()
    |> ignore
  }
  let results = parent.inspect_directory("results").unwrap().unwrap()
  let journal = parent.inspect_generation(filename).unwrap().unwrap()
  let database = match
    @local_journal.open_host_journal(
      path + "/" + filename,
      initialize,
      record_bytes,
    ) {
    Ok(database) => database
    Err(@sqlite.Physical(message)) => fail(message)
    Err(@sqlite.DatabaseClosed) => fail("The selected Journal could not open")
    Err(_) => fail("Unexpected Journal open refusal")
  }
  defer database.close_checked().unwrap()
  if initialize {
    database.begin_immediate().unwrap()
    database.initialize_local_journal_catalog().unwrap()
    database.commit().unwrap()
  }
  let original = database
    .managed_store_operation({
      route,
      read_current: () => true,
      pending,
      cleanup_only: () => false,
      prepare_publication: (_, _, _, _) => 0,
      prepare_delivery: _ => 0,
      prepare_workspace: (_, _, _, _) => 0,
    })
    .unwrap()
  defer database.return_pinned_store_operation(original).unwrap()
  let combined = CombinedJournal(
    (
      database,
      parent,
      { device: journal.device, inode: journal.inode, },
      @run_host.ClientPublicationClockConfirmation::new(),
    ),
  )
  let store = open_original_local_store_with_custody(
    combined,
    Some(original),
    path + "/results",
    authority,
    payload_bytes,
    max_objects,
    record_bytes,
    existing=true,
    root_ownership=Some(results),
    root_primitives=primitives,
  ).unwrap()
  run(store)
}

///|
#cfg(target="js")
fn captured_recovery_cid(label : String) -> String {
  "sha256:" + @sha.hex(@utf8.encode(label))
}

///|
#cfg(target="js")
fn generated_recovery_case(step : String, committed~ : Bool) -> Unit raise {
  let path = writer_loan_test_directory()
  let authority = captured_recovery_cid("generated-store")
  let binding : @publication.GeneratedContentBinding = {
    content_store_id: "generated-recovery-fixture",
    content_store_cid: authority,
    workspace_scope_cid: captured_recovery_cid("generated-workspace"),
    storage_scope: "workspace",
    retention_class: "component",
    expires_at: None,
    availability_evidence_cid: captured_recovery_cid("availability"),
    effective_data_policy_cid: captured_recovery_cid("data-policy"),
    data_classification: "internal",
    issuer_contract_cid: captured_recovery_cid("issuer"),
    capture_authority_cid: captured_recovery_cid("capture-authority"),
  }
  let limits : @admitted.ReferenceLimits = {
    max_bytes: 4096,
    max_nodes: 100,
    max_depth: 8,
    max_text_units: 4096,
  }
  let (encoder, rows) = generated_jsonl_test_input()
  let output = start_native_generated_content_output(encoder).unwrap()
  assert_true(output.advance(64).0 is Ok(true))
  for row in rows {
    @publication.start_content_byte_row(encoder, _ => Some(row)).unwrap()
    assert_true(output.advance(64).0 is Ok(true))
  }
  let extent = @publication.finish_content_bytes(encoder).unwrap()
  assert_eq((extent.row_count, extent.size_bytes), (2, 18))
  let original = @publication.prepare_generated_content_reference(
    encoder, binding, limits,
  ).unwrap()
  let wire = @publication.generated_content_reference_wire(original)
  let holding = captured_recovery_cid("generated-holding")
  let original_file = Ref(None)
  captured_recovery_store(path, authority, initialize=true, store => {
    let pending = store
      .prepare_generated_content_custody(original, holding)
      .unwrap()
    store.allocation_failure.val = Some(observed => {
      if observed == step {
        Some(Filesystem(@filesystem.Write("generated commit interrupted")))
      } else {
        None
      }
    })
    assert_true(
      pending.persist_generated_output(output)
      is Err(Filesystem(@filesystem.Write("generated commit interrupted"))),
    )
    store.allocation_failure.val = None
    assert_true(
      pending.persist_generated_output(output) is Err(RecoveryRequired),
    )
    assert_true(store.close() is Err(CleanupPending))
    let generation = store.root
      .inspect_generation(pending.name)
      .unwrap()
      .unwrap()
    original_file.val = Some((pending.key, pending.name, generation))
    assert_true(pending.retry_cleanup().unwrap())
    assert_true(store.close().unwrap())
  })
  captured_recovery_store(path, authority, initialize=false, store => {
    let saved = @publication.prepare_stored_generated_content_reference(
      wire, binding, limits,
    ).unwrap()
    let original = store
      .prepare_saved_generated_content_custody(saved, holding)
      .unwrap()
    let (key, name, generation) = original_file.val.unwrap()
    assert_eq((original.key, original.name), (key, name))
    if committed {
      original.restore().unwrap()
      original.confirm(4).unwrap()
      assert_true(original.matches_saved_generated_confirmed(saved))
      assert_eq(original.generation, Some(generation))
      let reader = store.root.open_reader(name, generation).unwrap()
      assert_eq(reader.next(32).unwrap().bytes, b"{\"id\":1}\n{\"id\":2}\n")
      reader.finish().unwrap()
      let usage = store.capacity_usage().unwrap()
      assert_eq((usage.reserved_bytes, usage.reserved_objects), (18L, 1L))
    } else {
      assert_true(original.restore() is Err(StateCollision))
      assert_true(store.root.inspect_generation(name).unwrap() is None)
      let usage = store.capacity_usage().unwrap()
      assert_eq((usage.reserved_bytes, usage.reserved_objects), (0L, 0L))
    }
    assert_true(original.writer is None)
    assert_true(original.retry_cleanup().unwrap())
    assert_true(store.close().unwrap())
  })
}

///|
#cfg(target="js")
test "generated recovery retires an interrupted holding before its commit" {
  generated_recovery_case("captured-content-terminal", committed=false)
}

///|
#cfg(target="js")
test "generated recovery preserves the original holding after lost commit acknowledgment" {
  generated_recovery_case("captured-content-terminal-return", committed=true)
}

///|
#cfg(target="js")
fn captured_recovery_case(step : String, committed~ : Bool) -> Unit raise {
  let path = writer_loan_test_directory()
  let authority = captured_recovery_cid("capture-store")
  let bytes = b"seven!\n"
  let binding : @publication.GeneratedContentBinding = {
    content_store_id: "capture-recovery-fixture",
    content_store_cid: authority,
    workspace_scope_cid: captured_recovery_cid("workspace"),
    storage_scope: "workspace",
    retention_class: "component",
    expires_at: None,
    availability_evidence_cid: captured_recovery_cid("availability"),
    effective_data_policy_cid: captured_recovery_cid("data-policy"),
    data_classification: "internal",
    issuer_contract_cid: captured_recovery_cid("issuer"),
    capture_authority_cid: captured_recovery_cid("capture-authority"),
  }
  let limits : @admitted.ReferenceLimits = {
    max_bytes: 4096,
    max_nodes: 100,
    max_depth: 8,
    max_text_units: 4096,
  }
  let original = @publication.prepare_captured_content_reference(
    binding,
    "text/plain",
    "sha256:" + @sha.hex(bytes),
    bytes.length(),
    limits,
  ).unwrap()
  let completed = captured_recovery_cid("completed-holding")
  let interrupted = captured_recovery_cid("interrupted-holding")
  let retained_bytes = if committed { 14L } else { 7L }
  let retained_objects = if committed { 2L } else { 1L }
  captured_recovery_store(path, authority, initialize=true, store => {
    let sibling = store
      .prepare_captured_content_custody(original, completed)
      .unwrap()
    sibling.persist(bytes).unwrap()
    sibling.confirm(3).unwrap()
    assert_true(sibling.retry_cleanup().unwrap())

    let pending = store
      .prepare_captured_content_custody(original, interrupted)
      .unwrap()
    store.allocation_failure.val = Some(observed => {
      if observed == step {
        Some(Filesystem(@filesystem.Write("capture commit interrupted")))
      } else {
        None
      }
    })
    assert_true(
      pending.persist(bytes)
      is Err(Filesystem(@filesystem.Write("capture commit interrupted"))),
    )
    store.allocation_failure.val = None
    assert_false(pending.matches_confirmed(original))
    assert_true(pending.persist(bytes) is Err(RecoveryRequired))
    assert_true(store.recover() is Err(CleanupPending))
    assert_true(store.close() is Err(CleanupPending))
    let usage = store.capacity_usage().unwrap()
    assert_eq((usage.reserved_bytes, usage.reserved_objects), (14L, 2L))

    let generation = store.root
      .inspect_generation(pending.name)
      .unwrap()
      .unwrap()
    assert_true(pending.retry_cleanup().unwrap())
    assert_true(pending.retry_cleanup().unwrap())
    assert_false(pending.matches_confirmed(original))
    assert_eq(
      store.root.inspect_generation(pending.name).unwrap(),
      if committed {
        Some(generation)
      } else {
        None
      },
    )
    let usage = store.capacity_usage().unwrap()
    assert_eq(
      (usage.reserved_bytes, usage.reserved_objects),
      (retained_bytes, retained_objects),
    )
    assert_true(store.close().unwrap())
  })
  captured_recovery_store(path, authority, initialize=false, store => {
    assert_eq(store.recover().unwrap().retained.to_int64(), retained_objects)
    let sibling = store
      .prepare_captured_content_custody(original, completed)
      .unwrap()
    sibling.restore().unwrap()
    sibling.confirm(2).unwrap()
    assert_true(sibling.matches_confirmed(original))
    if committed {
      let wire = @publication.captured_content_reference_wire(original)
      let authorized = Ref(true)
      let issuer = @admitted.bind_reference_issuer(
        (_, issued) => issued == wire,
        _ => authorized.val && sibling.matches_confirmed(original),
      )
      let checked = @publication.issue_captured_content_reference(
        original, issuer, limits,
      ).unwrap()
      guard checked.value is @admitted.Reference(reference) else {
        fail("expected the original capture Reference")
      }
      let received : Array[Byte] = []
      let selected = NativeEffectContentOriginal::Captured(original)
      let append = (chunk : Bytes) => {
        for byte in chunk {
          received.push(byte)
        }
        Ok(())
      }
      let foreign = @publication.prepare_stored_captured_content_reference(
        wire, binding, limits,
      ).unwrap()
      assert_true(
        sibling.stage_effect_content(
          Captured(foreign),
          reference,
          2,
          () => true,
          append,
        )
        is Err(RecoveryRequired),
      )
      assert_true(received.is_empty())
      sibling
      .stage_effect_content(selected, reference, 2, () => true, append)
      .unwrap()
      assert_eq(Bytes::from_array(received), bytes)
      assert_true(sibling.matches_confirmed(original))
      authorized.val = false
      assert_true(
        sibling.stage_effect_content(selected, reference, 2, () => true, append)
        is Err(RecoveryRequired),
      )
      assert_eq(Bytes::from_array(received), bytes)
      authorized.val = true
      let destination = @filesystem.open_root_in_current_read_context_with_custody(
        path,
        128,
        private_root=true,
        primitives=@node_filesystem.node_local_filesystem(),
      ).unwrap()
      defer ignore(destination.close())
      let writer = destination
        .create_file_writer_with_custody(
          "partial-store-stage",
          bytes.length().to_int64(),
        )
        .unwrap()
      defer ignore(writer.cancel())
      let mut staged = 0
      let close_during_read = Ref(None)
      let reader_during_write = Ref(false)
      assert_true(
        sibling.stage_effect_content(
          selected,
          reference,
          2,
          () => staged == 0,
          chunk => {
            close_during_read.val = Some(store.close())
            reader_during_write.val = sibling.reader is Some(_)
            writer.append(chunk).map(_ => staged += chunk.length())
          },
        )
        is Err(RecoveryRequired),
      )
      assert_true(close_during_read.val is Some(Err(CleanupPending)))
      assert_true(reader_during_write.val)
      assert_eq(staged, 2)
      assert_true(
        destination.inspect_file_generation("store-destination").unwrap()
        is None,
      )
      assert_true(
        destination.inspect_file_generation("partial-store-stage").unwrap()
        is Some({ size: 2L, .. }),
      )
      assert_true(sibling.reader is Some(_))
      assert_false(sibling.matches_confirmed(original))
      assert_true(
        sibling.stage_effect_content(selected, reference, 2, () => true, chunk => {
          staged += chunk.length()
          Ok(())
        })
        is Err(RecoveryRequired),
      )
      assert_eq(staged, 2)
      writer.cancel().unwrap()
      assert_true(
        destination.inspect_file_generation("partial-store-stage").unwrap()
        is None,
      )
      destination.close().unwrap()
    }
    assert_true(sibling.retry_cleanup().unwrap())

    let pending = store
      .prepare_captured_content_custody(original, interrupted)
      .unwrap()
    if committed {
      pending.restore().unwrap()
      pending.confirm(2).unwrap()
      assert_true(pending.matches_confirmed(original))
    } else {
      assert_true(pending.restore() is Err(StateCollision))
      assert_false(pending.matches_confirmed(original))
    }
    assert_true(pending.retry_cleanup().unwrap())
    let usage = store.capacity_usage().unwrap()
    assert_eq(
      (usage.reserved_bytes, usage.reserved_objects),
      (retained_bytes, retained_objects),
    )
    assert_true(store.close().unwrap())
  })
}

///|
#cfg(target="js")
test "capture recovery retires an interrupted holding before its commit" {
  captured_recovery_case("captured-content-terminal", committed=false)
}

///|
#cfg(target="js")
test "capture recovery preserves the original holding after lost commit acknowledgment" {
  captured_recovery_case("captured-content-terminal-return", committed=true)
}

///|
#cfg(target="js")
test "Model evidence shares a reservation and reopens its original files" {
  let path = writer_loan_test_directory()
  let authority = captured_recovery_cid("settled Model Store")
  let crypto = @signature.bind_local_crypto(
    @node_filesystem.node_local_crypto(),
  ).unwrap()
  defer crypto.close_checked().unwrap()
  let key = Bytes::makei(32, i => i.to_byte())
  let holdings = [
    captured_recovery_cid("settled one"),
    captured_recovery_cid("settled two"),
  ]
  let raw_bytes = b"response"
  let content_cid = "sha256:" + @sha.hex(raw_bytes)
  let descriptor = "{\"http_status\":200}"
  let raw_cid = captured_recovery_cid("entered Raw")
  let leaf_wire = "original outcome"
  let leaf_cid = captured_recovery_cid("settled outcome")
  let references : Array[Bytes] = []
  for initialize in [true, false] {
    captured_recovery_store(
      path,
      authority,
      initialize~,
      payload_bytes=65536L,
      max_objects=2L,
      store => {
        for index, holding in holdings {
          let child = if index == 0 {
            store
            .prepare_model_raw_payload_in_scope(
              (raw_cid, holding, descriptor, content_cid, raw_bytes.length()),
              raw_bytes,
              crypto,
              key,
            )
            .unwrap()
          } else {
            prepare_private_effect_custody(
              store, holding, "model_attempt_outcome", leaf_cid, leaf_wire, "model_evidence_custody",
              "model-evidence", "terminal", crypto, key,
            ).unwrap()
          }
          let interrupt_readback = initialize && index == 0
          if interrupt_readback {
            store.allocation_failure.val = Some(step => {
              if step == "model-evidence-after-persist-readback" {
                Some(Filesystem(@filesystem.Read("interrupted readback")))
              } else {
                None
              }
            })
          }
          let saved = store.with_write(write => {
            child.persist_model_evidence_file(write)
          })
          store.allocation_failure.val = None
          if interrupt_readback {
            assert_true(
              saved is Err(Filesystem(@filesystem.Read("interrupted readback"))),
            )
          } else {
            saved.unwrap()
          }
          let row = store
            .with_read(read => {
              child.read(read, model_files=true).map(value => value.0)
            })
            .unwrap()
          assert_eq(
            row.body.length(),
            @run_host.CLIENT_MODEL_EVIDENCE_FILE_REFERENCE_BYTES,
          )
          if initialize {
            references.push(row.body)
          } else {
            assert_eq(row.body, references[index])
          }
        }
        let (raw_observed, saved_wire) = store
          .with_publication_read(read => {
            let raw = store.observe_entered_model_raw_extent(
              (
                raw_cid,
                holdings[0],
                descriptor,
                content_cid,
                raw_bytes.length(),
              ),
              read.rows,
            )
            let verified = raw.bind(value => {
              read.verify_original(value.0, crypto, key)
            })
            let settled = holdings[1]
            let header = read.rows
              .observe_body_extent("model_evidence_custody", settled)
              .unwrap()
            let reference = read_model_evidence_file_reference(
              read.rows,
              settled,
              header,
              65536,
            ).unwrap()
            let wire = store.read_original_model_evidence_wire(
              read.rows,
              settled,
              header,
              reference,
              "model_attempt_outcome",
              leaf_cid,
              crypto,
              key,
            )
            Ok((verified, wire))
          })
          .unwrap()
        raw_observed.unwrap()
        assert_eq(saved_wire.unwrap(), leaf_wire)
        let (aggregate, usage, inline) = store
          .with_read(read => {
            Ok(
              (
                read.read_capacity("model_evidence_custody", "store").unwrap(),
                read.capacity_usage("model_evidence_custody").unwrap(),
                read.capacity_usage("publication_payload").unwrap(),
              ),
            )
          })
          .unwrap()
        assert_eq(
          (aggregate.reserved_objects, usage.reserved_objects),
          (2L, 2L),
        )
        assert_eq(aggregate.reserved_bytes, usage.reserved_bytes)
        assert_eq(inline.reserved_objects, 0L)
        let expected_pending = if initialize {
          @run_host.client_model_evidence_file_name(holdings[0])
        } else {
          None
        }
        let staged : Array[String] = []
        store
        .with_model_evidence_pending(create=false, (_, pending) => {
          let listed : Result[
            Result[Unit, Unit],
            @filesystem.NativeFilesystemIssue,
          ] = pending.scan_file_names(1L, name => {
            staged.push(name)
            Ok(())
          })
          listed.map_err(issue => Filesystem(issue)).map(_ => ())
        })
        .unwrap()
        |> ignore
        assert_eq(staged.length(), if initialize { 1 } else { 0 })
        assert_eq(staged.get(0), expected_pending)
        assert_true(store.close().unwrap())
      },
    )
  }
}

///|
#cfg(target="js")
test "stopped Model evidence returns the same private original after Journal reopen" {
  let path = writer_loan_test_directory()
  let authority = captured_recovery_cid("Model Store")
  let key = Bytes::makei(32, i => i.to_byte())
  let crypto = @signature.bind_local_crypto(
    @node_filesystem.node_local_crypto(),
  ).unwrap()
  defer crypto.close_checked().unwrap()
  let attempt = captured_recovery_cid("attempt")
  let slot = captured_recovery_cid("slot")
  let wire =
    $|{"attempt_cid":"\{attempt}","category":"result_unknown","failure":"result_unknown","slot_cid":"\{slot}","version":"actql-model-attempt-outcome/0.1"}
  let leaf = @publication.seal_run_evidence_value(
    "model_attempt_outcome", wire, 16384, 256, 8,
  ).unwrap()
  let aad = @publication.private_evidence_aad(
    "model_attempt_outcome",
    @publication.run_evidence_value_identity(leaf),
  ).unwrap()
  let address = captured_recovery_cid("entered holding")
  let foreign = captured_recovery_cid("second holding")
  let pending = Ref(false)
  let initial = Ref(b"")
  for initialize in [true, false] {
    captured_recovery_store(
      path,
      authority,
      initialize~,
      pending=() => pending.val,
      payload_bytes=65536L,
      max_objects=1L,
      store => {
        if initialize {
          let original = store.operation_original.unwrap()
          let write = store.database
            .enter_store_operation(Some(original))
            .unwrap()
          pending.val = true
          store.database.begin_immediate().unwrap()
          store
          .stage_stopped_model_leaf_in_journal_write(
            write,
            address,
            leaf,
            crypto,
            key,
            _ => true,
          )
          .unwrap()
          assert_true(
            store.stage_stopped_model_leaf_in_journal_write(
              write,
              foreign,
              leaf,
              crypto,
              key,
              _ => true,
            )
            is Err(Database(@sqlite.CapacityExceeded)),
          )
          store.database.commit().unwrap()
          let files = store.root
            .open_child_with_custody(".model-evidence")
            .unwrap()
          let staging = files.open_child_with_custody("pending").unwrap()
          let name = @run_host.client_model_evidence_file_name(address).unwrap()
          let generation = files.inspect_file_generation(name).unwrap().unwrap()
          let foreign_name = @run_host.client_model_evidence_file_name(foreign).unwrap()
          assert_eq(files.inspect_file_generation(foreign_name).unwrap(), None)
          assert_eq(
            staging.inspect_file_generation(foreign_name).unwrap(),
            None,
          )
          assert_eq(
            staging.inspect_file_generation(name).unwrap(),
            Some(generation),
          )
          let mut visited = 0
          let scan : Result[
            Result[Unit, Unit],
            @filesystem.NativeFilesystemIssue,
          ] = staging.scan_file_names(0L, _ => {
            visited += 1
            Ok(())
          })
          assert_true(scan is Err(@filesystem.CapacityExceeded))
          assert_eq(visited, 0)
          let budget = write
            .read_access()
            .capacity_usage("model_evidence_custody")
            .unwrap()
          assert_eq(
            (budget.reserved_bytes, budget.reserved_objects),
            (generation.size, 1L),
          )
          let mut offered = 0
          assert_true(
            store.recover_model_evidence_before_journal_write(write, _ => {
              offered += 1
              false
            })
            is Err(Database(@sqlite.CapacityExceeded)),
          )
          assert_eq(offered, 1)
          assert_true(store.pending_payload_verification is None)
          assert_eq(
            files.inspect_file_generation(name).unwrap(),
            Some(generation),
          )
          assert_eq(
            staging.inspect_file_generation(name).unwrap(),
            Some(generation),
          )
          let after_refusal = write
            .read_access()
            .capacity_usage("model_evidence_custody")
            .unwrap()
          assert_eq(
            (after_refusal.reserved_bytes, after_refusal.reserved_objects),
            (budget.reserved_bytes, budget.reserved_objects),
          )
          let verified = []
          store
          .recover_model_evidence_before_journal_write(write, bytes => {
            verified.push(bytes)
            true
          })
          .unwrap()
          assert_eq(verified, [generation.size])
          assert_true(store.pending_payload_verification is None)
          assert_eq(staging.inspect_file_generation(name).unwrap(), None)
          assert_eq(
            files.inspect_file_generation(name).unwrap(),
            Some(generation),
          )
          staging.close().unwrap()
          files.close().unwrap()
          original.leave_store().unwrap()
          pending.val = false
        }
        let row = store
          .with_read(read => {
            read
            .read_with_body_limit(
              "model_evidence_custody",
              address,
              @run_host.CLIENT_MODEL_EVIDENCE_FILE_REFERENCE_BYTES.to_int64(),
            )
            .map_err(issue => Database(issue))
          })
          .unwrap()
        assert_eq(row.revision, 0L)
        if initialize {
          initial.val = row.body
        } else {
          assert_eq(row.body, initial.val)
        }
        let reference = @run_host.ClientModelEvidenceFileReference::decode(
          row.body,
          65536,
        ).unwrap()
        let envelope = store
          .read_model_evidence_file(
            @run_host.client_model_evidence_file_name(address).unwrap(),
            reference,
          )
          .unwrap()
        assert_eq(
          open_original_private_evidence(
            crypto,
            key,
            aad,
            envelope,
            @publication.EvidenceLeaf,
          ).unwrap(),
          @utf8.encode(@publication.run_evidence_value_json(leaf)),
        )
      },
    )
  }
}

///|
#cfg(target="js")
extern "js" fn set_publication_test_store_mode(
  path : String,
  mode : Int32,
) -> Unit =
  #| (path, mode) => process.getBuiltinModule('node:fs').chmodSync(path, mode)

///|
#cfg(target="js")
test "refused allocation returns only its reservation while the original directory is read-only" {
  let path = writer_loan_test_directory()
  let authority = captured_recovery_cid("refused-allocation")
  let root = path + "/results"
  let cid = captured_recovery_cid("refused-payload")
  let request = @payload.prepare_publication_payload_request(
    authority,
    cid,
    captured_recovery_cid("material"),
    cid,
    cid,
    cid,
    cid,
    cid,
    16L,
    1L,
  ).unwrap()
  captured_recovery_store(path, authority, initialize=true, store => {
    let sibling = store.root.create_writer("sibling-stage", 8L).unwrap()
    sibling.append(b"original").unwrap()
    let generation = sibling.seal("sibling").unwrap()
    let refuse = Ref(false)
    store.observe_allocation(step => {
      if step == "allocation-recorded" {
        refuse.val = true
        set_publication_test_store_mode(root, 0o500)
      }
    })
    let failure = {
      defer set_publication_test_store_mode(root, 0o700)
      store.begin_payload(request)
    }
    assert_true(refuse.val)
    assert_true(failure is Err(Filesystem(@filesystem.GenerationMismatch)))
    let usage = store.capacity_usage().unwrap()
    assert_eq((usage.reserved_bytes, usage.reserved_objects), (0L, 0L))
    assert_eq(
      store.root.inspect_directory(allocation_name(request, 1L)).unwrap(),
      None,
    )
    assert_eq(
      store.root.inspect_generation("sibling").unwrap(),
      Some(generation),
    )
    assert_true(store.close().unwrap())
  })
}

///|
#cfg(target="js")
test "private Effect Capture keeps its original reservation until authenticated return after reopen" {
  let path = writer_loan_test_directory()
  let authority = captured_recovery_cid("Effect Store")
  let holding = captured_recovery_cid("private Effect Capture")
  let wire = "[{\"value\":7}]"
  let semantic = captured_recovery_cid(wire)
  let key = Bytes::makei(32, i => i.to_byte())
  let crypto = @signature.bind_local_crypto(
    @node_filesystem.node_local_crypto(),
  ).unwrap()
  defer crypto.close_checked().unwrap()
  let original = Ref(b"")
  for phase in ["commit", "return", "reopen"] {
    captured_recovery_store(
      path,
      authority,
      initialize=phase == "commit",
      payload_bytes=65536L,
      max_objects=1L,
      store => {
        fn prepare(secret : Bytes) {
          prepare_private_effect_custody(
            store, holding, "effect_capture", semantic, wire, "effect_capture_custody",
            "effect-capture", "retired", crypto, secret,
          ).unwrap()
        }
        let child = prepare(key)
        if phase == "commit" {
          store.with_write(write => child.persist(write)).unwrap()
          original.val = child.envelope
        }
        let (row, retired) = store.with_read(read => child.read(read)).unwrap()
        let usage = store.capacity_usage().unwrap()
        if phase == "reopen" {
          assert_true(retired)
          assert_eq(row.revision, 1L)
          assert_eq(row.body, b"retired")
          assert_eq((usage.reserved_bytes, usage.reserved_objects), (0L, 0L))
          assert_true(
            store.with_write(write => child.persist(write))
            is Err(RecoveryRequired),
          )
        } else {
          assert_false(retired)
          assert_eq(row.revision, 0L)
          assert_eq(row.body, original.val)
          assert_eq(
            (usage.reserved_bytes, usage.reserved_objects),
            (original.val.length().to_int64(), 1L),
          )
          if phase == "return" {
            let foreign = prepare(Bytes::make(32, 0))
            assert_true(
              store.with_write(write => foreign.retry_cleanup(write))
              is Err(PrivateEvidence(_)),
            )
            let (same, stopped) = store
              .with_read(read => child.read(read))
              .unwrap()
            assert_false(stopped)
            assert_eq(same.revision, 0L)
            assert_eq(same.body, original.val)
            assert_eq(
              store.capacity_usage().unwrap().reserved_bytes,
              usage.reserved_bytes,
            )
            assert_true(
              store.with_write(write => child.retry_cleanup(write)).unwrap(),
            )
            assert_false(
              store.with_write(write => child.retry_cleanup(write)).unwrap(),
            )
          }
        }
      },
    )
  }
}
