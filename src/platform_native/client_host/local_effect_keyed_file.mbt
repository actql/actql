///|
/// Bind the installed content lookup to the same Run, checked listing and
/// adopted Project reader before borrowing the physical content port.
async fn[ScopeIssue] NativeLocalFileEffectWork::capture_keyed_file_in_original_read(
  self : Self,
  selected : NativeLocalEffectKeyedFileOriginal,
  journal : NativeLocalJournalCapture,
  operation : NativeLocalStoreOperation,
  store : @publication_store.Store,
  policy : NativeLocalRunPolicyBinding,
  run : @local.ClientInstalledManagedRun,
  start : NativeClientWorkFirstStart,
  access : NativeLocalRelationOriginalAccess,
  retention : @publication.PublicationContract,
  listing_completed : String,
  ports : NativeLocalFileEffectPorts[ScopeIssue],
) -> Unit raise Error {
  let unavailable = NativeLocalFileEffectAcquisitionIssue::InputUnavailable
  let site = selected.site
  let limits = site.limits.page
  let request = self.first.request
  guard self.lookup is None &&
    self.acquisition.captured_inputs is [input] &&
    @rows.row_captured_input_live_capture(input) is Some(capture) &&
    @rows.row_captured_input_source(input) is Some(source) &&
    journal.opening is JournalAcquired(host) else {
    raise unavailable
  }
  let (principal, connection) = policy.subjects()
  let publisher = match
    host.bind_original_run_publisher(
      operation,
      principal,
      connection,
      request,
      self.first.definition,
      policy.run_installation_name(),
      store,
      sdk_policy=policy.sdk_publication_store().map(_ => policy),
    ) {
    Ok(original) => original
    Err(issue) => raise FileEffectPublisherUnavailable(issue)
  }
  let (lookup, ledger, original) = ports.with_request(journal, () => {
    let prepared = self._retained_prepared
    guard @local.installed_effect_keyed_input_work_limit(run, prepared, request)
      is Ok(work) else {
      raise unavailable
    }
    let lookup = match
      @local.start_installed_effect_keyed_capture_input(
        run,
        prepared,
        request,
        selected.compiled,
        self.first.definition,
        selected.graph,
        site.acquisition,
        [capture],
        limits.max_nodes,
        limits.max_bytes,
        limits.max_bytes,
        work,
      ) {
      Ok(lookup) => lookup
      Err(issue) => raise NativeLocalDirectFileEffectIssue::Host(issue)
    }
    self.lookup = Some(lookup)
    let ledger = match
      @local.installed_effect_source_acquisition_ledger(run, prepared, request) {
      Ok(ledger) => ledger
      Err(issue) => raise NativeLocalDirectFileEffectIssue::Host(issue)
    }
    let original = match
      @local.installed_effect_keyed_original(run, prepared, request) {
      Ok(owner) => owner
      Err(issue) => raise NativeLocalDirectFileEffectIssue::Host(issue)
    }
    let held = match
      self.first.collect_file_effect_source_evidence(
        run,
        self._retained_plan,
        @strategy.checked_effect_computation_graph(
          @host.prepared_client_effect_computation_graph(prepared),
        ),
        self.acquisition.captured_inputs,
        self.acquisition.input_originals,
        listing_completed,
        evidence => self.direct_sources = Some(evidence),
      ) {
      Ok(value) => value
      Err(issue) => raise NativeLocalDirectFileEffectIssue::Evidence(issue)
    }
    guard held.identities is [identity] &&
      held.logicals is [logical] &&
      held.observations is [observation] &&
      @publication.result_retention_source_terms(retention)
      is Some(
        (contract, available, deletion, metadata_deletion, metadata, clock),
      ) else {
      raise unavailable
    }
    let bounds = @host.client_standard_effect_computation_limits().effects
    match
      @host.prepare_client_effect_keyed_generic_source_metadata(
        original,
        lookup,
        identity,
        logical,
        observation,
        contract,
        available,
        deletion,
        metadata_deletion,
        metadata,
        clock,
        bounds.max_admission_text_bytes,
        bounds.max_admission_nodes,
        bounds.max_admission_depth,
      ) {
      Ok(_) => ()
      Err(issue) =>
        raise NativeLocalFileEffectAcquisitionIssue::KeyedSource(
          KeyedSource(issue),
        )
    }
    (lookup, ledger, original)
  })
  let exact = {
    ..access,
    source: RegisteredEffectKeyedSource({
      resource: site.resource,
      authority: site.authority,
    }),
  }
  let stopped = Ref(false)
  let current_refusal : Ref[NativeClientSourceWorkIssue?]? = if project_file_source_failure_enabled() {
    Some(Ref(None))
  } else {
    None
  }
  let current = () => {
    if stopped.val {
      return false
    }
    match exact.require_registered_effect_current(start, ports.owner_current) {
      Ok(_) => true
      Err(issue) => {
        if current_refusal is Some(record) && record.val is None {
          record.val = Some(issue)
        }
        false
      }
    }
  }
  let http = exact
    .source_read_scope(grant => {
      self.acquisition.returned_source_credentials.push(grant)
    })
    .values_http_access(start.effect_work_start(), current)
  let yield_turn = async fn() noraise {
    @async.sleep(0)
    current()
  }
  @host.project_file_store_timing("keyed-source-start", "mark")
  let driven = operation.with_original_controlled_work(
    publisher.namespace_id,
    @host.client_request_authority_scope_cid(request),
    start.definition_cid,
    async fn() -> Result[Unit, Error] noraise {
      drive_site_keyed_input(
        site,
        selected.compiled,
        publisher,
        capture,
        source,
        lookup,
        ledger,
        31,
        current,
        http,
        yield_turn,
        close => self.acquisition.site_returns.push(close),
        current_refusal~,
      ).map_err(issue => {
        match issue {
          SiteReadFailure(failure) =>
            NativeLocalFileEffectAcquisitionIssue::SiteRefused(failure)
          _ => NativeLocalFileEffectAcquisitionIssue::KeyedSource(issue)
        }
      })
    },
    issue => NativeLocalDirectFileEffectIssue::Store(issue),
    stop=Some(() => stopped.val = true),
  )
  match driven {
    Ok(_) => {
      guard current() else {
        raise NativeLocalDirectFileEffectIssue::Authority(AuthorizationDenied)
      }
    }
    Err(issue) => raise issue
  }
  @host.project_file_store_timing("keyed-source-read-returned", "mark")
  ports.with_request(journal, () => {
    let bounds = @host.client_standard_effect_computation_limits().effects
    match
      @host.finish_client_effect_keyed_generic_publication_input(
        original,
        lookup,
        (ports.clock)(),
        bounds.max_admission_text_bytes,
        bounds.max_admission_nodes,
        bounds.max_admission_depth,
      ) {
      Ok(_) => ()
      Err(issue) =>
        raise NativeLocalFileEffectAcquisitionIssue::KeyedSource(
          KeyedSource(issue),
        )
    }
  })
  @host.project_file_store_timing(
    "keyed-input-identity-and-metadata-complete", "mark",
  )
}

