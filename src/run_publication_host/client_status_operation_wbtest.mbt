///|
priv enum StatusContractCommit {
  CommitReturned
  LostReplyProven
  LostReplyUnproven
  LostReplyReadFailed
  ConflictAfterIssue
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
  selected_original~ : (ClientSavedSubmissionSnapshot) -> ClientSavedSubmissionSnapshot = original =>
    original,
  read_only~ : Bool = false,
  retain_unpublished~ : Bool = false,
  observe_owner~ : ((@publication.RunOwnerObservation) -> Unit)? = None,
  at~ : String = "2026-10-21T00:00:02.000Z",
) -> Result[String, ClientStatusIssue[String]] {
  let read = () => {
    original: {
      snapshot: selected_original(self.original()),
      stopped: None,
      matched_owner: false,
    },
    stamp: None,
  }
  let journal : ClientOperationJournal[
    ClientStatusReadPurpose[Unit],
    ClientSavedStatusOriginal,
    Unit,
    Unit,
    Int32,
    String,
    ClientStatusIssue[String],
  ] = {
    read_original: _ => {
      self.reads += 1
      Ok(read())
    },
    compare_exchange: (plan, _) => {
      self.writes += 1
      if commit is ConflictAfterIssue {
        return Conflict(StatusObservationChanged)
      }
      for guard_row in plan.guards {
        guard inventory_read(
            self.rows,
            guard_row.namespace_name,
            guard_row.row.key,
          )
          is Ok(Some(current)) &&
          current.revision == guard_row.row.revision &&
          current.body == guard_row.row.body else {
          return Conflict(StatusObservationChanged)
        }
      }
      guard plan.mutations is [mutation] &&
        mutation.target.namespace_name == "client_submitted_intents" else {
        return DefinitelyNotCommitted(
          StatusJournalFailure("unexpected mutation"),
        )
      }
      for index, entry in self.rows {
        let (table, row) = entry
        if table == mutation.target.namespace_name &&
          row.key == mutation.target.key {
          guard mutation.expected_revision == Some(row.revision) else {
            return Conflict(StatusObservationChanged)
          }
          self.rows[index] = (
            table,
            { ..row, revision: row.revision + 1L, body: mutation.body, },
          )
        }
      }
      before_commit_reply()
      match commit {
        CommitReturned => Committed(None)
        _ => OutcomeUnknown(Some(1), Some("COMMIT reply lost"))
      }
    },
    read_attempt: (attempt, _, confirm) => {
      self.readbacks += 1
      if attempt != 1 || commit is LostReplyUnproven {
        return Ok(false)
      }
      let successor = read()
      if !confirm(successor) {
        return Ok(false)
      }
      if commit is LostReplyReadFailed {
        return Err(StatusJournalFailure("Read return failed"))
      }
      Ok(true)
    },
  }
  let observer : ClientStatusObservationPort[
    ClientSavedSubmissionSnapshot,
    Unit,
    String,
  ] = {
    authorize: () => {
      if self.authorized {
        Ok(())
      } else {
        Err(StatusAccessDenied)
      }
    },
    observe: (original, _) => {
      @async.sleep(1)
      during_observation()
      if retain_unpublished {
        let retained = original.state_original.unwrap().resolve().unwrap()
        return Ok({
          value: retained.state_wire(),
          manifest: None,
          basis: RestoredStatus,
          evidence: (),
        })
      }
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
      Ok({
        value,
        manifest: Some(self.manifest),
        basis: RunControl,
        evidence: (),
      })
    },
    current: _ => Ok(()),
    release: _ => {
      self.releases += 1
      Ok(())
    },
  }
  client_status_saved_run(
    journal,
    observer,
    { read: _ => Ok(1792540802000L), },
    (_, _) => true,
    (_, _) => false,
    access=if read_only { ReadSavedStatus } else { RefreshSavedStatus },
    observe_owner~,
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
  let retained = status_contract_fixture()
  let original = retained.original().submission.body
  let response = retained
    .status(false, CommitReturned, retain_unpublished=true)
    .unwrap()
  status_contract_assert(response, 7L, false)
  assert_eq(retained.original().submission.body, original)
  assert_eq((retained.reads, retained.writes, retained.releases), (2, 0, 1))

  let fixture = status_contract_fixture()
  let prior = fixture.original()
  let prior_wire = prior.state_original.unwrap().resolve().unwrap().state_wire()
  let full = client_saved_run_state_update_construction_capacity().unwrap()
  let measured = client_saved_status_update_construction_capacity(
    prior, prior_wire,
  ).unwrap()
  assert_eq(measured.0, full.0)
  assert_true(measured.1 < full.1)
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
  assert_eq(
    fixture.status(true, CommitReturned, at="2026-10-21T00:00:03.000Z").unwrap(),
    changed,
  )
  assert_eq(fixture.original().submission.body, saved.submission.body)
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
    let facts : Array[(@publication.RunOwnerObservation, Int32)] = []
    let reply = fixture.status(
      true,
      commit,
      observe_owner=Some(fact => facts.push((fact, fixture.releases))),
    )
    if commit is LostReplyProven {
      status_contract_assert(reply.unwrap(), 8L, true)
      assert_eq(facts.length(), 1)
      let (fact, released) = facts[0]
      assert_eq(released, 1)
      assert_eq(fact.key(), Some("succeeded;3;?;?"))
      assert_false(fact.physical_stop_confirmed)
    } else {
      assert_true(reply is Err(StatusCommitUnknown(Some("COMMIT reply lost"))))
      assert_true(facts.is_empty())
    }
    let saved = fixture.original().state_original.unwrap().resolve().unwrap()
    status_contract_assert(saved.state_wire(), 8L, true)
    assert_eq((fixture.writes, fixture.readbacks, fixture.releases), (1, 1, 1))
    if commit is LostReplyUnproven {
      assert_eq(fixture.reads, 2)
    }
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
      assert_eq((fixture.reads, fixture.writes, fixture.releases), (4, 0, 2))
    } else {
      assert_true(reply is Err(StatusStateFailure(OriginalUnavailable)))
      assert_eq((fixture.reads, fixture.writes, fixture.releases), (2, 0, 1))
    }
    assert_eq(fixture.original().submission.body, prior)
  }
}

