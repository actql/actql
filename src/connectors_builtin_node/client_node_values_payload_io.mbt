///|
#external
type NodeSavedPayloadIO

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
) -> Unit = "(io, rows) => io.fundRows(rows)"

///|
extern "js" fn NodeSavedPayloadIO::fund_frame(
  self : Self,
  bytes : Int32,
) -> Bool = "(io, bytes) => io.fundFrame(bytes)"

///|
extern "js" fn NodeSavedPayloadIO::check_cancellation(self : Self) -> Unit = "(io) => io.checkCancellation()"

///|
extern "js" fn NodeSavedPayloadIO::write(
  self : Self,
  bytes : Bytes,
  confirmed : Int64,
  returned : (@publication_js.JsResultDeliverySinkReport) -> Unit,
  refused : (@node_journal.HostError) -> Unit,
) -> @js_async.Promise[Unit] = "(io, bytes, confirmed, returned, refused) => io.write(bytes, confirmed).then(returned, refused)"

///|
extern "js" fn NodeSavedPayloadIO::write_confirmed(
  self : Self,
  count : Int32,
) -> Unit = "(io, count) => io.writeConfirmed(count)"

///|
extern "js" fn NodeSavedPayloadIO::write_failed(
  self : Self,
  report : @publication_js.JsResultDeliverySinkReport,
  progress : @publication_js.JsResultDeliverySinkProgress,
) -> @node_journal.HostError = "(io, report, progress) => io.writeFailed(report, progress)"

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
extern "js" fn node_chunk_refused(
  cause : @node_journal.HostError,
) -> NodeSavedChunkReply = "(cause) => ({cause})"

///|
extern "js" fn node_chunk_accepted() -> NodeSavedChunkReply = "() => undefined"

///|
async fn drive_node_saved_payload(
  payload : @client_local_run.LocalNodeValuesSDKPayload,
  io : NodeSavedPayloadIO,
) -> Result[Int64, @node_journal.HostError] {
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
      @node_journal.attempt(() => io.fund_rows(rows)).map_err(host)
    },
    check_cancellation: () => {
      @node_journal.attempt(() => io.check_cancellation()).map_err(host)
    },
    write: (bytes, confirmed) => {
      let offered = bytes.length()
      match
        @node_journal.await_host(
          (returned, refused) => io.write(bytes, confirmed, returned, refused),
          host,
          PayloadUnavailable,
        ) {
        Err(issue) => Err(issue)
        Ok(report) =>
          match
            @publication_js.observe_result_delivery_sink_js(offered, report) {
            None =>
              @node_journal.attempt(() => io.write_confirmed(offered)).map_err(
                host,
              )
            Some(progress) => Err(host(io.write_failed(report, progress)))
          }
      }
    },
    acknowledged: total => {
      @node_journal.attempt(() => io.acknowledged(total)).map_err(host)
    },
  }
  @client_local_run.drive_local_saved_payload(encoding, port, issue => {
    PayloadEncoding(issue)
  }).map_err(issue => issue.cause())
}
