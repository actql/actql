///|
// Logical representation census, not a native allocator/RSS measurement.
// H/R/S below mean headers/reference slots/scalar words. Charge simultaneous
// variants conservatively, including mutually exclusive failure paths:
//
// * Original acquisition selector: H1/R4/S1. The managed-input arm retains
//   acquisition/read/selected-capacity/provider; managed Query arms borrow
//   acquisition/read/provider (R3), within the same R4 peak; ordinary arms borrow one.
// * Capture holder: H1/R27/S8 (26 optional references plus borrowed limits;
//   offset, three progression flags, phase, advancing and two listing clocks).
//   Its Some wrappers: H26/R26/S26. Content's own child storage is additional.
// * Selection snapshot: record + two path arrays + optional key path Some,
//   H4/R(7 + path lengths)/S1. Strings/limits/declarations remain borrowed.
// * First failure chain: carrier, owner Some, outer issue, inner issue,
//   FileCaptureStop, two Result carriers, saved failure Some: H9/R10/S8,
//   including the managed read's extra typed acquisition-issue wrapper.
// * Persistent verify/cleanup closures and one live mapping closure: H3/R3.
// * Filesystem managed values: observation H1/R3; its tagged read arm
//   H1/R2/S1; generation H1/S3;
//   chunk H1/R1/S1; Root/Reader failures H2/R4 and their Some H2/R2/S2.
// * Buffers: receive array, exact Bytes, returned chunk Bytes, path UTF8 Bytes,
//   diagnostic Bytes, four decoded diagnostic strings/builders: H9. Their
//   bodies are counted separately below and in the provider transport quote.
// * Quote values: mapping/document inventories H2/S10, layout H1/S5,
//   projection geometry H1/R2/S2, singleton array H1/R1, capacity H1/S2;
//   six result Some wrappers H6/R6/S6. No borrowed Contract tree is copied.
// * Fixed call frontier: prepare/advance/close -> helper -> current owner ->
//   Common/FS entry. Count original and map_err Result at each of four levels,
//   plus two tuple projections (source identity and capture progress), and
//   the managed start's Some(original Ledger): H11/R13/S11. Common's own variable parser/execution frontiers are quoted by
//   their existing inventories, not duplicated or replaced by this census.
//
// * Keyed document/page/retention entry, refusal and return products: H10/R14/S10.
//   Its original RowKeyedAcquisition/read/provider/issuer arm uses the same
//   four borrowed selector slots. Its separate raw-provider capacity is added
//   before reservation; checked keyed-row response storage remains RowRun-owned.
//
// The default reservation retains this complete peak until final close.
// Completed automatic keyed Content alone uses the explicit retained census
// below after its original constructors/I/O retire and local aliases are cut.
// No phase/GC credit is inferred. Fixed VM stack frames belong to the baseline.
fn file_capture_metadata_capacity(
  selection : NativeRelationFileSelection,
  limits : NativeRelationFileLimits,
  prepared_provider? : NativeRelationFilePreparedProvider? = None,
  listing? : Bool = false,
  response_quote_nodes? : Int? = None,
) -> Int64? {
  guard @execution.checked_preparation_add_product(
      selection.items_path.length().to_int64(),
      selection.key_path.map(path => path.length().to_int64()).unwrap_or(0L),
      1L,
    )
    is Some(paths) else {
    return None
  }
  file_capture_metadata_capacity_for_paths(
    paths, limits, prepared_provider, listing, response_quote_nodes,
  )
}

