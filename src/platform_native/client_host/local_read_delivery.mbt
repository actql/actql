///|
/// This binding retains the original Run and selected installer role. The
/// fact chooses the recheck route and never supplies a current decision.
pub fn NativeLocalReadPolicyBinding::installed_original_result_read_selected(
  self : NativeLocalReadPolicyBinding,
) -> Bool {
  self.account_purpose is InstalledOriginalResultRead(_, _)
}

///|
/// Check the exact admitted selection for a delivery lookup before any sink
/// opens. Receiver custody is checked separately when the delivery starts.
pub fn NativeLocalReadPolicyBinding::authorize_selected_result_lookup(
  self : NativeLocalReadPolicyBinding,
  original : @host.ClientRequestIdentity,
  request : @result_access.NativeResultAccessRequest,
  observed_at : String,
) -> Result[Unit, NativeLocalReadBindingIssue] {
  if !self.installed_original_result_read_selected() {
    return Err(SelectionMismatch)
  }
  self.require_request_selection(original, request, observed_at)
}

///|
/// Check the current explicit selection before the existing Result owner
/// resolves a payload. Possession of an attempt or a saved grant is not allow.
pub fn NativeLocalReadPolicyBinding::authorize_read_request(
  self : NativeLocalReadPolicyBinding,
  original : @host.ClientRequestIdentity,
  request : @result_access.NativeResultAccessRequest,
  observed_at : String,
  max_output_bytes~ : Int64? = None,
) -> Result[Unit, NativeLocalReadBindingIssue] {
  self
  .read_authorized_run(original, request, observed_at, max_output_bytes~)
  .map(_ => ())
}

///|
fn NativeLocalReadPolicyBinding::read_authorized_run(
  self : NativeLocalReadPolicyBinding,
  original : @host.ClientRequestIdentity,
  request : @result_access.NativeResultAccessRequest,
  observed_at : String,
  max_output_bytes~ : Int64? = None,
) -> Result[NativeClientRunRecord, NativeLocalReadBindingIssue] {
  match self.capture {
    None =>
      self.read_authorized_run_with_reads(
        original,
        request,
        observed_at,
        max_output_bytes~,
      )
    Some(capture) =>
      read_binding_in_original_read(capture, (host, operations) => {
        if !physical_equal(host, self.host) {
          return Err(SelectionMismatch)
        }
        self.read_authorized_run_with_reads(
          original,
          request,
          observed_at,
          max_output_bytes~,
          reads=Some(operations.reads),
        )
      })
  }
}

