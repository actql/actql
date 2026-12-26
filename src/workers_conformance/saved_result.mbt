///|
priv enum WorkersResultCase {
  DeliverResult
  RetainResult
  ReuseResultGrant
  DenyResult
  CancelResult
  CancelDuringRead
  LoseStart
  LoseTerminal
  LoseTerminalReturn
  UnavailableSuccessfulWrite
  AbortedSuccessfulWrite
  ConflictingSuccessfulWrite
  ConflictingSuccessfulRetry
  FailSink
  LoseMaterialReturn
  RefuseMaterialFailureWrite
  LimitOutput
  InvalidChunkBound
  RefuseFailureWrite
}

///|
fn WorkersStatusStore::result_point(
  self : Self,
  namespace_name : String,
  key : String,
) -> ClientResultRow? {
  self.rows.get({ namespace_name, key, })
}

///|
type ClientResultRow = @publication_host.ClientJournalPhysicalRow

///|
fn WorkersStatusStore::result_contract(
  self : Self,
  name : String,
  cid : String,
) -> @publication.PublicationContract {
  let original = self
    .result_point(@publication.PUBLICATION_STORE_CONTRACT_NAMESPACE, cid)
    .unwrap()
  let wire = @utf8.decode(original.body) catch {
    _ => abort("Invalid fixture wire")
  }
  @publication.admit_publication_contract(name, wire, 65536, 4096, 32).unwrap()
}

///|
fn WorkersStatusStore::result_attempt(
  self : Self,
  attempt_key : String,
) -> @publication_host.ClientSavedResultAttemptRead {
  guard self.result_point(
      @publication.PUBLICATION_STORE_DELIVERY_ATTEMPT_NAMESPACE,
      attempt_key,
    )
    is Some(pointer) else {
    return FreshSavedResult
  }
  let cid = @publication.admit_publication_store_contract_pointer(pointer.body).unwrap()
  let attempt = self.result_contract("delivery_attempt", cid)
  let grant = self.result_contract(
    "result_read_grant",
    @publication.delivery_attempt_read_grant_cid(attempt).unwrap(),
  )
  let row = self
    .result_point(@publication.PUBLICATION_STORE_DELIVERY_HEAD_NAMESPACE, cid)
    .unwrap()
  let wire = @utf8.decode(row.body) catch {
    _ => abort("Invalid terminal fixture")
  }
  let record = @publication.admit_publication_contract(
    "delivery_record", wire, 65536, 4096, 32,
  ).unwrap()
  let receipt = @publication.project_delivery_record(record).unwrap().result_delivery_receipt_cid.map(cid => {
      self.result_contract("result_delivery_receipt", cid)
    },
  )
  RetainedSavedResult(attempt, grant, Some(record), receipt)
}

///|
fn WorkersStatusStore::apply_result_write(
  self : Self,
  plan : @publication_host.ClientJournalPhysicalWritePlan,
) -> Bool {
  if !plan.guards.iter().all(row => self.matches(row)) {
    return false
  }
  for change in plan.mutations {
    let current = self.rows.get(change.target)
    if current.map(row => row.revision) != change.expected_revision &&
      !(change.retains_exact_original() &&
      current is Some(row) &&
      row.revision == 0L &&
      row.body == change.body) {
      return false
    }
  }
  for change in plan.mutations {
    if !(change.retains_exact_original() && self.rows.contains(change.target)) {
      self.rows[change.target] = {
        key: change.target.key,
        revision: change.expected_revision.unwrap_or(-1L) + 1L,
        body: change.body,
      }
    }
  }
  self.version += 1U
  true
}

