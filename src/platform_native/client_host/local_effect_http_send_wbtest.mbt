///|
fn native_http_effect_test_request() -> @connector_io.Request {
  {
    operation: "github:issues:comment:create",
    verb: Post,
    path: "/graphql",
    headers: [],
    response_headers: [],
    body: b"original comment request",
    max_request_bytes: 4096,
    max_response_bytes: 4096,
  }
}

///|
async test "Native HTTP Effect keeps the unknown original row after a lost physical response" {
  let name = "client-native-http-effect-lost-response"
  let database = epoch_test_database(name)
  let (journal, original, _) = resume_test_approved(database)
  let claim = effect_row_test_claim(journal, original)
  let (locator, key, basis) = effect_row_test_binding(original)
  let request = native_http_effect_test_request()
  let physical_count = Ref(0)
  let acquire = (journal : NativeClientRunJournal, claim, at) => {
    journal
    .record_effect_row_dispatch(claim, locator, key, basis, () => true, () => at)
    .map_err(issue => HostAttestationJournal(issue))
  }
  let observed_request : Ref[@connector_io.Request?] = Ref(None)
  let send : async (NativeClientEffectDispatchClaim, @connector_io.Request) -> Result[
    @connector_io.Receipt,
    @effect.EffectSendFailure[String],
  ] noraise = (_claim, actual) => {
    observed_request.val = Some(actual)
    physical_count.val += 1
    Err(@effect.PossiblySent("original lost-reply cause"))
  }
  let recorder = (journal : NativeClientRunJournal, ticket, response, bytes) => {
    journal
    .record_effect_row_response(ticket, response, bytes)
    .map_err(issue => HostAttestationJournal(issue))
  }
  let unknown = (journal : NativeClientRunJournal, ticket) => {
    journal
    .record_effect_row_unknown(ticket)
    .map(_ => ())
    .map_err(issue => HostAttestationJournal(issue))
  }
  let first = send_local_http_effect_once(
    () => acquire(journal, claim, 1001L),
    request,
    send,
    (ticket, response, bytes) => recorder(journal, ticket, response, bytes),
    ticket => unknown(journal, ticket),
    record_unsent=(_, _) => abort("no proof of non-delivery"),
    interruption_cause="cancelled after claim",
  )
  assert_eq(observed_request.val.unwrap().path, "/graphql")
  assert_eq(observed_request.val.unwrap().body, b"original comment request")
  assert_true(
    first is Ok(@effect.Acquired(TransportUnknown("original lost-reply cause"))),
  )
  let repeated = send_local_http_effect_once(
    () => acquire(journal, claim, 1001L),
    request,
    send,
    (ticket, response, bytes) => recorder(journal, ticket, response, bytes),
    ticket => unknown(journal, ticket),
    record_unsent=(_, _) => abort("no proof of non-delivery"),
    interruption_cause="cancelled after claim",
  )
  assert_true(repeated is Ok(@effect.Retained(OriginalRowRetained(_))))
  assert_eq(physical_count.val, 1)
  database.close_checked().unwrap()
  let reopened = epoch_test_database(name)
  let journal = open_native_client_run_journal(reopened, 8).unwrap()
  let recovery_claim = effect_row_test_claim(
    journal,
    original,
    claimant="host-second",
    at=1100L,
  )
  assert_eq(recovery_claim.claim.generation, claim.claim.generation + 1L)
  let entry = journal
    .lookup_effect_row(original, locator, () => true)
    .unwrap()
    .unwrap()
  assert_eq(@effect.effect_ledger_entry_state_code(entry), 5)
  assert_eq(entry.attempt_sequence, 1L)
  guard send_local_http_effect_once(
      () => acquire(journal, recovery_claim, 1101L),
      request,
      send,
      (ticket, response, bytes) => recorder(journal, ticket, response, bytes),
      ticket => unknown(journal, ticket),
      record_unsent=(_, _) => abort("no proof of non-delivery"),
      interruption_cause="cancelled after claim",
    )
    is Ok(@effect.Retained(OriginalRowRetained(retained))) else {
    fail("reopened Journal did not retain the original unknown dispatch")
  }
  assert_eq(
    @effect.effect_ledger_entry_cid(retained),
    @effect.effect_ledger_entry_cid(entry),
  )
  let observation = journal
    .restore_effect_row_observation(original, locator, () => true)
    .unwrap()
    .unwrap()
  assert_true(
    journal.effect_row_response(observation, () => true, 4096) is Ok(None),
  )
  assert_eq(physical_count.val, 1)
  reopened.close_checked().unwrap()
}

