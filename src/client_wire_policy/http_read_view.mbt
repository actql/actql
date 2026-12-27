///|
/// Plan delivery has no additional response budget. The other reads retain
/// their original rejection codes through validation and encoding.
pub(all) enum HttpReadView {
  Plan
  Inspect
  Explanation
  StaticExplanation
  Sample
  Control
}

///|
pub fn HttpReadView::issue(
  self : Self,
  valid : Bool,
  max_bytes : Double,
  encoded_bytes : () -> Double,
) -> String? {
  let (invalid, overflow) = match self {
    Plan =>
      return if valid { None } else { Some("InvalidClientHostRunPlanView") }
    Inspect => ("InvalidClientHostRunView", "InvalidClientHostRunView")
    Explanation =>
      ("InvalidClientHostRunExplanationView", "RunExplanationReadLimit")
    StaticExplanation =>
      ("InvalidClientHostStaticExplanationView", "StaticExplanationReadLimit")
    Sample => ("InvalidClientHostRunSample", "RunSampleReadLimit")
    Control =>
      ("InvalidClientHostControlOperationLookup", "RunControlReadLimit")
  }
  if !valid {
    Some(invalid)
  } else if encoded_bytes() <= max_bytes {
    None
  } else {
    Some(overflow)
  }
}