///|
fn workers_result_publication(
  store : WorkersStatusStore,
) -> (
  @publication.PublicationRequestContext,
  @publication.CommittedResultSelection,
  @publication_host.ClientJournalPhysicalExactRow,
  @publication.CommittedPublicationLimits,
) {
  let fixture = commit_read_fixture()
  let original = fixture.preparation
  while true {
    if original.advance(32).unwrap().0 {
      break
    }
  }
  let view = original.finish_view().unwrap()
  let schema = "{\"value\":{\"nullable\":false,\"type\":\"integer\"}}"
  let limits : @publication.CommittedPublicationLimits = {
    wire_bytes: 65536,
    nodes: 4096,
    depth: 32,
  }
  let request = @publication.project_publication_request_context(
    fixture.originals[5],
  ).unwrap()
  let context = ordering_test_cid("f")
  let plan = original
    .prepare_store_commit_rows_from_fixed_schemas(
      view,
      [schema],
      65536,
      4096,
      32,
    )
    .unwrap()
    .prepare_committed_publication(request, context, limits)
    .unwrap()
  let head_namespace = @publication.PUBLICATION_STORE_INDEX_NAMESPACE
  let result_namespace = @publication.COMMITTED_RESULT_RECORD_NAMESPACE
  plan
  .visit_store_rows(issue => issue, (namespace_name, key, data) => {
    store.seed(namespace_name, key, 0L, data)
    Ok(())
  })
  .unwrap()
  let head_key = @publication.publication_index_storage_key(
    fixture.originals[7],
    65536,
    4096,
    32,
  ).unwrap()
  let head = store.result_point(head_namespace, head_key).unwrap()
  let record_key = @publication.committed_result_record_key(
    @publication.publication_contract_identity(fixture.originals[7]),
    "answer",
    limits,
  ).unwrap()
  let record = store.result_point(result_namespace, record_key).unwrap()
  let selected = @publication.select_stored_committed_result(
    @publication.decode_committed_publication_head(head.body, limits).unwrap(),
    request,
    context,
    "answer",
    record.body,
    (namespace_name, key) => {
      Ok(store.result_point(namespace_name, key).map(row => row.body))
    },
    schema_cid => {
      Ok(
        store
        .result_point(
          @publication.PUBLICATION_STORE_SCHEMA_NAMESPACE,
          schema_cid,
        )
        .map(row => row.body),
      )
    },
    limits,
    issue => issue,
  ).unwrap()
  original.release_view(view).unwrap()
  (request, selected, { namespace_name: head_namespace, row: head, }, limits)
}

