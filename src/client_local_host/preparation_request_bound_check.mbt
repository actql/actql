///|
pub(all) struct LocalBoundCheckObservation {
  publication_wire : String
  reference : String
  revision : String
  declarations_revision : String?
  parameters_revision : String?
  correlation : String
  create_mappings : Array[String]
}

///|
pub(all) enum LocalBoundCheckIssue {
  Capacity(ClientRequestPreparationIssue)
  Observation(ClientRequestPreparationIssue)
  Unavailable
}

///|
pub(all) struct LocalBoundQueryDocuments {
  document : String
  format : @frontend.Format
  declarations : String?
  parameters : String?
}

///|
/// Borrow the original documents while the failed Request still owns them.
pub fn[I] original_failed_query_documents(
  owner : ClientRequestPreparation[I],
  input : I,
  publication : String,
) -> LocalBoundQueryDocuments? {
  guard owner.input is Some(original) &&
    physical_equal(original, input) &&
    (
      owner.phase == QuerySyntaxFailed ||
      owner.phase == QueryLoweringFailed ||
      owner.phase == ProgramCheck
    ) &&
    owner.query_syntax is Some(query) else {
    return None
  }
  let declarations = query.refusal_inputs.bind(inputs => inputs.declarations)
  let parameters = query.refusal_inputs.bind(inputs => inputs.parameters)
  guard (owner.native_query_declarations is Some(_)) ==
    (declarations is Some(_)) &&
    (owner.native_parameters is Some(_)) == (parameters is Some(_)) else {
    return None
  }
  let units = declarations.map(body => body.length().to_int64()).unwrap_or(0L) +
    parameters.map(body => body.length().to_int64()).unwrap_or(0L)
  if units > 0L {
    guard reserve_request_native_static_observation(
        owner, input, publication, units,
      )
      is Ok(_) else {
      return None
    }
  }
  Some({
    document: query.document,
    format: query.format,
    declarations: declarations.map(body => @utf8.decode(body)),
    parameters: parameters.map(body => @utf8.decode(body)),
  }) catch {
    _ => None
  }
}

///|
/// The original structured Check can expose this authored collision without
/// borrowing a Source audience or reading any of the graph's values.
pub fn[I] original_source_free_projection_collision(
  owner : ClientRequestPreparation[I],
) -> Bool {
  owner.phase == ProgramCheck &&
  owner.query_syntax is None &&
  owner.program_check is Some(check) &&
  check.check_outcome is Some(@checked.Rejected(diagnostic)) &&
  @checked.diagnostic_cause(diagnostic)
  is Source(
    SourceView(
      Program(
        Program(Pipeline(_, { kind: Projection(OutputCollision(_)), .. })),
      ),
    ),
  ) &&
  owner.held_program is Some(program) &&
  @syntax.program_preparation_data(program).external_inputs == 0 &&
  @syntax.stages(program)
  .iter()
  .all(stage => @syntax.stage_table_input_count(stage) == 0)
}

///|
/// Disclose the Request's own field refusal through its selected Source views.
pub fn[I] original_source_field_refusal_visible(
  owner : ClientRequestPreparation[I],
  visible : (String, String, String, String) -> Bool,
) -> Bool {
  guard owner.phase == ProgramCheck &&
    owner.program_check is Some(check) &&
    check.check_outcome is Some(@checked.Rejected(diagnostic)) &&
    @checked.diagnostic_cause(diagnostic) is Source(issue) &&
    @checked.source_diagnostic_is_unknown_view_field(issue) &&
    owner.held_program is Some(program) &&
    @syntax.stages(program)
    .iter()
    .all(stage => @syntax.stage_table_input_count(stage) == 0) &&
    check.check_registry is Some(registry) &&
    @checked.parsed_check_source_resolution(registry) is Some(resolved) &&
    @sourceviews.count(resolved) > 0 else {
    return false
  }
  for index in 0..<@sourceviews.count(resolved) {
    let selected = @sourceviews.at(resolved, index).unwrap()
    let declaration = @sourceviews.declaration(selected)
    if !visible(
        declaration.connector,
        declaration.resource,
        @sourceviews.selected_name(selected),
        @sourceviews.selected_cid(selected),
      ) {
      return false
    }
  }
  true
}

///|
/// This accepts the report produced by the original Query owner. A report
/// with only masked Source findings cannot justify disclosing the issue.
pub fn authored_query_refusal_report(wire : String, code : String) -> Json? {
  let value = @json.parse(wire) catch { _ => return None }
  guard value is Object(fields) && fields.get("report") is Some(Object(report)) else {
    return None
  }
  match @publication_host.client_submission_problem_evidence(code) {
    InvalidInput =>
      if report.get("verdict") == Some(Json::string("invalid")) {
        Some(value)
      } else {
        None
      }
    AnalysisBudget | ImplementationLimit as evidence => {
      let expected = if evidence is AnalysisBudget {
        "analysis_budget_exhausted"
      } else {
        "implementation_limit"
      }
      if report.get("coverage") is Some(Object(coverage)) &&
        coverage.get("limits") is Some(Array(limits)) &&
        limits
        .iter()
        .any(limit => {
          limit is Object(fields) &&
          fields.get("code") == Some(Json::string(expected))
        }) {
        Some(value)
      } else {
        None
      }
    }
    NoneRequired => None
  }
}

