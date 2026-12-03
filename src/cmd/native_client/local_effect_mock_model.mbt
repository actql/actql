///|
// The installing command preserves the exact selected Graph, Scope and Run.
// Core alone identifies the captured relations and admits their whole-input
// and keyed evidence. No prepared Program, Source or Model is reconstructed.
fn LocalCommandBusinessPreparation::execute_mock_effect_model(
  self : LocalCommandBusinessPreparation,
  installation : LocalRunInstallation,
) -> Unit raise ClientStop {
  guard self.original.business is Some(business) &&
    business.effect_model is Some(state) &&
    business.request_run is Some(run) &&
    business.store is Some(store) &&
    business.model_work.length() == 1 &&
    state.scope is Some(scope) &&
    state.source_started_at is Some(started_at) &&
    state.source_completed_at is Some(source_completed_at) &&
    state.captured_inputs.length() == state.first._retained_sources.length() &&
    state.input_originals.length() == state.captured_inputs.length() &&
    state.model_read is None &&
    state.model_output is None else {
    stop("LocalOriginalModelInvocationUnavailable")
  }
  let first = state.first
  let selected = first._retained_models[0]
  let limits = selected._retained_limits
  let compiled = first.model_compiled.unwrap_or_else(() => {
    stop("LocalOriginalModelInvocationUnavailable")
  })
  let work = business.model_work[0]
  let completed_at = local_utc_now()
  if completed_at < source_completed_at {
    stop("LocalOriginalModelCaptureClockUnavailable")
  }
  state.source_completed_at = Some(completed_at)
  let (
    sequence,
    sources,
    consumer,
    read_retained,
    read_execution,
    provider_inputs,
    installed_plan,
  ) = self.original.with_business_request(self.capture, () => {
    let controls = native_mock_model_read_controls(
      state.captured_inputs.length(),
    ).unwrap_or_else(() => stop("LocalOriginalModelSourceIdentityUnavailable"))
    let base_retained = @execution.checked_preparation_add_product(
      limits.mapping.logical.max_live_value_bytes,
      controls,
      1L,
    ).unwrap_or_else(() => stop("LocalOriginalModelSourceIdentityUnavailable"))
    let base_execution = @execution.checked_preparation_add_product(
      limits.identity.wire.max_bytes.to_int64(),
      controls,
      1L,
    ).unwrap_or_else(() => stop("LocalOriginalModelSourceIdentityUnavailable"))
    let read = @run_host.prepare_client_model_read(
        scope, base_retained, base_execution,
      )
      .map_err(issue => LocalNativeMockSourceIdentityIssue::Read(issue))
      .native_source_identity(self.original)
    let held : LocalNativeMockModelRead = {
      read,
      consumer: None,
      scan: None,
      identities: [],
      logicals: [],
      observations: [],
      roots: [],
      root_work: 0L,
      retained: base_retained,
      execution: base_execution,
    }
    state.model_read = Some(held)
    let consumer = @run_host.claim_client_model_read_preparation(
        read,
        compiled,
        first.definition,
        state.model_graph(),
        base_retained,
        base_execution,
      )
      .map_err(issue => LocalNativeMockSourceIdentityIssue::Read(issue))
      .native_source_identity(self.original)
    held.consumer = Some(consumer)
    let captured_sources = []
    let provider_inputs = []
    let authority = @run_host.client_request_authority_scope_cid(first.request)
    for index, input in state.captured_inputs {
      let source = @row_host.row_captured_input_source(input).unwrap_or_else(() => {
        stop("LocalOriginalModelSourceUnavailable")
      })
      match state.lookup {
        Some(lookup) => {
          // The keyed path retains its existing identities and backing; do
          // not rescan, reissue or charge those originals to Model startup.
          let original = @run_host.client_keyed_native_source_evidence(
            lookup, index,
          ).unwrap_or_else(() => {
            stop("LocalOriginalModelSourceEvidenceUnavailable")
          })
          held.identities.push(original.identity)
          held.logicals.push(original.logical)
          held.observations.push(original.observation)
        }
        None =>
          self.prepare_mock_model_whole_source(state, held, index, completed_at)
      }
      captured_sources.push(source)
    }
    let keyed = state.lookup.map(lookup => {
      @run_host.issue_client_keyed_lookup_observation(
        lookup, authority, completed_at,
      ).unwrap_or_else(() => {
        stop("LocalOriginalModelKeyedObservationUnavailable")
      })
    })
    let input_originals = []
    for input in state.input_originals {
      guard input is WholeEffectInput(original, _) else {
        stop("LocalOriginalModelSourcesUnavailable")
      }
      input_originals.push(original)
    }
    let sources = @run_host.admit_client_infer_composed_whole_sources(
      state.model_graph().occurrence,
      captured_sources,
      held.identities,
      input_originals,
      held.logicals,
      held.observations,
      authority,
      started_at,
      completed_at,
      keyed~,
    ).unwrap_or_else(() => stop("LocalOriginalModelSourcesUnavailable"))
    let plan = @local_values.installed_effect_managed_operation_plan(
      run,
      state._retained_prepared,
      first.request,
    ).unwrap_or_else(() => stop("LocalOriginalModelSequenceUnavailable"))
    let sequence = @local_values.prepared_installed_effect_model_sequence(
      plan,
      state.model_graph(),
    ).unwrap_or_else(() => stop("LocalOriginalModelSequenceUnavailable"))
    // Enter this SAME late Read once. Both source metadata and the actual
    // producer-read vector stay on its grown original extent through input.
    (
      sequence,
      sources,
      consumer,
      held.retained,
      held.execution,
      provider_inputs,
      plan,
    )
  })
  let provider_inputs = if state.lookup is None {
    self.prepare_mock_model_source_results(state, installed_plan, work)
  } else {
    provider_inputs
  }
  let (read_retained, read_execution) = state.model_read
    .map(held => (held.retained, held.execution))
    .unwrap_or((read_retained, read_execution))
  self.original.require_model_step(work.observe_step_in_original_read())
  self.original.with_business_request(self.capture, () => {
    self.original.require_model_step(
      work.open(
        sequence,
        consumer,
        read_retained,
        read_execution,
        // Preserve the original separate Model startup allowance. Source
        // preimages stay on lookup and are not charged again to Model startup.
        limits.mapping.logical.max_live_value_bytes,
        limits.identity.wire.max_bytes.to_int64(),
        sources=Some(sources),
        input_body_read=state.model_read.map(held => held.read),
        inputs=provider_inputs,
        prior_input_work=state.model_read
          .map(held => held.root_work)
          .unwrap_or(0L),
      ),
    )
  })
  self.drive_original_model(work, store, installation, limits.model.max_work, output => {
    state.model_output = Some(output)
  })
}

