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
  self.read_transfer = None
  self.read_configured_account = None
  self.clear_read_operation_observations()
}

///|
// A turn invalidates selections and permission decisions. Only the parsed
// Account belongs to the Read: each authorization fetches current bytes and
// compares them to its private copy before reusing that parsing.
fn NativeLocalJournalCapture::clear_read_operation_observations(
  self : Self,
) -> Unit {
  self.read_material = None
  self.read_accounts = None
  self.configured_decisions = None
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
    self.clear_read_operation_facts()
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
    // The lifetime and material identity above are the same checks used by
    // the adoption port's snapshot path. Reuse the CID only while its exact
    // observed originals still belong to this Journal operation.
    if self.read_operation.may_reuse() &&
      self.read_material is Some(_) &&
      material.scope_cache
      is Some((selected_principal, selected_connection, cid)) &&
      principal == selected_principal &&
      connection == selected_connection &&
      (host.journal.transaction_active || host.journal.operation_active) &&
      host.journal.admitted_adoption
      is Some(@host.Observed(database, account, account_bytes, row, generation)) &&
      physical_equal(database, host.database) &&
      physical_equal(material.store, database) &&
      physical_equal(material.account, account) &&
      material.account_original == account_bytes &&
      material.adoption.key == row.key &&
      material.adoption.body == row.body &&
      material.adoption.revision == row.revision &&
      material.generation == generation {
      return Ok(cid)
    }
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
  if self.session.authorize_account_source(tuple) is Err(issue) {
    return Err(issue)
  }
  self
  .require_current_authority_material(host, material)
  .bind(_ => {
    if self.read_operation.may_reuse() && self.read_material is Some(_) {
      return Ok(self.evaluate_read_account(host.session.configuration, tuple))
    }
    native_timing_count(35)
    @host.client_local_adopted_account_outcome(material, host.database, tuple).map_err(
      local_current_material_issue,
    )
  })
}

///|
fn NativeLocalJournalCapture::read_account_memo(
  self : Self,
  account : @authorization.AdmittedAccountConfiguration,
) -> @authorization.AccountDecisionMemo {
  // The configured authority is tied to its exact decision memo for
  // this Read. An intervening check of the installed Account must neither
  // replace it nor borrow its decisions, even for identical Account bytes.
  let configured = self.read_configured_account is Some((_, current)) &&
    physical_equal(current, account)
  let saved = if configured {
    self.configured_decisions
  } else {
    self.read_accounts
  }
  if saved is Some(memo) && memo.belongs_to(account) {
    return memo
  }
  let memo = @authorization.AccountDecisionMemo::new(account)
  if configured {
    self.configured_decisions = Some(memo)
  } else {
    self.read_accounts = Some(memo)
  }
  memo
}

///|
fn[T] observe_read_account_evaluations(
  memo : @authorization.AccountDecisionMemo,
  decide : () -> T,
) -> T {
  let before = memo.evaluation_count()
  let value = decide()
  let count = memo.evaluation_count() - before
  if count > 0 {
    native_timing_amount(35, count.to_int64())
  }
  value
}

///|
fn NativeLocalJournalCapture::evaluate_read_account(
  self : Self,
  account : @authorization.AdmittedAccountConfiguration,
  tuple : @authorization.AccessTuple,
) -> @authorization.AccountOutcome {
  let memo = self.read_account_memo(account)
  observe_read_account_evaluations(memo, () => memo.evaluate(tuple))
}

///|
fn original_read_resource_visibility(
  account : @authorization.AccountDecisionMemo?,
  principal : String,
  preparing_effect~ : Bool = false,
) -> (String, String) -> Bool {
  match account {
    None => (_, _) => false
    Some(memo) =>
      (connection, resource) => {
        observe_read_account_evaluations(memo, () => {
          let tuple : @authorization.AccessTuple = {
            principal,
            connection,
            resource,
            operation: "read",
          }
          match memo.evaluate(tuple) {
            Allow(_) => true
            Delegate(_) if preparing_effect =>
              memo.evaluate({ ..tuple, operation: "effect", })
              is (Allow(_) | Delegate(_))
            Deny(_) | Delegate(_) => false
          }
        })
      }
  }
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
  self
  .require_current_authority_material(host, material)
  .bind(_ => {
    if self.read_operation.may_reuse() && self.read_material is Some(_) {
      let memo = self.read_account_memo(host.session.configuration)
      return Ok(
        observe_read_account_evaluations(memo, () => {
          memo.local_result_read_authority_resource(tuple, true)
        }),
      )
    }
    @host.client_local_adopted_result_read_resource(
      material,
      host.database,
      tuple,
      true,
    ).map_err(local_current_material_issue)
  })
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
