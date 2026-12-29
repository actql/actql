///|
/// A joined pre-Run original. An admitted Run is visible here only for a
/// repeated answer, after checking its original Submission coordinates.
pub struct ClientPreparationOriginal {
  record : ClientPreparationCheckpoint
  submission : ClientSubmittedJournalEncoding
  cancelled : Bool
}

///|
pub fn ClientPreparationCheckpoint::pending(
  self : Self,
  cancelled : Bool,
) -> ClientCheckpointPendingOriginal {
  let request_id = client_request_caller_id(self.request)
  {
    scope: client_request_authority_scope_cid(self.request),
    persisted_at: self.artifact.checkpoint.created_at,
    checkpoint: self.artifact,
    request_id: Some(request_id),
    prepared_invocation_cid: None,
    cancelled,
    targets: [
      { namespace_name: "client_submitted_intents", key: request_id, },
      self.id_key(),
      {
        namespace_name: CLIENT_SUBMISSION_PREPARING_ATTEMPT_NAMESPACE,
        key: client_request_scope_cid(self.request),
      },
    ],
  }
}

///|
pub fn ClientPreparationCheckpoint::pending_entry(
  self : Self,
) -> Result[ClientJournalPhysicalMutation, ClientCheckpointJournalIssue] {
  let value = self.pending(false)
  client_checkpoint_pending_insert(
    value.scope,
    value.persisted_at,
    value.checkpoint,
    value.targets,
  )
}

///|
pub fn ClientPreparationCheckpoint::matches_submission(
  self : Self,
  reference : ClientSubmissionReferenceRecord,
  checkpoint_cid : String?,
  revision : Int64,
  admission : (ClientRequestIdentity, String)?,
) -> Bool {
  guard client_preparation_checkpoint_id(reference) ==
    Some(self.artifact.checkpoint.checkpoint_id) &&
    client_submission_reference_record_request_id(reference) ==
    client_request_caller_id(self.request) &&
    client_submission_epoch_token_authority_scope_cid(
      client_submission_reference_record_epoch(reference),
    ) ==
    client_request_authority_scope_cid(self.request) else {
    return false
  }
  match (self.admitted_definition, admission) {
    (None, None) =>
      revision == self.waiting_revision &&
      checkpoint_cid == Some(self.artifact.checkpoint_cid)
    (Some(cid), Some((request, definition))) =>
      revision > self.waiting_revision &&
      checkpoint_cid is None &&
      cid == definition &&
      client_request_identity_relation(request, self.request) == SameRequest
    _ => false
  }
}

///|
/// Read the submitted original and immutable ingress attempt in this same
/// snapshot. The locator alone proves neither the subject nor a grant.
pub fn[E] ClientCheckpointLocator::read_preparation_original(
  self : Self,
  namespace_id : String,
  authority_scope_cid : String,
  locator : ClientJournalPhysicalRow,
  read : (String, String) -> Result[ClientJournalPhysicalRow?, E],
  custody_lost : E,
  fund : (Int32, Int32, Int32) -> Result[Unit, E],
  before_submission~ : ((ClientSubmittedJournalConstruction) -> Result[
    Unit,
    ClientJournalDecodingIssue,
  ])? = None,
) -> Result[ClientPreparationOriginal?, E] {
  guard self.state is PreparationCheckpointLocator(_) &&
    client_request_authority_scope_cid(self.request) == authority_scope_cid else {
    return Ok(None)
  }
  let failure : Ref[E?] = Ref(None)
  let record = self.preparation(locator, (bytes, nodes, depth) => {
    match fund(bytes, nodes, depth) {
      Ok(_) => true
      Err(issue) => {
        failure.val = Some(issue)
        false
      }
    }
  })
  guard record is Some(record) else {
    return Err(failure.val.unwrap_or(custody_lost))
  }
  let caller = client_request_caller_id(record.request)
  let row = match read("client_submitted_intents", caller) {
    Ok(Some(row)) if row.key == caller => row
    Ok(_) => return Err(custody_lost)
    Err(issue) => return Err(issue)
  }
  guard decode_client_submitted_journal_row(
      row.body,
      before_construction=before_submission,
    )
    is Ok(submission) else {
    return Err(custody_lost)
  }
  let matches = if submission.preparation_problem is None {
    record.matches_submission(
      submission.reference,
      submission.preparation_checkpoint_cid,
      row.revision,
      submission.run_admission.map(value => (value.0, value.1)),
    )
  } else {
    // The approved attempt may already have recorded a pre-Run refusal.
    // Its immutable approval remains available for duplicate observation.
    submission.run_admission is None &&
    submission.preparation_checkpoint_cid is None &&
    record.verified_wire is Some(_) &&
    record.resume_intent is Some(_) &&
    row.revision > 0L &&
    record.matches_submission(
      submission.reference,
      Some(record.artifact.checkpoint_cid),
      row.revision - 1L,
      None,
    )
  }
  guard matches else { return Err(custody_lost) }
  let bounded = (namespace_name, key, maximum) => {
    read(namespace_name, key).bind(row => {
      match row {
        Some(row) if row.body.length().to_int64() > maximum => Err(custody_lost)
        _ => Ok(row)
      }
    })
  }
  match
    read_client_submission_preparing_attempt(
      namespace_id,
      submission.reference,
      submission.intent,
      bounded,
      custody_lost,
    ) {
    Ok(Some(id)) if record.artifact.checkpoint.prepare_attempt_id() == Some(id) =>
      ()
    Err(issue) => return Err(issue)
    _ => return Err(custody_lost)
  }
  observe_client_submitted_request_cancellation(
    submission.reference,
    submission.intent,
    bounded,
    custody_lost,
  ).map(cancelled => Some({ record, submission, cancelled, }))
}

