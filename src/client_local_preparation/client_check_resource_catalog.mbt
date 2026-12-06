///|
/// The Host supplies these only after a current read disclosure decision.
pub(all) struct ClientCheckResourceAccess {
  source_ref : String
  name : String
  catalog : @environment.InstalledResourceCatalogReader?
}

///|
pub(all) struct ClientCheckResourceAlias {
  source_ref : String
  view_cid : String
}

///|
priv struct ClientCheckResourceView {
  catalog_cid : String
  schema : @schema.Schema
}

///|
// Matches the alias limit at published Environment admission in
// client_source_publication/publication.mbt.
let max_published_source_aliases = 1024

///|
/// Use the already-admitted output contracts, visiting each view at most
/// once per Check. The inputs are bounded by the installed publication.
pub fn client_check_resource_aliases(
  environment : @checked.CheckEnvironment,
  prepared : @publication.PreparedPublishedQueryEnvironment,
  aliases : Array[ClientCheckResourceAlias],
  accesses : Array[ClientCheckResourceAccess],
) -> Array[Int32]? {
  guard @publication.prepared_published_query_catalog(prepared, environment)
    is Ok(catalog) &&
    aliases.length() <= max_published_source_aliases else {
    return None
  }
  let authorized : Map[String, Array[ClientCheckResourceAccess]] = Map([])
  for access in accesses {
    match authorized.get(access.source_ref) {
      Some(reads) => reads.push(access)
      None => authorized[access.source_ref] = [access]
    }
  }
  let views : Map[String, ClientCheckResourceView?] = Map([])
  for entry in aliases {
    if authorized.get(entry.source_ref) is Some(reads) &&
      reads.any(access => access.catalog is Some(_)) {
      views[entry.view_cid] = None
    }
  }
  if !views.is_empty() {
    let contracts = @checked.source_catalog_contracts(catalog)
    let carriers = @environment.source_request_carriers(contracts)
    let (_, _, count) = @environment.source_request_usage(contracts)
    for index in 0..<count {
      let view = @environment.source_request_at(contracts, index).unwrap()
      let view_member = @environment.source_request_member(view)
      guard @decode.open_object(@environment.member_body(view_member))
        is Ok(body) &&
        @decode.lookup(body, "contract_cid") is Some(cid) &&
        @decode.text(cid) is Ok(cid) &&
        views.contains(cid) &&
        @environment.source_view_carrier(carriers, view_member) is Some(output) &&
        @carrier.relation_rows(
          @environment.carrier_schema_value(
            @environment.source_view_carrier_schema(output),
          ),
        )
        is Some(rows) &&
        @carrier.complete_schema(rows) is Some(schema) else {
        continue
      }
      let (_, _, catalog_cid) = @environment.catalog_identity(
        @environment.reference_catalog(
          @environment.source_request_reference(view),
        ),
      )
      views[cid] = Some({ catalog_cid, schema, })
    }
  }
  let visible = []
  for index, entry in aliases {
    guard authorized.get(entry.source_ref) is Some(reads) else { continue }
    let view = views.get(entry.view_cid)
    if reads.any(access => {
        match access.catalog {
          None => true
          Some(reader) =>
            view is Some(Some(view)) &&
            reader.check_view(view.catalog_cid, access.name, view.schema)
            is Some(_)
        }
      }) {
      visible.push(index)
    }
  }
  Some(visible)
}
