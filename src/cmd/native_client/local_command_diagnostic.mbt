///|
// Presentation of the one irreversible preparation rejection in this command.
// Retain only a closed tag across the original Read return: no Cursor, supplied
// value, diagnostic source, managed text alias or physical receiver escapes.
priv enum LocalCommandDiagnosticKind {
  Unspecified
  ParameterInvalid
  ParameterMissing
  ParameterDeclarations
  ParameterBinding
  ProgramInvalid
  QuerySyntaxInvalid
  ConfigurationInvalid
  UnsupportedPreparation
  FileSitePlacementUnavailable
  PreparationLimit
  SubmittedJournalCapacity
  InputRequired
  PreparationFailed
  PreparationFailedFrontend
  PreparationFailedCheck
  PreparationFailedComputation
  PreparationFailedEffectComputation
  PreparationFailedRequest
  PreparationFailedRequestPreparation
  PreparationFailedNormalizationPreparation
  PreparationFailedNormalization
  PreparationFailedAuthoringPreparation
  PreparationFailedAuthoring
  ReadOnlyEffect
  EffectMappingRuleMismatch
  RunObservationFailed
  RuntimeSequenceSteps
  RuntimeSequenceConfiguration
  RuntimeSequenceOperation
  RuntimeRequirementsGraph
  RuntimeRequirementsInventory
  RuntimeRequirementsPorts
  RuntimeRequirementsCapacity
  RuntimeFragmentWork
  RecordedPreparationRefusal(String, Bool)
  RuntimeRowExecutionLimit
  RuntimeExecutionByteLimit
  RuntimeModelTerminalFailure(@publication.BoundModelHttpFailure)
}

///|
let command_preparation_diagnostic : Ref[LocalCommandDiagnosticKind] = Ref(
  Unspecified,
)

///|
let command_diagnostic_json : Ref[Bool] = Ref(false)

///|
fn local_command_diagnostic_reset() -> Unit {
  command_preparation_diagnostic.val = Unspecified
  command_diagnostic_json.val = false
}

///|
fn local_command_json_selected(matches : @argparse.Matches) -> Bool {
  if matches.flags.get("json").unwrap_or(false) {
    return true
  }
  match matches.subcommand {
    Some((_, child)) => local_command_json_selected(child)
    None => false
  }
}

///|
// Parse failure has no Matches. Select only error presentation from an exact
// standalone flag before `--`. This command grammar has no hyphen-value
// arguments; `=value` and positional text cannot supply this selector. The
// pinned parser alone validates arguments; accepted Matches override this bit.
fn local_command_argument_diagnostic_json(arguments : Array[String]) -> Bool {
  for index in 1..<arguments.length() {
    if arguments[index] == "--" {
      return false
    }
    if arguments[index] == "--json" {
      return true
    }
  }
  false
}

///|
fn local_check_diagnostic_kind(
  diagnostic : @checked.CheckDiagnostic,
) -> LocalCommandDiagnosticKind {
  match @checked.diagnostic_category(diagnostic) {
    InvalidInput =>
      if @checked.diagnostic_origin(diagnostic) == Some(@checked.SuppliedValues) {
        ParameterInvalid
      } else {
        ProgramInvalid
      }
    InvalidConfiguration => ConfigurationInvalid
    UnsupportedImplementation => UnsupportedPreparation
    CompileLimit => PreparationLimit
    MissingInput => InputRequired
    UnclassifiedFailure => PreparationFailedCheck
  }
}

///|
fn local_frontend_diagnostic_kind(
  issue : @frontend.Issue,
) -> LocalCommandDiagnosticKind {
  match issue {
    QuerySyntax({ issue: Syntax(_) | Lexical(_), .. }) => QuerySyntaxInvalid
    QuerySyntax({ issue: Limit(_) | Source(InputLimit), .. }) =>
      PreparationLimit
    InvalidFormat | WrongQueryForm | QuerySyntax(_) => ProgramInvalid
    _ => PreparationFailedFrontend
  }
}

