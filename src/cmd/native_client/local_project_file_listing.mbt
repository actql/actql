///|
// The issued file reference contract is the same on either Native transport.
fn local_file_resource_reference_contract(
  collection? : Bool = false,
) -> Result[@contract.Contract, @row_host.RowHostIssue] {
  let wire = if collection {
    "{\"type\":\"resource_ref\",\"nullable\":false,\"resource_kind\":\"file_collection\"}"
  } else {
    "{\"type\":\"resource_ref\",\"nullable\":false,\"resource_kind\":\"file\"}"
  }
  let syntax = match
    @source.parse_json(wire, {
      max_input_bytes: 1024,
      max_nodes: 32,
      max_depth: 4,
    }) {
    Ok(value) => value
    Err(_) => return Err(@row_host.RowHostIssue::InvalidSpecification)
  }
  let cursor = match
    @decode.admit(syntax, {
      max_nodes: 32,
      max_depth: 4,
      max_string_bytes: 1024,
      max_total_string_bytes: 1024,
    }) {
    Ok(value) => value
    Err(_) => return Err(@row_host.RowHostIssue::InvalidSpecification)
  }
  let contract = match
    @contract.read_checked(cursor, {
      max_nodes: 32,
      max_depth: 4,
      max_text_bytes: 1024,
    }) {
    Ok(value) => value
    Err(_) => return Err(@row_host.RowHostIssue::InvalidSpecification)
  }
  Ok(contract)
}

///|
// Owned by the installed Source's existing Request. The new reference's
// authorization closes over currentness only. The mint's temporary wire and
// lookup's listing alias are separate and are retired by the Source owner.
priv struct LocalProjectFileSourceProjection {
  file : LocalProjectFileInput
  declaration : @row_host.RowDeclaration
  scope : String
  authority : String
  contract : @contract.Contract
  current : () -> Bool
  fund : (Int64, Int64) -> Bool
  mint : @admitted.ReferenceIssuer
  pending : Ref[String?]
  live : Ref[Bool]
  listing : Ref[@row_file.NativeDirectoryListingSource?]
  mut lookup : @run_host.ClientKeyedLookupInput?
  mut lookup_content : LocalProjectFileLookupContent?
  mut listing_started : Bool
  mut listing_name_workspace : Int64
  issuer : @admitted.ReferenceIssuer
}

///|
fn prepare_local_project_file_source_projection(
  files : LocalProjectFileInputs,
  file : LocalProjectFileInput,
  authority : String,
  current : () -> Bool,
  fund : (Int64, Int64) -> Bool,
) -> Result[LocalProjectFileSourceProjection, @row_file.NativeRelationFileIssue] {
  guard files.environment_declaration(file) is Some(declaration) &&
    file.declaration is Some((_, scope, _)) &&
    !file.content_version &&
    local_project_file_cid_text(scope) &&
    local_project_file_cid_text(authority) &&
    current() else {
    return Err(ForeignOriginal)
  }
  // The closed eight-field value issuer borrows this same Read's bound.
  // Fund the fixed contract parser and both issuer/closure records first.
  guard @decode.preserving_json_admission_construction_inventory(1024, 32, 4)
    is Some(parser) &&
    @execution.preparation_representation_cost({
      record_headers: 16L,
      reference_slots: 37L,
      scalar_words: 17L,
      owned_utf16_units: 0L,
      owned_wire_bytes: 0L,
    })
    is Some(retained) &&
    @execution.preparation_representation_cost({
      record_headers: parser.record_headers + 16L,
      reference_slots: parser.reference_slots + 37L,
      scalar_words: parser.scalar_words + 17L,
      owned_utf16_units: parser.owned_utf16_units,
      owned_wire_bytes: 1024L,
    })
    is Some(peak) &&
    fund(retained, peak) else {
    return Err(Capacity)
  }
  if !current() {
    return Err(Unavailable)
  }
  guard files.environment_declaration(file) is Some(original) &&
    physical_equal(original, declaration) &&
    file.declaration is Some((_, original_scope, _)) &&
    original_scope == scope else {
    return Err(ForeignOriginal)
  }
  let contract = match local_file_resource_reference_contract() {
    Ok(value) => value
    Err(_) => return Err(InvalidInput)
  }
  let pending : Ref[String?] = Ref(None)
  let live = Ref(true)
  let listing : Ref[@row_file.NativeDirectoryListingSource?] = Ref(None)
  let mint = @admitted.bind_reference_issuer(
    (selected, wire) => {
      @contract.nonnull_resource_ref_kind(selected) == Some("file") &&
      pending.val == Some(wire)
    },
    _ => live.val && current() && live.val,
  )
  let issuer = @admitted.bind_reference_reissuer((selected, wire) => {
    guard listing.val is Some(original) else { return None }
    original.reissue_listed_file_reference(selected, wire)
  })
  Ok({
    file,
    declaration,
    scope,
    authority,
    contract,
    current,
    fund,
    mint,
    pending,
    live,
    listing,
    lookup: None,
    lookup_content: None,
    listing_started: false,
    listing_name_workspace: 0L,
    issuer,
  })
}

