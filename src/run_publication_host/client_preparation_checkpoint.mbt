///|
/// A held Submission owns a pre-Run Checkpoint. The existing scoped ID
/// locator is the durable preparation record until and after Ready. It
/// cannot be selected as a Run Checkpoint or supply a synthetic RunRef.
#derive(Eq)
pub struct ClientPreparationCheckpoint {
  request : ClientRequestIdentity
  artifact : @checkpoint.SealedCheckpoint
  waiting_revision : Int64
  revision : Int64
  reviewer : @checkpoint.ReviewerAuthority
  binding : @checkpoint.ResumeBinding
  verified_wire : String?
  resume_intent : @checkpoint.ResumeIntentView?
  admitted_definition : String?
}

///|
pub fn ClientPreparationContext::waiting(
  self : Self,
  material : ClientPreparationMaterial,
  previous_revision : Int64,
) -> ClientPreparationCheckpoint? {
  guard previous_revision >= 0L &&
    previous_revision < 9007199254740991L &&
    material.artifact.checkpoint.prepare_attempt_id() == Some(self.attempt_id) &&
    client_preparation_checkpoint_id(self.reference) ==
    Some(material.artifact.checkpoint.checkpoint_id) &&
    self.request == material.request &&
    self.namespace_id == material.namespace_id &&
    self.reviewer == material.reviewer &&
    self.account.configuration_cid() == material.binding.environment_binding_cid else {
    return None
  }
  Some({
    request: self.request,
    artifact: material.artifact,
    waiting_revision: previous_revision + 1L,
    revision: 0L,
    reviewer: self.reviewer,
    binding: material.binding,
    verified_wire: None,
    resume_intent: None,
    admitted_definition: None,
  })
}

///|
pub fn ClientPreparationCheckpoint::id_key(
  self : Self,
) -> ClientJournalPhysicalKey {
  {
    namespace_name: "client_checkpoint_id_index",
    key: client_checkpoint_locator_key(
      client_request_authority_scope_cid(self.request),
      self.artifact.checkpoint.checkpoint_id,
    ),
  }
}

///|
fn ClientPreparationCheckpoint::body(
  self : Self,
  fund : (Int32, Int32, Int32) -> Bool,
) -> Bytes? {
  let resume_intent = try {
    match self.resume_intent {
      Some(intent) => Some(client_checkpoint_resume_row_body(intent))
      None => None
    }
  } catch {
    _ => return None
  }
  let emit = (writer : @encode.Writer) => {
    @encode.begin_object(writer)
    for
      (name, value) in [
        ("checkpoint", self.artifact.wire),
        ("configuration_cid", self.binding.environment_binding_cid),
        ("key_id", self.reviewer.key_id),
        ("reviewer_id", self.reviewer.reviewer_id),
      ] {
      @encode.key(writer, name)
      @encode.string_value(writer, value)
    }
    for
      (name, value) in [
        ("resume_intent", resume_intent),
        ("run_definition_cid", self.admitted_definition),
        ("verified_wire", self.verified_wire),
      ] {
      @encode.key(writer, name)
      match value {
        None => @encode.null_value(writer)
        Some(text) => @encode.string_value(writer, text)
      }
    }
    @encode.end_object(writer)
  }
  let original = try {
    let meter = @encode.measuring_writer(CLIENT_CHECKPOINT_LOCATOR_BYTES, 16, 2)
    emit(meter)
    let (bytes, nodes, depth) = @encode.finish_measurement_usage(meter)
    if !fund(bytes, nodes, depth) {
      return None
    }
    let writer = @encode.writer(bytes, nodes, depth)
    emit(writer)
    @encode.finish(writer)
  } catch {
    _ => return None
  }
  encode_client_checkpoint_locator(
    self.request,
    self.artifact,
    self.waiting_revision,
    PreparationCheckpointLocator(original),
    fund=Some(fund),
  ).to_option()
}

///|
pub fn ClientPreparationCheckpoint::mutation(
  self : Self,
  fund : (Int32, Int32, Int32) -> Bool,
) -> ClientJournalPhysicalMutation? {
  self
  .body(fund)
  .map(body => {
    target: self.id_key(),
    expected_revision: if self.revision == 0L {
      None
    } else {
      Some(self.revision - 1L)
    },
    body,
  })
}

