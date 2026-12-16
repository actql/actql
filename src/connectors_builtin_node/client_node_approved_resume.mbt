///|
#external
pub type NodeApprovedResumeSettlement

///|
extern "js" fn node_approved_resume_then(
  prior : NodeApprovedResumeSettlement,
  completed : () -> NodeApprovedResumeSettlement,
  rejected : (@node_journal.HostError) -> NodeApprovedResumeSettlement,
) -> NodeApprovedResumeSettlement = "(prior, completed, rejected) => Promise.resolve(prior).then(completed, rejected)"

///|
extern "js" fn node_approved_resume_void(
  settlement : NodeApprovedResumeSettlement,
) -> NodeApprovedResumeSettlement = "(settlement) => settlement.then(() => undefined)"

///|
extern "js" fn node_approved_resume_observe(
  settlement : NodeApprovedResumeSettlement,
  completed : () -> Unit,
  rejected : (@node_journal.HostError) -> Unit,
) -> Unit = "(settlement, completed, rejected) => { settlement.then(completed, rejected) }"

///|
struct NodeApprovedResumes {
  model : Map[String, NodeApprovedResumeSettlement]
}

///|
#export_name("clientCreateNodeApprovedResumes")
pub fn client_create_node_approved_resumes() -> NodeApprovedResumes {
  { model: {}, }
}

///|
extern "js" fn node_approved_resume_absent() -> NodeApprovedResumeSettlement = "() => undefined"

///|
#export_name("clientNodeApprovedModelResume")
pub fn NodeApprovedResumes::client_node_approved_model_resume(
  self : NodeApprovedResumes,
  definition : String,
) -> NodeApprovedResumeSettlement {
  self.model.get(definition).unwrap_or_else(node_approved_resume_absent)
}

///|
#export_name("clientNodeApprovedModelResumeCompletions")
pub fn NodeApprovedResumes::client_node_approved_model_resume_completions(
  self : NodeApprovedResumes,
) -> FixedArray[NodeApprovedResumeSettlement] {
  FixedArray::from_iter(self.model.values())
}

///|
#export_name("clientRetainNodeModelResume")
pub fn NodeApprovedResumes::client_retain_node_model_resume(
  self : NodeApprovedResumes,
  definition : String,
  previous : () -> NodeApprovedResumeSettlement,
  begin : () -> NodeApprovedResumeSettlement,
) -> NodeApprovedResumeSettlement {
  if self.model.get(definition) is Some(current) {
    return current
  }
  let completion = node_approved_resume_void(
    node_approved_resume_then(previous(), begin, _ => begin()),
  )
  self.model[definition] = completion
  let retire = () => self.model.remove(definition)
  node_approved_resume_observe(completion, retire, _ => retire())
  completion
}

///|
#export_name("clientLaunchNodeApprovedModel")
pub fn NodeApprovedResumes::client_launch_node_approved_model(
  self : NodeApprovedResumes,
  definition : String,
  previous : () -> NodeApprovedResumeSettlement,
  begin : () -> NodeApprovedResumeSettlement,
  report : (@node_journal.HostError) -> Unit,
  schedule_retry : () -> Unit,
) -> Unit {
  ignore(
    self.client_retain_node_model_resume(definition, previous, () => {
      node_approved_resume_catch(begin(), cause => {
        report(cause)
        schedule_retry()
      })
    }),
  )
}

///|
extern "js" fn node_approved_resume_catch(
  settlement : NodeApprovedResumeSettlement,
  rejected : (@node_journal.HostError) -> Unit,
) -> NodeApprovedResumeSettlement = "(settlement, rejected) => settlement.catch(rejected)"

///|
#export_name("clientLaunchNodeApprovedEffect")
pub fn client_launch_node_approved_effect(
  previous : NodeApprovedResumeSettlement,
  begin : () -> NodeApprovedResumeSettlement,
  retain : (NodeApprovedResumeSettlement) -> Unit,
) -> Unit {
  retain(node_approved_resume_then(previous, begin, _ => begin()))
}

///|
struct NodeApprovedEffectLease {
  mut expires_ms : Int64?
  mut preparing : Bool
  mut workspace_retained : Bool
}

///|
#export_name("clientCreateNodeApprovedEffectLease")
pub fn client_create_node_approved_effect_lease() -> NodeApprovedEffectLease {
  { expires_ms: None, preparing: false, workspace_retained: false, }
}