///|
fn file_capture_metadata_capacity_for_paths(
  paths : Int64,
  limits : NativeRelationFileLimits,
  prepared_provider : NativeRelationFilePreparedProvider?,
  listing : Bool,
  response_quote_nodes : Int?,
  ordinary? : Bool = false,
) -> Int64? {
  let mapped = match prepared_provider {
    Some(_) => 0L
    None if ordinary => 0L
    None => {
      guard @rows.relation_document_mapping_construction_inventory(limits.page)
        is Some(mapping) &&
        @execution.preparation_representation_cost(mapping) is Some(bytes) else {
        return None
      }
      bytes
    }
  }
  guard @execution.checked_preparation_add_product(
      4L +
      27L +
      26L +
      7L +
      10L +
      3L +
      3L +
      2L +
      1L +
      4L +
      2L +
      2L +
      1L +
      6L +
      13L,
      paths,
      1L,
    )
    is Some(references) &&
    @execution.checked_preparation_add_product(
      0L,
      limits.diagnostic_ceiling.to_int64(),
      8L,
    )
    is Some(diagnostics) &&
    @execution.preparation_representation_cost({
      record_headers: 1L +
      1L +
      26L +
      4L +
      9L +
      3L +
      1L +
      1L +
      1L +
      1L +
      2L +
      2L +
      9L +
      2L +
      1L +
      1L +
      1L +
      1L +
      6L +
      11L +
      10L,
      // Target IO's replacement ACK, predecessor and ordered key metadata
      // slots exist for read and write children alike.
      reference_slots: references + 14L + 3L,
      scalar_words: 1L +
      8L +
      26L +
      1L +
      8L +
      3L +
      1L +
      1L +
      2L +
      10L +
      5L +
      2L +
      2L +
      6L +
      11L +
      10L,
      // Two Root and two Reader diagnostics, each decoded with an additional
      // builder/copy allowance. Each byte produces at most one UTF16 unit.
      owned_utf16_units: diagnostics,
      owned_wire_bytes: 0L,
    })
    is Some(controls) else {
    return None
  }
  let prepared_control = if prepared_provider is Some(_) {
    // The retained prepared-contract Option uses the existing holder slot.
    // Its initializer's one temporary mapping closure is additional here.
    @execution.preparation_representation_cost({
      record_headers: 1L,
      reference_slots: 1L,
      scalar_words: 0L,
      owned_utf16_units: 0L,
      owned_wire_bytes: 0L,
    }).unwrap()
  } else {
    0L
  }
  let listing_control = if listing {
    // Original issuer Some (H1/R1/W1), projection callback closing over the
    // SAME owner/provider (H1/R2), two typed error projections (H2/R2), and
    // the elapsed-call Option/frontier (H1/R3/W3). The Source owns its provider
    // record, original issuer and issuance construction separately.
    @execution.preparation_representation_cost({
      record_headers: 5L,
      reference_slots: 8L,
      scalar_words: 4L,
      owned_utf16_units: 0L,
      owned_wire_bytes: 0L,
    }).unwrap()
  } else {
    0L
  }
  let response_quote = if prepared_provider
    .map(provider => provider.response_measured)
    .unwrap_or(false) {
    // The original admitted Contract has at most n nodes. These are the same
    // five bounded quote walks documented by the caller preflight inventory,
    // now inside the retained reader before its charged-response grow. Their
    // cursor/array/result backing must precede that Resource callback too.
    // The completed Query's returned-only recipe uses the same four Value
    // phase walks but omits the full projection's extra nested-contract walk
    // and constructor controls. Source's borrowed String extent is scalar
    // arithmetic/composition, not another schema walk or retained graph.
    let n = response_quote_nodes.unwrap_or(limits.page.max_nodes).to_int64()
    @execution.preparation_representation_cost({
      record_headers: 600L + 11L * n,
      reference_slots: 200L + 26L * n,
      scalar_words: 1400L + 11L * n,
      owned_utf16_units: 0L,
      owned_wire_bytes: 0L,
    }).unwrap()
  } else {
    0L
  }
  let controls = @execution.checked_preparation_add_product(
    controls, response_quote, 1L,
  ).unwrap()
  @execution.checked_preparation_add_product(mapped, controls, 1L).bind(total => {
    @execution.checked_preparation_add_product(total, prepared_control, 1L).bind(total => {
        @execution.checked_preparation_add_product(total, listing_control, 1L)
      },
    )
  })
}

///|
// Every signed sizeof fact and every product/sum is checked independently.
// This helper is a quote only: a synthetic layout cannot issue a physical
// original, admit a Reader or reserve any capacity.
fn file_capture_transport_capacity(
  selection : NativeRelationFileSelection,
  limits : NativeRelationFileLimits,
  layout : @files.NativeFilesystemReadLayout,
  measured_transport_bytes? : Int? = None,
) -> Int64? {
  file_capture_transport_capacity_for_extent(
    selection.directory.length(),
    selection.name.length(),
    limits,
    measured_transport_bytes.unwrap_or(limits.page.max_bytes),
    layout,
  )
}

