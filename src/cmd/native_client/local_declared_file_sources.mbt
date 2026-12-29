///|
// Build declarations from the exact operator member retained by adoption.
// Prepared providers hold locators only. Source Work owns payload access,
// dispatch authorization and cleanup on the eventual checked Request.
fn LocalCommandPreparationOriginal::prepare_declared_file_sources(
  self : Self,
  configuration : LocalCommandConfiguration,
  capture : @local_host.NativeLocalJournalCapture,
) -> Unit raise ClientStop {
  guard configuration.sources.declared_file() is Some(_) else { return }
  guard !self.closing &&
    !self.closed &&
    self.primary is None &&
    self.file.declared_sources() is None &&
    self.journal is Some(journal) &&
    physical_equal(journal, capture) &&
    self.journal_read_open &&
    configuration.declared_file_source_current(capture) else {
    stop("LocalDeclaredFileSourceOriginalUnavailable")
  }
  if self.project.bind(project => project.mock_declarations) is Some(project) {
    guard configuration.sources.configuration_file(
        configuration.configuration_name,
      )
      is Some(original) else {
      stop("LocalDeclaredFileSourceOriginalUnavailable")
    }
    let (connections, catalog, data_file) = original.material
    // The adopted configuration retains the same declaration used by the
    // Project's Effect work. Reuse its existing owner for this invocation.
    guard original.name == configuration.configuration_name &&
      project._retained_connections.original_wire() ==
      connections.original_wire() &&
      project._retained_catalog.original_wire() == catalog.original_wire() &&
      project._retained_data_file == data_file else {
      stop("LocalDeclaredFileSourceOriginalUnavailable")
    }
    return
  }
  let mut funding_failure = None
  let prepared = self.file.prepare_installed_declarations(
    capture,
    configuration.sources,
    configuration.settings.principal,
    (retained, working) => {
      try {
        local_host_metadata_prepare(retained, working)
        true
      } catch {
        ClientStop(_) as issue => {
          funding_failure = Some(issue)
          false
        }
      }
    },
    effect_runtime=self.runtime,
  )
  match prepared {
    Ok(_) => ()
    Err(Funding) if funding_failure is Some(issue) => raise issue
    Err(issue) => local_command_file_preparation_failure(self, issue)
  }
}
