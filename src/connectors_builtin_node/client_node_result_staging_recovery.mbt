///|
/// Select only the original Run reached by the existing definition index.
/// The callback copies one exact body in the same journal Write.
extern "js" fn node_result_staging_run(
  rows : @node_journal.WriteRows,
  definition : String,
  limit : Int64,
  absent : Bytes?,
  present : (Bytes) -> Bytes?,
) -> Bytes? =
  #|(rows, definition, limit, absent, present) => {
  #|  const header = rows.observeRunDefinitionOwner(definition);
  #|  if (header === undefined || header.bodyBytes > limit) return absent;
  #|  const point = {kind: "key", key: {namespace: "client_runs", key: header.key}};
  #|  return present(rows.copyExact(point, header));
  #|}

///|
fn node_result_stage_run_matches(
  rows : @node_journal.WriteRows,
  staging : @payload.PublicationResultStagingRecord,
  authority : String,
  device : UInt64,
  inode : UInt64,
) -> Bool {
  let limits = node_committed_result_limits()
  guard node_result_staging_run(
      rows,
      staging.run,
      @publication_host.CLIENT_RUN_JOURNAL_BODY_BYTES.to_int64(),
      None,
      bytes => Some(bytes),
    )
    is Some(body) &&
    @publication_host.decode_client_run_journal_row_with_observation_originals(
      body,
    )
    is Ok((run, _, _)) &&
    @publication.publication_contract_identity(run.definition) == staging.run &&
    @publication.publication_contract_run_definition_scope(run.definition)
    is Some(namespace_id) &&
    @publication_host.client_publication_store_binding_body(
      namespace_id, authority, device, inode,
    )
    is Ok(binding) &&
    run.publication_binding == Some(binding) &&
    @publication.publication_index_scope_storage_key(
      namespace_id,
      @publication_host.client_request_authority_scope_cid(run.request),
      staging.run,
      limits.wire_bytes,
      limits.nodes,
      limits.depth,
    )
    is Ok(key) else {
    return false
  }
  key == staging.index_key
}

///|
fn node_result_stage_head_absent(
  loan : @node_sqlite.SqliteRecordLoan,
  index_key : String,
) -> Bool {
  // Presence, a failed observation and a retirement fence all preclude
  // cleanup. The successful publication Write consumes the stage.
  loan.observe(@publication.PUBLICATION_STORE_INDEX_NAMESPACE, index_key)
  is Ok(None) &&
  loan.observe("metadata_deletion_fences", index_key) is Ok(None)
}

///|
/// Before promotion, the reservation belongs to the stage and the only
/// possible file is inside its acknowledged allocation directory.
fn node_reclaim_unpromoted_result_staging(
  rows : @node_journal.WriteRows,
  staging : @payload.PublicationResultStagingRecord,
  point : @node_sqlite.SqliteRecordPoint,
  files : NodeEffectRetirementFiles,
  root : NodeEffectRetirementDirectory,
) -> Unit {
  let read = node_content_write_as_read(rows)
  let payload_namespace = @payload.PUBLICATION_PAYLOAD_NAMESPACE
  let allocation_namespace = @payload.publication_payload_allocation_namespace()
  let reservation = staging.reservation()
  // A reservation under the final material name belongs to a different
  // transition. Neither record nor allocation gives authority to free it.
  guard node_read_publication_reservation(
      read,
      payload_namespace,
      staging.generation,
      None,
      (bytes, objects) => Some({ bytes, objects, }),
    )
    is None &&
    node_read_publication_reservation(
      read,
      payload_namespace,
      reservation,
      None,
      (bytes, objects) => Some({ bytes, objects, }),
    )
    is Some({ bytes: reserved, objects: 1L, }) &&
    reserved >= 0L &&
    reserved <= staging.max_bytes &&
    rows
    .record_reader()
    .read(allocation_namespace, staging.generation, 256L, _ => true)
    is Ok(Some(allocation)) &&
    staging.allocation_ownership(allocation.body) is Ok(owner) else {
    return
  }
  let name = staging.directory()
  match observed_effect_retirement_generation(root, name, is_directory=true) {
    Some(area) => {
      guard owner is Some(identity) &&
        identity.device == area.device &&
        identity.inode == area.inode else {
        return
      }
      files.with_area(
        root,
        name,
        area.device.to_string(),
        area.inode.to_string(),
        directory => {
          let file_name = @payload.PUBLICATION_PAYLOAD_ALLOCATION_FILE
          if observed_effect_retirement_generation(directory, file_name)
            is Some(file) {
            remove_effect_retirement_generation(directory, file_name, file)
          }
        },
      )
      if client_remove_node_root_directory(root, name, area.device, area.inode) !=
        0 {
        effect_retirement_files_pending()
        return
      }
    }
    None =>
      if root.sync() != 0 {
        effect_retirement_files_pending()
        return
      }
  }
  let write = rows.record_writer()
  if !write.remove_exact(allocation_namespace, staging.generation, allocation) ||
    !write.remove_exact(
      @payload.PUBLICATION_RESULT_STAGING_NAMESPACE,
      staging.generation,
      point,
    ) {
    effect_retirement_files_pending()
    return
  }
  release_node_content_reservation(rows, reservation, reserved)
}

