///|
#cfg(target="js")
test "a Store reopens 101 original Content receipts without rewriting or reserving them again" {
  let path = writer_loan_test_directory()
  let authority = captured_recovery_cid("store-content-inventory")
  let binding : @publication.GeneratedContentBinding = {
    content_store_id: "store-content-inventory",
    content_store_cid: authority,
    workspace_scope_cid: captured_recovery_cid("store-content-workspace"),
    storage_scope: "workspace",
    retention_class: "component",
    expires_at: None,
    availability_evidence_cid: captured_recovery_cid("store-content-available"),
    effective_data_policy_cid: captured_recovery_cid("store-content-policy"),
    data_classification: "internal",
    issuer_contract_cid: captured_recovery_cid("store-content-issuer"),
    capture_authority_cid: captured_recovery_cid("store-content-capture"),
  }
  let limits : @admitted.ReferenceLimits = {
    max_bytes: 4096,
    max_nodes: 100,
    max_depth: 8,
    max_text_units: 4096,
  }
  let originals = Array::makei(101, index => {
    let bytes = @utf8.encode("file-\{index}")
    let original = @publication.prepare_captured_content_reference(
      binding,
      "text/plain",
      "sha256:" + @sha.hex(bytes),
      bytes.length(),
      limits,
    ).unwrap()
    let holding = captured_recovery_cid("store-content-row-\{index}")
    (holding, original, bytes)
  })
  // Five prefix bytes for each file, plus the 193 digits of 0 through 100.
  let payload_bytes = 698L
  let max_objects = 101L
  let generations : Array[@filesystem.NativeFileGeneration] = []
  let identities : Array[String] = []
  let refuse_route = Ref(false)
  let refused_routes = Ref(0)
  let route = _ => {
    if refuse_route.val {
      refused_routes.val += 1
      41
    } else {
      0
    }
  }
  captured_recovery_store(
    path,
    authority,
    initialize=true,
    payload_bytes~,
    max_objects~,
    route~,
    store => {
      for index, (holding, original, bytes) in originals {
        let custody = store
          .prepare_captured_content_custody(original, holding)
          .unwrap()
        custody.persist(bytes).unwrap()
        custody.confirm(8).unwrap()
        assert_true(custody.matches_confirmed(original))
        generations.push(
          store.root.inspect_generation(custody.name).unwrap().unwrap(),
        )
        let wire = @publication.captured_content_reference_wire(original)
        let issuer = @admitted.bind_reference_issuer(
          (_, received) => received == wire,
          _ => custody.matches_confirmed(original),
        )
        let issued = @publication.issue_captured_content_reference(
          original, issuer, limits,
        ).unwrap()
        guard issued.value is @admitted.Reference(reference) else {
          fail("expected the original Content reference")
        }
        let identity = @admitted.reference_identity_cid(reference)
        assert_false(identities.contains(identity))
        identities.push(identity)
        if index == 0 {
          refuse_route.val = true
          assert_true(custody.retry_cleanup() is Err(_))
          assert_true(refused_routes.val > 0)
          assert_true(custody.registered && !custody.closed)
          refuse_route.val = false
        }
        assert_true(custody.retry_cleanup().unwrap())
      }
      let usage = store.capacity_usage().unwrap()
      assert_eq(
        (usage.reserved_bytes, usage.reserved_objects),
        (payload_bytes, max_objects),
      )
      assert_true(store.close().unwrap())
    },
  )
  captured_recovery_store(
    path,
    authority,
    initialize=false,
    payload_bytes~,
    max_objects~,
    route~,
    store => {
      assert_eq(store.recover().unwrap().retained, 101)
      let before = store.capacity_usage().unwrap()
      assert_eq(
        (before.reserved_bytes, before.reserved_objects),
        (payload_bytes, max_objects),
      )
      for index, item in originals {
        let (holding, original, bytes) = item
        let restored = store
          .prepare_captured_content_custody(original, holding)
          .unwrap()
        restored.restore().unwrap()
        restored.confirm(8).unwrap()
        let wire = @publication.captured_content_reference_wire(original)
        let issuer = @admitted.bind_reference_issuer(
          (_, received) => received == wire,
          _ => restored.matches_confirmed(original),
        )
        let issued = @publication.issue_captured_content_reference(
          original, issuer, limits,
        ).unwrap()
        guard issued.value is @admitted.Reference(reference) else {
          fail("expected the restored Content reference")
        }
        assert_eq(
          @admitted.reference_identity_cid(reference),
          identities[index],
        )
        let received : Array[Byte] = []
        let current = () => true
        let stage = fn(chunk : Bytes) {
          for byte in chunk {
            received.push(byte)
          }
          Ok(())
        }
        restored
        .stage_effect_content(Captured(original), reference, 8, current, stage)
        .unwrap()
        assert_eq(Bytes::from_array(received), bytes)
        assert_true(restored.writer is None && restored.reader is None)
        assert_eq(
          store.root.inspect_generation(restored.name).unwrap(),
          Some(generations[index]),
        )
        if index == 0 {
          let before_return = refused_routes.val
          refuse_route.val = true
          assert_true(restored.retry_cleanup().unwrap())
          assert_true(restored.retry_cleanup().unwrap())
          assert_eq(refused_routes.val, before_return)
          assert_true(restored.closed && restored.reader is None)
          assert_true(restored.matches_confirmed(original))
          received.clear()
          assert_true(
            restored.stage_effect_content(
              Captured(original),
              reference,
              8,
              current,
              stage,
            )
            is Err(RecoveryRequired),
          )
          assert_true(received.is_empty())
          assert_eq(refused_routes.val, before_return)
          refuse_route.val = false
          let reopened = store
            .prepare_captured_content_custody(original, holding)
            .unwrap()
          reopened.restore().unwrap()
          reopened.confirm(8).unwrap()
          reopened
          .stage_effect_content(
            Captured(original),
            reference,
            8,
            current,
            stage,
          )
          .unwrap()
          assert_eq(Bytes::from_array(received), bytes)
          assert_true(reopened.retry_cleanup().unwrap())
        } else {
          assert_true(restored.retry_cleanup().unwrap())
        }
      }
      // A retry of an already retained original still succeeds at full quota.
      let (holding, original, bytes) = originals[100]
      let replay = store
        .prepare_captured_content_custody(original, holding)
        .unwrap()
      replay.persist(bytes).unwrap()
      replay.confirm(8).unwrap()
      assert_true(replay.writer is None)
      assert_eq(
        store.root.inspect_generation(replay.name).unwrap(),
        Some(generations[100]),
      )
      assert_true(replay.retry_cleanup().unwrap())
      let after = store.capacity_usage().unwrap()
      assert_eq(
        (after.reserved_bytes, after.reserved_objects),
        (payload_bytes, max_objects),
      )
      assert_true(store.close().unwrap())
    },
  )
}

