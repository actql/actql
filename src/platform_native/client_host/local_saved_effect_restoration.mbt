///|
// Caller custody on the existing review, not a Request, execution or cleanup
// owner. Partial candidate/material failures remain until that review retires.
priv struct NativeLocalSavedEffectRestoration {
  packet : NativeClientRetainedEffectMaterials
  retained_submission_input : @host.ClientEffectRetainedSubmissionInput?
  mut capacity : @execution.ExecutionCapacity
  mut constructor_raw : Int64
  computation_retained_bytes : Int64
  fields : @decode.ObjectView
  original_review_wire : String
  submission_cid : String
  mut capture_reference_key : Bytes?
  mut capture_wire : String?
  schema_cursors : Array[@decode.Cursor]
  mut phase : NativeLocalSavedEffectRestorationPhase
  mut publication_required : Bool
  mut reconciling : Bool
  mut refused_result_payload : @publication_store.NativePublicationStoreIssue?
  mut candidate : Result[
    NativeLocalRestoredEffectSubject,
    NativeLocalAdoptionIssue,
  ]?
  mut materials : @host.ClientEffectRunMaterials?
  mut material_issue : @host.ClientEffectRunMaterialsIssue?
}

///|
priv enum NativeLocalRestoredEffectSubject {
  ComputedEffect(NativeLocalSavedEffectApprovalOriginal)
  PreflightRead(@host.ClientEffectRunMaterials)
}

///|
priv enum NativeLocalSavedEffectRestorationPhase {
  Prepared
  CaptureReady
  ConstructorAttempted
  Completed
}

///|
// Fixed call-expanded constructor controls: two staged parser/report scopes,
// original packet/candidate/Result views and entered measurement/grow frames.
// The policy continuation adds eight callback/optional/Result frames with
// at most 24 borrowed references and 12 scalar words; variable subject DATA
// uses the original shared Request inventory before its constructors.
// Outer review DATA uses its SAME admitted JSON geometry; only the actual
// computation material uses the complete conservative compiler recovery recipe.
let native_saved_restoration_control_bytes : Int64 = @execution.preparation_representation_cost({
    record_headers: 136L,
    reference_slots: 538L,
    scalar_words: 270L,
    owned_utf16_units: 0L,
    owned_wire_bytes: 0L,
  },
).unwrap()

///|
pub(all) enum NativeSavedEffectApprovalCaptureIssue {
  CheckpointObservation(NativeLocalAdoptionIssue)
  BeginRead(NativeLocalStoreOperationIssue)
  Restore(NativeLocalAdoptionIssue)
  ReturnRead(NativeLocalStoreOperationIssue)
}

///|
let saved_effect_computation_limits : @host.ClientEffectComputationLimits = @host.client_standard_effect_computation_limits()

///|
fn saved_effect_review_wire_limits(
  record_bytes : Int32,
) -> @checkpoint.WireLimits {
  {
    max_wire_bytes: record_bytes,
    max_nodes: saved_effect_computation_limits.effects.max_admission_nodes,
    max_depth: saved_effect_computation_limits.effects.max_admission_depth,
  }
}

///|
/// Keep the original Store observation and Journal loan together. A failed
/// restoration still returns the same loan before either caller can continue.
pub fn NativeLocalSavedEffectReview::prepare_saved_approval_capture_in_original_read(
  self : Self,
  journal : NativeLocalStoreOperation,
  now : () -> Double,
  record_bytes : Int32,
  retain : (NativeSavedEffectApprovalCaptureIssue) -> Unit,
) -> Result[@execution.ExecutionCapacity, NativeSavedEffectApprovalCaptureIssue] {
  let wire_limits = saved_effect_review_wire_limits(record_bytes)
  self
  .observe_checkpoint_before_approval_read(journal)
  .map_err(issue => CheckpointObservation(issue))
  .bind(_ => {
    journal.begin_captured_journal_read().map_err(issue => BeginRead(issue))
  })
  .bind(rows => {
    let prepared = self
      .prepare_approval_restoration_in_original_read(
        rows.read_access(),
        now(),
        wire_limits,
      )
      .map_err(issue => Restore(issue))
    if prepared is Err(issue) {
      retain(issue)
    }
    let returned = journal
      .finish_captured_journal_read()
      .map_err(issue => ReturnRead(issue))
    if returned is Err(issue) {
      retain(issue)
    }
    prepared.bind(_ => returned)
  })
  .bind(_ => {
    self
    .finish_approval_capture_in_original_read(
      journal,
      now(),
      saved_effect_review_wire_limits(self.store.effect_capture_max_bytes()),
    )
    .map_err(issue => {
      match issue {
        StoreOperationCapture(original) => Restore(original)
        _ => ReturnRead(issue)
      }
    })
  })
}

