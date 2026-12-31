///|
/// The existing private continuation and its public Checkpoint. The caller
/// reports waiting only after the original Store and Journal acknowledge it.
pub struct ClientPreparedModelWaitingMaterial {
  artifact : @checkpoint.SealedCheckpoint
  binding : @checkpoint.ModelCheckpointBinding
  review : @publication.RunEvidenceValue
  continuation : Bytes
}

///|
/// Bind a previously prepared, fixed input continuation to the same Model
/// invocation. The Store hash covers the complete original Review wire,
/// including its identity field.
pub fn prepare_client_model_waiting_material(
  scope : @publication.BoundModelInvocationScope,
  review : @publication.RunEvidenceValue,
  continuation_wire : String,
  created_at : String,
  expires_at : String,
  max_evidence_bytes : Int32,
  fund : (Int32, Int32, Int32) -> Bool,
  source_captures~ : ArrayView[String] = [],
) -> Result[
  ClientPreparedModelWaitingMaterial,
  ClientModelWaitingCheckpointIssue,
] {
  guard !continuation_wire.is_empty() &&
    max_evidence_bytes > 0 &&
    max_evidence_bytes <=
    @checkpoint.installed_checkpoint_wire_limits().max_wire_bytes &&
    source_captures.all(valid_client_request_cid) &&
    @publication.check_model_invocation_review(scope, review) is Ok(_) else {
    return Err(ForeignOriginal)
  }
  let (run_id, definition_cid, unit_id) = @publication.model_invocation_scope_run(
    scope,
  )
  let scope_cid = @publication.model_invocation_scope_cid(scope)
  let review_cid = @publication.run_evidence_value_identity(review)
  let review_wire = @publication.run_evidence_value_json(review)
  guard @scalar.admit_utf8_length(review_wire, max_evidence_bytes)
    is Ok(review_bytes) &&
    fund(review_bytes, 1, 1) else {
    return Err(Encoding(CapacityExceeded))
  }
  let review_storage_cid = "sha256:" + @sha.hex(@utf8.encode(review_wire))
  let emit = fn(writer : @encode.Writer) raise @encode.EncodeFailure {
    @encode.begin_object(writer)
    for
      (key, value) in [
        ("continuation_wire", continuation_wire),
        ("model_invocation_scope_cid", scope_cid),
        ("review_projection_cid", review_cid),
        ("review_storage_cid", review_storage_cid),
        ("run_definition_cid", definition_cid),
      ] {
      @encode.key(writer, key)
      @encode.string_value(writer, value)
    }
    if !source_captures.is_empty() {
      @encode.key(writer, "source_captures")
      @encode.begin_array(writer)
      for cid in source_captures {
        @encode.string_value(writer, cid)
      }
      @encode.end_array(writer)
    }
    @encode.key(writer, "version")
    @encode.string_value(writer, "actql-installed-model-checkpoint-storage/0.1")
    @encode.end_object(writer)
  }
  let wire = try {
    // Measure the escaped continuation before allocating and hashing the wire.
    let nodes = if source_captures.is_empty() { 16 } else { 4096 }
    let depth = if source_captures.is_empty() { 2 } else { 3 }
    let meter = @encode.measuring_writer(max_evidence_bytes, nodes, depth)
    emit(meter)
    let (bytes, observed_nodes, observed_depth) = @encode.observed_writer_usage(
      meter,
    )
    if !fund(bytes, observed_nodes, observed_depth) {
      return Err(Encoding(CapacityExceeded))
    }
    let writer = @encode.writer(max_evidence_bytes, nodes, depth)
    emit(writer)
    @utf8.encode(@encode.finish(writer))
  } catch {
    _ => return Err(Encoding(CapacityExceeded))
  }
  let limits = @checkpoint.installed_checkpoint_wire_limits()
  @checkpoint.seal_checkpoint(
    {
      checkpoint_id: model_checkpoint_id(scope_cid),
      continuation_state_cid: "sha256:" + @sha.hex(wire),
      subject: @checkpoint.RunUnit(
        run_id~,
        unit_id~,
        run_definition_cid=definition_cid,
      ),
      phase: Preflight,
      kind: ModelInvocation,
      required_artifact_cid: scope_cid,
      review_projection_cid: review_cid,
      requirements: [InvocationScopeApproved],
      reason_code: "delegated_decision_deferred",
      human_summary: "Approve fixed Model calls for Run " + run_id,
      created_at,
      expires_at,
    },
    limits,
  )
  .map_err(issue => InvalidArtifact(issue))
  .bind(artifact => {
    @checkpoint.bind_model_checkpoint(artifact, scope, review)
    .map_err(issue => ClientModelWaitingCheckpointIssue::Binding(issue))
    .map(binding => { artifact, binding, review, continuation: wire, })
  })
}

///|
/// The original waiting transaction and its Read return have separate
/// acknowledgements. Only an unknown Write can use exact Store confirmation.
pub(all) enum ClientModelWaitingReply[Projection, Attempt, Issue] {
  WaitingConfirmed(Projection)
  WaitingReadReturnPending(Projection, Issue)
  WaitingNeedsConfirmation(Attempt, Issue)
}

///|
/// A returned Read cannot undo an acknowledged waiting Write. Keep the
/// durable projection and the return failure together until the owner closes.
pub fn[Projection, Attempt, Issue] finish_client_model_waiting_reply(
  returned : Result[Projection, Issue],
  acknowledged : Projection?,
  uncertain : (Attempt, Issue)?,
) -> Result[ClientModelWaitingReply[Projection, Attempt, Issue], Issue] {
  match returned {
    Ok(projection) => Ok(WaitingConfirmed(projection))
    Err(issue) =>
      match acknowledged {
        Some(projection) => Ok(WaitingReadReturnPending(projection, issue))
        None =>
          match uncertain {
            Some((attempt, failure)) =>
              Ok(WaitingNeedsConfirmation(attempt, failure))
            None => Err(issue)
          }
      }
  }
}

///|
/// Return the known waiting state and any outstanding Read return issue.
/// The caller keeps the issue with the same cleanup owner. Only an uncertain
/// Write needs the fenced observation.
pub fn[Projection, Attempt, Issue, ReadIssue] ClientModelWaitingReply::confirm_after_return(
  self : ClientModelWaitingReply[Projection, Attempt, Issue],
  observe : (Attempt) -> Result[Projection?, ReadIssue],
) -> Result[(Projection, Issue?), Issue] {
  match self {
    WaitingConfirmed(projection) => Ok((projection, None))
    WaitingReadReturnPending(projection, issue) => Ok((projection, Some(issue)))
    WaitingNeedsConfirmation(attempt, issue) =>
      match observe(attempt) {
        Ok(Some(projection)) => Ok((projection, None))
        Ok(None) | Err(_) => Err(issue)
      }
  }
}

///|
fn model_checkpoint_id(scope_cid : String) -> String {
  "model-" + scope_cid[7:].to_owned()
}
