///|
type LocalProjectMockEffectSourceInput = @local_host.LocalProjectMockEffectSourceInput

///|
fn LocalProjectMockDeclarations::active_source_declarations(
  self : Self,
) -> @local_host.NativeLocalDeclaredFileSources? {
  guard !self.closing && !self.retired && self.sources_started else {
    return None
  }
  Some(self.borrowed_declarations())
}