///|
/// Retain the exact current-authorized packet before the original Read is
/// suspended. This does not parse/check/compile a Program, sign or claim work.
/// The complete conservative original recovery envelope is preserved; policy
/// ceilings are not substituted for these actual retained wire lengths.
fn NativeLocalSavedEffectReview::prepare_approval_restoration_in_original_read(
  self : NativeLocalSavedEffectReview,
  approval_rows : @sqlite.NativeStoreRead,
  now : Double,
  wire_limits : @checkpoint.WireLimits,
) -> Result[@execution.ExecutionCapacity, NativeLocalAdoptionIssue] {
  guard !self.retired &&
    !self.approval_attempted &&
    self._retained_restoration is None &&
    self.capture.opening is JournalAcquired(host) &&
    self.capture.read_operation.may_reuse() &&
    self._retained_continuation is Some(wire) &&
    self._retained_original is Some(_) &&
    self.retained_persisted is Some(persisted) &&
    self.saved_effect_store_lifetime() is Ok(_) &&
    self.take_checkpoint_approval_read(false) else {
    return Err(Journal(CustodyLost))
  }
  self.approval_attempted = true
  let (packet, retained_submission_input, submission_cid) = match
    host.read_submitted_effect_approval_material_original(
      self.capture.crypto,
      self.principal,
      self.connection,
      self.selected.reference,
      self.selected.request,
      now,
    ) {
    Ok(value) => value
    Err(Journal(issue)) => return Err(Journal(issue))
    Err(_) => return Err(Journal(CustodyLost))
  }
  // The existing original-Read constructor admits this outer JSON exactly
  // once. Its text fields are computation/contract wires, not compiled IR.
  let cursor = match self.admit_wire_in_original_read(wire, wire_limits) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let target = persisted.artifact.checkpoint.kind == @checkpoint.ReadAccess
  let fields = if target {
    // The Source and Target owners authenticate their own complete wire before
    // signing. Here the constructor only borrows the bounded submission view.
    guard @host.client_effect_run_checkpoint(persisted.artifact) &&
      @decode.open_object(cursor) is Ok(fields) else {
      return Err(Journal(CustodyLost))
    }
    fields
  } else {
    match saved_effect_review_fields_from_cursor(cursor) {
      Ok(value) => value
      Err(issue) => return Err(Journal(issue))
    }
  }
  let original_review_wire = match
    self.capture.with_current_adoption_material_in_original_read((
      host,
      material,
      operations,
    ) => {
      self
      .require_saved_capture_current(host, material, operations, now)
      .bind(_ => {
        // Approval has already entered its original Journal Read. Lend that
        // Read to the Preview instead of entering the Store a second time.
        let publication_read = @publication_store.journal_publication_read_entry(
          host.database,
          approval_rows,
        )
        if target {
          return self.read_preflight_review_original(
            persisted.artifact,
            host,
            operations.reads,
            publication_read,
          )
        }
        self.read_saved_effect_preview(
          persisted,
          fields,
          host,
          operations.reads,
          publication_read,
        )
      })
    }) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let geometry = @decode.observe_subtree_construction_geometry(cursor)
  let (capacity, computation_retained_bytes, material_nodes, material_text) = match
    self.capture.with_original_journal_queries((_, queries) => {
      @local.measure_model_recovery_construction(
        EffectMaterial,
        1,
        _ => packet.materials_wire,
        1,
        bytes => {
          queries
          .fund_read_metadata(0L, bytes, retain_output=false)
          .map_err(issue => NativeLocalAdoptionIssue::Journal(issue))
        },
        ConfigurationLimit,
      ).bind(shape => {
        let (computation, material_nodes, material_text) = shape
        guard saved_effect_restoration_capacities(
            computation,
            wire,
            geometry,
            wire_limits.max_depth,
          )
          is Some(quote) else {
          return Err(ConfigurationLimit)
        }
        Ok((quote.0, quote.1, material_nodes, material_text))
      })
    }) {
    Err(issue) => return Err(issue)
    Ok(value) => value
  }
  guard self.capture.original_resources is Some(preview_resources) &&
    native_local_effect_key_scan_capacity(wire_limits.max_depth)
    is Some((scan, scan_block)) &&
    @execution.checked_preparation_add_product(
      self._retained_constructor_bytes,
      scan,
      1L,
    )
    is Some(scan_peak) else {
    return Err(ConfigurationLimit)
  }
  match
    preview_resources.host.prepare_domain_original_read_construction(
      preview_resources.read,
      self._retained_constructor_bytes,
      scan_peak,
      Int64::max(scan, scan_block),
    ) {
    Ok(_) => ()
    Err(issue) => return Err(OriginalResources(@arena.Read(issue)))
  }
  let (preview_geometry, keys, longest) = match
    saved_effect_capture_geometry(original_review_wire, wire_limits) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let review_text = Int32::max(geometry.max_key_utf16, geometry.max_text_utf16)
  // The admitted continuation has separately decoded contract wires. One
  // such retained text can contain at most one value per UTF16 unit.
  let review_nodes = Int32::max(geometry.nodes, review_text).to_int64()
  guard native_saved_material_input_raw(
      Int32::max(wire.length(), packet.materials_wire.length()),
      Int64::max(
        material_nodes,
        Int64::max(review_nodes, preview_geometry.node_upper.to_int64()),
      ),
      Int32::max(
        material_text,
        Int32::max(review_text, preview_geometry.longest_quoted_raw_utf16),
      ),
    )
    is Some(constructor_raw) else {
    return Err(ConfigurationLimit)
  }
  guard @local.installed_effect_response_capacity_with_key_extent(
      capacity,
      preview_geometry.input_bytes,
      preview_geometry.node_upper,
      preview_geometry.depth_upper,
      keys,
      longest,
    )
    is Some(capacity) else {
    return Err(ConfigurationLimit)
  }
  let restoration : NativeLocalSavedEffectRestoration = {
    packet,
    retained_submission_input,
    capacity,
    constructor_raw,
    computation_retained_bytes,
    fields,
    original_review_wire,
    submission_cid,
    capture_reference_key: None,
    capture_wire: None,
    schema_cursors: [],
    phase: Prepared,
    publication_required: false,
    reconciling: false,
    refused_result_payload: None,
    candidate: None,
    materials: None,
    material_issue: None,
  }
  self._retained_restoration = Some(restoration)
  // Target admission precedes the first acquisition and has no capture key.
  if target {
    return Ok(restoration.capacity)
  }
  if @decode.lookup(fields, "result_derivation_wires") is Some(_) {
    guard @decode.lookup(fields, "result_schema_wires") is Some(array) &&
      @decode.array_length(array) is Some(count) &&
      self.capture.original_resources is Some(resources) else {
      return Err(Journal(CustodyLost))
    }
    // Two append backings (Read cursors and later constructor schema bodies),
    // including their old/new overlap. Count occurrences, never text units.
    let controls = @execution.preparation_representation_cost({
      record_headers: 8L,
      reference_slots: 16L + 6L * count.to_int64(),
      scalar_words: 8L,
      owned_utf16_units: 0L,
      owned_wire_bytes: 0L,
    }).unwrap()
    guard @execution.checked_preparation_add_product(
        self._retained_constructor_bytes,
        controls,
        1L,
      )
      is Some(retained) else {
      return Err(ConfigurationLimit)
    }
    self._retained_constructor_bytes = retained
    match
      resources.host.prepare_domain_original_read_construction(
        resources.read,
        retained,
        retained,
        Int64::max(
          controls,
          @resources.managed_reference_array_placement(
            2L * count.to_int64() + 1L,
          ),
        ),
      ) {
      Ok(_) => ()
      Err(issue) => return Err(OriginalResources(@arena.Read(issue)))
    }
    for index in 0..<count {
      guard @decode.element_at(array, index) is Some(element) &&
        @decode.text(element) is Ok(schema_wire) else {
        return Err(Journal(CustodyLost))
      }
      // Move the existing schema intake before publication. Its one measured
      // parser/index stays with this Read, including any partial refusal.
      let schema = match
        self.admit_wire_in_original_read(schema_wire, wire_limits) {
        Ok(value) => value
        Err(issue) => return Err(issue)
      }
      restoration.schema_cursors.push(schema)
      let usage = @decode.admission_usage(schema)
      let bytes = @decode.cursor_span(schema).end_byte
      // Canonical cursor admission normalizes these original decoded keys.
      // Its UTF16 input bound is independent of the parser/encoder wire bound.
      let (key_utf16, longest_key) = @decode.observe_subtree_key_utf16(schema)
      guard key_utf16 <= bytes.to_int64() &&
        @local.installed_effect_response_capacity_with_key_extent(
          @execution.execution_capacity(0L, 0L).unwrap(),
          bytes,
          usage.nodes,
          usage.depth,
          key_utf16.to_int(),
          longest_key,
        )
        is Some(construction) &&
        @execution.add_execution_capacity(restoration.capacity, construction)
        is Some(combined) else {
        return Err(ConfigurationLimit)
      }
      // Body + dependency node + empty references + usage tuple/Some retain
      // five controls, eight references and four scalar fields per occurrence.
      // Their backing is additional to the canonical tree/wire inventory.
      let carriers = @execution.preparation_representation_cost({
        record_headers: 5L,
        reference_slots: 8L,
        scalar_words: 4L,
        owned_utf16_units: 0L,
        owned_wire_bytes: 0L,
      }).unwrap()
      guard @execution.add_execution_capacity(
          combined,
          @execution.execution_capacity(carriers, carriers).unwrap(),
        )
        is Some(combined) else {
        return Err(ConfigurationLimit)
      }
      // The same original constructor entry receives this complete peak
      // BEFORE canonical/schema identity admission, not a second parser.
      restoration.capacity = combined
    }
  }
  match self.prepare_saved_capture_reference_key(fields, packet, now) {
    Ok(key) => restoration.capture_reference_key = Some(key)
    Err(issue) => return Err(issue)
  }
  Ok(restoration.capacity)
}

