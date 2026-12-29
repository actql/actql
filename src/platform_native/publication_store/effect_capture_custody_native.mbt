///|
// The same Store transaction, encryption, reservation and cleanup path serves
// separately admitted Preview and computation custody. Only the typed factories
// below supply scope/body facts; this internal owner grants no execution rights.
priv struct PrivateEffectEvidenceCustody {
  store : Store
  crypto : @signature.Library
  key : Bytes
  mut envelope : Bytes
  reservation_bytes : Int64
  reservation_objects : Int64
  preparation : PrivateEvidencePreparation?
  terminal : Bytes
  capacity_key : String
  table : String
  holding : String
  kind : String
  semantic_cid : String
  mut wire : String
  step_prefix : String
  mut transaction_uncertain : Bool
}

///|
fn prepare_private_effect_custody(
  store : Store,
  holding : String,
  kind : String,
  semantic_cid : String,
  wire : String,
  table : String,
  step_prefix : String,
  terminal : String,
  crypto : @signature.Library,
  key : Bytes,
) -> Result[PrivateEffectEvidenceCustody, NativePublicationStoreIssue] {
  if store.closed {
    return Err(Closed)
  }
  if store.retiring {
    return Err(CleanupPending)
  }
  let owned_key = key[:].to_owned()
  let envelope = match
    crypto.seal_private_evidence(
      owned_key,
      kind,
      semantic_cid,
      @utf8.encode(wire),
    ) {
    Ok(value) => value
    Err(issue) => return Err(PrivateEvidence(issue))
  }
  if envelope.length() > store.max_record_bytes {
    guard table == "effect_capture_custody" &&
      store.max_record_bytes >= effect_capture_parts_reference_bytes &&
      envelope.length() <= effect_capture_max_envelope_bytes() else {
      return Err(InvalidConfiguration)
    }
  }
  Ok({
    store,
    crypto,
    key: owned_key,
    envelope,
    reservation_bytes: envelope.length().to_int64(),
    reservation_objects: 1L,
    preparation: None,
    terminal: @utf8.encode(terminal),
    capacity_key: step_prefix + ":" + holding,
    table,
    holding,
    kind,
    semantic_cid,
    wire,
    step_prefix,
    transaction_uncertain: false,
  })
}

///|
fn PrivateEffectEvidenceCustody::same_binding(
  self : PrivateEffectEvidenceCustody,
  other : PrivateEffectEvidenceCustody,
) -> Bool {
  physical_equal(self.store, other.store) &&
  self.key == other.key &&
  self.table == other.table &&
  self.holding == other.holding &&
  self.kind == other.kind &&
  self.semantic_cid == other.semantic_cid &&
  self.wire == other.wire
}

///|
/// Independent encrypted computation capture, issued by the evidence Owner.
struct EffectCaptureCustody {
  private_custody : PrivateEffectEvidenceCustody
  binding : @publication.EffectCaptureHoldingBinding
  result_generations : Array[String]
}

///|
pub fn Store::effect_capture_custody_construction(
  self : Store,
  wire : String,
) -> PrivateEvidenceCustodyConstruction? {
  guard !self.closed &&
    !self.retiring &&
    private_evidence_custody_wire_construction(wire) is Some(layout) else {
    return None
  }
  if layout.envelope_bytes <= self.max_record_bytes {
    Some(layout)
  } else if self.max_record_bytes >= effect_capture_parts_reference_bytes {
    Some(effect_capture_parts_construction(layout, layout.envelope_bytes))
  } else {
    None
  }
}

///|
/// Fund the exact ciphertext extent and authenticate its body in one Store
/// Read. The continued Run supplies its semantic identity, never the row key.
pub fn[Issue] Store::observe_effect_capture(
  self : Store,
  definition : @publication.PublicationContract,
  semantic_cid : String,
  crypto : @signature.Library,
  fund : (PrivateEvidenceCustodyConstruction) -> Result[Bytes, Issue],
  entry : NativePublicationReadEntry,
) -> Result[Result[String, Issue], NativePublicationStoreIssue] {
  entry.with_read(self, read => {
    guard @publication.effect_computation_record_holding_cid(
        definition,
        self.authority_cid,
      )
      is Some(holding) else {
      return Err(InvalidConfiguration)
    }
    let header = match
      read.rows.observe_body_extent("effect_capture_custody", holding) {
      Ok(value) => value
      Err(issue) => return Err(Database(issue))
    }
    guard header.revision == 0L &&
      header.body_bytes <= self.max_record_bytes.to_int64() else {
      return Err(RecoveryRequired)
    }
    let (layout, original_wire_bound) = if header.body_bytes ==
      effect_capture_parts_reference_bytes.to_int64() {
      let row = match
        read.rows.read_exact_body_extent(
          "effect_capture_custody", holding, header,
        ) {
        Ok(value) => value
        Err(issue) => return Err(Database(issue))
      }
      guard EffectCaptureRecordParts::decode(row.body, self.max_record_bytes)
        is Ok(Some(parts)) &&
        private_evidence_envelope_construction(parts.reference.bytes.to_int64())
        is Some(layout) else {
        return Err(RecoveryRequired)
      }
      (
        effect_capture_parts_construction(layout, parts.reference.bytes),
        parts.reference.bytes.to_int64(),
      )
    } else {
      guard private_evidence_envelope_construction(header.body_bytes)
        is Some(layout) else {
        return Err(RecoveryRequired)
      }
      (layout, header.body_bytes)
    }
    let retained = {
      ..layout.retained,
      // The returned UTF16 wire survives the cipher workspace. The observed
      // envelope dominates the UTF8 plaintext's byte and UTF16 unit counts.
      owned_utf16_units: layout.retained.owned_utf16_units + original_wire_bound,
    }
    let key = match fund({ ..layout, retained, }) {
      Ok(value) => value
      Err(issue) => return Ok(Err(issue))
    }
    self
    .read_private_evidence_wire_at_extent(
      "effect_capture_custody",
      holding,
      header,
      "effect_capture",
      semantic_cid,
      crypto,
      key,
      read.rows,
    )
    .map(wire => Ok(wire))
  })
}

///|
fn Store::read_private_evidence_wire_at_extent(
  self : Store,
  table : String,
  holding : String,
  header : @sqlite.NativeJournalHeader,
  kind : String,
  semantic_cid : String,
  crypto : @signature.Library,
  key : Bytes,
  store_read : @sqlite.NativeStoreRead,
  projection_cid~ : String? = None,
) -> Result[String, NativePublicationStoreIssue] {
  self.inspect_private_evidence_wire_at_extent(
    table,
    holding,
    header,
    kind,
    semantic_cid,
    crypto,
    key,
    wire => Ok(wire),
    store_read,
    projection_cid~,
  )
}

///|
fn[T] Store::inspect_private_evidence_wire_at_extent(
  self : Store,
  table : String,
  holding : String,
  header : @sqlite.NativeJournalHeader,
  kind : String,
  semantic_cid : String,
  crypto : @signature.Library,
  key : Bytes,
  consume : (String) -> Result[T, NativePublicationStoreIssue],
  store_read : @sqlite.NativeStoreRead,
  projection_cid~ : String? = None,
) -> Result[T, NativePublicationStoreIssue] {
  self
  .read_private_evidence_bytes_at_extent(
    table,
    holding,
    header,
    kind,
    semantic_cid,
    crypto,
    key,
    store_read,
    projection_cid~,
  )
  .bind(plain => {
    let wire = @utf8.decode(plain) catch { _ => return Err(StateCollision) }
    consume(wire)
  })
}

