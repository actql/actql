///|
// Keep the existing metadata construction envelope for admitted evidence Reads.
let native_private_evidence_read_codec_limits : (Int32, Int32, Int32) = (
  8192, 64, 4,
)

///|
// One closed scalar in the existing settlement. Prelude is sticky (no retry)
// but has not entered a Store constructor; its captured Read owns any failure.
#derive(Eq)
priv enum NativeMockModelStorePhase {
  ModelStoreUnstarted
  ModelStorePrelude
  ModelStoreEntered
  ModelStoreAcknowledged
}

///|
priv enum NativeModelSettlementRefusalReason {
  EvidenceCapacity
  InputCapacity
  SettlementIndexCapacity
  RefusedOverrun
}

///|
// A retained child of the existing Native Model caller. Store children own
// their own physical persistence; this record never creates an ACK or a send.
priv struct NativeMockModelSettlement {
  original : @model.ModelCallSettlement
  slot : Int32
  count : Int32
  scope_cid : String
  slot_cid : String
  attempt_cid : String
  limits : @model.ModelCaptureExportLimits
  leaves : Array[@publication.RunEvidenceValue]
  call : @publication.RunEvidenceValue
  children : Array[@publication_store.ModelEvidenceCustody]
  mut store : @publication_store.Store?
  mut exporter : @model.ModelCaptureExport?
  mut wire : String
  mut complete : Bool
  mut store_phase : NativeMockModelStorePhase
  mut stored : Int32
  mut store_complete : Bool
  mut journal_attempted : Bool
  mut journal_recorded : Bool
  mut overrun_terminal : (String, NativeClientSavedRunState)?
  mut refusal : (NativeModelSettlementRefusalReason, String)?
  mut evaluation_wire : String?
}

///|
/// Fund the dependent success evidence vector while the original Journal Read
/// is current. The Compute constructor must present the same accepted Raw.
pub fn NativeClientMockModelWork::fund_settlement_export_in_original_read(
  self : Self,
) -> Result[Unit, NativeClientMockModelIssue] {
  // A failed optional evidence reservation must not affect the settlement.
  if self.evidence_slots is Some(_) &&
    self.capture.prepare_model_entry_construction(
      None,
      additional_controls=Some({
        record_headers: 2L,
        reference_slots: 6L,
        scalar_words: 2L,
        owned_utf16_units: 0L,
        owned_wire_bytes: 0L,
      }),
    )
    is Err(_) {
    self.evidence_slots = None
  }
  if !(self.provider_role is PortableHttp(http) && http.output_used) {
    return Ok(())
  }
  guard !self.closing &&
    !self.closed &&
    !self.advancing &&
    self.settlement_raw_funding is None &&
    self.settlement is None &&
    self.entry_recorded &&
    self.active is Some(active) &&
    @infer.call_settlement(active) is Some(original) else {
    return Err(ForeignOriginal)
  }
  guard @model.model_call_settlement_success_raw(original) is Some(raw) else {
    return Ok(())
  }
  let bytes = @execution.preparation_representation_cost({
    record_headers: 1L,
    reference_slots: 9L,
    scalar_words: 0L,
    owned_utf16_units: 0L,
    owned_wire_bytes: 0L,
  }).unwrap()
  let block = @resources.managed_reference_array_placement(9L)
  self.advancing = true
  defer {
    self.advancing = false
  }
  self.capture
  .fund_model_http_material_in_original_read(bytes, block)
  .map_err(issue => Transport(issue))
  .bind(_ => {
    guard @model.model_call_settlement_success_raw(original) is Some(current) &&
      physical_equal(current, raw) else {
      return Err(ForeignOriginal)
    }
    self.settlement_raw_funding = Some(raw)
    Ok(())
  })
}

