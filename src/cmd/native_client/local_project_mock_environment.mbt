///|
fn local_project_mock_json(wire : String) -> Json raise ClientStop {
  @json.parse(wire) catch {
    _ => stop("InvalidProjectBindings")
  }
}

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
    Some((_, original)) if physical_equal(original, environment) => true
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
  let result = @local_host.native_local_file_check_environment(
    base,
    self.sources,
    self.file_lookup_policy(),
    before_admit=() => native_timing_count(21),
  ).map_err(_ => Environment)
  match result {
    Ok(prepared) => self.source_environment = Some((base, prepared))
    Err(issue) => self.model_failure = Some(issue)
  }
  result
}

///|
fn LocalProjectMockDeclarations::prepare_source_publication(
  self : Self,
  environment : @checked.CheckEnvironment,
  visible~ : ((LocalProjectMockSourceDeclaration, String) -> Bool)? = None,
) -> Result[
  (@source_publication.PreparedPublishedQueryEnvironment, String),
  LocalProjectMockModelIssue,
] {
  if self.closing || self.retired {
    return Err(ForeignOriginal)
  }
  guard self.model_environment is Some((_, original)) &&
    physical_equal(original, environment) else {
    return Err(ForeignOriginal)
  }
  if visible is None && self.publication is Some((original, wire, prepared)) {
    return if physical_equal(original, environment) {
      Ok((prepared, wire))
    } else {
      Err(ForeignOriginal)
    }
  }
  let result = try {
    let aliases = @local_host.native_local_file_source_aliases(
      self.sources,
      visible,
    ).unwrap_or_else(() => stop("InvalidProjectBindings"))
    @local_host.native_local_file_publication(
      environment,
      aliases,
      self.update_aliases(visible~),
    ).map_err(local_file_publication_issue)
  } catch {
    _ => Err(Environment)
  }
  match result {
    Ok((prepared, wire)) =>
      if visible is None {
        self.publication = Some((environment, wire, prepared))
      }
    Err(issue) => self.model_failure = Some(issue)
  }
  result
}

///|
fn local_command_project_publication(
  environment : @checked.CheckEnvironment,
  checking~ : (@local_host.NativeLocalJournalCapture, String)? = None,
) -> (@source_publication.PreparedPublishedQueryEnvironment, String) raise ClientStop {
  if command_preparation_invocation.val is Some(original) {
    let mock = original.project.bind(project => project.mock_declarations)
    if mock is Some(_) || original.file.declared_sources() is Some(_) {
      if original.closing || original.closed {
        stop("LocalBusinessOriginalUnavailable")
      }
      let visible = checking.map(pair => {
        let (capture, principal) = pair
        fn(
          source : LocalProjectMockSourceDeclaration,
          resource : String,
        ) -> Bool {
          !original.closing &&
          !original.closed &&
          capture.authorize_in_original_read({
            principal,
            connection: source._retained_connection,
            resource,
            operation: "read",
          })
          is Ok(@authorization.Allow(_))
        }
      })
      let result = match original.file.declared_sources() {
        Some(sources) =>
          match sources.prepare_source_publication(environment, visible~) {
            Ok(result) => Ok(result)
            Err(Publication(issue)) => Err(Publication(issue))
            Err(_) => stop("InvalidProjectBindings")
          }
        None => mock.unwrap().prepare_source_publication(environment, visible~)
      }
      match result {
        Ok(value) => return value
        Err(issue) => {
          original.retain_primary(CommandProjectMock(issue))
          stop("InvalidProjectBindings")
        }
      }
    }
  }
  let wire = "{\"environmentCid\":\"" +
    @checked.checking_environment_cid(environment) +
    "\",\"aliases\":[]}"
  let prepared = @source_publication.prepare_published_query_environment(
    environment, wire,
  ).unwrap_or_else(() => stop("InvalidLocalQueryContext"))
  (prepared, wire)
}

///|
fn local_file_publication_issue(
  issue : @local_host.NativeLocalFilePreparationIssue,
) -> LocalProjectMockModelIssue {
  match issue {
    Publication(issue) => Publication(issue)
    _ => Environment
  }
}