///|
fn local_native_preparation_diagnostic_kind(
  issue : @local_host.NativeClientPreparationIssue,
) -> LocalCommandDiagnosticKind {
  match issue {
    Syntax(_) => ProgramInvalid
    Frontend(issue) => local_frontend_diagnostic_kind(issue)
    Computation(Check(diagnostic)) => local_check_diagnostic_kind(diagnostic)
    Computation(NeedsInputs(requests)) => {
      for index in 0..<@checked.input_request_count(requests) {
        if @checked.input_request_at(requests, index) is Some(request) &&
          request.kind is @checked.ParameterValue(_) {
          return ParameterMissing
        }
      }
      local_check_diagnostic_kind(@checked.input_requests_diagnostic(requests))
    }
    Computation(Syntax(_)) => ProgramInvalid
    Computation(Binding(_)) => ParameterBinding
    Computation(_) => PreparationFailedComputation
    EffectComputation(Static(MappingRules(rule))) =>
      // The original checker already refused the rule. Retain only a closed
      // diagnostic tag, not the requested or configured fields.
      match @stage_results.effect_mapping_rule_issue_kind(rule) {
        Permission(NoMatchingRule) => EffectMappingRuleMismatch
        _ => PreparationFailedEffectComputation
      }
    EffectComputation(_) => PreparationFailedEffectComputation
  }
}

///|
fn[T] local_stop_submitted_preparation(
  issue : @local_host.NativeClientSubmittedPreparationIssue,
) -> T raise ClientStop {
  if issue is RequestNormalization(original) {
    return local_stop_normalization(original)
  }
  command_preparation_diagnostic.val = match issue {
    InvalidSubmittedInput => ProgramInvalid
    SubmittedInputLimit => PreparationLimit
    Declarations(_) => ParameterDeclarations
    Preparation(original) => local_native_preparation_diagnostic_kind(original)
    ReadOnlyEffect => ReadOnlyEffect
    Request(CheckOutcome(outcome)) =>
      match outcome {
        @checked.Rejected(diagnostic) => local_check_diagnostic_kind(diagnostic)
        @checked.NeedsInputs(requests) =>
          local_check_diagnostic_kind(
            @checked.input_requests_diagnostic(requests),
          )
        @checked.Checked(_) => PreparationFailedRequest
      }
    Request(QuerySyntax(Frontend(issue))) =>
      local_frontend_diagnostic_kind(issue)
    Request(Preparation(ProgramCheck(EffectCompilation(original)))) =>
      match
        local_native_preparation_diagnostic_kind(EffectComputation(original)) {
        EffectMappingRuleMismatch => EffectMappingRuleMismatch
        _ => PreparationFailedRequest
      }
    Request(_) | StructuralRefusal(_) => PreparationFailedRequest
    RequestPreparation(_) => PreparationFailedRequestPreparation
    RequestBranchUnavailable => UnsupportedPreparation
    RequestNormalization(_) => PreparationFailed
    RequestAuthoring(Preparation(_)) => PreparationFailedAuthoringPreparation
    RequestAuthoring(Authoring(_)) => PreparationFailedAuthoring
  }
  // The existing caller propagates this rejection; it never retries another
  // checker. Preserve its old private carrier and cleanup routing unchanged.
  stop("LocalPreparationNotReady")
}

///|
fn[T] local_stop_native_preparation(
  issue : @local_host.NativeClientPreparationIssue,
) -> T raise ClientStop {
  command_preparation_diagnostic.val = local_native_preparation_diagnostic_kind(
    issue,
  )
  stop("LocalPreparationNotReady")
}

///|
// Project only this original typed requirements refusal. The public diagnostic
// keeps closed phase/dimension text, never Debug, SQL, paths or error payloads.
fn[T] local_stop_runtime_requirements(
  issue : @local_values.ClientLocalRequirementsIssue,
) -> T raise ClientStop {
  command_preparation_diagnostic.val = match issue {
    SequencePreparation(Sequence(SequenceLimit)) => RuntimeSequenceSteps
    SequencePreparation(Sequence(InvalidSequenceLimits)) =>
      RuntimeSequenceConfiguration
    SequencePreparation(_) => RuntimeSequenceOperation
    GraphShape | ModelOccurrencesPresent => RuntimeRequirementsGraph
    ModelOccurrencesUnavailable
    | SequenceCount
    | MissingDataEdge
    | InvalidDataEdge => RuntimeRequirementsInventory
    InputPortCountLimit => RuntimeRequirementsPorts
    CapacityQuoteUnavailable => RuntimeRequirementsCapacity
  }
  stop("LocalPreparationNotReady")
}

