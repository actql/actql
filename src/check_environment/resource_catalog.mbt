///|
/// Coverage of the visible names, independently of the describe results.
#derive(Eq, Debug)
pub(all) enum ResourceCatalogCoverage {
  CompleteListing
  TruncatedListing
  NamedResources
}

///|
#derive(Eq, Debug)
pub(all) struct ResourceCatalogColumnCapabilities {
  filterable : Bool?
  sortable : Bool?
}

///|
/// Observed provider metadata for one resource.
pub struct ResourceCatalogMetadata {
  carrier : @carrier.Carrier
  queryable : Bool
  priv columns : Map[String, ResourceCatalogColumnCapabilities]
}

///|
/// The caller transfers ownership of the column map to this metadata.
pub fn resource_catalog_metadata(
  carrier : @carrier.Carrier,
  queryable~ : Bool,
  columns~ : Map[String, ResourceCatalogColumnCapabilities],
) -> ResourceCatalogMetadata {
  { carrier, queryable, columns, }
}

///|
pub fn resource_catalog_column(
  metadata : ResourceCatalogMetadata,
  name : String,
) -> ResourceCatalogColumnCapabilities? {
  metadata.columns.get(name)
}

///|
pub(all) enum ResourceCatalogDescribe {
  Described(ResourceCatalogMetadata)
  DescribeUnavailable
  DescribeNotFound
}

///|
/// B carries the original checked observation binding supplied by its owner.
pub struct ResourceCatalogSnapshot[B] {
  catalog : Catalog
  observation_cid : String
  coverage : ResourceCatalogCoverage
  priv binding : B
  priv resources : Map[String, ResourceCatalogDescribe]
}

///|
/// The caller transfers ownership of the resource map to this snapshot.
pub fn[B] resource_catalog_snapshot(
  catalog : Catalog,
  binding~ : B,
  observation_cid~ : String,
  coverage~ : ResourceCatalogCoverage,
  resources~ : Map[String, ResourceCatalogDescribe],
) -> ResourceCatalogSnapshot[B] {
  { catalog, binding, observation_cid, coverage, resources, }
}

///|
#derive(Eq, Debug)
pub(all) enum ResourceCatalogLookupIssue {
  ForeignCatalog
  ForeignBinding
  SupersededObservation
  NotVisible
  ListingTruncated
  NotObserved
  DescribeUnavailable
  DescribeNotFound
  FieldUnconfirmed(String)
}

///|
/// Resolve against an observation already supplied by its metadata owner.
/// The owner supplies its current observation and checks disclosure separately.
pub fn[B : Eq] resource_catalog_lookup(
  snapshot : ResourceCatalogSnapshot[B],
  catalog~ : Catalog,
  binding~ : B,
  current_observation_cid~ : String,
  name~ : String,
  required_fields~ : ArrayView[String],
) -> Result[ResourceCatalogMetadata, ResourceCatalogLookupIssue] {
  if catalog_identity(snapshot.catalog) != catalog_identity(catalog) {
    return Err(ForeignCatalog)
  }
  if snapshot.binding != binding {
    return Err(ForeignBinding)
  }
  if snapshot.observation_cid != current_observation_cid {
    return Err(SupersededObservation)
  }
  let metadata = match snapshot.resources.get(name) {
    Some(Described(metadata)) => metadata
    Some(DescribeUnavailable) => return Err(DescribeUnavailable)
    Some(DescribeNotFound) => return Err(DescribeNotFound)
    None =>
      return Err(
        match snapshot.coverage {
          CompleteListing => NotVisible
          TruncatedListing => ListingTruncated
          NamedResources => NotObserved
        },
      )
  }
  for field in required_fields {
    if !metadata.columns.contains(field) {
      return Err(FieldUnconfirmed(field))
    }
  }
  Ok(metadata)
}
