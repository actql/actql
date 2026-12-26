///|
struct ClientNodeValuesResultPayloadWrite {
  original : ClientNodeValuesResultPayload
  transition : @payload.PublicationPayloadTransition
}

///|
fn node_values_payload_row_current(
  value : ClientNodeValuesResultPayload,
  revision : Int32,
  body : Bytes,
) -> Bool {
  guard revision == @payload.publication_payload_record_revision(value.record) &&
    @payload.publication_payload_record_durable_json(value.record)
    is Ok(expected) else {
    return false
  }
  body == @utf8.encode(expected)
}

///|
/// Forward an unchanged Common record before entering any File writer. The
/// adapter obtains the exact predecessor and reservation in the same Write
/// as the CAS, under the original publication Store.
#export_name("clientPrepareNodeValuesPayloadRecordWrite")
pub fn client_prepare_node_values_payload_record_write(
  value : ClientNodeValuesResultPayload,
  operation : String,
  revision : Int32,
  body : Bytes,
  reserved_bytes : Int32,
  reserved_objects : Int32,
  allocation_revision : Int32,
  allocation_body : Bytes?,
  physical_words : FixedArray[Double],
  sealed_bytes : Int32,
  sealed_digest : String,
  stage : (Int32, Bytes) -> Bool,
) -> Result[
  ClientNodeValuesResultPayloadWrite,
  ClientNodeValuesResultPayloadIssue,
] {
  guard node_values_payload_row_current(value, revision, body) else {
    return Err(ForeignOriginal)
  }
  let transition = match operation {
    "reserve" =>
      @payload.prepare_observed_publication_payload_reserved(
        value.record,
        @payload.publication_payload_request_store_authority(value.request),
        @payload.PUBLICATION_PAYLOAD_NAMESPACE,
        @payload.publication_payload_material_identity(value.request),
        reserved_bytes.to_int64(),
        reserved_objects.to_int64(),
      )
    "write" => @payload.prepare_publication_payload_writing(value.record)
    "own" => {
      guard allocation_body is Some(allocation_body) &&
        value.allocation_record is Some((retained_revision, retained_body)) &&
        allocation_revision == retained_revision &&
        allocation_body == retained_body &&
        physical_words.length() == 8 &&
        node_local_journal_fixed_identity(physical_words, 0)
        is Some((area_device, area_inode)) &&
        node_local_journal_fixed_identity(physical_words, 4)
        is Some((device, inode)) &&
        @payload.admit_observed_publication_payload_allocation(
          value.request,
          @payload.publication_payload_request_store_authority(value.request),
          @payload.publication_payload_allocation_namespace(),
          @payload.publication_payload_material_identity(value.request),
          allocation_revision.to_int64(),
          allocation_body,
        )
        is Ok(_) &&
        @payload.admit_publication_payload_allocation(
          value.request,
          allocation_body,
        )
        is Ok(original) &&
        @payload.publication_payload_allocation_ownership(original)
        is Some(area) &&
        area.device == area_device &&
        area.inode == area_inode else {
        return Err(ForeignOriginal)
      }
      @payload.prepare_publication_payload_owned(value.record, {
        device,
        inode,
      })
    }
    "seal" => {
      guard value.replay is Finished &&
        physical_words.length() == 4 &&
        node_local_journal_fixed_identity(physical_words, 0)
        is Some((device, inode)) &&
        @payload.PayloadDigest::admit(sealed_digest) is Some(digest) &&
        (value.confirm_digest)(digest.wire()) &&
        @payload.PayloadByteCount::admit(sealed_bytes.to_int64()) is Some(size) &&
        size.value() ==
        @payload.publication_payload_request_max_bytes(value.request) else {
        return Err(ForeignOriginal)
      }
      @payload.prepare_publication_payload_sealed(
        value.record,
        { device, inode, size: size.value(), },
        digest.wire(),
      )
    }
    _ => return Err(ForeignOriginal)
  }
  let transition = match transition {
    Ok(value) => value
    Err(issue) => return Err(Record(issue))
  }
  let successor = match
    @payload.publication_payload_transition_durable_json(transition) {
    Ok(wire) => @utf8.encode(wire)
    Err(issue) => return Err(Record(issue))
  }
  if !stage(revision, successor) {
    return Err(ForeignOriginal)
  }
  Ok({ original: value, transition, })
}

