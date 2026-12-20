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
