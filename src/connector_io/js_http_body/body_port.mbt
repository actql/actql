///|
#external
pub type JsHttpBodyReader

///|
#external
priv type JsHttpBodyChunk

///|
pub(all) enum JsHttpBodyIssue {
  JsHttpBodyTransport(Error)
  JsHttpBodyInvalidChunk
}

///|
extern "js" fn JsHttpBodyReader::pull(
  self : Self,
  maximum : Int32,
) -> @js_async.Promise[JsHttpBodyChunk] = "(reader, maximum) => reader.read(maximum)"

///|
extern "js" fn JsHttpBodyChunk::at_end(self : Self) -> Bool = "value => value === null"

///|
extern "js" fn JsHttpBodyChunk::is_bytes(self : Self) -> Bool = "value => value instanceof Uint8Array"

///|
extern "js" fn JsHttpBodyChunk::bytes(self : Self) -> Bytes = "value => value"

///|
/// Adapt one physical JS reader. A rejected pull provides no EOF observation.
/// Cancellation and release belong to the same platform reader's owner.
pub fn JsHttpBodyReader::http_body_read(
  self : Self,
) -> @http.HttpBodyRead[JsHttpBodyIssue] {
  maximum => {
    let chunk = self.pull(maximum).wait() catch {
        cause => return Err(JsHttpBodyTransport(cause))
      }
    if chunk.at_end() {
      Ok(None)
    } else if chunk.is_bytes() {
      Ok(Some(chunk.bytes()))
    } else {
      Err(JsHttpBodyInvalidChunk)
    }
  }
}
