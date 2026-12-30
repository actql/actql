///|
pub(all) struct NativeSavedResultReadObservation[Cause] {
  artifact_cid : String?
  reply : Result[
    NativeSavedResultReadReply,
    @host.ClientSavedResultReadIssue[Cause],
  ]
}

///|
/// Prepare the opening Core reply inside the captured Read. The CLI returns
/// the enclosing capture before Core can stage START or open the material.
pub fn[Cause] NativeLocalReadPolicyBinding::read_saved_result_in_original_read(
  self : Self,
  run : NativeClientOriginalRunSelection,
  store : @publication_store.Store,
  namespace_id : String,
  request : @host.ClientSavedResultReadRequest,
  at : String,
  cause : (NativeSavedResultCause) -> Cause,
  file~ : (String, String, String)? = None,
) -> NativeSavedResultReadObservation[Cause] {
  if self.account_purpose is ConfiguredHttpsResultDescription(_) {
    return { artifact_cid: None, reply: Err(SavedResultAccessDenied), }
  }
  let artifact = Ref(None)
  let reply = self.with_saved_result_original_in_original_read(
    run,
    store,
    namespace_id,
    request,
    at,
    cause,
    (store_read, record, original, target, read, denied) => {
      let prepared = if self.account_purpose is ConfiguredHttpsResultDelivery(_) {
        prepare_configured_https_delivery_materials(
          self, store, record, original, request, at, read, cause,
        )
      } else {
        self.prepare_saved_result_read_materials(
          store, store_read, record, original, target, request, at, read, cause,
          denied, file, artifact,
        )
      }
      prepared.bind(prepared => {
        let (materials, evidence) = prepared
        @host.prepare_client_saved_result_read(
          request,
          at,
          materials,
          evidence,
          key => {
            read(key).map_err(issue => cause(SavedResultNativeStore(issue)))
          },
        ).map(original => @host.ClientJournalReadReply::{
          original: @host.SavedResultReadOriginal(original),
          stamp: None,
        })
      })
    },
  )
  match reply {
    Ok(reply) => { artifact_cid: artifact.val, reply, }
    Err(issue) => { artifact_cid: None, reply: Err(issue), }
  }
}

///|
type NativeSavedResultBodyRead = (@host.ClientJournalPhysicalBodyTarget) -> Result[
  @host.ClientJournalPhysicalRow?,
  @publication_store.NativePublicationStoreIssue,
]

