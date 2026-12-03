///|
priv struct NativeLocalResultReadAccounts {
  mut run : (@authorization.AccessTuple, @authorization.AccountOutcome)?
  mut named : (@authorization.AccessTuple, @authorization.AccountOutcome)?
  mut installed : (@authorization.AccessTuple, String?)?
}

///|
// These slots belong to the existing closed Native command capture. They are
// cleared before/after its public operation and on relevant invalidation;
// they are neither persistent authority nor a physical cleanup acknowledgement.
fn NativeLocalJournalCapture::clear_read_operation_facts(
  self : NativeLocalJournalCapture,
) -> Unit {
  self.read_operation = self.read_operation.invalidate()
  if self.opening is JournalAcquired(host) {
    host.epoch.end_operation()
    host.journal.admitted_adoption = None
    host.journal.invalidate_operation_record()
  }
  self.read_material = None
  self.result_read_accounts = None
  // Native Array.clear keeps removed elements in its backing buffer. Drop
  // those slots too: a read binding retains this capture and its original DB.
  // This cuts our references, never acknowledges any child or Library close.
  self.read_bindings.clear()
  self.read_bindings.shrink_to_fit()
  self.read_committed_results.clear()
  self.read_committed_results.shrink_to_fit()
  self.read_preimages.clear()
  self.read_preimages.shrink_to_fit()
  self.clear_read_evidence_observations()
}

///|
fn NativeLocalJournalCapture::require_current_authority_material(
  self : NativeLocalJournalCapture,
  host : NativeLocalHostConnection,
  material : @host.ClientLocalAdoptedHostMaterial[
    @sqlite.Database,
    NativeLocalAdoptionIssue,
  ],
) -> Result[Unit, NativeLocalAdoptionIssue] {
  guard self.opening is JournalAcquired(actual) && physical_equal(actual, host) else {
    return Err(CustodyLost)
  }
  if self.read_operation.is_invalidated() {
    return Err(OriginalResourceScopePending)
  }
  match self.check_original_read_lifetime() {
    Err(issue) => {
      self.clear_read_operation_facts()
      return Err(issue)
    }
    Ok(_) => ()
  }
  if self.read_operation.may_reuse() &&
    self.read_material is Some(original) &&
    !physical_equal(original, material) {
    return Err(CustodyLost)
  }
  Ok(())
}

///|
fn NativeLocalJournalCapture::operation_scope(
  self : NativeLocalJournalCapture,
  host : NativeLocalHostConnection,
  material : @host.ClientLocalAdoptedHostMaterial[
    @sqlite.Database,
    NativeLocalAdoptionIssue,
  ],
  principal : String,
  connection : String,
) -> Result[String, NativeLocalAdoptionIssue] {
  self
  .require_current_authority_material(host, material)
  .bind(_ => {
    @host.client_local_adopted_authority_scope_cid(
      material,
      host.database,
      principal,
      connection,
      retain=self.read_operation.may_reuse(),
    ).map_err(local_current_material_issue)
  })
}

///|
fn NativeLocalJournalCapture::operation_account(
  self : NativeLocalJournalCapture,
  host : NativeLocalHostConnection,
  material : @host.ClientLocalAdoptedHostMaterial[
    @sqlite.Database,
    NativeLocalAdoptionIssue,
  ],
  tuple : @authorization.AccessTuple,
) -> Result[@authorization.AccountOutcome, NativeLocalAdoptionIssue] {
  self
  .require_current_authority_material(host, material)
  .bind(_ => {
    if self.result_read_accounts is Some(_) &&
      self.read_material is Some(_) &&
      saved_result_account_tuple(tuple) {
      // The same entered Read owns this admitted Account. The physical
      // lifetime and exact material were checked above.
      return Ok(self.evaluate_read_account(host.session.configuration, tuple))
    }
    native_timing_count(35)
    @host.client_local_adopted_account_outcome(material, host.database, tuple).map_err(
      local_current_material_issue,
    )
  })
}

///|
fn saved_result_account_tuple(tuple : @authorization.AccessTuple) -> Bool {
  tuple.operation == "read" &&
  (tuple.resource == "run" || tuple.resource.has_prefix("result/"))
}

///|
// The closed Saved Result command retains one exact decision for each role.
// A separate command or failed Read retires them with the original Account.
fn NativeLocalJournalCapture::evaluate_read_account(
  self : Self,
  account : @authorization.AdmittedAccountConfiguration,
  tuple : @authorization.AccessTuple,
) -> @authorization.AccountOutcome {
  let is_run = tuple.resource == "run"
  let previous = self.result_read_accounts.bind(accounts => {
    if is_run {
      accounts.run
    } else {
      accounts.named
    }
  })
  if previous is Some((original, outcome)) && original == tuple {
    return outcome
  }
  native_timing_count(35)
  let outcome = @authorization.evaluate_account(account, tuple)
  if self.result_read_accounts is Some(accounts) {
    if is_run {
      accounts.run = Some((tuple, outcome))
    } else {
      accounts.named = Some((tuple, outcome))
    }
  }
  outcome
}

///|
fn NativeLocalJournalCapture::installed_result_read_resource(
  self : Self,
  host : NativeLocalHostConnection,
  material : @host.ClientLocalAdoptedHostMaterial[
    @sqlite.Database,
    NativeLocalAdoptionIssue,
  ],
  tuple : @authorization.AccessTuple,
) -> Result[String?, NativeLocalAdoptionIssue] {
  let accounts = self.result_read_accounts
  if accounts is Some(read) &&
    read.installed is Some((original, resource)) &&
    original == tuple {
    return Ok(resource)
  }
  let resource = @host.client_local_adopted_result_read_resource(
    material,
    host.database,
    tuple,
    true,
  ).map_err(local_current_material_issue)
  if accounts is Some(read) && resource is Ok(selected) {
    read.installed = Some((tuple, selected))
  }
  resource
}

///|
fn NativeLocalReadPolicyBinding::current_operation_fact(
  self : NativeLocalReadPolicyBinding,
) -> Result[Bool, NativeLocalReadBindingIssue] {
  guard self.capture is Some(capture) && capture.read_operation.may_reuse() else {
    return Ok(false)
  }
  match capture.check_original_read_lifetime() {
    Err(issue) => {
      capture.clear_read_operation_facts()
      return Err(Adoption(issue))
    }
    Ok(_) => ()
  }
  guard capture.opening is JournalAcquired(host) &&
    physical_equal(host, self.host) &&
    self.run_policy_original is Some((_, request, _)) &&
    @host.select_client_journal_run_row(
      host.journal.admitted_record,
      @host.client_request_scope_cid(request),
    )
    is Some(row) else {
    return Ok(false)
  }
  let revision = row.revision
  Ok(
    capture.read_bindings.any(pair => {
      physical_equal(pair.0, self) && pair.1 == revision
    }),
  )
}

///|
fn NativeLocalReadPolicyBinding::retain_current_operation_fact(
  self : NativeLocalReadPolicyBinding,
) -> Unit {
  if self.capture is Some(capture) &&
    capture.read_operation.may_reuse() &&
    self.run_policy_original is Some((_, request, _)) &&
    @host.select_client_journal_run_row(
      self.host.journal.admitted_record,
      @host.client_request_scope_cid(request),
    )
    is Some(row) {
    capture.read_bindings.push((self, row.revision))
  }
}