///|
/// Observe exactly the staged successor. The Host uses a fresh same-Store
/// Read after an uncertain COMMIT and does not re-enter the staged Writer.
#export_name("clientConfirmNodeValuesPayloadRecordWrite")
pub fn client_confirm_node_values_payload_record_write(
  plan : ClientNodeValuesResultPayloadWrite,
  revision : Int32,
  body : Bytes,
) -> Result[Unit, ClientNodeValuesResultPayloadIssue] {
  let original = plan.original
  let retained = match @payload.admit_durable_publication_payload_record(body) {
    Ok(value) => value
    Err(issue) => return Err(Record(issue))
  }
  let authority = @payload.publication_payload_request_store_authority(
    original.request,
  )
  let material = @payload.publication_payload_material_identity(
    original.request,
  )
  let expected = @payload.publication_payload_transition_expected_revision(
    plan.transition,
  )
  let current = @payload.publication_payload_record_revision(original.record)
  if current == expected {
    @payload.commit_observed_publication_payload_transition(
      plan.transition,
      authority,
      material,
      revision.to_int64(),
      retained,
    )
    .map(_ => ())
    .map_err(issue => Record(issue))
  } else if current == revision && current == expected + 1 {
    @payload.confirm_committed_publication_payload_transition(
      plan.transition,
      authority,
      material,
      revision.to_int64(),
      retained,
    )
    .map(_ => ())
    .map_err(issue => Record(issue))
  } else {
    Err(ForeignOriginal)
  }
}

///|
fn node_values_payload_capacity_word(
  words : FixedArray[Double],
  offset : Int32,
) -> Int64? {
  guard client_journal_read_stamp_word(words[offset]) is Some(low) &&
    client_journal_read_stamp_word(words[offset + 1]) is Some(high) else {
    return None
  }
  let value = @publication_host.client_journal_physical_join_word64({
    low,
    high,
  })
  if value <= 9223372036854775807UL {
    Some(value.reinterpret_as_int64())
  } else {
    None
  }
}

///|
fn set_node_values_payload_capacity_word(
  words : FixedArray[Double],
  offset : Int32,
  value : Int64,
) -> Unit {
  let word = @publication_host.client_journal_physical_split_word64(
    value.reinterpret_as_uint64(),
  )
  words[offset] = word.low.to_double()
  words[offset + 1] = word.high.to_double()
}

///|
/// The existing Common capacity law selects a single new reservation and
/// exact successor counters from the actual same-Write AQLP observations.
/// An existing reservation is confirmed separately by the same-row Read.
#export_name("clientVisitNodeValuesPayloadReservation")
pub fn client_visit_node_values_payload_reservation(
  value : ClientNodeValuesResultPayload,
  revision : Int32,
  body : Bytes,
  absent : Bool,
  words : FixedArray[Double],
  visit : (String, String, FixedArray[Double]) -> Bool,
  stage_result : (String, String, Bytes) -> Bool,
) -> Result[Unit, ClientNodeValuesResultPayloadIssue] {
  guard absent &&
    @payload.publication_payload_record_state(value.record) is Intent &&
    node_values_payload_row_current(value, revision, body) &&
    words.length() == 14 &&
    node_values_payload_capacity_word(words, 0) is Some(namespace_bytes) &&
    node_values_payload_capacity_word(words, 2) is Some(namespace_objects) &&
    node_values_payload_capacity_word(words, 4) is Some(namespace_count) &&
    node_values_payload_capacity_word(words, 6) is Some(store_count) &&
    node_values_payload_capacity_word(words, 8) is Some(max_bytes) &&
    node_values_payload_capacity_word(words, 10) is Some(max_objects) &&
    node_values_payload_capacity_word(words, 12) is Some(max_reservations) &&
    namespace_count <= store_count &&
    namespace_count == namespace_objects else {
    return Err(ForeignOriginal)
  }
  let requested = @payload.publication_payload_request_max_bytes(value.request)
  if !@capacity_arithmetic.journal_reservation_fits(
      (namespace_bytes, namespace_objects),
      (requested, 1L),
      (max_bytes, max_objects),
    ) ||
    !@capacity_arithmetic.journal_reservation_fits(
      (store_count, 0L),
      (1L, 0L),
      (max_reservations, 0L),
    ) {
    return Err(Record(InvalidTransition))
  }
  guard @capacity_arithmetic.journal_reservation_totals_after(
      (namespace_count, namespace_bytes, namespace_objects),
      None,
      Some((requested, 1L)),
    )
    is Ok((next_count, next_bytes, next_objects)) else {
    return Err(Record(InvalidTransition))
  }
  let successor = FixedArray::make(10, 0.0)
  set_node_values_payload_capacity_word(successor, 0, requested)
  set_node_values_payload_capacity_word(successor, 2, next_bytes)
  set_node_values_payload_capacity_word(successor, 4, next_objects)
  set_node_values_payload_capacity_word(successor, 6, next_count)
  set_node_values_payload_capacity_word(successor, 8, store_count + 1L)
  guard visit(
    @payload.PUBLICATION_PAYLOAD_NAMESPACE,
    @payload.publication_payload_material_identity(value.request),
    successor,
  ) else {
    return Err(ForeignOriginal)
  }
  if value.result_staging is Some(staging) {
    guard staging.matches_payload(value.request) &&
      stage_result(
        @payload.PUBLICATION_RESULT_STAGING_NAMESPACE,
        staging.generation,
        staging.encode(),
      ) else {
      return Err(ForeignOriginal)
    }
  }
  Ok(())
}

