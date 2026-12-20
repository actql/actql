///|
/// One physical HTTPS request for the existing Direct Transfer protocol.
/// The transport sends these exact bytes using its adopted origin and mTLS
/// identity. Only the shared sender interprets the response.
pub struct NativeDirectTransferHttpRequest {
  verb : @http.NativeHttpMethod
  url : String
  headers : FixedArray[@http.NativeHttpHeader]
  body : Bytes
}

///|
pub type NativeDirectTransferHttpExchange = async (
  NativeDirectTransferHttpRequest,
) -> Result[@http.NativeHttpResponse, @http.NativeHttpIssue] noraise

///|
priv enum DirectHttpStep[T] {
  DirectDone(T)
  DirectExchange(
    NativeDirectTransferHttpRequest,
    (Result[@http.NativeHttpResponse, @http.NativeHttpIssue]) -> DirectHttpStep[
      T,
    ],
  )
}

///|
fn[T, U] DirectHttpStep::then(
  self : Self[T],
  next : (T) -> DirectHttpStep[U],
) -> DirectHttpStep[U] {
  match self {
    DirectDone(result) => next(result)
    DirectExchange(request, receive) =>
      DirectExchange(request, response => receive(response).then(next))
  }
}

///|
fn direct_http_request(
  client : @http.Client,
  request : NativeDirectTransferHttpRequest,
) -> Result[@http.NativeHttpResponse, @http.NativeHttpIssue] {
  client.request(
    request.verb,
    request.url,
    Array::makei(request.headers.length(), index => request.headers[index]),
    request.body,
  )
}

///|
fn[T] drive_direct_http(client : @http.Client, step : DirectHttpStep[T]) -> T {
  for next = step {
    match next {
      DirectDone(value) => break value
      DirectExchange(request, receive) =>
        continue receive(direct_http_request(client, request))
    }
  }
}

///|
async fn[T] drive_direct_http_cooperative(
  http : NativeDirectTransferHttpExchange,
  step : DirectHttpStep[T],
) -> T noraise {
  for next = step {
    match next {
      DirectDone(value) => break value
      DirectExchange(request, receive) => continue receive(http(request))
    }
  }
}

///|
fn direct_destination_envelope_request(
  url : String,
  request : @transfer.RemoteTransferRequest,
  observe_material~ : Bool = false,
) -> Result[NativeDirectTransferHttpRequest, NativeRemoteTransferClientIssue] {
  let projection = @transfer.request_projection(request)
  let envelope = match @transfer.transfer_admission_envelope_json(request) {
    Ok(value) => @utf8.encode(value)
    Err(issue) => return Err(Protocol(issue))
  }
  let headers : Array[@http.NativeHttpHeader] = [
    { name: "content-type", value: "application/json", },
    { name: "content-length", value: envelope.length().to_string(), },
    { name: "actql-transfer-cid", value: @transfer.request_cid(request), },
    { name: "actql-manifest-cid", value: projection[7], },
  ]
  if observe_material {
    headers.push({ name: "actql-transfer-observe-material", value: "1", })
  }
  Ok({
    verb: @http.Post,
    url,
    headers: FixedArray::from_array(headers),
    body: envelope,
  })
}

///|
fn direct_empty_post(url : String) -> NativeDirectTransferHttpRequest {
  {
    verb: @http.Post,
    url,
    headers: [{ name: "content-length", value: "0", }],
    body: b"",
  }
}

///|
fn[T] direct_record_step(
  http : NativeDirectTransferHttpRequest,
  request : @transfer.RemoteTransferRequest,
  receive : (
    Result[@transfer.RemoteTransferRecord, NativeRemoteTransferClientIssue],
  ) -> DirectHttpStep[T],
) -> DirectHttpStep[T] {
  DirectExchange(http, response => {
    receive(
      response
      .map_err(issue => Physical(issue))
      .bind(reply => transfer_response(reply, request)),
    )
  })
}

///|
fn direct_admit_step(
  base : String,
  request : @transfer.RemoteTransferRequest,
) -> DirectHttpStep[
  Result[@transfer.RemoteTransferRecord, NativeRemoteTransferClientIssue],
] {
  match direct_destination_envelope_request(base, request) {
    Ok(http) => direct_record_step(http, request, reply => DirectDone(reply))
    Err(issue) => DirectDone(Err(issue))
  }
}

///|
priv enum DirectSendFailure {
  DirectCopyFailed(NativeRemoteTransferClientIssue)
  DirectCommitUnknown(NativeRemoteTransferClientIssue)
  DirectSourceStopFailed(NativeRemoteTransferClientIssue)
  DirectSourceSettlementFailed(NativeRemoteTransferClientIssue)
}

