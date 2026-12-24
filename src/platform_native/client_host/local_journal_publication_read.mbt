///|
/// Recheck the admitted original's submission authority before retaining its
/// publication policy. A refused recheck never enters the Policy Write.
pub fn NativeLocalJournalCapture::retain_admitted_values_policy_in_original_read(
  self : Self,
  principal : String,
  connection : String,
  scope : String,
  request : @host.ClientRequestIdentity,
  prepared : @host.PreparedClientProgram,
  compiled : @host.ClientCompiledRun,
  definition : @publication.PublicationContract,
  https_write~ : NativeLocalConfiguredHttpsWrite? = None,
) -> Result[NativeClientRunRecord, NativeLocalAdoptionIssue]? {
  let current = match https_write {
    None =>
      self.local_submission_current_in_original_read(
        principal, connection, scope,
      )
    Some(write) => write.current(self, principal, connection, scope)
  }
  if !current {
    return None
  }
  Some(
    self.retain_publication_policy_in_original_read(
      principal,
      connection,
      request,
      prepared,
      compiled,
      definition,
      https_write~,
    ),
  )
}

///|
/// Retain only the same checked Program/Run's Policy originals through the
/// existing submission Account and same Journal transaction. No publication,
/// Store payload, grant or physical-start claim is created here.
pub fn NativeLocalJournalCapture::retain_publication_policy_in_original_read(
  self : NativeLocalJournalCapture,
  principal : String,
  connection : String,
  request : @host.ClientRequestIdentity,
  prepared : @host.PreparedClientProgram,
  compiled : @host.ClientCompiledRun,
  definition : @publication.PublicationContract,
  https_write~ : NativeLocalConfiguredHttpsWrite? = None,
) -> Result[NativeClientRunRecord, NativeLocalAdoptionIssue] {
  self.with_current_adoption_material_in_original_read((
    host,
    _material,
    operations,
  ) => {
    let authority = match
      self.original_publication_submit_authority(
        host, principal, connection, request, https_write,
      ) {
      Ok(value) => value
      Err(issue) => return Err(Journal(issue))
    }
    host.journal
    .retain_publication_policy_originals(
      request,
      prepared,
      compiled,
      definition,
      authority,
      operations~,
    )
    .map_err(issue => Journal(issue))
  })
}

///|
/// Observe the actual adopted managed path under the captured full current
/// fence. Filesystem opens/ownership and their cleanup remain separate duties.
pub fn NativeLocalJournalCapture::managed_root_path_in_original_read(
  self : NativeLocalJournalCapture,
) -> Result[String?, NativeLocalAdoptionIssue] {
  match self.check_current_in_original_read() {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  guard self.opening is JournalAcquired(host) else { return Err(CustodyLost) }
  Ok(host.session.managed_root_path())
}

///|
fn NativeLocalAdoptionSession::managed_root_path(self : Self) -> String? {
  self.settings.managed.map(root => {
    if self.canonical_journal is Some(_) {
      self.parent_path
    } else {
      root.path
    }
  })
}

///|
/// Borrow the current manifest's actual managed directory identity.
pub fn NativeLocalJournalCapture::managed_root_original_in_original_read(
  self : NativeLocalJournalCapture,
) -> Result[@host.ClientLocalOriginalManagedRoot?, NativeLocalAdoptionIssue] {
  match self.check_current_in_original_read() {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  guard self.opening is JournalAcquired(host) else { return Err(CustodyLost) }
  Ok(
    host.session.settings.managed.map(root => {
      device: root.ownership.device,
      inode: root.ownership.inode,
      path: root.path,
    }),
  )
}

///|
/// Resolve the actual committed Artifact's Policy through this same original
/// Read/SQL exchange. Store facts and retained Policy bodies must still join
/// the original Run and current independent named-Result Account authority.
/// No disclosure admission, grant, payload or receipt is issued here.
pub fn NativeLocalJournalCapture::resolve_result_policy_original_in_original_read(
  self : NativeLocalJournalCapture,
  principal : String,
  connection : String,
  request : @host.ClientRequestIdentity,
  store : @publication_store.Store,
  facts : @result_access.NativeResultReadFacts,
) -> Result[@publication.CapturedEffectDependencyBody, NativeLocalAdoptionIssue] {
  self.with_current_adoption_material_in_original_read((
    host,
    _material,
    operations,
  ) => {
    host
    .resolve_result_policy_original_with_operations(
      self.crypto,
      principal,
      connection,
      request,
      store,
      facts,
      operations~,
      capture=Some(self),
    )
    .map_err(issue => Journal(issue))
  })
}
