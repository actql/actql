///|
let label_list_operation = "gmail:labels:list"

///|
let thread_list_operation = "gmail:threads:list"

///|
let thread_read_operation = "gmail:threads:get"

///|
priv struct GmailSourceProjectionLimits {
  target_bytes : Int32
  wire_bytes : Int32
  wire_nodes : Int32
  wire_depth : Int32
}

///|
fn gmail_source_request(
  operation : String,
  path : String,
  query : ArrayView[(String, String)],
  max_target_bytes : Int32,
) -> Result[
  @local.InstalledHttpSourceRequest,
  @local.InstalledHttpSourceCodecIssue,
] {
  guard @http.credential_query_target(path, query, max_target_bytes)
    is Some(target) else {
    return Err(InvalidResponse)
  }
  Ok({ operation, path: target.text(), body: b"", })
}

///|
fn gmail_labels_codec(
  path : String,
  columns : Array[String],
  limits : @catalog.GmailLabelListLimits,
  wire : GmailSourceProjectionLimits,
) -> @local.InstalledHttpSourceCodec[@local.InstalledHttpSourceCodecIssue] {
  {
    request: (_, _) => {
      let query = [("fields", "labels(id,name,type)")]
      gmail_source_request(
        label_list_operation,
        path,
        query[:],
        wire.target_bytes,
      )
    },
    response_capacity: None,
    consume: (_, reply, _) => {
      gmail_labels_page(reply.body(), columns, limits, wire)
    },
  }
}

///|
fn gmail_labels_page(
  body : Bytes,
  columns : Array[String],
  limits : @catalog.GmailLabelListLimits,
  wire : GmailSourceProjectionLimits,
) -> Result[
  @local.InstalledHttpSourceProjection,
  @local.InstalledHttpSourceCodecIssue,
] {
  @catalog.project_gmail_label_list(body, limits)
  .bind(page => {
    @catalog.gmail_label_list_rows_wire_view(
      page,
      columns[:],
      wire.wire_bytes,
      wire.wire_nodes,
      wire.wire_depth,
    ).map(rows_wire => {
      @local.InstalledHttpSourceProjection::Rows({
        rows_wire,
        row_count: @catalog.gmail_label_list_row_count(page),
        row_keys: @catalog.gmail_label_list_ids(page),
        position: Done,
      })
    })
  })
  .map_err(issue => {
    match issue {
      BudgetExceeded => ResponseCapacity
      _ => InvalidResponse
    }
  })
}

///|
fn gmail_thread_metadata_request(
  collection : String,
  id : String,
  max_target_bytes : Int32,
) -> Result[
  @local.InstalledHttpSourceRequest,
  @local.InstalledHttpSourceCodecIssue,
] {
  guard !id.is_empty() &&
    id != "." &&
    id != ".." &&
    @http.encode_async_query_component(id, max_target_bytes) is Some(component) else {
    return Err(InvalidResponse)
  }
  let query = [
    ("format", "metadata"),
    ("metadataHeaders", "Subject"),
    ("metadataHeaders", "Date"),
    (
      "fields", "id,messages(id,threadId,labelIds,internalDate,payload(headers(name,value)))",
    ),
  ]
  gmail_source_request(
    thread_read_operation,
    collection + "/" + component,
    query[:],
    max_target_bytes,
  )
}

///|
priv struct GmailThreadRead {
  collection : String
  columns : Array[String]
  page_size : Int32
  list : @catalog.GmailThreadListLimits
  detail : @catalog.GmailThreadLimits
  wire : GmailSourceProjectionLimits
}

///|
fn GmailThreadRead::metadata_request(
  self : Self,
  id : String,
) -> Result[
  @local.InstalledHttpSourceRequest,
  @local.InstalledHttpSourceCodecIssue,
] {
  gmail_thread_metadata_request(self.collection, id, self.wire.target_bytes)
}

///|
fn GmailThreadRead::request(
  self : Self,
  cursor : String?,
) -> Result[
  @local.InstalledHttpSourceRequest,
  @local.InstalledHttpSourceCodecIssue,
] {
  let query = [
    ("maxResults", self.page_size.to_string()),
    ("fields", "threads(id,snippet,historyId),nextPageToken,resultSizeEstimate"),
  ]
  if cursor is Some(value) {
    query.push(("pageToken", value))
  }
  gmail_source_request(
    thread_list_operation,
    self.collection,
    query[:],
    self.wire.target_bytes,
  )
}

///|
fn GmailThreadRead::decode_body(
  self : Self,
  request : @local.InstalledHttpSourceRequest,
  body : Bytes,
  remaining : Int64,
) -> Result[
  @local.InstalledHttpSourceProjection,
  @local.InstalledHttpSourceCodecIssue,
] {
  if request.operation == thread_list_operation {
    let page = match @catalog.project_gmail_thread_list(body, self.list) {
      Ok(page) => page
      Err(BudgetExceeded) => return Err(ResponseCapacity)
      Err(_) => return Err(InvalidResponse)
    }
    let count = @catalog.gmail_thread_list_count(page)
    if count.to_int64() > remaining {
      return Err(ResponseCapacity)
    }
    let requests : Array[@local.InstalledHttpSourceFollowup] = []
    for index in 0..<count {
      let id = @catalog.gmail_thread_list_id_at(page, index).unwrap()
      match self.metadata_request(id) {
        Ok(request) => requests.push({ request, key: id, })
        Err(issue) => return Err(issue)
      }
    }
    Ok(
      @local.InstalledHttpSourceProjection::Followups(
        FixedArray::from_array(requests),
        match @catalog.gmail_thread_list_next_page_token(page) {
          Some(value) => Cursor(value)
          None => Done
        },
      ),
    )
  } else if request.operation == thread_read_operation {
    @catalog.project_gmail_thread_metadata_row(
      body,
      self.detail,
      id => {
        match self.metadata_request(id) {
          Ok(expected) => expected.path == request.path
          Err(_) => false
        }
      },
      self.columns[:],
      self.wire.wire_bytes,
      self.wire.wire_nodes,
      self.wire.wire_depth,
    )
    .map(row => {
      @local.InstalledHttpSourceProjection::Rows({
        rows_wire: row.rows_wire,
        row_count: 1,
        row_keys: [row.id],
        position: Done,
      })
    })
    .map_err(issue => {
      match issue {
        BudgetExceeded => ResponseCapacity
        _ => InvalidResponse
      }
    })
  } else {
    Err(InvalidResponse)
  }
}

///|
fn GmailThreadRead::codec(
  self : Self,
) -> @local.InstalledHttpSourceCodec[@local.InstalledHttpSourceCodecIssue] {
  {
    request: (cursor, _) => self.request(cursor),
    response_capacity: None,
    consume: (request, reply, remaining) => {
      self.decode_body(request, reply.body(), remaining)
    },
  }
}
