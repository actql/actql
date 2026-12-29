///|
// Only the closed current/selection/target-read predicates below join a live
// Journal snapshot. The Store is called after this snapshot has returned;
// disclosure, delivery and mutation retain their own operation boundaries.
fn[T] read_binding_in_journal_snapshot(
  journal : NativeClientRunJournal,
  reads : NativeClientJournalReadAccess,
  call : () -> Result[T, NativeLocalReadBindingIssue],
) -> Result[T, NativeLocalReadBindingIssue] {
  if journal.fenced ||
    client_journal_transaction_fenced(journal.database, Some(reads)) {
    return Err(Journal(Fenced))
  }
  if journal.transaction_active || journal.operation_active {
    return call()
  }
  let output : Ref[Result[T, NativeLocalReadBindingIssue]?] = Ref(None)
  let result = journal.transaction_with_reads(
    () => {
      let result = call()
      output.val = Some(result)
      match result {
        Ok(value) => Ok(value)
        Err(Journal(issue)) => Err(issue)
        Err(_) => Err(AuthorizationDenied)
      }
    },
    reads=Some(reads),
  )
  match (result, output.val) {
    (Err(issue), original) if issue.requires_transaction_reconciliation() =>
      Err(
        OriginalRead(
          match original {
            Some(Err(issue)) => Some(issue)
            _ => None
          },
          Journal(issue),
        ),
      )
    (Err(_), Some(Err(issue))) => Err(issue)
    (Err(issue), _) => Err(Journal(issue))
    (Ok(value), _) => Ok(value)
  }
}

///|
// The surrounding original current admission checked this immutable selected
// list. Selecting it again does not reopen its file or bind another capture.
fn NativeLocalReadPolicyBinding::file_from_snapshot(
  self : NativeLocalReadPolicyBinding,
) -> Result[Bytes, NativeLocalAdoptionIssue] {
  match
    self.host.session.settings.files
    .iter()
    .find_first(file => file.name == self.file.name) {
    Some(file) => Ok(file.body)
    None => Err(CustodyLost)
  }
}

