///|
/// The exact Request preimage named by an imported Lookup scope. Only a
/// reconstructed wire owns text here; a live wire is borrowed from its lookup.
priv struct ClientKeyedObservedRequest {
  cid : String
  wire : String
  owned_wire_units : Int32
}

///|
fn capture_keyed_observed_requests(
  lookup : ClientKeyedLookupInput,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  before_body : ((
    String,
    @encode.EncodingConstructionGeometry,
    ClientEffectDependencyKeySource,
  ) -> Bool)?,
) -> Array[ClientKeyedObservedRequest]? {
  let count = match lookup.replayed {
    Some((NativePages(pages), _, _)) => pages.length()
    _ => lookup.known.length()
  }
  guard count <= max_nodes && !lookup.closed else { return None }
  let requests = Array(capacity=count)
  for index in 0..<count {
    let (wire, owned_wire_units) = match lookup.replayed {
      Some((NativePages(pages), _, _)) => {
        guard @publication.native_file_lookup_observed_request_values(
            pages[index].request,
          )
          is Some(values) else {
          return None
        }
        let wire = try {
          let measuring = @encode.construction_key_measuring_writer(
            max_bytes, max_nodes, max_depth,
          )
          defer @encode.cancel_writer(measuring)
          @canonical.emit_value(values, measuring)
          let (geometry, keys, largest) = @encode.finish_construction_key_measurement(
            measuring,
          )
          if before_body is Some(fund) &&
            !fund("request_values", geometry, MeasuredKeys(keys, largest)) {
            return None
          }
          let writer = @encode.writer(
            geometry.bytes,
            geometry.nodes,
            geometry.depth,
          )
          defer @encode.cancel_writer(writer)
          @canonical.emit_value(values, writer)
          @encode.finish(writer)
        } catch {
          _ => return None
        }
        (wire, wire.length())
      }
      _ => {
        // Native replay pages follow batch order. Use the same schedule for
        // the corresponding live history, without sorting or copying requests.
        let slot = match lookup.planned_order {
          Some(order) => {
            guard order.get(index) is Some(slot) else { return None }
            slot
          }
          None => index
        }
        guard lookup.known.get(slot) is Some((wire, _, Some(history))) &&
          physical_equal(history.request.left, lookup.left) &&
          history.wire_bytes > 0 &&
          history.wire_nodes > 0 else {
          return None
        }
        (wire, 0)
      }
    }
    guard !lookup.closed && @sha.text_hex(wire) is Ok(cid) else { return None }
    requests.push({ cid: "sha256:" + cid, wire, owned_wire_units, })
  }
  Some(requests)
}