///|
pub fn ClientPreparationCheckpoint::held_submission(
  self : Self,
  reference : ClientSubmissionReferenceRecord,
  intent : ClientSubmittedIntent,
  restart_cid : String?,
  fund : ((Int32, Int32, Int32) -> Result[Unit, ClientJournalEncodingIssue])?,
) -> Result[ClientJournalPhysicalMutation, ClientJournalEncodingIssue] {
  guard self.revision == 0L &&
    self.matches_submission(
      reference,
      Some(self.artifact.checkpoint_cid),
      self.waiting_revision,
      None,
    ) &&
    client_submitted_intent_transition("preparing", "held") else {
    return Err(Encoding)
  }
  client_submitted_intent_journal_row_body(
    client_submission_reference_record_wire(reference),
    intent,
    preparation_checkpoint_cid=Some(self.artifact.checkpoint_cid),
    restart_cid~,
    before_construction=fund,
  ).map(body => {
    target: {
      namespace_name: "client_submitted_intents",
      key: client_request_caller_id(self.request),
    },
    expected_revision: Some(self.waiting_revision - 1L),
    body,
  })
}

///|
/// Join a previously authenticated Submission to its selected ID and original
/// receipt. Only an exact admission can identify this same attempt after a start.
pub fn[E] read_client_held_preparation(
  reference : ClientSubmissionReferenceRecord,
  intent : ClientSubmittedIntent,
  revision : Int64,
  cid : String,
  read : (String, String, Int64) -> Result[ClientJournalPhysicalRow?, E],
  custody_lost : E,
  fund : (Int32, Int32, Int32) -> Bool,
  namespace_id~ : String? = None,
  admission~ : (ClientRequestIdentity, String)? = None,
) -> Result[ClientPreparationCheckpoint, E] {
  guard client_preparation_checkpoint_id(reference) is Some(id) else {
    return Err(custody_lost)
  }
  let authority = client_submission_epoch_token_authority_scope_cid(
    client_submission_reference_record_epoch(reference),
  )
  let key = client_checkpoint_locator_key(authority, id)
  let row = match
    read(
      "client_checkpoint_id_index",
      key,
      CLIENT_CHECKPOINT_LOCATOR_BYTES.to_int64(),
    ) {
    Ok(Some(value)) if value.key == key => value
    Err(issue) => return Err(issue)
    _ => return Err(custody_lost)
  }
  guard row.body.length() <= CLIENT_CHECKPOINT_LOCATOR_BYTES &&
    fund(row.body.length(), 16, 4) &&
    decode_client_checkpoint_locator(row) is Ok(location) &&
    location.preparation(row, fund) is Some(original) &&
    original.artifact.checkpoint_cid == cid &&
    original.matches_submission(
      reference,
      if admission is None {
        Some(cid)
      } else {
        None
      },
      revision,
      admission,
    ) else {
    return Err(custody_lost)
  }
  match
    read_client_submission_preparing_attempt_original(
      namespace_id, reference, intent, read, custody_lost,
    ) {
    Ok(Some((attempt, _))) if original.artifact.checkpoint.prepare_attempt_id() ==
      Some(attempt) => Ok(original)
    Err(issue) => Err(issue)
    _ => Err(custody_lost)
  }
}