///|
/// Retain this original settlement before opening its canonical exporter.
/// The caller supplies the already selected finite export limits and funds
/// all evidence/export/Store/failed-child overlap on the SAME parent before
/// entering. This is not a normal numerical profile or another Model owner.
pub fn NativeClientMockModelWork::prepare_settlement_export(
  self : NativeClientMockModelWork,
  limits : @model.ModelCaptureExportLimits,
) -> Result[Unit, NativeClientMockModelIssue] {
  try {
    guard !self.closing &&
      !self.closed &&
      !self.advancing &&
      self.settlement is None &&
      self.active is Some(active) &&
      self.prepared is Some(prepared) &&
      self.scope is Some(scope) &&
      self.entry_recorded &&
      @infer.call_settlement(active) is Some(original) &&
      @model.model_call_settlement_slot(original) is Some(slot) &&
      @model.prepared_model_call_count(prepared) is Some(count) &&
      @publication.model_invocation_scope_slot(scope, slot)
      is Some((slot_cid, _, _)) &&
      @model.prepared_model_call_at(prepared, slot) is Some(call) &&
      @publication.run_evidence_value_identity(call) == slot_cid else {
      return Err(ForeignOriginal)
    }
    self.advancing = true
    defer {
      self.advancing = false
    }
    let proof = mock_model_require(
      @infer.attempt_evidence(active, slot).map_err(issue => {
        NativeClientMockModelIssue::Capture(issue)
      }),
    )
    let attempt = @model.model_attempt_identity(proof)
    let accounting = @model.model_attempt_accounting(proof)
    let outcome = @model.model_attempt_outcome(proof)
    let authority = @model.model_attempt_authority(proof)
    mock_model_require(
      @publication.check_model_invocation_attempt(
        scope, slot, attempt, authority, 1L,
      ).map_err(issue => NativeClientMockModelIssue::Evidence(issue)),
    )
    let capture = mock_model_require(
      @infer.issued_slot_capture(active, slot).map_err(issue => {
        NativeClientMockModelIssue::Capture(issue)
      }),
    )
    let binding = mock_model_require(
      @publication.bind_model_slot_capture(call, capture).map_err(issue => {
        NativeClientMockModelIssue::Evidence(issue)
      }),
    )
    let attempt_evidence = mock_model_require(
      @publication.bind_model_slot_attempt_evidence(
        binding,
        attempt,
        accounting,
        outcome,
        authority,
        self.compiled.admission,
        self.definition,
      ).map_err(issue => NativeClientMockModelIssue::Evidence(issue)),
    )
    guard @publication.bound_model_slot_capture_outcome(binding) is Some(result) else {
      return Err(ForeignOriginal)
    }
    let retain_success_raw = result == "ok" &&
      self.provider_role is PortableHttp(http) &&
      http.output_used
    let success_raw = if retain_success_raw {
      guard self.settlement_raw_funding is Some(funded) &&
        @model.model_call_settlement_success_raw(original) is Some(raw) &&
        physical_equal(funded, raw) else {
        return Err(ForeignOriginal)
      }
      Some(raw)
    } else {
      if self.settlement_raw_funding is Some(_) {
        return Err(ForeignOriginal)
      }
      None
    }
    let originals = [attempt, accounting, outcome, authority, capture]
    let leaves = if success_raw is Some(_) {
      // The new descriptor is borrowed from the same completed exchange.
      // The original Read has funded this vector. Store prices each body.
      let selected = Array(capacity=9)
      for original in originals {
        selected.push(original)
      }
      selected
    } else {
      originals
    }
    if result == "ok" {
      guard @infer.invocation_evidence(active, slot) is Some(observation) else {
        return Err(ForeignOriginal)
      }
      mock_model_require(
        @publication.verify_model_slot_success_observation(binding, observation).map_err(issue => {
            NativeClientMockModelIssue::Evidence(issue)
          },
        ),
      )
      leaves.push(observation)
      if success_raw is Some(raw) {
        mock_model_require(
          @publication.verify_model_attempt_success_raw(
            attempt_evidence, scope, observation, raw,
          ).map_err(issue => NativeClientMockModelIssue::Evidence(issue)),
        )
        leaves.push(@publication.model_raw_response_value(raw))
      }
    } else {
      mock_model_require(
        @publication.verify_model_slot_no_response_failure(binding, result).map_err(issue => {
            NativeClientMockModelIssue::Evidence(issue)
          },
        ),
      )
      let raw = @model.model_call_settlement_failure_raw(original).map(
        @publication.model_raw_response_value,
      )
      mock_model_require(
        @publication.verify_model_attempt_reported_raw(
          attempt_evidence, scope, raw,
        ).map_err(issue => NativeClientMockModelIssue::Evidence(issue)),
      )
      // This leaf is only the canonical descriptor from the exact accepted
      // Call. The response bytes remain in the entered Raw holding.
      if raw is Some(descriptor) {
        leaves.push(descriptor)
      }
    }
    let attachment = mock_model_require(
      @infer.issued_attachment_admission(active, slot).map_err(issue => {
        NativeClientMockModelIssue::Capture(issue)
      }),
    )
    if attachment is Some(value) {
      leaves.push(value)
    }
    let saved : NativeMockModelSettlement = {
      original,
      slot,
      count,
      scope_cid: @publication.model_invocation_scope_cid(scope),
      slot_cid,
      attempt_cid: @publication.run_evidence_value_identity(attempt),
      limits,
      leaves,
      call,
      children: [],
      store: None,
      exporter: None,
      wire: "",
      complete: false,
      store_phase: ModelStoreUnstarted,
      stored: 0,
      store_complete: false,
      journal_attempted: false,
      journal_recorded: false,
      overrun_terminal: None,
      refusal: None,
      evaluation_wire: None,
    }
    self.settlement = Some(saved)
    self.settlement_raw_funding = None
    let exporter = mock_model_require(
      @model.start_model_call_settlement_export(original, limits).map_err(issue => {
        NativeClientMockModelIssue::Capture(issue)
      }),
    )
    saved.exporter = Some(exporter)
    Ok(())
  } catch {
    NativeMockModelStop(issue) => Err(issue)
  }
}