///|
#cfg(target="js")
test "publication replay checks the Store extent and immutable original across Write returns" {
  let authority = captured_recovery_cid("publication-extent")
  let path = writer_loan_test_directory()
  let scope = @publication.PUBLICATION_STORE_CONTRACT_NAMESPACE
  let key = captured_recovery_cid("original")
  let body = Bytes::make(330075, b'A')
  captured_recovery_store(
    path,
    authority,
    initialize=true,
    record_bytes=1048576L,
    journal_bytes=Some(@run_host.CLIENT_RUN_JOURNAL_BODY_BYTES.to_int64()),
    store => {
      let before = store.capacity_usage().unwrap()
      let over = Bytes::make(store.max_record_bytes + 1, b'A')
      assert_true(
        store.with_write(write => {
          store.insert_publication_body_extent(write, scope, key, over)
        })
        is Err(Database(@sqlite.BodyTooLarge)),
      )
      assert_false(
        store.operation_body_active || store.operation_return_pending,
      )
      assert_true(
        store.with_write(write => {
          write
          .read_access()
          .read_header(scope, key)
          .map_err(issue => Database(issue))
        })
        is Err(Database(@sqlite.NotFound)),
      )
      let after = store.capacity_usage().unwrap()
      assert_eq(
        (before.reserved_objects, before.reserved_bytes),
        (after.reserved_objects, after.reserved_bytes),
      )
      let insert = () => {
        store.with_write(write => {
          store.insert_publication_body_extent(write, scope, key, body)
        })
      }
      assert_true(
        store.with_write(write => {
          write.insert(scope, key, body).map_err(issue => Database(issue))
        })
        is Err(Database(@sqlite.BodyTooLarge)),
      )
      assert_true(insert().unwrap())
      assert_false(insert().unwrap())
      let verify = expected => {
        store.with_write(write => {
          verify_publication_body_extent(write, scope, key, expected)
        })
      }
      verify(body).unwrap()
      assert_true(
        verify(Bytes::make(body.length(), b'B')) is Err(StateCollision),
      )
      assert_true(verify(b"short") is Err(StateCollision))
      verify(body).unwrap()
      store
      .with_write(write => {
        write
        .compare_exchange(scope, key, 0L, b"changed")
        .map_err(issue => Database(issue))
      })
      .unwrap()
      |> ignore
      assert_true(verify(b"changed") is Err(StateCollision))
      assert_true(store.close().unwrap())
    },
  )
}

