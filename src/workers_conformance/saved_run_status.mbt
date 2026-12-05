///|
priv enum WorkersStatusCommit {
  LostReplyCommitted
  LostReplyUncommitted
  LostReplyReadInterrupted
  LostReplyCancelled
}

///|
priv struct WorkersStatusStore {
  rows : Map[
    @publication_host.ClientJournalPhysicalKey,
    @publication_host.ClientJournalPhysicalRow,
  ]
  trace : Array[String]
  connection : @publication_host.ClientJournalPhysicalConnection
  mut version : UInt32
}

///|
fn WorkersStatusStore::point(
  self : Self,
  target : @publication_host.ClientJournalPhysicalReadTarget,
) -> @publication_host.ClientJournalPhysicalRow? {
  match target {
    ReadKey(key) => self.rows.get(key)
    ReadAfter(_) => abort("Unexpected ordered scan of the status fixture")
  }
}

///|
fn WorkersStatusStore::matches(
  self : Self,
  expected : @publication_host.ClientJournalPhysicalExactRow,
) -> Bool {
  let key : @publication_host.ClientJournalPhysicalKey = {
    namespace_name: expected.namespace_name,
    key: expected.row.key,
  }
  self.rows.get(key) is Some(row) &&
  row.revision == expected.row.revision &&
  row.body == expected.row.body
}

///|
// The current physical stamp type requires a SQLite identity. These values
// identify only this test's in-memory Store.
let workers_status_physical_identity : @publication_host.ClientJournalPhysicalDatabaseIdentity = {
  device: 1UL,
  inode: 1UL,
}

///|
let workers_status_port : @publication_host.ClientJournalPhysicalPort[
  WorkersStatusStore,
  String,
] = {
  observe_read_stamp: store => {
    Ok(
      store.connection
      .observe_read_stamp(workers_status_physical_identity, store.version)
      .unwrap(),
    )
  },
  read_row: (_, _) => abort("Expected a bounded point read"),
  observe_header: (store, target) => {
    Ok(
      store
      .point(target)
      .map(row => {
        key: row.key,
        revision: row.revision,
        body_bytes: row.body.length().to_int64(),
      }),
    )
  },
  read_exact_body: (store, target, header) => {
    guard store.point(target) is Some(row) &&
      row.key == header.key &&
      row.revision == header.revision &&
      row.body.length().to_int64() == header.body_bytes else {
      return Err("physical row changed")
    }
    Ok(row)
  },
  read_body_batch: None,
  match_exact_rows: Some((store, guards) => {
    Ok(guards.iter().all(row => store.matches(row)))
  }),
  insert: (_, _, _) => abort("Unexpected insert"),
  compare_exchange: (store, key, revision, body) => {
    guard store.rows.get(key) is Some(row) && row.revision == revision else {
      return Err("physical revision changed")
    }
    store.rows[key] = { ..row, revision: revision + 1L, body, }
    store.version += 1U
    Ok(revision + 1L)
  },
  remove_exact: (_, _, _, _) => abort("Unexpected removal"),
  capacity_usage: (_, _) => abort("Unexpected capacity usage"),
  read_capacity: (_, _) => abort("Unexpected capacity read"),
  reserve_capacity: (_, _, _, _) => abort("Unexpected capacity reservation"),
  release_exact_capacity: (_, _, _) => abort("Unexpected capacity release"),
  grow_capacity: (_, _, _, _, _, _) => abort("Unexpected capacity growth"),
  transaction_step: (_, _) => abort("Unexpected separate transaction step"),
  transaction_fenced: _ => abort("Unexpected transaction state query"),
  fence_transactions: _ => abort("Unexpected transaction fence"),
  find_run_definition_key: (_, _) => abort("Unexpected definition scan"),
  observe_evidence_usage: (_, _, _) => abort("Unexpected evidence scan"),
  read_schema: (_, _) => abort("Unexpected schema read"),
  install_schema: (_, _, _) => abort("Unexpected schema installation"),
  clock: (_, _) => Ok(1792540802000L),
  random_bytes: (_, _) => abort("Unexpected entropy request"),
}

