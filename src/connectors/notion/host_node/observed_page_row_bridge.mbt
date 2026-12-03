///|
#export_name("notionStartObservedPageReadRow")
pub fn notion_start_observed_page_read_row(
  binding : @catalog.NotionDataSourceReadContracts,
  page : @catalog.OriginalNotionPage,
  max_properties : Int32,
  max_identity_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  max_text_bytes : Int32,
  max_columns : Int32,
  max_work : Int32,
) -> Result[@catalog.NotionReadRow, @catalog.NotionReadRowIssue] {
  @catalog.start_notion_observed_page_read_row(
    binding,
    page,
    max_properties,
    max_identity_bytes,
    {
      values: { max_nodes, max_depth, max_text_bytes, },
      max_columns,
      max_work,
    },
  )
}

///|
#export_name("notionReadRowMatchesObservedPage")
pub fn notion_read_row_matches_observed_page(
  row : @catalog.NotionReadRow,
  binding : @catalog.NotionDataSourceReadContracts,
  page : @catalog.OriginalNotionPage,
) -> Bool {
  @catalog.notion_read_row_matches_observed_page(row, binding, page)
}

///|
#export_name("notionStartReadRowPropertyRequest")
pub fn notion_start_read_row_property_request(
  row : @catalog.NotionReadRow,
  column : Int32,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  max_data_sources : Int32,
  max_properties : Int32,
  max_identity_bytes : Int32,
  max_name_bytes : Int32,
  max_pages : Int32,
  max_items : Int32,
  max_total_bytes : Int32,
  max_total_nodes : Int32,
  max_total_text_bytes : Int32,
  max_cursor_bytes : Int32,
  max_work : Int32,
) -> Result[
  @catalog.NotionPropertyItemRequest,
  @catalog.NotionPropertyItemIssue,
] {
  @catalog.start_notion_read_row_property_item_request(row, column, {
    metadata: {
      max_bytes,
      max_nodes,
      max_depth,
      max_data_sources,
      max_properties,
      max_identity_bytes,
      max_name_bytes,
    },
    max_pages,
    max_items,
    max_total_bytes,
    max_total_nodes,
    max_total_text_bytes,
    max_cursor_bytes,
    max_work,
  })
}