///|
fn[T] LocalCommandPreparationOriginal::require_model_step(
  self : Self,
  result : Result[T, @local_host.NativeClientMockModelIssue],
) -> T raise ClientStop {
  match result {
    Ok(value) => value
    Err(issue) => {
      self.retain_primary(CommandBusinessModel(issue))
      stop("LocalOriginalModelExecutionUnavailable")
    }
  }
}

///|
// Drive the same Work and preserve the ordering of Request execution, durable
// Entry, the installed provider, and settlement on the original Store.
fn LocalCommandBusinessPreparation::drive_original_model(
  self : Self,
  work : @local_host.NativeClientMockModelWork,
  store : @local_store.Store,
  installation : LocalRunInstallation,
  model_max_work : Int32,
  retain_output : (@execution.CompletedOutput) -> Unit,
) -> Unit raise ClientStop {
  let mut complete = false
  while !complete {
    self.original.require_model_step(work.observe_step_in_original_read())
    let poll = self.original.with_business_request(self.capture, () => {
      match work.advance() {
        Ok(value) => {
          // Keep the SAME output and original work observation before a
          // return/current presentation can fail. No poll is reissued.
          if value is @infer.Complete(output, ..) {
            retain_output(output)
          }
          value
        }
        Err(issue) => {
          self.original.retain_primary(CommandBusinessModel(issue))
          stop("LocalOriginalModelExecutionUnavailable")
        }
      }
    })
    if work.needs_entry_persistence() {
      // The actual outer Read/Journal COMMIT precedes the NEXT Model step.
      // A failed/ambiguous original entry is never retried or inferred saved.
      self.original.require_model_step(work.persist_entry_in_original_read())
    }
    match poll {
      @infer.Settling(_, ..) =>
        self.settle_original_model_step(
          work, store, installation, model_max_work,
        )
      @infer.Complete(_, ..) => complete = true
      @infer.AwaitIo(..) => self.drive_original_model_io(work, store)
      @infer.Continue(..) | @infer.Waiting(..) => ()
      @infer.Failed(issue, ..) => {
        self.original.retain_primary(
          CommandBusinessModel(@local_host.Model(issue)),
        )
        stop("LocalOriginalModelExecutionUnavailable")
      }
      @infer.Stopped(..) => stop("LocalOriginalModelExecutionStopped")
    }
  }
}

