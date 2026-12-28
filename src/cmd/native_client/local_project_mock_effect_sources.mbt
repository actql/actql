///|
type LocalProjectMockEffectSourceInput = @local_host.LocalProjectMockEffectSourceInput

///|
fn local_project_effect_sources(
  prepared : @run_host.PreparedClientEffectComputation,
  project : LocalProjectMockDeclarations?,
  declared_file~ : @local_host.NativeLocalDeclaredFileSources? = None,
  registered_source_available~ : Bool = false,
  registered_site_available~ : Bool = false,
) -> Array[LocalProjectMockEffectSourceInput] raise ClientStop {
  let installed = match (declared_file, project) {
    (Some(original), _) => Some((original.declarations, original.listings))
    (None, Some(original)) if !original.closing &&
      !original.retired &&
      original.sources_started =>
      Some((original.sources, original.file_sources))
    _ => None
  }
  match
    @local_host.prepare_native_local_file_effect_sources(
      prepared,
      installed,
      allow_other_sources=registered_site_available,
    ) {
    Some(sources) => sources
    // The registered Plan will bind the original Catalog or Site. A failed
    // File selection does not authorize an acquisition on another Source.
    None if registered_source_available => []
    None => stop("LocalOriginalSourceUnavailable")
  }
}
