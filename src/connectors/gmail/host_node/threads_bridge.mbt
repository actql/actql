///|
#export_name("gmailPrepareThreadRead")
pub fn gmail_prepare_thread_read(
  mailbox : String,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  max_page_rows : Int32,
  max_id_bytes : Int32,
  max_token_bytes : Int32,
  max_messages : Int32,
  max_labels : Int32,
  max_headers : Int32,
  max_header_units : Int32,
  max_comment_depth : Int32,
  max_value_nodes : Int32,
  max_value_text_bytes : Int32,
  max_pages : Int32,
  max_threads : Int32,
) -> Result[@catalog.GmailThreadRead, @catalog.GmailThreadReadIssue] {
  @catalog.prepare_gmail_thread_read(
    mailbox,
    {
      max_bytes,
      max_nodes,
      max_depth,
      max_rows: max_page_rows,
      max_id_bytes,
      max_token_bytes,
    },
    {
      max_bytes,
      max_nodes,
      max_depth,
      max_messages,
      max_labels,
      max_headers,
      max_header_units,
      max_comment_depth,
      max_value_nodes,
      max_value_text_bytes,
    },
    max_pages,
    max_threads,
  )
}

///|
#export_name("gmailThreadRequestMatches")
pub fn gmail_thread_request_matches(
  read : @catalog.GmailThreadRead,
  request : @catalog.GmailThreadRequest,
) -> Bool {
  @catalog.gmail_thread_request_matches(read, request)
}

///|
#export_name("gmailCloseThreadRead")
pub fn gmail_close_thread_read(read : @catalog.GmailThreadRead) -> Unit {
  @catalog.close_gmail_thread_read(read)
}

///|
#export_name("gmailThreadSchemaWire")
pub fn gmail_thread_schema_wire(
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[String, @catalog.GmailThreadIssue] {
  @catalog.gmail_thread_schema_wire(max_bytes, max_nodes, max_depth)
}

///|
#export_name("gmailThreadColumnNames")
pub fn gmail_thread_column_names() -> FixedArray[String] {
  FixedArray::from_array(@catalog.gmail_thread_column_names())
}

///|
#export_name("gmailThreadRelationFactsWire")
pub fn gmail_thread_relation_facts_wire() -> String {
  @catalog.gmail_thread_facts_wire()
}