///|
fn local_project_file_cid_text(value : String) -> Bool {
  if value.length() != 71 || !value.has_prefix("sha256:") {
    return false
  }
  for index in 7..<71 {
    let unit = value[index].to_int()
    if !((unit >= 48 && unit <= 57) || (unit >= 97 && unit <= 102)) {
      return false
    }
  }
  true
}

///|
let local_project_file_resource_wire_bytes : Int = 512

///|
fn local_project_file_projection_quote(name : String) -> (Int64, Int64)? {
  guard @encode.quoted_string_construction_extent(name) is Some((bytes, _)) &&
    bytes <= 24578L &&
    @encode.hash_writer_construction_inventory(4, 1) is Some(hash) else {
    return None
  }
  local_project_file_reference_quote({
    record_headers: hash.record_headers,
    reference_slots: hash.reference_slots,
    scalar_words: hash.scalar_words,
    owned_utf16_units: hash.owned_utf16_units,
    owned_wire_bytes: hash.owned_wire_bytes,
  })
}

///|
fn local_project_file_reference_quote(
  extra : @execution.PreparationRepresentationUnits,
) -> (Int64, Int64)? {
  let bytes = local_project_file_resource_wire_bytes
  guard @encode.text_writer_construction_inventory(bytes, 9, 1) is Some(writer) &&
    @decode.preserving_json_parser_construction_inventory(bytes, 9, 1)
    is Some(parser) else {
    return None
  }
  // issue_reference keeps its original wire and decoded closed envelope; the
  // parser, canonical emissions and digest are temporary. The path is borrowed.
  // Only ASCII and the four fixed-format CIDs enter the resource envelope.
  guard @execution.preparation_representation_cost({
      record_headers: 32L,
      reference_slots: 64L,
      scalar_words: 32L,
      owned_utf16_units: 2L * bytes.to_int64() + 71L,
      owned_wire_bytes: 0L,
    })
    is Some(retained) &&
    @execution.preparation_representation_cost({
      record_headers: extra.record_headers +
      3L * writer.record_headers +
      parser.record_headers +
      32L,
      reference_slots: extra.reference_slots +
      3L * writer.reference_slots +
      parser.reference_slots +
      48L,
      scalar_words: extra.scalar_words +
      3L * writer.scalar_words +
      parser.scalar_words +
      96L,
      owned_utf16_units: extra.owned_utf16_units +
      3L * writer.owned_utf16_units +
      parser.owned_utf16_units +
      192L +
      2L * bytes.to_int64(),
      owned_wire_bytes: bytes.to_int64() + extra.owned_wire_bytes,
    })
    is Some(scratch) &&
    @execution.checked_preparation_add_product(retained, scratch, 1L)
    is Some(peak) else {
    return None
  }
  Some((retained, peak))
}

///|
// The same canonical identity preimage as the installed Local connector.
fn local_project_file_identity(
  scope : String,
  name : String,
) -> String raise @encode.EncodeFailure {
  let writer = @encode.hashing_writer(name.length() * 6 + 128, 3, 1)
  @encode.begin_object(writer)
  @encode.key(writer, "path")
  @encode.string_value(writer, name)
  @encode.key(writer, "root_scope")
  @encode.string_value(writer, scope)
  @encode.end_object(writer)
  "sha256:" + @encode.finish_hash(writer)
}

