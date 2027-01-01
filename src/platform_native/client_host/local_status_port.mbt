///|
pub(all) enum NativeClientStatusCause {
  StatusAdoption(NativeLocalAdoptionIssue)
  StatusSavedState(NativeClientSavedRunStateIssue)
}

///|
struct NativeClientStatusEvidence {
  prior : NativeClientSavedRunState
  binding : String?
}

///|
pub fn NativeClientStatusEvidence::prior(
  self : NativeClientStatusEvidence,
) -> NativeClientSavedRunState {
  self.prior
}

///|
/// Compare only physical Store custody. Journal authorization and exact row
/// currentness are checked independently by the associated status request.
pub fn NativeClientStatusEvidence::check_store(
  self : NativeClientStatusEvidence,
  store : @publication_store.Store,
  namespace_id : String,
) -> Result[Unit, NativeClientRunJournalIssue] {
  match self.binding {
    None => Ok(())
    Some(expected) =>
      match run_observation_store_binding(store, namespace_id) {
        Ok(current) if current == expected => Ok(())
        Ok(_) => Err(CustodyLost)
        Err(issue) => Err(issue)
      }
  }
}

///|
pub(all) struct NativeLocalStatusPorts {
  read : (
    (
      NativeLocalJournalCapture,
      NativeLocalPolicyAuthority,
      NativeClientOriginalRunSelection,
    ) -> Result[
      @host.ClientSavedSubmissionSnapshot,
      @host.ClientStatusIssue[NativeClientStatusCause],
    ],
  ) -> Result[
    @host.ClientSavedSubmissionSnapshot,
    @host.ClientStatusIssue[NativeClientStatusCause],
  ]
  write : (
    (NativeLocalJournalCapture) -> Result[
      NativeJournalCommitReceipt,
      NativeLocalAdoptionIssue,
    ],
  ) -> Result[
    NativeJournalCommitReceipt,
    @host.ClientStatusIssue[NativeClientStatusCause],
  ]
  // The caller selects the physical Store or a retained-only Read.
  observe : (
    (
      NativeLocalJournalCapture,
      NativeLocalPolicyAuthority,
      NativeClientOriginalRunSelection,
      @publication_store.Store,
      NativeLocalStoreOperation,
    ) -> Result[
      @host.ClientStatusObservation[NativeClientStatusEvidence],
      @host.ClientStatusIssue[NativeClientStatusCause],
    ],
    Int64,
  ) -> Result[
    @host.ClientStatusObservation[NativeClientStatusEvidence],
    @host.ClientStatusIssue[NativeClientStatusCause],
  ]
  store : () -> @publication_store.Store?
  current : () -> Bool
  now : () -> Double
  fund : (Int64, Int64) -> Bool
}

