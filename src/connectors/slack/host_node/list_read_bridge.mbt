///|
priv enum SlackListPhase {
  AwaitingIdentity
  Ready(String?)
  Finished
}

///|
pub struct SlackListRead {
  priv definition : @catalog.SlackListDefinition
  priv sequence : @read_sequence.ReadSequence
  priv ids : Map[String, Bool]
  priv max_page_size : Int32
  priv mut next_size : Int32
  priv mut phase : SlackListPhase
}

///|
fn slack_list_refusal_code(
  read : SlackListRead,
  refusal : @read_sequence.Refusal,
) -> String {
  let suffix = match refusal {
    RequestLimit => "PageLimit"
    RowLimit => "RowLimit"
    RepeatedCursor => "RepeatedCursor"
  }
  read.definition.error_prefix + suffix
}

///|
#export_name("slackListDeclarations")
pub fn slack_list_declarations() -> FixedArray[FixedArray[String]] {
  FixedArray::from_array(
    @catalog.slack_list_definitions().map(definition => {
      [
        definition.spec.resource,
        definition.resource_kind,
        definition.spec.request.operation,
        definition.target_version,
      ]
    }),
  )
}

///|
#export_name("slackListColumnNames")
pub fn slack_list_column_names(
  resource : String,
) -> Result[FixedArray[String], @list.ListIssue] {
  @catalog.slack_list_definition(resource).map(definition => {
    FixedArray::from_array(@list.column_names(definition.spec))
  })
}

///|
#export_name("slackListSchemaWire")
pub fn slack_list_schema_wire(
  resource : String,
  bytes : Int32,
  nodes : Int32,
  depth : Int32,
) -> Result[String, @list.ListIssue] {
  @catalog.slack_list_definition(resource).bind(definition => {
    @list.schema_wire(definition.spec, bytes, nodes, depth)
  })
}

///|
#export_name("slackListRelationFactsWire")
pub fn slack_list_relation_facts_wire(
  resource : String,
) -> Result[String, @list.ListIssue] {
  @catalog.slack_list_definition(resource).map(definition => {
    @list.facts_wire(definition.spec)
  })
}

///|
#export_name("slackStartListRead")
pub fn slack_start_list_read(
  resource : String,
  max_pages : Int32,
  max_rows : Int32,
  page_size : Int32,
) -> Result[SlackListRead, @list.ListIssue] {
  @catalog.slack_list_definition(resource).map(definition => {
    // Reserve one workspace identity request before listing.
    let sequence = @read_sequence.start({
      max_requests: max_pages + 1,
      max_rows: max_rows.to_int64(),
    })
    {
      definition,
      sequence,
      ids: Map([]),
      max_page_size: page_size,
      next_size: @cmp.minimum(max_rows, page_size),
      phase: AwaitingIdentity,
    }
  })
}

///|
#export_name("slackSpendListRequest")
pub fn slack_spend_list_request(read : SlackListRead) -> Result[Unit, String] {
  read.sequence
  .spend_requests()
  .map(_ => ())
  .map_err(reason => slack_list_refusal_code(read, reason))
}

///|
fn slack_list_request_size(read : SlackListRead) -> Result[Int32, String] {
  if read.next_size == 0 {
    Err(slack_list_refusal_code(read, RowLimit))
  } else {
    Ok(read.next_size)
  }
}

///|
#export_name("slackPlanFirstListRequest")
pub fn slack_plan_first_list_request(
  read : SlackListRead,
) -> Result[Unit, String] {
  guard read.phase is AwaitingIdentity else {
    return Err("InvalidInstalledSlackRead")
  }
  slack_list_request_size(read).bind(_ => {
    slack_spend_list_request(read).map(_ => read.phase = Ready(None))
  })
}

///|
fn slack_list_request(
  read : SlackListRead,
  size : Int32,
  cursor : String?,
) -> (String, String, FixedArray[FixedArray[String]]) {
  let request = read.definition.spec.request
  (
    request.operation,
    request.path,
    FixedArray::from_array(
      @list.request_query(request, size, cursor).map(pair => [pair.0, pair.1]),
    ),
  )
}

///|
#export_name("slackNextListRequest")
pub fn slack_next_list_request(
  read : SlackListRead,
) -> Result[(String, String, FixedArray[FixedArray[String]]), String] {
  guard read.phase is Ready(cursor) else {
    return Err("InvalidInstalledSlackRead")
  }
  slack_list_request_size(read).map(size => {
    slack_list_request(read, size, cursor)
  })
}

///|
#export_name("slackReadListPage")
pub fn slack_read_list_page(
  read : SlackListRead,
  body : Bytes,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  max_rows : Int32,
  max_cursor_bytes : Int32,
  max_value_nodes : Int32,
  max_value_text_bytes : Int32,
) -> Result[
  (@catalog.SlackListPage, String?, FixedArray[String]),
  (String, @list.ListIssue?),
] {
  @catalog.project_slack_list(read.definition, body, {
    max_bytes,
    max_nodes,
    max_depth,
    max_rows,
    max_cursor_bytes,
    max_value_nodes,
    max_value_text_bytes,
  })
  .map_err(issue => {
    let (code, cause) = @list.public_failure(
      read.definition.spec,
      issue,
      "MoonBitHostFailure",
    )
    (code, Some(cause))
  })
  .bind(page => {
    slack_accept_list_page(read, page)
    .map(accepted => {
      let (next, ids) = accepted
      read.phase = match next {
        Some(_) => Ready(next)
        None => Finished
      }
      (page, next, ids)
    })
    .map_err(code => (code, None))
  })
}

///|
#external
pub type SlackHttpStatus

///|
extern "js" fn slack_http_status_number(status : SlackHttpStatus) -> Double =
  #|status => typeof status === "number" ? status : NaN

///|
#export_name("slackSourceStatusAccepted")
pub fn slack_source_status_accepted(
  accepted : Bool,
  status : () -> SlackHttpStatus,
) -> Bool {
  @http.accepted_credential_http_status(
    accepted,
    () => slack_http_status_number(status()),
    false,
  )
}

///|
#export_name("slackListPageRowCount")
pub fn slack_list_page_row_count(page : @catalog.SlackListPage) -> Int32 {
  @list.row_count(page.data)
}

///|
#export_name("slackListRowsWire")
pub fn slack_list_rows_wire(
  page : @catalog.SlackListPage,
  names : FixedArray[String],
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[String, @list.ListIssue] {
  @list.rows_wire(page.data, names[:], max_bytes, max_nodes, max_depth)
}

///|
fn slack_accept_list_page(
  read : SlackListRead,
  page : @catalog.SlackListPage,
) -> Result[(String?, FixedArray[String]), String] {
  let step = @list.accept_page(read.sequence, page.data)
  if step is Refused(RowLimit) {
    return Err(slack_list_refusal_code(read, RowLimit))
  }
  // Duplicate IDs precede cursor and request refusals in Slack's public errors.
  let ids = @list.page_keys(page.data)
  for id in ids {
    if read.ids.contains(id) {
      return Err(read.definition.duplicate_error)
    }
    read.ids[id] = true
  }
  match step {
    Finished => Ok((None, FixedArray::from_array(ids.to_owned())))
    Refused(reason) => Err(slack_list_refusal_code(read, reason))
    Continue(cursor~, remaining_rows~) =>
      // Deliver a continuing page only if there is room for another request.
      slack_spend_list_request(read).map(_ => {
        read.next_size = @cmp.minimum(
          remaining_rows,
          read.max_page_size.to_int64(),
        ).to_int()
        (Some(cursor), FixedArray::from_array(ids.to_owned()))
      })
  }
}
