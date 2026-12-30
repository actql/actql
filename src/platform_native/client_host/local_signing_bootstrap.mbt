///|
/// Explicit initial installer metadata only. Every name must already select
/// an authenticated original in this adoption. A name, kind or copied CID
/// provides no key custody, issuer authority, use claim or signing permission.
pub(all) struct NativeLocalSigningInstallationSelection {
  key_configuration_file : String
  reviewer_configuration_file : String?
  checkpoint_kind : @checkpoint.CheckpointKind
}

///|
// Do not grow an installation pool or discover files. Reject malformed
// selections before creating schema/keys. This is syntax/selection validation,
// never the current purpose authorization consumed by the original installer.
fn NativeLocalAdoptionSession::check_signing_installation_selections(
  self : NativeLocalAdoptionSession,
  selections : Array[NativeLocalSigningInstallationSelection],
) -> Result[Unit, NativeLocalAdoptionIssue] {
  if selections.length() > self.settings.files.length() {
    return Err(ConfigurationLimit)
  }
  for index, selection in selections {
    for previous in 0..<index {
      if selections[previous].key_configuration_file ==
        selection.key_configuration_file {
        return Err(InvalidInput)
      }
    }
    guard self.settings.files
      .iter()
      .find_first(file => file.name == selection.key_configuration_file)
      is Some(file) else {
      return Err(InvalidInput)
    }
    let wire = @utf8.decode(file.body) catch { _ => return Err(Encoding) }
    let key = match
      @credential_resource.admit_native_local_signing_key_selection(wire) {
      Ok(value) => value
      Err(_) => return Err(InvalidInput)
    }
    let (enabled, purpose, principal, connection, _, key_id, _, public_key) = @credential_resource.native_local_signing_key_selection_projection(
      key,
    )
    if !enabled ||
      !@credential_resource.native_local_signing_key_selection_allows_kind(
        key,
        selection.checkpoint_kind,
      ) {
      return Err(InvalidInput)
    }
    match (purpose, selection.reviewer_configuration_file) {
      (@credential.HostAttestation, None) => ()
      (@credential.ReviewerProof, Some(name)) => {
        guard self.settings.files.iter().find_first(file => file.name == name)
          is Some(reviewer_file) else {
          return Err(InvalidInput)
        }
        let text = @utf8.decode(reviewer_file.body) catch {
          _ => return Err(Encoding)
        }
        guard admit_native_local_checkpoint_reviewer_selection(
            text,
            selection.checkpoint_kind,
          )
          is Ok(reviewer) &&
          reviewer.enabled &&
          reviewer.principal == principal &&
          reviewer.connection == connection &&
          reviewer.key_id == key_id &&
          reviewer.public_key_pem == public_key else {
          return Err(InvalidInput)
        }
      }
      _ => return Err(InvalidInput)
    }
  }
  Ok(())
}

///|
// Preserve any original physical cleanup/Unknown carrier. This adds no
// auto-retry or fallback capture after a missing/failed restore.
fn signing_bootstrap_issue(
  issue : NativeLocalSigningOriginalIssue,
) -> NativeLocalAdoptionIssue {
  match issue {
    SigningJournal(value) => Journal(value)
    SigningCustody(value) => value
    SigningAccount(_) | SigningOriginalUnavailable => CustodyLost
  }
}

///|
// Only open_journal_selected calls this with its actual first-initialization
// fact. No public Boolean or current policy can manufacture that fact. The
// initial Host transaction has succeeded before any selected installation;
// each original uses the same existing HMAC/counter/reservation transaction.
fn NativeLocalHostConnection::bootstrap_signing_originals(
  self : NativeLocalHostConnection,
  crypto : @crypto.Library,
  selections : Array[NativeLocalSigningInstallationSelection],
  first : Bool,
  in_original_open~ : NativeLocalJournalReadQueries? = None,
) -> Result[Unit, NativeLocalAdoptionIssue] {
  for selection in selections {
    let reviewer = match selection.reviewer_configuration_file {
      None => None
      Some(name) => {
        let selected = match in_original_open {
          None =>
            self.install_checkpoint_reviewer(
              selection.checkpoint_kind,
              Some(name),
            )
          Some(_) =>
            match self.session.selected_configuration(name) {
              Ok(body) =>
                self.selected_checkpoint_reviewer(
                  selection.checkpoint_kind,
                  name,
                  body,
                )
              Err(_) => Err(ReviewerUnavailable)
            }
        }
        match selected {
          Ok(value) => Some(value)
          Err(_) => return Err(CustodyLost)
        }
      }
    }
    let result = match in_original_open {
      None =>
        self.acquire_signing_key_account(
          crypto,
          selection.key_configuration_file,
          selection.checkpoint_kind,
          reviewer~,
        )
      Some(queries) =>
        self.select_signing_account_in_original_open(
          queries, crypto, selection, reviewer,
        )
    }
    let account = match result {
      Ok(value) => value
      Err(_) => return Err(CustodyLost)
    }
    let original = account.signing_key_original(
      if first {
        InstallOriginal
      } else {
        ReopenInventory
      },
      in_original_open~,
    )
    match original {
      Ok(_) => ()
      Err(issue) => return Err(signing_bootstrap_issue(issue))
    }
  }
  Ok(())
}

