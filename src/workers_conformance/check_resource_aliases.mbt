// Test-only installed observation. The Worker calls the same Check as Node.

///|
#export_name("workersCheckResourceAliases")
pub fn workers_check_resource_aliases(
  wire : String,
  evidence : String,
  source : String,
  view : String,
  catalog : String,
) -> FixedArray[FixedArray[Int32]] {
  let environment = @publication_host.admit_client_check_environment(
    wire,
    evidence,
    { text_time: false, veca: false, },
    { rela: true, sga: false, tea: false, calendar: false, text_rank: false, },
  ).unwrap()
  let cid = @program_check.checking_environment_cid(environment)
  let prepared = @source_publication.prepare_published_query_environment(
    environment,
    "{\"environmentCid\":\"" + cid + "\",\"aliases\":[]}",
  ).unwrap()
  let aliases : Array[@local_preparation.ClientCheckResourceAlias] = [
    { source_ref: source, view_cid: view, },
    { source_ref: source, view_cid: "sha256:" + "0".repeat(64), },
  ]
  let carrier = @carrier.relation(
    @carrier.rows([], field_set=Open, max_fields=2, max_name_bytes=32).unwrap(),
  )
  let column : @environment.ResourceCatalogColumnCapabilities = {
    filterable: None,
    sortable: None,
  }
  let columns = Map([("id", column)])
  let unconfirmed = @environment.resource_catalog_metadata(
    carrier,
    queryable=true,
    columns=columns.copy(),
  )
  columns["amount"] = column
  let confirmed = @environment.resource_catalog_metadata(
    carrier,
    queryable=true,
    columns~,
  )
  let reader = @environment.installed_resource_catalog_reader(
    @environment.resource_catalog_snapshot(
      catalog,
      binding=(),
      observation_cid="fixture",
      coverage=NamedResources,
      resources=Map([
        ("confirmed", Described(confirmed)),
        ("unconfirmed", Described(unconfirmed)),
      ]),
    ),
  )
  let visible = (accesses : Array[@local_preparation.ClientCheckResourceAccess]) => {
    let indices = @local_preparation.client_check_resource_aliases(
      environment, prepared, aliases, accesses,
    ).unwrap()
    FixedArray::from_array(indices[:])
  }
  [
    visible([{ source_ref: source, name: "confirmed", catalog: Some(reader), }]),
    visible([
      { source_ref: source, name: "unconfirmed", catalog: Some(reader), },
    ]),
    visible([]),
    visible([{ source_ref: source, name: "ordinary", catalog: None, }]),
  ]
}