///|
async test "status releases the first observation before reading one advanced original" {
  let fixture = status_contract_fixture()
  let after_release = Ref(None)
  let result = fixture.status(true, CommitReturned, during_observation=() => {
    if fixture.releases == 0 {
      for index, (table, row) in fixture.rows {
        if table == "client_runs" {
          fixture.rows[index] = (table, { ..row, revision: row.revision + 1L, })
        }
      }
    } else {
      after_release.val = Some((fixture.releases, fixture.reads))
    }
  })
  assert_eq(after_release.val, Some((1, 3)))
  assert_true(result is Ok(_))
  assert_eq((fixture.reads, fixture.writes, fixture.releases), (5, 1, 2))
}

///|
async test "status does not read again for a different owner or an issued write" {
  let foreign = status_contract_fixture()
  let refused = foreign.status(true, CommitReturned, retain_unpublished=true, selected_original=original => {
    if foreign.reads == 2 &&
      original.inspection is Some(inspection) &&
      original.run is Some(run) {
      {
        ..original,
        run: Some({ ..run, revision: run.revision + 1L, }),
        inspection: Some({
          ..inspection,
          request: {
            ..inspection.request,
            caller_request_id: "foreign request",
          },
        }),
      }
    } else {
      original
    }
  })
  assert_true(refused is Err(StatusObservationChanged))
  assert_eq((foreign.reads, foreign.writes, foreign.releases), (2, 0, 1))
  let issued = status_contract_fixture()
  assert_true(
    issued.status(true, ConflictAfterIssue) is Err(StatusObservationChanged),
  )
  assert_eq((issued.reads, issued.writes, issued.releases), (2, 1, 1))
}

