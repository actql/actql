///|
/// Complete existing physical checkpoint row. These admitted originals do not
/// issue custody, a signature, a resume claim or a physical cleanup receipt.
pub(all) struct ClientCheckpointJournalRecord {
  artifact : @checkpoint.SealedCheckpoint
  declared_results : Array[String]
  unknown_effects : Array[String]
  updated_at : String
  state : @checkpoint.RunStateView
  resolution_cid : String?
  verified_wire : String?
  resume_intent_id : String?
  resume_intent : @checkpoint.ResumeIntentView?
  source_read_entered_generation : Int64?
  settlement_only : Bool
  effect_ledger : Array[@effect.EffectLedgerEntry]
  binding : @checkpoint.ResumeBinding
  effect_authorization : ClientEffectCheckpointAuthorization?
}

///|
/// The Checkpoint CID, Checkpoint ID, and original admitted Run state.
pub type ClientCheckpointWaitingProjection = (
  String,
  String,
  @checkpoint.RunStateView,
)

///|
/// Borrow the existing waiting state without retaining a Journal Read.
/// A caller must confirm the Write before reporting this projection.
pub fn client_checkpoint_waiting_projection(
  record : ClientCheckpointJournalRecord,
) -> ClientCheckpointWaitingProjection {
  (
    record.artifact.checkpoint_cid,
    record.artifact.checkpoint.checkpoint_id,
    record.state,
  )
}

///|
/// The installed gate's approval inputs for the original Effect decision.
/// The Checkpoint and the decision's original authority are stored together.
#derive(Eq, Debug)
pub(all) struct ClientEffectCheckpointAuthorization {
  authorities : Array[@checkpoint.ReviewerAuthority]
  decision_subject_cid : String
  requested_claims : Array[@checkpoint.CheckpointRequirement]
  configuration_cid : String?
}

///|
#derive(Eq, Debug)
pub(all) enum ClientCheckpointJournalIssue {
  InvalidMaterial
}

///|
pub fn ClientCheckpointJournalRecord::is_unapproved_cancellation(
  self : Self,
) -> Bool {
  self.state.status == Cancelled &&
  self.resolution_cid is None &&
  self.effect_authorization is Some(_) &&
  @checkpoint.checkpoint_expired_at(self.artifact, self.updated_at) == Ok(false)
}

///|
/// An Effect left its review before claiming any physical work.
pub fn ClientCheckpointJournalRecord::is_unsent_cancelled_effect(
  self : Self,
) -> Bool {
  client_effect_run_checkpoint(self.artifact) &&
  (
    self.artifact.checkpoint.kind == @checkpoint.EffectSet ||
    (self.effect_authorization is Some(_) && self.effect_ledger.is_empty())
  ) &&
  self.state.status == @publication.Cancelled &&
  self.resume_intent_id is None &&
  self.resume_intent is None &&
  self.source_read_entered_generation is None &&
  !self.settlement_only &&
  self.unknown_effects.is_empty() &&
  self.effect_ledger.all(entry => entry.state is @effect.Prepared)
}

///|
fn ClientCheckpointJournalRecord::is_pending_target_resume(self : Self) -> Bool {
  self.artifact.checkpoint.kind == @checkpoint.ReadAccess &&
  self.effect_authorization is Some(_) &&
  self.state.status == @publication.Resuming &&
  self.resume_intent.map(intent => intent.state) ==
  Some(@checkpoint.ResumePending)
}

///|
fn client_checkpoint_journal_limits() -> @checkpoint.WireLimits {
  { max_wire_bytes: 65536, max_nodes: 4096, max_depth: 64, }
}

///|
fn checkpoint_journal_status_wire(
  state : @checkpoint.RunStateView,
  revision : Int64,
  control~ : @publication.RunControlFacts? = None,
) -> Result[String, ClientCheckpointJournalIssue] {
  checkpoint_journal_status_observation(state, revision, control~).bind(observation => {
    observation.wire(revision).map_err(_ => InvalidMaterial)
  })
}

///|
fn checkpoint_journal_status_observation(
  state : @checkpoint.RunStateView,
  revision : Int64,
  control~ : @publication.RunControlFacts? = None,
) -> Result[@publication.RunStateObservation, ClientCheckpointJournalIssue] {
  @publication.prepare_run_state_observation(
    state.wire,
    state.run_id,
    revision,
    65536,
    8192,
    64,
    control~,
  ).map_err(_ => InvalidMaterial)
}

///|
fn client_checkpoint_cursor(
  wire : String,
  companion~ : Bool = false,
) -> @decode.Cursor? {
  client_checkpoint_bytes_cursor(@utf8.encode(wire), companion)
}

///|
fn client_checkpoint_bytes_cursor(
  wire : Bytes,
  companion : Bool,
) -> @decode.Cursor? {
  let max_nodes = if companion {
    CLIENT_EFFECT_LEDGER_COMPANION_NODES
  } else {
    4096
  }
  let max_depth = if companion { 4 } else { 64 }
  @source.parse_json_bytes_preserving(wire, {
    max_input_bytes: 262144,
    max_nodes,
    max_depth,
  })
  .to_option()
  .bind(source => {
    @decode.admit(source, {
      max_nodes,
      max_depth,
      max_string_bytes: 262144,
      max_total_string_bytes: 262144,
    }).to_option()
  })
}

///|
fn client_checkpoint_optional_text(
  object : @decode.ObjectView,
  key : String,
) -> Result[String?, ClientCheckpointJournalIssue] {
  match @decode.lookup(object, key) {
    Some(value) if @decode.is_null(value) => Ok(None)
    Some(value) =>
      @decode.text(value)
      .map(value => Some(value))
      .map_err(_ => InvalidMaterial)
    None => Err(InvalidMaterial)
  }
}

///|
fn encode_client_effect_checkpoint_authorization(
  writer : @encode.Writer,
  value : ClientEffectCheckpointAuthorization,
) -> Unit raise @encode.EncodeFailure {
  @encode.begin_object(writer)
  @encode.key(writer, "authorities")
  @encode.begin_array(writer)
  for authority in value.authorities {
    @encode.begin_object(writer)
    @encode.key(writer, "key_id")
    @encode.string_value(writer, authority.key_id)
    @encode.key(writer, "reviewer_id")
    @encode.string_value(writer, authority.reviewer_id)
    @encode.end_object(writer)
  }
  @encode.end_array(writer)
  @encode.key(writer, "configuration_cid")
  match value.configuration_cid {
    Some(cid) => @encode.string_value(writer, cid)
    None => @encode.null_value(writer)
  }
  @encode.key(writer, "decision_subject_cid")
  @encode.string_value(writer, value.decision_subject_cid)
  @encode.key(writer, "requested_claims")
  @encode.begin_array(writer)
  for claim in value.requested_claims {
    @encode.string_value(
      writer,
      @checkpoint.checkpoint_requirement_token(claim),
    )
  }
  @encode.end_array(writer)
  @encode.end_object(writer)
}

