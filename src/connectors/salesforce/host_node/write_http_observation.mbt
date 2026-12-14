///|
#external
type JsWriteObservation

///|
#external
type JsWriteObservationReply

///|
extern "js" fn observed_single_success(
  observation : JsWriteObservation,
  response : @catalog.WriteSingleResponse,
  result : FixedArray[String],
) -> JsWriteObservationReply =
  #|(observation, response, result) => Object.freeze({
  #|  kind: "typed-success-response", observation, response, result
  #|})

///|
extern "js" fn observed_single_rejection(
  observation : JsWriteObservation,
  response : @catalog.WriteSingleResponse,
) -> JsWriteObservationReply =
  #|(observation, response) => Object.freeze({
  #|  kind: "typed-failure-response", observation, response
  #|})

///|
extern "js" fn observed_collection_rows(
  observation : JsWriteObservation,
  result : @catalog.WriteCollectionResponse,
  row_count : Int32,
) -> JsWriteObservationReply =
  #|(observation, result, rowCount) => Object.freeze({
  #|  kind: "typed-row-response", observation, result, rowCount
  #|})

///|
extern "js" fn unclassified_write_observation(
  observation : JsWriteObservation,
  issue : SalesforceCatalogBridgeIssue,
) -> JsWriteObservationReply =
  #|(observation, issue) => Object.freeze({
  #|  kind: "unclassified-response", observation,
  #|  cause: Object.assign(new Error("MoonBitHostFailure", {cause: issue}), {code: "MoonBitHostFailure"})
  #|})

///|
extern "js" fn untyped_write_observation(
  observation : JsWriteObservation,
) -> JsWriteObservationReply =
  #|observation => Object.freeze({kind: "provider-response", observation})

///|
#export_name("salesforceClassifySingleWriteObservation")
pub fn salesforce_classify_single_write_observation(
  request : @catalog.SingleWriteRequest,
  status : Int32,
  body : Bytes,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  observation : JsWriteObservation,
) -> JsWriteObservationReply {
  match
    @catalog.classify_single_write_observation(request, status, body, {
      max_bytes,
      max_nodes,
      max_depth,
      max_rows: 1,
    }) {
    Classified(response) =>
      match @catalog.write_single_result(response) {
        RowApplied(id, created) =>
          observed_single_success(observation, response, [
            id,
            if created {
              "created"
            } else {
              "updated"
            },
            @catalog.write_single_response_sha256(response),
          ])
        RowFailed(_) => observed_single_rejection(observation, response)
      }
    Unclassified(issue) =>
      unclassified_write_observation(observation, WriteSingleResponse(issue))
    UntypedProviderResponse => untyped_write_observation(observation)
  }
}

///|
#export_name("salesforceClassifyCollectionWriteObservation")
pub fn salesforce_classify_collection_write_observation(
  request : @catalog.WriteCollectionRequest,
  status : Int32,
  body : Bytes,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  max_rows : Int32,
  observation : JsWriteObservation,
) -> JsWriteObservationReply {
  match
    @catalog.classify_collection_write_observation(request, status, body, {
      max_bytes,
      max_nodes,
      max_depth,
      max_rows,
    }) {
    Classified(response) =>
      observed_collection_rows(
        observation,
        response,
        @catalog.write_collection_result_count(response),
      )
    Unclassified(issue) =>
      unclassified_write_observation(
        observation,
        WriteCollectionResponse(issue),
      )
    UntypedProviderResponse => untyped_write_observation(observation)
  }
}