///|
// The fixed probe owns the Store and original-Journal callback frames, one
// holding/revision/extent and the scalar Capture preflight. Store location
// encoding and the evidence Read retain their existing construction bounds.
fn saved_effect_capture_probe_construction() -> (Int64, Int64, Int64)? {
  let controls = @source.json_source_preflight_control_extent()
  let fixed = @execution.preparation_representation_cost({
    record_headers: controls.record_headers + 33L,
    reference_slots: controls.reference_slots + 97L,
    scalar_words: controls.scalar_words + 40L,
    owned_utf16_units: 71L,
    owned_wire_bytes: 32L,
  }).unwrap()
  let (key_bytes, key_nodes, key_depth) = native_private_evidence_read_codec_limits
  guard journal_row_construction_working(key_bytes, key_nodes, key_depth)
    is Some((key_retained, key_peak, key_raw)) &&
    journal_row_construction_working(4096, 8, 2)
    is Some((binding_retained, binding_peak, binding_raw)) else {
    return None
  }
  Some(
    (
      fixed + key_retained + binding_retained,
      fixed + key_peak + binding_peak,
      Int64::max(fixed, Int64::max(key_raw, binding_raw)),
    ),
  )
}

///|
fn prepare_saved_effect_capture_probe(
  original : NativeLocalJournalOriginalResources,
  previous : Int64,
) -> Result[Int64, NativeLocalAdoptionIssue] {
  guard original.active_phase is Some(@arena.HostRead) && !original.interrupted else {
    return Err(OriginalResourceScopePending)
  }
  guard saved_effect_capture_probe_construction() is Some((r, e, raw)) &&
    @execution.checked_preparation_add_product(previous, r, 1L)
    is Some(retained) &&
    @execution.checked_preparation_add_product(previous, e, 1L)
    is Some(execution) else {
    return Err(ConfigurationLimit)
  }
  original.host
  .prepare_domain_original_read_construction(
    original.read,
    retained,
    execution,
    raw,
  )
  .map(_ => retained)
  .map_err(issue => OriginalResources(@arena.Read(issue)))
}

///|
fn NativeLocalSavedEffectReview::prepare_saved_capture_reference_key(
  self : NativeLocalSavedEffectReview,
  fields : @decode.ObjectView,
  packet : NativeClientRetainedEffectMaterials,
  now : Double,
) -> Result[Bytes, NativeLocalAdoptionIssue] {
  let request = self.selected.request
  guard self._retained_store_location is Some(location) &&
    self._retained_original is Some(original) &&
    self.retained_persisted is Some(persisted) &&
    @host.client_request_identity_relation(packet.request, request) ==
    @host.SameRequest &&
    original.run_definition_cid ==
    @publication.publication_contract_identity(packet.definition) &&
    original.checkpoint_cid == persisted.artifact.checkpoint_cid &&
    persisted.artifact.checkpoint.subject
    is @checkpoint.RunUnit(run_definition_cid~, ..) &&
    run_definition_cid == original.run_definition_cid &&
    epoch_text(fields, "request_scope_cid") ==
    Some(@host.client_request_scope_cid(request)) &&
    epoch_text(fields, "authority_scope_cid") ==
    Some(@host.client_request_authority_scope_cid(request)) &&
    epoch_text(fields, "request_id") ==
    Some(@host.client_request_caller_id(request)) &&
    epoch_text(fields, "run_definition_wire") ==
    Some(@publication.publication_contract_json(packet.definition)) else {
    return Err(Journal(CustodyLost))
  }
  guard self.capture.original_resources is Some(resources) else {
    return Err(OriginalResourceScopePending)
  }
  match
    prepare_saved_effect_capture_probe(
      resources,
      self._retained_constructor_bytes,
    ) {
    Ok(retained) => self._retained_constructor_bytes = retained
    Err(issue) => return Err(issue)
  }
  self.capture.with_current_adoption_material_in_original_read((
    host,
    material,
    operations,
  ) => {
    match self.require_saved_capture_current(host, material, operations, now) {
      Ok(_) => ()
      Err(issue) => return Err(issue)
    }
    let (authority, device, inode) = location
    match
      installed_publication_binding(self.namespace_id, authority, device, inode) {
      Ok(_) => ()
      Err(issue) => return Err(Journal(issue))
    }
    native_content_evidence_key(host, operations.reads)
  })
}

