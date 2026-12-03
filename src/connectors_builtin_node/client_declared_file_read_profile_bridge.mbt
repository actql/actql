///|
fn declared_file_read_fields(
  identity : String,
  name : String,
  version : String,
  media_type : String,
  content_utf8 : String,
  path : String?,
  items_path : Array[String],
  key_path : Array[String],
) -> @client_row_source_host.DeclaredFileReadFields {
  {
    identity,
    name,
    version,
    media_type,
    content_utf8,
    path,
    items_path,
    key_path,
  }
}

///|
/// The original Source initialization funds this exact borrowed metadata before
/// the descriptor/binding constructor. Policy read/file limits are not inputs.
pub fn client_program_row_source_file_read_profile_construction_capacity(
  declaration : @client_row_source_host.RowDeclaration,
  physical : @client_row_source_host.RowDeclaration,
  identity : String,
  name : String,
  version : String,
  media_type : String,
  content_utf8 : String,
  path : String?,
  items_path : Array[String],
  key_path : Array[String],
  prior_profiles : Int32,
) -> @execution.ExecutionCapacity? {
  let fields = declared_file_read_fields(
    identity, name, version, media_type, content_utf8, path, items_path, key_path,
  )
  guard @client_row_source_host.declared_file_read_profile_construction_inventory(
      declaration,
      physical,
      fields,
      prior_profiles~,
    )
    is Some(retained) else {
    return None
  }
  @execution.preparation_execution_capacity({
    retained,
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
}

///|
/// Finish this SAME initialization's actual logical/physical View binding.
/// Resource and field names are implementation DATA, never read permission.
pub fn client_program_row_source_bind_file_read_profile(
  declaration : @client_row_source_host.RowDeclaration,
  resource : String,
  physical : @client_row_source_host.RowDeclaration,
  physical_resource : String,
  identity : String,
  name : String,
  version : String,
  media_type : String,
  content_utf8 : String,
  path : String?,
  items_path : Array[String],
  key_path : Array[String],
) -> Result[
  @client_row_source_host.RowDeclaration,
  @client_row_source_host.RowMappingIssue,
] {
  guard declaration.views.iter().find_first(view => view.resource == resource)
    is Some(view) else {
    return Err(@client_row_source_host.InvalidSpecification)
  }
  @client_row_source_host.bind_declared_file_read_profile(
    declaration,
    view.source_ref,
    physical,
    physical_resource,
    declared_file_read_fields(
      identity, name, version, media_type, content_utf8, path, items_path, key_path,
    ),
  )
}

///|
#export_name("clientProgramRowSourceFileReadProfile")
pub fn client_program_row_source_file_read_profile(
  declaration : @client_row_source_host.RowDeclaration,
  source_ref : String,
) -> @publication.PublicationContract? {
  @client_row_source_host.row_declaration_file_read_profile(
    declaration, source_ref,
  )
}

///|
/// Before constructing the actual file supplier, preserve original physical
/// View correspondence separately from matching descriptor identities.
pub fn client_program_row_source_file_read_profile_matches(
  declaration : @client_row_source_host.RowDeclaration,
  source_ref : String,
  physical : @client_row_source_host.RowDeclaration,
  physical_resource : String,
  identity : String,
  name : String,
  version : String,
  media_type : String,
  content_utf8 : String,
  path : String?,
  items_path : Array[String],
  key_path : Array[String],
) -> Bool {
  @client_row_source_host.row_declaration_file_read_profile_matches(
    declaration,
    source_ref,
    physical,
    physical_resource,
    declared_file_read_fields(
      identity, name, version, media_type, content_utf8, path, items_path, key_path,
    ),
  )
}

///|
/// Metadata only, under the SAME installed Source initialization reservation.
#export_name("clientProgramRowSourceReadProfileConstructionCapacity")
pub fn client_program_row_source_read_profile_construction_capacity(
  declaration : @client_row_source_host.RowDeclaration,
) -> @execution.ExecutionCapacity? {
  guard @client_row_source_host.installed_row_read_profile_construction_inventory(
      declaration,
    )
    is Some(retained) else {
    return None
  }
  @execution.preparation_execution_capacity({
    retained,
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
}

///|
/// The installing original supplies the exact declaration used by its reader.
#export_name("clientProgramRowSourceBindReadProfile")
pub fn client_program_row_source_bind_read_profile(
  declaration : @client_row_source_host.RowDeclaration,
  source_ref : String,
) -> Result[
  @client_row_source_host.RowDeclaration,
  @client_row_source_host.RowMappingIssue,
] {
  @client_row_source_host.bind_installed_row_read_profile(
    declaration, source_ref,
  )
}

///|
#export_name("clientProgramKeyedSourceResponseEncoding")
pub fn client_program_keyed_source_response_encoding(
  request : @publication_host.ClientKeyedRequest,
) -> String? {
  @publication_host.client_keyed_source_response_encoding(request)
}

///|
#export_name("clientProgramRowSourceFileReadProfileConstructionCapacity")
pub fn client_program_row_source_file_read_profile_construction_capacity__js(
  js_arg_0 : @client_row_source_host.RowDeclaration,
  js_arg_1 : @client_row_source_host.RowDeclaration,
  js_arg_2 : String,
  js_arg_3 : String,
  js_arg_4 : String,
  js_arg_5 : String,
  js_arg_6 : String,
  js_arg_7 : String?,
  js_arg_8 : FixedArray[String],
  js_arg_9 : FixedArray[String],
  js_arg_10 : Int32,
) -> @execution.ExecutionCapacity? {
  let js_boundary_export_result = client_program_row_source_file_read_profile_construction_capacity(
    js_arg_0,
    js_arg_1,
    js_arg_2,
    js_arg_3,
    js_arg_4,
    js_arg_5,
    js_arg_6,
    js_arg_7,
    Array::from_fixed_array(js_arg_8),
    Array::from_fixed_array(js_arg_9),
    js_arg_10,
  )
  js_boundary_export_result
}

///|
#export_name("clientProgramRowSourceBindFileReadProfile")
pub fn client_program_row_source_bind_file_read_profile__js(
  js_arg_0 : @client_row_source_host.RowDeclaration,
  js_arg_1 : String,
  js_arg_2 : @client_row_source_host.RowDeclaration,
  js_arg_3 : String,
  js_arg_4 : String,
  js_arg_5 : String,
  js_arg_6 : String,
  js_arg_7 : String,
  js_arg_8 : String,
  js_arg_9 : String?,
  js_arg_10 : FixedArray[String],
  js_arg_11 : FixedArray[String],
) -> Result[
  @client_row_source_host.RowDeclaration,
  @client_row_source_host.RowMappingIssue,
] {
  let js_boundary_export_result = client_program_row_source_bind_file_read_profile(
    js_arg_0,
    js_arg_1,
    js_arg_2,
    js_arg_3,
    js_arg_4,
    js_arg_5,
    js_arg_6,
    js_arg_7,
    js_arg_8,
    js_arg_9,
    Array::from_fixed_array(js_arg_10),
    Array::from_fixed_array(js_arg_11),
  )
  js_boundary_export_result
}

///|
#export_name("clientProgramRowSourceFileReadProfileMatches")
pub fn client_program_row_source_file_read_profile_matches__js(
  js_arg_0 : @client_row_source_host.RowDeclaration,
  js_arg_1 : String,
  js_arg_2 : @client_row_source_host.RowDeclaration,
  js_arg_3 : String,
  js_arg_4 : String,
  js_arg_5 : String,
  js_arg_6 : String,
  js_arg_7 : String,
  js_arg_8 : String,
  js_arg_9 : String?,
  js_arg_10 : FixedArray[String],
  js_arg_11 : FixedArray[String],
) -> Bool {
  let js_boundary_export_result = client_program_row_source_file_read_profile_matches(
    js_arg_0,
    js_arg_1,
    js_arg_2,
    js_arg_3,
    js_arg_4,
    js_arg_5,
    js_arg_6,
    js_arg_7,
    js_arg_8,
    js_arg_9,
    Array::from_fixed_array(js_arg_10),
    Array::from_fixed_array(js_arg_11),
  )
  js_boundary_export_result
}
