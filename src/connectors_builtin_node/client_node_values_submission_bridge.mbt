///|
pub type ClientNodeValuesSubmissionReply = Result[
  @publication_host.ClientLocalNodeValuesSubmission?,
  String,
]

///|
/// The installed read policy and the same request's workspace admission.
struct ClientNodeValuesRetainedRead {
  policy : @publication_host.ClientLocalNodeValuesInstalledPolicy
  fund_nested : (Int32, Int32, Int32) -> Bool
  fund_tasks : (Int64) -> Bool
}

///|
#export_name("clientBindNodeValuesRetainedRead")
pub fn client_bind_node_values_retained_read(
  policy : @publication_host.ClientLocalNodeValuesInstalledPolicy,
  fund_nested : (Int32, Int32, Int32) -> Bool,
  fund_tasks : (Int64) -> Bool,
) -> ClientNodeValuesRetainedRead {
  { policy, fund_nested, fund_tasks, }
}

///|
pub type ClientNodeValuesSubmissionAuthority[A] = (
  (
    @publication_host.ClientSubmissionEpochCustody,
    Double,
    Double,
    Bytes,
    (String, Bytes) -> Bool,
  ) -> Result[A, String],
) -> Result[A, String]

///|
priv struct ClientNodeValuesSubmissionOriginal {
  reference : @publication_host.ClientSubmissionReferenceRecord
  clock : @publication_host.ClientNodeSubmissionEpochClock
  authority : @publication_host.ClientJournalPhysicalRow
  authenticate : (String, Bytes) -> Bool
}

///|
struct ClientNodeValuesLookupFloor {
  authority : @publication_host.ClientJournalPhysicalRow
  next : Bytes
}

///|
fn[A] with_node_values_submission_original(
  authority_scope_cid : String,
  reference_wire : String,
  now_low : Double,
  now_high : Double,
  with_authority : ClientNodeValuesSubmissionAuthority[A],
  current : () -> Bool,
  select : (ClientNodeValuesSubmissionOriginal) -> Result[A, String],
) -> Result[A, String] {
  if !current() {
    return Err("ClientSubmissionEpochUnauthorized")
  }
  guard @publication_host.admit_client_submission_reference_record(
      reference_wire,
    )
    is Ok(reference) else {
    return Err("ClientSubmissionEpochUnverifiable")
  }
  guard client_node_submission_nonnegative_word64(now_low, now_high)
    is Some(now) else {
    return Err("ClientSubmissionEpochClockInvalid")
  }
  let epoch = @publication_host.client_submission_reference_record_epoch(
    reference,
  )
  with_authority((custody, revision_low, revision_high, body, authenticate) => {
    guard client_node_submission_nonnegative_word64(revision_low, revision_high)
      is Some(revision) else {
      return Err("ClientSubmittedIntentCustodyLost")
    }
    let (target, _, _) = @publication_host.client_node_submission_preparing_points()
    let authority : @publication_host.ClientJournalPhysicalRow = {
      key: target.key,
      revision,
      body,
    }
    match
      client_authenticate_node_submission_epoch(
        epoch, authority_scope_cid, authenticate,
      ) {
      Ok(_) => ()
      Err(issue) => return Err(issue)
    }
    let clock = match
      @publication_host.select_client_node_submission_epoch_clock(
        custody,
        epoch,
        now,
        None,
      ) {
      Ok(selected) => selected
      Err(@publication_host.ChangedEpoch) =>
        return Err("ClientSubmissionEpochUnverifiable")
      Err(@publication_host.InvalidClock) =>
        return Err("ClientSubmissionEpochClockInvalid")
    }
    let result = select({ reference, clock, authority, authenticate, })
    if !current() {
      return Err("ClientSubmissionEpochUnauthorized")
    }
    result
  })
}

///|
fn observe_node_values_submission(
  original : ClientNodeValuesSubmissionOriginal,
  namespace_id : String,
  read : ClientNodeSubmissionPhysicalRead,
  fund_submission : ClientNodeJournalDecodeFunding,
  fund_run : ClientNodeJournalDecodeFunding,
  current : () -> Bool,
  retained : ClientNodeValuesRetainedRead,
  lookup_only~ : Bool = false,
) -> ClientNodeValuesSubmissionReply {
  let custody_lost = "ClientSubmittedIntentCustodyLost"
  @publication_host.read_client_local_node_values_submission(
    namespace_id,
    original.reference,
    original.clock,
    original.authority,
    (namespace_name, key, extent) => {
      client_node_submission_read_point(read, namespace_name, key, extent).map_err(_ =>
          custody_lost,
      )
    },
    stage => {
      client_fund_node_submitted_journal_decode(
        stage,
        fund_submission,
        current=Some(current),
      )
    },
    stage => client_fund_node_run_journal_decode(stage, fund_run),
    custody_lost,
    lookup_only~,
    retained=Some(
      (
        retained.policy,
        (bytes, nodes, depth) => {
          if (retained.fund_nested)(bytes, nodes, depth) {
            Ok(())
          } else {
            Err(custody_lost)
          }
        },
        bytes => {
          if (retained.fund_tasks)(bytes) {
            Ok(())
          } else {
            Err(custody_lost)
          }
        },
      ),
    ),
  )
}