///|
async test "Native HTTP Effect retains one dispatch if recording transport uncertainty fails" {
  for reply_lost in [false, true] {
    let name = "client-native-http-effect-unknown-commit-" +
      reply_lost.to_string()
    let database = epoch_test_database(name)
    let (journal, original, _) = resume_test_approved(database)
    let (locator, key, basis) = effect_row_test_binding(original)
    let request = native_http_effect_test_request()
    let claim = effect_row_test_claim(journal, original)
    let dispatch_cid = Ref("")
    let sends = Ref(0)
    let acquire = (journal : NativeClientRunJournal, claim, at) => {
      journal
      .record_effect_row_dispatch(claim, locator, key, basis, () => true, () =>
        at)
      .map_err(issue => HostAttestationJournal(issue))
    }
    let first = send_local_http_effect_once(
      () => acquire(journal, claim, 1001L),
      request,
      (ticket, _) => {
        sends.val += 1
        dispatch_cid.val = ticket.dispatching.cid
        Err(@effect.PossiblySent("original response lost"))
      },
      (_, _, _) => abort("the exchange returned no response"),
      ticket => {
        if reply_lost {
          client_test_fail_commit_reply(database, 1)
        } else {
          client_test_fail_commit(database, 1)
        }
        journal
        .record_effect_row_unknown(ticket)
        .map(_ => ())
        .map_err(issue => HostAttestationJournal(issue))
      },
      record_unsent=(_, _) => abort("no proof of non-delivery"),
      interruption_cause="cancelled after claim",
    )
    guard first
      is Err(
        UnknownNotRecorded(
          "original response lost",
          HostAttestationJournal(JournalStepFailed(step, None)),
        ),
      ) else {
      fail("the original transport and commit failures were not returned")
    }
    assert_true(journal_test_original_commit_failure(step, reply_lost))
    assert_eq(sends.val, 1)
    if !reply_lost {
      database.rollback().unwrap()
    }
    database.close_checked().unwrap()

    let reopened = epoch_test_database(name)
    let journal = open_native_client_run_journal(reopened, 8).unwrap()
    let recovery = effect_row_test_claim(
      journal,
      original,
      claimant="host-second",
      at=1100L,
    )
    guard send_local_http_effect_once(
        () => acquire(journal, recovery, 1101L),
        request,
        (_, _) => abort("the original dispatch cannot be sent twice"),
        (_, _, _) => abort("recovery cannot record a new exchange"),
        _ => abort("recovery cannot record a new exchange"),
        record_unsent=(_, _) => abort("no proof of non-delivery"),
        interruption_cause="cancelled after claim",
      )
      is Ok(@effect.Retained(OriginalRowRetained(retained))) else {
      fail("recovery did not retain the original row")
    }
    assert_eq(retained.attempt_sequence, 1L)
    if reply_lost {
      assert_eq(@effect.effect_ledger_entry_state_code(retained), 5)
      assert_eq(retained.prior_entry_cid, Some(dispatch_cid.val))
    } else {
      assert_eq(@effect.effect_ledger_entry_state_code(retained), 1)
      assert_eq(retained.cid, dispatch_cid.val)
    }
    reopened.close_checked().unwrap()
  }
}

