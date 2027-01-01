///|
const NATIVE_MODEL_TURN_STEPS : Int32 = 31

///|
priv enum ModelEntryRefusal {
  NotPersisted
  RawDenied(String)
}

///|
// Caller retention inside the existing Native Host, not another Model,
// Resource, Journal or cleanup owner. The installing caller funds this fixed
// control and retains it before attempting open; the original Model read
// consumer and its Scope remain responsible for every partial constructor.
struct NativeClientMockModelWork {
  capture : NativeLocalJournalCapture
  request : @host.ClientRequestIdentity
  compiled : @host.ClientCompiledRun
  definition : @publication.PublicationContract
  graph : @host.ClientInferPlanGraph
  provider_role : NativeClientModelWorkProvider
  mut scheduled_mock_store : @publication_store.Store?
  mut mock_output_policy : NativeModelPendingEgress?
  mut retained_mock_binding : @publication.RunEvidenceValue?
  mut output_dependencies : NativeRetainedModelDependencies?
  mut effect_model_input : ((
    @execution.GeneratedSequence,
    Array[@compute_local.ManagedProviderInput],
  ) -> Result[@infer.Execution, @infer.Issue])?
  mut managed_task_output : @infer.OutputUse?
  _retained_provider : @model.ModelProvider
  _retained_limits : @infer.Limits
  _retained_observation_capacity : @execution.ExecutionCapacity
  principal : String
  namespace_id : String
  current_time : () -> String
  mut resumption : NativeModelWorkResumption?
  mut resume_authorization : @authorization.RuntimeAction?
  mut host_decision_current : (() -> Bool)?
  mut restored_model_entries : Int32
  mut first_start : NativeClientWorkFirstStart?
  mut active : @infer.Execution?
  mut prepared : @model.ModelPreparedCallSet?
  mut captured_input : NativeModelCapturedInput?
  mut admission : @host.ClientInferDispatchAdmission?
  mut scope : @publication.BoundModelInvocationScope?
  mut model_waiting_enabled : Bool
  mut account : @authorization.AdmittedAccountConfiguration?
  mut observation_time : String?
  mut entry : @model.ModelCallEntry?
  mut entry_recording : Bool
  mut entry_recorded : Bool
  mut entry_attempt : (Int32, String)?
  mut file_stop_notice : NativeFileModelStopNotice?
  mut entry_refusal : ModelEntryRefusal?
  mut entry_issue : NativeLocalAdoptionIssue?
  mut settlement_raw_funding : @publication.BoundModelRawResponse?
  mut settlement : NativeMockModelSettlement?
  mut has_new_model_entry : Bool
  mut full_evaluation : Bool
  mut evaluation_preparation : NativeModelEvaluationPreparation?
  mut evidence_slots : Array[NativeEvaluationSlot]?
  mut acknowledged_http_call : NativeModelCooperativeCall?
  mut effect_review : NativeLocalEffectReview?
  mut publication_capacity : @model.OriginalModelPublicationCapacity?
  mut publication_retained : Int64
  mut publication_execution : Int64
  mut observation : @infer.ObservationIssuance?
  mut observation_extent : NativeObservationExtent?
  mut publication_inputs : (Array[String], Array[@publication.RunEvidenceValue])?
  mut local_scan : @execution.CompletedRelationIdentityScan?
  mut local_receipt : @execution.CompletedRelationExportReceipt?
  mut local_observation : @infer.LocalModelObservation?
  mut local_use : @infer.OutputUse?
  mut lookup_entries : Array[NativeMockLookupJournalEntry]?
  mut open_attempted : Bool
  mut advancing : Bool
  mut waiting_for_original_io : Bool
  mut closing : Bool
  mut closed : Bool
}

///|
priv enum NativeObservationExtent {
  ResultObservationExtent(@execution.ExecutionCapacity)
  EffectObservationExtent(@execution.ExecutionCapacity)
}

///|
pub(all) enum NativeClientMockModelIssue {
  ForeignOriginal
  NotOpened
  CleanupPending
  Account(@authorization.AccountOutcome)
  Original(NativeLocalAdoptionIssue)
  Model(@infer.Issue)
  Binding(@infer.InvocationBindingIssue)
  Dispatch(@host.ClientInferDispatchIssue)
  Egress(@host.ClientInferEgressIssue)
  Evidence(@publication.RunEvidenceValueIssue)
  Capture(@model.ModelExecutionIssue)
  Store(@publication_store.NativePublicationStoreIssue)
  Transport(NativeClientModelHttpIssue)
  Start(NativeClientSourceWorkIssue)
  SourceCapture(@local.ClientSourceCaptureIssue)
  Review(NativeClientMockEffectReviewIssue)
  Encoding
}

///|
/// Fixed caller control only. This does not enter a read, open a new Ledger,
/// start input, issue a Run or authorize a provider. The caller retains it
/// before its first fallible original Model constructor.
pub fn prepare_native_client_mock_model_work(
  capture : NativeLocalJournalCapture,
  request : @host.ClientRequestIdentity,
  compiled : @host.ClientCompiledRun,
  definition : @publication.PublicationContract,
  graph : @host.ClientInferPlanGraph,
  profile : @environment.ModelMockProfile,
  provider : @model.ModelProvider,
  limits : @infer.Limits,
  principal : String,
  namespace_id : String,
  current_time : () -> String,
) -> Result[NativeClientMockModelWork, NativeClientMockModelIssue] {
  if !@environment.model_mock_profile_current(profile) {
    return Err(ForeignOriginal)
  }
  prepare_native_client_model_work(
    capture,
    request,
    compiled,
    definition,
    graph,
    Mock(profile),
    provider,
    limits,
    principal,
    namespace_id,
    current_time,
  )
}

///|
fn prepare_native_client_model_work(
  capture : NativeLocalJournalCapture,
  request : @host.ClientRequestIdentity,
  compiled : @host.ClientCompiledRun,
  definition : @publication.PublicationContract,
  graph : @host.ClientInferPlanGraph,
  provider_role : NativeClientModelWorkProvider,
  provider : @model.ModelProvider,
  limits : @infer.Limits,
  principal : String,
  namespace_id : String,
  current_time : () -> String,
  resumption~ : NativeModelWorkResumption? = None,
) -> Result[NativeClientMockModelWork, NativeClientMockModelIssue] {
  if principal.is_empty() ||
    namespace_id.is_empty() ||
    @infer.check_original_composed_preparation(
      compiled,
      definition,
      graph.occurrence,
      graph,
    )
    is Err(_) {
    return Err(ForeignOriginal)
  }
  guard native_client_mock_model_observation_capacity(limits)
    is Some(observation_capacity) else {
    return Err(Encoding)
  }
  Ok({
    capture,
    request,
    compiled,
    definition,
    graph,
    provider_role,
    scheduled_mock_store: None,
    mock_output_policy: None,
    retained_mock_binding: None,
    output_dependencies: None,
    effect_model_input: None,
    managed_task_output: None,
    _retained_provider: provider,
    _retained_limits: limits,
    _retained_observation_capacity: observation_capacity,
    principal,
    namespace_id,
    current_time,
    resumption,
    resume_authorization: None,
    host_decision_current: None,
    restored_model_entries: 0,
    first_start: None,
    active: None,
    prepared: None,
    captured_input: None,
    admission: None,
    scope: None,
    model_waiting_enabled: false,
    account: None,
    observation_time: None,
    entry: None,
    entry_recording: false,
    entry_recorded: false,
    entry_attempt: None,
    file_stop_notice: None,
    entry_refusal: None,
    entry_issue: None,
    settlement_raw_funding: None,
    settlement: None,
    has_new_model_entry: false,
    evidence_slots: None,
    full_evaluation: false,
    evaluation_preparation: None,
    acknowledged_http_call: None,
    effect_review: None,
    publication_capacity: None,
    publication_retained: 0L,
    publication_execution: 0L,
    observation: None,
    observation_extent: None,
    publication_inputs: None,
    local_scan: None,
    local_receipt: None,
    local_observation: None,
    local_use: None,
    lookup_entries: Some([]),
    open_attempted: false,
    advancing: false,
    waiting_for_original_io: false,
    closing: false,
    closed: false,
  })
}

