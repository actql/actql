///|
pub(all) struct ClientNodeCheckpointApproval {
  direct_original : Bool
  actor_after_original : Bool
  launch_after_answer : Bool
}

///|
#export_name("clientAdmitNodeCheckpointApproval")
pub fn client_admit_node_checkpoint_approval(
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
#export_name("clientNodeCheckpointApprovalUsesEvidence")
pub fn ClientNodeCheckpointApproval::uses_evidence(
  self : ClientNodeCheckpointApproval,
  has_model : Bool,
) -> Bool {
  self.direct_original || has_model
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
