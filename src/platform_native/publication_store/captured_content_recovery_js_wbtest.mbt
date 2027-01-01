///|
#cfg(target="js")
fn captured_recovery_store(
  path : String,
  authority : String,
  initialize~ : Bool,
  route~ : (Int32) -> Int32 = _ => 0,
  pending~ : () -> Bool = () => false,
  refuse_unlink~ : (String) -> Bool = _ => false,
  observe_read_open~ : (String) -> Unit = _ => (),
  payload_bytes~ : Int64 = 64L,
  max_objects~ : Int64 = 4L,
  record_bytes~ : Int64 = 65536L,
  journal_bytes~ : Int64? = None,
  lose_commit_reply~ : Ref[Bool]? = None,
  run : (Store) -> Unit raise,
) -> Unit raise {
  let filesystem = @node_filesystem.node_local_filesystem()
  let primitives = {
    ..filesystem,
    open_advisory_lock: None,
    open_read: name => {
      (filesystem.open_read)(name).map(opened => {
        observe_read_open(name)
        opened
      })
    },
    unlink: name => {
      if refuse_unlink(name) {
        Err(@filesystem.Cleanup("original unlink refused"))
      } else {
        (filesystem.unlink)(name)
      }
    },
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
  let journal_path = path + "/" + filename
  let journal_limit = journal_bytes.unwrap_or(record_bytes)
  let database = match lose_commit_reply {
    Some(reply) => {
      let registration = @local_journal.registration()
      let (connection, fresh) = (registration.connect)(
        journal_path,
        if initialize {
          Fresh
        } else {
          Existing
        },
        None,
      ).unwrap()
      assert_eq(fresh, initialize)
      @sqlite.use_pinned_local_journal(
        {
          ..connection,
          transaction_step: step => {
            let observed = (connection.transaction_step)(step)
            if reply.val &&
              step is @run_host.Commit &&
              observed.result is Ok(_) &&
              observed.state is Some(Ok(@run_host.NoActiveTransaction)) {
              reply.val = false
              {
                ..observed,
                result: Err({
                  reply: @run_host.StepReplyLost,
                  cause: @sqlite.Physical("test lost the original COMMIT reply"),
                }),
              }
            } else {
              observed
            }
          },
        },
        journal_limit,
      )
    }
    None =>
      match
        @local_journal.open_host_journal(
          journal_path, initialize, journal_limit,
        ) {
        Ok(database) => database
        Err(@sqlite.Physical(message)) => fail(message)
        Err(@sqlite.DatabaseClosed) =>
          fail("The selected Journal could not open")
        Err(_) => fail("Unexpected Journal open refusal")
      }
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
fn generated_recovery_fixture(
  authority : String,
) -> (
  @publication.GeneratedContentBinding,
  @admitted.ReferenceLimits,
  @publication.GeneratedContentReference,
  @publication.GeneratedContentBacking,
) raise {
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
  let output = @publication.start_generated_content_backing(encoder)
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
  (binding, limits, original, output)
}

///|
#cfg(target="js")
fn generated_recovery_case(step : String, committed~ : Bool) -> Unit raise {
  let path = writer_loan_test_directory()
  let authority = captured_recovery_cid("generated-store")
  let (binding, limits, original, output) = generated_recovery_fixture(
    authority,
  )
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
      pending.persist_generated_backing(output)
      is Err(Filesystem(@filesystem.Write("generated commit interrupted"))),
    )
    store.allocation_failure.val = None
    assert_true(
      pending.persist_generated_backing(output) is Err(RecoveryRequired),
    )
    // A missing commit reply cannot prove this generation is safe to discard.
    assert_true(
      pending.abandon_unpublished_generated(
        before_stop=store.operation_original.unwrap(),
      )
      is Err(StateCollision),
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
test "generated recovery returns private Content on its own live Store before the capacity stop" {
  let authority = captured_recovery_cid("generated-store")
  let (_, _, reference, output) = generated_recovery_fixture(authority)
  let closing = Ref(false)
  let path = writer_loan_test_directory()
  captured_recovery_store(
    path,
    authority,
    initialize=true,
    route=tag => {
      if tag == 4 {
        closing.val = true
      }
      if tag == 0 && closing.val {
        41
      } else {
        0
      }
    },
    store => {
      let original = store.operation_original.unwrap()
      let custody = store
        .prepare_generated_content_custody(
          reference,
          captured_recovery_cid("private-holding"),
        )
        .unwrap()
      custody.persist_generated_backing(output).unwrap()
      custody.confirm(4).unwrap()
      let generation = custody.generation.unwrap()
      captured_recovery_store(
        writer_loan_test_directory(),
        authority,
        initialize=true,
        other => {
          assert_true(
            custody.abandon_unpublished_generated(
              before_stop=other.operation_original.unwrap(),
            )
            is Err(StateCollision),
          )
          assert_true(other.close().unwrap())
        },
      )
      assert_true(store.root.verify_generation(custody.name, generation))
      assert_true(custody.matches_generated_confirmed(reference))
      let held = store.capacity_usage().unwrap()
      assert_eq((held.reserved_bytes, held.reserved_objects), (18L, 1L))
      assert_true(
        custody.abandon_unpublished_generated(before_stop=original).unwrap(),
      )
      assert_false(closing.val)
      assert_true(store.root.inspect_generation(custody.name).unwrap() is None)
      assert_true(store.matches_original_operation(original))
      let released = store.capacity_usage().unwrap()
      assert_eq((released.reserved_bytes, released.reserved_objects), (0L, 0L))
      assert_true(store.close().unwrap())
    },
  )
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
extern "js" fn replace_model_evidence_generation_for_test(
  path : String,
) -> () -> Unit =
  #| path => {
  #|   const fs = process.getBuiltinModule("node:fs");
  #|   const original = path + ".test-original";
  #|   fs.renameSync(path, original);
  #|   fs.copyFileSync(original, path, fs.constants.COPYFILE_EXCL);
  #|   return () => fs.renameSync(original, path);
  #| }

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
  let reject = Ref(false)
  let settled_name = @run_host.client_model_evidence_file_name(holdings[1]).unwrap()
  let settled_custody = (store, key) => {
    prepare_private_effect_custody(
      store,
      holdings[1],
      "model_attempt_outcome",
      leaf_cid,
      leaf_wire,
      "model_evidence_custody",
      "model-evidence",
      "terminal",
      crypto,
      key,
    ).unwrap()
  }
  for initialize in [true, false] {
    captured_recovery_store(
      path,
      authority,
      initialize~,
      refuse_unlink=name => {
        reject.val && name.has_suffix("/.model-evidence/" + settled_name)
      },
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
            settled_custody(store, key)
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
            assert_true(
              store.with_write(write => {
                child.retry_model_evidence_file_cleanup(write)
              })
              is Err(RecoveryRequired),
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
            let original = store
              .observe_model_evidence(read.rows, settled, 65536)
              .unwrap()
            let wire = store.read_original_model_evidence_wire(
              read.rows,
              settled,
              original,
              "model_attempt_outcome",
              leaf_cid,
              @publication.StoreRecord(65536),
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
        if !initialize {
          let original = settled_custody(store, key)
          let wrong_key = settled_custody(store, Bytes::make(32, b'X'))
          let different = prepare_private_effect_custody(
            store,
            holdings[1],
            "model_attempt_outcome",
            raw_cid,
            leaf_wire,
            "model_evidence_custody",
            "model-evidence",
            "different terminal",
            crypto,
            key,
          ).unwrap()
          for custody in [wrong_key, different] {
            assert_true(
              store.with_write(write => {
                custody.retry_model_evidence_file_cleanup(write)
              })
              is Err(PrivateEvidence(@signature.CipherRejected)),
            )
          }
          let full = (
            2L,
            2L,
            aggregate.reserved_bytes,
            2L,
            aggregate.reserved_bytes,
          )
          assert_eq(model_evidence_capacity_census(store, 2L), full)
          let files = store.root
            .open_child_with_custody(".model-evidence")
            .unwrap()
          let generation = files
            .inspect_file_generation(settled_name)
            .unwrap()
            .unwrap()
          reject.val = true
          assert_true(
            store.with_write(write => {
              original.retry_model_evidence_file_cleanup(write)
            })
            is Err(Filesystem(@filesystem.Cleanup("original unlink refused"))),
          )
          assert_eq(
            files.inspect_file_generation(settled_name).unwrap(),
            Some(generation),
          )
          files.close().unwrap()
          let observed = store
            .with_read(read => original.read(read, model_files=true))
            .unwrap()
          assert_eq(observed.0.body, references[1])
          assert_false(observed.1)
          assert_eq(model_evidence_capacity_census(store, 2L), full)
        }
        assert_true(store.close().unwrap())
      },
    )
  }
  captured_recovery_store(
    path,
    authority,
    initialize=false,
    payload_bytes=65536L,
    max_objects=2L,
    store => {
      let original = settled_custody(store, key)
      let resumed = store
        .with_read(read => original.read(read, model_files=true))
        .unwrap()
      assert_eq(resumed.0.body, references[1])
      {
        let restore = replace_model_evidence_generation_for_test(
          path + "/results/.model-evidence/" + settled_name,
        )
        defer restore()
        let files = store.root
          .open_child_with_custody(".model-evidence")
          .unwrap()
        defer files.close().unwrap()
        let foreign = files
          .inspect_file_generation(settled_name)
          .unwrap()
          .unwrap()
        assert_true(
          store.with_write(write => {
            original.retry_model_evidence_file_cleanup(write)
          })
          is Err(Filesystem(@filesystem.GenerationMismatch)),
        )
        assert_eq(
          files.inspect_file_generation(settled_name).unwrap(),
          Some(foreign),
        )
      }
      assert_true(
        store.with_write(write => original.persist_model_evidence_file(write))
        is Err(RecoveryRequired),
      )
      assert_true(
        store
        .with_write(write => original.retry_model_evidence_file_cleanup(write))
        .unwrap()
        is Some(true),
      )
      assert_true(
        store
        .with_write(write => original.retry_model_evidence_file_cleanup(write))
        .unwrap()
        is Some(false),
      )
      assert_true(
        store.with_write(write => original.persist_model_evidence_file(write))
        is Err(RecoveryRequired),
      )
      let raw = store
        .prepare_model_raw_payload_in_scope(
          (raw_cid, holdings[0], descriptor, content_cid, raw_bytes.length()),
          raw_bytes,
          crypto,
          key,
        )
        .unwrap()
      let sibling = store
        .with_read(read => raw.read(read, model_files=true))
        .unwrap()
      assert_eq(sibling.0.body, references[0])
      let bytes = raw.reservation_bytes
      assert_eq(
        model_evidence_capacity_census(store, 2L),
        (1L, 1L, bytes, 1L, bytes),
      )
      assert_true(store.close().unwrap())
    },
  )
}

///|
#cfg(target="js")
test "Model evidence cleanup fences unstored handles and preserves pending files" {
  let path = writer_loan_test_directory()
  let authority = captured_recovery_cid("Model cleanup Store")
  let scope = captured_recovery_cid("Model cleanup scope")
  let slot = captured_recovery_cid("Model cleanup slot")
  let attempt = captured_recovery_cid("Model cleanup attempt")
  let wire =
    $|{"attempt_cid":"\{attempt}","category":"result_unknown","failure":"result_unknown","slot_cid":"\{slot}","version":"actql-model-attempt-outcome/0.1"}
  let leaf = @publication.seal_run_evidence_value(
    "model_attempt_outcome", wire, 16384, 256, 8,
  ).unwrap()
  let crypto = @signature.bind_local_crypto(
    @node_filesystem.node_local_crypto(),
  ).unwrap()
  defer crypto.close_checked().unwrap()
  let key = Bytes::makei(32, i => i.to_byte())
  let prepare = fn(store : Store, run : String) -> ModelEvidenceCustody {
    store
    .prepare_model_evidence_custody(
      model_evidence_capacity_definition(run),
      scope,
      slot,
      attempt,
      leaf,
      crypto,
      key,
    )
    .unwrap()
  }
  for initialize in [true, false] {
    captured_recovery_store(
      path,
      authority,
      initialize~,
      payload_bytes=65536L,
      store => {
        let unstored = prepare(store, "unstored-before-cleanup")
        let child = unstored.private_custody
        let staged = prepare(store, "pending-before-cleanup")
        let pending = staged.private_custody
        let damaged = prepare(store, "invalid-cleanup-marker")
        let damaged_holding = damaged.private_custody.holding
        let name = @run_host.client_model_evidence_file_name(pending.holding).unwrap()
        if initialize {
          assert_true(unstored.confirm() is Err(Database(@sqlite.NotFound)))
          assert_false(unstored.retry_cleanup().unwrap())
          store
          .with_write(write => {
            store.database.begin_immediate().unwrap()
            store
            .stage_model_evidence_envelope_in_scope(
              write,
              pending.holding,
              pending.envelope.length(),
              () => Ok(pending.envelope),
            )
            .unwrap()
            |> ignore
            store.database.rollback().unwrap()
            write
            .insert(
              MODEL_EVIDENCE_FILE_RETIREMENT,
              damaged_holding,
              b"invalid marker",
            )
            .map_err(issue => Database(issue))
          })
          .unwrap()
          |> ignore
          let files = store.root
            .open_child_with_custody(".model-evidence")
            .unwrap()
          let pending_dir = files.open_child_with_custody("pending").unwrap()
          let staged_generation = pending_dir
            .inspect_file_generation(name)
            .unwrap()
            .unwrap()
          files.reclaim_file_generation(name, staged_generation).unwrap()
          pending_dir.close().unwrap()
          files.close().unwrap()
        } else {
          assert_false(unstored.retry_cleanup().unwrap())
        }
        assert_true(unstored.persist() is Err(RecoveryRequired))
        assert_true(staged.retry_cleanup() is Err(RecoveryRequired))
        assert_true(damaged.retry_cleanup() is Err(StateCollision))
        let (tombstone, retirement, pending_row, damaged_row, marker) = store
          .with_read(read => {
            Ok(
              (
                read.read(child.table, child.holding).unwrap(),
                read.read_header(MODEL_EVIDENCE_FILE_RETIREMENT, child.holding),
                read.read_header(pending.table, pending.holding),
                read.read_header(pending.table, damaged_holding),
                read
                .read(MODEL_EVIDENCE_FILE_RETIREMENT, damaged_holding)
                .unwrap(),
              ),
            )
          })
          .unwrap()
        assert_eq(tombstone.body, child.terminal)
        assert_true(retirement is Err(@sqlite.NotFound))
        assert_true(pending_row is Err(@sqlite.NotFound))
        assert_true(damaged_row is Err(@sqlite.NotFound))
        assert_eq((marker.revision, marker.body), (0L, b"invalid marker"))
        assert_eq(
          store.database.database_usage().unwrap().reservation_count,
          0L,
        )
        let (committed_file, staged_file) = store
          .with_model_evidence_pending(create=false, (files, pending_dir) => {
            Ok(
              (
                files.inspect_file_generation(name).unwrap(),
                pending_dir.inspect_file_generation(name).unwrap(),
              ),
            )
          })
          .unwrap()
          .unwrap()
        assert_eq(committed_file, None)
        assert_true(staged_file is Some(_))
        assert_true(store.close().unwrap())
      },
    )
  }
}

///|
#cfg(target="js")
test "legacy inline Model evidence retains its tombstone and exact release" {
  let path = writer_loan_test_directory()
  let authority = captured_recovery_cid("legacy Model Store")
  let crypto = @signature.bind_local_crypto(
    @node_filesystem.node_local_crypto(),
  ).unwrap()
  defer crypto.close_checked().unwrap()
  let key = Bytes::makei(32, i => i.to_byte())
  let definition = model_evidence_capacity_definition("legacy-model-run")
  let scope = captured_recovery_cid("legacy scope")
  let slot = captured_recovery_cid("legacy slot")
  let attempt = captured_recovery_cid("legacy attempt")
  let wire =
    $|{"attempt_cid":"\{attempt}","category":"result_unknown","failure":"result_unknown","slot_cid":"\{slot}","version":"actql-model-attempt-outcome/0.1"}
  let leaf = @publication.seal_run_evidence_value(
    "model_attempt_outcome", wire, 16384, 256, 8,
  ).unwrap()
  captured_recovery_store(
    path,
    authority,
    initialize=true,
    payload_bytes=65536L,
    store => {
      let original = store
        .prepare_model_evidence_custody(
          definition, scope, slot, attempt, leaf, crypto, key,
        )
        .unwrap()
      let child = original.private_custody
      store.with_write(write => child.persist(write)).unwrap()
      original.confirm().unwrap() |> ignore
      assert_eq(store.database.database_usage().unwrap().reservation_count, 1L)
      store.allocation_failure.val = Some(step => {
        if step == "model-evidence-before-capacity-release" {
          Some(StateCollision)
        } else {
          None
        }
      })
      assert_true(original.retry_cleanup() is Err(StateCollision))
      assert_true(original.confirm() is Err(RecoveryRequired))
      assert_eq(store.database.database_usage().unwrap().reservation_count, 1L)
      store.allocation_failure.val = None
      assert_true(original.retry_cleanup().unwrap())
      assert_false(original.retry_cleanup().unwrap())
      assert_true(original.persist() is Err(RecoveryRequired))
      assert_eq(store.database.database_usage().unwrap().reservation_count, 0L)
      let terminal = store.with_read(read => child.read(read)).unwrap()
      assert_true(terminal.1)
      assert_eq(terminal.0.body, child.terminal)
      assert_true(store.close().unwrap())
    },
  )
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
test "refused allocation returns its original reservation before becoming a Store refusal" {
  let path = writer_loan_test_directory()
  let authority = captured_recovery_cid("refused-allocation")
  let root = path + "/results"
  let refuse_return = Ref(false)
  captured_recovery_store(
    path,
    authority,
    initialize=true,
    route=tag => if tag == 3 && refuse_return.val { 41 } else { 0 },
    store => {
      let sibling = store.root.create_writer("sibling-stage", 8L).unwrap()
      sibling.append(b"original").unwrap()
      let generation = sibling.seal("sibling").unwrap()
      for (mode, lost_ack) in [(0o500, false), (0o555, false), (0o555, true)] {
        let material = captured_recovery_cid(
          mode.to_string() + "-" + lost_ack.to_string(),
        )
        let request = shared_capacity_result_request(authority, material, 16L)
        let observed = Ref(false)
        store.observe_allocation(step => {
          if step == "allocation-recorded" {
            observed.val = true
            set_publication_test_store_mode(root, mode)
            refuse_return.val = lost_ack
          }
        })
        let failure = {
          defer set_publication_test_store_mode(root, 0o700)
          store.begin_payload(request)
        }
        assert_true(observed.val)
        if lost_ack {
          assert_true(
            failure
            is Err(
              OperationRouting(
                Some(PayloadCreationRefused(PermissionDenied)),
                _,
              ),
            ),
          )
          refuse_return.val = false
          assert_true(store.reconcile_original_return().unwrap())
        } else {
          assert_true(failure is Err(PayloadCreationRefused(PermissionDenied)))
        }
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
      }
      assert_true(store.close().unwrap())
    },
  )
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

///|
#cfg(target="js")
test "private Effect Capture reopens its exact split holding across storage interruptions" {
  let authority = captured_recovery_cid("split Effect Store")
  let definition = model_evidence_capacity_definition("split-capture-run")
  let holding = @publication.effect_computation_record_holding_cid(
    definition, authority,
  ).unwrap()
  let wire = "[{\"value\":\"" + "列".repeat(65536) + "\"}]"
  let semantic = captured_recovery_cid(wire)
  let envelope_bytes = @publication.private_evidence_record_bytes(
      @utf8.encode(wire).length(),
    )
    .unwrap()
    .to_int64()
  let record_limit = envelope_bytes - 1L
  let journal_limit = @run_host.CLIENT_RUN_JOURNAL_BODY_BYTES.to_int64()
  assert_true(record_limit > journal_limit)
  let key = Bytes::makei(32, i => i.to_byte())
  let crypto = @signature.bind_local_crypto(
    @node_filesystem.node_local_crypto(),
  ).unwrap()
  defer crypto.close_checked().unwrap()
  for
    (cut, committed) in [
      ("effect-capture-before-persist", false),
      ("effect-capture-after-persist-readback", true),
    ] {
    let path = writer_loan_test_directory()
    let original = Ref(b"")
    let prepare = (store : Store) => {
      prepare_private_effect_custody(
        store, holding, "effect_capture", semantic, wire, "effect_capture_custody",
        "effect-capture", "retired", crypto, key,
      ).unwrap()
    }
    captured_recovery_store(
      path,
      authority,
      initialize=true,
      payload_bytes=envelope_bytes + 72L,
      max_objects=3L,
      record_bytes=record_limit,
      journal_bytes=Some(journal_limit),
      store => {
        let child = prepare(store)
        original.val = child.envelope
        store.allocation_failure.val = Some(step => {
          if step == cut {
            Some(StateCollision)
          } else {
            None
          }
        })
        assert_true(
          store.with_write(write => child.persist(write)) is Err(StateCollision),
        )
        store.allocation_failure.val = None
        assert_true(store.close().unwrap())
      },
    )
    captured_recovery_store(
      path,
      authority,
      initialize=false,
      payload_bytes=envelope_bytes + 72L,
      max_objects=3L,
      record_bytes=record_limit,
      journal_bytes=Some(journal_limit),
      store => {
        let child = prepare(store)
        let seen : Result[Result[String, Unit], NativePublicationStoreIssue] = store.observe_effect_capture(
          definition,
          semantic,
          crypto,
          _ => Ok(key),
          standalone_publication_read_entry(),
        )
        let used = store.capacity_usage().unwrap()
        if committed {
          assert_eq(seen.unwrap().unwrap(), wire)
          assert_eq(
            (used.reserved_bytes, used.reserved_objects),
            (envelope_bytes + 72L, 3L),
          )
          let first_key = holding + ":0"
          assert_true(
            store.database.read(effect_capture_parts_namespace, first_key)
            is Err(@sqlite.BodyTooLarge),
          )
          let read_first = () => {
            store
            .with_read(read => {
              read_publication_bounded_row(
                read, effect_capture_parts_namespace, first_key, record_limit,
              ).map_err(issue => Database(issue))
            })
            .unwrap()
          }
          let first = read_first()
          let second = store.database
            .read(effect_capture_parts_namespace, holding + ":1")
            .unwrap()
          assert_eq(first.body.length().to_int64(), record_limit)
          assert_eq(second.body.length(), 1)
          assert_eq(first.body + second.body, original.val)
          // A fresh owner can confirm the same holding without rewriting either part.
          store.with_write(write => child.persist(write)).unwrap()
          assert_eq(read_first().body, first.body)
          assert_eq(
            store.database
            .read(effect_capture_parts_namespace, holding + ":1")
            .unwrap().body,
            second.body,
          )
          assert_true(
            store.with_write(write => child.retry_cleanup(write)).unwrap(),
          )
          assert_false(
            store.with_write(write => child.retry_cleanup(write)).unwrap(),
          )
        } else {
          assert_true(seen is Err(Database(@sqlite.NotFound)))
          assert_eq((used.reserved_bytes, used.reserved_objects), (0L, 0L))
        }
        assert_true(
          store.database.read(effect_capture_parts_namespace, holding + ":0")
          is Err(@sqlite.NotFound),
        )
        assert_true(
          store.database.read(effect_capture_parts_namespace, holding + ":1")
          is Err(@sqlite.NotFound),
        )
        let remaining = store.capacity_usage().unwrap()
        assert_eq(
          (remaining.reserved_bytes, remaining.reserved_objects),
          (0L, 0L),
        )
        assert_true(store.close().unwrap())
      },
    )
  }
}

///|
#cfg(target="js")
fn model_evidence_capacity_definition(
  run_id : String,
) -> @publication.PublicationContract {
  let plan = captured_recovery_cid("capacity plan")
  let template = captured_recovery_cid("capacity template")
  let authorization = captured_recovery_cid("capacity authorization")
  let inputs = captured_recovery_cid("capacity inputs")
  let wire =
    $|{"version":"actql-run-definition/0.1","scope_id":"scope","run_id":"\{run_id}","compiled_plan_cid":"\{plan}","invocation_template_cid":"\{template}","authorization_context_cid":"\{authorization}","input_artifact_set_cid":"\{inputs}","created_at":"2026-09-18T00:00:00.000Z","valid_until":"2026-09-18T04:00:00.000Z"}
  @publication.seal_publication_contract("run_definition", wire, 4096, 256, 8).unwrap()
}

///|
#cfg(target="js")
fn model_evidence_capacity_census(
  store : Store,
  max_objects : Int64,
) -> (Int64, Int64, Int64, Int64, Int64) {
  let namespace_name = "model_evidence_custody"
  let (rows, reserved_objects, reserved_bytes) = store
    .with_read(read => {
      let usage = read.capacity_usage(namespace_name).unwrap()
      let inline = read.capacity_usage("publication_payload").unwrap()
      guard inline.reserved_objects == 0L && inline.reserved_bytes == 0L else {
        return Err(StateCollision)
      }
      let physical = store.database.database_usage().unwrap()
      match read.read_capacity(namespace_name, "store") {
        Ok(row) if physical.reservation_count == 1L &&
          usage.reserved_objects > 0L &&
          row.reserved_objects == usage.reserved_objects &&
          row.reserved_bytes == usage.reserved_bytes => ()
        Err(@sqlite.NotFound) if physical.reservation_count == 0L &&
          usage.reserved_objects == 0L &&
          usage.reserved_bytes == 0L => ()
        _ => return Err(StateCollision)
      }
      let mut count = 0L
      let mut after = ""
      while count <= max_objects {
        match read.scan_after(namespace_name, after) {
          Ok(row) => {
            guard row.revision == 0L &&
              row.body.length() ==
              @run_host.CLIENT_MODEL_EVIDENCE_FILE_REFERENCE_BYTES else {
              return Err(StateCollision)
            }
            count += 1L
            after = row.key
          }
          Err(@sqlite.NotFound) => break
          Err(issue) => return Err(Database(issue))
        }
      }
      Ok((count, usage.reserved_objects, usage.reserved_bytes))
    })
    .unwrap()
  let mut files = 0L
  let mut file_bytes = 0L
  store
  .with_model_evidence_pending(create=false, (root, pending) => {
    let empty : Result[Result[Unit, NativePublicationStoreIssue], _] = pending.scan_file_names(
      1L,
      _ => Err(StateCollision),
    )
    empty.map_err(issue => Filesystem(issue)).bind(result => result).unwrap()
    root
    .scan_file_names(max_objects + 1L, name => {
      if name != "pending" {
        match root.inspect_file_generation(name) {
          Ok(Some(file)) => {
            files += 1L
            file_bytes += file.size
          }
          Ok(None) => return Err(StateCollision)
          Err(issue) => return Err(Filesystem(issue))
        }
      }
      Ok(())
    })
    .map_err(issue => Filesystem(issue))
    .bind(result => result)
  })
  .unwrap()
  |> ignore
  (rows, reserved_objects, reserved_bytes, files, file_bytes)
}

///|
#cfg(target="js")
test "Model evidence capacity keeps original files through reopen and owning cleanup" {
  let path = writer_loan_test_directory()
  let authority = captured_recovery_cid("Model capacity Store")
  let scope = captured_recovery_cid("Model capacity scope")
  let main = model_evidence_capacity_definition("capacity-model-run")
  let sibling = model_evidence_capacity_definition("sibling-model-run")
  let crypto = @signature.bind_local_crypto(
    @node_filesystem.node_local_crypto(),
  ).unwrap()
  defer crypto.close_checked().unwrap()
  let key = Bytes::makei(32, i => i.to_byte())
  let kind = "model_attempt_outcome"
  let max_objects = 48
  let sibling_index = max_objects - 1
  let cids : Map[String, Unit] = Map([])
  let mut saved_bytes = 0L
  let mut sibling_bytes = 0L
  let original = index => {
    let definition = if index == sibling_index { sibling } else { main }
    let slot = captured_recovery_cid("capacity slot \{index}")
    let attempt = captured_recovery_cid("capacity attempt \{index}")
    let body =
      $|{"attempt_cid":"\{attempt}","category":"result_unknown","failure":"result_unknown","slot_cid":"\{slot}","version":"actql-model-attempt-outcome/0.1"}
    let leaf = @publication.seal_run_evidence_value(kind, body, 16384, 256, 8).unwrap()
    (definition, slot, attempt, leaf)
  }
  for initialize in [true, false] {
    captured_recovery_store(
      path,
      authority,
      initialize~,
      payload_bytes=16L * 1024L * 1024L,
      max_objects=max_objects.to_int64(),
      store => {
        let reopened : Array[ModelEvidenceCustody] = []
        for index in 0..<max_objects {
          let (definition, slot, attempt, leaf) = original(index)
          let cid = @publication.run_evidence_value_identity(leaf)
          if initialize {
            assert_false(cids.contains(cid))
            cids[cid] = ()
            let custody = store
              .prepare_model_evidence_custody(
                definition, scope, slot, attempt, leaf, crypto, key,
              )
              .unwrap()
            custody.persist().unwrap()
            let bytes = custody.reserved_bytes()
            saved_bytes += bytes
            if index == sibling_index {
              sibling_bytes = bytes
            }
            assert_eq(
              @publication.run_evidence_value_identity(
                custody.confirm().unwrap(),
              ),
              cid,
            )
          } else {
            let read_leaf = (selected_scope, read_key) => {
              store.with_publication_read(read => {
                read
                .model_settlement_restore_construction(
                  definition,
                  selected_scope,
                  slot,
                  attempt,
                  Outcome,
                  cid,
                )
                .bind(model => {
                  read.read_original_wire(model.0, crypto, read_key)
                })
              })
            }
            let wire = read_leaf(scope, key).unwrap()
            if index == sibling_index {
              assert_true(
                read_leaf(captured_recovery_cid("foreign capacity scope"), key)
                is Err(Database(@sqlite.NotFound)),
              )
              assert_true(
                read_leaf(scope, Bytes::make(32, 0))
                is Err(PrivateEvidence(@signature.CipherRejected)),
              )
            }
            let observed = @publication.admit_run_evidence_value(
              kind, wire, 16384, 256, 8,
            ).unwrap()
            assert_true(cids.contains(cid))
            assert_eq(@publication.run_evidence_value_identity(observed), cid)
            assert_eq(wire, @publication.run_evidence_value_json(leaf))
            // The fixture keeps the original writer input for owning cleanup.
            reopened.push(
              store
              .prepare_model_evidence_custody(
                definition, scope, slot, attempt, leaf, crypto, key,
              )
              .unwrap(),
            )
          }
        }
        let count = max_objects.to_int64()
        let full = (count, count, saved_bytes, count, saved_bytes)
        assert_eq(model_evidence_capacity_census(store, count), full)
        if !initialize {
          let (definition, slot, attempt, leaf) = original(max_objects)
          let excess = store
            .prepare_model_evidence_custody(
              definition, scope, slot, attempt, leaf, crypto, key,
            )
            .unwrap()
          assert_true(
            excess.persist() is Err(Database(@sqlite.CapacityExceeded)),
          )
          assert_true(
            store.with_publication_read(read => {
              read.model_settlement_restore_construction(
                definition,
                scope,
                slot,
                attempt,
                Outcome,
                @publication.run_evidence_value_identity(leaf),
              )
            })
            is Err(Database(@sqlite.NotFound)),
          )
          assert_eq(model_evidence_capacity_census(store, count), full)
          println(
            "Model evidence after reopen and typed refusal: \{count} rows, reserved objects and files; one aggregate reservation with \{saved_bytes} reserved and physical bytes",
          )
          for index in 0..<sibling_index {
            let retired = reopened[index].retry_cleanup()
            if retired is Err(_) {
              let state_collision = retired is Err(StateCollision)
              let (rows, objects, bytes, files, file_bytes) = model_evidence_capacity_census(
                store, count,
              )
              println(
                "Owning cleanup at \{index}: StateCollision=\{state_collision}; rows=\{rows}, objects=\{objects}, reservation_bytes=\{bytes}, files=\{files}, file_bytes=\{file_bytes}",
              )
            }
            assert_true(retired.unwrap())
          }
          assert_eq(
            model_evidence_capacity_census(store, count),
            (1L, 1L, sibling_bytes, 1L, sibling_bytes),
          )
          let sibling_original = original(sibling_index).3
          let sibling_read = reopened[sibling_index].confirm().unwrap()
          assert_eq(
            @publication.run_evidence_value_json(sibling_read),
            @publication.run_evidence_value_json(sibling_original),
          )
          assert_true(reopened[sibling_index].retry_cleanup().unwrap())
          assert_eq(
            model_evidence_capacity_census(store, count),
            (0L, 0L, 0L, 0L, 0L),
          )
        }
        assert_true(store.close().unwrap())
      },
    )
  }
}

///|
#cfg(target="js")
fn shared_capacity_result_request(
  authority : String,
  material : String,
  bytes : Int64,
) -> @payload.PublicationPayloadRequest {
  let original = captured_recovery_cid("shared-capacity-result")
  @payload.prepare_publication_payload_request(
    authority, original, material, original, original, original, original, original,
    bytes, 1L,
  ).unwrap()
}

///|
#cfg(target="js")
fn shared_capacity_model(
  store : Store,
  crypto : @signature.Library,
) -> ModelEvidenceCustody {
  let slot = captured_recovery_cid("shared capacity slot")
  let attempt = captured_recovery_cid("shared capacity attempt")
  let wire =
    $|{"attempt_cid":"\{attempt}","category":"result_unknown","failure":"result_unknown","slot_cid":"\{slot}","version":"actql-model-attempt-outcome/0.1"}
  let leaf = @publication.seal_run_evidence_value(
    "model_attempt_outcome", wire, 16384, 256, 8,
  ).unwrap()
  store
  .prepare_model_evidence_custody(
    model_evidence_capacity_definition("shared-capacity-model"),
    captured_recovery_cid("shared capacity scope"),
    slot,
    attempt,
    leaf,
    crypto,
    Bytes::make(32, b'K'),
  )
  .unwrap()
}

///|
#cfg(target="js")
fn assert_shared_store_capacity(
  store : Store,
  bytes : Int64,
  objects : Int64,
) -> Unit raise {
  let original = store.capacity_usage().unwrap()
  assert_eq(
    (original.reserved_bytes, original.reserved_objects),
    (bytes, objects),
  )
}

///|
#cfg(target="js")
test "Combined Store charges results and file Model evidence against the same bytes and objects" {
  let crypto = @signature.bind_local_crypto(
    @node_filesystem.node_local_crypto(),
  ).unwrap()
  defer crypto.close_checked().unwrap()
  let authority = captured_recovery_cid("shared-capacity-store")
  let material = captured_recovery_cid("shared-capacity-material")
  let bytes = Bytes::make(512, b'R')
  let request = shared_capacity_result_request(authority, material, 512L)
  for (payload_bytes, max_objects) in [(2048L, 1L), (1024L, 4L)] {
    for model_first in [false, true] {
      let path = writer_loan_test_directory()
      captured_recovery_store(
        path,
        authority,
        initialize=true,
        payload_bytes~,
        max_objects~,
        store => {
          let evidence = shared_capacity_model(store, crypto)
          let evidence_bytes = evidence.reserved_bytes()
          assert_true(evidence_bytes > 512L && evidence_bytes <= 1024L)
          if model_first {
            evidence.persist().unwrap()
            assert_shared_store_capacity(store, evidence_bytes, 1L)
            assert_true(
              store.begin_payload(request)
              is Err(Database(@sqlite.CapacityExceeded)),
            )
            assert_true(
              store.open_payload_reader(material)
              is Err(Database(@sqlite.NotFound)),
            )
            assert_shared_store_capacity(store, evidence_bytes, 1L)
            assert_true(evidence.retry_cleanup().unwrap())
          } else {
            let writer = store.begin_payload(request).unwrap()
            writer.append(bytes).unwrap()
            writer.seal().unwrap() |> ignore
            assert_shared_store_capacity(store, 512L, 1L)
            assert_true(
              evidence.persist() is Err(Database(@sqlite.CapacityExceeded)),
            )
            assert_true(evidence.confirm() is Err(Database(@sqlite.NotFound)))
            assert_shared_store_capacity(store, 512L, 1L)
            let reader = store.open_payload_reader(material).unwrap()
            assert_eq(reader.next(512).unwrap().bytes, bytes)
            reader.finish().unwrap()
            store.reclaim_payload(material).unwrap()
          }
          assert_shared_store_capacity(store, 0L, 0L)
          assert_true(store.close().unwrap())
        },
      )
    }
  }

  let path = writer_loan_test_directory()
  captured_recovery_store(
    path,
    authority,
    initialize=true,
    payload_bytes=2048L,
    max_objects=2L,
    store => {
      let writer = store.begin_payload(request).unwrap()
      writer.append(bytes).unwrap()
      let result = writer.seal().unwrap()
      let evidence = shared_capacity_model(store, crypto)
      let original = evidence.private_custody
      let evidence_bytes = evidence.reserved_bytes()
      let other_material = captured_recovery_cid(
        "other shared capacity material",
      )
      let other = shared_capacity_result_request(authority, other_material, 16L)
      captured_recovery_store(
        path,
        authority,
        initialize=false,
        payload_bytes=2048L,
        max_objects=2L,
        contender => {
          store
          .with_write(write => {
            store.database.begin_immediate().unwrap()
            store
            .stage_model_evidence_envelope_in_scope(
              write,
              original.holding,
              original.envelope.length(),
              () => Ok(original.envelope),
            )
            .unwrap()
            |> ignore
            guard contender.begin_payload(other) is Err(Database(@sqlite.Busy)) else {
              store.database.rollback().unwrap()
              return Err(StateCollision)
            }
            store.database.commit().unwrap()
            Ok(())
          })
          .unwrap()
          evidence.persist().unwrap()
          assert_shared_store_capacity(contender, 512L + evidence_bytes, 2L)
          assert_true(
            contender.begin_payload(other)
            is Err(Database(@sqlite.CapacityExceeded)),
          )
          let inline = prepare_private_effect_custody(
            contender,
            captured_recovery_cid("legacy shared inline"),
            "model_attempt_outcome",
            captured_recovery_cid("legacy outcome"),
            "legacy inline original",
            "model_evidence_custody",
            "model-evidence",
            "terminal",
            crypto,
            Bytes::make(32, b'K'),
          ).unwrap()
          assert_true(
            contender.with_write(write => inline.persist(write))
            is Err(Database(@sqlite.CapacityExceeded)),
          )
          store.reclaim_payload(material).unwrap()
          assert_shared_store_capacity(contender, evidence_bytes, 1L)
          contender.with_write(write => inline.persist(write)).unwrap()
          assert_shared_store_capacity(
            contender,
            evidence_bytes + inline.reservation_bytes,
            2L,
          )
          assert_true(evidence.retry_cleanup().unwrap())
          assert_shared_store_capacity(contender, inline.reservation_bytes, 1L)
          let (_, retired) = contender
            .with_read(read => inline.read(read))
            .unwrap()
          assert_false(retired)
          assert_true(
            contender.with_write(write => inline.retry_cleanup(write)).unwrap(),
          )
          assert_shared_store_capacity(contender, 0L, 0L)
          assert_true(
            store.root.inspect_generation(result.object_name).unwrap() is None,
          )
          assert_true(contender.close().unwrap())
        },
      )
      assert_true(store.close().unwrap())
    },
  )
}

///|
#cfg(target="js")
test "Owned Model evidence save reads its committed file once and independent reads recheck it" {
  let path = writer_loan_test_directory()
  let authority = captured_recovery_cid("Model evidence readback Store")
  let crypto = @signature.bind_local_crypto(
    @node_filesystem.node_local_crypto(),
  ).unwrap()
  defer crypto.close_checked().unwrap()
  let reads = Ref(0)
  for initialize in [true, false] {
    captured_recovery_store(
      path,
      authority,
      initialize~,
      payload_bytes=65536L,
      observe_read_open=name => {
        if name.contains("/.model-evidence/leaf-") {
          reads.val += 1
        }
      },
      store => {
        let evidence = shared_capacity_model(store, crypto)
        if initialize {
          evidence.persist().unwrap()
          assert_eq(reads.val, 1)
        }
        let original = evidence.confirm().unwrap()
        assert_eq(
          @publication.run_evidence_value_identity(original),
          @publication.run_evidence_value_identity(evidence.original),
        )
        assert_eq(reads.val, if initialize { 2 } else { 3 })
        assert_true(store.close().unwrap())
      },
    )
  }
}

///|
#cfg(target="js")
test "Four original Model holdings survive a confirmed partial evidence capacity refusal" {
  let path = writer_loan_test_directory()
  let authority = captured_recovery_cid("four Model evidence slots")
  let crypto = @signature.bind_local_crypto(
    @node_filesystem.node_local_crypto(),
  ).unwrap()
  defer crypto.close_checked().unwrap()
  let definition = model_evidence_capacity_definition("four original holdings")
  let scope = captured_recovery_cid("the original evidence scope")
  let slot = captured_recovery_cid("the original evidence slot")
  let attempts = Array::makei(5, index => {
    captured_recovery_cid("evidence " + index.to_string())
  })
  let first = []
  for initialize in [true, false] {
    captured_recovery_store(
      path,
      authority,
      initialize~,
      payload_bytes=65536L,
      max_objects=4L,
      store => {
        let mut bytes = 0L
        for index, attempt in attempts {
          let wire =
            $|{"attempt_cid":"\{attempt}","category":"result_unknown","failure":"result_unknown","slot_cid":"\{slot}","version":"actql-model-attempt-outcome/0.1"}
          let original = @publication.seal_run_evidence_value(
            "model_attempt_outcome", wire, 16384, 256, 8,
          ).unwrap()
          let child = store
            .prepare_model_evidence_custody(
              definition,
              scope,
              slot,
              attempt,
              original,
              crypto,
              Bytes::make(32, b'K'),
            )
            .unwrap()
          if index == 4 {
            let refused = Ref(0)
            assert_true(
              child.persist(capacity_refused=() => refused.val += 1)
              is Err(Database(@sqlite.CapacityExceeded)),
            )
            assert_eq(refused.val, 1)
            assert_true(child.confirm() is Err(Database(@sqlite.NotFound)))
            continue
          }
          if initialize {
            child
            .persist(capacity_refused=() => abort("the original holding fits"))
            .unwrap()
            first.push(@publication.run_evidence_value_identity(original))
          }
          let confirmed = child.confirm().unwrap()
          assert_eq(
            @publication.run_evidence_value_identity(confirmed),
            first[index],
          )
          assert_eq(
            @publication.run_evidence_value_json(confirmed),
            @publication.run_evidence_value_json(original),
          )
          bytes += child.reserved_bytes()
        }
        assert_shared_store_capacity(store, bytes, 4L)
        assert_eq(
          model_evidence_capacity_census(store, 4L),
          (4L, 4L, bytes, 4L, bytes),
        )
        assert_true(store.close().unwrap())
      },
    )
  }
}

///|
#cfg(target="js")
test "saved Effect Capture withholds authenticated material until the original Read returns" {
  let path = writer_loan_test_directory()
  let authority = captured_recovery_cid("effect Capture return")
  let definition = model_evidence_capacity_definition("effect-capture-return")
  let holding = @publication.effect_computation_record_holding_cid(
    definition, authority,
  ).unwrap()
  let escaped = Json::string("雪😀\\\"\n".repeat(50000)).stringify()
  let nested = Json::string("{\"value\":" + escaped + "}").stringify()
  let prefix = "{\"captured\":" + nested + ",\"padding\":\""
  let suffix = "\"}"
  let maximum = 1048576
  let wire = prefix +
    "x".repeat(maximum - @utf8.encode(prefix).length() - suffix.length()) +
    suffix
  assert_eq(@utf8.encode(wire).length(), maximum)
  assert_true(wire.length() < maximum)
  let envelope_bytes = @publication.private_evidence_record_bytes(maximum)
    .unwrap()
    .to_int64()
  let semantic = captured_recovery_cid(wire)
  let key = Bytes::make(32, b'K')
  let crypto = @signature.bind_local_crypto(
    @node_filesystem.node_local_crypto(),
  ).unwrap()
  defer crypto.close_checked().unwrap()

  captured_recovery_store(
    path,
    authority,
    initialize=true,
    payload_bytes=envelope_bytes + 72L,
    max_objects=3L,
    record_bytes=maximum.to_int64(),
    store => {
      assert_true(store.effect_capture_custody_construction(wire) is Ok(_))
      assert_true(
        store.effect_capture_custody_construction(wire + "   ")
        is Err(Database(@sqlite.CapacityExceeded)),
      )
      let child = prepare_private_effect_custody(
        store, holding, "effect_capture", semantic, wire, "effect_capture_custody",
        "effect-capture", "retired", crypto, key,
      ).unwrap()
      store.with_write(write => child.persist(write)).unwrap()
      assert_true(store.close().unwrap())
    },
  )

  let pending = Ref(false)
  let entries = Ref(0)
  let refusals = Ref(0)
  let refuse_return = Ref(false)
  captured_recovery_store(
    path,
    authority,
    initialize=false,
    payload_bytes=envelope_bytes + 72L,
    max_objects=3L,
    record_bytes=maximum.to_int64(),
    pending=() => pending.val,
    route=tag => {
      match tag {
        0 | 4 => {
          if pending.val {
            return 42
          }
          pending.val = true
          entries.val += 1
        }
        3 => {
          if !pending.val {
            return 43
          }
          if refuse_return.val {
            refuse_return.val = false
            refusals.val += 1
            return 41
          }
          pending.val = false
        }
        _ => ()
      }
      0
    },
    store => {
      let original = store.database
        .read("effect_capture_custody", holding)
        .unwrap()
      let usage = store.capacity_usage().unwrap()
      assert_eq(
        (usage.reserved_bytes, usage.reserved_objects),
        (envelope_bytes + 72L, 3L),
      )
      let measure = fn(layout : PrivateEvidenceCustodyConstruction) {
        let retained = @execution.preparation_representation_cost(
          layout.retained,
        ).unwrap()
        let scratch = @execution.preparation_representation_cost(
          layout.workspace,
        ).unwrap()
        (retained, retained + scratch)
      }
      let observed = Ref(None)
      let text_units = Ref(0L)
      let probe = store.observe_effect_capture(
        definition,
        semantic,
        crypto,
        layout => {
          text_units.val = layout.retained.owned_utf16_units
          observed.val = Some(measure(layout))
          (Err(()) : Result[Bytes, Unit])
        },
        standalone_publication_read_entry(),
      )
      assert_true(probe is Ok(Err(_)))
      assert_true(text_units.val >= wire.length().to_int64())
      assert_false(pending.val)
      let (retained, execution) = observed.val.unwrap()
      let limits : @resources.LedgerLimits = {
        planning_work: 0,
        attempts: 0,
        holdings: 0,
        transfer_bytes: 0L,
        retained_bytes: retained,
        execution_bytes: execution,
      }
      let short = @resources.create_ledger({
        ..limits,
        execution_bytes: execution - 1L,
      }).unwrap()
      let refused = store.observe_effect_capture(
        definition,
        semantic,
        crypto,
        layout => {
          let (r, e) = measure(layout)
          @resources.reserve_capacity(short, r, e).map(_ => key)
        },
        standalone_publication_read_entry(),
      )
      assert_true(refused is Ok(Err(ExecutionLimit)))
      assert_eq(@resources.ledger_usage(short).live_reservations, 0)
      assert_false(pending.val)
      let unauthenticated : Result[
        Result[String, Unit],
        NativePublicationStoreIssue,
      ] = store.observe_effect_capture(
        definition,
        semantic,
        crypto,
        _ => Ok(Bytes::make(32, b'X')),
        standalone_publication_read_entry(),
      )
      assert_true(unauthenticated is Err(PrivateEvidence(_)))
      assert_false(pending.val)
      let ledger = @resources.create_ledger(limits).unwrap()
      let token = Ref(None)
      let funds = Ref(0)
      let consumers = Ref(0)
      let read = () => {
        store
        .observe_effect_capture(
          definition,
          semantic,
          crypto,
          layout => {
            let (r, e) = measure(layout)
            @resources.reserve_capacity(ledger, r, e).map(reservation => {
              token.val = Some(reservation)
              funds.val += 1
              refuse_return.val = funds.val == 1
              key
            })
          },
          standalone_publication_read_entry(),
        )
        .map(result => {
          result.map(captured => {
            consumers.val += 1
            captured
          })
        })
      }
      // A missing primary cause proves the authenticated body completed.
      // The successful body cannot escape a failed return of its own loan.
      assert_true(
        read()
        is Err(OperationRouting(None, @sqlite.OperationRoutingBefore(41))),
      )
      assert_eq((funds.val, consumers.val, refusals.val), (1, 0, 1))
      assert_true(pending.val)
      assert_eq(
        @resources.ledger_usage(ledger).reserved_execution_bytes,
        execution,
      )
      let entered = entries.val
      assert_true(read() is Err(CleanupPending))
      assert_eq((entries.val, funds.val, consumers.val), (entered, 1, 0))

      assert_true(store.reconcile_original_return().unwrap())
      @resources.settle_capacity(ledger, token.val.unwrap()).unwrap()
      token.val = None
      assert_eq(@resources.ledger_usage(ledger).live_reservations, 0)
      assert_false(store.reconcile_original_return().unwrap())
      assert_false(pending.val)
      assert_eq((entries.val, funds.val, consumers.val), (entered, 1, 0))

      assert_eq(read().unwrap().unwrap(), wire)
      @resources.settle_capacity(ledger, token.val.unwrap()).unwrap()
      assert_eq(@resources.ledger_usage(ledger).live_reservations, 0)
      assert_eq((entries.val, funds.val, consumers.val), (entered + 1, 2, 1))
      assert_false(pending.val)
      let retained = store.database
        .read("effect_capture_custody", holding)
        .unwrap()
      assert_eq(
        (retained.revision, retained.body),
        (original.revision, original.body),
      )
      let remaining = store.capacity_usage().unwrap()
      assert_eq(remaining.reserved_bytes, usage.reserved_bytes)
      assert_eq(remaining.reserved_objects, usage.reserved_objects)
      assert_true(store.close().unwrap())
    },
  )
}

///|
#cfg(target="js")
test "logical Effect Capture is capped before writing to a larger Store" {
  let logical = @publication.CAPTURED_EFFECT_DEPENDENCY_MAX_BYTES
  let bytes = 2L * logical.to_int64()
  captured_recovery_store(
    writer_loan_test_directory(),
    captured_recovery_cid("logical-effect-capture-extent"),
    initialize=true,
    record_bytes=1048576L,
    payload_bytes=bytes,
    store => {
      assert_eq(store.effect_capture_max_bytes(), logical)
      assert_eq(store.effect_capture_storage_extent().limit().to_int64(), bytes)
      assert_eq(store.capacity_usage().unwrap().reserved_bytes, 0L)
      assert_true(store.close().unwrap())
    },
  )
}

///|
#cfg(target="js")
test "private Capture exceeds the physical part width and reopens at the exact Store byte boundary" {
  check_configured_private_capture_extent(351256, 1048576L, 1405152)
}

///|
#cfg(target="js")
test "configured private Capture above the Model input limit uses the same save and cold read" {
  check_configured_private_capture_extent(1048577, 1048576L, 4194436)
}

///|
#cfg(target="js")
fn check_configured_private_capture_extent(
  copies : Int32,
  record_bytes : Int64,
  envelope_bytes : Int32,
) -> Unit raise {
  let authority = captured_recovery_cid("configured-capture-extent")
  let holding = captured_recovery_cid("configured-capture-holding")
  let wire = "日".repeat(copies)
  let bytes = @utf8.encode(wire)
  let identity = "sha256:" + @sha.hex(bytes)
  let key = Bytes::makei(32, i => i.to_byte())
  let crypto = @signature.bind_local_crypto(
    @node_filesystem.node_local_crypto(),
  ).unwrap()
  defer crypto.close_checked().unwrap()
  let directory = writer_loan_test_directory()
  assert_eq(bytes.length(), copies * 3)
  assert_true(bytes.length().to_int64() > record_bytes)
  let payload_bytes = envelope_bytes.to_int64() +
    effect_capture_parts_reference_bytes.to_int64()
  let object_count = 1L +
    effect_capture_part_count(envelope_bytes, record_bytes.to_int()).to_int64()
  fn prepare(store : Store) {
    prepare_private_effect_custody(
      store, holding, "effect_capture", identity, wire, "effect_capture_custody",
      "effect-capture", "{\"cleanup_complete\":true}", crypto, key,
    )
  }
  for
    (bytes, objects) in [
      (payload_bytes - 1L, object_count),
      (payload_bytes, object_count - 1L),
    ] {
    captured_recovery_store(
      writer_loan_test_directory(),
      authority,
      initialize=true,
      record_bytes~,
      payload_bytes=bytes,
      max_objects=objects,
      store => {
        assert_true(
          store.prepare_direct_effect_continuation("continuation", _ => {
            store.effect_capture_custody_construction(wire).map(_ => ())
          })
          is Err(Database(@sqlite.CapacityExceeded)),
        )
        assert_true(prepare(store) is Err(Database(@sqlite.CapacityExceeded)))
        assert_eq(store.capacity_usage().unwrap().reserved_objects, 0L)
        assert_true(
          store.with_read(read => {
            database(
              read.observe_body_extent("effect_capture_custody", holding),
            )
          })
          is Err(Database(@sqlite.NotFound)),
        )
        assert_true(store.close().unwrap())
      },
    )
  }
  let original_row = Ref(b"")
  captured_recovery_store(
    directory,
    authority,
    initialize=true,
    record_bytes~,
    payload_bytes~,
    max_objects=object_count,
    store => {
      let quoted_bytes = Ref(0)
      let direct = store.prepare_direct_effect_continuation("continuation", _ => {
        store
        .effect_capture_custody_construction(wire)
        .map(quote => quoted_bytes.val = quote.envelope_bytes)
      })
      assert_true(direct is Ok(_))
      assert_eq(quoted_bytes.val, envelope_bytes)
      assert_eq(store.effect_capture_max_bytes().to_int64(), payload_bytes)
      // The same AAD role is used for private Result payloads. Their original
      // per-record plaintext ceiling must still reject this Capture's bytes.
      assert_true(
        seal_named_private_evidence(
          crypto,
          key,
          "effect_capture",
          identity,
          bytes,
          store.private_record_evidence_extent(),
        )
        is Err(PrivateEvidence(InvalidInput)),
      )
      let capture = prepare(store).unwrap()
      assert_eq(capture.envelope.length(), envelope_bytes)
      store.with_write(write => capture.persist(write)).unwrap()
      original_row.val = store
        .with_read(read => {
          database(read.read("effect_capture_custody", holding)).map(row => {
            row.body
          })
        })
        .unwrap()
      assert_eq(original_row.val.length(), effect_capture_parts_reference_bytes)
      let usage = store.capacity_usage().unwrap()
      assert_eq(
        (usage.reserved_bytes, usage.reserved_objects),
        (payload_bytes, object_count),
      )
      assert_true(store.close().unwrap())
    },
  )
  captured_recovery_store(
    directory,
    authority,
    initialize=false,
    record_bytes~,
    payload_bytes~,
    max_objects=object_count,
    store => {
      let before = store.capacity_usage().unwrap()
      let (row_body, observed_bytes, restored) = store
        .with_read(read => {
          let row = database(read.read("effect_capture_custody", holding)).unwrap()
          let header = database(
            read.observe_body_extent("effect_capture_custody", holding),
          ).unwrap()
          let parts = store
            .decode_effect_capture_parts(row.body)
            .unwrap()
            .unwrap()
          let quote = private_evidence_envelope_construction(
            parts.reference.bytes.to_int64(),
            store.effect_capture_storage_extent(),
          ).unwrap()
          store
          .read_private_evidence_wire_at_extent(
            "effect_capture_custody", holding, header, "effect_capture", identity,
            crypto, key, read,
          )
          .map(restored => (row.body, quote.envelope_bytes, restored))
        })
        .unwrap()
      assert_eq(row_body, original_row.val)
      assert_eq(observed_bytes, envelope_bytes)
      assert_true(restored == wire)
      let after = store.capacity_usage().unwrap()
      assert_eq(
        (after.reserved_bytes, after.reserved_objects),
        (before.reserved_bytes, before.reserved_objects),
      )
      // A refused quote leaves the exact sealed original for reconciliation.
      let original_header = store
        .with_read(read => {
          database(read.observe_body_extent("effect_capture_custody", holding))
        })
        .unwrap()
      let digest = @sha.hex(bytes)
      let retire = fund => {
        store.with_write(write => {
          database(store.database.begin_immediate()).bind(_ => {
            match
              store.retire_terminal_effect_capture_parts(
                write, holding, original_header, identity, digest, crypto, key, fund,
              ) {
              Ok(_) => database(store.database.commit())
              Err(issue) =>
                database(store.database.rollback()).bind(_ => Err(issue))
            }
          })
        })
      }
      let refused = retire(_ => false)
      assert_true(refused is Err(RecoveryRequired))
      assert_eq(
        store.database.read("effect_capture_custody", holding).unwrap().body,
        row_body,
      )
      assert_eq(store.capacity_usage().unwrap().reserved_bytes, payload_bytes)
      assert_eq(store.capacity_usage().unwrap().reserved_objects, object_count)
      let funded = Ref(0)
      retire(quote => {
        funded.val = quote.envelope_bytes
        true
      }).unwrap()
      assert_eq(funded.val, envelope_bytes)
      assert_true(
        store.database.read("effect_capture_custody", holding)
        is Err(@sqlite.NotFound),
      )
      for index in 0..<(object_count.to_int() - 1) {
        assert_true(
          store.database.read(
            effect_capture_parts_namespace,
            holding + ":" + index.to_string(),
          )
          is Err(@sqlite.NotFound),
        )
      }
      let returned = store.capacity_usage().unwrap()
      assert_eq((returned.reserved_bytes, returned.reserved_objects), (0L, 0L))
      assert_true(store.close().unwrap())
    },
  )
}

///|
#cfg(target="js")
test "original Model input shares bounded parts, exact recovery and readback" {
  let record = 1048576
  let body = Bytes::makei(
    @publication.private_evidence_plaintext_limit(record),
    index => (index % 239).to_byte(),
  )
  let extent = @publication.private_evidence_record_bytes(
    body.length(),
    extent=@publication.ModelInput,
  ).unwrap()
  assert_eq(extent, record)
  let authority = captured_recovery_cid("Model input parts Store")
  let definition = captured_recovery_cid("Model input parts definition")
  let receipt = @run_host.client_model_captured_input_receipt(
    "original-run", definition, body,
  )
  let address = @run_host.client_model_captured_input_key(
    definition,
    receipt.cid,
  )
  let key = Bytes::makei(32, i => i.to_byte())
  let crypto = @signature.bind_local_crypto(
    @node_filesystem.node_local_crypto(),
  ).unwrap()
  defer crypto.close_checked().unwrap()
  for
    (record_limit, part_count) in [
      (record, 0),
      (record - 1, 2),
      (record / 2, 2),
      (record / 2 - 1, 3),
    ] {
    let path = writer_loan_test_directory()
    let pending = Ref(false)
    let lose_reply = Ref(false)
    let exact_bytes = extent.to_int64() +
      (if part_count == 0 { 0L } else { 72L })
    let exact_objects = 1L + part_count.to_int64()
    let journal_limit = @run_host.CLIENT_RUN_JOURNAL_BODY_BYTES.to_int64()
    captured_recovery_store(
      path,
      authority,
      initialize=true,
      pending=() => pending.val,
      payload_bytes=exact_bytes - 1L,
      max_objects=exact_objects,
      record_bytes=record_limit.to_int64(),
      journal_bytes=Some(journal_limit),
      store => {
        let write = store.database
          .enter_store_operation(store.operation_original)
          .unwrap()
        pending.val = true
        store.database.begin_immediate().unwrap()
        assert_true(
          store.stage_model_captured_input_in_journal_write(
            write,
            receipt,
            body,
            crypto,
            key,
            _ => true,
          )
          is Err(Database(@sqlite.CapacityExceeded)),
        )
        store.database.rollback().unwrap()
        pending.val = false
        let usage = store.capacity_usage().unwrap()
        assert_eq((usage.reserved_bytes, usage.reserved_objects), (0L, 0L))
        assert_true(
          store.database.read_with_body_limit(
            MODEL_EVIDENCE_CUSTODY,
            address,
            72L,
          )
          is Err(@sqlite.NotFound),
        )
        assert_true(store.close().unwrap())
      },
    )
    captured_recovery_store(
      path,
      authority,
      initialize=false,
      pending=() => pending.val,
      payload_bytes=exact_bytes,
      max_objects=exact_objects,
      record_bytes=record_limit.to_int64(),
      journal_bytes=Some(journal_limit),
      lose_commit_reply=Some(lose_reply),
      store => {
        let write = store.database
          .enter_store_operation(store.operation_original)
          .unwrap()
        pending.val = true
        store.database.begin_immediate().unwrap()
        let mutation = store
          .stage_model_captured_input_in_journal_write(
            write,
            receipt,
            body,
            crypto,
            key,
            _ => true,
          )
          .unwrap()
        let successors : @run_host.ClientJournalPhysicalWritePlan = {
          guards: [],
          mutations: [mutation],
          exact_replacement: None,
        }
        lose_reply.val = true
        assert_true(
          store.database.commit_journal_write()
          is Err(
            {
              outcome: @sqlite.CommitUnknown,
              primary: { reply: @sqlite.SqlReplyLost, .. },
              ..
            },
          ),
        )
        pending.val = false
        assert_false(lose_reply.val)
        assert_true(
          store.observe_journal_plan_commit(store.database, successors).unwrap(),
        )
        assert_true(store.close(recover_private_results=false).unwrap())
      },
    )
    captured_recovery_store(
      path,
      authority,
      initialize=false,
      pending=() => pending.val,
      payload_bytes=exact_bytes,
      max_objects=exact_objects,
      record_bytes=record_limit.to_int64(),
      journal_bytes=Some(journal_limit),
      store => {
        let write = store.database
          .enter_store_operation(store.operation_original)
          .unwrap()
        pending.val = true
        store
        .recover_model_evidence_before_journal_write(write, _ => true)
        .unwrap()
        pending.val = false
        let read = fund => {
          store.with_publication_read(original => {
            original.read_model_captured_input(receipt, crypto, key, fund)
          })
        }
        let read_work = Ref(0L)
        assert_true(
          read(bytes => {
            read_work.val = bytes
            false
          })
          is Err(Database(@sqlite.CapacityExceeded)),
        )
        assert_eq(read(bytes => bytes == read_work.val).unwrap(), body)
        let usage = store.capacity_usage().unwrap()
        assert_eq(
          (usage.reserved_bytes, usage.reserved_objects),
          (exact_bytes, exact_objects),
        )
        if part_count > 0 {
          let locator = store.database
            .read_with_body_limit(MODEL_EVIDENCE_CUSTODY, address, 72L)
            .unwrap()
          let parts = store
            .decode_private_evidence_parts_bounded(
              locator.body,
              @publication.private_evidence_record_bytes(
                @publication.ModelInput.limit(),
                extent=@publication.ModelInput,
              ).unwrap(),
            )
            .unwrap()
            .unwrap()
          assert_eq(parts.part_bytes, record_limit)
          assert_eq(parts.reservation(), (exact_bytes, exact_objects))
          let part_key = address + ":0"
          let before = store.database
            .observe_body_extent(effect_capture_parts_namespace, part_key)
            .unwrap()
          assert_eq(before.body_bytes, record_limit.to_int64())
          pending.val = true
          store.database.begin_immediate().unwrap()
          write
          .remove_exact_with_body_extent(
            effect_capture_parts_namespace,
            part_key,
            0L,
            store.database
            .read_exact_body_extent(
              effect_capture_parts_namespace, part_key, before,
            )
            .unwrap().body,
            before.body_bytes,
          )
          .unwrap()
          assert_eq(
            store.database
            .insert_with_body_extent(
              effect_capture_parts_namespace,
              part_key,
              Bytes::make(record_limit, b'X'),
              before.body_bytes,
            )
            .unwrap(),
            0L,
          )
          store.database.commit_journal_write().unwrap()
          pending.val = false
          assert_true(read(_ => true) is Err(DigestMismatch))
        }
        assert_true(store.close().unwrap())
      },
    )
  }
}

///|
#cfg(target="js")
test "a stopped Model evidence leaf uses the same parts and lost COMMIT observation" {
  let authority = captured_recovery_cid("split stopped evidence Store")
  let definition = model_evidence_capacity_definition("split-stopped-model")
  let scope = captured_recovery_cid("split scope")
  let slot = captured_recovery_cid("split slot")
  let attempt = captured_recovery_cid("split attempt")
  let wire =
    $|{"attempt_cid":"\{attempt}","category":"result_unknown","failure":"result_unknown","slot_cid":"\{slot}","version":"actql-model-attempt-outcome/0.1"}
  let leaf = @publication.seal_run_evidence_value(
    "model_attempt_outcome", wire, 16384, 256, 8,
  ).unwrap()
  let cid = @publication.run_evidence_value_identity(leaf)
  let holding = @publication.model_scoped_private_holding_cid(
    definition, authority, scope, slot, attempt, 1, "settled", "model_attempt_outcome",
  ).unwrap()
  let plain = @utf8.encode(@publication.run_evidence_value_json(leaf))
  let extent = @publication.private_evidence_record_bytes(plain.length())
    .unwrap()
    .to_int64()
  let pending = Ref(false)
  let lost = Ref(false)
  let key = Bytes::makei(32, i => i.to_byte())
  let crypto = @signature.bind_local_crypto(
    @node_filesystem.node_local_crypto(),
  ).unwrap()
  defer crypto.close_checked().unwrap()
  for record_limit in [extent, extent - 1L] {
    let path = writer_loan_test_directory()
    let (total_bytes, total_objects) = if record_limit == extent {
      (extent, 1L)
    } else {
      (extent + 72L, 3L)
    }
    for initialize in [true, false] {
      captured_recovery_store(
        path,
        authority,
        initialize~,
        pending=() => pending.val,
        payload_bytes=total_bytes,
        max_objects=total_objects,
        record_bytes=record_limit,
        lose_commit_reply=Some(lost),
        store => {
          if initialize {
            let write = store.database
              .enter_store_operation(store.operation_original)
              .unwrap()
            pending.val = true
            store.database.begin_immediate().unwrap()
            store
            .stage_stopped_model_leaf_in_journal_write(
              write,
              holding,
              leaf,
              crypto,
              key,
              _ => true,
            )
            .unwrap()
            let row = write
              .read_access()
              .read_with_body_limit(MODEL_EVIDENCE_CUSTODY, holding, 72L)
              .unwrap()
            let successors : @run_host.ClientJournalPhysicalWritePlan = {
              guards: [],
              mutations: [
                {
                  target: {
                    namespace_name: MODEL_EVIDENCE_CUSTODY,
                    key: holding,
                  },
                  expected_revision: None,
                  body: row.body,
                },
              ],
              exact_replacement: None,
            }
            lost.val = true
            assert_true(
              store.database.commit_journal_write()
              is Err({ outcome: @sqlite.CommitUnknown, .. }),
            )
            pending.val = false
            assert_false(lost.val)
            assert_true(
              store
              .observe_journal_plan_commit(store.database, successors)
              .unwrap(),
            )
          } else {
            let wire = store
              .with_publication_read(read => {
                read
                .model_settlement_restore_construction(
                  definition,
                  scope,
                  slot,
                  attempt,
                  Outcome,
                  cid,
                )
                .bind(original => {
                  read.read_original_wire(original.0, crypto, key)
                })
              })
              .unwrap()
            assert_eq(@utf8.encode(wire), plain)
            let usage = store.capacity_usage().unwrap()
            assert_eq(
              (usage.reserved_bytes, usage.reserved_objects),
              (total_bytes, total_objects),
            )
          }
          assert_true(store.close(recover_private_results=false).unwrap())
        },
      )
    }
  }
}

///|
#cfg(target="js")
test "ordinary Model settlements and raw responses share the original record boundary" {
  let authority = captured_recovery_cid("ordinary Model evidence parts Store")
  let definition = model_evidence_capacity_definition(
    "ordinary-model-evidence-parts",
  )
  let scope = captured_recovery_cid("ordinary scope")
  let slot = captured_recovery_cid("ordinary slot")
  let attempt = captured_recovery_cid("ordinary attempt")
  let evidence_wire =
    $|{"attempt_cid":"\{attempt}","category":"result_unknown","failure":"result_unknown","slot_cid":"\{slot}","version":"actql-model-attempt-outcome/0.1"}
  let evidence = @publication.seal_run_evidence_value(
    "model_attempt_outcome", evidence_wire, 16384, 256, 8,
  ).unwrap()
  let outcome = @publication.run_evidence_value_json(evidence)
  let outcome_cid = @publication.run_evidence_value_identity(evidence)
  let raw = Bytes::makei(405, i => (i % 239).to_byte())
  let raw_content = "sha256:" + @sha.hex(raw)
  let raw_descriptor = "{\"http_status\":200}"
  let raw_cid = captured_recovery_cid(raw_descriptor)
  let raw_holding = captured_recovery_cid("original entered Raw holding")
  let raw_binding = (
    raw_cid,
    raw_holding,
    raw_descriptor,
    raw_content,
    raw.length(),
  )
  let raw_plain = model_raw_evidence_plaintext(
    raw_descriptor,
    raw_content,
    raw.length(),
    raw,
  ).unwrap()
  let key = Bytes::makei(32, i => i.to_byte())
  let crypto = @signature.bind_local_crypto(
    @node_filesystem.node_local_crypto(),
  ).unwrap()
  defer crypto.close_checked().unwrap()
  for (entered, wire) in [(false, outcome), (true, raw_plain)] {
    let record = @publication.private_evidence_record_bytes(
        @utf8.encode(wire).length(),
      )
      .unwrap()
      .to_int64()
    for
      (record_limit, total_bytes, total_objects) in [
        (record, record, 1L),
        (record - 1L, record + 72L, 3L),
      ] {
      let path = writer_loan_test_directory()
      let prepare = (store : Store) => {
        if entered {
          store
          .prepare_model_raw_payload_in_scope(raw_binding, raw, crypto, key)
          .unwrap()
        } else {
          store
          .prepare_model_evidence_custody(
            definition, scope, slot, attempt, evidence, crypto, key,
          )
          .unwrap().private_custody
        }
      }
      for initialize in [true, false] {
        captured_recovery_store(
          path,
          authority,
          initialize~,
          record_bytes=record_limit,
          payload_bytes=total_bytes,
          max_objects=total_objects,
          store => {
            let child = prepare(store)
            if initialize {
              store
              .with_write(write => child.persist_model_evidence_file(write))
              .unwrap()
            } else {
              store
              .with_publication_read(read => {
                if entered {
                  let (saved, _) = store
                    .observe_entered_model_raw_extent(raw_binding, read.rows)
                    .unwrap()
                  read.verify_original(saved, crypto, key)
                } else {
                  let (saved, _) = read
                    .model_settlement_restore_construction(
                      definition,
                      scope,
                      slot,
                      attempt,
                      Outcome,
                      outcome_cid,
                    )
                    .unwrap()
                  read
                  .read_original_wire(saved, crypto, key)
                  .bind(wire => {
                    if wire == outcome {
                      Ok(())
                    } else {
                      Err(StateCollision)
                    }
                  })
                }
              })
              .unwrap()
            }
            let usage = store.capacity_usage().unwrap()
            assert_eq(
              (usage.reserved_bytes, usage.reserved_objects),
              (total_bytes, total_objects),
            )
            if !initialize {
              assert_eq(
                store
                .with_write(write => {
                  child.retry_model_evidence_file_cleanup(write)
                })
                .unwrap(),
                Some(true),
              )
              assert_eq(
                store
                .with_write(write => {
                  child.retry_model_evidence_file_cleanup(write)
                })
                .unwrap(),
                Some(false),
              )
              let usage = store.capacity_usage().unwrap()
              assert_eq(
                (usage.reserved_bytes, usage.reserved_objects),
                (0L, 0L),
              )
            }
            assert_true(store.close().unwrap())
          },
        )
      }
    }
  }
}