///|
/// Check the original start and actual Source permission at each physical
/// boundary. No Source name, checked catalogue or retained token is an Allow.
pub fn NativeClientMockModelWork::require_source_in_original_read(
  self : Self,
  control_connection : String,
  source_connection : String,
  resource : String,
  https_write~ : NativeLocalConfiguredHttpsWrite? = None,
) -> Result[Unit, NativeClientMockModelIssue] {
  if self.resumption is Some({ owner, mode: ClaimedModel, .. }) {
    return self.capture
      .require_recovered_effect_source_in_original_read(
        owner,
        self.principal,
        control_connection,
        source_connection,
        resource,
        self.current_time,
        () => !self.closing && !self.closed,
        https_write~,
      )
      .map_err(issue => Original(issue))
  }
  guard self.first_start is Some(first) && !self.closing && !self.closed else {
    return Err(ForeignOriginal)
  }
  let result = self.capture.require_effect_source_in_original_read(
    first,
    self.request,
    self.principal,
    control_connection,
    source_connection,
    resource,
    () => !self.closing && !self.closed,
    https_write~,
  )
  match result {
    Ok(value) => value.map_err(issue => Start(issue))
    Err(issue) => Err(Original(issue))
  }
}

///|
/// Observe progress on the original work after a Source or target read was admitted.
pub fn NativeClientMockModelWork::require_effect_read_progress_in_original_read(
  self : Self,
) -> Result[Unit, NativeClientMockModelIssue] {
  if self.resumption is Some({ owner, mode: ClaimedModel, .. }) {
    guard !self.closing && !self.closed else { return Err(ForeignOriginal) }
    return self.capture
      .with_original_journal_queries((host, queries) => {
        owner
        .require_effect_progress(
          host.journal,
          queries.access(),
          (self.current_time)(),
        )
        .map(_ => ())
      })
      .map_err(issue => Original(issue))
  }
  guard self.first_start is Some(first) && !self.closing && !self.closed else {
    return Err(ForeignOriginal)
  }
  match
    self.capture.require_effect_work_progress_in_original_read(
      first,
      self.request,
      () => !self.closing && !self.closed,
    ) {
    Ok(value) => value.map_err(issue => Start(issue))
    Err(issue) => Err(Original(issue))
  }
}

///|
/// Observe this same accepted/started Run and its actual Account while the
/// caller has entered its captured Read. The bounded next Model step consumes
/// these originals without nesting filesystem/SQLite callbacks in Core. This
/// is an Account snapshot, never a cached Allow; dispatch still uses Core's
/// existing exact Task/Scope authorization owner. Refresh before every step.
pub fn NativeClientMockModelWork::observe_step_in_original_read(
  self : Self,
) -> Result[Unit, NativeClientMockModelIssue] {
  self.observe_model_step_in_original_read(physical=false)
}

///|
fn NativeClientMockModelWork::observe_model_step_in_original_read(
  self : Self,
  physical~ : Bool,
  under_advance~ : Bool = false,
  waiting_submission~ : NativeClientSubmittedIntentRecord? = None,
) -> Result[Unit, NativeClientMockModelIssue] {
  try {
    if self.closing ||
      self.closed ||
      self.advancing != under_advance ||
      self.entry_issue is Some(_) {
      return Err(ForeignOriginal)
    }
    self.account = None
    self.resume_authorization = None
    self.observation_time = None
    // The clock may reenter. Observe the physical originals AFTER it returns.
    let at = (self.current_time)()
    if self.closing || self.closed || self.advancing != under_advance {
      return Err(ForeignOriginal)
    }
    if self.resumption is Some(resumed) &&
      resumed.mode is ClaimedModel &&
      resumed.owner is CheckpointOwner(claim) &&
      self.provider_role is PortableHttp(http) {
      mock_model_require(
        claim
        .renew_if_due(
          self.capture,
          self.principal,
          resumed.connection,
          self.namespace_id,
          http.store,
          at,
          self.current_time,
        )
        .map_err(issue => NativeClientMockModelIssue::Original(issue)),
      )
    }
    // Portable HTTP steps also borrow the Account for Raw and dependent
    // evidence. Those checks are separate from prepared send authorization.
    let observe_account = self.resumption is Some(_) ||
      physical ||
      self.provider_role is PortableHttp(_) ||
      !(self.prepared is Some(prepared) &&
      @model.prepared_model_send_authorized(prepared))
    if self.host_decision_current is Some(current) && !current() {
      return Err(Original(Journal(AuthorizationDenied)))
    }
    let (account, resumed_action) = mock_model_require(
      self.capture
      .with_current_adoption_material_in_original_read((
        host,
        material,
        operations,
      ) => {
        if self.resumption is Some(resumed) &&
          !(self.capture.operation_scope(
            host,
            material,
            self.principal,
            resumed.connection,
          )
          is Ok(scope) &&
          scope == @host.client_request_authority_scope_cid(self.request)) {
          return Err(Journal(AuthorizationDenied))
        }
        if self.resumption is None &&
          self.first_start is Some(start) &&
          start.target_claim() is Some(claim) &&
          claim.entered &&
          claim.lease.renewal_due((claim.clock)()) {
          guard start.request == self.request &&
            physical_equal(start.journal, host.journal) else {
            return Err(Journal(ForeignRun))
          }
          let current = () => {
            !self.closing &&
            !self.closed &&
            self.current_model_execution_account(host, material) is Ok(account) &&
            account.configuration_cid() == claim.review.configuration_cid &&
            start.target_model_current()
          }
          if host.journal.renew_effect_resume_with_operations(
              claim.lease,
              current,
              claim.clock,
              operations,
              target_owner=Some(start),
            )
            is Err(issue) {
            return Err(Journal(issue))
          }
        }
        let record = match
          host.journal.retained_for_run_observation(
            self.request,
            operations.reads,
          ) {
          Ok(Some(value)) => value
          Ok(None) => return Err(Journal(CustodyLost))
          Err(issue) => return Err(Journal(issue))
        }
        if !record.dispatch_reserved ||
          !record.physical_start_claimed ||
          record.cancellation_requested() ||
          @publication.publication_contract_identity(record.definition) !=
          @publication.publication_contract_identity(self.definition) {
          return Err(Journal(ForeignRun))
        }
        if waiting_submission is Some(original) &&
          !original.owns_model_run(record) {
          return Err(Journal(CustodyLost))
        }
        let current = if observe_account {
          match self.current_model_execution_account(host, material) {
            Ok(account) => Some(account)
            Err(issue) => return Err(issue)
          }
        } else {
          None
        }
        let action = match (self.resumption, current) {
          (Some(resumed), Some(account)) if resumed.mode is ClaimedModel &&
            resumed.owner is CheckpointOwner(claim) =>
            match claim.authorize_current_entry(record, account, at) {
              Ok(value) => Some(value)
              Err(_) if (
                  self.entry_recorded ||
                  claim.original.inventory.inventory.entered_slots > 0
                ) &&
                resumed.owner.owns_recorded_model_response(record, at) => None
              Err(issue) => return Err(Journal(issue))
            }
          (Some(resumed), Some(account)) if resumed.owner
            is SettledOwner(initial) &&
            (
              resumed.direct_successor() ||
              (
                resumed.mode is ClaimedModel &&
                initial.saved.inventory.has_replayable_prefix()
              )
            ) => {
            guard initial.matches_run(record) &&
              initial.allows_initial_account(account, at) &&
              self.provider_role is PortableHttp(http) &&
              http.store.owns_exclusive_advisory_writer() else {
              return Err(Journal(AuthorizationDenied))
            }
            None
          }
          (Some(resumed), _) if !physical &&
            resumed.owner.owns_recorded_model_response(record, at) => None
          (None, _) if self.owns_initial_model_run(record) => None
          _ => return Err(Journal(ForeignRun))
        }
        // Returning from the dependency Store also requires a fresh Run
        // cut when the original producer only observes recorded responses.
        if physical || under_advance {
          host.journal
          .recheck_model_run_cut(self.request, operations.reads)
          .map_err(issue => NativeLocalAdoptionIssue::Journal(issue))
          .map(_ => (current, action))
        } else {
          Ok((current, action))
        }
      })
      .map_err(issue => NativeClientMockModelIssue::Original(issue)),
    )
    if self.closing || self.closed || self.advancing != under_advance {
      return Err(ForeignOriginal)
    }
    if self.resumption is Some(resumed) &&
      resumed.mode is WaitingSuccessor &&
      resumed.direct_successor() &&
      self.scope is Some(scope) {
      let checked = mock_model_require(
        self
        .read_direct_successor(resumed, scope)
        .map_err(issue => NativeClientMockModelIssue::Original(issue)),
      )
      self.resumption = Some({
        ..resumed,
        mode: DirectSuccessor(scope, checked),
      })
    }
    if self.resumption.bind(resumed => resumed.inventory()) is Some(inventory) &&
      self.restored_model_entries < inventory.inventory.entered_slots &&
      self.prepared is Some(prepared) {
      mock_model_require(self.restore_resumed_model_history(prepared))
      if self.closing || self.closed || self.advancing != under_advance {
        return Err(ForeignOriginal)
      }
    }
    self.account = account
    self.resume_authorization = resumed_action
    self.observation_time = Some(at)
    Ok(())
  } catch {
    NativeMockModelStop(issue) => Err(issue)
  }
}

