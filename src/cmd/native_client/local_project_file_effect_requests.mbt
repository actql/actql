///|
let local_file_store_request_max_bytes : Int = 100000

///|
// The installed STORE pathname names the selected relative path inside the
// original collection. Keep the same component/depth/UTF-8 limits that the
// existing File writer expects. This creates no filesystem child.
fn local_file_store_request_path_valid(path : String) -> Bool {
  if path.is_empty() ||
    path.contains("\u{0000}") ||
    @scalar.admit_utf8_length(
      path,
      local_project_file_declaration_limits.max_path_bytes,
    )
    is Err(_) {
    return false
  }
  let mut count = 0
  for part in path.split("/") {
    count += 1
    if count > 128 ||
      part == "" ||
      part == "." ||
      part == ".." ||
      @scalar.admit_utf8_length(part.to_owned(), 1024) is Err(_) {
      return false
    }
  }
  true
}

///|
// Resolve the saved Command against the exact checked member and the same
// installed collection. A matching row/capability is not permission to send.
fn saved_project_file_store_member_matches(
  original : @local_host.NativeLocalSavedEffectApprovalOriginal,
  store : LocalProjectFileStoreInstallation,
  selected_member : Int,
  max_work : Int,
) -> Bool {
  let materials = original.run_materials()
  let preview = original.effect_preview()
  let headers = @checked.effect_program_static_headers(
    @run_host.prepared_client_effect_computation_candidate(materials.prepared),
  )
  guard @syntax.effect_header_at(headers, selected_member) is Some(header) &&
    @publication.effect_preview_member_effect_id(preview, selected_member) ==
    Some(@syntax.effect_header_id(header)) &&
    @publication.effect_preview_member_kind(preview, selected_member) ==
    Some("command") &&
    @publication.effect_preview_member_source_binding_cid(
      preview, selected_member,
    ) ==
    Some(store.binding_cid) &&
    @publication.effect_preview_member_resolved_contract(
      preview, selected_member,
    )
    is Some(@publication.Command(contract_ref, contract_cid)) &&
    @run_host.client_effect_member_descriptor(
      materials.prepared,
      @syntax.effect_header_stage(header),
      @syntax.effect_header_id(header),
      max_work,
    )
    is Ok(descriptor) else {
    return false
  }
  descriptor.0 == selected_member &&
  descriptor.2 == "command" &&
  descriptor.3 == "file_collection" &&
  descriptor.4 == contract_ref &&
  descriptor.5 == contract_cid &&
  contract_cid == store.target.command_cid
}

///|
// Borrow the two original canonical request operands. The exclusive-create
// guard is checked physically by the transfer owner at dispatch.
fn saved_project_file_store_row_operands(
  original : @local_host.NativeLocalSavedEffectApprovalOriginal,
  selected_member : Int,
  ordinal : Int,
) -> (
  @canonical.CanonicalValue,
  @canonical.CanonicalValue,
  String,
  @canonical.CanonicalValue,
)? {
  let preview = original.effect_preview()
  // This Command's original authoring commits the source enumeration as
  // dispatch order. Reject another permutation before reading request data.
  guard @publication.effect_preview_row_identity(
      preview, selected_member, ordinal,
    )
    is Some(raw) &&
    @publication.effect_preview_ordered_row_identity(
      preview, selected_member, ordinal,
    ) ==
    Some(raw) &&
    original.ordered_row_original(selected_member, ordinal) is Some(row) &&
    @canonical.object_field(row, "target_row_identity")
    is Some(@canonical.Object(_) as target) &&
    @canonical.object_field(row, "intended_changes") is Some(changes) &&
    @canonical.object_field_count(changes) == Some(2) &&
    @canonical.object_field(changes, "state")
    is Some(@canonical.String("present")) &&
    @canonical.object_field(changes, "value")
    is Some(@canonical.Object(_) as value) &&
    @canonical.object_field(value, "path") is Some(@canonical.String(path)) &&
    local_file_store_request_path_valid(path) &&
    @canonical.object_field(value, "content")
    is Some(@canonical.Object(_) as content) else {
    return None
  }
  let exact = match @canonical.object_field(value, "overwrite") {
    None => @canonical.object_field_count(value) == Some(2)
    Some(@canonical.Bool(false)) =>
      @canonical.object_field_count(value) == Some(3)
    _ => false
  }
  if !exact {
    return None
  }
  for name in ["before", "after", "target_guard"] {
    guard @canonical.object_field(row, name) is Some(state) &&
      @canonical.object_field_count(state) == Some(1) &&
      @canonical.object_field(state, "state")
      is Some(@canonical.String("not_applicable")) else {
      return None
    }
  }
  Some((target, value, path, content))
}

