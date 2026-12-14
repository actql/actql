///|
/// A complete physical reply still needs provider evidence before it can
/// become an Effect outcome. Keep a malformed success distinct from an
/// unrecognized rejection; neither confirms the state of any row.
pub(all) enum WriteHttpObservation[Response, Issue] {
  Classified(Response)
  Unclassified(Issue)
  UntypedProviderResponse(Issue)
}

///|
pub fn[Response, Issue] classify_write_http_projection(
  success_status : Bool,
  projected : Result[Response, Issue],
) -> WriteHttpObservation[Response, Issue] {
  match projected {
    Ok(response) => Classified(response)
    Err(issue) if success_status => Unclassified(issue)
    Err(issue) => UntypedProviderResponse(issue)
  }
}
