///|
/// Project the closed CSV page from the already funded Local Source bytes.
pub fn client_program_local_csv_page(
  bytes : Bytes,
  column_names : Array[String],
  integer_columns : Array[Bool],
  keys : Array[String],
  max_bytes : Int32,
  max_field_bytes : Int32,
  max_rows : Int32,
  max_page_bytes : Int32,
) -> Result[String, String] {
  @client_row_source_host.encode_local_csv_page(
    bytes, column_names, integer_columns, keys, max_bytes, max_field_bytes, max_rows,
    max_page_bytes,
  ).map_err(@client_row_source_host.local_csv_page_issue_code)
}

///|
#export_name("clientProgramRestReadAcceptsStatus")
pub fn client_program_rest_read_accepts_status(
  accepted : Bool,
  status : Int32,
) -> Bool {
  @credential_io.accepted_credential_http_status(
    accepted,
    () => status.to_double(),
    false,
  )
}

///|
/// Pure original response-envelope DATA; no Source or physical receipt issue.
// Pagination state below is the same provider-neutral Core DATA on every
// target. The managed reader remains the only I/O and cleanup owner.
#export_name("clientProgramRowSourcePrepareCursorProgress")
pub fn client_program_row_source_prepare_cursor_progress(
  max_pages : Int32,
  max_rows : Int32,
  max_page_rows : Int32,
  max_cursor_bytes : Int32,
) -> Result[
  @client_row_source_host.RowSourceCursorProgress,
  @client_row_source_host.RowSourceCursorIssue,
] {
  @client_row_source_host.prepare_row_source_cursor_progress(
    max_pages, max_rows, max_page_rows, max_cursor_bytes,
  )
}

///|
#export_name("clientProgramRowSourceCursorRemainingRows")
pub fn client_program_row_source_cursor_remaining_rows(
  progress : @client_row_source_host.RowSourceCursorProgress,
  page_index : Int32,
  row_count : Int32,
) -> Result[Int32, @client_row_source_host.RowSourceCursorIssue] {
  @client_row_source_host.row_source_cursor_remaining_rows(
    progress, page_index, row_count,
  )
}

///|
/// Primitive presence DATA is converted here to the original typed Option;
/// the Host never constructs or decodes the compiler's Option representation.
#export_name("clientProgramRowSourceCursorRequestRows")
pub fn client_program_row_source_cursor_request_rows(
  progress : @client_row_source_host.RowSourceCursorProgress,
  page_index : Int32,
  row_count : Int32,
  page_size_present : Bool,
  page_size : Int32,
) -> Result[Int32, @client_row_source_host.RowSourceCursorIssue] {
  @client_row_source_host.row_source_cursor_request_rows(
    progress,
    page_index,
    row_count,
    if page_size_present {
      Some(page_size)
    } else {
      None
    },
  )
}

///|
#export_name("clientProgramRowSourceAdvanceCursorProgress")
pub fn client_program_row_source_advance_cursor_progress(
  progress : @client_row_source_host.RowSourceCursorProgress,
  page_index : Int32,
  row_count : Int32,
  envelope : @client_row_source_host.RowSourceProjectedJsonPage,
  rows : @client_row_source_host.RowSourceProjectedJsonPage,
) -> Result[Bool, @client_row_source_host.RowSourceCursorIssue] {
  @client_row_source_host.advance_row_source_cursor_progress(
    progress, page_index, row_count, envelope, rows,
  )
}

///|
/// A provider codec may live in its own module namespace. Transfer only the
/// original page's count and cursor DATA, not its nominal page handle.
#export_name("clientProgramRowSourceAdvanceProviderPageCursor")
pub fn client_program_row_source_advance_provider_page_cursor(
  progress : @client_row_source_host.RowSourceCursorProgress,
  page_index : Int32,
  row_count : Int32,
  page_rows : Int32,
  cursor_present : Bool,
  cursor : String,
) -> Result[Bool, @client_row_source_host.RowSourceCursorIssue] {
  @client_row_source_host.advance_row_source_cursor_progress_from_provider_page(
    progress,
    page_index,
    row_count,
    page_rows,
    if cursor_present {
      Some(cursor)
    } else {
      None
    },
  )
}

