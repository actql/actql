///|
type LocalNativeMockEffectProposalIssue = @local_host.NativeLocalEffectProposalIssue

///|
type LocalNativeMockEffectPlan = @local_host.NativeLocalFileEffectWork

///|
fn LocalCommandBusinessPreparation::select_registered_effect_inputs(
  self : Self,
  prepared : @run_host.PreparedClientEffectComputation,
) -> Result[
  @local_host.NativeRegisteredEffectInputs,
  @local_host.NativeLocalEffectPreparationIssue,
] raise ClientStop {
  guard self.original.runtime is Some(runtime) else {
    stop("LocalOriginalEffectPlanUnavailable")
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
  let selection = match
    @local_host.select_native_local_registered_effect_inputs(runtime, prepared) {
    Ok(value) => value
    Err(issue) => return Err(SourceSelection(issue))
  }
  Ok(
    self.original.with_business_request(self.capture, () => {
      self.original.require_effect_sources(
        selection.bind_readers(readers, self.installed_contracts),
      )
    }),
  )
}
