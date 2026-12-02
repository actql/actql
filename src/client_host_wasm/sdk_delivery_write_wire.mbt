///|
/// Copy a prepared mutation group to the original physical writer frame.
/// The receiver cannot perform Store mutations inside this import.
#unsafe_skip_stub_check
#borrow(packet)
fn physical_journal_offer_mutations(
  ticket : Int32,
  holder : Int32,
  packet : FixedArray[Byte],
  packet_bytes : Int32,
) -> Int64 = "actql_host" "journal_offer_mutations"

///|
/// The selected Publication Write supplies only two bounded extent counts.
#unsafe_skip_stub_check
#borrow(scope, response)
fn physical_journal_observe_evidence_usage(
  ticket : Int32,
  holder : Int32,
  scope : Bytes,
  scope_bytes : Int32,
  max_entries : Int64,
  max_body_bytes : Int64,
  response : FixedArray[Byte],
) -> Int32 = "actql_host" "journal_observe_evidence_usage"

///|
fn observe_sdk_delivery_evidence_usage(
  value : Instance,
  output : StoredPublicationCommitExport,
  current : StoredRunConfiguration,
  holder : Int32,
  scope : String,
  limits : @host.ClientJournalPhysicalInventory,
) -> Result[@host.ClientJournalPhysicalInventory, Int32] {
  guard scope.length() == 71 &&
    current.host_current is Some(handle) &&
    value.host_currents.get(handle) is Some(physical) else {
    return Err(-41)
  }
  with_sdk_export_transport_capacity(value, output, 4096L, () => {
    let key = @utf8.encode(scope)
    guard key.length() == 71 else { return Err(-41) }
    let response : FixedArray[Byte] = FixedArray::make(16, 0)
    let code = physical_journal_observe_evidence_usage(
      physical.publication_ticket,
      holder,
      key,
      key.length(),
      limits.rows,
      limits.body_bytes,
      response,
    )
    if code != 0 {
      return Err(code)
    }
    let wire = response.unsafe_reinterpret_as_bytes()
    let rows = reader_evidence_word(wire, 0).reinterpret_as_int64()
    let body_bytes = reader_evidence_word(wire, 8).reinterpret_as_int64()
    guard rows >= 0L &&
      rows <= limits.rows + 1L &&
      body_bytes >= 0L &&
      body_bytes <= limits.body_bytes + 65536L else {
      return Err(-41)
    }
    Ok({ rows, body_bytes, })
  })
}

///|
const DELIVERY_MUTATION_BYTES : Int32 = 524288

///|
const DELIVERY_EVIDENCE_RESERVATION_BYTES : Int32 = 107

///|
const START_MUTATION_ROW_BYTES : Int32 = 1048576

///|
const START_MUTATION_BYTES : Int32 = 1048576 + 6 * 4096 + 28

///|
/// The packet carries only physical mutation facts. Absence is revision -1.
/// The first two words bind the bounded row count and original replay key.
fn offer_sdk_delivery_mutations(
  value : Instance,
  output : StoredPublicationCommitExport,
  current : StoredRunConfiguration,
  holder : Int32,
  rows : Array[@host.ClientJournalPhysicalMutation],
  replay_ordinal : Int32,
  reservation~ : @host.ClientPublicationReadEvidenceReservation? = None,
) -> Result[Int64, Int32] {
  offer_journal_mutations(
    value,
    current,
    holder,
    rows,
    replay_ordinal,
    (working, transfer) => {
      with_sdk_export_transport_capacity(value, output, working, transfer)
    },
    reservation~,
  )
}

///|
fn offer_journal_mutations(
  value : Instance,
  current : StoredRunConfiguration,
  holder : Int32,
  rows : Array[@host.ClientJournalPhysicalMutation],
  replay_ordinal : Int32,
  fund : (Int64, () -> Result[Unit, Int32]) -> Result[Unit, Int32],
  start~ : Bool = false,
  reservation~ : @host.ClientPublicationReadEvidenceReservation? = None,
) -> Result[Int64, Int32] {
  guard current.host_current is Some(handle) &&
    value.host_currents.get(handle) is Some(physical) else {
    return Err(-32)
  }
  let row_maximum = if start { START_MUTATION_ROW_BYTES } else { 65536 }
  let packet_maximum = if start {
    START_MUTATION_BYTES
  } else {
    DELIVERY_MUTATION_BYTES
  }
  let rows_extent = match
    journal_mutation_packet_extent(
      rows,
      replay_ordinal,
      if start {
        1
      } else {
        7
      },
      row_maximum,
      packet_maximum,
    ) {
    Ok(value) => value
    Err(code) => return Err(code)
  }
  guard (reservation is Some(_)) == (!start && rows.length() == 7) else {
    return Err(-41)
  }
  let extent = if reservation is Some(_) {
    rows_extent + DELIVERY_EVIDENCE_RESERVATION_BYTES
  } else {
    rows_extent
  }
  if extent > packet_maximum {
    return Err(-4)
  }
  let working = (2 * extent + 4096).to_int64()
  let mut write_serial = 0L
  fund(working, () => {
    let (packet, offset) = match
      pack_journal_mutations(rows, replay_ordinal, extent, reservation~) {
      Ok(value) => value
      Err(code) => return Err(code)
    }
    let ticket = if start {
      physical.physical
    } else {
      physical.publication_ticket
    }
    let code = physical_journal_offer_mutations(ticket, holder, packet, offset)
    if code >= 0L {
      write_serial = code
      Ok(())
    } else if code >= -2147483648L {
      Err(code.to_int())
    } else {
      Err(-41)
    }
  }).map(_ => write_serial)
}

