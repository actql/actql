///|
// Trusted local Mock Host decision over the complete original static Request.
// No values, or literal null optional listing selectors, contain no user
// payload. Verify their actual origins and SAME installed view before selecting
// its admitted policy. Parameter values, paths, other fields, unknown policies
// and retired/foreign environments remain declined. This is not Source access,
// Model egress approval, or a classification default for authored literals.
fn LocalProjectMockDeclarations::verify_static_request_policy(
  self : Self,
  environment : @checked.CheckEnvironment,
  wire : String,
) -> String? {
  if self.closing || self.retired || !self.sources_started {
    return None
  }
  let same_environment = match self.model_environment {
    Some((_, original, _)) if physical_equal(original, environment) => true
    _ =>
      match self.source_environment {
        Some((_, original)) => physical_equal(original, environment)
        None => false
      }
  }
  if !same_environment {
    return None
  }
  self.verify_restored_static_request_policy(wire)
}

///|
// The Saved consumer owns its current original Read and obtains this wire
// only from Core's SAME checked static Request subject. Reuse the original
// installed Source/view/origin verifier without constructing a second current
// Environment. No saved policy CID is accepted as Host verification.
fn LocalProjectMockDeclarations::verify_restored_static_request_policy(
  self : Self,
  wire : String,
) -> String? {
  if self.closing || self.retired || !self.sources_started {
    return None
  }
  @local_host.local_verify_file_source_request_policy(self.sources, wire)
}

///|
fn LocalProjectMockDeclarations::prepare_source_environment(
  self : Self,
  base : @checked.CheckEnvironment,
) -> Result[@checked.CheckEnvironment, LocalProjectMockModelIssue] {
  if self.closing || self.retired || !self.sources_started {
    return Err(ForeignOriginal)
  }
  if self.model_failure is Some(issue) {
    return Err(issue)
  }
  if self.source_environment is Some((original, prepared)) {
    return if physical_equal(original, base) {
      Ok(prepared)
    } else {
      Err(ForeignOriginal)
    }
  }
  let result = self
    .borrowed_declarations()
    .prepare_check_environment(base, before_admit=() => native_timing_count(21))
    .map_err(_ => Environment)
  match result {
    Ok(prepared) => self.source_environment = Some((base, prepared))
    Err(issue) => self.model_failure = Some(issue)
  }
  result
}
