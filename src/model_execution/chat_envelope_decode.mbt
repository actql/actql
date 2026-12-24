///|
// Private physical codec child, not another execution or permission owner.
// The original HTTP bytes/EOF/status and Artifact custody remain independent.
priv enum ChatEnvelopePhase {
  ParseChat(@source.JsonParse)
  AdmitChat(@decode.Admission)
  ScanChat(@llm_wire.IncrementalHttpResponse)
  ChatReclaimed
}

///|
type ChatEnvelopeFacts = @llm_wire.StructuredResponse

///|
priv struct ChatEnvelopeDecode {
  mut phase : ChatEnvelopePhase
  limits : @environment.ModelResponseProfileLimits
  mode : PortableGenerationHttp
  mut remaining : Int32
}

///|
fn start_chat_envelope_decode(
  body : String,
  limits : @environment.ModelResponseProfileLimits,
  mode~ : PortableGenerationHttp = default_portable_generation_http(),
) -> Result[ChatEnvelopeDecode, ModelExecutionIssue] {
  if limits.parse_work <= 0 {
    return Err(WorkLimit)
  }
  let parse = match
    @source.start_json_parse(
      body,
      {
        max_input_bytes: limits.response_bytes,
        max_nodes: limits.parse_nodes,
        max_depth: limits.parse_depth,
      },
      data_keys=true,
    ) {
    Ok(parse) => parse
    Err(issue) => return Err(model_response_source_issue(issue.issue))
  }
  Ok({ phase: ParseChat(parse), limits, mode, remaining: limits.parse_work, })
}

///|
fn cancel_chat_envelope_decode(cursor : ChatEnvelopeDecode) -> Unit {
  match cursor.phase {
    ParseChat(parse) => @source.cancel_json_parse(parse)
    AdmitChat(admission) => @decode.cancel_admission(admission)
    ScanChat(_) | ChatReclaimed => ()
  }
  cursor.phase = ChatReclaimed
}

///|
fn chat_envelope_usage(cursor : ChatEnvelopeDecode) -> ModelPhysicalUsage? {
  guard cursor.phase is ScanChat(scanner) else { return None }
  Some(http_response_usage(scanner.usage()))
}

///|
fn http_response_usage(
  usage : @llm_wire.ReportedTokenUsage,
) -> ModelPhysicalUsage {
  { input_tokens: usage.input_tokens, output_tokens: usage.output_tokens, }
}

///|
fn advance_chat_envelope_decode(
  cursor : ChatEnvelopeDecode,
) -> Result[ChatEnvelopeFacts?, ModelExecutionIssue] {
  if cursor.phase is ChatReclaimed {
    return Err(OutputIdentity)
  }
  if cursor.remaining <= 0 {
    cancel_chat_envelope_decode(cursor)
    return Err(WorkLimit)
  }
  cursor.remaining -= 1
  match cursor.phase {
    ParseChat(parse) =>
      match @source.advance_json_parse(parse, 1) {
        Ok(@source.JsonParseContinue(..)) => ()
        Ok(@source.JsonParseComplete(source, ..)) => {
          let admission = match
            @decode.start_admission(source.node, {
              max_nodes: cursor.limits.parse_nodes,
              max_depth: cursor.limits.parse_depth,
              max_string_bytes: cursor.limits.response_bytes,
              max_total_string_bytes: cursor.limits.response_bytes,
            }) {
            Ok(admission) => admission
            Err(issue) => {
              cancel_chat_envelope_decode(cursor)
              return Err(model_response_admission_issue(issue.kind))
            }
          }
          cursor.phase = AdmitChat(admission)
        }
        Ok(@source.JsonParseFailed(issue, ..)) => {
          cancel_chat_envelope_decode(cursor)
          return Err(model_response_source_issue(issue.issue))
        }
        Err(_) => {
          cancel_chat_envelope_decode(cursor)
          return Err(OutputIdentity)
        }
      }
    AdmitChat(admission) =>
      match @decode.advance_admission(admission, 1) {
        Ok(@decode.AdmissionContinue(..)) => ()
        Ok(@decode.AdmissionComplete(root, ..)) => {
          if @decode.object_length(root) is None {
            cancel_chat_envelope_decode(cursor)
            return Err(OutputValue)
          }
          match cursor.mode.response() {
            @llm_wire.Incremental(start) => cursor.phase = ScanChat(start(root))
            @llm_wire.Whole(project) => {
              // Charge the admitted tree before handing it to the projection.
              let work = 8L * @decode.admission_usage(root).nodes.to_int64()
              if work > cursor.remaining.to_int64() {
                cancel_chat_envelope_decode(cursor)
                return Err(WorkLimit)
              }
              cursor.remaining -= work.to_int()
              cursor.phase = ChatReclaimed
              return Ok(Some(project(root)))
            }
          }
        }
        Ok(@decode.AdmissionFailed(issue, ..)) => {
          cancel_chat_envelope_decode(cursor)
          return Err(model_response_admission_issue(issue.kind))
        }
        Err(_) => {
          cancel_chat_envelope_decode(cursor)
          return Err(OutputIdentity)
        }
      }
    ScanChat(scanner) =>
      if scanner.advance() is Some(facts) {
        cursor.phase = ChatReclaimed
        return Ok(Some(facts))
      }
    ChatReclaimed => return Err(OutputIdentity)
  }
  Ok(None)
}
