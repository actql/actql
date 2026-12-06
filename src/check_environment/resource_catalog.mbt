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
  catalog_cid : String
  observation_cid : String
  coverage : ResourceCatalogCoverage
  priv binding : B
  priv resources : Map[String, ResourceCatalogDescribe]
}

///|
/// The caller transfers ownership of the resource map to this snapshot.
pub fn[B] resource_catalog_snapshot(
  catalog_cid : String,
  binding~ : B,
  observation_cid~ : String,
  coverage~ : ResourceCatalogCoverage,
  resources~ : Map[String, ResourceCatalogDescribe],
) -> ResourceCatalogSnapshot[B] {
  { catalog_cid, binding, observation_cid, coverage, resources, }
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
  catalog_cid~ : String,
  binding~ : B,
  current_observation_cid~ : String,
  name~ : String,
  required_fields~ : ArrayView[String],
) -> Result[ResourceCatalogMetadata, ResourceCatalogLookupIssue] {
  if snapshot.catalog_cid != catalog_cid {
    return Err(ForeignCatalog)
  }
  if snapshot.binding != binding {
    return Err(ForeignBinding)
  }
  if snapshot.observation_cid != current_observation_cid {
    return Err(SupersededObservation)
  }
  resource_catalog_describe(snapshot, name).bind(metadata => {
    for field in required_fields {
      if !metadata.columns.contains(field) {
        return Err(FieldUnconfirmed(field))
      }
    }
    Ok(metadata)
  })
}

///|
/// Read from the snapshot already bound by its installation owner.
pub fn[B] resource_catalog_describe(
  snapshot : ResourceCatalogSnapshot[B],
  name : String,
) -> Result[ResourceCatalogMetadata, ResourceCatalogLookupIssue] {
  match snapshot.resources.get(name) {
    Some(Described(metadata)) => Ok(metadata)
    Some(DescribeUnavailable) => Err(DescribeUnavailable)
    Some(DescribeNotFound) => Err(DescribeNotFound)
    None => Err(resource_catalog_absence(snapshot.coverage))
  }
}

///|
pub fn resource_catalog_absence(
  coverage : ResourceCatalogCoverage,
) -> ResourceCatalogLookupIssue {
  match coverage {
    CompleteListing => NotVisible
    TruncatedListing => ListingTruncated
    NamedResources => NotObserved
  }
}

///|
/// Metadata borrowed from one verified installation under a separate read
/// decision. The current Check still supplies the selected static Catalog.
pub struct InstalledResourceCatalogReader {
  catalog_cid : String
  priv describe : (String) -> Result[
    ResourceCatalogMetadata,
    ResourceCatalogLookupIssue,
  ]
}

///|
pub fn[B] installed_resource_catalog_reader(
  snapshot : ResourceCatalogSnapshot[B],
) -> InstalledResourceCatalogReader {
  {
    catalog_cid: snapshot.catalog_cid,
    describe: name => resource_catalog_describe(snapshot, name),
  }
}

///|
pub fn InstalledResourceCatalogReader::check_view(
  self : InstalledResourceCatalogReader,
  catalog_cid : String,
  name : String,
  schema : @row.Schema,
) -> ResourceCatalogMetadata? {
  guard self.catalog_cid == catalog_cid &&
    (self.describe)(name) is Ok(metadata) &&
    metadata.queryable else {
    return None
  }
  for index in 0..<@row.field_count(schema) {
    guard @row.field_reference_name_at(schema, index) is Some(field) &&
      metadata.columns.contains(field) else {
      return None
    }
  }
  Some(metadata)
}
