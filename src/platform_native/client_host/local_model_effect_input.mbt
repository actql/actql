///|
fn[T] refuse_model_effect_input(
  code : String,
) -> T raise NativeLocalFileEffectModelIssue {
  raise NativeLocalFileEffectModelIssue::Input(code)
}

///|
fn[T] require_model_effect_step(
  result : Result[T, NativeClientMockModelIssue],
) -> T raise NativeLocalFileEffectModelIssue {
  match result {
    Ok(value) => value
    Err(issue) =>
      raise NativeLocalFileEffectModelIssue::Step(
        "LocalOriginalModelExecutionUnavailable", issue,
      )
  }
}

///|
priv struct NativePreparedEffectModelInput {
  started_at : String
  sequence : @execution.GeneratedSequence
  sources : @host.ClientInferComposedSources?
  consumer : @host.ClientModelReadConsumer
  held : NativeLocalEffectModelRead
  plan : @local.ClientInstalledEffectManagedPlan
}

///|
// The scheduled turn may start after the Source capture has closed. Its
// clock bounds that capture, but only a later keyed lookup extends it.
fn effect_model_capture_completion(
  captured : String,
  entered : String,
  keyed~ : Bool,
) -> String? {
  guard entered >= captured else { return None }
  Some(if keyed { entered } else { captured })
}

///|
fn NativeLocalFileEffectWork::prepare_effect_model_input_in_request(
  self : Self,
  run : @local.ClientInstalledManagedRun,
  scope : @host.ClientModelReadScope,
  work : NativeClientMockModelWork,
  started_at : String,
  source_completed_at : String,
  entered_at : String,
) -> NativePreparedEffectModelInput raise Error {
  let first = self.first
  let limits = work._retained_limits
  let compiled = first.model_compiled.unwrap_or_else(() => {
    refuse_model_effect_input("LocalOriginalModelInvocationUnavailable")
  })
  guard effect_model_capture_completion(
      source_completed_at,
      self.model_lookups
      .last()
      .bind(item => item.lookup)
      .bind(@host.client_model_lookup_replayed_at)
      .unwrap_or(entered_at),
      keyed=!self.model_lookups.is_empty(),
    )
    is Some(completed_at) else {
    refuse_model_effect_input("LocalOriginalModelCaptureClockUnavailable")
  }
  let (base_retained, base_execution) = model_effect_initial_read_extent(
    limits,
    self.acquisition.captured_inputs.length() +
    self.acquisition.catalog_captures.length() +
    self.acquisition.restored_queries.length(),
  ).unwrap_or_else(() => {
    refuse_model_effect_input("LocalOriginalModelSourceIdentityUnavailable")
  })
  let graph = self.model_graph()
  let (_, consumer) = @host.prepare_claimed_client_model_read(
      scope,
      compiled,
      first.definition,
      graph,
      base_retained,
      base_execution,
      read => {
        self.model_read = Some({
          read,
          completed_at,
          consumer: None,
          scan: None,
          captures: [],
          identities: [],
          logicals: [],
          observations: [],
          retained: base_retained,
          execution: base_execution,
          retained_source_metadata: 0L,
        })
      },
    )
    .map_err(issue => NativeLocalEffectSourceIdentityIssue::Read(issue))
    .require_model_effect_source_identity()
  let held = self.model_read.unwrap()
  held.consumer = Some(consumer)
  let plan = @local.installed_effect_managed_operation_plan(
    run,
    self._retained_prepared,
    first.request,
  ).unwrap_or_else(() => {
    refuse_model_effect_input("LocalOriginalModelSequenceUnavailable")
  })
  let authority = @host.client_request_authority_scope_cid(first.request)
  let occurrence = graph.occurrence
  // The resume driver lends the interval of the first holding. Every
  // remaining holding must attest that same interval before any dispatch.
  guard self.acquisition.restored_queries.all(query => {
    query.started == started_at && query.completed == source_completed_at
  }) else {
    refuse_model_effect_input("LocalOriginalModelCaptureClockUnavailable")
  }
  let sources = self.prepare_model_effect_sources(
    held, run, plan, authority, occurrence, started_at, completed_at,
  )
  let sequence = @local.prepared_installed_effect_model_sequence(plan, graph).unwrap_or_else(() => {
      refuse_model_effect_input("LocalOriginalModelSequenceUnavailable")
    },
  )
  // Enter this SAME late Read once. Both source metadata and the actual
  // producer-read vector stay on its grown original extent through input.
  { sequence, sources, consumer, held, plan, started_at, }
}

