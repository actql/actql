///|
#external
type NodeSavedPayloadIO

///|
#external
type NodeSavedPayloadReply

///|
#external
priv type NodeSavedChunkReply

///|
priv enum NodeSavedPayloadIssue {
  PayloadEncoding(@client_local_run.LocalSDKPayloadEncodingIssue)
  PayloadHost(@node_journal.HostError)
  PayloadUnavailable
}

///|
extern "js" fn NodeSavedPayloadIO::receive(
  self : Self,
  offer : (Bytes) -> @js_async.Promise[NodeSavedChunkReply],
) -> @js_async.Promise[Unit] = "(io, offer) => io.receive(offer)"

///|
extern "js" fn NodeSavedPayloadIO::fund_rows(
  self : Self,
  rows : FixedArray[String],
) -> @js_async.Promise[Unit] = "(io, rows) => io.fundRows(rows)"

///|
extern "js" fn NodeSavedPayloadIO::fund_frame(
  self : Self,
  bytes : Int32,
) -> Bool = "(io, bytes) => io.fundFrame(bytes)"

///|
extern "js" fn NodeSavedPayloadIO::current(self : Self) -> Unit = "(io) => io.current()"

///|
extern "js" fn NodeSavedPayloadIO::write(
  self : Self,
  bytes : Bytes,
  confirmed : Int64,
) -> @js_async.Promise[Unit] = "(io, bytes, confirmed) => io.write(bytes, confirmed)"

///|
extern "js" fn NodeSavedPayloadIO::acknowledged(
  self : Self,
  confirmed : Int64,
) -> Unit = "(io, confirmed) => io.acknowledged(confirmed)"

///|
extern "js" fn node_payload_encoding_error(
  cause : @client_local_run.LocalSDKPayloadEncodingIssue,
) -> @node_journal.HostError = "(cause) => Object.assign(new Error('MoonBitHostFailure', {cause}), {code: 'MoonBitHostFailure'})"

///|
extern "js" fn node_payload_unavailable() -> @node_journal.HostError = "() => new TypeError('InvalidClientNodeValuesPayloadSteps')"

///|
fn NodeSavedPayloadIssue::cause(self : Self) -> @node_journal.HostError {
  match self {
    PayloadEncoding(issue) => node_payload_encoding_error(issue)
    PayloadHost(cause) => cause
    PayloadUnavailable => node_payload_unavailable()
  }
}

///|
extern "js" fn node_payload_confirmed(value : Int64) -> NodeSavedPayloadReply = "(confirmed) => ({confirmed})"

///|
extern "js" fn node_payload_refused(
  cause : @node_journal.HostError,
) -> NodeSavedPayloadReply = "(cause) => ({cause})"

///|
extern "js" fn node_chunk_refused(
  cause : @node_journal.HostError,
) -> NodeSavedChunkReply = "(cause) => ({cause})"

///|
extern "js" fn node_chunk_accepted() -> NodeSavedChunkReply = "() => undefined"

///|
#export_name("clientDriveNodeSavedPayload")
pub fn client_drive_node_saved_payload(
  payload : @client_local_run.LocalNodeValuesSDKPayload,
  io : NodeSavedPayloadIO,
) -> @js_async.Promise[NodeSavedPayloadReply] {
  @js_async.Promise::from_async(() => {
    let encoding = payload.encoder()
    let host = cause => PayloadHost(cause)
    let port : @client_local_run.LocalSavedPayloadPort[NodeSavedPayloadIssue] = {
      receive: offer => {
        @node_journal.await_action(
          () => {
            io.receive(bytes => {
              @js_async.Promise::from_async(() => {
                match offer(bytes) {
                  Ok(_) => node_chunk_accepted()
                  Err(issue) => node_chunk_refused(issue.cause())
                }
              })
            })
          },
          host,
          PayloadUnavailable,
        )
      },
      grow: bytes => {
        @node_journal.attempt(() => {
          encoding.grow_input(bytes, size => io.fund_frame(size))
        })
        .map_err(host)
        .bind(result => result.map_err(issue => PayloadEncoding(issue)))
      },
      fund_rows: rows => {
        @node_journal.await_action(
          () => io.fund_rows(rows),
          host,
          PayloadUnavailable,
        )
      },
      current: () => @node_journal.attempt(() => io.current()).map_err(host),
      write: (bytes, confirmed) => {
        @node_journal.await_action(
          () => io.write(bytes, confirmed),
          host,
          PayloadUnavailable,
        )
      },
      acknowledged: total => {
        @node_journal.attempt(() => io.acknowledged(total)).map_err(host)
      },
    }
    match
      @client_local_run.drive_local_saved_payload(encoding, port, issue => {
        PayloadEncoding(issue)
      }) {
      Ok(confirmed) => node_payload_confirmed(confirmed)
      Err(issue) => node_payload_refused(issue.cause())
    }
  })
}