///|
fn checkpoint_authorization_key(
  checkpoint : @checkpoint.SealedCheckpoint,
) -> String {
  match checkpoint.checkpoint.kind {
    @checkpoint.ModelInvocation => "model_authorization"
    _ => "effect_authorization"
  }
}

///|
fn decode_client_checkpoint_authorization(
  cursor : @decode.Cursor,
  checkpoint : @checkpoint.SealedCheckpoint,
) -> ClientEffectCheckpointAuthorization? {
  let has_reviewer = match checkpoint.checkpoint.kind {
    @checkpoint.EffectSet | @checkpoint.ModelInvocation => true
    // This is a Run's Target read. Preparation reads have their own owner.
    @checkpoint.ReadAccess =>
      checkpoint.checkpoint.subject is @checkpoint.RunUnit(..)
    _ => false
  }
  guard has_reviewer &&
    @decode.closed_object(cursor, [
      "authorities", "configuration_cid", "decision_subject_cid", "requested_claims",
    ])
    is Ok(object) &&
    client_checkpoint_text(object, "decision_subject_cid")
    is Some(decision_subject_cid) &&
    valid_client_request_cid(decision_subject_cid) &&
    client_checkpoint_optional_text(object, "configuration_cid")
    is Ok(configuration_cid) &&
    configuration_cid.map_or(true, valid_client_request_cid) &&
    @decode.lookup(object, "authorities") is Some(reviewers) &&
    @decode.elements(reviewers) is Ok(reviewers) &&
    !reviewers.is_empty() &&
    client_checkpoint_texts(object, "requested_claims") is Some(claims) else {
    return None
  }
  let authorities : Array[@checkpoint.ReviewerAuthority] = []
  for reviewer in reviewers {
    guard @decode.closed_object(reviewer, ["key_id", "reviewer_id"])
      is Ok(identity) &&
      client_checkpoint_text(identity, "key_id") is Some(key_id) &&
      client_checkpoint_text(identity, "reviewer_id") is Some(reviewer_id) &&
      !key_id.is_empty() &&
      !reviewer_id.is_empty() else {
      return None
    }
    authorities.push({ key_id, reviewer_id, })
  }
  let requested_claims : Array[@checkpoint.CheckpointRequirement] = []
  let mut prior = ""
  for name in claims {
    guard name > prior &&
      @checkpoint.parse_checkpoint_requirement(name) is Some(claim) &&
      checkpoint.checkpoint.requirements.contains(claim) else {
      return None
    }
    requested_claims.push(claim)
    prior = name
  }
  Some({
    authorities,
    decision_subject_cid,
    requested_claims,
    configuration_cid,
  })
}

///|
/// Admit the configured gate's Checkpoint body and original approval inputs
/// with the same codecs used by the durable waiting row.
pub fn admit_client_effect_checkpoint_gate(
  body : String,
  authorization : String,
  continuation : String,
  continuation_limit : Int32,
  fund_continuation : (Int32) -> Bool,
  fund : (Int32, Int32, Int32) -> Bool,
) -> Result[
  (@checkpoint.SealedCheckpoint, ClientEffectCheckpointAuthorization, Bytes),
  ClientEffectWaitingStepIssue,
] {
  admit_client_run_checkpoint_gate(
    @checkpoint.EffectSet,
    body,
    authorization,
    continuation,
    continuation_limit,
    fund_continuation,
    fund,
  )
}

///|
/// Decode a Target review separately from the Effect commit review.
pub fn admit_client_effect_target_checkpoint_gate(
  body : String,
  authorization : String,
  continuation : String,
  continuation_limit : Int32,
  fund_continuation : (Int32) -> Bool,
  fund : (Int32, Int32, Int32) -> Bool,
) -> Result[
  (@checkpoint.SealedCheckpoint, ClientEffectCheckpointAuthorization, Bytes),
  ClientEffectWaitingStepIssue,
] {
  admit_client_run_checkpoint_gate(
    @checkpoint.ReadAccess,
    body,
    authorization,
    continuation,
    continuation_limit,
    fund_continuation,
    fund,
  )
}

///|
fn admit_client_run_checkpoint_gate(
  kind : @checkpoint.CheckpointKind,
  body : String,
  authorization : String,
  continuation : String,
  continuation_limit : Int32,
  fund_continuation : (Int32) -> Bool,
  fund : (Int32, Int32, Int32) -> Bool,
) -> Result[
  (@checkpoint.SealedCheckpoint, ClientEffectCheckpointAuthorization, Bytes),
  ClientEffectWaitingStepIssue,
] {
  let limits = client_checkpoint_journal_limits()
  guard @scalar.admit_utf8_length(body, limits.max_wire_bytes) is Ok(body_bytes) &&
    @scalar.admit_utf8_length(authorization, 262144) is Ok(approval_bytes) else {
    return Err(Encoding(CapacityExceeded))
  }
  let nodes = Int32::min(body_bytes, limits.max_nodes) +
    Int32::min(approval_bytes, limits.max_nodes)
  if !fund(body_bytes + approval_bytes, nodes, limits.max_depth) {
    return Err(Encoding(CapacityExceeded))
  }
  guard @checkpoint.seal_checkpoint_body(body, limits) is Ok(checkpoint) &&
    checkpoint.checkpoint.kind == kind &&
    client_checkpoint_cursor(authorization) is Some(cursor) &&
    decode_client_checkpoint_authorization(cursor, checkpoint) is Some(gate) else {
    return Err(Waiting(InvalidMaterial))
  }
  guard @scalar.admit_utf8_length(continuation, continuation_limit)
    is Ok(extent) &&
    extent > 0 &&
    fund_continuation(extent) else {
    return Err(Encoding(CapacityExceeded))
  }
  let retained = @utf8.encode(continuation)
  guard "sha256:" + @sha.hex(retained) ==
    checkpoint.checkpoint.continuation_state_cid else {
    return Err(Waiting(InvalidMaterial))
  }
  Ok((checkpoint, gate, retained))
}

///|
fn client_checkpoint_texts(
  object : @decode.ObjectView,
  key : String,
  maximum~ : Int32 = 128,
) -> Array[String]? {
  @decode.lookup(object, key).bind(value => {
    @decode.elements(value)
    .to_option()
    .bind(values => {
      if values.length() > maximum {
        return None
      }
      let texts : Array[String] = []
      for value in values {
        match @decode.text(value) {
          Ok(text) => texts.push(text)
          Err(_) => return None
        }
      }
      Some(texts)
    })
  })
}

///|
pub fn client_checkpoint_journal_row_body(
  record : ClientCheckpointJournalRecord,
) -> Result[String, ClientCheckpointJournalIssue] {
  client_checkpoint_journal_row_body_in_format(record, false)
}

///|
/// Private physical Checkpoint body. The caller must commit the exact entry
/// originals together with the referring Run. The bundle grants no access.
pub fn client_checkpoint_journal_companion_row_body(
  record : ClientCheckpointJournalRecord,
  progress~ : ClientEffectLedgerProgress? = None,
) -> Result[String, ClientCheckpointJournalIssue] {
  client_checkpoint_journal_row_body_in_format(record, true, progress~)
}