///|
#export_name("clientProgramRowSourceCursorHasNext")
pub fn client_program_row_source_cursor_has_next(
  progress : @client_row_source_host.RowSourceCursorProgress,
) -> Bool {
  @client_row_source_host.row_source_cursor_has_next(progress)
}

///|
#export_name("clientProgramRowSourceCursorNext")
pub fn client_program_row_source_cursor_next(
  progress : @client_row_source_host.RowSourceCursorProgress,
) -> Result[String, @client_row_source_host.RowSourceCursorIssue] {
  @client_row_source_host.row_source_cursor_next(progress)
}

///|
/// Preserve the adapter's existing refusal vocabulary without decoding enum
/// layout in JS or treating another Host error as a cursor outcome.
#export_name("clientProgramRowSourceCursorIssueCode")
pub fn client_program_row_source_cursor_issue_code(
  issue : @client_row_source_host.RowSourceCursorIssue,
) -> String {
  match issue {
    InvalidLimits => "InvalidRestSourceCursorLimits"
    ProgressMismatch => "RestSourceCursorProgressMismatch"
    Completed => "RestSourceCursorCompleted"
    PageLimit => "RestSourcePageLimit"
    RowLimit => "RestSourceRowLimit"
    CursorLimit => "InvalidRestSourceCursor"
    CursorCycle => "RestSourceCursorCycle"
    ForeignPage => "RestSourceCursorRuntimeBindingMismatch"
    NoNextCursor => "RestSourceCursorUnavailable"
  }
}

///|
pub fn client_program_row_source_project_json_page(
  bytes : Bytes,
  items_path : Array[String],
  cursor_present : Bool,
  cursor_path : Array[String],
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  max_rows : Int32,
  max_cursor_bytes : Int32,
) -> Result[
  @client_row_source_host.RowSourceJsonPage,
  @client_row_source_host.RowSourceJsonPageIssue,
] {
  @client_row_source_host.project_row_source_json_page(
    bytes, items_path, cursor_present, cursor_path, max_bytes, max_nodes, max_depth,
    max_rows, max_cursor_bytes,
  )
}

///|
#export_name("clientProgramRowSourceJsonPageRowsWire")
pub fn client_program_row_source_json_page_rows_wire(
  value : @client_row_source_host.RowSourceJsonPage,
) -> String {
  @client_row_source_host.row_source_json_page_rows_wire(value)
}

///|
#export_name("clientProgramRowSourceJsonPageRowCount")
pub fn client_program_row_source_json_page_row_count(
  value : @client_row_source_host.RowSourceJsonPage,
) -> Int32 {
  @client_row_source_host.row_source_json_page_row_count(value)
}

///|
#export_name("clientProgramRowSourceJsonPageHasNextCursor")
pub fn client_program_row_source_json_page_has_next_cursor(
  value : @client_row_source_host.RowSourceJsonPage,
) -> Bool {
  @client_row_source_host.row_source_json_page_has_next_cursor(value)
}

///|
#export_name("clientProgramRowSourceJsonPageNextCursor")
pub fn client_program_row_source_json_page_next_cursor(
  value : @client_row_source_host.RowSourceJsonPage,
) -> Result[String, @client_row_source_host.RowSourceJsonPageIssue] {
  @client_row_source_host.row_source_json_page_next_cursor(value)
}

///|
pub fn client_program_row_source_project_typed_json_page(
  bytes : Bytes,
  items_path : Array[String],
  cursor_present : Bool,
  cursor_path : Array[String],
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  max_rows : Int32,
  max_cursor_bytes : Int32,
) -> Result[
  @client_row_source_host.RowSourceProjectedJsonPage,
  @client_row_source_host.RowSourceJsonPageIssue,
] {
  @client_row_source_host.project_row_source_typed_json_page(
    bytes, items_path, cursor_present, cursor_path, max_bytes, max_nodes, max_depth,
    max_rows, max_cursor_bytes,
  )
}

///|
#export_name("clientProgramMockSeedRevisionBytes")
pub fn client_program_mock_seed_revision_bytes() -> Int32 {
  @client_row_source_host.MOCK_SEED_REVISION_BYTES
}

