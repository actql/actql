///|
type LocalProjectMockEffectSourceInput = @local_host.LocalProjectMockEffectSourceInput

///|
fn LocalProjectMockDeclarations::prepare_effect_sources(
  self : Self,
  prepared : @run_host.PreparedClientEffectComputation,
  occurrences : @run_host.ClientDirectAcquisitionOccurrences,
) -> Array[LocalProjectMockEffectSourceInput] raise ClientStop {
  guard !self.closing && !self.retired && self.sources_started else {
    stop("LocalOriginalSourceUnavailable")
  }
  @local_host.prepare_native_local_file_effect_sources(
    self.sources,
    self.file_sources,
    prepared,
    occurrences,
  ).unwrap_or_else(() => stop("LocalOriginalSourceUnavailable"))
}
