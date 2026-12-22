///|
/// Lend the original Store to the Host only after it selects a cancelled Save.
fn LocalCommandBusinessPreparation::cancelled_submission_save_ports(
  self : Self,
  settings : LocalHostSettings,
  library : @local_sqlite.Library,
) -> @local_host.NativeLocalCancelledSaveRecovery[ClientStop] {
  let capture = self.capture
  {
    clock: local_utc_now,
    bind_publisher: (request, definition) => {
      try {
        let run_file = settings.run_file.unwrap_or_else(() => {
          stop("LocalRunInstallationRequired")
        })
        let run = self.configuration.run_installation(
          run_file,
          local_host_result(
            capture.selected_configuration_in_original_read(run_file),
          ),
        )
        let managed = local_host_result(
          capture.managed_root_path_in_original_read(),
        ).unwrap_or_else(() => stop("LocalManagedRootRequired"))
        guard self.original.business is Some(business) &&
          business.operation is Some(operation) else {
          stop("LocalBusinessOriginalUnavailable")
        }
        let store = self.open_store(library, managed, run)
        let publisher = self
          .bind_original_publisher(
            operation, settings, request, definition, store,
          )
          .unwrap_or_else(() => stop("LocalPublisherAuthorityUnavailable"))
        Ok(publisher)
      } catch {
        ClientStop(_) as issue => Err(issue)
      }
    },
    read_error: issue => ClientStop(local_host_issue(issue)),
    save_error: _ => ClientStop("LocalCancellationNeedsReconciliation"),
  }
}

///|
/// The existing reconcile command can settle a cancelled Result save before
/// reading any approval or constructing a dispatch-capable continuation.
fn LocalCommandPreparationOriginal::reconcile_cancelled_effect_save(
  self : Self,
  capture : @local_host.NativeLocalJournalCapture,
  configuration : LocalCommandConfiguration,
  scope : String,
  namespace_id : String,
  definition_cid : String,
) -> String? raise ClientStop {
  let settings = configuration.settings
  let result = capture.recover_cancelled_effect_save_in_original_read(
    settings.principal,
    settings.connection,
    scope,
    definition_cid,
    namespace_id,
    {
      clock: local_utc_now,
      bind_publisher: (request, definition) => {
        try {
          guard self.host is Some(physical) &&
            self.pair is Some(pair) &&
            capture.original_host() is Some(host) &&
            self.run_observation is Some(observation) &&
            settings.run_file is Some(run_file) else {
            stop("LocalCancellationNeedsReconciliation")
          }
          let sqlite = physical
            .borrow_local_host_sqlite(pair)
            .unwrap_or_else(() => stop("LocalCancellationNeedsReconciliation"))
          let store = self.open_captured_reference_store(
            host, capture, configuration, sqlite, namespace_id,
          )
          let publisher = host
            .bind_original_run_publisher(
              observation.operation,
              settings.principal,
              settings.connection,
              request,
              definition,
              run_file,
              store,
              journal_operation=Some(observation.operation),
            )
            .unwrap_or_else(() => stop("LocalPublisherAuthorityUnavailable"))
          Ok(publisher)
        } catch {
          ClientStop(_) as issue => Err(issue)
        }
      },
      read_error: issue => ClientStop(local_host_issue(issue)),
      save_error: _ => ClientStop("LocalCancellationNeedsReconciliation"),
    },
  )
  match result {
    Ok(value) => value.map(saved => saved.wire())
    Err(issue) => raise issue
  }
}
