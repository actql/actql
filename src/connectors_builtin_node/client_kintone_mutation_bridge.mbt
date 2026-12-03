// Private same-runtime projections of the original vendor Catalog. These
// prepare DATA; no opaque grant, current authority or Effect is reconstructed.

///|
pub fn client_program_kintone_project_record_page(
  bytes : Bytes,
  catalog : @kintone_catalog.FormFieldCatalog,
  names : Array[String],
  limits : @kintone_catalog.RecordPageLimits,
) -> Result[
  @kintone_catalog.OriginalRecordPage,
  @kintone_catalog.RecordPageIssue,
] {
  @kintone_catalog.project_record_page(bytes, catalog, names, limits)
}

///|
#export_name("clientProgramKintoneMutationLimits")
pub fn client_program_kintone_mutation_limits(
  max_records : Int32,
  max_identity_bytes : Int32,
  max_comparison_work : Int32,
  max_output_bytes : Int32,
  max_output_nodes : Int32,
  max_output_depth : Int32,
) -> @kintone_catalog.RecordMutationLimits {
  {
    max_records,
    max_identity_bytes,
    max_comparison_work,
    max_output_bytes,
    max_output_nodes,
    max_output_depth,
  }
}

///|
#export_name("clientProgramKintoneOriginalRecordTarget")
pub fn client_program_kintone_original_record_target(
  page : @kintone_catalog.OriginalRecordPage,
  index : Int32,
  max_identity_bytes : Int32,
) -> Result[
  @kintone_catalog.OriginalRecordTarget,
  @kintone_catalog.RecordMutationIssue,
] {
  @kintone_catalog.prepare_original_record_target(
    page, index, max_identity_bytes,
  )
}

///|
pub fn client_program_kintone_delete_request(
  targets : Array[@kintone_catalog.OriginalRecordTarget],
  limits : @kintone_catalog.RecordMutationLimits,
) -> Result[
  @kintone_catalog.RecordDeleteRequest,
  @kintone_catalog.RecordMutationIssue,
] {
  @kintone_catalog.prepare_record_delete_request(targets, limits)
}

///|
#export_name("clientProgramKintoneDeleteApp")
pub fn client_program_kintone_delete_app(
  request : @kintone_catalog.RecordDeleteRequest,
) -> String {
  @kintone_catalog.record_delete_request_app_id(request)
}

///|
#export_name("clientProgramKintoneDeleteCount")
pub fn client_program_kintone_delete_count(
  request : @kintone_catalog.RecordDeleteRequest,
) -> Int32 {
  @kintone_catalog.record_delete_request_count(request)
}

///|
#export_name("clientProgramKintoneDeleteBody")
pub fn client_program_kintone_delete_body(
  request : @kintone_catalog.RecordDeleteRequest,
) -> String {
  @kintone_catalog.record_delete_request_body(request)
}