///|
fn direct_upload_steps(
  origin : String,
  request : @transfer.RemoteTransferRequest,
  source : NativeRemoteTransferChunkSource,
  admitted~ : @transfer.RemoteTransferRecord? = None,
  before_chunk~ : (Int64) -> Result[Unit, NativeRemoteTransferClientIssue] = _ => {
    Ok(())
  },
  before_commit~ : () -> Result[Unit, NativeRemoteTransferClientIssue] = () => {
    Ok(())
  },
) -> DirectHttpStep[Result[@transfer.RemoteTransferRecord, DirectSendFailure]] {
  if admit_chunk_source(request, source, "direct") is Err(issue) {
    return DirectDone(Err(DirectCopyFailed(issue)))
  }
  let (base, transfer_url) = match direct_location(origin, request) {
    Ok(value) => value
    Err(issue) => return DirectDone(Err(DirectCopyFailed(issue)))
  }
  let destination = match admitted {
    Some(value) => DirectDone(Ok(value))
    None => direct_admit_step(base, request)
  }
  destination.then(reply => {
    let record = match reply {
      Ok(value) => value
      Err(issue) => return DirectDone(Err(DirectCopyFailed(issue)))
    }
    if @transfer.record_is_destination_committed(record) {
      return DirectDone(
        source
        .close_source()
        .map(_ => record)
        .map_err(issue => DirectSourceStopFailed(Consumer(issue))),
      )
    }
    direct_chunk_steps(
      transfer_url,
      request,
      source,
      @transfer.request_chunk_cids(request).length(),
      before_chunk,
      before_commit,
    )
  })
}

///|
fn direct_chunk_steps(
  transfer_url : String,
  request : @transfer.RemoteTransferRequest,
  source : NativeRemoteTransferChunkSource,
  chunk_count : Int32,
  before_chunk : (Int64) -> Result[Unit, NativeRemoteTransferClientIssue],
  before_commit : () -> Result[Unit, NativeRemoteTransferClientIssue],
) -> DirectHttpStep[Result[@transfer.RemoteTransferRecord, DirectSendFailure]] {
  let index = source.index
  if index == chunk_count {
    if source.finish_source(request) is Err(issue) {
      return DirectDone(Err(DirectCopyFailed(issue)))
    }
    if before_commit() is Err(issue) {
      return DirectDone(Err(DirectSourceSettlementFailed(issue)))
    }
    return direct_record_step(
      direct_empty_post(transfer_url + "/commit"),
      request,
      reply => {
        let result = reply.bind(record => {
          if @transfer.record_is_destination_committed(record) {
            Ok(record)
          } else {
            Err(Protocol(@transfer.InvalidTransfer))
          }
        })
        DirectDone(result.map_err(issue => DirectCommitUnknown(issue)))
      },
    )
  }
  let chunk = match source.read_chunk(request) {
    Ok(value) => value
    Err(issue) => return DirectDone(Err(DirectCopyFailed(issue)))
  }
  let byte_length = chunk.length()
  if before_chunk(byte_length.to_int64()) is Err(issue) {
    return DirectDone(Err(DirectCopyFailed(issue)))
  }
  let upload : NativeDirectTransferHttpRequest = {
    verb: @http.Put,
    url: transfer_url + "/chunks/" + index.to_string(),
    headers: [
      { name: "content-type", value: "application/octet-stream", },
      { name: "content-length", value: byte_length.to_string(), },
    ],
    body: chunk,
  }
  direct_record_step(upload, request, reply => {
    match reply {
      Ok(_) =>
        direct_chunk_steps(
          transfer_url, request, source, chunk_count, before_chunk, before_commit,
        )
      Err(issue) => DirectDone(Err(DirectCopyFailed(issue)))
    }
  })
}

///|
fn mark_direct_source_settled(
  journal : @journal.Journal,
  record : @transfer.RemoteTransferRecord,
) -> Result[Unit, NativeRemoteTransferClientIssue] {
  @transfer.prepare_source_settled(record, true, false)
  .map_err(issue => Protocol(issue))
  .bind(transition => commit_durable_transition(journal, transition))
}