///|
fn NativeLocalFileEffectWork::prepare_model_effect_sources(
  self : Self,
  held : NativeLocalEffectModelRead,
  run : @local.ClientInstalledManagedRun,
  plan : @local.ClientInstalledEffectManagedPlan,
  authority : String,
  occurrence : @host.ClientInferOccurrence,
  started_at : String,
  completed_at : String,
) -> @host.ClientInferComposedSources? raise NativeLocalFileEffectModelIssue {
  let own_lookup = self
    .model_lookup(self.model_graph())
    .bind(item => item.lookup)
  let captures = self.acquisition.captured_inputs
  let catalog = self.acquisition.catalog_captures
  let restored = self.acquisition.restored_queries
  let count = captures.length() + catalog.length() + restored.length()
  if count == 0 &&
    !@host.client_infer_occurrence_has_captured_sources(occurrence) {
    return None
  }
  let prepared = self._retained_prepared
  let request = self.first.request
  guard captures.length() == self.acquisition.input_originals.length() &&
    (restored.is_empty() || restored.length() == count) &&
    @local.prepared_installed_effect_source_occurrences(plan, prepared, request)
    is Ok(Some(direct)) &&
    @host.client_direct_acquisition_occurrence_count(direct) == count else {
    refuse_model_effect_input("LocalOriginalModelSourcesUnavailable")
  }
  let ledger = @local.installed_effect_source_acquisition_ledger(
      run, prepared, request,
    )
    .map_err(issue => NativeLocalEffectSourceIdentityIssue::Installed(issue))
    .require_model_effect_source_identity()
  let graph = @strategy.checked_effect_computation_graph(
    @host.prepared_client_effect_computation_graph(prepared),
  )
  let originals : Array[@host.ClientInferSourceOriginal] = []
  let limits = self.first._retained_models[0]._retained_limits.identity.wire
  let mut borrowed = 0
  for index in 0..<count {
    guard @host.client_direct_acquisition_occurrence_at(direct, index)
      is Some((_, _, task)) else {
      refuse_model_effect_input("LocalOriginalModelSourceUnavailable")
    }
    if restored.get(index) is Some(saved) {
      guard saved.task == task &&
        physical_equal(saved.ledger, ledger) &&
        saved.matches_plan(plan, index) &&
        @local.accounted_client_source_capture_source(saved.capture)
        is Some(source) else {
        refuse_model_effect_input("LocalOriginalModelSourceIdentityUnavailable")
      }
      held.captures.push(source)
      if own_lookup is Some(lookup) {
        guard @host.client_keyed_native_source_evidence(lookup, index)
          is Some(evidence) &&
          saved.logical ==
          @publication.run_evidence_value_json(evidence.logical) &&
          saved.evidence ==
          @publication.run_evidence_value_json(evidence.observation) else {
          refuse_model_effect_input(
            "LocalOriginalModelSourceEvidenceUnavailable",
          )
        }
        held.identities.push(evidence.identity)
        held.logicals.push(evidence.logical)
        held.observations.push(evidence.observation)
        originals.push(saved.original)
        continue
      }
      let identity = self.identify_model_effect_capture(held, source, index)
      held.identities.push(identity)
      let logical = (match saved.original {
          Query(requirement) =>
            @host.issue_captured_source_input_logical(
              graph,
              source,
              identity,
              requirement,
              task~,
            )
          Whole(acquisition) =>
            @host.issue_captured_whole_source_input_logical(
              graph,
              source,
              identity,
              acquisition,
              task~,
            )
        })
        .map_err(issue => NativeLocalEffectSourceIdentityIssue::Logical(issue))
        .require_model_effect_source_identity()
      guard @publication.run_evidence_value_json(logical) == saved.logical &&
        @host.restore_client_invocation_source_evidence(
          saved.evidence,
          limits.max_bytes,
          limits.max_nodes,
          limits.max_depth,
          extra => {
            held.reserve_source_metadata(self, extra)
            true
          },
        )
        is Some(observation) else {
        refuse_model_effect_input("LocalOriginalModelSourceEvidenceUnavailable")
      }
      held.logicals.push(logical)
      held.observations.push(observation)
      originals.push(saved.original)
      continue
    }
    guard borrowed_effect_capture_at(catalog, ledger, borrowed, task)
      is Ok(resident) else {
      refuse_model_effect_input("LocalOriginalModelSourceIdentityUnavailable")
    }
    if resident is Some((original, requirement, source)) {
      guard @local.prepared_installed_effect_managed_query_requirement(
          plan, index,
        )
        is Ok(selected) &&
        physical_equal(selected, requirement) &&
        @planning.query_requirement_source_evidence_facts(requirement)
        is Some(facts) else {
        refuse_model_effect_input("LocalOriginalModelSourceIdentityUnavailable")
      }
      held.captures.push(source)
      let identity = self.identify_model_effect_capture(held, source, index)
      held.identities.push(identity)
      let logical = @host.issue_captured_source_input_logical(
          graph,
          source,
          identity,
          requirement,
          task~,
        )
        .map_err(issue => NativeLocalEffectSourceIdentityIssue::Logical(issue))
        .require_model_effect_source_identity()
      held.logicals.push(logical)
      let observation = original
        .query_publication_evidence(
          identity,
          logical,
          authority,
          facts.source_data_policy_cid,
          completed_at,
        )
        .map_err(issue => {
          NativeLocalEffectSourceIdentityIssue::CatalogObservation(issue)
        })
        .require_model_effect_source_identity()
      held.observations.push(observation)
      originals.push(Query(requirement))
      borrowed += 1
      continue
    }
    let row = index - borrowed
    guard captures.get(row) is Some(input) &&
      @rows.row_captured_input_source(input) is Some(source) else {
      refuse_model_effect_input("LocalOriginalModelSourceUnavailable")
    }
    let original = self.acquisition.input_originals[row]
    match original {
      WholeEffectInput(acquisition, _) => originals.push(Whole(acquisition))
      QueryEffectInput(acquisition, _) => {
        let requirement = @rows.row_acquisition_requirement(acquisition)
        guard @local.prepared_installed_effect_managed_query_requirement(
            plan, index,
          )
          is Ok(selected) &&
          physical_equal(selected, requirement) else {
          refuse_model_effect_input(
            "LocalOriginalModelSourceEvidenceUnavailable",
          )
        }
        originals.push(Query(requirement))
      }
    }
    match own_lookup {
      Some(lookup) => {
        // The keyed path retains its existing identities and backing.
        let evidence = @host.client_keyed_native_source_evidence(lookup, index).unwrap_or_else(() => {
            refuse_model_effect_input(
              "LocalOriginalModelSourceEvidenceUnavailable",
            )
          },
        )
        held.identities.push(evidence.identity)
        held.logicals.push(evidence.logical)
        held.observations.push(evidence.observation)
      }
      None => {
        let physical = @rows.row_captured_input_live_capture(input).unwrap_or_else(() => {
            refuse_model_effect_input(
              "LocalOriginalModelSourceIdentityUnavailable",
            )
          },
        )
        self.prepare_model_effect_row_source(
          held, graph, source, physical, original, index, task, authority, completed_at,
        )
      }
    }
    held.captures.push(source)
  }
  guard borrowed == catalog.length() else {
    refuse_model_effect_input("LocalOriginalModelSourcesUnavailable")
  }
  if restored.is_empty() || own_lookup is Some(_) {
    guard @host.client_invocation_source_metadata_growth(
        held.observations,
        limits.max_bytes,
        limits.max_nodes,
      )
      is Some(extra) else {
      refuse_model_effect_input("LocalOriginalModelSourceIdentityUnavailable")
    }
    held.reserve_source_metadata(self, extra)
  }
  let keyed = own_lookup.map(lookup => {
    @host.issue_client_keyed_lookup_observation(lookup, authority, completed_at).unwrap_or_else(() => {
        refuse_model_effect_input(
          "LocalOriginalModelKeyedObservationUnavailable",
        )
      },
    )
  })
  let admitted = @host.admit_client_infer_composed_sources_owned(
    occurrence,
    held.captures,
    held.identities,
    originals,
    held.logicals,
    held.observations,
    authority,
    started_at,
    completed_at,
    keyed~,
  )
  Some(
    admitted.unwrap_or_else(() => {
      refuse_model_effect_input("LocalOriginalModelSourcesUnavailable")
    }),
  )
}