///|
fn file_capture_transport_capacity_for_extent(
  directory_units : Int,
  name_units : Int,
  limits : NativeRelationFileLimits,
  body_bytes : Int,
  layout : @files.NativeFilesystemReadLayout,
) -> Int64? {
  if body_bytes < 0 || body_bytes > limits.page.max_bytes {
    return None
  }
  guard layout.root_payload_bytes > 0L &&
    layout.reader_payload_bytes > 0L &&
    layout.observation_payload_bytes > 0L &&
    layout.acquisition_payload_bytes > 0L &&
    layout.external_object_overhead_bytes > 0L else {
    return None
  }
  guard @execution.checked_preparation_add_product(
      layout.root_payload_bytes,
      layout.reader_payload_bytes,
      1L,
    )
    is Some(total) &&
    @execution.checked_preparation_add_product(
      total,
      layout.observation_payload_bytes,
      1L,
    )
    is Some(total) &&
    // Count both Root and Reader acquisition carriers, even though serialized.
    @execution.checked_preparation_add_product(
      total,
      layout.acquisition_payload_bytes,
      2L,
    )
    is Some(total) &&
    @execution.checked_preparation_add_product(
      total,
      layout.external_object_overhead_bytes,
      5L,
    )
    is Some(total) &&
    // Four UTF8 bytes per UTF16 unit. Root opening overlaps encoded input,
    // terminated C path and retained custody path. Name has encoded+C copies.
    @execution.checked_preparation_add_product(
      total,
      directory_units.to_int64(),
      12L,
    )
    is Some(total) &&
    @execution.checked_preparation_add_product(total, name_units.to_int64(), 8L)
    is Some(total) &&
    @execution.checked_preparation_add_product(total, 4L, 1L) is Some(total) &&
    // Four retained C error/close_error buffers, one replacement overlap and
    // one returned diagnostic Bytes. UTF16 decoded storage is in metadata.
    @execution.checked_preparation_add_product(
      total,
      limits.diagnostic_ceiling.to_int64(),
      6L,
    )
    is Some(total) &&
    @execution.checked_preparation_add_product(total, 6L, 1L) is Some(total) &&
    // Mutable receive storage coexists with the immutable original Bytes;
    // the Reader's C chunk coexists with the returned MoonBit chunk Bytes.
    @execution.checked_preparation_add_product(total, body_bytes.to_int64(), 2L)
    is Some(total) &&
    @execution.checked_preparation_add_product(
      total,
      limits.chunk_bytes.to_int64(),
      2L,
    )
    is Some(total) else {
    return None
  }
  Some(total)
}

///|
// Common owns parser/mapping/typed-projection geometry. Reserve the complete
// transport/document overlap before Root construction or receiving bytes.
// After whole-input construction, the original retirement fence can return
// this temporary provider envelope: transferred Values have their separately
// charged receiver holding and Native holder metadata has its own reservation.
// Query/keyed/listing lifetimes retain their existing envelopes. Logical quotes
// never replace independently enforced physical Native domain backing.
fn file_capture_provider_capacity(
  selection : NativeRelationFileSelection,
  limits : NativeRelationFileLimits,
  contract : @contract.Contract,
  prepared_contract? : @rows.RelationDocumentPreparedContract? = None,
  response_bytes? : Int? = None,
  writable_fields? : Int = 0,
  ordered_projection? : Bool = false,
  measured_transport_bytes? : Int? = None,
  measured_projection? : @rows.RowPageLimits? = None,
) -> @execution.ExecutionCapacity? {
  file_capture_provider_construction(
    selection,
    limits,
    contract,
    prepared_contract~,
    response_bytes~,
    writable_fields~,
    ordered_projection~,
    measured_transport_bytes~,
    measured_projection~,
  ).map(value => value.0)
}

