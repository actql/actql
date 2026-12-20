///|
fn native_mock_effect_record_bytes(
  installation : LocalRunInstallation,
) -> Int32 raise ClientStop {
  guard installation.store_record_bytes > 0L &&
    installation.store_record_bytes <= 2147483647L else {
    stop("LocalOriginalStoreRecordCodecUnavailable")
  }
  installation.store_record_bytes.to_int()
}

///|
// Open only the Store selected by the same adopted installation, and bind its
// actual location to the accepted Run BEFORE first physical start. The existing
// Store operation retains every partial Root/SQLite/return responsibility.
fn LocalCommandBusinessPreparation::open_mock_effect_store(
  self : LocalCommandBusinessPreparation,
  installation : LocalRunInstallation,
) -> @local_store.Store raise ClientStop {
  guard self.original.business is Some(business) &&
    business.operation is Some(operation) &&
    self.original.host is Some(host) &&
    self.original.pair is Some(pair) else {
    stop("LocalBusinessOriginalUnavailable")
  }
  let library = match host.borrow_local_host_sqlite(pair) {
    Ok(value) => value
    Err(issue) => {
      self.original.retain_primary(CommandPair(issue))
      stop("LocalOriginalStoreLibraryUnavailable")
    }
  }
  let managed = match self.capture.managed_root_path_in_original_read() {
    Ok(Some(value)) => value
    Ok(None) => stop("LocalManagedRootRequired")
    Err(issue) => {
      self.original.retain_primary(CommandAdoption(issue))
      stop("LocalManagedRootRequired")
    }
  }
  // The caller accepted these same Effect originals before this boundary.
  // Activate the retained route while its original Journal Read is current;
  // borrowing the SQLite original cannot stand in for that checked activation.
  command_preparation_result(
    operation.activate().map_err(issue => CommandStoreOperation(issue)),
    stage=Some("effect-store-activation"),
  )
  self.open_store(library, managed, installation)
}
