///|
#derive(Eq)
priv enum SavedResultTerminalScenario {
  ExpireDuringAuthorization
  ExpireDuringStart
  ExpireDuringOpen
  ExpireDuringFirstRead
  ExpireBeforeEmptyFinish
  ExpireAfterAcknowledgement
  AdvanceAfterStart
  CancelAfterAcknowledgement
  MaterialFailureAfterAcknowledgement
  RepeatTerminalRefusals
  RefuseRetainedSubstitutions
  ReplaceCommittedIndex
  ReplaceCommittedManifest
  ReplaceCommittedHeadRevision
  ExtendCommittedHeadWire
  RollbackDuringAuthorization
  RollbackDuringOpen
  RollbackBeforeEmptyFinish
  RetentionExpiredAtOpening
}

///|
// Use the shared driver with typed material, sink and journal ports. The
// packed tests observe the durable receipt through the public Client.
async fn verify_shared_saved_result_terminal(
  scenario : SavedResultTerminalScenario,
  format~ : String = "jsonl",
  multi_row~ : Bool = false,
  accept_bytes~ : (Bytes) -> Bytes = bytes => bytes,
) -> Unit {
  let row_count = if scenario
    is (ExpireBeforeEmptyFinish | RollbackBeforeEmptyFinish) {
    0
  } else if multi_row {
    3
  } else {
    1
  }
  let fixture = sdk_read_fixture(row_count~)
  defer (fixture.cleanup)()
  let limits : @publication.CommittedPublicationLimits = {
    wire_bytes: 1048576,
    nodes: 100000,
    depth: 64,
  }
  let publication = @publication.project_publication_request_context(
    fixture.request,
  ).unwrap()
  let context = context_cid()
  let schema = fixture.schema
  let plan = fixture.owner
    .prepare_store_commit_rows_from_fixed_schemas(
      fixture.view,
      [schema],
      limits.wire_bytes,
      limits.nodes,
      limits.depth,
    )
    .unwrap()
    .prepare_committed_publication(publication, context, limits)
    .unwrap()
  let (head_key, head_body) = plan.head_row()
  let head = @publication.decode_committed_publication_head(head_body, limits).unwrap()
  let rows : Map[(String, String), Bytes] = Map([])
  plan
  .visit_store_rows(issue => issue, (namespace_name, key, body) => {
    rows[(namespace_name, key)] = body
    Ok(())
  })
  .unwrap()
  let result_key = @publication.committed_result_record_key(
    head.index_cid(),
    "answer",
    limits,
  ).unwrap()
  fn select_saved_result(
    read : (String, String) -> Result[
      Bytes?,
      @publication.CommittedPublicationIssue,
    ],
  ) {
    let record = read(
        @publication.COMMITTED_RESULT_RECORD_NAMESPACE,
        result_key,
      )
      .unwrap()
      .unwrap()
    @publication.select_stored_committed_result(
      head,
      publication,
      context,
      "answer",
      record,
      read,
      key => read(@publication.PUBLICATION_STORE_SCHEMA_NAMESPACE, key),
      limits,
      issue => issue,
    ).unwrap()
  }
  let selected = select_saved_result((namespace_name, key) => {
    Ok(rows.get((namespace_name, key)))
  })
  let request : @host.ClientSavedResultReadRequest = {
    principal_id: "local-cli",
    purpose: "read",
    result_name: "answer",
    attempt_id: "sdk-read-original",
    format,
    chunk_bytes: if multi_row {
      4096
    } else {
      16
    },
    max_output_bytes: None,
    limits,
  }
  let at = "2026-10-13T00:00:06.000Z"
  let earlier = "2026-10-13T00:00:05.999Z"
  let expired = "2026-10-13T00:00:06.001Z"
  let after_retention = "2026-10-14T00:00:00.002Z"
  let now = Ref(
    if scenario == RetentionExpiredAtOpening {
      after_retention
    } else {
      at
    },
  )
  let allowed = Ref(true)
  let retained_allowed = Ref(true)
  let retained_reads : Array[String] = []
  let retained_at = "2026-10-14T00:00:00.000Z"
  let cancelled = Ref(false)
  let authorization_checks = Ref(0)
  let material_reads = Ref(0)
  let observations : Array[String] = []
  let grant_terms : @publication.PublicationReadGrantTerms = {
    principal_id: request.principal_id,
    purpose: request.purpose,
    data_ceiling_cid: "sha256:" + "1".repeat(64),
    max_bytes: request.chunk_bytes.to_int64(),
    max_uses: 1,
    expires_at: if scenario == AdvanceAfterStart {
      expired
    } else {
      at
    },
    authorization_context_cid: "sha256:" + "2".repeat(64),
  }
  let egress = "sha256:" + "3".repeat(64)
  let grant = selected
    .issue_result_grant([request.format], grant_terms, egress, limits)
    .unwrap()
  let original : @host.ClientSavedResultReadMaterials = {
    publication,
    selected,
    head: {
      namespace_name: @publication.PUBLICATION_STORE_INDEX_NAMESPACE,
      row: { key: head_key, revision: 0L, body: head_body, },
    },
    grant,
    read_evidence: b"original read evidence",
    retained_evidence: None,
    attempt: FreshSavedResult,
  }
  let (index_cid, manifest_cid) = selected.publication_identities()
  let replaced_cid = match scenario {
    ReplaceCommittedIndex => Some(index_cid)
    ReplaceCommittedManifest => Some(manifest_cid)
    _ => None
  }
  let changed_head = match scenario {
    ReplaceCommittedHeadRevision =>
      Some({ ..original.head.row, revision: original.head.row.revision + 1L, })
    ExtendCommittedHeadWire => {
      let previous = @utf8.decode(head_body) catch {
        _ => abort("Invalid head fixture")
      }
      assert_true(previous.has_suffix(",1]"))
      let body = @utf8.encode(previous.replace(old=",1]", new=",10]"))
      assert_eq(body.length(), head_body.length() + 1)
      Some({ ..original.head.row, body, })
    }
    _ =>
      replaced_cid.map(cid => {
        let previous = @utf8.decode(head_body) catch {
          _ => abort("Invalid head fixture")
        }
        let body = @utf8.encode(
          previous.replace(old=cid, new="sha256:" + "f".repeat(64)),
        )
        assert_true(body != head_body)
        { ..original.head.row, body, }
      })
  }
  let current_head = Ref(original.head)
  let opening_publication_rows : Array[(String, String)] = []
  let writes : Array[@host.ClientJournalPhysicalWritePlan] = []
  let events : Array[String] = []
  let terminal_refusals = [
    "first terminal write refused", "terminal storage busy", "terminal storage unavailable",
    "latest terminal write refused",
  ]
  let journal : @host.ClientSavedResultJournal[
    Unit,
    @publication.CommittedResultRead,
    Unit,
    String,
  ] = {
    read_original: read => {
      authorization_checks.val += 1
      guard allowed.val else { return Err(SavedResultAccessDenied) }
      guard read is ReadSavedResult(observed) else {
        abort("Expected an original Result read")
      }
      let selected = select_saved_result((namespace_name, key) => {
        opening_publication_rows.push((namespace_name, key))
        Ok(rows.get((namespace_name, key)))
      })
      match selected.read_available_at(observed) {
        Ok(true) => ()
        Ok(false) => return Err(SavedResultUnavailable)
        Err(issue) => return Err(SavedResultIssuanceFailure(issue))
      }
      let admission = @host.prepare_client_saved_result_read(
        request,
        observed,
        { ..original, selected, },
        selected.material(),
        _ => Ok(None),
      )
      if scenario == ExpireDuringAuthorization {
        @async.pause()
        now.val = expired
      }
      if scenario == RollbackDuringAuthorization {
        now.val = earlier
      }
      if changed_head is Some(row) {
        current_head.val = { ..original.head, row, }
      }
      admission.map(admission => {
        original: SavedResultReadOriginal(admission),
        stamp: Some(()),
      })
    },
    compare_exchange: (write, _) => {
      let start = writes.is_empty()
      events.push(if start { "START Write" } else { "terminal Write" })
      writes.push(write)
      if changed_head is Some(_) {
        let head = current_head.val
        let problem = "committed publication changed"
        let staged = write.stage(
          guards => {
            if guards.all(expected => {
                expected.namespace_name == head.namespace_name &&
                expected.row.key == head.row.key &&
                expected.row.revision == head.row.revision &&
                expected.row.body == head.row.body
              }) {
              Ok(())
            } else {
              Err(problem)
            }
          },
          _ => abort("A stale publication must not replace a row"),
          _ => {
            abort("A stale publication must not stage a grant use or attempt")
          },
          _ => abort("A stale publication must not observe a mutation"),
          problem,
        )
        return match staged {
          Err(cause) => Conflict(SavedResultStorageFailure(cause))
          Ok(_) => abort("A stale publication must not commit START")
        }
      }
      if start && scenario == ExpireDuringStart {
        @async.pause()
        now.val = expired
      }
      if !start && scenario == RepeatTerminalRefusals {
        assert_true(physical_equal(write, writes[1]))
        let attempt = writes.length() - 2
        if attempt < terminal_refusals.length() {
          return DefinitelyNotCommitted(
            SavedResultStorageFailure(terminal_refusals[attempt]),
          )
        }
      }
      Committed(Some(()))
    },
    read_attempt: (_, _, _) => {
      abort("A confirmed Write must not be observed again")
    },
  }
  let output = if multi_row {
    "{\"n\":1}\n{\"n\":2}\n{\"n\":3}\n"
  } else if format == "json" {
    "[{\"n\":1}]"
  } else {
    "{\"n\":1}\n"
  }
  let delivered = @utf8.encode(output)
  let delivered_length = delivered.length().to_int64()
  let expected_digest = if multi_row {
    "648e3954868a0606386e50f684e5cfaf7143852074e534672ca41c547d636fc0"
  } else if format == "json" {
    "8cd664de3db2ebc3a68f6507c3d786addcdaffc9393fea9ce94364129ba27a98"
  } else {
    "cedf74272c9fc8db5448283a93277e7e7eb7534b71df3bd8ab35fd9b1b73404c"
  }
  let outcome = @host.client_read_saved_result(
    request,
    journal,
    {
      open: (material, format, original) => {
        assert_true(physical_equal(material, original))
        assert_eq(
          material.row_count,
          fixture.canonical_rows.length().to_int64(),
        )
        assert_eq(format, request.format)
        events.push("open material")
        if scenario == ExpireDuringOpen {
          @async.pause()
          now.val = expired
        }
        if scenario == RollbackDuringOpen {
          now.val = earlier
        }
        if scenario == AdvanceAfterStart {
          // The same publication clock advances while the first attempt owns its lease.
          assert_eq(writes.length(), 1)
          @async.pause()
          now.val = expired
        }
        Ok({
          read: (offset, maximum) => {
            assert_false(cancelled.val)
            material_reads.val += 1
            if scenario == ExpireDuringFirstRead {
              @async.pause()
              now.val = expired
            }
            match offset {
              0L if scenario == RepeatTerminalRefusals =>
                Err("original material read failed")
              0L if material.row_count == 0L => Ok(None)
              0L => {
                let serializer = @publication.prepare_result_delivery_serializer(
                  format,
                  schema,
                  material.result_fields,
                  limits,
                  limits,
                ).unwrap()
                let frame = StringBuilder()
                frame.write_string(
                  @publication.begin_result_delivery(serializer).unwrap(),
                )
                for row in fixture.canonical_rows {
                  frame.write_string(
                    @publication.next_result_delivery_row(serializer, row).unwrap(),
                  )
                }
                frame.write_string(
                  @publication.finish_result_delivery(serializer).unwrap(),
                )
                let bytes = @utf8.encode(frame.to_string())
                assert_true(bytes.length() <= maximum)
                Ok(Some({ bytes, rows: material.row_count, }))
              }
              offset if offset == delivered_length &&
                scenario == MaterialFailureAfterAcknowledgement =>
                Err("original material read failed")
              offset if offset == delivered_length => Ok(None)
              _ => abort("Unexpected material offset")
            }
          },
          release: () => {
            @async.pause()
            events.push("return material")
            if scenario == ExpireBeforeEmptyFinish {
              now.val = expired
            }
            if scenario == RollbackBeforeEmptyFinish {
              now.val = earlier
            }
            Ok(())
          },
        })
      },
    },
    {
      write: bytes => {
        assert_eq(accept_bytes(bytes), delivered)
        now.val = expired
        allowed.val = false
        cancelled.val = scenario == CancelAfterAcknowledgement
        events.push("write bytes")
        Ok(())
      },
      finish: () => {
        @async.pause()
        events.push("finish sink")
        Ok(())
      },
    },
    {
      read: () => {
        let observed = now.val
        observations.push(observed)
        if scenario == RollbackBeforeEmptyFinish && observed == earlier {
          now.val = expired
        }
        Ok(observed)
      },
    },
    () => cancelled.val,
  )
  let reopened_publication_rows = Ref(0)
  async fn reopen(
    retained : @host.ClientSavedResultReadMaterials,
    requested : @host.ClientSavedResultReadRequest,
  ) {
    @host.client_read_saved_result(
      requested,
      {
        ..journal,
        read_original: read => {
          guard read is ReadSavedResult(observed) else {
            abort("Expected the original retained delivery")
          }
          retained_reads.push(observed)
          guard retained_allowed.val else {
            return Err(SavedResultAccessDenied)
          }
          let selected = select_saved_result((namespace_name, key) => {
            reopened_publication_rows.val += 1
            Ok(rows.get((namespace_name, key)))
          })
          assert_false(physical_equal(selected, retained.selected))
          assert_eq(
            selected.publication_identities(),
            retained.selected.publication_identities(),
          )
          @host.prepare_client_saved_result_read(
            requested,
            observed,
            { ..retained, selected, },
            selected.material(),
            _ => abort("A retained delivery must not open the grant-use point"),
          ).map(original => {
            original: SavedResultReadOriginal(original),
            stamp: Some(()),
          })
        },
        compare_exchange: (_, _) => {
          abort("A retained delivery must not write again")
        },
      },
      {
        open: (_, _, _) => {
          abort("A retained delivery must not reopen its material")
        },
      },
      {
        write: _ => abort("A retained delivery must not offer its material"),
        finish: () => {
          abort("A retained delivery must not finish the sink again")
        },
      },
      { read: () => Ok(retained_at), },
      () => false,
    )
  }
  fn stored_contract(
    name : String,
    key : String,
    write : @host.ClientJournalPhysicalWritePlan,
  ) -> @publication.PublicationContract raise {
    let row = write.mutations
      .iter()
      .find_first(change => {
        change.target.namespace_name == "publication_contract" &&
        change.target.key == key
      })
      .unwrap()
    @publication.admit_publication_contract(
      name,
      @utf8.decode(row.body),
      limits.wire_bytes,
      limits.nodes,
      limits.depth,
    ).unwrap()
  }
  assert_eq(authorization_checks.val, 1)
  let contracts = @publication.PUBLICATION_STORE_CONTRACT_NAMESPACE
  for
    point in [
      (contracts, index_cid),
      (contracts, manifest_cid),
      (contracts, selected.material().effective_retention_policy_cid),
      (@publication.COMMITTED_RESULT_RECORD_NAMESPACE, result_key),
    ] {
    assert_eq(
      opening_publication_rows.iter().filter(row => row == point).count(),
      1,
    )
  }
  match scenario {
    RetentionExpiredAtOpening => {
      assert_eq(
        selected.read_available_at("2026-10-14T00:00:00.001Z"),
        Ok(true),
      )
      assert_true(outcome is Err(SavedResultUnavailable))
      assert_eq(observations, [after_retention])
      assert_true(writes.is_empty())
      assert_true(events.is_empty())
      assert_eq(material_reads.val, 0)
      return
    }
    RollbackDuringAuthorization => {
      assert_true(
        outcome
        is Err(
          SavedResultIssuanceFailure(
            DeliveryIssuanceContract(InvalidField("observed_at")),
          ),
        ),
      )
      assert_eq(observations, [at, earlier])
      assert_true(events.is_empty())
      assert_true(writes.is_empty())
      assert_eq(material_reads.val, 0)
      return
    }
    RollbackDuringOpen => {
      assert_true(
        outcome
        is Err(
          SavedResultFailureUnrecorded(
            SavedResultIssuanceFailure(
              DeliveryIssuanceContract(InvalidField("observed_at")),
            ),
            SavedResultIssuanceFailure(
              DeliveryIssuanceContract(InvalidField("observed_at")),
            ),
            None,
          ),
        ),
      )
      assert_eq(observations, [at, at, earlier, earlier])
      assert_eq(events, ["START Write", "open material", "return material"])
      assert_eq(material_reads.val, 1)
      assert_eq(writes.length(), 1)
      let initial = writes[0]
      let start = initial.mutations
        .iter()
        .find_first(change => {
          change.target.namespace_name == "delivery_record_head"
        })
        .unwrap()
      let attempt = stored_contract(
        "delivery_attempt",
        start.target.key,
        initial,
      )
      assert_eq(@publication.delivery_attempt_requested_at(attempt), Ok(at))
      let streaming = @publication.admit_publication_contract(
        "delivery_record",
        @utf8.decode(start.body),
        limits.wire_bytes,
        limits.nodes,
        limits.depth,
      ).unwrap()
      assert_eq(
        @publication.project_delivery_record(streaming).unwrap().state,
        "streaming",
      )
      let retained = {
        ..original,
        attempt: RetainedSavedResult(attempt, grant, Some(streaming), None),
      }
      assert_true(
        reopen(retained, request) is Err(SavedResultAttemptUnresolved),
      )
      return
    }
    ReplaceCommittedIndex
    | ReplaceCommittedManifest
    | ReplaceCommittedHeadRevision
    | ExtendCommittedHeadWire => {
      assert_true(
        outcome
        is Err(SavedResultStorageFailure("committed publication changed")),
      )
      assert_eq(observations, [at, at])
      assert_eq(events, ["START Write"])
      assert_eq(writes.length(), 1)
      assert_eq(writes[0].guards.length(), 1)
      let offered = writes[0].guards[0]
      assert_eq(
        offered.namespace_name,
        @publication.PUBLICATION_STORE_INDEX_NAMESPACE,
      )
      assert_eq(
        (offered.row.key, offered.row.revision, offered.row.body),
        (head_key, 0L, head_body),
      )
      assert_true(
        @publication.decode_committed_publication_head(
          current_head.val.row.body,
          limits,
        )
        is Ok(_),
      )
      assert_eq(material_reads.val, 0)
      return
    }
    ExpireDuringAuthorization => {
      assert_true(
        outcome is Err(SavedResultIssuanceFailure(DeliveryIssuanceExpiredGrant)),
      )
      assert_eq(observations, [at, expired])
      assert_true(events.is_empty())
      assert_true(writes.is_empty())
      assert_eq(material_reads.val, 0)
      return
    }
    ExpireDuringStart
    | ExpireDuringOpen
    | ExpireDuringFirstRead
    | ExpireBeforeEmptyFinish
    | RollbackBeforeEmptyFinish
    | MaterialFailureAfterAcknowledgement
    | RepeatTerminalRefusals => {
      assert_eq(writes.length(), 2)
      let (confirmed_bytes, terminal_at) = if scenario == RepeatTerminalRefusals {
        guard outcome
          is Err(
            SavedResultFailureUnrecorded(
              SavedResultMaterialFailure("original material read failed"),
              SavedResultStorageFailure("first terminal write refused"),
              Some(cleanup),
            ),
          ) else {
          fail(
            "Expected the original failed transfer and pending terminal Write",
          )
        }
        assert_eq(observations, [at, at, at])
        assert_eq(events, [
          "START Write", "open material", "return material", "terminal Write",
        ])
        assert_eq(material_reads.val, 1)
        for refusal in terminal_refusals[1:] {
          assert_true(
            cleanup.retry_write() is Err(SavedResultStorageFailure(current)) &&
            current == refusal,
          )
          assert_true(
            outcome
            is Err(
              SavedResultFailureUnrecorded(
                SavedResultMaterialFailure("original material read failed"),
                SavedResultStorageFailure("first terminal write refused"),
                Some(original),
              ),
            ) &&
            physical_equal(original, cleanup),
          )
        }
        assert_true(cleanup.release())
        assert_true(cleanup.release())
        assert_eq(writes.length(), terminal_refusals.length() + 2)
        assert_eq(events, [
          "START Write", "open material", "return material", "terminal Write", "terminal Write",
          "terminal Write", "terminal Write", "terminal Write",
        ])
        assert_eq(observations, [at, at, at])
        (0L, at)
      } else if scenario == MaterialFailureAfterAcknowledgement {
        assert_true(
          outcome
          is Err(SavedResultMaterialFailure("original material read failed")),
        )
        assert_eq(observations, [at, at, at, expired])
        assert_eq(events, [
          "START Write", "open material", "write bytes", "return material", "terminal Write",
        ])
        assert_eq(material_reads.val, 2)
        (delivered_length, expired)
      } else if scenario == RollbackBeforeEmptyFinish {
        assert_true(
          outcome
          is Err(
            SavedResultIssuanceFailure(
              DeliveryIssuanceContract(InvalidField("observed_at")),
            ),
          ),
        )
        assert_eq(observations, [at, at, earlier, expired])
        assert_eq(events, [
          "START Write", "open material", "return material", "terminal Write",
        ])
        assert_eq(material_reads.val, 1)
        (0L, expired)
      } else {
        assert_true(
          outcome
          is Err(SavedResultIssuanceFailure(DeliveryIssuanceExpiredGrant)),
        )
        assert_eq(observations, [at, at, expired, expired])
        assert_eq(events, [
          "START Write", "open material", "return material", "terminal Write",
        ])
        assert_eq(material_reads.val, 1)
        (0L, expired)
      }
      let start = writes[0].mutations
        .iter()
        .find_first(change => {
          change.target.namespace_name == "delivery_record_head"
        })
        .unwrap()
      let terminal = writes[1]
      assert_eq(terminal.guards.length(), 1)
      assert_eq(terminal.guards[0].row.body, start.body)
      assert_eq(terminal.mutations.length(), 2)
      let closed = terminal.mutations
        .iter()
        .find_first(change => {
          change.target.namespace_name == "delivery_record_head"
        })
        .unwrap()
      assert_eq(closed.target.key, start.target.key)
      assert_eq(closed.expected_revision, Some(0L))
      let record = @publication.admit_publication_contract(
        "delivery_record",
        @utf8.decode(closed.body),
        limits.wire_bytes,
        limits.nodes,
        limits.depth,
      ).unwrap()
      let facts = @publication.project_delivery_record(record).unwrap()
      assert_eq(facts.delivery_attempt_cid, start.target.key)
      assert_eq(facts.state, "failed")
      assert_eq(facts.confirmed_byte_count, confirmed_bytes)
      assert_eq(facts.result_delivery_receipt_cid, None)
      guard @json.parse(@utf8.decode(closed.body)) is Object(terminal_record) else {
        fail("Expected the original failed delivery record")
      }
      assert_eq(terminal_record.get("exposure"), Some(Json::string("exact")))
      assert_eq(
        terminal_record.get("observed_at"),
        Some(Json::string(terminal_at)),
      )
      let stored_attempt = writes[0].mutations
        .iter()
        .find_first(change => {
          change.target.namespace_name == "publication_contract" &&
          change.target.key == start.target.key
        })
        .unwrap()
      let attempt = @publication.admit_publication_contract(
        "delivery_attempt",
        @utf8.decode(stored_attempt.body),
        limits.wire_bytes,
        limits.nodes,
        limits.depth,
      ).unwrap()
      let retained = {
        ..original,
        attempt: RetainedSavedResult(attempt, grant, Some(record), None),
      }
      assert_true(reopen(retained, request) is Err(SavedResultAttemptClosed))
      return
    }
    ExpireAfterAcknowledgement
    | AdvanceAfterStart
    | CancelAfterAcknowledgement
    | RefuseRetainedSubstitutions => ()
  }
  assert_eq(
    observations,
    if scenario == AdvanceAfterStart {
      [at, at, expired, expired]
    } else {
      [at, at, at, expired]
    },
  )
  if scenario == CancelAfterAcknowledgement {
    assert_true(outcome is Err(SavedResultCancelled))
    assert_eq(events, [
      "START Write", "open material", "write bytes", "return material", "terminal Write",
    ])
    assert_eq(writes.length(), 2)
    let initial = writes[0].mutations
      .iter()
      .find_first(change => {
        change.target.namespace_name == "delivery_record_head"
      })
      .unwrap()
    let terminal = writes[1]
    assert_eq(terminal.guards.length(), 1)
    assert_eq(terminal.guards[0].row.body, initial.body)
    assert_eq(terminal.mutations.length(), 2)
    let head = terminal.mutations
      .iter()
      .find_first(change => {
        change.target.namespace_name == "delivery_record_head"
      })
      .unwrap()
    assert_eq(head.target.key, initial.target.key)
    assert_eq(head.expected_revision, Some(0L))
    guard @json.parse(@utf8.decode(head.body)) is Object(record) else {
      fail("Expected the original cancelled delivery head")
    }
    assert_eq(record.get("state"), Some(Json::string("cancelled")))
    assert_eq(record.get("confirmed_byte_count"), Some(@json.parse("8")))
    assert_eq(record.get("exposure"), Some(Json::string("exact")))
    assert_true(record.get("result_delivery_receipt_cid") is None)
    return
  }
  let result = outcome.unwrap()
  assert_eq(writes[0].guards.length(), 1)
  let publication_guard = writes[0].guards[0]
  assert_eq(publication_guard.namespace_name, original.head.namespace_name)
  assert_eq(
    (
      publication_guard.row.key,
      publication_guard.row.revision,
      publication_guard.row.body,
    ),
    (original.head.row.key, original.head.row.revision, original.head.row.body),
  )
  assert_eq(events, [
    "START Write", "open material", "write bytes", "return material", "finish sink",
    "terminal Write",
  ])
  assert_true(result.origin is FirstDelivery)
  assert_eq(result.confirmed, delivered_length)
  assert_eq(result.sha256, expected_digest)
  assert_eq(@publication.delivery_attempt_requested_at(result.attempt), Ok(at))
  let delivery_key = @publication.publication_contract_identity(result.attempt)
  let start = writes[0].mutations
    .iter()
    .find_first(change => change.target.namespace_name == "delivery_record_head")
    .unwrap()
  assert_eq(start.target.key, delivery_key)
  assert_eq(start.expected_revision, None)
  let terminal = writes[1]
  assert_eq(terminal.guards.length(), 1)
  let guard_row = terminal.guards[0]
  assert_eq(guard_row.namespace_name, "delivery_record_head")
  assert_eq(
    (guard_row.row.key, guard_row.row.revision, guard_row.row.body),
    (delivery_key, 0L, start.body),
  )
  assert_true(terminal.exact_replacement is None)
  let receipt_key = @publication.publication_contract_identity(result.receipt)
  let receipt_wire = @publication.publication_contract_json(result.receipt)
  let record_key = @publication.publication_contract_identity(result.record)
  let record_bytes = @utf8.encode(
    @publication.publication_contract_json(result.record),
  )
  assert_eq(
    terminal.mutations.map(change => {
      (
        change.target.namespace_name,
        change.target.key,
        change.expected_revision,
        change.successor_revision(),
        change.body,
      )
    }),
    [
      (
        "publication_contract",
        receipt_key,
        None,
        0L,
        @utf8.encode(receipt_wire),
      ),
      ("publication_contract", record_key, None, 0L, record_bytes),
      ("delivery_record_head", delivery_key, Some(0L), 1L, record_bytes),
    ],
  )
  if scenario == ExpireAfterAcknowledgement {
    check_saved_delivery_originals(writes, result.attempt, grant, receipt_wire)
  }
  let record = @publication.project_delivery_record(result.record).unwrap()
  assert_eq(record.state, "succeeded")
  assert_eq(record.confirmed_byte_count, delivered_length)
  assert_eq(record.delivery_attempt_cid, delivery_key)
  assert_eq(record.result_delivery_receipt_cid, Some(receipt_key))
  guard @json.parse(@publication.publication_contract_json(result.record))
    is Object(terminal_record) else {
    fail("Expected the original terminal record")
  }
  assert_eq(terminal_record.get("observed_at"), Some(Json::string(expired)))
  let fresh = { ..request, attempt_id: "sdk-read-after-expiry", }
  assert_true(
    reopen(original, fresh)
    is Err(SavedResultIssuanceFailure(DeliveryIssuanceExpiredGrant)),
  )
  guard @json.parse(receipt_wire) is Object(receipt) else {
    fail("Expected the returned Host release receipt")
  }
  assert_eq(
    receipt.get("delivered_byte_count"),
    Some(@json.to_json(delivered.length())),
  )
  assert_eq(
    receipt.get("delivered_sha256"),
    Some(Json::string(expected_digest)),
  )
  let retained = {
    ..original,
    attempt: RetainedSavedResult(
      stored_contract("delivery_attempt", delivery_key, writes[0]),
      stored_contract(
        "result_read_grant",
        @publication.publication_contract_identity(grant),
        writes[0],
      ),
      Some(stored_contract("delivery_record", record_key, terminal)),
      Some(stored_contract("result_delivery_receipt", receipt_key, terminal)),
    ),
  }
  let before_denial = reopened_publication_rows.val
  retained_allowed.val = false
  assert_true(reopen(original, fresh) is Err(SavedResultAccessDenied))
  assert_true(reopen(retained, request) is Err(SavedResultAccessDenied))
  assert_eq(reopened_publication_rows.val, before_denial)
  retained_allowed.val = true
  let recovered = reopen(retained, request).unwrap()
  assert_true(reopened_publication_rows.val > before_denial)
  assert_true(recovered.origin is ConfirmedDelivery)
  assert_eq(
    @publication.delivery_attempt_requested_at(recovered.attempt),
    Ok(at),
  )
  assert_eq(
    @publication.publication_contract_identity(recovered.attempt),
    delivery_key,
  )
  assert_eq(
    @publication.publication_contract_json(recovered.attempt),
    @publication.publication_contract_json(result.attempt),
  )
  assert_eq(
    @publication.publication_contract_json(recovered.receipt),
    receipt_wire,
  )
  assert_eq(retained_reads, [retained_at, retained_at, retained_at, retained_at])
  assert_eq(writes.length(), 2)
  assert_eq(
    @publication.publication_contract_identity(recovered.record),
    record_key,
  )
  assert_eq(
    @publication.publication_contract_identity(recovered.receipt),
    receipt_key,
  )
  if scenario == RefuseRetainedSubstitutions {
    let invalid_identity = @publication.publication_contract_json(
      result.attempt,
    ).replace(old=delivery_key, new="sha256:" + "e".repeat(64))
    assert_true(
      @publication.admit_publication_contract(
        "delivery_attempt",
        invalid_identity,
        limits.wire_bytes,
        limits.nodes,
        limits.depth,
      )
      is Err(_),
    )
    assert_true(
      reopen(retained, { ..request, attempt_id: "another delivery", })
      is Err(SavedResultAttemptMismatch),
    )
    assert_true(
      reopen(retained, { ..request, format: "csv", })
      is Err(SavedResultAttemptMismatch),
    )
    let foreign_grant = selected
      .issue_result_grant(
        [request.format],
        { ..grant_terms, principal_id: "another reader", },
        egress,
        limits,
      )
      .unwrap()
    assert_true(
      reopen(
        {
          ..retained,
          attempt: RetainedSavedResult(
            result.attempt,
            foreign_grant,
            Some(result.record),
            Some(result.receipt),
          ),
        },
        request,
      )
      is Err(SavedResultAttemptMismatch),
    )
    let foreign_attempt = selected
      .issue_attempt(
        grant,
        request.format,
        request.attempt_id,
        "2026-10-13T00:00:05.999Z",
        limits,
      )
      .unwrap()
    assert_true(
      reopen(
        {
          ..retained,
          attempt: RetainedSavedResult(
            foreign_attempt,
            grant,
            Some(result.record),
            Some(result.receipt),
          ),
        },
        request,
      )
      is Err(SavedResultIssuanceFailure(_)),
    )
  }
}