///|
fn file_capture_provider_construction(
  selection : NativeRelationFileSelection,
  limits : NativeRelationFileLimits,
  contract : @contract.Contract,
  prepared_contract? : @rows.RelationDocumentPreparedContract? = None,
  response_bytes? : Int? = None,
  writable_fields? : Int = 0,
  ordered_projection? : Bool = false,
  measured_transport_bytes? : Int? = None,
  measured_projection? : @rows.RowPageLimits? = None,
) -> (@execution.ExecutionCapacity, @execution.PreparationRepresentationUnits)? {
  let page = match
    file_capture_response_backing_page(limits.page, response_bytes) {
    Some(value) => value
    None => return None
  }
  let projection_page = match measured_projection {
    Some(selected) => selected
    None =>
      match
        file_capture_projection_backing_page(
          contract,
          limits.page,
          response_bytes,
        ) {
        Some(selected) => selected
        None => return None
      }
  }
  let projection : @rows.RelationDocumentProjectionConstruction = {
    original: contract,
    items_path_depth: selection.items_path.length(),
    key_path_depth: selection.key_path.map(path => path.length()),
    writable_fields,
  }
  let document = match prepared_contract {
    None =>
      @rows.relation_document_construction_inventory(limits.page, [projection])
    Some(_) => {
      guard @rows.relation_document_raw_construction_inventory(page)
        is Some(raw) &&
        @rows.relation_document_projection_construction_inventory(
          projection, projection_page,
        )
        is Some(projected) else {
        return None
      }
      if ordered_projection {
        // The borrowed key stays with its prepared provider. Only the
        // temporary ordered document wrapper overlaps the projected rows.
        @execution.compose_preparation_representation([
          raw,
          projected,
          {
            record_headers: 1L,
            reference_slots: 2L,
            scalar_words: 0L,
            owned_utf16_units: 0L,
            owned_wire_bytes: 0L,
          },
        ])
      } else {
        @execution.compose_preparation_representation([raw, projected])
      }
    }
  }
  guard document is Some(document) &&
    @execution.preparation_representation_cost(document) is Some(document_bytes) &&
    @files.native_filesystem_read_layout() is Some(layout) &&
    file_capture_transport_capacity(
      selection,
      limits,
      layout,
      measured_transport_bytes~,
    )
    is Some(transport) &&
    @execution.checked_preparation_add_product(document_bytes, transport, 1L)
    is Some(total) else {
    return None
  }
  @execution.execution_capacity(total, total).map(capacity => {
    (capacity, document)
  })
}

///|
/// Select this actual file implementation's existing parser/transport quote
/// BEFORE the managed Source Plan is constructed. Reuse this SAME value in
/// that Plan and its Native reader; it is neither a Ledger nor read authority.
pub fn native_relation_file_provider_capacity(
  declaration : @rows.RowDeclaration,
  selection : NativeRelationFileSelection,
  limits : NativeRelationFileLimits,
) -> Result[@execution.ExecutionCapacity, NativeRelationFileIssue] {
  if !file_capture_selected_input_valid(selection, limits) {
    return Err(InvalidInput)
  }
  let contract = match
    @rows.relation_document_projection_contract(
      declaration,
      selection.resource,
      selection.primary_identity,
      limits.page,
    ) {
    Ok(value) => value
    Err(issue) => return Err(Mapping(issue))
  }
  match file_capture_provider_capacity(selection, limits, contract) {
    Some(value) => Ok(value)
    None => Err(Capacity)
  }
}

