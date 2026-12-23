// Same-runtime kintone original Catalog/RowRun forwarding. No wire or JS
// factory reconstructs an original declaration, acquisition or cleanup owner.

///|
#export_name("clientProgramKintoneFormLimits")
pub fn client_program_kintone_form_limits(
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  max_fields : Int32,
  max_name_units : Int32,
) -> @kintone_catalog.FormFieldLimits {
  { max_bytes, max_nodes, max_depth, max_fields, max_name_units, }
}

///|
#export_name("clientProgramKintonePageLimits")
pub fn client_program_kintone_page_limits(
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  max_rows : Int32,
  max_columns : Int32,
  max_cells : Int32,
  max_table_rows : Int32,
) -> @kintone_catalog.RecordPageLimits {
  {
    max_bytes,
    max_nodes,
    max_depth,
    max_rows,
    max_columns,
    max_cells,
    max_table_rows,
  }
}

///|
#export_name("clientProgramKintoneValueLimits")
pub fn client_program_kintone_value_limits(
  max_columns : Int32,
  max_name_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  max_text_bytes : Int32,
) -> @kintone_catalog.RecordValueLimits {
  { max_columns, max_name_bytes, max_nodes, max_depth, max_text_bytes, }
}

///|
#export_name("clientProgramKintoneDeclarationLimits")
pub fn client_program_kintone_declaration_limits(
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  max_views : Int32,
  max_fields : Int32,
) -> @client_row_source_host.RowDeclarationLimits {
  { max_bytes, max_nodes, max_depth, max_views, max_fields, }
}

///|
#export_name("clientProgramKintoneProjectForm")
pub fn client_program_kintone_project_form(
  body : Bytes,
  app : String,
  limits : @kintone_catalog.FormFieldLimits,
) -> Result[@kintone_catalog.FormFieldCatalog, @kintone_catalog.FormFieldIssue] {
  @kintone_catalog.project_form_fields(body, app, limits)
}

///|
pub fn client_program_kintone_declare_records(
  catalog : @kintone_catalog.FormFieldCatalog,
  settings : @kintone_catalog.AppNumberSettings?,
  names : Array[String],
  connector : String,
  revision : String,
  resource : String,
  values : @kintone_catalog.RecordValueLimits,
  declaration : @client_row_source_host.RowDeclarationLimits,
) -> Result[@kintone_host.RecordDeclaration, @kintone_host.RecordReadIssue] {
  @kintone_host.declare_records(
    catalog, settings, names, connector, revision, resource, values, declaration,
  )
}

///|
#export_name("clientProgramKintoneRecordDeclaration")
pub fn client_program_kintone_record_declaration(
  original : @kintone_host.RecordDeclaration,
) -> @client_row_source_host.RowDeclaration {
  @kintone_host.record_declaration(original)
}

///|
#export_name("clientProgramKintonePrepareRead")
pub fn client_program_kintone_prepare_read(
  original : @kintone_host.RecordDeclaration,
  requirement : @planning.QueryRequirement,
  query : String,
  evidence : String,
) -> Result[@kintone_host.PreparedRecordRead, @kintone_host.RecordReadIssue] {
  @kintone_host.prepare_record_read(original, requirement, query, evidence)
}

///|
#export_name("clientProgramKintoneReadAcquisition")
pub fn client_program_kintone_read_acquisition(
  read : @kintone_host.PreparedRecordRead,
) -> @client_row_source_host.RowAcquisition {
  @kintone_host.record_read_acquisition(read)
}

///|
#export_name("clientProgramKintoneReadApp")
pub fn client_program_kintone_read_app(
  read : @kintone_host.PreparedRecordRead,
) -> String {
  @kintone_host.record_read_app_id(read)
}

///|
pub fn client_program_kintone_read_fields(
  read : @kintone_host.PreparedRecordRead,
) -> Array[String] {
  @kintone_host.record_read_fields(read)
}

///|
#export_name("clientProgramKintoneBorrowRead")
pub fn client_program_kintone_borrow_read(
  prepared : @kintone_host.PreparedRecordRead,
  run : @client_row_source_host.RowRun,
  page : @kintone_catalog.RecordPageLimits,
  values : @kintone_catalog.RecordValueLimits,
  max_pairs : Int32,
) -> Result[@kintone_host.RecordRead, @kintone_host.RecordReadIssue] {
  @kintone_host.borrow_record_read(prepared, run, page, values, max_pairs)
}