///|
// The scheduler and Entry Write recheck the same authority through which
// the caller opened this Model Work.
fn NativeClientMockModelWork::current_model_execution_account(
  self : Self,
  host : NativeLocalHostConnection,
  material : @host.ClientLocalAdoptedHostMaterial[
    @sqlite.Database,
    NativeLocalAdoptionIssue,
  ],
) -> Result[
  @authorization.AdmittedAccountConfiguration,
  NativeLocalAdoptionIssue,
] {
  match self.provider_role {
    PortableHttp({ account_source: SubmittedHttpsModelAccount(write), .. }) => {
      guard write.authority.configured_https_write_account() is Some(account) else {
        return Err(Journal(AuthorizationDenied))
      }
      Ok(account)
    }
    PortableHttp(
      { account_source: ResumedHttpsModelAccount(principal, current), .. },
    ) => {
      let scope = @host.client_request_authority_scope_cid(self.request)
      guard self.capture.configured_model_resume_account_in_original_read(
          (principal, current),
          scope,
        )
        is Some(account) else {
        return Err(Journal(AuthorizationDenied))
      }
      Ok(account)
    }
    _ =>
      @host.client_local_adopted_current_account(material, host.database).map_err(
        local_current_material_issue,
      )
  }
}

///|
/// Retain completion only for the active execution of this Model Work.
fn NativeClientMockModelWork::retain_managed_task_output(
  self : Self,
  active : @infer.Execution,
) -> Bool {
  guard self.managed_task_output is None &&
    self.active is Some(original) &&
    physical_equal(original, active) &&
    @infer.acquire_output(active) is Some(held) else {
    return false
  }
  self.managed_task_output = Some(held)
  true
}

///|
/// Enter the already claimed same-Run read consumer. Every constructor stays
/// in the original Model frame. A failed open cannot start again or invent a
/// replacement read; its installing caller retires that same partial Scope.
pub fn NativeClientMockModelWork::open_with_original_model_scope(
  self : Self,
  scope : @host.ClientModelReadScope,
  prefix : @execution.GeneratedSequence,
  suffix : @execution.GeneratedSequence?,
  inputs : Array[@compute_local.ManagedProviderInput],
  retain_read : (@host.ClientModelReadPreparation) -> Unit,
  sources~ : @host.ClientInferComposedSources? = None,
) -> Result[@infer.Execution, NativeClientMockModelIssue] {
  let retained = self._retained_limits.mapping.logical.max_live_value_bytes
  let execution = self._retained_limits.identity.wire.max_bytes.to_int64()
  @host.prepare_claimed_client_model_read(
    scope,
    self.compiled,
    self.definition,
    self.graph,
    retained,
    execution,
    retain_read,
  )
  .map_err(issue => {
    NativeClientMockModelIssue::Model(
      @infer.OriginalCapacity(@host.Read(issue)),
    )
  })
  .bind(pair => {
    let (read, consumer) = pair
    self.open(
      prefix,
      consumer,
      retained,
      execution,
      retained,
      execution,
      sources~,
      input_body_read=Some(read),
      inputs~,
      compiled_prefix=true,
      compiled_suffix=suffix,
    )
  })
  .bind(_ => self.borrow_opened_original_model())
}

///|
// Check the ports supplied by this original DAG before opening the Model.
fn NativeClientMockModelWork::check_original_model_task_ports(
  self : Self,
  inputs : Array[@compute_local.ManagedProviderInput],
) -> Result[Unit, NativeClientMockModelIssue] {
  if self.requires_model_output_dependencies() {
    guard self.output_dependencies is Some(staged) &&
      staged.egress is Some(_) &&
      staged.ports.all(port => {
        match port.input {
          InternalModelInput(_, edge, read) =>
            inputs.get(@strategy.data_edge_input(edge))
            is Some(@compute_local.RelationInput(actual)) &&
            @execution.producer_read_matches_original_operation(actual, read)
          _ => true
        }
      }) else {
      return Err(Egress(ForeignOwner))
    }
  }
  Ok(())
}

