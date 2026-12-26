///|
fn NativeDebugTask::return_sample(self : Self) -> Bool {
  guard self.pending is Some(prefix) else { return true }
  guard @local.return_installed_relation_sample_prefix(prefix) is Ok(_) else {
    return false
  }
  self.pending = None
  true
}

///|
/// Only a selected relation can lend the driver's actual completion. The
/// opt-in hook runs while that output and its scratch still belong to Work.
fn NativeDebugTask::sample_hook(
  self : Self,
  index : Int32,
) -> ((@execution.ManagedCompletedOutput[Int32], @execution.CompletedOutput?) -> Unit)? {
  guard @local.installed_relation_sample_driver_requirement(self.profile, index)
    is Some(required) else {
    return None
  }
  guard @authorization.evaluate_account(self.account, {
      principal: self.access.principal,
      connection: self.access.connection,
      resource: "sample",
      operation: "capture",
    })
    is Allow(_) else {
    self.refused = required
    return None
  }
  Some((completed, original) => {
    let (bytes, nodes, depth) = file_publication_contract_limits
    let schema : @execution.RelationSchemaIdentityLimits = {
      max_bytes: bytes,
      max_nodes: nodes,
      max_depth: depth,
      max_fields: nodes,
    }
    let result = self.access.in_original_read((operations, current) => {
      guard current() is Ok(_) && (self.entry.current)() else {
        return Err(AuthorizationDenied)
      }
      let captured = @local.with_installed_committed_relation_sample(
        self.owner,
        self.profile,
        index,
        completed,
        original,
        schema,
        nodes,
        depth,
        self.entry.current,
        prefix => self.adopt_sample(prefix, operations),
        pending => self.pending = Some(pending),
      )
      Ok(captured is Ok(true))
    })
    if required && !(result is Ok(true)) {
      self.refused = true
    }
  })
}

///|
fn NativeDebugTask::adopt_sample(
  self : Self,
  prefix : @local.InstalledRelationSamplePrefix,
  operations : NativeClientJournalOperationAccess,
) -> Bool {
  guard @local.installed_relation_sample_prefix_original(self.owner, prefix)
    is Some((retention, _, port, _, _, _, _, _, _, _)) else {
    return false
  }
  @local.with_installed_relation_sample_journal(
    self.owner,
    self.profile,
    prefix,
    self.entry.current,
    (input, current, bytes) => {
      let journal = self.start.journal
      journal.transaction_with_reads(
        () => {
          self.write_sample(operations, retention, port, input, current, bytes)
        },
        reads=Some(operations.reads),
      )
      is Ok(_)
    },
  )
  is Ok(_)
}

///|
fn NativeClientRunJournal::sample_start(
  self : Self,
  observation : @host.ClientJournalDebugObservation,
  reference : @host.ClientSubmissionReferenceRecord,
  reads : NativeClientJournalReadAccess,
) -> Result[@host.ClientRelationSampleStartFacts, NativeClientRunJournalIssue] {
  observation.sample_start(
    reference,
    (namespace_name, key, max_body_bytes) => {
      self.read_bounded_journal_point(
        { key: { namespace_name, key, }, max_body_bytes, },
        Some(reads),
      )
    },
    CustodyLost,
    true,
  )
}

