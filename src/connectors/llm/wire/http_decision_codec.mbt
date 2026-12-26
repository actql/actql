///|
/// The selected protocol supplies both the request encoding and the registered
/// probability contract for the original response.
pub struct PortableDecisionHttp {
  route : PortableModelHttpRoute
  probability : @environment.DecisionProbabilityProfile
  request : DecisionHttpCodec
}

///|
pub struct DecisionHttpCodec {
  model_key : String
  state_key : String
  questions_key : String
  questions : DecisionQuestionCodec
}

///|
pub struct DecisionQuestionCodec {
  boolean_type : String
  max_choices : Int32
  max_levels : Int32
}

///|
pub fn DecisionQuestionCodec::supports_criteria(
  self : Self,
  kind : String,
  count : Int32,
) -> Bool {
  match kind {
    "choice" => count <= self.max_choices
    "score" => count <= self.max_levels
    _ => false
  }
}

///|
pub fn DecisionQuestionCodec::question_type(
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
pub fn DecisionHttpCodec::begin_request(
  self : Self,
  writer : @encode.Writer,
  model : String,
  remaining : Int32,
) -> Int32 raise @encode.EncodeFailure {
  if model.length() > remaining - 8 {
    raise @encode.OutputLimit
  }
  @encode.begin_object(writer)
  @encode.key(writer, self.model_key)
  @encode.string_value(writer, model)
  @encode.key(writer, self.state_key)
  model.length() + 8
}

///|
pub fn DecisionHttpCodec::begin_questions(
  self : Self,
  writer : @encode.Writer,
) -> Unit raise @encode.EncodeFailure {
  @encode.key(writer, self.questions_key)
}