///|
#cfg(target="js")
test "measured delivery evidence shares Store capacity and rolls back a one byte short Write" {
  let scope = captured_recovery_cid("original-request")
  let request : Json = { "logical_request_scope_cid": Json::string(scope) }
  let packet : Json = {
    "authorization_context": "original",
    "data_ceiling": "limit",
    "egress_admission": "approved",
    "request": Json::string(request.stringify()),
  }
  let body = @utf8.encode(packet.stringify())
  let bytes = body.length().to_int64()
  let namespace_name = @publication.PUBLICATION_STORE_READ_EVIDENCE_NAMESPACE
  for shortage in [1L, 0L] {
    captured_recovery_store(
      writer_loan_test_directory(),
      captured_recovery_cid("original-store"),
      initialize=true,
      payload_bytes=bytes * 2L + 1L - shortage,
      max_objects=1L,
      store => {
        let db = store.database
        let maximum = store.read_evidence_capacity()
        fn append(
          key : String,
          rollback : Bool,
        ) -> Result[Unit, NativePublicationStoreIssue] {
          store.with_write(_ => {
            store.with_payload_admission_transaction(() => {
              match
                db.reserve_publication_read_evidence(scope, maximum, bytes) {
                Ok(_) => ()
                Err(issue) => return Err(Database(issue))
              }
              match db.insert(namespace_name, key, body) {
                Ok(_) => ()
                Err(issue) => return Err(Database(issue))
              }
              if rollback {
                Err(StateCollision)
              } else {
                Ok(())
              }
            })
          })
        }
        store
        .with_write(_ => {
          store.with_payload_admission_transaction(() => {
            db
            .reserve_capacity_in_transaction(
              "publication_payload",
              "peer",
              1L,
              1L,
              maximum.reserved_bytes,
              maximum.reserved_objects,
            )
            .map(_ => ())
            .map_err(issue => Database(issue))
          })
        })
        .unwrap()
        append("original", false).unwrap()
        if shortage == 1L {
          assert_true(
            append("next", false) is Err(Database(@sqlite.CapacityExceeded)),
          )
        } else {
          assert_true(append("next", true) is Err(StateCollision))
        }
        let held = store.capacity_usage().unwrap()
        assert_eq(
          (held.reserved_bytes, held.reserved_objects),
          (bytes + 1L, 1L),
        )
        store
        .with_read(read => {
          guard read.read_header(namespace_name, "next")
            is Err(@sqlite.NotFound) &&
            read.read_with_body_limit(namespace_name, "original", bytes)
            is Ok(row) &&
            row.body == body else {
            return Err(StateCollision)
          }
          Ok(())
        })
        .unwrap()
        if shortage == 0L {
          append("next", false).unwrap()
          let exact = store.capacity_usage().unwrap()
          assert_eq(
            (exact.reserved_bytes, exact.reserved_objects),
            (bytes * 2L + 1L, 1L),
          )
        }
        assert_false(
          store.operation_body_active || store.operation_return_pending,
        )
        assert_true(store.close().unwrap())
      },
    )
  }
}
