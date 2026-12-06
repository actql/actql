///|
fn FieldCapability::observed(self : FieldCapability) -> Bool? {
  match self {
    Unobserved => None
    Unsupported => Some(false)
    Supported => Some(true)
  }
}

///|
/// Project the original observation under the static Catalog selected by its
/// owner. This describes provider capabilities without granting disclosure.
pub fn project_resource_catalog(
  observation : CatalogObservation,
  catalog_cid : String,
) -> @environment.ResourceCatalogSnapshot[CatalogExecutionBinding] {
  let resources : Map[String, @environment.ResourceCatalogDescribe] = Map([])
  for index in 0..<observation.names.length() {
    let describe : @environment.ResourceCatalogDescribe = match
      observation.outcomes[index] {
      Described(resource) => {
        let columns : Map[
          String,
          @environment.ResourceCatalogColumnCapabilities,
        ] = Map([])
        for field in resource.fields {
          columns[field.name] = {
            filterable: field.filterable.observed(),
            sortable: field.sortable.observed(),
          }
        }
        Described(
          @environment.resource_catalog_metadata(
            @carrier.relation(@carrier.unknown_rows()),
            queryable=resource.queryable,
            columns~,
          ),
        )
      }
      Unavailable(NotFound) => DescribeNotFound
      Unavailable(_) | Pending => DescribeUnavailable
    }
    resources[observation.names[index]] = describe
  }
  @environment.resource_catalog_snapshot(
    catalog_cid,
    binding=observation.binding,
    observation_cid=observation.cid,
    coverage=observation.coverage,
    resources~,
  )
}