///|
// Both callers borrow the already checked canonical target and value
// preimages. Count the exact UTF-8 span before allocating the request body.
fn native_project_file_store_request_bytes(
  store : LocalProjectFileStoreInstallation,
  target : String,
  value : String,
  max_bytes : Int,
) -> Int? {
  guard local_project_file_cid_text(store.binding_cid) &&
    local_project_file_cid_text(store.target.command_cid) else {
    return None
  }
  // The fixed JSON punctuation and validated CID spellings are all ASCII.
  let fixed = "{\"binding\":\"\",\"command\":\"\",\"target\":,\"value\":}".length() +
    store.binding_cid.length() +
    store.target.command_cid.length()
  guard fixed <= max_bytes &&
    @scalar.admit_utf8_length(target, max_bytes - fixed) is Ok(target_bytes) &&
    @scalar.admit_utf8_length(value, max_bytes - fixed - target_bytes)
    is Ok(value_bytes) else {
    return None
  }
  Some(fixed + target_bytes + value_bytes)
}

///|
// Synchronous encoder for the one original Command request. The caller
// backs the builder and returned String using the admitted exact extent.
fn native_project_file_store_request_body(
  store : LocalProjectFileStoreInstallation,
  target : String,
  value : String,
) -> String {
  let builder = StringBuilder()
  builder.write_string("{\"binding\":\"")
  builder.write_string(store.binding_cid)
  builder.write_string("\",\"command\":\"")
  builder.write_string(store.target.command_cid)
  builder.write_string("\",\"target\":")
  builder.write_string(target)
  builder.write_string(",\"value\":")
  builder.write_string(value)
  builder.write_string("}")
  builder.to_string()
}

///|
priv struct LocalProjectFileSavedStoreRequest {
  cid : String
  bytes : Int
  path : String
  content : @canonical.CanonicalValue
}

///|
// All requests borrow the one exact approved member and current installation.
priv struct LocalProjectFileSavedStoreMember {
  member_index : Int
  installation : LocalProjectFileStoreInstallation
  requests : Array[LocalProjectFileSavedStoreRequest]
}

///|
// The caller funds the exact extent before allocating the canonical request.
fn saved_project_file_store_request(
  original : @local_host.NativeLocalSavedEffectApprovalOriginal,
  store : LocalProjectFileStoreInstallation,
  selected_member : Int,
  ordinal : Int,
  record_limit : Int,
  before_body : (Int) -> Bool,
) -> LocalProjectFileSavedStoreRequest? {
  let preview = original.effect_preview()
  let max_bytes = Int::min(record_limit, local_file_store_request_max_bytes)
  guard saved_project_file_store_row_operands(
      original, selected_member, ordinal,
    )
    is Some((_, _, path, content)) &&
    @publication.effect_preview_ordered_row_correlation_wire(
      preview, selected_member, ordinal,
    )
    is Some(target) &&
    @publication.effect_preview_ordered_row_intended_value_wire(
      preview, selected_member, ordinal,
    )
    is Some(value) &&
    native_project_file_store_request_bytes(store, target, value, max_bytes)
    is Some(bytes) &&
    before_body(bytes) else {
    return None
  }
  let wire = native_project_file_store_request_body(store, target, value)
  guard @sha.text_hex(wire) is Ok(digest) else { return None }
  Some({ cid: "sha256:" + digest, bytes, path, content, })
}

///|
// A single local constructor owns the request body and CID; only the builder,
// digest state and bounded selector controls overlap the already retained rows.
fn saved_file_store_request_capacity(
  bytes : Int,
  scratch : Int64,
) -> @execution.ExecutionCapacity? {
  guard @execution.preparation_representation_cost({
      record_headers: 2L,
      reference_slots: 3L,
      scalar_words: 1L,
      owned_utf16_units: 71L,
      owned_wire_bytes: 0L,
    })
    is Some(retained) &&
    @execution.preparation_representation_cost({
      // The original StringBuilder grows and trims synchronously; its bound
      // is in UTF-16 units, so the exact admitted UTF-8 extent dominates.
      record_headers: 8L,
      reference_slots: 4L,
      scalar_words: 4L,
      owned_utf16_units: 4L * bytes.to_int64() + 1L,
      owned_wire_bytes: 0L,
    })
    is Some(writer) &&
    @execution.checked_preparation_add_product(scratch, writer, 1L)
    is Some(active) &&
    @execution.checked_preparation_add_product(retained, active, 1L)
    is Some(peak) else {
    return None
  }
  @execution.execution_capacity(retained, peak)
}