///|
fn local_project_file_metadata_version(
  metadata : @local_filesystem.NativeOrdinaryFileMetadata,
) -> String raise @encode.EncodeFailure {
  // This existing version fact uses the original metadata serialization order.
  let writer = @encode.hashing_writer(160, 4, 1)
  @encode.begin_object(writer)
  @encode.key(writer, "size")
  @encode.string_value(writer, metadata.size.to_string())
  @encode.key(writer, "modifiedSeconds")
  @encode.string_value(writer, metadata.modified_seconds.to_string())
  @encode.key(writer, "modifiedNanos")
  @encode.string_value(writer, metadata.modified_nanoseconds.to_string())
  @encode.end_object(writer)
  "sha256:" + @encode.finish_hash(writer)
}

///|
fn local_project_file_resource_wire(
  scope : String,
  authority : String,
  identity : String,
  collection_boundary? : String? = None,
) -> String raise @encode.EncodeFailure {
  let writer = @encode.writer(local_project_file_resource_wire_bytes, 9, 1)
  @encode.begin_object(writer)
  @encode.key(writer, "$actql_ref")
  @encode.string_value(writer, "resource")
  @encode.key(writer, "authority_scope_cid")
  @encode.string_value(writer, authority)
  @encode.key(writer, "boundary_cid")
  @encode.string_value(writer, collection_boundary.unwrap_or(scope))
  @encode.key(writer, "identity_cid")
  @encode.string_value(writer, identity)
  @encode.key(writer, "provider_identity_cid")
  @encode.string_value(writer, scope)
  @encode.key(writer, "provider_namespace")
  @encode.string_value(writer, "local")
  @encode.key(writer, "resource_kind")
  @encode.string_value(
    writer,
    if collection_boundary is Some(_) {
      "file_collection"
    } else {
      "file"
    },
  )
  @encode.key(writer, "version")
  @encode.string_value(writer, "actql-resource-ref/0.1")
  @encode.end_object(writer)
  @encode.finish(writer)
}

///|
fn LocalProjectFileSourceProjection::project_file(
  self : Self,
  name : String,
  metadata : @local_filesystem.NativeOrdinaryFileMetadata,
) -> Result[(@admitted.CheckedValue, String), @row_file.NativeRelationFileIssue] {
  guard self.live.val &&
    self.pending.val is None &&
    @scalar.admit_utf8_length(name, 4096) is Ok(_) &&
    metadata.size >= 0L &&
    metadata.modified_nanoseconds >= 0 &&
    metadata.modified_nanoseconds < 1000000000 &&
    (self.current)() else {
    return Err(ForeignOriginal)
  }
  guard local_project_file_projection_quote(name) is Some((retained, peak)) &&
    (self.fund)(retained, peak) else {
    return Err(Capacity)
  }
  guard self.live.val &&
    self.pending.val is None &&
    (self.current)() &&
    self.live.val else {
    return Err(Unavailable)
  }
  try {
    let identity = local_project_file_identity(self.scope, name)
    let wire = local_project_file_resource_wire(
      self.scope,
      self.authority,
      identity,
    )
    let version = local_project_file_metadata_version(metadata)
    self.pending.val = Some(wire)
    defer {
      self.pending.val = None
    }
    @admitted.issue_reference(self.mint, self.contract, wire, {
      max_bytes: local_project_file_resource_wire_bytes,
      max_nodes: 9,
      max_depth: 1,
      max_text_units: local_project_file_resource_wire_bytes,
    })
    .map(value => (value, version))
    .map_err(_ => InvalidInput)
  } catch {
    _ => Err(InvalidInput)
  }
}

///|
let local_project_file_suffix_media_types : Array[(String, String)] = [
  (".txt", "text/plain"),
  (".md", "text/markdown"),
  (".csv", "text/csv"),
  (".json", "application/json"),
  (".jsonl", "application/x-ndjson"),
  (".pdf", "application/pdf"),
  (".png", "image/png"),
  (".jpg", "image/jpeg"),
  (".jpeg", "image/jpeg"),
  (".xml", "application/xml"),
]

