///|
/// Borrow observed metadata for a view already selected by the installed
/// publication and disclosed by the Host's current read decision. The static
/// Catalog and schema come from the same retained Check preparation.
pub fn client_check_resource_catalog(
  environment : @checked.CheckEnvironment,
  prepared : @publication.PreparedPublishedQueryEnvironment,
  view_cid : String,
  name : String,
  lookup : (String, String) -> @environment.ResourceCatalogMetadata?,
) -> @environment.ResourceCatalogMetadata? {
  guard @publication.prepared_published_query_catalog(prepared, environment)
    is Ok(catalog) else {
    return None
  }
  let contracts = @checked.source_catalog_contracts(catalog)
  let carriers = @environment.source_request_carriers(contracts)
  let (_, _, views) = @environment.source_request_usage(contracts)
  for index in 0..<views {
    let view = @environment.source_request_at(contracts, index).unwrap()
    let view_member = @environment.source_request_member(view)
    guard @decode.open_object(@environment.member_body(view_member)) is Ok(body) &&
      @decode.lookup(body, "contract_cid") is Some(cid) &&
      @decode.text(cid) is Ok(cid) &&
      cid == view_cid else {
      continue
    }
    let reference = @environment.source_request_reference(view)
    let (_, _, catalog_cid) = @environment.catalog_identity(
      @environment.reference_catalog(reference),
    )
    guard lookup(catalog_cid, name) is Some(metadata) && metadata.queryable else {
      return None
    }
    guard @environment.source_view_carrier(carriers, view_member)
      is Some(output) &&
      @carrier.relation_rows(
        @environment.carrier_schema_value(
          @environment.source_view_carrier_schema(output),
        ),
      )
      is Some(rows) &&
      @carrier.complete_schema(rows) is Some(schema) else {
      return None
    }
    for field_index in 0..<@schema.field_count(schema) {
      guard @schema.field_reference_name_at(schema, field_index) is Some(field) &&
        @environment.resource_catalog_column(metadata, field) is Some(_) else {
        return None
      }
    }
    return Some(metadata)
  }
  None
}
