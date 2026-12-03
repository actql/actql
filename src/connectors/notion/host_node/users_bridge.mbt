///|
#export_name("notionProjectUserList")
pub fn notion_project_user_list(
  body : Bytes,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  max_rows : Int32,
  max_cursor_bytes : Int32,
  max_identity_bytes : Int32,
  max_value_nodes : Int32,
  max_value_text_bytes : Int32,
) -> Result[@catalog.NotionUserListPage, @catalog.NotionUserListIssue] {
  @catalog.project_notion_user_list(body, {
    max_bytes,
    max_nodes,
    max_depth,
    max_rows,
    max_cursor_bytes,
    max_identity_bytes,
    max_value_nodes,
    max_value_text_bytes,
  })
}

///|
pub fn notion_user_list_rows_wire(
  page : @catalog.NotionUserListPage,
  names : Array[String],
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[String, @catalog.NotionUserListIssue] {
  @catalog.notion_user_list_rows_wire(
    page, names, max_bytes, max_nodes, max_depth,
  )
}

///|
#export_name("notionUserListMetadataJson")
pub fn notion_user_list_metadata_json(
  page : @catalog.NotionUserListPage,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[String, @catalog.NotionUserListIssue] {
  @catalog.notion_user_list_metadata_wire(page, max_bytes, max_nodes, max_depth)
}

///|
/// Project the checked tuple explicitly so the caller never interprets a
/// compiler-specific Option layout.
#export_name("notionUserListMetadata")
pub fn notion_user_list_metadata(
  page : @catalog.NotionUserListPage,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[(Int32, Bool, String), @catalog.NotionUserListIssue] {
  @catalog.notion_user_list_checked_metadata(
    page, max_bytes, max_nodes, max_depth,
  ).map(metadata => {
    let (rows, next) = metadata
    match next {
      Some(cursor) => (rows, true, cursor)
      None => (rows, false, "")
    }
  })
}

///|
pub fn notion_user_list_column_names() -> Array[String] {
  @catalog.notion_user_list_column_names()
}

///|
#export_name("notionUserListSchemaWire")
pub fn notion_user_list_schema_wire(
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[String, @catalog.NotionUserListIssue] {
  @catalog.notion_user_list_schema_wire(max_bytes, max_nodes, max_depth)
}

///|
pub fn notion_user_list_ids(
  page : @catalog.NotionUserListPage,
) -> Array[String] {
  @catalog.notion_user_list_ids(page)
}

///|
#export_name("notionUserListPrepareIdentityProgress")
pub fn notion_user_list_prepare_identity_progress(
  max_rows : Int32,
) -> Result[
  @catalog.NotionUserListIdentityProgress,
  @catalog.NotionUserListIssue,
] {
  @catalog.prepare_notion_user_list_identity_progress(max_rows)
}

///|
#export_name("notionUserListTrackPageIdentities")
pub fn notion_user_list_track_page_identities(
  progress : @catalog.NotionUserListIdentityProgress,
  page : @catalog.NotionUserListPage,
) -> Result[Unit, String] {
  @catalog.track_notion_user_list_page_identities(progress, page).map_err(issue => {
    match issue {
      DuplicateUser => "NotionUserListDuplicateUser"
      BudgetExceeded => "NotionUserListRowLimit"
      _ => "NotionUserListIdentityRuntimeMismatch"
    }
  })
}

///|
#export_name("notionUserListRelationFactsWire")
pub fn notion_user_list_relation_facts_wire() -> String {
  @catalog.notion_user_list_facts_wire()
}

///|
#export_name("notionUserListRowsWire")
pub fn notion_user_list_rows_wire__js(
  js_arg_0 : @catalog.NotionUserListPage,
  js_arg_1 : FixedArray[String],
  js_arg_2 : Int32,
  js_arg_3 : Int32,
  js_arg_4 : Int32,
) -> Result[String, @catalog.NotionUserListIssue] {
  let js_boundary_export_result = notion_user_list_rows_wire(
    js_arg_0,
    Array::from_fixed_array(js_arg_1),
    js_arg_2,
    js_arg_3,
    js_arg_4,
  )
  js_boundary_export_result
}

///|
#export_name("notionUserListColumnNames")
pub fn notion_user_list_column_names__js() -> FixedArray[String] {
  let js_boundary_export_result = notion_user_list_column_names()
  FixedArray::from_array(js_boundary_export_result[:])
}

///|
#export_name("notionUserListIds")
pub fn notion_user_list_ids__js(
  js_arg_0 : @catalog.NotionUserListPage,
) -> FixedArray[String] {
  let js_boundary_export_result = notion_user_list_ids(js_arg_0)
  FixedArray::from_array(js_boundary_export_result[:])
}