///|
async fn workers_saved_result(mode : WorkersResultCase) -> String {
  let store : WorkersStatusStore = { rows: Map([]), trace: [], version: 0U, }
  let (root, selected, head, limits) = workers_result_publication(store)
  let request : @publication_host.ClientSavedResultReadRequest = {
    principal_id: "worker-reader",
    purpose: "read",
    result_name: "answer",
    attempt_id: "worker-original",
    format: "jsonl",
    chunk_bytes: if mode is InvalidChunkBound {
      0
    } else {
      9
    },
    max_output_bytes: if mode is LimitOutput {
      Some(1L)
    } else {
      None
    },
    limits,
  }
  let at = "2026-09-18T00:30:00.000Z"
  let records : Array[String] = []
  let refused = Ref(false)
  let lose_attempt_return = Ref(mode is LoseTerminalReturn)
  fn journal_for(
    request : @publication_host.ClientSavedResultReadRequest,
  ) -> @publication_host.ClientSavedResultJournal[
    WorkersStatusMark,
    WorkersStatusStore,
    UInt32,
    String,
  ] {
    {
      read_original: plan => {
        guard plan is ReadSavedResult(observed) && observed == at else {
          abort("Unexpected opening plan")
        }
        store.trace.push("read")
        store.trace.push("authorize")
        if mode is DenyResult {
          return Err(SavedResultAccessDenied)
        }
        let attempt = store.result_attempt(
          @publication.delivery_attempt_storage_key(request.attempt_id),
        )
        let grant = match attempt {
          FreshSavedResult => {
            store.trace.push("grant")
            selected
            .issue_result_grant(
              ["jsonl"],
              {
                principal_id: request.principal_id,
                purpose: request.purpose,
                data_ceiling_cid: ordering_test_cid("1"),
                max_bytes: 64L,
                max_uses: if mode is ReuseResultGrant {
                  2
                } else {
                  1
                },
                expires_at: "2026-09-18T01:00:00.000Z",
                authorization_context_cid: ordering_test_cid("2"),
              },
              ordering_test_cid("3"),
              limits,
            )
            .unwrap()
          }
          RetainedSavedResult(_, grant, _, _) => grant
        }
        @publication_host.prepare_client_saved_result_read(
          request,
          observed,
          {
            publication: root,
            selected,
            head,
            grant,
            read_evidence: b"read-evidence",
            retained_evidence: None,
            attempt,
          },
          store,
          target => {
            store.trace.push("usage")
            Ok(store.rows.get(target.key))
          },
        ).map(admitted => {
          original: SavedResultReadOriginal(admitted),
          stamp: Some({ owner: store, version: store.version, }),
        })
      },
      compare_exchange: (plan, evidence) => {
        guard physical_equal(store, evidence) else { abort("Foreign evidence") }
        let start = plan.mutations
          .iter()
          .any(change => {
            change.target.namespace_name ==
            @publication.PUBLICATION_STORE_DELIVERY_ATTEMPT_NAMESPACE
          })
        store.trace.push(if start { "start" } else { "terminal" })
        if !start && mode is ConflictingSuccessfulWrite {
          return Conflict(SavedResultOriginalMismatch)
        }
        if !start &&
          mode
          is (RefuseFailureWrite
          | RefuseMaterialFailureWrite
          | UnavailableSuccessfulWrite
          | AbortedSuccessfulWrite
          | ConflictingSuccessfulRetry) &&
          !refused.val {
          refused.val = true
          if mode is ConflictingSuccessfulRetry {
            guard plan.mutations
              .iter()
              .find_first(change => {
                change.target.namespace_name ==
                @publication.PUBLICATION_STORE_DELIVERY_HEAD_NAMESPACE
              })
              is Some(change) &&
              store.rows.get(change.target) is Some(row) else {
              abort("Missing existing delivery head")
            }
            // Another writer advances the version while this write is refused.
            store.rows[change.target] = { ..row, revision: row.revision + 1L, }
            store.version += 1U
          }
          let issue = @publication_host.SavedResultStorageFailure(
            "write not issued",
          )
          return if mode is AbortedSuccessfulWrite {
            DefinitelyNotCommitted(issue)
          } else {
            Unavailable(issue)
          }
        }
        guard store.apply_result_write(plan) else {
          return Conflict(SavedResultOriginalMismatch)
        }
        for change in plan.mutations {
          if change.target.namespace_name ==
            @publication.PUBLICATION_STORE_DELIVERY_HEAD_NAMESPACE {
            let row = store.rows.get(change.target).unwrap()
            let wire = @utf8.decode(row.body) catch {
              _ => abort("Invalid committed delivery record")
            }
            let record = @publication.admit_publication_contract(
              "delivery_record", wire, 65536, 4096, 32,
            ).unwrap()
            records.push(
              @publication.project_delivery_record(record).unwrap().state,
            )
          }
        }
        if (start && mode is LoseStart) ||
          (!start && mode is (LoseTerminal | LoseTerminalReturn)) {
          OutcomeUnknown(Some(store.version), Some("commit reply lost"))
        } else {
          Committed(Some({ owner: store, version: store.version, }))
        }
      },
      read_attempt: (attempt, plan, confirm) => {
        store.trace.push("read-attempt")
        guard plan is ObserveSavedResultWrite(Some(mark), mutations) &&
          physical_equal(mark.owner, store) &&
          mark.version + 1U == attempt &&
          attempt == store.version else {
          return Err(SavedResultOriginalMismatch)
        }
        let matched = confirm({
          original: SavedResultWriteOriginal(
            mutations.map(row => store.rows.get(row.target)),
          ),
          stamp: Some({ owner: store, version: store.version, }),
        })
        if lose_attempt_return.val {
          Err(SavedResultStorageFailure("read return lost"))
        } else {
          Ok(matched)
        }
      },
    }
  }
  let output : Array[String] = []
  let cancelled = Ref(false)
  let material : @publication_host.ClientSavedResultMaterialPort[
    WorkersStatusStore,
    String,
  ] = {
    open: (material, format, evidence) => {
      guard material.row_count == 1L &&
        format == "jsonl" &&
        physical_equal(store, evidence) else {
        abort("Wrong Result material")
      }
      store.trace.push("open")
      Ok({
        read: (offset, limit) => {
          assert_eq(limit, 9)
          store.trace.push("chunk")
          @async.with_task_group(group => group.spawn(() => ()).wait())
          if mode is CancelDuringRead {
            cancelled.val = true
          }
          match offset {
            0L => Ok(Some({ bytes: b"{\"value\":", rows: 0L, }))
            9L => Ok(Some({ bytes: b"7}\n", rows: 1L, }))
            12L => Ok(None)
            _ => Err("wrong material offset")
          }
        },
        release: () => {
          store.trace.push("release")
          if mode is (LoseMaterialReturn | RefuseMaterialFailureWrite) {
            Err("release lost")
          } else {
            Ok(())
          }
        },
      })
    },
  }
  let sink : @publication_host.ClientSavedResultSink[String] = {
    write: bytes => {
      store.trace.push("write")
      if mode is (DeliverResult | FailSink) {
        let offers = store.trace.length()
        @async.pause()
        assert_eq(store.trace.length(), offers)
      }
      let text = @utf8.decode(bytes) catch {
        _ => abort("Invalid sink fixture")
      }
      if output.length() == 1 &&
        mode
        is (FailSink
        | LoseMaterialReturn
        | RefuseMaterialFailureWrite
        | RefuseFailureWrite) {
        output.push(text[:1].to_owned())
        return Err(("sink failed", @publication.InvokedOfferFailed(1, Some(2))))
      }
      output.push(text)
      if mode is CancelResult {
        cancelled.val = true
      }
      Ok(())
    },
    finish: () => {
      store.trace.push("finish")
      Ok(())
    },
  }
  async fn deliver(request : @publication_host.ClientSavedResultReadRequest) {
    @publication_host.client_read_saved_result(
      request,
      journal_for(request),
      material,
      sink,
      {
        read: () => {
          store.trace.push("clock")
          Ok(at)
        },
      },
      () => cancelled.val,
    )
  }
  let mut result = deliver(request)
  let final_request = if mode is ReuseResultGrant {
    { ..request, attempt_id: "worker-second", }
  } else {
    request
  }
  if mode is (RetainResult | ReuseResultGrant) {
    result = deliver(final_request)
  }
  let reply = match result {
    Ok(value) =>
      match value.origin {
        @publication.FirstDelivery => "delivered"
        @publication.ConfirmedDelivery => "retained"
        @publication.RecoveredDeliveryCommit => "recovered"
      }
    Err(SavedResultCancelled) => "cancelled"
    Err(SavedResultAccessDenied) => "denied"
    Err(SavedResultInvalidChunkBound) => "invalid-chunk-bound"
    Err(SavedResultOriginalMismatch) if mode is ConflictingSuccessfulWrite =>
      "terminal-conflict"
    Err(
      SavedResultCompletionUnrecorded(
        SavedResultCommitUnknown(
          SavedResultTerminalWrite,
          _,
          Some("commit reply lost"),
        ),
        None,
        cleanup,
      ),
    ) => {
      let pending = @publication_host.finish_client_saved_result_read(result)
      guard pending
        is Err(
          SavedResultCompletionUnrecorded(
            SavedResultCommitUnknown(
              SavedResultTerminalWrite,
              _,
              Some("commit reply lost"),
            ),
            Some(
              SavedResultCommitUnknown(
                SavedResultTerminalWrite,
                _,
                Some("commit reply lost"),
              ),
            ),
            original,
          ),
        ) &&
        physical_equal(original, cleanup) else {
        abort("The original terminal observation must remain pending")
      }
      lose_attempt_return.val = false
      let completion = @publication_host.finish_client_saved_result_read(
        pending,
      ).unwrap()
      assert_true(completion.origin is @publication.RecoveredDeliveryCommit)
      assert_eq(completion.confirmed, 12L)
      "terminal-read-recovered"
    }
    Err(
      SavedResultCompletionUnrecorded(
        SavedResultStorageFailure("write not issued"),
        None,
        cleanup,
      ),
    ) if mode is ConflictingSuccessfulRetry => {
      assert_true(
        @publication_host.finish_client_saved_result_read(result)
        is Err(SavedResultOriginalMismatch),
      )
      assert_true(cleanup.release())
      "terminal-retry-conflict"
    }
    Err(
      SavedResultCompletionUnrecorded(
        SavedResultStorageFailure("write not issued"),
        None,
        _,
      ),
    ) => {
      let completion = @publication_host.finish_client_saved_result_read(result).unwrap()
      assert_eq(completion.confirmed, 12L)
      assert_eq(
        @publication.project_delivery_record(completion.record).unwrap().result_delivery_receipt_cid,
        Some(@publication.publication_contract_identity(completion.receipt)),
      )
      "success-recorded"
    }
    Err(
      SavedResultCommitUnknown(
        SavedResultStartWrite,
        _,
        Some("commit reply lost"),
      ),
    ) => "start-unknown"
    Err(
      SavedResultCommitUnknown(
        SavedResultTerminalWrite,
        _,
        Some("commit reply lost"),
      ),
    ) => "terminal-unknown"
    Err(SavedResultSinkWriteFailure("sink failed")) => "sink-failed"
    Err(
      SavedResultMaterialReturnFailure(
        Some(SavedResultSinkWriteFailure("sink failed")),
        "release lost",
      ),
    ) => "material-return-unknown"
    Err(
      SavedResultFailureUnrecorded(
        SavedResultMaterialReturnFailure(
          Some(SavedResultSinkWriteFailure("sink failed")),
          "release lost",
        ),
        SavedResultStorageFailure("write not issued"),
        Some(cleanup),
      ),
    ) => {
      guard cleanup.release() else {
        abort("Material failure record did not resume")
      }
      "material-failure-recorded"
    }
    Err(SavedResultProgressFailure(@publication.DeliverySinkLimitExceeded)) =>
      "output-limited"
    Err(
      SavedResultFailureUnrecorded(
        SavedResultSinkWriteFailure("sink failed"),
        _,
        Some(cleanup),
      ),
    ) => {
      guard cleanup.release() else { abort("Failure write did not resume") }
      "failure-recorded"
    }
    Err(_) => abort("Unexpected saved Result issue")
  }
  let (record, usage) : (Json, Json) = match
    store.result_attempt(
      @publication.delivery_attempt_storage_key(final_request.attempt_id),
    ) {
    RetainedSavedResult(_, grant, Some(record), _) => {
      let row = store
        .result_point(
          @publication.PUBLICATION_STORE_GRANT_USAGE_NAMESPACE,
          @publication.publication_contract_identity(grant),
        )
        .unwrap()
      let use_wire = @utf8.decode(row.body) catch {
        _ => abort("Invalid grant-use fixture")
      }
      (
        @json.parse(@publication.publication_contract_json(record)),
        @json.parse(use_wire),
      )
    }
    _ => (Json::null(), Json::null())
  }
  Json::object(
    Map::from_array([
      ("reply", Json::string(reply)),
      ("record", record),
      ("records", Json::array(records.map(Json::string))),
      ("usage", usage),
      ("output", Json::string(output.join(""))),
      ("trace", Json::array(store.trace.map(Json::string))),
    ]),
  ).stringify()
}

///|
#export_name("workersSavedResult")
pub fn workers_saved_result_js(name : String) -> @js_async.Promise[String] {
  let mode = match name {
    "complete" => DeliverResult
    "retained" => RetainResult
    "reused-grant" => ReuseResultGrant
    "denied" => DenyResult
    "cancel" => CancelResult
    "cancel-during-read" => CancelDuringRead
    "start-lost" => LoseStart
    "terminal-lost" => LoseTerminal
    "terminal-read-return-lost" => LoseTerminalReturn
    "terminal-write-unavailable" => UnavailableSuccessfulWrite
    "terminal-write-aborted" => AbortedSuccessfulWrite
    "terminal-write-conflict" => ConflictingSuccessfulWrite
    "terminal-retry-conflict" => ConflictingSuccessfulRetry
    "sink-failed" => FailSink
    "material-return-lost" => LoseMaterialReturn
    "material-failure-write-refused" => RefuseMaterialFailureWrite
    "output-limited" => LimitOutput
    "invalid-chunk-bound" => InvalidChunkBound
    "failure-write-refused" => RefuseFailureWrite
    _ => abort("Unknown saved Result test")
  }
  @js_async.Promise::from_async(() => workers_saved_result(mode))
}
