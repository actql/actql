///|
// Immutable evidence read under the original saved Checkpoint's authenticated
// custody. This record owns no execution, permission, key use or cleanup duty.
struct NativeLocalSavedEffectApprovalOriginal {
  materials : @host.ClientEffectRunMaterials
  invocation : @publication.PublicationContract
  definitions : Array[@publication.PublicationContract]
  artifacts : Array[@publication.PublicationContract]
  derivations : Array[@publication.PublicationContract]
  orderings : Array[@publication.PublicationContract]
  retentions : Array[@publication.PublicationContract]
  schema_wires : Array[String]
  schema_originals : Array[@publication.CapturedEffectDependencyBody]
  codec_cids : Array[String]
  computation : @publication.RetainedEffectfulComputation
  wire_limits : @checkpoint.WireLimits
  manifest : @publication.PublicationContract
  receipt : @publication.PublicationContract
  captured : @publication.PublicationContract
  file_projection : @publication_store.NativeFileEffectProjectionLocator?
  preview : @publication.EffectPreviewIdentity
  preview_wire : String
  preview_original : @canonical.CanonicalValue
  scope : @scope.LogicalRequestScope
  row_keys : Array[Array[@effect.EffectDispatchKey]]
  checkpoint : @checkpoint.PersistedCheckpoint
  unit_definition_cid : String
  authority : String
}

///|
// SAME closed private codec for an already funded/admitted original cursor.
// This neither parses again nor upgrades wire DATA to approval or disclosure.
fn saved_effect_review_fields_from_cursor(
  cursor : @decode.Cursor,
) -> Result[@decode.ObjectView, NativeClientRunJournalIssue] {
  let names = [
    "version", "provider", "request_scope_cid", "authority_scope_cid", "request_id",
    "run_definition_wire", "invocation_wire", "result_manifest_wire", "computation_receipt_wire",
    "review_wire", "authoring_context_cid", "captured_run_wire", "captured_run_cid",
    "result_definition_wires", "result_artifact_wires", "result_derivation_wires",
    "result_ordering_wires", "result_retention_wires", "result_schema_wires", "result_codec_cids",
    "file_projection_cid",
  ]
  let fields = match @decode.closed_object(cursor, names) {
    Ok(value) => value
    Err(_) => return Err(CustodyLost)
  }
  let projected = epoch_text(fields, "version") ==
    Some("actql-native-local-effect-review-file-projection/0.1")
  for index in 0..<11 {
    if projected && names[index] == "review_wire" {
      continue
    }
    guard epoch_text(fields, names[index]) is Some(text) && !text.is_empty() else {
      return Err(CustodyLost)
    }
  }
  let capture_valid = match epoch_text(fields, "version") {
    Some("actql-native-local-effect-review/0.1") =>
      @decode.lookup(fields, "captured_run_cid") is None &&
      epoch_text(fields, "captured_run_wire") is Some(wire) &&
      !wire.is_empty()
    Some("actql-native-local-effect-review-reference/0.1") =>
      @decode.lookup(fields, "captured_run_wire") is None &&
      epoch_text(fields, "captured_run_cid") is Some(cid) &&
      saved_effect_capture_cid_valid(cid)
    Some("actql-native-local-effect-review-file-projection/0.1") =>
      @decode.lookup(fields, "captured_run_wire") is None &&
      @decode.lookup(fields, "review_wire") is None &&
      epoch_text(fields, "captured_run_cid") is Some(cid) &&
      saved_effect_capture_cid_valid(cid) &&
      epoch_text(fields, "file_projection_cid") is Some(projection_cid) &&
      saved_effect_capture_cid_valid(projection_cid)
    _ => false
  }
  if (!projected && @decode.lookup(fields, "file_projection_cid") is Some(_)) ||
    !capture_valid ||
    epoch_text(fields, "provider") != Some("native-local-project-mock") {
    return Err(CustodyLost)
  }
  for name in ["result_definition_wires", "result_artifact_wires"] {
    guard @decode.lookup(fields, name) is Some(array) &&
      @decode.elements(array) is Ok(elements) else {
      return Err(CustodyLost)
    }
    for element in elements {
      guard @decode.text(element) is Ok(text) && !text.is_empty() else {
        return Err(CustodyLost)
      }
    }
  }
  // Old review DATA remains inspectable. Execution separately requires the
  // complete original publication group; a partial or malformed group never
  // receives a replacement contract/schema inferred from Preview.
  let publication_names = [
    "result_derivation_wires", "result_ordering_wires", "result_retention_wires",
    "result_schema_wires", "result_codec_cids",
  ]
  let mut present = 0
  for name in publication_names {
    if @decode.lookup(fields, name) is Some(_) {
      present += 1
    }
  }
  if present != 0 {
    if present != publication_names.length() {
      return Err(CustodyLost)
    }
    let count = @decode.elements(
        @decode.lookup(fields, "result_definition_wires").unwrap(),
      )
      .unwrap()
      .length()
    for name in publication_names {
      guard @decode.lookup(fields, name) is Some(array) &&
        @decode.elements(array) is Ok(elements) &&
        elements.length() == count else {
        return Err(CustodyLost)
      }
      for element in elements {
        guard @decode.text(element) is Ok(value) && !value.is_empty() else {
          return Err(CustodyLost)
        }
      }
    }
  }
  Ok(fields)
}