///|
fn client_checkpoint_journal_row_body_in_format(
  record : ClientCheckpointJournalRecord,
  companion : Bool,
  progress~ : ClientEffectLedgerProgress? = None,
) -> Result[String, ClientCheckpointJournalIssue] {
  if record.declared_results.length() > 128 ||
    record.unknown_effects.length() > 128 ||
    (!companion && record.effect_ledger.length() > 128) ||
    !source_read_entry_matches(
      record.artifact,
      record.resume_intent,
      record.source_read_entered_generation,
    ) {
    return Err(InvalidMaterial)
  }
  let ledger = if companion {
    let retained = match progress {
      Some(index) if index.matches(record) &&
        physical_equal(index.entries, record.effect_ledger) => index.bundle
      Some(_) => return Err(InvalidMaterial)
      None =>
        client_effect_ledger_bundle(
          record.artifact.checkpoint_cid,
          record.effect_ledger,
        )
    }
    guard retained is Some(bundle) else { return Err(InvalidMaterial) }
    Some(bundle.wire())
  } else {
    None
  }
  try {
    let nodes = if companion {
      CLIENT_EFFECT_LEDGER_COMPANION_NODES
    } else {
      1024
    }
    let writer = @encode.writer(262144, nodes, 4)
    write_client_checkpoint_journal(record, writer, ledger)
    Ok(@encode.finish(writer))
  } catch {
    _ => Err(InvalidMaterial)
  }
}

///|
fn write_client_checkpoint_journal(
  record : ClientCheckpointJournalRecord,
  writer : @encode.Writer,
  ledger : String?,
) -> Unit raise @encode.EncodeFailure {
  @encode.begin_object(writer)
  @encode.key(writer, "authorization_context_cid")
  @encode.string_value(writer, record.binding.authorization_context_cid)
  @encode.key(writer, "checkpoint")
  @encode.string_value(writer, record.artifact.wire)
  @encode.key(writer, "declared_results")
  @encode.begin_array(writer)
  for name in record.declared_results {
    @encode.string_value(writer, name)
  }
  @encode.end_array(writer)
  if record.effect_authorization is Some(value) {
    @encode.key(writer, checkpoint_authorization_key(record.artifact))
    encode_client_effect_checkpoint_authorization(writer, value)
  }
  @encode.key(writer, "environment_binding_cid")
  @encode.string_value(writer, record.binding.environment_binding_cid)
  @encode.key(writer, "effect_ledger")
  match ledger {
    Some(bundle) => @encode.string_value(writer, bundle)
    None => {
      @encode.begin_array(writer)
      for entry in record.effect_ledger {
        @encode.string_value(writer, @effect.effect_ledger_entry_wire(entry))
      }
      @encode.end_array(writer)
    }
  }
  for
    (key, value) in [
      ("resolution_cid", record.resolution_cid),
      ("resume_intent_id", record.resume_intent_id),
      ("verified_wire", record.verified_wire),
    ] {
    @encode.key(writer, key)
    match value {
      Some(value) => @encode.string_value(writer, value)
      None => @encode.null_value(writer)
    }
  }
  @encode.key(writer, "state")
  @encode.string_value(writer, record.state.wire)
  @encode.key(writer, "resume_intent")
  match record.resume_intent {
    Some(intent) =>
      @encode.string_value(
        writer,
        encode_client_checkpoint_resume_row(
          intent,
          record.source_read_entered_generation,
        ),
      )
    None => @encode.null_value(writer)
  }
  @encode.key(writer, "settlement_only")
  @encode.bool_value(writer, record.settlement_only)
  @encode.key(writer, "unknown_effects")
  @encode.begin_array(writer)
  for effect in record.unknown_effects {
    @encode.string_value(writer, effect)
  }
  @encode.end_array(writer)
  @encode.key(writer, "updated_at")
  @encode.string_value(writer, record.updated_at)
  @encode.key(writer, "version")
  @encode.string_value(
    writer,
    if ledger is Some(_) {
      "actql-native-client-checkpoint-row-with-effect-ledger/0.1"
    } else {
      "actql-native-client-checkpoint-row/0.1"
    },
  )
  @encode.end_object(writer)
}

///|
pub fn decode_client_checkpoint_journal_row(
  wire : String,
  definition : @publication.PublicationContract,
  ledger_limits : @checkpoint.WireLimits,
  expired_review_marker~ : ((@checkpoint.SealedCheckpoint) -> Bool)? = None,
  cancelled_review~ : (() -> Bool)? = None,
) -> Result[ClientCheckpointJournalRecord, ClientCheckpointJournalIssue] {
  decode_client_checkpoint_journal_row_and_approval(
    wire,
    definition,
    ledger_limits,
    expired_review_marker~,
    cancelled_review~,
  ).map(decoded => decoded.0)
}

///|
fn decode_client_checkpoint_journal_row_and_approval(
  wire : String,
  definition : @publication.PublicationContract,
  ledger_limits : @checkpoint.WireLimits,
  expired_review_marker~ : ((@checkpoint.SealedCheckpoint) -> Bool)? = None,
  cancelled_review~ : (() -> Bool)? = None,
) -> Result[
  (ClientCheckpointJournalRecord, @checkpoint.ResumedApproval?),
  ClientCheckpointJournalIssue,
] {
  decode_client_checkpoint_journal_row_in_format(
    wire,
    definition,
    ledger_limits,
    InvalidMaterial,
    None,
    expired_review_marker~,
    cancelled_review~,
  )
}

///|
/// Read the private Checkpoint form through its original transaction. The
/// callback provides the entry immediately after the requested global head.
/// The same transition, canonical wire, ordered bundle and Definition checks
/// still run, independently of physical custody.
pub fn[E] decode_client_checkpoint_journal_companion_row(
  wire : String,
  definition : @publication.PublicationContract,
  invalid : E,
  load_entry : (String, String) -> Result[@effect.EffectLedgerEntry, E],
) -> Result[ClientCheckpointJournalRecord, E] {
  decode_client_checkpoint_journal_row_in_format(
    wire,
    definition,
    client_checkpoint_journal_limits(),
    invalid,
    Some(load_entry),
  ).map(decoded => decoded.0)
}

///|
fn[E] client_effect_checkpoint_entry_reader(
  scope : String,
  read : (String, String) -> Result[ClientJournalPhysicalRow?, E],
  fund : (Int32, Int32, Int32) -> Result[Unit, E],
  invalid : E,
) -> (String, String) -> Result[@effect.EffectLedgerEntry, E] {
  let limits = client_effect_ledger_wire_limits()
  (checkpoint, previous) => {
    let key = client_effect_ledger_entry_key(scope, checkpoint, previous)
    read(CLIENT_EFFECT_LEDGER_ENTRY_NAMESPACE, key).bind(original => {
      guard original is Some(original) &&
        original.key == key &&
        original.revision == 0L &&
        original.body.length() <= limits.max_wire_bytes else {
        return Err(invalid)
      }
      fund(original.body.length() * 3, limits.max_nodes, limits.max_depth).bind(_ => {
          match
            admit_client_effect_ledger_entry_original(original.body, scope) {
            Some(entry) => Ok(entry)
            None => Err(invalid)
          }
        },
      )
    })
  }
}