///|
fn NativeLocalFileEffectWork::issue_keyed_file_source_evidence(
  self : Self,
  run : @local.ClientInstalledManagedRun,
  captured : @strategy.CapturedEffectRunDAG,
  lookup : @host.ClientKeyedLookupInput,
  started : String,
  completed : String,
) -> Result[NativeLocalFileEffectEvidence, NativeLocalEffectSourceIdentityIssue] {
  let first = self.first
  let plan = self._retained_plan
  let prepared = self._retained_prepared
  let request = first.request
  guard self.keyed_file is Some(_) &&
    self.direct_sources is Some(held) &&
    held.keyed_publication is None &&
    @local.installed_effect_keyed_original(run, prepared, request)
    is Ok(original) &&
    @host.client_effect_keyed_generic_completed_observation(original, lookup)
    is Some(source_observation) else {
    return Err(Coverage)
  }
  match first.retain_original_operation_controls(run, plan) {
    Ok(_) => ()
    Err(issue) => return Err(Installed(issue))
  }
  let bounds = @host.client_standard_effect_computation_limits().effects
  @local.issue_installed_effect_keyed_invocation(
    run,
    prepared,
    request,
    plan,
    first.bound,
    captured,
    first.materials.compilation,
    @host.client_effect_allowed_run_admission(first.allowed),
    first.definition,
    lookup,
    started,
    completed,
    bounds.max_admission_text_bytes,
    bounds.max_admission_nodes,
    bounds.max_admission_depth,
  )
  .map(pair => {
    held.observations.push(source_observation)
    held.keyed_publication = Some((lookup, pair.0, pair.1))
    held
  })
  .map_err(issue => Invocation(issue))
}
