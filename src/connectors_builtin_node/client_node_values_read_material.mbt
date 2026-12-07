///|
type NodeReadChunk = @publication_host.ClientSavedResultChunk

///|
#external
type NodeSavedDeliveryReply

///|
extern "js" fn node_delivery_refused(
  cause : @node_journal.HostError,
) -> NodeSavedDeliveryReply = "(cause) => ({cause})"

///|
priv suberror NodeReadMaterialFailure {
  NodePhysicalReadFailure(@node_journal.HostError)
}

///|
fn node_material_cause(cause : Error) -> @node_journal.HostError {
  match cause {
    NodePhysicalReadFailure(cause) => cause
    _ => node_payload_unavailable()
  }
}

///|
fn[T] node_material_check(
  original : Result[T, @node_journal.HostError],
) -> T raise {
  match original {
    Ok(value) => value
    Err(cause) => raise NodePhysicalReadFailure(cause)
  }
}

///|
#external
pub type NodeSavedResultIO

///|
extern "js" fn NodeSavedResultIO::open(
  self : Self,
  name : String,
  size : Int64,
  device : UInt64,
  inode : UInt64,
  sha256 : String,
) -> NodeSavedPayloadIO = "(io, name, bytes, device, inode, sha256) => io.open({name, bytes, device, inode, sha256})"

///|
extern "js" fn NodeSavedResultIO::prepare(
  self : Self,
  bytes : Int64,
  rows : Int64,
  schema : String,
  fields : FixedArray[String],
) -> Int32 = "(io, bytes, rows, schema, fields) => io.prepare(bytes, rows, schema, fields)"

///|
extern "js" fn NodeSavedResultIO::retain(
  self : Self,
  original : @publication.ResultDeliverySerializer,
) -> Unit = "(io, original) => io.retain(original)"

///|
extern "js" fn NodeSavedResultIO::release_output(self : Self) -> Unit = "(io) => io.releaseOutput()"

///|
extern "js" fn NodeSavedResultIO::fund_output(
  self : Self,
  size : Int32,
) -> Unit = "(io, size) => io.fundOutput(size)"

///|
extern "js" fn NodeSavedResultIO::write(
  self : Self,
  bytes : Bytes,
  ready : (@publication_js.JsResultDeliverySinkReport) -> Unit,
  failed : (@node_journal.HostError) -> Unit,
) -> @js_async.Promise[Unit] = "(io, bytes, ready, failed) => io.write(bytes).then(ready, failed)"

///|
extern "js" fn NodeSavedResultIO::write_failed(
  self : Self,
  report : @publication_js.JsResultDeliverySinkReport,
  progress : @publication_js.JsResultDeliverySinkProgress,
) -> @node_journal.HostError = "(io, report, progress) => io.writeFailed(report, progress)"

///|
extern "js" fn NodeSavedResultIO::finish(
  self : Self,
) -> @js_async.Promise[Unit] = "(io) => io.finish()"

///|
extern "js" fn NodeSavedResultIO::cancelled(self : Self) -> Bool = "(io) => io.cancelled()"

///|
extern "js" fn NodeSavedResultIO::cancelled_error(
  self : Self,
) -> @node_journal.HostError = "(io) => io.cancelledError()"

///|
extern "js" fn node_saved_result_receipt(
  cid : String,
  wire : String,
) -> NodeSavedDeliveryReply = "(receiptCid, receiptWire) => ({receipt: {receiptCid, receiptWire}})"

///|
extern "js" fn node_saved_result_error(
  issue : NodeSavedResultIssue,
) -> @node_journal.HostError = "(cause) => Object.assign(new Error('MoonBitHostFailure', {cause}), {code: 'MoonBitHostFailure'})"

///|
extern "js" fn NodeSavedResultIO::cleanup_error(
  self : Self,
  primary : @node_journal.HostError,
  cleanup : @node_journal.HostError,
  retry : (() -> @js_async.Promise[Bool])?,
) -> @node_journal.HostError = "(io, primary, cleanup, retry) => io.cleanupError(primary, cleanup, retry)"

