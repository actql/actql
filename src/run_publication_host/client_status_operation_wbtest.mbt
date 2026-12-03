///|
priv enum StatusContractCommit {
  CommitReturned
  LostReplyProven
  LostReplyUnproven
  LostReplyReadFailed
}

///|
priv struct StatusContractFixture {
  definition : @publication.PublicationContract
  manifest : @publication.PublicationContract
  rows : Array[(String, ClientJournalPhysicalRow)]
  mut authorized : Bool
  mut reads : Int32
  mut writes : Int32
  mut readbacks : Int32
  mut releases : Int32
}

///|
fn status_contract_fixture() -> StatusContractFixture {
  let (definition, manifest) = client_saved_manifest_fixture()
  let original_wire = @publication.run_state_wire_with_control(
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
    original_wire, "saved-manifest-fixture", 7L, 65536, 8192, 64,
  ).unwrap()
  let original = prepare_client_run_state_original(
    definition, manifest, original_wire,
  ).unwrap()
  let retained = decode_client_submitted_journal_row(
    @utf8.encode(saved_submission_ready),
  ).unwrap()
  let admission = retained.run_admission.unwrap()
  let body = client_submitted_intent_journal_row_body(
    client_submission_reference_record_wire(retained.reference),
    retained.intent,
    run_admission=Some(
      (admission.0, @publication.publication_contract_identity(definition), 2L),
    ),
    run_state_original=Some(original.wire()),
    run_state_observation=Some((7L, Some(observation.key()))),
  ).unwrap()
  let text = @utf8.decode(body) catch { _ => abort("invalid UTF-8 fixture") }
  let rows = saved_snapshot_rows(text)
  for index, entry in rows {
    let (table, row) = entry
    if table == "client_runs" {
      rows[index] = (table, { ..row, revision: 3L, })
    }
  }
  {
    definition,
    manifest,
    rows,
    authorized: true,
    reads: 0,
    writes: 0,
    readbacks: 0,
    releases: 0,
  }
}

///|
fn StatusContractFixture::original(
  self : StatusContractFixture,
) -> ClientSavedSubmissionSnapshot {
  read_client_saved_submission(
    saved_snapshot_reference(),
    (table, key) => inventory_read(self.rows, table, key),
    _ => Ok({ ..saved_snapshot_run(), definition: self.definition, }),
    "fixture custody",
  )
  .unwrap()
  .unwrap()
}

