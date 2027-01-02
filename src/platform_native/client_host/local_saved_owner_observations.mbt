///|
fn NativeLocalJournalCapture::return_owner_cursor_signing(self : Self) -> Bool {
  guard self.owner_cursor_signing is Some(attempt) else { return true }
  guard attempt.close_checked() is Ok(_) else { return false }
  self.owner_cursor_signing = None
  true
}

///|
fn NativeLocalJournalCapture::saved_owner_cursor_key(
  self : Self,
  host : NativeLocalHostConnection,
  reads : NativeClientJournalReadAccess,
) -> Result[@host.ClientSavedOwnerCursorKey?, NativeLocalAdoptionIssue] {
  let control = match
    read_client_journal_value(
      host.database,
      "client_local_installation_custody",
      "host",
      Some(reads),
    ) {
    Ok(row) => row
    Err(issue) => return Err(Journal(Physical(issue)))
  }
  guard control.revision == 0L else { return Err(CustodyLost) }
  let original = match
    read_local_initial_signing_control(host, control.body, reads=Some(reads)) {
    Ok(Some(value)) => value
    Ok(None) => return Ok(None)
    Err(issue) => return Err(issue)
  }
  guard host.session.root.restore_private_file_projection(original.exported)
    is Ok(projection) &&
    original.public_key.raw32() is Ok(public_key) else {
    return Err(CustodyLost)
  }
  Ok(
    Some({
      sign: claim => {
        guard self.owner_cursor_signing is None &&
          self.crypto.prepare_original_key_signing_attempt(
            projection, public_key, claim,
          )
          is Ok(attempt) else {
          return None
        }
        self.owner_cursor_signing = Some(attempt)
        let signature = attempt.sign_once()
        guard self.return_owner_cursor_signing() else { return None }
        match signature {
          Ok(value) => Some(value)
          Err(_) => None
        }
      },
      verify: (claim, signature) => {
        self.crypto.verify_ed25519(original.public_key_pem, claim, signature)
        is Ok(true)
      },
    }),
  )
}

///|
pub fn NativeLocalJournalCapture::observe_saved_owners_in_original_read(
  self : Self,
  authority : NativeLocalPolicyAuthority,
  original : NativeClientOriginalRunSelection,
  request : Json,
  now : Double,
) -> Result[Result[String, String], NativeLocalAdoptionIssue] {
  guard authority.belongs_to_original_run_read(self) &&
    original.scope == authority.scope else {
    return Err(CustodyLost)
  }
  guard self.return_owner_cursor_signing() else {
    return Err(OriginalResourceScopePending)
  }
  self.with_original_journal_queries((host, queries) => {
    let operations = queries.operation_access()
    let reads = operations.reads
    queries.with_original_journal_snapshot(reads, () => {
      let (submission, run) = match
        host.journal.read_selected_saved_run_locked(host.epoch, original, reads) {
        Ok(value) => value
        Err(issue) => return Err(Journal(issue))
      }
      let saved = match
        authority.restore_saved_run_in_snapshot(
          submission,
          run,
          operations,
          None,
          ObserveSavedStart,
        ) {
        Ok((Some(value), _)) => value
        Ok(_) => return Ok(Err("ClientOperationUnavailable"))
        Err(issue) => return Err(Journal(issue))
      }
      // The saved Run reader already confirmed the checkpoint companion. Direct
      // starts have no checkpoint and get their entries from that same custody.
      let entries = match run.checkpoint {
        Some(checkpoint) => checkpoint.effect_ledger
        None =>
          match
            confirm_effect_ledger_custody(host.database, run, reads=Some(reads)) {
            Ok(value) => value.unwrap_or([])
            Err(issue) => return Err(Journal(issue))
          }
      }
      let key = if entries.is_empty() {
        None
      } else {
        match self.saved_owner_cursor_key(host, reads) {
          Ok(value) => value
          Err(issue) => return Err(issue)
        }
      }
      let state = @json.parse(saved.wire()) catch {
        _ => return Err(Journal(Encoding))
      }
      let reply = @host.client_saved_owner_observations(
        request,
        state,
        saved.control_revision(),
        entries[:],
        now,
        key,
      )
      guard self.owner_cursor_signing is None else {
        return Err(OriginalResourceScopePending)
      }
      Ok(reply)
    })
  })
}