///|
pub async fn native_local_status_saved_run(
  namespace_id : String,
  ports : NativeLocalStatusPorts,
  observe_owner~ : ((@publication.RunOwnerObservation) -> Unit)? = None,
) -> Result[
  (String, NativeClientSavedRunState),
  @host.ClientStatusIssue[NativeClientStatusCause],
] noraise {
  let observed : Ref[NativeClientStatusEvidence?] = Ref(None)
  let check_store = (evidence : NativeClientStatusEvidence) => {
    match (ports.store)() {
      Some(actual) => evidence.check_store(actual, namespace_id)
      None if evidence.binding is None => Ok(())
      None => Err(CustodyLost)
    }
  }
  let check_observation = evidence => {
    check_store(evidence).map_err(issue => {
      @host.StatusObservationFailure(StatusSavedState(Journal(issue)))
    })
  }
  let journal : @host.ClientOperationJournal[
    @host.ClientStatusReadPurpose[Unit],
    @host.ClientSavedSubmissionSnapshot,
    Unit,
    NativeClientStatusEvidence,
    Unit,
    NativeClientStatusCause,
    @host.ClientStatusIssue[NativeClientStatusCause],
  ] = {
    read_original: _ => {
      (ports.read)((capture, authority, original) => {
        let snapshot = match
          capture.read_saved_submission_original_in_original_read(
            authority,
            original,
            (ports.now)(),
          ) {
          Ok(Ok(Some(value))) => value
          Ok(Ok(None)) => return Err(@host.StatusOriginalUnavailable)
          Ok(Err(issue)) => return Err(native_status_journal_issue(issue))
          Err(issue) =>
            return Err(@host.StatusJournalFailure(StatusAdoption(issue)))
        }
        Ok(snapshot)
      }).map(original => { original, stamp: None, })
    },
    compare_exchange: (plan, evidence) => {
      compare_exchange_native_journal_plan(
        ports.write,
        plan,
        () => check_store(evidence),
        issue => StatusSavedState(Journal(issue)),
        issue => {
          if issue is @host.StatusJournalFailure(cause) {
            Some(cause)
          } else {
            None
          }
        },
      )
    },
    read_attempt: (_, _, _) => Ok(false),
  }
  let observer : @host.ClientStatusObservationPort[
    @host.ClientSavedSubmissionSnapshot,
    NativeClientStatusEvidence,
    NativeClientStatusCause,
  ] = {
    authorize: () => {
      if (ports.current)() {
        Ok(())
      } else {
        Err(@host.StatusAccessDenied)
      }
    },
    observe: (_, sample) => {
      (ports.observe)(
        (capture, authority, original, store, operation) => {
          capture.observe_status_original_in_original_read(
            authority, original, store, namespace_id, operation, sample,
          )
        },
        sample,
      ).map(value => {
        observed.val = Some(value.evidence)
        value
      })
    },
    current: evidence => check_observation(evidence),
    release: _ => Ok(()),
  }
  let clock : @host.ClientStatusClock[NativeClientStatusCause] = {
    read: _ => {
      let sample = (ports.now)()
      if sample < 0.0 {
        Err(@host.StatusClockFailure(StatusSavedState(Unavailable)))
      } else {
        Ok(sample.to_int64())
      }
    },
  }
  let updated_owner = Ref(None)
  @host.client_status_saved_run(
    journal,
    observer,
    clock,
    ports.fund,
    (_, _) => false,
    observe_owner=observe_owner.map(_ => {
      owner => updated_owner.val = Some(owner)
    }),
  ).bind(wire => {
    guard observed.val is Some(evidence) else {
      return Err(@host.StatusOriginalUnavailable)
    }
    let prior = evidence.prior()
    if observe_owner is Some(observe) {
      let actual = match updated_owner.val {
        Some(_) as updated => updated
        None => prior.owner_observation()
      }
      if actual is Some(owner) {
        observe(owner)
      }
    }
    Ok((wire, prior))
  })
}

///|
/// The paired-reference profile and unpublished Model states return their
/// already restored Native original. No availability write is selected.
pub fn native_status_retained_observation(
  prior : NativeClientSavedRunState,
) -> Result[
  @host.ClientStatusObservation[NativeClientStatusEvidence],
  @host.ClientStatusIssue[NativeClientStatusCause],
] {
  Ok({
    value: prior.wire(),
    manifest: None,
    basis: RestoredStatus,
    evidence: { prior, binding: None, },
  })
}

///|
pub fn native_status_journal_issue(
  issue : NativeClientRunJournalIssue,
) -> @host.ClientStatusIssue[NativeClientStatusCause] {
  match issue {
    AuthorizationDenied | SourceAccountDenied => @host.StatusAccessDenied
    ForeignRun | ChangedIntent => @host.StatusForeignOriginal
    CustodyLost
    | CapacityExceeded
    | Fenced
    | JournalStepFailed(_, _)
    | Encoding
    | Physical(_)
    | Start(_)
    | Epoch(_)
    | InvalidSubmission
    | RequestCancelled
    | SubmissionReferenceUsed
    | NamedSubmission(_)
    | SubmissionEpochRejected(_)
    | UnsupportedPreparation
    | MissingEffectMaterialOriginal
    | ChangedEffectMaterialOriginal
    | PublicationPolicy(_)
    | Checkpoint(_)
    | CancellationIdentity(_)
    | CancellationOperation(_)
    | PublicationObservation(_)
    | ExplanationProjection(_)
    | RunIdIndexIncomplete
    | RuntimeBinding(_) =>
      @host.StatusJournalFailure(StatusSavedState(Journal(issue)))
  }
}

///|
pub fn native_status_journal_write_issue(
  issue : NativeLocalAdoptionIssue,
) -> @host.ClientStatusIssue[NativeClientStatusCause] {
  if issue is Journal(original) &&
    !original.requires_transaction_reconciliation() {
    native_status_journal_issue(original)
  } else {
    StatusJournalFailure(StatusAdoption(issue))
  }
}

