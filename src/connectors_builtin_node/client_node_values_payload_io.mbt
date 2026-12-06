///|
#external
priv type NodeSavedPayloadIO

///|
#external
priv type NodeSavedChunkReply

///|
extern "js" fn NodeSavedPayloadIO::receive(
  self : Self,
  offer : (Bytes) -> @js_async.Promise[NodeSavedChunkReply],
) -> @js_async.Promise[Unit] = "(io, offer) => io.receive(offer)"

///|
extern "js" fn NodeSavedPayloadIO::close(
  self : Self,
) -> @js_async.Promise[Unit] = "(io) => io.close()"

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
extern "js" fn node_payload_encoding_error(
  cause : @client_local_run.LocalSDKPayloadEncodingIssue,
) -> @node_journal.HostError = "(cause) => Object.assign(new Error('MoonBitHostFailure', {cause}), {code: 'MoonBitHostFailure'})"

///|
extern "js" fn node_payload_unavailable() -> @node_journal.HostError = "() => new TypeError('InvalidClientNodeValuesPayloadSteps')"

///|
extern "js" fn node_chunk_refused(
  cause : @node_journal.HostError,
) -> NodeSavedChunkReply = "(cause) => ({cause})"

///|
extern "js" fn node_chunk_accepted() -> NodeSavedChunkReply = "() => undefined"