///|
// Authenticate the complete ordered request vector up front. The caller's Read
// and its original capacity remain current; this operation allocates no IO.
fn prepare_saved_project_file_store_member(
  original : @local_host.NativeLocalSavedEffectApprovalOriginal,
  store : LocalProjectFileStoreInstallation,
  selected_member : Int,
  limits : @checkpoint.WireLimits,
  max_work : Int,
  current : () -> Bool,
  fund : (@execution.ExecutionCapacity?, Int64?) -> Bool,
) -> LocalProjectFileSavedStoreMember? raise ClientStop {
  let preview = original.effect_preview()
  guard current() &&
    @publication.effect_preview_row_count(preview, selected_member)
    is Some(rows) &&
    rows <= max_work &&
    @publication.effect_preview_member_capability_evidence_cid(
      preview, selected_member,
    )
    is Some(expected) else {
    return None
  }
  let count = rows.to_int64()
  let depth = limits.max_depth
  guard @execution.preparation_array_representation(1L, count, false)
    is Some(result) &&
    @execution.preparation_representation_cost({
      ..result,
      record_headers: result.record_headers + 1L,
      reference_slots: result.reference_slots + 2L,
      scalar_words: result.scalar_words + 1L,
    })
    is Some(retained) &&
    @execution.preparation_array_representation(1L, count, false)
    is Some(vector) &&
    @encode.hash_writer_live_key_inventory(0, 1) is Some(hash) &&
    @execution.preparation_representation_cost({
      // CID vector and Json string alternatives, SHA finish controls and one
      // checked descriptor, saved row, scalar admission and path-component frame.
      record_headers: vector.record_headers + hash.record_headers + count + 32L,
      reference_slots: vector.reference_slots +
      hash.reference_slots +
      count +
      40L,
      scalar_words: vector.scalar_words + hash.scalar_words + 24L,
      owned_utf16_units: hash.owned_utf16_units +
      local_project_file_declaration_limits.max_path_bytes.to_int64(),
      owned_wire_bytes: hash.owned_wire_bytes,
    })
    is Some(scratch) &&
    @execution.checked_preparation_add_product(retained, scratch, 1L)
    is Some(peak) &&
    fund(
      @execution.execution_capacity(retained, peak),
      @local_host.native_saved_effect_constructor_placement(
        local_project_file_declaration_limits.max_path_bytes.to_int64(),
        count + 64L,
      ),
    ) &&
    current() &&
    saved_project_file_store_member_matches(
      original, store, selected_member, max_work,
    ) else {
    return None
  }
  let requests : Array[LocalProjectFileSavedStoreRequest] = Array(capacity=rows)
  let cids : Array[Json] = Array(capacity=rows)
  // The warm Recovery envelope owns these exact prefix/suffix bytes. Keep its
  // aggregate allowance even though only per-row bodies return from this scope.
  let fixed = "{\"binding\":\"\",\"requests\":[]}".length() +
    store.binding_cid.length()
  let mut remaining = limits.max_wire_bytes - fixed
  if remaining < 0 {
    return None
  }
  for ordinal in 0..<rows {
    let separator = if ordinal == 0 { 0 } else { 1 }
    guard current() &&
      saved_project_file_store_request(
        original,
        store,
        selected_member,
        ordinal,
        remaining - separator,
        bytes => {
          current() &&
          fund(
            saved_file_store_request_capacity(bytes, scratch),
            @local_host.native_saved_effect_constructor_placement(
              bytes.to_int64(),
              64L,
            ),
          ) &&
          current()
        },
      )
      is Some(request) else {
      return None
    }
    requests.push(request)
    cids.push(Json::string(request.cid))
    remaining -= request.bytes + separator
  }
  // Existing capability body has fixed installation CIDs and one 71-byte
  // ASCII digest per row. Current connection text may require JSON escapes.
  let bound = 2048L + 6L * store.file.name.length().to_int64() + 74L * count
  guard bound <= 2147483647L &&
    @run_host.client_protocol_metadata_construction_bytes(
      Int::min(limits.max_wire_bytes, bound.to_int()),
      32L + count,
      copies=3,
    )
    is Some((metadata, controls)) &&
    @execution.checked_preparation_add_product(metadata, controls, 1L)
    is Some(codec) &&
    @execution.checked_preparation_add_product(scratch, codec, 1L)
    is Some(capability_peak) &&
    fund(
      @execution.execution_capacity(0L, capability_peak),
      @local_host.native_saved_effect_constructor_placement(bound, count + 64L),
    ) &&
    current() &&
    native_project_file_store_capability_cid(
      store,
      cids,
      limits.max_wire_bytes,
      limits.max_nodes,
      depth,
    ) ==
    expected &&
    current() else {
    return None
  }
  Some({ member_index: selected_member, installation: store, requests, })
}

