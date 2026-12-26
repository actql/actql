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
  sequence : @execution.GeneratedSequence
  sources : @host.ClientInferComposedSources?
  consumer : @host.ClientModelReadConsumer
  held : NativeLocalEffectModelRead
  plan : @local.ClientInstalledEffectManagedPlan
}

///|
fn NativeLocalFileEffectWork::prepare_effect_model_input_in_request(
  self : Self,
  run : @local.ClientInstalledManagedRun,
  scope : @host.ClientModelReadScope,
  work : NativeClientMockModelWork,
  started_at : String,
  source_completed_at : String,
  completed_at : String,
) -> NativePreparedEffectModelInput raise Error {
  let first = self.first
  let limits = work._retained_limits
  let compiled = first.model_compiled.unwrap_or_else(() => {
    refuse_model_effect_input("LocalOriginalModelInvocationUnavailable")
  })
  if completed_at < source_completed_at {
    refuse_model_effect_input("LocalOriginalModelCaptureClockUnavailable")
  }
  let (base_retained, base_execution) = model_effect_initial_read_extent(
    limits,
    self.acquisition.captured_inputs.length() +
    self.acquisition.catalog_captures.length(),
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
          consumer: None,
          scan: None,
          captures: [],
          identities: [],
          logicals: [],
          observations: [],
          retained: base_retained,
          execution: base_execution,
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
  let sources = if self.acquisition.catalog_captures.is_empty() {
    self.prepare_model_effect_row_sources(
      held, authority, occurrence, started_at, completed_at,
    )
  } else {
    let requirements = self.prepare_model_effect_catalog_sources(
      held, run, plan, completed_at,
    )
    Some(
      @host.admit_client_infer_composed_sources(
        occurrence,
        held.captures,
        held.identities,
        requirements,
        held.logicals,
        held.observations,
        authority,
        started_at,
        completed_at,
      ).unwrap_or_else(() => {
        refuse_model_effect_input("LocalOriginalModelSourcesUnavailable")
      }),
    )
  }
  let sequence = @local.prepared_installed_effect_model_sequence(plan, graph).unwrap_or_else(() => {
      refuse_model_effect_input("LocalOriginalModelSequenceUnavailable")
    },
  )
  // Enter this SAME late Read once. Both source metadata and the actual
  // producer-read vector stay on its grown original extent through input.
  { sequence, sources, consumer, held, plan, }
}

///|
fn NativeLocalFileEffectWork::prepare_model_effect_row_sources(
  self : Self,
  held : NativeLocalEffectModelRead,
  authority : String,
  occurrence : @host.ClientInferOccurrence,
  started_at : String,
  completed_at : String,
) -> @host.ClientInferComposedSources? raise NativeLocalFileEffectModelIssue {
  for index, input in self.acquisition.captured_inputs {
    let source = @rows.row_captured_input_source(input).unwrap_or_else(() => {
      refuse_model_effect_input("LocalOriginalModelSourceUnavailable")
    })
    match self.lookup {
      Some(lookup) => {
        // The keyed path retains its existing identities and backing; do
        // not rescan, reissue or charge those originals to Model startup.
        let original = @host.client_keyed_native_source_evidence(lookup, index).unwrap_or_else(() => {
            refuse_model_effect_input(
              "LocalOriginalModelSourceEvidenceUnavailable",
            )
          },
        )
        held.identities.push(original.identity)
        held.logicals.push(original.logical)
        held.observations.push(original.observation)
      }
      None => self.prepare_model_effect_whole_source(held, index, completed_at)
    }
    held.captures.push(source)
  }
  let keyed = self.lookup.map(lookup => {
    @host.issue_client_keyed_lookup_observation(lookup, authority, completed_at).unwrap_or_else(() => {
        refuse_model_effect_input(
          "LocalOriginalModelKeyedObservationUnavailable",
        )
      },
    )
  })
  let input_originals = []
  for input in self.acquisition.input_originals {
    guard input is WholeEffectInput(original, _) else {
      refuse_model_effect_input("LocalOriginalModelSourcesUnavailable")
    }
    input_originals.push(original)
  }
  if held.captures.is_empty() &&
    !@host.client_infer_occurrence_has_captured_sources(occurrence) {
    None
  } else {
    Some(
      @host.admit_client_infer_composed_whole_sources(
        occurrence,
        held.captures,
        held.identities,
        input_originals,
        held.logicals,
        held.observations,
        authority,
        started_at,
        completed_at,
        keyed~,
      ).unwrap_or_else(() => {
        refuse_model_effect_input("LocalOriginalModelSourcesUnavailable")
      }),
    )
  }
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
) -> Unit raise NativeLocalFileEffectModelIssue {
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
  if observed is Err(_) {
    raise failure.unwrap_or(NativeLocalFileEffectModelIssue::WorkUnavailable)
  }
  if returned is Err(issue) {
    raise NativeLocalFileEffectModelIssue::Store(issue)
  }
}