///|
fn local_project_file_has_ascii_suffix(name : String, suffix : String) -> Bool {
  let offset = name.length() - suffix.length()
  if offset < 0 {
    return false
  }
  for index in 0..<suffix.length() {
    let unit = name[offset + index].to_int()
    let lower = if unit >= 65 && unit <= 90 { unit + 32 } else { unit }
    if lower != suffix[index].to_int() {
      return false
    }
  }
  true
}

///|
fn local_project_file_media_type(name : String) -> String {
  for (suffix, media) in local_project_file_suffix_media_types {
    if local_project_file_has_ascii_suffix(name, suffix) {
      return media
    }
  }
  "application/octet-stream"
}

///|
fn local_project_file_directory_root_extent(
  path : String,
  diagnostics : Int,
) -> (Int64, Int64)? {
  guard @scalar.admit_utf8_length(path, 2147483647) is Ok(path_bytes) else {
    return None
  }
  local_project_file_directory_root_extent_for_bytes(path_bytes, diagnostics)
}

///|
fn local_project_file_directory_root_extent_for_bytes(
  path_bytes : Int,
  diagnostics : Int,
) -> (Int64, Int64)? {
  guard diagnostics > 0 &&
    path_bytes > 0 &&
    @local_filesystem.native_filesystem_read_layout() is Some(layout) &&
    @local_filesystem.native_directory_observation_payload_bytes()
    is Some(directory_stat) &&
    layout.root_payload_bytes > 0L &&
    layout.acquisition_payload_bytes > 0L &&
    layout.external_object_overhead_bytes > 0L else {
    return None
  }
  let pathname = path_bytes.to_int64() + 1L
  let diagnostic = diagnostics.to_int64() + 1L
  // The Root owns its retained path and its error, close, namespace and
  // census diagnostics. A refused observation can also leave its diagnostic
  // String with that same physical Root. Both native payloads are compiled
  // sizes; the caller's already-retained path String is borrowed.
  guard native_storage_sum([
      layout.root_payload_bytes,
      directory_stat,
      layout.external_object_overhead_bytes,
      layout.external_object_overhead_bytes,
      pathname,
      4L * diagnostic,
    ])
    is Ok(root_bytes) &&
    @execution.preparation_representation_cost({
      record_headers: 6L,
      reference_slots: 9L,
      scalar_words: 4L,
      owned_utf16_units: diagnostic,
      owned_wire_bytes: root_bytes,
    })
    is Some(retained) &&
    native_storage_sum([
      retained,
      layout.acquisition_payload_bytes,
      layout.external_object_overhead_bytes,
      // UTF-8 input, C pathname, named-directory comparison and returned
      // diagnostic bytes can overlap the retained Root. Failed closes keep
      // their original diagnostics instead of using a future caller's space.
      3L * pathname,
      2L * diagnostic,
    ])
    is Ok(native_peak) &&
    @execution.preparation_representation_cost({
      record_headers: 8L,
      reference_slots: 10L,
      scalar_words: 6L,
      owned_utf16_units: 2L * diagnostic,
      owned_wire_bytes: native_peak,
    })
    is Some(peak) else {
    return None
  }
  Some((retained, peak))
}

///|
fn local_project_file_directory_inventory_extent(
  frame_bytes : Int,
  workspace_bytes : Int,
  root_workspace : Int64,
  diagnostics : Int,
) -> (Int64, Int64)? {
  if frame_bytes <= 0 ||
    workspace_bytes <= 0 ||
    root_workspace < 0L ||
    diagnostics <= 0 {
    return None
  }
  // The stamped Bytes and inventory cursor survive the synchronous walk.
  // The callback already includes the private stamp in the frame extent;
  // the directory observation is borrowed. Currentness checks can need Root
  // workspace beside the frame. The bounded C walk can replace one Root
  // diagnostic while its buffer is live; the named-path check is sequential.
  let walk = workspace_bytes.to_int64() + diagnostics.to_int64() + 1L
  guard @execution.preparation_representation_cost({
      record_headers: 3L,
      reference_slots: 3L,
      scalar_words: 4L,
      owned_utf16_units: 0L,
      owned_wire_bytes: frame_bytes.to_int64(),
    })
    is Some(retained) &&
    @execution.checked_preparation_add_product(
      retained,
      Int64::max(root_workspace, walk),
      1L,
    )
    is Some(peak) else {
    return None
  }
  Some((retained, peak))
}