///|
#export_name("clientProgramKintoneDeleteObservationBody")
pub fn client_program_kintone_delete_observation_body(
  request : @kintone_catalog.RecordDeleteRequest,
  max_fields : Int32,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[String, @kintone_catalog.RecordMutationIssue] {
  @kintone_catalog.record_delete_observation_body(
    request, max_fields, max_bytes, max_nodes, max_depth,
  )
}

///|
#export_name("clientProgramKintoneDeleteRecheckForm")
pub fn client_program_kintone_delete_recheck_form(
  request : @kintone_catalog.RecordDeleteRequest,
  bytes : Bytes,
  limits : @kintone_catalog.FormFieldLimits,
) -> Result[Unit, @kintone_catalog.RecordMutationIssue] {
  @kintone_catalog.recheck_record_delete_form(request, bytes, limits)
}

///|
#export_name("clientProgramKintoneDeleteRecheckRecords")
pub fn client_program_kintone_delete_recheck_records(
  request : @kintone_catalog.RecordDeleteRequest,
  bytes : Bytes,
  limits : @kintone_catalog.RecordPageLimits,
  max_fields : Int32,
  max_comparison_work : Int32,
) -> Result[Unit, @kintone_catalog.RecordMutationIssue] {
  @kintone_catalog.recheck_record_delete_records(
    request, bytes, limits, max_fields, max_comparison_work,
  )
}

///|
#export_name("clientProgramKintoneDeleteResponse")
pub fn client_program_kintone_delete_response(
  request : @kintone_catalog.RecordDeleteRequest,
  status : Int32,
  bytes : Bytes,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[
  @kintone_catalog.RecordDeleteAcknowledgement,
  @kintone_catalog.RecordMutationIssue,
] {
  @kintone_catalog.project_record_delete_acknowledgement(
    request, status, bytes, max_bytes, max_nodes, max_depth,
  )
}

///|
#export_name("clientProgramKintoneDeleteResponseRequest")
pub fn client_program_kintone_delete_response_request(
  response : @kintone_catalog.RecordDeleteAcknowledgement,
) -> @kintone_catalog.RecordDeleteRequest {
  @kintone_catalog.record_delete_acknowledgement_request(response)
}

///|
#export_name("clientProgramKintonePrepareDeleteMapping")
pub fn client_program_kintone_prepare_delete_mapping(
  original : @kintone_host.RecordDeclaration,
  resource : String,
  approval : String,
  limits : @client_row_source_host.RowDeclarationLimits,
) -> Result[
  @kintone_host.RecordDeleteMapping,
  @client_row_source_host.RowMappingIssue,
] {
  @kintone_host.prepare_record_delete_mapping(
    original, resource, approval, limits,
  )
}

///|
#export_name("clientProgramKintoneDeleteMappingBody")
pub fn client_program_kintone_delete_mapping_body(
  original : @kintone_host.RecordDeleteMapping,
) -> String {
  @kintone_host.record_delete_mapping(original).body
}

///|
#export_name("clientProgramKintoneDeleteMappingMatchesDeclaration")
pub fn client_program_kintone_delete_mapping_matches_declaration(
  mapping : @kintone_host.RecordDeleteMapping,
  original : @kintone_host.RecordDeclaration,
) -> Bool {
  @kintone_host.record_delete_mapping_matches_declaration(mapping, original)
}

///|
#export_name("clientProgramKintoneDeleteMappingMatchesRequest")
pub fn client_program_kintone_delete_mapping_matches_request(
  mapping : @kintone_host.RecordDeleteMapping,
  request : @kintone_catalog.RecordDeleteRequest,
) -> Bool {
  @kintone_host.record_delete_mapping_matches_request(mapping, request)
}

///|
#export_name("clientProgramKintonePrepareDeletePreview")
pub fn client_program_kintone_prepare_delete_preview(
  mapping : @kintone_host.RecordDeleteMapping,
  target : @kintone_catalog.OriginalRecordTarget,
  values : @kintone_catalog.RecordValueLimits,
  limits : @kintone_catalog.RecordMutationLimits,
) -> Result[@kintone_host.RecordDeletePreview, @kintone_host.RecordReadIssue] {
  @kintone_host.prepare_record_delete_preview(mapping, target, values, limits)
}

///|
#export_name("clientProgramKintoneDeletePreviewIdentity")
pub fn client_program_kintone_delete_preview_identity(
  view : @kintone_host.RecordDeletePreview,
) -> String {
  @kintone_host.record_delete_preview_identity(view)
}

///|
#export_name("clientProgramKintoneDeletePreviewVersionCid")
pub fn client_program_kintone_delete_preview_version_cid(
  view : @kintone_host.RecordDeletePreview,
) -> String {
  @kintone_host.record_delete_preview_version_cid(view)
}

///|
#export_name("clientProgramKintoneDeletePreviewBefore")
pub fn client_program_kintone_delete_preview_before(
  view : @kintone_host.RecordDeletePreview,
) -> String {
  @kintone_host.record_delete_preview_before_wire(view)
}

///|
#export_name("clientProgramKintoneDeletePreviewMatches")
pub fn client_program_kintone_delete_preview_matches(
  view : @kintone_host.RecordDeletePreview,
  mapping : @kintone_host.RecordDeleteMapping,
  target : @kintone_catalog.OriginalRecordTarget,
) -> Bool {
  @kintone_host.record_delete_preview_matches(view, mapping, target)
}

///|
#export_name("clientProgramKintoneWriteLimits")
pub fn client_program_kintone_write_limits(
  max_fields : Int32,
  max_name_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  max_text_bytes : Int32,
  max_output_bytes : Int32,
) -> @kintone_catalog.RecordWriteLimits {
  {
    max_fields,
    max_name_bytes,
    max_nodes,
    max_depth,
    max_text_bytes,
    max_output_bytes,
  }
}

///|
pub fn client_program_kintone_write_values(
  catalog : @kintone_catalog.FormFieldCatalog,
  values : Array[(String, @admitted.CheckedValue)],
  limits : @kintone_catalog.RecordWriteLimits,
) -> Result[
  @kintone_catalog.RecordWriteValues,
  @kintone_catalog.RecordWriteIssue,
] {
  @kintone_catalog.prepare_record_write_values(catalog, values, limits)
}

///|
pub fn client_program_kintone_create_request(
  catalog : @kintone_catalog.FormFieldCatalog,
  records : Array[@kintone_catalog.RecordWriteValues],
  limits : @kintone_catalog.RecordMutationLimits,
) -> Result[
  @kintone_catalog.RecordCreateRequest,
  @kintone_catalog.RecordMutationIssue,
] {
  @kintone_catalog.prepare_record_create_request(catalog, records, limits)
}

///|
#export_name("clientProgramKintoneCreateBody")
pub fn client_program_kintone_create_body(
  request : @kintone_catalog.RecordCreateRequest,
) -> String {
  @kintone_catalog.record_create_request_body(request)
}

///|
#export_name("clientProgramKintoneCreateApp")
pub fn client_program_kintone_create_app_id(
  request : @kintone_catalog.RecordCreateRequest,
) -> String {
  @kintone_catalog.record_create_request_app_id(request)
}

///|
#export_name("clientProgramKintoneCreateCount")
pub fn client_program_kintone_create_count(
  request : @kintone_catalog.RecordCreateRequest,
) -> Int32 {
  @kintone_catalog.record_create_request_count(request)
}

///|
#export_name("clientProgramKintoneCreateResponse")
pub fn client_program_kintone_create_response(
  request : @kintone_catalog.RecordCreateRequest,
  status : Int32,
  bytes : Bytes,
  limits : @kintone_catalog.RecordMutationLimits,
) -> Result[
  @kintone_catalog.RecordCreateAcknowledgement,
  @kintone_catalog.RecordMutationIssue,
] {
  @kintone_catalog.project_record_create_acknowledgement(
    request, status, bytes, limits,
  )
}

///|
#export_name("clientProgramKintoneCreateResponseRequest")
pub fn client_program_kintone_create_response_request(
  response : @kintone_catalog.RecordCreateAcknowledgement,
) -> @kintone_catalog.RecordCreateRequest {
  @kintone_catalog.record_create_acknowledgement_request(response)
}

///|
pub fn client_program_kintone_create_response_records(
  response : @kintone_catalog.RecordCreateAcknowledgement,
) -> Array[(String, String)] {
  @kintone_catalog.record_create_acknowledgement_records(response)
}

///|
pub fn client_program_kintone_update_request(
  records : Array[
    (@kintone_catalog.OriginalRecordTarget, @kintone_catalog.RecordWriteValues),
  ],
  limits : @kintone_catalog.RecordMutationLimits,
) -> Result[
  @kintone_catalog.RecordUpdateRequest,
  @kintone_catalog.RecordMutationIssue,
] {
  @kintone_catalog.prepare_record_update_request(records, limits)
}

///|
#export_name("clientProgramKintoneUpdateBody")
pub fn client_program_kintone_update_body(
  request : @kintone_catalog.RecordUpdateRequest,
) -> String {
  @kintone_catalog.record_update_request_body(request)
}

///|
#export_name("clientProgramKintoneUpdateApp")
pub fn client_program_kintone_update_app_id(
  request : @kintone_catalog.RecordUpdateRequest,
) -> String {
  @kintone_catalog.record_update_request_app_id(request)
}

///|
#export_name("clientProgramKintoneUpdateCount")
pub fn client_program_kintone_update_count(
  request : @kintone_catalog.RecordUpdateRequest,
) -> Int32 {
  @kintone_catalog.record_update_request_count(request)
}

///|
#export_name("clientProgramKintoneUpdateResponse")
pub fn client_program_kintone_update_response(
  request : @kintone_catalog.RecordUpdateRequest,
  status : Int32,
  bytes : Bytes,
  limits : @kintone_catalog.RecordMutationLimits,
) -> Result[
  @kintone_catalog.RecordUpdateAcknowledgement,
  @kintone_catalog.RecordMutationIssue,
] {
  @kintone_catalog.project_record_update_acknowledgement(
    request, status, bytes, limits,
  )
}

///|
#export_name("clientProgramKintoneUpdateResponseRequest")
pub fn client_program_kintone_update_response_request(
  response : @kintone_catalog.RecordUpdateAcknowledgement,
) -> @kintone_catalog.RecordUpdateRequest {
  @kintone_catalog.record_update_acknowledgement_request(response)
}

///|
pub fn client_program_kintone_update_response_records(
  response : @kintone_catalog.RecordUpdateAcknowledgement,
) -> Array[(String, String)] {
  @kintone_catalog.record_update_acknowledgement_records(response)
}

///|
#export_name("clientProgramKintoneCreateRecheckForm")
pub fn client_program_kintone_create_recheck_form(
  request : @kintone_catalog.RecordCreateRequest,
  bytes : Bytes,
  limits : @kintone_catalog.FormFieldLimits,
) -> Result[Unit, @kintone_catalog.RecordMutationIssue] {
  @kintone_catalog.recheck_record_create_form(request, bytes, limits)
}

///|
#export_name("clientProgramKintoneUpdateObservation")
pub fn client_program_kintone_update_observation(
  request : @kintone_catalog.RecordUpdateRequest,
  limits : @kintone_catalog.RecordMutationLimits,
) -> Result[
  @kintone_catalog.RecordDeleteRequest,
  @kintone_catalog.RecordMutationIssue,
] {
  @kintone_catalog.record_update_request_observation(request, limits)
}

///|
#export_name("clientProgramKintoneCheckedRecordPage")
pub fn client_program_kintone_checked_record_page(
  page : @kintone_catalog.OriginalRecordPage,
  settings : @kintone_catalog.AppNumberSettings?,
  limits : @kintone_catalog.RecordValueLimits,
) -> Result[
  @kintone_catalog.CheckedRecordPage,
  @kintone_catalog.RecordValueIssue,
] {
  @kintone_catalog.project_checked_record_page(page, settings, limits)
}

///|
pub fn client_program_kintone_checked_columns(
  page : @kintone_catalog.CheckedRecordPage,
) -> Array[String] {
  @kintone_catalog.checked_record_columns(page)
}

///|
pub fn client_program_kintone_checked_rows(
  page : @kintone_catalog.CheckedRecordPage,
) -> Array[Array[@admitted.CheckedValue]] {
  @kintone_catalog.checked_record_rows(page)
}

///|
#export_name("clientProgramKintoneProjectRecordPage")
pub fn client_program_kintone_project_record_page__js(
  js_arg_0 : Bytes,
  js_arg_1 : @kintone_catalog.FormFieldCatalog,
  js_arg_2 : FixedArray[String],
  js_arg_3 : @kintone_catalog.RecordPageLimits,
) -> Result[
  @kintone_catalog.OriginalRecordPage,
  @kintone_catalog.RecordPageIssue,
] {
  let js_boundary_export_result = client_program_kintone_project_record_page(
    js_arg_0,
    js_arg_1,
    Array::from_fixed_array(js_arg_2),
    js_arg_3,
  )
  js_boundary_export_result
}

///|
#export_name("clientProgramKintoneDeleteRequest")
pub fn client_program_kintone_delete_request__js(
  js_arg_0 : FixedArray[@kintone_catalog.OriginalRecordTarget],
  js_arg_1 : @kintone_catalog.RecordMutationLimits,
) -> Result[
  @kintone_catalog.RecordDeleteRequest,
  @kintone_catalog.RecordMutationIssue,
] {
  let js_boundary_export_result = client_program_kintone_delete_request(
    Array::from_fixed_array(js_arg_0),
    js_arg_1,
  )
  js_boundary_export_result
}

///|
#export_name("clientProgramKintoneWriteValues")
pub fn client_program_kintone_write_values__js(
  js_arg_0 : @kintone_catalog.FormFieldCatalog,
  js_arg_1 : FixedArray[(String, @admitted.CheckedValue)],
  js_arg_2 : @kintone_catalog.RecordWriteLimits,
) -> Result[
  @kintone_catalog.RecordWriteValues,
  @kintone_catalog.RecordWriteIssue,
] {
  let js_boundary_export_result = client_program_kintone_write_values(
    js_arg_0,
    Array::from_fixed_array(js_arg_1),
    js_arg_2,
  )
  js_boundary_export_result
}

///|
#export_name("clientProgramKintoneCreateRequest")
pub fn client_program_kintone_create_request__js(
  js_arg_0 : @kintone_catalog.FormFieldCatalog,
  js_arg_1 : FixedArray[@kintone_catalog.RecordWriteValues],
  js_arg_2 : @kintone_catalog.RecordMutationLimits,
) -> Result[
  @kintone_catalog.RecordCreateRequest,
  @kintone_catalog.RecordMutationIssue,
] {
  let js_boundary_export_result = client_program_kintone_create_request(
    js_arg_0,
    Array::from_fixed_array(js_arg_1),
    js_arg_2,
  )
  js_boundary_export_result
}

///|
#export_name("clientProgramKintoneCreateResponseRecords")
pub fn client_program_kintone_create_response_records__js(
  js_arg_0 : @kintone_catalog.RecordCreateAcknowledgement,
) -> FixedArray[(String, String)] {
  let js_boundary_export_result = client_program_kintone_create_response_records(
    js_arg_0,
  )
  FixedArray::from_array(js_boundary_export_result[:])
}

///|
#export_name("clientProgramKintoneUpdateRequest")
pub fn client_program_kintone_update_request__js(
  js_arg_0 : FixedArray[
    (@kintone_catalog.OriginalRecordTarget, @kintone_catalog.RecordWriteValues),
  ],
  js_arg_1 : @kintone_catalog.RecordMutationLimits,
) -> Result[
  @kintone_catalog.RecordUpdateRequest,
  @kintone_catalog.RecordMutationIssue,
] {
  let js_boundary_export_result = client_program_kintone_update_request(
    Array::from_fixed_array(js_arg_0),
    js_arg_1,
  )
  js_boundary_export_result
}

///|
#export_name("clientProgramKintoneUpdateResponseRecords")
pub fn client_program_kintone_update_response_records__js(
  js_arg_0 : @kintone_catalog.RecordUpdateAcknowledgement,
) -> FixedArray[(String, String)] {
  let js_boundary_export_result = client_program_kintone_update_response_records(
    js_arg_0,
  )
  FixedArray::from_array(js_boundary_export_result[:])
}

///|
#export_name("clientProgramKintoneCheckedColumns")
pub fn client_program_kintone_checked_columns__js(
  js_arg_0 : @kintone_catalog.CheckedRecordPage,
) -> FixedArray[String] {
  let js_boundary_export_result = client_program_kintone_checked_columns(
    js_arg_0,
  )
  FixedArray::from_array(js_boundary_export_result[:])
}

///|
#export_name("clientProgramKintoneCheckedRows")
pub fn client_program_kintone_checked_rows__js(
  js_arg_0 : @kintone_catalog.CheckedRecordPage,
) -> FixedArray[FixedArray[@admitted.CheckedValue]] {
  let js_boundary_export_result = client_program_kintone_checked_rows(js_arg_0)
  let js_boundary_collection_0 = js_boundary_export_result
  FixedArray::makei(js_boundary_collection_0.length(), js_boundary_index_1 => {
    FixedArray::from_array(js_boundary_collection_0[js_boundary_index_1][:])
  })
}
