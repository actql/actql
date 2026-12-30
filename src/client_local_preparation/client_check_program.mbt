///|
/// Nonexecuting observation of the original Program. Existing admission,
/// binding, Source inventory and checking Owners determine every input fact.
/// No checked handle, Run or dispatch permit leaves this reporting bridge.
pub fn client_program_check_program(
  document : String,
  environment : @checked.CheckEnvironment,
  visible_publication : String,
  parameters : String?,
  context_ref : String,
  program_revision : String,
  parameters_revision : String?,
  correlation_ref : String,
  scope : String,
  selector_namespace : ClientCheckSourceSelectorNamespace?,
  runtime_available~ : Bool = true,
  original_project_catalog~ : Bool = false,
) -> String {
  client_program_check_program_with_format(
    document,
    "json",
    environment,
    visible_publication,
    parameters,
    context_ref,
    program_revision,
    parameters_revision,
    correlation_ref,
    scope,
    selector_namespace,
    runtime_available~,
    original_project_catalog~,
  )
}

///|
/// The same checker observes the original JSON or YAML Program. The Host binds
/// its admitted format and exact source bytes into the original check context;
/// this port never serializes one syntax into another or issues a checked Run.
pub fn client_program_check_program_with_format(
  document : String,
  format : String,
  environment : @checked.CheckEnvironment,
  visible_publication : String,
  parameters : String?,
  context_ref : String,
  program_revision : String,
  parameters_revision : String?,
  correlation_ref : String,
  scope : String,
  selector_namespace : ClientCheckSourceSelectorNamespace?,
  runtime_available~ : Bool = true,
  original_project_catalog~ : Bool = false,
) -> String {
  let format = match admit_local_program_input(format, None) {
    Ok((format, _)) => format
    Err(_) => return check_failed_json("check_request_invalid", correlation_ref)
  }
  let scope = match check_scope(scope) {
    Some(scope) => scope
    None => return check_failed_json("check_request_invalid", correlation_ref)
  }
  if scope == TemplateOnly && parameters is Some(_) {
    return check_failed_json("check_request_invalid", correlation_ref)
  }
  if selector_namespace is Some(proof) &&
    (
      !physical_equal(proof.range.environment, environment) ||
      proof.context_ref != context_ref ||
      proof.program_revision != program_revision
    ) {
    return check_failed_json("check_context_invalid", correlation_ref)
  }
  let findings : Array[CheckFinding] = []
  let mut pointer = None
  let stop = check_program_findings(
    findings,
    document,
    environment,
    visible_publication,
    parameters,
    value => pointer = value,
    scope,
    selector_namespace,
    format,
    original_project_catalog,
  )
  check_outcome_json(
    findings,
    stop,
    context_ref,
    correlation_ref,
    {
      scope,
      structured_program: true,
      program_pointer: pointer,
      source_revision: program_revision,
      source_bytes: @utf8.encode(document).length(),
      declarations_revision: Some(program_revision),
      declarations_bytes: 0,
      parameters_revision,
      parameters_bytes: parameters
      .map(body => @utf8.encode(body).length())
      .unwrap_or(0),
    },
    runtime_available~,
  )
}