///|
fn local_project_file_directory_page_workspace(max_bytes : Int) -> Int64? {
  guard max_bytes > 0 &&
    // At most the open page's items key, the nine listing item keys and
    // eight keys of the original closed, flat Local ResourceRef envelope.
    @encode.text_writer_live_key_inventory(max_bytes, 18, 4) is Some(writer) &&
    // The synchronous item measuring writer can coexist with the page
    // writer. It owns no text; envelope measurement has fewer live keys.
    @encode.text_writer_live_key_inventory(0, 17, 2) is Some(measure) else {
    return None
  }
  @execution.preparation_representation_cost({
    // Item and metadata carriers, two token results, canonical reference
    // emitter stack, and one encoding/refusal result. Names, observed file
    // custody and the UTF-8 page Bytes have their own original allowances.
    record_headers: writer.record_headers + measure.record_headers + 24L,
    reference_slots: writer.reference_slots + measure.reference_slots + 38L,
    scalar_words: writer.scalar_words + measure.scalar_words + 26L,
    owned_utf16_units: writer.owned_utf16_units +
    measure.owned_utf16_units +
    160L,
    owned_wire_bytes: 0L,
  })
}

///|
fn local_project_file_directory_name_workspace(
  name_bytes : Int,
  diagnostic_ceiling : Int,
) -> Int64? {
  guard name_bytes > 0 &&
    diagnostic_ceiling > 0 &&
    @local_filesystem.native_filesystem_read_layout() is Some(layout) &&
    layout.observation_payload_bytes > 0L &&
    layout.external_object_overhead_bytes > 0L else {
    return None
  }
  let name = name_bytes.to_int64()
  let diagnostic = diagnostic_ceiling.to_int64() + 1L
  guard native_storage_sum([
      // The selected stat and its native parent-stat workspace. The earlier
      // item's stat and name are already held by the listed File table.
      layout.observation_payload_bytes,
      layout.observation_payload_bytes,
      layout.external_object_overhead_bytes,
      // A UTF-8 encoding and its NUL-terminated C basename can coexist
      // during observation or currentness. The inventory slice borrows Bytes.
      name,
      name + 1L,
      diagnostic,
    ])
    is Ok(native_bytes) else {
    return None
  }
  @execution.preparation_representation_cost({
    // Entry/view and decode controls, observed File and metadata, the
    // lookahead and pending page item, and its fixed timestamp representation.
    record_headers: 28L,
    reference_slots: 55L,
    scalar_words: 32L,
    owned_utf16_units: name + diagnostic + 160L,
    owned_wire_bytes: native_bytes,
  })
}

///|
fn LocalProjectFileSourceProjection::fund_listing_name(
  self : Self,
  name_bytes : Int,
  diagnostic_ceiling : Int,
) -> Result[Unit, @local_filesystem.NativeFilesystemIssue] {
  if !self.live.val {
    return Err(@local_filesystem.GenerationMismatch)
  }
  guard local_project_file_directory_name_workspace(
      name_bytes, diagnostic_ceiling,
    )
    is Some(workspace) else {
    return Err(@local_filesystem.CapacityExceeded)
  }
  let additional = workspace - self.listing_name_workspace
  if additional > 0L {
    if !(self.fund)(0L, additional) {
      return Err(@local_filesystem.CapacityExceeded)
    }
    // Keep the debit even when the caller's next original-current check
    // refuses. Retained names and stats enter the separate File table quote.
    self.listing_name_workspace = workspace
  }
  Ok(())
}

