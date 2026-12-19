///|
struct ClientNodeSubmissionPreparing {
  authority : ClientJournalPhysicalRow
  next_authority : Bytes?
  attempt : ClientJournalPhysicalMutation?
  preparing : ClientNodePreparingRows?
  reference : ClientSubmissionReferenceRecord
  max_records : Int32
  retirement : ClientSubmittedJournalRetirement?
  retired : ClientJournalPhysicalRow?
}

///|
priv struct ClientNodePreparingRows {
  issued : ClientJournalPhysicalRow
  usage : ClientJournalPhysicalRow
  append : ClientSubmittedJournalAppend
  intent_cid : String
  next_usage : Bytes
}

///|
/// Original checker result and its live authenticated submit attempt.
pub(all) struct ClientNodeSubmissionInitialProblem {
  namespace_id : String
  attempt_id : String
  problem : (String, String)
}

///|
pub(all) enum ClientNodeSubmissionPreparingDecision {
  RetainedSubmission(ClientSavedSubmissionSnapshot)
  InsertPreparing(ClientNodeSubmissionPreparing)
  RefuseEpoch(SubmissionEpochValidity, ClientNodeSubmissionPreparing)
}

///|
/// Select the three bounded custody points inside the original Node Write.
pub fn client_node_submission_preparing_points() -> (
  ClientJournalPhysicalKey,
  ClientJournalPhysicalKey,
  ClientJournalPhysicalKey,
) {
  (
    { namespace_name: "client_submission_epoch", key: "authority", },
    { namespace_name: "client_submitted_intent_custody", key: "issued", },
    { namespace_name: "client_submitted_intent_usage", key: "retained", },
  )
}

///|
pub fn client_node_submission_preparing_point_bounds(
  max_records : Int32,
) -> (Int64, Int64, Int64)? {
  if max_records < 1 {
    return None
  }
  let digits = max_records.to_string().length().to_int64()
  Some(
    (
      client_submission_epoch_custody_body_limit().to_int64(),
      digits,
      digits + 20L,
    ),
  )
}

