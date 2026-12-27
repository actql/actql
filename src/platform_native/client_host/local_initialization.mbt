///|
/// Initial operation custody comes from the already selected installation.
/// Original signing material, if present, is consumed by the same Write.
pub(all) enum NativeLocalJournalInitialization {
  SharedGenesis
  ConfiguredHttpsGenesis(String, String, String)
  WithOperationCustody
}

///|
// Only trusted assembly invokes this with its original one-time physical
// claim. No public API treats missing rows as permission to initialize.
fn initialize_native_local_client_custody(
  database : @sqlite.Database,
  crypto : @crypto.Library,
  first : @host.ClientLocalJournalFirstAdoption,
  initialization~ : NativeLocalJournalInitialization = WithOperationCustody,
  initial_signing~ : NativeLocalInitialSigningCapture? = None,
  bootstrap~ : NativeClientJournalBootstrapAccess? = None,
  canonical_queries~ : NativeLocalJournalReadQueries? = None,
  funded_settings~ : (NativeLocalSelectedFile, NativeLocalSelectedFile)? = None,
  adoption_marker~ : Bytes? = None,
) -> Result[Unit, NativeLocalAdoptionIssue] {
  if !(initialization is WithOperationCustody) && initial_signing is Some(_) {
    return Err(InvalidInput)
  }
  let adoption = adoption_marker.unwrap_or(first.exact_row().row.body)
  let reads = bootstrap_journal_reads(bootstrap)
  if client_journal_transaction_fenced(database, reads) {
    return Err(Fenced)
  }
  match client_journal_transaction_operation(database, JournalBegin, reads) {
    Ok(_) => ()
    Err(failure) => {
      if failure.requires_reconciliation() {
        fence_client_journal_transactions(database, reads)
      }
      return Err(JournalStepFailed(failure, None))
    }
  }
  let catalog = match canonical_queries {
    Some(queries) =>
      queries
      .query(() => database.initialize_local_journal_catalog())
      .bind(value => value)
      .map_err(issue => NativeLocalAdoptionIssue::Physical(issue))
    None => Ok(())
  }
  let result = catalog
    .bind(_ => {
      if canonical_queries is None {
        check_native_journal_bootstrap_empty(
          database,
          bootstrap,
          canonical_catalog=false,
        )
      } else {
        Ok(())
      }
    })
    .bind(_ => {
      let key = match crypto.random_bytes(32) {
        Ok(value) => value
        Err(issue) => return Err(Crypto(issue))
      }
      @host.prepare_client_local_journal_first_write(first, key).map_err(_ => {
        Encoding
      })
    })
    .bind(parts => {
      let (genesis, installation) = parts
      insert_bootstrap_journal_mutations(database, genesis, bootstrap)
      .bind(_ => {
        // The physical name triggers verify the two original genesis counters.
        if canonical_queries is None &&
          !install_bootstrap_submission_name_schema(database, bootstrap) {
          return Err(Journal(CustodyLost))
        }
        if initialization is WithOperationCustody {
          initialize_native_journal_operation_custody(
            database, crypto, adoption, initial_signing, bootstrap,
          )
        } else {
          Ok(())
        }
      })
      .bind(_ => {
        insert_bootstrap_journal_mutations(
          database,
          installation,
          bootstrap,
          canonical_queries~,
          funded_settings~,
        )
      })
    })
  let result = match result {
    Ok(_) =>
      match initial_signing {
        None => Ok(())
        Some(original) => original.check_current(crypto, adoption)
      }
    Err(issue) => Err(issue)
  }
  match result {
    Ok(_) =>
      match
        client_journal_transaction_operation(database, JournalCommit, reads) {
        Ok(_) => Ok(())
        Err(failure) => {
          fence_client_journal_transactions(database, reads)
          Err(JournalStepFailed(failure, None))
        }
      }
    Err(issue) =>
      match
        client_journal_transaction_operation(database, JournalRollback, reads) {
        Ok(_) => Err(issue)
        Err(failure) => {
          fence_client_journal_transactions(database, reads)
          Err(JournalStepFailed(failure, Some(issue)))
        }
      }
  }
}

