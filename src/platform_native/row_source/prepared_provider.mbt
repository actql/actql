///|
// Original immutable preflight DATA retained by the installing caller. This
// owns no Ledger, read permission or physical resource. Reusing it avoids
// parsing the same declared schema and quoting the same provider at read time.
struct NativeRelationFilePreparedProvider {
  declaration : @rows.RowDeclaration
  selection : NativeRelationFileSelection
  limits : NativeRelationFileLimits
  prepared_contract : @rows.RelationDocumentPreparedContract
  ordered_key : @rows.RelationDocumentPreparedKey?
  capacity : @execution.ExecutionCapacity
  response_measured : Bool
  quote_contract_nodes : Int32
  flat_read_measured : Bool
}

///|
pub fn prepare_native_relation_file_provider(
  declaration : @rows.RowDeclaration,
  selection : NativeRelationFileSelection,
  limits : NativeRelationFileLimits,
  response_measured~ : Bool = false,
  ordered_fields~ : Array[String]? = None,
  measure_flat_read~ : Bool = false,
) -> Result[NativeRelationFilePreparedProvider, NativeRelationFileIssue] {
  if !file_capture_selected_input_valid(selection, limits) {
    return Err(InvalidInput)
  }
  let ordered_key = match ordered_fields {
    None => None
    Some(fields) => {
      guard fields.get(0) == Some(selection.primary_identity) else {
        return Err(InvalidInput)
      }
      match
        @rows.prepare_relation_document_key_contract(
          declaration,
          selection.resource,
          fields,
          limits.page,
        ) {
        Ok(key) => Some(key)
        Err(issue) => return Err(Mapping(issue))
      }
    }
  }
  let prepared = match ordered_key {
    Some(key) => Ok(@rows.relation_document_key_prepared_contract(key))
    None =>
      @rows.prepare_relation_document_contract(
        declaration,
        selection.resource,
        selection.primary_identity,
        limits.page,
      )
  }
  let prepared_contract = match prepared {
    Ok(value) => value
    Err(issue) => return Err(Mapping(issue))
  }
  prepare_native_relation_file_provider_original(
    declaration, selection, limits, prepared_contract, response_measured, ordered_key,
    measure_flat_read,
  )
}

///|
fn prepare_native_relation_file_provider_original(
  declaration : @rows.RowDeclaration,
  selection : NativeRelationFileSelection,
  limits : NativeRelationFileLimits,
  prepared_contract : @rows.RelationDocumentPreparedContract,
  response_measured : Bool,
  ordered_key : @rows.RelationDocumentPreparedKey?,
  measure_flat_read : Bool,
  query_projection~ : @rows.RowPageLimits? = None,
  quote_contract_nodes~ : Int32? = None,
) -> Result[NativeRelationFilePreparedProvider, NativeRelationFileIssue] {
  let contract = @rows.relation_document_prepared_contract(prepared_contract)
  let response_bytes = if response_measured { Some(1) } else { None }
  let flat_read_measured = measure_flat_read &&
    response_measured &&
    ordered_key is None &&
    file_capture_flat_read_projection(contract)
  guard file_capture_provider_capacity(
      selection,
      limits,
      contract,
      prepared_contract=Some(prepared_contract),
      response_bytes~,
      ordered_projection=ordered_key is Some(_),
      measured_projection=query_projection,
      measured_flat_read=flat_read_measured,
    )
    is Some(capacity) else {
    return Err(Capacity)
  }
  let selection = {
    ..selection,
    items_path: selection.items_path.copy(),
    key_path: selection.key_path.map(path => path.copy()),
  }
  Ok({
    declaration,
    selection,
    limits,
    prepared_contract,
    ordered_key,
    capacity,
    response_measured,
    quote_contract_nodes: quote_contract_nodes.unwrap_or(limits.page.max_nodes),
    flat_read_measured,
  })
}