///|
/// Open the Model using the consumer retained by its owning scope.
pub fn NativeClientMockModelWork::open(
  self : Self,
  sequence : @execution.GeneratedSequence,
  consumer : @host.ClientModelReadConsumer,
  read_retained_bytes : Int64,
  read_execution_bytes : Int64,
  model_retained_bytes : Int64,
  model_execution_bytes : Int64,
  sources~ : @host.ClientInferComposedSources? = None,
  input_body_read~ : @host.ClientModelReadPreparation? = None,
  inputs~ : Array[@compute_local.ManagedProviderInput] = [],
  prior_input_work~ : Int64 = 0L,
  compiled_prefix~ : Bool = false,
  compiled_suffix~ : @execution.GeneratedSequence? = None,
) -> Result[Unit, NativeClientMockModelIssue] {
  try {
    if self.open_attempted ||
      self.closing ||
      self.closed ||
      self.advancing ||
      self.account is None ||
      self.observation_time is None {
      return Err(ForeignOriginal)
    }
    if prior_input_work < 0L ||
      prior_input_work > self._retained_limits.input.max_work.to_int64() {
      return Err(Model(@infer.Input(@local.InvalidLimits)))
    }
    self.open_attempted = true
    let (_, _, model_step) = @host.client_infer_occurrence_coordinates(
      self.graph.occurrence,
    )
    // Real producer ports consume exactly the checked pre-Model prefix. Keep
    // the full original for the later suffix; this view preserves its owner
    // and step coordinates and neither recompiles nor copies kernel contexts.
    let input_sequence = if @host.client_infer_occurrence_operand_slot(
        self.graph.occurrence,
      )
      is Some(_) {
      guard @host.client_infer_boundary_sequence_matches(
        self.graph.occurrence,
        sequence,
      ) else {
        return Err(ForeignOriginal)
      }
      sequence
    } else if compiled_prefix {
      guard @execution.generated_sequence_step_count(sequence) == model_step else {
        return Err(ForeignOriginal)
      }
      sequence
    } else if sources.bind(original => {
        @host.client_infer_composed_keyed_lookup(
          original,
          self.graph.occurrence,
        )
      })
      is Some(_) {
      // The retained lookup selects its original join-to-Model range.
      sequence
    } else {
      guard @execution.select_generated_sequence_prefix(
          sequence,
          model_step - 1,
        )
        is Some(prefix) else {
        return Err(Model(@infer.Input(@local.UnsupportedProgram)))
      }
      prefix
    }
    let opened = match self.resumption.bind(resumed => resumed.input()) {
      Some(input) => {
        guard prior_input_work == 0L else { return Err(ForeignOriginal) }
        @infer.start_original_retained_composed(
          self.graph,
          input_sequence,
          inputs,
          self._retained_provider,
          input,
          @host.client_request_authority_scope_cid(self.request),
          () => !self.closing && !self.closed,
          self._retained_limits,
          self.compiled,
          self.definition,
          consumer,
          read_retained_bytes,
          read_execution_bytes,
          model_retained_bytes,
          model_execution_bytes,
          sources~,
          input_body_read~,
        )
      }
      None =>
        @infer.start_original_composed(
          self.graph.occurrence,
          self.graph,
          input_sequence,
          inputs,
          self._retained_provider,
          self._retained_limits,
          self.compiled,
          self.definition,
          consumer,
          read_retained_bytes,
          read_execution_bytes,
          model_retained_bytes,
          model_execution_bytes,
          sources~,
          input_body_read~,
          prior_input_work~,
        )
    }
    let active = mock_model_require(
      opened.map_err(issue => NativeClientMockModelIssue::Model(issue)),
    )
    self.active = Some(active)
    guard @host.client_infer_occurrence_output_step(self.graph.occurrence)
      is Some(last) &&
      last >= model_step else {
      return Err(ForeignOriginal)
    }
    if last > model_step {
      // Ordinary deferred providers borrow the funded suffix lowered by
      // Request preparation. The existing Effect route still uses its whole
      // selected sequence. The Core checks exact owner and step coordinates.
      let suffix = if compiled_prefix {
        compiled_suffix
      } else {
        @execution.select_generated_sequence_range(
          sequence,
          model_step + 1,
          last,
        )
      }
      guard suffix is Some(suffix) else { return Err(ForeignOriginal) }
      mock_model_require(
        @infer.bind_compute_suffix(active, suffix).map_err(issue => {
          NativeClientMockModelIssue::Model(issue)
        }),
      )
    }
    if compiled_suffix is Some(_) && (!compiled_prefix || last == model_step) {
      return Err(ForeignOriginal)
    }
    mock_model_require(
      @infer.require_model_call_entry(active).map_err(issue => {
        NativeClientMockModelIssue::Binding(issue)
      }),
    )
    if self.resumption.bind(resumed => resumed.inventory()) is Some(inventory) {
      mock_model_require(
        @infer.restrict_model_send_slots(active, inventory.inventory).map_err(issue => {
          NativeClientMockModelIssue::Model(issue)
        }),
      )
    }
    let execution = @host.client_infer_plan_graph_execution_contract(self.graph)
    let task = @environment.model_execution_task(execution)
    let region = @environment.model_task_region_at(task, 0).unwrap_or("")
    let egress = match self.provider_role {
      Mock(_) if self.mock_output_policy is Some(_) => {
        guard self.output_dependencies is Some(staged) &&
          staged.egress is Some(admitted) else {
          return Err(Egress(UnknownClassification))
        }
        admitted
      }
      Mock(profile) =>
        mock_model_require(
          @host.admit_client_infer_occurrence_egress(
            self.graph.occurrence,
            execution,
            () => {
              if self.closing {
                None
              } else {
                @mock_model.observe_model_egress(profile, region)
              }
            },
          ).map_err(issue => NativeClientMockModelIssue::Egress(issue)),
        )
      PortableHttp(work) => {
        let egress = match work.installation.run_policy.egress {
          NativeEgressReady(admission, _) => admission
          NativeEgressPending(_) => {
            guard self.output_dependencies is Some(staged) &&
              staged.egress is Some(admitted) else {
              return Err(Egress(UnknownClassification))
            }
            admitted
          }
        }
        mock_model_require(
          work.bind_preflight(
            active,
            full_evaluation=self.full_evaluation,
            completion_only=self.resumption is Some(resumed) &&
              resumed.completion_only(),
          ),
        )
        egress
      }
    }
    mock_model_require(
      @infer.bind_egress_admission(active, egress).map_err(issue => {
        NativeClientMockModelIssue::Model(issue)
      }),
    )
    Ok(())
  } catch {
    NativeMockModelStop(issue) => Err(issue)
  }
}

///|
fn NativeClientMockModelWork::current_step(
  self : Self,
) -> Result[
  (@authorization.AdmittedAccountConfiguration, String),
  @host.ClientInferDispatchIssue,
] {
  guard self.advancing &&
    !self.closing &&
    !self.closed &&
    self.account is Some(account) &&
    self.observation_time is Some(at) else {
    return Err(@host.ForeignRun)
  }
  Ok((account, at))
}

///|
// Measure and write the same closed body. The prepared set is the original
// ordered inventory and stays current across the synchronous construction.
fn emit_native_model_invocation_scope(
  writer : @encode.Writer,
  definition : @publication.PublicationContract,
  prepared : @model.ModelPreparedCallSet,
  input : @publication.RunEvidenceValue,
  count : Int32,
  provider : @publication.RunEvidenceValue,
  boundary : @publication.ModelInvocationBoundary,
) -> Unit raise {
  @encode.begin_object(writer)
  @encode.key(writer, "version")
  @encode.string_value(writer, "actql-model-invocation-scope/0.1")
  @encode.key(writer, "run_definition_cid")
  @encode.string_value(
    writer,
    @publication.publication_contract_identity(definition),
  )
  @encode.key(writer, "task_index")
  @encode.number_value(writer, boundary.task_index.to_double())
  @encode.key(writer, "strategy_revision")
  @encode.number_value(writer, boundary.strategy_revision.to_double())
  @encode.key(writer, "inference_barrier_cid")
  @encode.string_value(writer, boundary.inference_barrier_cid)
  @encode.key(writer, "input_artifact_cid")
  @encode.string_value(writer, @publication.run_evidence_value_identity(input))
  @encode.key(writer, "model_call_slot_cids")
  @encode.begin_array(writer)
  for slot in 0..<count {
    guard @model.prepared_model_call_at(prepared, slot) is Some(call) else {
      raise NativeMockModelStop(ForeignOriginal)
    }
    @encode.string_value(writer, @publication.run_evidence_value_identity(call))
  }
  @encode.end_array(writer)
  @encode.key(writer, "provider_binding_cid")
  @encode.string_value(
    writer,
    @publication.run_evidence_value_identity(provider),
  )
  @encode.key(writer, "authorization_context")
  @encode.begin_object(writer)
  for
    (key, value) in [
      ("account_id", boundary.account_id),
      ("configuration_cid", boundary.configuration_cid),
      ("entry_id", boundary.entry_id),
      ("principal", boundary.principal),
      ("connection", boundary.connection),
      ("resource", boundary.resource),
      ("operation", "infer"),
      ("boundary", "activation"),
      ("context_cid", boundary.context_cid),
    ] {
    @encode.key(writer, key)
    @encode.string_value(writer, value)
  }
  @encode.end_object(writer)
  @encode.end_object(writer)
}

