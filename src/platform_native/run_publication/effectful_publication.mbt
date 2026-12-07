///|
/// SAME admitted Effectful completion and its original Result contracts.
/// This is DATA, not a new Client Request, execution, authority or payload ACK.
/// Caller arrays remain borrowed through the synchronous publication call.
pub(all) struct NativeEffectfulPublicationEvidence {
  final_evidence : @publication.EffectfulFinalRunEvidence
  run_definition : @publication.PublicationContract
  invocation : @publication.PublicationContract
  definitions : Array[@publication.PublicationContract]
  artifacts : Array[@publication.PublicationContract]
  derivations : Array[@publication.PublicationContract]
  orderings : Array[@publication.PublicationContract]
  retentions : Array[@publication.PublicationContract]
  bindings : Array[@publication.PublicationContract]
  binding_schema_wires : Array[String]
  manifest : @publication.PublicationContract
  receipt : @publication.PublicationContract
  captured_run : @publication.PublicationContract
}

///|
fn require_effectful_publication_materials(
  service : NativeRunPublicationService,
  evidence : NativeEffectfulPublicationEvidence,
) -> Result[Unit, NativeRunPublicationIssue] {
  if evidence.bindings.length() != evidence.binding_schema_wires.length() {
    return Err(InvalidConfiguration)
  }
  @publication.validate_retained_effectful_publication_materials(
    evidence.final_evidence,
    evidence.run_definition,
    evidence.invocation,
    evidence.definitions,
    evidence.artifacts,
    evidence.derivations,
    evidence.orderings,
    evidence.retentions,
    evidence.manifest,
    evidence.receipt,
    evidence.captured_run,
    limits=Some((service.max_wire_bytes, service.max_nodes, service.max_depth)),
  ).map_err(issue => Commit(issue))
}

///|
/// The original private preparation was retained before any output writer.
struct NativeEffectfulRunPublicationPreparation {
  request : @publication.PublicationContract
  attempt : @publication.PublicationContract
  material_generations : Array[String]
}

///|
pub fn NativeEffectfulRunPublicationPreparation::publication_attempt(
  self : Self,
) -> @publication.PublicationContract {
  self.attempt
}