///|
/// One bounded batch in the same Model execution frame. Provisional chunks
/// cannot enter Store custody until the original exporter accepts its CID.
pub fn NativeClientMockModelWork::advance_settlement_export(
  self : NativeClientMockModelWork,
) -> Result[Bool, NativeClientMockModelIssue] {
  try {
    guard !self.closing &&
      !self.closed &&
      !self.advancing &&
      self.settlement is Some(saved) &&
      @model.model_call_settlement_slot(saved.original) == Some(saved.slot) &&
      saved.exporter is Some(exporter) else {
      return Err(ForeignOriginal)
    }
    if saved.complete {
      return Ok(true)
    }
    self.advancing = true
    defer {
      self.advancing = false
    }
    let (complete, chunk, _) = mock_model_require(
      @model.advance_model_capture_export(exporter, 31).map_err(issue => {
        NativeClientMockModelIssue::Capture(issue)
      }),
    )
    if chunk.length() > saved.limits.max_bytes - saved.wire.length() {
      return Err(Encoding)
    }
    saved.wire += chunk
    if complete {
      guard @model.model_capture_export_identity(exporter) is Some(cid) else {
        return Err(ForeignOriginal)
      }
      let bundle = mock_model_require(
        @publication.admit_run_evidence_value(
          "model_capture_bundle",
          saved.wire,
          saved.limits.max_bytes,
          saved.limits.max_nodes,
          saved.limits.max_depth,
        ).map_err(issue => NativeClientMockModelIssue::Evidence(issue)),
      )
      if @publication.run_evidence_value_identity(bundle) != cid ||
        @publication.run_evidence_value_json(bundle) != saved.wire {
        return Err(ForeignOriginal)
      }
      saved.leaves.push(bundle)
      saved.complete = true
    }
    Ok(complete)
  } catch {
    NativeMockModelStop(issue) => Err(issue)
  }
}

///|
// Read the Run only to authenticate the original evidence Store. The key
// and any later evidence holdings have their own owners.
fn native_model_settlement_evidence_key(
  host : NativeLocalHostConnection,
  request : @host.ClientRequestIdentity,
  namespace_id : String,
  store : @publication_store.Store,
  reads : NativeClientJournalReadAccess,
  matches : (NativeClientRunRecord) -> Bool,
) -> Result[Bytes, NativeLocalAdoptionIssue] {
  let record = match host.journal.retained_for_run_observation(request, reads) {
    Ok(Some(value)) => value
    Ok(None) => return Err(Journal(CustodyLost))
    Err(issue) => return Err(Journal(issue))
  }
  let (authority, device, inode) = match store.custody_location() {
    Ok(value) => value
    Err(issue) => return Err(Journal(PublicationObservation(issue)))
  }
  let binding = match
    installed_publication_binding(namespace_id, authority, device, inode) {
    Ok(value) => value
    Err(issue) => return Err(Journal(issue))
  }
  if !matches(record) || record.publication_binding != Some(binding) {
    return Err(Journal(ForeignRun))
  }
  native_content_evidence_key(host, reads)
}