///|
/// Project the same bounded Request's static observation without running the
/// checker, creating a Plan or admitting a Run.
pub fn[I] project_local_bound_check(
  owner : ClientRequestPreparation[I],
  original : I,
  checked : Result[Unit, ClientRequestTerminalIssue],
  document : String,
  format : @frontend.Format,
  parameters : String?,
  declarations : String?,
  observation : LocalBoundCheckObservation,
) -> Result[String, LocalBoundCheckIssue] {
  let {
    publication_wire,
    reference,
    revision,
    declarations_revision,
    parameters_revision,
    correlation,
    create_mappings,
  } = observation
  let kind = if format == @frontend.Json || format == @frontend.Yaml {
    "program"
  } else {
    "text"
  }
  let (bytes, declaration_bytes, parameter_bytes) = (
    @utf8.encode(document).length(),
    declarations.map(body => @utf8.encode(body).length()).unwrap_or(0),
    parameters.map(body => @utf8.encode(body).length()).unwrap_or(0),
  )
  match checked {
    Ok(_) =>
      project_request_completed_check_outcome(
        owner,
        original,
        publication_wire,
        reference,
        kind,
        revision,
        bytes,
        declarations_revision,
        declaration_bytes,
        parameters_revision,
        parameter_bytes,
        correlation,
        None,
        create_mappings~,
        original_parameters=parameters,
        original_document=if kind == "program" { Some(document) } else { None },
        document_format=if format == @frontend.Yaml {
          @syntax.Yaml
        } else {
          @syntax.Json
        },
      )
      .map_err(issue => LocalBoundCheckIssue::Observation(issue))
      .bind(value => {
        match value {
          Some(wire) => Ok(wire)
          None => Err(Unavailable)
        }
      })
    Err(issue) => {
      let input_issue = match issue {
        Preparation(ParameterDeclarations(value)) =>
          Some(@local_preparation.OriginalParameterDeclarationInput(value))
        Preparation(ParameterSource(value)) =>
          Some(@local_preparation.OriginalDeclarationInput(value))
        Preparation(Parameters(value)) =>
          Some(@local_preparation.OriginalParametersIssue(value))
        Preparation(ProgramJson(Syntax(value))) =>
          Some(@local_preparation.OriginalProgramIssue(value))
        Publication(
          @source_publication.Publication(@source_publication.Declarations),
        ) => Some(@local_preparation.OriginalDeclarationsIssue)
        _ => None
      }
      match input_issue {
        Some(value) => {
          match
            reserve_request_native_static_observation(
              owner,
              original,
              publication_wire,
              document.length().to_int64() +
              parameters.map(body => body.length().to_int64()).unwrap_or(0L) +
              declarations.map(body => body.length().to_int64()).unwrap_or(0L),
            ) {
            Err(issue) => return Err(Capacity(issue))
            Ok(_) => ()
          }
          Ok(
            @local_preparation.client_program_project_original_input_issue(
              value,
              document,
              if format == @frontend.Yaml {
                @syntax.Yaml
              } else {
                @syntax.Json
              },
              reference,
              revision,
              bytes,
              declarations_revision,
              declaration_bytes,
              parameters_revision,
              parameter_bytes,
              correlation,
              structured_program=kind == "program",
            ),
          )
        }
        None =>
          project_request_check_outcome(
            owner,
            original,
            issue,
            publication_wire,
            reference,
            kind,
            revision,
            bytes,
            declarations_revision,
            declaration_bytes,
            parameters_revision,
            parameter_bytes,
            correlation,
            None,
            create_mappings~,
            original_parameters=parameters,
            original_document=if kind == "program" {
              Some(document)
            } else {
              None
            },
            document_format=if format == @frontend.Yaml {
              @syntax.Yaml
            } else {
              @syntax.Json
            },
          )
          .map_err(issue => LocalBoundCheckIssue::Observation(issue))
          .bind(value => {
            match value {
              Some(wire) => Ok(wire)
              None => Err(Unavailable)
            }
          })
      }
    }
  }
}

///|
/// The SDK's nonexecuting template operation keeps the portable checker's
/// unbound-parameter conditions. The original Request owns the text, intake
/// and reporting lifetimes and supplies no executable Program.
pub fn[I] project_local_template_check(
  owner : ClientRequestPreparation[I],
  original : I,
  document : String,
  format : @frontend.Format,
  declarations : String?,
  environment : @checked.CheckEnvironment,
  observation : LocalBoundCheckObservation,
) -> Result[String, ClientRequestPreparationIssue] {
  let limits = @publication_host.client_standard_program_preparation_limits().checking.input
  let entered = reserve_request_native_document_read(
    owner, original, document, limits,
  )
  if entered is Err(issue) {
    return Err(issue)
  }
  owner.phase = Open
  if declarations is Some(body) {
    let (source, tree) = @source_publication.source_publication_input_limits()
    let admitted = reserve_request_native_document_read(owner, original, body, {
      source,
      tree,
      max_stages: 0,
    })
    if admitted is Err(issue) {
      return Err(issue)
    }
    owner.phase = Open
  }
  let observed = reserve_request_native_static_observation(
    owner,
    original,
    observation.publication_wire,
    document.length().to_int64() +
    declarations.map(body => body.length().to_int64()).unwrap_or(0L),
  )
  observed.map(_ => {
    if format == @frontend.Json {
      @local_preparation.client_program_check_program(
        document,
        environment,
        observation.publication_wire,
        None,
        observation.reference,
        observation.revision,
        None,
        observation.correlation,
        "template_only",
        None,
      )
    } else {
      @local_preparation.client_program_check_source(
        document,
        if format == @frontend.Sql {
          "sql"
        } else {
          "aql-text"
        },
        environment,
        observation.publication_wire,
        declarations,
        None,
        observation.reference,
        observation.revision,
        observation.declarations_revision,
        None,
        observation.correlation,
        "template_only",
        None,
      )
    }
  })
}