///|
// Bind the already selected Query child and its original capacity before
// installing its physical directory transport. The same capture retains
// each listed file generation until the keyed Content borrows return.
fn LocalProjectFileSourceProjection::prepare_listing(
  self : Self,
  read : @local_values.ClientInstalledSourceRead,
  acquisition : @row_host.RowAcquisition,
  ledger : @initial_resources.Ledger,
  page : @row_host.RowPageLimits,
  inventory_bytes : Int,
  diagnostic_ceiling : Int,
) -> Result[
  (@row_host.RowRun, @row_file.NativeDirectoryListingSource),
  @row_file.NativeRelationFileIssue,
] {
  guard self.live.val && !self.listing_started else { return Err(Unavailable) }
  // A Read from a different File declaration must not start this Root.
  guard @row_host.check_row_acquisition_original(
      acquisition,
      self.declaration,
      @row_host.row_acquisition_requirement(acquisition),
    )
    is Ok(_) &&
    @local_values.installed_source_read_provider_original(read, acquisition)
    is Some(capacity) &&
    @row_host.row_acquisition_listing_report_bounds(acquisition)
    is Ok((rows, _)) &&
    rows >= 0L &&
    rows <= local_project_file_declaration_limits.max_files.to_int64() &&
    page.max_bytes <= local_project_file_declaration_limits.max_page_bytes else {
    return Err(ForeignOriginal)
  }
  if !(self.current)() || !self.live.val || self.listing_started {
    return Err(Unavailable)
  }
  guard local_project_file_directory_root_extent(
      self.file.root,
      diagnostic_ceiling,
    )
    is Some((root_retained, root_peak)) &&
    local_project_file_directory_page_workspace(page.max_bytes)
    is Some(page_workspace) &&
    @execution.checked_preparation_add_product(
      @execution.execution_capacity_execution_bytes(capacity),
      page_workspace,
      1L,
    )
    is Some(page_execution) &&
    @execution.execution_capacity(
      @execution.execution_capacity_retained_bytes(capacity),
      page_execution,
    )
    is Some(page_capacity) else {
    return Err(Capacity)
  }
  match @local_values.check_installed_source_read_ledger(read, ledger) {
    Err(issue) => return Err(ManagedRead(issue))
    Ok(_) => ()
  }
  if !self.live.val || self.listing_started {
    return Err(Unavailable)
  }
  self.listing_started = true
  let run = match
    @local_values.start_installed_source_read_listing_rows(
      read,
      acquisition,
      Some(capacity),
      "native-project-file-listing",
      attempt => {
        self.live.val &&
        self.listing.val is Some(listing) &&
        listing.verifies_transport(attempt)
      },
      local_project_file_declaration_limits.max_listing_bytes.to_int64(),
      page.max_bytes.to_int64(),
      response_capacity=true,
    ) {
    Err(issue) => return Err(ManagedRead(issue))
    Ok(value) => value
  }
  // The managed Read already retains the RowRun. Before handing out its
  // response borrow, keep a failed or revoked start on that same Read.
  if !self.live.val || !(self.current)() || !self.live.val {
    return Err(Unavailable)
  }
  match
    @row_host.begin_row_run_with_page_limits(
      run,
      page,
      rows.to_int(),
      reference_issuer=Some(self.issuer),
    ) {
    Err(issue) => return Err(Row(issue))
    Ok(_) => ()
  }
  let borrow = match @row_host.borrow_row_run_responses(run, acquisition) {
    Err(issue) => return Err(Row(issue))
    Ok(value) => value
  }
  let listing = @row_file.prepare_native_directory_listing_source(
    borrow,
    ledger,
    self.file.root,
    page,
    local_project_file_declaration_limits.max_entries,
    inventory_bytes,
    diagnostic_ceiling,
    () => {
      if (self.fund)(root_retained, root_peak) {
        Ok(())
      } else {
        Err(Capacity)
      }
    },
    {
      current: () => self.live.val && (self.current)() && self.live.val,
      before_inventory: (frame, workspace) => {
        guard local_project_file_directory_inventory_extent(
            frame,
            workspace,
            root_peak - root_retained,
            diagnostic_ceiling,
          )
          is Some((retained, peak)) &&
          (self.fund)(retained, peak) else {
          return Err(@local_filesystem.CapacityExceeded)
        }
        Ok(())
      },
      before_name: bytes => self.fund_listing_name(bytes, diagnostic_ceiling),
      before_page: (selected, limits) => {
        guard physical_equal(selected, borrow) && limits == page else {
          return Err(ForeignOriginal)
        }
        @row_host.grow_row_run_response_construction_capacity(
          selected, page_capacity,
        ).map_err(issue => Row(issue))
      },
      before_file_hold: retained => {
        if (self.fund)(retained, retained) {
          Ok(())
        } else {
          Err(Capacity)
        }
      },
      project_file: (name, _, metadata) => {
        self
        .project_file(name, metadata)
        .map(selected => {
          (selected.0, selected.1, local_project_file_media_type(name))
        })
      },
    },
  )
  match listing {
    Err(issue) => Err(issue)
    Ok(original) => {
      self.listing.val = Some(original)
      Ok((run, original))
    }
  }
}