///|
async test "Native HTTP Effect records Unknown when the in-flight coroutine is cancelled" {
  let name = "client-native-http-effect-in-flight-cancellation"
  let database = epoch_test_database(name)
  let (journal, original, _) = resume_test_approved(database)
  let claim = effect_row_test_claim(journal, original)
  let (locator, key, basis) = effect_row_test_binding(original)
  let request = native_http_effect_test_request()
  let entered = @async.Semaphore(1, initial_value=0)
  let reply = @async.Semaphore(1, initial_value=0)
  let sends = Ref(0)
  let recorded = Ref(false)
  @async.with_task_group(group => {
    let in_flight = group.spawn(() => {
      let result = send_local_http_effect_once(
        () => {
          journal
          .record_effect_row_dispatch(claim, locator, key, basis, () => true, () => {
            1001L
          })
          .map_err(issue => HostAttestationJournal(issue))
        },
        request,
        (_ticket, _request) => {
          sends.val += 1
          entered.release()
          reply.acquire()
          Err(@effect.PossiblySent("ordinary transport failure"))
        },
        (_, _, _) => abort("a cancelled exchange returned a response"),
        ticket => {
          journal
          .record_effect_row_unknown(ticket)
          .map(_ => ())
          .map_err(issue => HostAttestationJournal(issue))
        },
        record_unsent=(_, _) => abort("no proof of non-delivery"),
        interruption_cause="cancelled after claim",
      )
      recorded.val = result
        is Ok(@effect.Acquired(TransportUnknown("cancelled after claim")))
    })
    entered.acquire()
    in_flight.cancel()
  })
  assert_true(recorded.val)
  assert_eq(sends.val, 1)
  database.close_checked().unwrap()
  let reopened = epoch_test_database(name)
  let journal = open_native_client_run_journal(reopened, 8).unwrap()
  let entry = journal
    .lookup_effect_row(original, locator, () => true)
    .unwrap()
    .unwrap()
  assert_eq(@effect.effect_ledger_entry_state_code(entry), 5)
  assert_eq(entry.attempt_sequence, 1L)
  let recovery_claim = effect_row_test_claim(
    journal,
    original,
    claimant="host-second",
    at=1100L,
  )
  assert_true(
    journal.record_effect_row_dispatch(
      recovery_claim,
      locator,
      key,
      basis,
      () => true,
      () => 1101L,
    )
    is Ok(OriginalRowRetained(_)),
  )
  reopened.close_checked().unwrap()
}

///|
async test "Native HTTP Effect retains the original claim when the unsent record is refused" {
  let name = "client-native-http-effect-unsent-record-refused"
  let database = epoch_test_database(name)
  let (journal, original, _) = resume_test_approved(database)
  let (locator, key, basis) = effect_row_test_binding(original)
  let claim = effect_row_test_claim(journal, original)
  let dispatch_cid = Ref("")
  let observed = []
  let refused = send_local_http_effect_once(
    () => {
      journal
      .record_effect_row_dispatch(claim, locator, key, basis, () => true, () => {
        1001L
      })
      .map_err(issue => HostAttestationJournal(issue))
    },
    native_http_effect_test_request(),
    (ticket, _) => {
      dispatch_cid.val = ticket.dispatching.cid
      Err(@effect.DefinitelyNotSent("credential file unavailable"))
    },
    (_, _, _) => abort("a proven unsent request has no response"),
    _ => abort("a proven unsent request is not an uncertain exchange"),
    record_unsent=(ticket, cause) => {
      observed.push((ticket.dispatching.cid, cause))
      Err(HostAttestationJournal(CustodyLost))
    },
    interruption_cause="cancelled after claim",
  )
  assert_true(
    refused
    is Err(
      UnsentNotRecorded(
        "credential file unavailable",
        HostAttestationJournal(CustodyLost),
      ),
    ),
  )
  assert_eq(observed, [(dispatch_cid.val, "credential file unavailable")])
  database.close_checked().unwrap()

  let reopened = epoch_test_database(name)
  let journal = open_native_client_run_journal(reopened, 8).unwrap()
  let recovery = effect_row_test_claim(
    journal,
    original,
    claimant="host-second",
    at=1100L,
  )
  guard send_local_http_effect_once(
      () => {
        journal
        .record_effect_row_dispatch(recovery, locator, key, basis, () => true, () => {
          1101L
        })
        .map_err(issue => HostAttestationJournal(issue))
      },
      native_http_effect_test_request(),
      (_, _) => abort("recovery cannot send the original dispatch again"),
      (_, _, _) => abort("recovery cannot record a new response"),
      _ => abort("recovery cannot record a new transport failure"),
      record_unsent=(_, _) => {
        abort("recovery cannot invent proof of non-delivery")
      },
      interruption_cause="cancelled after claim",
    )
    is Ok(@effect.Retained(OriginalRowRetained(retained))) else {
    fail("recovery did not retain the original dispatch")
  }
  assert_eq(retained.cid, dispatch_cid.val)
  assert_eq(retained.attempt_sequence, 1L)
  assert_eq(@effect.effect_ledger_entry_state_code(retained), 1)
  reopened.close_checked().unwrap()
}