///|
pub(all) enum NativeLocalRunReadAdmissionIssue {
  RunReadUnavailable
  RunReadDenied
  RunReadScope(NativeLocalAdoptionIssue)
}

///|
/// Admit RunRead once in the original Read. Subsequent checks revalidate the
/// same capture and adopted inputs.
pub fn NativeLocalJournalCapture::admit_run_read_in_original_read(
  self : Self,
  principal : String,
  connection : String,
) -> Result[NativeLocalPolicyAuthority, NativeLocalRunReadAdmissionIssue] {
  guard self.read_operation.may_reuse() && self.opening is JournalAcquired(host) else {
    return Err(RunReadUnavailable)
  }
  let account = host.session.configuration
  if !self.observation_allowed(account, {
      principal,
      connection,
      resource: "run",
      operation: "read",
    }) {
    return Err(RunReadDenied)
  }
  @host.client_local_authority_scope_body(
    account,
    host.adoption_cid,
    principal,
    connection,
  )
  .map_err(issue => {
    RunReadScope(local_current_material_issue(@host.Scope(issue)))
  })
  .map(body => {
    (
      {
        host,
        crypto: self.crypto,
        principal,
        connection,
        scope: "sha256:" + @sha.hex(body),
        purpose: ReadRunMaterials,
        capture: Some(self),
        material: None,
        transfer: self.read_transfer,
        configured_read_account: None,
      } : NativeLocalPolicyAuthority)
  })
}

///|
/// Admit the authenticated HTTPS subject under the adopted owner and the
/// current Account borrowed for this Read.
pub fn NativeLocalJournalCapture::admit_configured_https_run_read_in_original_read(
  self : Self,
  authenticated_principal : String,
  current_account_wire : Bytes,
) -> Result[NativeLocalPolicyAuthority, NativeLocalRunReadAdmissionIssue] {
  self.admit_configured_https_operation_in_original_read(
    authenticated_principal,
    current_account_wire,
    ReadRunMaterials,
    "run",
    "read",
  )
}

///|
pub fn NativeLocalJournalCapture::admit_configured_https_result_read_in_original_read(
  self : Self,
  authenticated_principal : String,
  current_account_wire : Bytes,
  result_name : String,
) -> Result[NativeLocalPolicyAuthority, NativeLocalRunReadAdmissionIssue] {
  if result_name.is_empty() {
    return Err(RunReadDenied)
  }
  self.admit_configured_https_operation_in_original_read(
    authenticated_principal,
    current_account_wire,
    ReadResultPolicy(result_name),
    "result/" + result_name,
    "read",
  )
}

