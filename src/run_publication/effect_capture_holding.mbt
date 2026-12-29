///|
/// An exact private capture binding issued only after the existing computation
/// evidence Owner validates the original Run, Preview and complete capture.
/// This authorizes physical custody, never approval or execution.
struct EffectCaptureHoldingBinding {
  authority : String
  holding : String
  capture : PublicationContract
  run_definition_cid : String
}

///|
pub fn prepare_effect_capture_holding_binding(
  run : PublicationContract,
  invocation : PublicationContract,
  definitions : Array[PublicationContract],
  artifacts : Array[PublicationContract],
  manifest : PublicationContract,
  receipt : PublicationContract,
  captured : PublicationContract,
  preview : EffectPreviewIdentity,
  store_authority : String,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  prepared~ : PreparedCapturedEffectRun? = None,
) -> Result[EffectCaptureHoldingBinding, RunEvidenceChainIssue] {
  guard effect_computation_record_holding_cid(run, store_authority)
    is Some(holding) else {
    return Err(EvidenceReferenceMismatch("store_authority_cid"))
  }
  let checked = match prepared {
    Some(original) =>
      validate_prepared_effectful_computation_evidence_chain(
        run, invocation, definitions, artifacts, manifest, receipt, captured, original,
        preview, max_bytes, max_nodes, max_depth,
      )
    None =>
      validate_effectful_computation_evidence_chain(
        run, invocation, definitions, artifacts, manifest, receipt, captured, preview,
        max_bytes, max_nodes, max_depth,
      )
  }
  checked.map(_ => {
    effect_capture_holding_binding(run, captured, store_authority, holding)
  })
}

///|
fn effect_capture_holding_binding(
  run : PublicationContract,
  captured : PublicationContract,
  authority : String,
  holding : String,
) -> EffectCaptureHoldingBinding {
  { authority, holding, capture: captured, run_definition_cid: run.identity, }
}

///|
/// Bind the already admitted computation to the selected Store. This has no
/// execution meaning and does not revalidate the same captured evidence.
pub fn RetainedEffectfulComputation::bind_capture_holding(
  self : Self,
  store_authority : String,
) -> Result[EffectCaptureHoldingBinding, RunEvidenceChainIssue] {
  let { run_definition, captured_run, .. } = self.inputs
  guard effect_computation_record_holding_cid(run_definition, store_authority)
    is Some(holding) else {
    return Err(EvidenceReferenceMismatch("store_authority_cid"))
  }
  Ok(
    effect_capture_holding_binding(
      run_definition, captured_run, store_authority, holding,
    ),
  )
}

///|
pub fn effect_capture_holding_run_definition_cid(
  binding : EffectCaptureHoldingBinding,
) -> String {
  binding.run_definition_cid
}

///|
pub fn effect_capture_holding_authority(
  binding : EffectCaptureHoldingBinding,
) -> String {
  binding.authority
}

///|
pub fn effect_capture_holding_identity(
  binding : EffectCaptureHoldingBinding,
) -> String {
  binding.holding
}

///|
pub fn effect_capture_holding_contract(
  binding : EffectCaptureHoldingBinding,
) -> PublicationContract {
  binding.capture
}
