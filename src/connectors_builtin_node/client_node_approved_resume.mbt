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
) -> NodeApprovedResumeSettlement {
  node_approved_resume_then(previous, begin, _ => begin())
}

///|
#external
pub type NodeApprovedResumeLeaseEnd

///|
extern "js" fn node_approved_resume_lease_end(
  value : NodeApprovedResumeLeaseEnd,
  present : (Double) -> Unit,
) -> Unit = "(value, present) => { if (value !== undefined) present(value) }"

///|
#export_name("clientScheduleNodeApprovedEffectRetry")
pub fn client_schedule_node_approved_effect_retry(
  lease_end : NodeApprovedResumeLeaseEnd,
  stopped : Bool,
  pre_send_refusal : () -> Bool,
  schedule : (Double) -> Unit,
) -> Unit {
  node_approved_resume_lease_end(lease_end, end => {
    if !stopped && !pre_send_refusal() {
      schedule(end)
    }
  })
}

///|
struct NodeApprovedModelFlight {
  mut journal_cut : Bool
  mut failure : @node_journal.HostError?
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
  renew : () -> Unit,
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
    renew()
    self.journal_cut = true
  }
}

///|
#export_name("clientTickNodeApprovedModelRenewal")
pub fn NodeApprovedModelFlight::client_tick_node_approved_model_renewal(
  self : NodeApprovedModelFlight,
  renew : () -> Unit,
  stop_timer : () -> Unit,
  cancel : () -> Unit,
) -> Unit {
  if self.journal_cut {
    return
  }
  if @node_journal.attempt(renew) is Err(cause) {
    stop_timer()
    self.failure = Some(cause)
    cancel()
  }
}

///|
#export_name("clientNodeApprovedModelRenewalInterval")
pub fn client_node_approved_model_renewal_interval(lease_ms : Int64) -> Int32 {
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
  stop_timer : () -> Unit,
) -> Unit {
  self.effect_handoff = true
  stop_timer()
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
