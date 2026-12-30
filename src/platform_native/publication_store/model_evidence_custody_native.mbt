///|
// Per-call evidence uses the existing encrypted Store transaction, capacity,
// readback and tombstone owner. It does not issue a Model call, settlement ACK,
// ObservationSet, Result or current execution permission.
struct ModelEvidenceCustody {
  private_custody : PrivateEffectEvidenceCustody
  original : @publication.RunEvidenceValue
}

///|
let model_raw_descriptor_aad_role : String = "model_raw_response_descriptor"

///|
let model_raw_descriptor_max_wire : Int32 = 8192

///|
/// Quote this original private wire before UTF8, AEAD or Store construction.
/// The same private custody constructor/readback serves Model and Effect.
/// Its disk reservation cannot fund any of this live representation.
pub fn Store::private_evidence_custody_construction(
  self : Store,
  wire : String,
) -> PrivateEvidenceCustodyConstruction? {
  if self.closed || self.retiring {
    return None
  }
  guard private_evidence_custody_wire_construction(
      wire,
      self.private_record_evidence_extent(),
    )
    is Ok(layout) &&
    layout.envelope_bytes <= self.max_record_bytes else {
    return None
  }
  Some(layout)
}

///|
// The descriptor's canonical JSON has no literal line break. The encrypted
// plaintext is that exact descriptor, a separator and the exact raw bytes in
// Base64. In particular a non-UTF8 provider refusal is still stored verbatim.
fn model_raw_evidence_plaintext(
  descriptor : String,
  content_cid : String,
  byte_count : Int32,
  bytes : Bytes,
) -> Result[String, NativePublicationStoreIssue] {
  if bytes.length() != byte_count || "sha256:" + @sha.hex(bytes) != content_cid {
    return Err(DigestMismatch)
  }
  Ok(descriptor + "\n" + @base64.encode(bytes))
}

///|
/// Measure before hashing, Base64, packing, AEAD or readback. The descriptor
/// and HTTP byte array remain borrowed from the original Call. The caller
/// admits these quantities on its existing Native Read before preparation.
pub fn Store::model_raw_evidence_custody_construction(
  self : Store,
  original : @publication.BoundModelRawResponse,
) -> PrivateEvidenceCustodyConstruction? {
  if self.closed ||
    self.retiring ||
    !@publication.model_raw_response_matches_store(original, self.authority_cid) {
    return None
  }
  let (_, _, descriptor, _, count) = @publication.model_raw_response_store_binding(
    original,
  )
  guard @scalar.admit_utf8_length(descriptor, model_raw_descriptor_max_wire)
    is Ok(descriptor_bytes) else {
    return None
  }
  let encoded = raw_base64_bytes(count.to_int64())
  let plaintext = descriptor_bytes.to_int64() + 1L + encoded
  let extent = self.private_record_evidence_extent()
  guard count >= 0 &&
    plaintext <= extent.limit().to_int64() &&
    private_evidence_custody_construction(plaintext.to_int(), extent)
    is Some(layout) &&
    layout.envelope_bytes <= self.max_record_bytes else {
    return None
  }
  // Besides the existing private custody, this path owns its joined plaintext
  // and temporary Base64/concat backing. Hashing includes its bounded state,
  // word schedule, digest and encoded CID.
  let retained = layout.retained
  let workspace = layout.workspace
  Some({
    envelope_bytes: layout.envelope_bytes,
    retained: {
      ..retained,
      owned_utf16_units: retained.owned_utf16_units + plaintext,
    },
    workspace: {
      record_headers: workspace.record_headers + 20L,
      reference_slots: workspace.reference_slots + 24L,
      scalar_words: workspace.scalar_words + 24L,
      owned_utf16_units: workspace.owned_utf16_units + 2L * plaintext + 128L,
      owned_wire_bytes: workspace.owned_wire_bytes + 512L,
    },
  })
}

///|
/// Prepare encrypted custody for this exact bound descriptor and byte array.
/// The original Model caller owns authority/currentness and retains the child
/// through persist and authenticated readback. Preparation is not a Raw ACK.
pub fn Store::prepare_model_raw_evidence_custody(
  self : Store,
  original : @publication.BoundModelRawResponse,
  bytes : Bytes,
  crypto : @signature.Library,
  key : Bytes,
  retain~ : (ModelEvidenceCustody) -> Unit = _ => (),
) -> Result[ModelEvidenceCustody, NativePublicationStoreIssue] {
  self.with_read(fn(_) {
    match require_store_open(self) {
      Ok(_) => ()
      Err(issue) => return Err(issue)
    }
    guard @publication.model_raw_response_matches_store(
      original,
      self.authority_cid,
    ) else {
      return Err(StateCollision)
    }
    guard self.model_raw_evidence_custody_construction(original) is Some(_) else {
      return Err(InvalidConfiguration)
    }
    self
    .prepare_model_raw_payload_in_scope(
      @publication.model_raw_response_store_binding(original),
      bytes,
      crypto,
      key,
    )
    .map(private_custody => {
      let child = {
        private_custody,
        original: @publication.model_raw_response_value(original),
      }
      // Custody must be reachable even if leaving the Store scope fails.
      retain(child)
      child
    })
  })
}

