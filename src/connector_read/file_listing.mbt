///|
/// The complete observed page. Its File Listing RowRun owns examined and
/// selected rows, ResourceRef admission, and the report used by keyed reads.
pub(all) struct FileListingPage {
  items : Array[Json]
  next_token : String?
}

///|
pub(all) enum FileListingHttpIssue {
  BodyLimit
  Rejected
  RepresentationUnsupported
  EnvelopeLimit
  InvalidJson(@source.ParseIssue)
  InvalidOriginal
  Projection(String)
  Transport
  RequestLimit
  RepeatedCursor
}

///|
/// Run a flat listing while returning the original charge to the selected
/// RowRun. The last admitted page is delivered before denying another request.
pub async fn[Payload, Charge] read_http_listing(
  request : @http.Request,
  max_requests : Int32,
  max_rows : Int64,
  exchange : async (@http.Request, ReadPosition, Int32) -> Result[
    (@http.Receipt, Charge),
    Unit,
  ] noraise,
  project : (Bytes, ReadPosition) -> Result[
    (Payload, Int32, String?),
    FileListingHttpIssue,
  ],
  receive : async (Payload, Charge) -> Result[Unit, Unit] noraise,
) -> Result[Unit, FileListingHttpIssue] noraise {
  let declared : ReadDeclaration[Payload, Charge, FileListingHttpIssue, Unit] = {
    next: position => {
      guard position.remaining_rows > 0L else { return Err(RequestLimit) }
      Ok(Some(request))
    },
    inspect: _ => Ok(()),
    exhausted: _ => false,
    keys: _ => None,
    accept: (receipt, _, position, _) => {
      let original = receipt.response
      if original.body.length() > request.max_response_bytes {
        return Err(BodyLimit)
      }
      guard @http.accepted_credential_http_status(
        original.accepted,
        () => original.status.to_double(),
        false,
      ) else {
        return Err(Rejected)
      }
      guard original.headers is ([] | [("content-encoding", "identity")]) else {
        return Err(RepresentationUnsupported)
      }
      project(original.body, position).map(projected => {
        let (payload, rows, token) = projected
        let next = match token {
          Some(value) => Cursor(value)
          None => Done
        }
        Rows(payload, rows, next, receipt.use_cid)
      })
    },
  }
  let result = read_with_evidence(
    declared,
    { max_requests, max_rows, },
    exchange,
    {
      current: () => Ok(()),
      consume: (payload, charge, _) => receive(payload, charge),
      observe: (_, _) => Err(()),
    },
    retain_accepted=false,
  )
  match result {
    Ok(_) => Ok(())
    Err({ issue: Provider(issue, _), .. }) => Err(issue)
    Err({ issue: Allowance(RepeatedCursor), .. }) => Err(RepeatedCursor)
    Err({ issue: Allowance(RequestLimit | RowLimit), .. }) => Err(RequestLimit)
    Err(_) => Err(Transport)
  }
}

///|
/// File Listing's existing receiver owns examined/selected counts and entry
/// admission. The shared sequence sees only completion and original cursors.
pub async fn[Charge] read_http_file_listing(
  request : @http.Request,
  exchange : async (@http.Request, String?, Int32) -> Result[
    (@http.Receipt, Charge),
    Unit,
  ] noraise,
  project : (@decode.Cursor) -> Result[FileListingPage, String],
  receive : async (Bytes, Charge) -> Result[Unit, Unit] noraise,
) -> Result[Unit, FileListingHttpIssue] noraise {
  read_http_listing(
    request,
    2147483647,
    1L,
    (request, position, ordinal) => exchange(request, position.cursor, ordinal),
    (body, position) => {
      let bytes = body.length()
      let node = match
        @source.parse_json_bytes_preserving(body, {
          max_input_bytes: bytes,
          max_nodes: bytes,
          max_depth: bytes,
        }) {
        Ok(node) => node
        Err(error) => return Err(InvalidJson(error.issue))
      }
      let document = match
        @decode.admit(node, {
          max_nodes: bytes,
          max_depth: bytes,
          max_string_bytes: bytes,
          max_total_string_bytes: bytes,
        }) {
        Ok(document) => document
        Err(_) => return Err(InvalidOriginal)
      }
      project(document)
      .map_err(reason => Projection(reason))
      .bind(page => {
        let wire = file_listing_page_wire(page, position.cursor)
        if wire.length() > request.max_response_bytes {
          Err(EnvelopeLimit)
        } else {
          Ok((wire, 0, page.next_token))
        }
      })
    },
    receive,
  )
}

///|
pub fn file_listing_page_wire(
  page : FileListingPage,
  request : String?,
) -> Bytes {
  let body : Json = {
    "items": Json::array(page.items),
    "request_token": request.map_or(Json::null(), Json::string),
    "next_token": page.next_token.map_or(Json::null(), Json::string),
  }
  @utf8.encode(body.stringify())
}