///|
fn NodeSavedResultIO::error(
  self : Self,
  issue : NodeSavedResultIssue,
) -> @node_journal.HostError {
  match issue {
    @publication_host.SavedResultAccessDenied =>
      node_publication_coded_error("ResultAccessDenied")
    @publication_host.SavedResultUnavailable =>
      node_publication_coded_error("ResultUnavailable")
    @publication_host.SavedResultCancelled => self.cancelled_error()
    @publication_host.SavedResultCommitUnknown(_, _, Some(cause))
    | @publication_host.SavedResultStorageFailure(cause)
    | @publication_host.SavedResultMaterialFailure(cause)
    | @publication_host.SavedResultSinkWriteFailure(cause)
    | @publication_host.SavedResultSinkFinishFailure(cause)
    | @publication_host.SavedResultClockFailure(cause) => cause
    @publication_host.SavedResultMaterialReturnFailure(primary, cause) =>
      match primary {
        Some(primary) => self.cleanup_error(cause, self.error(primary), None)
        None => cause
      }
    @publication_host.SavedResultFailureUnrecorded(primary, cleanup, retry) =>
      self.cleanup_error(
        self.error(primary),
        self.error(cleanup),
        retry.map(original => {
          () => {
            @js_async.Promise::from_async(() => original.retry_write() is Ok(_))
          }
        }),
      )
    _ => node_saved_result_error(issue)
  }
}

///|
#export_name("clientDriveNodeSavedResult")
pub fn client_drive_node_saved_result(
  store : @publication_host.ClientLocalPublicationStoreOriginal,
  journal : @node_journal.Journal,
  namespace_id : String,
  authority_scope_cid : String,
  definition_cid : String,
  result_name : String,
  principal_id : String,
  purpose : String,
  attempt_id : String,
  format : String,
  policy : @publication_host.ClientLocalNodeValuesInstalledPolicy,
  observe_account : () -> AuthorizationAccount,
  max_row_bytes : Int32,
  max_chunk_bytes : Int32,
  max_bytes : Int64,
  maximum_reservations : Int64,
  fund_body : (Int64) -> Bool,
  fund_submission : ClientNodeJournalDecodeFunding,
  fund_run : ClientNodeJournalDecodeFunding,
  fund_construction : (Int64) -> Bool,
  fund_nested : (Int32, Int32, Int32) -> Bool,
  io : NodeSavedResultIO,
  now : () -> String,
) -> @js_async.Promise[NodeSavedDeliveryReply] {
  @js_async.Promise::from_async(() => {
    let request : @publication_host.ClientSavedResultReadRequest = {
      principal_id,
      purpose,
      result_name,
      attempt_id,
      format,
      chunk_bytes: max_chunk_bytes,
      max_output_bytes: None,
      limits: { wire_bytes: 65536, nodes: 8192, depth: 64, },
    }
    let reply = Ref(node_delivery_refused(node_payload_unavailable()))
    @async.with_task_group(group => {
      let material = node_saved_result_material(
        group,
        (name, size, device, inode, sha256) => {
          io.open(name, size, device, inode, sha256)
        },
        (bytes, rows, schema, fields) => io.prepare(bytes, rows, schema, fields),
        value => io.retain(value),
        () => io.release_output(),
        max_row_bytes,
        max_chunk_bytes,
      )
      let clock : @publication_host.ClientSavedResultClock[
        @node_journal.HostError,
      ] = { read: () => @node_journal.attempt(now), }
      let result = drive_node_values_saved_result(
        store,
        journal,
        namespace_id,
        authority_scope_cid,
        definition_cid,
        request,
        policy,
        observe_account,
        max_bytes,
        maximum_reservations,
        fund_body,
        fund_submission,
        fund_run,
        fund_construction,
        fund_nested,
        material,
        io.sink(),
        clock,
        () => io.cancelled(),
      )
      let completed = match result {
        Err(@publication_host.SavedResultCompletionUnrecorded(primary, cleanup)) =>
          match cleanup.retry_write() {
            Ok(value) => Ok(value)
            Err(@publication_host.SavedResultOriginalMismatch as conflict) =>
              Err(io.error(conflict))
            Err(issue) => {
              let retry = () => {
                @js_async.Promise::from_async(() => {
                  cleanup.retry_write()
                  is (Ok(_)
                  | Err(@publication_host.SavedResultOriginalMismatch))
                })
              }
              Err(
                io.cleanup_error(
                  io.error(primary),
                  io.error(issue),
                  Some(retry),
                ),
              )
            }
          }
        _ => result.map_err(cause => io.error(cause))
      }
      reply.val = match completed {
        Ok(value) =>
          node_saved_result_receipt(
            @publication.publication_contract_identity(value.receipt),
            @publication.publication_contract_json(value.receipt),
          )
        Err(cause) => node_delivery_refused(cause)
      }
    })
    reply.val
  })
}