///|
fn native_model_invocation_scope(
  definition : @publication.PublicationContract,
  prepared : @model.ModelPreparedCallSet,
  provider : @publication.RunEvidenceValue,
  boundary : @publication.ModelInvocationBoundary,
) -> Result[@publication.RunEvidenceValue, NativeClientMockModelIssue] {
  guard @model.prepared_model_input_artifact(prepared) is Some(input) &&
    @model.prepared_model_call_count(prepared) is Some(count) else {
    return Err(ForeignOriginal)
  }
  // Cold restoration admits this same sealed protocol document.
  let limits = @checkpoint.installed_checkpoint_wire_limits()
  try {
    let measure = @encode.construction_measuring_writer(
      limits.max_wire_bytes,
      limits.max_nodes,
      limits.max_depth,
    )
    emit_native_model_invocation_scope(
      measure, definition, prepared, input, count, provider, boundary,
    )
    let measured = @encode.finish_construction_measurement(measure)
    let { bytes, nodes, depth, .. } = measured
    let (sealed_bytes, sealed_nodes) = mock_model_require(
      native_model_invocation_scope_extent(measured, limits),
    )
    guard native_model_invocation_scope_construction(
        measured, sealed_bytes, count, boundary,
      )
      is Some((retained, working)) else {
      return Err(Encoding)
    }
    match
      @model.fund_prepared_model_invocation_scope(prepared, retained, working) {
      Err(issue) => return Err(Model(@infer.Model(issue)))
      Ok(_) => ()
    }
    let writer = @encode.writer(bytes, nodes, depth)
    emit_native_model_invocation_scope(
      writer, definition, prepared, input, count, provider, boundary,
    )
    @publication.seal_run_evidence_value(
      "model_invocation_scope",
      @encode.finish(writer),
      sealed_bytes,
      sealed_nodes,
      depth,
    ).map_err(issue => NativeClientMockModelIssue::Evidence(issue))
  } catch {
    NativeMockModelStop(issue) => Err(issue)
    @encode.OutputLimit => Err(native_model_invocation_scope_limit)
    _ => Err(Encoding)
  }
}

///|
fn NativeClientMockModelWork::mock_provider_binding(
  self : Self,
  fund~ : (String) -> Bool = _ => true,
) -> Result[@publication.RunEvidenceValue, NativeClientMockModelIssue] {
  guard self.provider_role is Mock(profile) &&
    @environment.model_mock_profile_current(profile) else {
    return Err(ForeignOriginal)
  }
  if self.retained_mock_binding is Some(binding) {
    return Ok(binding)
  }
  let task = @environment.model_execution_task(
    @host.client_infer_plan_graph_execution_contract(self.graph),
  )
  let connection = @environment.model_task_connector(task)
  if !fund(connection) {
    return Err(Original(ConfigurationLimit))
  }
  // Borrow the originals after funding so a refusal cannot retain a Binding.
  guard @environment.model_mock_profile_originals(profile) is Some(originals) else {
    return Err(ForeignOriginal)
  }
  @host.issue_client_model_provider_binding(
    connection,
    originals.0,
    originals.2,
    originals.4,
  )
  .map_err(issue => NativeClientMockModelIssue::Evidence(issue))
  .map(binding => {
    self.retained_mock_binding = Some(binding)
    binding
  })
}

///|
fn NativeClientMockModelWork::mock_provider_output_identity(
  self : Self,
  fund~ : (String) -> Bool = _ => true,
) -> Result[(String, String, String, String), NativeClientMockModelIssue] {
  guard self.provider_role is Mock(profile) else { return Err(ForeignOriginal) }
  let task = @environment.model_execution_task(
    @host.client_infer_plan_graph_execution_contract(self.graph),
  )
  let (_, _, task_cid) = @environment.model_task_identity(task)
  let (_, schema) = @environment.model_task_schema_cids(task)
  guard @environment.model_mock_execution_profile_identity(profile)
    is Some(profile_cid) else {
    return Err(ForeignOriginal)
  }
  self
  .mock_provider_binding(fund~)
  .map(binding => {
    (
      task_cid,
      @publication.run_evidence_value_identity(binding),
      profile_cid,
      schema,
    )
  })
}

///|
fn NativeClientMockModelWork::bind_prepared(
  self : Self,
  active : @infer.Execution,
  prepared : @model.ModelPreparedCallSet,
) -> Result[Unit, NativeClientMockModelIssue] {
  try {
    guard self.prepared is None &&
      self.admission is None &&
      self.account is Some(account) &&
      self.observation_time is Some(at) &&
      @infer.call_scope(active) is Some(call_scope) &&
      @host.client_infer_call_scope_unit_id(call_scope) is Some(unit_id) else {
      return Err(ForeignOriginal)
    }
    self.prepared = Some(prepared)
    let task = @environment.model_execution_task(
      @host.client_infer_plan_graph_execution_contract(self.graph),
    )
    let connection = @environment.model_task_connector(task)
    let resource = @environment.model_task_identity(task).2
    let outcome = @authorization.evaluate_account(account, {
      principal: self.principal,
      connection,
      resource,
      operation: "infer",
    })
    let predecessor = self.resumption.bind(resumed => {
      resumed.settled_predecessor()
    })
    let initial = self.resumption is Some({ owner: SettledOwner(_), .. })
    let task_index = @host.client_infer_occurrence_coordinates(
      self.graph.occurrence,
    ).0.to_int64()
    let empty_successor = outcome is @authorization.Allow(_) &&
      self.resumption
      is Some({ owner: CheckpointOwner(claim), mode: WaitingSuccessor, .. }) &&
      claim.permits_entry &&
      @host.prepared_client_has_checked_sources(self.compiled.owner) &&
      native_model_empty_successor(
        @publication.model_invocation_scope_boundary(claim.original.input.scope).task_index,
        task_index,
        @model.prepared_model_call_count(prepared),
      )
    let entry = match (predecessor, outcome) {
      (Some(saved), _) => {
        match saved.check_predecessor(account, at) {
          Err(AuthorizationDenied) => return Err(Account(outcome))
          Err(issue) => return Err(Original(Journal(issue)))
          Ok(_) => ()
        }
        match outcome {
          @authorization.Allow(entry) => entry
          @authorization.Delegate(original) => original.entry_id
          _ => return Err(Account(outcome))
        }
      }
      (None, @authorization.Allow(entry)) if self.resumption is None ||
        initial ||
        empty_successor => entry
      (None, @authorization.Delegate(original)) if !initial &&
        (self.model_waiting_enabled || self.resumption is Some(_)) =>
        original.entry_id
      _ => return Err(Account(outcome))
    }
    let provider = match self.provider_role {
      Mock(_) => mock_model_require(self.mock_provider_binding())
      PortableHttp(work) => work.installation.binding
    }
    guard @publication.model_provider_binding_configuration_cids(provider)
      is Some((revision_cid, contract_cid, configuration_cid)) else {
      return Err(ForeignOriginal)
    }
    let boundary : @publication.ModelInvocationBoundary = {
      unit_id,
      task_index,
      strategy_revision: 0L,
      inference_barrier_cid: @host.client_infer_plan_graph_barrier_cid(
        self.graph,
      ),
      account_id: account.account_id(),
      configuration_cid: account.configuration_cid(),
      entry_id: entry,
      principal: self.principal,
      connection,
      resource,
      context_cid: @publication.run_publication_execution_context(
        self.compiled.admission,
      ),
      installation_revision_cid: revision_cid,
      configuration_contract_cid: contract_cid,
      provider_configuration_cid: configuration_cid,
    }
    let scope = mock_model_require(
      native_model_invocation_scope(
        self.definition,
        prepared,
        provider,
        boundary,
      ),
    )
    let bound = mock_model_require(
      @infer.bind_model_scope(active, prepared, scope, provider, boundary).map_err(issue => {
          NativeClientMockModelIssue::Binding(issue)
        },
      ),
    )
    mock_model_require(
      self.bind_model_output_dependency_scope(call_scope, bound),
    )
    if self.resumption.bind(resumed => resumed.input()) is Some(input) &&
      @publication.model_invocation_scope_cid(bound) !=
      @publication.model_invocation_scope_cid(input.scope) {
      return Err(ForeignOriginal)
    }
    self.scope = Some(bound)
    // The empty successor can retain its own input, but has no Entry to admit.
    if empty_successor {
      return Ok(())
    }
    // An initial Delegate can only retain the wait. A resumed Delegate with
    // expired send authority may still restore a recorded response.
    if (self.resumption is Some(resumed) && resumed.completion_only()) ||
      (
        outcome is @authorization.Delegate(_) &&
        self.resume_authorization is None
      ) {
      return Ok(())
    }
    self.bind_prepared_dispatch(
      active,
      prepared,
      bound,
      account,
      at,
      self.resume_authorization,
    )
  } catch {
    NativeMockModelStop(issue) => Err(issue)
  }
}

