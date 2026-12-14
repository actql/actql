///|
/// A complete physical reply still needs Salesforce evidence before it can
/// become an Effect outcome. Keep a malformed success distinct from an
/// unrecognized rejection; neither confirms the state of any row.
pub(all) enum WriteHttpObservation[Response, Issue] {
  Classified(Response)
  Unclassified(Issue)
  UntypedProviderResponse
}

///|
fn[Response, Issue] classify_write_http_projection(
  success_status : Bool,
  projected : Result[Response, Issue],
) -> WriteHttpObservation[Response, Issue] {
  match projected {
    Ok(response) => Classified(response)
    Err(issue) if success_status => Unclassified(issue)
    Err(_) => UntypedProviderResponse
  }
}

///|
pub fn classify_single_write_observation(
  request : SingleWriteRequest,
  status : Int32,
  body : Bytes,
  limits : WriteCollectionResponseLimits,
) -> WriteHttpObservation[WriteSingleResponse, WriteSingleResponseIssue] {
  let success_status = status >= 200 && status < 300
  let projected = if success_status {
    project_write_single_success(
      status,
      body,
      single_write_request_kind(request),
      limits,
    )
  } else {
    project_write_single_rejection(status, body, request, limits)
  }
  classify_write_http_projection(success_status, projected)
}

///|
pub fn classify_collection_write_observation(
  request : WriteCollectionRequest,
  status : Int32,
  body : Bytes,
  limits : WriteCollectionResponseLimits,
) -> WriteHttpObservation[WriteCollectionResponse, WriteCollectionResponseIssue] {
  classify_write_http_projection(
    status >= 200 && status < 300,
    project_write_collection_response_for_request(status, body, request, limits),
  )
}