///|
/// Pure complete overlap for this exact relation-file acquisition. This quote
/// includes the original Row attempt, parser/transport, scratch and retained
/// metadata; it issues neither a Ledger nor permission to start. A coordinator
/// adds the simultaneous Compute inventory before claiming the original Run.
pub fn native_relation_file_capture_limits(
  declaration : @rows.RowDeclaration,
  requirement : @planning.QueryRequirement,
  acquisition : @rows.RowAcquisition,
  selection : NativeRelationFileSelection,
  limits : NativeRelationFileLimits,
) -> Result[@resources.LedgerLimits, NativeRelationFileIssue] {
  if !native_relation_file_input_valid(selection, limits) ||
    @rows.row_acquisition_is_listing(acquisition) {
    return Err(InvalidInput)
  }
  match
    @rows.check_row_acquisition_original(acquisition, declaration, requirement) {
    Err(issue) => return Err(Row(issue))
    Ok(_) => ()
  }
  // Borrow only the declared resource. row_source_target also copies all
  // selected fields, which this quote does not consume and which have not yet
  // passed the mapping construction bounds below. Preserve its exact missing
  // view refusal without allocating that unused array before validation.
  let source_ref = @planning.query_requirement_source(requirement).0
  let resource = match @rows.row_declaration_view(declaration, source_ref) {
    Some(view) => view.resource
    None => return Err(Row(@rows.Source(UndeclaredSource)))
  }
  if resource != selection.resource {
    return Err(ForeignOriginal)
  }
  let contract = match
    @rows.relation_document_projection_contract(
      declaration,
      resource,
      selection.primary_identity,
      limits.page,
    ) {
    Err(issue) => return Err(Mapping(issue))
    Ok(value) => value
  }
  guard file_capture_metadata_capacity(selection, limits) is Some(metadata) &&
    file_capture_provider_capacity(selection, limits, contract)
    is Some(provider) &&
    @rows.row_acquisition_provider_capacity(acquisition, Some(provider))
    is Some(combined) &&
    @execution.checked_preparation_add_product(
      metadata,
      @execution.execution_capacity_retained_bytes(combined),
      1L,
    )
    is Some(retained) &&
    @execution.checked_preparation_add_product(
      metadata,
      @execution.execution_capacity_execution_bytes(combined),
      1L,
    )
    is Some(executing) &&
    @execution.checked_preparation_add_product(
      executing,
      limits.page.max_bytes.to_int64(),
      1L,
    )
    is Some(executing) else {
    return Err(Capacity)
  }
  Ok({
    planning_work: 0,
    attempts: 1,
    holdings: 1,
    transfer_bytes: limits.page.max_bytes.to_int64(),
    retained_bytes: retained,
    execution_bytes: executing,
  })
}

///|
/// Quote the same physical file owner for a complete checked Source input.
/// Original input bounds/contract provenance remain with that acquisition.
pub fn native_relation_file_input_capture_limits(
  declaration : @rows.RowDeclaration,
  acquisition : @rows.RowInputAcquisition,
  selection : NativeRelationFileSelection,
  limits : NativeRelationFileLimits,
) -> Result[@resources.LedgerLimits, NativeRelationFileIssue] {
  if !native_relation_file_input_valid(selection, limits) ||
    @rows.row_input_acquisition_is_listing(acquisition) {
    return Err(InvalidInput)
  }
  match
    @rows.check_row_input_acquisition_declaration(acquisition, declaration) {
    Err(issue) => return Err(Row(issue))
    Ok(_) => ()
  }
  let source_ref = @rows.row_input_acquisition_facts(acquisition).source_ref
  let resource = match @rows.row_declaration_view(declaration, source_ref) {
    Some(view) => view.resource
    None => return Err(Row(@rows.Source(UndeclaredSource)))
  }
  if resource != selection.resource {
    return Err(ForeignOriginal)
  }
  let contract = match
    @rows.relation_document_projection_contract(
      declaration,
      resource,
      selection.primary_identity,
      limits.page,
    ) {
    Ok(value) => value
    Err(issue) => return Err(Mapping(issue))
  }
  guard file_capture_metadata_capacity(selection, limits) is Some(metadata) &&
    file_capture_provider_capacity(selection, limits, contract)
    is Some(provider) &&
    @rows.row_input_acquisition_capacity(acquisition, Some(provider))
    is Some(combined) &&
    @execution.checked_preparation_add_product(
      metadata,
      @execution.execution_capacity_retained_bytes(combined),
      1L,
    )
    is Some(retained) &&
    @execution.checked_preparation_add_product(
      metadata,
      @execution.execution_capacity_execution_bytes(combined),
      1L,
    )
    is Some(executing) &&
    @execution.checked_preparation_add_product(
      executing,
      limits.page.max_bytes.to_int64(),
      1L,
    )
    is Some(executing) else {
    return Err(Capacity)
  }
  Ok({
    planning_work: 0,
    attempts: 1,
    holdings: 1,
    transfer_bytes: limits.page.max_bytes.to_int64(),
    retained_bytes: retained,
    execution_bytes: executing,
  })
}

