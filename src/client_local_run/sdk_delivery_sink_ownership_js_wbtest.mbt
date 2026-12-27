///|
#cfg(target="js")
extern "js" fn receive_saved_result_bytes(
  bytes : Bytes,
  transfer : Bool,
) -> Bytes =
  #| (bytes, transfer) => {
  #|   if (transfer) {
  #|     const moved = structuredClone(bytes, { transfer: [bytes.buffer] });
  #|     if (bytes.byteLength !== 0) throw new Error("The sender still owns the chunk");
  #|     return moved;
  #|   }
  #|   const received = bytes.slice();
  #|   bytes.fill(0);
  #|   return received;
  #| }

///|
#cfg(target="js")
async test "saved Result keeps its original JSON receipt when a JS sink owns the bytes" {
  for transfer in [true, false] {
    verify_shared_saved_result_terminal(
      ExpireAfterAcknowledgement,
      format="json",
      accept_bytes=bytes => receive_saved_result_bytes(bytes, transfer),
    )
  }
}

///|
#cfg(target="js")
async test "one bounded Result frame transfers all three ordered rows to a JS sink" {
  verify_shared_saved_result_terminal(
    ExpireAfterAcknowledgement,
    multi_row=true,
    accept_bytes=bytes => receive_saved_result_bytes(bytes, true),
  )
}
