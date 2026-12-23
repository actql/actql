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
  max_response_bytes : Int32,
) -> Result[@http.Request, @local.InstalledHttpSourceCodecIssue] {
  guard @http.credential_query_target(path, query, max_target_bytes)
    is Some(target) else {
    return Err(InvalidResponse)
  }
  Ok({
    operation,
    verb: Get,
    path: target.text(),
    headers: [("accept", "application/json")],
    response_headers: [],
    body: b"",
    max_request_bytes: 0,
    max_response_bytes,
  })
}

///|
fn gmail_read_status(
  response : @http.Response,
) -> Result[Unit, @local.InstalledHttpSourceCodecIssue] {
  if @http.accepted_credential_http_status(
      response.accepted,
      () => response.status.to_double(),
      false,
    ) {
    Ok(())
  } else {
    Err(HttpStatus(response.status))
  }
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
        limits.max_bytes,
      )
    },
    response_capacity: None,
    consume: (_, response, _) => {
      gmail_read_status(response).bind(_ => {
        @catalog.project_gmail_label_list(response.body, limits)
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
      })
    },
  }
}

///|
fn gmail_thread_metadata_request(
  collection : String,
  id : String,
  max_target_bytes : Int32,
  max_response_bytes : Int32,
) -> Result[@http.Request, @local.InstalledHttpSourceCodecIssue] {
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
    max_response_bytes,
  )
}

///|
fn gmail_threads_codec(
  collection : String,
  columns : Array[String],
  page_size : Int32,
  list : @catalog.GmailThreadListLimits,
  detail : @catalog.GmailThreadLimits,
  wire : GmailSourceProjectionLimits,
) -> @local.InstalledHttpSourceCodec[@local.InstalledHttpSourceCodecIssue] {
  let metadata_request = id => {
    gmail_thread_metadata_request(
      collection,
      id,
      wire.target_bytes,
      detail.max_bytes,
    )
  }
  {
    request: (cursor, _) => {
      let query = [
        ("maxResults", page_size.to_string()),
        (
          "fields", "threads(id,snippet,historyId),nextPageToken,resultSizeEstimate",
        ),
      ]
      if cursor is Some(value) {
        query.push(("pageToken", value))
      }
      gmail_source_request(
        thread_list_operation,
        collection,
        query[:],
        wire.target_bytes,
        list.max_bytes,
      )
    },
    response_capacity: None,
    consume: (request, response, remaining) => {
      gmail_read_status(response).bind(_ => {
        if request.operation == thread_list_operation {
          let page = match
            @catalog.project_gmail_thread_list(response.body, list) {
            Ok(page) => page
            Err(BudgetExceeded) => return Err(ResponseCapacity)
            Err(_) => return Err(InvalidResponse)
          }
          let count = @catalog.gmail_thread_list_count(page)
          if count.to_int64() > remaining {
            return Err(ResponseCapacity)
          }
          let requests : Array[@reader.ReadFollowup] = []
          for index in 0..<count {
            let id = @catalog.gmail_thread_list_id_at(page, index).unwrap()
            match metadata_request(id) {
              Ok(request) => requests.push({ request, key: id, })
              Err(issue) => return Err(issue)
            }
          }
          Ok(
            @local.InstalledHttpSourceProjection::Followups({
              requests: FixedArray::from_array(requests),
              after: match @catalog.gmail_thread_list_next_page_token(page) {
                Some(value) => Cursor(value)
                None => Done
              },
            }),
          )
        } else if request.operation == thread_read_operation {
          @catalog.project_gmail_thread_metadata_row(
            response.body,
            detail,
            id => {
              match metadata_request(id) {
                Ok(expected) => expected.path == request.path
                Err(_) => false
              }
            },
            columns[:],
            wire.wire_bytes,
            wire.wire_nodes,
            wire.wire_depth,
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
      })
    },
  }
}