///|
async test "shared saved Result returns material and confirms the original receipt after grant expiry" {
  verify_shared_saved_result_terminal(ExpireAfterAcknowledgement)
}

///|
async test "a saved Result keeps its accepted START when the clock advances before its first write" {
  verify_shared_saved_result_terminal(AdvanceAfterStart)
}

///|
async test "shared saved Result cancellation after sink acknowledgement keeps the original prefix" {
  verify_shared_saved_result_terminal(CancelAfterAcknowledgement)
}

///|
async test "shared saved Result expiry during authorization refuses before START" {
  verify_shared_saved_result_terminal(ExpireDuringAuthorization)
}

///|
async test "a saved Result clock rollback during authorization refuses before START" {
  verify_shared_saved_result_terminal(RollbackDuringAuthorization)
}

///|
async test "the opening saved Result clock sample controls retention before START" {
  verify_shared_saved_result_terminal(RetentionExpiredAtOpening)
}

///|
async test "a saved Result clock rollback during open returns the lease and leaves the original START unresolved" {
  verify_shared_saved_result_terminal(RollbackDuringOpen)
}

///|
async test "a saved Result clock rollback before empty finish records failure only with a recovered clock observation" {
  verify_shared_saved_result_terminal(RollbackBeforeEmptyFinish)
}

