///|
/// Initial operation custody comes from the already selected installation.
/// Original signing material, if present, is consumed by the same Write.
pub(all) enum NativeLocalJournalInitialization {
  SharedGenesis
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
  adoption_marker~ : Bytes? = None,
) -> Result[Unit, NativeLocalAdoptionIssue] {
  if initialization is SharedGenesis && initial_signing is Some(_) {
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
        insert_bootstrap_journal_mutations(database, installation, bootstrap)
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
) -> Result[Unit, NativeLocalAdoptionIssue] {
  for write in rows {
    match
      insert_bootstrap_journal_value(
        database,
        write.target.namespace_name,
        write.target.key,
        write.body,
        bootstrap,
      ) {
      Err(issue) => return Err(Physical(issue))
      Ok(_) => ()
    }
  }
  Ok(())
}

///|
fn check_native_journal_bootstrap_empty(
  database : @sqlite.Database,
  bootstrap : NativeClientJournalBootstrapAccess?,
  canonical_catalog~ : Bool,
) -> Result[Unit, NativeLocalAdoptionIssue] {
  // Refuse preexisting or partially lost custody before generating any key.
  for
    record_namespace in [
      "client_local_adoption", "client_local_settings", "client_submission_epoch",
      "client_run_custody", "client_runs", "client_submitted_intent_usage", "client_checkpoint_id_index",
      "client_run_id_index", "client_task_run_materials", "client_run_id_index_coverage",
      "client_run_reference_index", "client_effect_custody", effect_ledger_entry_table,
      "client_effect_response_meta", "client_effect_response_bytes", "client_effect_row_receipt",
      "client_cancellations", "client_cancel_custody", "client_cancel_originals",
      "client_submitted_intent_custody", "client_submitted_intents", "client_submission_names",
      "client_submission_name_custody", "client_local_read_custody", "client_local_read_evidence",
      "client_local_grant_custody", "client_local_grant_originals", "client_local_preparation_target_originals",
      "client_local_signing_result_originals", "client_local_signing_candidate_originals",
      "client_local_installation_custody", "client_local_installation_originals",
      "client_worker_provisioning_custody", "client_worker_provisioning", "client_model_call_originals",
      "client_model_call_settlements",
    ] {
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
  match initialize_local_grant_originals(database, adoption, bootstrap~) {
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