///|
/// Issue only the original Run's publication-operation request/attempt before
/// payload persistence. Business Request/Model/Source originals are unchanged.
pub fn prepare_effectful_run_publication_native(
  service : NativeRunPublicationService,
  evidence : NativeEffectfulPublicationEvidence,
  intent : NativeRunPublicationIntent,
  occurrence : NativeRunPublicationOccurrence,
  material_generations : Array[String],
) -> Result[NativeEffectfulRunPublicationPreparation, NativeRunPublicationIssue] {
  match require_effectful_publication_materials(service, evidence) {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  let request = match
    issue_request(
      service,
      evidence.run_definition,
      evidence.definitions,
      intent,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  match
    authorize(
      service,
      intent,
      evidence.run_definition,
      request,
      "request",
      None,
    ) {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  let attempt = match
    issuance_result(
      @publication.issue_publication_attempt(
        request,
        evidence.run_definition,
        occurrence.attempt_id,
        occurrence.fence_cid,
        occurrence.external_idempotency_key,
        occurrence.started_at,
        service.max_wire_bytes,
        service.max_nodes,
        service.max_depth,
      ),
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let prepared : @store.NativePreparedFilePublication = {
    request,
    attempt,
    receipt: evidence.receipt,
    committed_at: occurrence.committed_at,
    material_generations,
  }
  match
    service.store.retain_prepared_file_publication(
      prepared,
      service.max_wire_bytes,
      service.max_nodes,
      service.max_depth,
    ) {
    Ok(_) =>
      Ok({
        request,
        attempt,
        material_generations: material_generations.copy(),
      })
    Err(issue) => Err(Store(issue))
  }
}

///|
fn validate_existing_effectful_commit(
  service : NativeRunPublicationService,
  evidence : NativeEffectfulPublicationEvidence,
  request : @publication.PublicationContract,
  index : @publication.PublicationContract,
) -> Result[
  (@publication.PublicationContract, NativeRunPublicationResult),
  NativeRunPublicationIssue,
] {
  match require_effectful_publication_materials(service, evidence) {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  let projected = match
    projection_result(@publication.project_public_index_read(index)) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let stored_request = match
    store_result(
      service.store.read_publication_contract(
        "publication_request",
        projected.publication_request_cid,
      ),
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  if @publication.publication_contract_identity(stored_request) !=
    @publication.publication_contract_identity(request) {
    return Err(CommitConflict)
  }
  let stored_attempt = match
    store_result(
      service.store.read_publication_contract(
        "publication_attempt",
        projected.publication_attempt_cid,
      ),
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let checked = @publication.validate_retained_effectful_publication_commit(
    evidence.final_evidence,
    evidence.bindings,
    stored_request,
    stored_attempt,
    index,
  ).map_err(issue => {
    NativeRunPublicationIssue::Store(@store.EffectfulPublication(issue))
  })
  match checked {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  let validated : NativeRunPublicationResult = {
    public_index_entry_cid: @publication.publication_contract_identity(index),
    publication_request_cid: projected.publication_request_cid,
    publication_attempt_cid: projected.publication_attempt_cid,
    committed: false,
    idempotent: true,
  }
  Ok((stored_attempt, validated))
}

///|
fn observe_existing_effectful_commit(
  service : NativeRunPublicationService,
  evidence : NativeEffectfulPublicationEvidence,
  intent : NativeRunPublicationIntent,
  request : @publication.PublicationContract,
) -> Result[
  (
    @publication.PublicationContract,
    @publication.PublicationContract,
    NativeRunPublicationResult,
  )?,
  NativeRunPublicationIssue,
] {
  let existing = match
    store_result(
      service.store.inspect_committed_publication(
        intent.namespace_id,
        intent.authority_scope_cid,
        @publication.publication_contract_identity(evidence.run_definition),
        service.max_wire_bytes,
        service.max_nodes,
        service.max_depth,
      ),
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  match existing {
    None => Ok(None)
    Some(index) =>
      // This is a stored validator-admitted index, including a legitimate
      // earlier attempt of this original request. Do not expose unvalidated
      // retained references to the Host publication callback.
      validate_existing_effectful_commit(service, evidence, request, index).map(validated => {
          Some((validated.0, index, validated.1))
        },
      )
  }
}

///|
// The cancellation owner can only observe; it never enters attempt issuance.
fn inspect_existing_effectful_commit(
  service : NativeRunPublicationService,
  evidence : NativeEffectfulPublicationEvidence,
  intent : NativeRunPublicationIntent,
  request : @publication.PublicationContract,
) -> Result[NativeRunPublicationResult?, NativeRunPublicationIssue] {
  match observe_existing_effectful_commit(service, evidence, intent, request) {
    Ok(None) => Ok(None)
    Err(issue) => Err(issue)
    Ok(Some((attempt, index, result))) => {
      let scope = match
        native_publication_publisher_scope(
          service,
          intent,
          evidence.run_definition,
          request,
        ) {
        Ok(value) => value
        Err(issue) => return Err(issue)
      }
      scope
      .bind_attempt(request, attempt)
      .bind(port => {
        port
        .check(
          request,
          attempt,
          scope.store_authority,
          ReturnCommitted,
          Some(index),
        )
        .map_err(scope.denied)
      })
      .map(_ => Some(result))
    }
  }
}

///|
fn drive_native_effectful_publication_request(
  service : NativeRunPublicationService,
  evidence : NativeEffectfulPublicationEvidence,
  intent : NativeRunPublicationIntent,
  request : @publication.PublicationContract,
  issue_attempt : () -> Result[
    @publication.PublicationContract,
    NativeRunPublicationIssue,
  ],
  committed_at : String,
) -> Result[NativeRunPublicationResult, NativeRunPublicationIssue] {
  let scope = match
    native_publication_publisher_scope(
      service,
      intent,
      evidence.run_definition,
      request,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  @publication.drive_publication_publisher_request(
    request,
    scope.store_authority,
    scope.current,
    scope.authorize,
    scope.denied,
    () => observe_existing_effectful_commit(service, evidence, intent, request),
    issue_attempt,
    (port, attempt) => {
      commit_new_effectful_run_native(
        service, evidence, intent, request, attempt, committed_at, scope, port,
      )
    },
  )
}

///|
fn commit_new_effectful_run_native(
  service : NativeRunPublicationService,
  evidence : NativeEffectfulPublicationEvidence,
  intent : NativeRunPublicationIntent,
  request : @publication.PublicationContract,
  attempt : @publication.PublicationContract,
  committed_at : String,
  scope : NativePublicationPublisherScope,
  port : @publication.PublicationPublisherPort,
) -> Result[NativeRunPublicationResult, NativeRunPublicationIssue] {
  match require_effectful_publication_materials(service, evidence) {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  let index = match
    issuance_result(
      @publication.issue_public_index_entry(
        evidence.run_definition,
        evidence.invocation,
        evidence.manifest,
        evidence.receipt,
        evidence.captured_run,
        evidence.bindings,
        request,
        attempt,
        committed_at,
        service.max_wire_bytes,
        service.max_nodes,
        service.max_depth,
      ),
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  commit_effectful_index_native(
    service,
    evidence,
    intent,
    request,
    attempt,
    index,
    () => Ok((scope, port)),
  )
}

///|
fn commit_effectful_index_native(
  service : NativeRunPublicationService,
  evidence : NativeEffectfulPublicationEvidence,
  intent : NativeRunPublicationIntent,
  request : @publication.PublicationContract,
  attempt : @publication.PublicationContract,
  index : @publication.PublicationContract,
  bind_in_original_fence : () -> Result[
    (NativePublicationPublisherScope, @publication.PublicationPublisherPort),
    NativeRunPublicationIssue,
  ],
  recover_prepared~ : (() -> Bool)? = None,
) -> Result[NativeRunPublicationResult, NativeRunPublicationIssue] {
  (service.commit_guard)(journal_write => {
    let (scope, port) = match bind_in_original_fence() {
      Ok(value) => value
      Err(issue) => return Err(issue)
    }
    port.drive_commit(
      request,
      attempt,
      scope.store_authority,
      index,
      scope.denied,
      () => {
        let committed_write = match
          service.original_committed_write(request, journal_write) {
          Ok(value) => value
          Err(issue) => return @publication.Refused(issue)
        }
        let committed = match committed_write {
          None =>
            service.store.commit_publication(
              evidence.run_definition,
              evidence.invocation,
              evidence.definitions,
              evidence.artifacts,
              evidence.derivations,
              evidence.orderings,
              evidence.retentions,
              evidence.bindings,
              evidence.binding_schema_wires,
              evidence.manifest,
              evidence.receipt,
              evidence.captured_run,
              request,
              attempt,
              index,
              service.max_wire_bytes,
              service.max_nodes,
              service.max_depth,
              effectful=Some(evidence.final_evidence),
              recover_prepared~,
            )
          Some((write, context)) =>
            service.store.commit_publication_with_write(
              evidence.run_definition,
              evidence.invocation,
              evidence.definitions,
              evidence.artifacts,
              evidence.derivations,
              evidence.orderings,
              evidence.retentions,
              evidence.bindings,
              evidence.binding_schema_wires,
              evidence.manifest,
              evidence.receipt,
              evidence.captured_run,
              request,
              attempt,
              index,
              service.max_wire_bytes,
              service.max_nodes,
              service.max_depth,
              effectful=Some(evidence.final_evidence),
              recover_prepared~,
              write,
              context,
            )
        }
        match
          native_publication_physical_commit(
            committed,
            request,
            attempt,
            journal_write=committed_write is Some(_),
          ) {
          // The recovery lease binds this exact prepared occurrence.
          // A different committed index may not replace that occurrence.
          @publication.DefiniteIndexConflict(issue) if recover_prepared
            is Some(_) => @publication.Refused(issue)
          outcome => outcome
        }
      },
      () => {
        observe_existing_effectful_commit(service, evidence, intent, request)
      },
    )
  })
}

///|
/// Reuse the original Request, attempt and index. The Store verifies the
/// private locator and the original durable bodies again inside commit.
pub fn commit_recovered_effectful_index_native(
  service : NativeRunPublicationService,
  evidence : NativeEffectfulPublicationEvidence,
  intent : NativeRunPublicationIntent,
  request : @publication.PublicationContract,
  attempt : @publication.PublicationContract,
  index : @publication.PublicationContract,
  lease_current : () -> Bool,
) -> Result[NativeRunPublicationResult, NativeRunPublicationIssue] {
  commit_effectful_index_native(
    service,
    evidence,
    intent,
    request,
    attempt,
    index,
    () => {
      native_publication_publisher_scope(
        service,
        intent,
        evidence.run_definition,
        request,
      ).bind(scope => {
        scope.bind_attempt(request, attempt).map(port => (scope, port))
      })
    },
    recover_prepared=Some(lease_current),
  )
}

///|
/// Commit a prepared occurrence after every Result payload and Run-bound
/// evidence contract exists. The preparation is re-derived and compared, so
/// a foreign request or attempt cannot be substituted between the two phases.
pub fn commit_prepared_effectful_run_publication_native(
  service : NativeRunPublicationService,
  evidence : NativeEffectfulPublicationEvidence,
  intent : NativeRunPublicationIntent,
  occurrence : NativeRunPublicationOccurrence,
  preparation : NativeEffectfulRunPublicationPreparation,
) -> Result[NativeRunPublicationResult, NativeRunPublicationIssue] {
  match require_effectful_publication_materials(service, evidence) {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  let expected_request = match
    issue_request(
      service,
      evidence.run_definition,
      evidence.definitions,
      intent,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  if @publication.publication_contract_identity(expected_request) !=
    @publication.publication_contract_identity(preparation.request) {
    return Err(CommitConflict)
  }
  drive_native_effectful_publication_request(
    service,
    evidence,
    intent,
    preparation.request,
    () => {
      let expected_attempt = match
        issuance_result(
          @publication.issue_publication_attempt(
            preparation.request,
            evidence.run_definition,
            occurrence.attempt_id,
            occurrence.fence_cid,
            occurrence.external_idempotency_key,
            occurrence.started_at,
            service.max_wire_bytes,
            service.max_nodes,
            service.max_depth,
          ),
        ) {
        Ok(value) => value
        Err(issue) => return Err(issue)
      }
      if @publication.publication_contract_identity(expected_attempt) !=
        @publication.publication_contract_identity(preparation.attempt) {
        Err(CommitConflict)
      } else {
        Ok(preparation.attempt)
      }
    },
    occurrence.committed_at,
  )
}

///|
/// Publish one complete Effectful Run. The method reconciles an existing
/// scoped commit before issuing a new occurrence. A concurrent winner is
/// re-read and validated instead of being replaced or silently retried.
pub fn publish_effectful_run_native(
  service : NativeRunPublicationService,
  evidence : NativeEffectfulPublicationEvidence,
  intent : NativeRunPublicationIntent,
  occurrence : NativeRunPublicationOccurrence,
) -> Result[NativeRunPublicationResult, NativeRunPublicationIssue] {
  match require_effectful_publication_materials(service, evidence) {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  let request = match
    issue_request(
      service,
      evidence.run_definition,
      evidence.definitions,
      intent,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  drive_native_effectful_publication_request(
    service,
    evidence,
    intent,
    request,
    () => {
      issuance_result(
        @publication.issue_publication_attempt(
          request,
          evidence.run_definition,
          occurrence.attempt_id,
          occurrence.fence_cid,
          occurrence.external_idempotency_key,
          occurrence.started_at,
          service.max_wire_bytes,
          service.max_nodes,
          service.max_depth,
        ),
      )
    },
    occurrence.committed_at,
  )
}
