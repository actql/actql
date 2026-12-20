///|
fn LocalCommandBusinessPreparation::execute_mock_effect_model(
  self : Self,
  installation : LocalRunInstallation,
  work : @local_host.NativeClientMockModelWork,
  max_work : Int32,
) -> Unit raise ClientStop {
  guard self.original.business
    is Some({ effect_model: Some(state), store: Some(store), .. }) else {
    stop("LocalOriginalModelInvocationUnavailable")
  }
  self.drive_original_model(work, store, installation, max_work, output => {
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
  let settle = work.settle_original_model_step(
    store,
    @model.model_call_settlement_export_limits(
      native_mock_effect_record_bytes(installation),
      model_max_work,
    ),
    step => {
      Ok(
        self.original.with_business_request(self.capture, () => {
          match step() {
            Ok(value) => value
            Err(message) => stop(message)
          }
        }),
      ) catch {
        ClientStop(message) => Err(message)
      }
    },
    issue => {
      self.original.retain_primary(CommandBusinessModel(issue))
      "LocalOriginalModelExecutionUnavailable"
    },
    issue => {
      self.original.retain_primary(CommandBusinessModel(issue))
      "LocalOriginalModelSettlementExportUnavailable"
    },
  )
  if settle is Err(message) {
    stop(message)
  }
}

///|
fn LocalCommandBusinessPreparation::drive_original_model_io(
  self : Self,
  work : @local_host.NativeClientMockModelWork,
  store : @local_store.Store,
  require_call~ : Bool = false,
) -> Unit raise ClientStop {
  let transport_unavailable = "LocalOriginalModelTransportUnavailable"
  let result = work.drive_native_model_http_step(
    self.original.runtime,
    store,
    issue => {
      self.original.retain_primary(CommandBusinessModel(issue))
      transport_unavailable
    },
    issue => {
      self.original.retain_primary(CommandBusinessModel(issue))
      "LocalOriginalModelRawUnavailable"
    },
    issue => {
      self.original.retain_primary(CommandBusinessModel(issue))
      "LocalOriginalModelExecutionUnavailable"
    },
    missing_call=if require_call {
      Some(() => transport_unavailable)
    } else {
      None
    },
  )
  if result is Err(message) {
    stop(message)
  }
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
    let sources = state.acquisition.captured_inputs.map(input => {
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
      state.first.drive_file_effect_tasks(run, host, captured, () => {
        @infer.output(held) is Some(_)
      }) {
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