///|
async fn StatusContractFixture::status(
  self : StatusContractFixture,
  available : Bool,
  commit : StatusContractCommit,
  during_observation~ : () -> Unit = () => (),
  before_commit_reply~ : async () -> Unit = () => (),
  read_only~ : Bool = false,
) -> Result[String, ClientStatusIssue[String]] {
  let read = () => { original: self.original(), stamp: None, }
  let journal : ClientStatusJournalPort[
    Unit,
    ClientSavedSubmissionSnapshot,
    Unit,
    ClientJournalPhysicalWritePlan,
    Int32,
    String,
  ] = {
    read_original: _ => {
      self.reads += 1
      Ok(read())
    },
    compare_exchange: (_, plan) => {
      self.writes += 1
      for guard_row in plan.change.guards {
        guard inventory_read(
            self.rows,
            guard_row.namespace_name,
            guard_row.row.key,
          )
          is Ok(Some(current)) &&
          current.revision == guard_row.row.revision &&
          current.body == guard_row.row.body else {
          return Err(StatusObservationChanged)
        }
      }
      guard plan.change.mutations is [mutation] &&
        mutation.target.namespace_name == "client_submitted_intents" else {
        return Err(StatusJournalFailure("unexpected mutation"))
      }
      for index, entry in self.rows {
        let (table, row) = entry
        if table == mutation.target.namespace_name &&
          row.key == mutation.target.key {
          guard mutation.expected_revision == Some(row.revision) else {
            return Err(StatusObservationChanged)
          }
          self.rows[index] = (
            table,
            { ..row, revision: row.revision + 1L, body: mutation.body, },
          )
        }
      }
      before_commit_reply()
      let (reply, attempt, cause) = match commit {
        CommitReturned => (ReturnedSuccess, None, None)
        _ =>
          (ReturnedFailure(StepReplyLost), Some(1), Some("COMMIT reply lost"))
      }
      Ok({
        reply,
        attempt,
        cause,
        state: Some(NoActiveTransaction),
        stamp: None,
      })
    },
    read_attempt: (attempt, confirm) => {
      self.readbacks += 1
      if attempt != 1 || commit is LostReplyUnproven {
        return Ok(StatusAttemptUnproven)
      }
      let successor = read()
      if !confirm(successor) {
        return Ok(StatusAttemptUnproven)
      }
      if commit is LostReplyReadFailed {
        return Err(StatusJournalFailure("Read return failed"))
      }
      Ok(StatusAttemptObserved(successor))
    },
  }
  let observer : ClientStatusObservationPort[
    Unit,
    ClientSavedSubmissionSnapshot,
    Unit,
    String,
  ] = {
    authorize: _ => {
      if self.authorized {
        Ok(())
      } else {
        Err(StatusAccessDenied)
      }
    },
    observe: (_, _, _) => {
      @async.sleep(1)
      during_observation()
      let at = "2026-10-21T00:00:02.000Z"
      let availability : @publication.ResultAvailability = if available {
        { name: "answer", state: Available, reason: ConfirmedPresent, }
      } else {
        { name: "answer", state: Unknown, reason: VerificationPending, }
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
      Ok({ value, manifest: Some(self.manifest), evidence: (), })
    },
    current: (_, _) => Ok(()),
    release: _ => {
      self.releases += 1
      Ok(())
    },
  }
  client_status_saved_run(
    (),
    journal,
    observer,
    { read: _ => Ok(1792540802000L), },
    (_, _) => true,
    read_only~,
    project_control=true,
  )
}

///|
fn status_contract_assert(
  wire : String,
  revision : Int64,
  available : Bool,
) -> Unit raise {
  guard @json.parse(wire) is Object(fields) &&
    fields.get("control") is Some(Object(control)) else {
    fail("status has no control observation")
  }
  assert_eq(fields.get("revision"), Some(Json(revision.to_int())))
  assert_eq(control.get("revision"), Some(Json(3)))
  assert_eq(fields.get("result_available"), Some(Json(available)))
  assert_eq(control.get("cancellation_requested"), Some(Json(false)))
}

///|
async test "status keeps revisions for a reread and writes one new availability observation" {
  let fixture = status_contract_fixture()
  let prior = fixture.original()
  let stable = fixture.status(false, CommitReturned, read_only=true).unwrap()
  assert_true(
    fixture.status(true, CommitReturned, read_only=true)
    is Err(StatusObservationChanged),
  )
  status_contract_assert(stable, 7L, false)
  assert_eq(fixture.writes, 0)
  assert_eq(fixture.original().submission.body, prior.submission.body)
  let changed = fixture.status(true, CommitReturned).unwrap()
  status_contract_assert(changed, 8L, true)
  let saved = fixture.original()
  assert_eq(saved.submission.revision, prior.submission.revision + 1L)
  status_contract_assert(
    saved.state_original.unwrap().resolve().unwrap().state_wire(),
    8L,
    true,
  )
  assert_eq(saved.run.unwrap().revision, 3L)
  assert_eq(saved.run.unwrap().body, prior.run.unwrap().body)
  assert_eq(fixture.status(true, CommitReturned).unwrap(), changed)
  assert_eq((fixture.writes, fixture.readbacks, fixture.releases), (1, 0, 4))
}

///|
async test "status refuses an unauthorized original before reading and an expired grant before publishing" {
  let fixture = status_contract_fixture()
  let prior = fixture.original().submission.body
  fixture.authorized = false
  assert_true(fixture.status(true, CommitReturned) is Err(StatusAccessDenied))
  assert_eq((fixture.reads, fixture.writes, fixture.releases), (0, 0, 0))
  fixture.authorized = true
  assert_true(
    fixture.status(true, CommitReturned, during_observation=() => {
      fixture.authorized = false
    })
    is Err(StatusAccessDenied),
  )
  assert_eq((fixture.reads, fixture.writes, fixture.releases), (1, 0, 1))
  assert_eq(fixture.original().submission.body, prior)
}

///|
async test "status resolves a lost COMMIT reply only after the original attempt and Read return are confirmed" {
  for commit in [LostReplyProven, LostReplyUnproven, LostReplyReadFailed] {
    let fixture = status_contract_fixture()
    let reply = fixture.status(true, commit)
    if commit is LostReplyProven {
      status_contract_assert(reply.unwrap(), 8L, true)
    } else {
      assert_true(reply is Err(StatusCommitUnknown(Some("COMMIT reply lost"))))
    }
    let saved = fixture.original().state_original.unwrap().resolve().unwrap()
    status_contract_assert(saved.state_wire(), 8L, true)
    assert_eq((fixture.writes, fixture.readbacks, fixture.releases), (1, 1, 1))
  }
}

///|
async test "status refuses a different or newer original before CAS" {
  for newer in [false, true] {
    let fixture = status_contract_fixture()
    let prior = fixture.original().submission.body
    let reply = fixture.status(true, CommitReturned, during_observation=() => {
      for index, entry in fixture.rows {
        let (table, row) = entry
        if table == "client_runs" {
          let revision = if newer { row.revision + 1L } else { row.revision }
          fixture.rows[index] = (
            table,
            { ..row, revision, body: b"changed run", },
          )
        }
      }
    })
    if newer {
      assert_true(reply is Err(StatusObservationChanged))
    } else {
      assert_true(reply is Err(StatusStateFailure(OriginalUnavailable)))
    }
    assert_eq((fixture.reads, fixture.writes, fixture.releases), (2, 0, 1))
    assert_eq(fixture.original().submission.body, prior)
  }
}

///|
async test "cancelling status after an issued write preserves the original COMMIT uncertainty" {
  let fixture = status_contract_fixture()
  let issued = @async.Cond()
  let return_reply = @async.Cond()
  @async.with_task_group(group => {
    let request = group.spawn(() => {
      fixture.status(true, LostReplyUnproven, before_commit_reply=() => {
        issued.signal()
        return_reply.wait()
      })
    })
    issued.wait()
    request.cancel()
    return_reply.signal()
    assert_true(
      request.wait() is Err(StatusCommitUnknown(Some("COMMIT reply lost"))),
    )
  })
  assert_eq((fixture.writes, fixture.readbacks, fixture.releases), (1, 1, 1))
  assert_eq(fixture.original().run.unwrap().revision, 3L)
}

///|
async test "status exhausts eight stale observations without issuing a write" {
  let reads = Ref(0)
  let observations = Ref(0)
  let releases = Ref(0)
  let journal : ClientStatusJournalPort[
    Unit,
    Unit,
    Unit,
    ClientStatusRequestStateWrite,
    Unit,
    String,
  ] = {
    read_original: _ => {
      reads.val += 1
      Ok({ original: (), stamp: None, })
    },
    compare_exchange: (_, _) => Err(StatusJournalFailure("unexpected write")),
    read_attempt: (_, _) => {
      Err(StatusJournalFailure("unexpected attempt lookup"))
    },
  }
  let observer : ClientStatusObservationPort[Unit, Unit, Unit, String] = {
    authorize: _ => Ok(()),
    observe: (_, _, _) => {
      @async.sleep(1)
      observations.val += 1
      if observations.val % 2 == 0 {
        Err(StatusObservationChanged)
      } else {
        Ok({ value: "", manifest: None, evidence: (), })
      }
    },
    current: (_, _) => Err(StatusObservationChanged),
    release: _ => {
      releases.val += 1
      Ok(())
    },
  }
  let storage : ClientStatusStorage[
    Unit,
    Unit,
    Unit,
    ClientStatusRequestStateWrite,
    String,
  ] = {
    prepare: (_, _, _) => {
      Err(StatusJournalFailure("unexpected storage preparation"))
    },
    confirm: (_, _, _) => {
      Err(StatusJournalFailure("unexpected write confirmation"))
    },
  }
  let result = run_client_status_operation(
    (),
    journal,
    observer,
    { read: _ => Ok(0L), },
    storage,
    false,
    7,
  )
  assert_eq((observations.val, reads.val, releases.val), (8, 12, 4))
  assert_true(result is Err(StatusObservationUnstable))
}
