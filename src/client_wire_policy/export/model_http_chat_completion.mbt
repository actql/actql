///|
extern "js" fn wire_false(value : WireValue) -> Bool = "value => value === false"

///|
#export_name("modelHttpChatAcceptsCompletion")
pub fn model_http_chat_accepts_completion(installation : WireValue) -> Bool {
  @environment.model_http_chat_accepts_completion(
    () => !wire_false(wire_field(installation, "streaming")),
    () => wire_string(wire_field(installation, "completion_basis")),
    () => {
      !wire_undefined(wire_field(installation, "sdk")) &&
      !wire_null(wire_field(installation, "sdk"))
    },
  )
}