///|
/// Requote the original File projection for the selected managed Query.
/// Only the read envelope changes. The declaration, locator, key contract and
/// measured response path are held by the same provider.
pub fn NativeRelationFilePreparedProvider::query_read(
  self : Self,
  max_rows : Int32,
) -> (Self, NativeRelationFileLimits)? {
  let original = self.limits
  guard @rows.prepare_relation_document_query_projection(
      self.prepared_contract,
      self.ordered_key,
      max_rows,
      original.max_work,
    )
    is Some((page, contract, ordered_key)) else {
    return None
  }
  let limits = { ..original, page, }
  guard file_capture_selected_input_valid(
    self.selection,
    limits,
    prepared_query=true,
  ) else {
    return None
  }
  prepare_native_relation_file_provider_original(
    self.declaration,
    self.selection,
    limits,
    contract,
    self.response_measured,
    ordered_key,
    self.flat_read_measured,
    query_projection=Some(file_query_projection_minimum(contract, page)),
    quote_contract_nodes=Some(self.quote_contract_nodes),
  )
  .to_option()
  .map(provider => (provider, limits))
}

///|
// Before document admission there are no projected rows. The admitted
// declaration still determines the minimum field workspace.
fn file_query_projection_minimum(
  contract : @rows.RelationDocumentPreparedContract,
  page : @rows.RowPageLimits,
) -> @rows.RowPageLimits {
  let fields = match @rows.relation_document_prepared_contract(contract).shape {
    @contract.Object(fields) => @contract.field_count(fields)
    _ => 0
  }
  { ..page, max_bytes: 1, max_nodes: Int32::max(1, fields), max_rows: 0, }
}

///|
fn NativeRelationFilePreparedProvider::measured_response_capacity(
  self : Self,
  bytes : Int32,
  projection~ : @rows.RowPageLimits? = None,
  decoded_text~ : @rows.RelationDocumentProjectionText? = None,
  admitted_nodes~ : Int32? = None,
) -> @execution.ExecutionCapacity? {
  file_capture_provider_capacity(
    self.selection,
    self.limits,
    @rows.relation_document_prepared_contract(self.prepared_contract),
    prepared_contract=Some(self.prepared_contract),
    response_bytes=Some(bytes),
    ordered_projection=self.ordered_key is Some(_),
    measured_projection=projection,
    decoded_text~,
    admitted_nodes~,
    measured_flat_read=self.flat_read_measured,
  )
}

///|
fn NativeRelationFilePreparedProvider::query_projection_page(
  self : Self,
  received : Int32,
  rows : Int32,
  nodes : Int32,
) -> @rows.RowPageLimits? {
  let minimum = file_query_projection_minimum(
    self.prepared_contract,
    self.limits.page,
  )
  self
  .read_projection_backing_page(Some(received))
  .map(page => {
    ..page,
    max_nodes: Int32::min(page.max_nodes, Int32::max(minimum.max_nodes, nodes)),
    max_rows: rows,
  })
}

///|
/// The SAME immutable allowance goes into the original managed Plan. This
/// projection grants neither backing nor a read and invokes no current callback.
pub fn NativeRelationFilePreparedProvider::capacity(
  self : Self,
) -> @execution.ExecutionCapacity {
  self.capacity
}

///|
/// The retained declaration selected an ordered key. This is configuration
/// data, not permission to inspect a row or dispatch a mutation.
pub fn NativeRelationFilePreparedProvider::has_ordered_key(self : Self) -> Bool {
  self.ordered_key is Some(_)
}

///|
fn file_projected_read_capacity(
  provider : NativeRelationFilePreparedProvider,
  received : Int32,
) -> @execution.ExecutionCapacity? {
  let limits = provider.limits
  guard local_file_read_transport_capacity(
      provider.selection,
      { ..limits, page: { ..limits.page, max_bytes: received, }, },
      measured_transport_bytes=Some(received),
    )
    is Some(transport) &&
    @execution.checked_preparation_add_product(
      transport,
      received.to_int64(),
      2L,
    )
    is Some(total) else {
    return None
  }
  // The original receives bytes into its one buffer, and the parser retains
  // one decoded input String. The RowRun funds live syntax and typed rows.
  @execution.execution_capacity(total, total)
}

///|
/// Select the existing projected reader's initial transport on the checked
/// provider. Its locator, column contract and reader remain the originals.
pub fn NativeRelationFilePreparedProvider::projected_read(self : Self) -> Self? {
  guard self.ordered_key is None &&
    file_projected_read_capacity(self, 0) is Some(capacity) else {
    return None
  }
  Some({ ..self, capacity, })
}