///|
#export_name("clientProgramMockSeedRevisionStatus")
pub fn client_program_mock_seed_revision_status(
  body : Bytes,
) -> Result[String, String] {
  guard @client_row_source_host.decode_mock_seed_revision(body)
    is Some(revision) else {
    return Err("InvalidMockSeedRevision")
  }
  let status : Json = {
    "digest": Json::string(revision.digest),
    "has_writes": Json::boolean(revision.has_writes),
  }
  Ok(status.stringify())
}

///|
/// Some bytes propose an import. An unchanged original keeps its revision.
#export_name("clientProgramMockSeedRevisionForSnapshot")
pub fn client_program_mock_seed_revision_for_snapshot(
  snapshot : Bytes,
  prior : Bytes?,
  max_bytes : Int32,
) -> Result[Bytes?, String] {
  if max_bytes <= 0 || snapshot.length() > max_bytes {
    return Err("InvalidMockSeedRows")
  }
  let revision = match prior {
    None => None
    Some(body) => {
      guard @client_row_source_host.decode_mock_seed_revision(body)
        is Some(revision) else {
        return Err("InvalidMockSeedRevision")
      }
      Some(revision)
    }
  }
  match @client_row_source_host.select_mock_seed_revision(snapshot, revision) {
    UseCurrent => Ok(None)
    Import(next) => {
      guard @client_row_source_host.encode_mock_seed_revision(next)
        is Some(body) else {
        return Err("InvalidMockSeedRevision")
      }
      Ok(Some(body))
    }
    ResetRequired => Err("MockSeedResetRequired")
  }
}

///|
#export_name("clientProgramProjectMockSeedRows")
pub fn client_program_project_mock_seed_rows(
  snapshot : Bytes,
  connection : String,
  resource : String,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  max_rows : Int32,
) -> Result[@client_row_source_host.RowSourceProjectedJsonPage, String] {
  @client_row_source_host.project_mock_seed_rows(
    snapshot,
    connection,
    resource,
    { max_bytes, max_nodes, max_depth, max_rows, },
  ).map_err(_ => "InvalidMockSeedRows")
}

///|
#export_name("clientProgramRowSourceJsonPageOriginal")
pub fn client_program_row_source_json_page_original(
  page : @client_row_source_host.RowSourceJsonPage,
) -> @client_row_source_host.RowSourceProjectedJsonPage {
  @client_row_source_host.row_source_json_page_original(page)
}

///|
#export_name("clientProgramRowSourceTypedJsonPageRowCount")
pub fn client_program_row_source_typed_json_page_row_count(
  page : @client_row_source_host.RowSourceProjectedJsonPage,
) -> Int32 {
  @client_row_source_host.row_source_typed_json_page_row_count(page)
}

///|
#export_name("clientProgramRowSourceTypedJsonPageHasNextCursor")
pub fn client_program_row_source_typed_json_page_has_next_cursor(
  page : @client_row_source_host.RowSourceProjectedJsonPage,
) -> Bool {
  @client_row_source_host.row_source_typed_json_page_has_next_cursor(page)
}

///|
#export_name("clientProgramRowSourceTypedJsonPageNextCursor")
pub fn client_program_row_source_typed_json_page_next_cursor(
  page : @client_row_source_host.RowSourceProjectedJsonPage,
) -> Result[String, @client_row_source_host.RowSourceJsonPageIssue] {
  @client_row_source_host.row_source_typed_json_page_next_cursor(page)
}

///|
#export_name("clientProgramRowSourceAcceptChargedProjectedPage")
pub fn client_program_row_source_accept_charged_projected_page(
  run : @client_row_source_host.RowRun,
  charge : @client_row_source_host.RowPageCharge,
  page : @client_row_source_host.RowSourceProjectedJsonPage,
) -> Result[Int32, @client_row_source_host.RowHostIssue] {
  @client_row_source_host.accept_charged_row_run_projected_page(
    run, charge, page,
  )
}

///|
fn get_read_bridge_limits(
  limits : Array[Int32],
) -> @client_row_source_host.RowSourceGetReadLimits? {
  if limits.length() != 8 {
    return None
  }
  Some({
    max_bytes: limits[0],
    max_nodes: limits[1],
    max_depth: limits[2],
    max_path_bytes: limits[3],
    max_query_pairs: limits[4],
    max_query_value_units: limits[5],
    max_header_name_bytes: limits[6],
    max_header_value_bytes: limits[7],
  })
}

