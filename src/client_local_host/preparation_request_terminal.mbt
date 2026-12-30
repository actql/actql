///|
/// The typed Request entry selects its existing checker from the SAME retained
/// Program inventory. The two immutable compiler configurations are supplied
/// by the installed Host, not resource grants or public request knobs.
pub fn[I] prepare_request_computation_check_preparation(
  owner : ClientRequestPreparation[I],
  input : I,
  environment : @checked.CheckEnvironment,
  supplied : @decode.Cursor?,
  evidence : Array[@context.StageCapacityInput],
  program_limits : @publication_host.ClientProgramPreparationLimits,
  effect_limits : @publication_host.ClientEffectComputationLimits,
  source_catalog~ : @checked.PreparedSourceCatalog? = None,
  source_preparation~ : @stages.Source? = None,
) -> Result[
  ClientProgramCheckPreparation[I, Unit],
  ClientRequestPreparationIssue,
] {
  prepare_request_check_preparation_owned(
    owner,
    input,
    environment,
    supplied,
    evidence,
    program_limits.checking,
    source_catalog~,
    source_preparation~,
    computation_limits=Some((program_limits, effect_limits)),
  )
}

///|
/// Preserve the original nominal verdict; a rejected/missing-input check is
/// neither a compiler WrongPhase nor a generic Host/Unknown classification.
pub suberror ClientRequestTerminalIssue {
  Preparation(ClientRequestPreparationIssue)
  CheckOutcome(@checked.CheckOutcome)
  Publication(@source_publication.PreparedPublicationIssue)
  QuerySyntax(ClientRequestQuerySyntaxIssue)
  QueryLowering(ClientRequestQueryLoweringIssue)
  QueryWithParameterLimit(ClientRequestTerminalIssue)
}

///|
/// Complete only the original semantic checker. The original Request remains
/// on its Unit reservation before Pure/Effect body selection, so a trusted
/// installation can inspect its checked request subjects before compilation.
/// This issues no Prepared body, Plan, Run, permission or cleanup witness.
pub fn[I] finish_request_computation_check(
  owner : ClientRequestPreparation[I],
  input : I,
) -> Unit raise ClientRequestTerminalIssue {
  guard owner.phase == ProgramCheck &&
    owner.input is Some(original) &&
    physical_equal(original, input) &&
    owner.program_check is Some(child) &&
    !child.busy &&
    child.policy_subject_work is None &&
    owner.computation_limits is Some(_) else {
    raise Preparation(WrongPhase)
  }
  if child.phase == RequestsPrepared ||
    child.phase == RequestsRetained ||
    child.phase == SemanticCheckQuoted {
    if child.effect_limits is Some(_) {
      ignore(finish_effect_program_check_preparation(child)) catch {
        issue => raise Preparation(ProgramCheck(issue))
      }
    } else {
      ignore(finish_program_check_preparation(child)) catch {
        issue => raise Preparation(ProgramCheck(issue))
      }
    }
  }
  if child.effect_limits is None {
    guard child.check_outcome is Some(outcome) else {
      raise Preparation(WrongPhase)
    }
    if !(outcome is @checked.Checked(_)) {
      raise CheckOutcome(outcome)
    }
  }
  if child.phase != SemanticCheckComplete &&
    child.phase != CompilationQuoted &&
    child.phase != DebugCompilationInspecting &&
    !(child.phase is DebugCompilationQuoted(_)) &&
    child.phase != CompilationComplete {
    raise Preparation(WrongPhase)
  }
}