///|
fn native_file_store_canonical_value(
  value : Json,
  bytes : Int,
  nodes : Int,
  depth : Int,
) -> String raise ClientStop {
  let canonical = @canonical.from_json(
    value,
    nodes,
    depth,
    bytes,
    data_keys=true,
  ) catch {
    _ => stop("LocalOriginalFileStoreRequestUnavailable")
  }
  @canonical.stringify_value(canonical, bytes, nodes, depth) catch {
    _ => stop("LocalOriginalFileStoreRequestUnavailable")
  }
}

///|
// Retain the exact Content reference inventory before stream and pins can
// retire. Each request checks the original Artifact's same row/input borrow;
// equal public JSON without that borrow cannot establish Content custody.
fn LocalCommandBusinessPreparation::bind_original_file_store_requests(
  self : Self,
  prepared : @run_host.PreparedClientEffectComputation,
  inputs : @strategy.CapturedEffectInputs,
  member_index : Int,
  artifact : @run_host.ClientEffectLocalResultArtifact,
  proposal : LocalProjectFileEffectProposal,
  construction : LocalNativeMockEffectImportConstruction,
  limits : @run_host.PublicationOutputExportLimits,
  record_limit : Int,
  current : () -> Bool,
) -> Unit raise ClientStop {
  let original = self.original
  let wire = limits.payload_wire
  let work = @run_host.client_standard_effect_computation_limits().effects.max_work
  let bytes = Int::min(record_limit, local_file_store_request_max_bytes)
  let store = proposal.store
  guard current() &&
    proposal.recovery is None &&
    record_limit > 0 &&
    local_project_file_cid_text(store.binding_cid) &&
    local_project_file_cid_text(store.target.command_cid) else {
    stop("LocalOriginalFileStoreRequestUnavailable")
  }
  // The inventory's cells and wires are moved from the same receipt.
  // These controls cover that move and one synchronous row borrow/return.
  guard @execution.preparation_representation_cost({
      record_headers: 10L,
      reference_slots: 29L,
      scalar_words: 9L,
      owned_utf16_units: 0L,
      owned_wire_bytes: 0L,
    })
    is Some(control_bytes) &&
    construction.prepare_body(
      original,
      @execution.execution_capacity(control_bytes, control_bytes),
    ) else {
    stop("LocalOriginalFileStoreRequestUnavailable")
  }
  @run_host.prepare_client_effect_command_content_artifact(
    prepared,
    inputs,
    member_index,
    artifact,
    limits.max_result_fields,
    work,
  )
  .map_err(issue => LocalNativeMockEffectProposalIssue::CommandContent(issue))
  .native_effect_proposal(original)
  let prefix = "{\"binding\":\"" + store.binding_cid + "\",\"requests\":["
  let mut envelope_bytes = prefix.length() + 2
  for row_index, row in proposal.rows {
    guard current() &&
      row is ProposedFileStore(selector, changes) &&
      @scalar.admit_utf8_length(changes, bytes) is Ok(changes_bytes) &&
      @scalar.admit_utf8_length(selector, bytes - changes_bytes)
      is Ok(selector_bytes) else {
      stop("LocalOriginalFileStoreRequestUnavailable")
    }
    // The closed parser, Content comparison, request writer and digest run
    // in this same frame. Earlier returned requests remain charged.
    let row_bytes = changes_bytes + selector_bytes
    guard native_mock_effect_dependency_body_capacity(
        Int::max(row_bytes, 1),
        Int::min(wire.max_nodes, row_bytes + 1),
        wire.max_depth,
      )
      is Some(decoded) &&
      @execution.preparation_representation_cost({
        record_headers: 12L,
        reference_slots: 18L,
        scalar_words: 12L,
        owned_utf16_units: 4L * row_bytes.to_int64() + 1024L,
        owned_wire_bytes: row_bytes.to_int64() + 512L,
      })
      is Some(text) &&
      @execution.checked_preparation_add_product(
        @execution.execution_capacity_execution_bytes(decoded),
        text,
        1L,
      )
      is Some(peak) &&
      construction.prepare_body(
        original,
        @execution.execution_capacity(0L, peak),
      ) else {
      stop("LocalOriginalFileStoreRequestUnavailable")
    }
    guard native_mock_preview_json(changes) is Object(change) &&
      change.length() == 2 &&
      json_text(change, "state") == Some("present") &&
      change.get("value") is Some(Object(fields) as value) &&
      json_text(fields, "path") is Some(path) &&
      local_file_store_request_path_valid(path) &&
      fields.get("content") is Some(Object(_) as content) &&
      // This physical Native route currently creates an exclusive target.
      (match fields.get("overwrite") {
        None => fields.length() == 2
        Some(False) => fields.length() == 3
        _ => false
      }) else {
      stop("LocalOriginalFileStoreRequestUnavailable")
    }
    let borrowed = @run_host.borrow_client_effect_command_content(
        prepared,
        inputs,
        member_index,
        artifact,
        row_index,
        "content",
        limits.max_result_fields,
        work,
      )
      .map_err(issue => {
        LocalNativeMockEffectProposalIssue::CommandContent(issue)
      })
      .native_effect_proposal(original)
    defer @run_host.release_client_effect_command_content(borrowed)
    let content_wire = @run_host.client_effect_command_content_wire(borrowed)
      .map_err(issue => {
        LocalNativeMockEffectProposalIssue::CommandContent(issue)
      })
      .native_effect_proposal(original)
    if content_wire !=
      native_file_store_canonical_value(
        content,
        bytes,
        wire.max_nodes,
        wire.max_depth,
      ) {
      stop("LocalOriginalFileStoreRequestUnavailable")
    }
    let value_wire = native_file_store_canonical_value(
      value,
      bytes,
      wire.max_nodes,
      wire.max_depth,
    )
    let separator = if row_index == 0 { 0 } else { 1 }
    guard native_project_file_store_request_bytes(
        store, selector, value_wire, bytes,
      )
      is Some(request_bytes) &&
      request_bytes <= record_limit - envelope_bytes - separator else {
      stop("LocalOriginalFileStoreRequestUnavailable")
    }
    let request = native_project_file_store_request_body(
      store, selector, value_wire,
    )
    guard @scalar.admit_utf8_length(request, request_bytes) is Ok(actual) &&
      actual == request_bytes &&
      @sha.text_hex(request) is Ok(digest) &&
      current() else {
      stop("LocalOriginalFileStoreRequestUnavailable")
    }
    // The request replaces the two projected Strings in this exact row.
    // Keep their construction peak and add only the increase in held text.
    let added = Int64::max(
      0L,
      request.length().to_int64() +
      71L -
      selector.length().to_int64() -
      changes.length().to_int64(),
    )
    guard @execution.preparation_representation_cost({
        record_headers: 2L,
        reference_slots: 0L,
        scalar_words: 0L,
        owned_utf16_units: added,
        owned_wire_bytes: 0L,
      })
      is Some(retained) &&
      construction.prepare_body(
        original,
        @execution.execution_capacity(retained, retained),
      ) else {
      stop("LocalOriginalFileStoreRequestUnavailable")
    }
    proposal.rows[row_index] = BoundFileStore(request, "sha256:" + digest)
    envelope_bytes += request_bytes + separator
  }
  // A second copy (the actual recovery envelope) is retained alongside the
  // row requests. Fund it and its builder/digest before joining any records.
  guard current() &&
    envelope_bytes <= record_limit &&
    @execution.preparation_representation_cost({
      record_headers: 4L,
      reference_slots: 5L,
      scalar_words: 4L,
      owned_utf16_units: envelope_bytes.to_int64() + 71L,
      owned_wire_bytes: 0L,
    })
    is Some(retained) &&
    @execution.preparation_representation_cost({
      record_headers: 5L,
      reference_slots: 3L,
      scalar_words: 8L,
      owned_utf16_units: 3L * envelope_bytes.to_int64(),
      owned_wire_bytes: envelope_bytes.to_int64(),
    })
    is Some(scratch) &&
    construction.prepare_body(
      original,
      @execution.execution_capacity(retained, retained + scratch),
    ) else {
    stop("LocalOriginalFileStoreRequestUnavailable")
  }
  let builder = StringBuilder()
  builder.write_string(prefix)
  for row_index, row in proposal.rows {
    guard row is BoundFileStore(request, cid) &&
      local_project_file_cid_text(cid) else {
      stop("LocalOriginalFileStoreRequestUnavailable")
    }
    if row_index > 0 {
      builder.write_string(",")
    }
    builder.write_string(request)
  }
  builder.write_string("]}")
  let recovery = builder.to_string()
  guard @scalar.admit_utf8_length(recovery, record_limit) is Ok(actual) &&
    actual == envelope_bytes &&
    @sha.text_hex(recovery) is Ok(digest) else {
    stop("LocalOriginalFileStoreRequestUnavailable")
  }
  proposal.recovery = Some((recovery, "sha256:" + digest))
}

