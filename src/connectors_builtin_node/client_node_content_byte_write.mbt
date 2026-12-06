///|
type NodeSerializationWriteReply = Result[
  (String, String, String, Int32, Int32),
  @node_journal.HostError,
]

///|
/// The installed writer borrows each block only until the Promise settles.
#export_name("clientWriteNodeSerializationInput")
pub fn client_write_node_serialization_input(
  input : @publication_host.ClientSerializationInput,
  max_work : Int32,
  charge : (Int32) -> Bool,
  cancelled : () -> Bool,
  write : (Bytes, Int32, Int32) -> @js_async.Promise[Unit],
) -> @js_async.Promise[NodeSerializationWriteReply] {
  @js_async.Promise::from_async(() => {
    write_node_serialization_input(input, max_work, charge, cancelled, bytes => {
      let refusal : Ref[@node_journal.HostError?] = Ref(None)
      node_call_content_sink(
        write,
        bytes.data(),
        bytes.start_offset(),
        bytes.length(),
        cause => refusal.val = Some(cause),
      ).wait() catch {
        cause => return Err(node_content_sink_error(cause))
      }
      match refusal.val {
        Some(cause) => Err(cause)
        None => Ok(())
      }
    })
  })
}

///|
#export_name("clientWriteNodeGeneratedContentInput")
pub fn client_write_node_generated_content_input(
  holding : ClientNodeGeneratedContentHolding,
  input : @publication_host.ClientSerializationInput,
  max_work : Int32,
  charge : (Int32) -> Bool,
  cancelled : () -> Bool,
) -> @js_async.Promise[NodeSerializationWriteReply] {
  @js_async.Promise::from_async(() => {
    if !@publication_host.client_serialization_input_matches_encoder(
        input,
        holding.encoder,
      ) {
      return Err(node_content_refusal())
    }
    write_node_serialization_input(input, max_work, charge, cancelled, bytes => {
      holding.append(bytes)
    })
  })
}

///|
async fn write_node_serialization_input(
  input : @publication_host.ClientSerializationInput,
  max_work : Int32,
  charge : (Int32) -> Bool,
  cancelled : () -> Bool,
  write : async (BytesView) -> Result[Unit, @node_journal.HostError] noraise,
) -> NodeSerializationWriteReply noraise {
  let (result, work) = @publication_host.write_client_serialization_input(
    input, max_work, cancelled, write,
  )
  @node_journal.attempt(() => charge(work)).bind(accepted => {
    guard accepted else {
      return Err(node_publication_coded_error("GeneratedContentWorkLimit"))
    }
    result
    .map(completion => {
      (
        completion.name,
        completion.media_type,
        completion.content_cid,
        completion.size_bytes,
        completion.row_count,
      )
    })
    .map_err(issue => {
      match issue {
        Write(cause) => cause
        WorkExhausted =>
          node_publication_coded_error("GeneratedContentWorkLimit")
        Cancelled => node_publication_coded_error("GeneratedContentCancelled")
        Row(_) | Encoding(_) | Execution(_) => node_content_write_error(issue)
      }
    })
  })
}

///|
extern "js" fn node_call_content_sink(
  write : (Bytes, Int32, Int32) -> @js_async.Promise[Unit],
  buffer : Bytes,
  start : Int32,
  size : Int32,
  refuse : (@node_journal.HostError) -> Unit,
) -> @js_async.Promise[Unit] =
  #|(write, buffer, start, size, refuse) => Promise.resolve().then(() => write(buffer, start, size)).then(() => {}, refuse)

///|
extern "js" fn node_content_write_error(
  cause : @publication_host.ClientSerializationWriteIssue[
    @node_journal.HostError,
  ],
) -> @node_journal.HostError =
  #|cause => Object.assign(new Error("GeneratedContentEncodingFailed", {cause}), {code: "GeneratedContentEncodingFailed"})

///|
extern "js" fn node_content_sink_error(
  cause : Error,
) -> @node_journal.HostError = "cause => new Error('Generated Content write failed', {cause})"