///|
/// Submission and request lookups expose the same durable pre-Run handle.
/// None of its metadata authorizes a continuation.
pub fn ClientPreparationCheckpoint::held_request(
  self : Self,
  at : String,
  cancelled : Bool,
  lookup_id~ : String,
  durability~ : ClientJournalDurability,
) -> Json? {
  // A held request promises durable recovery before there is a Run.
  guard durability is Durable else { return None }
  let gate = self.artifact.checkpoint
  guard self.admitted_definition is None &&
    gate.prepare_attempt_id() is Some(attempt) &&
    client_request_lookup_expires_at(gate.created_at) is Some(deadline) &&
    @checkpoint.checkpoint_expired_at(self.artifact, at) is Ok(expired) else {
    return None
  }
  let fields : Map[String, Json] = {
    "kind": "held",
    "durability": Json::string(durability.wire()),
    "requestId": Json(lookup_id),
    "prepareAttemptId": Json(attempt),
    "lookupExpiresAt": Json(deadline),
  }
  if cancelled ||
    (self.verified_wire is Some(_) && self.resume_intent is None) ||
    expired {
    fields["state"] = "ended"
    fields["endReason"] = Json(
      if cancelled {
        "cancelled"
      } else if self.resume_intent is None && self.verified_wire is Some(_) {
        "rejected"
      } else {
        "expired"
      },
    )
  } else if self.resume_intent is Some(_) {
    fields["state"] = "resuming"
  } else {
    fields["state"] = "waiting_checkpoint"
    fields["checkpoint"] = {
      "checkpointId": Json(gate.checkpoint_id),
      "checkpointCid": Json(self.artifact.checkpoint_cid),
      "kind": Json(@checkpoint.checkpoint_kind_token(gate.kind)),
      "expiresAt": Json(gate.expires_at),
    }
  }
  Some(Json::object(fields))
}

///|
/// Resolve an exact request in the same logical scope as its ingress receipt.
pub fn client_request_preparation_id(
  scope : String,
  caller_id : String,
) -> String? {
  guard @request_scope.prepare_logical_request_scope(scope, caller_id, 256)
    is Ok(request) else {
    return None
  }
  Some("prepare-" + @request_scope.logical_request_scope_cid(request))
}

///|
pub fn[E] read_client_preparation_original(
  namespace_id : String,
  scope : String,
  id : String,
  read : (String, String) -> Result[ClientJournalPhysicalRow?, E],
  custody_lost : E,
  fund : (Int32, Int32, Int32) -> Result[Unit, E],
  before_submission~ : ((ClientSubmittedJournalConstruction) -> Result[
    Unit,
    ClientJournalDecodingIssue,
  ])?,
) -> Result[ClientPreparationOriginal?, E] {
  let key = client_checkpoint_locator_key(scope, id)
  let row = match read("client_checkpoint_id_index", key) {
    Ok(Some(row)) if row.key == key &&
      row.body.length() <= CLIENT_CHECKPOINT_LOCATOR_BYTES => row
    Ok(None) => return Ok(None)
    Err(issue) => return Err(issue)
    _ => return Err(custody_lost)
  }
  if fund(row.body.length(), 16, 4) is Err(issue) {
    return Err(issue)
  }
  guard decode_client_checkpoint_locator(row) is Ok(locator) &&
    locator.checkpoint_id == id &&
    client_request_authority_scope_cid(locator.request) == scope else {
    return Err(custody_lost)
  }
  locator.read_preparation_original(
    namespace_id,
    scope,
    row,
    read,
    custody_lost,
    fund,
    before_submission~,
  )
}
