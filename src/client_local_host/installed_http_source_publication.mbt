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

///|
pub(all) struct InstalledHttpProfilePublicationInput {
  connector_id : String
  principal : String
  profile : @decode.Cursor
  effect : Bool
  site : InstalledHttpSourceSite
  site_fields : @decode.ObjectView
}

///|
pub(all) struct InstalledHttpProfilePublicationRead {
  resource : String
  request : @http.Request
}

///|
/// Original occurrence identifiers issued by the Host for this publication.
pub(all) struct InstalledHttpProfilePublicationOccurrence {
  run_invocation_cid : String
  dispatch_request_cid : String
  occurrence : String
}

///|
pub(all) struct InstalledHttpProfilePublicationGeneration {
  declaration : @row_source_host.RowDeclaration
  mappings : Array[String]
  seal : (String?) -> Result[InstalledHttpSourcePublicationObservation, String]
}

///|
/// Provider projection of the observed resources and exact generation bytes.
/// The caller checks Account authority and owns each receipt and the file.
pub(all) struct InstalledHttpProfilePublication {
  connection : String
  revision : String
  command : InstalledHttpSourceCommandCredential?
  reads : FixedArray[InstalledHttpProfilePublicationRead]
  max_retained_response_bytes : Int64
  observe : (
    InstalledHttpProfilePublicationOccurrence,
    FixedArray[@http.Receipt],
  ) -> Result[InstalledHttpProfilePublicationGeneration, String]
}

///|
pub type InstalledHttpProfilePublisher = (InstalledHttpProfilePublicationInput) -> Result[
  InstalledHttpProfilePublication,
  String,
]

///|
pub(all) enum InstalledHttpPublication {
  Static(InstalledHttpSourcePublisher)
  Observed(InstalledHttpProfilePublisher)
}