///|
fn[T, Cause] NativeLocalReadPolicyBinding::with_saved_result_original_in_original_read(
  self : Self,
  run : NativeClientOriginalRunSelection,
  store : @publication_store.Store,
  namespace_id : String,
  request : @host.ClientSavedResultReadRequest,
  at : String,
  cause : (NativeSavedResultCause) -> Cause,
  project : (
    @sqlite.NativeStoreRead,
    NativeClientRunRecord,
    @host.ClientCommittedResultRead,
    @result_access.NativeResultAccessRequest,
    NativeSavedResultBodyRead,
    (NativeLocalReadBindingIssue) -> @host.ClientSavedResultReadIssue[Cause],
  ) -> Result[T, @host.ClientSavedResultReadIssue[Cause]],
  describe~ : Bool = false,
) -> Result[
  Result[T, @host.ClientSavedResultReadIssue[Cause]],
  @host.ClientSavedResultReadIssue[Cause],
] {
  guard self.capture is Some(capture) &&
    self.scope == run.scope &&
    self.run_policy_original is Some((_, _, policy)) else {
    return Err(SavedResultOriginalMismatch)
  }
  let target : @result_access.NativeResultAccessRequest = {
    namespace_id,
    authority_scope_cid: run.scope,
    run_definition_cid: @publication.publication_contract_identity(
      run.definition,
    ),
    principal_id: request.principal_id,
    purpose: request.purpose,
    result_name: request.result_name,
    format: request.format,
    attempt_id: request.attempt_id,
  }
  let storage = issue => cause(SavedResultNativeStore(issue))
  let original_limits : @publication.CommittedPublicationLimits = if self.account_purpose
    is ConfiguredHttpsResultDelivery(_) {
    { wire_bytes: 262144, nodes: 65536, depth: 64, }
  } else {
    request.limits
  }
  let denied = (issue : NativeLocalReadBindingIssue) => {
    match issue {
      AuthorizationDenied | Journal(AuthorizationDenied) | PolicyNotSelected =>
        @host.SavedResultAccessDenied
      Disabled | PolicyExpired => SavedResultUnavailable
      SelectionMismatch => SavedResultOriginalMismatch
      _ => SavedResultStorageFailure(cause(SavedResultNativeBinding(issue)))
    }
  }
  let parent = match self.host.session.parent.private_ownership() {
    Ok(value) => value
    Err(issue) =>
      return Err(
        SavedResultStorageFailure(storage(@publication_store.Filesystem(issue))),
      )
  }
  let original_store = match
    store.select_committed_publication_store(
      self.host.session.journal_installation,
      (parent.device, parent.inode),
      namespace_id,
    ) {
    Ok(value) => value
    Err(issue) => return Err(SavedResultStorageFailure(storage(issue)))
  }
  let refusal : Ref[@host.ClientSavedResultReadIssue[Cause]?] = Ref(None)
  let admitted = join_original_read_binding(keep => {
    capture.with_borrowed_journal_in_original_read(
      () => keep(Err(SelectionMismatch)),
      (host, material, operations, access) => {
        if !physical_equal(host, self.host) {
          return keep(Err(SelectionMismatch))
        }
        // Only a confirmed absent head needs the retained terminal proof.
        // Check it inside the same authorized Store snapshot, without
        // treating missing or unresolved evidence as a terminal refusal.
        let confirm_unpublished = if describe {
          Some(() => {
            host.journal
            .saved_run_state_locked(
              run.reference,
              run.request,
              reads=Some(operations.reads),
            )
            .bind(pair => {
              restore_native_saved_run_state(pair.0, pair.1, operations.reads)
            })
            .map(pair => {
              pair.0 is Some(state) &&
              state.is_unpublished_terminal() &&
              state.owner_observation()
              is Some({ physical_stop_confirmed: true, .. })
            })
            .map_err(issue => {
              refusal.val = Some(
                SavedResultStorageFailure(
                  cause(SavedResultNativeJournal(issue)),
                ),
              )
              @publication_store.StateCollision
            })
          })
        } else {
          None
        }
        keep(
          Ok(
            store.read_saved_result_original(
              access.rows.read_access(),
              namespace_id,
              run.scope,
              target.run_definition_cid,
              request.result_name,
              original_store,
              policy,
              at,
              original_limits,
              () => {
                self
                .require_request_in_snapshot(
                  run.request,
                  target,
                  at,
                  material,
                  operations.reads,
                  describe~,
                )
                .bind(_ => {
                  match
                    host.journal.retained(
                      run.request,
                      reads=Some(operations.reads),
                    ) {
                    Ok(Some(record)) if @publication.publication_contract_identity(
                        record.definition,
                      ) ==
                      target.run_definition_cid => Ok(record)
                    Ok(_) => Err(Journal(ForeignRun))
                    Err(issue) => Err(Journal(issue))
                  }
                })
                .map_err(issue => {
                  refusal.val = Some(denied(issue))
                  @publication_store.StateCollision
                })
              },
              (record, publication_request) => {
                guard record.local_run_policy_originals is Some(policy) else {
                  return Err(@publication_store.StateCollision)
                }
                @host.bind_client_committed_run_write_context(
                  original_store,
                  record.request,
                  record.definition,
                  policy,
                  record.publication_binding,
                  publication_request,
                  original_limits,
                ).map_err(_ => @publication_store.StateCollision)
              },
              (record, policy_cid) => {
                host.journal
                .select_publication_policy(
                  record.publication_policy_originals,
                  OriginalRequest,
                  policy_cid,
                )
                .map_err(issue => {
                  refusal.val = Some(
                    SavedResultStorageFailure(
                      cause(SavedResultNativeJournal(issue)),
                    ),
                  )
                  @publication_store.StateCollision
                })
              },
              (store_read, record, original, read) => {
                project(store_read, record, original, target, read, denied).map_err(issue => {
                    refusal.val = Some(issue)
                    @publication_store.StateCollision
                  },
                )
              },
              confirm_unpublished~,
            ),
          ),
        )
      },
    )
  })
  let admitted = match admitted {
    Ok(value) => value
    Err(issue) => return Err(denied(issue))
  }
  Ok(
    match admitted {
      Ok(reply) => Ok(reply)
      Err(@publication_store.StateCollision) if refusal.val is Some(issue) =>
        Err(issue)
      Err(@publication_store.SelectedResultMissing) =>
        Err(SavedResultAccessDenied)
      Err(@publication_store.Database(@sqlite.NotFound)) =>
        Err(SavedResultUnavailable)
      Err(issue) => Err(SavedResultStorageFailure(storage(issue)))
    },
  )
}