///|
#export_name("clientVisitNodeValuesOwnedPayloadNames")
pub fn client_visit_node_values_owned_payload_names(
  value : ClientNodeValuesResultPayload,
  revision : Int32,
  body : Bytes,
  visit : (String, String) -> Bool,
) -> Result[Unit, ClientNodeValuesResultPayloadIssue] {
  guard value.replay is Pending &&
    node_values_payload_row_current(value, revision, body) &&
    @payload.publication_payload_record_state(value.record) is Writing &&
    @payload.publication_payload_record_ownership(value.record) is Some(_) &&
    visit(
      @payload.publication_payload_staging_name(value.request),
      @payload.publication_payload_object_name(value.request),
    ) else {
    return Err(ForeignOriginal)
  }
  Ok(())
}

///|
fn reclaim_unowned_node_result_payload(
  files : NodeEffectRetirementFiles,
  root : NodeEffectRetirementDirectory,
  request : @payload.PublicationPayloadRequest,
  allocation : @payload.PublicationPayloadAllocation?,
  directory_identity : (UInt64, UInt64)?,
  file_identity : (UInt64, UInt64)?,
) -> Bool {
  // Before the ownership CAS, no file can have entered either public name.
  // Any occupant at those names belongs to another original.
  guard observed_effect_retirement_generation(
      root,
      @payload.publication_payload_staging_name(request),
    )
    is None &&
    observed_effect_retirement_generation(
      root,
      @payload.publication_payload_object_name(request),
    )
    is None else {
    effect_retirement_files_pending()
    return false
  }
  if allocation is Some(allocation) {
    let name = @payload.publication_payload_allocation_name(allocation)
    if observed_effect_retirement_generation(root, name, is_directory=true)
      is Some(actual) {
      let original = match
        @payload.publication_payload_allocation_ownership(allocation) {
        Some(owner) => Some((owner.device, owner.inode))
        None => directory_identity
      }
      guard original is Some((device, inode)) else { return false }
      guard actual.device == device &&
        actual.inode == inode &&
        (directory_identity is None || directory_identity == original) else {
        effect_retirement_files_pending()
        return false
      }
      let mut file_unproven = false
      files.with_area(root, name, device.to_string(), inode.to_string(), area => {
        let name = @payload.PUBLICATION_PAYLOAD_ALLOCATION_FILE
        if observed_effect_retirement_generation(area, name) is Some(actual) {
          guard file_identity is Some(_) else {
            file_unproven = true
            return
          }
          guard file_identity == Some((actual.device, actual.inode)) else {
            effect_retirement_files_pending()
            return
          }
          remove_effect_retirement_generation(area, name, actual)
        }
      })
      guard !file_unproven else { return false }
      if @node_filesystem.client_remove_node_root_directory(
          root, name, device, inode,
        ) !=
        0 {
        effect_retirement_files_pending()
        return false
      }
    }
  }
  guard root.sync() == 0 else {
    effect_retirement_files_pending()
    return false
  }
  true
}