///|
fn check_program_findings(
  findings : Array[CheckFinding],
  document : String,
  environment : @checked.CheckEnvironment,
  visible_publication : String,
  parameters : String?,
  locate : (String?) -> Unit,
  scope : @checked.CheckScope,
  selector_namespace : ClientCheckSourceSelectorNamespace?,
  format : @syntax.Format,
  original_project_catalog : Bool,
) -> CheckStop {
  let limits = @host.client_standard_program_preparation_limits().checking
  let supplied = match admit_local_program_input("json", parameters) {
    Ok((_, supplied)) => supplied
    Err(SuppliedSyntax(issue)) => {
      findings.push(
        if check_parse_budget(issue.issue) {
          Limit("analysis_budget_exhausted")
        } else {
          SuppliedParseViolation(None)
        },
      )
      return Report
    }
    Err(SuppliedAdmission(issue)) => {
      findings.push(
        if issue.kind is BudgetExceeded {
          Limit("analysis_budget_exhausted")
        } else {
          SuppliedViolation(None)
        },
      )
      return Report
    }
    Err(_) => return Failed("check_internal")
  }
  let program = match @syntax.parse(document, limits.input, format~) {
    Ok(program) => program
    Err(issue) =>
      // Classification stays with the checker, but the actual first parser
      // refusal already exists. Project that SAME typed issue instead of
      // invoking the document checker and parsing the original again.
      return check_program_diagnostic(
        findings,
        @checked.program_input_diagnostic(issue),
        document,
        supplied,
        parameters,
        locate,
        format~,
      )
  }
  let source = match
    @stage_parameters.prepare(program, {
      max_parameters: 1024,
      max_nodes: 8192,
      max_depth: 64,
      max_text_bytes: 65536,
    }) {
    Ok(value) => value
    Err(_) => {
      guard @checked.check_parsed(program, environment, supplied, limits)
        is Rejected(diagnostic) else {
        return Failed("check_internal")
      }
      return check_program_diagnostic(
        findings,
        diagnostic,
        document,
        supplied,
        parameters,
        locate,
        format~,
        original_body=Some(@syntax.program_body(program)),
      )
    }
  }
  let declarations = @stage_parameters.declarations(source)
  // Declaration-owned requirements are independent of private resolution.
  // Presence is read from the supplied object, so an explicit null is never
  // turned into an absent binding. This does not validate supplied values.
  check_missing_value_findings(findings, declarations, supplied, scope)
  let mut binding_invalid = false
  let (source, binding) = @stage_parameters.prepare_bindings(source, supplied, {
    max_nodes: 8192,
    max_depth: 64,
    max_text_bytes: 65536,
  })
  match binding {
    Ok(_) => ()
    Err(issue) =>
      match check_binding_fault(issue) {
        Invalid => {
          findings.push(
            check_supplied_type_finding(
              issue, declarations, supplied, parameters,
            ),
          )
          binding_invalid = true
        }
        Budget => {
          findings.push(Limit("analysis_budget_exhausted"))
          binding_invalid = true
        }
        Internal => return Failed("check_internal")
      }
  }
  // Inventory belongs to the existing Source Owner. It is admitted before
  // consulting installed contracts; absent and denied names share one public
  // unresolved boundary. No protected cursor, count or expected type escapes.
  let inputs = match
    @sourceview_input.collect(source, {
      max_work: 1000000,
      max_order_keys: 1024,
    }) {
    Ok(value) => value
    Err(WorkLimit | OrderLimit) => {
      findings.push(Limit("analysis_budget_exhausted"))
      return Report
    }
    Err(_) => {
      guard @checked.check_parsed(
          program,
          environment,
          supplied,
          limits,
          source_preparation=Some(source),
        )
        is Rejected(diagnostic) else {
        return Failed("check_internal")
      }
      // An invalid authored Source declaration is proven without the Catalog.
      return check_program_diagnostic(
        findings,
        diagnostic,
        document,
        supplied,
        parameters,
        locate,
        format~,
        original_body=Some(@syntax.program_body(program)),
      )
    }
  }
  let publication = source_publication_cursor(visible_publication) catch {
    _ => return Failed("check_context_invalid")
  }
  let project_catalog = try {
    if original_project_catalog {
      match
        @publication.bind_published_query_parts_with_catalog(
          environment,
          visible_publication,
          None,
        ) {
        Ok((_, _, _, _, _, catalog)) => Some(catalog)
        Err(issue) => raise CheckPublicationStop(issue)
      }
    } else {
      ignore(check_published_context(environment, visible_publication, None))
      None
    }
  } catch {
    CheckPublicationStop(Limit) => {
      findings.push(Limit("analysis_budget_exhausted"))
      return Report
    }
    _ => return Failed("check_context_invalid")
  }
  guard @decode.open_object(publication) is Ok(publication_object) &&
    @decode.lookup(publication_object, "aliases") is Some(aliases_node) &&
    @decode.elements(aliases_node) is Ok(aliases) else {
    return Failed("check_context_invalid")
  }
  // Absence concerns installed selector registration, never Provider Resource
  // existence. Only the actual resolver's failure witness under the complete
  // unfiltered Catalog may close this obligation for the original declaration.
  let mut unregistered : @sourceview_input.Declaration? = None
  if selector_namespace is Some(proof) {
    match
      @acquisition.resolve(inputs, proof.range.catalog, {
        max_work: 1000000,
        max_inputs: 1024,
        max_views: 1024,
      }) {
      Ok(_) => ()
      Err(issue) => {
        if issue.kind is (WorkLimit | InputLimit | ViewLimit) {
          findings.push(Limit("analysis_budget_exhausted"))
          return Report
        }
        if @acquisition.unresolved_selector_declaration(
            issue,
            inputs,
            proof.range.catalog,
          )
          is Some(declaration) &&
          issue.source is Some(cursor) {
          unregistered = Some(declaration)
          findings.push(
            SourceSelectorUnregistered(
              proof.name,
              declaration,
              check_program_original_pointer(
                document,
                @decode.cursor_path(cursor),
                format~,
                original_body=Some(@syntax.program_body(program)),
              ),
            ),
          )
        }
      }
    }
  }
  // Complete omitted selectors only for a Host that supplies the complete
  // original Project Catalog. Default selection precedes audience filtering.
  // This supplies no negative disclosure or independent Source authority.
  let mut needs_default = false
  if original_project_catalog {
    for index in 0..<@sourceview_input.count(inputs) {
      if @sourceview_input.at(inputs, index).unwrap().view is None {
        needs_default = true
        break
      }
    }
  }
  let completed = if needs_default && project_catalog is Some(original) {
    @acquisition.resolve(inputs, @checked.source_catalog_contracts(original), {
      max_work: 1000000,
      max_inputs: 1024,
      max_views: 1024,
    }).to_option()
  } else {
    None
  }
  let mut has_hidden_dependency = false
  for index in 0..<@sourceview_input.count(inputs) {
    let input = @sourceview_input.at(inputs, index).unwrap()
    let selected = completed.bind(original => @acquisition.at(original, index))
    let view = match input.view {
      Some(_) => input.view
      None => selected.map(@acquisition.selected_name)
    }
    let visible = view is Some(view) &&
      aliases.any(entry => {
        check_program_public_text(entry, "sourceRef") ==
        Some(
          "connector://" + input.connector + "/" + input.resource + "#" + view,
        ) &&
        (
          input.view is Some(_) ||
          (
            selected is Some(source) &&
            physical_equal(@acquisition.declaration(source), input) &&
            check_program_public_text(entry, "sourceViewContractCid") ==
            Some(@acquisition.selected_cid(source))
          )
        )
      })
    if !visible &&
      !(unregistered is Some(declaration) && physical_equal(declaration, input)) {
      has_hidden_dependency = true
    }
  }
  // Local reference shorthand requires separately owned publication evidence.
  // Its private installation must not be inferred from a semantic rejection.
  for stage in @syntax.stages(program) {
    if @syntax.stage_table_input_count(stage) > 0 {
      has_hidden_dependency = true
    }
    let body = @decode.open_object(@syntax.stage_body(stage)).unwrap()
    let stage_inputs = @decode.required(body, "inputs").unwrap()
    for index in 0..<@decode.object_length(stage_inputs).unwrap() {
      let (_, input) = @decode.field_at(stage_inputs, index).unwrap()
      if @decode.view(input) is TextValue(_) {
        has_hidden_dependency = true
      }
    }
  }
  if has_hidden_dependency {
    // The common checker audits unsupported authored declarations before
    // consulting Sources. Preserve that independent limitation as well.
    if @checked.check_parsed(
        program,
        environment,
        supplied,
        limits,
        source_preparation=Some(source),
        source_catalog=project_catalog,
      )
      is Rejected(diagnostic) &&
      @checked.diagnostic_cause(diagnostic)
      is Source(UnsupportedBindings(_) | UnsupportedEffects(_)) {
      let _ = check_program_diagnostic(
        findings,
        diagnostic,
        document,
        supplied,
        parameters,
        locate,
        format~,
        original_body=Some(@syntax.program_body(program)),
      )
    }
    findings.push(Unresolved("source_resolution"))
    return Report
  }
  if binding_invalid || unregistered is Some(_) {
    return Report
  }
  let outcome : CheckProjection = match scope {
    BoundInput =>
      Bound(
        @checked.check_parsed(
          program,
          environment,
          supplied,
          limits,
          source_preparation=Some(source),
          source_catalog=project_catalog,
        ),
      )
    TemplateOnly =>
      match
        @checked.check_parsed_scoped(
          program,
          environment,
          TemplateOnly,
          None,
          limits,
          source_preparation=Some(source),
        ) {
        TemplateOnly(Verified(checked)) =>
          return check_template_public_stop(findings, checked)
        TemplateOnly(Rejected(diagnostic)) => TemplateDiagnostic(diagnostic)
        TemplateOnly(Unresolved(frontier)) => {
          let diagnostic = @checked.template_frontier_diagnostic(frontier).unwrap()
          if @checked.diagnostic_category(diagnostic) == MissingInput {
            check_missing_input_findings(findings, diagnostic, scope)
            return Report
          }
          TemplateDiagnostic(diagnostic)
        }
        _ => return Failed("check_internal")
      }
  }
  match outcome {
    Bound(Checked(_)) => Report
    Bound(NeedsInputs(requests)) => {
      for index in 0..<@checked.input_request_count(requests) {
        match @checked.input_request_at(requests, index).unwrap().kind {
          ParameterValue(_) => () // Already retained from the admitted declarations.
          HostCapacityPolicy => {
            findings.push(CapacityPolicyRequired)
            findings.push(Limit("checking_context_missing"))
          }
          NumericReductionProfile(_) => {
            findings.push(NumericProfileRequired)
            findings.push(Limit("checking_context_missing"))
          }
          kind =>
            if !check_calendar_requirement(findings, kind) {
              findings.push(Limit("bound_values_missing"))
            }
        }
      }
      Report
    }
    Bound(Rejected(diagnostic)) | TemplateDiagnostic(diagnostic) => {
      // The pure checker deliberately rejects Effects. As for authored text,
      // observe the exact admitted Program through the existing static Effect
      // closure, only after audience-visible Source obligations are resolved.
      // No Run, approval, physical grant or dispatch is issued by this check.
      if scope == BoundInput &&
        @checked.diagnostic_cause(diagnostic) is Source(UnsupportedEffects(_)) {
        match
          @host.prepare_parsed_client_effect_computation(
            Unsubmitted,
            program,
            environment,
            supplied,
            [],
            @host.client_standard_effect_computation_limits(),
            source_catalog=project_catalog,
          ) {
          Ok(_) => return Report
          Err(issue) =>
            match check_static_effect_type_issue(findings, issue) {
              Some(stop) => return stop
              // Keep other unclosed Command/Mapping obligations unresolved.
              None => ()
            }
        }
      }
      check_program_diagnostic(
        findings,
        diagnostic,
        document,
        supplied,
        parameters,
        locate,
        format~,
        original_body=Some(@syntax.program_body(program)),
      )
    }
  }
}