///|
/// Read-only observation for Ready and reconciliation.
#export_name("clientReadNodeValuesSubmission")
pub fn client_read_node_values_submission(
  namespace_id : String,
  authority_scope_cid : String,
  reference_wire : String,
  now_low : Double,
  now_high : Double,
  with_authority : ClientNodeValuesSubmissionAuthority[
    @publication_host.ClientLocalNodeValuesSubmission?,
  ],
  read : ClientNodeSubmissionPhysicalRead,
  fund_submission : ClientNodeJournalDecodeFunding,
  fund_run : ClientNodeJournalDecodeFunding,
  current : () -> Bool,
  retained : ClientNodeValuesRetainedRead,
) -> ClientNodeValuesSubmissionReply {
  with_node_values_submission_original(
    authority_scope_cid,
    reference_wire,
    now_low,
    now_high,
    with_authority,
    current,
    original => {
      observe_node_values_submission(
        original, namespace_id, read, fund_submission, fund_run, current, retained,
      )
    },
  )
}

///|
#export_name("clientReadNodeRetainedSubmissionReplay")
pub fn client_read_node_retained_submission_replay(
  namespace_id : String,
  authority_scope_cid : String,
  reference_wire : String,
  now_low : Double,
  now_high : Double,
  with_authority : ClientNodeValuesSubmissionAuthority[
    @publication_host.ClientLocalNodeValuesSubmission?,
  ],
  read : ClientNodeSubmissionPhysicalRead,
  fund_submission : ClientNodeJournalDecodeFunding,
  fund_run : ClientNodeJournalDecodeFunding,
  current : () -> Bool,
  retained : ClientNodeValuesRetainedRead,
) -> Result[(String, String, (String, String)?)?, String] {
  match
    client_read_node_values_submission(
      namespace_id, authority_scope_cid, reference_wire, now_low, now_high, with_authority,
      read, fund_submission, fund_run, current, retained,
    ) {
    Ok(Some(original)) =>
      match
        @publication_host.client_local_node_values_replay_admission(
          original, namespace_id, authority_scope_cid,
        ) {
        Ok(Some((intent_cid, wire))) =>
          Ok(
            Some(
              (
                intent_cid,
                wire,
                @publication_host.client_local_node_values_submission_restart(
                  original,
                ),
              ),
            ),
          )
        Ok(None) | Err(_) => Ok(None)
      }
    Ok(None) | Err("ClientSubmittedIntentCustodyLost") => Ok(None)
    Err("ClientSubmissionEpochUnverifiable")
    | Err("ClientSubmissionEpochScopeMismatch")
    | Err("ClientSubmissionEpochUnauthorized") => Err("ClientConnectionDenied")
    Err(issue) => Err(issue)
  }
}

///|
/// A retained reference cannot create a new attempt. When its admission is
/// present, the existing wire correlation determines replay or conflict.
#export_name("clientNodeRetainedSubmissionAttemptAction")
pub fn client_node_retained_submission_attempt_action(
  observed : Bool,
  matches : () -> Bool,
) -> String {
  if !observed {
    "denied"
  } else if matches() {
    "already_satisfied"
  } else {
    "conflict"
  }
}

///|
pub type ClientNodeValuesLookup = (
  @publication_host.ClientLocalNodeValuesSubmission?,
  ClientNodeValuesLookupFloor?,
)

///|
pub type ClientNodeValuesSubmitPreflight = (
  String,
  String,
  @publication_host.ClientLocalNodeValuesSubmission?,
  ClientNodeValuesLookupFloor?,
)