///|
// An approval or preview may already hold the exact combined Journal Read.
// Use its borrower proof, or require the Store's ordinary idle lifetime.
fn NativeLocalSavedEffectReview::saved_effect_store_lifetime(
  self : NativeLocalSavedEffectReview,
) -> Result[Unit, @publication_store.NativePublicationStoreIssue] {
  if self.store.uses_combined_publication() &&
    self.capture.opening is JournalAcquired(host) &&
    !host.closed &&
    !host.journal.fenced &&
    self.capture.original_resources is Some(resources) &&
    resources.bound_journal_route(host.database) is Some(route) &&
    resources.is_active_combined_read(route) &&
    route.native_journal_read_flight_current(host.database) {
    return self.store.journal_publication_current(host.database)
  }
  self.store.retained_data_current()
}

///|
fn NativeLocalSavedEffectReview::saved_capture_store_current(
  self : NativeLocalSavedEffectReview,
) -> Result[Unit, NativeLocalAdoptionIssue] {
  guard !self.retired && self._retained_store_location is Some(location) else {
    return Err(Journal(CustodyLost))
  }
  match self.store.custody_location() {
    Ok(actual) if actual == location => ()
    Ok(_) => return Err(Journal(CustodyLost))
    Err(issue) => return Err(Journal(PublicationObservation(issue)))
  }
  match self.saved_effect_store_lifetime() {
    Ok(_) => self.capture.check_original_read_lifetime()
    Err(issue) => Err(Journal(PublicationObservation(issue)))
  }
}

