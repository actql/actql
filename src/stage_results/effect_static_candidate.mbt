///|
#derive(Eq, Debug)
pub(all) struct EffectStaticCandidateLimits {
  max_members : Int32
  max_work : Int32
  max_admission_nodes : Int32
  max_admission_depth : Int32
  max_admission_text_bytes : Int32
}

///|
pub(all) enum EffectStaticCandidateIssue {
  InvalidLimits
  MemberLimit
  ForeignEnvironment
  WorkLimit
  Results(EffectResultBindingIssue)
  MappingShapes(EffectMappingShapeIssue)
  MappingRules(EffectMappingRuleIssue)
  MappingLiterals(EffectMappingLiteralIssue)
  CommandTargets(EffectCommandTargetIssue)
  CommandInputs(EffectCommandInputIssue)
  IncompleteInventory
}

///|
#derive(Eq, Debug)
pub(all) enum EffectStaticCheckDisposition {
  InvalidProgram
  UnsupportedProgram
  ProtectedTarget
  ProtectedContextFailure
  AnalysisBudget
  InvalidContext
  InternalCheckFailure
  Unclassified
  MappingRuleMismatch
}

///|
/// Classify the original static check before a Run or an Effect exists.
/// Installed contract faults and budgets do not establish an authored refusal.
pub fn effect_static_check_disposition(
  issue : EffectStaticCandidateIssue,
) -> EffectStaticCheckDisposition {
  match issue {
    InvalidLimits
    | MemberLimit
    | ForeignEnvironment
    | WorkLimit
    | IncompleteInventory => Unclassified
    Results(issue) =>
      match issue.kind {
        InvalidLimits | WorkLimit | ForeignProgram => Unclassified
        MissingResult | MissingField | InvalidCommandTarget =>
          if issue.command {
            InvalidProgram
          } else {
            UnsupportedProgram
          }
        MissingTableInput
        | UnsupportedTableInput
        | InvalidCommandIdentifier
        | InvalidCommandInputKey => UnsupportedProgram
      }
    MappingShapes(issue) =>
      match effect_mapping_shape_issue_kind(issue) {
        MissingMapping => InvalidProgram
        TargetMismatch => UnsupportedProgram
        InvalidLimits | WorkLimit => Unclassified
      }
    MappingRules(issue) =>
      match effect_mapping_rule_issue_kind(issue) {
        InvalidLimits => InternalCheckFailure
        WorkLimit => AnalysisBudget
        MissingRequiredField(_)
        | MissingResultField(_)
        | UnknownTargetField(_)
        | TupleSelectorMismatch
        | Permission(InvalidRequest) => UnsupportedProgram
        Permission(NoMatchingRule) => MappingRuleMismatch
        IncompatibleSourceType(_) | IncompatibleNullBehavior(_) =>
          InvalidProgram
        // The Mapping's row fields and conversions are installed data.
        InvalidBody
        | RowFields(
          InvalidLimits
          | WorkLimit
          | InvalidRowMapping
          | NonWritableField(_)
          | MissingRequiredField(_),
        )
        | Conversion(
          InvalidLimits
          | WorkLimit
          | InvalidConversion(_)
          | UnknownTargetField(_)
          | DuplicateConversion(_, _),
        )
        | Permission(
          InvalidLimits
          | InvalidRule(_)
          | InvalidRequiredPermissions
          | WorkLimit
          | AmbiguousRules,
        ) => Unclassified
      }
    MappingLiterals(issue) =>
      match effect_mapping_literal_issue_kind(issue) {
        InvalidLimits => InternalCheckFailure
        WorkLimit => AnalysisBudget
        IncompatibleLiteral(_) | RejectedNull(_) => InvalidProgram
        RequiredOmission(_) => UnsupportedProgram
      }
    CommandTargets(issue) =>
      match effect_command_target_issue_kind(issue) {
        Contract(MissingCommand(_)) | TargetKindMismatch => InvalidProgram
        MissingStoreMapping(_)
        | StoreTargetMismatch
        | StoreContractMismatch
        | PublishedCommandModeMismatch
        | PublishedCommandIdentifierMismatch => UnsupportedProgram
        // A rejected installed Command or Store relationship carries no
        // evidence about the authored input.
        InvalidLimits
        | WorkLimit
        | Contract(InvalidLimit | WorkLimit | InvalidCommand(_))
        | MissingStoreMappings
        | ForeignEnvironment
        | StoreBinding(
          InvalidLimit
          | MissingRelationship
          | ForeignEnvironment
          | ForeignCatalog
          | ForeignCommand
          | UnsupportedMapping
          | Mapping(_)
          | Command(_)
          | WorkLimit,
        )
        | PublishedCommand(
          InvalidLimit
          | WorkLimit
          | MissingBinding
          | InvalidBinding
          | InvalidIdentifierType(_)
          | UnsupportedIdentifierDomain
          | Command(_),
        ) => Unclassified
      }
    CommandInputs(issue) =>
      match effect_command_input_issue_kind(issue) {
        InvalidLimits => InternalCheckFailure
        WorkLimit => AnalysisBudget
        InvalidContract => InvalidContext
        MissingField(_)
        | UnknownField(_)
        | IncompatibleField(_)
        | IncompatibleLiteral(_) => InvalidProgram
      }
  }
}

///|
/// Static Effect closure over one checked Stage Result owner and one admitted
/// Environment. This is deliberately not a CheckedEffectSet or execution
/// permit: the enclosing checked Program must still bind that Environment,
/// registered conversions and Command semantics must be proved, and captured
/// values, current authority, Preview and apply preflight remain separate.
pub struct EffectStaticCandidate {
  results : EffectResultBindings
  mapping_shapes : EffectMappingShapes
  mapping_rules : EffectMappingRules
  mapping_literals : EffectMappingLiterals
  command_targets : EffectCommandTargets
  command_inputs : EffectCommandInputs
  work : Int32
}