///|
fn saved_effect_review_texts(
  fields : @decode.ObjectView,
  name : String,
) -> Result[Array[String], NativeClientRunJournalIssue] {
  guard @decode.lookup(fields, name) is Some(array) &&
    @decode.elements(array) is Ok(elements) else {
    return Err(CustodyLost)
  }
  let result = []
  for element in elements {
    guard @decode.text(element) is Ok(value) && !value.is_empty() else {
      return Err(CustodyLost)
    }
    result.push(value)
  }
  Ok(result)
}

///|
fn saved_effect_capture_cid_valid(cid : String) -> Bool {
  if cid.length() != 71 || !cid.has_prefix("sha256:") {
    return false
  }
  for index in 7..<71 {
    let unit = cid[index].to_int()
    if !((unit >= 48 && unit <= 57) || (unit >= 97 && unit <= 102)) {
      return false
    }
  }
  true
}

///|
fn saved_effect_review_contract(
  fields : @decode.ObjectView,
  field : String,
  kind : String,
  limits : @checkpoint.WireLimits,
) -> Result[@publication.PublicationContract, NativeClientRunJournalIssue] {
  guard epoch_text(fields, field) is Some(wire) else { return Err(CustodyLost) }
  @publication.admit_publication_contract(
    kind,
    wire,
    limits.max_wire_bytes,
    limits.max_nodes,
    limits.max_depth,
  ).map_err(_ => CustodyLost)
}

///|
fn saved_effect_review_contracts(
  fields : @decode.ObjectView,
  field : String,
  kind : String,
  limits : @checkpoint.WireLimits,
) -> Result[
  Array[@publication.PublicationContract],
  NativeClientRunJournalIssue,
] {
  guard @decode.lookup(fields, field) is Some(array) &&
    @decode.elements(array) is Ok(elements) else {
    return Err(CustodyLost)
  }
  let result = []
  for element in elements {
    guard @decode.text(element) is Ok(wire) else { return Err(CustodyLost) }
    match
      @publication.admit_publication_contract(
        kind,
        wire,
        limits.max_wire_bytes,
        limits.max_nodes,
        limits.max_depth,
      ) {
      Ok(value) => result.push(value)
      Err(_) => return Err(CustodyLost)
    }
  }
  Ok(result)
}

///|
// Terminal alias/lifetime check only. No Store read, clock/current callback,
// parsed body, authority decision, renewed holding or replacement evidence.
fn NativeLocalSavedEffectReview::saved_approval_original_live(
  self : NativeLocalSavedEffectReview,
  original : NativeLocalSavedEffectApprovalOriginal,
) -> Bool {
  !self.retired &&
  !self.capture.closing &&
  self.capture.read_callback_active &&
  self.capture.read_facts_valid &&
  self.capture.read_operation_issue is None &&
  self.capture.opening is JournalAcquired(host) &&
  !host.closed &&
  !host.journal.fenced &&
  self.capture.original_resources is Some(resources) &&
  !resources.interrupted &&
  resources.active_phase is Some(@arena.HostRead) &&
  self.approval_original is Some(actual) &&
  physical_equal(actual, original) &&
  self.retained_persisted == Some(original.checkpoint) &&
  self.store.retained_data_current() is Ok(_)
}