///|
// Materialize the one checked dependency snapshot while its original export
// is readable. This is the completed Result's immutable backing, with no
// rerun or replay of the Source/Compute. Content custody moves afterwards.
fn LocalCommandBusinessPreparation::retain_project_file_result_dependency(
  self : Self,
  captured : @strategy.CapturedEffectRunDAG,
  inputs : @strategy.CapturedEffectInputs,
  publication : LocalProjectFileKeyedPublication,
  result_export : LocalProjectFileResultExport,
  construction : LocalNativeMockEffectImportConstruction,
  limits : @run_host.PublicationOutputExportLimits,
  record_limit : Int,
  current : () -> Bool,
) -> Unit raise ClientStop {
  let original = self.original
  let entry = result_export.original
  guard current() &&
    entry.artifact is Some(artifact) &&
    entry.exported is Some(exported) &&
    entry.stream is Some(stream) &&
    entry.receipt is Some(receipt) else {
    stop("LocalOriginalFileStoreRequestUnavailable")
  }
  let (extent, nodes, row_count, depth) = @execution.completed_relation_export_snapshot_extent(
      stream, receipt,
    )
    .map_err(issue => LocalNativeMockEffectProposalIssue::Completed(issue))
    .native_effect_proposal(original)
  construction
  .prepare_body_result(
    native_mock_effect_dependency_body_capacity(
      Int::max(1, extent),
      Int::max(1, nodes),
      Int::max(1, depth),
    ),
  )
  .native_effect_proposal(original)
  let wire = limits.payload_wire
  let snapshot = @execution.start_completed_relation_export_snapshot(
      stream,
      receipt,
      wire.max_bytes,
      wire.max_nodes,
      wire.max_depth,
      limits.max_result_workspace_entries,
    )
    .map_err(issue => LocalNativeMockEffectProposalIssue::Completed(issue))
    .native_effect_proposal(original)
  entry.snapshot = Some(snapshot)
  while !snapshot
        .advance(256)
        .map_err(issue => LocalNativeMockEffectProposalIssue::Completed(issue))
        .native_effect_proposal(original).0 {
    if !current() {
      stop("LocalOriginalFileStoreRequestUnavailable")
    }
  }
  let (rows, fields) = snapshot
    .finish()
    .map_err(issue => LocalNativeMockEffectProposalIssue::Completed(issue))
    .native_effect_proposal(original)
  snapshot.cancel()
  entry.snapshot = None
  entry._retained_wire = Some(rows)
  let materials = publication.materials
  let dependency = @run_host.admit_client_effect_dependency_capture(
      materials,
      inputs,
      artifact,
      entry.index,
      exported,
      receipt,
      rows,
      record_limit,
      wire.max_nodes,
      wire.max_depth,
      before_body=Some((bytes, nodes, depth) => {
        current() &&
        construction
        .prepare_body_result(
          native_mock_effect_canonical_body_capacity(bytes, nodes, depth),
        )
        .retain_mock_effect_proposal_issue(issue => {
          original.retain_primary(CommandBusinessEffectProposals(issue))
        })
      }),
    )
    .map_err(issue => LocalNativeMockEffectProposalIssue::Dependency(issue))
    .native_effect_proposal(original)
  if !current() {
    stop("LocalOriginalFileStoreRequestUnavailable")
  }
  entry._retained_dependency = Some(dependency)
  self.prepare_project_file_public_result(
    materials,
    captured,
    inputs,
    publication,
    result_export,
    construction,
    limits,
    (rows, fields, extent, nodes, row_count, depth),
    record_limit,
    current,
  )
}
