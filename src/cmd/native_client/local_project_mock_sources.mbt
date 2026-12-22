///|
fn LocalProjectMockDeclarations::prepare_source_declarations(
  self : Self,
  fund_ordered~ : ((@execution.ExecutionCapacity) -> Bool)? = None,
) -> Result[Unit, LocalProjectMockModelIssue] {
  if self.closing || self.retired {
    return Err(ForeignOriginal)
  }
  if self.model_failure is Some(issue) {
    return Err(issue)
  }
  if self.sources_started {
    return Err(AlreadyPreparing)
  }
  self.sources_started = true
  match
    @local_host.prepare_native_local_mock_project_sources(
      self._retained_connections,
      self._retained_catalog,
      self._retained_data_file,
      self.sources,
      fund_ordered~,
    ) {
    Ok(_) => Ok(())
    Err(failure) => {
      let issue : LocalProjectMockModelIssue = match failure {
        InvalidBindings => Source(@row_host.RowHostIssue::InvalidSpecification)
        SourceProjectionCapacity => Environment
        Declaration(Source(issue)) => Source(issue)
        Declaration(Mapping(issue)) => Mapping(issue)
        Declaration(OverlappingWritableCollections) =>
          OverlappingWritableCollections
      }
      self.model_failure = Some(issue)
      Err(issue)
    }
  }
}