///|
fn NodeSavedResultIO::sink(
  self : Self,
) -> @publication_host.ClientSavedResultSink[@node_journal.HostError] {
  {
    write: bytes => {
      let offered = bytes.length()
      if @node_journal.attempt(() => self.fund_output(offered)) is Err(cause) {
        return Err((cause, OfferNotInvoked))
      }
      match
        @node_journal.await_host(
          (ready, failed) => self.write(bytes, ready, failed),
          cause => cause,
          node_payload_unavailable(),
        ) {
        Err(cause) => Err((cause, InvokedOfferFailed(0, Some(offered))))
        Ok(report) => {
          guard @publication_js.result_delivery_sink_refusal_js(offered, report)
            is Some(refusal) else {
            return Ok(())
          }
          let observation : @publication.DeliverySinkFailureObservation = match
            refusal {
            @publication.InvalidSinkAcknowledgement(confirmed, tail) =>
              InvokedOfferFailed(confirmed, Some(tail))
            @publication.ReportedSinkWriteFailure(confirmed, tail) =>
              InvokedOfferFailed(confirmed, tail)
          }
          Err(
            (
              self.write_failed(
                report,
                @publication_js.sink_write_progress_js(refusal),
              ),
              observation,
            ),
          )
        }
      }
    },
    finish: () => {
      @node_journal.await_action(
        () => self.finish(),
        cause => cause,
        node_payload_unavailable(),
      )
    },
  }
}

///|
/// Use the existing framed reader and serializer with at most one output
/// held between the physical Node reader and the common delivery driver.
fn node_saved_result_material(
  group : @async.TaskGroup,
  open : (String, Int64, UInt64, UInt64, String) -> NodeSavedPayloadIO,
  prepare : (Int64, Int64, String, FixedArray[String]) -> Int32,
  retain : (@publication.ResultDeliverySerializer) -> Unit,
  release_output : () -> Unit,
  max_row_bytes : Int32,
  max_chunk_bytes : Int32,
) -> @publication_host.ClientSavedResultMaterialPort[
  NodeSavedResultEvidence,
  @node_journal.HostError,
] {
  {
    open: (material, format, original) => {
      guard original.payload is Some(payload) else {
        return Err(node_payload_unavailable())
      }
      let payload = match payload {
        Ok(value) => value
        Err(cause) => return Err(cause)
      }
      let (name, generation) = payload.physical_original()
      let window = match
        @node_journal.attempt(() => {
          prepare(
            material.byte_count,
            material.row_count,
            original.schema,
            FixedArray::from_array(material.result_fields[:]),
          )
        }) {
        Ok(value) => value
        Err(cause) => return Err(cause)
      }
      let serializer = match
        @publication.prepare_result_delivery_serializer(
          format,
          original.schema,
          material.result_fields,
          max_row_bytes,
          max_row_bytes,
          64,
        ) {
        Ok(value) => value
        Err(issue) =>
          return Err(node_payload_encoding_error(Serialization(issue)))
      }
      if @node_journal.attempt(() => retain(serializer)) is Err(cause) {
        return Err(cause)
      }
      let frames = match
        @publication.prepare_growing_durable_result_row_frames(
          material.byte_count,
          material.row_count,
          max_row_bytes,
          64,
          window,
        ) {
        Ok(value) => value
        Err(issue) => return Err(node_payload_encoding_error(Frames(issue)))
      }
      let io = match
        @node_journal.attempt(() => {
          open(
            name,
            generation.size,
            generation.device,
            generation.inode,
            material.physical_sha256,
          )
        }) {
        Ok(value) => value
        Err(cause) => return Err(cause)
      }
      let chunks : @async.Queue[Result[NodeReadChunk?, @node_journal.HostError]] = @async.Queue(
        kind=Blocking(0),
      )
      let advance : @async.Queue[Unit] = @async.Queue(kind=Blocking(0))
      let worker = group.spawn(() => {
        defer @publication.cancel_durable_result_row_frames(frames)
        let result = node_read_saved_result_chunks(
          io,
          frames,
          serializer,
          window,
          max_chunk_bytes,
          async fn(chunk) {
            chunks.put(Ok(Some(chunk)))
            advance.get()
          },
        )
        chunks.put(result.map(_ => None)) catch {
          _ => ()
        }
      })
      let mut outstanding = false
      Ok({
        read: (_, _) => {
          if outstanding {
            if @node_journal.attempt(release_output) is Err(cause) {
              return Err(cause)
            }
            outstanding = false
            advance.put(()) catch {
              cause => return Err(node_material_cause(cause))
            }
          }
          let received = chunks.get() catch {
            cause => return Err(node_material_cause(cause))
          }
          outstanding = received is Ok(Some(_))
          received
        },
        release: () => {
          chunks.close(clear=true)
          advance.close(clear=true)
          worker.wait()
          let closed = @node_journal.await_action(
            () => io.close(),
            cause => cause,
            node_payload_unavailable(),
          )
          closed.bind(_ => {
            if outstanding {
              @node_journal.attempt(release_output)
            } else {
              Ok(())
            }
          })
        },
      })
    },
  }
}

