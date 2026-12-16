///|
const PUBLICATION_INDEX_KEY_BYTES : Int32 = 64

///|
pub(all) struct NodePublicationRetirementPage {
  run_definitions : FixedArray[String]
  next : String?
}

///|
/// Discover a single page of committed public heads with the existing Journal
/// index. A locator is never itself physical retirement permission.
#export_name("clientReadNodePublicationRetirementPage")
pub fn client_read_node_publication_retirement_page(
  journal : @node_journal.Journal,
  namespace_id : String,
  authority_scope_cid : String,
  after : String,
  fund_body : (Int64) -> Bool,
  current : () -> Unit,
) -> Result[NodePublicationRetirementPage, @node_journal.HostError] {
  let pending = node_publication_coded_error("PublicationStoreCleanupPending")
  guard !namespace_id.is_empty() &&
    @publication.valid_contract_cid(authority_scope_cid) &&
    after.length() <= PUBLICATION_INDEX_KEY_BYTES &&
    @utf8.encode(after).length() <= PUBLICATION_INDEX_KEY_BYTES else {
    return Err(pending)
  }
  let namespace_name = @publication.PUBLICATION_STORE_INDEX_NAMESPACE
  let limits = node_committed_result_limits()
  journal
  .read_snapshot(rows => {
    current()
    let loan = rows.record_reader()
    let keys = loan.keys_after(
      namespace_name,
      after,
      NODE_RESULT_RECOVERY_PAGE,
      max_key_bytes=PUBLICATION_INDEX_KEY_BYTES,
    )
    let definitions : Array[String] = []
    for key in keys {
      if key.is_empty() {
        // The bounded scan cannot express a continuation at an oversized key.
        return Err(pending)
      }
      if !@publication.valid_contract_cid("sha256:" + key) {
        continue
      }
      let header = match loan.observe(namespace_name, key) {
        Ok(Some(header)) if header.revision == 0L &&
          header.body_bytes > 0L &&
          header.body_bytes <= limits.wire_bytes.to_int64() => header
        Ok(_) => continue
        Err(cause) =>
          return Err(
            node_selected_publication_error(Storage(ReadRefused(cause))),
          )
      }
      let body = match
        loan.read_slice(
          namespace_name,
          key,
          header,
          0,
          header.body_bytes.to_int(),
          fund_body,
        ) {
        Ok(body) => body
        Err(cause) =>
          return Err(
            node_selected_publication_error(Storage(ReadRefused(cause))),
          )
      }
      if @publication.decode_committed_publication_head(
          body,
          limits,
          effect_audit=true,
        )
        is Ok(head) &&
        head.maintenance_run_definition(
          key, namespace_id, authority_scope_cid, limits,
        )
        is Some(definition) {
        definitions.push(definition)
      }
    }
    current()
    let next = if keys.length() == NODE_RESULT_RECOVERY_PAGE {
      Some(keys[keys.length() - 1])
    } else {
      None
    }
    Ok({ run_definitions: FixedArray::from_array(definitions), next, })
  })
  .bind(result => result)
}

///|
/// Reclaim a published generation only after the Store that admitted its
/// original Result has returned any active delivery of that generation.
fn reclaim_node_expired_result_payload(
  journal : @node_journal.Journal,
  original : @publication_host.ClientCommittedResultRead,
  observed_at : String,
  fund_body : (Int64) -> Bool,
  idle : (String) -> Bool,
  current : () -> Unit,
  files : NodeEffectRetirementFiles,
  root : NodeEffectRetirementDirectory,
) -> Result[Bool, @node_journal.HostError] {
  let selected = original.selected.selected()
  match selected.payload_deletion_due(observed_at) {
    Ok(false) => Ok(false)
    Err(_) =>
      Err(node_publication_coded_error("PublicationStoreCleanupPending"))
    Ok(true) =>
      reclaim_selected_node_result_payload(
        journal,
        original.head,
        original.record,
        original.publication_attempt_cid,
        selected.material(),
        fund_body,
        idle,
        current,
        files,
        root,
      )
  }
}