///|
fn NativeClientMockModelWork::bind_prepared_dispatch(
  self : Self,
  active : @infer.Execution,
  prepared : @model.ModelPreparedCallSet,
  bound : @publication.BoundModelInvocationScope,
  account : @authorization.AdmittedAccountConfiguration,
  at : String,
  delegated : @authorization.RuntimeAction?,
) -> Result[Unit, NativeClientMockModelIssue] {
  try {
    let admission = mock_model_require(
      @host.issue_client_infer_dispatch_admission(
        self.compiled,
        self.definition,
        account,
        self.principal,
        at,
        model_scope=Some(bound),
        delegated_action=delegated,
        observe_clock=self.current_time,
        observe_current=() => {
          // Entered Raw custody keeps its own current observation after a
          // successful task retires the staged input. Only dispatch needs
          // the still-installed Reader.
          if (
              self.resumption is Some({ owner: CheckpointOwner(_), .. }) &&
              self.resume_authorization is None
            ) ||
            !self.model_output_dependency_scope_current() {
            return Err(@host.ForeignRun)
          }
          self
          .current_step()
          .bind(pair => {
            let (account, at) = pair
            if self.model_output_dependency_issuers_current(account, at) {
              Ok(pair)
            } else {
              Err(@host.ForeignRun)
            }
          })
        },
      ).map_err(issue => NativeClientMockModelIssue::Dispatch(issue)),
    )
    self.admission = Some(admission)
    mock_model_require(
      @infer.bind_model_entry_persistence(active, prepared, admission, entry => {
        if self.entry is Some(previous) {
          if physical_equal(previous, entry) {
            return @model.model_call_entry_persistence(entry, prepared, () => {
              self.entry_observation(entry, prepared)
            })
          }
          if !self.entry_recorded ||
            @model.model_call_entry_persistence_originals(
              previous, prepared, admission,
            )
            is Some(_) {
            return None
          }
        }
        self.entry = Some(entry)
        self.entry_recording = false
        self.entry_recorded = false
        self.entry_attempt = None
        self.entry_refusal = None
        self.entry_issue = None
        @model.model_call_entry_persistence(entry, prepared, () => {
          self.entry_observation(entry, prepared)
        })
      }).map_err(issue => NativeClientMockModelIssue::Binding(issue)),
    )
    let acceptance = native_acceptance_enabled()
    let observer = self.capture.installed_run_observation()
    if acceptance || observer is Some(_) {
      let key : @sqlite.NativeJournalObservationKey = {
        namespace_id: self.namespace_id,
        authority_scope_cid: @host.client_request_authority_scope_cid(
          self.request,
        ),
        definition_cid: @publication.publication_contract_identity(
          self.definition,
        ),
      }
      let bound = @infer.bind_model_observation(active, prepared, observed => {
        let (slot, attempt, event, _) = @model.model_physical_observation_facts(
          observed,
        )
        if observer is Some(observer) && event == "started" {
          (observer.emit)(key, ObservedModelAttemptStarted(attempt))
        }
        if acceptance {
          let tag = match event {
            "before_invoke" => 0
            "started" => 1
            "returned" => 2
            "failed" => 3
            "cancelled" => 4
            _ => -1
          }
          native_acceptance_identity(tag, slot, attempt)
        }
      })
      if !bound && acceptance {
        native_acceptance_incomplete()
      }
    }
    Ok(())
  } catch {
    NativeMockModelStop(issue) => Err(issue)
  }
}

///|
fn NativeClientMockModelWork::entry_observation(
  self : Self,
  entry : @model.ModelCallEntry,
  prepared : @model.ModelPreparedCallSet,
) -> @model.ModelEntryPersistenceObservation {
  guard self.entry is Some(original) && physical_equal(original, entry) else {
    return @model.Unknown
  }
  if self.entry_recorded {
    match @model.acknowledge_saved_model_call_entry(entry, prepared) {
      Some(acknowledgement) => @model.Saved(acknowledgement)
      None => @model.Unknown
    }
  } else if self.entry_refusal is Some(_) {
    @model.NotRecorded
  } else if self.entry_issue is Some(_) {
    @model.Unknown
  } else {
    @model.Pending
  }
}

///|
/// No Model frame is entered here. The caller enters the SAME captured Read
/// only after advance returned; no SQLite callback can suspend a Core stack.
/// Mark the original attempt before I/O and the known COMMIT before scope
/// return. A failed/ambiguous save cannot be attempted a second time.
fn NativeClientMockModelWork::persist_entry_in_original_read(
  self : Self,
) -> Result[Unit, NativeClientMockModelIssue] {
  guard !self.closing &&
    !self.closed &&
    !self.advancing &&
    self.entry is Some(entry) &&
    self.prepared is Some(prepared) &&
    self.admission is Some(admission) &&
    !self.entry_recording &&
    !self.entry_recorded &&
    self.entry_issue is None else {
    return Err(ForeignOriginal)
  }
  self.account = None
  self.observation_time = None
  self.entry_recording = true
  if self.provider_role is PortableHttp(work) {
    if self.prepare_http_entry_in_original_read(
        work, entry, prepared, admission,
      )
      is Err(issue) {
      // No persistence call has run. Keep the transport cleanup with its
      // original Runtime and make the same Entry's refusal observable.
      // Borrow the attempt identity while the entering slot is still live.
      // Cleanup retires this view, and cannot manufacture a persistence ACK.
      self.entry_refusal = if issue
        is Transport(RawPolicy(Authorization(@authorization.Denied))) &&
        work.raw_registration_unentered() &&
        self.raw_denial_scope() is Some(_) &&
        @model.model_call_entry_persistence_originals(
          entry, prepared, admission,
        )
        is Some((_, 0, _, attempt, _, _)) {
        Some(RawDenied(@publication.run_evidence_value_identity(attempt)))
      } else {
        Some(NotPersisted)
      }
      return Err(issue)
    }
  }
  match self.persist_model_entry_original(prepared, admission, entry) {
    Ok(attempt) => {
      // This is a Run publication witness even when only a predecessor
      // was selected for evaluation. Restored Entries never set it.
      self.has_new_model_entry = true
      self.entry_recorded = true
      self.entry_attempt = Some(attempt)
      Ok(())
    }
    Err(issue) => {
      self.entry_issue = Some(issue)
      Err(Original(issue))
    }
  }
}

///|
// Entry persistence precedes the physical send gate. An entered transaction
// without acknowledgement is not evidence that no Entry exists.
fn NativeClientMockModelWork::has_no_new_dispatch(self : Self) -> Bool {
  !self.has_new_model_entry && !self.entry_recording && self.entry_issue is None
}

///|
pub fn NativeClientMockModelWork::needs_entry_persistence(self : Self) -> Bool {
  !self.closing &&
  !self.closed &&
  !self.advancing &&
  self.entry is Some(_) &&
  !self.entry_recording &&
  !self.entry_recorded &&
  self.entry_issue is None
}

///|
/// Borrow only this already opened component for its SAME configured Local
/// family. This neither opens a read nor reissues a Model execution/permission.
pub fn NativeClientMockModelWork::borrow_opened_original_model(
  self : Self,
) -> Result[@infer.Execution, NativeClientMockModelIssue] {
  guard !self.closing &&
    !self.closed &&
    self.open_attempted &&
    self.active is Some(active) else {
    return Err(NotOpened)
  }
  Ok(active)
}

