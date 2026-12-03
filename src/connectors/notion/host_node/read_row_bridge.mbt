///|
#export_name("notionStartReadRow")
pub fn notion_start_read_row(
  binding : @catalog.NotionDataSourceReadContracts,
  page : @catalog.OriginalNotionQueryPage,
  row : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  max_text_bytes : Int32,
  max_columns : Int32,
  max_work : Int32,
) -> Result[@catalog.NotionReadRow, @catalog.NotionReadRowIssue] {
  @catalog.start_notion_read_row(binding, page, row, {
    values: { max_nodes, max_depth, max_text_bytes, },
    max_columns,
    max_work,
  })
}

///|
#export_name("notionCompleteReadRowProperty")
pub fn notion_complete_read_row_property(
  row : @catalog.NotionReadRow,
  column : Int32,
  page : @catalog.NotionPropertyItemPage,
) -> Result[Unit, @catalog.NotionReadRowIssue] {
  @catalog.complete_notion_read_row_property(row, column, page)
}

///|
#export_name("notionReadRowPendingJson")
pub fn notion_read_row_pending_json(
  row : @catalog.NotionReadRow,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[String, @catalog.NotionReadRowIssue] {
  @catalog.notion_read_row_pending_wire(row, max_bytes, max_nodes, max_depth)
}

///|
#export_name("notionReadRowJson")
pub fn notion_read_row_json(
  row : @catalog.NotionReadRow,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[String, @catalog.NotionReadRowIssue] {
  @catalog.notion_read_row_wire(row, max_bytes, max_nodes, max_depth)
}

///|
pub fn notion_read_page_rows_json(
  binding : @catalog.NotionDataSourceReadContracts,
  page : @catalog.OriginalNotionQueryPage,
  rows : Array[@catalog.NotionReadRow],
  max_value_nodes : Int32,
  max_value_depth : Int32,
  max_value_text : Int32,
  max_work : Int32,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[String, @catalog.NotionReadRowIssue] {
  @catalog.notion_read_page_rows_wire(
    binding,
    page,
    rows,
    {
      max_nodes: max_value_nodes,
      max_depth: max_value_depth,
      max_text_bytes: max_value_text,
    },
    max_work,
    max_bytes,
    max_nodes,
    max_depth,
  )
}

///|
#export_name("notionReadPageRowsJson")
pub fn notion_read_page_rows_json__js(
  js_arg_0 : @catalog.NotionDataSourceReadContracts,
  js_arg_1 : @catalog.OriginalNotionQueryPage,
  js_arg_2 : FixedArray[@catalog.NotionReadRow],
  js_arg_3 : Int32,
  js_arg_4 : Int32,
  js_arg_5 : Int32,
  js_arg_6 : Int32,
  js_arg_7 : Int32,
  js_arg_8 : Int32,
  js_arg_9 : Int32,
) -> Result[String, @catalog.NotionReadRowIssue] {
  let js_boundary_export_result = notion_read_page_rows_json(
    js_arg_0,
    js_arg_1,
    Array::from_fixed_array(js_arg_2),
    js_arg_3,
    js_arg_4,
    js_arg_5,
    js_arg_6,
    js_arg_7,
    js_arg_8,
    js_arg_9,
  )
  js_boundary_export_result
}
