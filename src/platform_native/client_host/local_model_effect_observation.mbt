///|
/// Borrow the original Direct receipt already held by a Model or the
/// completed Source inventory. Dependency emission uses this same selection.
fn NativeLocalFileEffectWork::completed_model_source_receipt(
  self : Self,
  slot : Int32,
) -> @host.ClientInferSourceReceipt? {
  for read in self.model_reads {
    if read.receipts.get(slot) is Some(receipt) {
      return Some(receipt)
    }
  }
  self
  .owned_source_evidence()
  .bind(evidence => evidence.content_source_receipt(self._retained_plan, slot))
}

///|
fn NativeLocalFileEffectWork::completed_model_source_lookup(
  self : Self,
  run : @local.ClientInstalledManagedRun,
  address : @strategy_view.SourceOccurrenceAddress,
  scope : String,
  completed : String,
) -> (@host.ClientKeyedLookupObservation, String)? raise NativeLocalDirectFileEffectIssue {
  for source in self.model_lookups {
    if @strategy_view.checked_source_occurrence_address(
        @host.client_keyed_acquisition_check(source.keyed),
      ) ==
      Some(address) {
      return source.holding.val.bind(lookup => {
        borrow_completed_native_model_lookup(lookup, scope)
      })
    }
  }
  self
  .content_source_lookup(run, Some(address))
  .bind(observed => {
    @host.client_keyed_lookup_observation_originals(observed).map(_ => {
      (observed, content_source_completed_at(completed, Some(observed)))
    })
  })
}

///|
/// Read the full committed inventory only while the original HostRead is
/// entered. The Request borrows the retained receipts after the snapshot returns.
fn verify_effect_model_source_receipts_in_original_read(
  work : NativeClientMockModelWork,
  graph : @strategy_view.CheckedDAG,
  count : Int32,
) -> Unit raise Error {
  let required = terminal_model_source_receipt_requirements(graph)
  guard required.length() == count else {
    raise NativeLocalFileEffectModelIssue::Step(
      "LocalOriginalModelObservationUnavailable",
      NativeClientMockModelIssue::Start(FileWorkSourceBinding),
    )
  }
  match
    work.capture.with_original_journal_queries((host, queries) => {
      let reads = queries.access()
      queries.with_original_journal_snapshot(reads, () => {
        guard host.journal.retained(work.request, reads=Some(reads))
          is Ok(Some(record)) &&
          @publication.publication_contract_identity(record.definition) ==
          @publication.publication_contract_identity(work.definition) &&
          !record.cancellation_requested() else {
          return Err(Journal(CustodyLost))
        }
        work
        .verify_original_source_receipts(record, required)
        .map_err(issue => Journal(issue))
      })
    }) {
    Ok(_) => ()
    Err(issue) => raise NativeLocalDirectFileEffectIssue::Journal(issue)
  }
}

///|
fn NativeLocalFileEffectWork::completed_effect_model_observation_sources(
  self : Self,
  run : @local.ClientInstalledManagedRun,
  graph : @strategy_view.CheckedDAG,
  count : Int32,
  started : String,
  completed : String,
) -> Result[
  Array[@publication.ModelSourceObservation],
  NativeClientSourceWorkIssue,
] raise NativeLocalDirectFileEffectIssue {
  let scope = @host.client_request_authority_scope_cid(self.first.request)
  let mut refusal = None
  let sources = complete_native_model_observation_sources(
    graph,
    count,
    scope,
    started,
    completed,
    slot => self.completed_model_source_receipt(slot),
    fn(address) {
      self.completed_model_source_lookup(run, address, scope, completed) catch {
        issue => {
          refusal = Some(issue)
          None
        }
      }
    },
  )
  if refusal is Some(issue) {
    raise issue
  }
  sources
}

