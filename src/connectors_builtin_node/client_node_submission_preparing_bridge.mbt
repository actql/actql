///|
pub type ClientNodeSubmissionPhysicalRowReply = Result[
  @publication_host.ClientJournalPhysicalRow?,
  Int32,
]

///|
pub type ClientNodeSubmissionPhysicalRead = (
  String,
  String,
  Double,
  Double,
  (String, Double, Double, Bytes) -> ClientNodeSubmissionPhysicalRowReply,
  ClientNodeSubmissionPhysicalRowReply,
  ClientNodeSubmissionPhysicalRowReply,
) -> ClientNodeSubmissionPhysicalRowReply

///|
fn client_node_submission_nonnegative_word64(
  low : Double,
  high : Double,
) -> Int64? {
  guard client_journal_read_stamp_word(low) is Some(low) &&
    client_journal_read_stamp_word(high) is Some(high) else {
    return None
  }
  let value = @publication_host.client_journal_physical_join_word64({
    low,
    high,
  }).reinterpret_as_int64()
  if value < 0L {
    None
  } else {
    Some(value)
  }
}

///|
fn client_node_submission_read_point(
  read : ClientNodeSubmissionPhysicalRead,
  namespace_name : String,
  key : String,
  extent : Int64,
) -> ClientNodeSubmissionPhysicalRowReply {
  let words = @publication_host.client_journal_physical_split_word64(
    extent.reinterpret_as_uint64(),
  )
  read(
    namespace_name,
    key,
    words.low.to_double(),
    words.high.to_double(),
    (actual, low, high, body) => {
      guard actual == key &&
        client_node_submission_nonnegative_word64(low, high) is Some(revision) &&
        body.length().to_int64() <= extent else {
        return Err(2)
      }
      Ok(Some({ key: actual, revision, body, }))
    },
    Ok(None),
    Err(2),
  )
}

///|
/// The existing Node transaction supplies the already-paid singleton and an
/// opaque physical reader. Common picks the other points and their extents.
#export_name("clientPrepareNodeSubmissionPreparing")
pub fn client_prepare_node_submission_preparing(
  custody : @publication_host.ClientSubmissionEpochCustody,
  clock : @publication_host.ClientNodeSubmissionEpochClock,
  reference_wire : String,
  intent : @publication_host.ClientSubmittedIntent,
  authority_low : Double,
  authority_high : Double,
  authority_body : Bytes,
  max_records : Int32,
  max_retained_low : Double,
  max_retained_high : Double,
  physical_read : ClientNodeSubmissionPhysicalRead,
  fund_submission : ClientNodeJournalDecodeFunding,
  fund_run : ClientNodeJournalDecodeFunding,
  fund_construction : (Int32, Int32, Int32) -> Bool,
  current : () -> Bool,
  initial_problem : (String, String, String, String)?,
) -> Result[
  (
    String,
    @publication_host.ClientNodeSubmissionPreparing?,
    @publication_host.ClientSavedSubmissionSnapshot?,
  ),
  String,
] {
  if !current() {
    return Err("ClientSubmissionEpochUnauthorized")
  }
  guard @publication_host.admit_client_submission_reference_record(
      reference_wire,
    )
    is Ok(reference) &&
    client_node_submission_nonnegative_word64(authority_low, authority_high)
    is Some(authority_revision) &&
    client_node_submission_nonnegative_word64(
      max_retained_low, max_retained_high,
    )
    is Some(max_retained_intent_bytes) &&
    @publication_host.client_node_submission_preparing_point_bounds(max_records)
    is Some((_, issued_bound, usage_bound)) else {
    return Err("ClientSubmittedIntentCustodyLost")
  }
  let (authority_key, issued_key, usage_key) = @publication_host.client_node_submission_preparing_points()
  let authority : @publication_host.ClientJournalPhysicalRow = {
    key: authority_key.key,
    revision: authority_revision,
    body: authority_body,
  }
  let read = (namespace_name, key, extent) => {
    client_node_submission_read_point(
      physical_read, namespace_name, key, extent,
    )
  }
  let issued = match
    read(issued_key.namespace_name, issued_key.key, issued_bound) {
    Ok(Some(row)) => row
    _ => return Err("ClientSubmittedIntentCustodyLost")
  }
  let usage = match read(usage_key.namespace_name, usage_key.key, usage_bound) {
    Ok(Some(row)) => row
    _ => return Err("ClientSubmittedIntentCustodyLost")
  }
  let prepared = @publication_host.prepare_client_node_submission_preparing(
    custody,
    clock,
    reference,
    intent,
    authority,
    issued,
    usage,
    max_records,
    max_retained_intent_bytes,
    read,
    stage => client_fund_node_submitted_journal_decode(stage, fund_submission),
    stage => client_fund_node_run_journal_decode(stage, fund_run),
    (bytes, nodes, depth) => {
      if fund_construction(bytes, nodes, depth) {
        Ok(())
      } else {
        Err(@publication_host.CapacityExceeded)
      }
    },
    2,
    initial_problem=initial_problem.map(value => {
      let (namespace_id, attempt_id, code, classification) = value
      { namespace_id, attempt_id, problem: (code, classification), }
    }),
  )
  if !current() {
    return Err("ClientSubmissionEpochUnauthorized")
  }
  prepared
  .map_err(issue => {
    match issue {
      @publication_host.ClientSubmittedJournalAppendIssue::ChangedIntent =>
        "ClientSubmittedIntentConflict"
      @publication_host.ClientSubmittedJournalAppendIssue::CapacityExceeded
      | @publication_host.ClientSubmittedJournalAppendIssue::Encoding(
        @publication_host.CapacityExceeded,
      ) => "ClientSubmittedIntentCapacity"
      _ => "ClientSubmittedIntentCustodyLost"
    }
  })
  .map(decision => {
    match decision {
      @publication_host.RetainedSubmission(original) =>
        ("retained", None, Some(original))
      @publication_host.InsertPreparing(plan) => ("preparing", Some(plan), None)
      @publication_host.RefuseEpoch(validity, plan) =>
        (
          match validity {
            Admissible => "admissible"
            NotYetValid => "not_yet_valid"
            Expired => "expired"
          },
          Some(plan),
          None,
        )
    }
  })
}