///|
// Check current custody and request constraints before consulting the
// independent Run and Result decisions for this original Account.
fn NativeLocalReadPolicyBinding::require_request_in_snapshot(
  self : NativeLocalReadPolicyBinding,
  original : @host.ClientRequestIdentity,
  request : @result_access.NativeResultAccessRequest,
  observed_at : String,
  material : NativeLocalAdoptionMaterial,
  reads : NativeClientJournalReadAccess,
  describe~ : Bool = false,
) -> Result[Unit, NativeLocalReadBindingIssue] {
  match self.require_current_in_snapshot(material, reads) {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  match
    self.require_request_constraints(original, request, observed_at, describe~) {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  match self.capture {
    None =>
      if native_local_policy_account_allowed(
          material,
          self.host.database,
          self.principal,
          self.connection,
          ReadResultPolicy(request.result_name),
        ) {
        Ok(())
      } else {
        Err(Journal(AuthorizationDenied))
      }
    Some(capture) => {
      if self.account_purpose
        is (ConfiguredHttpsResultDescription(authority)
        | ConfiguredHttpsResultDelivery(authority)) {
        return if authority.purpose is ReadResultPolicy(name) &&
          name == request.result_name &&
          authority.belongs_to_original_read(capture) &&
          (match authority.transfer {
            None => true
            Some(read) => read.matches(request.run_definition_cid, Some(name))
          }) {
          Ok(())
        } else {
          Err(Journal(AuthorizationDenied))
        }
      }
      if capture.read_transfer is Some(read) {
        let subject = request.run_definition_cid
        match
          capture.observed_run_allowed(
            self.host,
            material,
            self.principal,
            self.connection,
            subject,
            self.scope,
          ) {
          Ok(true) => ()
          Ok(false) => return Err(Journal(AuthorizationDenied))
          Err(issue) => return Err(Adoption(issue))
        }
        let named : @authorization.AccessTuple = {
          principal: self.principal,
          connection: self.connection,
          resource: "result/" + request.result_name,
          operation: "read",
        }
        let installed = self.account_purpose
          is InstalledOriginalResultRead(_, _)
        return if read.admission.result_read_resource(
            material.account,
            named,
            subject,
            self.scope,
            installed,
          )
          is Some(_) {
          Ok(())
        } else {
          Err(Journal(AuthorizationDenied))
        }
      }
      if self.account_purpose is InstalledOriginalResultRead(_, _) {
        let run_tuple : @authorization.AccessTuple = {
          principal: self.principal,
          connection: self.connection,
          resource: "run",
          operation: "read",
        }
        match capture.operation_account(self.host, material, run_tuple) {
          Ok(@authorization.Allow(_)) => ()
          Ok(_) => return Err(Journal(AuthorizationDenied))
          Err(issue) => return Err(Adoption(issue))
        }
        let named = { ..run_tuple, resource: "result/" + request.result_name, }
        return match
          capture.installed_result_read_resource(self.host, material, named) {
          Ok(Some(resource)) if resource ==
            @authorization.local_original_result_read_resource => Ok(())
          Ok(_) => Err(Journal(AuthorizationDenied))
          Err(issue) => Err(Adoption(issue))
        }
      }
      for resource in ["run", "result/" + request.result_name] {
        match
          capture.operation_account(self.host, material, {
            principal: self.principal,
            connection: self.connection,
            resource,
            operation: "read",
          }) {
          Ok(@authorization.Allow(_)) => ()
          Ok(_) => return Err(Journal(AuthorizationDenied))
          Err(issue) => return Err(Adoption(issue))
        }
      }
      Ok(())
    }
  }
}

///|
fn NativeLocalReadPolicyBinding::require_current_in_snapshot(
  self : NativeLocalReadPolicyBinding,
  material : NativeLocalAdoptionMaterial,
  reads : NativeClientJournalReadAccess,
) -> Result[Unit, NativeLocalReadBindingIssue] {
  match self.current_operation_fact() {
    Ok(true) => return Ok(())
    Ok(false) => ()
    Err(issue) => return Err(issue)
  }
  let scope = match self.capture {
    Some(capture) if self.account_purpose
      is (ConfiguredHttpsResultDescription(authority)
      | ConfiguredHttpsResultDelivery(authority)) =>
      if authority.belongs_to_original_read(capture) {
        Ok(authority.scope)
      } else {
        Err(
          NativeLocalAdoptionIssue::Journal(
            NativeClientRunJournalIssue::AuthorizationDenied,
          ),
        )
      }
    Some(capture) =>
      capture.operation_scope(
        self.host,
        material,
        self.principal,
        self.connection,
      )
    None =>
      @host.client_local_adopted_authority_scope_cid(
        material,
        self.host.database,
        self.principal,
        self.connection,
      ).map_err(local_current_material_issue)
  }
  let scope = match scope {
    Ok(value) => value
    Err(issue) => return Err(Adoption(issue))
  }
  let result = self.require_current_with_facts(
    scope,
    self.file_from_snapshot(),
    reads=Some(reads),
  )
  if result is Ok(_) {
    self.retain_current_operation_fact()
  }
  result
}

///|
// The committed Result is observed after the Journal transaction ends. On
// the combined Store, it uses the same original Read.
fn NativeLocalReadPolicyBinding::resolve_policy_from_snapshot(
  self : NativeLocalReadPolicyBinding,
  capture : NativeLocalJournalCapture,
  original : @host.ClientRequestIdentity,
  store : @publication_store.Store,
  facts : @result_access.NativeResultReadFacts,
  committed_result~ : @publication_store.NativeCommittedResult? = None,
  before_receiver~ : Bool = false,
) -> Result[
  @publication.CapturedEffectDependencyBody,
  NativeLocalReadBindingIssue,
] {
  if before_receiver &&
    (
      !(self.account_purpose is InstalledOriginalResultRead(_, _)) ||
      committed_result is None
    ) {
    return Err(SelectionMismatch)
  }
  read_binding_with_material_in_original_read(capture, (
    host,
    material,
    operations,
  ) => {
    if !physical_equal(host, self.host) {
      return Err(SelectionMismatch)
    }
    let record = match
      read_binding_in_journal_snapshot(host.journal, operations.reads, () => {
        if !before_receiver {
          match self.require_output_destination() {
            Ok(_) => ()
            Err(issue) => return Err(issue)
          }
        }
        match
          self.require_request_in_snapshot(
            original,
            facts.request,
            facts.observed_at,
            material,
            operations.reads,
          ) {
          Ok(_) => ()
          Err(issue) => return Err(issue)
        }
        match
          host.journal.lookup_with_reads(
            original,
            true,
            reads=Some(operations.reads),
          ) {
          Ok(Retained(value)) => Ok(value)
          Ok(UnresolvedHistory) => Err(Journal(CustodyLost))
          Err(issue) => Err(Journal(issue))
        }
      }) {
      Ok(value) => value
      Err(issue) => return Err(issue)
    }
    let resolved = match
      observe_installed_committed_result(
        store,
        record,
        facts.request,
        self.scope,
        self.capture,
        committed_result,
        operations.publication_read,
      ) {
      Ok(value) => value
      Err(issue) => return Err(Journal(issue))
    }
    self.select_result_policy_from_run(original, facts, record, resolved)
  })
}

///|
// The caller already observed the installed Store under the Run's authority.
fn NativeLocalReadPolicyBinding::select_result_policy_from_run(
  self : NativeLocalReadPolicyBinding,
  original : @host.ClientRequestIdentity,
  facts : @result_access.NativeResultReadFacts,
  record : NativeClientRunRecord,
  resolved : @publication_store.NativeCommittedResult,
) -> Result[
  @publication.CapturedEffectDependencyBody,
  NativeLocalReadBindingIssue,
] {
  if !committed_result_matches_facts(resolved, facts) {
    return Err(Journal(ForeignRun))
  }
  let (wire, comparison) = match
    extract_admitted_run_policy_wire(record, original) {
    Ok(value) => value
    Err(issue) => return Err(Journal(issue))
  }
  let body = match
    self.host.journal.select_publication_policy(
      wire,
      comparison,
      resolved.read.effective_data_policy_cid,
    ) {
    Ok(value) => value
    Err(issue) => return Err(Journal(issue))
  }
  self.retain_result_policy_original(original, facts, body).map(_ => body)
}
