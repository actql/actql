///|
extern "js" fn checkpoint_reply(
  wire : String,
) -> ClientNodeCheckpointApprovalReply = "wire => wire"

///|
test "answer admission checks the original role after signing and limit availability" {
  inspect(
    client_admit_node_checkpoint_approval(
      true,
      true,
      false,
      () => abort("read role without limits"),
      false,
      false,
      true,
    )
    is None,
    content="true",
  )
  inspect(
    client_admit_node_checkpoint_approval(
      true,
      true,
      true,
      () => false,
      false,
      true,
      true,
    )
    is None,
    content="true",
  )
  inspect(
    client_admits_node_local_checkpoint_signing(
      true,
      true,
      true,
      true,
      true,
      () => false,
      () => abort("read answerer after reader refusal"),
    ),
    content="false",
  )
}

///|
test "approval resolves, observes, launches and decodes each answer in request order" {
  let target : ClientNodeCheckpointResumeTarget = {
    scope: {
      namespace_id: "namespace",
      authority_scope_cid: "authority",
      store_binding: "store",
    },
    checkpoint_id: "checkpoint",
    checkpoint_cid: "cid",
    run_definition_cid: "run",
  }
  let items : FixedArray[ClientNodeEffectAnswerInput] = [
    { checkpointCid: "one", resolutionWire: "", approvalEvidenceWire: "", },
    { checkpointCid: "two", resolutionWire: "", approvalEvidenceWire: "", },
  ]
  let events : Array[String] = []
  let plan = client_admit_node_checkpoint_approval(
    true,
    true,
    true,
    () => true,
    false,
    true,
    true,
  ).unwrap()
  inspect(plan.actor_after_original, content="true")
  inspect(plan.uses_evidence(false), content="false")
  inspect(plan.uses_evidence(true), content="true")
  ignore(
    plan.resolve_batch(
      items,
      item => {
        events.push("resolve " + item.checkpointCid)
        let committed = item.checkpointCid == "one"
        {
          wire: item.checkpointCid,
          committed_run_definition_cid: if committed {
            Some("run")
          } else {
            None
          },
          resume_target: if committed {
            Some(target)
          } else {
            None
          },
          target_resume_target: if committed {
            Some(target)
          } else {
            None
          },
          model_resume_target: if committed {
            Some(target)
          } else {
            None
          },
        }
      },
      cid => events.push("observe " + cid),
      _ => events.push("effect"),
      _ => events.push("target"),
      _ => events.push("model"),
      wire => {
        events.push("decode " + wire)
        checkpoint_reply(wire)
      },
    ),
  )
  assert_eq(events, [
    "resolve one", "observe run", "effect", "target", "model", "decode one", "resolve two",
    "decode two",
  ])
  let retained = client_admit_node_checkpoint_approval(
    true,
    true,
    true,
    () => true,
    true,
    false,
    true,
  ).unwrap()
  inspect(retained.direct_original, content="true")
  inspect(retained.actor_after_original, content="true")
  inspect(retained.uses_evidence(false), content="true")
  inspect(retained.launch_after_answer, content="false")
  let deferred = client_admit_node_checkpoint_approval(
    true,
    true,
    true,
    () => true,
    false,
    false,
    false,
  ).unwrap()
  inspect(deferred.launch_after_answer, content="false")
}

///|
test "local approval shares one physical answer view and retires it once" {
  let view = client_new_node_local_checkpoint_answer()
  let events : Array[String] = []
  fn prepare() {
    view.prepare(() => events.push("metadata"), () => events.push("answer"))
  }
  fn retire() {
    view.retire(() => events.push("retire"))
  }
  retire()
  prepare()
  prepare()
  retire()
  retire()
  assert_eq(events, ["metadata", "answer", "retire"])
}
