///|
fn LocalCommandPreparationOriginal::publish_saved_effect_files(
  self : Self,
  capture : @local_host.NativeLocalJournalCapture,
  configuration : LocalCommandConfiguration,
  run : LocalRunInstallation,
  continuation : @local_host.NativeLocalEffectResumeOriginal,
  work : LocalNativeSavedEffectFileWork,
) -> String raise ClientStop {
  native_timing_begin(37)
  defer native_timing_end(37)
  guard self.business is Some(business) &&
    work.child is None &&
    work.reservation is None &&
    !work.response_pending &&
    work.publication is None &&
    self.run_observation is Some(observation) &&
    observation.effect_resume is Some(actual) &&
    physical_equal(actual, continuation) &&
    observation.selected_namespace == Some(run.namespace_id) &&
    observation.store is Some(store) &&
    observation.root_bridge is Some(bridge) &&
    store.matches_original_operation(bridge) &&
    store.retained_data_current() is Ok(_) &&
    self.host is Some(_) &&
    capture.original_host() is Some(host) else {
    stop("LocalSavedEffectPublicationUnavailable")
  }
  let saved : @local_host.NativeFileEffectPublication = {
    members: [],
    bindings: [],
    schemas: [],
    generations: [],
    failed_generation: None,
    output_failure: None,
    pending: None,
    retained_cleanup_failure: None,
    commit_attempted: false,
    committed: None,
  }
  let completed = continuation.publish_completed_file_effect_in_original_read(
    saved,
    original => {
      work.publication = Some(saved)
      () => {
        self.commit_private_file_effect_save(
          configuration, run, continuation, host, observation, store, business, work,
          saved, original,
        )
      }
    },
    issue => self.retain_primary(CommandSavedEffectPublication(Service(issue))),
    local_utc_now,
    observed => business.run_receipt_original = Some(FreshRunReceipt(observed)),
  ) catch {
    @publication.ClientEffectCaptureUnavailable
    | @publication.ClientEffectCaptureRecordUnavailable =>
      stop("LocalCheckpointOriginalUnavailable")
    @local_host.FileEffectSaveCancelled(publisher) => {
      let cancelled = continuation
        .retain_cancelled_file_save_in_original_read(publisher, local_utc_now())
        .map_err(issue => CommandSavedEffectPublication(issue))
        |> command_preparation_result
      return cancelled.wire()
    }
    @local_host.FileEffectCommitFailed(issue) =>
      command_preparation_result(
        Err(CommandSavedEffectPublication(Service(issue))),
      )
    @local_host.FileEffectServiceFailed(issue) =>
      command_preparation_result(Err(CommandSavedEffectPublication(issue)))
    @local_host.FileEffectOutputFailed(issue) => {
      self.retain_primary(CommandSavedEffectOutput(issue))
      stop("LocalSavedEffectResultPersistenceUnavailable")
    }
    @local_host.FileEffectGenerationUnavailable =>
      stop("LocalGenerationUnavailable")
    @local_host.FileEffectResultUnavailable =>
      stop("LocalSavedEffectResultUnavailable")
    @local_host.FileEffectCleanupPending =>
      stop("LocalPublicationCleanupPending")
    @local_host.FileEffectObservationFailed =>
      stop("LocalRunStateNeedsReconciliation")
    @local_host.FileEffectSettlementFailed(issue) => {
      self.retain_primary(CommandSavedEffectPublication(issue))
      stop("LocalPublicationNeedsReconciliation")
    }
    @local_host.FileEffectNeedsReconciliation =>
      stop("LocalPublicationNeedsReconciliation")
    ClientStop(message) => stop(message)
    _ => stop("LocalSavedEffectPublicationUnavailable")
  }
  completed.wire()
}

///|
fn LocalCommandPreparationOriginal::commit_private_file_effect_save(
  self : Self,
  configuration : LocalCommandConfiguration,
  run : LocalRunInstallation,
  continuation : @local_host.NativeLocalEffectResumeOriginal,
  host : @local_host.NativeLocalHostConnection,
  observation : LocalCommandRunObservationOriginal,
  store : @local_store.Store,
  business : LocalCommandBusinessOriginal,
  work : LocalNativeSavedEffectFileWork,
  saved : @local_host.NativeFileEffectPublication,
  original : @local_host.NativeLocalSavedEffectApprovalOriginal,
) -> @local_host.NativeFileEffectPreparedPublication raise {
  // Borrow the same original Store route for the checked publisher.
  let operation = observation.operation
  let materials = original.run_materials()
  let request = materials.request.unwrap_or_else(() => {
    stop("LocalCheckpointOriginalUnavailable")
  })
  let evidence = match
    saved.prepare_file_effect_evidence(original, work.receipts) {
    Ok(value) => value
    Err(Order) => stop("LocalSavedEffectReceiptOrderUnavailable")
    Err(issue) =>
      command_preparation_result(Err(CommandSavedEffectCompletion(issue)))
  }
  let settings = configuration.settings
  let publisher = match
    host.bind_original_run_publisher(
      operation,
      settings.principal,
      settings.connection,
      request,
      materials.run_definition,
      settings.run_file.unwrap_or_else(() => {
        stop("LocalRunInstallationRequired")
      }),
      store,
      journal_operation=Some(observation.operation),
    ) {
    Ok(value) => value
    Err(issue) => {
      self.retain_primary(CommandSavedEffectPublication(Publisher(issue)))
      stop("LocalPublisherAuthorityUnavailable")
    }
  }
  business.publication_publisher = Some(publisher)
  continuation.stage_file_effect_publication_in_original_read(
    publisher,
    original,
    saved,
    evidence,
    run.result_payload_bytes,
    local_utc_now(),
    service => business._retained_publication_service = Some(service),
  )
}

///|
fn LocalCommandPreparationOriginal::close_saved_effect_publication(
  self : Self,
  work : LocalNativeSavedEffectFileWork,
) -> Result[Unit, LocalCommandPreparationIssue] {
  guard work.publication is Some(saved) else { return Ok(()) }
  guard self.business is Some(_) &&
    self.run_observation is Some(observation) &&
    observation.store is Some(store) else {
    return Err(CommandBusinessPublication)
  }
  match saved.close(store) {
    Ok(_) => {
      work.publication = None
      Ok(())
    }
    Err(Pending) => Err(CommandBusinessPublication)
    Err(Store(issue)) => Err(CommandBusinessStore(issue))
  }
}