///|
fn WorkersStatusStore::read(
  self : Self,
  namespace_name : String,
  key : String,
) -> Result[@publication_host.ClientJournalPhysicalRow?, String] {
  @publication_host.read_client_journal_funded_row(
    workers_status_port,
    self,
    ReadKey({ namespace_name, key, }),
    65536L,
    (_, _, header, bound) => {
      if header.body_bytes <= bound {
        Ok(())
      } else {
        Err("body exceeds bound")
      }
    },
  )
}

///|
fn WorkersStatusStore::seed(
  self : Self,
  namespace_name : String,
  key : String,
  revision : Int64,
  body : Bytes,
) -> Unit {
  self.rows[{ namespace_name, key, }] = { key, revision, body, }
}

///|
async fn workers_saved_run_status(commit : WorkersStatusCommit) -> String {
  let definition = @publication.admit_publication_contract(
    "run_definition", client_saved_manifest_definition, 65536, 8192, 64,
  ).unwrap()
  let manifest = @publication.admit_publication_contract(
    "result_manifest", client_saved_manifest_manifest, 65536, 8192, 64,
  ).unwrap()
  let state = @publication.run_state_wire_with_control(
    client_saved_manifest_state.replace(
      old="\"revision\":4",
      new="\"revision\":7",
    ),
    3,
    false,
    false,
    false,
    false,
    65536,
    8192,
    64,
  ).unwrap()
  let observation = @publication.prepare_run_state_observation(
    state, "saved-manifest-fixture", 7L, 65536, 8192, 64,
  ).unwrap()
  let original = @publication_host.prepare_client_run_state_original(
    definition, manifest, state,
  ).unwrap()
  let submitted = @publication_host.decode_client_submitted_journal_row(
    @utf8.encode(saved_submission_ready),
  ).unwrap()
  let (request, _, _) = submitted.run_admission.unwrap()
  let reference = submitted.reference
  let key = @publication_host.client_submission_reference_record_request_id(
    reference,
  )
  let run_key = @publication_host.client_request_scope_cid(request)
  let body = @publication_host.client_submitted_intent_journal_row_body(
    @publication_host.client_submission_reference_record_wire(reference),
    submitted.intent,
    run_admission=Some(
      (request, @publication.publication_contract_identity(definition), 2L),
    ),
    run_state_original=Some(original.wire()),
    run_state_observation=Some((7L, Some(observation.key()))),
  ).unwrap()
  let store : WorkersStatusStore = {
    rows: Map([]),
    trace: [],
    version: 1U,
    connection: @publication_host.bind_client_journal_physical_connection(
      workers_status_physical_identity,
    ),
  }
  store.seed("client_run_custody", "issued", 0L, b"1")
  store.seed("client_submitted_intent_custody", "issued", 0L, b"1")
  store.seed("client_runs", run_key, 3L, b"actual-original-run")
  store.seed("client_submitted_intents", key, 6L, body)
  let snapshot = () => {
    @publication_host.read_client_saved_submission(
      reference,
      (namespace_name, key) => store.read(namespace_name, key),
      _ => {
        Ok({
          request,
          definition,
          checkpoint: None,
          cancellation_head: None,
          task_materials_cid: None,
        })
      },
      "saved Run custody lost",
    )
    .unwrap()
    .unwrap()
  }
  let read = (
    purpose : @publication_host.ClientStatusReadPurpose[
      @publication_host.ClientJournalPhysicalReadStamp,
    ],
  ) => {
    let stamp = (workers_status_port.observe_read_stamp)(store).unwrap()
    let matched_owner = purpose is ReadStatusSuccessor(Some(owner), _) &&
      store.matches(owner)
    let reply : @publication_host.ClientJournalReadReply[
      @publication_host.ClientSavedStatusOriginal,
      @publication_host.ClientJournalPhysicalReadStamp,
    ] = {
      original: { snapshot: snapshot(), stopped: None, matched_owner, },
      stamp: Some(stamp),
    }
    reply
  }
  let issued = @async.Cond()
  let return_reply = @async.Cond()
  let journal : @publication_host.ClientOperationJournal[
    @publication_host.ClientStatusReadPurpose[
      @publication_host.ClientJournalPhysicalReadStamp,
    ],
    @publication_host.ClientSavedStatusOriginal,
    @publication_host.ClientJournalPhysicalReadStamp,
    Unit,
    Int32,
    String,
    @publication_host.ClientStatusIssue[String],
  ] = {
    read_original: purpose => {
      store.trace.push("read")
      Ok(read(purpose))
    },
    compare_exchange: (plan, _) => {
      store.trace.push("cas")
      let match_rows = workers_status_port.match_exact_rows.unwrap()
      guard match_rows(store, plan.guards) is Ok(true) else {
        return Conflict(StatusObservationChanged)
      }
      guard plan.mutations
        is [{ target, expected_revision: Some(revision), body, }] else {
        return DefinitelyNotCommitted(
          StatusJournalFailure("unexpected mutation"),
        )
      }
      if !(commit is LostReplyUncommitted) &&
        (workers_status_port.compare_exchange)(store, target, revision, body)
        is Err(cause) {
        return DefinitelyNotCommitted(StatusJournalFailure(cause))
      }
      if commit is LostReplyCancelled {
        issued.signal()
        return_reply.wait()
      }
      OutcomeUnknown(Some(1), Some("COMMIT reply lost"))
    },
    read_attempt: (attempt, purpose, confirm) => {
      store.trace.push("read-attempt")
      guard attempt == 1 else {
        return Err(StatusJournalFailure("foreign attempt"))
      }
      let confirmed = confirm(read(purpose))
      store.trace.push(if confirmed { "matched" } else { "mismatched" })
      if commit is LostReplyReadInterrupted {
        return Err(StatusJournalFailure("Read return failed"))
      }
      Ok(confirmed)
    },
  }
  let observer : @publication_host.ClientStatusObservationPort[
    @publication_host.ClientSavedSubmissionSnapshot,
    Unit,
    String,
  ] = {
    authorize: () => Ok(()),
    observe: (_, _) => {
      let at = "2026-10-21T00:00:02.000Z"
      let availability : @publication.ResultAvailability = {
        name: "answer",
        state: Available,
        reason: ConfirmedPresent,
      }
      let value = @publication.issue_succeeded_run_state(
        "saved-manifest-fixture",
        at,
        ["answer"],
        [availability],
        [at],
        65536,
        8192,
        64,
      ).unwrap()
      Ok({ value, manifest: Some(manifest), evidence: (), })
    },
    current: _ => Ok(()),
    release: _ => {
      store.trace.push("release")
      Ok(())
    },
  }
  let outcome = Ref(None)
  @async.with_task_group(group => {
    let pending = group.spawn(() => {
      @publication_host.client_status_saved_run(
        journal,
        observer,
        {
          read: source => {
            (workers_status_port.clock)(store, source).map_err(cause => {
              StatusClockFailure(cause)
            })
          },
        },
        (_, _) => true,
        (a, b) => a.same_physical_mark(b),
        project_control=true,
      )
    })
    if commit is LostReplyCancelled {
      issued.wait()
      store.trace.push("cancel")
      pending.cancel()
      return_reply.signal()
    }
    outcome.val = Some(pending.wait())
  })
  let (status, cause) = match outcome.val.unwrap() {
    Ok(wire) => (@json.parse(wire), Json::null())
    Err(StatusCommitUnknown(Some(cause))) => (Json::null(), Json::string(cause))
    Err(_) => abort("Unexpected saved Run status outcome")
  }
  Json::object(
    Map([
      ("status", status),
      ("cause", cause),
      ("trace", Json::array(store.trace.map(Json::string))),
      (
        "savedRevision",
        Json::number(
          @publication_host.client_saved_submission_revision(snapshot()).to_double(),
        ),
      ),
    ]),
  ).stringify()
}

///|
#export_name("workersSavedRunStatus")
pub fn workers_saved_run_status_js(mode : String) -> @js_async.Promise[String] {
  let commit = match mode {
    "lost-committed" => LostReplyCommitted
    "lost-uncommitted" => LostReplyUncommitted
    "lost-read-interrupted" => LostReplyReadInterrupted
    "lost-cancelled" => LostReplyCancelled
    _ => abort("Unknown saved Run status case")
  }
  @js_async.Promise::from_async(() => workers_saved_run_status(commit))
}
