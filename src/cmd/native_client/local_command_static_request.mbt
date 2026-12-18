///|
fn native_static_explanation_value(
  report : Result[String, @local_values.ClientRequestStaticContextIssue],
) -> String raise ClientStop {
  match report {
    Err(@local_values.Preparation(issue)) =>
      local_stop_submitted_preparation(@local_host.RequestPreparation(issue))
    Err(
      @local_values.Encoding(_)
      | @local_values.Presentation(ExplanationPresentationLimit),
    ) => stop("LocalStaticExplanationLimit")
    Err(_) => stop("LocalStaticExplanationUnavailable")
    Ok(value) => value
  }
}

///|
fn LocalCommandPreparationOriginal::check_original_request(
  self : Self,
  host : @local_host.NativeLocalHostConnection,
  capture : @local_host.NativeLocalJournalCapture,
  crypto : @local_crypto.Library,
  configuration : LocalCommandConfiguration,
  root : String,
  child : @argparse.Matches,
) -> String raise ClientStop {
  // Bind the installed metadata before checking. Provider payloads still
  // belong to the execution path.
  self.bind_project_mock_runtime(
    self.runtime.unwrap_or_else(() => stop("LocalBusinessOriginalUnavailable")),
    capture,
    configuration.settings.principal,
  )
  let context = local_check_context(
    host,
    crypto,
    configuration.configuration_name,
    capture=Some(capture),
    configuration=Some(configuration),
  )
  let input = self.prepare_static_request(capture, root, child)
  let wire = context.project_request(self, capture, input, false)
  command_check_invalid_exit.val = local_check_invalid_exit(wire)
  local_check_reply(
    wire,
    child.flags.get("json").unwrap_or(false),
    input.document,
  )
}

///|
fn LocalCommandPreparationOriginal::explain_original_request(
  self : Self,
  host : @local_host.NativeLocalHostConnection,
  capture : @local_host.NativeLocalJournalCapture,
  crypto : @local_crypto.Library,
  configuration : LocalCommandConfiguration,
  root : String,
  child : @argparse.Matches,
  installed_contracts : @local_values.ClientInstalledSequenceContracts?,
) -> String raise ClientStop {
  let settings = configuration.settings
  let explanation_current = if native_static_explanation_selected(child) {
    let scope = local_host_result(
      capture.authority_scope_cid_in_original_read(
        settings.principal,
        settings.connection,
      ),
    )
    let current = () => {
      local_captured_run_operation_allowed(capture, settings, scope, "read")
    }
    if !current() {
      stop("LocalRunStateReadAuthorizationDenied")
    }
    Some(current)
  } else {
    None
  }
  self.bind_project_mock_runtime(
    self.runtime.unwrap_or_else(() => stop("LocalBusinessOriginalUnavailable")),
    capture,
    settings.principal,
  )
  let context = local_check_context(
    host,
    crypto,
    configuration.configuration_name,
    capture=Some(capture),
    configuration=Some(configuration),
  )
  let input = self.prepare_static_request(capture, root, child)
  context.project_request(
    self,
    capture,
    input,
    true,
    installed_contracts~,
    explanation_current~,
  )
}

///|
// A static command uses the SAME existing Request facility as its compiler,
// without admitting an intent/Run or constructing a module/provider/Engine.
fn LocalCommandPreparationOriginal::prepare_static_request(
  self : LocalCommandPreparationOriginal,
  capture : @local_host.NativeLocalJournalCapture,
  root : String,
  child : @argparse.Matches,
) -> LocalCheckInput raise ClientStop {
  let producer : LocalCommandBusinessInput = {
    root,
    operation: "check",
    arguments: child,
    retained_intent: None,
  }
  command_preparation_result(
    self.prepare_business_request_capacity(capture, producer),
  )
  self.begin_business_request(capture)
  self.with_business_request(capture, () => {
    let format = @frontend.select_format(required(child, "format")).unwrap_or_else(() => {
        stop("UnsupportedLocalSourceFormat")
      },
    )
    // Raw malformed Parameters and Programs belong to the checker report.
    // The Reader observes each generation before its original construction;
    // there is no JSON precheck, whole-intent capture or fixed64KiB support gate.
    let parameters = optional(child, "parameters-file").map(name => {
      self.business_input_text(producer, name, false)
    })
    let declarations = optional(child, "parameter-declarations-file").map(name => {
      self.business_input_text(producer, name, false)
    })
    if declarations is Some(_) && format != Sql && format != Text {
      stop("external declarations require aql-text or sql")
    }
    {
      document: self.business_input_text(
        producer,
        required(child, "program-file"),
        false,
      ),
      format,
      declarations,
      parameters,
    }
  })
}