///|
/// Complete the retained remaining checker and compiler once, then continue
/// the SAME capacity to its real Pure/Effect body type. Unit is intentional:
/// the normal Node caller receives no raw Prepared. A separate same-reservation
/// constructor-input borrow can retain immutable DATA before Plan completion,
/// but cannot replace the actual Plan/body or admit a Run. No second parse/check,
/// no-plan preparation, caller
/// mode/Bool, new Resource owner or per-operation current callback is used.
pub fn[I] finish_request_computation_preparation(
  owner : ClientRequestPreparation[I],
  input : I,
  update_targets~ : @update_targets.UpdateTargetPublication? = None,
  store_targets~ : @update_targets.StoreTargetPublication? = None,
  command_targets~ : @update_targets.CommandTargetPublication? = None,
) -> Unit raise ClientRequestTerminalIssue {
  finish_request_computation_check(owner, input)
  let child = owner.program_check.unwrap()
  let limits = owner.computation_limits.unwrap()
  let execution_profile = if owner.debug_plan_read {
    @publication_host.Debug
  } else {
    match owner.submitted_intent {
      Some(original) =>
        @publication_host.client_submitted_intent_execution_profile(original)
      None => @publication_host.Normal
    }
  }
  if child.effect_limits is Some(_) {
    // Compilation retains the original Effect plan. The installed Host admits
    // its execution profile before starting the Run.
    if child.phase != CompilationComplete {
      let original_input : ClientEffectCheckInput = match
        request_source_input_original(owner) {
        Some(source) => EffectSource(source)
        None => {
          if owner.source_input is Some(_) {
            raise Preparation(ForeignOriginal)
          }
          EffectProgram(
            match owner.submitted_intent {
              None => Unsubmitted
              Some(intent) if child.submitted_program.intent() is Some(_) =>
                RetainedSubmission(intent)
              Some(intent) => BorrowedSubmission(intent)
            },
          )
        }
      }
      ignore(
        compile_effect_program_check_preparation(
          child,
          original_input,
          update_targets~,
          store_targets~,
          command_targets~,
          execution_profile~,
        ),
      ) catch {
        issue => raise Preparation(ProgramCheck(issue))
      }
    }
    match continue_request_effect_preparation(owner, input) {
      Err(issue) => raise Preparation(issue)
      Ok(_) => ()
    }
  } else {
    if child.phase != CompilationComplete {
      ignore(
        compile_program_check_preparation(child, limits, execution_profile~),
      ) catch {
        issue => raise Preparation(ProgramCheck(issue))
      }
    }
    match continue_request_program_preparation(owner, input) {
      Err(issue) => raise Preparation(issue)
      Ok(_) => ()
    }
  }
  if owner.source_input is Some(_) {
    // Finish the SAME retained Source's existing checked profile/association
    // under its original handoff quote. Keep the cached original, not a second
    // check/compiler or a syntax-based ARRAY classifier in this caller.
    let original = match borrow_request_source_preparation(owner, input) {
      Err(issue) => raise Preparation(issue)
      Ok(value) => value
    }
    match @resources.return_preparation_body_borrow(original) {
      Err(issue) => raise Preparation(Capacity(issue))
      Ok(_) => ()
    }
  } else if owner.query_syntax is Some(_) {
    // Native's existing typed Query entrance retains its parser on this same
    // Request, rather than the submitted Source envelope. JSON/YAML Program
    // inputs have neither Source original and keep recursive ARRAY support.
    let profile = if owner.compiled_effect is Some(prepared) &&
      owner.effect_capacity is Some(capacity) {
      match reserve_request_query_profile_scratch(owner, input, capacity) {
        Err(issue) => raise Preparation(issue)
        Ok(_) => ()
      }
      @publication_host.check_client_source_array_profile(
        @checked.effect_program_static_checked_computation(
          @publication_host.prepared_client_effect_computation_candidate(
            prepared,
          ),
        ),
      )
    } else if owner.compiled_program is Some(prepared) &&
      owner.program_capacity is Some(capacity) {
      match reserve_request_query_profile_scratch(owner, input, capacity) {
        Err(issue) => raise Preparation(issue)
        Ok(_) => ()
      }
      @publication_host.check_client_source_array_profile(
        @strategy.graph_program(
          @publication_host.prepared_client_graph(prepared),
        ),
      )
    } else {
      raise Preparation(WrongPhase)
    }
    if profile is Err(issue) {
      raise Preparation(SourceInput(Source(issue)))
    }
  }
}
