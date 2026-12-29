///|
/// The installed acquisition contribution of a connector CapabilityBundle.
/// The Host supplies the admitted request and owns its reservation, progress
/// and return. A connector describes its source and delivers the corresponding
/// physical response. The response type can carry pages or an admitted
/// resident input without imposing an HTTP transport on the connector.
pub(all) struct InstalledSource[Profile, Request, Response, KeyedRequest, KeyedResponse, Collection] {
  collections : Array[Collection]
  describe : (String) -> Profile?
  read : async (Request) -> Response noraise
  read_keyed : async (KeyedRequest) -> KeyedResponse noraise
}