///|
fn durable_direct_send_steps(
  journal : @journal.Journal,
  origin : String,
  request : @transfer.RemoteTransferRequest,
  source : NativeRemoteTransferChunkSource,
  cleanup_destination : Array[Bool],
  before_chunk~ : (Int64) -> Result[Unit, NativeRemoteTransferClientIssue] = _ => {
    Ok(())
  },
) -> DirectHttpStep[
  Result[@transfer.RemoteTransferRecord, NativeRemoteTransferClientIssue],
] {
  let (_, record) = match journal.accept(request) {
    Ok(value) => value
    Err(issue) => return DirectDone(Err(Durable(issue)))
  }
  let mut progress = @transfer.direct_transfer_progress(record)
  if progress == @transfer.DirectTransferCommitted {
    return DirectDone(
      source.close_source().map(_ => record).map_err(issue => Consumer(issue)),
    )
  }
  if progress == @transfer.DirectTransferReconciliationRequired {
    return DirectDone(Err(ReconciliationRequired))
  }
  if progress == @transfer.DirectTransferStart {
    let transition = match @transfer.prepare_start(record) {
      Ok(value) => value
      Err(issue) => return DirectDone(Err(Protocol(issue)))
    }
    if commit_durable_transition(journal, transition) is Err(issue) {
      return DirectDone(Err(issue))
    }
    progress = @transfer.direct_transfer_progress(record)
  }
  if progress != @transfer.DirectTransferSourceSettled &&
    progress != @transfer.DirectTransferCopying {
    return DirectDone(Err(ReconciliationRequired))
  }
  if progress == @transfer.DirectTransferSourceSettled &&
    source.close_source() is Err(issue) {
    return DirectDone(Err(Consumer(issue)))
  }
  let (base, transfer_url) = match direct_location(origin, request) {
    Ok(value) => value
    Err(issue) => return DirectDone(Err(issue))
  }
  let remote = direct_admit_step(base, request).then(reply => {
    let observed = match reply {
      Ok(value) => value
      Err(issue) => return DirectDone(Err(issue))
    }
    if @transfer.record_is_destination_committed(observed) {
      if progress == @transfer.DirectTransferCopying &&
        source.close_source() is Err(issue) {
        return DirectDone(Err(Consumer(issue)))
      }
      return DirectDone(Ok(observed))
    }
    if progress == @transfer.DirectTransferSourceSettled {
      return direct_record_step(
        direct_empty_post(transfer_url + "/commit"),
        request,
        reply => DirectDone(reply),
      )
    }
    direct_upload_steps(
      origin,
      request,
      source,
      admitted=Some(observed),
      before_chunk~,
      before_commit=() => mark_direct_source_settled(journal, record),
    ).then(result => {
      DirectDone(
        result.map_err(issue => {
          match issue {
            DirectCopyFailed(cause) => {
              cleanup_destination[0] = true
              cause
            }
            DirectSourceStopFailed(cause)
            | DirectSourceSettlementFailed(cause) => cause
            DirectCommitUnknown(_) => ReconciliationRequired
          }
        }),
      )
    })
  })
  remote.then(reply => {
    DirectDone(
      reply.bind(observed => {
        commit_direct_send_observation(journal, record, observed)
      }),
    )
  })
}

///|
fn commit_direct_send_observation(
  journal : @journal.Journal,
  record : @transfer.RemoteTransferRecord,
  observed : @transfer.RemoteTransferRecord,
) -> Result[@transfer.RemoteTransferRecord, NativeRemoteTransferClientIssue] {
  if !@transfer.record_is_destination_committed(observed) {
    return Err(Protocol(@transfer.InvalidTransfer))
  }
  if @transfer.direct_transfer_progress(record) ==
    @transfer.DirectTransferCopying &&
    mark_direct_source_settled(journal, record) is Err(issue) {
    return Err(issue)
  }
  @transfer.prepare_destination_commit(record)
  .map_err(issue => Protocol(issue))
  .bind(transition => commit_durable_transition(journal, transition))
  .map(_ => record)
}

///|
fn durable_direct_cancel_steps(
  journal : @journal.Journal,
  origin : String,
  request : @transfer.RemoteTransferRequest,
) -> DirectHttpStep[
  Result[@transfer.RemoteTransferRecord, NativeRemoteTransferClientIssue],
] {
  if @transfer.request_projection(request)[1] != "direct" {
    return DirectDone(Err(InvalidRequest))
  }
  let record = match require_durable_record(journal, request) {
    Ok(value) => value
    Err(issue) => return DirectDone(Err(issue))
  }
  if @transfer.record_is_destination_committed(record) {
    return DirectDone(Err(InvalidRequest))
  }
  if @transfer.direct_transfer_cleanup_confirmed(record) {
    return DirectDone(Ok(record))
  }
  let (_, transfer_url) = match direct_location(origin, request) {
    Ok(value) => value
    Err(issue) => return DirectDone(Err(issue))
  }
  direct_record_step(direct_empty_post(transfer_url + "/cancel"), request, reply => {
    DirectDone(
      reply.bind(remote => {
        commit_direct_cancel_observation(journal, request, record, remote)
      }),
    )
  })
}

