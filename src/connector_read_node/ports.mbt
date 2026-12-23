///|
#external
pub type Ports

///|
pub(all) enum NodeReadFailure {
  Original(@journal.HostError)
  MissingOutcome
}

///|
type ReadRefusal = (@journal.HostError) -> Unit

///|
extern "js" fn Ports::send(
  self : Self,
  ordinal : Int32,
  operation : String,
  verb : String,
  path : String,
  body : Bytes,
  headers : FixedArray[FixedArray[String]],
  response_headers : FixedArray[String],
  max_request_bytes : Int32,
  max_response_bytes : Int32,
  done : (Bool, Int32, FixedArray[FixedArray[String]], Bytes, String) -> Unit,
  refused : ReadRefusal,
) -> @js_async.Promise[Unit] =
  #|(ports, ordinal, operation, method, path, body, headers, responseHeaders, maxRequestBytes, maxResponseBytes, done, refused) =>
  #|  Promise.resolve().then(() => ports.send(ordinal, operation, method, path, body, headers, responseHeaders, maxRequestBytes, maxResponseBytes))
  #|    .then(reply => done(reply.accepted, reply.statusCode, reply.headers, reply.body, reply.useCid)).catch(refused)

///|
extern "js" fn Ports::current(self : Self) -> Unit = "(ports) => ports.current()"

///|
extern "js" fn Ports::observe(self : Self) -> @js_async.Promise[Unit] = "(ports) => Promise.resolve().then(() => ports.observe())"

///|
extern "js" fn Ports::consume(
  self : Self,
  rows : String,
  page : Int32,
) -> @js_async.Promise[Unit] = "(ports, rows, page) => Promise.resolve().then(() => ports.consume(rows, page))"

///|
pub fn Ports::http(ports : Self) -> @http.Http[NodeReadFailure] {
  (request, ordinal) => {
    let headers = request.headers.map(pair => {
      FixedArray::from_array([pair.0, pair.1])
    })
    try! @journal.await_host(
      (done, refused) => {
        ports.send(
          ordinal,
          request.operation,
          request.verb.name(),
          request.path,
          request.body,
          FixedArray::from_array(headers),
          FixedArray::from_array(request.response_headers),
          request.max_request_bytes,
          request.max_response_bytes,
          (accepted, status, headers, body, use_cid) => {
            done({
              response: {
                accepted,
                status,
                body,
                headers: Array::from_fixed_array(headers).map(pair => {
                  (pair[0], pair[1])
                }),
              },
              use_cid,
            })
          },
          refused,
        )
      },
      cause => Original(cause),
      MissingOutcome,
    )
  }
}

///|
pub fn Ports::custody(
  ports : Self,
) -> @progress.Custody[Array[Json], NodeReadFailure] {
  {
    current: () => {
      @journal.attempt(() => ports.current()).map_err(cause => Original(cause))
    },
    observe: () => {
      try! @journal.await_action(
        () => ports.observe(),
        cause => Original(cause),
        MissingOutcome,
      )
    },
    consume: (rows, page) => {
      try! @journal.await_action(
        () => ports.consume(Json(rows).stringify(), page),
        cause => Original(cause),
        MissingOutcome,
      )
    },
  }
}
