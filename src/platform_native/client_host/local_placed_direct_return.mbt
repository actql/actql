///|
/// One canonical Direct admission already named by the Coordinator's
/// committed output plan. No later HTTP envelope may substitute its request.
pub struct NativePlacedFileDirectReturn {
  request_cid : String
  manifest_cid : String
  priv request : @transfer.RemoteTransferRequest
  priv envelope : Bytes
}

///|
fn prepare_placed_file_direct_return(
  request : @transfer.RemoteTransferRequest,
) -> Result[NativePlacedFileDirectReturn?, NativeLocalFileTransferIssue] {
  if @transfer.request_route(request) != @transfer.DirectStream {
    return Ok(None)
  }
  @transfer.transfer_admission_envelope_json(request)
  .map_err(issue => OutputTransfer(@transfer_client.Protocol(issue)))
  .map(wire => {
    let manifest = @transfer.request_manifest(request)
    Some({
      request_cid: @transfer.request_cid(request),
      manifest_cid: manifest.manifest_cid,
      request,
      envelope: @utf8.encode(wire),
    })
  })
}

///|
/// The listener can fund and bound the incoming body before reading bytes.
pub fn NativePlacedFileDirectReturn::envelope_bytes(self : Self) -> Int32 {
  self.envelope.length()
}

///|
/// The physical listener passes the peer already admitted by mTLS and the
/// exact bounded request body. A different generation cannot use this route.
pub fn NativePlacedFileDirectReturn::admit_envelope(
  self : Self,
  peer_site_key : String,
  peer_site_generation : Int32,
  request_cid : String,
  manifest_cid : String,
  body : Bytes,
) -> @transfer.RemoteTransferRequest? {
  if self.manifest_cid == manifest_cid && self.envelope == body {
    self.borrow_request(peer_site_key, peer_site_generation, request_cid)
  } else {
    None
  }
}

///|
/// Chunk, commit and cancellation routes name the same original in their
/// path. Their current admission and journal operations remain in MoonBit.
pub fn NativePlacedFileDirectReturn::borrow_request(
  self : Self,
  peer_site_key : String,
  peer_site_generation : Int32,
  request_cid : String,
) -> @transfer.RemoteTransferRequest? {
  if self.request_cid == request_cid &&
    @transfer.request_source_site(self.request) ==
    (peer_site_key, peer_site_generation) {
    Some(self.request)
  } else {
    None
  }
}

///|
/// The existing chunk manifest also bounds the physical body read.
pub fn NativePlacedFileDirectReturn::chunk_bytes(
  self : Self,
  index : Int32,
) -> Int64? {
  @transfer.request_manifest(self.request).chunks
  .get(index)
  .map(chunk => chunk.byte_length)
}

///|
/// Limits lent by the installed Direct destination on the existing Host.
pub(all) struct NativePlacedFileDirectDestinationCapacity {
  retained_bytes : Int64
  retained_objects : Int64
  read_frame_bytes : Int32
}

///|
pub struct NativePlacedFileDirectIngress {
  priv expectation : NativePlacedFileDirectReturn
  priv capacity : NativePlacedFileDirectDestinationCapacity
  priv advance : (
    @transfer.RemoteTransferRequest,
    @transfer_client.NativeDirectDestinationOperation,
  ) -> Result[
    @transfer_client.NativeDirectDestinationReply,
    NativeLocalFileTransferIssue,
  ]
}

///|
fn bind_placed_file_direct_ingress(
  expectation : NativePlacedFileDirectReturn,
  capacity : NativePlacedFileDirectDestinationCapacity,
  advance : (
    @transfer.RemoteTransferRequest,
    @transfer_client.NativeDirectDestinationOperation,
  ) -> Result[
    @transfer_client.NativeDirectDestinationReply,
    NativeLocalFileTransferIssue,
  ],
) -> NativePlacedFileDirectIngress {
  { expectation, capacity, advance, }
}

///|
pub fn NativePlacedFileDirectIngress::matches_transfer(
  self : Self,
  transport_cid : String,
) -> Bool {
  self.expectation.request_cid == transport_cid
}

///|
/// Prepared before the physical listener reads. The loan spends no bytes and
/// holds no Journal Write while that read is pending.
pub struct NativePlacedFileDirectBody {
  bytes : Int64
  receive : (Bytes) -> Result[
    @transfer_client.NativeDirectDestinationReply,
    NativeLocalFileTransferIssue,
  ]
}

///|
pub fn NativePlacedFileDirectIngress::borrow_http_body(
  self : Self,
  peer_site : String,
  peer_generation : Int32,
  verb : String,
  path : String,
  request_cid : String,
  manifest_cid : String,
  observe_material : Bool,
  observation_only~ : Bool = false,
) -> NativePlacedFileDirectBody? {
  let expectation = self.expectation
  guard expectation.borrow_request(
      peer_site,
      peer_generation,
      expectation.request_cid,
    )
    is Some(request) else {
    return None
  }
  guard @transfer_client.direct_destination_paths(request)
    is Ok((base, occurrence)) else {
    return None
  }
  let control = verb == "POST" && (path == base || path == base + "/receipt")
  guard !observation_only || (control && path == base + "/receipt") else {
    return None
  }
  let (bytes, operation) : (
    Int64,
    (Bytes) -> @transfer_client.NativeDirectDestinationOperation,
  ) = if control {
    guard request_cid == expectation.request_cid &&
      manifest_cid == expectation.manifest_cid else {
      return None
    }
    let operation = if path == base {
      _ => {
        @transfer_client.AdmitDirectDestination(
          self.capacity.retained_bytes,
          self.capacity.retained_objects,
        )
      }
    } else {
      _ => @transfer_client.ObserveDirectDestinationReceipt(observe_material)
    }
    (expectation.envelope_bytes().to_int64(), operation)
  } else if verb == "POST" && path == occurrence + "/commit" {
    (0L, _ => @transfer_client.CommitDirectDestination)
  } else if verb == "POST" && path == occurrence + "/cancel" {
    (0L, _ => @transfer_client.CancelDirectDestination)
  } else {
    let prefix = occurrence + "/chunks/"
    guard verb == "PUT" && path.has_prefix(prefix) else { return None }
    let suffix = path[prefix.length():].to_owned()
    let index : Int32 = @string.from_str(suffix) catch { _ => return None }
    guard suffix == index.to_string() &&
      expectation.chunk_bytes(index) is Some(length) else {
      return None
    }
    (length, body => @transfer_client.WriteDirectDestinationChunk(index, body))
  }
  Some({
    bytes,
    receive: body => {
      guard body.length().to_int64() == bytes else {
        return Err(
          DirectOutputIngress(
            @transfer_client.DirectDestinationOperation(
              @transfer_client.InvalidRequest,
            ),
          ),
        )
      }
      if control && body != expectation.envelope {
        return Err(ForeignAcquisition)
      }
      (self.advance)(request, operation(body))
    },
  })
}
