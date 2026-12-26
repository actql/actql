///|
/// A connector describes the metadata exchange and interprets its response.
/// The Host owns the Site, Account decision and publication destination.
pub(all) struct InstalledHttpSourcePublication {
  connection : String
  resource : String
  revision : String
  views : String
  request : @http.Request
  observe : (String, @http.Response) -> Result[
    InstalledHttpSourcePublicationObservation,
    String,
  ]
}

///|
pub(all) struct InstalledHttpSourcePublicationObservation {
  original : Bytes
  document : Json
}

///|
pub type InstalledHttpSourcePublisher = (String, String, @decode.Cursor) -> Result[
  InstalledHttpSourcePublication,
  String,
]