///|
fn NativeLocalSavedEffectReview::saved_approval_current_for(
  self : NativeLocalSavedEffectReview,
  request : @host.ClientRequestIdentity,
  run_definition_cid : String,
  checkpoint_cid : String,
  now : Double,
) -> String? {
  guard request == self.selected.request &&
    self.approval_original is Some(original) &&
    self._retained_original is Some(metadata) &&
    self.capture.opening is JournalAcquired(host) &&
    original.checkpoint.artifact.checkpoint_cid == checkpoint_cid &&
    @publication.publication_contract_identity(
      original.materials.run_definition,
    ) ==
    run_definition_cid &&
    self.saved_approval_original_live(original) else {
    return None
  }
  // The live predicate above requires this SAME active original Read. Carry
  // its actual metadata/current ports through this subject callback as well;
  // the public raw Host entrance would re-admit adoption for each scope read.
  let current = self.capture.with_current_adoption_material_in_original_read((
    actual,
    _material,
    operations,
  ) => {
    if !physical_equal(actual, host) {
      return Err(CustodyLost)
    }
    Ok(
      actual.lookup_submitted_checkpoint_metadata_with_operations(
        self.capture.crypto,
        self.principal,
        self.connection,
        self.selected.reference,
        request,
        now,
        operations=Some(operations),
        capture=Some(self.capture),
      ),
    )
  })
  guard current is Ok(Ok(Some(actual))) &&
    actual.checkpoint_cid == checkpoint_cid &&
    actual.run_definition_cid == run_definition_cid &&
    actual.revision == metadata.revision &&
    !actual.cancellation_requested &&
    self.saved_approval_original_live(original) else {
    return None
  }
  Some(original.authority)
}

