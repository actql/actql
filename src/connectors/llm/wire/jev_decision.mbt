///|
/// Encode the request observed at the pinned Jev SDK's HTTP boundary.
/// Questions originate in the existing checked Decision projection. Jev
/// spells the boolean question discriminator "noul" on that boundary.
pub fn emit_jev_decision_request(
  writer : @encode.Writer,
  model : String,
  state : Json,
  questions : Map[String, Json],
) -> Unit raise @encode.EncodeFailure {
  @encode.begin_object(writer)
  @encode.key(writer, "model")
  @encode.string_value(writer, model)
  @encode.key(writer, "questions")
  @encode.begin_object(writer)
  for id, question in questions {
    @encode.key(writer, id)
    match question {
      Object(fields) if fields.get("type") == Some(Json::string("boolean")) => {
        @encode.begin_object(writer)
        for key, value in fields {
          @encode.key(writer, key)
          if key == "type" {
            @encode.string_value(writer, "noul")
          } else {
            @encode.emit_json(value, writer)
          }
        }
        @encode.end_object(writer)
      }
      _ => @encode.emit_json(question, writer)
    }
  }
  @encode.end_object(writer)
  @encode.key(writer, "state")
  @encode.emit_json(state, writer)
  @encode.end_object(writer)
}

///|
/// Reported facts from the original Jev envelope. The raw answer tree stays
/// with the caller for the existing answer correspondence and precision
/// validator. SDK-derived confidence is not an observation of this wire.
pub fn observe_jev_decision_response(
  root : @decode.Cursor,
) -> Result[(String?, ReportedTokenUsage), Unit] {
  response_identifier(root, "model").map(model => {
    (model, response_usage(root, "usage", "input_tokens", "output_tokens"))
  })
}