///|
/// Outer Read boundary only, after the original Model batch returned. Retain
/// EACH original Store child before its first fallible persistence. A failure
/// is sticky on this same record; it cannot resend, replace the child, infer
/// absence or issue Core's settlement acknowledgement.
pub fn NativeClientMockModelWork::persist_settlement_evidence_in_original_read(
  self : NativeClientMockModelWork,
  store : @publication_store.Store,
) -> Result[Unit, NativeClientMockModelIssue] {
  try {
    guard !self.closing &&
      !self.closed &&
      !self.advancing &&
      self.settlement is Some(saved) &&
      saved.complete &&
      saved.store_phase == ModelStoreUnstarted else {
      return Err(ForeignOriginal)
    }
    self.advancing = true
    defer {
      self.advancing = false
    }
    saved.store_phase = ModelStorePrelude
    // The existing original-record codec has an 8192-byte output envelope.
    // Admit that constructor and the 32-byte key allowance on this
    // same consuming Read before codec, epoch read or Crypto. This funds no
    // Store/AEAD/output frame; that separate aggregate is funded below.
    let (key_bytes, key_nodes, key_depth) = native_private_evidence_read_codec_limits
    mock_model_require(
      self.capture
      .prepare_model_entry_construction(
        Some(key_bytes),
        nodes=key_nodes,
        depth=key_depth,
        additional=Some((32, 1, 1)),
      )
      .map_err(issue => NativeClientMockModelIssue::Original(issue)),
    )
    let key = mock_model_require(
      self.capture
      .with_current_adoption_material_in_original_read((
        host,
        _material,
        operations,
      ) => {
        native_model_settlement_evidence_key(
          host,
          self.request,
          self.namespace_id,
          store,
          operations.reads,
          record => self.matches_model_call_journal_run(record),
        )
      })
      .map_err(issue => NativeClientMockModelIssue::Original(issue)),
    )
    // Only the already retained original Library encrypts. No caller key,
    // key generation, library path or replacement installation is accepted.
    let crypto = self.capture.crypto
    mock_model_require(self.prepare_settlement_store_construction(store, saved))
    // A failed pure quote/key prelude has not entered this Store. Its captured
    // Read still owns any original read/return failure. Latch Store custody
    // only immediately before its first real constructor, never infer ACK.
    saved.store_phase = ModelStoreEntered
    saved.store = Some(store)
    for original in saved.leaves {
      let raw_descriptor = if @publication.run_evidence_value_name(original) ==
        "model_raw_response" {
        match @model.model_call_settlement_failure_raw(saved.original) {
          Some(original) => Some(original)
          None => @model.model_call_settlement_success_raw(saved.original)
        }
      } else {
        None
      }
      let child = mock_model_require(
        store
        .prepare_model_evidence_custody(
          self.definition,
          saved.scope_cid,
          saved.slot_cid,
          saved.attempt_cid,
          original,
          crypto,
          key,
          raw_descriptor~,
        )
        .map_err(issue => NativeClientMockModelIssue::Store(issue)),
      )
      saved.children.push(child)
      let refused = Ref(false)
      let persisted = child.persist(capacity_refused=() => refused.val = true)
      if refused.val {
        self.capture
        .with_current_adoption_material_in_original_read((_, _, operations) => {
          read_native_saved_model_row(
            operations.reads,
            "client_model_call_originals",
            saved.attempt_cid,
            self.capture.max_snapshot_bytes,
          ).map_err(issue => Journal(issue))
        })
        .map(entry => saved.refusal = Some((EvidenceCapacity, @sha.hex(entry))))
        |> ignore
      }
      mock_model_require(
        persisted.map_err(issue => NativeClientMockModelIssue::Store(issue)),
      )
      let confirmed = mock_model_require(
        child
        .confirm()
        .map_err(issue => NativeClientMockModelIssue::Store(issue)),
      )
      if @publication.run_evidence_value_identity(confirmed) !=
        @publication.run_evidence_value_identity(original) {
        return Err(ForeignOriginal)
      }
      // Retain the known durable observation before returning to Read or any
      // next callback. This counter is not a physical or Model settlement ACK.
      saved.stored += 1
      // The last original confirmation remains known even if the following
      // current fence refuses. Journal COMMIT and Model ACK stay independent.
      saved.store_complete = saved.stored == saved.leaves.length()
      if @publication.run_evidence_value_name(confirmed) ==
        "model_attempt_accounting" {
        let wire = @publication.run_evidence_value_json(confirmed)
        native_model_confirmation_observation(0, wire, wire.length())
      }
      mock_model_require(
        self.capture
        .check_current_in_original_read()
        .map_err(issue => NativeClientMockModelIssue::Original(issue)),
      )
    }
    Ok(())
  } catch {
    NativeMockModelStop(issue) => Err(issue)
  }
}

///|
// All children retained by this SAME settlement coexist with the next seal,
// persist/readback and failed return. Quote them before the first Store call;
// sequential scratch takes a maximum, retained ciphertext/keys accumulate.
fn NativeClientMockModelWork::prepare_settlement_store_construction(
  self : NativeClientMockModelWork,
  store : @publication_store.Store,
  saved : NativeMockModelSettlement,
) -> Result[Unit, NativeClientMockModelIssue] {
  if !saved.children.is_empty() {
    return Err(ForeignOriginal)
  }
  self.capture.prepare_private_store_children_construction(
    store,
    saved.leaves.length(),
    index => @publication.run_evidence_value_json(saved.leaves[index]),
  )
}