///|
fn[ScopeIssue] NativeLocalFileEffectWork::prepare_effect_model_observation(
  self : Self,
  journal : NativeLocalJournalCapture,
  operation : NativeLocalStoreOperation,
  store : @publication_store.Store,
  run : @local.ClientInstalledManagedRun,
  work : NativeClientMockModelWork,
  works : Array[NativeClientMockModelWork],
  plans : Array[@host.ClientInferPlanGraph],
  ports : NativeLocalFileEffectPorts[ScopeIssue],
  generations~ : Array[@host.ClientSerializationGeneration],
  sources : (@strategy_view.CheckedDAG, Int32, String),
) -> Unit raise Error {
  guard physical_equal(operation.receiver.capture, journal) &&
    physical_equal(work.capture, journal) &&
    operation.sqlite_original() is Ok(original) &&
    store.matches_original_operation(original) else {
    raise NativeLocalFileEffectModelIssue::Step(
      "LocalOriginalModelObservationUnavailable",
      ForeignOriginal,
    )
  }
  let (graph, source_count, started) = sources
  verify_effect_model_source_receipts_in_original_read(
    work, graph, source_count,
  )
  ports.with_request(journal, () => {
    let completed = (ports.clock)()
    let occurrences = match
      @local.prepared_installed_effect_source_occurrences(
        self._retained_plan,
        self._retained_prepared,
        self.first.request,
      ) {
      Ok(value) => value
      Err(issue) =>
        raise NativeLocalDirectFileEffectIssue::Evidence(Installed(issue))
    }
    if occurrences is Some(occurrences) {
      let direct_count = @host.client_direct_acquisition_occurrence_count(
        occurrences,
      )
      guard self.acquisition.direct_receipts.length() == direct_count else {
        raise NativeLocalDirectFileEffectIssue::Evidence(Coverage)
      }
      if direct_count > 0 {
        guard self.effect_capture is Some(captured) else {
          raise NativeLocalFileEffectModelIssue::WorkUnavailable
        }
        self.retain_effect_unit_source_receipts(
          run,
          captured,
          occurrences,
          @strategy.host_task_steps(0, direct_count),
          direct_count,
          completed,
        )
        |> ignore
      }
    }
    let completed_sources = match
      self.completed_effect_model_observation_sources(
        run, graph, source_count, started, completed,
      ) {
      Ok(value) => value
      Err(issue) =>
        raise NativeLocalFileEffectModelIssue::Step(
          "LocalOriginalModelObservationUnavailable",
          NativeClientMockModelIssue::Start(issue),
        )
    }
    match
      work.prepare_owned_model_run_observation(
        works,
        plans,
        effect_group=true,
        effect_store=Some(store),
        generations~,
        completed_sources~,
      ) {
      Err(issue) =>
        raise NativeLocalFileEffectModelIssue::Step(
          "LocalOriginalModelObservationUnavailable", issue,
        )
      Ok(_) => ()
    }
  })
  let mut complete = false
  while !complete {
    complete = ports.with_request(journal, () => {
      match work.advance_observation() {
        Err(issue) =>
          raise NativeLocalFileEffectModelIssue::Step(
            "LocalOriginalModelObservationUnavailable", issue,
          )
        Ok(value) => {
          if value && work.observation_original() is None {
            refuse_model_effect_input(
              "LocalOriginalModelObservationUnavailable",
            )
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
fn[ScopeIssue] finish_local_effect_model_observation(
  journal : NativeLocalJournalCapture,
  work : NativeClientMockModelWork,
  ports : NativeLocalFileEffectPorts[ScopeIssue],
) -> Unit raise Error {
  ports.with_request(journal, () => {
    match work.prepare_local_observation() {
      Err(issue) =>
        raise NativeLocalFileEffectModelIssue::Step(
          "LocalOriginalModelLocalObservationUnavailable", issue,
        )
      Ok(_) => ()
    }
  })
  let mut complete = false
  while !complete {
    complete = ports.with_request(journal, () => {
      match work.advance_local_observation() {
        Err(issue) =>
          raise NativeLocalFileEffectModelIssue::Step(
            "LocalOriginalModelLocalObservationUnavailable", issue,
          )
        Ok(done) => done
      }
    })
  }
}

///|
/// Fill the observations from the same Run issuer. Reuse any retained
/// preconsumer receipt, with its own Work and output use.
fn[ScopeIssue] NativeLocalFileEffectWork::collect_local_effect_model_unit_observations(
  self : Self,
  journal : NativeLocalJournalCapture,
  observation_owner : NativeClientMockModelWork,
  work : NativeClientMockModelWork,
  models : Array[NativeClientMockModelWork],
  ports : NativeLocalFileEffectPorts[ScopeIssue],
) -> Array[@infer.LocalModelObservation] raise Error {
  guard observation_owner.observation is Some(issuer) &&
    self._retained_local_model_observations.is_empty() else {
    refuse_model_effect_input("LocalOriginalModelLocalObservationUnavailable")
  }
  let (_, unit, _) = @host.client_infer_plan_graph_coordinates(work.graph)
  let wire = work._retained_limits.identity.wire
  let preconsumer = self
    .retained_model_source_unit(unit)
    .bind(held => {
      match held.original {
        Some(CompletedModel(original, _)) => Some(original)
        _ => None
      }
    })
  let values = []
  let report = ports.report_proposal
  for original in models {
    let (_, actual_unit, _) = @host.client_infer_plan_graph_coordinates(
      original.graph,
    )
    if actual_unit != unit {
      continue
    }
    if original.local_observation is None {
      let is_owner = physical_equal(original, work)
      let original_output = if is_owner {
        self.model_use
      } else {
        original.managed_task_output
      }
      let output = original_output.require_original_effect_model_source_input()
      if preconsumer is Some(before) {
        ports.with_request(journal, () => {
          guard @infer.original_local_model_observation_from_unit(
              before, output, issuer,
            )
            is Some(observation) else {
            refuse_model_effect_input(
              "LocalOriginalModelLocalObservationUnavailable",
            )
          }
          original.local_observation = Some(observation)
        })
      } else if physical_equal(original, observation_owner) && is_owner {
        finish_local_effect_model_observation(journal, work, ports)
      } else {
        if original.local_receipt is None {
          ports.with_request(journal, () => {
            original.start_effect_model_unit_receipt(output, report)
          })
          while !ports.with_request(journal, () => {
                  original.advance_effect_model_unit_receipt(
                    output,
                    wire.max_bytes,
                    report,
                  )
                }) {
            ()
          }
        }
        ports.with_request(journal, () => {
          let receipt = original.local_receipt.require_original_effect_model_source_input()
          guard @infer.issue_original_local_model_observation_from_scope(
              output, issuer, receipt,
            )
            is Some(observation) else {
            refuse_model_effect_input(
              "LocalOriginalModelLocalObservationUnavailable",
            )
          }
          original.local_observation = Some(observation)
        })
      }
    }
    guard original.local_observation is Some(value) &&
      original.local_observation_original() is Some(body) &&
      original.local_observation_dependency_originals() is Some(dependencies) else {
      refuse_model_effect_input("LocalOriginalModelLocalObservationUnavailable")
    }
    self._retained_local_model_observations.push((body, dependencies))
    values.push(value)
  }
  values
}