///|
fn NativeDebugTask::write_sample(
  self : Self,
  operations : NativeClientJournalOperationAccess,
  retention : @local.InstalledRelationSampleRetention,
  port : String,
  input : @local.InstalledRelationSampleAdoptionInput,
  current : () -> Bool,
  funded : Int32,
) -> Result[Unit, NativeClientRunJournalIssue] {
  let journal = self.start.journal
  let reads = operations.reads
  let accepted = self.entry.accepted
  guard current() else { return Err(AuthorizationDenied) }
  journal.invalidate_operation_submission()
  guard journal.retained_submission_with_run(
      accepted.reference,
      reads=Some(reads),
    )
    is Ok(Some((submitted, Some(run)))) &&
    submitted.revision == accepted.revision &&
    submitted.run_state_original is None &&
    run.debug_park is None &&
    run.checkpoint is None &&
    @host.client_submitted_intent_cid(submitted.intent) ==
    @host.client_submitted_intent_cid(accepted.intent) else {
    return Err(CustodyLost)
  }
  let observed : @host.ClientJournalDebugObservation = {
    run: run.journal_encoding(None),
    revision: run.revision,
    intent: submitted.intent,
    state: None,
  }
  let facts = match
    journal.sample_start(observed, accepted.reference.original, reads) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let start = facts.original
  guard !facts.cancellation_requested &&
    !facts.terminal &&
    start.start_revision == self.start_revision &&
    start.run_definition_cid == self.start.definition_cid &&
    start.control_admission_cid == retention.control_admission_cid &&
    start.resolved_profile_cid == retention.resolved_profile_cid &&
    facts.lookup_expires_at is Some(deadline) &&
    @values.timestamp_epoch_milliseconds(deadline) is Some(lookup) &&
    @values.timestamp_epoch_milliseconds(facts.valid_until) is Some(until) &&
    self.entry.epoch.debug_observed_at(reads) is Ok(at) &&
    @values.timestamp_epoch_milliseconds(at) is Some(now) else {
    return Err(CustodyLost)
  }
  let expires = Int64::min(
    Int64::min(lookup, until),
    now + retention.limits.ttl_seconds * 1000L,
  )
  guard expires > now else { return Err(AuthorizationDenied) }
  let key = @host.client_request_scope_cid(run.request)
  let generation = @publication.run_evidence_value_identity(
    input.source_generation,
  )
  let (total, count) = match
    journal.database.sample_append_position(key, generation) {
    Ok(pair) => pair
    Err(issue) => return Err(Physical(issue))
  }
  guard total < journal.max_records.to_int64() &&
    count < retention.limits.max_artifacts else {
    return Err(CapacityExceeded)
  }
  let reference = @publication.run_evidence_value_identity(input.reference)
  let body : Json = {
    "version": "actql-sample-adoption-receipt/0.1",
    "run_ref": {
      "namespaceId": start.namespace_id,
      "authorityScopeCid": start.authority_scope_cid,
      "runDefinitionCid": start.run_definition_cid,
    },
    "sample_ref_cid": reference,
    "adoption": "retained_relation_prefix",
    "expires_at_epoch_ms": expires.to_string(),
  }
  guard @local.installed_sample_proof_limits(
      "sample_adoption_receipt",
      start.namespace_id,
    )
    is Some((bound, nodes, depth)) &&
    bound <= 2147483647L &&
    @publication.seal_run_evidence_value(
      "sample_adoption_receipt",
      body.stringify(),
      bound.to_int(),
      nodes,
      depth,
    )
    is Ok(receipt) else {
    return Err(CustodyLost)
  }
  let wire = original => {
    @utf8.encode(@publication.run_evidence_value_json(original))
  }
  let payload : @host.ClientRelationSamplePayload = {
    source_generation: wire(input.source_generation),
    capture: wire(input.capture),
    emission: wire(input.emission),
    reference: wire(input.reference),
    relation: @utf8.encode(@encode.document_text(input.relation)),
  }
  let retained = wire(receipt)
  guard @host.client_relation_sample_adoption_extent(retained, Some(payload)) <=
    funded.to_int64() +
    @host.CLIENT_RELATION_SAMPLE_ADOPTION_PREFIX_BYTES.to_int64() &&
    @host.encode_client_relation_sample_adoption(
      {
        run_definition_cid: start.run_definition_cid,
        sample_ref_cid: reference,
        source_generation_cid: generation,
        original_capture_cid: @publication.run_evidence_value_identity(
          input.capture,
        ),
        emission_provenance_cid: @publication.run_evidence_value_identity(
          input.emission,
        ),
        output_port_id: port,
        expires_at: expires,
        journal_receipt_ordinal: total + 1L,
        run_receipt_ordinal: count + 1L,
      },
      retained,
      Some(payload),
    )
    is Some(encoded) &&
    current() else {
    return Err(CustodyLost)
  }
  match
    apply_client_journal_mutation(
      journal.database,
      {
        target: {
          namespace_name: @host.CLIENT_RELATION_SAMPLE_ADOPTIONS,
          key: key + "/" + reference,
        },
        expected_revision: None,
        body: encoded,
      },
      operations,
    ) {
    Err(issue) => Err(Physical(issue))
    Ok(_) => if current() { Ok(()) } else { Err(AuthorizationDenied) }
  }
}