///|
#export_name("clientStartNodeApprovedEffectLease")
pub fn NodeApprovedEffectLease::client_start_node_approved_effect_lease(
  self : NodeApprovedEffectLease,
  expires_ms : Int64,
  lease_ms : Int64,
  arm : (Double) -> Unit,
) -> Unit {
  arm(Int64::max(1L, lease_ms / 3L).to_double())
  self.expires_ms = Some(expires_ms)
  self.preparing = true
}

///|
#export_name("clientRenewNodeApprovedEffectLease")
pub fn NodeApprovedEffectLease::client_renew_node_approved_effect_lease(
  self : NodeApprovedEffectLease,
  renew : () -> Int64,
  stop : () -> Unit,
  report : (@node_journal.HostError) -> Unit,
) -> Unit {
  match @node_journal.attempt(renew) {
    Ok(expires_ms) => self.expires_ms = Some(expires_ms)
    Err(cause) => {
      stop()
      self.preparing = false
      report(cause)
    }
  }
}

///|
#export_name("clientNodeApprovedEffectLeaseExpiry")
pub fn NodeApprovedEffectLease::client_node_approved_effect_lease_expiry(
  self : NodeApprovedEffectLease,
) -> Double {
  self.expires_ms.unwrap().to_double()
}

///|
#export_name("clientFinishNodeApprovedEffectPreparation")
pub fn NodeApprovedEffectLease::client_finish_node_approved_effect_preparation(
  self : NodeApprovedEffectLease,
) -> Unit {
  self.preparing = false
}

///|
#export_name("clientRetainNodeApprovedEffectWorkspace")
pub fn NodeApprovedEffectLease::retain_workspace(self : Self) -> Unit {
  self.workspace_retained = true
}

///|
#export_name("clientCloseNodeApprovedEffectWorkspace")
pub fn NodeApprovedEffectLease::close_workspace(
  self : Self,
  stop_timer : () -> Unit,
  release : () -> Unit,
) -> Unit {
  stop_timer()
  if !self.workspace_retained {
    release()
  }
}

///|
#export_name("clientScheduleNodeApprovedEffectRetry")
pub fn NodeApprovedEffectLease::client_schedule_node_approved_effect_retry(
  self : NodeApprovedEffectLease,
  stopped : Bool,
  pre_send_refusal : () -> Bool,
  schedule : (Double) -> Unit,
) -> Unit {
  if self.preparing && !stopped && !pre_send_refusal() {
    schedule(self.client_node_approved_effect_lease_expiry())
  }
}

///|
struct NodeApprovedModelFlight {
  mut journal_cut : Bool
  mut failure : @node_journal.HostError?
  mut renew : (() -> Unit)?
  mut stop_timer : (() -> Unit)?
  mut aborted : (() -> Bool)?
  mut unresolved : Bool
  mut effect_handoff : Bool
}

///|
#export_name("clientCreateNodeApprovedModelFlight")
pub fn client_create_node_approved_model_flight() -> NodeApprovedModelFlight {
  {
    journal_cut: false,
    failure: None,
    renew: None,
    stop_timer: None,
    aborted: None,
    unresolved: false,
    effect_handoff: false,
  }
}

///|
#export_name("clientAssertNodeApprovedModelCurrent")
pub fn NodeApprovedModelFlight::client_assert_node_approved_model_current(
  self : NodeApprovedModelFlight,
  cut : String?,
  assert_connection : () -> Unit,
  refused : (@node_journal.HostError) -> Unit,
) -> Unit {
  if cut == Some("end-model-journal-cut") {
    self.journal_cut = false
    return
  }
  if self.failure is Some(cause) {
    refused(cause)
    return
  }
  assert_connection()
  if cut == Some("begin-model-journal-cut") {
    guard self.renew is Some(renew) else {
      refused(@node_journal.coded_error("ResumeClaimUnavailable"))
      return
    }
    renew()
    self.journal_cut = true
  }
}

///|
#export_name("clientStartNodeApprovedModelRenewal")
pub fn NodeApprovedModelFlight::client_start_node_approved_model_renewal(
  self : NodeApprovedModelFlight,
  lease_ms : Int64,
  renew : () -> Unit,
  arm_timer : (Int32, () -> Unit) -> () -> Unit,
  cancel : () -> Unit,
) -> Unit {
  self.renew = Some(renew)
  let tick = () => {
    if !self.journal_cut && @node_journal.attempt(renew) is Err(cause) {
      self.client_stop_node_approved_model_renewal()
      self.failure = Some(cause)
      cancel()
    }
  }
  self.stop_timer = Some(
    arm_timer(client_node_approved_model_renewal_interval(lease_ms), tick),
  )
}