///|
#export_name("clientProgramKintoneBindReadCleanup")
pub fn client_program_kintone_bind_read_cleanup(
  read : @kintone_host.RecordRead,
  stopped : () -> Bool,
) -> Result[Unit, @kintone_host.RecordReadIssue] {
  @kintone_host.bind_record_read_cleanup(read, stopped)
}

///|
#export_name("clientProgramKintoneRecheckReadForm")
pub fn client_program_kintone_recheck_read_form(
  read : @kintone_host.RecordRead,
  body : Bytes,
  limits : @kintone_catalog.FormFieldLimits,
) -> Result[Unit, @kintone_host.RecordReadIssue] {
  @kintone_host.recheck_record_read_form(read, body, limits)
}

///|
#export_name("clientProgramKintoneAcceptReadPage")
pub fn client_program_kintone_accept_read_page(
  read : @kintone_host.RecordRead,
  body : Bytes,
) -> Result[Int32, @kintone_host.RecordReadIssue] {
  @kintone_host.accept_record_read_page(read, body)
}

///|
pub fn client_program_kintone_read_page_ids(
  read : @kintone_host.RecordRead,
) -> Result[Array[String], @kintone_host.RecordReadIssue] {
  @kintone_host.record_read_page_ids(read)
}

///|
#export_name("clientProgramKintoneRetireRead")
pub fn client_program_kintone_retire_read(
  read : @kintone_host.RecordRead,
) -> Result[Unit, @kintone_host.RecordReadIssue] {
  @kintone_host.retire_record_read(read)
}

///|
#export_name("clientProgramKintoneFormRequestBody")
pub fn client_program_kintone_form_request_body(
  prepared : @kintone_host.PreparedRecordRead,
  max_bytes : Int32,
) -> Result[String, @kintone_host.RecordReadIssue] {
  @kintone_host.record_form_request_body(prepared, max_bytes)
}

///|
pub fn client_program_kintone_page_request_body(
  prepared : @kintone_host.PreparedRecordRead,
  cursor : Array[String],
  per_page : Int32,
  max_bytes : Int32,
) -> Result[String, @kintone_host.RecordReadIssue] {
  let original = match @kintone_host.record_request_cursor(cursor) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  @kintone_host.record_page_request_body(
    prepared, original, per_page, max_bytes,
  )
}

///|
pub fn client_program_kintone_page_next_cursor(
  read : @kintone_host.RecordRead,
  prior : Array[String],
  per_page : Int32,
) -> Result[Array[String], @kintone_host.RecordReadIssue] {
  let original = match @kintone_host.record_request_cursor(prior) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  @kintone_host.record_page_next_cursor(read, original, per_page).map(next => {
    match next {
      Some(id) => [id]
      None => []
    }
  })
}

///|
#export_name("clientProgramKintoneReadDeclarationConstructionCapacity")
pub fn client_program_kintone_read_declaration_construction_capacity(
  body_bytes : Int32,
  encoded_units : Int32,
  selected_count : Int32,
  selected_units : Int32,
  app_units : Int32,
  resource_units : Int32,
  connector_units : Int32,
  revision_units : Int32,
  form : @kintone_catalog.FormFieldLimits,
  values : @kintone_catalog.RecordValueLimits,
  declaration : @client_row_source_host.RowDeclarationLimits,
) -> @execution.ExecutionCapacity? {
  @kintone_host.record_read_declaration_construction_capacity(
    body_bytes, encoded_units, selected_count, selected_units, app_units, resource_units,
    connector_units, revision_units, form, values, declaration,
  )
}