///|
/// Select the exact authenticated request and current intent before preparation.
/// Only the epoch floor may be staged by this operation.
#export_name("clientPreflightNodeValuesSubmission")
pub fn client_preflight_node_values_submission(
  namespace_id : String,
  authority_scope_cid : String,
  reference_wire : String,
  now_low : Double,
  now_high : Double,
  with_authority : ClientNodeValuesSubmissionAuthority[
    ClientNodeValuesSubmitPreflight,
  ],
  read : ClientNodeSubmissionPhysicalRead,
  fund_submission : ClientNodeJournalDecodeFunding,
  fund_run : ClientNodeJournalDecodeFunding,
  intent : @publication_host.ClientSubmittedIntent,
  current : () -> Bool,
  retained : ClientNodeValuesRetainedRead,
  restart_input : (String, String, String)?,
) -> Result[ClientNodeValuesSubmitPreflight, String] {
  guard retained.policy.referenced_scope(authority_scope_cid)
    is @publication_host.CurrentScope else {
    return Err("ClientSubmissionEpochScopeMismatch")
  }
  with_node_values_submission_original(
    authority_scope_cid,
    reference_wire,
    now_low,
    now_high,
    with_authority,
    current,
    original => {
      let request_id = @publication_host.client_submission_reference_record_request_id(
        original.reference,
      )
      let retained = match
        observe_node_values_submission(
          original, namespace_id, read, fund_submission, fund_run, current, retained,
        ) {
        Ok(value) => value
        Err(issue) => return Err(issue)
      }
      let restart = match
        select_client_node_submitted_restart(
          restart_input,
          original.reference,
          intent,
          authority_scope_cid,
          original.authenticate,
        ) {
        Ok(value) => value
        Err(issue) => return Err(issue)
      }
      let decision = match retained {
        Some(value) => {
          let (snapshot, _) = @publication_host.client_local_node_values_submission_originals(
            value,
          )
          let stored = @publication_host.client_saved_submission_record(
            snapshot,
          )
          if !@publication_host.client_local_node_values_submission_restart_matches(
              value, restart,
            ) ||
            @publication_host.client_submitted_intent_cid(stored.intent) !=
            @publication_host.client_submitted_intent_cid(intent) {
            return Ok((request_id, "conflict", None, None))
          }
          "retained"
        }
        None => {
          let (observed_at, _, validity) = @publication_host.client_node_submission_epoch_clock_values(
            original.clock,
          )
          match validity {
            Admissible => {
              if restart is Some(candidate) {
                match
                  @publication_host.validate_client_submitted_journal_restart(
                    candidate,
                    observed_at,
                    (namespace_name, key, bound) => {
                      client_node_submission_read_point(
                        read, namespace_name, key, bound,
                      ).map_err(_ => "ClientSubmittedIntentCustodyLost")
                    },
                    "ClientSubmittedIntentCustodyLost",
                  ) {
                  Ok(true) => ()
                  Ok(false) =>
                    return Err("ClientSubmissionRestartOriginalResolvable")
                  Err(issue) => return Err(issue)
                }
              }
              "unused"
            }
            Expired => "expired"
            NotYetValid => "not_yet_valid"
          }
        }
      }
      match
        @publication_host.prepare_client_node_submission_epoch_floor(
          original.clock,
          original.authority,
        ) {
        Ok(next) =>
          Ok(
            (
              request_id,
              decision,
              retained,
              next.map(body => { authority: original.authority, next: body, }),
            ),
          )
        Err(_) => Err("ClientSubmittedIntentCustodyLost")
      }
    },
  )
}

///|
/// Ordinary lookup confirms the epoch floor before reading a Submission.
#export_name("clientReadNodeValuesLookup")
pub fn client_read_node_values_lookup(
  namespace_id : String,
  authority_scope_cid : String,
  reference_wire : String,
  now_low : Double,
  now_high : Double,
  with_authority : ClientNodeValuesSubmissionAuthority[ClientNodeValuesLookup],
  read : ClientNodeSubmissionPhysicalRead,
  fund_submission : ClientNodeJournalDecodeFunding,
  fund_run : ClientNodeJournalDecodeFunding,
  current : () -> Bool,
  retained : ClientNodeValuesRetainedRead,
) -> Result[ClientNodeValuesLookup, String] {
  with_node_values_submission_original(
    authority_scope_cid,
    reference_wire,
    now_low,
    now_high,
    with_authority,
    current,
    original => {
      match
        @publication_host.prepare_client_node_submission_epoch_floor(
          original.clock,
          original.authority,
        ) {
        Ok(None) =>
          observe_node_values_submission(
            original,
            namespace_id,
            read,
            fund_submission,
            fund_run,
            current,
            retained,
            lookup_only=true,
          ).map(value => (value, None))
        Ok(Some(next)) =>
          Ok((None, Some({ authority: original.authority, next, })))
        Err(_) => Err("ClientSubmittedIntentCustodyLost")
      }
    },
  )
}

