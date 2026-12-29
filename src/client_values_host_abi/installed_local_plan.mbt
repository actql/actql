///|
fn installed_local_plan_failure(issue : InstalledLocalRuntimeIssue) -> String {
  match issue.primary_operation_issue() {
    Submission(DebugControl(CombinedDebugResumeChanged)) =>
      "ClientRunDebugEntryRevisionConflict"
    Adoption(
      Journal(AuthorizationDenied | ForeignRun | ChangedIntent)
      | CustodyLost,
    )
    | SavedState(Journal(AuthorizationDenied | ForeignRun | ChangedIntent)) =>
      "RunObservationAccessDenied"
    Adoption(Journal(CapacityExceeded))
    | SavedState(Journal(CapacityExceeded)) => "InvalidClientHostRunPlanView"
    Adoption(Journal(CustodyLost | Physical(BodyTooLarge)))
    | SavedState(Journal(CustodyLost | Physical(BodyTooLarge))) =>
      "ClientHostFailure"
    _ => "ClientOperationUnavailable"
  }
}

///|
#export_name("clientInstalledLocalRunPlan")
pub fn client_installed_local_run_plan(
  lease : InstalledLocalSdkLease,
  wire : String,
  decide : NodeConfiguredSourceDecision,
) -> @js_async.Promise[Result[String, String]] {
  @js_async.Promise::from_async(() => {
    plan_installed_run(LocalStatus(lease, None), wire, decide)
  })
}

///|
#export_name("clientInstalledConfiguredHttpsRunPlan")
pub fn client_installed_configured_https_run_plan(
  original : InstalledLocalRuntime,
  principal : String,
  current_account : () -> Bytes?,
  wire : String,
  decide : NodeConfiguredSourceDecision,
) -> @js_async.Promise[Result[String, String]] {
  @js_async.Promise::from_async(() => {
    plan_installed_run(
      ConfiguredHttpsStatus(original, principal, current_account, None),
      wire,
      decide,
    )
  })
}

///|
#export_name("clientInstalledLocalRunSample")
pub fn client_installed_local_run_sample(
  lease : InstalledLocalSdkLease,
  wire : String,
  decide : NodeConfiguredSourceDecision,
) -> @js_async.Promise[Result[String, String]] {
  @js_async.Promise::from_async(() => {
    plan_installed_run(LocalStatus(lease, None), wire, decide, sample=true)
  })
}

///|
#export_name("clientInstalledConfiguredHttpsRunSample")
pub fn client_installed_configured_https_run_sample(
  original : InstalledLocalRuntime,
  principal : String,
  current_account : () -> Bytes?,
  wire : String,
  decide : NodeConfiguredSourceDecision,
) -> @js_async.Promise[Result[String, String]] {
  @js_async.Promise::from_async(() => {
    plan_installed_run(
      ConfiguredHttpsStatus(original, principal, current_account, None),
      wire,
      decide,
      sample=true,
    )
  })
}

///|
async fn plan_installed_run(
  owner : InstalledPublicationStatusOwner,
  wire : String,
  decide : NodeConfiguredSourceDecision,
  sample~ : Bool = false,
) -> Result[String, String] {
  let parsed = @json.parse(wire) catch {
    _ => return Err("InvalidRunPlanRequest")
  }
  guard installed_local_run_ref(parsed) is Some(run_ref) &&
    installed_local_observation_limits(
      parsed, @host.client_inspect_limits_valid,
    )
    is Some(limits) else {
    return Err("InvalidRunPlanRequest")
  }
  let selector = if sample {
    guard parsed is Object(fields) && fields.get("selector") is Some(value) else {
      return Err("InvalidRunSampleRequest")
    }
    let revision = match fields.get("nextRevision") {
      None => None
      Some(Number(n, ..)) if n >= 1 && n.to_int().to_double() == n =>
        Some(n.to_int())
      _ => return Err("InvalidRunSampleRequest")
    }
    Some((value.stringify(), revision))
  } else {
    None
  }
  owner.with_authorized_run(run_ref, decide, installed_local_plan_failure, owner => {
    owner
    .with_saved_run(run_ref, (journal, authority, selected, _) => {
      journal
      .lookup_submitted_run_plan_for_original_in_original_read(
        authority,
        selected,
        limits,
        for_sample=sample,
      )
      .map_err(issue => Adoption(issue))
      .bind(plan => plan.map_err(issue => SavedState(issue)))
      .bind(plan => {
        if selector is Some((input, revision)) {
          return journal
            .saved_sample_in_original_read(
              authority,
              plan,
              input,
              limits,
              revision,
              owner.debug_session(),
            )
            .map_err(issue => Adoption(issue))
            .bind(view => view.map_err(issue => Submission(DebugControl(issue))))
        }
        journal
        .saved_run_plan_reply_in_original_read(
          plan,
          authority.run_read_scope(),
          max_wire_bytes=limits.0.to_int64(),
        )
        .map_err(issue => Adoption(issue))
      })
    })
    .map_err(installed_local_plan_failure)
  })
}

///|
#export_name("clientInstalledLocalRunExplanation")
pub fn client_installed_local_run_explanation(
  lease : InstalledLocalSdkLease,
  wire : String,
  context : Bool,
  decide : NodeConfiguredSourceDecision,
) -> @js_async.Promise[Result[String, String]] {
  @js_async.Promise::from_async(() => {
    explain_installed_run(LocalStatus(lease, None), wire, context, decide)
  })
}

///|
#export_name("clientInstalledConfiguredHttpsRunExplanation")
pub fn client_installed_configured_https_run_explanation(
  original : InstalledLocalRuntime,
  principal : String,
  current_account : () -> Bytes?,
  wire : String,
  context : Bool,
  decide : NodeConfiguredSourceDecision,
) -> @js_async.Promise[Result[String, String]] {
  @js_async.Promise::from_async(() => {
    explain_installed_run(
      ConfiguredHttpsStatus(original, principal, current_account, None),
      wire,
      context,
      decide,
    )
  })
}

///|
async fn explain_installed_run(
  owner : InstalledPublicationStatusOwner,
  wire : String,
  context : Bool,
  decide : NodeConfiguredSourceDecision,
) -> Result[String, String] {
  let parsed = @json.parse(wire) catch {
    _ => return Err("InvalidRunExplanationRequest")
  }
  guard installed_local_run_ref(parsed) is Some(run_ref) &&
    installed_local_observation_limits(
      parsed, @host.client_inspect_limits_valid,
    )
    is Some(limits) else {
    return Err("InvalidRunExplanationRequest")
  }
  owner.with_authorized_run(run_ref, decide, installed_local_plan_failure, owner => {
    owner
    .with_saved_run(run_ref, (journal, authority, selected, _) => {
      journal
      .saved_run_explanation_in_original_read(
        authority, selected, limits, context,
      )
      .map_err(issue => Adoption(issue))
    })
    .map_err(issue => {
      match issue {
        Adoption(Journal(CapacityExceeded | Physical(BodyTooLarge))) =>
          "RunExplanationReadLimit"
        Adoption(Journal(ExplanationProjection(projection))) =>
          @client.request_explanation_read_issue_code(projection)
        _ => installed_local_plan_failure(issue)
      }
    })
  })
}