///|
fn NativeLocalReadPolicyBinding::read_authorized_run_with_reads(
  self : NativeLocalReadPolicyBinding,
  original : @host.ClientRequestIdentity,
  request : @result_access.NativeResultAccessRequest,
  observed_at : String,
  max_output_bytes~ : Int64? = None,
  reads~ : NativeClientJournalReadAccess? = None,
) -> Result[NativeClientRunRecord, NativeLocalReadBindingIssue] {
  if max_output_bytes is Some(limit) &&
    (limit < 1 || limit > self.selection.max_bytes) {
    return Err(SelectionMismatch)
  }
  let facts : @result_access.NativeResultReadFacts = {
    request,
    public_index_entry_cid: "",
    result_manifest_cid: "",
    result_artifact_cid: "",
    result_definition_cid: "",
    material_generation_cid: "",
    observed_at,
  }
  match self.require_request(original, facts) {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  let record = match
    self.host.journal.lookup_with_reads(original, true, reads~) {
    Ok(Retained(value)) => value
    Ok(UnresolvedHistory) => return Err(Journal(CustodyLost))
    Err(issue) => return Err(Journal(issue))
  }
  if @publication.publication_contract_identity(record.definition) !=
    request.run_definition_cid {
    return Err(Journal(ForeignRun))
  }
  self.require_receiver(facts).map(_ => record)
}

///|
// Read-only transaction: missing evidence or reservation is never repaired by
// delivery authorization. The original admission must already be committed.
fn NativeLocalReadPolicyBinding::retained_read_admission(
  self : NativeLocalReadPolicyBinding,
  original : @host.ClientRequestIdentity,
  facts : @result_access.NativeResultReadFacts,
  actual_policy_cid : String,
) -> Result[
  @result_access.NativeResultReadAdmission,
  NativeLocalReadBindingIssue,
] {
  match self.capture {
    None =>
      self.retained_read_admission_with_operations(
        original, facts, actual_policy_cid,
      )
    Some(capture) =>
      read_binding_in_original_read(capture, (host, operations) => {
        if !physical_equal(host, self.host) {
          return Err(SelectionMismatch)
        }
        self.retained_read_admission_with_operations(
          original,
          facts,
          actual_policy_cid,
          operations=Some(operations),
        )
      })
  }
}

///|
fn NativeLocalReadPolicyBinding::retained_read_admission_with_operations(
  self : NativeLocalReadPolicyBinding,
  original : @host.ClientRequestIdentity,
  facts : @result_access.NativeResultReadFacts,
  actual_policy_cid : String,
  operations~ : NativeClientJournalOperationAccess? = None,
) -> Result[
  @result_access.NativeResultReadAdmission,
  NativeLocalReadBindingIssue,
] {
  let reads = operations.map(value => value.reads)
  let mut refusal : NativeLocalReadBindingIssue? = None
  let observed_bodies : Ref[NativeLocalReadAdmissionOriginals?] = Ref(None)
  if self.capture is Some(owner) &&
    owner.read_operation.may_reuse() &&
    self.host.journal.operation_active {
    // Both permissions, time/target constraints and receiver lifetime consume
    // this command's admitted originals. Only the immutable Journal packet
    // and holding are reused; no new grant or reservation is issued here.
    let bodies = match
      self.read_admission_originals(original, facts, actual_policy_cid) {
      Ok(value) => value
      Err(issue) => {
        self.forget_read_evidence()
        return Err(issue)
      }
    }
    observed_bodies.val = Some(bodies)
    if self.observed_read_evidence(original, facts, bodies) is Some(value) {
      return match self.host.journal.check_transaction_context(reads~) {
        Ok(_) => Ok(value)
        Err(issue) => {
          self.forget_read_evidence()
          Err(Journal(issue))
        }
      }
    }
  }
  let retained = self.host.journal.transaction_with_reads(
    () => {
      // Standalone callers retain the original transactional admission. The
      // active command already selected the same immutable bodies above.
      let bodies = match observed_bodies.val {
        Some(value) => value
        None =>
          match
            self.read_admission_originals(original, facts, actual_policy_cid) {
            Ok(value) => value
            Err(issue) => {
              refusal = Some(issue)
              return Err(AuthorizationDenied)
            }
          }
      }
      match
        self.host.require_retained_read_evidence_target(original, operations~) {
        Ok(_) => ()
        Err(issue) => return Err(issue)
      }
      let packet = match local_read_evidence_packet(original, bodies) {
        Ok(value) => value
        Err(issue) => return Err(issue)
      }
      guard read_client_journal_value(
          self.host.database,
          "client_local_read_evidence",
          bodies.egress.cid,
          reads,
        )
        is Ok(row) &&
        row.revision == 0L &&
        row.body == packet else {
        return Err(CustodyLost)
      }
      match self.require_receiver(facts) {
        Err(issue) => {
          refusal = Some(issue)
          Err(AuthorizationDenied)
        }
        Ok(_) => {
          observed_bodies.val = Some(bodies)
          let admission : @result_access.NativeResultReadAdmission = {
            authorization_context_cid: bodies.authorization.cid,
            data_ceiling_cid: bodies.ceiling.cid,
            egress_admission_cid: bodies.egress.cid,
            expires_at: self.expires_at,
            max_bytes: self.selection.max_bytes,
            max_uses: self.selection.max_uses,
          }
          Ok(admission)
        }
      }
    },
    reads~,
  )
  match retained {
    Ok(value) => {
      if observed_bodies.val is Some(bodies) {
        self.remember_read_evidence(original, facts, bodies, value)
      }
      Ok(value)
    }
    Err(issue) => {
      self.forget_read_evidence()
      match issue {
        issue if issue.requires_transaction_reconciliation() =>
          Err(Journal(issue))
        _ => Err(refusal.unwrap_or(Journal(issue)))
      }
    }
  }
}

///|
/// Recheck current authority and original custody before chunk disclosure or
/// receipt commit. Recompute the existing issuer's identity, without issuing
/// a replacement grant, reserving more metadata, or inventing an attempt.
pub fn NativeLocalReadPolicyBinding::authorize_read_delivery(
  self : NativeLocalReadPolicyBinding,
  original : @host.ClientRequestIdentity,
  store : @publication_store.Store,
  delivery : @result_access.NativeResultDeliveryAuthorization,
) -> Result[Unit, NativeLocalReadBindingIssue] {
  if delivery.stage != "read" &&
    delivery.stage != "receipt" &&
    delivery.stage != "table_output" {
    return Err(SelectionMismatch)
  }
  if self.capture is Some(capture) {
    match capture.check_account_after_delivery_io() {
      Ok(_) => ()
      Err(issue) => return Err(Adoption(issue))
    }
  }
  if delivery.stage == "table_output" {
    guard self.material_receiver is Some(receiver) &&
      receiver.table_output_in_flight() else {
      return Err(AuthorizationDenied)
    }
    match (self.selection.sink, self.table_stdout) {
      (Material, None) if self.selection.purpose == "cli-table" => ()
      (SDKRows, Some((stdout, _))) =>
        match
          stdout.authorize_read_request(
            original,
            { ..delivery.request, purpose: stdout.selection.purpose, },
            delivery.observed_at,
            max_output_bytes=Some(self.selection.max_bytes),
          ) {
          Ok(_) => ()
          Err(issue) => return Err(issue)
        }
      _ => return Err(AuthorizationDenied)
    }
  }
  let record = match
    self.read_authorized_run(original, delivery.request, delivery.observed_at) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let resolved = match
    local_committed_result_observation(
      store,
      delivery.request.namespace_id,
      delivery.request.authority_scope_cid,
      delivery.request.run_definition_cid,
      delivery.request.result_name,
      capture=self.capture,
    ) {
    Ok(Some(value)) => value
    Ok(None) => return Err(Journal(CustodyLost))
    Err(issue) => return Err(Journal(issue))
  }
  if delivery.public_index_entry_cid !=
    @publication.publication_contract_identity(resolved.public_index_entry) ||
    delivery.result_manifest_cid !=
    @publication.publication_contract_identity(resolved.result_manifest) {
    return Err(Journal(ForeignRun))
  }
  let facts : @result_access.NativeResultReadFacts = {
    request: delivery.request,
    public_index_entry_cid: delivery.public_index_entry_cid,
    result_manifest_cid: delivery.result_manifest_cid,
    result_artifact_cid: resolved.read.result_artifact_cid,
    result_definition_cid: resolved.read.result_definition_cid,
    material_generation_cid: resolved.read.material_generation_cid,
    observed_at: delivery.observed_at,
  }
  self.result_policy_original = None
  let policy_result = if self.capture is Some(_) {
    self.select_result_policy_from_run(
      original,
      store,
      facts,
      record,
      committed_result=Some(resolved),
    )
  } else {
    self.resolve_policy_with_committed_result(
      original,
      store,
      facts,
      Some(resolved),
    )
  }
  let policy = match policy_result {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let policy_cid = @publication.captured_effect_dependency_body_cid(policy)
  let retained = if store.uses_stamped_publication_reads() {
    self.retained_publication_read_admission(original, store, facts, policy_cid)
  } else {
    self.retained_read_admission(original, facts, policy_cid)
  }
  let admission = match retained {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let expected = match
    @publication.issue_result_read_grant(
      resolved.public_index_entry,
      resolved.result_manifest,
      [delivery.request.result_name],
      [delivery.request.format],
      delivery.request.principal_id,
      delivery.request.purpose,
      admission.data_ceiling_cid,
      admission.max_bytes,
      admission.max_uses,
      admission.expires_at,
      admission.authorization_context_cid,
      admission.egress_admission_cid,
      65536,
      8192,
      64,
    ) {
    Ok(value) => value
    Err(_) => return Err(Journal(CustodyLost))
  }
  if @publication.publication_contract_identity(expected) !=
    delivery.result_read_grant_cid {
    return Err(Journal(ForeignRun))
  }
  let saved = match
    store.read_publication_contract(
      "result_read_grant",
      delivery.result_read_grant_cid,
    ) {
    Ok(value) => value
    Err(issue) => return Err(Journal(PublicationObservation(issue)))
  }
  if @publication.publication_contract_json(saved) !=
    @publication.publication_contract_json(expected) {
    return Err(Journal(CustodyLost))
  }
  // Disclosure was authorized at this operation's entry. Trusted Store and
  // grant correspondence work preserves it; native receiver lifetime is real.
  self.require_receiver(facts)
}