///|
fn saved_result_attempt_scope(
  target : @result_access.NativeResultAccessRequest,
) -> @publication.DeliveryAttemptLookupScope {
  {
    namespace_id: target.namespace_id,
    authority_scope_cid: target.authority_scope_cid,
    run_definition_cid: target.run_definition_cid,
    principal_id: target.principal_id,
    purpose: target.purpose,
    result_name: target.result_name,
    attempt_id: target.attempt_id,
  }
}

///|
/// Inspect the original delivery evidence without opening payload or issuing a
/// new grant.
pub fn[Cause] NativeLocalReadPolicyBinding::lookup_saved_delivery_wire_in_original_read(
  self : Self,
  run : NativeClientOriginalRunSelection,
  store : @publication_store.Store,
  namespace_id : String,
  request : @host.ClientSavedResultReadRequest,
  at : String,
  cause : (NativeSavedResultCause) -> Cause,
) -> Result[String, @host.ClientSavedResultReadIssue[Cause]] {
  self
  .with_saved_result_original_in_original_read(
    run,
    store,
    namespace_id,
    request,
    at,
    cause,
    (store_read, record, original, target, read, denied) => {
      if self.account_purpose is ConfiguredHttpsResultDelivery(_) {
        return @local_run.read_local_node_values_sdk_delivery_attempt(
          record.request,
          original,
          request.result_name,
          request.principal_id,
          request.purpose,
          request.attempt_id,
          configured_https_delivery_read(read),
        ).map_err(issue => {
          SavedResultStorageFailure(cause(SavedResultHttpsDelivery(issue)))
        })
      }
      let attempt = match
        store.read_saved_result_attempt_in_original(
          store_read,
          saved_result_attempt_scope(target),
        ) {
        Ok(FreshSavedResult) => return Ok("{\"kind\":\"not_found\"}")
        Ok(RetainedSavedResult(attempt, grant, record, receipt)) =>
          (attempt, grant, record, receipt)
        Err(issue) =>
          return Err(
            SavedResultStorageFailure(cause(SavedResultNativeStore(issue))),
          )
      }
      let (opened, grant, latest, receipt) = attempt
      self
      .prepare_saved_result_read_materials(
        store,
        store_read,
        record,
        original,
        target,
        request,
        at,
        read,
        cause,
        denied,
        None,
        Ref(None),
        observed_attempt=Some(
          RetainedSavedResult(opened, grant, latest, receipt),
        ),
      )
      .bind(_ => {
        match
          @host.client_delivery_attempt_lookup_wire(opened, latest, receipt) {
          Some(wire) => Ok(wire)
          None =>
            Err(
              SavedResultStorageFailure(
                cause(SavedResultNativeStore(DeliveryLimit)),
              ),
            )
        }
      })
    },
  )
  .bind(reply => reply)
}

