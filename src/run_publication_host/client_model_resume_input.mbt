///|
/// Owned fixed input from the exact sealed waiting original. Returning it
/// does not retain the Journal Read or admit an external Model call.
pub struct ClientModelResumeInputOriginal {
  scope : @publication.BoundModelInvocationScope
  receipt : ClientModelCapturedInputReceipt
  input_binding : String
  descriptor_wire : String
  call_scope_snapshot_wire : String
  rows : ReadOnlyArray[String]
  has_evaluation_original : Bool
  evaluation : ClientSavedModelEvaluationInput?
}

///|
/// Rebind the stored Review and fixed input under the same authenticated Read
/// before passing them to the Model-specific approval and claim path.
pub fn read_client_model_resume_input(
  artifact : @checkpoint.SealedCheckpoint,
  continuation : Bytes,
  review : Bytes,
  limits : @checkpoint.WireLimits,
  at : String,
  current : () -> Bool,
  fund : (Int32, Int32, Int32) -> Bool,
  read_input : (ClientModelCapturedInputReceipt, Bytes) -> Result[
    Bytes,
    ClientCheckpointJournalIssue,
  ],
) -> Result[
  (
    @checkpoint.ModelCheckpointBinding,
    ClientModelResumeInputOriginal,
    ClientModelSavedReviewReference,
  ),
  ClientCheckpointJournalIssue,
] {
  admit_client_model_review_continuation(
    artifact,
    continuation,
    limits.max_wire_bytes,
    fund,
    at,
    current,
  ).bind(original => {
    original
    .read_fixed_input(
      () => review,
      limits.max_wire_bytes,
      fund,
      at,
      current,
      (receipt, aad) => {
        read_funded_model_captured_input(
          receipt, aad, current, fund, read_input,
        )
      },
      (snapshot, scope, receipt, _) => {
        read_client_fixed_model_input(snapshot, scope, receipt, current)
      },
    )
    .map(result => (result.0, result.3, original))
  })
}

///|
/// Borrow the exact scope and Review to authenticate an existing late answer.
/// Only the expired-answer writer can consume that proof as an expiry.
pub fn read_expired_client_model_answer_binding(
  checkpoint : ClientCheckpointJournalRecord,
  continuation : Bytes,
  review : Bytes,
  limits : @checkpoint.WireLimits,
  at : String,
  current : () -> Bool,
  fund : (Int32, Int32, Int32) -> Bool,
  read_input : (ClientModelCapturedInputReceipt, Bytes) -> Result[
    Bytes,
    ClientCheckpointJournalIssue,
  ],
) -> Result[@checkpoint.ModelCheckpointBinding, ClientCheckpointJournalIssue] {
  read_expired_client_model_review_original(
    checkpoint, continuation, review, limits, at, fund, current,
  ).bind(pair => {
    let (original, review) = pair
    original
    .captured_input()
    .bind(address => {
      let (receipt, aad) = address
      read_funded_model_captured_input(receipt, aad, current, fund, read_input).bind(bytes => {
          let artifact = checkpoint.artifact
          let scope = read_client_captured_model_input_scope(
            bytes,
            artifact.checkpoint.required_artifact_cid,
            receipt,
          )
          guard scope is Ok(scope) &&
            @checkpoint.bind_model_checkpoint(artifact, scope, review)
            is Ok(binding) &&
            current() else {
            return Err(InvalidMaterial)
          }
          Ok(binding)
        },
      )
    })
  })
}

///|
fn read_funded_model_captured_input(
  receipt : ClientModelCapturedInputReceipt,
  aad : Bytes,
  current : () -> Bool,
  fund : (Int32, Int32, Int32) -> Bool,
  read_input : (ClientModelCapturedInputReceipt, Bytes) -> Result[
    Bytes,
    ClientCheckpointJournalIssue,
  ],
) -> Result[Bytes, ClientCheckpointJournalIssue] {
  guard current() else { return Err(InvalidMaterial) }
  read_input(receipt, aad).bind(bytes => {
    let extent : @publication.PrivateEvidenceExtent = @publication.ModelInput
    let size = bytes.length()
    guard current() &&
      size > 0 &&
      size <= extent.limit() &&
      fund(size, Int32::min(size, 100000), 64) &&
      current() &&
      "sha256:" + @sha.hex(bytes) == receipt.cid &&
      @source.parse_json_bytes_preserving(bytes, {
        max_input_bytes: extent.limit(),
        max_nodes: 100000,
        max_depth: 64,
      })
      is Ok(_) else {
      return Err(InvalidMaterial)
    }
    Ok(bytes)
  })
}

