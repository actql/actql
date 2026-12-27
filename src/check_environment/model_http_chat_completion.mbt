///|
/// Admits the SDK-free, nonstreaming Chat generation completion shape.
pub fn model_http_chat_accepts_completion(
  streaming : () -> Bool,
  completion_basis : () -> String,
  has_sdk : () -> Bool,
) -> Bool {
  !streaming() && completion_basis() == "generation_finish" && !has_sdk()
}
