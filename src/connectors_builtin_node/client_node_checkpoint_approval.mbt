///|
pub(all) struct ClientNodeCheckpointApproval {
  direct_original : Bool
  actor_after_original : Bool
  launch_after_answer : Bool
}

///|
fn client_admit_node_checkpoint_approval(
  configured : Bool,
  has_signing : Bool,
  has_limits : Bool,
  is_answerer : () -> Bool,
  retained_https : Bool,
  signed_profile : Bool,
  resume_after_answer : Bool,
) -> ClientNodeCheckpointApproval? {
  guard configured && has_signing && has_limits && is_answerer() else {
    return None
  }
  Some({
    direct_original: retained_https,
    actor_after_original: retained_https || signed_profile,
    launch_after_answer: !retained_https && resume_after_answer,
  })
}

///|
pub(all) struct NodeCheckpointApprovalAdmission {
  configured : Bool
  has_signing : Bool
  has_limits : Bool
  is_answerer : () -> Bool
  retained_https : Bool
  signed_profile : Bool
  resume_after_answer : Bool
}

///|
pub(all) struct NodeCheckpointApprovalPorts {
  abort_signal : () -> Unit
  denied : () -> @node_journal.HostError
  begin : () -> Unit
  close : (@node_journal.HostError) -> Unit
  direct : (ClientNodeCheckpointApproval) -> @js_async.Promise[NodeQueryValue]
  scoped : (ClientNodeCheckpointApproval) -> @js_async.Promise[NodeQueryValue]
}

///|
#export_name("clientExecuteNodeCheckpointApproval")
pub fn client_execute_node_checkpoint_approval(
  admission : NodeCheckpointApprovalAdmission,
  ports : NodeCheckpointApprovalPorts,
) -> @js_async.Promise[NodeQueryValue] {
  @js_async.Promise::from_async(() => {
    try {
      let plan = restore_effect_port(() => {
        client_admit_node_checkpoint_approval(
          admission.configured,
          admission.has_signing,
          admission.has_limits,
          admission.is_answerer,
          admission.retained_https,
          admission.signed_profile,
          admission.resume_after_answer,
        )
      })
      guard plan is Some(plan) else {
        return reject_node_query((ports.denied)())
      }
      restore_effect_port(ports.abort_signal)
      restore_effect_port(ports.begin)
      let value = await_effect_restore_port(() => {
        if plan.direct_original {
          (ports.direct)(plan)
        } else {
          (ports.scoped)(plan)
        }
      }) catch {
        NodeEffectRestoreHostFailure(cause) => {
          restore_effect_port(() => (ports.close)(cause))
          return reject_node_query(cause)
        }
      }
      restore_effect_port(() => (ports.close)(no_node_query_failure()))
      value
    } catch {
      NodeEffectRestoreHostFailure(cause) => reject_node_query(cause)
    }
  })
}

///|
fn ClientNodeCheckpointApproval::uses_evidence(
  self : ClientNodeCheckpointApproval,
  has_model : Bool,
) -> Bool {
  self.direct_original || has_model
}

///|
#export_name("clientReadNodeCheckpointApprovalEvidence")
pub fn ClientNodeCheckpointApproval::read_evidence(
  self : ClientNodeCheckpointApproval,
  has_model : Bool,
  with_evidence : () -> @js_async.Promise[NodeQueryValue],
  without_evidence : () -> NodeQueryValue,
) -> @js_async.Promise[NodeQueryValue] {
  @js_async.Promise::from_async(() => {
    try {
      if self.uses_evidence(has_model) {
        await_effect_restore_port(with_evidence)
      } else {
        restore_effect_port(without_evidence)
      }
    } catch {
      NodeEffectRestoreHostFailure(cause) => reject_node_query(cause)
    }
  })
}

///|
type ClientNodeCheckpointApprovalReply

///|
#export_name("clientRunNodeCheckpointApprovalBatch")
pub fn ClientNodeCheckpointApproval::resolve_batch(
  self : ClientNodeCheckpointApproval,
  items : FixedArray[ClientNodeEffectAnswerInput],
  resolve : (ClientNodeEffectAnswerInput) -> ClientNodeEffectAnswer,
  observe : (String) -> Unit,
  launch_effect : (ClientNodeCheckpointResumeTarget) -> Unit,
  launch_target : (ClientNodeCheckpointResumeTarget) -> Unit,
  launch_model : (ClientNodeCheckpointResumeTarget) -> Unit,
  decode : (String) -> ClientNodeCheckpointApprovalReply,
) -> FixedArray[ClientNodeCheckpointApprovalReply] {
  FixedArray::makei(items.length(), index => {
    let answer = resolve(items[index])
    if answer.committed_run_definition_cid is Some(original) {
      observe(original)
    }
    if self.launch_after_answer {
      if answer.resume_target is Some(target) {
        launch_effect(target)
      }
      if answer.target_resume_target is Some(target) {
        launch_target(target)
      }
      if answer.model_resume_target is Some(target) {
        launch_model(target)
      }
    }
    decode(answer.wire)
  })
}

///|
#export_name("clientOffersNodeLocalCheckpointAnswer")
pub fn client_offers_node_local_checkpoint_answer(
  embedded_local : Bool,
  has_reviewer : Bool,
) -> Bool {
  embedded_local && has_reviewer
}

///|
#export_name("clientAdmitsNodeLocalCheckpointSigning")
pub fn client_admits_node_local_checkpoint_signing(
  configured : Bool,
  has_signing : Bool,
  has_limits : Bool,
  local_principal : Bool,
  has_resource : Bool,
  is_reader : () -> Bool,
  is_answerer : () -> Bool,
) -> Bool {
  configured &&
  has_signing &&
  has_limits &&
  local_principal &&
  has_resource &&
  is_reader() &&
  is_answerer()
}

///|
// The physical signing view and callback stay in Node. This owner records
// whether they have been installed without retaining either of them.
struct ClientNodeLocalCheckpointAnswer {
  mut metadata_ready : Bool
  mut answer_ready : Bool
}

///|
#export_name("clientNewNodeLocalCheckpointAnswer")
pub fn client_new_node_local_checkpoint_answer() -> ClientNodeLocalCheckpointAnswer {
  { metadata_ready: false, answer_ready: false, }
}

///|
#export_name("clientPrepareNodeLocalCheckpointAnswer")
pub fn ClientNodeLocalCheckpointAnswer::prepare(
  self : ClientNodeLocalCheckpointAnswer,
  prepare_metadata : () -> Unit,
  prepare_answer : () -> Unit,
) -> Unit {
  if !self.metadata_ready {
    prepare_metadata()
    self.metadata_ready = true
  }
  if !self.answer_ready {
    prepare_answer()
    self.answer_ready = true
  }
}

///|
#export_name("clientRetireNodeLocalCheckpointAnswer")
pub fn ClientNodeLocalCheckpointAnswer::retire(
  self : ClientNodeLocalCheckpointAnswer,
  release : () -> Unit,
) -> Unit {
  if self.metadata_ready {
    release()
    self.metadata_ready = false
    self.answer_ready = false
  }
}

///|
#export_name("clientMatchesNodeCheckpointSigningOriginal")
pub fn client_matches_node_checkpoint_signing_original(
  stored : String,
  requested : String,
) -> Bool {
  stored == requested
}
