///|
// One private declaration supplies both the pre-call construction envelope
// and the actual key-preimage codec, using the existing record-codec limits.
let native_mock_model_evidence_key_codec_limits : (Int32, Int32, Int32) = (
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
}

///|
/// Fund the dependent success evidence vector while the original Journal Read
/// is current. The Compute constructor must present the same accepted Raw.
pub fn NativeClientMockModelWork::fund_settlement_export_in_original_read(
  self : Self,
) -> Result[Unit, NativeClientMockModelIssue] {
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
  let (_, _, _, header, pointer) = @bootstrap.native_managed_value_layout()
  guard header > 0L &&
    pointer > 0L &&
    @execution.checked_preparation_add_product(header, 9L, pointer)
    is Some(bytes) else {
    return Err(Original(ConfigurationLimit))
  }
  self.advancing = true
  defer {
    self.advancing = false
  }
  self.capture
  .fund_model_http_material_in_original_read(bytes, bytes)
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
#borrow(wire)
extern "C" fn native_model_confirmation_observation(
  kind : Int32,
  wire : String,
  length : Int32,
) -> Unit = "actql_native_model_confirmation_observation"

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
    // Admit that constructor and the independent 32-byte HMAC output on this
    // SAME consuming Read before codec, epoch read or Crypto. This funds no
    // Store/AEAD/output frame; that separate aggregate is funded below.
    let (key_bytes, key_nodes, key_depth) = native_mock_model_evidence_key_codec_limits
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
        let record = match
          host.journal.retained(self.request, reads=Some(operations.reads)) {
          Ok(Some(value)) => value
          Ok(None) => return Err(Journal(CustodyLost))
          Err(issue) => return Err(Journal(issue))
        }
        let (authority, device, inode) = match store.custody_location() {
          Ok(value) => value
          Err(issue) => return Err(Journal(PublicationObservation(issue)))
        }
        let binding = match
          installed_publication_binding(
            self.namespace_id,
            authority,
            device,
            inode,
          ) {
          Ok(value) => value
          Err(issue) => return Err(Journal(issue))
        }
        if !self.matches_model_call_journal_run(record) ||
          record.publication_binding != Some(binding) {
          return Err(Journal(ForeignRun))
        }
        native_mock_model_evidence_key(host, binding, operations.reads)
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
      mock_model_require(
        child
        .persist()
        .map_err(issue => NativeClientMockModelIssue::Store(issue)),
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
    index => store.private_evidence_custody_construction(wire_at(index)),
    additional_retained~,
  )
  .map(_ => ())
}

///|
// The same Native constructor fold also consumes scalar observed ciphertext
// geometry. No plaintext placeholder or synthetic wire is allocated to quote a
// cold read. Existing Store limits remain admission, not physical backing.
fn NativeLocalJournalCapture::prepare_private_store_layouts_construction(
  self : NativeLocalJournalCapture,
  count : Int32,
  layout_at : (Int32) -> @publication_store.PrivateEvidenceCustodyConstruction?,
  additional_retained~ : Int64 = 0L,
) -> Result[Int64, NativeClientMockModelIssue] {
  guard self.original_resources is Some(original) &&
    !original.interrupted &&
    original.active_phase is Some(@arena.HostRead) &&
    count >= 0 &&
    additional_retained >= 0L else {
    return Err(ForeignOriginal)
  }
  let (header, unit, terminator, array_header, pointer) = @bootstrap.native_managed_value_layout()
  if header <= 0L || unit != 2L || terminator != unit || pointer <= 0L {
    return Err(Encoding)
  }
  let n = count.to_int64()
  let vector = @execution.preparation_array_representation(1L, n, true).unwrap()
  // The original derived key remains beside all per-child key copies.
  let mut retained = @execution.preparation_representation_cost(vector).unwrap() +
    header +
    33L +
    additional_retained
  let mut workspace = 0L
  let mut contiguous = array_header + (12L + 3L * n) * pointer
  for index in 0..<count {
    guard layout_at(index) is Some(layout) &&
      @execution.preparation_representation_cost(layout.retained) is Some(r) &&
      @execution.preparation_representation_cost(layout.workspace) is Some(e) &&
      @execution.checked_preparation_add_product(retained, r, 1L) is Some(next) else {
      return Err(Encoding)
    }
    retained = next
    workspace = Int64::max(workspace, e)
    // Pinned Native StringBuilder doubling and Map/Array bucket growth are
    // independent contiguous constructors, not the logical R/E sum. The
    // largest malformed envelope collection has at most one entry per byte.
    contiguous = Int64::max(
      contiguous,
      native_private_store_layout_block(
        layout.envelope_bytes,
        header,
        unit,
        array_header,
        pointer,
      ),
    )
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
  )
  .map_err(issue => {
    NativeClientMockModelIssue::Original(OriginalResources(@arena.Read(issue)))
  })
  .map(_ => retained)
}

///|
fn native_private_store_layout_block(
  envelope_bytes : Int32,
  header : Int64,
  unit : Int64,
  array_header : Int64,
  pointer : Int64,
) -> Int64 {
  let bytes = envelope_bytes.to_int64()
  let mut capacity = 8L
  while capacity < bytes * 2L {
    capacity *= 2L
  }
  Int64::max(
    header + (capacity + 1L) * unit,
    array_header + (capacity + 1L) * pointer,
  )
}

///|
// Private encryption material from this SAME adopted Host and actual Store
// binding. The existing epoch secret never leaves its original custody reader;
// the domain-separated output supplies no signing, Model or execution grant.
// The original read caller funds the existing codec and Crypto output first.
fn native_mock_model_evidence_key(
  host : NativeLocalHostConnection,
  binding : String,
  reads : NativeClientJournalReadAccess,
) -> Result[Bytes, NativeLocalAdoptionIssue] {
  native_local_private_evidence_key(
    host, binding, reads, "actql-native-local-model-evidence-key/0.1",
  )
}

///|
fn native_local_private_evidence_key(
  host : NativeLocalHostConnection,
  binding : String,
  reads : NativeClientJournalReadAccess,
  domain : String,
) -> Result[Bytes, NativeLocalAdoptionIssue] {
  let preimage = try {
    let (bytes, nodes, depth) = native_mock_model_evidence_key_codec_limits
    let writer = @encode.writer(bytes, nodes, depth)
    @encode.begin_object(writer)
    @encode.key(writer, "adoption_cid")
    @encode.string_value(writer, host.adoption_cid)
    @encode.key(writer, "domain")
    @encode.string_value(writer, domain)
    @encode.key(writer, "store_binding")
    @encode.string_value(writer, binding)
    @encode.end_object(writer)
    @utf8.encode(@encode.finish(writer))
  } catch {
    _ => return Err(Encoding)
  }
  let (original, _, _) = match
    read_epoch_custody(host.database, reads=Some(reads)) {
    Err(issue) => return Err(Epoch(issue))
    Ok(value) => value
  }
  host.epoch.crypto
  .hmac_sha256(original, preimage)
  .map_err(issue => Crypto(issue))
}