///|
// One durable settlement shared by the standalone Model loop and its
// configured Local task boundary. The existing Store and Journal ACKs
// must both precede the next Core step.
fn LocalCommandBusinessPreparation::settle_original_model_step(
  self : Self,
  work : @local_host.NativeClientMockModelWork,
  store : @local_store.Store,
  installation : LocalRunInstallation,
  model_max_work : Int32,
) -> Unit raise ClientStop {
  self.original.require_model_step(
    work.fund_settlement_export_in_original_read(),
  )
  self.original.with_business_request(self.capture, () => {
    self.original.require_model_step(
      work.prepare_settlement_export(
        @model.model_call_settlement_export_limits(
          native_mock_effect_record_bytes(installation),
          model_max_work,
        ),
      ),
    )
  })
  let mut exported = false
  while !exported {
    exported = self.original.with_business_request(self.capture, () => {
      match work.advance_settlement_export() {
        Ok(value) => value
        Err(issue) => {
          self.original.retain_primary(CommandBusinessModel(issue))
          stop("LocalOriginalModelSettlementExportUnavailable")
        }
      }
    })
  }
  self.original.require_model_step(
    work.persist_settlement_evidence_in_original_read(store),
  )
  self.original.require_model_step(work.commit_settlement_in_original_read())
  self.original.with_business_request(self.capture, () => {
    self.original.require_model_step(work.acknowledge_saved_settlement())
  })
}

///|
fn LocalCommandBusinessPreparation::drive_original_model_io(
  self : Self,
  work : @local_host.NativeClientMockModelWork,
  store : @local_store.Store,
  require_call~ : Bool = false,
) -> Unit raise ClientStop {
  let entered = match work.entered_model_http_call(self.original.runtime) {
    Ok(value) => value
    Err(issue) => {
      self.original.retain_primary(CommandBusinessModel(issue))
      stop("LocalOriginalModelTransportUnavailable")
    }
  }
  guard entered is Some(call) else {
    if require_call {
      stop("LocalOriginalModelTransportUnavailable")
    }
    return
  }
  match work.drive_http_in_original_read(call) {
    Ok(false) => return
    Ok(true) => ()
    Err(issue) => {
      self.original.retain_primary(CommandBusinessModel(issue))
      stop("LocalOriginalModelTransportUnavailable")
    }
  }
  let raw = match work.prepare_http_raw_in_original_read(call, store) {
    Ok(value) => value
    Err(issue) => {
      self.original.retain_primary(CommandBusinessModel(issue))
      stop("LocalOriginalModelRawUnavailable")
    }
  }
  // The Call already retains this child even after a failed Store scope
  // return. Neither this step nor later cleanup reacquires it.
  self.original.require_model_step(
    work.save_http_raw_in_original_read(call, raw),
  )
}

///|
// Continue from the SAME completed physical Model. The original output use
// outlives all captured Effect consumers; neither Saved restoration nor the
// fresh-provider entrance can substitute for this already completed Work.
fn LocalCommandBusinessPreparation::retain_mock_effect_host(
  self : LocalCommandBusinessPreparation,
  bound : @run_host.PreparedClientEffectRun,
) -> Unit raise ClientStop {
  guard self.original.business is Some(business) &&
    business.effect_model is Some(state) &&
    business.request_run is Some(run) &&
    business.model_work.length() == 1 &&
    state.model_output is Some(_) &&
    state.model_use is None &&
    state.effect_host is None &&
    state.effect_capture is None else {
    stop("LocalOriginalEffectContinuationUnavailable")
  }
  self.original.with_business_request(self.capture, () => {
    let active = business.model_work[0]
      .borrow_opened_original_model()
      .unwrap_or_else(() => stop("LocalOriginalEffectContinuationUnavailable"))
    let held = @infer.acquire_output(active).unwrap_or_else(() => {
      stop("LocalOriginalEffectContinuationUnavailable")
    })
    // Retain BEFORE any input currentness/configuration callback can fail.
    state.model_use = Some(held)
    let (output, completed) = @infer.borrow_original_live_host_output(
      held,
      state.first.model_compiled.unwrap(),
      state.first.definition,
      state.model_graph(),
    ).unwrap_or_else(() => stop("LocalOriginalEffectContinuationUnavailable"))
    state.model_output = Some(output)
    let sources = state.captured_inputs.map(input => {
      @row_host.row_captured_input_source(input).unwrap_or_else(() => {
        stop("LocalOriginalEffectContinuationUnavailable")
      })
    })
    let (host, captured, _) = @local_values.open_installed_effect_retained_model_host(
        run,
        bound,
        sources,
        state.first.model_compiled.unwrap(),
        state.first.definition,
        state.model_graph(),
        output,
        completed,
        source_results=state.model_read
          .map(held => {
            held.roots.map(root => {
              (root.task, root.sequence, root.bindings, root.completed.unwrap())
            })
          })
          .unwrap_or([]),
      )
      .unwrap_or_else(() => stop("LocalOriginalEffectContinuationUnavailable"))
      .unwrap_or_else(() => stop("LocalOriginalEffectContinuationUnavailable"))
    // The installed parent also retains partially constructed captured tasks.
    // These are borrowed aliases, not another execution/cleanup Owner.
    state.effect_capture = Some(captured)
    state.effect_host = Some(host)
    // Opening the configured Host retains the completed Model boundary; it
    // does not execute the remaining checked WHERE/Result tasks. Drive only
    // this original Host's existing ready-task dispatcher before Result pins.
    // An absent next task is not a success/availability acknowledgement:
    // pin_captured_effect_sources still checks its actual original outputs.
    match
      @local_values.execute_retained_effect_local_tasks_guarded(
        host,
        captured,
        256,
        100000,
        () => {
          @infer.output(held) is Some(_) &&
          @local_values.check_installed_effect_managed_run(
            run,
            state._retained_prepared,
            state.first.request,
          )
          is Ok(_)
        },
        // Full parent currentness stays at dispatch/callback-return boundaries.
        // Quantum polling keeps only the original Model output-use lifetime.
        require_live=Some(() => @infer.output(held) is Some(_)),
      ) {
      Ok(value) => state.suffix = Some(value)
      Err(failure) => {
        // Keep pending task/transfer cleanup BEFORE throwing the original
        // typed failure. Cleanup may not discard the retained Model borrow.
        state.suffix_failure = Some(failure)
        self.original.retain_primary(
          CommandBusinessEffectProposals(
            HostExecution(
              @local_values.local_values_execution_failure_issue(failure),
            ),
          ),
        )
        stop("LocalOriginalEffectProposalsUnavailable")
      }
    }
  })
}