///|
fn check_program_diagnostic(
  findings : Array[CheckFinding],
  diagnostic : @checked.CheckDiagnostic,
  document : String,
  supplied : @decode.Cursor?,
  parameters : String?,
  locate : (String?) -> Unit,
  format~ : @syntax.Format = Json,
  original_body~ : @decode.Cursor? = None,
  retained_program~ : @syntax.Program? = None,
) -> CheckStop {
  let mut original_pointer = None
  if retained_program is None &&
    @checked.diagnostic_origin(diagnostic) is Some(ProgramDocument) &&
    @checked.diagnostic_location(diagnostic) is Some(location) &&
    @checked.diagnostic_location_path(location) is Some(path) {
    original_pointer = check_program_original_pointer(
      document,
      path,
      format~,
      original_body~,
    )
  }
  match @checked.diagnostic_category(diagnostic) {
    InvalidInput => {
      locate(original_pointer)
      let cause = @checked.diagnostic_cause(diagnostic)
      let structure = match cause {
        Program(Decode(issue)) =>
          Some(
            match issue.kind {
              MissingField => "missing_field"
              WrongType => "wrong_type"
              UnexpectedNull => "unexpected_null"
              _ => "invalid_structure"
            },
          )
        Source(Registration(Declarations(Decode(issue)))) =>
          Some(
            match issue.kind {
              MissingField => "missing_field"
              WrongType => "wrong_type"
              UnexpectedNull => "unexpected_null"
              _ => "invalid_structure"
            },
          )
        Source(Registration(Declarations(InvalidValue(_) | InvalidMetadata(_)))) =>
          Some("invalid_structure")
        Program(_) => Some("invalid_structure")
        _ => None
      }
      if cause is Source(Declarations(Declarations(issue))) &&
        (match retained_program {
          Some(program) => Some(@syntax.program_body(program))
          None => check_program_document_cursor(document, format, original_body)
        })
        is Some(body) &&
        @decode.open_object(body) is Ok(object) &&
        @decode.lookup(object, "params") is Some(params) {
        let location = @checked.diagnostic_location(diagnostic)
        if location is Some(location) &&
          @checked.diagnostic_location_path(location) is Some(path) &&
          path.get(0) is Some(Key("params")) {
          let relative = path[1:]
          findings.push(
            check_default_type_finding(
              issue, params, relative, original_pointer,
            ).unwrap_or(DeclarationViolation(original_pointer)),
          )
        } else {
          findings.push(DeclarationViolation(original_pointer))
        }
        return Report
      }
      if cause
        is Source(Identity(References(Usage(UnusedParameter(declaration))))) &&
        declaration.name.length() <= 256 {
        findings.push(
          UnusedParameter(
            declaration.name,
            if retained_program is Some(_) {
              None
            } else {
              Some(
                "/params/" +
                declaration.name
                .replace_all(old="~", new="~0")
                .replace_all(old="/", new="~1"),
              )
            },
          ),
        )
        return Report
      }
      findings.push(
        if structure is Some(issue) {
          ProgramStructureViolation(issue)
        } else {
          check_program_finding(
            diagnostic,
            None,
            supplied,
            parameters,
            None,
            program=retained_program,
          )
        },
      )
    }
    UnsupportedImplementation =>
      findings.push(ProgramLimit("implementation_limit", original_pointer))
    CompileLimit =>
      findings.push(ProgramLimit("analysis_budget_exhausted", original_pointer))
    MissingInput =>
      check_missing_input_findings(findings, diagnostic, BoundInput)
    UnclassifiedFailure =>
      findings.push(Limit(check_unclassified_limit_code(diagnostic)))
    InvalidConfiguration => return Failed("check_context_invalid")
  }
  Report
}