///|
fn node_result_stage_reclaim(
  rows : @node_journal.WriteRows,
  key : String,
  authority : String,
  device : UInt64,
  inode : UInt64,
  files : NodeEffectRetirementFiles,
  root : NodeEffectRetirementDirectory,
) -> Unit {
  let reader = rows.record_reader()
  let staging_namespace = @payload.PUBLICATION_RESULT_STAGING_NAMESPACE
  let payload_namespace = @payload.PUBLICATION_PAYLOAD_NAMESPACE
  let allocation_namespace = @payload.publication_payload_allocation_namespace()
  guard reader.read(staging_namespace, key, 512L, _ => true) is Ok(Some(point)) &&
    point.revision == 0L &&
    @payload.PublicationResultStagingRecord::decode(
      key,
      point.revision,
      point.body,
    )
    is Ok(staging) &&
    node_result_stage_head_absent(reader, staging.index_key) &&
    node_result_stage_run_matches(rows, staging, authority, device, inode) else {
    return
  }
  let payload = match reader.read(payload_namespace, key, 65536L, _ => true) {
    Ok(Some(payload)) => payload
    Ok(None) => {
      node_reclaim_unpromoted_result_staging(rows, staging, point, files, root)
      return
    }
    Err(_) => return
  }
  guard @payload.admit_observed_publication_payload_record(
      key,
      payload.revision,
      payload.body,
    )
    is Ok(original) &&
    @payload.restore_durable_publication_payload_record(original) is Ok(record) &&
    reader.read(allocation_namespace, key, 256L, _ => true)
    is Ok(allocation_point) else {
    return
  }
  let request = @payload.publication_payload_record_request(record)
  let amount = @payload.publication_payload_request_max_bytes(request)
  guard staging.matches_payload(request) &&
    @payload.publication_payload_request_store_authority(request) == authority else {
    return
  }
  let allocation = match allocation_point {
    None => {
      guard observed_effect_retirement_generation(
          root,
          staging.directory(),
          is_directory=true,
        )
        is None else {
        return
      }
      None
    }
    Some(saved) => {
      guard @payload.admit_observed_publication_payload_allocation(
          request,
          authority,
          allocation_namespace,
          key,
          saved.revision,
          saved.body,
        )
        is Ok(_) &&
        @payload.admit_publication_payload_allocation(request, saved.body)
        is Ok(allocation) &&
        @payload.publication_payload_allocation_name(allocation) ==
        staging.directory() else {
        return
      }
      Some(allocation)
    }
  }
  let reservation = node_read_publication_reservation(
    node_content_write_as_read(rows),
    payload_namespace,
    key,
    None,
    (bytes, objects) => Some({ bytes, objects, }),
  )
  let reserved = match reservation {
    Some({ bytes, objects, }) => bytes == amount && objects == 1L
    None => false
  }
  let reclaimed = @payload.publication_payload_record_state(record) is Reclaimed
  guard (if reclaimed { reservation is None } else { reserved }) else { return }
  if @payload.publication_payload_record_ownership(record) is Some(_) {
    guard allocation is Some(area) &&
      @payload.publication_payload_allocation_ownership(area) is Some(_) else {
      return
    }
    remove_effect_retirement_files(
      files,
      root,
      record,
      allocation,
      strict_identity=true,
    )
  } else if !reclaim_unowned_node_result_payload(
      files,
      root,
      request,
      allocation,
      None,
      None,
    ) {
    // A stop before the ownership Write can leave an unproven physical
    // generation. Keep the exact staging row and charge and continue startup.
    return
  }
  let writer = rows.record_writer()
  if reservation is Some(_) {
    release_node_content_reservation(rows, key, amount)
  }
  if allocation_point is Some(saved) &&
    !writer.remove_exact(allocation_namespace, key, saved) {
    effect_retirement_files_pending()
  }
  if !writer.remove_exact(payload_namespace, key, payload) ||
    !writer.remove_exact(staging_namespace, key, point) {
    effect_retirement_files_pending()
  }
}

///|
/// Cold startup runs under the existing exclusive publisher owner. Read only
/// the staging namespace and reselect each row under its original Write.
#export_name("clientRecoverNodeResultStaging")
pub fn client_recover_node_result_staging(
  journal : @node_journal.Journal,
  authority : String,
  device : UInt64,
  inode : UInt64,
  with_files : (
    (NodeEffectRetirementFiles, NodeEffectRetirementDirectory) -> Unit,
  ) -> Unit,
  current : () -> Unit,
) -> Result[Unit, @node_journal.HostError] {
  fn read_page(after : String) {
    journal.read_snapshot(rows => {
      current()
      rows
      .record_reader()
      .keys_after(@payload.PUBLICATION_RESULT_STAGING_NAMESPACE, after, 64)
    })
  }
  let first = match read_page("") {
    Ok(page) => page
    Err(cause) => return Err(cause)
  }
  if first.is_empty() {
    return Ok(())
  }
  @node_journal.attempt(() => {
    with_files((files, root) => {
      let mut page = first
      while !page.is_empty() {
        for key in page {
          // Keep each physical cleanup and its reservation retirement in a
          // single transaction, using the same original directory loan.
          match
            journal.write(
              (rows, _) => {
                current()
                node_result_stage_reclaim(
                  rows, key, authority, device, inode, files, root,
                )
                current()
              },
              () => (),
            ) {
            Ok(_) => ()
            Err(cause) => {
              @node_journal.abort_write(cause)
              return
            }
          }
        }
        if page.length() < 64 {
          break
        }
        page = match read_page(page[page.length() - 1]) {
          Ok(next) => next
          Err(cause) => {
            @node_journal.abort_write(cause)
            return
          }
        }
      }
    })
  })
}