///|
// An actual charged input byte count bounds parser/typed text backing in the
// SAME units. Keep every node/depth/row policy and all transport ceilings. The
// parser below still receives the original limits; no refusal is relaxed.
fn file_capture_response_backing_page(
  page : @rows.RowPageLimits,
  response_bytes : Int?,
) -> @rows.RowPageLimits? {
  match response_bytes {
    None => Some(page)
    Some(bytes) =>
      if bytes < 0 || bytes > page.max_bytes {
        None
      } else {
        // Empty malformed input still needs its original bounded refusal frame.
        // Parser frames, nodes and index arrays grow from observed JSON
        // tokens; they are not preallocated at the configured ceilings. A
        // node/container needs at least one received byte, including refusal
        // prefixes. Keep the original parser/decoder guards at admission.
        Some({
          ..page,
          max_bytes: Int::max(1, bytes),
          max_nodes: Int::min(page.max_nodes, Int::max(1, bytes)),
          max_depth: Int::min(page.max_depth, Int::max(1, bytes)),
        })
      }
  }
}

///|
// Only the original closed Text-row profile has a direct cumulative input
// text bound. Other Contracts retain their full original projection envelope.
// Do not infer Decimal rendering, reference envelopes or nested output sizes
// from received byte length. NFC uses its existing generated output bound;
// six bytes per UTF16 unit covers JSON escaping, with raw structural overhead.
fn file_capture_projection_backing_page(
  contract : @contract.Contract,
  page : @rows.RowPageLimits,
  response_bytes : Int?,
) -> @rows.RowPageLimits? {
  guard response_bytes is Some(bytes) else { return Some(page) }
  if bytes < 0 || bytes > page.max_bytes {
    return None
  }
  guard contract.shape is @contract.Object(fields) else { return Some(page) }
  if file_capture_text_contract_nodes(contract) is None {
    return Some(page)
  }
  guard @canonical.nfc_lf_retained_output_units(bytes.to_int64())
    is Some(normalized) &&
    @execution.checked_preparation_add_product(bytes.to_int64(), normalized, 6L)
    is Some(bound) else {
    return None
  }
  Some({
    ..page,
    max_bytes: Int64::min(page.max_bytes.to_int64(), Int64::max(1L, bound)).to_int(),
    // Closed Text rows add no nested value nodes. Retain the whole declared
    // field frontier even for a tiny malformed input; valid and failed raw
    // node traversal remains bounded by the received-byte count. Source
    // projection still receives its original guards, not this quote geometry.
    max_nodes: Int::min(
      page.max_nodes,
      Int::max(@contract.field_count(fields), Int::max(1, bytes)),
    ),
  })
}

