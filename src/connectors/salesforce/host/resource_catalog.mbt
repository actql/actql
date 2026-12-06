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
pub fn restore_installed_salesforce_resource_catalog(
  site : InstalledSalesforceSite,
  observation : @catalog.CatalogObservation,
  connector_id : String,
  expected_catalog_cid : String,
  limits : @catalog.DeclarationLimits,
) -> Result[
  (InstalledSalesforceDeclaration, InstalledSalesforceResourceCatalog),
  InstalledSalesforceIssue,
] {
  restore_installed_salesforce_declaration(
    site, observation, connector_id, expected_catalog_cid, limits,
  ).map(declaration => {
    (
      declaration,
      {
        observation,
        snapshot: @catalog.project_resource_catalog(
          observation,
          declaration.declaration.catalog_cid,
        ),
      },
    )
  })
}

///|
/// The declaration and observation were joined at installation; this borrows
/// only their typed metadata. Callers still hold current read disclosure.
pub fn InstalledSalesforceResourceCatalog::reader(
  self : InstalledSalesforceResourceCatalog,
) -> @environment.InstalledResourceCatalogReader {
  @environment.installed_resource_catalog_reader(self.snapshot)
}

///|
pub fn InstalledSalesforceResourceCatalog::observation_cid(
  self : InstalledSalesforceResourceCatalog,
) -> String {
  self.observation.cid
}

///|
pub(all) enum SalesforceResourceDisclosureIssue {
  ConnectionNotFound
  PrincipalMismatch
}

///|
pub fn InstalledSalesforceResourceCatalog::disclosure_issue(
  self : InstalledSalesforceResourceCatalog,
  principal : String,
  connection : String,
) -> SalesforceResourceDisclosureIssue? {
  match self.observation.binding {
    SiteCatalog(binding) =>
      if connection != "salesforce:" + binding.org_id {
        Some(ConnectionNotFound)
      } else if binding.principal != principal {
        Some(PrincipalMismatch)
      } else {
        None
      }
    DirectLocalCatalog(_) => Some(ConnectionNotFound)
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
pub(all) enum SalesforceResourceInspectionIssue {
  SummaryOutputLimit
  InconsistentObservation
}

///|
/// Use the same lookup as Check. A successful lookup may expose the original
/// provider-specific summary, whose contents have their own byte bound.
pub fn InstalledSalesforceResourceCatalog::inspect(
  self : InstalledSalesforceResourceCatalog,
  name : String,
  max_bytes : Int32,
) -> Result[SalesforceResourceInspection, SalesforceResourceInspectionIssue] {
  match @environment.resource_catalog_describe(self.snapshot, name) {
    Ok(_) =>
      match
        @catalog.catalog_described_resource_summary_json(
          self.observation,
          name,
          max_bytes,
        ) {
        Ok(body) => Ok(Ready(body))
        Err(SummaryOutputLimit) => Err(SummaryOutputLimit)
        Err(SummaryUnavailable) => Err(InconsistentObservation)
      }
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
    ) => Err(InconsistentObservation)
  }
}

///|
pub fn salesforce_resource_inspection_request(
  name : String,
  max_bytes : Int32,
) -> Bool {
  @catalog.valid_api_name(name) && max_bytes >= 1 && max_bytes <= 1000000
}

///|
/// Keep the read subject's ordered JSON and digest used by installed peek.
pub fn salesforce_resource_peek_subject(
  principal : String,
  connection : String,
  resource : String,
  fields : FixedArray[String],
  max_rows : Int32,
) -> String raise @encode.EncodeFailure {
  let writer = @encode.hashing_writer(0x7fffffff, fields.length() + 16, 3)
  @encode.begin_object(writer)
  @encode.key(writer, "version")
  @encode.string_value(writer, "actql-resource-peek-request/0.1")
  @encode.key(writer, "principalId")
  @encode.string_value(writer, principal)
  @encode.key(writer, "resourceConnection")
  @encode.string_value(writer, connection)
  @encode.key(writer, "resource")
  @encode.string_value(writer, resource)
  @encode.key(writer, "fields")
  @encode.begin_array(writer)
  for field in fields {
    @encode.string_value(writer, field)
  }
  @encode.end_array(writer)
  @encode.key(writer, "maxRows")
  @encode.decimal_number_value(writer, max_rows.to_string())
  @encode.end_object(writer)
  "sha256:" + @encode.finish_hash(writer)
}
