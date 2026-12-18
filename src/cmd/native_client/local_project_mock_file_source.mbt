///|
// Select policy only from an actual retained Native file implementation. This
// is a logical envelope, not backing, spare extent, Account permission or ACK.
// The existing whole-Source/lookup owners must still admit every live child
// and enforce the SAME request/response/clock ceilings before access.
fn LocalProjectMockDeclarations::file_lookup_policy(self : Self) -> Json? {
  guard !self.closing &&
    !self.retired &&
    self.file_sources is Some(sources) &&
    !sources.is_empty() else {
    return None
  }
  @local_host.native_local_file_source_lookup_policy(sources)
}