///|
async test "cancelling status after an issued write preserves its acknowledged or uncertain result" {
  for commit in [CommitReturned, LostReplyProven, LostReplyUnproven] {
    let fixture = status_contract_fixture()
    let issued = @async.Cond()
    let return_reply = @async.Cond()
    @async.with_task_group(group => {
      let request = group.spawn(() => {
        fixture.status(true, commit, before_commit_reply=() => {
          issued.signal()
          return_reply.wait()
        })
      })
      issued.wait()
      request.cancel()
      return_reply.signal()
      let result = request.wait()
      if commit is LostReplyUnproven {
        assert_true(
          result is Err(StatusCommitUnknown(Some("COMMIT reply lost"))),
        )
      } else {
        status_contract_assert(result.unwrap(), 8L, true)
      }
    })
    assert_eq((fixture.writes, fixture.releases), (1, 1))
    assert_eq(fixture.readbacks, if commit is CommitReturned { 0 } else { 1 })
    assert_eq(fixture.original().run.unwrap().revision, 3L)
  }
}

///|
test "a funded status update returns the same large accepted intent from the saved successor" {
  let fixture = status_contract_fixture()
  let prior = fixture.original()
  let input = "{\"input\":{\"format\":\"sql\",\"text\":\"SELECT 1 " +
    " ".repeat(300000) +
    "\"},\"kind\":\"aql\",\"parameters\":null}"
  let intent = prepare_client_submitted_intent(input, 400000, 64, 8).unwrap()
  let record = { ..prior.record, intent, }
  let body = client_submitted_intent_journal_row_body(
    record.reference.wire,
    intent,
    run_admission=record.run_admission,
    run_state_original=record.run_state_original,
    run_state_observation=record.run_state_observation,
    before_construction=Some((_, _, _) => Ok(())),
  ).unwrap()
  let large = { ..prior, record, submission: { ..prior.submission, body, }, }
  let at = "2026-10-21T00:00:02.000Z"
  let state = @publication.issue_succeeded_run_state(
    "saved-manifest-fixture",
    at,
    ["answer"],
    [{ name: "answer", state: Available, reason: ConfirmedPresent, }],
    [at],
    65536,
    8192,
    64,
  ).unwrap()
  let mut calls = 0
  let refuse_growth = (_, _) => {
    calls += 1
    calls == 1
  }
  assert_true(
    prepare_client_run_state_storage_update(
      large,
      large,
      fixture.definition,
      Some(fixture.manifest),
      state,
      refuse_growth,
      project_control=true,
    )
    is Err(Encoding(CapacityExceeded)),
  )
  assert_eq(calls, 2)
  let storage = prepare_client_run_state_storage_update(
      large,
      large,
      fixture.definition,
      Some(fixture.manifest),
      state,
      (_, _) => true,
      project_control=true,
    )
    .unwrap()
    .unwrap()
  let (key, before, after, bytes) = client_saved_run_state_update_row(
    storage.update,
  )
  assert_eq(key, prior.submission.key)
  assert_eq(after, before + 1L)
  assert_true(bytes.length() > CLIENT_SUBMITTED_JOURNAL_BODY_BYTES)
  let saved = read_client_saved_submission(
      record.reference,
      (table, selected) => {
        if table == "client_submitted_intents" && selected == key {
          return Ok(Some({ key, revision: after, body: bytes, }))
        }
        inventory_read(fixture.rows, table, selected)
      },
      _ => Ok({ ..saved_snapshot_run(), definition: fixture.definition, }),
      "fixture custody",
      before_construction=Some(_ => Ok(())),
    )
    .unwrap()
    .unwrap()
  assert_eq(saved.record.intent, intent)
  let saved_run = saved.run.unwrap()
  let prior_run = prior.run.unwrap()
  assert_eq(saved_run.key, prior_run.key)
  assert_eq(saved_run.revision, prior_run.revision)
  assert_eq(saved_run.body, prior_run.body)
  status_contract_assert(
    saved.state_original.unwrap().resolve().unwrap().state_wire(),
    8L,
    true,
  )
}
