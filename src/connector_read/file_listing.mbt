///|
/// The complete observed page. Its File Listing RowRun owns examined and
/// selected rows, ResourceRef admission, and the report used by keyed reads.
pub(all) struct FileListingPage {
  items : Array[Json]
  next_token : String?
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
