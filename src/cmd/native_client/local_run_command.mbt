///|
priv enum RunCommandCompletion {
  OtherCommand
  PendingRun
  FailedRun(String?)
}

///|
priv enum RunCommandOutcome {
  ObservedRun(@publication.RunOutcomeStatus, Bool)
  RejectedSubmission
}

///|
let command_run_completion : Ref[RunCommandCompletion] = Ref(OtherCommand)

///|
// Only the run command sets a nonzero exit after writing one of these
// confirmed responses. A command error still takes the earlier stderr path.
fn observe_run_command_outcome(
  outcome : RunCommandOutcome,
  diagnostic~ : (() -> String)? = None,
) -> Bool {
  guard !(command_run_completion.val is OtherCommand) &&
    outcome is (ObservedRun(Failed, true) | RejectedSubmission) else {
    return false
  }
  if command_run_completion.val is PendingRun {
    command_run_completion.val = FailedRun(
      diagnostic.map(render => command_control_copy_text(render())),
    )
  }
  true
}

///|
fn local_observe_saved_run(
  saved : @local_host.NativeClientSavedRunState,
  diagnostic~ : (() -> String)? = None,
) -> Bool {
  guard saved.is_unpublished_terminal() &&
    saved.owner_observation() is Some(observation) else {
    return false
  }
  observe_run_command_outcome(
    ObservedRun(observation.status, observation.physical_stop_confirmed),
    diagnostic~,
  )
}

///|
fn local_saved_run_reply(
  saved : @local_host.NativeClientSavedRunState,
) -> String {
  ignore(local_observe_saved_run(saved))
  saved.wire()
}

///|
// Canonicalize the command spelling only. Submitted text, format, parameters,
// original Submission and explicit invocation attempt still pass the same
// existing AQL intake, lookup-first acceptance and execution Owners.
fn local_run_original_operation() -> String {
  "aql"
}

///|
// JSON is the original Owner response, including Unknown/refusal distinctions.
// Human output makes no claim that acceptance or an exit code completed a Run.
fn local_run_reply(child : @argparse.Matches, original : String) -> String {
  if child.flags.get("json").unwrap_or(false) {
    original
  } else {
    local_human_run_reply(original)
  }
}

///|
fn local_human_run_reply(original : String) -> String {
  local_run_state_display(original).unwrap_or_else(() => {
    "Local run response (original Submission preserved):\n" + original
  })
}
