///|
/// Original body borrow selected by the SAME Request checker/compiler. Neither
/// variant creates another preparation, body, permission or cleanup Owner.
pub enum NativeClientSubmittedRequestBody {
  Program(@resources.PreparationBodyBorrow[@host.PreparedClientProgram])
  Effect(
    @resources.PreparationBodyBorrow[@host.PreparedClientEffectComputation],
  )
}

///|
/// Return the original typed borrow, preserving the Resource result. This is
/// neither physical retirement nor permission to abort a live child.
pub fn return_native_client_submitted_request_body(
  body : NativeClientSubmittedRequestBody,
) -> Result[Bool, @resources.PreparationCapacityIssue] {
  match body {
    Program(original) => @resources.return_preparation_body_borrow(original)
    Effect(original) => @resources.return_preparation_body_borrow(original)
  }
}

///|
/// Borrow only the SAME completed Request's original Plan input. Static
/// explanation and submitted execution share this existing typed custody;
/// this does not manufacture an intent, preparation identity or Run.
pub fn[I] borrow_native_client_request_plan_input(
  owner : @local.ClientRequestPreparation[I],
  input : I,
) -> Result[
  NativeClientSubmittedRequestBody,
  NativeClientSubmittedPreparationIssue,
] {
  match @local.request_prepared_computation_kind(owner, input) {
    Err(issue) => Err(RequestPreparation(issue))
    Ok(@local.Pure) =>
      @local.borrow_request_program_plan_input(owner, input)
      .map(value => Program(value))
      .map_err(issue => RequestPreparation(issue))
    Ok(@local.Effect) =>
      @local.borrow_request_effect_plan_input(owner, input, static_models=true)
      .map(value => Effect(value))
      .map_err(issue => RequestPreparation(issue))
  }
}

///|
/// Select the Model Plan phase of the same checked Request and retain its
/// borrow in the existing Native cleanup carrier.
pub fn[I] borrow_native_client_model_plan_input(
  owner : @local.ClientRequestPreparation[I],
  input : I,
) -> Result[
  NativeClientSubmittedRequestBody,
  @local.ClientRequestPreparationIssue,
] {
  @local.borrow_request_model_plan_input(owner, input).map(value => {
    Program(value)
  })
}

///|
/// Select the original terminal Content Plan input in the same Native request
/// cleanup carrier that retains the checker and Model Plan borrows.
pub fn[I] borrow_native_client_content_plan_input(
  owner : @local.ClientRequestPreparation[I],
  input : I,
) -> Result[
  NativeClientSubmittedRequestBody,
  @local.ClientRequestPreparationIssue,
] {
  @local.borrow_request_content_plan_input(owner, input).map(value => {
    Program(value)
  })
}

///|
/// The ordinary Native command's SAME intent and retained Request. The shared
/// source preflight funds original native decoding before this caller enters
/// it; the shared checker/compiler then consumes that original input once.
/// Failure leaves all Request/physical duties on the already retained parent.
pub fn prepare_native_client_submitted_request(
  owner : @local.ClientRequestPreparation[@host.ClientSubmittedIntent],
  intent : @host.ClientSubmittedIntent,
  environment : @checked.CheckEnvironment,
  publication : @source_publication.PreparedPublishedQueryEnvironment,
) -> Result[
  (NativeClientSubmittedPreparation, NativeClientSubmittedRequestBody),
  NativeClientSubmittedPreparationIssue,
] {
  prepare_native_client_submitted_request_input(
    owner, intent, intent, environment, publication,
  )
}

///|
/// SAME original producer input, selected and backed before its file/intent
/// constructor. The existing typed intent remains actual input DATA; this
/// overload changes no issuer, permission, checker/compiler or cleanup owner.
pub fn[I] prepare_native_client_submitted_request_input(
  owner : @local.ClientRequestPreparation[I],
  input : I,
  intent : @host.ClientSubmittedIntent,
  environment : @checked.CheckEnvironment,
  publication : @source_publication.PreparedPublishedQueryEnvironment,
  verify_request_value_policy~ : ((String) -> String?)? = None,
  values_max_rows~ : Int32? = None,
) -> Result[
  (NativeClientSubmittedPreparation, NativeClientSubmittedRequestBody),
  NativeClientSubmittedPreparationIssue,
] {
  prepare_native_client_authored_request_input(
    owner,
    input,
    intent,
    environment,
    publication,
    verify_request_value_policy~,
    values_max_rows~,
    with_authoring=false,
  ).map(result => (result.0, result.1))
}