///|
fn LocalProjectFileSourceProjection::close(
  self : Self,
) -> Result[Bool, @row_file.NativeRelationFileIssue] {
  self.live.val = false
  if self.pending.val is Some(_) {
    return Ok(false)
  }
  if self.lookup is Some(lookup) {
    match finish_native_keyed_lookup_cleanup(lookup) {
      Err(issue) => return Err(Lookup(issue))
      Ok(false) => return Ok(false)
      Ok(true) => self.lookup = None
    }
  }
  if self.lookup_content is Some(content) {
    if content.failure is Some(failure) {
      match failure.retry_cleanup() {
        Err(issue) => return Err(issue)
        Ok(false) => return Ok(false)
        Ok(true) => content.failure = None
      }
    }
    if content.pending_read is Some(read) {
      // An adopted failure has already returned this Read. With no capture
      // owner, this is the existing managed child's first actual return.
      match @local_values.retire_installed_keyed_source_read(read) {
        Err(issue) => return Err(ManagedRead(issue))
        Ok(_) => content.pending_read = None
      }
    }
    // These captures close their own Readers and Store returns. Their
    // committed raw bytes remain held. No lookup Journal query or retry
    // is allowed here, including after an uncertain activation or page.
    while content.captures.last() is Some(original) {
      match original.close() {
        Err(issue) => return Err(issue)
        Ok(false) => return Ok(false)
        Ok(true) => content.captures.pop() |> ignore
      }
    }
  }
  if self.listing.val is Some(listing) {
    match listing.close() {
      Err(issue) => return Err(issue)
      Ok(false) => return Ok(false)
      Ok(true) => ()
    }
    if !listing.retire_file_generations() {
      return Ok(false)
    }
    self.listing.val = None
  }
  // The command still owns the Journal and its primary issue. Releasing
  // these in-memory aliases after physical stop does not acknowledge,
  // roll back, or settle an uncertain transaction.
  self.lookup_content = None
  Ok(true)
}

///|
// The command keeps one byte-only reservation until its physical projection
// and logical Read both acknowledge retirement.
priv struct LocalProjectFileListingConstruction {
  ledger : @initial_resources.Ledger
  capacity : @initial_resources.CapacityReservation
  mut retained : Int64
  mut workspace : Int64
  mut peak : Int64
  mut refusal : @initial_resources.LedgerIssue?
}

///|
fn LocalProjectFileListingConstruction::fund(
  self : Self,
  retained : Int64,
  peak : Int64,
  reusable? : Bool = retained == 0L,
) -> Bool {
  if retained < 0L || peak < retained || self.refusal is Some(_) {
    return false
  }
  // The name decoder asks only for additional reusable workspace. Each other
  // constructor supplies its retained increment and simultaneous local peak.
  let workspace_delta = if reusable { peak - retained } else { 0L }
  guard native_storage_sum([self.retained, retained]) is Ok(total) &&
    native_storage_sum([self.workspace, workspace_delta]) is Ok(workspace) &&
    native_storage_sum([total, workspace, peak - retained - workspace_delta])
    is Ok(execution) else {
    return false
  }
  let execution = Int64::max(execution, self.peak)
  match
    @initial_resources.grow_capacity_reservation(
      self.ledger,
      self.capacity,
      total,
      execution,
    ) {
    Err(issue) => {
      self.refusal = Some(issue)
      false
    }
    Ok(_) => {
      self.retained = total
      self.workspace = workspace
      self.peak = execution
      true
    }
  }
}