///|
#export_name("clientVisitNodeValuesLookupFloorStorage")
pub fn client_visit_node_values_lookup_floor_storage(
  value : ClientNodeValuesLookupFloor,
  guard_row : (String, String, Double, Double, Bytes) -> Bool,
  mutation : (String, String, Bool, Double, Double, Bytes) -> Bool,
) -> Bool {
  let (target, _, _) = @publication_host.client_node_submission_preparing_points()
  let words = @publication_host.client_journal_physical_split_word64(
    value.authority.revision.reinterpret_as_uint64(),
  )
  guard_row(
    target.namespace_name,
    target.key,
    words.low.to_double(),
    words.high.to_double(),
    value.authority.body,
  ) &&
  client_visit_node_submission_mutation(
    target.namespace_name,
    target.key,
    Some(value.authority.revision),
    value.next,
    mutation,
  )
}

///|
#export_name("clientNodeValuesSubmissionOriginals")
pub fn client_node_values_submission_originals(
  original : @publication_host.ClientLocalNodeValuesSubmission,
) -> (
  @publication_host.ClientSavedSubmissionSnapshot,
  Double,
  Double,
  (String, Double, Double)?,
  String,
  String,
  (String, String)?,
  (String, String)?,
  String?,
) {
  let (snapshot, run) = @publication_host.client_local_node_values_submission_originals(
    original,
  )
  let retained = @publication_host.client_saved_submission_record(snapshot)
  let phase = @publication_host.client_saved_submission_public_phase(snapshot)
  let revision = @publication_host.client_journal_physical_split_word64(
    @publication_host.client_saved_submission_revision(snapshot).reinterpret_as_uint64(),
  )
  (
    snapshot,
    revision.low.to_double(),
    revision.high.to_double(),
    run.map(row => {
      let (definition_cid, revision) = row
      let words = @publication_host.client_journal_physical_split_word64(
        revision.reinterpret_as_uint64(),
      )
      (definition_cid, words.low.to_double(), words.high.to_double())
    }),
    phase,
    @publication_host.client_submitted_intent_cid(retained.intent),
    retained.preparation_problem,
    @publication_host.client_local_node_values_submission_restart(original),
    retained.preparation_problem.map(_ => {
      @publication_host.client_submitted_intent_wire(retained.intent)
    }),
  )
}

///|
/// Project the failure mutation for a Preparing intent from the current Write.
#export_name("clientPrepareNodeValuesPreparationFailure")
pub fn client_prepare_node_values_preparation_failure(
  observed : @publication_host.ClientLocalNodeValuesSubmission,
  intent : @publication_host.ClientSubmittedIntent,
  code : String,
  classification : String,
  fund : (Int32, Int32, Int32) -> Bool,
) -> Result[(String, String, Double, Double, Bytes), String] {
  let (snapshot, run) = @publication_host.client_local_node_values_submission_originals(
    observed,
  )
  if run is Some(_) {
    return Err("ClientSubmittedIntentCustodyLost")
  }
  let body = @publication_host.client_saved_submission_preparation_failure_body(
    snapshot,
    intent,
    (code, classification),
    before_construction=Some((bytes, nodes, depth) => {
      if fund(bytes, nodes, depth) {
        Ok(())
      } else {
        Err(@publication_host.CapacityExceeded)
      }
    }),
  ).map_err(_ => "ClientSubmittedIntentCustodyLost")
  let row = @publication_host.client_saved_submission_row(snapshot)
  let words = @publication_host.client_journal_physical_split_word64(
    row.revision.reinterpret_as_uint64(),
  )
  let record = @publication_host.client_saved_submission_record(snapshot)
  let (target, _) = @publication_host.client_local_node_values_preparing_point(
    record.reference,
  )
  body.map(bytes => {
    (
      target.namespace_name,
      row.key,
      words.low.to_double(),
      words.high.to_double(),
      bytes,
    )
  })
}