///|
/// The Host authenticates the epoch and current scope in this same Write.
/// A plan retains the exact authority and counters to match before any
/// mutation. Epoch refusal may carry the original clock-floor update alone.
pub fn[E] prepare_client_node_submission_preparing(
  custody : ClientSubmissionEpochCustody,
  clock : ClientNodeSubmissionEpochClock,
  reference : ClientSubmissionReferenceRecord,
  intent : ClientSubmittedIntent,
  authority : ClientJournalPhysicalRow,
  issued : ClientJournalPhysicalRow,
  usage : ClientJournalPhysicalRow,
  max_records : Int32,
  max_retained_intent_bytes : Int64,
  read : (String, String, Int64) -> Result[ClientJournalPhysicalRow?, E],
  fund_submission : (ClientSubmittedJournalConstruction) -> Result[
    Unit,
    ClientJournalDecodingIssue,
  ],
  fund_run : (ClientRunJournalConstruction) -> Result[
    Unit,
    ClientJournalDecodingIssue,
  ],
  fund_construction : (Int32, Int32, Int32) -> Result[
    Unit,
    ClientJournalEncodingIssue,
  ],
  custody_lost : E,
  initial_problem~ : ClientNodeSubmissionInitialProblem? = None,
  restart~ : ClientSubmittedJournalRestart? = None,
  retirement_revision~ : Int64? = None,
) -> Result[
  ClientNodeSubmissionPreparingDecision,
  ClientSubmittedJournalAppendIssue[E],
] {
  let (_, issued_key, usage_key) = client_node_submission_preparing_points()
  guard client_node_submission_preparing_point_bounds(max_records)
    is Some((_, issued_bound, usage_bound)) else {
    return Err(Observation(custody_lost))
  }
  if !physical_equal(custody, clock.custody) ||
    client_submission_epoch_token_wire(clock.epoch) !=
    client_submission_epoch_token_wire(
      client_submission_reference_record_epoch(reference),
    ) ||
    !client_node_submission_epoch_clock_custody_matches(clock, authority) ||
    issued.key != issued_key.key ||
    issued.body.length().to_int64() > issued_bound ||
    usage.key != usage_key.key ||
    usage.body.length().to_int64() > usage_bound ||
    usage.revision != issued.revision {
    return Err(Observation(custody_lost))
  }
  let retired = match
    read(CLIENT_SUBMISSION_RETIREMENT_NAMESPACE, "retired", issued_bound) {
    Ok(value) => value
    Err(issue) => return Err(Observation(issue))
  }
  let mut replay_retirement = false
  let retirement = match (restart, retirement_revision) {
    (Some(decision), Some(revision)) => {
      // The internal caller authenticated the old epoch under the same scope.
      let validity = match
        submission_epoch_validity(
          decision.previous.epoch.body,
          clock.observed_at.to_double(),
        ) {
        Ok(validity) => validity
        Err(_) => return Err(Observation(custody_lost))
      }
      match
        prepare_client_submitted_journal_retirement(
          decision.previous,
          revision,
          validity,
          issued,
          usage,
          retired,
          max_records,
          read,
          fund_submission,
          custody_lost,
        ) {
        Ok(Some(plan)) => Some(plan)
        Ok(None) => {
          replay_retirement = true
          None
        }
        Err(issue) => return Err(Observation(issue))
      }
    }
    (_, None) => None
    _ => return Err(Observation(custody_lost))
  }
  let task_original : ClientTaskMaterialsOriginal[Unit]? = None
  let result = prepare_client_submitted_journal_append_with_task_original(
    reference,
    intent,
    clock.validity,
    max_records,
    (_, _) => Err(custody_lost),
    (namespace_name, key) => {
      if namespace_name == issued_key.namespace_name && key == issued_key.key {
        Ok(Some(issued))
      } else {
        let bound = match namespace_name {
          "client_submitted_intents" => CLIENT_SUBMITTED_JOURNAL_BODY_BYTES
          "client_runs" => CLIENT_RUN_JOURNAL_BODY_BYTES
          "client_task_run_materials" => CLIENT_TASK_MATERIAL_SLOT_BYTES
          CLIENT_SUBMISSION_RESTART_NAMESPACE => usage_bound.to_int()
          _ => return Err(custody_lost)
        }
        read(namespace_name, key, bound.to_int64())
      }
    },
    _ => Err(custody_lost),
    row => {
      inspect_client_saved_source_free_run(
        reference, row, fund_run, custody_lost,
      )
    },
    custody_lost,
    task_original,
    before_decode_construction=Some(fund_submission),
    usage=Some(() => Ok(Some(usage))),
    before_construction=Some(fund_construction),
    max_retained_intent_bytes~,
    missing_observation=if replay_retirement {
      Some(custody_lost)
    } else {
      None
    },
    fresh_store_usage=true,
    check_restart_usage=true,
    retired~,
    restart~,
    retired_intent_bytes=retirement.map(plan => plan.freed_bytes),
    preparation_problem=initial_problem.map(original => original.problem),
  )
  let (preparing, refusal) = match result {
    Ok(Retained(snapshot)) => {
      let before = client_saved_submission_record(snapshot)
      if client_submitted_intent_wire(before.intent) !=
        client_submitted_intent_wire(intent) {
        return Err(Observation(custody_lost))
      }
      if replay_retirement {
        let link = match
          read(
            CLIENT_SUBMISSION_RESTART_NAMESPACE,
            reference.request_id,
            CLIENT_SUBMITTED_JOURNAL_BODY_BYTES.to_int64(),
          ) {
          Ok(value) => value
          Err(issue) => return Err(Observation(issue))
        }
        guard verify_client_submitted_journal_restart(before, link)
          is Ok(Some(_)) else {
          return Err(Observation(custody_lost))
        }
      }
      return Ok(RetainedSubmission(snapshot))
    }
    Ok(Append(append)) => {
      if restart is Some(decision) {
        if retirement is None {
          match
            validate_client_submitted_journal_restart(
              decision,
              clock.observed_at,
              read,
              custody_lost,
            ) {
            Ok(true) => ()
            Ok(false) => return Err(Observation(custody_lost))
            Err(issue) => return Err(Observation(issue))
          }
        } else if !(submission_epoch_validity(
            decision.previous.epoch.body,
            clock.observed_at.to_double(),
          )
          is Ok(@request_scope.Expired)) {
          return Err(Observation(custody_lost))
        }
      }
      guard client_submitted_journal_append_usage(append)
        is Some((revision, next_usage)) &&
        revision == usage.revision else {
        return Err(Observation(custody_lost))
      }
      (
        Some({
          issued,
          usage,
          append,
          intent_cid: client_submitted_intent_cid(intent),
          next_usage,
        }),
        None,
      )
    }
    Err(ChangedIntent) if replay_retirement =>
      return Err(Observation(custody_lost))
    Err(EpochRejected(validity)) => (None, Some(validity))
    Err(issue) => return Err(issue)
  }
  let next_authority = match
    client_node_submission_epoch_floor_body(clock, authority.revision) {
    Ok(body) => body
    Err(_) => return Err(Observation(custody_lost))
  }
  if preparing is Some(_) && issued.revision == 9223372036854775807L {
    return Err(Observation(custody_lost))
  }
  let plan : ClientNodeSubmissionPreparing = {
    authority,
    next_authority,
    attempt: None,
    preparing,
    reference,
    max_records,
    retirement: if preparing is Some(_) {
      retirement
    } else {
      None
    },
    retired,
  }
  match refusal {
    Some(validity) => Ok(RefuseEpoch(validity, plan))
    None =>
      match initial_problem {
        None => Ok(InsertPreparing(plan))
        Some(problem) => {
          // This is the first physical insertion, after same-Reference
          // observation and before issuing any mutation in this Write.
          match
            read_client_submission_preparing_attempt(
              problem.namespace_id,
              reference,
              intent,
              read,
              custody_lost,
            ) {
            Ok(None) => ()
            Ok(Some(_)) => return Err(Observation(custody_lost))
            Err(issue) => return Err(Observation(issue))
          }
          match
            bind_client_node_submission_preparing_attempt(
              plan,
              problem.namespace_id,
              problem.attempt_id,
              fund_construction,
            ) {
            Ok(value) => Ok(InsertPreparing(value))
            Err(issue) => Err(Encoding(issue))
          }
        }
      }
  }
}