///|
/// Finish only the existing Store scope return. True means that the actual
/// parent Store has already closed, so the failed caller may drop this alias.
/// No SQL, evidence retirement, tombstone or confirmation is attempted here.
pub fn ModelEvidenceCustody::reconcile_original_store_return(
  self : ModelEvidenceCustody,
) -> Result[Bool, NativePublicationStoreIssue] {
  let store = self.private_custody.store
  store.reconcile_original_return().map(_ => store.closed)
}

///|
fn Store::prepare_model_raw_payload_in_scope(
  self : Store,
  selection : (String, String, String, String, Int32),
  bytes : Bytes,
  crypto : @signature.Library,
  key : Bytes,
) -> Result[PrivateEffectEvidenceCustody, NativePublicationStoreIssue] {
  let (cid, holding, descriptor, content, count) = selection
  let wire = match
    model_raw_evidence_plaintext(descriptor, content, count, bytes) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let terminal = "{\"cleanup_complete\":true,\"evidence_cid\":\"" +
    cid +
    "\",\"version\":\"actql-native-model-evidence-custody/0.1\"}"
  prepare_private_effect_custody(
    self, holding, "model_raw_response", cid, wire, "model_evidence_custody", "model-evidence",
    terminal, crypto, key,
  )
}

///|
/// One generation-zero entered Raw point. Its plaintext stays inside Store.
struct ModelEnteredRawReadExtent {
  store : Store
  cid : String
  holding : String
  descriptor : String
  content : String
  count : Int32
  header : @sqlite.NativeJournalHeader
  reference : @run_host.ClientModelEvidenceFileReference?
}

///|
/// Select the entered payload from the same bound Raw descriptor. The caller
/// must fund the actual point's transient construction on its current Read.
pub fn NativePublicationRead::model_entered_raw_read_construction(
  read : NativePublicationRead,
  raw : @publication.BoundModelRawResponse,
) -> Result[
  (ModelEnteredRawReadExtent, PrivateEvidenceCustodyConstruction),
  NativePublicationStoreIssue,
] {
  guard read.live else { return Err(InvalidConfiguration) }
  let self = read.store
  let (status, eof, _) = @publication.model_raw_response_transport_facts(raw)
  guard eof &&
    status >= 200 &&
    status < 300 &&
    @publication.model_raw_response_matches_store(raw, self.authority_cid) else {
    return Err(StateCollision)
  }
  let selection = @publication.model_raw_response_store_binding(raw)
  self.observe_entered_model_raw_extent(selection, read.rows)
}