///|
fn NativeLocalJournalCapture::admit_configured_https_operation_in_original_read(
  self : Self,
  authenticated_principal : String,
  current_account_wire : Bytes,
  purpose : NativeLocalPolicyAuthorityPurpose,
  resource : String,
  operation : String,
) -> Result[NativeLocalPolicyAuthority, NativeLocalRunReadAdmissionIssue] {
  let (host, (principal, connection, scope), account) = match
    self.observe_configured_https_subject(
      authenticated_principal, current_account_wire,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let memo = self.read_account_memo(account)
  let tuple : @authorization.AccessTuple = {
    principal,
    connection,
    resource,
    operation,
  }
  let allowed = if purpose is ReadResultPolicy(_) &&
    host.configured_https_policy is Some(policy) &&
    policy.uses_restored_local_result_authority() {
    // The subject and scope came from this policy. Only the live Account
    // can authorize its selected Result. The saved Run and exact name are
    // checked by the original-read binding before description or delivery.
    self.read_transfer is None &&
    self.observation_allowed(account, { ..tuple, resource: "run", }) &&
    observe_read_account_evaluations(memo, () => {
      memo.local_result_read_authority_resource(tuple, true) is Some(_)
    })
  } else if operation == "read" &&
    purpose is (ReadRunMaterials | ReadResultPolicy(_)) {
    self.observation_allowed(account, tuple)
  } else {
    self.evaluate_read_account(account, tuple) is Allow(_)
  }
  guard allowed else { return Err(RunReadDenied) }
  Ok({
    host,
    crypto: self.crypto,
    principal,
    connection,
    scope,
    purpose,
    capture: Some(self),
    material: None,
    transfer: self.read_transfer,
    configured_read_account: Some(memo),
  })
}

///|
/// Mount HTTPS on the Operator's retained subject and original authority scope.
/// The transport's current Account must match the adopted Account identity.
pub fn NativeLocalJournalCapture::bind_configured_https_operator_in_original_read(
  self : Self,
  principal : String,
  connection : String,
  account : Bytes,
) -> Result[String, NativeLocalAdoptionIssue] {
  guard self.read_operation.may_reuse() &&
    self.opening is JournalAcquired(host) &&
    host.session.retained_product is Some(opening) &&
    opening.operator_settings is Some((settings, _, _)) &&
    settings.principal == principal &&
    settings.connection == connection else {
    return Err(Journal(AuthorizationDenied))
  }
  match self.configured_https_account_in_original_read(host, account) {
    Ok(_) => ()
    Err(issue) => return Err(https_run_read_issue(issue))
  }
  self
  .authority_scope_cid_in_original_read(principal, connection)
  .map(scope => {
    opening.configured_https_operator = Some((principal, connection, scope))
    scope
  })
}

///|
// This is the adopted HTTPS subject in the entered Read. Each consumer
// separately checks the permission for its operation.
fn NativeLocalJournalCapture::observe_configured_https_subject(
  self : Self,
  authenticated_principal : String,
  current_account_wire : Bytes,
) -> Result[
  (
    NativeLocalHostConnection,
    (String, String, String),
    @authorization.AdmittedAccountConfiguration,
  ),
  NativeLocalRunReadAdmissionIssue,
] {
  self
  .select_configured_https_subject_in_original_read(authenticated_principal)
  .bind(selected => {
    let (host, subject) = selected
    self
    .configured_https_account_in_original_read(host, current_account_wire)
    .map(account => (host, subject, account))
  })
}

///|
pub struct NativeLocalConfiguredHttpsCheckSubject {
  principal : String
  connection : String
  scope : String
  visible : (String, String) -> Bool
  priv account : @authorization.AdmittedAccountConfiguration?
  priv capture : NativeLocalJournalCapture
}

///|
/// Static checking borrows only the authenticated subject and Source metadata
/// visibility. It issues neither a RunRead grant nor a submission epoch.
pub fn NativeLocalJournalCapture::configured_https_check_subject_in_original_read(
  self : Self,
  authenticated_principal : String,
  current_account_wire : Bytes?,
) -> Result[
  NativeLocalConfiguredHttpsCheckSubject,
  NativeLocalRunReadAdmissionIssue,
] {
  self
  .select_configured_https_subject_in_original_read(authenticated_principal)
  .bind(pair => {
    let (host, (principal, connection, scope)) = pair
    let account = match current_account_wire {
      Some(wire) =>
        self
        .configured_https_account_in_original_read(host, wire)
        .map(account => Some(account))
      None => Ok(None)
    }
    account.map(account => {
      principal,
      connection,
      scope,
      visible: original_read_resource_visibility(
        account.map(value => self.read_account_memo(value)),
        principal,
      ),
      account,
      capture: self,
    })
  })
}

///|
/// A resource request borrows the adopted Operator identity without opening a
/// Run or allocating a submission epoch.
pub fn NativeLocalJournalCapture::local_resource_principal_in_original_read(
  self : Self,
) -> String? {
  if self.read_operation.may_reuse() {
    self.retained_operator_settings().map(selected => selected.0.principal)
  } else {
    None
  }
}

///|
/// An authenticated HTTPS caller can discover the profile with no current
/// Account. The subject by itself cannot issue an epoch or authorize a Run.
pub fn NativeLocalJournalCapture::configured_https_discovery_scope_in_original_read(
  self : Self,
  authenticated_principal : String,
) -> Result[String, NativeLocalAdoptionIssue] {
  self
  .select_configured_https_subject_in_original_read(authenticated_principal)
  .map(pair => pair.1.2)
  .map_err(https_run_read_issue)
}

///|
fn NativeLocalJournalCapture::select_configured_https_subject_in_original_read(
  self : Self,
  authenticated_principal : String,
) -> Result[
  (NativeLocalHostConnection, (String, String, String)),
  NativeLocalRunReadAdmissionIssue,
] {
  guard self.read_operation.may_reuse() && self.opening is JournalAcquired(host) else {
    return Err(RunReadUnavailable)
  }
  guard host.configured_https_subject(authenticated_principal) is Some(subject) else {
    return Err(RunReadDenied)
  }
  Ok((host, subject))
}

///|
/// Only matches the mounted transport subject. Each operation still evaluates
/// its own permission in the original Read.
pub fn NativeLocalJournalCapture::accepts_configured_https_peer(
  self : Self,
  mode : String,
  principal : String,
) -> Bool {
  mode == "remote" &&
  self.opening is JournalAcquired(host) &&
  host.configured_https_subject(principal) is Some(_)
}

///|
fn NativeLocalHostConnection::configured_https_subject(
  host : Self,
  authenticated_principal : String,
) -> (String, String, String)? {
  let selected = match host.configured_https_policy {
    Some(policy) => {
      let (principal, connection, _) = @host.client_local_node_values_installed_control(
        policy,
      )
      Some(
        (
          principal,
          connection,
          @host.client_local_node_values_installed_scope_cid(policy),
        ),
      )
    }
    None =>
      host.session.retained_product.bind(opening => {
        opening.configured_https_operator
      })
  }
  match selected {
    Some((principal, _, _) as subject) if authenticated_principal == principal =>
      Some(subject)
    _ => None
  }
}

///|
fn NativeLocalJournalCapture::configured_https_account_in_original_read(
  self : Self,
  host : NativeLocalHostConnection,
  current_account_wire : Bytes,
) -> Result[
  @authorization.AdmittedAccountConfiguration,
  NativeLocalRunReadAdmissionIssue,
] {
  guard self.original_resources is Some(resources) else {
    return Err(RunReadUnavailable)
  }
  let account_id = host.session.configuration.account_id()
  let account = match self.read_configured_account {
    Some((wire, admitted)) if wire == current_account_wire => admitted
    _ =>
      // A changed current Account in the same Read is possible. Admit its
      // actual new bytes with the same Read budget; unchanged bytes refer to
      // the immutable Account already admitted for this Read.
      match
        local_account_decode(
          current_account_wire,
          Some(units => resources.prepare_account_construction(units)),
          retained_wire_bytes=current_account_wire.length().to_int64(),
        ) {
        Ok(account) if account.account_id() == account_id => {
          self.read_configured_account = Some(
            (
              Bytes::makei(current_account_wire.length(), i => {
                current_account_wire[i]
              }),
              account,
            ),
          )
          account
        }
        Ok(_) | Err(Configuration(_) | Encoding) => {
          self.configured_account_observation = None
          return Err(RunReadDenied)
        }
        Err(issue) => return Err(RunReadScope(issue))
      }
  }
  let cid = account.configuration_cid()
  if !(self.configured_account_observation is Some(observed) &&
    observed.configuration == cid) {
    self.configured_account_observation = Some({ configuration: cid, })
  }
  Ok(account)
}

///|
pub fn NativeLocalPolicyAuthority::run_read_scope(self : Self) -> String {
  self.scope
}

///|
pub fn NativeLocalPolicyAuthority::belongs_to_original_run_read(
  self : Self,
  capture : NativeLocalJournalCapture,
) -> Bool {
  self.purpose is ReadRunMaterials && self.belongs_to_original_read(capture)
}

///|
fn NativeLocalPolicyAuthority::belongs_to_original_read_owner(
  self : Self,
  capture : NativeLocalJournalCapture,
) -> Bool {
  self.material is None &&
  self.capture is Some(original) &&
  physical_equal(original, capture) &&
  capture.opening is JournalAcquired(host) &&
  physical_equal(self.host, host)
}

///|
fn NativeLocalPolicyAuthority::belongs_to_original_read(
  self : Self,
  capture : NativeLocalJournalCapture,
) -> Bool {
  self.belongs_to_original_read_owner(capture) &&
  (match self.transfer {
    Some(read) =>
      capture.read_transfer is Some(current) && physical_equal(current, read)
    None => true
  }) &&
  (match self.configured_read_account {
    None => true
    Some(expected) =>
      capture.read_operation.may_reuse() &&
      capture.configured_decisions is Some(current) &&
      physical_equal(expected, current)
  })
}

///|
pub fn NativeLocalPolicyAuthority::current_in_original_run_read(
  self : Self,
  capture : NativeLocalJournalCapture,
) -> Bool {
  self.belongs_to_original_run_read(capture) &&
  capture.check_current_in_original_read() is Ok(_)
}

///|
pub(all) enum NativeClientSavedRunSelector {
  ReadRunId(String)
  ReadSubmissionReference(NativeClientSubmissionReference)
}

///|
pub fn NativeLocalJournalCapture::select_saved_run_original_in_original_read(
  self : Self,
  authority : NativeLocalPolicyAuthority,
  selector : NativeClientSavedRunSelector,
) -> Result[
  Result[NativeClientOriginalRunSelection, NativeClientSavedRunStateIssue],
  NativeLocalAdoptionIssue,
] {
  guard authority.belongs_to_original_run_read(self) else {
    return Err(CustodyLost)
  }
  self.with_original_journal_queries((host, queries) => {
    let access = queries.access()
    let reads = Some(access)
    let scope = authority.scope
    queries.with_original_journal_snapshot(access, () => {
      let selected = match selector {
        ReadRunId(id) =>
          host.journal.select_saved_state_run_id_in_snapshot(
            host.epoch,
            scope,
            id,
            reads,
          )
        ReadSubmissionReference(reference) =>
          host.journal.run_reference_original_locked(
            host.epoch,
            reference,
            scope,
            reads~,
          )
      }
      Ok(
        match selected {
          Ok(Some((reference, request, definition))) =>
            Ok({ reference, request, definition, scope, selected_rows: None, })
          Ok(None) => Err(Unavailable)
          Err(issue) => Err(Journal(issue))
        },
      )
    })
  })
}

///|
/// Resolve a saved Run ID under the current Account and original Journal Read.
pub fn NativeLocalJournalCapture::lookup_retained_run_id_in_original_read(
  self : Self,
  principal : String,
  connection : String,
  id : String,
) -> Result[
  (NativeLocalPolicyAuthority, NativeClientOriginalRunSelection),
  NativeLocalAdoptionIssue,
] {
  let authority = self
    .admit_run_read_in_original_read(principal, connection)
    .map_err(installed_run_read_admission_issue)
  match authority {
    Err(issue) => Err(issue)
    Ok(authority) =>
      self
      .select_saved_run_original_in_original_read(authority, ReadRunId(id))
      .bind(selected => {
        match selected {
          Ok(original) => Ok((authority, original))
          Err(Journal(issue)) => Err(Journal(issue))
          Err(_) => Err(Journal(ForeignRun))
        }
      })
  }
}

///|
pub fn NativeLocalJournalCapture::restore_status_original_in_original_read(
  self : Self,
  authority : NativeLocalPolicyAuthority,
  original : NativeClientOriginalRunSelection,
  now : Double,
  model_store~ : (@publication_store.Store, String, NativeLocalStoreOperation)? = None,
  reconcile_unobserved_start~ : Bool = false,
) -> Result[
  Result[NativeClientSavedRunState, NativeClientSavedRunStateIssue],
  NativeLocalAdoptionIssue,
] {
  self.with_original_journal_queries((host, queries) => {
    if model_store is Some(_) {
      if self.check_saved_run_observation_authority(authority, original)
        is Err(issue) {
        return Err(issue)
      }
      return Ok(
        host.lookup_submitted_run_state_with_authority(
          original.reference,
          original.request,
          now,
          authority,
          operations=queries.operation_access(),
          model_store~,
          reconcile_unobserved_start~,
        ),
      )
    }
    self.with_saved_run_start_observation(
      authority,
      (reconcile, candidate) => {
        let start = if reconcile_unobserved_start {
          SavedStartAlreadyReconciled
        } else if reconcile {
          ConfirmUnownedStart
        } else {
          ObserveSavedStart
        }
        self
        .read_saved_run_observation_snapshot(
          queries, authority, original, start,
        )
        .map(pair => {
          let (state, unobserved) = pair
          candidate(unobserved)
          state
        })
      },
      reconcile_unobserved_start~,
    )
  })
}

///|
priv enum NativeSavedRunStartAuthority {
  ObserveSavedStart
  ConfirmUnownedStart
  SavedStartAlreadyReconciled
}

///|
fn NativeLocalJournalCapture::check_saved_run_observation_authority(
  self : Self,
  authority : NativeLocalPolicyAuthority,
  original : NativeClientOriginalRunSelection,
) -> Result[Unit, NativeLocalAdoptionIssue] {
  if authority.belongs_to_original_run_read(self) &&
    original.scope == authority.scope {
    Ok(())
  } else {
    Err(CustodyLost)
  }
}

///|
// Restore by the authenticated original under one deferred SQLite snapshot.
// The caller decides whether it already has proof of an unowned start.
// Observation does not acquire publication custody or create a start claim.
fn NativeLocalJournalCapture::read_saved_run_observation_snapshot(
  self : Self,
  queries : NativeLocalJournalReadQueries,
  authority : NativeLocalPolicyAuthority,
  original : NativeClientOriginalRunSelection,
  start : NativeSavedRunStartAuthority,
) -> Result[
  (Result[NativeClientSavedRunState, NativeClientSavedRunStateIssue], Bool),
  NativeLocalAdoptionIssue,
] {
  if self.check_saved_run_observation_authority(authority, original)
    is Err(issue) {
    return Err(issue)
  }
  let host = authority.host
  let operations = queries.operation_access()
  let reads = operations.reads
  queries.with_original_journal_snapshot(reads, () => {
    let mut unobserved = false
    let state = host.journal
      .read_selected_saved_run_locked(host.epoch, original, reads)
      .bind(pair => {
        let (submission, run) = pair
        unobserved = run.unobserved_compute_start(submission)
        authority.restore_saved_run_in_snapshot(
          submission,
          run,
          operations,
          None,
          reconcile_unobserved_start=match start {
            ObserveSavedStart => false
            ConfirmUnownedStart => unobserved
            SavedStartAlreadyReconciled => true
          },
        )
      })
    Ok(
      (
        match state {
          Ok((Some(value), _)) => Ok(value)
          Ok((None, true)) =>
            Err(NativeClientSavedRunStateIssue::ModelProofRequired)
          Ok((None, false)) => Err(Unavailable)
          Err(issue) => Err(Journal(issue))
        },
        unobserved,
      ),
    )
  })
}

///|
fn NativeClientRunJournal::read_selected_saved_run_locked(
  self : Self,
  epoch : NativeClientEpochAuthority,
  original : NativeClientOriginalRunSelection,
  reads : NativeClientJournalReadAccess,
) -> Result[
  (NativeClientSubmittedIntentRecord, NativeClientRunRecord),
  NativeClientRunJournalIssue,
] {
  self.read_exact_saved_run_locked(
    epoch,
    original.reference,
    original.request,
    original.scope,
    reads,
  )
}

///|
fn NativeClientRunJournal::read_exact_saved_run_locked(
  self : Self,
  epoch : NativeClientEpochAuthority,
  reference : NativeClientSubmissionReference,
  request : @host.ClientRequestIdentity,
  scope : String,
  reads : NativeClientJournalReadAccess,
) -> Result[
  (NativeClientSubmittedIntentRecord, NativeClientRunRecord),
  NativeClientRunJournalIssue,
] {
  // A prior reference lookup can cache only the identity-bearing columns.
  // This snapshot must read the Run and its retained observation together.
  // Re-read the physical row and its companions. Only immutable decoding
  // inputs survive within this Read. The decoder matches their wires again.
  let identity = self.operation_run_identity
  self.invalidate_operation_run()
  if self.operation_active {
    self.operation_run_identity = identity
  }
  self
  .verify_submission_locked(epoch, reference, scope, true, reads=Some(reads))
  .bind(_ => self.saved_run_state_locked(reference, request, reads=Some(reads)))
}

///|
/// A control Read borrows one running publication, identified by its
/// namespace, current authority scope and retained Run definition.
fn NativeLocalSourceControl::matches_run(
  self : NativeLocalSourceControl,
  namespace_id : String,
  scope : String,
  definition_cid : String,
) -> Bool {
  self.key == { namespace_id, scope, definition_cid, }
}

///|
fn NativeLocalStoreOperation::reading_run(
  self : Self,
  namespace_id : String,
  scope : String,
  definition : @publication.PublicationContract,
) -> Bool {
  self.receiver.source_control is Some(control) &&
  control.reading &&
  control.matches_run(
    namespace_id,
    scope,
    @publication.publication_contract_identity(definition),
  )
}

///|
pub(all) enum NativeRunStatusStoreLoan {
  StatusStoreReadable
  StatusStoreAwaitingReturn
  StatusStoreUnavailable
}

///|
/// Select a physical Store before borrowing its Read. This does not authorize
/// a Run or replace the original Store and Journal checks inside that Read.
pub fn NativeLocalStoreOperation::status_store_loan(
  self : Self,
  namespace_id : String,
  scope : String,
  definition_cid : String,
) -> NativeRunStatusStoreLoan {
  let receiver = self.receiver
  guard receiver.ready &&
    !receiver.closing &&
    !receiver.closed &&
    receiver.primary is None else {
    return StatusStoreUnavailable
  }
  if receiver.domain is StoreRunObservationDomain ||
    (
      receiver.source_control is Some(control) &&
      control.matches_run(namespace_id, scope, definition_cid)
    ) {
    StatusStoreReadable
  } else {
    StatusStoreAwaitingReturn
  }
}

///|
/// Observe the existing installed availability profile in a returned scope.
/// The observation opens no delivery and cannot write the saved state.
pub fn NativeLocalJournalCapture::observe_status_original_in_original_read(
  self : NativeLocalJournalCapture,
  authority : NativeLocalPolicyAuthority,
  original : NativeClientOriginalRunSelection,
  store : @publication_store.Store,
  namespace_id : String,
  operation : NativeLocalStoreOperation,
  sample : Int64,
) -> Result[
  @host.ClientStatusObservation[NativeClientStatusEvidence],
  @host.ClientStatusIssue[NativeClientStatusCause],
] {
  guard @values.epoch_milliseconds_timestamp(sample) is Some(at) else {
    return Err(@host.StatusClockFailure(StatusSavedState(Unavailable)))
  }
  guard authority.belongs_to_original_run_read(self) &&
    original.scope == authority.scope else {
    return Err(@host.StatusForeignOriginal)
  }
  // The active Source still owns its Store for publication. Observe the same
  // Run's retained control state before that Store has an outcome to refresh.
  if operation.reading_run(namespace_id, original.scope, original.definition()) {
    return self
      .restore_status_original_in_original_read(
        authority,
        original,
        sample.to_double(),
      )
      .map_err(issue => @host.StatusObservationFailure(StatusAdoption(issue)))
      .bind(state => {
        state.map_err(issue => {
          @host.StatusObservationFailure(StatusSavedState(issue))
        })
      })
      .bind(native_status_retained_observation)
  }
  let unavailable : NativeClientSavedRunStateIssue = Journal(CustodyLost)
  let observed_clocks = []
  let result = self.with_original_journal_entries(
    (_, _) => Ok(Err(unavailable)),
    (host, queries, write) => {
      host.observe_original_run_availability(
        self, authority, original, store, namespace_id, operation, at, queries, write,
        observed_clocks,
      )
    },
  )
  // A borrower only learns that its original Journal scope was returned here.
  if result is Ok(_) {
    let clocks = store.publication_clocks()
    for clock in observed_clocks {
      let (key, at) = clock
      clocks.confirm(key, at)
    }
  }
  let (prior, observed) = match result {
    Err(issue) =>
      return Err(@host.StatusObservationFailure(StatusAdoption(issue)))
    Ok(Err(Journal(issue))) => return Err(native_status_journal_issue(issue))
    Ok(Err(issue)) =>
      return Err(@host.StatusObservationFailure(StatusSavedState(issue)))
    Ok(Ok(value)) => value
  }
  let (wire, manifest, binding, basis) = match observed {
    Some((manifest, wire, binding)) =>
      (wire, Some(manifest), Some(binding), @host.ResultAvailability)
    None => (prior.wire(), None, None, @host.RestoredStatus)
  }
  Ok({ value: wire, manifest, basis, evidence: { prior, binding, }, })
}

///|
fn https_run_read_issue(
  issue : NativeLocalRunReadAdmissionIssue,
) -> NativeLocalAdoptionIssue {
  match issue {
    RunReadScope(issue) => issue
    RunReadUnavailable | RunReadDenied => Journal(AuthorizationDenied)
  }
}