///|
/// The same shipped standard codec bounds for a DATA-only author tool. HTTP
/// shape bounds come from the unchanged Host exchange contract. This creates
/// no Source, caller Resource/profile choice, reservation or read grant.
#export_name("clientProgramRowSourceGetReadAuthorLimits")
pub fn client_program_row_source_get_read_author_limits(
  query_pairs : Int32,
  query_units : Int32,
  header_name_bytes : Int32,
  header_value_bytes : Int32,
) -> FixedArray[Int32]? {
  if query_pairs < 0 ||
    query_units < 1 ||
    header_name_bytes < 1 ||
    header_value_bytes < 1 {
    return None
  }
  guard @client_local_host.installed_json_source_reader_profile(0, 0)
    is Some(profile) else {
    return None
  }
  Some([
    profile[20],
    profile[21],
    profile[3],
    profile[10],
    query_pairs,
    query_units,
    header_name_bytes,
    header_value_bytes,
  ])
}

///|
pub fn client_program_row_source_admit_get_read(
  wire : Bytes,
  cursor_present : Bool,
  cursor_parameter : String,
  limits : Array[Int32],
) -> Result[
  @client_row_source_host.RowSourceGetRead,
  @client_row_source_host.RowSourceGetReadIssue,
] {
  guard get_read_bridge_limits(limits) is Some(limits) else {
    return Err(@client_row_source_host.InvalidLimits)
  }
  @client_row_source_host.admit_row_source_get_read(
    wire,
    if cursor_present {
      Some(cursor_parameter)
    } else {
      None
    },
    limits,
  )
}

///|
#export_name("clientProgramRowSourceAdmitGetDefinition")
pub fn client_program_row_source_admit_get_definition(
  path : String,
  fixed : FixedArray[FixedArray[String]],
  cursor : String?,
  page_size_name : String?,
  page_size : Int32,
  header_name : String?,
  header_value : String,
  raw_limits : FixedArray[Int32],
) -> Result[
  @client_row_source_host.RowSourceGetRead,
  @client_row_source_host.RowSourceGetReadIssue,
] {
  guard get_read_bridge_limits(Array::from_fixed_array(raw_limits))
    is Some(limits) else {
    return Err(@client_row_source_host.InvalidLimits)
  }
  if fixed.length() > limits.max_query_pairs {
    return Err(@client_row_source_host.InvalidQuery)
  }
  let query = []
  for pair in fixed {
    guard pair.length() == 2 else {
      return Err(@client_row_source_host.InvalidQuery)
    }
    query.push((pair[0], pair[1]))
  }
  @client_row_source_host.admit_row_source_get_definition(
    path,
    query,
    cursor,
    page_size_name.map(name => (name, page_size)),
    header_name.map(name => (name, header_value)),
    limits,
  )
}

///|
#export_name("clientProgramRowSourceGetReadWire")
pub fn client_program_row_source_get_read_wire(
  read : @client_row_source_host.RowSourceGetRead,
) -> Result[String, @client_row_source_host.RowSourceGetReadIssue] {
  @client_row_source_host.row_source_get_read_original_wire(read)
}

///|
#export_name("clientProgramRowSourceGetReadPage")
pub fn client_program_row_source_get_read_page(
  read : @client_row_source_host.RowSourceGetRead,
  remaining_rows : Int32,
  page_hint : Int32,
  cursor_present : Bool,
  cursor : String,
) -> Result[
  @client_row_source_host.RowSourceGetPageRequest,
  @client_row_source_host.RowSourceGetReadIssue,
] {
  @client_row_source_host.row_source_get_read_page(
    read,
    remaining_rows,
    page_hint,
    if cursor_present {
      Some(cursor)
    } else {
      None
    },
  )
}

///|
pub fn client_program_row_source_get_page_frame(
  page : @client_row_source_host.RowSourceGetPageRequest,
) -> Result[
  (String, String, Array[Array[String]], Array[Array[String]]),
  @client_row_source_host.RowSourceGetReadIssue,
] {
  @client_row_source_host.row_source_get_page_frame(page)
}

