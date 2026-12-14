///|
/// Wire facts from an already admitted response. The execution owner
/// supplies the HTTP status, decides the next action and validates the answer
/// against the original Task.
pub(all) struct StructuredResponse {
  usage : ReportedTokenUsage
  reported_model : String?
  reported_revision : String?
  request_id : String?
  reason : String?
  result : StructuredResult
}

///|
pub(all) enum StructuredResult {
  Generated(String)
  Refused
  Incomplete
  NoCandidate
  GenerationFailed(String?)
  InvalidResponse
}

///|
fn response_field(root : @decode.Cursor, name : String) -> @decode.Cursor? {
  @decode.lookup_original_field(root, name)
}

///|
fn response_text(root : @decode.Cursor, name : String) -> String? {
  guard response_field(root, name) is Some(field) &&
    @decode.text(field) is Ok(value) else {
    return None
  }
  Some(value)
}

///|
fn response_error_code(root : @decode.Cursor, field : String) -> String? {
  match response_field(root, "error") {
    Some(error) => response_text(error, field)
    None => None
  }
}

///|
pub(all) struct ReportedTokenUsage {
  input_tokens : Int64?
  output_tokens : Int64?
  valid : Bool
}

///|
fn response_tokens(
  root : @decode.Cursor,
  name : String,
) -> Result[Int64?, Unit] {
  match response_field(root, name) {
    None => Ok(None)
    Some(field) if @decode.is_null(field) => Ok(None)
    Some(field) =>
      match @decode.safe_integer(field) {
        Ok(value) if value >= 0L => Ok(Some(value))
        _ => Err(())
      }
  }
}

///|
fn response_usage(
  root : @decode.Cursor,
  container : String,
  input : String,
  output : String,
) -> ReportedTokenUsage {
  match response_field(root, container) {
    None => { input_tokens: None, output_tokens: None, valid: true, }
    Some(usage) if @decode.is_null(usage) =>
      { input_tokens: None, output_tokens: None, valid: true, }
    Some(usage) if @decode.object_length(usage) is Some(_) => {
      let input = response_tokens(usage, input)
      let output = response_tokens(usage, output)
      {
        input_tokens: input.unwrap_or(None),
        output_tokens: output.unwrap_or(None),
        valid: input is Ok(_) && output is Ok(_),
      }
    }
    Some(_) => { input_tokens: None, output_tokens: None, valid: false, }
  }
}