///|
fn[Cause] NativeLocalReadPolicyBinding::prepare_saved_result_read_materials(
  self : Self,
  store : @publication_store.Store,
  store_read : @sqlite.NativeStoreRead,
  record : NativeClientRunRecord,
  original : @host.ClientCommittedResultRead,
  target : @result_access.NativeResultAccessRequest,
  request : @host.ClientSavedResultReadRequest,
  at : String,
  read : NativeSavedResultBodyRead,
  cause : (NativeSavedResultCause) -> Cause,
  denied : (NativeLocalReadBindingIssue) -> @host.ClientSavedResultReadIssue[
    Cause,
  ],
  file : (String, String, String)?,
  artifact : Ref[String?],
  observed_attempt~ : @host.ClientSavedResultAttemptRead? = None,
) -> Result[
  (@host.ClientSavedResultReadMaterials, NativeSavedResultEvidence),
  @host.ClientSavedResultReadIssue[Cause],
] {
  let storage = issue => {
    @host.SavedResultStorageFailure(cause(SavedResultNativeStore(issue)))
  }
  let selected = original.selected.selected()
  let material = selected.material()
  guard self.capture is Some(capture) &&
    selected.material_schema() is Some(schema) &&
    original.data_policy_original is Some(policy) else {
    return Err(SavedResultOriginalMismatch)
  }
  let (index_cid, manifest_cid) = selected.publication_identities()
  let facts : @result_access.NativeResultReadFacts = {
    request: target,
    public_index_entry_cid: index_cid,
    result_manifest_cid: manifest_cid,
    result_artifact_cid: material.result_artifact_cid,
    result_definition_cid: material.result_definition_cid,
    material_generation_cid: material.material_generation_cid,
    observed_at: at,
  }
  let policy_cid = material.effective_data_policy_cid
  if self.retain_result_policy_original(record.request, facts, policy)
    is Err(issue) {
    return Err(denied(issue))
  }
  artifact.val = Some(material.result_artifact_cid)
  let scope = saved_result_attempt_scope(target)
  let deletion = match
    @host.local_sdk_delivery_deletion_fence_coordinates(
      scope.namespace_id,
      scope.authority_scope_cid,
      scope.run_definition_cid,
    ) {
    Ok(value) => value
    Err(_) => return Err(SavedResultOriginalMismatch)
  }
  let attempt = match observed_attempt {
    Some(value) => value
    None =>
      match store.read_saved_result_attempt_in_original(store_read, scope) {
        Ok(value) => value
        Err(issue) => return Err(storage(issue))
      }
  }
  let evidence_key : @host.ClientJournalPhysicalBodyTarget = {
    key: {
      namespace_name: @publication.PUBLICATION_STORE_READ_EVIDENCE_NAMESPACE,
      key: @publication.delivery_attempt_storage_key(request.attempt_id),
    },
    max_body_bytes: @host.CLIENT_READ_EVIDENCE_PACKET_BYTES.to_int64(),
  }
  if file is Some(_) &&
    attempt is @host.RetainedSavedResult(_, _, _, Some(_)) &&
    store.require_first_delivery_evidence_reservation(
      store_read,
      record.request,
    )
    is Err(issue) {
    return Err(storage(issue))
  }
  let prior = match read(evidence_key) {
    Ok(value) => value
    Err(issue) => return Err(storage(issue))
  }
  let (grant, packet, clock) = match attempt {
    @host.RetainedSavedResult(attempt, grant, _, receipt) => {
      guard prior is Some(row) &&
        row.key == evidence_key.key.key &&
        row.revision == 0L else {
        return Err(SavedResultOriginalMismatch)
      }
      match
        self.retained_saved_result_evidence(
          selected,
          attempt,
          grant,
          scope,
          record.request,
          facts,
          policy_cid,
          row.body,
          receipt,
        ) {
        Ok(true) => {
          if file is Some((path, parent, name)) && receipt is Some(_) {
            if self.open_file_output_directory(path, parent, name) is Err(issue) {
              return Err(denied(issue))
            }
          }
          (grant, row.body, None)
        }
        Ok(false) => return Err(SavedResultOriginalMismatch)
        Err(issue) => return Err(SavedResultIssuanceFailure(issue))
      }
    }
    @host.FreshSavedResult => {
      if prior is Some(_) {
        return Err(SavedResultOriginalMismatch)
      }
      match selected.read_available_at(at) {
        Ok(true) => ()
        Ok(false) => return Err(SavedResultUnavailable)
        Err(issue) => return Err(SavedResultIssuanceFailure(issue))
      }
      let clock = match selected.retention_clock_contract_cid() {
        Ok(cid) =>
          match
            prepare_native_saved_result_clock(
              cid,
              at,
              read,
              clock_owner=Some(store.publication_clocks()),
            ) {
            Ok(value) => (cid, at, value)
            Err(issue) => return Err(storage(issue))
          }
        Err(issue) => return Err(SavedResultIssuanceFailure(issue))
      }
      if file is Some((path, parent, name)) {
        match
          self
          .open_file_output_directory(path, parent, name)
          .bind(_ => self.open_file_output_writer()) {
          Ok(_) => ()
          Err(issue) => return Err(denied(issue))
        }
      }
      if self.require_output_destination() is Err(issue) {
        return Err(denied(issue))
      }
      let bodies = match
        self.read_admission_preimages(record.request, facts, policy_cid) {
        Ok(value) => value
        Err(issue) => return Err(denied(issue))
      }
      let packet = match local_read_evidence_packet(record.request, bodies) {
        Ok(value) => value
        Err(issue) =>
          return Err(
            SavedResultStorageFailure(cause(SavedResultNativeJournal(issue))),
          )
      }
      let terms : @publication.PublicationReadGrantTerms = {
        principal_id: request.principal_id,
        purpose: request.purpose,
        data_ceiling_cid: bodies.ceiling.cid,
        max_bytes: self.selection.max_bytes,
        max_uses: self.selection.max_uses,
        expires_at: self.expires_at,
        authorization_context_cid: bodies.authorization.cid,
      }
      match
        selected.issue_result_grant(
          [request.format],
          terms,
          bodies.egress.cid,
          request.limits,
        ) {
        Ok(grant) => (grant, packet, Some(clock))
        Err(issue) => return Err(SavedResultIssuanceFailure(issue))
      }
    }
  }
  if attempt is @host.RetainedSavedResult(attempt, _, _, _) {
    let usage_key = @publication.publication_contract_identity(grant)
    let usage = match
      read({
        key: {
          namespace_name: @publication.PUBLICATION_STORE_GRANT_USAGE_NAMESPACE,
          key: usage_key,
        },
        max_body_bytes: request.limits.wire_bytes.to_int64(),
      }) {
      Ok(Some(row)) if row.key == usage_key => (row.revision, row.body)
      Ok(_) => return Err(SavedResultOriginalMismatch)
      Err(issue) => return Err(storage(issue))
    }
    match
      @publication.prepare_first_delivery_grant_use(
        grant,
        attempt,
        Some(usage),
        request.limits.wire_bytes,
        request.limits.nodes,
        request.limits.depth,
      ) {
      Err(@publication.PreviouslyClaimedGrantUse) => ()
      Err(issue) => return Err(SavedResultGrantUseFailure(issue))
      Ok(_) => return Err(SavedResultOriginalMismatch)
    }
  }
  Ok(
    (
      {
        publication: original.request,
        selected,
        head: original.head,
        grant,
        read_evidence: packet,
        retained_evidence: None,
        attempt,
      },
      {
        capture,
        selected: material,
        schema,
        max_bytes: self.selection.max_bytes,
        request_scope: @host.client_request_scope_cid(record.request),
        evidence_capacity: store.read_evidence_capacity(),
        clock,
        deletion,
      },
    ),
  )
}