///|
fn[E] decode_client_checkpoint_journal_row_in_format(
  wire : String,
  definition : @publication.PublicationContract,
  ledger_limits : @checkpoint.WireLimits,
  invalid : E,
  load_entry : ((String, String) -> Result[@effect.EffectLedgerEntry, E])?,
  expired_review_marker~ : ((@checkpoint.SealedCheckpoint) -> Bool)? = None,
  cancelled_review~ : (() -> Bool)? = None,
) -> Result[(ClientCheckpointJournalRecord, @checkpoint.ResumedApproval?), E] {
  let companion = load_entry is Some(_)
  guard client_checkpoint_cursor(wire, companion~) is Some(cursor) &&
    @decode.closed_object(cursor, [
      "version", "checkpoint", "declared_results", "unknown_effects", "state", "updated_at",
      "authorization_context_cid", "environment_binding_cid", "resolution_cid", "verified_wire",
      "resume_intent_id", "resume_intent", "settlement_only", "effect_ledger", "effect_authorization",
      "model_authorization",
    ])
    is Ok(object) &&
    client_checkpoint_text(object, "version") ==
    Some(
      if companion {
        "actql-native-client-checkpoint-row-with-effect-ledger/0.1"
      } else {
        "actql-native-client-checkpoint-row/0.1"
      },
    ) &&
    client_checkpoint_text(object, "checkpoint") is Some(checkpoint_wire) &&
    client_checkpoint_text(object, "state") is Some(state_wire) &&
    client_checkpoint_text(object, "updated_at") is Some(updated_at) &&
    client_checkpoint_text(object, "authorization_context_cid")
    is Some(authorization_context_cid) &&
    client_checkpoint_text(object, "environment_binding_cid")
    is Some(environment_binding_cid) &&
    client_checkpoint_texts(object, "declared_results")
    is Some(declared_results) &&
    client_checkpoint_texts(object, "unknown_effects") is Some(unknown_effects) else {
    return Err(invalid)
  }
  let (bundle, ledger_wires) = if companion {
    guard client_checkpoint_text(object, "effect_ledger") is Some(wire) &&
      read_client_effect_ledger_bundle(wire) is Some(bundle) else {
      return Err(invalid)
    }
    (Some(bundle), [])
  } else {
    guard client_checkpoint_texts(object, "effect_ledger") is Some(entries) else {
      return Err(invalid)
    }
    (None, entries)
  }
  let entry_count = bundle
    .map(item => item.count)
    .unwrap_or(ledger_wires.length())
  let empty_ledger = entry_count == 0
  let configured_model = @decode.lookup(object, "model_authorization")
    is Some(_)
  let limits = if configured_model {
    @checkpoint.installed_checkpoint_wire_limits()
  } else {
    client_checkpoint_journal_limits()
  }
  let artifact = match
    @checkpoint.admit_checkpoint_wire(checkpoint_wire, limits) {
    Ok(value) if !configured_model ||
      value.checkpoint.kind == @checkpoint.ModelInvocation => value
    _ => return Err(invalid)
  }
  let state = match @checkpoint.admit_run_state_wire(state_wire, limits) {
    Ok(value) => value
    Err(_) => return Err(invalid)
  }
  let effect_authorization = match
    @decode.lookup(object, checkpoint_authorization_key(artifact)) {
    None => None
    Some(value) => {
      guard decode_client_checkpoint_authorization(value, artifact)
        is Some(authorization) else {
        return Err(invalid)
      }
      Some(authorization)
    }
  }
  let effect_set = artifact.checkpoint.kind == @checkpoint.EffectSet
  let companion_effect = companion && effect_set
  let retained_unknown_effect = companion_effect &&
    state.status == NeedsReconciliation &&
    !unknown_effects.is_empty() &&
    !empty_ledger
  let target_read = artifact.checkpoint.kind == @checkpoint.ReadAccess &&
    effect_authorization is Some(_)
  guard @publication.run_definition_run_id(definition) is Ok(run_id) &&
    artifact.checkpoint.run_id() == Some(run_id) &&
    artifact.checkpoint.run_definition_cid() ==
    Some(@publication.publication_contract_identity(definition)) &&
    state.run_id == run_id else {
    return Err(invalid)
  }
  // Refusal has its own terminal wire. The Approved decision and intact
  // ledger establish whether this was unsent or only partially applied.
  let refused_effect_revalidation = effect_set &&
    client_checkpoint_is_revalidation_failure(
      state, updated_at, declared_results, limits,
    )
  let refused_effect_capacity = effect_set &&
    effect_authorization is None &&
    state.status == Failed &&
    @checkpoint.issue_unsent_effect_capacity_run_state(
      run_id, updated_at, declared_results, limits,
    ) ==
    Ok(state_wire)
  let retained_failed_effect = companion_effect &&
    effect_authorization is None &&
    state.status == Failed &&
    !refused_effect_revalidation &&
    !refused_effect_capacity &&
    unknown_effects.is_empty() &&
    !empty_ledger
  let retained_cancelled_effect = effect_set &&
    effect_authorization is None &&
    state.status == Cancelled &&
    unknown_effects.is_empty()
  let resolution_cid = match
    client_checkpoint_optional_text(object, "resolution_cid") {
    Ok(value) => value
    Err(_) => return Err(invalid)
  }
  let verified_wire = match
    client_checkpoint_optional_text(object, "verified_wire") {
    Ok(value) => value
    Err(_) => return Err(invalid)
  }
  let resume_intent_id = match
    client_checkpoint_optional_text(object, "resume_intent_id") {
    Ok(value) => value
    Err(_) => return Err(invalid)
  }
  let (resume_intent, source_read_entered_generation) = match
    client_checkpoint_optional_text(object, "resume_intent") {
    Ok(Some(wire)) =>
      match
        decode_client_checkpoint_resume_row_for_state(
          wire,
          { authorization_context_cid, environment_binding_cid, },
          state.status == Succeeded ||
          retained_unknown_effect ||
          retained_failed_effect ||
          retained_cancelled_effect ||
          refused_effect_revalidation ||
          refused_effect_capacity ||
          (
            effect_authorization is Some(_) &&
            (
              state.status == Failed ||
              (
                (
                  artifact.checkpoint.kind == @checkpoint.ModelInvocation ||
                  target_read ||
                  companion_effect
                ) &&
                state.status == Cancelled
              ) ||
              (
                (
                  companion ||
                  artifact.checkpoint.kind == @checkpoint.ModelInvocation ||
                  target_read
                ) &&
                state.status == NeedsReconciliation
              )
            )
          ),
        ) {
        Some((intent, entered)) => (Some(intent), entered)
        None => return Err(invalid)
      }
    Ok(None) => (None, None)
    Err(_) => return Err(invalid)
  }
  guard source_read_entry_matches(
    artifact, resume_intent, source_read_entered_generation,
  ) else {
    return Err(invalid)
  }
  guard @decode.lookup(object, "settlement_only") is Some(settlement) &&
    @decode.boolean(settlement) is Ok(settlement_only) else {
    return Err(invalid)
  }
  if target_read &&
    (
      companion ||
      settlement_only ||
      !empty_ledger ||
      !unknown_effects.is_empty()
    ) {
    return Err(invalid)
  }
  if (resume_intent_id is Some(_)) != (resume_intent is Some(_)) ||
    (
      settlement_only &&
      (
        resume_intent is None ||
        resume_intent.map(value => value.state) ==
        Some(@checkpoint.ResumePending)
      )
    ) {
    return Err(invalid)
  }
  let mut approval = None
  let expected = match (resolution_cid, verified_wire) {
    (None, None) if (
        companion ||
        (
          (
            artifact.checkpoint.kind == @checkpoint.ModelInvocation ||
            target_read
          ) &&
          empty_ledger
        )
      ) &&
      state.status == Cancelled &&
      resume_intent_id is None &&
      effect_authorization is Some(_) &&
      unknown_effects.is_empty() =>
      @checkpoint.issue_waiting_exit_run_state(
        run_id, updated_at, declared_results, unknown_effects, limits,
      )
    (None, None) if resume_intent_id is None &&
      effect_authorization is Some(_) &&
      @checkpoint.checkpoint_expired_at(artifact, updated_at) == Ok(true) =>
      @checkpoint.issue_waiting_exit_run_state(
        run_id, updated_at, declared_results, unknown_effects, limits,
      )
    (None, None) if resume_intent_id is None &&
      effect_authorization is None &&
      !companion &&
      !settlement_only &&
      empty_ledger &&
      artifact.checkpoint.kind == @checkpoint.EffectSet &&
      (state.status == Cancelled || state.status == NeedsReconciliation) &&
      (
        (
          state.status == Cancelled &&
          unknown_effects.is_empty() &&
          cancelled_review is Some(confirm) &&
          confirm()
        ) ||
        (
          @checkpoint.checkpoint_expired_at(artifact, updated_at) == Ok(true) &&
          expired_review_marker is Some(original_marker) &&
          original_marker(artifact)
        )
      ) =>
      @checkpoint.issue_waiting_exit_run_state(
        run_id, updated_at, declared_results, unknown_effects, limits,
      )
    (None, None) if resume_intent_id is None => {
      let persisted = @checkpoint.confirm_checkpoint_persisted(
        artifact,
        artifact.wire,
      ).unwrap()
      @checkpoint.issue_waiting_run_state(
        persisted, updated_at, declared_results, limits,
      )
    }
    (Some(cid), Some(verified)) => {
      guard @checkpoint.inspect_stored_checkpoint_decision(verified, limits)
        is Ok(decision) &&
        decision.resolution_cid == cid &&
        decision.checkpoint_cid == artifact.checkpoint_cid else {
        return Err(invalid)
      }
      approval = decision.approval
      let cancelled_approval = if retained_cancelled_effect {
        approval is Some(_) &&
        source_read_entered_generation is None &&
        (
          companion_effect ||
          (empty_ledger && cancelled_review is Some(confirm) && confirm())
        )
      } else {
        effect_authorization is Some(_) &&
        (
          artifact.checkpoint.kind == @checkpoint.ModelInvocation ||
          target_read ||
          companion_effect
        )
      }
      match decision.decision {
        @checkpoint.Approved if resume_intent_id is Some(_) &&
          resume_intent_id ==
          @checkpoint.resume_intent_id(artifact.checkpoint_cid, cid, limits) =>
          if resume_intent.map(value => value.state) !=
            Some(@checkpoint.ResumeCompleted) {
            @checkpoint.issue_lifecycle_run_state(
              run_id,
              Resuming,
              updated_at,
              declared_results,
              limits,
            )
          } else if state.status == Cancelled &&
            cancelled_approval &&
            !settlement_only &&
            (empty_ledger || companion_effect) &&
            unknown_effects.is_empty() {
            @checkpoint.issue_waiting_exit_run_state(
              run_id,
              updated_at,
              declared_results,
              [],
              limits,
            )
          } else if state.status == NeedsReconciliation &&
            (
              artifact.checkpoint.kind == @checkpoint.ModelInvocation ||
              target_read
            ) &&
            !settlement_only &&
            empty_ledger &&
            unknown_effects.is_empty() {
            guard client_resume_reconciliation_wire(
                run_id, updated_at, declared_results, limits,
              ) ==
              Ok(state_wire) else {
              return Err(invalid)
            }
            Ok(state_wire)
          } else if retained_unknown_effect ||
            (
              state.status == NeedsReconciliation &&
              companion &&
              effect_authorization is Some(_) &&
              !unknown_effects.is_empty()
            ) {
            @checkpoint.issue_waiting_exit_run_state(
              run_id, updated_at, declared_results, unknown_effects, limits,
            )
          } else if state.status == Failed &&
            (
              effect_authorization is Some(_) ||
              refused_effect_revalidation ||
              refused_effect_capacity ||
              retained_failed_effect
            ) &&
            !settlement_only &&
            unknown_effects.is_empty() &&
            (companion || empty_ledger) {
            if refused_effect_capacity {
              guard approval is Some(original) &&
                original.claims ==
                artifact.checkpoint.requirements.map(
                  @checkpoint.checkpoint_requirement_token,
                ) else {
                return Err(invalid)
              }
              Ok(state_wire)
            } else if refused_effect_revalidation ||
              (
                (
                  artifact.checkpoint.kind == @checkpoint.ModelInvocation ||
                  (target_read && empty_ledger)
                ) &&
                client_checkpoint_is_revalidation_failure(
                  state, updated_at, declared_results, limits,
                )
              ) {
              Ok(state_wire)
            } else {
              @checkpoint.issue_lifecycle_run_state(
                run_id,
                Failed,
                updated_at,
                declared_results,
                limits,
              )
            }
          } else {
            // A completed claim is decoded only with its paired terminal
            // state. This admits durable data and grants no publication,
            // response, cleanup or send authority.
            guard state.status == Succeeded &&
              !settlement_only &&
              unknown_effects.is_empty() &&
              client_checkpoint_cursor(state_wire) is Some(cursor) &&
              @decode.open_object(cursor) is Ok(object) &&
              client_checkpoint_text(object, "updated_at") == Some(updated_at) &&
              @decode.lookup(object, "result_availability") is Some(results) &&
              @decode.open_object(results) is Ok(results) &&
              @decode.object_view_map_geometry(results).1 ==
              declared_results.length() &&
              declared_results
              .iter()
              .all(name => @decode.lookup(results, name) is Some(_)) else {
              return Err(invalid)
            }
            Ok(state.wire)
          }
        @checkpoint.Rejected if resume_intent_id is None =>
          @checkpoint.issue_waiting_exit_run_state(
            run_id, updated_at, declared_results, unknown_effects, limits,
          )
        _ => return Err(invalid)
      }
    }
    _ => return Err(invalid)
  }
  if expected != Ok(state_wire) {
    return Err(invalid)
  }
  let (effect_ledger, heads) = match
    read_client_effect_ledger_history(
      artifact.checkpoint_cid,
      bundle,
      entry_count,
      Some(artifact.checkpoint.required_artifact_cid),
      (index, previous) => {
        match load_entry {
          Some(load) => load(artifact.checkpoint_cid, previous)
          None =>
            @effect.admit_effect_ledger_entry(
              ledger_wires[index],
              ledger_limits.max_wire_bytes,
              ledger_limits.max_nodes,
              ledger_limits.max_depth,
            ).map_err(_ => invalid)
        }
      },
      invalid,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  if companion_effect &&
    state.status == Cancelled &&
    resume_intent.map(value => value.state) == Some(@checkpoint.ResumeCompleted) &&
    !effect_ledger.all(entry => entry.state is @effect.Prepared) {
    return Err(invalid)
  }
  if refused_effect_capacity &&
    (
      source_read_entered_generation is Some(_) ||
      !effect_ledger.all(entry => entry.state is @effect.Prepared)
    ) {
    return Err(invalid)
  }
  if refused_effect_revalidation &&
    !effect_ledger.all(entry => entry.state is @effect.Prepared) {
    guard (
        effect_authorization is Some(_) ||
        (companion_effect && approval is Some(_))
      ) &&
      effect_is_partially_applied(heads.iter().map(item => item.1).collect()) else {
      return Err(invalid)
    }
  }
  if (state.status == Failed || state.status == NeedsReconciliation) &&
    resume_intent.map(value => value.state) == Some(@checkpoint.ResumeCompleted) {
    let uncertain = heads
      .iter()
      .any(entry => {
        match entry.1.state {
          @effect.Dispatching | @effect.Unknown => true
          _ => false
        }
      })
    match state.status {
      NeedsReconciliation if artifact.checkpoint.kind !=
        @checkpoint.ModelInvocation &&
        !target_read &&
        !uncertain => return Err(invalid)
      Failed if retained_failed_effect &&
        !heads.iter().any(entry => entry.1.state is @effect.Failed) =>
        return Err(invalid)
      Failed if !effect_ledger.all(entry => entry.state is @effect.Prepared) &&
        (!companion || uncertain) => return Err(invalid)
      _ => ()
    }
  }
  if !effect_ledger.is_empty() {
    match resume_intent.map(value => value.state) {
      Some(@checkpoint.ResumeClaimed | @checkpoint.ResumeCompleted) => ()
      _ if companion &&
        effect_ledger.all(entry => entry.state is @effect.Prepared) => ()
      _ => return Err(invalid)
    }
  }
  let record : ClientCheckpointJournalRecord = {
    artifact,
    declared_results,
    unknown_effects,
    state,
    updated_at,
    resolution_cid,
    verified_wire,
    resume_intent_id,
    resume_intent,
    source_read_entered_generation,
    settlement_only,
    effect_ledger,
    binding: { authorization_context_cid, environment_binding_cid, },
    effect_authorization,
  }
  guard client_checkpoint_cursor(
      @publication.publication_contract_json(definition),
    )
    is Some(definition_cursor) &&
    @decode.open_object(definition_cursor) is Ok(definition_object) &&
    client_checkpoint_text(definition_object, "authorization_context_cid") ==
    Some(authorization_context_cid) else {
    return Err(invalid)
  }
  if @checkpoint.decide_resume_claim(
      {
        state: ResumePending,
        generation: 0L,
        claimant: "",
        lease_expires_ms: 0L,
      },
      "binding-validation",
      0L,
      1L,
      record.binding,
      record.binding,
    )
    is Err(_) {
    return Err(invalid)
  }
  if @checkpoint.issue_waiting_exit_run_state(
      run_id, updated_at, declared_results, unknown_effects, limits,
    )
    is Err(_) {
    return Err(invalid)
  }
  // Re-encoding recomputes the complete ordered bundle, including every
  // intermediate identity. No loaded head is exposed before exact equality.
  match client_checkpoint_journal_row_body_in_format(record, companion) {
    Ok(expected) if expected == wire => Ok((record, approval))
    _ => Err(invalid)
  }
}

///|
fn client_checkpoint_is_revalidation_failure(
  state : @checkpoint.RunStateView,
  updated_at : String,
  declared_results : Array[String],
  limits : @checkpoint.WireLimits,
) -> Bool {
  state.status == Failed &&
  @checkpoint.issue_revalidation_failed_run_state(
    state.run_id,
    updated_at,
    declared_results,
    [],
    limits,
  ) ==
  Ok(state.wire)
}

///|
pub fn client_checkpoint_resume_row_body(
  intent : @checkpoint.ResumeIntentView,
) -> String raise @encode.EncodeFailure {
  encode_client_checkpoint_resume_row(intent, None)
}

///|
fn encode_client_checkpoint_resume_row(
  intent : @checkpoint.ResumeIntentView,
  entered : Int64?,
) -> String raise @encode.EncodeFailure {
  let writer = @encode.writer(4096, 16, 2)
  @encode.begin_object(writer)
  for
    (key, value) in [
      ("claimant", intent.claimant),
      ("generation", intent.generation.to_string()),
      ("lease_expires_ms", intent.lease_expires_ms.to_string()),
    ] {
    @encode.key(writer, key)
    @encode.string_value(writer, value)
  }
  if entered is Some(generation) {
    @encode.key(writer, "source_read_entered_generation")
    @encode.string_value(writer, generation.to_string())
  }
  @encode.key(writer, "state")
  @encode.string_value(
    writer,
    match intent.state {
      ResumePending => "pending"
      ResumeClaimed => "claimed"
      ResumeCompleted => "completed"
    },
  )
  @encode.end_object(writer)
  @encode.finish(writer)
}

///|
pub fn decode_client_checkpoint_resume_row(
  wire : String,
  binding : @checkpoint.ResumeBinding,
) -> @checkpoint.ResumeIntentView? {
  match decode_client_checkpoint_resume_row_for_state(wire, binding, false) {
    Some((intent, None)) => Some(intent)
    _ => None
  }
}

///|
fn decode_client_checkpoint_resume_row_for_state(
  wire : String,
  binding : @checkpoint.ResumeBinding,
  completed : Bool,
) -> (@checkpoint.ResumeIntentView, Int64?)? {
  guard client_checkpoint_cursor(wire) is Some(cursor) &&
    @decode.open_object(cursor) is Ok(object) &&
    client_checkpoint_text(object, "claimant") is Some(claimant) &&
    client_checkpoint_text(object, "generation") is Some(generation_text) &&
    client_checkpoint_text(object, "lease_expires_ms") is Some(expires_text) &&
    client_checkpoint_text(object, "state") is Some(state_text) else {
    return None
  }
  try {
    let generation = @string.parse_int64(generation_text)
    let lease_expires_ms = @string.parse_int64(expires_text)
    if generation.to_string() != generation_text ||
      lease_expires_ms.to_string() != expires_text {
      return None
    }
    let state = match state_text {
      "pending" if !completed &&
        generation == 0L &&
        claimant == "" &&
        lease_expires_ms == 0L => @checkpoint.ResumePending
      "claimed" | "completed" if (state_text == "completed") == completed &&
        generation > 0L &&
        generation < 9223372036854775807L &&
        lease_expires_ms > 0L &&
        lease_expires_ms <= 9007199254740991L => {
        // Use the common Owner and the original retained binding for
        // claimant validation, without granting another claim on restore.
        if @checkpoint.decide_resume_claim(
            {
              state: ResumePending,
              generation: 0L,
              claimant: "",
              lease_expires_ms: 0L,
            },
            claimant,
            0L,
            1L,
            binding,
            binding,
          )
          is Err(_) {
          return None
        }
        if completed {
          @checkpoint.ResumeCompleted
        } else {
          @checkpoint.ResumeClaimed
        }
      }
      _ => return None
    }
    let view : @checkpoint.ResumeIntentView = {
      state,
      generation,
      claimant,
      lease_expires_ms,
    }
    let entered = match
      @decode.lookup(object, "source_read_entered_generation") {
      None => None
      Some(value) => {
        guard @decode.text(value) is Ok(text) &&
          @string.parse_int64(text) == generation &&
          generation > 0L &&
          state != @checkpoint.ResumePending else {
          return None
        }
        Some(generation)
      }
    }
    // Canonical replay also rejects unknown fields and trailing material.
    if encode_client_checkpoint_resume_row(view, entered) != wire {
      return None
    }
    Some((view, entered))
  } catch {
    _ => None
  }
}

///|
fn source_read_entry_matches(
  artifact : @checkpoint.SealedCheckpoint,
  intent : @checkpoint.ResumeIntentView?,
  entered : Int64?,
) -> Bool {
  guard entered is Some(generation) else { return true }
  (
    source_read_identity_matches(artifact) ||
    (
      artifact.checkpoint.kind == @checkpoint.ReadAccess &&
      client_effect_run_checkpoint(artifact)
    )
  ) &&
  intent is Some(intent) &&
  intent.state != @checkpoint.ResumePending &&
  generation > 0L &&
  generation == intent.generation
}

///|
fn client_checkpoint_ledger_head(
  entries : Array[@effect.EffectLedgerEntry],
  locator_cid : String,
) -> @effect.EffectLedgerEntry? {
  let mut head = None
  for entry in entries {
    if @effect.effect_ledger_entry_locator_cid(entry) == locator_cid {
      head = Some(entry)
    }
  }
  head
}

///|
fn client_checkpoint_text(object : @decode.ObjectView, key : String) -> String? {
  @decode.lookup(object, key).bind(value => @decode.text(value).to_option())
}

///|
// Subordinate locator in the same Journal. Neither this key nor its DATA body
// authenticates an epoch, grants RunRead or supplies approval/continuation.
pub fn client_checkpoint_locator_key(scope : String, id : String) -> String {
  @sha.hex(@utf8.encode(scope + "\u{0000}" + id))
}

///|
pub const CLIENT_CHECKPOINT_LOCATOR_BYTES : Int32 = 262144

///|
pub(all) enum ClientCheckpointLocatorState {
  ActiveCheckpointLocator
  CheckpointArchiveReference(String)
  // Preparations have no Run row. The Submission pins this original.
  PreparationCheckpointLocator(String)
}

///|
pub struct ClientCheckpointLocator {
  request : ClientRequestIdentity
  checkpoint_id : String
  checkpoint_cid : String
  waiting_revision : Int64
  state : ClientCheckpointLocatorState
}

///|
pub(all) enum ClientCheckpointLocatorIssue {
  InvalidCheckpointLocator
  CheckpointLocatorCapacityExceeded
}

///|
pub fn client_checkpoint_locator_body(
  request : ClientRequestIdentity,
  checkpoint : @checkpoint.SealedCheckpoint,
  waiting_revision : Int64,
) -> Result[Bytes, ClientCheckpointJournalIssue] {
  encode_client_checkpoint_locator(
    request,
    checkpoint,
    waiting_revision,
    ActiveCheckpointLocator,
  ).map_err(_ => InvalidMaterial)
}

///|
fn encode_client_checkpoint_locator(
  request : ClientRequestIdentity,
  checkpoint : @checkpoint.SealedCheckpoint,
  waiting_revision : Int64,
  state : ClientCheckpointLocatorState,
  fund~ : ((Int32, Int32, Int32) -> Bool)? = None,
) -> Result[Bytes, ClientCheckpointLocatorIssue] {
  if waiting_revision < 0L {
    return Err(InvalidCheckpointLocator)
  }
  let request_wire = match client_request_identity_record_wire(request) {
    Ok(value) => value
    Err(_) => return Err(InvalidCheckpointLocator)
  }
  try {
    let capacity = match fund {
      Some(reserve) => {
        if !reserve(0, 16, 4) {
          return Err(CheckpointLocatorCapacityExceeded)
        }
        let measure = @encode.measuring_writer(
          CLIENT_CHECKPOINT_LOCATOR_BYTES,
          16,
          4,
        )
        write_client_checkpoint_locator(
          measure, request_wire, checkpoint, waiting_revision, state,
        )
        let (bytes, nodes, depth) = @encode.finish_measurement_usage(measure)
        if !reserve(bytes, nodes, depth) {
          return Err(CheckpointLocatorCapacityExceeded)
        }
        bytes
      }
      None => CLIENT_CHECKPOINT_LOCATOR_BYTES
    }
    let writer = @encode.writer(capacity, 16, 4)
    write_client_checkpoint_locator(
      writer, request_wire, checkpoint, waiting_revision, state,
    )
    Ok(@utf8.encode(@encode.finish(writer)))
  } catch {
    @encode.OutputLimit => Err(CheckpointLocatorCapacityExceeded)
    _ => Err(InvalidCheckpointLocator)
  }
}

///|
fn write_client_checkpoint_locator(
  writer : @encode.Writer,
  request_wire : String,
  checkpoint : @checkpoint.SealedCheckpoint,
  waiting_revision : Int64,
  state : ClientCheckpointLocatorState,
) -> Unit raise @encode.EncodeFailure {
  @encode.begin_object(writer)
  if state is CheckpointArchiveReference(cid) {
    @encode.key(writer, "archive_cid")
    @encode.string_value(writer, cid)
  }
  let status = match state {
    ActiveCheckpointLocator => "current"
    PreparationCheckpointLocator(_) => "preparation"
    CheckpointArchiveReference(_) => "archived"
  }
  @encode.key(writer, "checkpoint_cid")
  @encode.string_value(writer, checkpoint.checkpoint_cid)
  @encode.key(writer, "checkpoint_id")
  @encode.string_value(writer, checkpoint.checkpoint.checkpoint_id)
  if state is PreparationCheckpointLocator(original) {
    @encode.key(writer, "preparation_checkpoint")
    @encode.string_value(writer, original)
  }
  @encode.key(writer, "request")
  @encode.string_value(writer, request_wire)
  @encode.key(writer, "state")
  @encode.string_value(writer, status)
  @encode.key(writer, "waiting_revision")
  @encode.string_value(writer, waiting_revision.to_string())
  @encode.end_object(writer)
}

///|
pub fn decode_client_checkpoint_locator(
  row : ClientJournalPhysicalRow,
) -> Result[ClientCheckpointLocator, ClientCheckpointJournalIssue] {
  guard client_checkpoint_bytes_cursor(row.body, true) is Some(cursor) &&
    @decode.closed_object(cursor, [
      "archive_cid", "checkpoint_cid", "checkpoint_id", "preparation_checkpoint",
      "request", "state", "waiting_revision",
    ])
    is Ok(object) else {
    return Err(InvalidMaterial)
  }
  guard client_checkpoint_text(object, "request") is Some(wire) &&
    admit_client_request_identity_record_wire(wire) is Ok(request) &&
    client_checkpoint_text(object, "checkpoint_id") is Some(id) &&
    client_checkpoint_text(object, "checkpoint_cid") is Some(cid) &&
    client_checkpoint_text(object, "waiting_revision") is Some(revision) &&
    valid_client_request_cid(cid) &&
    row.key ==
    client_checkpoint_locator_key(
      client_request_authority_scope_cid(request),
      id,
    ) else {
    return Err(InvalidMaterial)
  }
  let waiting_revision = @string.parse_int64(revision) catch {
    _ => return Err(InvalidMaterial)
  }
  if waiting_revision < 0L || waiting_revision.to_string() != revision {
    return Err(InvalidMaterial)
  }
  let state = match
    (
      client_checkpoint_text(object, "state"),
      row.revision,
      @decode.lookup(object, "preparation_checkpoint"),
      @decode.lookup(object, "archive_cid"),
    ) {
    (Some("preparation"), version, Some(value), None) if version >= 0L => {
      guard @decode.text(value) is Ok(wire) && !wire.is_empty() else {
        return Err(InvalidMaterial)
      }
      PreparationCheckpointLocator(wire)
    }
    (Some("current"), 0L, None, None) => ActiveCheckpointLocator
    (Some("archived"), 1L, None, Some(value)) => {
      guard @decode.text(value) is Ok(cid) && valid_client_request_cid(cid) else {
        return Err(InvalidMaterial)
      }
      CheckpointArchiveReference(cid)
    }
    _ => return Err(InvalidMaterial)
  }
  Ok({
    request,
    checkpoint_id: id,
    checkpoint_cid: cid,
    waiting_revision,
    state,
  })
}

///|
pub fn ClientCheckpointLocator::is_archived(self : Self) -> Bool {
  self.state is CheckpointArchiveReference(_)
}

///|
let client_checkpoint_archive_namespace = "client_run_checkpoint_archives"

///|
fn client_checkpoint_archive_key(
  request : ClientRequestIdentity,
  checkpoint_id : String,
) -> String {
  client_request_scope_cid(request) +
  ":" +
  client_checkpoint_locator_key(
    client_request_authority_scope_cid(request),
    checkpoint_id,
  )
}

///|
/// The Control locator and immutable Run archive replace the live Checkpoint
/// in the same Journal Write. Archive bytes are the existing Checkpoint wire.
fn prepare_client_checkpoint_archive(
  locator : ClientJournalPhysicalRow,
  request : ClientRequestIdentity,
  checkpoint : @checkpoint.SealedCheckpoint,
  waiting_revision : Int64,
  wire : String,
  fund : (Int32, Int32, Int32) -> Bool,
  archive_retained~ : Bool = false,
) -> Result[
  (ClientJournalPhysicalMutation, ClientJournalPhysicalMutation),
  ClientCheckpointLocatorIssue,
] {
  guard @scalar.admit_utf8_length(wire, CLIENT_CHECKPOINT_LOCATOR_BYTES)
    is Ok(bytes) &&
    bytes > 0 else {
    return Err(InvalidCheckpointLocator)
  }
  guard fund(bytes, 1, 1) else { return Err(CheckpointLocatorCapacityExceeded) }
  let body = @utf8.encode(wire)
  let cid = "sha256:" + @sha.hex(body)
  let location = match
    encode_client_checkpoint_locator(
      request,
      checkpoint,
      waiting_revision,
      CheckpointArchiveReference(cid),
      fund=Some((bytes, nodes, depth) => {
        fund(
          if archive_retained {
            bytes
          } else {
            bytes + body.length()
          },
          nodes,
          depth,
        )
      }),
    ) {
    Ok(location) => location
    Err(issue) => return Err(issue)
  }
  Ok(
    (
      {
        target: {
          namespace_name: "client_checkpoint_id_index",
          key: locator.key,
        },
        expected_revision: Some(locator.revision),
        body: location,
      },
      {
        target: {
          namespace_name: client_checkpoint_archive_namespace,
          key: client_checkpoint_archive_key(
            request,
            checkpoint.checkpoint.checkpoint_id,
          ),
        },
        expected_revision: None,
        body,
      },
    ),
  )
}

///|
/// The reference requires its exact immutable Run row in the current Journal Read.
pub fn[E] read_client_checkpoint_archive(
  location : ClientCheckpointLocator,
  read : (String, String) -> Result[ClientJournalPhysicalRow?, E],
  fund : (Int32, Int32, Int32) -> Result[Unit, E],
  custody_lost : E,
) -> Result[String, E] {
  match location.state {
    CheckpointArchiveReference(cid) => {
      let key = client_checkpoint_archive_key(
        location.request,
        location.checkpoint_id,
      )
      match read(client_checkpoint_archive_namespace, key) {
        Err(issue) => Err(issue)
        Ok(Some(row)) if row.key == key &&
          row.revision == 0L &&
          row.body.length() > 0 &&
          row.body.length() <= CLIENT_CHECKPOINT_LOCATOR_BYTES => {
          match fund(row.body.length(), 1, 1) {
            Err(issue) => return Err(issue)
            Ok(_) => ()
          }
          guard "sha256:" + @sha.hex(row.body) == cid else {
            return Err(custody_lost)
          }
          let wire = @utf8.decode(row.body) catch {
            _ => return Err(custody_lost)
          }
          Ok(wire)
        }
        Ok(_) => Err(custody_lost)
      }
    }
    ActiveCheckpointLocator | PreparationCheckpointLocator(_) =>
      Err(custody_lost)
  }
}

///|
/// Admission compares the original bytes and rejects a locator issued for a
/// later Run revision than the current physical owner.
pub fn ClientCheckpointLocator::matches_active(
  self : Self,
  body : Bytes,
  request : ClientRequestIdentity,
  checkpoint : @checkpoint.SealedCheckpoint,
  run_revision : Int64,
) -> Bool {
  self.state is ActiveCheckpointLocator &&
  self.waiting_revision <= run_revision &&
  client_checkpoint_locator_body(request, checkpoint, self.waiting_revision) ==
  Ok(body)
}
