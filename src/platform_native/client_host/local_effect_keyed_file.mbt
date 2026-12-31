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
  let restored = self.acquisition.restored_queries
  let acquired = self.acquisition.captured_inputs
  guard self.lookup is None &&
    self.first.borrow_file_effect_captured_inputs(run, acquired, restored~)
    is Ok(sources) &&
    !sources.is_empty() else {
    raise unavailable
  }
  let { publisher, stopped, current, with_response_read, http, } = self.open_original_keyed_site(
    site,
    journal,
    operation,
    policy,
    store,
    start,
    access,
    ports.owner_current,
  )
  let yield_turn = async fn() noraise {
    @async.sleep(0)
    current()
  }
  let (left, captures) = if sources.length() == 1 {
    (None, acquired)
  } else {
    let (left, captures) = self.capture_effect_keyed_prefix(
      journal,
      run,
      site.acquisition,
      sources,
      () => {
        current() &&
        access.require_registered_effect_current(start, ports.owner_current)
        is Ok(_)
      },
      dag => {
        guard access.source is RegisteredEffectSources(listings) else {
          return false
        }
        operation.install_registered_effect_execution_decision_recorder(
          start,
          policy,
          dag,
          self.first.definition,
          listings,
          ports.owner_current,
        )
      },
      ports,
      limits.max_nodes,
      limits.max_bytes,
    )
    (Some(left), captures)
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
        captures,
        limits.max_nodes,
        limits.max_bytes,
        limits.max_bytes,
        work,
        left~,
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
        sources.length(),
        restored~,
        restored_limits=self.restored_effect_source_limits(),
      ) {
      Ok(value) => value
      Err(issue) => raise NativeLocalDirectFileEffectIssue::Evidence(issue)
    }
    guard held.identities.length() == held.logicals.length() &&
      held.identities.length() == held.observations.length() else {
      raise unavailable
    }
    let bounds = @host.client_standard_effect_computation_limits().effects
    for index, identity in held.identities {
      match
        @host.prepare_client_effect_keyed_generic_source_metadata(
          original,
          lookup,
          identity,
          held.logicals[index],
          held.observations[index],
          retention,
          bounds.max_admission_text_bytes,
          bounds.max_admission_nodes,
          bounds.max_admission_depth,
          retained_source_metadata=held.retained_source_metadata,
          index~,
        ) {
        Ok(_) => ()
        Err(issue) =>
          raise NativeLocalFileEffectAcquisitionIssue::KeyedSource(
            KeyedSource(issue),
          )
      }
    }
    (lookup, ledger, original)
  })
  let driven = operation.with_original_controlled_work(
    publisher.namespace_id,
    @host.client_request_authority_scope_cid(request),
    start.definition_cid,
    async fn() -> Result[Unit, Error] noraise {
      drive_site_keyed_input(
        site,
        selected.compiled,
        publisher,
        captures.map(@rows.row_captured_input_original_read),
        sources,
        lookup,
        ledger,
        31,
        current,
        http,
        yield_turn,
        close => self.acquisition.site_returns.push(close),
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
  ports.with_request(journal, () => {
    guard @host.bind_client_effect_keyed_response_read(
      original, lookup, with_response_read,
    ) else {
      raise unavailable
    }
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
    if self.effect_capture is Some(captured) {
      match
        @local.bind_installed_effect_managed_keyed_source_host(
          run, captured, lookup,
        ) {
        Ok(_) => ()
        Err(issue) => raise NativeLocalDirectFileEffectIssue::Host(issue)
      }
    }
  })
}

///|
async fn[ScopeIssue] NativeLocalFileEffectWork::capture_effect_keyed_prefix(
  self : Self,
  journal : NativeLocalJournalCapture,
  run : @local.ClientInstalledManagedRun,
  keyed : @host.ClientKeyedAcquisition,
  sources : Array[@execution_query.CapturedInputSource],
  current : () -> Bool,
  record_execution : (@strategy.CapturedDAG) -> Bool,
  ports : NativeLocalFileEffectPorts[ScopeIssue],
  max_entries : Int32,
  max_name_bytes : Int32,
) -> (@host.ClientKeyedLeftRead, Array[@rows.RowCapturedInput]) raise Error {
  let unavailable = NativeLocalFileEffectAcquisitionIssue::InputUnavailable
  let (host, captured) = ports.with_request(journal, () => {
    let (host, captured, _) = match
      @local.open_installed_effect_managed_host(run, self.first.bound, sources) {
      Ok(Some(value)) => value
      Ok(None) => raise unavailable
      Err(issue) => raise NativeLocalDirectFileEffectIssue::Host(issue)
    }
    self.effect_host = Some(host)
    self.effect_capture = Some(captured)
    guard self.acquisition.retain_restored_effect_sources(captured) else {
      raise unavailable
    }
    (host, captured)
  })
  let captures = []
  for query in self.acquisition.restored_queries {
    guard @local.accounted_client_source_capture_input(query.capture)
      is Some(input) else {
      raise unavailable
    }
    captures.push(input)
  }
  captures.append(self.acquisition.captured_inputs)
  let dag = @strategy.captured_effect_run_dag(captured)
  guard @host.bound_client_keyed_source_port(
      keyed,
      @strategy.captured_dag_graph(dag),
    )
    is Some((_, slot, _)) else {
    raise unavailable
  }
  let task = slot.consumer
  if @strategy.next_captured_task(dag) != Some(task) {
    let execution_current = () => {
      (ports.execution_current)() &&
      @local.check_installed_effect_managed_run(
        run,
        self._retained_prepared,
        self.first.request,
      )
      is Ok(_) &&
      @host.client_effect_run_start_current(
        self.first.allowed,
        self.first.definition,
        (ports.clock)(),
      ) &&
      sources.all(@execution_query.captured_source_available)
    }
    let scope = ports.with_request(journal, () => {
      guard record_execution(dag) else {
        raise NativeLocalDirectFileEffectIssue::Execution(Fenced)
      }
      match
        @local.open_retained_effect_local_tasks_guarded(
          host,
          captured,
          256,
          100000,
          execution_current,
          acquire_input=(_, _) => None,
        ) {
        Ok(value) => value
        Err(issue) => {
          self.suffix_failure = Some(issue)
          raise NativeLocalDirectFileEffectIssue::Execution(
            @local.local_values_execution_failure_issue(issue),
          )
        }
      }
    })
    self.keyed_task_scope = Some(scope)
    match
      @local.drive_effect_sources_before_keyed(
        scope,
        task,
        current,
        () => {
          @async.sleep(0)
          current()
        },
        (_, action) => {
          ports.with_request(journal, () => {
            action()
            true
          }) catch {
            _ => false
          }
        },
      ) {
      Ok(_) => ()
      Err(issue) => {
        self.keyed_task_scope = None
        self.suffix_failure = Some(issue)
        raise NativeLocalDirectFileEffectIssue::Execution(
          @local.local_values_execution_failure_issue(issue),
        )
      }
    }
  }
  let prefix = ports.with_request(journal, () => {
    match
      @local.start_installed_effect_keyed_prefix(
        run,
        self._retained_prepared,
        self.first.request,
        captured,
        keyed,
        task_scope=self.keyed_task_scope,
      ) {
      Ok(value) => value
      Err(_) => raise unavailable
    }
  })
  while true {
    guard current() else {
      raise NativeLocalDirectFileEffectIssue::Authority(AuthorizationDenied)
    }
    let advanced = ports.with_request(journal, () => {
      @local.advance_installed_source_keyed_prefix(prefix, 1024)
    })
    match advanced {
      Ok(@compute_local.Continue(..)) => @async.sleep(0)
      Ok(@compute_local.Complete(output, ..)) =>
        return ports.with_request(journal, () => {
          guard current() else {
            raise NativeLocalDirectFileEffectIssue::Authority(
              AuthorizationDenied,
            )
          }
          match
            @local.complete_installed_source_keyed_prefix(
              prefix, output, captures, max_entries, max_name_bytes,
            ) {
            Ok(value) => (value, captures)
            Err(issue) =>
              raise NativeLocalFileEffectAcquisitionIssue::KeyedSource(
                KeyedSource(issue),
              )
          }
        })
      _ => {
        if @local.installed_source_keyed_prefix_workspace_failure(prefix)
          is Some(issue) {
          raise NativeLocalDirectFileEffectIssue::Execution(
            @local.Driver(issue),
          )
        }
        raise unavailable
      }
    }
  } nobreak {
    raise unavailable
  }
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
  if held.captures.length() > 1 {
    guard @host.prepared_client_effect_publication_data_policy_cid(prepared)
      is Some(policy) else {
      return Err(Coverage)
    }
    return @local.issue_installed_effect_direct_sources_invocation(
        run,
        prepared,
        request,
        plan,
        first.bound,
        captured,
        first.materials.compilation,
        @host.client_effect_allowed_run_admission(first.allowed),
        first.definition,
        held.captures,
        held.identities,
        held.observations,
        held.logicals,
        @host.client_request_authority_scope_cid(request),
        policy,
        started,
        completed,
        bounds.max_admission_text_bytes,
        bounds.max_admission_nodes,
        bounds.max_admission_depth,
        keyed=Some(lookup),
        retained_source_metadata=held.retained_source_metadata,
      )
      .map(publication => {
        let observation = @host.client_effect_direct_sources_publication_observation(
          publication,
        )
        let invocation = @host.client_effect_direct_sources_publication_invocation(
          publication,
        )
        held._retained_publication = Some(publication)
        held.observations.push(source_observation)
        held.keyed_publication = Some((lookup, observation, invocation))
        held
      })
      .map_err(issue => Invocation(issue))
  }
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

///|
priv struct NativeOriginalKeyedSite {
  publisher : NativeLocalPublisherBinding
  stopped : Ref[Bool]
  current : () -> Bool
  with_response_read : (() -> Unit) -> Bool
  http : NativeLocalHttpSourceAccess
}

///|
/// Both consumers borrow the original start, publisher and current Read.
/// No recovery Work can obtain these I/O ports from a saved response.
fn NativeLocalFileEffectWork::open_original_keyed_site(
  self : Self,
  site : NativeLocalSiteKeyedPlan,
  journal : NativeLocalJournalCapture,
  operation : NativeLocalStoreOperation,
  policy : NativeLocalRunPolicyBinding,
  store : @publication_store.Store,
  start : NativeClientWorkFirstStart,
  access : NativeLocalRelationOriginalAccess,
  owner_current : () -> Bool,
) -> NativeOriginalKeyedSite raise Error {
  let request = self.first.request
  guard journal.opening is JournalAcquired(host) else {
    raise NativeLocalFileEffectAcquisitionIssue::InputUnavailable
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
  let exact = {
    ..access,
    source: RegisteredEffectKeyedSource({
      resource: site.resource,
      authority: site.authority,
    }),
  }
  let stopped = Ref(false)
  let (current, with_response_read) = exact.keyed_response_read_scope(
    journal,
    start,
    owner_current=() => !stopped.val && owner_current(),
  )
  guard start.effect_work_start() is Some(work_start) else {
    raise NativeLocalDirectFileEffectIssue::Unavailable
  }
  let http = exact
    .source_read_scope(grant => {
      self.acquisition.returned_source_credentials.push(grant)
    })
    .values_http_access(work_start, current)
  { publisher, stopped, current, with_response_read, http, }
}
