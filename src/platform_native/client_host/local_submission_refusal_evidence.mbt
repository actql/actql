///|
/// The adopted source selection, bound environment, and physical catalog
/// used to check the original submission. Their visibility is only evidence
/// for reporting a confirmed refusal.
pub(all) struct NativeLocalSubmissionRefusalContext {
  source : NativeLocalInstalledSources?
  environment : @checked.CheckEnvironment
  publication : @source_publication.PreparedPublishedQueryEnvironment
  publication_wire : String
  site : NativeLocalSiteInventory?
  scope : String
}

///|
/// Select a confirmed refusal while the prepared input still belongs to the
/// Request. The returned projection rechecks current visibility after the
/// original Read returns, before either frontend records its refusal.
pub fn[I] NativeClientSubmittedPreparationIssue::confirmed_problem(
  self : Self,
  owner : @local.ClientRequestPreparation[I],
  input : I,
  journal : NativeLocalJournalCapture,
  policy : NativeLocalRunPolicyBinding,
  file : NativeLocalFileRun,
  context : NativeLocalSubmissionRefusalContext,
  check_key : () -> Bytes?,
) -> (() -> ((String, String), Json?))? {
  let { source, environment, publication, publication_wire, site, scope, } = context
  let source = source.filter(value => !value.originals.is_empty())
  let installed_keyed_sources = file.checked_keyed_source_availability(
    source, site,
  )
  let observe = (documents, wire) => {
    guard check_key() is Some(key) else { return None }
    native_local_check_observation(
      journal.crypto,
      key,
      scope,
      "bound_input",
      environment,
      documents,
      wire,
    )
  }
  self.confirmed_problem_from_evidence(source, {
    checked_input_visible: structured => {
      let site_visibility = if source.bind(value => value.https_site())
        is Some(_) {
        site.map(site => {
          policy.site_diagnostic_visibility(journal, publication, site)
        })
      } else {
        None
      }
      @local.original_checked_input_visible(
        owner,
        site_visibility,
        structured_order=structured,
      )
    },
    structural_report: issue => {
      structural_submit_refusal_report(
        owner,
        input,
        publication_wire,
        observe,
        issue,
        installed_keyed_sources~,
      )
    },
    authored_report: (issue, code, for_reply) => {
      authored_submit_refusal_report(
        owner,
        input,
        publication_wire,
        observe,
        issue,
        code,
        installed_keyed_sources~,
        for_reply~,
      )
    },
    original_file_input_visible: (issue, code) => {
      file.declared_sources() is Some(_) &&
      @local.reserve_request_native_static_observation(
        owner, input, publication_wire, 0L,
      )
      is Ok(_) &&
      file.file_diagnostic_publication(journal, policy, environment)
      is Some(visible_wire) &&
      authored_submit_refusal_report(
        owner,
        input,
        visible_wire,
        observe,
        issue,
        code,
        installed_keyed_sources~,
      )
      is Some(_)
    },
    current_order_visible: () => {
      policy.site_diagnostic_visibility_current(journal, scope)
    },
    current_source_aliases_visible: () => {
      guard source is Some(source) else { return false }
      let (_, connection) = policy.subjects()
      let visible = policy.source_diagnostic_visibility(journal)
      source.catalog_aliases_visible(reference => visible(connection, reference))
    },
  })
}

///|
fn[I] authored_submit_refusal_report(
  owner : @local.ClientRequestPreparation[I],
  input : I,
  publication_wire : String,
  observe : (NativeLocalCheckDocuments, String) -> @local.LocalBoundCheckObservation?,
  issue : @local.ClientRequestTerminalIssue,
  code : String,
  installed_keyed_sources~ : (@checked.CheckedProgram) -> Bool,
  for_reply~ : Bool = false,
) -> Json? {
  // JSON and YAML source text has a structured checker report. The SDK can
  // bind structured locations only to a submitted Program value. Keep the
  // saved refusal, without an observation it cannot bind to the source text.
  guard @local.original_failed_query_documents(owner, input, publication_wire)
    is Some({ document, format, declarations, parameters, }) &&
    (!for_reply || format == @frontend.Text || format == @frontend.Sql) &&
    observe({ document, format, declarations, parameters, }, publication_wire)
    is Some(observation) &&
    @local.project_local_bound_check(
      owner,
      input,
      Err(issue),
      document,
      format,
      parameters,
      declarations,
      observation,
      installed_keyed_sources~,
    )
    is Ok(wire) else {
    return None
  }
  @local.authored_query_refusal_report(wire, code)
}

///|
fn[I] structural_submit_refusal_report(
  owner : @local.ClientRequestPreparation[I],
  input : I,
  publication_wire : String,
  observe : (NativeLocalCheckDocuments, String) -> @local.LocalBoundCheckObservation?,
  refusal : @local.ClientRequestStructuralRefusal,
  installed_keyed_sources~ : (@checked.CheckedProgram) -> Bool,
) -> Json? {
  let { issue, document, parameters, } = refusal
  let parameter_bytes = parameters.map(body => body.length()).unwrap_or(0)
  guard @local.reserve_request_native_static_observation(
      owner,
      input,
      publication_wire,
      document.length().to_int64() + parameter_bytes.to_int64(),
    )
    is Ok(_) else {
    return None
  }
  let documents = (
    @utf8.decode(document),
    parameters.map(body => @utf8.decode(body)),
  ) catch {
    _ => return None
  }
  guard observe(
      {
        document: documents.0,
        format: @frontend.Json,
        declarations: None,
        parameters: documents.1,
      },
      publication_wire,
    )
    is Some(observation) &&
    @local.project_request_check_outcome(
      owner,
      input,
      issue,
      publication_wire,
      observation.reference,
      "program",
      observation.revision,
      document.length(),
      None,
      0,
      observation.parameters_revision,
      parameter_bytes,
      observation.correlation,
      None,
      installed_keyed_sources~,
    )
    is Ok(Some(wire)) else {
    return None
  }
  @local.authored_query_refusal_report(
    wire, @host.client_authored_program_structure_problem,
  )
}