///|
fn[ScopeIssue] NativeClientMockModelWork::settle_file_effect_model_in_original_read(
  self : Self,
  journal : NativeLocalJournalCapture,
  store : @publication_store.Store,
  settlement_limits : @model.ModelCaptureExportLimits,
  ports : NativeLocalFileEffectPorts[ScopeIssue],
) -> Unit raise Error {
  let execution_issue : (NativeClientMockModelIssue) -> Error = issue => {
    NativeLocalFileEffectModelIssue::Step(
      "LocalOriginalModelExecutionUnavailable", issue,
    )
  }
  let settled = self.settle_original_model_step(
    store,
    settlement_limits,
    fn(step) -> Result[Bool, Error] {
      Ok(
        ports.with_request(journal, () => {
          match step() {
            Ok(value) => value
            Err(issue) => raise issue
          }
        }),
      ) catch {
        issue => Err(issue)
      }
    },
    execution_issue,
    issue => {
      NativeLocalFileEffectModelIssue::Step(
        "LocalOriginalModelSettlementExportUnavailable", issue,
      )
    },
  )
  match settled {
    Ok(_) => ()
    Err(issue) => raise issue
  }
}

///|
/// Wait for the already issued HTTP call, lending it the existing Business
/// scope. Return to the original Read before the shared Effect driver advances.
pub async fn NativeClientMockModelWork::await_cooperative_file_effect_http(
  self : Self,
  operation : NativeLocalStoreOperation,
) -> @local.LocalModelDispatchRefusal? raise NativeLocalFileEffectModelIssue {
  let mut failure = None
  let wait = self.wait_cooperative_model_http(
    operation,
    issue => {
      failure = Some(
        NativeLocalFileEffectModelIssue::Step(
          "LocalOriginalModelTransportUnavailable", issue,
        ),
      )
      @local.Fenced
    },
    issue => {
      failure = Some(NativeLocalFileEffectModelIssue::Store(issue))
      @local.Fenced
    },
  )
  guard wait is Ok(@local.ModelAwaitIo(drive)) else {
    raise failure.unwrap_or(NativeLocalFileEffectModelIssue::WorkUnavailable)
  }
  if operation.enter_business_from_original_read() is Err(issue) {
    raise NativeLocalFileEffectModelIssue::Store(issue)
  }
  let observed = drive()
  let returned = operation.return_business_to_original_read()
  if observed is Err(@local.ModelDispatchRefused(reason)) && returned is Ok(_) {
    return Some(reason)
  }
  if observed is Err(_) {
    raise failure.unwrap_or(NativeLocalFileEffectModelIssue::WorkUnavailable)
  }
  if returned is Err(issue) {
    raise NativeLocalFileEffectModelIssue::Store(issue)
  }
  None
}