///|
fn local_recorded_preparation_refusal(
  code : String,
  classification : String,
  describe_plain~ : Bool,
) -> ClientStop {
  let problem = @run_host.client_submission_problem_view(code, classification)
  if !command_diagnostic_json.val && !describe_plain {
    return ClientStop(problem.0)
  }
  if problem ==
    @local_values.ClientLocalInitialRequirementsRefusal::RuntimeFragmentWork.problem() {
    command_preparation_diagnostic.val = RuntimeFragmentWork
  } else if command_diagnostic_json.val ||
    problem ==
    @local_values.ClientLocalInitialRequirementsRefusal::ValuesLimit.problem() {
    // The saved public code may identify a class rather than an exact cause.
    command_preparation_diagnostic.val = RecordedPreparationRefusal(
      problem.0,
      problem.1 == "implementation_limit",
    )
  }
  ClientStop(problem.0)
}

///|
fn[T] local_stop_recorded_preparation_refusal(
  code : String,
  classification : String,
) -> T raise ClientStop {
  raise local_recorded_preparation_refusal(
    code,
    classification,
    describe_plain=true,
  )
}

///|
fn local_command_primary_diagnostic(message : String) -> (String, String) {
  match command_preparation_diagnostic.val {
    Unspecified | RunObservationFailed => ("ACTQL_E_COMMAND_FAILED", message)
    RuntimeFragmentWork =>
      (
        @local_values.ClientLocalInitialRequirementsRefusal::RuntimeFragmentWork.problem().0,
        "The runtime fragment exceeds the installed work limit.",
      )
    RecordedPreparationRefusal(code, implementation_limit) =>
      (
        code,
        if implementation_limit {
          "The original input could not be prepared with the installed implementation limits."
        } else {
          "The original input could not be prepared."
        },
      )
    ParameterInvalid =>
      (
        "ACTQL_E_PARAMETER_INVALID", "A supplied parameter does not match its declared type or constraints.",
      )
    ParameterMissing =>
      (
        "ACTQL_E_PARAMETER_MISSING", "A required declared parameter has no supplied value or default.",
      )
    ParameterDeclarations =>
      (
        "ACTQL_E_PARAMETER_DECLARATIONS", "The original parameter declarations could not be admitted.",
      )
    ParameterBinding =>
      (
        "ACTQL_E_PARAMETER_BINDING", "The original parameter binding could not be completed.",
      )
    QuerySyntaxInvalid =>
      (
        "ACTQL_E_PROGRAM_INVALID", "The query syntax is invalid. Run actql check with the same input and format for syntax diagnostics.",
      )
    ProgramInvalid =>
      ("ACTQL_E_PROGRAM_INVALID", "The original Program input is invalid.")
    ConfigurationInvalid =>
      (
        "ACTQL_E_CONFIGURATION_INVALID", "The original preparation configuration is invalid.",
      )
    UnsupportedPreparation =>
      (
        "ACTQL_E_PREPARATION_UNSUPPORTED", "The selected implementation does not support the original preparation.",
      )
    FileSitePlacementUnavailable =>
      (
        "ACTQL_E_PREPARATION_UNSUPPORTED", "The adopted Host selects separate-Site File placement. This CLI has no active gateway for that placement.",
      )
    PreparationLimit =>
      (
        "ACTQL_E_PREPARATION_LIMIT", "An original preparation limit was exceeded.",
      )
    SubmittedJournalCapacity =>
      (
        "ACTQL_E_PREPARATION_LIMIT", "The submitted Program exceeds the 262144-byte submission Journal record limit.",
      )
    InputRequired =>
      (
        "ACTQL_E_INPUT_REQUIRED", "The original preparation requires more input.",
      )
    EffectMappingRuleMismatch =>
      (
        "ACTQL_E_EFFECT_MAPPING_RULE_MISMATCH", "No Mapping permission rule matches the Effect operation, selector and exact write field set. For Mock UPDATE, match SET to update_fields (default: writable_fields).",
      )
    PreparationFailed =>
      (
        "ACTQL_E_PREPARATION_FAILED", "The original preparation could not be completed.",
      )
    // Complete static messages keep the original public prefix and consume
    // the existing 256-scalar/4096-byte presentation bounds. These nullary
    // cases reuse the same diagnostic slot: no retained payload or new root.
    PreparationFailedFrontend =>
      (
        "ACTQL_E_PREPARATION_FAILED", "The original preparation could not be completed. [Frontend]",
      )
    PreparationFailedCheck =>
      (
        "ACTQL_E_PREPARATION_FAILED", "The original preparation could not be completed. [Check:UnclassifiedFailure]",
      )
    PreparationFailedComputation =>
      (
        "ACTQL_E_PREPARATION_FAILED", "The original preparation could not be completed. [Preparation:Computation]",
      )
    PreparationFailedEffectComputation =>
      (
        "ACTQL_E_PREPARATION_FAILED", "The original preparation could not be completed. [Preparation:EffectComputation]",
      )
    PreparationFailedRequest =>
      (
        "ACTQL_E_PREPARATION_FAILED", "The original preparation could not be completed. [Request]",
      )
    PreparationFailedRequestPreparation =>
      (
        "ACTQL_E_PREPARATION_FAILED", "The original preparation could not be completed. [RequestPreparation]",
      )
    PreparationFailedNormalizationPreparation =>
      (
        "ACTQL_E_PREPARATION_FAILED", "The original preparation could not be completed. [RequestNormalization:Preparation]",
      )
    PreparationFailedNormalization =>
      (
        "ACTQL_E_PREPARATION_FAILED", "The original preparation could not be completed. [RequestNormalization:Normalization]",
      )
    PreparationFailedAuthoringPreparation =>
      (
        "ACTQL_E_PREPARATION_FAILED", "The original preparation could not be completed. [RequestAuthoring:Preparation]",
      )
    PreparationFailedAuthoring =>
      (
        "ACTQL_E_PREPARATION_FAILED", "The original preparation could not be completed. [RequestAuthoring:Authoring]",
      )
    ReadOnlyEffect =>
      ("ACTQL_E_READ_ONLY_EFFECT", "The read-only request contains an Effect.")
    RuntimeSequenceSteps =>
      (
        "ACTQL_E_PREPARATION_LIMIT", "Runtime sequence preparation exceeded its selected step bound.",
      )
    RuntimeSequenceConfiguration =>
      (
        "ACTQL_E_CONFIGURATION_INVALID", "Runtime sequence preparation has invalid selected limits.",
      )
    RuntimeSequenceOperation =>
      (
        "ACTQL_E_PREPARATION_FAILED", "Runtime sequence preparation could not be completed.",
      )
    RuntimeRequirementsGraph =>
      (
        "ACTQL_E_PREPARATION_UNSUPPORTED", "The selected runtime requirements entry cannot retain this graph shape.",
      )
    RuntimeRequirementsInventory =>
      (
        "ACTQL_E_PREPARATION_FAILED", "Runtime requirements could not retain the original task and input-port inventory.",
      )
    RuntimeRequirementsPorts =>
      (
        "ACTQL_E_PREPARATION_LIMIT", "Runtime requirements exceeded the selected input-port count bound.",
      )
    RuntimeRequirementsCapacity =>
      (
        "ACTQL_E_PREPARATION_FAILED", "Runtime demand capacity quoting is unavailable; no budget dimension was established.",
      )
    RuntimeRowExecutionLimit =>
      (
        "ACTQL_E_EXECUTION_LIMIT", "Local row execution exceeded its admitted row or workspace limit.",
      )
    RuntimeExecutionByteLimit => ("ACTQL_E_EXECUTION_LIMIT", message)
    RuntimeModelTerminalFailure(proof) =>
      @publication.model_http_failure_diagnostic(proof)
  }
}