///|
fn insert_bootstrap_journal_mutations(
  database : @sqlite.Database,
  rows : Array[@host.ClientJournalPhysicalMutation],
  bootstrap : NativeClientJournalBootstrapAccess?,
  canonical_queries~ : NativeLocalJournalReadQueries? = None,
  funded_settings~ : (NativeLocalSelectedFile, NativeLocalSelectedFile)? = None,
) -> Result[Unit, NativeLocalAdoptionIssue] {
  for write in rows {
    let funded = if write.body.length() <= @host.CLIENT_RUN_JOURNAL_BODY_BYTES {
      None
    } else {
      funded_settings.bind(settings => {
        let environment = settings.0
        let inventory = settings.1
        if write.target ==
          @host.client_local_journal_settings_file_point(
            environment.original.description(),
          ).key {
          Some(environment)
        } else if write.target ==
          @host.client_local_journal_settings_file_point(
            inventory.original.description(),
          ).key {
          Some(inventory)
        } else {
          None
        }
      })
    }
    let inserted = match (canonical_queries, funded) {
      (Some(queries), Some(file)) =>
        queries.insert_original_settings_row(write, file)
      (_, Some(_)) => Err(@sqlite.Collision)
      (_, None) =>
        insert_bootstrap_journal_value(
          database,
          write.target.namespace_name,
          write.target.key,
          write.body,
          bootstrap,
        )
    }
    match inserted {
      Err(issue) => return Err(Physical(issue))
      Ok(_) => ()
    }
  }
  Ok(())
}

///|
fn NativeLocalJournalReadQueries::insert_original_settings_row(
  self : Self,
  write : @host.ClientJournalPhysicalMutation,
  file : NativeLocalSelectedFile,
) -> Result[Unit, @sqlite.NativeSqliteIssue] {
  let original = file.original.description()
  guard write.expected_revision is None &&
    !file.unavailable &&
    physical_equal(write.body, file.body) &&
    original.size == write.body.length().to_int64() else {
    return Err(@sqlite.Collision)
  }
  // The file already belongs to the Read. Reserve the transient SQLite bind
  // before entering SQL, so a refusal follows the original rollback path.
  let placement = @resources.managed_byte_buffer_placement(original.size)
  guard self.reserve_metadata_construction(
      0L,
      Int64::max(original.size, placement),
      placement,
      optional_limit=true,
      retain_output=false,
    )
    is Ok(true) else {
    return Err(@sqlite.CapacityExceeded)
  }
  self
  .query(() => {
    self.database.insert_with_body_extent(
      write.target.namespace_name,
      write.target.key,
      write.body,
      original.size,
    )
  })
  .bind(result => result)
  .bind(revision => if revision == 0L { Ok(()) } else { Err(@sqlite.Collision) })
}

///|
fn check_native_journal_bootstrap_empty(
  database : @sqlite.Database,
  bootstrap : NativeClientJournalBootstrapAccess?,
  canonical_catalog~ : Bool,
) -> Result[Unit, NativeLocalAdoptionIssue] {
  // Refuse preexisting or partially lost custody before generating any key.
  for record_namespace in native_bootstrap_namespace_names() {
    match
      scan_client_journal_value(
        database,
        record_namespace,
        "",
        bootstrap_journal_reads(bootstrap),
      ) {
      Err(@sqlite.NotFound) => ()
      Ok(_) => return Err(CustodyLost)
      Err(issue) => return Err(Physical(issue))
    }
  }
  if !canonical_catalog {
    match install_bootstrap_run_definition_schema(database, 0L, bootstrap) {
      Ok(_) => ()
      Err(issue) => return Err(Physical(issue))
    }
    match install_bootstrap_read_evidence_schema(database, 0L, bootstrap) {
      Ok(_) => ()
      Err(issue) => return Err(Physical(issue))
    }
  }
  Ok(())
}

///|
fn initialize_native_journal_operation_custody(
  database : @sqlite.Database,
  crypto : @crypto.Library,
  adoption : Bytes,
  initial_signing : NativeLocalInitialSigningCapture?,
  bootstrap : NativeClientJournalBootstrapAccess?,
) -> Result[Unit, NativeLocalAdoptionIssue] {
  match initialize_local_read_evidence(database, adoption, bootstrap~) {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  match
    initialize_local_grant_originals(database, crypto, adoption, bootstrap~) {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  let installation = match initial_signing {
    None =>
      initialize_local_installation_originals(database, adoption, bootstrap~)
    Some(_) => check_empty_local_installation_originals(database, bootstrap~)
  }
  match installation {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  if initial_signing is Some(original) {
    let body = match
      original.control_body(
        database,
        crypto,
        adoption,
        reads=bootstrap_journal_reads(bootstrap),
      ) {
      Err(issue) => return Err(issue)
      Ok(value) => value
    }
    match insert_local_installation_control(database, body, bootstrap~) {
      Err(issue) => return Err(issue)
      Ok(_) => ()
    }
  }
  initialize_local_worker_provisioning(database, adoption, crypto, bootstrap~)
}
