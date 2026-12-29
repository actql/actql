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
  quote_contract_nodes : Int32
  flat_read_measured : Bool
}

///|
pub fn prepare_native_relation_file_provider(
  declaration : @rows.RowDeclaration,
  selection : NativeRelationFileSelection,
  limits : NativeRelationFileLimits,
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
    declaration, selection, limits, prepared_contract, ordered_key, measure_flat_read,
  )
}

///|
fn prepare_native_relation_file_provider_original(
  declaration : @rows.RowDeclaration,
  selection : NativeRelationFileSelection,
  limits : NativeRelationFileLimits,
  prepared_contract : @rows.RelationDocumentPreparedContract,
  ordered_key : @rows.RelationDocumentPreparedKey?,
  measure_flat_read : Bool,
  query_projection~ : @rows.RowPageLimits? = None,
  quote_contract_nodes~ : Int32? = None,
) -> Result[NativeRelationFilePreparedProvider, NativeRelationFileIssue] {
  let contract = @rows.relation_document_prepared_contract(prepared_contract)
  let flat_read_measured = measure_flat_read &&
    file_capture_bounded_projection_nodes(contract, flat_read=true) is Some(_)
  guard file_capture_provider_capacity(
      selection,
      limits,
      contract,
      prepared_contract=Some(prepared_contract),
      response_bytes=Some(1),
      ordered_projection=ordered_key is Some(_),
      measured_transport_bytes=query_projection.map(_ => 0),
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
  max_bytes~ : Int32 = self.limits.page.max_bytes,
) -> (Self, NativeRelationFileLimits)? {
  let original = self.limits
  guard @rows.prepare_relation_document_query_projection(
      self.prepared_contract,
      self.ordered_key,
      max_rows,
      original.max_work,
      max_bytes~,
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
/// Reserve the original file extent on the same cleanup-bound response.
pub fn NativeRelationFilePreparedProvider::fund_original_file_rows(
  self : Self,
  borrow : @rows.RowRunResponseBorrow,
  bytes : Int32,
) -> Result[Unit, NativeRelationFileIssue] {
  let selection = @rows.row_run_response_selection(borrow).map_err(issue => {
    Row(issue)
  })
  match selection {
    Err(issue) => Err(issue)
    Ok(selected) => {
      let measured_query = selected is @rows.QueryResponse(query) &&
        @rows.row_acquisition_measures_file_query(query)
      let projected = selected is @rows.InputResponse(input) &&
        @rows.row_input_projected_document_limits(input) is Some(_)
      if measured_query || projected {
        guard file_projected_read_capacity(self, bytes) is Some(capacity) else {
          return Err(Capacity)
        }
        // Both acquisitions start with the prepared provider's reservation.
        // Measuring a small document cannot shrink that live workspace.
        guard file_response_capacity_peak(self.capacity, capacity)
          is Some(capacity) else {
          return Err(Capacity)
        }
        @rows.grow_row_run_response_construction_capacity(borrow, capacity).map_err(issue => {
            Row(issue)
          },
        )
      } else {
        Ok(())
      }
    }
  }
}

///|
/// Decode the same declaration from the accounted original bytes. The Host
/// finishes and captures the run after the format's construction has returned.
pub fn NativeRelationFilePreparedProvider::accept_original_file_rows(
  self : Self,
  borrow : @rows.RowRunResponseBorrow,
  charge : @rows.RowPageCharge,
  body : Bytes,
) -> Result[Unit, NativeRelationFileIssue] {
  @rows.accept_charged_projected_relation_input(
    borrow,
    charge,
    self.limits.max_work,
    self.prepared_contract,
    body,
    self.selection.items_path,
    self.selection.key_path,
    self.limits.page,
    ordered_key=self.ordered_key,
  )
  .map_err(issue => Row(issue))
  .map(_ => ())
}
