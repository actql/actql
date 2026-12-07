///|
// These physical stages have one semantic source. The legacy public fence runs
// all four in order. A scoped consumer admits these facts at its operation
// boundaries and may reuse them in the same unchanged SQLite snapshot; actual
// Read/SQLite scope and original-lifetime checks remain with their Owner.
fn NativeLocalHostConnection::check_binding_read_prefix(
  self : NativeLocalHostConnection,
  retained_runtime~ : Bool = false,
) -> Result[Unit, NativeLocalAdoptionIssue] {
  if self.closed {
    return Err(Closed)
  }
  if self.packaged_runtime is Some(binding) {
    let current = if retained_runtime {
      binding.current.local_runtime_require_live()
    } else {
      binding.current.check_current()
    }
    if current is Err(_) {
      return Err(CustodyLost)
    }
  }
  Ok(())
}

///|
fn NativeLocalHostConnection::check_binding_sqlite_fence(
  self : NativeLocalHostConnection,
) -> Result[Unit, NativeLocalAdoptionIssue] {
  if self.database.transaction_fenced() {
    return Err(Fenced)
  }
  Ok(())
}

///|
#borrow(database)
extern "C" fn original_sqlite_transaction_fenced_ffi(
  database : @sqlite.Database,
) -> Bool = "actql_native_sqlite_database_transaction_fenced"

///|
// The original pair already entered HostSqlite. The physical getter checks
// that same Library and reads only its fence bit; a second bridge entry here
// would report a fenced database while the bridge is idle or in its callback.
fn NativeLocalHostConnection::check_binding_fence_in_original_sqlite(
  self : NativeLocalHostConnection,
) -> Result[Unit, NativeLocalAdoptionIssue] {
  if original_sqlite_transaction_fenced_ffi(self.database) {
    Err(Fenced)
  } else {
    Ok(())
  }
}

///|
fn NativeLocalHostConnection::check_binding_read_original(
  self : NativeLocalHostConnection,
  construction~ : ((@authorization.AccountConfigurationConstruction) -> Bool)? = None,
) -> Result[Unit, NativeLocalAdoptionIssue] {
  self.observe_binding_read_original(construction~).map(_ => ())
}

///|
fn NativeLocalHostConnection::observe_binding_read_original(
  self : NativeLocalHostConnection,
  construction~ : ((@authorization.AccountConfigurationConstruction) -> Bool)? = None,
) -> Result[@filesystem.NativeFileGeneration, NativeLocalAdoptionIssue] {
  match self.session.check_original(construction~) {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  // The immediately preceding actual original check is staging's entry fence.
  // Trusted copy/custody I/O consumes that same observation; it does not repeat
  // source admission. Current callers retain this complete binding entry.
  match self.session.stage_configuration_after_original(construction~) {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  self.observe_database_file_original()
}

///|
// Check the actual database target after physical open without restaging the
// already admitted source/configuration. Ordinary current entry also uses it.
fn NativeLocalHostConnection::check_database_file_original(
  self : NativeLocalHostConnection,
) -> Result[Unit, NativeLocalAdoptionIssue] {
  self.observe_database_file_original().map(_ => ())
}

///|
fn NativeLocalHostConnection::observe_database_file_original(
  self : NativeLocalHostConnection,
) -> Result[@filesystem.NativeFileGeneration, NativeLocalAdoptionIssue] {
  guard self.session.root.inspect_generation(self.session.journal_filename())
    is Ok(Some(file)) &&
    file.device == self.ownership.device &&
    file.inode == self.ownership.inode else {
    return Err(CustodyLost)
  }
  Ok(file)
}

///|
fn NativeLocalHostConnection::check_binding_sqlite_original(
  self : NativeLocalHostConnection,
) -> Result[Unit, NativeLocalAdoptionIssue] {
  match self.session.settings.check_retained(self.database) {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  local_adoption_row(self.database, self.adoption_row_body())
}