///|
fn commit_direct_cancel_observation(
  journal : @journal.Journal,
  request : @transfer.RemoteTransferRequest,
  record : @transfer.RemoteTransferRecord,
  observed : @transfer.RemoteTransferRecord,
) -> Result[@transfer.RemoteTransferRecord, NativeRemoteTransferClientIssue] {
  if !@transfer.direct_transfer_cleanup_confirmed(observed) {
    return Err(Protocol(@transfer.InvalidTransfer))
  }
  @transfer.prepare_failure(record, true, true)
  .map_err(issue => Protocol(issue))
  .bind(transition => commit_durable_transition(journal, transition))
  .bind(_ => require_durable_record(journal, request))
  .bind(current => {
    @transfer.prepare_cleanup(current, true, true, true).map_err(issue => {
      Protocol(issue)
    })
  })
  .bind(transition => commit_durable_transition(journal, transition))
  .bind(_ => require_durable_record(journal, request))
}

///|
/// Run the durable sender with an original cooperative HTTPS port. Fund each
/// verified chunk before upload. Admission, receipt reads and cleanup charge no
/// payload bytes. A lost response retains the same occurrence for observation.
pub async fn send_durable_direct_transfer_from_source_cooperative(
  journal : @journal.Journal,
  origin : String,
  request : @transfer.RemoteTransferRequest,
  source : NativeRemoteTransferChunkSource,
  http : NativeDirectTransferHttpExchange,
  current : () -> Bool,
  before_chunk~ : (Int64) -> Result[Unit, NativeRemoteTransferClientIssue] = _ => {
    Ok(())
  },
) -> Result[@transfer.RemoteTransferRecord, NativeRemoteTransferSendFailure] noraise {
  if !current() {
    return Err(failed_stream_send(ReconciliationRequired, source))
  }
  let cleanup_destination = [false]
  let send : NativeDirectTransferHttpExchange = async fn(request) noraise {
    if !current() {
      return Err(@http.Cancelled)
    }
    http(request)
  }
  match
    drive_direct_http_cooperative(
      send,
      durable_direct_send_steps(
        journal,
        origin,
        request,
        source,
        cleanup_destination,
        before_chunk~,
      ),
    ) {
    Ok(record) => Ok(record)
    Err(issue) => {
      let failure = failed_stream_send(issue, source)
      if cleanup_destination[0] {
        let cleanup = async fn() noraise {
          match
            drive_direct_http_cooperative(
              http,
              durable_direct_cancel_steps(journal, origin, request),
            ) {
            Ok(record) => @transfer.direct_transfer_cleanup_confirmed(record)
            Err(_) => false
          }
        }
        failure.cleanup = Some(DirectCleanupCooperative(cleanup))
        if failure.source is None {
          ignore(failure.confirm_cleanup(cleanup()))
        }
      }
      Err(failure)
    }
  }
}

///|
/// Observe the exact Direct Transfer occurrence without uploading, admitting
/// a new destination, or repeating the commit after an unknown response.
pub async fn reconcile_durable_direct_transfer_from_source_cooperative(
  journal : @journal.Journal,
  origin : String,
  request : @transfer.RemoteTransferRequest,
  source : NativeRemoteTransferChunkSource,
  http : NativeDirectTransferHttpExchange,
  current : () -> Bool,
) -> Result[@transfer.RemoteTransferRecord, NativeRemoteTransferSendFailure] noraise {
  let result = async fn() noraise {
    let (_, url) = match direct_location(origin, request) {
      Ok(value) => value
      Err(issue) => return Err(issue)
    }
    if require_reconcilable_direct_sender(journal, request, source, current)
      is Err(issue) {
      return Err(issue)
    }
    let query : NativeDirectTransferHttpRequest = {
      verb: @http.Get,
      url,
      headers: [],
      body: b"",
    }
    let reply = http(query)
      .map_err(issue => Physical(issue))
      .bind(response => transfer_response(response, request))
    reply.bind(remote => {
      settle_reconciled_direct_sender(journal, request, source, current, remote)
    })
  }
  result().map_err(issue => failed_stream_send(issue, source))
}