///|
pub fn client_program_row_source_get_read_capacity(
  limits : Array[Int32],
) -> @execution.ExecutionCapacity? {
  guard get_read_bridge_limits(limits) is Some(limits) else { return None }
  @client_row_source_host.row_source_get_read_construction_capacity(limits)
}

///|
#export_name("clientProgramRowSourceGetDefinitionCapacity")
pub fn client_program_row_source_get_definition_capacity(
  raw_limits : FixedArray[Int32],
) -> @execution.ExecutionCapacity? {
  guard get_read_bridge_limits(Array::from_fixed_array(raw_limits))
    is Some(limits) else {
    return None
  }
  @client_row_source_host.row_source_get_definition_construction_capacity(
    limits,
  )
}

///|
#export_name("clientProgramRowSourceGetPageCapacity")
pub fn client_program_row_source_get_page_capacity(
  read : @client_row_source_host.RowSourceGetRead,
) -> @execution.ExecutionCapacity? {
  @client_row_source_host.row_source_get_page_construction_capacity(read)
}

///|
#export_name("clientProgramRowSourceGetReadIssueCode")
pub fn client_program_row_source_get_read_issue_code(
  issue : @client_row_source_host.RowSourceGetReadIssue,
) -> String {
  match issue {
    InvalidLimits => "InvalidLimits"
    InvalidRead => "InvalidRead"
    InvalidPath => "InvalidPath"
    InvalidQuery => "InvalidQuery"
    DuplicateParameter => "DuplicateParameter"
    InvalidPageSize => "InvalidPageSize"
    InvalidHeader => "InvalidHeader"
    InvalidCursor => "InvalidCursor"
    ForeignRead => "ForeignRead"
  }
}

///|
#export_name("clientProgramRowSourceGetReadMetadata")
pub fn client_program_row_source_get_read_metadata(
  read : @client_row_source_host.RowSourceGetRead,
) -> Result[
  (String, Bool, Int32, Int32, Int32),
  @client_row_source_host.RowSourceGetReadIssue,
] {
  @client_row_source_host.row_source_get_read_metadata(read)
}

///|
pub fn client_program_row_source_get_request_capacity(
  transport : @execution.ExecutionCapacity,
  pages : Array[@execution.ExecutionCapacity?],
) -> @execution.ExecutionCapacity? {
  let selected = []
  for page in pages {
    guard page is Some(page) else { return None }
    selected.push(page)
  }
  @client_row_source_host.row_source_get_request_construction_capacity(
    transport, selected,
  )
}

///|
#export_name("clientProgramLocalCsvPage")
pub fn client_program_local_csv_page__js(
  js_arg_0 : Bytes,
  js_arg_1 : FixedArray[String],
  js_arg_2 : FixedArray[Bool],
  js_arg_3 : FixedArray[String],
  js_arg_4 : Int32,
  js_arg_5 : Int32,
  js_arg_6 : Int32,
  js_arg_7 : Int32,
) -> Result[String, String] {
  let js_boundary_export_result = client_program_local_csv_page(
    js_arg_0,
    Array::from_fixed_array(js_arg_1),
    Array::from_fixed_array(js_arg_2),
    Array::from_fixed_array(js_arg_3),
    js_arg_4,
    js_arg_5,
    js_arg_6,
    js_arg_7,
  )
  js_boundary_export_result
}

///|
#export_name("clientProgramRowSourceProjectJsonPage")
pub fn client_program_row_source_project_json_page__js(
  js_arg_0 : Bytes,
  js_arg_1 : FixedArray[String],
  js_arg_2 : Bool,
  js_arg_3 : FixedArray[String],
  js_arg_4 : Int32,
  js_arg_5 : Int32,
  js_arg_6 : Int32,
  js_arg_7 : Int32,
  js_arg_8 : Int32,
) -> Result[
  @client_row_source_host.RowSourceJsonPage,
  @client_row_source_host.RowSourceJsonPageIssue,
] {
  let js_boundary_export_result = client_program_row_source_project_json_page(
    js_arg_0,
    Array::from_fixed_array(js_arg_1),
    js_arg_2,
    Array::from_fixed_array(js_arg_3),
    js_arg_4,
    js_arg_5,
    js_arg_6,
    js_arg_7,
    js_arg_8,
  )
  js_boundary_export_result
}