///|
// The retained HTTPS delivery evidence uses the original Node packet. Both
// the old Journal and the fixed Store pass the same admitted Run request.
fn configured_https_delivery_read(
  read : NativeSavedResultBodyRead,
) -> (String, String, Int32) -> Result[
  @host.ClientJournalPhysicalRow?,
  @publication_store.NativePublicationStoreIssue,
] {
  (namespace_name, key, maximum) => {
    read({ key: { namespace_name, key, }, max_body_bytes: maximum.to_int64(), })
  }
}

///|
fn[Cause] prepare_configured_https_delivery_materials(
  binding : NativeLocalReadPolicyBinding,
  store : @publication_store.Store,
  run : NativeClientRunRecord,
  original : @host.ClientCommittedResultRead,
  request : @host.ClientSavedResultReadRequest,
  at : String,
  read : NativeSavedResultBodyRead,
  cause : (NativeSavedResultCause) -> Cause,
) -> Result[
  (@host.ClientSavedResultReadMaterials, NativeSavedResultEvidence),
  @host.ClientSavedResultReadIssue[Cause],
] {
  guard binding.capture is Some(capture) &&
    original.selected.selected().material_schema() is Some(schema) &&
    @host.local_sdk_delivery_deletion_fence_coordinates(
      original.request.namespace_id,
      original.request.authority_scope_cid,
      original.request.run_definition_cid,
    )
    is Ok(deletion) else {
    return Err(SavedResultOriginalMismatch)
  }
  @local_run.prepare_local_node_values_saved_result_read(
    run.request,
    original,
    request,
    at,
    binding.selection.max_bytes,
    configured_https_delivery_read(read),
  )
  .map_err(issue => {
    match issue {
      Store(Preparation(Expired)) => @host.SavedResultUnavailable
      _ => SavedResultStorageFailure(cause(SavedResultHttpsDelivery(issue)))
    }
  })
  .map(materials => {
    (
      materials,
      {
        capture,
        selected: materials.selected.material(),
        schema,
        max_bytes: binding.selection.max_bytes,
        request_scope: @host.client_request_scope_cid(run.request),
        evidence_capacity: store.read_evidence_capacity(),
        clock: None,
        deletion,
      },
    )
  })
}