///|
fn LocalCommandPreparationOriginal::bind_project_file_listing(
  self : Self,
  files : LocalProjectFileInputs,
  file : LocalProjectFileInput,
  read : @local_values.ClientInstalledSourceRead,
  acquisition : @row_host.RowAcquisition,
  authority : String,
) -> Unit raise ClientStop {
  guard self.host is Some(host) &&
    self.business is Some(business) &&
    business.execution is Some(execution) &&
    business.active &&
    business.project_file_read is Some(selected) &&
    physical_equal(selected, read) &&
    business.project_file_projection is None &&
    business.project_file_construction is None &&
    local_project_file_environment_owner_current(self, files) else {
    stop("LocalBusinessOriginalUnavailable")
  }
  let ledger = command_preparation_result(
    host
    .borrow_domain_retained_execution_ledger(execution)
    .map_err(issue => CommandRetainedExecution(issue)),
    stage=Some("project-file-listing-ledger"),
  )
  if @local_values.check_installed_source_read_ledger(read, ledger)
    is Err(issue) {
    self.retain_primary(CommandBusinessSource(ManagedRead(issue)))
    stop("LocalOriginalSourceReadUnavailable")
  }
  // Four retained controls cover the funding record, its Option, the current
  // observer and the funding callback. The projection quotes its own backing.
  let controls = @execution.preparation_representation_cost({
    record_headers: 4L,
    reference_slots: 12L,
    scalar_words: 8L,
    owned_utf16_units: 0L,
    owned_wire_bytes: 0L,
  }).unwrap_or_else(() => stop("LocalOriginalSourceCapacityUnavailable"))
  let capacity = command_preparation_result(
    @initial_resources.reserve_capacity(ledger, controls, controls).map_err(issue => {
      CommandSavedFileResource(issue)
    }),
    stage=Some("project-file-listing-capacity"),
  )
  let construction : LocalProjectFileListingConstruction = {
    ledger,
    capacity,
    retained: controls,
    workspace: 0L,
    peak: controls,
    refusal: None,
  }
  business.project_file_construction = Some(construction)
  let current = () => {
    local_project_file_environment_owner_current(self, files) &&
    business.project_file_read is Some(original) &&
    physical_equal(original, read) &&
    @local_values.check_installed_source_read_current(read) is Ok(_)
  }
  let projection = match
    prepare_local_project_file_source_projection(
      files,
      file,
      authority,
      current,
      (retained, peak) => construction.fund(retained, peak),
    ) {
    Ok(value) => value
    Err(issue) => {
      if construction.refusal is Some(primary) {
        self.retain_primary(CommandSavedFileResource(primary))
      } else {
        self.retain_primary(CommandBusinessSource(issue))
      }
      stop("LocalOriginalSourceReadUnavailable")
    }
  }
  business.project_file_projection = Some(projection)
  let limits = local_project_file_declaration_limits
  // The inventory holds one kind byte and a terminated name per declared
  // entry. The filesystem quotes the actual stamp and scan workspace itself.
  guard @execution.checked_preparation_add_product(
      0L,
      limits.max_entries.to_int64(),
      limits.max_path_bytes.to_int64() + 2L,
    )
    is Some(inventory) &&
    inventory <= 2147483647L else {
    stop("LocalOriginalSourceCapacityUnavailable")
  }
  // Use the existing RowRun page parser limits with the File declaration's
  // page and row ceilings. The original acquisition checks its own row bound.
  let page : @row_host.RowPageLimits = {
    max_bytes: limits.max_page_bytes,
    max_nodes: 400000,
    max_depth: 32,
    max_rows: limits.max_files,
  }
  match
    projection.prepare_listing(
      read,
      acquisition,
      ledger,
      page,
      inventory.to_int(),
      self.profile.diagnostic_ceiling,
    ) {
    Ok(_) => ()
    Err(issue) => {
      if construction.refusal is Some(primary) {
        self.retain_primary(CommandSavedFileResource(primary))
      } else {
        self.retain_primary(CommandBusinessSource(issue))
      }
      stop("LocalOriginalSourceReadUnavailable")
    }
  }
}