///|
#export_name("clientProgramRowSourceProjectTypedJsonPage")
pub fn client_program_row_source_project_typed_json_page__js(
  js_arg_0 : Bytes,
  js_arg_1 : FixedArray[String],
  js_arg_2 : Bool,
  js_arg_3 : FixedArray[String],
  js_arg_4 : Int32,
  js_arg_5 : Int32,
  js_arg_6 : Int32,
  js_arg_7 : Int32,
  js_arg_8 : Int32,
) -> Result[
  @client_row_source_host.RowSourceProjectedJsonPage,
  @client_row_source_host.RowSourceJsonPageIssue,
] {
  let js_boundary_export_result = client_program_row_source_project_typed_json_page(
    js_arg_0,
    Array::from_fixed_array(js_arg_1),
    js_arg_2,
    Array::from_fixed_array(js_arg_3),
    js_arg_4,
    js_arg_5,
    js_arg_6,
    js_arg_7,
    js_arg_8,
  )
  js_boundary_export_result
}

///|
#export_name("clientProgramRowSourceAdmitGetRead")
pub fn client_program_row_source_admit_get_read__js(
  js_arg_0 : Bytes,
  js_arg_1 : Bool,
  js_arg_2 : String,
  js_arg_3 : FixedArray[Int32],
) -> Result[
  @client_row_source_host.RowSourceGetRead,
  @client_row_source_host.RowSourceGetReadIssue,
] {
  let js_boundary_export_result = client_program_row_source_admit_get_read(
    js_arg_0,
    js_arg_1,
    js_arg_2,
    Array::from_fixed_array(js_arg_3),
  )
  js_boundary_export_result
}

///|
#export_name("clientProgramRowSourceGetPageFrame")
pub fn client_program_row_source_get_page_frame__js(
  js_arg_0 : @client_row_source_host.RowSourceGetPageRequest,
) -> Result[
  (
    String,
    String,
    FixedArray[FixedArray[String]],
    FixedArray[FixedArray[String]],
  ),
  @client_row_source_host.RowSourceGetReadIssue,
] {
  let js_boundary_export_result = client_program_row_source_get_page_frame(
    js_arg_0,
  )
  match js_boundary_export_result {
    Ok(js_boundary_success_0) =>
      Ok(
        {
          let (
            js_boundary_field_2,
            js_boundary_field_3,
            js_boundary_field_4,
            js_boundary_field_5,
          ) = js_boundary_success_0
          (
            js_boundary_field_2,
            js_boundary_field_3,
            {
              let js_boundary_collection_6 = js_boundary_field_4
              FixedArray::makei(js_boundary_collection_6.length(), js_boundary_index_7 => {
                FixedArray::from_array(
                  js_boundary_collection_6[js_boundary_index_7][:],
                )
              })
            },
            {
              let js_boundary_collection_8 = js_boundary_field_5
              FixedArray::makei(js_boundary_collection_8.length(), js_boundary_index_9 => {
                FixedArray::from_array(
                  js_boundary_collection_8[js_boundary_index_9][:],
                )
              })
            },
          )
        },
      )
    Err(js_boundary_error_1) => Err(js_boundary_error_1)
  }
}

///|
#export_name("clientProgramRowSourceGetReadCapacity")
pub fn client_program_row_source_get_read_capacity__js(
  js_arg_0 : FixedArray[Int32],
) -> @execution.ExecutionCapacity? {
  let js_boundary_export_result = client_program_row_source_get_read_capacity(
    Array::from_fixed_array(js_arg_0),
  )
  js_boundary_export_result
}

///|
#export_name("clientProgramRowSourceGetRequestCapacity")
pub fn client_program_row_source_get_request_capacity__js(
  js_arg_0 : @execution.ExecutionCapacity,
  js_arg_1 : FixedArray[@execution.ExecutionCapacity?],
) -> @execution.ExecutionCapacity? {
  let js_boundary_export_result = client_program_row_source_get_request_capacity(
    js_arg_0,
    Array::from_fixed_array(js_arg_1),
  )
  js_boundary_export_result
}