///|
// Existing pure restoration of the full original computation chain. The same
// Native business entry can back these constructors without moving Journal
// reads, current authorization, signing or a work claim into the compiler.
fn saved_effect_approval_original_from_fields(
  fields : @decode.ObjectView,
  materials : @host.ClientEffectRunMaterials,
  request : @host.ClientRequestIdentity,
  persisted : @checkpoint.PersistedCheckpoint,
  wire_limits : @checkpoint.WireLimits,
  effect_limits : @host.ClientEffectComputationLimits,
  publication_present : Bool,
  schema_cursors? : Array[@decode.Cursor] = [],
  capture_wire? : String? = None,
  file_projection? : NativeRestoredFileEffectProjection? = None,
) -> Result[NativeLocalSavedEffectApprovalOriginal, NativeLocalAdoptionIssue] {
  if epoch_text(fields, "run_definition_wire") !=
    Some(@publication.publication_contract_json(materials.run_definition)) {
    return Err(Journal(CustodyLost))
  }
  let invocation = match
    saved_effect_review_contract(
      fields, "invocation_wire", "run_invocation", wire_limits,
    ) {
    Ok(value) => value
    Err(issue) => return Err(Journal(issue))
  }
  let definitions = match
    saved_effect_review_contracts(
      fields, "result_definition_wires", "result_definition", wire_limits,
    ) {
    Ok(value) => value
    Err(issue) => return Err(Journal(issue))
  }
  let artifacts = match
    saved_effect_review_contracts(
      fields, "result_artifact_wires", "result_artifact", wire_limits,
    ) {
    Ok(value) => value
    Err(issue) => return Err(Journal(issue))
  }
  let derivations = if !publication_present {
    []
  } else {
    match
      saved_effect_review_contracts(
        fields, "result_derivation_wires", "derivation_evidence", wire_limits,
      ) {
      Ok(value) => value
      Err(issue) => return Err(Journal(issue))
    }
  }
  let orderings = if !publication_present {
    []
  } else {
    match
      saved_effect_review_contracts(
        fields, "result_ordering_wires", "ordering_evidence", wire_limits,
      ) {
      Ok(value) => value
      Err(issue) => return Err(Journal(issue))
    }
  }
  let retentions = if !publication_present {
    []
  } else {
    match
      saved_effect_review_contracts(
        fields, "result_retention_wires", "result_retention_policy", wire_limits,
      ) {
      Ok(value) => value
      Err(issue) => return Err(Journal(issue))
    }
  }
  let schema_wires = if !publication_present {
    []
  } else {
    match saved_effect_review_texts(fields, "result_schema_wires") {
      Ok(value) => value
      Err(issue) => return Err(Journal(issue))
    }
  }
  let codec_cids = if !publication_present {
    []
  } else {
    match saved_effect_review_texts(fields, "result_codec_cids") {
      Ok(value) => value
      Err(issue) => return Err(Journal(issue))
    }
  }
  let manifest = match
    saved_effect_review_contract(
      fields, "result_manifest_wire", "result_manifest", wire_limits,
    ) {
    Ok(value) => value
    Err(issue) => return Err(Journal(issue))
  }
  let receipt = match
    saved_effect_review_contract(
      fields, "computation_receipt_wire", "run_receipt", wire_limits,
    ) {
    Ok(value) => value
    Err(issue) => return Err(Journal(issue))
  }
  let computation_limits : @checkpoint.WireLimits = match file_projection {
    None => wire_limits
    Some(original) => {
      let (max_wire_bytes, max_nodes, max_depth) = original.packet.logical_limits
      { max_wire_bytes, max_nodes, max_depth, }
    }
  }
  let captured_result = match capture_wire {
    None =>
      saved_effect_review_contract(
        fields, "captured_run_wire", "captured_run", wire_limits,
      )
    Some(wire) => {
      guard epoch_text(fields, "captured_run_cid") is Some(cid) else {
        return Err(Journal(CustodyLost))
      }
      match
        @publication.admit_publication_contract(
          "captured_run",
          wire,
          computation_limits.max_wire_bytes,
          computation_limits.max_nodes,
          computation_limits.max_depth,
        ) {
        Ok(value) if @publication.publication_contract_identity(value) == cid &&
          @publication.publication_contract_json(value) == wire => Ok(value)
        _ => Err(CustodyLost)
      }
    }
  }
  let captured = match captured_result {
    Ok(value) => value
    Err(issue) => return Err(Journal(issue))
  }
  let review = match file_projection {
    None => epoch_text(fields, "review_wire")
    Some(original) =>
      if epoch_text(fields, "file_projection_cid") ==
        Some(original.packet.digest()) &&
        @publication.publication_contract_identity(captured) ==
        original.packet.capture_cid {
        Some(original.preview)
      } else {
        None
      }
  }
  guard review is Some(preview_wire) else { return Err(Journal(CustodyLost)) }
  let (preview, preview_original) = match
    @host.admit_client_effect_review_checkpoint_preview_with_original(
      persisted.artifact,
      materials.allowed,
      materials.run_definition,
      persisted.artifact.wire,
      preview_wire,
      wire_limits,
    ) {
    Ok(value) => value
    Err(_) => return Err(Journal(CustodyLost))
  }
  if epoch_text(fields, "authoring_context_cid") !=
    Some(@publication.effect_preview_authoring_context_cid(preview)) {
    return Err(Journal(CustodyLost))
  }
  let computation = match
    @publication.admit_retained_effectful_computation(
      materials.run_definition,
      invocation,
      definitions,
      artifacts,
      manifest,
      receipt,
      captured,
      preview,
      computation_limits.max_wire_bytes,
      computation_limits.max_nodes,
      computation_limits.max_depth,
    ) {
    Ok(value) => value
    Err(_) => return Err(Journal(CustodyLost))
  }
  let scope = match
    @host.prepared_client_effect_request_scope(materials.prepared, request) {
    Ok(value) => value
    Err(_) => return Err(Journal(CustodyLost))
  }
  let authority = @effect.logical_request_scope_authority(scope)
  let schema_originals = []
  if publication_present {
    if schema_cursors.length() != schema_wires.length() ||
      schema_wires.length() !=
      @publication.retained_effectful_computation_result_count(computation) {
      return Err(Journal(CustodyLost))
    }
    for index in 0..<schema_wires.length() {
      guard @publication.retained_effectful_computation_result_at(
          computation, index,
        )
        is Some(snapshot) else {
        return Err(Journal(CustodyLost))
      }
      let (_, _, schema_cid, _, _) = @publication.captured_result_snapshot_payload_identity(
        snapshot,
      )
      let schema = match
        @publication.admit_hashed_effect_dependency_body(
          "relation_schema",
          schema_cid,
          schema_wires[index],
          wire_limits.max_wire_bytes,
          wire_limits.max_nodes,
          wire_limits.max_depth,
          cursor=Some(schema_cursors[index]),
        ) {
        Ok(value) => value
        Err(_) => return Err(Journal(CustodyLost))
      }
      schema_originals.push(schema)
    }
  }
  if authority != @host.client_request_authority_scope_cid(request) {
    return Err(Journal(CustodyLost))
  }
  let members = @publication.effect_preview_member_count(preview)
  let mut declared_rows = 0L
  for member_index in 0..<members {
    if @publication.effect_preview_member_authority_scope_cid(
        preview, member_index,
      ) !=
      Some(authority) {
      return Err(Journal(CustodyLost))
    }
    guard @publication.effect_preview_member_max_items(preview, member_index)
      is Some(bound) &&
      bound >= 0L &&
      bound <= 2147483647L - declared_rows else {
      return Err(Journal(CustodyLost))
    }
    declared_rows += bound
  }
  let (key_bytes, key_nodes, key_depth) = @effect.effect_dispatch_key_codec_limits()
  // Keep the original checked inventory for continuation. Validation must
  // not derive every immutable key and then discard it before the caller.
  let row_keys = match
    @effect.recover_effect_preview_apply_keys(
      preview,
      scope,
      members,
      declared_rows.to_int(),
      effect_limits.effects.max_work,
      key_bytes,
      key_nodes,
      key_depth,
    ) {
    Ok(value) => value
    Err(_) => return Err(Journal(CustodyLost))
  }
  let unit = match
    @host.client_effect_review_checkpoint_unit_definition_cid(
      materials.allowed,
      materials.run_definition,
      persisted.artifact,
    ) {
    Ok(value) => value
    Err(_) => return Err(Journal(CustodyLost))
  }
  Ok({
    materials,
    invocation,
    definitions,
    artifacts,
    derivations,
    orderings,
    retentions,
    schema_wires,
    schema_originals,
    codec_cids,
    computation,
    wire_limits: computation_limits,
    manifest,
    receipt,
    captured,
    file_projection: file_projection.map(value => value.locator),
    preview,
    preview_wire,
    preview_original,
    scope,
    row_keys,
    checkpoint: persisted,
    unit_definition_cid: unit,
    authority,
  })
}

///|
/// Borrow the admitted original before deciding whether the current installer
/// must bind File settings for its approved STORE preparation. This performs
/// no signing, source capture or reacquisition.
pub fn NativeLocalSavedEffectReview::restored_keyed_file_store_original_in_original_read(
  self : Self,
) -> Result[NativeLocalSavedEffectApprovalOriginal?, NativeLocalAdoptionIssue] {
  guard self.approval_original is Some(original) &&
    self.saved_approval_original_live(original) else {
    return Err(Journal(CustodyLost))
  }
  if @host.client_effect_run_materials_has_keyed_file_store_profile(
      original.materials,
    ) {
    Ok(Some(original))
  } else {
    Ok(None)
  }
}

///|
/// Only the previously authenticated protected record for this restored Run
/// can select the projected publication body.
pub fn NativeLocalSavedEffectApprovalOriginal::file_capture_locator(
  self : Self,
) -> @publication_store.NativeFileEffectProjectionLocator? {
  self.file_projection
}