///|
#export_name("clientBindNodeSubmissionPreparingAttempt")
pub fn client_bind_node_submission_preparing_attempt(
  plan : @publication_host.ClientNodeSubmissionPreparing,
  namespace_id : String,
  attempt_id : String,
  fund : (Int32, Int32, Int32) -> Bool,
) -> Result[@publication_host.ClientNodeSubmissionPreparing, String] {
  @publication_host.bind_client_node_submission_preparing_attempt(
    plan,
    namespace_id,
    attempt_id,
    (bytes, nodes, depth) => {
      if fund(bytes, nodes, depth) {
        Ok(())
      } else {
        Err(@publication_host.CapacityExceeded)
      }
    },
  ).map_err(issue => {
    match issue {
      @publication_host.CapacityExceeded => "ClientSubmittedIntentCapacity"
      _ => "ClientSubmittedIntentCustodyLost"
    }
  })
}

///|
#export_name("clientVisitNodeSubmissionPreparingStorage")
pub fn client_visit_node_submission_preparing_storage(
  plan : @publication_host.ClientNodeSubmissionPreparing,
  guard_row : (String, String, Double, Double, Bytes) -> Bool,
  mutation : (String, String, Bool, Double, Double, Bytes) -> Bool,
) -> Bool {
  let guards = @publication_host.client_node_submission_preparing_guards(plan)
  if !client_visit_node_submission_exact_rows(guards, guard_row) {
    return false
  }
  @publication_host.visit_client_node_submission_preparing_writes(plan, (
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
fn client_visit_node_submission_exact_rows(
  guards : Array[@publication_host.ClientJournalPhysicalExactRow],
  guard_row : (String, String, Double, Double, Bytes) -> Bool,
) -> Bool {
  guards.all(exact => client_visit_node_journal_exact_row(exact, guard_row))
}

///|
fn client_visit_node_journal_exact_row(
  exact : @publication_host.ClientJournalPhysicalExactRow,
  guard_row : (String, String, Double, Double, Bytes) -> Bool,
) -> Bool {
  let words = @publication_host.client_journal_physical_split_word64(
    exact.row.revision.reinterpret_as_uint64(),
  )
  guard_row(
    exact.namespace_name,
    exact.row.key,
    words.low.to_double(),
    words.high.to_double(),
    exact.row.body,
  )
}

///|
fn client_visit_node_submission_mutation(
  namespace_name : String,
  key : String,
  revision : Int64?,
  body : Bytes,
  mutation : (String, String, Bool, Double, Double, Bytes) -> Bool,
) -> Bool {
  match revision {
    None => mutation(namespace_name, key, false, 0.0, 0.0, body)
    Some(original) => {
      let words = @publication_host.client_journal_physical_split_word64(
        original.reinterpret_as_uint64(),
      )
      mutation(
        namespace_name,
        key,
        true,
        words.low.to_double(),
        words.high.to_double(),
        body,
      )
    }
  }
}

///|
pub type ClientNodeSubmissionAuthorityUse = (
  Double,
  Double,
  Bytes,
  (String, Bytes) -> Bool,
) -> ClientNodeSubmissionPhysicalRowReply

///|
/// Confirm the original candidate in a fresh original Read. Match the
/// canonical reference before opening the original authority row. The row
/// supplies both the Host's HMAC facility and Common's one authority check.
#export_name("clientConfirmNodeSubmissionPreparing")
pub fn client_confirm_node_submission_preparing(
  plan : @publication_host.ClientNodeSubmissionPreparing,
  reference_wire : String,
  authority_scope_cid : String,
  with_authority : (ClientNodeSubmissionAuthorityUse) -> ClientNodeSubmissionPhysicalRowReply,
  physical_read : ClientNodeSubmissionPhysicalRead,
  current : () -> Bool,
) -> ClientNodeSubmissionPhysicalRowReply {
  if !current() {
    return Err(1)
  }
  guard @publication_host.admit_client_submission_reference_record(
      reference_wire,
    )
    is Ok(reference) &&
    @publication_host.client_node_submission_preparing_matches_reference(
      plan, reference,
    ) else {
    return Err(2)
  }
  let epoch = @publication_host.client_submission_reference_record_epoch(
    reference,
  )
  with_authority((authority_low, authority_high, authority_body, authenticate) => {
    guard client_authenticate_node_submission_epoch(
        epoch, authority_scope_cid, authenticate,
      )
      is Ok(_) &&
      client_node_submission_nonnegative_word64(authority_low, authority_high)
      is Some(authority_revision) else {
      return Err(2)
    }
    let (authority_key, _, _) = @publication_host.client_node_submission_preparing_points()
    let authority : @publication_host.ClientJournalPhysicalRow = {
      key: authority_key.key,
      revision: authority_revision,
      body: authority_body,
    }
    let observed = @publication_host.confirm_client_node_submission_preparing(
      plan,
      reference,
      (namespace_name, key, extent) => {
        if namespace_name == authority_key.namespace_name &&
          key == authority_key.key {
          Ok(Some(authority))
        } else {
          client_node_submission_read_point(
            physical_read, namespace_name, key, extent,
          )
        }
      },
      2,
    )
    if !current() {
      return Err(1)
    }
    observed
  })
}