///|
// Core advances and outer physical steps borrow the same bounded observation.
// Neither can use it after the step returns, even when the step failed.
fn[T] NativeClientMockModelWork::with_observed_step(
  self : Self,
  step : (@infer.Execution) -> Result[T, NativeClientMockModelIssue],
) -> Result[T, NativeClientMockModelIssue] {
  guard !self.closing &&
    !self.closed &&
    !self.advancing &&
    self.observation_time is Some(_) &&
    self.settlement is None &&
    self.active is Some(active) else {
    return Err(NotOpened)
  }
  self.advancing = true
  defer self.release_observed_step()
  step(active)
}

///|
fn NativeClientMockModelWork::release_observed_step(self : Self) -> Unit {
  self.advancing = false
  self.account = None
  self.resume_authorization = None
  self.observation_time = None
}

///|
/// One bounded Core work batch. Actual Entry persistence and acknowledgement
/// remain on opposite sides of this original Model step.
pub fn NativeClientMockModelWork::advance(
  self : Self,
) -> Result[@infer.Poll, NativeClientMockModelIssue] {
  guard self.active is Some(active) else { return Err(NotOpened) }
  self
  .enter_managed_model_step(active)
  .bind(_ => {
    let progress = @infer.advance(active, NATIVE_MODEL_TURN_STEPS)
    self
    .leave_managed_model_step(active, progress is Ok(_))
    .bind(_ => progress.map_err(issue => Model(issue)))
  })
}

///|
// The Local driver owns Core's advance. These two ports borrow the same
// Work's Account snapshot only for that one original, synchronous step.
pub fn NativeClientMockModelWork::enter_managed_model_step(
  self : Self,
  active : @infer.Execution,
) -> Result[Unit, NativeClientMockModelIssue] {
  guard !self.closing &&
    !self.closed &&
    !self.advancing &&
    self.observation_time is Some(_) &&
    self.active is Some(original) &&
    physical_equal(original, active) else {
    return Err(ForeignOriginal)
  }
  // This phase is assigned only to the retained original strict settlement
  // after Store/Journal confirmation and Core ACK. Core still owns its
  // terminal call retirement in FailAfterSettlement.
  if self.settlement is Some(saved) &&
    !(self.provider_role is PortableHttp(_) &&
    saved.store_phase == ModelStoreAcknowledged &&
    saved.store_complete &&
    saved.journal_recorded &&
    saved.exporter is None &&
    !@infer.execution_stopped(active)) {
    return Err(ForeignOriginal)
  }
  self.advancing = true
  Ok(())
}

///|
pub fn NativeClientMockModelWork::leave_managed_model_step(
  self : Self,
  active : @infer.Execution,
  advanced : Bool,
) -> Result[Unit, NativeClientMockModelIssue] {
  guard self.advancing &&
    self.active is Some(original) &&
    physical_equal(original, active) else {
    return Err(ForeignOriginal)
  }
  defer self.release_observed_step()
  if advanced {
    self.bind_observed_call_set(active)
  } else {
    Ok(())
  }
}

///|
fn NativeClientMockModelWork::bind_observed_call_set(
  self : Self,
  active : @infer.Execution,
) -> Result[Unit, NativeClientMockModelIssue] {
  if self.prepared is None && @infer.prepared_call_set(active) is Some(prepared) {
    self.bind_prepared(active, prepared)
  } else {
    Ok(())
  }
}

///|
fn[T] NativeClientMockModelWork::with_observed_http_step(
  self : Self,
  call : NativeClientModelHttpCall,
  step : () -> Result[T, NativeClientModelHttpIssue],
) -> Result[T, NativeClientMockModelIssue] {
  self
  .observe_model_step_in_original_read(physical=true)
  .bind(_ => {
    self.with_observed_step(_ => {
      guard physical_equal(call.capture, self.capture) &&
        self.entry_recorded &&
        self.entry is Some(entry) &&
        call.original is Some(original) &&
        original.entry is Some(entered) &&
        physical_equal(entered, entry) &&
        self.prepared is Some(prepared) &&
        @model.prepared_model_request(prepared, call.request.slot)
        is Some(request) &&
        physical_equal(request, call.request) else {
        return Err(ForeignOriginal)
      }
      step().map_err(issue => Transport(issue))
    })
  })
}

///|
/// Preserve other Model waits. A portable response wait must find the
/// retained transport for this exact consumed Entry before advancing again.
pub fn NativeClientMockModelWork::entered_model_http_call(
  self : Self,
  runtime : NativeLocalPackagedRuntime?,
) -> Result[NativeClientModelHttpCall?, NativeClientMockModelIssue] {
  guard self.prepared is Some(prepared) &&
    @model.prepared_model_awaits_portable_http(prepared) else {
    return Ok(None)
  }
  self.original_model_http_call(runtime).map(call => Some(call))
}

///|
// Cancellation revokes permission to drive HTTP. The retained capture and
// recorded Entry still identify the transport for terminal evidence.
fn NativeClientMockModelWork::original_model_http_call(
  self : Self,
  runtime : NativeLocalPackagedRuntime?,
) -> Result[NativeClientModelHttpCall, NativeClientMockModelIssue] {
  guard !self.closing &&
    !self.closed &&
    self.entry_recorded &&
    self.entry is Some(entry) &&
    runtime is Some(runtime) &&
    runtime.model_http_load is Some(Ok(loaded)) &&
    !loaded.stopping else {
    return Err(ForeignOriginal)
  }
  let mut pending = loaded.calls
  while pending is Some(call) {
    if physical_equal(call.capture, self.capture) &&
      call.original is Some(original) &&
      original.entry is Some(entered) &&
      physical_equal(entry, entered) {
      return Ok(call)
    }
    pending = call.next_in_runtime
  }
  Err(ForeignOriginal)
}

///|
/// One bounded readiness step on the exact consumed Entry, after its durable
/// acknowledgement. True means that this Call has a complete HTTP response
/// and its Client has returned. Store confirmation is a separate step.
pub fn NativeClientMockModelWork::drive_http_in_original_read(
  self : Self,
  call : NativeClientModelHttpCall,
) -> Result[Bool, NativeClientMockModelIssue] {
  self.with_observed_http_step(call, () => {
    call
    .drive_in_original_read()
    .map(_ => call.response is Some(_) && call.client is None)
  })
}

///|
/// Retain the returned child on the original command before saving it. The
/// response facts and durable Run identity both come from this exact Work.
pub fn NativeClientMockModelWork::prepare_http_raw_in_original_read(
  self : Self,
  call : NativeClientModelHttpCall,
  store : @publication_store.Store,
) -> Result[NativeClientModelRawCapture, NativeClientMockModelIssue] {
  guard self.provider_role is PortableHttp(configured) &&
    physical_equal(configured.store, store) else {
    return Err(ForeignOriginal)
  }
  self.with_observed_http_step(call, () => {
    guard self.observation_time is Some(at) else {
      return Err(NativeClientModelHttpIssue::ForeignOriginal)
    }
    call.prepare_raw_save_in_original_read(
      self.request,
      self.compiled,
      self.definition,
      self.namespace_id,
      store,
      at,
    )
  })
}

///|
/// Confirm the already retained Store child and decode its original response
/// under the same fresh observation. A refusal leaves the child with the caller.
pub fn NativeClientMockModelWork::save_http_raw_in_original_read(
  self : Self,
  call : NativeClientModelHttpCall,
  raw : NativeClientModelRawCapture,
) -> Result[Unit, NativeClientMockModelIssue] {
  self.with_observed_http_step(call, () => {
    guard !call.cancelled &&
      call.raw is Some(original) &&
      call.raw_store is Some(child) &&
      physical_equal(raw, child) &&
      physical_equal(raw.capture, self.capture) &&
      physical_equal(raw.view, original) else {
      return Err(NativeClientModelHttpIssue::ForeignOriginal)
    }
    raw
    .persist_in_original_read()
    .map_err(issue => NativeClientModelHttpIssue::RawStore(issue))
    .bind(_ => call.adopt_saved_chat(raw))
    .map(_ => call.raw_store = None)
  })
}

