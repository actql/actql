///|
// Same adopted Host scope and actual Account tuple. The final checks below are
// non-callback lifetime/identity predicates, not another permission evaluator.
fn named_submission_current(
  host : NativeLocalHostConnection,
  crypto : @crypto.Library,
  principal : String,
  connection : String,
  scope : String,
) -> Bool {
  host.authority_scope_cid(principal, connection, crypto) is Ok(current) &&
  current == scope &&
  host.authorize({
    principal,
    connection,
    resource: "run",
    operation: "submit",
  })
  is Ok(@authorization.Allow(_)) &&
  !host.closed &&
  !host.database_closed &&
  !host.session_closed &&
  !host.session.closed &&
  physical_equal(host.database, host.journal.database) &&
  physical_equal(host.database, host.epoch.database)
}

///|
/// Trusted Local submission entry. Namespace is the installed Local namespace;
/// actor comes from the authenticated principal, never the incoming name DATA.
/// A candidate is authenticated only after this same Journal confirms absence.
/// Retained/preparing observations never authorize preparation or continuation.
pub fn NativeLocalHostConnection::resolve_or_bind_submitted_name(
  self : NativeLocalHostConnection,
  crypto : @crypto.Library,
  principal : String,
  connection : String,
  name : String,
  intent : @host.ClientSubmittedIntent,
  candidate : NativeClientSubmissionReference?,
  now : Double,
) -> Result[NativeClientNamedSubmissionLookup, NativeClientRunJournalIssue] {
  let scope = match self.authority_scope_cid(principal, connection, crypto) {
    Ok(value) => value
    Err(_) => return Err(AuthorizationDenied)
  }
  let current = () => {
    named_submission_current(self, crypto, principal, connection, scope)
  }
  if !current() {
    return Err(AuthorizationDenied)
  }
  let (key, index) = match
    native_client_submitted_name_index("local", principal, name, scope) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  self.journal
  .resolve_submitted_name(
    self.epoch,
    key,
    index,
    intent,
    candidate,
    scope,
    now,
    current,
    standalone_journal_access(self.database),
  )
  .bind(value => if current() { Ok(value) } else { Err(AuthorizationDenied) })
}

///|
/// Resolve the original name using the same adopted policy and funded Journal
/// operations as the unnamed Submission. A retained name never starts work.
pub fn NativeLocalJournalCapture::resolve_local_submission_name_in_original_read(
  self : Self,
  policy : NativeLocalRunPolicyBinding,
  name : String,
  intent : @host.ClientSubmittedIntent,
  candidate : NativeClientSubmissionReference?,
  scope : String,
  now : Double,
  attempt_id~ : String? = None,
) -> Result[NativeClientNamedSubmissionLookup, NativeLocalAdoptionIssue] {
  self.with_original_journal_queries((host, queries) => {
    let material = match
      self.current_original_adoption_material(host, queries) {
      Ok(value) => value
      Err(issue) => return Err(issue)
    }
    guard physical_equal(policy.host, host) &&
      policy.sdk_publication_store() is Some(installation) else {
      return Err(CustodyLost)
    }
    let (principal, connection) = policy.subjects()
    let current = () => {
      self.original_submit_allowed(
        host,
        material,
        principal,
        connection,
        scope,
        https_write=policy.https_write,
      )
      is Ok(true)
    }
    if !current() {
      return Err(Journal(AuthorizationDenied))
    }
    let (key, index) = match
      native_client_submitted_name_index(
        installation.namespace_id,
        principal,
        name,
        scope,
      ) {
      Ok(value) => value
      Err(issue) => return Err(Journal(issue))
    }
    let operations = queries.operation_access()
    if candidate is None {
      // The presence check does not advance the clock or take the writer.
      // The commit path checks the same name again if preparation succeeded.
      let reads = operations.reads
      match host.journal.check_transaction_context(reads=Some(reads)) {
        Ok(_) => ()
        Err(issue) => return Err(Journal(issue))
      }
      return queries.with_original_journal_snapshot(reads, () => {
        host.journal
        .resolve_submitted_name_locked(
          host.epoch,
          key,
          index,
          intent,
          None,
          scope,
          true,
          operations,
        )
        .map_err(issue => NativeLocalAdoptionIssue::Journal(issue))
        .bind(value => {
          if current() {
            Ok(value)
          } else {
            Err(Journal(AuthorizationDenied))
          }
        })
      })
    }
    host.journal
    .resolve_submitted_name(
      host.epoch,
      key,
      index,
      intent,
      candidate,
      scope,
      now,
      current,
      operations,
      preparing_attempt=attempt_id.map(id => (installation.namespace_id, id)),
    )
    .map_err(issue => NativeLocalAdoptionIssue::Journal(issue))
    .bind(value => {
      if current() {
        Ok(value)
      } else {
        Err(Journal(AuthorizationDenied))
      }
    })
  })
}

///|
/// RunRead is independent of name lookup and the realization's Write.
fn NativeLocalJournalCapture::admit_submitted_run_read_in_original_read(
  self : Self,
  scope : String,
  principal : String,
  connection : String,
  https_write : NativeLocalConfiguredHttpsWrite?,
) -> Result[NativeLocalPolicyAuthority, NativeLocalAdoptionIssue] {
  let admitted = match https_write {
    None => self.admit_run_read_in_original_read(principal, connection)
    Some(write) => {
      guard write.authority.purpose
        is WriteConfiguredHttps(principal, _, account) &&
        account() is Some(current) else {
        return Err(Journal(AuthorizationDenied))
      }
      self.admit_configured_https_run_read_in_original_read(principal, current)
    }
  }
  admitted
  .map_err(installed_run_read_admission_issue)
  .bind(authority => {
    if authority.run_read_scope() == scope &&
      authority.belongs_to_original_run_read(self) {
      Ok(authority)
    } else {
      Err(Journal(AuthorizationDenied))
    }
  })
}

///|
/// Require live RunRead before observing an admitted Submission's original Run.
pub fn NativeLocalJournalCapture::require_submitted_run_read_in_original_read(
  self : Self,
  policy : NativeLocalRunPolicyBinding,
  scope : String,
) -> Result[Unit, NativeLocalAdoptionIssue] {
  let (principal, connection) = policy.subjects()
  self
  .admit_submitted_run_read_in_original_read(
    scope,
    principal,
    connection,
    policy.https_write,
  )
  .map(_ => ())
}