///|
fn local_effect_proposal_failure_message(
  message : String,
  primary : LocalCommandPreparationIssue?,
) -> String {
  guard message == "LocalOriginalEffectProposalsUnavailable" &&
    primary
    is Some(
      CommandBusinessEffectProposals(HostExecution(execution)) as original,
    ) else {
    return message
  }
  let labelled = message + ":" + command_preparation_cleanup_cause(original)
  match execution {
    Driver(issue) => {
      let (name, _) = @local_driver.local_dispatch_failure_diagnostic(issue)
      local_driver_capacity_message(labelled + ":" + name, issue)
    }
    _ => labelled
  }
}

///|
// Fixed preparation messages contain no supplied values or authored text.
// Other original command messages are bounded and quoted for terminal safety.
fn local_command_failure_text(
  message : String,
  json : Bool,
  primary~ : LocalCommandPreparationIssue? = None,
) -> String {
  // Borrow the already retained first failure before command cleanup. Only
  // specific legacy failures disclose their closed constructor labels.
  let message = if message == "LocalCheckpointOriginalUnavailable" ||
    message == "LocalCheckpointResolutionUnavailable" {
    match primary {
      None => message
      Some(original) => {
        let cause = match original {
          CommandAdoption(issue) =>
            "Adoption:" + local_publisher_adoption_issue_code(issue, 0)
          CommandSavedResolution(SavedResolutionSigning(issue)) => {
            let cause = match issue {
              OriginalSigningUnavailable => "Unavailable"
              OriginalSigningOriginal(issue) =>
                "Original:" + local_publisher_adoption_issue_code(issue, 0)
              OriginalSigningJournal(issue) =>
                "Journal:" + local_publisher_journal_issue_code(issue, 0)
              OriginalSigningProof(ProofOriginal(issue)) =>
                "ProofJournal:" + local_publisher_journal_issue_code(issue, 0)
              OriginalSigningProof(_) => "Proof"
              OriginalSigningCredential(_) => "Credential"
              OriginalSigningPhysical(_) => "Physical"
            }
            "SavedResolutionSigning:" + cause
          }
          CommandSavedResolution(SavedResolutionOriginal(issue)) =>
            "SavedResolutionOriginal:" +
            local_publisher_adoption_issue_code(issue, 0)
          CommandBusinessEffectAcceptance(Materials(issue)) => {
            let cause = match issue {
              Input(_) => "Input"
              Program(_) => "Program"
              Compilation(_) => "Compilation"
              Binding(_) => "Binding"
              RunMismatch => "RunMismatch"
              Request(_) => "Request"
              Normalization(_) => "Normalization"
              TargetSelection(_) => "TargetSelection"
            }
            "EffectAcceptanceMaterials:" + cause
          }
          other => command_preparation_cleanup_cause(other)
        }
        message + ":" + cause
      }
    }
  } else if message == "LocalOriginalEffectReviewPersistenceUnavailable" &&
    primary is Some(CommandBusinessModel(issue) as original) {
    let cause = match issue {
      Original(
        Closed
        | ConfigurationLimit
        | Fenced
        | OriginalResourceScopePending as adoption,
      ) => "Original:" + local_publisher_adoption_issue_code(adoption, 0)
      Original(OriginalResources(resources)) =>
        "Original:OriginalResources:" +
        local_publisher_resources_issue_code(resources, 0)
      Original(OriginalResourceLeave(_, resources)) =>
        "Original:OriginalResourceLeave:" +
        local_publisher_resources_issue_code(resources, 0)
      Original(Journal(journal)) =>
        "Original:Journal:" + local_publisher_journal_issue_code(journal, 0)
      Review(Binding(_)) => "Review:Binding"
      Review(Checkpoint(_)) => "Review:Checkpoint"
      Review(PreviewInventory) => "Review:PreviewInventory"
      Review(PrivateLayout) => "Review:PrivateLayout"
      Review(PrivateResultLayout) => "Review:PrivateLayout:ResultPayload"
      Review(PrivateRecordLayout(role, issue)) => {
        let name = match role {
          Capture => "Capture"
          Preview => "Preview"
          Continuation => "Continuation"
          Checkpoint => "Checkpoint"
        }
        let reason = match issue {
          StoreUnavailable => "StoreUnavailable"
          Plaintext(LimitExceeded) => "PlaintextLimit"
          Plaintext(InvalidLimit) => "InvalidPlaintextLimit"
          Plaintext(MalformedUtf16(_)) => "MalformedUtf16"
          Geometry => "Geometry"
          RecordLimit(plaintext_bytes~, envelope_bytes~, max_record_bytes~) =>
            "RecordLimit:\{plaintext_bytes}:\{envelope_bytes}:\{max_record_bytes}"
        }
        "Review:PrivateLayout:" + name + ":" + reason
      }
      Review(Projection(issue)) =>
        "Review:Projection:" +
        (match issue {
          InvalidLimits => "InvalidLimits"
          InvalidPolicy => "InvalidPolicy"
          ForeignPreview => "ForeignPreview"
          InsufficientEvidence(_, _) => "InsufficientEvidence"
          Preview(_) => "Preview"
          Evidence(RunEvidenceInvalidWire) => "Evidence:InvalidWire"
          Evidence(RunEvidenceEncoding) => "Evidence:Encoding"
          Evidence(_) => "Evidence"
          Encoding => "Encoding"
          DisplayLimit => "DisplayLimit"
        })
      Review(ContinuationEncoding(issue)) =>
        "Review:ContinuationEncoding:" +
        (match issue {
          InvalidStructure => "InvalidStructure"
          InvalidUnicode => "InvalidUnicode"
          InvalidNumber => "InvalidNumber"
          OutputLimit => "OutputLimit"
          ClosedWriter => "ClosedWriter"
        })
      Review(Journal(PublicationObservation(store))) =>
        "Review:Journal:PublicationObservation:" +
        (match store {
          Database(sqlite) =>
            "Database:" + local_publisher_sqlite_issue_code(sqlite, 0)
          _ => command_preparation_cleanup_cause(CommandBusinessStore(store))
        })
      Review(Journal(journal)) =>
        "Review:Journal:" + local_publisher_journal_issue_code(journal, 0)
      Store(Database(sqlite)) =>
        "Store:Database:" + local_publisher_sqlite_issue_code(sqlite, 0)
      Store(store) =>
        "Store:" +
        command_preparation_cleanup_cause(CommandBusinessStore(store))
      _ => command_preparation_cleanup_cause(original)
    }
    message + ":" + cause
  } else {
    local_effect_proposal_failure_message(message, primary)
  }
  // Legacy failures can carry complete cancellation/Unknown or saved-Run
  // recovery metadata. Only the original typed preparation rejection selects
  // the new format; never parse, quote or truncate the legacy carrier.
  if command_preparation_diagnostic.val is Unspecified {
    return "actql-native-client: " + message
  }
  let (code, original_message) = local_command_primary_diagnostic(message)
  // This closed byte refusal includes only measured quantities and the
  // original submission's public lookup IDs. Keep both IDs in the reply.
  let max_message_scalars = if command_preparation_diagnostic.val
    is RuntimeExecutionByteLimit {
    4096
  } else {
    256
  }
  local_command_diagnostic_text(
    code,
    original_message,
    json,
    max_message_scalars~,
  )
}