///|
fn Store::observe_entered_model_raw_extent(
  self : Store,
  selection : (String, String, String, String, Int32),
  store_read : @sqlite.NativeStoreRead,
) -> Result[
  (ModelEnteredRawReadExtent, PrivateEvidenceCustodyConstruction),
  NativePublicationStoreIssue,
] {
  match require_store_open(self) {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  let (cid, holding, descriptor, content, count) = selection
  guard count >= 0 &&
    @scalar.admit_utf8_length(descriptor, model_raw_descriptor_max_wire)
    is Ok(descriptor_bytes) else {
    return Err(InvalidConfiguration)
  }
  let encoded = raw_base64_bytes(count.to_int64())
  let plaintext = descriptor_bytes.to_int64() + 1L + encoded
  let extent = self.private_record_evidence_extent()
  guard plaintext <= extent.limit().to_int64() &&
    private_evidence_custody_construction(plaintext.to_int(), extent)
    is Some(layout) else {
    return Err(InvalidConfiguration)
  }
  let header = match
    store_read.observe_body_extent("model_evidence_custody", holding) {
    Ok(value) => value
    Err(issue) => return Err(Database(issue))
  }
  let reference = match
    read_model_evidence_file_reference(
      store_read,
      holding,
      header,
      self.max_record_bytes,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let size = reference
    .map(value => value.bytes.to_int64())
    .unwrap_or(header.body_bytes)
  guard header.revision == 0L &&
    size == layout.envelope_bytes.to_int64() &&
    size <= self.max_record_bytes.to_int64() else {
    return Err(RecoveryRequired)
  }
  let workspace = layout.workspace
  Ok(
    (
      {
        store: self,
        cid,
        holding,
        descriptor,
        content,
        count,
        header,
        reference,
      },
      {
        ..layout,
        workspace: {
          record_headers: workspace.record_headers + 20L,
          reference_slots: workspace.reference_slots + 24L,
          scalar_words: workspace.scalar_words + 24L,
          owned_utf16_units: workspace.owned_utf16_units +
          plaintext +
          encoded +
          128L,
          owned_wire_bytes: workspace.owned_wire_bytes + count.to_int64() + 512L,
        },
      },
    ),
  )
}

///|
/// Authenticate and hash the original entered response. No provider decoding
/// or plaintext leaves this operation, and it cannot enter or settle a Call.
pub fn NativePublicationRead::verify_original(
  read : NativePublicationRead,
  self : ModelEnteredRawReadExtent,
  crypto : @signature.Library,
  key : Bytes,
) -> Result[Unit, NativePublicationStoreIssue] {
  guard read.live && physical_equal(read.store, self.store) else {
    return Err(InvalidConfiguration)
  }
  self.store
  .read_original_model_evidence_wire(
    read.rows,
    self.holding,
    self.header,
    self.reference,
    "model_raw_response",
    self.cid,
    crypto,
    key,
  )
  .bind(wire => {
    let at = self.descriptor.length()
    guard wire.length().to_int64() ==
      at.to_int64() + 1L + raw_base64_bytes(self.count.to_int64()) &&
      wire.has_prefix(self.descriptor) &&
      wire[at] == '\n' else {
      return Err(StateCollision)
    }
    let payload = wire[at + 1:]
    let bytes = @base64.decode(payload) catch {
      _ => return Err(StateCollision)
    }
    guard bytes.length() == self.count &&
      @base64.encode(bytes)[:] == payload &&
      "sha256:" + @sha.hex(bytes) == self.content else {
      return Err(DigestMismatch)
    }
    Ok(())
  })
}

///|
/// The trusted Model caller supplies its original admitted evidence and the
/// same Run/Scope/Slot/attempt. Fund this constructor, encryption, readback and
/// failed-child overlap BEFORE calling; Store disk quota is independent.
pub fn Store::prepare_model_evidence_custody(
  self : Store,
  definition : @publication.PublicationContract,
  scope_cid : String,
  slot_cid : String,
  attempt_cid : String,
  original : @publication.RunEvidenceValue,
  crypto : @signature.Library,
  key : Bytes,
  raw_descriptor~ : @publication.BoundModelRawResponse? = None,
) -> Result[ModelEvidenceCustody, NativePublicationStoreIssue] {
  self.with_read(fn(_) {
    self.prepare_model_evidence_custody_in_scope(
      definition,
      scope_cid,
      slot_cid,
      attempt_cid,
      original,
      crypto,
      key,
      raw_descriptor~,
    )
  })
}

///|
fn Store::prepare_model_evidence_custody_in_scope(
  self : Store,
  definition : @publication.PublicationContract,
  scope_cid : String,
  slot_cid : String,
  attempt_cid : String,
  original : @publication.RunEvidenceValue,
  crypto : @signature.Library,
  key : Bytes,
  raw_descriptor~ : @publication.BoundModelRawResponse? = None,
) -> Result[ModelEvidenceCustody, NativePublicationStoreIssue] {
  match require_store_open(self) {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  let role = @publication.run_evidence_value_name(original)
  let kind = if role == "model_raw_response" {
    guard raw_descriptor is Some(raw) &&
      @publication.model_raw_response_matches_store(raw, self.authority_cid) else {
      return Err(StateCollision)
    }
    let (cid, entered_holding, wire, _, _) = @publication.model_raw_response_store_binding(
      raw,
    )
    let (_, eof, _) = @publication.model_raw_response_transport_facts(raw)
    guard eof &&
      cid == @publication.run_evidence_value_identity(original) &&
      wire == @publication.run_evidence_value_json(original) &&
      @scalar.admit_utf8_length(wire, model_raw_descriptor_max_wire) is Ok(_) &&
      @publication.model_scoped_private_holding_cid(
        definition,
        self.authority_cid,
        scope_cid,
        slot_cid,
        attempt_cid,
        1,
        "entered",
        role,
      ) ==
      Some(entered_holding) else {
      return Err(StateCollision)
    }
    model_raw_descriptor_aad_role
  } else if raw_descriptor is None &&
    [
      "model_call_attempt", "model_attempt_accounting", "model_attempt_outcome",
      "model_dispatch_authority", "model_slot_capture", "model_invocation_evidence",
      "model_capture_bundle", "model_attachment_admission",
    ].contains(role) {
    role
  } else {
    return Err(InvalidConfiguration)
  }
  let holding = match
    @publication.model_scoped_private_holding_cid(
      definition,
      self.authority_cid,
      scope_cid,
      slot_cid,
      attempt_cid,
      1,
      "settled",
      role,
    ) {
    Some(value) => value
    None => return Err(InvalidConfiguration)
  }
  let cid = @publication.run_evidence_value_identity(original)
  let terminal = "{\"cleanup_complete\":true,\"evidence_cid\":\"" +
    cid +
    "\",\"version\":\"actql-native-model-evidence-custody/0.1\"}"
  prepare_private_effect_custody(
    self,
    holding,
    kind,
    cid,
    @publication.run_evidence_value_json(original),
    "model_evidence_custody",
    "model-evidence",
    terminal,
    crypto,
    key,
  ).map(private_custody => { private_custody, original, })
}

///|
/// The existing file reference has a smaller fixed size than inline ciphertext.
fn read_model_evidence_file_reference(
  read : @sqlite.NativeStoreRead,
  holding : String,
  header : @sqlite.NativeJournalHeader,
  maximum : Int32,
) -> Result[
  @run_host.ClientModelEvidenceFileReference?,
  NativePublicationStoreIssue,
] {
  if header.body_bytes !=
    @run_host.CLIENT_MODEL_EVIDENCE_FILE_REFERENCE_BYTES.to_int64() {
    return Ok(None)
  }
  let row = match
    read.read_exact_body_extent("model_evidence_custody", holding, header) {
    Ok(value) => value
    Err(issue) => return Err(Database(issue))
  }
  guard row.revision == 0L &&
    @run_host.ClientModelEvidenceFileReference::decode(row.body, maximum)
    is Some(reference) else {
    return Err(StateCollision)
  }
  Ok(Some(reference))
}

///|
fn Store::read_model_evidence_parts_reference(
  self : Store,
  read : @sqlite.NativeStoreRead,
  holding : String,
  header : @sqlite.NativeJournalHeader,
  maximum : Int32,
) -> Result[PrivateEvidenceRecordParts?, NativePublicationStoreIssue] {
  if header.body_bytes != effect_capture_parts_reference_bytes.to_int64() {
    return Ok(None)
  }
  read
  .read_exact_body_extent(MODEL_EVIDENCE_CUSTODY, holding, header)
  .map_err(issue => Database(issue))
  .bind(row => {
    guard row.revision == 0L else { return Err(StateCollision) }
    self.decode_private_evidence_parts_bounded(row.body, maximum)
  })
}

///|
priv enum ModelSettlementEvidenceStorage {
  InlineModelEvidence
  ModelEvidenceFile(@run_host.ClientModelEvidenceFileReference)
  ModelEvidenceParts(PrivateEvidenceRecordParts)
}

///|
/// One selected settlement leaf retains its original observed extent.
/// The caller owns the exact Journal locator and must fund the returned layout.
struct ModelSettlementReadExtent {
  store : Store
  holding : String
  evidence_cid : String
  aad_role : String
  max_wire : Int32
  header : @sqlite.NativeJournalHeader
  storage : ModelSettlementEvidenceStorage
}

///|
/// Inspect a settled leaf selected by the original Attempt and Store.
/// This reads SQLite geometry before ciphertext or provider body allocation.
pub fn NativePublicationRead::model_settlement_restore_construction(
  read : NativePublicationRead,
  definition : @publication.PublicationContract,
  scope_cid : String,
  slot_cid : String,
  attempt_cid : String,
  role : ModelSettlementReadRole,
  evidence_cid : String,
) -> Result[
  (ModelSettlementReadExtent, PrivateEvidenceCustodyConstruction),
  NativePublicationStoreIssue,
] {
  guard read.live else { return Err(InvalidConfiguration) }
  let self = read.store
  let store_read = read.rows
  match require_store_open(self) {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  let semantic_role = match role {
    Accounting => "model_attempt_accounting"
    Outcome => "model_attempt_outcome"
    Capture => "model_slot_capture"
    RawDescriptor => "model_raw_response"
    Invocation => "model_invocation_evidence"
    Attachment => "model_attachment_admission"
    CaptureBundle(_) => "model_capture_bundle"
  }
  let (aad_role, max_wire) = match role {
    RawDescriptor =>
      (model_raw_descriptor_aad_role, model_raw_descriptor_max_wire)
    CaptureBundle(maximum) =>
      (
        semantic_role,
        Int32::min(maximum, self.private_record_evidence_extent().limit()),
      )
    _ => (semantic_role, 16384)
  }
  if max_wire <= 0 {
    return Err(InvalidConfiguration)
  }
  guard @publication.model_scoped_private_holding_cid(
      definition,
      self.authority_cid,
      scope_cid,
      slot_cid,
      attempt_cid,
      1,
      "settled",
      semantic_role,
    )
    is Some(holding) else {
    return Err(InvalidConfiguration)
  }
  let header = match
    store_read.observe_body_extent("model_evidence_custody", holding) {
    Ok(value) => value
    Err(issue) => return Err(Database(issue))
  }
  let maximum = raw_cipher_envelope_bytes(max_wire.to_int64())
  let single_record_maximum = maximum.min(self.max_record_bytes.to_int64())
  let parts = match
    self.read_model_evidence_parts_reference(
      store_read,
      holding,
      header,
      maximum.to_int(),
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let reference = match
    read_model_evidence_file_reference(
      store_read,
      holding,
      header,
      single_record_maximum.to_int(),
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let (size, layout, storage) = match parts {
    Some(parts) => {
      let size = parts.reference.bytes.to_int64()
      guard private_evidence_envelope_construction(
          size,
          @publication.EvidenceLeaf,
        )
        is Some(layout) else {
        return Err(RecoveryRequired)
      }
      (
        size,
        effect_capture_parts_construction(layout, parts.reference.bytes),
        ModelEvidenceParts(parts),
      )
    }
    None => {
      let size = reference
        .map(value => value.bytes.to_int64())
        .unwrap_or(header.body_bytes)
      guard size <= single_record_maximum &&
        private_evidence_envelope_construction(
          size,
          self.private_record_evidence_extent(),
        )
        is Some(layout) else {
        return Err(RecoveryRequired)
      }
      let storage = match reference {
        Some(reference) => ModelEvidenceFile(reference)
        None => InlineModelEvidence
      }
      (size, layout, storage)
    }
  }
  guard header.revision == 0L else { return Err(RecoveryRequired) }
  let retained = {
    ..layout.retained,
    owned_utf16_units: layout.retained.owned_utf16_units + size,
  }
  Ok(
    (
      {
        store: self,
        holding,
        evidence_cid,
        aad_role,
        max_wire,
        header,
        storage,
      },
      { ..layout, retained, },
    ),
  )
}

///|
/// Open the same bounded extent using the original role and CID. The caller
/// admits this wire against the retained Run, Scope, Slot and Attempt.
pub fn NativePublicationRead::read_original_wire(
  read : NativePublicationRead,
  self : ModelSettlementReadExtent,
  crypto : @signature.Library,
  key : Bytes,
) -> Result[String, NativePublicationStoreIssue] {
  guard read.live && physical_equal(read.store, self.store) else {
    return Err(InvalidConfiguration)
  }
  let wire = match self.storage {
    ModelEvidenceParts(parts) => {
      guard @publication.private_evidence_aad(self.aad_role, self.evidence_cid)
        is Some(aad) else {
        return Err(PrivateEvidence(InvalidInput))
      }
      self.store
      .read_model_evidence_parts_reference(
        read.rows,
        self.holding,
        self.header,
        parts.reference.bytes,
      )
      .bind(observed => {
        guard observed is Some(original) && original.encode() == parts.encode() else {
          return Err(StateCollision)
        }
        original.read(read.rows, self.holding)
      })
      .bind(envelope => {
        open_original_private_evidence(
          crypto,
          key,
          aad,
          envelope,
          @publication.EvidenceLeaf,
        )
      })
      .bind(body => {
        let wire = @utf8.decode(body) catch { _ => return Err(StateCollision) }
        Ok(wire)
      })
    }
    InlineModelEvidence | ModelEvidenceFile(_) => {
      let reference = match self.storage {
        ModelEvidenceFile(reference) => Some(reference)
        _ => None
      }
      self.store.read_original_model_evidence_wire(
        read.rows,
        self.holding,
        self.header,
        reference,
        self.aad_role,
        self.evidence_cid,
        crypto,
        key,
      )
    }
  }
  wire.bind(wire => {
    if @scalar.admit_utf8_length(wire, self.max_wire) is Ok(_) {
      Ok(wire)
    } else {
      Err(StateCollision)
    }
  })
}

///|
fn Store::read_original_model_evidence_wire(
  self : Store,
  rows : @sqlite.NativeStoreRead,
  holding : String,
  header : @sqlite.NativeJournalHeader,
  reference : @run_host.ClientModelEvidenceFileReference?,
  role : String,
  cid : String,
  crypto : @signature.Library,
  key : Bytes,
) -> Result[String, NativePublicationStoreIssue] {
  guard reference is Some(reference) else {
    return self.read_private_evidence_wire_at_extent(
      "model_evidence_custody", holding, header, role, cid, crypto, key, rows,
    )
  }
  match
    read_model_evidence_file_reference(rows, holding, header, reference.bytes) {
    Ok(Some(observed)) if observed.bytes == reference.bytes &&
      observed.digest == reference.digest => ()
    Ok(_) => return Err(StateCollision)
    Err(issue) => return Err(issue)
  }
  self
  .open_private_model_file(holding, reference)
  .bind(envelope => self.open_record_evidence(crypto, key, role, cid, envelope))
  .bind(body => {
    let wire = @utf8.decode(body) catch { _ => return Err(StateCollision) }
    Ok(wire)
  })
}

///|
pub fn ModelEvidenceCustody::persist(
  self : ModelEvidenceCustody,
  capacity_refused~ : () -> Unit = () => (),
) -> Result[Unit, NativePublicationStoreIssue] {
  let child = self.private_custody
  let store = child.store
  let staged_refusal = Ref(false)
  let saved = store.with_write(fn(store_write) {
    if store.owns_model_evidence_files() {
      child.persist_model_evidence_file(store_write, staged_refusal~)
    } else {
      child.persist(store_write)
    }
  })
  // Observe only the mutation refusal that survived rollback and the Store
  // return. Transaction and readback errors retain their original custody.
  if staged_refusal.val && saved is Err(Database(CapacityExceeded)) {
    capacity_refused()
  }
  saved
}

///|
fn Store::owns_model_evidence_files(self : Store) -> Bool {
  self.uses_combined_publication() &&
  self.database.journal_durability() is @run_host.Durable &&
  self.database.uses_pinned_local_journal() &&
  !self.preserve_abandoned_results
}

///|
/// Keep the original Store transaction and authenticated readback. An
/// uncertain COMMIT leaves the same pending file for the writer's recovery.
fn PrivateEffectEvidenceCustody::persist_model_evidence_file(
  self : PrivateEffectEvidenceCustody,
  write : @sqlite.NativeStoreWrite,
  staged_refusal~ : Ref[Bool] = Ref(false),
) -> Result[Unit, NativePublicationStoreIssue] {
  let store = self.store
  guard @run_host.client_model_evidence_file_name(self.holding) is Some(name) else {
    return Err(InvalidConfiguration)
  }
  let rows = write.read_access()
  let committed_reference : Ref[Bytes?] = Ref(None)
  let authenticated = Ref(false)
  let recover_pending = verify_readback => {
    store
    .with_model_evidence_pending(create=false, (files, pending) => {
      match pending.inspect_file_generation(name) {
        Ok(None) => Ok(())
        Ok(Some(_)) =>
          // The original custody already funded this envelope.
          store.recover_model_evidence_file(
            rows,
            files,
            pending,
            name,
            bytes => bytes <= self.reservation_bytes,
            verify_readback~,
          )
        Err(issue) => Err(Filesystem(issue))
      }
    })
    .map(_ => ())
  }
  store
  .with_payload_admission_transaction(() => {
    match self.read(rows, model_files=true) {
      Ok((_, false)) => require_model_evidence_not_retiring(rows, self.holding)
      Ok((_, true)) => Err(RecoveryRequired)
      Err(Database(@sqlite.NotFound)) =>
        recover_pending((_, _) => Ok(())).bind(_ => {
          allocation_prepare(store, self.step_prefix + "-before-persist", () => {
            store
            .stage_model_evidence_envelope_in_scope(
              write,
              self.holding,
              self.envelope.length(),
              () => Ok(self.envelope),
            )
            .map(written => committed_reference.val = Some(written.body))
            .map_err(issue => {
              staged_refusal.val = issue is Database(CapacityExceeded)
              issue
            })
          })
        })
      Err(issue) => Err(issue)
    }
  })
  .bind(_ => {
    observe(store, self.step_prefix + "-persisted")
    allocation_prepare(store, self.step_prefix + "-after-persist-readback", () => {
      store
      .with_payload_admission_transaction(() => {
        recover_pending((row, envelope) => {
          // This proof belongs to the reference just committed by this save.
          // Recovery already read its original linked generation in full.
          if committed_reference.val != Some(row.body) {
            return Ok(())
          }
          self
          .authenticate_private_evidence_envelope(envelope)
          .map(_ => authenticated.val = true)
        })
      })
      .bind(_ => {
        if authenticated.val {
          return Ok(())
        }
        match self.read(rows, model_files=true) {
          Ok((_, false)) => Ok(())
          Ok((_, true)) => Err(RecoveryRequired)
          Err(issue) => Err(issue)
        }
      })
    })
  })
}

///|
/// Exact authenticated readback only. The original Model/Journal caller still
/// owes its own durable settlement and same-entry acknowledgement.
pub fn ModelEvidenceCustody::confirm(
  self : ModelEvidenceCustody,
) -> Result[@publication.RunEvidenceValue, NativePublicationStoreIssue] {
  self.private_custody.store.with_read(fn(store_read) {
    match self.private_custody.read(store_read, model_files=true) {
      Ok((_, false)) => Ok(self.original)
      Ok((_, true)) => Err(RecoveryRequired)
      Err(issue) => Err(issue)
    }
  })
}

///|
/// Called only by the owning Run after its original evidence retention ends.
/// Cancellation or a public terminal status alone cannot select retirement.
pub fn ModelEvidenceCustody::retry_cleanup(
  self : ModelEvidenceCustody,
) -> Result[Bool, NativePublicationStoreIssue] {
  self.private_custody.store.with_write(
    fn(store_write) {
      let child = self.private_custody
      if child.store.owns_model_evidence_files() {
        match child.retry_model_evidence_file_cleanup(store_write) {
          Ok(Some(retired)) => return Ok(retired)
          Ok(None) => ()
          Err(issue) => return Err(issue)
        }
      }
      child.retry_cleanup(store_write)
    },
    cleanup_work=true,
  )
}

///|
pub fn ModelEvidenceCustody::reserved_bytes(
  self : ModelEvidenceCustody,
) -> Int64 {
  self.private_custody.reserved_bytes()
}

///|
// Keep the existing no-revival tombstone after the active file reference is
// gone. It carries no evidence or capacity; its pending revision also keeps
// the exact generation available across an uncertain unlink or SQLite reply.
const MODEL_EVIDENCE_FILE_RETIREMENT : String = "model_evidence_file_retirement"

///|
fn require_model_evidence_not_retiring(
  rows : @sqlite.NativeStoreRead,
  holding : String,
) -> Result[Unit, NativePublicationStoreIssue] {
  match rows.read_header(MODEL_EVIDENCE_FILE_RETIREMENT, holding) {
    Err(@sqlite.NotFound) => Ok(())
    Ok(_) => Err(RecoveryRequired)
    Err(issue) => Err(Database(issue))
  }
}

///|
fn model_evidence_retirement_identity(value : UInt64) -> Bytes {
  Bytes::makei(8, index => (value >> (index * 8)).to_byte())
}

///|
fn model_evidence_retirement_word(value : BytesView) -> UInt64 {
  let mut word = 0UL
  for index in 0..<8 {
    word = word | (value[index].to_int().to_uint64() << (index * 8))
  }
  word
}

///|
fn PrivateEffectEvidenceCustody::retry_model_evidence_file_cleanup(
  self : PrivateEffectEvidenceCustody,
  write : @sqlite.NativeStoreWrite,
) -> Result[Bool?, NativePublicationStoreIssue] {
  let store = self.store
  guard !store.closed &&
    !store.retiring &&
    !self.transaction_uncertain &&
    store.database.transaction_state() is Ok(@sqlite.NoActiveSqliteTransaction) else {
    return Err(CleanupPending)
  }
  let rows = write.read_access()
  let marker = match
    rows.read_with_body_limit(
      MODEL_EVIDENCE_FILE_RETIREMENT,
      self.holding,
      (self.terminal.length() +
      @run_host.CLIENT_MODEL_EVIDENCE_FILE_REFERENCE_BYTES +
      16).to_int64(),
    ) {
    Ok(value) => Some(value)
    Err(@sqlite.NotFound) => None
    Err(issue) => return Err(Database(issue))
  }
  let row = match
    read_publication_bounded_row(
      rows,
      self.table,
      self.holding,
      self.reservation_bytes,
    ) {
    Ok(value) => value
    Err(@sqlite.NotFound) =>
      return match marker {
        Some(value) if value.revision == 1L && value.body == self.terminal =>
          Ok(Some(false))
        Some(_) => Err(StateCollision)
        None => self.fence_unstored_model_evidence(write).map(_ => None)
      }
    Err(issue) => return Err(Database(issue))
  }
  if row.body.length() != @run_host.CLIENT_MODEL_EVIDENCE_FILE_REFERENCE_BYTES &&
    marker is None {
    return Ok(None)
  }
  guard row.revision == 0L &&
    @run_host.ClientModelEvidenceFileReference::decode(
      row.body,
      self.reservation_bytes.to_int(),
    )
    is Some(reference) &&
    @run_host.client_model_evidence_file_name(self.holding) is Some(name) else {
    return Err(StateCollision)
  }
  let extent = reference.bytes.to_int64()
  let witness = store.with_model_evidence_pending(create=false, (files, pending) => {
    match pending.inspect_file_generation(name) {
      Ok(None) => ()
      Ok(Some(_)) => return Err(RecoveryRequired)
      Err(issue) => return Err(Filesystem(issue))
    }
    // Refuse an invalid charge before touching the physical original. The
    // completing transaction rereads the aggregate for concurrent siblings.
    match self.model_evidence_capacity_after_cleanup(rows, extent) {
      Ok(_) => ()
      Err(issue) => return Err(issue)
    }
    let observed = match files.inspect_file_generation(name) {
      Ok(value) => value
      Err(issue) => return Err(Filesystem(issue))
    }
    let offset = row.body.length()
    let generation : @filesystem.NativeFileGeneration = match marker {
      Some(value) => {
        guard value.revision == 0L &&
          value.body.length() == offset + 16 + self.terminal.length() &&
          value.body[:offset].equal_to_bytes(row.body) &&
          value.body[offset + 16:].equal_to_bytes(self.terminal) else {
          return Err(StateCollision)
        }
        {
          device: model_evidence_retirement_word(value.body[offset:offset + 8]),
          inode: model_evidence_retirement_word(
            value.body[offset + 8:offset + 16],
          ),
          size: extent,
        }
      }
      None => {
        guard observed is Some(generation) && generation.size == extent else {
          return Err(DigestMismatch)
        }
        generation
      }
    }
    if observed is Some(current) {
      guard current == generation else {
        return Err(Filesystem(@filesystem.GenerationMismatch))
      }
      match
        store
        .read_model_evidence_pending_generation(
          files, pending, name, generation, reference,
        )
        .bind(envelope => self.authenticate_private_evidence_envelope(envelope)) {
        Ok(_) => ()
        Err(issue) => return Err(issue)
      }
    }
    let body = row.body +
      model_evidence_retirement_identity(generation.device) +
      model_evidence_retirement_identity(generation.inode) +
      self.terminal
    if marker is None {
      // Commit the generation before unlinking. The active reference and
      // aggregate remain intact on both an ambiguous commit and a failed unlink.
      match
        store.with_payload_admission_transaction(() => {
          guard rows.read(self.table, self.holding) is Ok(current) &&
            current.revision == row.revision &&
            current.body == row.body else {
            return Err(StateCollision)
          }
          insert_owned_cleanup_record(
            write,
            store,
            MODEL_EVIDENCE_FILE_RETIREMENT,
            self.holding,
            body,
          )
          .map(_ => ())
          .map_err(issue => Database(issue))
        }) {
        Ok(_) => ()
        Err(issue) => return Err(issue)
      }
    }
    allocation_prepare(store, "model-evidence-before-file-reclaim", () => {
      files
      .reclaim_file_generation(name, generation)
      .map_err(issue => Filesystem(issue))
    }).map(_ => body)
  })
  guard witness is Ok(Some(body)) else {
    return match witness {
      Err(issue) => Err(issue)
      Ok(_) => Err(StateCollision)
    }
  }
  store
  .with_payload_admission_transaction(() => {
    guard rows.read(MODEL_EVIDENCE_FILE_RETIREMENT, self.holding) is Ok(intent) &&
      intent.revision == 0L &&
      intent.body == body else {
      return Err(StateCollision)
    }
    let (capacity, remaining) = match
      self.model_evidence_capacity_after_cleanup(rows, extent) {
      Ok(value) => value
      Err(issue) => return Err(issue)
    }
    match
      write.remove_exact_with_body_extent(
        self.table,
        self.holding,
        row.revision,
        row.body,
        row.body.length().to_int64(),
      ) {
      Ok(_) => ()
      Err(issue) => return Err(Database(issue))
    }
    match
      write.release_capacity_in_transaction(
        self.table,
        "store",
        capacity.reserved_bytes,
        capacity.reserved_objects,
      ) {
      Ok(true) => ()
      Ok(false) => return Err(StateCollision)
      Err(issue) => return Err(Database(issue))
    }
    if remaining.reserved_objects > 0L {
      match
        write.reserve_capacity_in_transaction(
          self.table,
          "store",
          remaining.reserved_bytes,
          remaining.reserved_objects,
          store.capacity_bytes,
          store.max_objects,
        ) {
        Ok(true) => ()
        Ok(false) => return Err(StateCollision)
        Err(issue) => return Err(Database(issue))
      }
    }
    write
    .compare_exchange(
      MODEL_EVIDENCE_FILE_RETIREMENT,
      self.holding,
      intent.revision,
      self.terminal,
    )
    .map(_ => ())
    .map_err(issue => Database(issue))
  })
  .map(_ => Some(true))
}

///|
// A cleanup can own an as-yet unstored handle. Serialize absence and the old
// tombstone against file staging, which links its names inside a Journal Write.
fn PrivateEffectEvidenceCustody::fence_unstored_model_evidence(
  self : PrivateEffectEvidenceCustody,
  write : @sqlite.NativeStoreWrite,
) -> Result[Unit, NativePublicationStoreIssue] {
  let store = self.store
  let rows = write.read_access()
  guard @run_host.client_model_evidence_file_name(self.holding) is Some(name) else {
    return Err(InvalidConfiguration)
  }
  let absent = fn(root : @filesystem.Root) {
    match root.inspect_file_generation(name) {
      Ok(None) => Ok(())
      Ok(Some(_)) => Err(RecoveryRequired)
      Err(issue) => Err(Filesystem(issue))
    }
  }
  store.with_payload_admission_transaction(() => {
    match rows.read_header(self.table, self.holding) {
      Err(@sqlite.NotFound) => ()
      Ok(_) => return Err(StateCollision)
      Err(issue) => return Err(Database(issue))
    }
    require_model_evidence_not_retiring(rows, self.holding)
    .bind(_ => {
      store.with_model_evidence_pending(create=false, check_files=absent, (
        _,
        pending,
      ) => absent(pending))
    })
    .bind(_ => {
      allocation_prepare(store, self.step_prefix + "-before-cleanup", () => {
        insert_owned_cleanup_record(
          write,
          store,
          self.table,
          self.holding,
          self.terminal,
        )
        .map(_ => ())
        .map_err(issue => Database(issue))
      })
    })
  })
}

///|
fn PrivateEffectEvidenceCustody::model_evidence_capacity_after_cleanup(
  self : PrivateEffectEvidenceCustody,
  rows : @sqlite.NativeStoreRead,
  extent : Int64,
) -> Result[
  (@sqlite.NativeCapacityUsage, @sqlite.NativeCapacityUsage),
  NativePublicationStoreIssue,
] {
  let aggregate = match rows.read_capacity(self.table, "store") {
    Ok(value) => value
    Err(issue) => return Err(Database(issue))
  }
  let usage = match rows.capacity_usage(self.table) {
    Ok(value) => value
    Err(issue) => return Err(Database(issue))
  }
  guard aggregate.reserved_bytes == usage.reserved_bytes &&
    aggregate.reserved_objects == usage.reserved_objects &&
    usage.reserved_bytes >= extent &&
    usage.reserved_objects > 0L else {
    return Err(StateCollision)
  }
  let remaining : @sqlite.NativeCapacityUsage = {
    reserved_bytes: usage.reserved_bytes - extent,
    reserved_objects: usage.reserved_objects - 1L,
  }
  guard (remaining.reserved_objects == 0L) == (remaining.reserved_bytes == 0L) else {
    return Err(StateCollision)
  }
  Ok((usage, remaining))
}
