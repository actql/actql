///|
// Build declarations from the exact operator member retained by adoption.
// Prepared providers hold locators only. Source Work owns payload access,
// dispatch authorization and cleanup on the eventual checked Request.
fn LocalCommandPreparationOriginal::prepare_declared_file_sources(
  self : Self,
  configuration : LocalCommandConfiguration,
  capture : @local_host.NativeLocalJournalCapture,
) -> Unit raise ClientStop {
  guard configuration.declared_file_source is Some(original) else { return }
  guard !self.closing &&
    !self.closed &&
    self.primary is None &&
    self.declared_file_sources is None &&
    self.journal is Some(journal) &&
    physical_equal(journal, capture) &&
    self.journal_read_open &&
    !(self.project is Some(project) && project.mock_declarations is Some(_)) &&
    configuration.settings.source_file == Some(original.name) else {
    stop("LocalDeclaredFileSourceOriginalUnavailable")
  }
  let mut funding_failure = None
  let prepared = capture.prepare_declared_file_sources(
    original,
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
  )
  match prepared {
    Ok(sources) => self.declared_file_sources = Some(sources)
    Err(Funding) if funding_failure is Some(issue) => raise issue
    Err(issue) => local_command_file_preparation_failure(self, issue)
  }
}