///|
fn LocalCheckContext::project_request(
  self : LocalCheckContext,
  original : LocalCommandPreparationOriginal,
  capture : @local_host.NativeLocalJournalCapture,
  input : LocalCheckInput,
  explain : Bool,
  installed_contracts~ : @local_values.ClientInstalledSequenceContracts? = None,
  explanation_current~ : (() -> Bool)? = None,
) -> String raise ClientStop {
  guard original.business is Some(business) &&
    business.request_input is Some(producer) &&
    business.request_parent is Some(parent) else {
    stop("LocalRequestPreparationUnavailable")
  }
  // Trusted Host metadata stays bound to the original Read/current boundary.
  if !self.current() {
    stop("LocalCheckContextUnavailable")
  }
  if explanation_current is Some(current) && (!explain || !current()) {
    stop("LocalRunStateReadAuthorizationDenied")
  }
  let (publication, publication_wire) = local_command_project_publication(
    self.environment,
    checking=if explain { None } else { Some((capture, self.audience)) },
  )
  let correlation = "corr:" +
    local_check_hex(
      self.crypto
      .random_bytes(16)
      .unwrap_or_else(() => stop("LocalCheckContextUnavailable")),
    )
  let reference = self.reference(
    input,
    visible_publication=if explain { None } else { Some(publication_wire) },
  )
  let kind = if input.format == Json || input.format == Yaml {
    "program"
  } else {
    "text"
  }
  let revision = self.revision(
    if kind == "program" {
      "program"
    } else {
      "source"
    },
    input.document,
  )
  let declarations_revision = if kind == "program" {
    Some(revision)
  } else {
    input.declarations.map(body => self.revision("parameter_declarations", body))
  }
  let parameters_revision = input.parameters.map(body => {
    self.revision("parameters", body)
  })
  let bytes = @utf8.encode(input.document).length()
  let declaration_bytes = input.declarations
    .map(body => @utf8.encode(body).length())
    .unwrap_or(0)
  let parameter_bytes = input.parameters
    .map(body => @utf8.encode(body).length())
    .unwrap_or(0)
  let report = original.with_business_request(capture, () => {
    let checked = Ok(
      @local_values.prepare_request_native_document_check(
        parent,
        producer,
        input.document,
        input.format,
        input.parameters,
        input.declarations,
        self.environment,
        publication,
        static_check=!explain,
      ),
    ) catch {
      issue => Err(issue)
    }
    if explain {
      match checked {
        Err(issue) =>
          local_stop_submitted_preparation(@local_host.Request(issue))
        Ok(_) => ()
      }
      let kind = @local_values.finish_request_checked_computation(
        parent,
        producer,
        self.environment,
        publication,
      ) catch {
        issue => local_stop_submitted_preparation(@local_host.Request(issue))
      }
      let view = if kind == @local_values.Effect {
        guard business.request_body is None else {
          stop("LocalBusinessOriginalUnavailable")
        }
        let body = match
          @local_host.borrow_native_client_request_plan_input(parent, producer) {
          Err(issue) => local_stop_submitted_preparation(issue)
          Ok(value) => value
        }
        // Retain before any Graph constructor. Existing command cleanup owns
        // this same token on failure/current loss or an unacknowledged return.
        business.request_body = Some(body)
        guard body is @local_host.Effect(borrow) &&
          @initial_resources.preparation_body_borrow_value(borrow)
          is Some(prepared) else {
          stop("LocalBusinessOriginalUnavailable")
        }
        let occurrences = @run_host.prepared_client_effect_infer_occurrences(
          prepared,
        ).unwrap_or_else(() => stop("LocalOriginalModelUnavailable"))
        let models = if occurrences.is_empty() {
          []
        } else {
          guard original.project is Some(project) &&
            project.mock_declarations is Some(mock) &&
            installed_contracts is Some(contracts) else {
            stop("LocalOriginalModelUnavailable")
          }
          match
            mock.prepare_request_models(
              parent,
              producer,
              kind~,
              occurrences,
              self.environment,
              contracts,
            ) {
            ModelsPrepared(value) => value
            ModelPlanDeclined(issue) => {
              original.retain_primary(CommandBusinessModelGraph(issue))
              stop("LocalOriginalModelGraphUnavailable")
            }
          }
        }
        let infers = models.map(value => value.graph)
        let view = if explanation_current is Some(_) {
          // The original Journal Read is suspended during compiler work.
          // Account calls stay on the entered Read outside this callback.
          let policy = @local_values.client_local_preparation_initial_limits(
            @local_values.client_local_resource_policy(),
          ).unwrap_or_else(() => stop("LocalStaticExplanationUnavailable"))
          let report = match
            native_static_explanation_language(producer.arguments) {
            None =>
              @local_values.request_prepared_static_effect_explanation_wire(
                parent,
                producer,
                native_request_manifests,
                65536,
                8192,
                64,
                policy.planning_work,
                infers~,
              )
            Some(language) =>
              @local_values.request_prepared_static_effect_explanation_narrative(
                parent,
                producer,
                native_request_manifests,
                65536,
                8192,
                64,
                policy.planning_work,
                language,
                infers~,
              )
          }
          native_static_explanation_value(report)
        } else {
          @local_values.request_prepared_static_plan_view(
            parent,
            producer,
            native_request_manifests,
            65536,
            8192,
            64,
            infers~,
          ) catch {
            issue =>
              local_stop_submitted_preparation(@local_host.Request(issue))
          }
        }
        @local_host.return_native_client_submitted_request_body(body).unwrap_or_else(() => {
            stop("LocalRequestBodyReturnPending")
          },
        )
        |> ignore
        business.request_body = None
        view
      } else if explanation_current is Some(_) {
        guard business.request_body is None else {
          stop("LocalBusinessOriginalUnavailable")
        }
        let body = match
          @local_host.borrow_native_client_request_plan_input(parent, producer) {
          Err(issue) => local_stop_submitted_preparation(issue)
          Ok(value) => value
        }
        business.request_body = Some(body)
        guard body is @local_host.Program(borrow) &&
          @initial_resources.preparation_body_borrow_value(borrow)
          is Some(prepared) else {
          stop("LocalBusinessOriginalUnavailable")
        }
        let occurrences = @run_host.prepared_client_composed_infer_occurrences(
          prepared,
        ).unwrap_or_else(() => stop("LocalOriginalModelUnavailable"))
        let infers = if occurrences.is_empty() {
          []
        } else {
          guard original.project is Some(project) &&
            project.mock_declarations is Some(mock) &&
            installed_contracts is Some(contracts) else {
            stop("LocalOriginalModelUnavailable")
          }
          // Switch the inventory loan to the existing Model Plan loan on
          // this same Request before graph construction.
          @local_host.return_native_client_submitted_request_body(body).unwrap_or_else(() => {
              stop("LocalRequestBodyReturnPending")
            },
          )
          |> ignore
          business.request_body = None
          let selected_body = match
            @local_host.borrow_native_client_model_plan_input(parent, producer) {
            Err(issue) =>
              local_stop_submitted_preparation(
                @local_host.RequestPreparation(issue),
              )
            Ok(value) => value
          }
          business.request_body = Some(selected_body)
          guard selected_body is @local_host.Program(model) &&
            @initial_resources.preparation_body_borrow_value(model)
            is Some(selected) &&
            physical_equal(prepared, selected) else {
            stop("LocalBusinessOriginalUnavailable")
          }
          match
            mock.prepare_request_models(
              parent,
              producer,
              kind~,
              occurrences,
              self.environment,
              contracts,
            ) {
            ModelsPrepared(value) => value.map(original => original.graph)
            ModelPlanDeclined(issue) => {
              original.retain_primary(CommandBusinessModelGraph(issue))
              stop("LocalOriginalModelGraphUnavailable")
            }
          }
        }
        let policy = @local_values.client_local_preparation_initial_limits(
          @local_values.client_local_resource_policy(),
        ).unwrap_or_else(() => stop("LocalStaticExplanationUnavailable"))
        let reply = native_static_explanation_value(
          @local_values.request_prepared_static_pure_explanation_output(
            parent,
            producer,
            native_request_manifests,
            65536,
            8192,
            64,
            policy.planning_work,
            native_static_explanation_language(producer.arguments),
            infers~,
          ),
        )
        let retained = business.request_body.unwrap_or_else(() => {
          stop("LocalBusinessOriginalUnavailable")
        })
        @local_host.return_native_client_submitted_request_body(retained).unwrap_or_else(() => {
            stop("LocalRequestBodyReturnPending")
          },
        )
        |> ignore
        business.request_body = None
        reply
      } else {
        @local_values.request_prepared_static_plan_view(
          parent, producer, native_request_manifests, 65536, 8192, 64,
        ) catch {
          issue => local_stop_submitted_preparation(@local_host.Request(issue))
        }
      }
      if explanation_current is Some(_) {
        return view
      }
      return local_explain_reply(
        view,
        producer.arguments.flags.get("json").unwrap_or(false),
        verbose=producer.arguments.flags.get("verbose").unwrap_or(false),
      )
    }
    let wire = match checked {
      Ok(_) =>
        @local_values.project_request_completed_check_outcome(
          parent,
          producer,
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
          original_parameters=input.parameters,
          original_document=if kind == "program" {
            Some(input.document)
          } else {
            None
          },
          document_format=if input.format == Yaml {
            @syntax.Yaml
          } else {
            @syntax.Json
          },
        )
        .unwrap_or_else(() => stop("LocalCheckReportUnavailable"))
        .unwrap_or_else(() => stop("LocalCheckReportUnavailable"))
      Err(issue) => {
        let input_issue = match issue {
          @local_values.Preparation(@local_values.ParameterDeclarations(value)) =>
            Some(@preparation.OriginalParameterDeclarationInput(value))
          @local_values.Preparation(@local_values.ParameterSource(value)) =>
            Some(@preparation.OriginalDeclarationInput(value))
          @local_values.Preparation(@local_values.Parameters(value)) =>
            Some(@preparation.OriginalParametersIssue(value))
          @local_values.Preparation(
            @local_values.ProgramJson(@local_values.Syntax(value)),
          ) => Some(@preparation.OriginalProgramIssue(value))
          @local_values.Publication(
            @source_publication.Publication(@source_publication.Declarations),
          ) => Some(@preparation.OriginalDeclarationsIssue)
          _ => None
        }
        match input_issue {
          Some(value) => {
            @local_values.reserve_request_native_static_observation(
              parent,
              producer,
              publication_wire,
              input.document.length().to_int64() +
              input.parameters
              .map(body => body.length().to_int64())
              .unwrap_or(0L) +
              input.declarations
              .map(body => body.length().to_int64())
              .unwrap_or(0L),
            ).unwrap_or_else(() => stop("LocalCheckReportCapacityUnavailable"))
            @preparation.client_program_project_original_input_issue(
              value,
              input.document,
              if input.format == Yaml {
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
            )
          }
          None =>
            @local_values.project_request_check_outcome(
              parent,
              producer,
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
              original_parameters=input.parameters,
              original_document=if kind == "program" {
                Some(input.document)
              } else {
                None
              },
              document_format=if input.format == Yaml {
                @syntax.Yaml
              } else {
                @syntax.Json
              },
            )
            .unwrap_or_else(() => stop("LocalCheckReportUnavailable"))
            .unwrap_or_else(() => stop("LocalCheckReportUnavailable"))
        }
      }
    }
    wire
  })
  if !self.current() {
    stop("LocalCheckContextUnavailable")
  }
  if explanation_current is Some(current) && !current() {
    stop("LocalRunStateReadAuthorizationDenied")
  }
  report
}