///|
fn NativeLocalSavedEffectReview::require_saved_capture_current(
  self : NativeLocalSavedEffectReview,
  host : NativeLocalHostConnection,
  material : @host.ClientLocalAdoptedHostMaterial[
    @sqlite.Database,
    NativeLocalAdoptionIssue,
  ],
  operations : NativeClientJournalOperationAccess,
  now : Double,
) -> Result[Unit, NativeLocalAdoptionIssue] {
  match self.saved_capture_store_current() {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  guard self._retained_original is Some(original) else {
    return Err(Journal(CustodyLost))
  }
  let capture = self.capture
  let request = self.selected.request
  match
    host.lookup_submitted_checkpoint_metadata_with_operations(
      capture.crypto,
      self.principal,
      self.connection,
      self.selected.reference,
      request,
      now,
      operations~,
      capture=Some(capture),
    ) {
    Ok(Some(actual)) if actual.checkpoint_cid == original.checkpoint_cid &&
      actual.run_definition_cid == original.run_definition_cid &&
      actual.revision == original.revision &&
      !actual.cancellation_requested => ()
    Err(Journal(issue)) => return Err(Journal(issue))
    _ => return Err(Journal(CustodyLost))
  }
  guard !self.retired &&
    capture.operation_scope(host, material, self.principal, self.connection)
    is Ok(scope) &&
    scope == @host.client_request_authority_scope_cid(request) &&
    capture.operation_account(host, material, {
      principal: self.principal,
      connection: self.connection,
      resource: "run",
      operation: "read",
    })
    is Ok(@authorization.Allow(_)) else {
    return Err(Journal(AuthorizationDenied))
  }
  self.saved_capture_store_current()
}

///|
/// Complete the reference on the same entered Read after the first Journal
/// flight returns. The Store read must finish before the Journal can check the
/// original checkpoint again.
fn NativeLocalSavedEffectReview::finish_approval_capture_in_original_read(
  self : NativeLocalSavedEffectReview,
  journal : NativeLocalStoreOperation,
  now : Double,
  wire_limits : @checkpoint.WireLimits,
) -> Result[@execution.ExecutionCapacity, NativeLocalStoreOperationIssue] {
  guard !self.retired &&
    self._retained_restoration is Some(restoration) &&
    restoration.phase is Prepared else {
    return Err(StoreOperationCapture(OriginalResourceScopePending))
  }
  if self.retained_persisted is Some(persisted) &&
    persisted.artifact.checkpoint.kind == @checkpoint.ReadAccess &&
    @host.client_effect_run_checkpoint(persisted.artifact) &&
    restoration.capture_reference_key is None &&
    restoration.capture_wire is None {
    return Ok(restoration.capacity)
  }
  let capture = self.capture
  guard epoch_text(restoration.fields, "captured_run_cid") is Some(cid) &&
    restoration.capture_reference_key is Some(key) &&
    restoration.capture_wire is None &&
    physical_equal(journal.receiver.capture, capture) &&
    journal.receiver.domain is StoreRunObservationDomain &&
    capture.original_resources is Some(resources) &&
    resources.store_operation is None &&
    journal.bridge is Some(bridge) &&
    capture.opening is JournalAcquired(host) &&
    host.database.matches_original_store_operation(bridge) &&
    self.store.matches_original_operation(bridge) ==
    self.store.uses_combined_publication() else {
    return Err(StoreOperationForeignOriginal)
  }
  // Consume the original key/attempt before either physical Store callback.
  // Refusal never reopens the Capture or substitutes an inline original.
  restoration.capture_reference_key = None
  let read = self.read_saved_effect_capture(
    restoration.packet.definition,
    cid,
    key,
    wire_limits.max_depth,
  )
  let captured = match read {
    Ok(value) => value
    Err(issue) => return Err(StoreOperationCapture(issue))
  }
  // Keep the funded wire with the original Read across every fallible handoff.
  // The constructor cannot consume it until the original return and quote succeed.
  restoration.capture_wire = Some(captured)
  match journal.begin_captured_journal_read() {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  let current = capture.with_current_adoption_material_in_original_read((
    host,
    material,
    operations,
  ) => self.require_saved_capture_current(host, material, operations, now))
  let returned = journal.finish_captured_journal_read()
  match (current, returned) {
    (Err(issue), _) => return Err(StoreOperationCapture(issue))
    (Ok(_), Err(issue)) => return Err(issue)
    (Ok(_), Ok(_)) => ()
  }
  guard !self.retired && restoration.phase is Prepared else {
    return Err(StoreOperationCapture(OriginalResourceScopePending))
  }
  let (geometry, construction) = match
    saved_effect_capture_codec_capacity(captured, wire_limits) {
    Ok(value) => value
    Err(issue) => return Err(StoreOperationCapture(issue))
  }
  guard native_saved_material_input_raw(
      geometry.input_utf16_units,
      geometry.node_upper.to_int64(),
      geometry.longest_quoted_raw_utf16,
    )
    is Some(raw) else {
    return Err(StoreOperationCapture(ConfigurationLimit))
  }
  guard saved_effect_capture_then_restore_capacity(
      construction,
      restoration.capacity,
      @execution.execution_capacity_retained_bytes(restoration.capacity) -
      restoration.computation_retained_bytes,
    )
    is Some(combined) else {
    return Err(StoreOperationCapture(ConfigurationLimit))
  }
  restoration.capacity = combined
  restoration.constructor_raw = Int64::max(restoration.constructor_raw, raw)
  restoration.phase = CaptureReady
  Ok(combined)
}

///|
// The saved Capture codec and its dependency admission use consecutive
// workspaces. Fund the unchanged complete codec peak with the returned
// Capture/receipt family live during dependency admission. Only the typed
// Capture and dependencies, and the Read's borrowed wire, reach restoration.
// Metadata, Preview and schema inputs were already retained before Capture
// admission. They cohold with both phases; include them once in each peak.
fn saved_effect_capture_then_restore_capacity(
  capture : @execution.ExecutionCapacity,
  restoration : @execution.ExecutionCapacity,
  prior_retained_bytes : Int64,
) -> @execution.ExecutionCapacity? {
  let retained = @execution.execution_capacity_retained_bytes(capture)
  guard prior_retained_bytes <=
    @execution.execution_capacity_retained_bytes(restoration) &&
    @execution.checked_preparation_add_product(
      @execution.execution_capacity_execution_bytes(capture),
      retained,
      1L,
    )
    is Some(capture_peak) &&
    @execution.checked_preparation_add_product(
      capture_peak, prior_retained_bytes, 1L,
    )
    is Some(peak) &&
    @execution.execution_capacity(retained, peak) is Some(capture_phase) else {
    return None
  }
  saved_effect_file_next_phase_capacity(capture_phase, restoration)
}

///|
fn NativeLocalSavedEffectReview::read_saved_effect_capture(
  self : NativeLocalSavedEffectReview,
  definition : @publication.PublicationContract,
  cid : String,
  key : Bytes,
  max_depth : Int32,
) -> Result[String, NativeLocalAdoptionIssue] {
  match self.saved_capture_store_current() {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  guard native_local_effect_key_scan_capacity(max_depth)
    is Some((scan, scan_block)) else {
    return Err(ConfigurationLimit)
  }
  self.store
  .observe_effect_capture(
    definition,
    cid,
    self.capture.crypto,
    layout => {
      match
        self.capture.prepare_private_store_layouts_construction(
          1,
          _ => Some(layout),
          additional_retained=self._retained_constructor_bytes,
          initial_workspace=scan,
          initial_block=scan_block,
        ) {
        Ok(retained) => self._retained_constructor_bytes = retained
        Err(Original(issue)) => return Err(issue)
        Err(_) => return Err(Encoding)
      }
      self.capture.check_original_read_lifetime().map(_ => key)
    },
    @publication_store.standalone_publication_read_entry(),
  )
  .map_err(issue => {
    NativeLocalAdoptionIssue::Journal(PublicationObservation(issue))
  })
  .bind(value => value)
}

///|
// The Store Read owns the authenticated wire. Its existing layout funds the
// borrowed scan before the constructor quote is selected. The depth-sized
// fixed array and its scalar result do not survive into any decoder.
fn native_local_effect_key_scan_capacity(depth : Int32) -> (Int64, Int64)? {
  let controls = @source.json_source_preflight_control_extent()
  guard depth > 0 &&
    @shape.collection_construction_extent({
      records: controls.record_headers + 4L,
      record_references: controls.reference_slots + 8L,
      record_words: controls.scalar_words + 12L,
      reference_arrays: 0L,
      reference_items: 0L,
      scalar_arrays: 1L,
      scalar_items: depth.to_int64(),
      maps: 0L,
      map_entries: 0L,
    })
    is Some(layout) &&
    @execution.preparation_representation_cost({
      record_headers: layout.record_headers,
      reference_slots: layout.reference_slots,
      scalar_words: layout.scalar_words,
      owned_utf16_units: 0L,
      owned_wire_bytes: 0L,
    })
    is Some(workspace) else {
    return None
  }
  Some(
    (
      workspace,
      @resources.managed_fixed_value_array_placement(depth.to_int64(), 8L),
    ),
  )
}

///|
fn saved_effect_capture_codec_capacity(
  wire : String,
  limits : @checkpoint.WireLimits,
) -> Result[
  (@source.JsonSourceGeometry, @execution.ExecutionCapacity),
  NativeLocalAdoptionIssue,
] {
  let (geometry, keys, longest) = match
    saved_effect_capture_geometry(wire, limits) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  // This outer codec preserves keys. Use the same conservative construction
  // family to include downstream re-admission of its canonical inventory and
  // body subtrees, whose key spellings are bounded by this original document.
  guard @local.installed_effect_contract_response_construction_capacity_with_key_extent(
      geometry.input_bytes,
      geometry.node_upper,
      geometry.depth_upper,
      keys,
      longest,
    )
    is Some(construction) else {
    return Err(ConfigurationLimit)
  }
  Ok((geometry, construction))
}

///|
// The authenticated raw wire remains funded by the Read. Its scalar scan
// supplies the entered constructor's quote without building a second tree.
fn saved_effect_capture_geometry(
  wire : String,
  limits : @checkpoint.WireLimits,
) -> Result[
  (@source.JsonSourceGeometry, Int32, Int32),
  NativeLocalAdoptionIssue,
] {
  match
    @source.preflight_json_source_with_key_extent(wire, {
      max_input_bytes: limits.max_wire_bytes,
      max_nodes: limits.max_nodes,
      max_depth: limits.max_depth,
    }) {
    Some(observed) => Ok(observed)
    None => Err(Journal(CustodyLost))
  }
}

///|
fn saved_effect_constructor_issue(
  issue : @arena.InstalledArenaNonModelWorkEntryIssue,
) -> NativeLocalAdoptionIssue {
  match issue {
    Unavailable => OriginalResourceScopePending
    Resource(value) =>
      OriginalResources(
        @arena.Domain(@bootstrap.Accounting(@resources.Resource(value))),
      )
    Domain(value) => OriginalResources(@arena.Domain(value))
  }
}

///|
// The original input spelling bounds parser/decoded text and source collection
// storage, not compiled IR. The compiler hook separately supplies its actual
// measured artifact placement. Pinned headers/elements remain Native-owned.
fn native_saved_material_input_raw(
  units : Int32,
  nodes : Int64,
  longest_text : Int32,
) -> Int64? {
  guard native_saved_material_input_shape(units, nodes, longest_text)
    is Some((text, references, scalars)) &&
    native_saved_effect_constructor_placement(text, references) is Some(raw) else {
    return None
  }
  Some(
    Int64::max(raw, @resources.managed_fixed_value_array_placement(scalars, 4L)),
  )
}

///|
fn native_saved_material_input_shape(
  units : Int32,
  nodes : Int64,
  longest_text : Int32,
) -> (Int64, Int64, Int64)? {
  guard units >= 0 &&
    nodes >= 0L &&
    nodes <= 2147483647L &&
    longest_text >= 0 &&
    @canonical_value.nfc_lf_retained_output_units(units.to_int64())
    is Some(normalized) &&
    @canonical_value.nfc_lf_retained_output_units(longest_text.to_int64())
    is Some(normalized_token) else {
    return None
  }
  let text = Int64::max(units.to_int64() * 3L + 8L, normalized)
  // Unicode normalization's longest token uses Int32 scalar arrays. These
  // are neither JSON-node references nor full-input UTF16 text buffers.
  let mut scalars = 256L
  while scalars < normalized_token {
    scalars *= 2L
  }
  Some((text, 16L + 4L * nodes, scalars))
}

///|
// Preserve the complete recovery envelope for actual computation material.
// The surrounding review is already admitted JSON DATA: the same original
// cursor geometry supplies its tree/text roles, never compiler syntax nodes.
// Neither component is counted again as another whole compiler allowance.
fn saved_effect_restoration_capacities(
  computation : @execution.ExecutionCapacity,
  review : String,
  geometry : @decode.SubtreeConstructionGeometry,
  depth : Int32,
) -> (@execution.ExecutionCapacity, Int64)? {
  guard @local.request_model_recovery_material_capacity(
      review, geometry, depth, 1,
    )
    is Some(metadata) &&
    @execution.add_execution_capacity(computation, metadata) is Some(combined) &&
    @execution.execution_capacity(
      native_saved_restoration_control_bytes, native_saved_restoration_control_bytes,
    )
    is Some(controls) else {
    return None
  }
  @execution.add_execution_capacity(combined, controls).map(capacity => {
    (capacity, @execution.execution_capacity_retained_bytes(computation))
  })
}

///|
/// The same original business entry backs the complete pure reconstruction.
/// It must return to the original Read before current/custody can complete.
/// The single Core before-compile hook measures placement; its compiler is
/// never issued a second time and its bytes are not added to the whole recipe.
pub fn NativeLocalSavedEffectReview::construct_approval_in_entered_constructor(
  self : NativeLocalSavedEffectReview,
  entry : @arena.InstalledArenaNonModelWorkEntry,
  record_bytes : Int32,
  action : NativeLocalEffectCheckpointAction,
  current_capacity : () -> @execution.ExecutionCapacity,
  retain_capacity : (@execution.ExecutionCapacity) -> Unit,
  current_work : () -> Bool,
  report_placement : (NativeLocalSavedEffectPlacementIssue) -> Unit,
  verify_request_value_policy~ : ((String) -> String?)? = None,
) -> Result[Unit, NativeLocalAdoptionIssue] {
  guard !self.retired &&
    self._retained_restoration is Some(restoration) &&
    (restoration.phase is Prepared || restoration.phase is CaptureReady) &&
    self.capture.original_resources is Some(resources) &&
    self.capture.read_operation.may_reuse() &&
    !resources.interrupted &&
    resources.active_phase is None &&
    self._retained_continuation is Some(_) &&
    self.retained_persisted is Some(persisted) else {
    return Err(OriginalResourceScopePending)
  }
  let capture_ready = restoration.phase is CaptureReady
  restoration.phase = ConstructorAttempted
  let target = persisted.artifact.checkpoint.kind == @checkpoint.ReadAccess
  let publication_required = match action {
    Approve | Reconcile | SignedResolution(_, Some(_)) => !target
    Reject | SignedResolution(_, None) => false
  }
  restoration.publication_required = publication_required
  restoration.reconciling = action is Reconcile
  let effect_limits = saved_effect_computation_limits
  let compilation = effect_limits.program.checking.compilation
  let limits : @host.ClientValuesRunMaterialsLimits = {
    preparation: effect_limits.program,
    sequence: @host.client_standard_values_sequence_limits(),
    max_sequence_steps: compilation.structure.steps,
    max_sequence_work: compilation.work,
    max_evidence_bytes: compilation.artifacts.bytes,
    max_evidence_nodes: compilation.artifacts.nodes,
    max_evidence_depth: compilation.artifacts.depth,
  }
  let wire_limits = saved_effect_review_wire_limits(record_bytes)
  let result = (fn() -> Result[
    NativeLocalRestoredEffectSubject,
    NativeLocalAdoptionIssue,
  ] {
    let fields = restoration.fields
    guard target != capture_ready &&
      capture_ready == (restoration.capture_wire is Some(_)) else {
      return Err(Journal(CustodyLost))
    }
    match
      entry.prepare_constructor_in_entered_scope(
        @execution.execution_capacity_retained_bytes(restoration.capacity),
        @execution.execution_capacity_execution_bytes(restoration.capacity),
        restoration.constructor_raw,
      ) {
      Err(issue) => return Err(saved_effect_constructor_issue(issue))
      Ok(_) => ()
    }
    guard !self.retired &&
      entry.constructor_scope_for(
        resources.host,
        resources.pair,
        resources.read,
      ) else {
      return Err(OriginalResourceScopePending)
    }
    let publication_present = @decode.lookup(fields, "result_derivation_wires")
      is Some(_)
    if publication_required && !publication_present {
      return Err(Journal(CustodyLost))
    }
    let request = self.selected.request
    if target {
      guard @decode.lookup(fields, "submission") is Some(original) &&
        @decode.closed_object(original, [
          "requestId", "request_scope_cid", "request_cid", "submission_cid", "principal_id",
        ])
        is Ok(original) &&
        epoch_text(original, "requestId") ==
        Some(@host.client_request_caller_id(request)) &&
        epoch_text(original, "request_scope_cid") ==
        Some(@host.client_request_scope_cid(request)) &&
        epoch_text(original, "request_cid") ==
        Some(@host.client_request_intent_cid(request)) &&
        epoch_text(original, "submission_cid") ==
        Some(restoration.submission_cid) &&
        epoch_text(original, "principal_id") == Some(self.principal) else {
        return Err(Journal(CustodyLost))
      }
    } else if epoch_text(fields, "request_scope_cid") !=
      Some(@host.client_request_scope_cid(request)) ||
      epoch_text(fields, "authority_scope_cid") !=
      Some(@host.client_request_authority_scope_cid(request)) ||
      epoch_text(fields, "request_id") !=
      Some(@host.client_request_caller_id(request)) {
      return Err(Journal(CustodyLost))
    }
    let captured = match restoration.capture_wire {
      None => None
      Some(wire) => {
        let wire_limits = saved_effect_review_wire_limits(
          self.store.effect_capture_max_bytes(),
        )
        guard epoch_text(fields, "captured_run_cid") is Some(cid) &&
          @publication.admit_publication_contract(
            "captured_run",
            wire,
            wire_limits.max_wire_bytes,
            wire_limits.max_nodes,
            wire_limits.max_depth,
          )
          is Ok(contract) &&
          @publication.publication_contract_identity(contract) == cid &&
          @publication.publication_contract_json(contract) == wire else {
          return Err(Journal(CustodyLost))
        }
        match
          @publication.prepare_saved_captured_effect_run(
            contract,
            wire_limits.max_wire_bytes,
            wire_limits.max_nodes,
            wire_limits.max_depth,
          ) {
          Ok(prepared) => Some(prepared)
          Err(_) => return Err(Journal(CustodyLost))
        }
      }
    }
    let materials = match
      restore_original_effect_material_packet(
        restoration.packet,
        { text_time: false, veca: false, },
        {
          rela: true,
          sga: false,
          tea: false,
          calendar: false,
          text_rank: false,
        },
        native_local_request_compilation_manifests(),
        limits,
        effect_limits,
        graph=self.capture.graph_snapshot_store_selected(),
        before_typed_environment=inventory => {
          reserve_saved_effect_constructor_inventory(
            entry,
            current_capacity(),
            retain_capacity,
            inventory,
            report_placement,
          )
          is Ok(_)
        },
        before_compilation=input => {
          prepare_saved_effect_compiler_placement(
            entry,
            current_capacity(),
            retain_capacity,
            input,
            limits,
            report_placement,
          )
        },
        request_value_policies=verify_request_value_policy.map(verify => {
          candidate => {
            verify_saved_effect_request_value_policies(
              candidate,
              compilation,
              inventory => {
                if !current_work() {
                  return Err(@host.RequestValuePolicyConstruction)
                }
                reserve_saved_effect_constructor_inventory(
                  entry,
                  current_capacity(),
                  retain_capacity,
                  inventory,
                  report_placement,
                )
              },
              verify,
            )
          }
        }),
        retained_submission_input=restoration.retained_submission_input,
      ) {
      Ok(value) => value
      Err(issue) => {
        restoration.material_issue = Some(issue)
        return Err(Journal(CustodyLost))
      }
    }
    // Retain the restored preparation before the fallible approval builder.
    // The same review retires its custody cycle even if that builder refuses.
    restoration.materials = Some(materials)
    if target {
      return Ok(PreflightRead(materials))
    }
    guard captured is Some(captured) else { return Err(Journal(CustodyLost)) }
    saved_effect_approval_original_from_fields(
      fields,
      materials,
      request,
      persisted,
      restoration.original_review_wire,
      wire_limits,
      effect_limits,
      publication_present,
      captured,
      schema_cursors=restoration.schema_cursors,
    ).map(value => ComputedEffect(value))
  })()
  restoration.candidate = Some(result)
  result.map(_ => ())
}

///|
/// Observe the original typed material refusal without replacing its cause by
/// a public code. This is diagnostic DATA, never a refusal/success classifier.
pub fn NativeLocalSavedEffectReview::restored_material_issue(
  self : NativeLocalSavedEffectReview,
) -> NativeClientSubmittedEffectMaterialsIssue? {
  self._retained_restoration
  .bind(value => value.material_issue)
  .map(value => NativeClientSubmittedEffectMaterialsIssue::Materials(value))
}

///|
/// Complete only back on the SAME original Read. Recheck current original
/// Host/Account/packet and checkpoint even after a failed pure constructor.
/// A failed completion cannot be retried as a renewed approval capability.
pub fn NativeLocalSavedEffectReview::complete_approval_restoration_in_original_read(
  self : NativeLocalSavedEffectReview,
  now : Double,
  approval_read : @sqlite.NativeStoreRead,
) -> Result[Unit, NativeLocalAdoptionIssue] {
  native_timing_begin(32)
  defer native_timing_end(32)
  guard !self.retired &&
    self._retained_restoration is Some(restoration) &&
    restoration.phase is ConstructorAttempted &&
    restoration.candidate is Some(candidate) &&
    self.capture.opening is JournalAcquired(host) &&
    self.capture.read_operation.may_reuse() &&
    self.capture.original_resources is Some(resources) &&
    resources.active_phase is Some(@arena.HostRead) &&
    !resources.interrupted &&
    self._retained_original is Some(metadata) &&
    self.saved_effect_store_lifetime() is Ok(_) &&
    (candidate is Err(_) || self.take_checkpoint_approval_read(true)) else {
    return Err(OriginalResourceScopePending)
  }
  restoration.phase = Completed
  match
    host.require_original_effect_material_current(
      self.capture.crypto,
      self.principal,
      self.connection,
      self.selected.reference,
      self.selected.request,
      now,
      restoration.packet,
      retained_submission_input=restoration.retained_submission_input,
    ) {
    Ok(_) => ()
    Err(Journal(issue)) => return Err(Journal(issue))
    Err(_) => return Err(Journal(CustodyLost))
  }
  let original = match candidate {
    Ok(ComputedEffect(value)) => value
    Ok(PreflightRead(materials)) =>
      return self.complete_target_read_original(
        restoration, materials, metadata, now,
      )
    Err(issue) => return Err(issue)
  }
  let original = if restoration.publication_required {
    match self.restore_saved_result_payloads(original, now, approval_read) {
      Ok(computation) => { ..original, computation, }
      Err(
        Journal(
          PublicationObservation(
            SelectedResultMissing
            | DigestMismatch as issue,
          ),
        ),
      ) if restoration.reconciling &&
        metadata.state.status == @publication.Resuming => {
        // The retained headers can still authenticate the signed approval
        // and claim. Only the unsent terminal path can consume this finding.
        restoration.refused_result_payload = Some(issue)
        original
      }
      Err(issue) => return Err(issue)
    }
  } else {
    original
  }
  self.approval_original = Some(original)
  if self.saved_approval_current_for(
      self.selected.request,
      metadata.run_definition_cid,
      metadata.checkpoint_cid,
      now,
    )
    is None {
    self.approval_original = None
    return Err(Journal(CustodyLost))
  }
  Ok(())
}

///|
fn NativeLocalSavedEffectReview::refused_result_payload(
  self : Self,
) -> @publication_store.NativePublicationStoreIssue? {
  self._retained_restoration.bind(restoration => {
    restoration.refused_result_payload
  })
}

///|
fn NativeLocalSavedEffectReview::restore_saved_result_payloads(
  self : NativeLocalSavedEffectReview,
  original : NativeLocalSavedEffectApprovalOriginal,
  now : Double,
  approval_read : @sqlite.NativeStoreRead,
) -> Result[@publication.RetainedEffectfulComputation, NativeLocalAdoptionIssue] {
  let computation = original.computation
  let count = @publication.retained_effectful_computation_result_count(
    computation,
  )
  if count != original.orderings.length() ||
    count != original.codec_cids.length() {
    return Err(Journal(CustodyLost))
  }
  if count == 0 {
    return Ok(computation)
  }
  let store = self.store
  let construction = self.capture.prepare_private_store_layouts_construction(
    count,
    index => {
      let snapshot = @publication.retained_effectful_computation_result_at(
        computation, index,
      )
      snapshot
      .bind(value => store.effect_result_payload_construction(value))
      .map(layout => {
        // The recovered row tree survives its authenticated input and the
        // sequential decrypt/validation workspace on this same Read.
        ..layout,
        retained: layout.workspace,
      })
    },
    additional_retained=self._retained_constructor_bytes,
  )
  match construction {
    Ok(value) => self._retained_constructor_bytes = value
    Err(Original(issue)) => return Err(issue)
    Err(_) => return Err(Encoding)
  }
  self.capture.with_current_adoption_material_in_original_read((
    host,
    material,
    operations,
  ) => {
    match self.require_saved_capture_current(host, material, operations, now) {
      Ok(_) => ()
      Err(issue) => return Err(issue)
    }
    let key = match native_content_evidence_key(host, operations.reads) {
      Ok(value) => value
      Err(issue) => return Err(issue)
    }
    // The outer checkpoint command already entered this Journal Read. Lend
    // its rows to the combined Store without entering a second operation.
    let entry = if store.uses_combined_publication() {
      @publication_store.journal_publication_read_entry(
        host.database,
        approval_read,
      )
    } else {
      operations.publication_read
    }
    let payloads = entry.with_read(store, read => {
      let payloads = Array(capacity=count)
      for index in 0..<count {
        let snapshot = @publication.retained_effectful_computation_result_at(
          computation, index,
        ).unwrap()
        match
          read.read_effect_result_payload(
            original.materials.run_definition,
            original.captured_contract(),
            snapshot,
            original.orderings[index],
            original.codec_cids[index],
            self.capture.crypto,
            key,
            original.wire_limits,
          ) {
          Ok(value) => payloads.push(value)
          Err(issue) => return Err(issue)
        }
      }
      Ok(payloads)
    })
    match payloads {
      Ok(values) =>
        computation
        .with_result_payloads(values)
        .map_err(_ => NativeLocalAdoptionIssue::Journal(CustodyLost))
      Err(issue) => Err(Journal(PublicationObservation(issue)))
    }
  })
}

///|
/// Pinned Native constructor placement DATA from actual text/collection counts.
/// This prices no R/E and supplies no allocation, permission or owner.
pub fn native_saved_effect_constructor_placement(
  text_units : Int64,
  reference_slots : Int64,
) -> Int64? {
  if text_units < 0L ||
    reference_slots < 0L ||
    text_units > 2147483647L ||
    reference_slots > 2147483647L {
    return None
  }
  let mut text = 1L
  while text < text_units {
    text *= 2L
  }
  let mut slots = 64L
  while slots < reference_slots {
    slots *= 2L
  }
  @resources.managed_text_reference_placement(text, reference_slots=slots + 1L)
}

///|
// One pure Host verification per original subject, BEFORE restored Graph and
// compiler construction. A decline still advances the original binder. The
// existing nominal matcher and independent Plan/Run/Request checks remain the
// only admission route; no attestation is serialized or inferred from a CID.
pub fn verify_saved_effect_request_value_policies(
  computation : @checked.EffectComputationCandidate,
  limits : @checked.CompileLimits,
  reserve : (@execution.PreparationRepresentationUnits) -> Result[
    Unit,
    @host.ClientEffectComputationIssue,
  ],
  verify : (String) -> String?,
) -> Result[
  Array[@checked.HostRequestValuePolicyEvidence],
  @host.ClientEffectComputationIssue,
] {
  let original = @checked.effect_computation_checked_program(computation)
  guard @local.request_policy_subject_prelude_inventory(
      original,
      @checked.effect_computation_supplied(computation),
      limits,
    )
    is Some((inventory, inspection)) &&
    @local.request_policy_subject_work_limit(inspection, limits)
    is Some(maximum) else {
    return Err(@host.RequestValuePolicyConstruction)
  }
  match reserve(inventory) {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  let subjects = @checked.begin_request_policy_subjects(
    original,
    limits,
    cumulative_work=Some(maximum - inspection.to_int64()),
  ) catch {
    issue => return Err(@host.RequestValuePolicies(issue))
  }
  defer @checked.retire_request_policy_subjects(subjects)
  try {
    @checked.measure_request_policy_subjects(subjects)
    guard @local.request_policy_subject_output_inventory(subjects)
      is Some(inventory) else {
      return Err(@host.RequestValuePolicyConstruction)
    }
    match reserve(inventory) {
      Err(issue) => return Err(issue)
      Ok(_) => ()
    }
    @checked.construct_request_policy_subjects(subjects)
    let evidence = []
    for index in 0..<@checked.request_policy_subject_count(subjects) {
      // Refuse an exhausted prefix before another Host verifier runs.
      if @checked.request_policy_subjects_spent_work(subjects) >=
        maximum - inspection.to_int64() {
        return Err(@host.RequestValuePolicyConstruction)
      }
      let wire = @checked.request_policy_subject_wire(subjects, index)
      let policy = verify(wire)
      match
        @checked.bind_prepared_request_policy_subject(subjects, index, policy) {
        Some(proof) => evidence.push(proof)
        None => ()
      }
    }
    Ok(evidence)
  } catch {
    issue => Err(@host.RequestValuePolicies(issue))
  }
}
