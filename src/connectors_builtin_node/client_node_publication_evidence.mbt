///|
#external
pub type NodePublicationEvidenceValue

///|
#external
pub type NodePublicationEvidenceProviders

///|
extern "js" fn node_publication_evidence_providers(
  providers : NodePublicationEvidenceProviders,
) -> FixedArray[NodePublicationEvidenceValue] = "providers => Array.from(providers.values())"

///|
extern "js" fn NodePublicationEvidenceValue::has_raw_capture(
  self : Self,
) -> Bool = "provider => provider.rawCaptureSelection !== undefined"

///|
extern "js" fn node_publication_evidence_available(
  value : NodePublicationEvidenceValue,
) -> @js_async.Promise[NodePublicationEvidenceValue] = "value => Promise.resolve(value)"

///|
pub struct NodePublicationEvidence {
  priv startup : NodePublicationEvidenceValue?
  priv raw_selected : Bool
  priv persist : ((NodePublicationEvidenceValue) -> @js_async.Promise[Unit])?
  priv mut original : @js_async.Promise[NodePublicationEvidenceValue]?
}

///|
extern "js" fn refuse_node_publication_evidence(
  cause : @node_journal.HostError,
) -> NodePublicationEvidence = "cause => { throw cause; }"

///|
extern "js" fn complete_node_publication_evidence(
  pending : @js_async.Promise[
    Result[NodePublicationEvidence, @node_journal.HostError],
  ],
  complete : (Result[NodePublicationEvidence, @node_journal.HostError]) -> NodePublicationEvidence,
) -> @js_async.Promise[NodePublicationEvidence] = "(pending, complete) => pending.then(complete)"

///|
#export_name("clientOwnNodePublicationEvidence")
pub fn client_own_node_publication_evidence(
  providers : NodePublicationEvidenceProviders,
  explicit_key : Bool,
  persist : ((NodePublicationEvidenceValue) -> @js_async.Promise[Unit])?,
  open : () -> @js_async.Promise[NodePublicationEvidenceValue],
) -> @js_async.Promise[NodePublicationEvidence] {
  let opening = @js_async.Promise::from_async(() => {
    let raw_selected = persist is Some(_) ||
      node_publication_evidence_providers(providers).any(provider => {
        provider.has_raw_capture()
      })
    if explicit_key || raw_selected {
      let evidence = await_effect_restore_port(open) catch {
        NodeEffectRestoreHostFailure(cause) => return Err(cause)
      }
      Ok({
        startup: Some(evidence),
        raw_selected,
        persist,
        original: Some(node_publication_evidence_available(evidence)),
      })
    } else {
      Ok({ startup: None, raw_selected, persist, original: None, })
    }
  })
  complete_node_publication_evidence(opening, outcome => {
    match outcome {
      Ok(original) => original
      Err(cause) => refuse_node_publication_evidence(cause)
    }
  })
}

///|
extern "js" fn absent_node_publication_evidence() -> NodePublicationEvidenceValue = "() => undefined"

///|
#export_name("clientNodeStartupPublicationEvidence")
pub fn client_node_startup_publication_evidence(
  owner : NodePublicationEvidence,
) -> NodePublicationEvidenceValue {
  owner.startup.unwrap_or_else(absent_node_publication_evidence)
}

///|
#export_name("clientNodeModelPublicationEvidence")
pub fn client_node_model_publication_evidence(
  owner : NodePublicationEvidence,
) -> NodePublicationEvidenceValue {
  if owner.raw_selected && owner.startup is Some(evidence) {
    evidence
  } else {
    absent_node_publication_evidence()
  }
}

///|
#export_name("clientBorrowNodePublicationEvidence")
pub fn client_borrow_node_publication_evidence(
  owner : NodePublicationEvidence,
  open : () -> @js_async.Promise[NodePublicationEvidenceValue],
) -> @js_async.Promise[NodePublicationEvidenceValue] {
  match owner.original {
    Some(original) => original
    None => {
      let original = open()
      owner.original = Some(original)
      original
    }
  }
}

///|
#export_name("clientRecoverNodePublicationEvidence")
pub fn client_recover_node_publication_evidence(
  owner : NodePublicationEvidence,
  recovery_required : () -> Bool,
  initialize : (NodePublicationEvidenceValue) -> @js_async.Promise[Unit],
) -> @js_async.Promise[Unit] {
  finish_node_lifecycle(() => {
    try {
      if owner.startup is Some(evidence) {
        if restore_effect_port(recovery_required) {
          await_effect_restore_port(() => initialize(evidence))
        }
        if owner.persist is Some(persist) {
          await_effect_restore_port(() => persist(evidence))
        }
      }
      Ok(())
    } catch {
      NodeEffectRestoreHostFailure(cause) => Err(cause)
    }
  })
}