///|
fn NativeRelationFilePreparedProvider::read_projection_backing_page(
  self : Self,
  response_bytes : Int32?,
) -> @rows.RowPageLimits? {
  let contract = @rows.relation_document_prepared_contract(
    self.prepared_contract,
  )
  file_capture_projection_backing_page(
    contract,
    self.limits.page,
    response_bytes,
    measured_flat_read=self.flat_read_measured,
  )
}

///|
fn file_capture_provider_matches(
  original : NativeRelationFilePreparedProvider,
  selected : NativeRelationFileSelection,
  limits : NativeRelationFileLimits,
) -> Bool {
  // Limits are immutable public DATA, not a nominal issuer. Compare the
  // retained quantities; the Plan still requires its SAME capacity original.
  original.limits.page.max_bytes == limits.page.max_bytes &&
  original.limits.page.max_nodes == limits.page.max_nodes &&
  original.limits.page.max_depth == limits.page.max_depth &&
  original.limits.page.max_rows == limits.page.max_rows &&
  original.limits.max_work == limits.max_work &&
  original.limits.chunk_bytes == limits.chunk_bytes &&
  original.limits.diagnostic_ceiling == limits.diagnostic_ceiling &&
  original.selection.directory == selected.directory &&
  original.selection.name == selected.name &&
  original.selection.resource == selected.resource &&
  original.selection.primary_identity == selected.primary_identity &&
  original.selection.items_path == selected.items_path &&
  original.selection.key_path == selected.key_path
}

///|
// One original typed projection inventory for listing and keyed Content DATA.
// This borrows the admitted Contract; it does not rebuild or authorize it.
fn file_provider_projection_inventory(
  provider : NativeRelationFilePreparedProvider,
  response_bytes~ : Int32? = None,
) -> @execution.PreparationRepresentationUnits? {
  let selection = provider.selection
  guard file_capture_projection_backing_page(
      @rows.relation_document_prepared_contract(provider.prepared_contract),
      provider.limits.page,
      response_bytes,
    )
    is Some(page) else {
    return None
  }
  @rows.relation_document_projection_construction_inventory(
    {
      original: @rows.relation_document_prepared_contract(
        provider.prepared_contract,
      ),
      items_path_depth: selection.items_path.length(),
      key_path_depth: selection.key_path.map(path => path.length()),
      writable_fields: 0,
    },
    page,
  )
}

///|
// Preserve the SAME original projection's returned immutable Values, owned
// Decimal text and borrowed Source String backing. Its completed temporary
// constructors no longer coexist after the original reader's retirement fence.
// No output bound is inferred from physical bytes. Initial full R/E is unchanged.
// These are logical implementation units, not an allocator/RSS or stop proof.
fn file_provider_completed_query_capacity(
  provider : NativeRelationFilePreparedProvider,
  response_bytes : Int32,
  measured_projection~ : @rows.RowPageLimits? = None,
  decoded_text~ : @rows.RelationDocumentProjectionText? = None,
) -> @execution.ExecutionCapacity? {
  if response_bytes < 0 || response_bytes > provider.limits.page.max_bytes {
    return None
  }
  let contract = @rows.relation_document_prepared_contract(
    provider.prepared_contract,
  )
  let projected = match measured_projection {
    Some(_) => measured_projection
    None =>
      provider.read_projection_backing_page(
        if provider.response_measured {
          Some(response_bytes)
        } else {
          None
        },
      )
  }
  guard projected is Some(page) else { return None }
  @rows.relation_document_projection_retained_inventory(
    {
      original: contract,
      items_path_depth: provider.selection.items_path.length(),
      key_path_depth: provider.selection.key_path.map(path => path.length()),
      writable_fields: 0,
    },
    page,
    // Strict UTF8 JSON decoding cannot produce more UTF16 units than the
    // SAME received bytes. Decimal/value output keeps its original full
    // Contract geometry above; this bound funds borrowed input text only.
    response_bytes.to_int64(),
    decoded_text~,
  ).bind(units => {
    @execution.preparation_representation_cost(units).bind(bytes => {
      @execution.execution_capacity(bytes, bytes)
    })
  })
}