///|
/// Recover only the Owner's proven path. Missing members locate their existing
/// enclosing node, never a fabricated null value or a generated text position.
fn check_program_original_pointer(
  document : String,
  path : Array[@decode.PathSegment],
  format~ : @syntax.Format = Json,
  original_body~ : @decode.Cursor? = None,
) -> String? {
  guard path.length() <= 65 &&
    check_program_document_cursor(document, format, original_body) is Some(root) else {
    return None
  }
  for length = path.length(); length >= 0; length = length - 1 {
    let parent = path[:length]
    if check_original_pointer(document, root, parent, format~) is Some(pointer) {
      return Some(pointer)
    }
  }
  None
}

///|
/// Keep the legacy JSON diagnostic admission unchanged. YAML findings use the
/// original parsed Program when available; a failed envelope may only borrow a
/// bounded tree from the same original source, never a reconstructed document.
fn check_program_document_cursor(
  document : String,
  format : @syntax.Format,
  original_body : @decode.Cursor?,
) -> @decode.Cursor? {
  // This is the original parser's retained cursor, including its same raw
  // document spans. Do not admit/normalize/check the document a second time.
  if original_body is Some(_) {
    return original_body
  }
  if format == Json {
    return match admit_local_program_input("json", Some(document)) {
      Ok((_, body)) => body
      Err(_) => None
    }
  }
  guard @source.parse_yaml_bytes(@utf8.encode(document), {
      max_input_bytes: 65536,
      max_nodes: 8192,
      max_depth: 64,
    })
    is Ok(parsed) else {
    return None
  }
  @decode.admit(parsed, {
    max_nodes: 8192,
    max_depth: 64,
    max_string_bytes: 65536,
    max_total_string_bytes: 65536,
  }).to_option()
}