///|
fn direct_destination_receipt_step(
  origin : String,
  request : @transfer.RemoteTransferRequest,
  observe_material : Bool,
) -> DirectHttpStep[
  Result[
    (@transfer.RemoteTransferDestinationReceipt, Bool),
    NativeRemoteTransferClientIssue,
  ],
] {
  let (base, _) = match direct_location(origin, request) {
    Ok(value) => value
    Err(issue) => return DirectDone(Err(issue))
  }
  match
    direct_destination_envelope_request(
      base + "/receipt",
      request,
      observe_material~,
    ) {
    Ok(http) =>
      DirectExchange(http, response => {
        DirectDone(
          response
          .map_err(issue => Physical(issue))
          .bind(reply => {
            admit_direct_destination_material_reply(
              reply, request, observe_material,
            )
          }),
        )
      })
    Err(issue) => DirectDone(Err(issue))
  }
}

///|
fn reconcile_settled_direct_receipt_step(
  journal : @journal.Journal,
  origin : String,
  record : @transfer.RemoteTransferRecord,
  current : () -> Bool,
  require_live~ : Bool = false,
) -> DirectHttpStep[
  Result[
    (@transfer.RemoteTransferRecord, @transfer.RemoteTransferDestinationReceipt),
    NativeRemoteTransferClientIssue,
  ],
] {
  let progress = @transfer.direct_transfer_progress(record)
  if (
      progress != @transfer.DirectTransferSourceSettled &&
      progress != @transfer.DirectTransferCommitted
    ) ||
    !current() {
    return DirectDone(Err(ReconciliationRequired))
  }
  direct_destination_receipt_step(
    origin,
    @transfer.record_request(record),
    require_live,
  ).then(observed => {
    DirectDone(
      observed.bind(pair => {
        if !current() {
          return Err(ReconciliationRequired)
        }
        let (receipt, released) = pair
        if released {
          return Err(ReconciliationRequired)
        }
        if progress == @transfer.DirectTransferSourceSettled {
          match @transfer.prepare_destination_commit(record) {
            Ok(transition) =>
              commit_durable_transition(journal, transition).map(_ => {
                (record, receipt)
              })
            Err(issue) => Err(Protocol(issue))
          }
        } else {
          Ok((record, receipt))
        }
      }),
    )
  })
}

///|
/// Complete a durably stopped occurrence by reading its authenticated
/// destination receipt. Recovery borrows no source reader.
pub async fn reconcile_settled_direct_destination_receipt_cooperative(
  journal : @journal.Journal,
  http : NativeDirectTransferHttpExchange,
  origin : String,
  record : @transfer.RemoteTransferRecord,
  current : () -> Bool,
  require_live~ : Bool = false,
) -> Result[
  (@transfer.RemoteTransferRecord, @transfer.RemoteTransferDestinationReceipt),
  NativeRemoteTransferClientIssue,
] noraise {
  drive_direct_http_cooperative(
    http,
    reconcile_settled_direct_receipt_step(
      journal,
      origin,
      record,
      current,
      require_live~,
    ),
  )
}

///|
/// Read the receiver's durable receipt through the original Direct Transfer
/// channel. The envelope is the same bounded receipt observation used by Native.
pub async fn read_direct_destination_receipt_cooperative(
  http : NativeDirectTransferHttpExchange,
  origin : String,
  request : @transfer.RemoteTransferRequest,
  current : () -> Bool,
) -> Result[
  @transfer.RemoteTransferDestinationReceipt,
  NativeRemoteTransferClientIssue,
] noraise {
  observe_direct_destination_material_cooperative(
    http,
    origin,
    request,
    current,
    observe_material=false,
  ).map(pair => pair.0)
}

///|
/// A live Direct receiver can report release with its exact receipt. Missing
/// or reclaiming material does not prove release.
pub async fn observe_direct_destination_material_cooperative(
  http : NativeDirectTransferHttpExchange,
  origin : String,
  request : @transfer.RemoteTransferRequest,
  current : () -> Bool,
  observe_material~ : Bool = true,
) -> Result[
  (@transfer.RemoteTransferDestinationReceipt, Bool),
  NativeRemoteTransferClientIssue,
] noraise {
  if !current() {
    return Err(ReconciliationRequired)
  }
  let reply = drive_direct_http_cooperative(
    http,
    direct_destination_receipt_step(origin, request, observe_material),
  )
  if !current() {
    return Err(ReconciliationRequired)
  }
  reply
}

///|
/// Cancel a durably admitted Direct occurrence using its original peer.
pub async fn cancel_durable_direct_transfer_cooperative(
  journal : @journal.Journal,
  http : NativeDirectTransferHttpExchange,
  origin : String,
  request : @transfer.RemoteTransferRequest,
) -> Result[@transfer.RemoteTransferRecord, NativeRemoteTransferClientIssue] noraise {
  drive_direct_http_cooperative(
    http,
    durable_direct_cancel_steps(journal, origin, request),
  )
}
