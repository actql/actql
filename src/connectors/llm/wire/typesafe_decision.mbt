///|
let typesafe_questions : DecisionQuestionCodec = {
  boolean_type: "noul",
  max_choices: 255,
  max_levels: 10,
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
  probability: @environment.initial_jev_decision_profile(),
  request: {
    model_key: "model",
    state_key: "state",
    questions_key: "questions",
    questions: typesafe_questions,
  },
}

///|
/// SDK options retain the logical Boolean spelling and the same physical bounds.
pub let registered_sdk_decision_questions : DecisionQuestionCodec = {
  ..typesafe_questions,
  boolean_type: "boolean",
}