///|
fn check_program_public_text(
  cursor : @decode.Cursor,
  field : String,
) -> String? {
  guard @decode.open_object(cursor) is Ok(object) &&
    @decode.lookup(object, field) is Some(value) else {
    return None
  }
  @decode.text(value).to_option()
}

///|
/// The same adopted Read discloses Mapping CIDs and exact Command contracts.
/// Only the selected, visible declaration contributes these identities.
pub(all) struct RegisteredEffectCheckMappings {
  creates : Array[String]
  mutations : Array[String]
  commands : Map[String, String]
}

///|
pub fn RegisteredEffectCheckMappings::empty() -> Self {
  { creates: [], mutations: [], commands: Map([]), }
}

///|
/// Bounded report DATA from the SAME completed static Effect call. The
/// Request retains the candidate, publication and actual result through this
/// writer. This does not parse/check/compile again or issue an Effect permit.
pub fn client_program_project_original_static_effect_check(
  candidate : @checked.EffectComputationCandidate,
  result : Result[
    @checked.EffectProgramStaticCandidate,
    @host.ClientEffectComputationIssue,
  ],
  environment : @checked.CheckEnvironment,
  publication : @publication.PreparedPublishedQueryEnvironment,
  visible_publication : String,
  context_ref : String,
  input_kind : String,
  input_revision : String,
  input_bytes : Int32,
  declarations_revision : String?,
  declarations_bytes : Int32,
  parameters_revision : String?,
  parameters_bytes : Int32,
  correlation_ref : String,
  registered_mappings~ : RegisteredEffectCheckMappings = RegisteredEffectCheckMappings::empty(),
  model_installed~ : Bool = true,
) -> String {
  let findings : Array[CheckFinding] = []
  if !physical_equal(
      @checked.effect_computation_environment(candidate),
      @checked.checking_environment_wire(environment),
    ) {
    return check_failed_json("check_context_invalid", correlation_ref)
  }
  if result is Ok(complete) &&
    !physical_equal(
      @checked.effect_program_static_checked_computation(complete),
      @checked.effect_computation_checked_program(candidate),
    ) {
    return check_failed_json("check_context_invalid", correlation_ref)
  }
  let matched = @publication.prepared_published_query_environment_publication_matches(
    publication, environment, visible_publication,
  )
  let (update, store) = if matched {
    match
      @publication.prepared_published_effect_parts(publication, environment) {
      Ok((update, store, _, _)) => (update, store)
      Err(_) =>
        return check_failed_json("check_context_invalid", correlation_ref)
    }
  } else {
    (None, None)
  }
  let documents : CheckDocuments = {
    scope: BoundInput,
    structured_program: input_kind == "program",
    program_pointer: None,
    source_revision: input_revision,
    source_bytes: input_bytes,
    declarations_revision,
    declarations_bytes,
    parameters_revision,
    parameters_bytes,
  }
  // An absent authored Mapping has no resolved rule to test for visibility.
  // Report only the common input refusal, without naming the private target.
  if result is Err(Static(MappingShapes(_)) as issue) &&
    check_static_effect_type_issue(findings, issue) is Some(stop) {
    return check_outcome_json(
      findings, stop, context_ref, correlation_ref, documents,
    )
  }
  let headers = @checked.effect_computation_headers(candidate)
  let location = match result {
    Err(Static(MappingLiterals(issue))) =>
      Some(
        (
          @effect_results.effect_mapping_literal_issue_stage(issue),
          @effect_results.effect_mapping_literal_issue_effect(issue),
        ),
      )
    Err(Static(MappingRules(issue))) =>
      Some(
        (
          @effect_results.effect_mapping_rule_issue_stage(issue),
          @effect_results.effect_mapping_rule_issue_effect(issue),
        ),
      )
    Err(Static(Results(issue))) =>
      Some(
        (
          @effect_results.effect_result_binding_issue_stage(issue),
          @effect_results.effect_result_binding_issue_effect(issue),
        ),
      )
    Err(Static(CommandTargets(issue))) =>
      Some(
        (
          @effect_results.effect_command_target_issue_stage(issue),
          @effect_results.effect_command_target_issue_effect(issue),
        ),
      )
    Err(Static(CommandInputs(issue))) =>
      Some(
        (
          @effect_results.effect_command_input_issue_stage(issue),
          @effect_results.effect_command_input_issue_effect(issue),
        ),
      )
    _ => None
  }
  // Borrow the exact checked Command inputs. Profile selection happens once
  // after the publication audience is verified for all targets.
  let command_inputs = match result {
    Ok(complete) if matched && !registered_mappings.commands.is_empty() =>
      Some(
        @effect_results.effect_static_candidate_command_inputs(
          @checked.effect_program_static_effects(complete),
        ),
      )
    _ => None
  }
  let store_commands = match (result, store) {
    (Ok(complete), Some(_)) =>
      Some(
        @effect_results.effect_static_candidate_command_targets(
          @checked.effect_program_static_effects(complete),
        ),
      )
    _ => None
  }
  let mut command_index = 0
  let mut published_store_count = 0
  let mut registered_mapping = false
  let mut file_delete = false
  let mut issue_visible = false
  let count = @syntax.effect_header_count(headers)
  for index in 0..<count {
    let header = @syntax.effect_header_at(headers, index).unwrap()
    let kind = @syntax.effect_header_kind(header)
    let original_issue = location ==
      Some(
        (@syntax.effect_header_stage(header), @syntax.effect_header_id(header)),
      )
    if kind == "command" {
      let reference = @syntax.effect_header_contract_ref(header)
      let position = command_index
      command_index += 1
      if @syntax.effect_header_published_store_target(header)
        is Some((target_ref, mapping_ref)) {
        let visible = store
          .map(original => {
            match
              @query.resolve_concrete_store_target_binding(
                original, target_ref, mapping_ref, 1000000,
              ) {
              Ok(resolved) =>
                match result {
                  Err(_) =>
                    @query.resolved_store_target_command(resolved) is Some(pair) &&
                    @environment.command_target_id(
                      @environment.store_command_target(pair),
                    ) ==
                    reference
                  Ok(_) =>
                    store_commands.bind(commands => {
                      @effect_results.effect_command_target_at(
                        commands, position,
                      )
                    })
                    is Some(command) &&
                    physical_equal(
                      @effect_results.effect_result_binding_header(
                        @effect_results.effect_command_target_effect(command),
                      ),
                      header,
                    ) &&
                    @host.client_effect_published_store_target_matches(
                      @checked.checking_environment_wire(environment),
                      command,
                      resolved,
                    )
                }
              Err(WorkLimit) => {
                findings.push(Limit("analysis_budget_exhausted"))
                false
              }
              Err(_) => false
            }
          })
          .unwrap_or(false)
        if !visible {
          findings.push(Unresolved("source_resolution"))
        } else {
          published_store_count += 1
          if original_issue {
            issue_visible = true
          }
        }
        continue
      }
      guard matched && registered_mappings.commands.get(reference) is Some(cid) else {
        findings.push(Unresolved("source_resolution"))
        continue
      }
      if result is Err(_) {
        if original_issue {
          issue_visible = true
        }
        continue
      }
      guard command_inputs is Some(inputs) &&
        @effect_results.effect_command_input_at(inputs, index) is Some(input) else {
        findings.push(Limit("implementation_limit"))
        continue
      }
      let target = @effect_results.effect_command_input_target(input)
      let binding = @effect_results.effect_command_target_effect(target)
      let selected = @effect_results.effect_command_target_contract(target)
      if !physical_equal(
          @effect_results.effect_result_binding_header(binding),
          header,
        ) ||
        @effect_results.effect_result_binding_result(binding) is None ||
        @environment.command_target_id(selected) != reference ||
        @environment.command_target_cid(selected) != cid {
        findings.push(Unresolved("source_resolution"))
      }
      continue
    }
    let mapping = match result {
      Ok(complete) if kind == "delete" ||
        kind == "create" ||
        kind == "update" ||
        kind == "upsert" => {
        // Use the completed rule for this exact retained Effect header.
        let rules = @effect_results.effect_static_candidate_mapping_rules(
          @checked.effect_program_static_effects(complete),
        )
        @effect_results.effect_mapping_rule_at(rules, index).bind(rule => {
          let shape = @effect_results.effect_mapping_rule_effect(rule)
          let binding = @effect_results.effect_mapping_shape_effect(shape)
          guard physical_equal(
              @effect_results.effect_result_binding_header(binding),
              header,
            ) &&
            @effect_results.effect_result_binding_result(binding) is Some(_) else {
            return None
          }
          let (operation, selector, fields) = @environment.mapping_permission_rule(
            @effect_results.effect_mapping_rule_selection(rule),
          )
          guard operation == kind &&
            (kind != "delete" || (selector == "id" && fields.is_empty())) else {
            return None
          }
          Some(
            @environment.mapping_shape_cid(
              @effect_results.effect_mapping_shape_contract(shape),
            ),
          )
        })
      }
      _ => None
    }
    let visible_create = kind == "create" &&
      matched &&
      mapping
      .map(cid => registered_mappings.creates.contains(cid))
      .unwrap_or(false)
    // A published mutation can own CREATE and UPSERT as well as UPDATE.
    // The completed rule above binds the operation to this exact Mapping CID.
    let visible_mutation = (
        kind == "update" || kind == "create" || kind == "upsert"
      ) &&
      matched &&
      mapping
      .map(cid => registered_mappings.mutations.contains(cid))
      .unwrap_or(false)
    registered_mapping = registered_mapping ||
      visible_create ||
      visible_mutation
    if kind != "update" &&
      !(kind == "delete" && mapping is Some(_)) &&
      !visible_create &&
      !visible_mutation {
      // This header retains its original Program stage, not a lowered Query
      // position. Only authored structured input may expose that effects node.
      findings.push(
        ProgramLimit(
          "implementation_limit",
          if input_kind == "program" {
            Some(
              "/stages/" +
              @syntax.effect_header_stage(header).to_string() +
              "/effects",
            )
          } else {
            None
          },
        ),
      )
      continue
    }
    let visible = visible_create ||
      visible_mutation ||
      (match update {
        None => false
        Some(update) => {
          let body = @decode.open_object(@syntax.effect_header_body(header)).unwrap()
          let target = @decode.text(@decode.lookup(body, "target").unwrap()).unwrap()
          match
            @query.resolve_concrete_update_target_binding(
              update,
              target,
              @syntax.effect_header_contract_ref(header),
              1000000,
              effect_kind=kind,
              match_tuple=@decode.lookup(body, "match_tuple") is Some(_),
            ) {
            Ok(_) if kind == "update" => true
            Ok(resolved) =>
              mapping
              .map(expected => {
                @query.resolved_update_target_identity(resolved).1 == expected
              })
              .unwrap_or(true)
            Err(WorkLimit) => {
              findings.push(Limit("analysis_budget_exhausted"))
              false
            }
            Err(_) => false
          }
        }
      })
    if !visible {
      findings.push(Unresolved("source_resolution"))
      continue
    }
    file_delete = file_delete || kind == "delete"
    // A private sibling cannot erase an independently visible typed failure,
    // but a hidden Mapping cannot disclose its expected fields or types.
    if original_issue {
      issue_visible = true
    }
  }
  let stop = match result {
    Ok(complete) => {
      // Unknown or hidden targets do not justify a runtime finding.
      if findings.is_empty() {
        let program = @checked.checked_source_program(
          @checked.effect_program_static_checked_computation(complete),
        )
        let published_store = count > 0 && count == published_store_count
        let allow_registered_command = command_index > 0
        let allow_file_mutation = if registered_mapping || file_delete {
          Some(true)
        } else if @syntax.program_preparation_data(program).external_inputs > 0 {
          // The checked external input does not identify the physical route.
          None
        } else {
          Some(false)
        }
        if !@host.client_program_model_runtime_available(
            @checked.effect_program_static_checked_computation(complete),
            model_installed,
          ) ||
          @host.client_effect_normalization_profile_unavailable(
            complete,
            published_store~,
            allow_file_mutation~,
            allow_registered_command~,
          ) {
          findings.push(Limit("implementation_limit"))
        }
      }
      Report
    }
    Err(issue) if issue_visible =>
      match check_static_effect_type_issue(findings, issue) {
        Some(stop) => stop
        None => {
          findings.push(Limit("implementation_limit"))
          Report
        }
      }
    Err(_) => {
      findings.push(Limit("implementation_limit"))
      Report
    }
  }
  check_outcome_json(findings, stop, context_ref, correlation_ref, documents)
}