///|
// The caller owns the open's retained Read/SQLite pair and first-marker
// decision. Scope every physical query through that pair, including COMMIT
// and rollback. Failed restoration never makes an installation eligible.
fn NativeLocalHostConnection::bootstrap_signing_originals_in_original_open(
  self : Self,
  original : NativeLocalJournalOriginalResources,
  crypto : @crypto.Library,
  selections : Array[NativeLocalSigningInstallationSelection],
  first : Bool,
) -> Result[Unit, NativeLocalAdoptionIssue] {
  let selected = self.session.preparation_signing_selection()
  let selections = if selected is Some((key, _)) &&
    !selections.any(item => {
      item.key_configuration_file == key.key_configuration_file
    }) {
    [..selections, key]
  } else {
    selections
  }
  let initialize_effect_signing = first &&
    self.session.operator_settings is Some((settings, _, _)) &&
    settings.initial_host_signing is Some(_) &&
    settings.reviewer_file is Some(_) &&
    settings.effect_http_installation is Some(_) &&
    self.session.settings.execution_site_host is Ok(Some(config)) &&
    config.has_explicit_signers()
  self.session
  .check_signing_installation_selections(selections)
  .bind(_ => {
    if selections.is_empty() && !initialize_effect_signing {
      return Ok(())
    }
    original.bootstrap_read_stage(self.database, crypto, (queries, _) => {
      let selections = if initialize_effect_signing {
        let initial = selections.copy()
        for effect in self.configured_effect_signing_installations() {
          if !initial.any(item => {
              item.key_configuration_file == effect.key_configuration_file
            }) {
            initial.push(effect)
          }
        }
        match self.session.check_signing_installation_selections(initial) {
          Ok(_) => initial
          Err(issue) => return Err(issue)
        }
      } else {
        selections
      }
      self
      .bootstrap_signing_originals(
        crypto,
        selections,
        first,
        in_original_open=Some(queries),
      )
      .map(_ => self.session.preparation_signer = selected)
    })
  })
}

///|
fn NativeLocalHostConnection::signing_account_in_original_open(
  self : Self,
  queries : NativeLocalJournalReadQueries,
) -> Result[
  @authorization.AdmittedAccountConfiguration,
  NativeLocalAdoptionIssue,
] {
  let original = queries.original
  guard physical_equal(self.database, queries.database) &&
    !self.closed &&
    !original.interrupted &&
    original.active_phase is Some(@arena.HostRead) else {
    return Err(OriginalResourceScopePending)
  }
  let settings = self.session.settings
  self.session
  .require_current_original_read_roots()
  .bind(_ => {
    self.session.check_original(
      construction=Some(value => original.prepare_account_construction(value)),
    )
  })
  .bind(_ => self.check_database_file_original())
  .bind(_ => {
    queries.check_retained_configuration(settings, Some(settings.manifest))
  })
  .bind(_ => {
    self
    .current_adoption_material_with_reads(
      () => Ok(()),
      reads=Some(queries.access()),
    )
    .map(_ => self.session.configuration)
  })
}

///|
fn NativeLocalHostConnection::signing_scope_in_original_open(
  self : Self,
  queries : NativeLocalJournalReadQueries,
  principal : String,
  connection : String,
) -> Result[String, NativeLocalAdoptionIssue] {
  self
  .signing_account_in_original_open(queries)
  .bind(account => {
    @host.client_local_authority_scope_body(
      account,
      self.adoption_cid,
      principal,
      connection,
    )
    .map_err(issue => local_current_material_issue(@host.Scope(issue)))
    .bind(body => local_adoption_digest(self.epoch.crypto, body))
  })
}

///|
fn NativeLocalHostConnection::select_signing_account_in_original_open(
  self : Self,
  queries : NativeLocalJournalReadQueries,
  crypto : @crypto.Library,
  selection : NativeLocalSigningInstallationSelection,
  reviewer : NativeLocalInstalledEffectReviewer?,
) -> Result[NativeLocalSigningAccountBinding, NativeLocalSigningAccountIssue] {
  guard self.session.settings.files
    .iter()
    .find_first(file => file.name == selection.key_configuration_file)
    is Some(file) else {
    return Err(SigningUnavailable)
  }
  self.select_signing_key_account(
    crypto,
    file,
    selection.checkpoint_kind,
    reviewer,
    (principal, connection) => {
      self.signing_scope_in_original_open(queries, principal, connection)
    },
    () => self.signing_account_in_original_open(queries),
  )
}

///|
fn NativeLocalSigningAccountBinding::require_current_in_original_open(
  self : Self,
  queries : NativeLocalJournalReadQueries,
) -> Result[Unit, NativeLocalSigningAccountIssue] {
  self.host
  .signing_account_in_original_open(queries)
  .map_err(_ => SigningUnavailable)
  .bind(account => self.require_account_selection_current(account))
}

///|
/// Explicit trusted initial installation of selected Signing public identities
/// and original private-file generation metadata. This reads no private key
/// body and performs no signature, issuer issue, grant adoption or use claim.
/// Ordinary open_journal remains unchanged and never discovers or enables it.
///
/// Capture is confined to the original first journal initialization. Any
/// existing marker/DB uses authenticated restore only, including when the
/// caller omits existing_only. Missing/legacy/changed originals stay refused;
/// Unknown initialization or append never mints a fresh capture on reopening.
pub fn NativeLocalAdoptionSession::open_journal_with_signing_originals(
  self : NativeLocalAdoptionSession,
  library : @sqlite.Library,
  crypto : @crypto.Library,
  ttl_ms : Double,
  max_records : Int32,
  max_snapshot_bytes : Int64,
  selections : Array[NativeLocalSigningInstallationSelection],
  max_retained_intent_bytes~ : Int64 = 67108864L,
) -> Result[NativeLocalHostConnection, NativeLocalAdoptionIssue] {
  match self.check_signing_installation_selections(selections) {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  self.open_journal_selected(
    library,
    crypto,
    ttl_ms,
    max_records,
    max_snapshot_bytes,
    selections,
    max_retained_intent_bytes~,
  )
}