///|
fn journal_mutation_packet_extent(
  rows : Array[@host.ClientJournalPhysicalMutation],
  replay_ordinal : Int32,
  max_rows : Int32,
  row_maximum : Int32,
  packet_maximum : Int32,
) -> Result[Int32, Int32] {
  guard rows.length() > 0 &&
    rows.length() <= max_rows &&
    replay_ordinal >= 0 &&
    replay_ordinal < rows.length() else {
    return Err(-41)
  }
  let mut extent = 8
  // The packet, encoded coordinates, and temporary row views are charged
  // together before allocating or passing any foreign-memory bytes.
  for row in rows {
    let {
      target: { namespace_name: namespace_wire, key, },
      expected_revision: revision,
      body,
    } = row
    let upper = 3 * (namespace_wire.length() + key.length()) +
      body.length() +
      20
    if namespace_wire.is_empty() ||
      key.is_empty() ||
      namespace_wire.length() > 4096 ||
      key.length() > 4096 ||
      body.length() > row_maximum ||
      (revision is Some(gen) && (gen < 0L || gen == 9223372036854775807L)) ||
      upper > packet_maximum - extent {
      return Err(-4)
    }
    extent += upper
  }
  Ok(extent)
}

///|
fn pack_journal_mutations(
  rows : Array[@host.ClientJournalPhysicalMutation],
  replay_ordinal : Int32,
  extent : Int32,
  reservation~ : @host.ClientPublicationReadEvidenceReservation? = None,
) -> Result[(FixedArray[Byte], Int32), Int32] {
  let packet : FixedArray[Byte] = FixedArray::make(extent, 0)
  bundle_put_u32(packet, 0, rows.length())
  bundle_put_u32(packet, 4, replay_ordinal)
  let mut offset = 8
  if reservation is Some(plan) {
    guard plan.key.namespace_name ==
      @publication.PUBLICATION_STORE_READ_EVIDENCE_NAMESPACE else {
      return Err(-41)
    }
    let key = @utf8.encode(plan.key.key)
    guard key.length() == 71 else { return Err(-41) }
    for byte in key {
      packet[offset] = byte
      offset += 1
    }
    for
      value in [
        plan.amount.reserved_bytes,
        plan.amount.reserved_objects,
        plan.maximum.reserved_bytes,
        plan.maximum.reserved_objects,
      ] {
      for i in 0..<8 {
        packet[offset + i] = (value >> (8 * i)).to_int().to_byte()
      }
      offset += 8
    }
    bundle_put_u32(packet, offset, if plan.insert_required { 1 } else { 0 })
    offset += 4
  }
  for row in rows {
    let { target: { namespace_name, key, }, expected_revision: revision, body, } = row
    let namespace_wire = @utf8.encode(namespace_name)
    let key = @utf8.encode(key)
    if namespace_wire.length() > 4096 || key.length() > 4096 {
      return Err(-4)
    }
    bundle_put_u32(packet, offset, namespace_wire.length())
    bundle_put_u32(packet, offset + 4, key.length())
    bundle_put_u32(packet, offset + 8, body.length())
    let expected = revision.unwrap_or(-1L)
    for i in 0..<8 {
      packet[offset + 12 + i] = (expected >> (8 * i)).to_int().to_byte()
    }
    offset += 20
    for bytes in [namespace_wire, key, body] {
      for byte in bytes {
        packet[offset] = byte
        offset += 1
      }
    }
  }
  Ok((packet, offset))
}

///|
/// Report the current exact SQLite Write's applied revisions. The physical
/// port consumes its brief receipt only while the original precommit returns.
#unsafe_skip_stub_check
#borrow(response)
fn physical_journal_staged_mutations(
  ticket : Int32,
  holder : Int32,
  write_serial : Int64,
  response : FixedArray[Byte],
  response_bytes : Int32,
) -> Int32 = "actql_host" "journal_staged_mutations"

///|
fn staged_sdk_delivery_mutations(
  value : Instance,
  configuration : StoredRunConfiguration,
  holder : Int32,
  serial : Int64,
) -> Result[Array[@host.ClientJournalPhysicalStagedMutation], Int32] {
  guard serial > 0L &&
    configuration.host_current is Some(handle) &&
    value.host_currents.get(handle) is Some(current) else {
    return Err(-41)
  }
  // The caller's bounded precommit transfer already funds scratch control.
  let response : FixedArray[Byte] = FixedArray::make(64, 0)
  let code = physical_journal_staged_mutations(
    current.publication_ticket,
    holder,
    serial,
    response,
    response.length(),
  )
  if code != 0 {
    return Err(code)
  }
  let wire = response.unsafe_reinterpret_as_bytes()
  let count = bundle_get_u32(wire, 0)
  let retained = bundle_get_u32(wire, 4)
  guard count > 0 && count <= 7 && retained >= 0 && retained >> count == 0 else {
    return Err(-41)
  }
  let applied : Array[@host.ClientJournalPhysicalStagedMutation] = []
  for ordinal in 0..<7 {
    let revision = reader_evidence_word(wire, 8 + 8 * ordinal).reinterpret_as_int64()
    if revision < 0L || (ordinal >= count && revision != 0L) {
      return Err(-41)
    }
    if ordinal < count {
      applied.push(
        if ((retained >> ordinal) & 1) == 0 {
          @host.AppliedMutation(revision)
        } else {
          @host.RetainedExactMutation(revision)
        },
      )
    }
  }
  Ok(applied)
}