///|
// Reenter the actual named-result permission for a streaming delivery when
// its initial journal Read has returned before the delivery driver opens it.
pub fn NativeLocalReadPolicyBinding::renew_configured_https_delivery_in_original_read(
  self : Self,
  current_account : Bytes,
) -> Result[NativeLocalReadPolicyBinding, NativeLocalReadBindingIssue] {
  guard self.capture is Some(capture) &&
    self.account_purpose is ConfiguredHttpsResultDelivery(original) &&
    original.purpose is ReadResultPolicy(name) else {
    return Err(AuthorizationDenied)
  }
  match
    capture.admit_configured_https_result_read_in_original_read(
      self.principal,
      current_account,
      name,
    ) {
    Ok(authority) =>
      Ok({ ..self, account_purpose: ConfiguredHttpsResultDelivery(authority), })
    Err(RunReadScope(issue)) => Err(Adoption(issue))
    Err(RunReadDenied | RunReadUnavailable) => Err(AuthorizationDenied)
  }
}

///|
fn prepare_native_saved_result_clock(
  clock_cid : String,
  at : String,
  read : (@host.ClientJournalPhysicalBodyTarget) -> Result[
    @host.ClientJournalPhysicalRow?,
    @publication_store.NativePublicationStoreIssue,
  ],
  clock_owner~ : @host.ClientPublicationClockConfirmation? = None,
) -> Result[
  @host.ClientJournalPhysicalWritePlan,
  @publication_store.NativePublicationStoreIssue,
] {
  guard @host.admit_client_publication_clock_sample(at) is Some(sample) else {
    return Err(ClockRegression)
  }
  let namespace_name = "trusted_clock"
  read({ key: { namespace_name, key: clock_cid, }, max_body_bytes: 64L, }).bind(prior => {
      let guards : FixedArray[@host.ClientJournalPhysicalExactRow] = match
        prior {
        Some(row) => [{ namespace_name, row, }]
        None => []
      }
      match
        sample.change(
          clock_cid,
          prior.map(row => (row.revision, row.body)),
          clock_owner~,
        ) {
        @host.MalformedClock => Err(MalformedClock)
        @host.ClockRegression => Err(ClockRegression)
        @host.RetainClock =>
          Ok({ guards, mutations: [], exact_replacement: None, })
        @host.WriteClock(change) =>
          Ok({ guards, mutations: [change], exact_replacement: None, })
      }
    },
  )
}