///|
fn NativeClientMockModelWork::retire_output_dependencies(self : Self) -> Unit {
  if self.output_dependencies is Some(staged) {
    // Both the admission callback and the retained entered-call handle can
    // lead back to the original Work. Its durable locator is already owned
    // by the Journal when the original Model acknowledges close.
    staged.entered = None
    staged.egress = None
  }
  self.output_dependencies = None
  self.mock_output_policy = None
  self.retained_mock_binding = None
}

///|
/// Stop and retire only the original Model children. The caller separately
/// retires its Scope, Native frame, captured Read and SQLite/Store resources.
/// A Core cleanup ACK is not any of those physical acknowledgements.
pub fn NativeClientMockModelWork::close(
  self : Self,
) -> Result[Bool, NativeClientMockModelIssue] {
  try {
    if self.advancing {
      return Err(ForeignOriginal)
    }
    if self.file_stop_notice is Some(notice) {
      notice.operation.defer_unknown_http_stop(
        self,
        FirstValuesStart(notice.start),
        notice.publisher,
        notice.reference,
      )
      |> ignore
      self.file_stop_notice = None
    }
    self.closing = true
    self.host_decision_current = None
    self.evidence_slots = None
    self.acknowledged_http_call = None
    self.settlement_raw_funding = None
    self.account = None
    self.resume_authorization = None
    self.observation_time = None
    match self.close_effect_review() {
      Err(issue) => return Err(issue)
      Ok(false) => return Ok(false)
      Ok(true) => ()
    }
    if self.lookup_entries is Some(entries) {
      for entry in entries {
        if (entry.attempted && entry.activation is Retaining(_)) ||
          (entry.page_attempted && !entry.page_recorded) {
          // The original Journal owns this unresolved write/return. A Model
          // close cannot turn ambiguous activation/adoption into no send.
          return Err(CleanupPending)
        }
      }
    }
    match self.active {
      None => {
        guard self.managed_task_output is None else {
          return Err(ForeignOriginal)
        }
        self.retire_output_dependencies()
        self.lookup_entries = None
        self.first_start = None
        self.resumption = None
        self.restored_model_entries = 0
        self.closed = true
        Ok(true)
      }
      Some(active) => {
        if self.settlement is Some(saved) &&
          saved.store_complete &&
          saved.journal_recorded &&
          saved.store_phase != ModelStoreAcknowledged {
          // Actual Store confirmations and the known Journal COMMIT precede
          // this late custody observation. Finish that SAME settlement even
          // when a later Read return/stop sent the caller directly to cleanup.
          // This grants no dispatch, write or physical retirement; refusal
          // keeps the original settlement and its remaining cleanup duties.
          mock_model_require(self.acknowledge_saved_settlement())
        }
        // An exporter retains the original Model output use. Cancel and retire
        // that SAME child before attempting the Model's existing cleanup.
        if self.settlement is Some(saved) && saved.exporter is Some(exporter) {
          @model.cancel_model_capture_export(exporter) |> ignore
          let retired = mock_model_require(
            @model.cleanup_model_capture_export(exporter).map_err(issue => {
              NativeClientMockModelIssue::Capture(issue)
            }),
          )
          if !retired {
            return Ok(false)
          }
          saved.exporter = None
        }
        let refused = self.settlement is Some({ refusal: Some(_), .. })
        if self.settlement is Some({ refusal: Some((reason, _)), .. } as saved) {
          guard !saved.journal_recorded else { return Err(CleanupPending) }
          let retired = match reason {
            RefusedOverrun =>
              saved.store_complete &&
              @model.retire_refused_model_overrun(saved.original)
            EvidenceCapacity | InputCapacity | SettlementIndexCapacity => {
              @infer.cancel(active) |> ignore
              @model.retire_refused_model_evidence_settlement(saved.original)
            }
          }
          guard retired else { return Err(CleanupPending) }
          self.settlement = None
        }
        if self.settlement is Some(saved) &&
          (
            (saved.store_phase == ModelStoreEntered && !saved.store_complete) ||
            (saved.journal_attempted && !saved.journal_recorded)
          ) {
          // The same failed Store/Journal child owns unresolved persistence.
          // Model cancellation cannot acknowledge or discard either duty.
          return Err(CleanupPending)
        }
        if !self.return_refused_model_raw(active) {
          return Err(CleanupPending)
        }
        if !mock_model_require(self.close_observation()) {
          return Ok(false)
        }
        @infer.cancel(active) |> ignore
        if !@infer.execution_stopped(active) {
          match @infer.advance_cancelled(active, NATIVE_MODEL_TURN_STEPS) {
            Ok(@infer.Failed(@infer.Model(@model.Ledger(TokenLimit)), ..)) if refused &&
              @infer.execution_stopped(active) => ()
            Ok(@infer.Failed(@infer.Model(@model.UnknownCalls), ..)) if self.provider_role
              is PortableHttp(_) &&
              @infer.execution_stopped(active) =>
              // Preserve the entered Call's Unknown outcome and continue to
              // the original cleanup, which still requires physical ACKs.
              ()
            Err(issue) | Ok(@infer.Failed(issue, ..)) =>
              return Err(Model(issue))
            Ok(_) => ()
          }
        }
        if self.managed_task_output is Some(held) {
          // The Review, Raw, observation and stop duties have returned. Keep
          // this loan while a separate output borrower still owns its use.
          if !@infer.release_final_managed_task_output(active, held) {
            return Ok(false)
          }
          self.managed_task_output = None
        }
        while true {
          let before = @infer.model_cleanup_progress(active)
          let closed = mock_model_require(
            @infer.cleanup(active).map_err(issue => {
              NativeClientMockModelIssue::Model(issue)
            }),
          )
          if closed {
            break
          }
          // Core retires one preflight cursor per bounded cleanup step.
          // Keep the same Work pending when its physical cursor cannot advance.
          if @infer.model_cleanup_progress(active) <= before {
            return Ok(false)
          }
        }
        if self.provider_role is PortableHttp(work) {
          // Its Raw/current callbacks retain this Work. Cut the Work's
          // own edge only after the Model confirms retirement. Any pending
          // Store child still owns its exact registration and cleanup.
          work.retire_settled_cooperative_scratch()
          work.registration = None
        }
        self.retire_output_dependencies()
        self.lookup_entries = None
        self.active = None
        self.prepared = None
        self.captured_input = None
        self.admission = None
        self.scope = None
        self.entry = None
        self.entry_attempt = None
        self.settlement = None
        self.first_start = None
        self.resumption = None
        self.restored_model_entries = 0
        self.closed = true
        Ok(true)
      }
    }
  } catch {
    NativeMockModelStop(issue) => Err(issue)
  }
}

///|
priv suberror NativeMockModelStop {
  NativeMockModelStop(NativeClientMockModelIssue)
}

///|
fn[T] mock_model_require(
  value : Result[T, NativeClientMockModelIssue],
) -> T raise NativeMockModelStop {
  match value {
    Ok(value) => value
    Err(issue) => raise NativeMockModelStop(issue)
  }
}

///|
/// Fixed caller record and its returned Result only. Provider, Graph, profile
/// and numeric Limits are retained references, never copies or grants. Admit
/// this through the SAME Request before preparing this existing Native Work.
pub fn native_client_mock_model_work_construction() -> @execution.PreparationRepresentationUnits {
  {
    // Include the provider arm, pre-entry refusal, physical wait state and
    // the bound source-free cancellation stage.
    record_headers: 16L,
    reference_slots: 73L,
    scalar_words: 23L,
    owned_utf16_units: 0L,
    owned_wire_bytes: 0L,
  }
}
