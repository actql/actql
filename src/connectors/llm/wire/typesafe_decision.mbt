///|
/// The Host streams the checked Decision state and positional questions
/// directly into this envelope. No text generation settings are implied.
pub struct PortableDecisionHttp {
  route : PortableModelHttpRoute
  boolean_type : String
}

///|
let typesafe_decision_http : PortableDecisionHttp = {
  route: {
    api_mode: "typesafe-decision",
    codec_id: "actql/typesafe-decision-envelope",
    project_provider_kind: "typesafe",
    builder_id: "actql/native-portable-http",
    headers: bearer_http_headers,
  },
  boolean_type: "noul",
}

///|
pub fn PortableDecisionHttp::question_type(
  self : Self,
  kind : String,
) -> String {
  if kind == "boolean" {
    self.boolean_type
  } else {
    kind
  }
}

///|
/// Prepay the model scan and the envelope operations. State and question
/// steps consume the same writer and the remainder of the original budget.
pub fn begin_decision_http_request(
  writer : @encode.Writer,
  model : String,
  remaining : Int32,
) -> Int32 raise @encode.EncodeFailure {
  if model.length() > remaining - 8 {
    raise @encode.OutputLimit
  }
  @encode.begin_object(writer)
  @encode.key(writer, "model")
  @encode.string_value(writer, model)
  @encode.key(writer, "state")
  model.length() + 8
}

///|
pub fn begin_decision_http_questions(
  writer : @encode.Writer,
) -> Unit raise @encode.EncodeFailure {
  @encode.key(writer, "questions")
}