///|
fn local_command_diagnostic_text(
  code : String,
  message : String,
  json : Bool,
  max_message_scalars~ : Int32 = 256,
) -> String {
  let bounded = StringBuilder()
  let mut count = 0
  for scalar in message.iter() {
    if count == max_message_scalars {
      bounded.write_string("…")
      break
    }
    bounded.write_char(scalar)
    count += 1
  }
  let text = bounded.to_string()
  if json {
    encode_request_json(
      Json::object(
        Map([("code", Json::string(code)), ("message", Json::string(text))]),
      ),
      4096,
    ) catch {
      ClientStop(_) =>
        // Codes are closed caller constants. Keep the original code if an
        // original message cannot be encoded.
        "{\"code\":\"" +
        code +
        "\",\"message\":\"The command failed; its diagnostic message could not be encoded.\"}"
    }
  } else {
    let quoted = encode_request_json(Json::string(text), 4096) catch {
      ClientStop(_) => "\"The command diagnostic could not be encoded.\""
    }
    "actql-native-client: " + code + ": " + quoted
  }
}

///|
// Add only closed primary read advice. The original failure and all Reader/Root
// custody stay with their owner; OS strings and protected paths are not facts.
fn local_bounded_file_diagnostic_message(
  original : String,
  issue : @files.NativeBoundedTextIssue,
) -> String {
  let hint = match issue {
    Missing =>
      Some(
        "The input file is missing. Check the selected file and configuration.",
      )
    CapacityExceeded =>
      Some("The input file does not fit the configured read limit.")
    InvalidUtf8 => Some("The input file is not valid UTF-8. Use UTF-8 text.")
    _ => None
  }
  match hint {
    Some(hint) => original + ": " + hint
    None => original
  }
}

///|
fn[T] local_stop_normalization(
  issue : @local_values.ClientRequestNormalizationIssue,
) -> T raise ClientStop {
  command_preparation_diagnostic.val = match issue {
    Normalization(CommonInventory(BudgetExceeded)) => PreparationLimit
    Normalization(CommonInventory(InvalidLimits))
    | Normalization(Evidence(RunEvidenceInvalidLimits)) => ConfigurationInvalid
    Normalization(CommonInventory(UnsupportedRequirement | CompletionObserved)) =>
      UnsupportedPreparation
    Preparation(_) => PreparationFailedNormalizationPreparation
    Normalization(_) => PreparationFailedNormalization
  }
  stop("LocalOriginalNormalizationNotInstalled")
}