///|
fn Store::read_private_evidence_bytes_at_extent(
  self : Store,
  table : String,
  holding : String,
  header : @sqlite.NativeJournalHeader,
  kind : String,
  semantic_cid : String,
  crypto : @signature.Library,
  key : Bytes,
  store_read : @sqlite.NativeStoreRead,
  projection_cid~ : String? = None,
) -> Result[Bytes, NativePublicationStoreIssue] {
  match require_store_open(self) {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  let row = match store_read.read_exact_body_extent(table, holding, header) {
    Ok(value) => value
    Err(issue) => return Err(Database(issue))
  }
  let envelope = if table == "effect_capture_custody" {
    match EffectCaptureRecordParts::decode(row.body, self.max_record_bytes) {
      Ok(None) => row.body
      Ok(Some(parts)) =>
        match parts.read(store_read, holding) {
          Ok(value) => value
          Err(issue) => return Err(issue)
        }
      Err(issue) => return Err(issue)
    }
  } else {
    row.body
  }
  let plain = match
    crypto.open_private_evidence(key, kind, semantic_cid, envelope) {
    Ok(value) => value
    Err(issue) => return Err(PrivateEvidence(issue))
  }
  if projection_cid is Some(expected) && "sha256:" + @sha.hex(plain) != expected {
    return Err(StateCollision)
  }
  Ok(plain)
}

///|
pub fn Store::prepare_effect_capture_custody(
  self : Store,
  binding : @publication.EffectCaptureHoldingBinding,
  crypto : @signature.Library,
  key : Bytes,
) -> Result[EffectCaptureCustody, NativePublicationStoreIssue] {
  self.with_read(fn(_) {
    self.prepare_effect_capture_custody_in_scope(binding, crypto, key)
  })
}

///|
fn Store::prepare_effect_capture_custody_in_scope(
  self : Store,
  binding : @publication.EffectCaptureHoldingBinding,
  crypto : @signature.Library,
  key : Bytes,
) -> Result[EffectCaptureCustody, NativePublicationStoreIssue] {
  match require_store_open(self) {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  if self.closed {
    return Err(Closed)
  }
  if @publication.effect_capture_holding_authority(binding) !=
    self.authority_cid {
    return Err(StateCollision)
  }
  let captured = @publication.effect_capture_holding_contract(binding)
  let cid = @publication.publication_contract_identity(captured)
  let terminal = "{\"cleanup_complete\":true,\"captured_run_cid\":\"" +
    cid +
    "\",\"version\":\"actql-native-effect-capture-custody/0.1\"}"
  prepare_private_effect_custody(
    self,
    @publication.effect_capture_holding_identity(binding),
    "effect_capture",
    cid,
    @publication.publication_contract_json(captured),
    "effect_capture_custody",
    "effect-capture",
    terminal,
    crypto,
    key,
  ).map(private_custody => { private_custody, binding, result_generations: [], })
}

///|
/// Use the caller's Write admitted by require_borrowed_journal_write.
/// Retain the custody before the first persistent action.
pub fn Store::save_effect_capture_in_journal_write(
  self : Self,
  write : @sqlite.NativeStoreWrite,
  binding : @publication.EffectCaptureHoldingBinding,
  crypto : @signature.Library,
  key : Bytes,
  retain : (EffectCaptureCustody) -> Unit,
  results~ : Array[
    (
      @publication.CapturedResultSnapshot,
      @publication.PublicationContract,
      String,
    ),
  ] = [],
  journal_owner~ : (String, String)? = None,
  direct_owner~ : @run_host.ClientDirectEffectLedgerPlan? = None,
) -> Result[Unit, NativePublicationStoreIssue] {
  let owner : EffectResultJournalOwner? = match (journal_owner, direct_owner) {
    (Some((run_key, checkpoint)), None) =>
      Some({ run_key, capture: CheckpointCapture(checkpoint), })
    (None, Some(plan)) => {
      guard @publication.publication_contract_identity(
          plan.publication_definition(),
        ) ==
        @publication.effect_capture_holding_run_definition_cid(binding) else {
        return Err(StateCollision)
      }
      Some({
        run_key: plan.publication_request_scope(),
        capture: DirectCapture(plan.anchor_cid),
      })
    }
    (None, None) => None
    (Some(_), Some(_)) => return Err(InvalidConfiguration)
  }
  self
  .prepare_effect_capture_custody_in_scope(binding, crypto, key)
  .bind(child => {
    let captured = @publication.effect_capture_holding_contract(binding)
    if @publication.captured_run_payload_count(captured) !=
      Some(results.length()) {
      return Err(StateCollision)
    }
    retain(child)
    for (snapshot, ordering, codec) in results {
      guard owner is Some(owner) else { return Err(InvalidConfiguration) }
      match
        child.persist_result_in_scope(write, owner, snapshot, ordering, codec) {
        Ok(_) => ()
        Err(issue) => return Err(issue)
      }
    }
    child
    .persist_in_scope(write)
    .bind(_ => child.confirm_in_scope(write.read_access()).map(_ => ()))
  })
}

///|
pub fn EffectCaptureCustody::persist(
  self : EffectCaptureCustody,
) -> Result[Unit, NativePublicationStoreIssue] {
  self.private_custody.store.with_write(fn(store_write) {
    self.persist_in_scope(store_write)
  })
}

///|
fn EffectCaptureCustody::persist_in_scope(
  self : EffectCaptureCustody,
  store_write : @sqlite.NativeStoreWrite,
) -> Result[Unit, NativePublicationStoreIssue] {
  self.private_custody.persist(store_write)
}

///|
/// Read only this original computation; terminal capture cannot be resumed.
pub fn EffectCaptureCustody::confirm(
  self : EffectCaptureCustody,
) -> Result[@publication.PublicationContract, NativePublicationStoreIssue] {
  self.private_custody.store.with_read(fn(store_read) {
    self.confirm_in_scope(store_read)
  })
}

///|
fn EffectCaptureCustody::confirm_in_scope(
  self : EffectCaptureCustody,
  store_read : @sqlite.NativeStoreRead,
) -> Result[@publication.PublicationContract, NativePublicationStoreIssue] {
  match self.private_custody.read(store_read) {
    Ok((_, false)) =>
      Ok(@publication.effect_capture_holding_contract(self.binding))
    Ok((_, true)) => Err(RecoveryRequired)
    Err(issue) => Err(issue)
  }
}

///|
pub fn Store::restore_effect_capture_custody(
  self : Store,
  binding : @publication.EffectCaptureHoldingBinding,
  crypto : @signature.Library,
  key : Bytes,
) -> Result[EffectCaptureCustody, NativePublicationStoreIssue] {
  self.with_read(fn(store_read) {
    self.restore_effect_capture_custody_in_scope(
      store_read, binding, crypto, key,
    )
  })
}

///|
fn Store::restore_effect_capture_custody_in_scope(
  self : Store,
  store_read : @sqlite.NativeStoreRead,
  binding : @publication.EffectCaptureHoldingBinding,
  crypto : @signature.Library,
  key : Bytes,
) -> Result[EffectCaptureCustody, NativePublicationStoreIssue] {
  match require_store_open(self) {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  let custody = match
    self.prepare_effect_capture_custody_in_scope(binding, crypto, key) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  custody.private_custody.read(store_read).map(_ => custody)
}

///|
pub fn EffectCaptureCustody::retry_cleanup(
  self : EffectCaptureCustody,
) -> Result[Bool, NativePublicationStoreIssue] {
  self.private_custody.store.with_write(
    fn(store_write) { self.retry_cleanup_in_scope(store_write) },
    cleanup_work=true,
  )
}

///|
fn EffectCaptureCustody::retry_cleanup_in_scope(
  self : EffectCaptureCustody,
  store_write : @sqlite.NativeStoreWrite,
) -> Result[Bool, NativePublicationStoreIssue] {
  while self.result_generations.last() is Some(generation) {
    match
      reclaim_private_result_intent(
        self.private_custody.store,
        store_write,
        generation,
      ) {
      Ok(_) => ignore(self.result_generations.pop())
      Err(issue) => return Err(issue)
    }
  }
  self.private_custody.retry_cleanup(store_write)
}

///|
pub fn EffectCaptureCustody::reserved_bytes(
  self : EffectCaptureCustody,
) -> Int64 {
  let body = self.private_custody.reserved_bytes()
  if body > self.private_custody.store.max_record_bytes.to_int64() {
    body + effect_capture_parts_reference_bytes.to_int64()
  } else {
    body
  }
}

///|
pub fn EffectCaptureCustody::same_binding(
  self : EffectCaptureCustody,
  other : EffectCaptureCustody,
) -> Bool {
  self.private_custody.same_binding(other.private_custody)
}

///|
/// Original target Preview custody remains independent of computation, Source
/// payload and public Result holdings. It supplies evidence, not approval.
struct EffectPreviewCustody {
  private_custody : PrivateEffectEvidenceCustody
  identity : @publication.EffectPreviewIdentity
}

///|
struct EffectPreviewReadExtent {
  store : Store
  holding : String
  semantic_cid : String
  projection_cid : String
  header : @sqlite.NativeJournalHeader
}

///|
/// Observe the selected Preview's extent before the caller funds decryption.
/// The Checkpoint and its original authoring context select exactly one holding.
pub fn Store::effect_preview_restore_construction(
  self : Store,
  checkpoint : @checkpoint.PersistedCheckpoint,
  authoring_cid : String,
  preview_wire_cid : String,
) -> Result[
  (EffectPreviewReadExtent, PrivateEvidenceCustodyConstruction),
  NativePublicationStoreIssue,
] {
  self.with_publication_read(read => {
    read.effect_preview_restore_construction(
      checkpoint, authoring_cid, preview_wire_cid,
    )
  })
}

///|
pub fn NativePublicationRead::effect_preview_restore_construction(
  read : NativePublicationRead,
  checkpoint : @checkpoint.PersistedCheckpoint,
  authoring_cid : String,
  preview_wire_cid : String,
) -> Result[
  (EffectPreviewReadExtent, PrivateEvidenceCustodyConstruction),
  NativePublicationStoreIssue,
] {
  guard read.live else { return Err(InvalidConfiguration) }
  let self = read.store
  let original = checkpoint.artifact.checkpoint
  guard @publication.valid_contract_cid(preview_wire_cid) &&
    original.kind == @checkpoint.EffectSet &&
    original.run_definition_cid() is Some(run_definition_cid) &&
    @publication.effect_preview_private_holding_cid_from_original(
      authoring_cid,
      original.required_artifact_cid,
      run_definition_cid,
      self.authority_cid,
    )
    is Some(holding) else {
    return Err(InvalidConfiguration)
  }
  let header = match
    read.rows.observe_body_extent("effect_preview_custody", holding) {
    Ok(value) => value
    Err(issue) => return Err(Database(issue))
  }
  guard header.revision == 0L &&
    header.body_bytes <= self.max_record_bytes.to_int64() &&
    private_evidence_envelope_construction(header.body_bytes) is Some(layout) else {
    return Err(RecoveryRequired)
  }
  let retained = {
    ..layout.retained,
    owned_utf16_units: layout.retained.owned_utf16_units + header.body_bytes,
  }
  Ok(
    (
      {
        store: self,
        holding,
        semantic_cid: original.required_artifact_cid,
        projection_cid: preview_wire_cid,
        header,
      },
      { ..layout, retained, },
    ),
  )
}

///|
pub fn EffectPreviewReadExtent::read_original_wire(
  self : EffectPreviewReadExtent,
  crypto : @signature.Library,
  key : Bytes,
) -> Result[String, NativePublicationStoreIssue] {
  self.store.with_publication_read(read => {
    read.read_effect_preview_original_wire(self, crypto, key)
  })
}

///|
pub fn NativePublicationRead::read_effect_preview_original_wire(
  read : NativePublicationRead,
  extent : EffectPreviewReadExtent,
  crypto : @signature.Library,
  key : Bytes,
) -> Result[String, NativePublicationStoreIssue] {
  read
  .read_effect_preview_original_bytes(extent, crypto, key)
  .bind(bytes => Ok(@utf8.decode(bytes)) catch { _ => Err(StateCollision) })
}

///|
/// Return the authenticated private Preview to its authorized execution reader.
pub fn NativePublicationRead::read_effect_preview_original_bytes(
  read : NativePublicationRead,
  extent : EffectPreviewReadExtent,
  crypto : @signature.Library,
  key : Bytes,
) -> Result[Bytes, NativePublicationStoreIssue] {
  guard read.live && physical_equal(read.store, extent.store) else {
    return Err(InvalidConfiguration)
  }
  read.store.read_private_evidence_bytes_at_extent(
    "effect_preview_custody",
    extent.holding,
    extent.header,
    "effect_preview",
    extent.semantic_cid,
    crypto,
    key,
    read.rows,
    projection_cid=Some(extent.projection_cid),
  )
}

///|
/// Reject an oversized encrypted projection before copying it. The caller
/// still checks the exact UTF-8 size after authenticating the padded envelope.
pub fn EffectPreviewReadExtent::fits_review_bound(
  self : Self,
  maximum : Int32,
) -> Bool {
  @publication.private_evidence_record_bytes(maximum) is Some(envelope) &&
  self.header.body_bytes <= envelope.to_int64()
}

///|
/// Open only the sealed identity named by a CID, on the current Store Read.
/// The Host must match it to its authorized Journal locator before using it.
pub fn NativePublicationRead::read_effect_review_checkpoint_wire(
  read : Self,
  cid : String,
  maximum : Int32,
  crypto : @signature.Library,
  key : Bytes,
  fund : (PrivateEvidenceCustodyConstruction) -> Bool,
) -> Result[String?, NativePublicationStoreIssue] {
  guard @publication.valid_contract_cid(cid) &&
    @publication.private_evidence_record_bytes(maximum) is Some(envelope) else {
    return Err(InvalidConfiguration)
  }
  read.read_effect_review_wire(
    "effect_checkpoint_custody", cid, "checkpoint", cid, envelope, crypto, key, fund,
  )
}

///|
/// Read the exact private locator for the already matched Checkpoint, in the
/// same Read. This is internal metadata and cannot supply public Review bytes.
pub fn NativePublicationRead::read_effect_review_continuation_wire(
  read : Self,
  artifact : @checkpoint.SealedCheckpoint,
  crypto : @signature.Library,
  key : Bytes,
  fund : (PrivateEvidenceCustodyConstruction) -> Bool,
) -> Result[String, NativePublicationStoreIssue] {
  guard @run_host.client_effect_run_checkpoint(artifact) else {
    return Err(InvalidConfiguration)
  }
  let digest = artifact.checkpoint.continuation_state_cid
  read
  .read_effect_review_wire(
    "effect_continuation_custody",
    artifact.checkpoint_cid,
    "continuation_record",
    digest,
    read.store.max_record_bytes,
    crypto,
    key,
    fund,
    projection_cid=Some(digest),
  )
  .bind(wire => {
    match wire {
      Some(value) => Ok(value)
      None => Err(Database(@sqlite.NotFound))
    }
  })
}

///|
fn NativePublicationRead::read_effect_review_wire(
  read : Self,
  namespace_name : String,
  holding : String,
  role : String,
  cid : String,
  maximum : Int32,
  crypto : @signature.Library,
  key : Bytes,
  fund : (PrivateEvidenceCustodyConstruction) -> Bool,
  projection_cid~ : String? = None,
  reservation~ : String? = None,
) -> Result[String?, NativePublicationStoreIssue] {
  guard read.live else { return Err(InvalidConfiguration) }
  let header = match read.rows.observe_body_extent(namespace_name, holding) {
    Ok(value) => value
    Err(@sqlite.NotFound) => return Ok(None)
    Err(issue) => return Err(Database(issue))
  }
  if reservation is Some(reservation) {
    match read.rows.read_capacity("publication_payload", reservation) {
      Ok(usage) if usage.reserved_bytes == header.body_bytes &&
        usage.reserved_objects == 1L => ()
      Ok(_) | Err(@sqlite.NotFound) => return Err(StateCollision)
      Err(issue) => return Err(Database(issue))
    }
  }
  guard header.revision == 0L &&
    header.body_bytes <= maximum.min(read.store.max_record_bytes).to_int64() &&
    private_evidence_envelope_construction(header.body_bytes) is Some(layout) &&
    fund({
      ..layout,
      retained: {
        ..layout.retained,
        owned_utf16_units: layout.retained.owned_utf16_units + header.body_bytes,
      },
    }) else {
    return Err(RecoveryRequired)
  }
  read.store
  .read_private_evidence_wire_at_extent(
    namespace_name,
    holding,
    header,
    role,
    cid,
    crypto,
    key,
    read.rows,
    projection_cid~,
  )
  .map(value => Some(value))
}

///|
/// Stage the continuation with the original Prepared ledger. The caller owns
/// the transaction and can lend a send only after its Write and Read return.
pub fn Store::stage_direct_effect_continuation_in_journal_write(
  self : Self,
  write : @sqlite.NativeStoreWrite,
  prepared : @run_host.ClientDirectEffectLedgerPlan,
  continuation : NativeDirectEffectContinuation,
  crypto : @signature.Library,
  key : Bytes,
) -> Result[Unit, NativePublicationStoreIssue] {
  self.with_borrowed_journal_write(write, rows => {
    guard physical_equal(self, continuation._retained_store) &&
      prepared.matches_continuation(continuation.cid) else {
      return Err(DigestMismatch)
    }
    let anchor = prepared.anchor_cid
    let envelope = match
      crypto.seal_private_evidence(
        key,
        "continuation_record",
        anchor,
        continuation._retained_plain,
      ) {
      Ok(value) => value
      Err(issue) => return Err(PrivateEvidence(issue))
    }
    guard envelope.length() <= self.max_record_bytes else {
      return Err(InvalidConfiguration)
    }
    let extent = envelope.length().to_int64()
    match
      rows.reserve_capacity_in_transaction(
        "publication_payload",
        "effect-continuation:" + anchor,
        extent,
        1L,
        self.capacity_bytes,
        self.max_objects,
      ) {
      Ok(true) => ()
      Ok(false) => return Err(StateCollision)
      Err(issue) => return Err(Database(issue))
    }
    rows
    .insert_with_body_extent(
      "effect_continuation_custody", anchor, envelope, extent,
    )
    .map(_ => ())
    .map_err(issue => Database(issue))
  })
}

///|
/// Read the private continuation under the exact direct anchor. The caller
/// still admits the decoded continuation and Preview against the Run ledger.
pub fn NativePublicationRead::read_direct_effect_continuation_wire(
  self : Self,
  anchor : String,
  crypto : @signature.Library,
  key : Bytes,
  fund : (PrivateEvidenceCustodyConstruction) -> Bool,
) -> Result[String, NativePublicationStoreIssue] {
  guard @publication.valid_contract_cid(anchor) else {
    return Err(InvalidConfiguration)
  }
  self
  .read_effect_review_wire(
    "effect_continuation_custody",
    anchor,
    "continuation_record",
    anchor,
    self.store.max_record_bytes,
    crypto,
    key,
    fund,
    reservation=Some("effect-continuation:" + anchor),
  )
  .bind(wire => {
    match wire {
      Some(value) => Ok(value)
      None => Err(Database(@sqlite.NotFound))
    }
  })
}

///|
/// Admit the exact wire against the original opaque Preview and its authoring
/// scope before encryption or allocation. Semantic equality cannot replace a
/// different Run/authoring occurrence or overwrite different saved bytes.
pub fn Store::prepare_effect_preview_custody(
  self : Store,
  identity : @publication.EffectPreviewIdentity,
  wire : String,
  authoring_cid : String,
  store_authority : String,
  crypto : @signature.Library,
  key : Bytes,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[EffectPreviewCustody, NativePublicationStoreIssue] {
  self.with_read(fn(_) {
    self.prepare_effect_preview_custody_in_scope(
      identity, wire, authoring_cid, store_authority, crypto, key, max_bytes, max_nodes,
      max_depth,
    )
  })
}

///|
fn Store::prepare_effect_preview_custody_in_scope(
  self : Store,
  identity : @publication.EffectPreviewIdentity,
  wire : String,
  authoring_cid : String,
  store_authority : String,
  crypto : @signature.Library,
  key : Bytes,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[EffectPreviewCustody, NativePublicationStoreIssue] {
  match require_store_open(self) {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  if self.closed {
    return Err(Closed)
  }
  if store_authority != self.authority_cid {
    return Err(StateCollision)
  }
  let holding = match
    @publication.effect_preview_private_holding_cid(
      identity,
      self.authority_cid,
    ) {
    Some(value) => value
    None => return Err(InvalidConfiguration)
  }
  let admitted = match
    @publication.admit_effect_preview_identity(
      wire,
      @publication.effect_preview_run_identity(identity),
      authoring_cid,
      max_bytes,
      max_nodes,
      max_depth,
    ) {
    Ok(value) => value
    Err(issue) => return Err(PreviewAdmission(issue))
  }
  let cid = @publication.effect_preview_semantic_identity(identity)
  if @publication.effect_preview_semantic_identity(admitted) != cid ||
    @publication.effect_preview_private_holding_cid(
      admitted,
      self.authority_cid,
    ) !=
    Some(holding) {
    return Err(StateCollision)
  }
  let terminal = "{\"cleanup_complete\":true,\"effect_preview_cid\":\"" +
    cid +
    "\",\"version\":\"actql-native-effect-preview-custody/0.1\"}"
  prepare_private_effect_custody(
    self, holding, "effect_preview", cid, wire, "effect_preview_custody", "effect-preview",
    terminal, crypto, key,
  ).map(private_custody => { private_custody, identity, })
}

///|
pub fn Store::restore_effect_preview_custody(
  self : Store,
  identity : @publication.EffectPreviewIdentity,
  wire : String,
  authoring_cid : String,
  store_authority : String,
  crypto : @signature.Library,
  key : Bytes,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[EffectPreviewCustody, NativePublicationStoreIssue] {
  self.with_read(fn(store_read) {
    self.restore_effect_preview_custody_in_scope(
      store_read, identity, wire, authoring_cid, store_authority, crypto, key, max_bytes,
      max_nodes, max_depth,
    )
  })
}

///|
fn Store::restore_effect_preview_custody_in_scope(
  self : Store,
  store_read : @sqlite.NativeStoreRead,
  identity : @publication.EffectPreviewIdentity,
  wire : String,
  authoring_cid : String,
  store_authority : String,
  crypto : @signature.Library,
  key : Bytes,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[EffectPreviewCustody, NativePublicationStoreIssue] {
  match require_store_open(self) {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  let custody = match
    self.prepare_effect_preview_custody_in_scope(
      identity, wire, authoring_cid, store_authority, crypto, key, max_bytes, max_nodes,
      max_depth,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  custody.private_custody.read(store_read).map(_ => custody)
}

///|
/// Use the caller's Write admitted by require_borrowed_journal_write.
/// Retain the custody before the first persistent action.
pub fn Store::save_effect_preview_in_journal_write(
  self : Self,
  write : @sqlite.NativeStoreWrite,
  identity : @publication.EffectPreviewIdentity,
  wire : String,
  authoring_cid : String,
  store_authority : String,
  crypto : @signature.Library,
  key : Bytes,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  retain : (EffectPreviewCustody) -> Unit,
) -> Result[Unit, NativePublicationStoreIssue] {
  self
  .prepare_effect_preview_custody_in_scope(
    identity, wire, authoring_cid, store_authority, crypto, key, max_bytes, max_nodes,
    max_depth,
  )
  .bind(child => {
    retain(child)
    child
    .persist_in_scope(write)
    .bind(_ => child.confirm_in_scope(write.read_access()).map(_ => ()))
  })
}

///|
pub fn EffectPreviewCustody::persist(
  self : EffectPreviewCustody,
) -> Result[Unit, NativePublicationStoreIssue] {
  self.private_custody.store.with_write(fn(store_write) {
    self.persist_in_scope(store_write)
  })
}

///|
fn EffectPreviewCustody::persist_in_scope(
  self : EffectPreviewCustody,
  store_write : @sqlite.NativeStoreWrite,
) -> Result[Unit, NativePublicationStoreIssue] {
  self.private_custody.persist(store_write)
}

///|
/// Return the exact original target evidence only after authenticated readback.
/// This does not infer a waiting commit or current approval/send authority.
pub fn EffectPreviewCustody::confirm(
  self : EffectPreviewCustody,
) -> Result[
  (@publication.EffectPreviewIdentity, String),
  NativePublicationStoreIssue,
] {
  self.private_custody.store.with_read(fn(store_read) {
    self.confirm_in_scope(store_read)
  })
}

///|
fn EffectPreviewCustody::confirm_in_scope(
  self : EffectPreviewCustody,
  store_read : @sqlite.NativeStoreRead,
) -> Result[
  (@publication.EffectPreviewIdentity, String),
  NativePublicationStoreIssue,
] {
  match self.private_custody.read(store_read) {
    Ok((_, false)) => Ok((self.identity, self.private_custody.wire))
    Ok((_, true)) => Err(RecoveryRequired)
    Err(issue) => Err(issue)
  }
}

///|
pub fn EffectPreviewCustody::retry_cleanup(
  self : EffectPreviewCustody,
) -> Result[Bool, NativePublicationStoreIssue] {
  self.private_custody.store.with_write(
    fn(store_write) { self.retry_cleanup_in_scope(store_write) },
    cleanup_work=true,
  )
}

///|
fn EffectPreviewCustody::retry_cleanup_in_scope(
  self : EffectPreviewCustody,
  store_write : @sqlite.NativeStoreWrite,
) -> Result[Bool, NativePublicationStoreIssue] {
  self.private_custody.retry_cleanup(store_write)
}

///|
pub fn EffectPreviewCustody::reserved_bytes(
  self : EffectPreviewCustody,
) -> Int64 {
  self.private_custody.reserved_bytes()
}

///|
pub fn EffectPreviewCustody::same_binding(
  self : EffectPreviewCustody,
  other : EffectPreviewCustody,
) -> Bool {
  self.private_custody.same_binding(other.private_custody)
}

///|
fn PrivateEffectEvidenceCustody::read(
  self : PrivateEffectEvidenceCustody,
  store_read : @sqlite.NativeStoreRead,
  model_files~ : Bool = false,
) -> Result[(@sqlite.NativeJournalValue, Bool), NativePublicationStoreIssue] {
  if self.store.closed {
    return Err(Closed)
  }
  if self.store.retiring {
    return Err(CleanupPending)
  }
  if self.transaction_uncertain {
    return Err(CleanupPending)
  }
  let row = match
    read_publication_bounded_row(
      store_read,
      self.table,
      self.holding,
      self.reservation_bytes,
    ) {
    Ok(value) => value
    Err(issue) => return Err(Database(issue))
  }
  if row.body == self.terminal {
    if row.revision != 0L && row.revision != 1L {
      return Err(StateCollision)
    }
    return Ok((row, true))
  }
  guard row.revision == 0L else { return Err(StateCollision) }
  let envelope = if self.table == "effect_capture_custody" {
    match
      EffectCaptureRecordParts::decode(row.body, self.store.max_record_bytes) {
      Ok(None) => row.body
      Ok(Some(parts)) =>
        match parts.read(store_read, self.holding) {
          Ok(value) => value
          Err(issue) => return Err(issue)
        }
      Err(issue) => return Err(issue)
    }
  } else if model_files &&
    row.body.length() == @run_host.CLIENT_MODEL_EVIDENCE_FILE_REFERENCE_BYTES {
    guard @run_host.ClientModelEvidenceFileReference::decode(
        row.body,
        self.reservation_bytes.to_int(),
      )
      is Some(reference) else {
      return Err(StateCollision)
    }
    match self.store.open_private_model_file(self.holding, reference) {
      Ok(body) => body
      Err(issue) => return Err(issue)
    }
  } else {
    row.body
  }
  self.authenticate_private_evidence_envelope(envelope).map(_ => (row, false))
}

///|
fn PrivateEffectEvidenceCustody::authenticate_private_evidence_envelope(
  self : PrivateEffectEvidenceCustody,
  envelope : Bytes,
) -> Result[Unit, NativePublicationStoreIssue] {
  if (
      self.preparation is None &&
      envelope.length().to_int64() != self.reservation_bytes
    ) ||
    (
      self.preparation is Some(_) &&
      envelope.length().to_int64() > self.reservation_bytes
    ) {
    return Err(StateCollision)
  }
  let plain = match
    self.crypto.open_private_evidence(
      self.key,
      self.kind,
      self.semantic_cid,
      envelope,
    ) {
    Ok(value) => value
    Err(issue) => return Err(PrivateEvidence(issue))
  }
  if plain != @utf8.encode(self.wire) {
    return Err(StateCollision)
  }
  Ok(())
}

///|
/// Reserve and persist atomically; confirm the encrypted bytes only after the
/// commit. Lost acknowledgements keep this owner and reconcile the same slot.
/// Existing ciphertext is reused rather than replaced by a fresh nonce.
fn PrivateEffectEvidenceCustody::persist(
  self : PrivateEffectEvidenceCustody,
  store_write : @sqlite.NativeStoreWrite,
) -> Result[Unit, NativePublicationStoreIssue] {
  if self.store.closed {
    return Err(Closed)
  }
  if self.store.retiring {
    return Err(CleanupPending)
  }
  if self.transaction_uncertain {
    return Err(CleanupPending)
  }
  let parts = if self.table == "effect_capture_custody" &&
    self.envelope.length() > self.store.max_record_bytes {
    Some(EffectCaptureRecordParts::{
      reference: {
        bytes: self.envelope.length(),
        digest: @sha.hex(self.envelope),
      },
      part_bytes: self.store.max_record_bytes,
    })
  } else {
    None
  }
  let (reservation_bytes, reservation_objects) = match parts {
    Some(parts) => parts.reservation()
    None => (self.reservation_bytes, self.reservation_objects)
  }
  let db = self.store.database
  match db.begin_immediate() {
    Ok(_) => ()
    Err(issue) => return Err(Database(issue))
  }
  let operation = () => {
    match self.confirm_preparation(store_write.read_access()) {
      Ok(false) => ()
      Ok(true) => return Err(RecoveryRequired)
      Err(issue) => return Err(issue)
    }
    let exists = match self.read(store_write.read_access()) {
      Ok((_, true)) => return Err(RecoveryRequired)
      Ok((_, false)) => true
      Err(Database(@sqlite.NotFound)) => false
      Err(issue) => return Err(issue)
    }
    match
      store_write.reserve_capacity_in_transaction(
        "publication_payload",
        self.capacity_key,
        reservation_bytes,
        reservation_objects,
        self.store.capacity_bytes,
        self.store.max_objects,
      ) {
      Ok(true) if self.preparation is Some(_) => return Err(StateCollision)
      Ok(_) => ()
      Err(issue) => return Err(Database(issue))
    }
    match
      allocation_prepare(self.store, self.step_prefix + "-before-persist", () => {
        if parts is Some(parts) {
          if exists {
            return Ok(())
          }
          return parts
            .insert(store_write, self.holding, self.envelope)
            .bind(_ => {
              let locator = parts.encode()
              match
                store_write.insert_with_body_extent(
                  self.table,
                  self.holding,
                  locator,
                  locator.length().to_int64(),
                ) {
                Ok(0L) => Ok(())
                Ok(_) => Err(StateCollision)
                Err(issue) => Err(Database(issue))
              }
            })
        }
        // A prepared raw observation reserves both the descriptor and response.
        let inserted = if self.preparation is Some(_) {
          store_write.insert(self.table, self.holding, self.envelope)
        } else {
          store_write.insert_with_body_extent(
            self.table,
            self.holding,
            self.envelope,
            self.reservation_bytes,
          )
        }
        match inserted {
          Ok(_) | Err(@sqlite.Collision) => Ok(())
          Err(issue) => Err(Database(issue))
        }
      }) {
      Ok(_) => ()
      Err(issue) => return Err(issue)
    }
    // A concurrent writer can have persisted the same admitted capture using
    // a different nonce. Authenticate its original bytes, not nonce equality.
    match self.read(store_write.read_access()) {
      Ok((_, false)) => Ok(())
      Ok((_, true)) => Err(RecoveryRequired)
      Err(issue) => Err(issue)
    }
  }
  if operation() is Err(primary) {
    if db.rollback() is Err(cleanup) {
      self.transaction_uncertain = true
      return Err(PrivateCaptureRollback(primary, cleanup))
    }
    return Err(primary)
  }
  match db.commit() {
    Ok(_) => ()
    Err(issue) => {
      // End a transaction which may still be open. Do not replace uncertain
      // persistence with success; retain this exact owner for reconciliation.
      if db.rollback() is Err(cleanup) {
        self.transaction_uncertain = true
        return Err(PrivateCaptureRollback(Database(issue), cleanup))
      }
      return Err(Database(issue))
    }
  }
  observe(self.store, self.step_prefix + "-persisted")
  allocation_prepare(self.store, self.step_prefix + "-after-persist-readback", () => {
    match self.read(store_write.read_access()) {
      Ok((_, false)) => Ok(())
      Ok((_, true)) => Err(RecoveryRequired)
      Err(issue) => Err(issue)
    }
  })
}

///|
/// Erase the active encrypted body and confirm the terminal record before
/// returning its exact Store reservation. Failure retains cleanup responsibility.
/// The tombstone prevents a later persist from reviving this original capture.
fn PrivateEffectEvidenceCustody::retry_cleanup(
  self : PrivateEffectEvidenceCustody,
  store_write : @sqlite.NativeStoreWrite,
) -> Result[Bool, NativePublicationStoreIssue] {
  let (row, complete) = match self.read(store_write.read_access()) {
    Ok(value) => value
    Err(Database(@sqlite.NotFound)) => {
      // Fence an already prepared handle even when no capture was persisted.
      // INSERT and a competing persist serialize on the same durable slot.
      // If persistence won, read and retire that exact encrypted record below.
      match
        allocation_prepare(self.store, self.step_prefix + "-before-cleanup", () => {
          insert_owned_cleanup_record(
            store_write,
            self.store,
            self.table,
            self.holding,
            self.terminal,
          )
          .map(_ => ())
          .map_err(issue => Database(issue))
        }) {
        Ok(_) | Err(Database(@sqlite.Collision)) => ()
        Err(issue) => return Err(issue)
      }
      match self.read(store_write.read_access()) {
        Ok(value) => value
        Err(issue) => return Err(issue)
      }
    }
    Err(issue) => return Err(issue)
  }
  if !complete &&
    self.table == "effect_capture_custody" &&
    EffectCaptureRecordParts::decode(row.body, self.store.max_record_bytes)
    is Ok(Some(parts)) {
    let result = self.store.with_payload_admission_transaction(() => {
      let read = store_write.read_access()
      let current = match
        read.read_with_body_limit(
          self.table,
          self.holding,
          row.body.length().to_int64(),
        ) {
        Ok(value) => value
        Err(issue) => return Err(Database(issue))
      }
      guard current.revision == row.revision && current.body == row.body else {
        return Err(StateCollision)
      }
      allocation_prepare(self.store, self.step_prefix + "-before-cleanup", () => {
        // `self.read` authenticated the envelope. The current locator
        // binds the same ciphertext length and digest in this transaction.
        parts
        .read(read, self.holding)
        .bind(envelope => {
          parts.retire_in_transaction(
            store_write,
            self.holding,
            row,
            envelope,
            Some(self.terminal),
          )
        })
      })
    })
    if result is Err(issue) {
      return Err(issue)
    }
    observe(self.store, self.step_prefix + "-terminal-saved")
    return Ok(true)
  }
  if !complete {
    match
      allocation_prepare(self.store, self.step_prefix + "-before-cleanup", () => {
        store_write
        .compare_exchange(self.table, self.holding, row.revision, self.terminal)
        .map(_ => ())
        .map_err(issue => Database(issue))
      }) {
      Ok(_) | Err(Database(@sqlite.Collision)) => ()
      Err(issue) => return Err(issue)
    }
  }
  observe(self.store, self.step_prefix + "-terminal-saved")
  match self.read(store_write.read_access()) {
    Ok((_, true)) => ()
    Ok((_, false)) => return Err(CleanupPending)
    Err(issue) => return Err(issue)
  }
  match self.retire_preparation(store_write) {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  match
    allocation_prepare(
      self.store,
      self.step_prefix + "-before-capacity-release",
      () => {
        store_write
        .release_capacity(
          "publication_payload",
          self.capacity_key,
          self.reservation_bytes,
          self.reservation_objects,
        )
        .map_err(issue => Database(issue))
      },
    ) {
    Ok(released) => Ok(released)
    Err(issue) => Err(issue)
  }
}

///|
fn PrivateEffectEvidenceCustody::reserved_bytes(
  self : PrivateEffectEvidenceCustody,
) -> Int64 {
  self.reservation_bytes
}

///|
/// Separate encrypted continuation and Checkpoint holdings. Both use the
/// existing Store transaction/reservation/retirement mechanism. Their common
/// Checkpoint identity is the scoped physical key, not a second lifecycle.
struct EffectCheckpointCustody {
  continuation : PrivateEffectEvidenceCustody
  checkpoint : PrivateEffectEvidenceCustody
  sealed_checkpoint : @checkpoint.SealedCheckpoint
  mut saved_observation : SavedEffectCheckpointObservation?
}

///|
priv struct SavedEffectCheckpointObservation {
  stamp : @run_host.ClientJournalOriginalDataStamp?
}

///|
pub fn Store::prepare_effect_checkpoint_custody(
  self : Store,
  checkpoint : @checkpoint.SealedCheckpoint,
  continuation_wire : String,
  store_authority : String,
  crypto : @signature.Library,
  key : Bytes,
) -> Result[EffectCheckpointCustody, NativePublicationStoreIssue] {
  self.with_read(fn(_) {
    self.prepare_effect_checkpoint_custody_in_scope(
      checkpoint, continuation_wire, store_authority, crypto, key,
    )
  })
}

///|
fn Store::prepare_effect_checkpoint_custody_in_scope(
  self : Store,
  checkpoint : @checkpoint.SealedCheckpoint,
  continuation_wire : String,
  store_authority : String,
  crypto : @signature.Library,
  key : Bytes,
) -> Result[EffectCheckpointCustody, NativePublicationStoreIssue] {
  match require_store_open(self) {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  if self.closed {
    return Err(Closed)
  }
  if store_authority != self.authority_cid {
    return Err(StateCollision)
  }
  if "sha256:" + @sha.hex(@utf8.encode(continuation_wire)) !=
    checkpoint.checkpoint.continuation_state_cid {
    return Err(DigestMismatch)
  }
  guard @run_host.client_effect_run_checkpoint(checkpoint) else {
    return Err(InvalidConfiguration)
  }
  let holding = checkpoint.checkpoint_cid
  let terminal = "{\"checkpoint_cid\":\"" +
    holding +
    "\",\"cleanup_complete\":true}"
  let continuation = match
    prepare_private_effect_custody(
      self,
      holding,
      "continuation_record",
      checkpoint.checkpoint.continuation_state_cid,
      continuation_wire,
      "effect_continuation_custody",
      "effect-continuation",
      terminal,
      crypto,
      key,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let physical_checkpoint = match
    prepare_private_effect_custody(
      self,
      holding,
      "checkpoint",
      holding,
      checkpoint.wire,
      "effect_checkpoint_custody",
      "effect-checkpoint",
      terminal,
      crypto,
      key,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  Ok({
    continuation,
    checkpoint: physical_checkpoint,
    sealed_checkpoint: checkpoint,
    saved_observation: None,
  })
}

///|
/// Use the caller's Write admitted by require_borrowed_journal_write.
/// Retain the custody before the first persistent action.
pub fn Store::save_effect_checkpoint_in_journal_write(
  self : Self,
  write : @sqlite.NativeStoreWrite,
  checkpoint : @checkpoint.SealedCheckpoint,
  continuation_wire : String,
  store_authority : String,
  crypto : @signature.Library,
  key : Bytes,
  retain : (EffectCheckpointCustody) -> Unit,
) -> Result[@checkpoint.PersistedCheckpoint, NativePublicationStoreIssue] {
  self
  .prepare_effect_checkpoint_custody_in_scope(
    checkpoint, continuation_wire, store_authority, crypto, key,
  )
  .bind(child => {
    retain(child)
    child
    .persist_in_scope(write)
    .bind(_ => {
      child.confirm_in_scope(write.read_access()).map(confirmed => confirmed.0)
    })
  })
}

///|
pub fn EffectCheckpointCustody::persist(
  self : EffectCheckpointCustody,
) -> Result[Unit, NativePublicationStoreIssue] {
  self.checkpoint.store.with_write(fn(store_write) {
    self.persist_in_scope(store_write)
  })
}

///|
fn EffectCheckpointCustody::persist_in_scope(
  self : EffectCheckpointCustody,
  store_write : @sqlite.NativeStoreWrite,
) -> Result[Unit, NativePublicationStoreIssue] {
  // Partial persistence is intentionally observable. The caller keeps both
  // handles/reservations until the exact pair is confirmed or retired.
  match self.continuation.persist(store_write) {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  self.checkpoint.persist(store_write)
}

///|
pub fn EffectCheckpointCustody::confirm(
  self : EffectCheckpointCustody,
) -> Result[
  (@checkpoint.PersistedCheckpoint, String),
  NativePublicationStoreIssue,
] {
  self.checkpoint.store.with_read(fn(store_read) {
    self.confirm_in_scope(store_read)
  })
}

///|
fn EffectCheckpointCustody::confirm_in_scope(
  self : EffectCheckpointCustody,
  store_read : @sqlite.NativeStoreRead,
) -> Result[
  (@checkpoint.PersistedCheckpoint, String),
  NativePublicationStoreIssue,
] {
  match self.continuation.read(store_read) {
    Ok((_, false)) => ()
    Ok((_, true)) => return Err(RecoveryRequired)
    Err(issue) => return Err(issue)
  }
  self.confirm_checkpoint_in_scope(store_read)
}

///|
/// Confirm the saved Checkpoint and Preview on the caller's existing Read.
pub fn NativePublicationRead::confirm_effect_preview_custody(
  self : Self,
  checkpoint : EffectCheckpointCustody,
  preview : EffectPreviewCustody,
) -> Result[
  (@checkpoint.PersistedCheckpoint, @publication.EffectPreviewIdentity, String),
  NativePublicationStoreIssue,
] {
  guard self.live &&
    physical_equal(self.store, checkpoint.checkpoint.store) &&
    physical_equal(self.store, preview.private_custody.store) else {
    return Err(InvalidConfiguration)
  }
  checkpoint
  .confirm_in_scope(self.rows)
  .bind(confirmed => {
    preview
    .confirm_in_scope(self.rows)
    .map(projection => (confirmed.0, projection.0, projection.1))
  })
}

///|
fn EffectCheckpointCustody::confirm_checkpoint_in_scope(
  self : EffectCheckpointCustody,
  store_read : @sqlite.NativeStoreRead,
) -> Result[
  (@checkpoint.PersistedCheckpoint, String),
  NativePublicationStoreIssue,
] {
  match self.checkpoint.read(store_read) {
    Ok((_, false)) => ()
    Ok((_, true)) => return Err(RecoveryRequired)
    Err(issue) => return Err(issue)
  }
  @checkpoint.confirm_checkpoint_persisted(
    self.sealed_checkpoint,
    self.checkpoint.wire,
  )
  .map(value => (value, self.continuation.wire))
  .map_err(issue => CheckpointEvidence(issue))
}

///|
/// Rebind physical handles for the exact original pair. Missing records are
/// allowed only as unfinished persistence, never as confirmation or a resume
/// permit. A terminal record remains terminal and can only finish cleanup.
pub fn Store::restore_effect_checkpoint_custody(
  self : Store,
  checkpoint : @checkpoint.SealedCheckpoint,
  continuation_wire : String,
  store_authority : String,
  crypto : @signature.Library,
  key : Bytes,
) -> Result[EffectCheckpointCustody, NativePublicationStoreIssue] {
  self.with_read(fn(store_read) {
    self.restore_effect_checkpoint_custody_in_scope(
      store_read, checkpoint, continuation_wire, store_authority, crypto, key,
    )
  })
}

///|
fn Store::restore_effect_checkpoint_custody_in_scope(
  self : Store,
  store_read : @sqlite.NativeStoreRead,
  checkpoint : @checkpoint.SealedCheckpoint,
  continuation_wire : String,
  store_authority : String,
  crypto : @signature.Library,
  key : Bytes,
) -> Result[EffectCheckpointCustody, NativePublicationStoreIssue] {
  match require_store_open(self) {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  let custody = match
    self.prepare_effect_checkpoint_custody_in_scope(
      checkpoint, continuation_wire, store_authority, crypto, key,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  for physical in [custody.continuation, custody.checkpoint] {
    match physical.read(store_read) {
      Ok(_) | Err(Database(@sqlite.NotFound)) => ()
      Err(issue) => return Err(issue)
    }
  }
  Ok(custody)
}

///|
/// Read the original persisted continuation without candidate body bytes.
/// The caller selects the sealed Checkpoint from trusted original custody;
/// Store authority, AEAD role/CID, digest and final paired readback remain
/// mandatory. Unlike an unfinished-persist continuation, missing/retired
/// records cannot produce a confirmed handle. This grants no disclosure or
/// resume permission and makes no Store write or capacity reservation.
pub fn NativePublicationRead::effect_checkpoint_restore_construction(
  read : NativePublicationRead,
  checkpoint : @checkpoint.SealedCheckpoint,
) -> Result[
  (@sqlite.NativeJournalHeader, PrivateEvidenceCustodyConstruction),
  NativePublicationStoreIssue,
] {
  guard read.live else { return Err(InvalidConfiguration) }
  let self = read.store
  let store_read = read.rows
  match require_store_open(self) {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  guard @run_host.client_effect_run_checkpoint(checkpoint) else {
    return Err(InvalidConfiguration)
  }
  // Scalar SQLite metadata only, before ciphertext, plaintext or JSON is
  // constructed. The coupled read below rechecks this exact revision/extent.
  let header = match
    store_read.observe_body_extent(
      "effect_continuation_custody",
      checkpoint.checkpoint_cid,
    ) {
    Ok(value) => value
    Err(issue) => return Err(Database(issue))
  }
  if header.revision != 0L ||
    header.body_bytes <= 0L ||
    header.body_bytes > self.max_record_bytes.to_int64() {
    return Err(RecoveryRequired)
  }
  // A canonical encrypted envelope is larger than its plaintext. Until
  // authentication proves that envelope, charge its observed extent as an
  // upper bound, including malformed-envelope parsing and refusal.
  guard private_evidence_envelope_construction(header.body_bytes)
    is Some(continuation) &&
    private_evidence_custody_wire_construction(checkpoint.wire)
    is Some(checkpoint_layout) else {
    return Err(InvalidConfiguration)
  }
  let a = continuation.retained
  let b = checkpoint_layout.retained
  let e = continuation.workspace
  let f = checkpoint_layout.workspace
  Ok(
    (
      header,
      {
        retained: {
          record_headers: a.record_headers + b.record_headers + 2L,
          reference_slots: a.reference_slots + b.reference_slots + 2L,
          scalar_words: a.scalar_words + b.scalar_words,
          // The newly decrypted continuation survives beside both restored
          // custody handles. The Checkpoint wire remains its original borrow.
          owned_utf16_units: a.owned_utf16_units +
          b.owned_utf16_units +
          header.body_bytes,
          owned_wire_bytes: a.owned_wire_bytes + b.owned_wire_bytes,
        },
        // Both conservative workspaces cover the pair's sequential confirm and
        // the first decrypted continuation while its wrappers are constructed.
        workspace: {
          record_headers: e.record_headers + f.record_headers,
          reference_slots: e.reference_slots + f.reference_slots,
          scalar_words: e.scalar_words + f.scalar_words,
          owned_utf16_units: e.owned_utf16_units + f.owned_utf16_units,
          owned_wire_bytes: e.owned_wire_bytes + f.owned_wire_bytes,
        },
        envelope_bytes: Int32::max(
          continuation.envelope_bytes,
          checkpoint_layout.envelope_bytes,
        ),
      },
    ),
  )
}

///|
/// Observe construction first when restoring under a funded caller. An exact
/// extent is a bounded-read precondition, never custody, capacity or authority.
pub fn Store::restore_confirmed_effect_checkpoint_custody(
  self : Store,
  checkpoint : @checkpoint.SealedCheckpoint,
  store_authority : String,
  crypto : @signature.Library,
  key : Bytes,
  continuation_extent~ : @sqlite.NativeJournalHeader? = None,
) -> Result[EffectCheckpointCustody, NativePublicationStoreIssue] {
  self.with_read(fn(store_read) {
    self.restore_confirmed_effect_checkpoint_custody_in_scope(
      store_read,
      checkpoint,
      store_authority,
      crypto,
      key,
      (custody, _) => custody,
      continuation_extent~,
    )
  })
}

///|
type NativeRestoredEffectCheckpoint = (
  EffectCheckpointCustody,
  @checkpoint.PersistedCheckpoint,
  String,
)

///|
type ObservedEffectCheckpoint[Plan] = (
  @run_host.ClientJournalOriginalDataStamp?,
  NativeRestoredEffectCheckpoint,
  Plan,
)

///|
// The same entered Read supplies the extent and its body. After funding,
// retain the canonical snapshot until both encrypted records are confirmed.
pub fn[Plan, Issue] Store::observe_restored_effect_checkpoint(
  self : Store,
  checkpoint : @checkpoint.SealedCheckpoint,
  store_authority : String,
  crypto : @signature.Library,
  fund : (PrivateEvidenceCustodyConstruction) -> Result[(Bytes, Plan), Issue],
  entry : NativePublicationReadEntry,
  journal_write~ : @sqlite.NativeStoreWrite? = None,
) -> Result[
  Result[(NativeRestoredEffectCheckpoint, Plan), Issue],
  NativePublicationStoreIssue,
] {
  let canonical = self.canonical_publication
  if canonical && self.operation_original is None {
    return Err(InvalidConfiguration)
  }
  let read_entry = match journal_write {
    None => entry
    Some(write) =>
      journal_publication_read_entry(self.database, write.read_access())
  }
  let observed : Result[Result[ObservedEffectCheckpoint[Plan], Issue], _] = read_entry.with_read(
    self,
    read => {
      if journal_write is Some(_) {
        match self.database.transaction_state() {
          Ok(@sqlite.ActiveSqliteTransaction) => ()
          Ok(@sqlite.NoActiveSqliteTransaction) =>
            return Err(InvalidConfiguration)
          Err(issue) => return Err(Database(issue))
        }
      }
      let (extent, layout) = match
        read.effect_checkpoint_restore_construction(checkpoint) {
        Ok(value) => value
        Err(issue) => return Err(issue)
      }
      let (key, plan) = match fund(layout) {
        Ok(value) => value
        Err(issue) => return Ok(Err(issue))
      }
      let restore = (stamp, fixed_snapshot) => {
        self
        .restore_confirmed_effect_checkpoint_custody_in_scope(
          read.rows,
          checkpoint,
          store_authority,
          crypto,
          key,
          (custody, pair) => (custody, pair.0, pair.1),
          continuation_extent=Some(extent),
          fixed_snapshot~,
        )
        .bind(pair => {
          if fixed_snapshot {
            Ok(Ok((stamp, pair, plan)))
          } else {
            let (custody, _, _) = pair
            custody
            .confirm_in_scope(read.rows)
            .map(pair => Ok((stamp, (custody, pair.0, pair.1), plan)))
          }
        })
      }
      if !canonical {
        return restore(None, false)
      }
      let restore_canonical = () => {
        self
        .observe_publication_read_stamp(read.rows)
        .bind(stamp => restore(stamp, true))
      }
      if journal_write is Some(_) {
        // The caller owns the active Write and its transaction boundary.
        self
        .require_original_publication_database_file()
        .bind(_ => restore_canonical())
        .bind(value => {
          self.require_original_publication_database_file().map(_ => value)
        })
      } else {
        self.with_canonical_publication_snapshot(restore_canonical)
      }
    },
  )
  match observed {
    Ok(Ok((stamp, pair, plan))) => {
      if canonical {
        pair.0.saved_observation = Some({ stamp, })
      }
      Ok(Ok((pair, plan)))
    }
    Ok(Err(issue)) => Ok(Err(issue))
    Err(issue) => {
      if canonical {
        self.invalidate_publication_read_generation()
      }
      Err(issue)
    }
  }
}

///|
/// Refresh the original encrypted pair inside the same physical snapshot.
pub fn EffectCheckpointCustody::reobserve_saved_pair(
  self : EffectCheckpointCustody,
  retained_bytes : Int64,
  workspace_bytes : Int64,
  contiguous_bytes : Int64,
  entry : NativePublicationReadEntry,
) -> Result[Unit, NativePublicationStoreIssue] {
  let store = self.checkpoint.store
  guard store.canonical_publication &&
    store.operation_original is Some(original) &&
    self.saved_observation is Some(prior) &&
    retained_bytes >= 0L &&
    workspace_bytes >= 0L &&
    @resources.valid_working_placement(contiguous_bytes) &&
    @execution.checked_preparation_add_product(
      retained_bytes, workspace_bytes, 1L,
    )
    is Some(fallback_execution) else {
    return Err(InvalidConfiguration)
  }
  self.saved_observation = None
  let observe = fn(read : NativePublicationRead) {
    store.with_canonical_publication_snapshot(() => {
      self.reobserve_saved_pair_in_snapshot(read.rows, prior.stamp, () => {
        original
        .prepare_publication_construction(
          retained_bytes, fallback_execution, contiguous_bytes, false,
        )
        .map_err(issue => Database(issue))
      })
    })
  }
  match entry.with_read(store, observe) {
    Ok(stamp) => {
      self.saved_observation = Some({ stamp, })
      Ok(())
    }
    Err(issue) => {
      store.invalidate_publication_read_generation()
      Err(issue)
    }
  }
}

///|
fn EffectCheckpointCustody::reobserve_saved_pair_in_snapshot(
  self : EffectCheckpointCustody,
  store_read : @sqlite.NativeStoreRead,
  previous : @run_host.ClientJournalOriginalDataStamp?,
  fund_fallback : () -> Result[Unit, NativePublicationStoreIssue],
) -> Result[
  @run_host.ClientJournalOriginalDataStamp?,
  NativePublicationStoreIssue,
] {
  let stamp = match
    self.checkpoint.store.observe_publication_read_stamp(store_read) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  if stamp is Some(current) &&
    previous is Some(previous) &&
    previous.same_original_data(current) {
    return Ok(stamp)
  }
  fund_fallback().bind(_ => self.confirm_in_scope(store_read).map(_ => stamp))
}

///|
fn[T] Store::restore_confirmed_effect_checkpoint_custody_in_scope(
  self : Store,
  store_read : @sqlite.NativeStoreRead,
  checkpoint : @checkpoint.SealedCheckpoint,
  store_authority : String,
  crypto : @signature.Library,
  key : Bytes,
  confirmed : (
    EffectCheckpointCustody,
    (@checkpoint.PersistedCheckpoint, String),
  ) -> T,
  continuation_extent~ : @sqlite.NativeJournalHeader? = None,
  fixed_snapshot~ : Bool = false,
) -> Result[T, NativePublicationStoreIssue] {
  match require_store_open(self) {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  if self.closed {
    return Err(Closed)
  }
  if store_authority != self.authority_cid {
    return Err(StateCollision)
  }
  guard @run_host.client_effect_run_checkpoint(checkpoint) else {
    return Err(InvalidConfiguration)
  }
  let holding = checkpoint.checkpoint_cid
  let observed = match continuation_extent {
    Some(header) =>
      store_read.read_exact_body_extent(
        "effect_continuation_custody", holding, header,
      )
    None =>
      read_publication_bounded_row(
        store_read,
        "effect_continuation_custody",
        holding,
        self.max_record_bytes.to_int64(),
      )
  }
  let row = match observed {
    Ok(value) => value
    Err(issue) => return Err(Database(issue))
  }
  let terminal = "{\"checkpoint_cid\":\"" +
    holding +
    "\",\"cleanup_complete\":true}"
  if row.body == @utf8.encode(terminal) {
    if row.revision != 0L && row.revision != 1L {
      return Err(StateCollision)
    }
    return Err(RecoveryRequired)
  }
  if row.revision != 0L {
    return Err(StateCollision)
  }
  let plain = match
    crypto.open_private_evidence(
      key,
      "continuation_record",
      checkpoint.checkpoint.continuation_state_cid,
      row.body,
    ) {
    Ok(value) => value
    Err(issue) => return Err(PrivateEvidence(issue))
  }
  let original_wire = match
    original_effect_checkpoint_continuation(
      checkpoint,
      plain,
      self.max_record_bytes.to_int64(),
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  if fixed_snapshot {
    let custody = match
      self.prepare_effect_checkpoint_custody_in_scope(
        checkpoint, original_wire, store_authority, crypto, key,
      ) {
      Ok(value) => value
      Err(issue) => return Err(issue)
    }
    // The continuation was already authenticated under the same snapshot.
    // Keep the exact ciphertext extent and original wire checks of read().
    if row.body.length().to_int64() != custody.continuation.reservation_bytes ||
      plain != @utf8.encode(custody.continuation.wire) {
      return Err(StateCollision)
    }
    return custody
      .confirm_checkpoint_in_scope(store_read)
      .map(pair => confirmed(custody, pair))
  }
  let custody = match
    self.restore_effect_checkpoint_custody_in_scope(
      store_read, checkpoint, original_wire, store_authority, crypto, key,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  // Recheck both original records after decryption/preparation. Partial writes
  // and concurrent retirement stay unconfirmed; no replacement persist runs.
  custody.confirm_in_scope(store_read).map(pair => confirmed(custody, pair))
}

///|
pub fn EffectCheckpointCustody::retry_cleanup(
  self : EffectCheckpointCustody,
) -> Result[Bool, NativePublicationStoreIssue] {
  self.checkpoint.store.with_write(
    fn(store_write) { self.retry_cleanup_in_scope(store_write) },
    cleanup_work=true,
  )
}

///|
fn EffectCheckpointCustody::retry_cleanup_in_scope(
  self : EffectCheckpointCustody,
  store_write : @sqlite.NativeStoreWrite,
) -> Result[Bool, NativePublicationStoreIssue] {
  let checkpoint = match self.checkpoint.retry_cleanup(store_write) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  self.continuation.retry_cleanup(store_write).map(value => value || checkpoint)
}

///|
pub fn EffectCheckpointCustody::reserved_bytes(
  self : EffectCheckpointCustody,
) -> Int64 {
  self.checkpoint.reserved_bytes() + self.continuation.reserved_bytes()
}

///|
pub fn EffectCheckpointCustody::same_binding(
  self : EffectCheckpointCustody,
  other : EffectCheckpointCustody,
) -> Bool {
  self.checkpoint.same_binding(other.checkpoint) &&
  self.continuation.same_binding(other.continuation)
}
