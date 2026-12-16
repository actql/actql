///|
/// Immutable implementation selection. The public listing declaration remains
/// distinct from the physical Text-row declaration; neither is reference or
/// read authority. The SAME capacity original belongs to the managed Plan.
/// The installing Source funds/retains this holder and its original issuer and
/// method before construction; no issuance or current callback runs here.
struct NativeRelationFileListingProvider {
  declaration : @rows.RowDeclaration
  resource : String
  transport : NativeRelationFileListingTransport
  limits : NativeRelationFileLimits
  capacity : @execution.ExecutionCapacity
  now_ms : (() -> Int64)?
  issuer : @admitted.ReferenceIssuer
  issue_resource : (String) -> Result[
    @admitted.CheckedValue,
    NativeRelationFileIssue,
  ]
}

///|
priv enum NativeRelationFileListingTransport {
  DocumentListing(
    NativeRelationFilePreparedProvider,
    NativeRelationFileListingFields,
  )
  DirectoryListing(String, NativeDirectoryListingLimits, Bool)
}

///|
/// Bind an optional original Host monotonic clock. A managed capture retains
/// its own start/last observations; sharing this immutable provider never
/// shares or resets another Read's timer. This port issues no read authority.
pub fn prepare_native_relation_file_listing_provider(
  declaration : @rows.RowDeclaration,
  resource : String,
  physical : NativeRelationFilePreparedProvider,
  fields : NativeRelationFileListingFields,
  issuer : @admitted.ReferenceIssuer,
  issue_resource : (String) -> Result[
    @admitted.CheckedValue,
    NativeRelationFileIssue,
  ],
  now_ms~ : (() -> Int64)? = None,
) -> Result[NativeRelationFileListingProvider, NativeRelationFileIssue] {
  if !declaration.views.any(view => view.resource == resource) ||
    !file_listing_fields_valid(physical, fields) {
    return Err(InvalidInput)
  }
  guard file_listing_provider_capacity(
      physical,
      if physical.response_measured {
        Some(1)
      } else {
        None
      },
    )
    is Some(capacity) else {
    return Err(Capacity)
  }
  // The listing inventory already contains the physical typed projection.
  // Adding physical.capacity would charge that same projection twice.
  Ok({
    declaration,
    resource,
    transport: DocumentListing(physical, fields),
    limits: physical.limits,
    capacity,
    issuer,
    now_ms,
    issue_resource,
  })
}

///|
pub fn prepare_native_relation_directory_listing_provider(
  declaration : @rows.RowDeclaration,
  resource : String,
  root : String,
  limits : NativeRelationFileLimits,
  walk : NativeDirectoryListingLimits,
  content_version : Bool,
  issuer : @admitted.ReferenceIssuer,
  issue_resource : (String) -> Result[
    @admitted.CheckedValue,
    NativeRelationFileIssue,
  ],
  now_ms : () -> Int64,
) -> Result[NativeRelationFileListingProvider, NativeRelationFileIssue] {
  if !declaration.views.any(view => view.resource == resource) ||
    !file_capture_text(root, walk.max_path_bytes) ||
    walk.max_entries <= 0 ||
    walk.max_files <= 0 ||
    walk.max_depth < 0 ||
    walk.max_examined_bytes <= 0 ||
    walk.max_duration_ms <= 0L ||
    walk.max_file_bytes <= 0L ||
    walk.max_read_bytes <= 0L {
    return Err(InvalidInput)
  }
  guard native_directory_listing_extent(limits, walk) is Some(bytes) &&
    @execution.execution_capacity(bytes, bytes) is Some(capacity) else {
    return Err(Capacity)
  }
  Ok({
    declaration,
    resource,
    transport: DirectoryListing(root, walk, content_version),
    limits,
    capacity,
    issuer,
    now_ms: Some(now_ms),
    issue_resource,
  })
}

///|
fn native_directory_listing_extent(
  limits : NativeRelationFileLimits,
  walk : NativeDirectoryListingLimits,
) -> Int64? {
  guard @files.native_filesystem_read_layout() is Some(layout) &&
    @execution.preparation_representation_cost({
      record_headers: 2L + walk.max_depth.to_int64(),
      reference_slots: 5L + 3L * walk.max_depth.to_int64(),
      scalar_words: 20L,
      owned_utf16_units: 0L,
      owned_wire_bytes: 0L,
    })
    is Some(control) &&
    @execution.checked_preparation_add_product(
      layout.root_payload_bytes +
      layout.external_object_overhead_bytes +
      limits.diagnostic_ceiling.to_int64(),
      walk.max_path_bytes.to_int64(),
      3L,
    )
    is Some(directory) &&
    @execution.checked_preparation_add_product(
      control,
      directory,
      1L + walk.max_depth.to_int64(),
    )
    is Some(stack) &&
    @execution.checked_preparation_add_product(
      stack +
      layout.reader_payload_bytes +
      layout.acquisition_payload_bytes +
      2L * layout.external_object_overhead_bytes +
      65536L,
      limits.diagnostic_ceiling.to_int64(),
      2L,
    )
    is Some(walker) &&
    @execution.checked_preparation_add_product(
      walker,
      limits.page.max_bytes.to_int64(),
      8L,
    )
    is Some(page) else {
    return None
  }
  Some(page)
}

///|
pub fn NativeRelationFileListingProvider::capacity(
  self : Self,
) -> @execution.ExecutionCapacity {
  self.capacity
}

///|
/// Match the original typed listing and the physical locator that funds its
/// caller. This comparison does not issue a reference or open the Source.
pub fn NativeRelationFileListingProvider::matches_original(
  self : Self,
  declaration : @rows.RowDeclaration,
  resource : String,
  physical : NativeRelationFilePreparedProvider,
) -> Bool {
  physical_equal(self.declaration, declaration) &&
  self.resource == resource &&
  self.transport is DocumentListing(selected, _) &&
  physical_equal(selected, physical)
}

///|
pub fn NativeRelationFileListingProvider::matches_directory_original(
  self : Self,
  declaration : @rows.RowDeclaration,
  resource : String,
) -> Bool {
  physical_equal(self.declaration, declaration) &&
  self.resource == resource &&
  self.transport is DirectoryListing(_, _, _)
}

///|
fn NativeRelationFileListingProvider::document_provider(
  self : Self,
) -> NativeRelationFilePreparedProvider? {
  match self.transport {
    DocumentListing(provider, _) => Some(provider)
    DirectoryListing(_, _, _) => None
  }
}

///|
fn file_listing_provider_capacity(
  physical : NativeRelationFilePreparedProvider,
  response_bytes : Int32?,
) -> @execution.ExecutionCapacity? {
  let limits = physical.limits
  guard file_capture_response_backing_page(limits.page, response_bytes)
    is Some(page) else {
    return None
  }
  guard @rows.relation_document_raw_construction_inventory(page) is Some(raw) &&
    file_listing_construction_inventory(physical, response_bytes)
    is Some(listing) &&
    @execution.compose_preparation_representation([raw, listing])
    is Some(document) &&
    @execution.preparation_representation_cost(document) is Some(bytes) &&
    @files.native_filesystem_read_layout() is Some(layout) &&
    file_capture_transport_capacity(physical.selection, limits, layout)
    is Some(transport) &&
    @execution.checked_preparation_add_product(bytes, transport, 1L)
    is Some(total) &&
    @execution.execution_capacity(total, total) is Some(capacity) else {
    return None
  }
  Some(capacity)
}