///|
/// Cache the SAME installed metadata identity during its existing initialization
/// admission, instead of serializing the base64 Form again on every read fence.
/// This is the exact five scalar-member canonicalJson producer, not a parser.
#export_name("clientProgramKintoneMetadataIdentityCapacity")
pub fn client_program_kintone_metadata_identity_capacity(
  base : @execution.ExecutionCapacity,
  encoded_units : Int32,
  connector_units : Int32,
  app_units : Int32,
  origin_units : Int32,
) -> @execution.ExecutionCapacity? {
  if encoded_units < 0 ||
    connector_units < 0 ||
    app_units < 0 ||
    origin_units < 0 {
    return None
  }
  // Five fixed keys, the metadata version, quotes/colons/commas/braces.
  let authored = encoded_units.to_int64() +
    connector_units.to_int64() +
    app_units.to_int64() +
    origin_units.to_int64()
  guard @execution.checked_preparation_add_product(160L, authored, 6L)
    is Some(wire) &&
    @execution.checked_preparation_add_product(135L, wire, 4L) is Some(text) &&
    @execution.checked_preparation_add_product(32L, wire, 3L) is Some(bytes) &&
    @execution.preparation_execution_capacity({
      retained: {
        // Object.entries and mapped pairs: 10 headers/20 refs; five vectors:
        // 5 headers/25 refs. Six {dataKeys} options and five callbacks plus
        // the original five-entry key Set complete the canonical producer.
        // Its scalar fragments, member strings, join and final wire overlap.
        record_headers: 15L + 6L + 5L + 1L,
        reference_slots: 45L + 2L + 10L + 1L,
        scalar_words: 6L,
        owned_utf16_units: text,
        owned_wire_bytes: bytes,
      },
      workspace: {
        record_headers: 0L,
        reference_slots: 0L,
        scalar_words: 0L,
        owned_utf16_units: 0L,
        owned_wire_bytes: 0L,
      },
      retained_nodes: 0L,
      workspace_nodes: 0L,
      retained_bytes: 0L,
      workspace_bytes: 0L,
    })
    is Some(identity) else {
    return None
  }
  // Conservative constructor overlap stays with the initializer until its
  // original retirement; no intermediate JS collection earns cleanup credit.
  @execution.add_execution_capacity(base, identity)
}

///|
#export_name("clientProgramKintoneDeclareRecords")
pub fn client_program_kintone_declare_records__js(
  js_arg_0 : @kintone_catalog.FormFieldCatalog,
  js_arg_1 : @kintone_catalog.AppNumberSettings?,
  js_arg_2 : FixedArray[String],
  js_arg_3 : String,
  js_arg_4 : String,
  js_arg_5 : String,
  js_arg_6 : @kintone_catalog.RecordValueLimits,
  js_arg_7 : @client_row_source_host.RowDeclarationLimits,
) -> Result[@kintone_host.RecordDeclaration, @kintone_host.RecordReadIssue] {
  let js_boundary_export_result = client_program_kintone_declare_records(
    js_arg_0,
    js_arg_1,
    Array::from_fixed_array(js_arg_2),
    js_arg_3,
    js_arg_4,
    js_arg_5,
    js_arg_6,
    js_arg_7,
  )
  js_boundary_export_result
}

///|
#export_name("clientProgramKintoneReadFields")
pub fn client_program_kintone_read_fields__js(
  js_arg_0 : @kintone_host.PreparedRecordRead,
) -> FixedArray[String] {
  let js_boundary_export_result = client_program_kintone_read_fields(js_arg_0)
  FixedArray::from_array(js_boundary_export_result[:])
}

///|
#export_name("clientProgramKintoneReadPageIds")
pub fn client_program_kintone_read_page_ids__js(
  js_arg_0 : @kintone_host.RecordRead,
) -> Result[FixedArray[String], @kintone_host.RecordReadIssue] {
  let js_boundary_export_result = client_program_kintone_read_page_ids(js_arg_0)
  match js_boundary_export_result {
    Ok(js_boundary_success_0) =>
      Ok(FixedArray::from_array(js_boundary_success_0[:]))
    Err(js_boundary_error_1) => Err(js_boundary_error_1)
  }
}

///|
#export_name("clientProgramKintonePageRequestBody")
pub fn client_program_kintone_page_request_body__js(
  js_arg_0 : @kintone_host.PreparedRecordRead,
  js_arg_1 : FixedArray[String],
  js_arg_2 : Int32,
  js_arg_3 : Int32,
) -> Result[String, @kintone_host.RecordReadIssue] {
  let js_boundary_export_result = client_program_kintone_page_request_body(
    js_arg_0,
    Array::from_fixed_array(js_arg_1),
    js_arg_2,
    js_arg_3,
  )
  js_boundary_export_result
}

///|
#export_name("clientProgramKintonePageNextCursor")
pub fn client_program_kintone_page_next_cursor__js(
  js_arg_0 : @kintone_host.RecordRead,
  js_arg_1 : FixedArray[String],
  js_arg_2 : Int32,
) -> Result[FixedArray[String], @kintone_host.RecordReadIssue] {
  let js_boundary_export_result = client_program_kintone_page_next_cursor(
    js_arg_0,
    Array::from_fixed_array(js_arg_1),
    js_arg_2,
  )
  match js_boundary_export_result {
    Ok(js_boundary_success_0) =>
      Ok(FixedArray::from_array(js_boundary_success_0[:]))
    Err(js_boundary_error_1) => Err(js_boundary_error_1)
  }
}