///|
fn LocalCommandBusinessPreparation::prepare_mock_effect_observation(
  self : Self,
) -> Unit raise ClientStop {
  guard self.original.business is Some(business) &&
    business.effect_model is Some(state) &&
    state.model_output is Some(_) &&
    business.model_work.length() == 1 else {
    stop("LocalOriginalModelObservationUnavailable")
  }
  let work = business.model_work[0]
  self.original.with_business_request(self.capture, () => {
    match work.prepare_observation() {
      Err(issue) => {
        self.original.retain_primary(CommandBusinessModel(issue))
        stop("LocalOriginalModelObservationUnavailable")
      }
      Ok(_) => ()
    }
  })
  let mut complete = false
  while !complete {
    complete = self.original.with_business_request(self.capture, () => {
      match work.advance_observation() {
        Err(issue) => {
          self.original.retain_primary(CommandBusinessModel(issue))
          stop("LocalOriginalModelObservationUnavailable")
        }
        Ok(value) => {
          if value && work.observation_original() is None {
            stop("LocalOriginalModelObservationUnavailable")
          }
          value
        }
      }
    })
  }
}

///|
/// The same Native Work converts its complete raw outcomes after durable
/// Model settlement and retains the original issuer. The final Result/suffix
/// cannot stand in for this observation; no Model or Source is redispatched.
fn LocalCommandBusinessPreparation::prepare_mock_effect_local_observation(
  self : Self,
) -> Unit raise ClientStop {
  guard self.original.business is Some(business) &&
    business.effect_model is Some(state) &&
    state.effect_capture is Some(_) &&
    state._retained_local_model_observation is None &&
    business.model_work.length() == 1 &&
    business.model_work[0].observation_original() is Some(_) else {
    stop("LocalOriginalModelLocalObservationUnavailable")
  }
  let work = business.model_work[0]
  self.original.with_business_request(self.capture, () => {
    match work.prepare_local_observation() {
      Err(issue) => {
        self.original.retain_primary(CommandBusinessModel(issue))
        stop("LocalOriginalModelLocalObservationUnavailable")
      }
      Ok(_) => ()
    }
  })
  let mut complete = false
  while !complete {
    complete = self.original.with_business_request(self.capture, () => {
      match work.advance_local_observation() {
        Err(issue) => {
          self.original.retain_primary(CommandBusinessModel(issue))
          stop("LocalOriginalModelLocalObservationUnavailable")
        }
        Ok(done) => {
          if done {
            state._retained_local_model_observation = Some(
              work
              .local_observation_original()
              .unwrap_or_else(() => {
                stop("LocalOriginalModelLocalObservationUnavailable")
              }),
            )
            state._retained_local_model_dependencies = Some(
              work
              .local_observation_dependency_originals()
              .unwrap_or_else(() => {
                stop("LocalOriginalModelLocalObservationUnavailable")
              }),
            )
          }
          done
        }
      }
    })
  }
}
