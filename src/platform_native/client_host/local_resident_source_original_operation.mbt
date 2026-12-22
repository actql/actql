///|
/// The checked input and enrolled Store operation from the admitted Run Read.
/// The capture owner remains inactive until the original Business transition.
struct NativeLocalResidentSourceEntry {
  original : NativeLocalValuesOriginalAccess
  managed : @local.ClientInstalledManagedRun
  sources : Array[String]
  prepared : @host.PreparedClientProgram
  normalization : @host.ClientLocalNormalization
  compiled : @host.ClientCompiledRun
  definition : @publication.PublicationContract
  configuration : @resident.ResidentSourceComputeConfiguration
  inputs : @resident.ResidentPreparedSourceInputs
}

///|
/// One installed Source original and the physical binding made from it. SDK
/// adoption uses the original; Work selection uses the same installed pair.
struct NativeLocalCooperativeResidentSourceInstallation {
  original : NativeLocalRuntimeSourceOriginal
  source : @resident.ResidentSourceConfiguration
  planning : @local.InstalledDuckDBPlanning?
}

///|
pub fn bind_cooperative_resident_source_installation(
  original : NativeLocalRuntimeSourceOriginal,
  source : @resident.ResidentSourceConfiguration,
  planning? : @local.InstalledDuckDBPlanning,
) -> Result[
  NativeLocalCooperativeResidentSourceInstallation,
  NativeClientSourceWorkIssue,
] {
  guard source.physical is @resident.Cooperative(_) &&
    original.source_ref == source.source_ref &&
    original.source_contract_cid == source.source_contract_cid else {
    return Err(Configuration)
  }
  Ok({ original, source, planning, })
}

///|
pub fn NativeLocalCooperativeResidentSourceInstallation::original(
  self : NativeLocalCooperativeResidentSourceInstallation,
) -> NativeLocalRuntimeSourceOriginal {
  self.original
}

///|
pub fn NativeLocalHostConnection::prepare_original_cooperative_resident_source_work(
  self : NativeLocalHostConnection,
  operation : NativeLocalStoreOperation,
  principal : String,
  connection : String,
  request : @host.ClientRequestIdentity,
  prepared : @host.PreparedClientProgram,
  compiled : @host.ClientCompiledRun,
  definition : @publication.PublicationContract,
  managed : @local.ClientInstalledManagedRun,
  configuration : @resident.ResidentSourceComputeConfiguration,
  installations : Array[NativeLocalCooperativeResidentSourceInstallation],
  https_write~ : NativeLocalConfiguredHttpsWrite? = None,
  source_delegation~ : @host.ClientSourceDelegationOriginal? = None,
) -> Result[NativeLocalResidentSourceEntry, NativeClientSourceWorkIssue] {
  if source_delegation is Some(original) &&
    !resident_source_delegation_matches_work(
      original, request, definition, prepared, managed, installations, principal,
      connection,
    ) {
    return Err(OriginalRunNotCurrent)
  }
  self.prepare_original_resident_source_work(
    operation,
    principal,
    connection,
    request,
    prepared,
    compiled,
    definition,
    managed,
    () => {
      Ok(
        (configuration, installations.map(installation => installation.source)),
      )
    },
    issue => issue,
    https_write~,
    source_delegation~,
  )
}