///|
// One original Native holder/reservation for both constructor entry and its
// charged response continuation. Never recompute a different owner or release
// earlier outputs: grow uses this absolute simultaneous extent monotonically.
fn file_capture_construction_capacity(
  selection : NativeRelationFileSelection?,
  limits : NativeRelationFileLimits,
  original : NativeRelationFileAcquisition,
  prepared_provider : NativeRelationFilePreparedProvider?,
  content : NativeRelationFileContentInput?,
  response_bytes : Int?,
  storage? : NativeFileStorageCapacity? = None,
  raw_storage? : NativeFileStorageCapacity? = None,
  workspace? : NativeFileContentWorkspace = NoContentWorkspace,
) -> (Int64, Int64)? {
  if original is ManagedFileKeyedAcquisition(_, _, KeyedListed(listing), _) {
    guard content is Some(input) else { return None }
    return listed_file_capture_construction_capacity(
      listing, limits, input, storage, raw_storage, workspace,
    )
  }
  guard selection is Some(selection) else { return None }
  let listing = match original {
    ManagedFileListingAcquisition(_, _, _, _)
    | ManagedFileQueryListingAcquisition(_, _, _) => true
    _ => false
  }
  let response_bound = if prepared_provider
    .map(provider => provider.response_measured)
    .unwrap_or(false) {
    Some(Int::max(1, response_bytes.unwrap_or(1)))
  } else {
    None
  }
  let metadata_bytes = match
    file_capture_metadata_capacity(
      selection,
      limits,
      prepared_provider~,
      listing~,
    ) {
    Some(value) => value
    None => return None
  }
  // Keyed RowRun funds its checked response; this same owner separately
  // retains the actual raw physical file/decoder provider until final close.
  let (metadata_retained, metadata_execution) = match original {
    ManagedFileKeyedAcquisition(_, _, KeyedDocument(provider), _) => {
      let capacity = if provider.response_measured {
        match
          file_capture_provider_capacity(
            provider.selection,
            provider.limits,
            @rows.relation_document_prepared_contract(
              provider.prepared_contract,
            ),
            prepared_contract=Some(provider.prepared_contract),
            response_bytes=response_bound,
          ) {
          Some(value) => value
          None => return None
        }
      } else {
        provider.capacity
      }
      guard @execution.checked_preparation_add_product(
          metadata_bytes,
          @execution.execution_capacity_retained_bytes(capacity),
          1L,
        )
        is Some(retained) &&
        @execution.checked_preparation_add_product(
          metadata_bytes,
          @execution.execution_capacity_execution_bytes(capacity),
          1L,
        )
        is Some(execution) else {
        return None
      }
      (retained, execution)
    }
    _ => (metadata_bytes, metadata_bytes)
  }
  let (metadata_retained, metadata_execution) = match content {
    None => (metadata_retained, metadata_execution)
    Some(input) => {
      // The keyed provider quote above already funds the target projection.
      // Reuse it only for the very provider that will perform the Content read.
      guard original
        is ManagedFileKeyedAcquisition(_, _, KeyedDocument(provider), _) &&
        prepared_provider is Some(selected) &&
        physical_equal(provider, selected) &&
        native_relation_file_content_capacity(
          input,
          limits,
          provider=Some(provider),
          response_bytes=response_bound,
          storage~,
          raw_storage~,
          workspace~,
        )
        is Some((retained, execution)) &&
        @execution.checked_preparation_add_product(
          metadata_retained, retained, 1L,
        )
        is Some(retained) &&
        @execution.checked_preparation_add_product(
          metadata_execution, execution, 1L,
        )
        is Some(execution) else {
        return None
      }
      (retained, execution)
    }
  }
  Some((metadata_retained, metadata_execution))
}

///|
// Ordinary response storage uses the measured filesystem layout and the
// listed original's exact extent. No Relation parser or projection is live.
fn listed_file_capture_construction_capacity(
  listing : NativeDirectoryListingSource,
  limits : NativeRelationFileLimits,
  input : NativeRelationFileContentInput,
  storage : NativeFileStorageCapacity?,
  raw_storage : NativeFileStorageCapacity?,
  workspace : NativeFileContentWorkspace,
) -> (Int64, Int64)? {
  guard keyed_file_request_keys(input.original_request)
    is Some((_, reference, version)) &&
    listing.original_listed_file(reference, version) is Some(file) &&
    file.size >= 0L &&
    file.size <= limits.page.max_bytes.to_int64() &&
    file.size <= input.max_content_bytes.to_int64() &&
    @files.native_filesystem_read_layout() is Some(layout) &&
    @files.native_directory_observation_payload_bytes() is Some(directory_stat) &&
    file_capture_transport_capacity_for_extent(
      listing.path.length(),
      file.name.length(),
      limits,
      file.size.to_int(),
      layout,
    )
    is Some(transport) &&
    file_capture_metadata_capacity_for_paths(
      0L,
      limits,
      None,
      false,
      None,
      ordinary=true,
    )
    is Some(metadata) &&
    @execution.preparation_representation_cost({
      // The keyed selector, retained loan + Some slots, ordinary observation
      // and directory wrappers, metadata result and exact-receive evidence.
      record_headers: 14L,
      reference_slots: 23L,
      scalar_words: 10L,
      owned_utf16_units: 0L,
      owned_wire_bytes: directory_stat + layout.external_object_overhead_bytes,
    })
    is Some(listed_controls) &&
    native_relation_file_content_capacity(
      input,
      limits,
      storage~,
      raw_storage~,
      workspace~,
    )
    is Some((content_retained, content_execution)) else {
    return None
  }
  guard @execution.checked_preparation_add_product(metadata, transport, 1L)
    is Some(transport) &&
    @execution.checked_preparation_add_product(transport, listed_controls, 1L)
    is Some(original) &&
    @execution.checked_preparation_add_product(original, content_retained, 1L)
    is Some(retained) &&
    @execution.checked_preparation_add_product(original, content_execution, 1L)
    is Some(execution) else {
    return None
  }
  Some((retained, execution))
}

