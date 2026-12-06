///|
/// Keep the original Salesforce observation and its common Catalog view in
/// their owning runtime. They do not confer current disclosure or read use.
pub struct InstalledSalesforceResourceCatalog {
  priv observation : @catalog.CatalogObservation
  priv snapshot : @environment.ResourceCatalogSnapshot[
    @catalog.CatalogExecutionBinding,
  ]
}

///|
/// Called under the existing declaration construction reservation.
pub fn installed_salesforce_resource_catalog(
  declaration : InstalledSalesforceDeclaration,
  observation : @catalog.CatalogObservation,
) -> Result[InstalledSalesforceResourceCatalog, InstalledSalesforceIssue] {
  let original = declaration.declaration
  if observation.binding != original.binding ||
    observation.cid != original.observation_cid {
    return Err(ForeignDeclaration)
  }
  Ok({
    observation,
    snapshot: @catalog.project_resource_catalog(
      observation,
      original.catalog_cid,
    ),
  })
}

///|
/// The declaration and observation were joined at installation; this borrows
/// only their typed metadata. Callers still hold current read disclosure.
pub fn InstalledSalesforceResourceCatalog::lookup(
  self : InstalledSalesforceResourceCatalog,
  catalog_cid : String,
  name : String,
  required_fields : ArrayView[String],
) -> Result[
  @environment.ResourceCatalogMetadata,
  @environment.ResourceCatalogLookupIssue,
] {
  @environment.resource_catalog_lookup(
    self.snapshot,
    catalog_cid~,
    binding=self.observation.binding,
    current_observation_cid=self.observation.cid,
    name~,
    required_fields~,
  )
}

///|
pub fn InstalledSalesforceResourceCatalog::observation_cid(
  self : InstalledSalesforceResourceCatalog,
) -> String {
  self.observation.cid
}

///|
pub fn InstalledSalesforceResourceCatalog::disclosure_issue(
  self : InstalledSalesforceResourceCatalog,
  principal : String,
  connection : String,
) -> String? {
  match self.observation.binding {
    SiteCatalog(binding) =>
      if connection != "salesforce:" + binding.org_id {
        Some("ResourceConnectionNotFound")
      } else if binding.principal != principal {
        Some("ResourceDiscoveryDenied")
      } else {
        None
      }
    DirectLocalCatalog(_) => Some("ResourceConnectionNotFound")
  }
}

///|
pub fn InstalledSalesforceResourceCatalog::listing_size(
  self : InstalledSalesforceResourceCatalog,
) -> Int32 {
  self.observation.names.length()
}

///|
pub fn InstalledSalesforceResourceCatalog::listing_flags(
  self : InstalledSalesforceResourceCatalog,
) -> (Bool, Bool) {
  (
    !(self.snapshot.coverage is CompleteListing),
    @catalog.catalog_observation_is_complete(self.observation),
  )
}

///|
pub fn InstalledSalesforceResourceCatalog::listing_entry(
  self : InstalledSalesforceResourceCatalog,
  index : Int32,
) -> (String, String) {
  @catalog.catalog_observation_discovery_entry(self.observation, index)
}

///|
pub(all) enum SalesforceResourceInspection {
  Ready(String)
  CatalogRequired(String)
}

///|
/// Use the same lookup as Check. A successful lookup may expose the original
/// provider-specific summary, whose contents have their own byte bound.
pub fn InstalledSalesforceResourceCatalog::inspect(
  self : InstalledSalesforceResourceCatalog,
  name : String,
  max_bytes : Int32,
) -> Result[SalesforceResourceInspection, @catalog.CatalogObservationIssue] {
  match self.lookup(self.snapshot.catalog_cid, name, []) {
    Ok(_) =>
      @catalog.catalog_owned_observation_summary_json(
        self.observation,
        self.observation.binding,
        name,
        max_bytes,
      ).map(body => Ready(body))
    Err(NotVisible) => Ok(CatalogRequired("not_visible"))
    Err(ListingTruncated) => Ok(CatalogRequired("listing_truncated"))
    Err(NotObserved) => Ok(CatalogRequired("not_observed"))
    Err(DescribeNotFound) => Ok(CatalogRequired("not_found"))
    Err(DescribeUnavailable) => Ok(CatalogRequired("describe_unavailable"))
    Err(
      ForeignCatalog
      | ForeignBinding
      | SupersededObservation
      | FieldUnconfirmed(_),
    ) => Err(ForeignBinding)
  }
}

///|
pub fn salesforce_resource_inspection_request(
  name : String,
  max_bytes : Int32,
) -> Bool {
  @catalog.valid_api_name(name) && max_bytes >= 1 && max_bytes <= 1000000
}
