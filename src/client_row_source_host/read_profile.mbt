///|
/// Project the request/response identities from this original generated view.
/// This is installation DATA, not a capability, request or successful read.
pub fn row_declaration_keyed_read_schema_identities(
  declaration : RowDeclaration,
  source_ref : String,
) -> (String, String)? {
  keyed_read_view(declaration, source_ref).bind(pair => {
    keyed_read_schema_identities(pair.0, pair.1)
  })
}

///|
// Resolve the retained View and its wire together for sizing and decoding.
fn keyed_read_view(
  declaration : RowDeclaration,
  source_ref : String,
) -> (RowDeclaredView, String)? {
  for index, view in declaration.views {
    if view.source_ref == source_ref {
      return declaration.view_bodies.get(index).map(wire => (view, wire))
    }
  }
  None
}

///|
fn keyed_read_schema_identities(
  view : RowDeclaredView,
  wire : String,
) -> (String, String)? {
  let parsed = @json.parse(wire) catch { _ => return None }
  guard parsed is Object(root) &&
    root.get("acquisition") is Some(Object(acquisition)) &&
    acquisition.get("kind") == Some(Json::string("fetch")) &&
    acquisition.get("authority") == Some(Json::string("read_content")) &&
    acquisition.get("request_schema") is Some(Object(request)) &&
    request.get("cid") is Some(String(request_cid)) else {
    return None
  }
  Some((request_cid, view.carrier_schema_cid))
}