///|
#export_name("clientStopNodeApprovedModelRenewal")
pub fn NodeApprovedModelFlight::client_stop_node_approved_model_renewal(
  self : NodeApprovedModelFlight,
) -> Unit {
  if self.stop_timer is Some(stop) {
    self.stop_timer = None
    stop()
  }
}

///|
fn client_node_approved_model_renewal_interval(lease_ms : Int64) -> Int32 {
  (lease_ms / 3L).clamp(min=1L, max=1000L).to_int()
}

///|
#export_name("clientBeginNodeApprovedModelDispatch")
pub fn NodeApprovedModelFlight::client_begin_node_approved_model_dispatch(
  self : NodeApprovedModelFlight,
  aborted : () -> Bool,
) -> Unit {
  self.aborted = Some(aborted)
}

///|
#export_name("clientRecordNodeApprovedModelDispatch")
pub fn NodeApprovedModelFlight::client_record_node_approved_model_dispatch(
  self : NodeApprovedModelFlight,
  status : String?,
) -> Unit {
  self.unresolved = status == Some("needs_reconciliation")
}

///|
#export_name("clientCommitNodeApprovedModelEffectHandoff")
pub fn NodeApprovedModelFlight::client_commit_node_approved_model_effect_handoff(
  self : NodeApprovedModelFlight,
) -> Unit {
  self.effect_handoff = true
  self.client_stop_node_approved_model_renewal()
}

///|
#export_name("clientObserveNodeApprovedModelStop")
pub fn NodeApprovedModelFlight::client_observe_node_approved_model_stop(
  self : NodeApprovedModelFlight,
  outcome : String?,
  finish : () -> Unit,
) -> Unit {
  if !self.effect_handoff &&
    (
      self.unresolved ||
      outcome == Some("cancelled") ||
      (self.aborted is Some(aborted) && aborted())
    ) {
    finish()
  }
}

///|
priv enum NodeApprovedReadWorkspace {
  Preparing
  Retained
  Released
}

///|
struct NodeApprovedReadFlight {
  mut workspace : NodeApprovedReadWorkspace
  mut capture_cut : Bool
  mut renew_failure : @node_journal.HostError?
  mut commit_timed_out : Bool
}

///|
#export_name("clientCreateNodeApprovedReadFlight")
pub fn client_create_node_approved_read_flight() -> NodeApprovedReadFlight {
  {
    workspace: Preparing,
    capture_cut: false,
    renew_failure: None,
    commit_timed_out: false,
  }
}

///|
#export_name("clientStartNodeApprovedReadRenewal")
pub fn client_start_node_approved_read_renewal(
  kind : String,
  lease_ms : Int64,
  arm : (Int32) -> Unit,
) -> Unit {
  if kind == "source" {
    arm(client_node_approved_model_renewal_interval(lease_ms))
  }
}

///|
#export_name("clientTickNodeApprovedReadRenewal")
pub fn NodeApprovedReadFlight::client_tick_node_approved_read_renewal(
  self : NodeApprovedReadFlight,
  renew : () -> Unit,
  stop : () -> Unit,
) -> Unit {
  if self.capture_cut {
    return
  }
  if @node_journal.attempt(renew) is Err(cause) {
    self.renew_failure = Some(cause)
    stop()
  }
}

///|
#export_name("clientAssertNodeApprovedReadCurrent")
pub fn NodeApprovedReadFlight::client_assert_node_approved_read_current(
  self : NodeApprovedReadFlight,
  check : () -> Unit,
  refused : (@node_journal.HostError) -> Unit,
) -> Unit {
  if self.renew_failure is Some(cause) {
    refused(cause)
  } else {
    check()
  }
}

///|
extern "js" fn node_approved_read_settle_capture(
  capture : () -> NodeApprovedResumeSettlement,
  settle : () -> Unit,
) -> NodeApprovedResumeSettlement =
  #|async (capture, settle) => {
  #|  try { return await capture(); } finally { settle(); }
  #|}

///|
#export_name("clientWithNodeApprovedReadCapture")
pub fn NodeApprovedReadFlight::client_with_node_approved_read_capture(
  self : NodeApprovedReadFlight,
  renew : () -> Unit,
  capture : () -> NodeApprovedResumeSettlement,
) -> NodeApprovedResumeSettlement {
  renew()
  self.capture_cut = true
  node_approved_read_settle_capture(capture, () => self.capture_cut = false)
}