///|
// All keyed Content phases resize the Source's original metadata token.
// A return requires the prior projection to have unwound or the original
// Store child I/O to have retired. Every resize crosses the same owner's
// Resource/current fence before the next constructor.
fn NativeRelationFileCapture::resize_keyed_content_capacity(
  self : Self,
  input : NativeRelationFileContentInput,
  response_bytes : Int,
  storage? : NativeFileStorageCapacity? = None,
  raw_storage? : NativeFileStorageCapacity? = None,
  workspace? : NativeFileContentWorkspace = NoContentWorkspace,
  return_workspace? : Bool = false,
) -> Result[Unit, NativeRelationFileIssue] {
  guard self.ledger is Some(ledger) &&
    self.metadata is Some(metadata) &&
    self.acquisition is Some(acquisition) else {
    return Err(Unavailable)
  }
  guard file_capture_construction_capacity(
      self.selection,
      self.limits,
      acquisition,
      self.response_provider,
      Some(input),
      Some(response_bytes),
      storage~,
      raw_storage~,
      workspace~,
    )
    is Some((retained, execution)) else {
    return Err(Capacity)
  }
  let changed = if return_workspace {
    @resources.shrink_capacity_reservation(
      ledger, metadata, retained, execution,
    )
  } else {
    @resources.grow_capacity_reservation(ledger, metadata, retained, execution)
  }
  match changed {
    Err(issue) => return Err(Resource(issue))
    Ok(_) => ()
  }
  if !self.retained_keyed_original() {
    return Err(Unavailable)
  }
  Ok(())
}

///|
// Steady original keyed capture after transport/document/page completion. The
// RowRun's checked rows retain THEIR own reservation. This holder keeps every
// optional slot conservatively, failure/current/close frontiers and original
// Content; it drops no live output or consumed work/attempt history.
fn file_capture_keyed_retained_capacity(
  content : NativeRelationFileContent,
) -> (Int64, Int64)? {
  guard native_relation_file_content_retained_capacity(content)
    is Some((retained, execution)) &&
    @execution.preparation_representation_cost({
      // Same holder H1/R27/W8 and acquisition H1/R4/W1, all26 Some wrappers;
      // first failure H9/R10/W8; original verify/cleanup closures H3/R3;
      // current/return/close frontier H11/R13/W11; keyed H10/R14/W10.
      // No selection copy, transport payload, parser/index, quote walk or
      // writer remains. Installation provider/contract originals are borrowed.
      record_headers: 1L + 1L + 26L + 9L + 3L + 11L + 10L,
      reference_slots: 27L + 4L + 26L + 10L + 3L + 13L + 14L,
      scalar_words: 8L + 1L + 26L + 8L + 11L + 10L,
      owned_utf16_units: 0L,
      owned_wire_bytes: 0L,
    })
    is Some(controls) &&
    @execution.checked_preparation_add_product(retained, controls, 1L)
    is Some(retained) &&
    @execution.checked_preparation_add_product(execution, controls, 1L)
    is Some(execution) else {
    return None
  }
  Some((retained, execution))
}

///|
// The same closed Text-only Contract profile used by measured projection.
// Each field is one typed Contract node; no array/nested Contract or value
// enumeration is traversed by the quote. Broader contracts keep old bounds.
fn file_capture_text_contract_nodes(contract : @contract.Contract) -> Int? {
  guard contract.shape is @contract.Object(fields) else { return None }
  let count = @contract.field_count(fields)
  if count == 2147483647 {
    return None
  }
  for index in 0..<count {
    if !(@contract.field_at(fields, index).unwrap().contract.shape
      is @contract.Text(_)) {
      return None
    }
  }
  Some(count + 1)
}