///|
pub fn effect_static_candidate_results(
  candidate : EffectStaticCandidate,
) -> EffectResultBindings {
  candidate.results
}

///|
pub fn effect_static_candidate_mapping_rules(
  candidate : EffectStaticCandidate,
) -> EffectMappingRules {
  candidate.mapping_rules
}

///|
pub fn effect_static_candidate_mapping_literals(
  candidate : EffectStaticCandidate,
) -> EffectMappingLiterals {
  candidate.mapping_literals
}

///|
pub fn effect_static_candidate_command_targets(
  candidate : EffectStaticCandidate,
) -> EffectCommandTargets {
  candidate.command_targets
}

///|
pub fn effect_static_candidate_command_inputs(
  candidate : EffectStaticCandidate,
) -> EffectCommandInputs {
  candidate.command_inputs
}

///|
pub fn effect_static_candidate_work(candidate : EffectStaticCandidate) -> Int32 {
  candidate.work
}

///|
/// Combine the existing bounded static passes without admitting a second
/// Environment or silently dropping Command or Mapping members. The limits
/// cover these passes, inline Command contracts and retained literal values;
/// Environment and Catalog role-reference admission are earlier, separately
/// metered obligations of the enclosing Program check.
pub fn prepare_effect_static_candidate(
  headers : @syntax.EffectHeaders,
  checked : Checked,
  expected_environment : @environment.WireEnvironment,
  mappings : @environment.MappingContractShapes,
  references : @environment.CatalogReferences,
  limits : EffectStaticCandidateLimits,
  parameter_values~ : Array[@references.BoundIndex] = [],
) -> Result[EffectStaticCandidate, EffectStaticCandidateIssue] {
  if limits.max_members < 0 ||
    limits.max_work < 0 ||
    limits.max_admission_nodes < 0 ||
    limits.max_admission_depth < 0 ||
    limits.max_admission_text_bytes < 0 {
    return Err(InvalidLimits)
  }
  if @syntax.effect_header_count(headers) > limits.max_members {
    return Err(MemberLimit)
  }
  let catalogs = @environment.reference_contents(references)
  if !physical_equal(
      expected_environment,
      @environment.mapping_shape_environment(mappings),
    ) ||
    !physical_equal(
      @environment.mapping_shape_environment(mappings),
      @environment.contract_registry_environment(
        @environment.catalog_registry(catalogs),
      ),
    ) {
    return Err(ForeignEnvironment)
  }
  let mut remaining = limits.max_work
  let header_work = @syntax.effect_headers_work(headers)
  if header_work > remaining {
    return Err(WorkLimit)
  }
  remaining -= header_work
  let results = match bind_effect_results(headers, checked, remaining) {
    Ok(value) => value
    Err(issue) => return Err(Results(issue))
  }
  remaining -= effect_result_bindings_work(results)
  let mapping_shapes = match
    bind_effect_mapping_shapes(results, mappings, remaining) {
    Ok(value) => value
    Err(issue) => return Err(MappingShapes(issue))
  }
  remaining -= effect_mapping_shapes_work(mapping_shapes)
  let mapping_rules = match
    bind_effect_mapping_rules(mapping_shapes, remaining) {
    Ok(value) => value
    Err(issue) => return Err(MappingRules(issue))
  }
  remaining -= effect_mapping_rules_work(mapping_rules)
  let mapping_literals = match
    admit_effect_mapping_literals(
      mapping_rules,
      {
        max_work: remaining,
        max_value_nodes: limits.max_admission_nodes,
        max_value_depth: limits.max_admission_depth,
        max_value_text_bytes: limits.max_admission_text_bytes,
      },
      parameter_values~,
    ) {
    Ok(value) => value
    Err(issue) => return Err(MappingLiterals(issue))
  }
  let (literal_work, literal_nodes, literal_text) = effect_mapping_literals_usage(
    mapping_literals,
  )
  remaining -= literal_work
  let command_targets = match
    bind_effect_command_targets(
      results,
      references,
      remaining,
      mappings=Some(mappings),
      value_limits=Some({
        max_nodes: limits.max_admission_nodes - literal_nodes,
        max_depth: limits.max_admission_depth,
        max_text_bytes: limits.max_admission_text_bytes - literal_text,
      }),
    ) {
    Ok(value) => value
    Err(issue) => return Err(CommandTargets(issue))
  }
  remaining -= effect_command_targets_work(command_targets)
  let (target_nodes, target_text) = effect_command_targets_usage(
    command_targets,
  )
  let command_inputs = match
    bind_effect_command_inputs(command_targets, {
      max_work: remaining,
      max_nodes: limits.max_admission_nodes - literal_nodes - target_nodes,
      max_depth: limits.max_admission_depth,
      max_text_bytes: limits.max_admission_text_bytes -
      literal_text -
      target_text,
    }) {
    Ok(value) => value
    Err(issue) => return Err(CommandInputs(issue))
  }
  remaining -= effect_command_inputs_usage(command_inputs).0
  if effect_mapping_rule_count(mapping_rules) +
    effect_command_input_count(command_inputs) !=
    effect_result_binding_count(results) {
    return Err(IncompleteInventory)
  }
  Ok({
    results,
    mapping_shapes,
    mapping_rules,
    mapping_literals,
    command_targets,
    command_inputs,
    work: limits.max_work - remaining,
  })
}