///|
async test "shared saved Result refuses changed committed head identity or storage before staging START" {
  verify_shared_saved_result_terminal(ReplaceCommittedIndex)
  verify_shared_saved_result_terminal(ReplaceCommittedManifest)
  verify_shared_saved_result_terminal(ReplaceCommittedHeadRevision)
  verify_shared_saved_result_terminal(ExtendCommittedHeadWire)
}

///|
async test "shared saved Result expiry at START acknowledgement closes the same attempt" {
  verify_shared_saved_result_terminal(ExpireDuringStart)
}

///|
async test "shared saved Result expiry during open returns the exact lease without sending" {
  verify_shared_saved_result_terminal(ExpireDuringOpen)
}

///|
async test "shared saved Result expiry during the first read returns the lease without sending" {
  verify_shared_saved_result_terminal(ExpireDuringFirstRead)
}

///|
async test "shared saved Result expiry on returning empty material refuses sink finish" {
  verify_shared_saved_result_terminal(ExpireBeforeEmptyFinish)
}

///|
async test "shared saved Result records the acknowledged prefix when the next material read fails" {
  verify_shared_saved_result_terminal(MaterialFailureAfterAcknowledgement)
}

///|
async test "shared saved Result refuses substituted saved attempts before reopening material" {
  verify_shared_saved_result_terminal(RefuseRetainedSubstitutions)
}

///|
async test "shared saved Result keeps the first failure and retries only the original terminal Write" {
  verify_shared_saved_result_terminal(RepeatTerminalRefusals)
}
