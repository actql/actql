///|
pub fn installed_effect_catalog_connection(
  site : @catalog.CatalogObservationBinding,
) -> String? {
  if site.connector_registration == "salesforce" &&
    site.connector_revision == "salesforce/0.1" {
    Some("salesforce:" + site.org_id)
  } else {
    None
  }
}

///|
// Project the exact named sync and receipt inside the existing Describe
// construction frame. The Local observation stays within this stage.
pub fn project_installed_effect_catalog(
  sync : @catalog.CatalogSync,
  binding : @catalog.LocalCatalogObservationBinding,
  resource : String,
  kind : String,
  use_cid : String,
  digest : String,
  max_bytes : Int32,
) -> @catalog.CatalogObservation? {
  guard @catalog.catalog_sync_is_named(sync) &&
    @catalog.catalog_sync_resource(sync, resource) is Ok(metadata) &&
    (match kind {
      "create" => metadata.createable
      "update" => metadata.updateable
      "upsert" => metadata.createable && metadata.updateable
      _ => false
    }) else {
    return None
  }
  @catalog.prepare_local_catalog_observation(
    sync,
    binding,
    "",
    [Some(use_cid)],
    [Some(digest)],
    max_bytes,
  ).to_option()
}
