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
fn[ScopeIssue] NativeLocalFileEffectWork::open_captured_model_in_original_read(
  self : Self,
  journal : NativeLocalJournalCapture,
  run : @local.ClientInstalledManagedRun,
  scope : @host.ClientModelReadScope,
  work : NativeClientMockModelWork,
  started_at : String,
  source_completed_at : String,
  ports : NativeLocalFileEffectPorts[ScopeIssue],
) -> Int32 raise Error {
  let first = self.first
  let selected = first._retained_models[0]
  let limits = selected._retained_limits
  let compiled = first.model_compiled.unwrap_or_else(() => {
    refuse_model_effect_input("LocalOriginalModelInvocationUnavailable")
  })
  let completed_at = (ports.clock)()
  if completed_at < source_completed_at {
    refuse_model_effect_input("LocalOriginalModelCaptureClockUnavailable")
  }
  let (sequence, sources, consumer, held, installed_plan) = ports.with_request(
    journal,
    () => {
      let controls = model_effect_read_controls(
        self.acquisition.captured_inputs.length() +
        self.acquisition.catalog_captures.length(),
      ).unwrap_or_else(() => {
        refuse_model_effect_input("LocalOriginalModelSourceIdentityUnavailable")
      })
      let base_retained = @execution.checked_preparation_add_product(
        limits.mapping.logical.max_live_value_bytes,
        controls,
        1L,
      ).unwrap_or_else(() => {
        refuse_model_effect_input("LocalOriginalModelSourceIdentityUnavailable")
      })
      let base_execution = @execution.checked_preparation_add_product(
        limits.identity.wire.max_bytes.to_int64(),
        controls,
        1L,
      ).unwrap_or_else(() => {
        refuse_model_effect_input("LocalOriginalModelSourceIdentityUnavailable")
      })
      let read = @host.prepare_client_model_read(
          scope, base_retained, base_execution,
        )
        .map_err(issue => NativeLocalEffectSourceIdentityIssue::Read(issue))
        .require_model_effect_source_identity()
      let held : NativeLocalEffectModelRead = {
        read,
        consumer: None,
        scan: None,
        captures: [],
        identities: [],
        logicals: [],
        observations: [],
        roots: [],
        root_work: 0L,
        retained: base_retained,
        execution: base_execution,
      }
      self.model_read = Some(held)
      let consumer = @host.claim_client_model_read_preparation(
          read,
          compiled,
          first.definition,
          self.model_graph(),
          base_retained,
          base_execution,
        )
        .map_err(issue => NativeLocalEffectSourceIdentityIssue::Read(issue))
        .require_model_effect_source_identity()
      held.consumer = Some(consumer)
      let plan = @local.installed_effect_managed_operation_plan(
        run,
        self._retained_prepared,
        first.request,
      ).unwrap_or_else(() => {
        refuse_model_effect_input("LocalOriginalModelSequenceUnavailable")
      })
      let authority = @host.client_request_authority_scope_cid(first.request)
      let occurrence = self.model_graph().occurrence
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
      let sequence = @local.prepared_installed_effect_model_sequence(
        plan,
        self.model_graph(),
      ).unwrap_or_else(() => {
        refuse_model_effect_input("LocalOriginalModelSequenceUnavailable")
      })
      // Enter this SAME late Read once. Both source metadata and the actual
      // producer-read vector stay on its grown original extent through input.
      (sequence, sources, consumer, held, plan)
    },
  )
  let provider_inputs = if self.lookup is None {
    self.prepare_model_effect_source_results(
      journal, held, installed_plan, work, ports,
    )
  } else {
    []
  }
  require_model_effect_step(work.observe_step_in_original_read())
  ports.with_request(journal, () => {
    require_model_effect_step(
      work.open(
        sequence,
        consumer,
        held.retained,
        held.execution,
        // Preserve the original separate Model startup allowance. Source
        // preimages stay on lookup and are not charged again to Model startup.
        limits.mapping.logical.max_live_value_bytes,
        limits.identity.wire.max_bytes.to_int64(),
        sources~,
        input_body_read=Some(held.read),
        inputs=provider_inputs,
        prior_input_work=held.root_work,
      ),
    )
  })
  limits.model.max_work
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
/// Advance the accepted Model while the same Request owns each physical turn.
/// The transport receiver runs outside that turn, after any durable Entry.
async fn[ScopeIssue] NativeClientMockModelWork::drive_file_effect_in_original_read(
  self : Self,
  journal : NativeLocalJournalCapture,
  store : @publication_store.Store,
  record_bytes : Int32,
  model_max_work : Int32,
  ports : NativeLocalFileEffectPorts[ScopeIssue],
  await_io : async (NativeClientMockModelWork, @publication_store.Store) -> Unit raise Error,
) -> Unit raise Error {
  let execution_issue : (NativeClientMockModelIssue) -> Error = issue => {
    NativeLocalFileEffectModelIssue::Step(
      "LocalOriginalModelExecutionUnavailable", issue,
    )
  }
  let settlement_limits = @model.model_call_settlement_export_limits(
    record_bytes, model_max_work,
  )
  fn advance() -> Result[NativeOriginalModelProgress, Error] {
    let poll = ports.with_request(journal, () => {
      require_model_effect_step(self.advance())
    }) catch {
      issue => return Err(issue)
    }
    match poll {
      @infer.Settling(_, ..) => Ok(ModelSettling)
      @infer.Complete(_, ..) => Ok(ModelComplete)
      @infer.AwaitIo(..) => Ok(ModelAwaitIo)
      @infer.Continue(..) => Ok(ModelContinue)
      @infer.Waiting(..) => Ok(ModelWaiting)
      @infer.Failed(issue, ..) => Err(execution_issue(Model(issue)))
      @infer.Stopped(..) =>
        Err(
          NativeLocalFileEffectModelIssue::Input(
            "LocalOriginalModelExecutionStopped",
          ),
        )
    }
  }
  fn settle() -> Result[Unit, Error] {
    self.settle_original_model_step(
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
  }
  while true {
    match
      self.advance_original_model_step(
        step => step().map_err(execution_issue),
        advance,
        settle,
      ) {
      Ok(ModelComplete) => return
      Ok(ModelAwaitIo) => await_io(self, store)
      Ok(ModelContinue | ModelWaiting | ModelSettling) => ()
      Err(issue) => raise issue
    }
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