///|
#export_name("clientRetainNodeApprovedReadWorkspace")
pub fn NodeApprovedReadFlight::client_retain_node_approved_read_workspace(
  self : NodeApprovedReadFlight,
) -> Unit {
  if self.workspace is Preparing {
    self.workspace = Retained
  }
}

///|
fn NodeApprovedReadFlight::release_workspace(
  self : NodeApprovedReadFlight,
  release : () -> Unit,
) -> Unit {
  if !(self.workspace is Released) {
    self.workspace = Released
    release()
  }
}

///|
#export_name("clientReleaseNodeApprovedReadAfterCleanup")
pub fn NodeApprovedReadFlight::client_release_node_approved_read_after_cleanup(
  self : NodeApprovedReadFlight,
  complete : Bool,
  release : () -> Unit,
) -> Unit {
  if complete {
    self.release_workspace(release)
  }
}

///|
#export_name("clientFinishNodeApprovedRead")
pub fn NodeApprovedReadFlight::client_finish_node_approved_read(
  self : NodeApprovedReadFlight,
  stop : () -> Unit,
  release : () -> Unit,
) -> Unit {
  stop()
  if self.workspace is Preparing {
    self.release_workspace(release)
  }
}

///|
#export_name("clientMarkNodeApprovedReadCommitTimeout")
pub fn NodeApprovedReadFlight::client_mark_node_approved_read_commit_timeout(
  self : NodeApprovedReadFlight,
) -> Unit {
  self.commit_timed_out = true
}

///|
#export_name("clientNodeApprovedReadCommitTimedOut")
pub fn NodeApprovedReadFlight::client_node_approved_read_commit_timed_out(
  self : NodeApprovedReadFlight,
) -> Bool {
  self.commit_timed_out
}

///|
extern "js" fn throw_node_effect_resume_selection(
  cause : @node_journal.HostError,
) -> ClientNodeEffectResumeSelection? = "cause => { throw cause; }"

///|
#export_name("clientRequireNodeApprovedEffectSelection")
pub fn client_require_node_approved_effect_selection(
  selected : Result[
    ClientNodeEffectResumeSelection?,
    ClientNodeEffectResolutionIssue,
  ],
  denied : () -> @node_journal.HostError,
) -> ClientNodeEffectResumeSelection? {
  match selected {
    Ok(value) => value
    Err(ResumeAuthorizationChanged) =>
      throw_node_effect_resume_selection(denied())
    Err(issue) =>
      throw_node_effect_resume_selection(reconciliation_failure(issue))
  }
}

///|
pub(all) struct NodeApprovedEffectSelectionPorts {
  settle_revoked : (ClientNodeEffectRevalidation) -> @js_async.Promise[
    NodeQueryValue,
  ]
  observe_revoked : (ClientNodeEffectResumeAdmissionInput) -> @js_async.Promise[
    Unit,
  ]
  start : (ClientNodeEffectOpenedResume) -> @js_async.Promise[NodeQueryValue]
}

///|
extern "js" fn approved_effect_revocation_reply(
  receipt : NodeQueryValue,
) -> NodeQueryValue = "receipt => ({ status: 'failed', receipt })"

///|
#export_name("clientDriveNodeApprovedEffectSelection")
pub fn client_drive_node_approved_effect_selection(
  selected : ClientNodeEffectResumeSelection?,
  ports : NodeApprovedEffectSelectionPorts,
) -> @js_async.Promise[NodeQueryValue] {
  @js_async.Promise::from_async(() => {
    try {
      if selected is Some({ revoked: Some(original), .. }) {
        let receipt = await_effect_restore_port(() => {
          (ports.settle_revoked)(original)
        })
        if original.stop_input is Some(input) {
          await_effect_restore_port(() => (ports.observe_revoked)(input))
        }
        return approved_effect_revocation_reply(receipt)
      }
      if selected is Some({ opened: Some(original), .. }) {
        return await_effect_restore_port(() => (ports.start)(original))
      }
      absent_node_query_value()
    } catch {
      NodeEffectRestoreHostFailure(cause) => reject_node_query(cause)
    }
  })
}

///|
#export_name("clientRequireNodeApprovedEffectClaim")
pub fn client_require_node_approved_effect_claim(
  intent : String,
  claimant : String,
  generation : Double,
  expected_intent : String,
  expected_claimant : String,
  expected_generation : Double,
  current : () -> Unit,
  refuse : () -> Unit,
) -> Unit {
  current()
  if intent != expected_intent ||
    claimant != expected_claimant ||
    generation != expected_generation {
    refuse()
  }
}