///|
fn NativeLocalJournalCapture::prepare_private_store_children_construction(
  self : NativeLocalJournalCapture,
  store : @publication_store.Store,
  count : Int32,
  wire_at : (Int32) -> String,
  additional_retained~ : Int64 = 0L,
) -> Result[Unit, NativeClientMockModelIssue] {
  self
  .prepare_private_store_layouts_construction(
    count,
    index => store.model_evidence_custody_construction(wire_at(index)),
    additional_retained~,
  )
  .map(_ => ())
}

///|
fn effect_capture_store_layout(
  store : @publication_store.Store,
  wire : String,
) -> @publication_store.PrivateEvidenceCustodyConstruction? raise NativeMockModelStop {
  Some(
    mock_model_require(
      store
      .effect_capture_custody_construction(wire)
      .map_err(issue => {
        match issue {
          Database(CapacityExceeded) => NativeClientMockModelIssue::Store(issue)
          _ => Encoding
        }
      }),
    ),
  )
}

///|
// The same Native constructor fold also consumes scalar observed ciphertext
// geometry. No plaintext placeholder or synthetic wire is allocated to quote a
// cold read. Existing Store limits remain admission, not physical backing.
fn NativeLocalJournalCapture::prepare_private_store_layouts_construction(
  self : NativeLocalJournalCapture,
  count : Int32,
  layout_at : (Int32) -> @publication_store.PrivateEvidenceCustodyConstruction? raise NativeMockModelStop,
  additional_retained~ : Int64 = 0L,
  initial_workspace~ : Int64 = 0L,
  initial_block~ : Int64 = 0L,
  optional_limit~ : Bool = false,
) -> Result[Int64, NativeClientMockModelIssue] {
  guard self.original_resources is Some(original) &&
    !original.interrupted &&
    original.active_phase is Some(@arena.HostRead) &&
    count >= 0 &&
    additional_retained >= 0L &&
    initial_workspace >= 0L &&
    initial_block >= 0L else {
    return Err(ForeignOriginal)
  }
  guard original.read.physical_copy_buffer_extent(32L) is Some(key_extent) else {
    return Err(Encoding)
  }
  let n = count.to_int64()
  let vector = @execution.preparation_array_representation(1L, n, true).unwrap()
  // The original derived key remains beside all per-child key copies.
  let inventory = @execution.preparation_representation_cost(vector).unwrap() +
    Int64::max(32L, key_extent)
  guard @execution.checked_preparation_add_product(
      inventory, additional_retained, 1L,
    )
    is Some(funded) else {
    return Err(Encoding)
  }
  let mut retained = funded
  let mut workspace = initial_workspace
  let mut contiguous = Int64::max(
    initial_block,
    @resources.managed_reference_array_placement(12L + 3L * n),
  )
  for index in 0..<count {
    let quoted = layout_at(index) catch {
      NativeMockModelStop(issue) => return Err(issue)
    }
    guard quoted is Some(layout) &&
      @execution.preparation_representation_cost(layout.retained) is Some(r) &&
      @execution.preparation_representation_cost(layout.workspace) is Some(e) &&
      @execution.checked_preparation_add_product(retained, r, 1L) is Some(next) else {
      return Err(Encoding)
    }
    retained = next
    workspace = Int64::max(workspace, e)
    guard native_private_store_layout_block(layout.envelope_bytes)
      is Some(block) else {
      return Err(Encoding)
    }
    contiguous = Int64::max(contiguous, block)
  }
  guard @execution.checked_preparation_add_product(retained, workspace, 1L)
    is Some(execution) else {
    return Err(Encoding)
  }
  original.host
  .prepare_domain_original_read_construction(
    original.read,
    retained,
    execution,
    contiguous,
    optional_limit~,
  )
  .map_err(issue => {
    NativeClientMockModelIssue::Original(OriginalResources(@arena.Read(issue)))
  })
  .map(_ => retained)
}

///|
// The JSON decoder checks the envelope's fixed shape before parsing. The
// constructor's total reference slots bound its largest backing array.
let private_store_envelope_reference_slots : Int64 = @publication.private_evidence_envelope_json_construction().reference_slots

///|
fn native_private_store_layout_block(envelope_bytes : Int32) -> Int64? {
  let bytes = envelope_bytes.to_int64()
  let mut capacity = 8L
  while capacity < bytes * 2L {
    capacity *= 2L
  }
  @resources.managed_text_reference_placement(
    capacity,
    reference_slots=private_store_envelope_reference_slots,
  )
}