///|
/// Retain the same checked acquisitions while the existing Local Run Read is
/// current. This selection does not reserve a dispatch or open the Source.
/// Authorize the checked Source references before resolving the physical
/// bindings. The caller preserves its own assembly diagnostics.
pub fn[E] NativeLocalHostConnection::prepare_original_resident_source_work(
  self : NativeLocalHostConnection,
  operation : NativeLocalStoreOperation,
  principal : String,
  connection : String,
  request : @host.ClientRequestIdentity,
  prepared : @host.PreparedClientProgram,
  compiled : @host.ClientCompiledRun,
  definition : @publication.PublicationContract,
  managed : @local.ClientInstalledManagedRun,
  configure : () -> Result[
    (
      @resident.ResidentSourceComputeConfiguration,
      Array[@resident.ResidentSourceConfiguration],
    ),
    E,
  ],
  refuse : (NativeClientSourceWorkIssue) -> E,
  https_write~ : NativeLocalConfiguredHttpsWrite? = None,
  source_delegation~ : @host.ClientSourceDelegationOriginal? = None,
) -> Result[NativeLocalResidentSourceEntry, E] {
  guard self.source_work_original_read_matches(
    operation, request, prepared, compiled, definition,
  ) else {
    return Err(refuse(OriginalRunNotCurrent))
  }
  guard @host.prepared_client_local_normalization_original(prepared)
    is Some(normalization) else {
    return Err(refuse(Configuration))
  }
  let captured = operation.receiver.capture
  let configured_https = match https_write {
    None => None
    Some(write) => {
      guard write.matches_original_read(
        captured,
        principal,
        connection,
        @host.client_request_authority_scope_cid(request),
      ) else {
        return Err(refuse(OriginalOperation(AuthorizationDenied)))
      }
      Some(write.authority)
    }
  }
  let original : NativeLocalValuesOriginalAccess = {
    operation,
    host: self,
    principal,
    connection,
    request,
    configured_https,
    source_delegation,
    primary: None,
  }
  guard @local.installed_managed_capture_duckdb_plan_original(
      managed, prepared, request,
    )
    is Some(plan) else {
    return Err(refuse(OriginalRunNotCurrent))
  }
  let selected_sources : Array[String] = []
  let selected_refs : Set[String] = Set([])
  for requirement in @local.prepared_installed_capture_query_requirements(plan) {
    let (source, _) = @planning.query_requirement_source(requirement)
    if !selected_refs.contains(source) {
      selected_refs.insert(source)
      selected_sources.push(source)
    }
  }
  let selected = captured.with_current_adoption_material_in_original_read((
    host,
    material,
    _,
  ) => {
    guard physical_equal(host, self) &&
      original.work_allowed_in_original_read(
        ResidentSourceRefs(selected_sources),
        captured,
        host,
        material,
        require_local_submit=false,
      ) else {
      return Err(CustodyLost)
    }
    Ok(())
  })
  if selected is Err(issue) {
    return Err(
      refuse(
        OriginalOperation(OriginalOperation(None, StoreOperationCapture(issue))),
      ),
    )
  }
  let (configuration, sources) = match configure() {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let inputs = match
    @resident.prepare_resident_source_inputs(
      prepared,
      configuration,
      sources,
      plan~,
    ) {
    Ok(value) => value
    Err(issue) => return Err(refuse(Work(issue)))
  }
  let inputs = match inputs.bind_original_run(managed, request) {
    Ok(value) => value
    Err(issue) => return Err(refuse(InstalledRun(issue)))
  }
  Ok({
    original,
    managed,
    sources: selected_sources,
    prepared,
    normalization,
    compiled,
    definition,
    configuration,
    inputs,
  })
}

///|
priv struct NativeLocalClaimedResidentSource {
  entry : NativeLocalResidentSourceEntry
  start : NativeClientWorkFirstStart
  captured_at : String
}

///|
fn NativeLocalResidentSourceEntry::preparation_current(
  self : NativeLocalResidentSourceEntry,
) -> Bool {
  @local.installed_managed_preparation_admission_original(
    self.managed,
    self.prepared,
    self.original.request,
  )
  is Some(_)
}

///|
/// Leave the claim's Store scope before any provider operation can start.
fn NativeLocalResidentSourceEntry::claim(
  self : NativeLocalResidentSourceEntry,
  now : () -> String,
) -> Result[NativeLocalClaimedResidentSource, NativeClientSourceWorkIssue] {
  match self.original.require_execution_scope() {
    Err(issue) => return Err(OriginalOperation(issue))
    Ok(_) => ()
  }
  let captured_at = now()
  let journal = self.original.host.journal
  let request = self.original.request
  let all_sources = ResidentSourceRefs(self.sources)
  let start = match
    self.original.in_original_read(
      (operations, current) => {
        claim_native_client_retained_work_first_start_with_operations(
          journal,
          request,
          () => current() && self.preparation_current(),
          operations~,
        ).map_err(issue => Start(issue))
      },
      source=all_sources,
    ) {
    Ok(value) => value
    Err(issue) => return Err(OriginalOperation(issue))
  }
  start.observe_managed_work_cleanup(self.managed, self.definition)
  Ok({ entry: self, start, captured_at, })
}

///|
fn NativeLocalClaimedResidentSource::require_current(
  self : NativeLocalClaimedResidentSource,
  source : NativeLocalWorkSourceOriginal,
) -> Result[Unit, NativeClientSourceWorkIssue] {
  let original = self.entry.original
  original
  .in_original_read(
    (operations, current) => {
      self.start
      .require_current(
        original.host.journal,
        original.request,
        () => current() && self.entry.preparation_current(),
        reads=Some(operations.reads),
      )
      .map_err(issue => Start(issue))
    },
    source~,
  )
  .map_err(issue => OriginalOperation(issue))
}

///|
/// Start once through the original Store Read, then open the checked Work
/// with its acquisition slots pending. No Source is opened by preparation.
pub fn NativeLocalResidentSourceEntry::open(
  self : NativeLocalResidentSourceEntry,
  occurrence : String,
  now : () -> String,
  decision_store : @publication_store.Store,
) -> Result[NativeClientSourceWork, NativeClientSourceWorkIssue] {
  let claimed = match self.claim(now) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let capture_completed_at = Ref(None)
  let observe = event => {
    if !claimed.observe(event) {
      return false
    }
    if event is @resident.ProducerCaptured && capture_completed_at.val is None {
      capture_completed_at.val = Some(now())
    }
    true
  }
  let owner = match
    @resident.open_resident_source_compute(
      self.prepared,
      self.configuration,
      occurrence,
      observe~,
      inputs=self.inputs,
      authorize_source=reference => claimed.authorize_source(reference),
      pending_acquisitions=true,
      local_compute=Managed,
    ) {
    Ok(value) => value
    Err((issue, cleanup)) => return Err(Open(issue, cleanup))
  }
  let work = new_native_client_source_work(
    owner,
    self.original.host.journal,
    self.original.request,
    self.compiled,
    self.definition,
    claimed.captured_at,
    capture_completed_at,
    () => claimed.current() is Ok(_),
    Some(() => claimed.current()),
  )
  self.attach_source_work(
    { ..work, original_start: Some(claimed.start), },
    decision_store,
  )
}

///|
fn NativeLocalClaimedResidentSource::current(
  self : NativeLocalClaimedResidentSource,
) -> Result[Unit, NativeClientSourceWorkIssue] {
  self.require_current(ResidentSourceRefs(self.entry.sources))
}

///|
fn NativeLocalClaimedResidentSource::authorize_source(
  self : NativeLocalClaimedResidentSource,
  reference : String,
) -> Bool {
  self.entry.sources.contains(reference) &&
  self.require_current(ResidentSourceRefs([reference])) is Ok(_)
}

///|
fn NativeLocalClaimedResidentSource::observe(
  self : NativeLocalClaimedResidentSource,
  event : @resident.ResidentSourceComputeEvent,
) -> Bool {
  match event {
    @resident.AcquisitionEntered
    | @resident.CleanupPending
    | @resident.CleanupCompleted => true
    _ => self.current() is Ok(_)
  }
}

///|
fn NativeLocalResidentSourceEntry::attach_source_work(
  self : NativeLocalResidentSourceEntry,
  work : NativeClientSourceWork,
  decision_store : @publication_store.Store,
) -> Result[NativeClientSourceWork, NativeClientSourceWorkIssue] {
  let all_sources = ResidentSourceRefs(self.sources)
  let installed = work.owner.install_execution_recorder(run => {
    self.original.install_execution_decision_recorder(
      run,
      self.definition,
      decision_store,
      source=all_sources,
    )
  })
  if !installed {
    return Err(
      Open(
        @resident.Unavailable,
        @remote_output.prepare_native_remote_standard_input_failure(
          "source-compute-preparation",
          () => work.close(),
        ).unwrap(),
      ),
    )
  }
  Ok({
    ..work,
    original_entry: Some(self),
    decision_store: Some(decision_store),
    local_normalization: Some((self.prepared, self.normalization)),
  })
}

///|
/// Source declaration data available during preparation, before access to a
/// physical database or transport is authorized.
pub(all) struct NativeLocalResidentSourceDeclaration {
  source_ref : String
  source_contract_cid : String
  database_schema : String
  table : String
  memory_bytes : Int64
  ledger : @resources.LedgerLimits
  installed_duckdb_planning : (String, @local.InstalledDuckDBPlanning)?
}

///|
pub(all) enum NativeLocalResidentCaptureSelectionIssue {
  Installation
  Requirement
  Contracts
  Acquisition
  AcquisitionDeferred
  AcquisitionUnsupported
  Capacity
  InstallationCapacity(@resources.LedgerIssue)
}

///|
/// A checked installation ceiling can refuse this original preparation without
/// claiming a Run. Invalid or unconfirmed inputs are not durable refusals.
fn native_local_source_installation_problem(
  issue : @resources.LedgerIssue,
) -> (String, String)? {
  match issue {
    AttemptLimit | HoldingLimit | RetentionLimit | ExecutionLimit =>
      Some(("ClientProgramUnsupported", "implementation_limit"))
    _ => None
  }
}

///|
/// A resident acquisition needs read authority before its cost can be
/// considered. Physical execution also needs current authority at its claim.
fn NativeLocalJournalCapture::resident_sources_allowed_before_selection(
  self : Self,
  policy : NativeLocalRunPolicyBinding,
  prepared : @host.PreparedClientProgram,
  allow_source_delegation~ : Bool = false,
) -> Result[Bool, NativeLocalAdoptionIssue] {
  guard @host.select_client_direct_acquisition_occurrences(prepared, 1000000)
    is Ok(occurrences) else {
    return Err(CustodyLost)
  }
  let sources : Array[String] = []
  let seen : Set[String] = Set([])
  for index in 0..<@host.client_direct_acquisition_occurrence_count(occurrences) {
    guard @host.client_direct_acquisition_occurrence_subject(occurrences, index)
      is Some(subject) &&
      @planning.selected_source_evidence_facts(subject.source) is Some(facts) else {
      return Err(CustodyLost)
    }
    if !seen.contains(facts.source_ref) {
      seen.insert(facts.source_ref)
      sources.push(facts.source_ref)
    }
  }
  let allowed = (source_ref : String, outcome : @authorization.AccountOutcome) => {
    match outcome {
      @authorization.Allow(_) => true
      @authorization.Delegate(_) =>
        allow_source_delegation &&
        self.installed_source_answering_authorities(
          policy.principal,
          policy.connection,
          source_ref,
        )
        is Some(_)
      _ => false
    }
  }
  if policy.https_write is Some(write) {
    guard write.authority.configured_https_write_account() is Some(account) else {
      return Err(CustodyLost)
    }
    return Ok(
      native_local_work_source_allowed(
        policy.principal,
        policy.connection,
        ResidentSourceRefs(sources),
        (tuple, _) => {
          allowed(tuple.resource, self.evaluate_read_account(account, tuple))
        },
      ),
    )
  }
  self.with_current_adoption_material_in_original_read((host, material, _) => {
    for source in sources {
      match
        self.operation_account(host, material, {
          principal: policy.principal,
          connection: policy.connection,
          resource: source,
          operation: "read",
        }) {
        Ok(outcome) if allowed(source, outcome) => ()
        Ok(_) => return Ok(false)
        Err(issue) => return Err(issue)
      }
    }
    Ok(true)
  })
}

///|
/// Prepare the installed Source captures on the existing Request parent.
/// The CLI and SDK can use the same preparation with no database open here.
pub fn[I] prepare_native_local_resident_capture_module(
  parent : @local.ClientRequestPreparation[I],
  input : I,
  prepared : @host.PreparedClientProgram,
  request : @host.ClientRequestIdentity,
  sources : Array[NativeLocalResidentSourceDeclaration],
  contracts : @local.ClientInstalledSequenceContracts,
  query_body : String,
  evidence_body : String,
) -> Result[
  Unit,
  (
    @local.ClientRequestCapturePlanIssue,
    NativeLocalResidentCaptureSelectionIssue?,
  ),
] {
  let selection : Ref[NativeLocalResidentCaptureSelectionIssue?] = Ref(None)
  @local.prepare_request_installed_capture_module(
    parent,
    input,
    contracts,
    _ => {
      let (values, fragment, ordered) = @local.installed_sequence_bodies(
        contracts,
      )
      guard fragment is Some(fragment_body) else {
        selection.val = Some(Contracts)
        return Err(@local.Unsupported)
      }
      let occurrences = match
        @resident.prepare_resident_source_occurrences(
          prepared,
          sources,
          source => (source.source_ref, source.source_contract_cid),
          _ => fragment_body,
          contracts,
          values,
        ) {
        Ok(value) => value
        Err(Source(ForeignInput)) => {
          selection.val = Some(Installation)
          return Err(@local.ForeignOriginal)
        }
        Err(Source(Query(_))) => {
          selection.val = Some(Requirement)
          return Err(@local.Unsupported)
        }
        Err(_) => return Err(@local.Unsupported)
      }
      let capacities = []
      let execution_bytes = []
      let demands : Array[@resident.ResidentSourceInstallationDemand] = []
      for (_, source, requirement) in occurrences {
        let profile : @local.ClientInstalledDuckDBProfile = {
          database_schema: source.database_schema,
          table: source.table,
          query_contract_body: query_body,
          evidence_contract_body: evidence_body,
        }
        let chosen = match
          @local.prepare_client_resident_duckdb_acquisition(
            requirement,
            profile,
            installed_planning?=source.installed_duckdb_planning,
          ) {
          Ok(value) => value
          Err(issue) => {
            selection.val = Some(
              match issue {
                InvalidContracts => Contracts
                Preparation | Candidate | Selection => Acquisition
                Deferred => AcquisitionDeferred
                NoCandidates => AcquisitionUnsupported
                _ => Capacity
              },
            )
            return Err(@local.Unsupported)
          }
        }
        guard @local.installed_duckdb_capture_capacity(chosen, profile~)
          is Some(capacity) else {
          selection.val = Some(Capacity)
          return Err(@local.InsufficientCapacity)
        }
        let amounts = @local.installed_capture_capacity_values(capacity)
        demands.push({
          source_ref: source.source_ref,
          source_contract_cid: source.source_contract_cid,
          limits: source.ledger,
          retained_bytes: amounts[0],
          execution_bytes: amounts[1],
          scratch_bytes: source.memory_bytes,
        })
        capacities.push(capacity)
        execution_bytes.push(source.memory_bytes)
      }
      if @resident.check_resident_source_installation_limits(demands)
        is Err(issue) {
        selection.val = Some(InstallationCapacity(issue))
        return Err(@local.InsufficientCapacity)
      }
      @local.prepare_installed_managed_capture_plan(
        prepared,
        request,
        capacities,
        Array::make(occurrences.length(), 0L),
        execution_bytes,
        contracts,
        values,
        fragment,
        ordered,
        retained_output=false,
        provider_factory=local_request_provider_factory,
        runtime_admission=true,
      )
    },
    manifests=local_request_compilation_manifests,
    retained_output=false,
    provider_factory=local_request_provider_factory,
  ) catch {
    issue => return Err((issue, selection.val))
  }
  Ok(())
}

///|
/// Lend the original Native installation to the same Source Work preparation.
pub fn[E] NativeLocalHostConnection::prepare_original_native_source_work(
  self : NativeLocalHostConnection,
  operation : NativeLocalStoreOperation,
  subjects : (String, String),
  request : @host.ClientRequestIdentity,
  prepared : @host.PreparedClientProgram,
  run : NativeLocalValuesRunDefinition,
  managed : @local.ClientInstalledManagedRun,
  source : NativeLocalResidentSourceSettingsOriginal,
  root : String,
  library_failure : E,
  refuse : (NativeClientSourceWorkIssue) -> E,
) -> Result[NativeLocalResidentSourceEntry, E] {
  let (principal, connection) = subjects
  self.prepare_original_resident_source_work(
    operation,
    principal,
    connection,
    request,
    prepared,
    run.compiled,
    run.definition,
    managed,
    () => source.native_bindings(root).map_err(_ => library_failure),
    refuse,
  )
}
