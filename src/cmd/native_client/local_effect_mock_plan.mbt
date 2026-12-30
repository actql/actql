///|
type LocalNativeMockEffectProposalIssue = @local_host.NativeLocalEffectProposalIssue

///|
type LocalNativeMockEffectPlan = @local_host.NativeLocalFileEffectWork

///|
fn LocalCommandBusinessPreparation::select_effect_inputs(
  self : Self,
  prepared : @run_host.PreparedClientEffectComputation,
) -> Result[
  @local_host.NativeRegisteredEffectInputs,
  @local_host.NativeLocalEffectPreparationIssue,
] raise ClientStop {
  let acquisitions = match
    @local_host.select_native_local_registered_effect_inputs(prepared) {
    Ok(NoAcquisitions(inputs)) => return Ok(inputs)
    Ok(Acquisitions(acquisitions)) => acquisitions
    Err(issue) => return Err(SourceSelection(issue))
  }
  guard self.original.runtime is Some(runtime) else { return Err(Runtime) }
  let protocols = match acquisitions.query_protocols_in_original_read(runtime) {
    Ok(value) => value
    Err(issue) => return Err(SourceSelection(issue))
  }
  let site = self.site
  let declarations = match self.original.file.declared_sources() {
    Some(_) as declared => declared
    None =>
      self.original.project
      .bind(project => project.mock_declarations)
      .bind(original => original.active_source_declarations())
  }
  let readers = self.original.file.request_source_readers(
    Some((self.configuration.sources, self.capture)),
    site,
    declarations~,
  )
  self.original.with_business_request(self.capture, () => {
    acquisitions
    .bind_readers(readers, protocols, self.installed_contracts)
    .map_err(issue => SourceBinding(issue))
  })
}
