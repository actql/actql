///|
fn LocalCommandBusinessPreparation::prepare_resident_source_entry(
  self : LocalCommandBusinessPreparation,
  owner : LocalCommandBusinessOriginal,
  settings : LocalHostSettings,
  request : @run_host.ClientRequestIdentity,
  prepared : @run_host.PreparedClientProgram,
  accepted : @local_host.NativeLocalValuesRunDefinition,
  operation : @local_host.NativeLocalStoreOperation,
  store : @local_store.Store,
  managed_root : String,
) -> @local_host.NativeLocalResidentSourceEntry raise ClientStop {
  guard self.resident_source is Some(source) &&
    owner.request_run is Some(managed) &&
    store.uses_combined_publication() else {
    stop("LocalSourceWorkEntryUnavailable")
  }
  match
    self.host.prepare_original_native_source_work(
      operation,
      (settings.principal, settings.connection),
      request,
      prepared,
      accepted,
      managed,
      source,
      managed_root,
      self.installed_contracts,
      ClientStop("LocalSourceLibraryUnavailable"),
      _ => ClientStop("LocalSourceWorkEntryUnavailable"),
      catalog_sources=owner.file.prepared_catalog_queries(),
    ) {
    Ok(entry) => entry
    Err(issue) => raise issue
  }
}