///|
/// A recovery request must present the same canonical reference before the
/// Host authenticates it and starts observing the original successor rows.
pub fn client_node_submission_preparing_matches_reference(
  value : ClientNodeSubmissionPreparing,
  reference : ClientSubmissionReferenceRecord,
) -> Bool {
  client_submission_reference_record_wire(value.reference) ==
  client_submission_reference_record_wire(reference)
}

///|
pub fn client_node_submission_preparing_guards(
  value : ClientNodeSubmissionPreparing,
) -> Array[ClientJournalPhysicalExactRow] {
  let (authority_key, issued_key, usage_key) = client_node_submission_preparing_points()
  let rows : Array[ClientJournalPhysicalExactRow] = [
    { namespace_name: authority_key.namespace_name, row: value.authority, },
  ]
  if value.preparing is Some({ issued, usage, .. }) {
    rows.push({ namespace_name: issued_key.namespace_name, row: issued, })
    rows.push({ namespace_name: usage_key.namespace_name, row: usage, })
  }
  rows
}

///|
/// Visit the ordered physical compare-exchanges and insert. The original
/// Store matches all guards first, executes one transaction and owns its ACK.
pub fn visit_client_node_submission_preparing_writes(
  value : ClientNodeSubmissionPreparing,
  write : (String, String, Int64?, Bytes) -> Bool,
  remove~ : ((String, String, Int64, Bytes) -> Bool)? = None,
) -> Bool {
  let (authority_key, issued_key, usage_key) = client_node_submission_preparing_points()
  if value.next_authority is Some(body) &&
    !write(
      authority_key.namespace_name,
      authority_key.key,
      Some(value.authority.revision),
      body,
    ) {
    return false
  }
  guard value.preparing is Some({ issued, usage, append, next_usage, .. }) else {
    return true
  }
  let (key, preparing, _, next_issued) = client_submitted_journal_append_rows(
    append,
  )
  if value.retirement is Some(retirement) {
    guard remove is Some(remove) &&
      visit_client_submitted_journal_retirement(
        retirement,
        write,
        remove,
        update_usage=false,
      ) else {
      return false
    }
  }
  if append.restart_rows() is Some((_, custody, link)) {
    for row in [custody, link] {
      if !write(
          row.target.namespace_name,
          row.target.key,
          row.expected_revision,
          row.body,
        ) {
        return false
      }
    }
  }
  write(
    issued_key.namespace_name,
    issued_key.key,
    Some(issued.revision),
    next_issued,
  ) &&
  write(
    usage_key.namespace_name,
    usage_key.key,
    Some(usage.revision),
    next_usage,
  ) &&
  write("client_submitted_intents", key, None, preparing) &&
  (match value.attempt {
    Some(attempt) =>
      write(
        attempt.target.namespace_name,
        attempt.target.key,
        None,
        attempt.body,
      )
    None => true
  })
}