///|
/// Only metadata is returned here. A restored answer must still pass the
/// original reviewer, Host attestation and continuation checks before use.
pub fn ClientCheckpointLocator::preparation(
  self : Self,
  row : ClientJournalPhysicalRow,
  fund : (Int32, Int32, Int32) -> Bool,
) -> ClientPreparationCheckpoint? {
  guard self.state is PreparationCheckpointLocator(original) &&
    self.waiting_revision > 0L &&
    row.revision >= 0L &&
    row.revision <= 9007199254740991L &&
    fund(row.body.length(), 16, 2) &&
    client_checkpoint_cursor(original, companion=true) is Some(cursor) &&
    @decode.closed_object(cursor, [
      "checkpoint", "configuration_cid", "key_id", "reviewer_id", "resume_intent",
      "run_definition_cid", "verified_wire",
    ])
    is Ok(obj) &&
    client_checkpoint_text(obj, "checkpoint") is Some(wire) &&
    client_checkpoint_text(obj, "configuration_cid") is Some(configuration) &&
    valid_client_request_cid(configuration) &&
    client_checkpoint_text(obj, "key_id") is Some(key_id) &&
    !key_id.is_empty() &&
    client_checkpoint_text(obj, "reviewer_id") is Some(reviewer_id) &&
    !reviewer_id.is_empty() &&
    client_checkpoint_optional_text(obj, "resume_intent") is Ok(resume_wire) &&
    client_checkpoint_optional_text(obj, "run_definition_cid") is Ok(definition) &&
    client_checkpoint_optional_text(obj, "verified_wire") is Ok(verified_wire) else {
    return None
  }
  let limits = client_checkpoint_journal_limits()
  guard fund(
      wire.length() * 3,
      wire.length().min(limits.max_nodes),
      limits.max_depth,
    ) &&
    @checkpoint.admit_checkpoint_wire(wire, limits) is Ok(artifact) &&
    artifact.checkpoint_cid == self.checkpoint_cid &&
    artifact.checkpoint.checkpoint_id == self.checkpoint_id &&
    artifact.checkpoint.subject is @checkpoint.PrepareAttempt(..) &&
    artifact.checkpoint.kind == @checkpoint.RunScope &&
    artifact.checkpoint.phase == @checkpoint.Preflight &&
    artifact.checkpoint.requirements == [@checkpoint.InvocationScopeApproved] else {
    return None
  }
  let binding : @checkpoint.ResumeBinding = {
    authorization_context_cid: client_request_authority_scope_cid(self.request),
    environment_binding_cid: configuration,
  }
  let resume_intent = match resume_wire {
    None => None
    Some(wire) => {
      guard decode_client_checkpoint_resume_row_for_state(
          wire,
          binding,
          definition is Some(_),
        )
        is Some((intent, None)) else {
        return None
      }
      Some(intent)
    }
  }
  match verified_wire {
    None if row.revision == 0L && resume_intent is None && definition is None =>
      ()
    Some(verified) => {
      guard fund(
          verified.length() * 3,
          verified.length().min(limits.max_nodes),
          limits.max_depth,
        ) &&
        @checkpoint.inspect_stored_checkpoint_decision(verified, limits)
        is Ok(decision) &&
        decision.checkpoint_cid == self.checkpoint_cid &&
        @checkpoint.stored_checkpoint_decision_reviewer(verified, limits) ==
        Ok({ key_id, reviewer_id, }) else {
        return None
      }
      match (decision.decision, decision.approval, resume_intent, definition) {
        (Rejected, None, None, None) if row.revision == 1L => ()
        (Approved, Some(_), Some(intent), None) if intent.generation ==
          row.revision - 1L => ()
        (Approved, Some(_), Some(intent), Some(cid)) if intent.generation ==
          row.revision - 2L &&
          valid_client_request_cid(cid) => ()
        _ => return None
      }
    }
    _ => return None
  }
  let record : ClientPreparationCheckpoint = {
    request: self.request,
    artifact,
    waiting_revision: self.waiting_revision,
    revision: row.revision,
    reviewer: { key_id, reviewer_id, },
    binding,
    verified_wire,
    resume_intent,
    admitted_definition: definition,
  }
  guard record.id_key().key == row.key && record.body(fund) == Some(row.body) else {
    return None
  }
  Some(record)
}