///|
fn NativeLocalReadPolicyBinding::retained_saved_result_evidence(
  self : Self,
  selected : @publication.CommittedResultSelection,
  attempt : @publication.PublicationContract,
  grant : @publication.PublicationContract,
  scope : @publication.DeliveryAttemptLookupScope,
  request : @host.ClientRequestIdentity,
  facts : @result_access.NativeResultReadFacts,
  policy_cid : String,
  body : Bytes,
  receipt : @publication.PublicationContract?,
) -> Result[Bool, @publication.DeliveryIssuanceIssue] {
  guard local_read_evidence_object(
      body,
      ["authorization_context", "data_ceiling", "egress_admission", "request"],
      65536,
    )
    is Ok(packet) &&
    epoch_text(packet, "request") is Some(request_wire) &&
    @host.client_request_identity_record_wire(request) is Ok(expected_request) &&
    request_wire == expected_request &&
    epoch_text(packet, "authorization_context") is Some(authorization) &&
    epoch_text(packet, "data_ceiling") is Some(ceiling) &&
    epoch_text(packet, "egress_admission") is Some(egress) &&
    local_read_egress_fields(egress) is Ok(fields) &&
    epoch_text(fields, "public_index_entry_cid") ==
    Some(facts.public_index_entry_cid) &&
    epoch_text(fields, "result_manifest_cid") == Some(facts.result_manifest_cid) &&
    epoch_text(fields, "result_artifact_cid") == Some(facts.result_artifact_cid) &&
    epoch_text(fields, "result_definition_cid") ==
    Some(facts.result_definition_cid) &&
    epoch_text(fields, "material_generation_cid") ==
    Some(facts.material_generation_cid) &&
    epoch_text(fields, "effective_data_policy_cid") == Some(policy_cid) &&
    @host.encode_client_local_read_evidence_body(
      request_wire, authorization, ceiling, egress,
    )
    is Ok(exact) &&
    exact == body else {
    return Ok(false)
  }
  let (authorization_cid, ceiling_cid, egress_cid) = if self.selection.sink
    is File &&
    receipt is Some(_) {
    guard epoch_text(fields, "sink") == Some("file") &&
      epoch_text(fields, "read_original_cid") == Some(self.selection_cid) &&
      read_local_file_destination_original(fields) is Ok(destination) else {
      return Ok(false)
    }
    self.file_original = Some(destination)
    // Match the archived packet using the Run and Read policy already
    // admitted on this loan. Its preimages also supply the three grant CIDs.
    guard self.read_admission_preimages(request, facts, policy_cid)
      is Ok(original) &&
      original.authorization.wire == authorization &&
      original.ceiling.wire == ceiling &&
      original.egress.wire == egress else {
      return Ok(false)
    }
    (original.authorization.cid, original.ceiling.cid, original.egress.cid)
  } else {
    let cid = wire => "sha256:" + @sha.hex(@utf8.encode(wire))
    (cid(authorization), cid(ceiling), cid(egress))
  }
  selected.delivery_attempt_matches_evidence(
    attempt, grant, scope, authorization_cid, ceiling_cid, egress_cid,
  )
}