///|
fn reclaim_selected_node_result_payload(
  journal : @node_journal.Journal,
  head : @publication_host.ClientJournalPhysicalExactRow,
  result : @publication_host.ClientJournalPhysicalExactRow,
  attempt : String,
  material : @publication.CommittedResultRead,
  fund_body : (Int64) -> Bool,
  idle : (String) -> Bool,
  current : () -> Unit,
  files : NodeEffectRetirementFiles,
  root : NodeEffectRetirementDirectory,
) -> Result[Bool, @node_journal.HostError] {
  let pending = node_publication_coded_error("PublicationStoreCleanupPending")
  let key = material.material_generation_cid
  let staging_namespace = @payload.PUBLICATION_RESULT_STAGING_NAMESPACE
  let payload_namespace = @payload.PUBLICATION_PAYLOAD_NAMESPACE
  let allocation_namespace = @payload.publication_payload_allocation_namespace()
  guard head.namespace_name == @publication.PUBLICATION_STORE_INDEX_NAMESPACE &&
    result.namespace_name == @publication.COMMITTED_RESULT_RECORD_NAMESPACE else {
    return Err(pending)
  }
  fn can_reclaim(loan : @node_sqlite.SqliteRecordLoan) -> Bool {
    idle(key) &&
    loan.matches(staging_namespace, key, None) &&
    loan.matches(NODE_EFFECT_CUSTODY_NAMESPACE, key, None) &&
    loan.matches(
      NODE_EFFECT_CUSTODY_NAMESPACE,
      @publication.effect_source_custody_share_index_key(key),
      None,
    )
  }
  fn inspect(rows : @node_journal.ReadRows) {
    current()
    let loan = rows.record_reader()
    if !idle(key) {
      return Ok(None)
    }
    let read = client_bind_node_publication_read(loan, fund_body, None)
    guard read.point(payload_namespace, key, 65536L) is Ok(Some(payload)) &&
      @payload.admit_observed_publication_payload_record(
        key,
        payload.revision,
        payload.body,
      )
      is Ok(durable) &&
      @payload.restore_durable_publication_payload_record(durable) is Ok(record) &&
      @publication_host.committed_result_matches_payload_original(
        material, attempt, record,
      ) else {
      return Err(pending)
    }
    if @payload.publication_payload_record_state(record) is Reclaimed {
      return Ok(None)
    }
    // Node consumes the unpublished staging row in the publication Write.
    // A remaining row cannot authorize retirement of a published generation.
    guard can_reclaim(loan) &&
      @payload.publication_payload_record_ownership(record) is Some(_) &&
      read.point(allocation_namespace, key, 256L) is Ok(Some(allocation)) else {
      return Err(pending)
    }
    let request = @payload.publication_payload_record_request(record)
    let amount = @payload.publication_payload_request_max_bytes(request)
    guard node_read_publication_reservation(
        rows,
        payload_namespace,
        key,
        None,
        (bytes, objects) => Some({ bytes, objects, }),
      )
      is Some(reserved) &&
      reserved.bytes == amount &&
      reserved.objects == 1L else {
      return Err(pending)
    }
    guard @payload.admit_observed_publication_payload_allocation(
        request,
        material.store_authority_cid,
        allocation_namespace,
        key,
        allocation.revision,
        allocation.body,
      )
      is Ok(_) &&
      @payload.admit_publication_payload_allocation(request, allocation.body)
      is Ok(area) &&
      @payload.publication_payload_allocation_ownership(area) is Some(_) else {
      return Err(pending)
    }
    let selection : NodeEffectSourceReclamation = {
      custody: None,
      payload,
      allocation: Some(allocation),
      record,
      peers: [head, result],
    }
    Ok(Some((selection, area)))
  }
  journal
  .read_snapshot(inspect)
  .bind(result => result)
  .bind(candidate => {
    guard candidate is Some((selection, area)) else { return Ok(false) }
    reclaim_node_effect_source_last_holding(
      journal,
      selection,
      can_reclaim,
      current,
      reclaiming => {
        if !idle(key) {
          @node_journal.abort_write(pending)
          return
        }
        remove_effect_retirement_files(
          files,
          root,
          reclaiming.record,
          Some(area),
          strict_identity=true,
        )
      },
    ).map(_ => true)
  })
}