///|
/// The live Store owns this unpublished generation after closing its writer.
/// An expired Run lease cannot authorize publication or disown this payload.
#export_name("clientReclaimNodeAbortedResultPayload")
pub fn client_reclaim_node_aborted_result_payload(
  journal : @node_journal.Journal,
  value : ClientNodeValuesResultPayload,
  files : NodeEffectRetirementFiles,
  root : NodeEffectRetirementDirectory,
  directory_words : FixedArray[Double],
  file_words : FixedArray[Double],
  current : () -> Unit,
) -> Result[Unit, @node_journal.HostError] {
  let pending = node_publication_coded_error("PublicationStoreCleanupPending")
  guard value.effect_source is None && value.bind_result is Some(_) else {
    return Err(pending)
  }
  let material = @payload.publication_payload_material_identity(value.request)
  let namespace_name = @payload.PUBLICATION_PAYLOAD_NAMESPACE
  let allocation_namespace = @payload.publication_payload_allocation_namespace()
  let stage_point : @publication_host.ClientJournalPhysicalExactRow? = value.result_staging.map(staging => {
      namespace_name: @payload.PUBLICATION_RESULT_STAGING_NAMESPACE,
      row: { key: material, revision: 0L, body: staging.encode(), },
    },
  )
  let (allocation, allocation_point) = match value.allocation_record {
    Some((revision, body)) => {
      guard node_values_observed_payload_allocation(value, revision, body)
        is Ok(_) &&
        @payload.admit_publication_payload_allocation(value.request, body)
        is Ok(allocation) else {
        return Err(pending)
      }
      let point : @node_sqlite.SqliteRecordPoint = {
        revision: revision.to_int64(),
        body,
      }
      (Some(allocation), Some(point))
    }
    None => (None, None)
  }
  let directory_identity = if directory_words.length() == 4 {
    node_local_journal_fixed_identity(directory_words, 0)
  } else {
    None
  }
  let file_identity = if file_words.length() == 4 {
    node_local_journal_fixed_identity(file_words, 0)
  } else {
    None
  }
  let owned = @payload.publication_payload_record_ownership(value.record)
    is Some(_)
  guard (directory_words.is_empty() || directory_identity is Some(_)) &&
    (file_words.is_empty() || file_identity is Some(_)) &&
    (
      allocation is Some(_) ||
      (directory_identity is None && file_identity is None)
    ) else {
    return Err(pending)
  }
  if owned {
    guard allocation is Some(allocation) &&
      @payload.publication_payload_allocation_ownership(allocation) is Some(_) else {
      return Err(pending)
    }
  }
  fn staging_current(reader : @node_sqlite.SqliteRecordLoan) -> Bool {
    match value.result_staging {
      None => true
      Some(staging) =>
        reader.matches(
          @payload.PUBLICATION_RESULT_STAGING_NAMESPACE,
          material,
          Some({ revision: 0L, body: staging.encode(), }),
        ) &&
        node_result_stage_head_absent(reader, staging.index_key)
    }
  }
  fn persist(
    transition : @payload.PublicationPayloadTransition,
    release : Bool,
  ) -> Unit {
    guard @payload.publication_payload_record_durable_json(value.record)
      is Ok(before) &&
      @payload.publication_payload_transition_durable_json(transition)
      is Ok(after) else {
      @node_journal.abort_write(pending)
      return
    }
    let revision = @payload.publication_payload_record_revision(value.record).to_int64()
    let outcome = journal.commit_run_write(
      rows => {
        let reader = rows.record_reader()
        guard reader.matches(allocation_namespace, material, allocation_point) &&
          staging_current(reader) else {
          @node_journal.abort_write(pending)
          return None
        }
        if release {
          release_node_content_reservation(
            rows,
            material,
            @payload.publication_payload_request_max_bytes(value.request),
          )
        }
        Some({
          guards: [
            {
              namespace_name,
              row: { key: material, revision, body: @utf8.encode(before), },
            },
          ],
          mutations: [
            {
              target: { namespace_name, key: material, },
              expected_revision: Some(revision),
              body: @utf8.encode(after),
            },
          ],
          exact_replacement: None,
        })
      },
      current,
      retire=if release { stage_point } else { None },
    )
    require_node_effect_journal_commit(
      outcome, "PublicationStoreCleanupPending",
    )
    guard @payload.commit_publication_payload_transition(transition, true)
      is Ok(_) else {
      @node_journal.abort_write(pending)
      return
    }
  }
  @node_journal.attempt(() => {
    match @payload.publication_payload_record_state(value.record) {
      Intent | Reserved | Writing => {
        guard @payload.prepare_publication_payload_reclaiming(value.record)
          is Ok(transition) else {
          @node_journal.abort_write(pending)
          return
        }
        persist(transition, false)
      }
      Reclaiming => {
        guard @payload.publication_payload_record_durable_json(value.record)
          is Ok(body) else {
          @node_journal.abort_write(pending)
          return
        }
        let revision = @payload.publication_payload_record_revision(
          value.record,
        ).to_int64()
        let unchanged = journal.read_snapshot(rows => {
          current()
          let loan = rows.record_reader()
          loan.matches(
            namespace_name,
            material,
            Some({ revision, body: @utf8.encode(body), }),
          ) &&
          loan.matches(allocation_namespace, material, allocation_point) &&
          staging_current(loan)
        })
        guard unchanged is Ok(true) else {
          @node_journal.abort_write(pending)
          return
        }
      }
      _ => {
        @node_journal.abort_write(pending)
        return
      }
    }
    current()
    if owned {
      remove_effect_retirement_files(
        files,
        root,
        value.record,
        allocation,
        strict_identity=true,
      )
    } else if !reclaim_unowned_node_result_payload(
        files,
        root,
        value.request,
        allocation,
        directory_identity,
        file_identity,
      ) {
      effect_retirement_files_pending()
      return
    }
    guard @payload.prepare_publication_payload_reclaimed(value.record)
      is Ok(transition) else {
      @node_journal.abort_write(pending)
      return
    }
    persist(transition, true)
  })
}