///|
/// The Host borrows and authenticates the captured input on the same Read.
/// The shared owner selects its receipt, reads its scope and binds its Review.
pub fn[Input] ClientModelSavedReviewReference::read_fixed_input(
  self : Self,
  review : () -> Bytes,
  max_review_bytes : Int32,
  fund : (Int32, Int32, Int32) -> Bool,
  at : String,
  current : () -> Bool,
  read : (ClientModelCapturedInputReceipt, Bytes) -> Result[
    Bytes,
    ClientCheckpointJournalIssue,
  ],
  restore : (
    Json,
    @publication.BoundModelInvocationScope,
    ClientModelCapturedInputReceipt,
    Bytes,
  ) -> Result[Input, ClientCheckpointJournalIssue],
) -> Result[
  (
    @checkpoint.ModelCheckpointBinding,
    @publication.RunEvidenceValue,
    ClientModelCapturedInputReceipt,
    Input,
  ),
  ClientCheckpointJournalIssue,
] {
  self
  .captured_input()
  .bind(address => {
    let (receipt, aad) = address
    read(receipt, aad).bind(bytes => {
      decode_client_captured_model_input_scope(
        bytes,
        self.artifact.checkpoint.required_artifact_cid,
        receipt,
      ).bind(decoded => {
        let (snapshot, scope) = decoded
        restore(snapshot, scope, receipt, bytes).bind(input => {
          self
          .bind_review(scope, review(), max_review_bytes, fund, at, current)
          .map(pair => (pair.0, pair.1, receipt, input))
        })
      })
    })
  })
}

///|
/// Select a scope from already authenticated fixed input. This supplies only
/// the original Run and invocation identity, with no approval to enter a call.
pub fn read_client_captured_model_input_scope(
  bytes : Bytes,
  scope_cid : String,
  receipt : ClientModelCapturedInputReceipt,
) -> Result[
  @publication.BoundModelInvocationScope,
  ClientCheckpointJournalIssue,
] {
  decode_client_captured_model_input_scope(bytes, scope_cid, receipt).map(pair => {
    pair.1
  })
}

///|
/// Restore the fixed input from an authenticated captured-input holding.
/// The caller selects the exact Run and scope in its original Journal Read.
pub fn read_client_retained_model_input(
  bytes : Bytes,
  scope_cid : String,
  receipt : ClientModelCapturedInputReceipt,
  current : () -> Bool,
) -> Result[ClientModelResumeInputOriginal, ClientCheckpointJournalIssue] {
  decode_client_captured_model_input_scope(bytes, scope_cid, receipt).bind(pair => {
    let (snapshot, scope) = pair
    read_client_fixed_model_input(snapshot, scope, receipt, current)
  })
}

///|
fn decode_client_captured_model_input_scope(
  bytes : Bytes,
  scope_cid : String,
  receipt : ClientModelCapturedInputReceipt,
) -> Result[
  (Json, @publication.BoundModelInvocationScope),
  ClientCheckpointJournalIssue,
] {
  try {
    let snapshot = @json.parse(@utf8.decode(bytes), reject_duplicate_keys=true)
    let scope = @checkpoint.read_captured_model_scope(snapshot, scope_cid)
    let (run_id, definition_cid, _) = @publication.model_invocation_scope_run(
      scope,
    )
    if run_id == receipt.run_id && definition_cid == receipt.run_definition_cid {
      Ok((snapshot, scope))
    } else {
      Err(InvalidMaterial)
    }
  } catch {
    _ => Err(InvalidMaterial)
  }
}

///|
fn read_client_fixed_model_input(
  snapshot : Json,
  scope : @publication.BoundModelInvocationScope,
  receipt : ClientModelCapturedInputReceipt,
  current : () -> Bool,
) -> Result[ClientModelResumeInputOriginal, ClientCheckpointJournalIssue] {
  try {
    let input_binding = @checkpoint.model_original_text(snapshot, "binding")
    let descriptor_wire = @checkpoint.model_original_text(
      snapshot, "descriptorWire",
    )
    let call_scope_snapshot_wire = @checkpoint.model_original_text(
      snapshot, "callScopeSnapshotWire",
    )
    guard @publication.model_fixed_input_binding(scope) is Ok(expected_binding) &&
      input_binding == expected_binding &&
      !descriptor_wire.is_empty() &&
      !call_scope_snapshot_wire.is_empty() &&
      @checkpoint.model_original_field(snapshot, "rows") is Array(values) else {
      return Err(InvalidMaterial)
    }
    let rows : Array[String] = Array(capacity=values.length())
    for value in values {
      guard value is String(row) else { return Err(InvalidMaterial) }
      rows.push(row)
    }
    if !current() {
      return Err(InvalidMaterial)
    }
    Ok({
      scope,
      receipt,
      input_binding,
      descriptor_wire,
      call_scope_snapshot_wire,
      rows: ReadOnlyArray::from_array(rows),
      // Recovery recognizes the fixed-input holding even when optional
      // Evidence inside it cannot be used for disclosure.
      has_evaluation_original: snapshot is Object(fields) &&
      fields.get("evaluation") is Some(Object(_)),
      evaluation: read_client_saved_model_evaluation_input(snapshot, scope),
    })
  } catch {
    _ => Err(InvalidMaterial)
  }
}