///|
pub fn[I] prepare_native_client_authored_request_input(
  owner : @local.ClientRequestPreparation[I],
  input : I,
  intent : @host.ClientSubmittedIntent,
  environment : @checked.CheckEnvironment,
  publication : @source_publication.PreparedPublishedQueryEnvironment,
  verify_request_value_policy~ : ((String) -> String?)? = None,
  values_max_rows~ : Int32? = None,
  with_authoring~ : Bool = true,
) -> Result[
  (
    NativeClientSubmittedPreparation,
    NativeClientSubmittedRequestBody,
    (@host.ClientLocalNormalization, @host.ClientAuthoringContextPreparation)?,
  ),
  NativeClientSubmittedPreparationIssue,
] {
  match
    check_native_client_submitted_request_input(
      owner,
      input,
      intent,
      environment,
      publication,
      verify_request_value_policy~,
      values_max_rows~,
    ) {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  finish_native_client_authored_request_input(
    owner,
    input,
    intent,
    environment,
    publication,
    with_authoring~,
  )
}

///|
pub fn[I] finish_native_client_authored_request_input(
  owner : @local.ClientRequestPreparation[I],
  input : I,
  intent : @host.ClientSubmittedIntent,
  environment : @checked.CheckEnvironment,
  publication : @source_publication.PreparedPublishedQueryEnvironment,
  with_authoring~ : Bool = true,
) -> Result[
  (
    NativeClientSubmittedPreparation,
    NativeClientSubmittedRequestBody,
    (@host.ClientLocalNormalization, @host.ClientAuthoringContextPreparation)?,
  ),
  NativeClientSubmittedPreparationIssue,
] {
  let kind = @local.finish_request_checked_computation(
    owner, input, environment, publication,
  ) catch {
    Preparation(ProgramCheck(EffectCompilation(ReadOnlyEffect))) =>
      return Err(ReadOnlyEffect)
    issue => return Err(Request(issue))
  }
  // Common already compiled and continued to the selected body capacity.
  // Do not check, compile or continue it a second time at this Native handoff.
  match kind {
    @local.Pure => {
      let authoring = if with_authoring {
        match prepare_native_local_request_authoring(owner, input) {
          Err(issue) => return Err(issue)
          Ok(value) => Some(value)
        }
      } else {
        None
      }
      let borrow = match
        @local.borrow_request_program_plan_input(owner, input) {
        Err(issue) => return Err(RequestPreparation(issue))
        Ok(value) => value
      }
      let original = @resources.preparation_body_borrow_value(borrow).unwrap()
      Ok(
        (
          {
            intent_cid: @host.client_submitted_intent_cid(intent),
            preparation: Computation(original),
            lowered_effect_query: false,
          },
          Program(borrow),
          authoring,
        ),
      )
    }
    @local.Effect => {
      let borrow = match @local.borrow_request_effect_plan_input(owner, input) {
        Err(issue) => return Err(RequestPreparation(issue))
        Ok(value) => value
      }
      let original = @resources.preparation_body_borrow_value(borrow).unwrap()
      let lowering = Ok(@local.prepared_request_query_lowering(owner, input)) catch {
        issue => Err(issue)
      }
      let lowered_effect_query = lowering is Ok((lowered, _, _)) &&
        lowered.program is Some(program) &&
        physical_equal(
          program,
          @host.prepared_client_effect_computation_source(original),
        )
      Ok(
        (
          {
            intent_cid: @host.client_submitted_intent_cid(intent),
            preparation: EffectComputation(original),
            lowered_effect_query,
          },
          Effect(borrow),
          None,
        ),
      )
    }
  }
}

///|
/// Same original Request intake and semantic checker, before compilation or
/// eventual body selection. Static check/explain callers keep this parent and
/// its original outcome; neither a second parser nor a Run is issued here.
pub fn[I] check_native_client_submitted_request_input(
  owner : @local.ClientRequestPreparation[I],
  input : I,
  intent : @host.ClientSubmittedIntent,
  environment : @checked.CheckEnvironment,
  publication : @source_publication.PreparedPublishedQueryEnvironment,
  verify_request_value_policy~ : ((String) -> String?)? = None,
  values_max_rows~ : Int32? = None,
) -> Result[Unit, NativeClientSubmittedPreparationIssue] {
  let count = match
    begin_native_client_submitted_request_input(
      owner,
      input,
      intent,
      environment,
      publication,
      verify_request_value_policy is Some(_),
      values_max_rows~,
    ) {
    Ok(count) => count
    Err(issue) => return Err(issue)
  }
  if verify_request_value_policy is Some(verify) {
    for index in 0..<count {
      let subject = @local.request_computation_policy_subject(
        owner, input, environment, index,
      ) catch {
        issue => return Err(Request(issue))
      }
      let policy = verify(subject)
      @local.bind_request_computation_policy_subject(
        owner, input, environment, index, policy,
      ) catch {
        issue => return Err(Request(issue))
      }
    }
    @local.finish_request_computation_policy_subjects(owner, input, environment) catch {
      issue => return Err(Request(issue))
    }
  }
  Ok(())
}

///|
// Both synchronous and asynchronous Hosts borrow the same funded inventory.
// A callback may suspend after this check, before finishing the computation.
pub fn[I] begin_native_client_submitted_request_input(
  owner : @local.ClientRequestPreparation[I],
  input : I,
  intent : @host.ClientSubmittedIntent,
  environment : @checked.CheckEnvironment,
  publication : @source_publication.PreparedPublishedQueryEnvironment,
  verify_policies : Bool,
  values_max_rows~ : Int32? = None,
) -> Result[Int32, NativeClientSubmittedPreparationIssue] {
  let program_limits = match
    @local.check_request_retained_submitted_intent(
      owner,
      input,
      intent,
      environment,
      publication,
      public_primary=true,
      values_max_rows~,
    ) {
    Ok(limits) => limits
    Err(InvalidInput) => return Err(InvalidSubmittedInput)
    Err(Preparation(issue)) => return Err(RequestPreparation(issue))
    Err(Request(issue)) => return Err(Request(issue))
    Err(StructuralRefusal(refusal)) => return Err(StructuralRefusal(refusal))
  }
  if verify_policies {
    // The original semantic check is complete; no compiler has run yet.
    // Retain the same funded subject inventory through every Host callback.
    // An explicit decline still consumes its own original index. Core's
    // binder observes reentry/currentness before admitting that exact answer.
    let count = @local.prepare_request_computation_policy_subjects(
      owner,
      input,
      environment,
      program_limits.checking.compilation,
    ) catch {
      issue => return Err(Request(issue))
    }
    Ok(count)
  } else {
    Ok(0)
  }
}