///|
#export_name("clientPrepareNodeValuesReadyWrite")
pub fn client_prepare_node_values_ready_write(
  original : @publication_host.ClientLocalNodeValuesSubmission,
  expected : @publication_host.ClientSavedSubmissionSnapshot,
  intent_cid : String,
  definition_cid : String,
  admitted_low : Double,
  admitted_high : Double,
  fund : (Int32, Int32, Int32) -> Bool,
  request_observed_at : String,
  read : ClientNodeSubmissionPhysicalRead,
) -> Result[@publication_host.ClientLocalNodeValuesReadyWrite?, String] {
  guard client_node_submission_nonnegative_word64(admitted_low, admitted_high)
    is Some(admitted) else {
    return Err("InvalidClientSubmittedIntentOutcome")
  }
  @publication_host.prepare_client_local_node_values_ready_write(
    original,
    @publication_host.client_saved_submission_row(expected),
    intent_cid,
    definition_cid,
    admitted,
    (bytes, nodes, depth) => {
      if fund(bytes, nodes, depth) {
        Ok(())
      } else {
        Err(@publication_host.CapacityExceeded)
      }
    },
    read_deadline=Some((namespace_name, key, extent) => {
      client_node_submission_read_point(read, namespace_name, key, extent).map_err(_ => {
          ()
        },
      )
    }),
    request_observed_at=if request_observed_at == "" {
      None
    } else {
      Some(request_observed_at)
    },
  ).map_err(issue => {
    match issue {
      @publication_host.ChangedOriginal => "ClientSubmittedIntentCustodyLost"
      @publication_host.ChangedOutcome => "InvalidClientSubmittedIntentOutcome"
      @publication_host.Encoding(_) => "ClientSubmittedIntentCapacityExceeded"
    }
  })
}

///|
#export_name("clientVisitNodeValuesReadyWriteStorage")
pub fn client_visit_node_values_ready_write_storage(
  value : @publication_host.ClientLocalNodeValuesReadyWrite,
  guard_row : (String, String, Double, Double, Bytes) -> Bool,
  mutation : (String, String, Bool, Double, Double, Bytes) -> Bool,
) -> Bool {
  let guards = @publication_host.client_local_node_values_ready_write_guards(
    value,
  )
  client_visit_node_submission_exact_rows(guards, guard_row) &&
  @publication_host.visit_client_local_node_values_ready_writes(value, (
    namespace_name,
    key,
    revision,
    body,
  ) => {
    client_visit_node_submission_mutation(
      namespace_name, key, revision, body, mutation,
    )
  })
}

///|
#export_name("clientNodeValuesReadySuccessor")
pub fn client_node_values_ready_successor(
  value : @publication_host.ClientLocalNodeValuesReadyWrite,
) -> @publication_host.ClientSavedSubmissionSnapshot {
  @publication_host.client_local_node_values_ready_write_successor(value)
}

///|
#export_name("clientNodeValuesReadyMatchesReference")
pub fn client_node_values_ready_matches_reference(
  value : @publication_host.ClientLocalNodeValuesReadyWrite,
  wire : String,
) -> Bool {
  @publication_host.admit_client_submission_reference_record(wire)
  is Ok(reference) &&
  @publication_host.client_local_node_values_ready_write_matches_reference(
    value, reference,
  )
}

///|
#export_name("clientConfirmNodeValuesReadyWrite")
pub fn client_confirm_node_values_ready_write(
  value : @publication_host.ClientLocalNodeValuesReadyWrite,
  observed : @publication_host.ClientLocalNodeValuesSubmission,
  read : ClientNodeSubmissionPhysicalRead,
) -> @publication_host.ClientSavedSubmissionSnapshot? {
  @publication_host.confirm_client_local_node_values_ready_write(
    value,
    observed,
    read_deadline=Some((namespace_name, key, extent) => {
      match
        client_node_submission_read_point(read, namespace_name, key, extent) {
        Ok(row) => row
        Err(_) => None
      }
    }),
  )
}

///|
#export_name("clientNodeValuesReadyAdmissionWire")
pub fn client_node_values_ready_admission_wire(
  snapshot : @publication_host.ClientSavedSubmissionSnapshot,
) -> Result[String, String] {
  @publication_host.client_saved_submission_admission_wire(snapshot).map_err(_ => {
    "ClientSubmittedIntentCustodyLost"
  })
}

///|
#export_name("clientReadRequestLookupDeadline")
pub fn client_read_request_lookup_deadline(
  namespace_id : String,
  authority_scope_cid : String,
  caller_request_id : String,
  read : ClientNodeSubmissionPhysicalRead,
  fund_submission : ClientNodeJournalDecodeFunding,
  fund_run : ClientNodeJournalDecodeFunding,
  current : () -> Bool,
) -> Result[(String, String)?, String] {
  let custody_lost = "ClientRequestLookupUnknown"
  if !current() {
    return Err(custody_lost)
  }
  let original = @publication_host.read_client_request_lookup_deadline(
    namespace_id,
    authority_scope_cid,
    caller_request_id,
    (namespace_name, key, extent) => {
      let row = client_node_submission_read_point(
        read, namespace_name, key, extent,
      )
      row.map_err(_ => custody_lost)
    },
    stage => client_fund_node_submitted_journal_decode(stage, fund_submission),
    stage => client_fund_node_run_journal_decode(stage, fund_run),
    custody_lost,
  )
  if current() {
    original
  } else {
    Err(custody_lost)
  }
}
