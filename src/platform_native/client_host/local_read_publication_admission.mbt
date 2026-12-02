///|
/// Prepare evidence under the original current Journal Read; the actual
/// Publication Store installs it together with the attempt and grant use.
pub fn NativeLocalReadPolicyBinding::prepare_publication_read_admission(
  self : NativeLocalReadPolicyBinding,
  original : @host.ClientRequestIdentity,
  store : @publication_store.Store,
  facts : @result_access.NativeResultReadFacts,
) -> Result[
  (
    @result_access.NativeResultReadAdmission,
    @publication_store.NativePublicationFirstDeliveryEvidence,
  ),
  NativeLocalReadBindingIssue,
] {
  guard store.uses_stamped_publication_reads() && self.capture is Some(capture) else {
    return Err(SelectionMismatch)
  }
  let policy = match self.resolve_policy_original(original, store, facts) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let policy_cid = @publication.captured_effect_dependency_body_cid(policy)
  let prepared = read_binding_in_original_read(capture, (host, operations) => {
    if !physical_equal(host, self.host) {
      return Err(SelectionMismatch)
    }
    let bodies = match
      self.read_admission_originals(original, facts, policy_cid) {
      Ok(value) => value
      Err(issue) => return Err(issue)
    }
    let record = match
      self.host.journal.retained(original, reads=Some(operations.reads)) {
      Ok(Some(value)) => value
      Ok(None) => return Err(Journal(CustodyLost))
      Err(issue) => return Err(Journal(issue))
    }
    if @publication.publication_contract_identity(record.definition) !=
      facts.request.run_definition_cid {
      return Err(Journal(ForeignRun))
    }
    guard record.publication_policy_originals is Some(policy_wire) else {
      return Err(Journal(PublicationPolicy(@checked.MissingDependency)))
    }
    let policies = match self.host.journal.publication_originals(policy_wire) {
      Ok(value) => value
      Err(issue) => return Err(Journal(issue))
    }
    if !policies.any(body => {
        @publication.captured_effect_dependency_body_kind(body) == "data_policy" &&
        @publication.captured_effect_dependency_body_cid(body) == policy_cid
      }) {
      return Err(Journal(PublicationPolicy(@checked.MissingDependency)))
    }
    self.require_receiver(facts).map(_ => bodies)
  })
  let bodies = match prepared {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  store
  .prepare_first_delivery_evidence(
    original,
    facts.public_index_entry_cid,
    facts.request.attempt_id,
    bodies.authorization.wire,
    bodies.ceiling.wire,
    bodies.egress.wire,
    self.host.journal.max_records,
  )
  .map(evidence => (self.publication_read_admission(bodies), evidence))
  .map_err(issue => Journal(PublicationObservation(issue)))
}

///|
fn NativeLocalReadPolicyBinding::publication_read_admission(
  self : NativeLocalReadPolicyBinding,
  bodies : NativeLocalReadAdmissionOriginals,
) -> @result_access.NativeResultReadAdmission {
  {
    authorization_context_cid: bodies.authorization.cid,
    data_ceiling_cid: bodies.ceiling.cid,
    egress_admission_cid: bodies.egress.cid,
    expires_at: self.expires_at,
    max_bytes: self.selection.max_bytes,
    max_uses: self.selection.max_uses,
  }
}

///|
fn NativeLocalReadPolicyBinding::retained_publication_read_admission(
  self : NativeLocalReadPolicyBinding,
  original : @host.ClientRequestIdentity,
  store : @publication_store.Store,
  facts : @result_access.NativeResultReadFacts,
  actual_policy_cid : String,
) -> Result[
  @result_access.NativeResultReadAdmission,
  NativeLocalReadBindingIssue,
] {
  let bodies = match
    self.read_admission_originals(original, facts, actual_policy_cid) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let expected = match local_read_evidence_packet(original, bodies) {
    Ok(value) => value
    Err(issue) => return Err(Journal(issue))
  }
  match
    store.confirm_first_delivery_evidence(
      original,
      facts.request.attempt_id,
      expected,
    ) {
    Ok(_) => ()
    Err(issue) => return Err(Journal(PublicationObservation(issue)))
  }
  self.require_receiver(facts).map(_ => self.publication_read_admission(bodies))
}