///|
async fn node_read_saved_result_chunks(
  io : NodeSavedPayloadIO,
  frames : @publication.DurableResultRowFrames,
  serializer : @publication.ResultDeliverySerializer,
  window : Int32,
  max_chunk_bytes : Int32,
  offer : async (NodeReadChunk) -> Unit,
) -> Result[Unit, @node_journal.HostError] {
  let mut prefix = None
  let mut admitted = false
  async fn emit(encoded : Bytes, rows : Int64) {
    let mut offset = 0
    let length = encoded.length()
    while offset < length {
      let count = Int32::min(max_chunk_bytes, length - offset)
      let end = offset + count
      let bytes = if count == length {
        encoded
      } else {
        encoded[offset:end].to_owned()
      }
      offer({ bytes, rows: if end == length { rows } else { 0L }, })
      offset = end
    }
  }
  async fn confirm_source() {
    admitted = true
    if prefix is Some(bytes) {
      prefix = None
      emit(bytes, 0L)
    }
  }
  try {
    @publication.deliver_result_row_chunks(
      (supply, _) => {
        let received = @node_journal.await_action(
          () => {
            io.receive(input => {
              @js_async.Promise::from_async(() => {
                let frame = @publication.durable_result_row_frame_growth(
                    frames,
                    input.length(),
                  )
                  .map_err(issue => node_payload_encoding_error(Frames(issue)))
                  .bind(size => {
                    @node_journal.attempt(() => io.fund_frame(size)).bind(funded => {
                      if !funded {
                        return Err(
                          node_payload_encoding_error(CapacityExceeded),
                        )
                      }
                      @publication.grow_durable_result_row_frame_buffer(
                        frames, size,
                      ).map_err(issue => {
                        node_payload_encoding_error(Frames(issue))
                      })
                    })
                  })
                  .bind(_ => {
                    @publication.feed_durable_result_row_frames(frames, input).map_err(issue => {
                        node_payload_encoding_error(Frames(issue))
                      },
                    )
                  })
                  .bind(rows => {
                    let batch = FixedArray::from_array(rows[:])
                    @node_journal.attempt(() => io.fund_rows(batch)).map(_ =>
                      batch)
                  })
                match frame {
                  Err(cause) => node_chunk_refused(cause)
                  Ok(rows) =>
                    try {
                      // `receive` offers bytes only after the same FD's digest is
                      // verified. A failed open must not expose even a JSON prefix.
                      confirm_source()
                      supply(rows)
                      node_chunk_accepted()
                    } catch {
                      cause => node_chunk_refused(node_material_cause(cause))
                    }
                }
              })
            })
          },
          cause => cause,
          node_payload_unavailable(),
        )
        node_material_check(received)
        match @publication.finish_durable_result_row_frames(frames) {
          Ok(_) => ()
          Err(issue) =>
            raise NodePhysicalReadFailure(
              node_payload_encoding_error(Frames(issue)),
            )
        }
        confirm_source()
      },
      (encoded, rows) => {
        if admitted {
          emit(encoded, rows)
        } else {
          prefix = Some(encoded)
        }
      },
      () => {
        node_material_check(
          @node_journal.attempt(() => io.check_cancellation()),
        )
      },
      serializer,
      None,
      window.to_double(),
    )
    Ok(())
  } catch {
    cause => Err(node_material_cause(cause))
  }
}
