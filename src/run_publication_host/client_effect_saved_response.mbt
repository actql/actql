///|
pub(all) enum ClientEffectResponseProtocol {
  HttpOriginal(String, Int32)
  FileOriginal(@publication.EffectFileOperationReceipt)
  StoreOriginal(@publication.EffectStoreOperationReceipt)
}

///|
pub type ClientEffectHttpSend[Cause] = async (@effect.EffectLedgerEntry) -> Result[
  @http.Receipt,
  @effect.EffectSendFailure[Cause],
] noraise

///|
pub const CLIENT_EFFECT_SAVED_RESPONSE_BYTES : Int32 = 1048576

///|
pub fn client_effect_receipt_wire_limits() -> @checkpoint.WireLimits {
  { max_wire_bytes: 65536, max_nodes: 4096, max_depth: 64, }
}

///|
/// HTTP response bodies are retained once within their original Run.
pub fn client_effect_http_response_key(
  scope : String,
  original : @effect.EffectResponseRecordMetadata,
) -> String {
  scope + "/" + original.body_sha256
}

///|
priv enum ClientEffectResponseBody {
  EffectFileResponseBody(String)
  EffectHttpResponseBody(String, @effect.EffectResponseRecordMetadata)
}

///|
fn select_client_effect_response_body(
  scope : String,
  dispatch : String,
  metadata : Bytes,
) -> ClientEffectResponseBody? {
  if !metadata.is_empty() && metadata[0] == 123 {
    return Some(EffectFileResponseBody(dispatch))
  }
  @effect.decode_effect_response_record_metadata(metadata).map(original => {
    EffectHttpResponseBody(
      client_effect_http_response_key(scope, original),
      original,
    )
  })
}

///|
fn ClientEffectResponseBody::key(self : Self) -> String {
  match self {
    EffectFileResponseBody(key) | EffectHttpResponseBody(key, _) => key
  }
}

///|
pub(all) struct ClientEffectJournalResponse {
  metadata : Bytes
  body : Bytes
  protocol : ClientEffectResponseProtocol
}

///|
priv struct ClientEffectResponseOriginal {
  metadata : Bytes
  selection : ClientEffectResponseBody
}

///|
fn[E] read_client_effect_response_original(
  scope : String,
  dispatch : String,
  response_limit : Int32,
  receipt_limits : @checkpoint.WireLimits,
  read : (String, String, Int64) -> Result[ClientJournalPhysicalRow?, E],
  invalid : E,
  check_orphan~ : Bool = true,
) -> Result[ClientEffectResponseOriginal?, E] {
  read(
    "client_effect_response_meta",
    dispatch,
    receipt_limits.max_wire_bytes.to_int64(),
  ).bind(value => {
    guard value is Some(meta) else {
      guard check_orphan else { return Ok(None) }
      // File responses have a dispatch-addressed body and cannot leave half
      // of that original pair behind.
      return read(
        "client_effect_response_bytes",
        dispatch,
        response_limit.to_int64(),
      ).bind(body => if body is None { Ok(None) } else { Err(invalid) })
    }
    guard meta.key == dispatch &&
      meta.revision == 0L &&
      select_client_effect_response_body(scope, dispatch, meta.body)
      is Some(selection) else {
      return Err(invalid)
    }
    Ok(Some({ metadata: meta.body, selection, }))
  })
}

///|
fn[E] ClientEffectResponseOriginal::read_body(
  self : Self,
  dispatch : String,
  response_limit : Int32,
  receipt_limits : @checkpoint.WireLimits,
  read : (String, String, Int64) -> Result[ClientJournalPhysicalRow?, E],
  invalid : E,
) -> Result[ClientEffectJournalResponse, E] {
  let key = self.selection.key()
  read("client_effect_response_bytes", key, response_limit.to_int64()).bind(value => {
    guard value is Some(raw) && raw.key == key && raw.revision == 0L else {
      return Err(invalid)
    }
    let protocol = match self.selection {
      EffectFileResponseBody(_) =>
        admit_client_effect_file_response(
          self.metadata,
          raw.body,
          dispatch,
          response_limit,
          receipt_limits,
        )
      EffectHttpResponseBody(_, original) =>
        if original.matches_body(raw.body, response_limit.to_int64()) {
          Some(HttpOriginal(original.credential_use_cid, original.status_code))
        } else {
          None
        }
    }
    guard protocol is Some(protocol) else { return Err(invalid) }
    Ok({ metadata: self.metadata, body: raw.body, protocol, })
  })
}

///|
pub fn[E] read_client_effect_saved_response(
  request : ClientRequestIdentity,
  dispatch : String,
  response_limit : Int32,
  receipt_limits : @checkpoint.WireLimits,
  read : (String, String, Int64) -> Result[ClientJournalPhysicalRow?, E],
  invalid : E,
) -> Result[ClientEffectJournalResponse?, E] {
  read_client_effect_response_original(
    client_request_scope_cid(request),
    dispatch,
    response_limit,
    receipt_limits,
    read,
    invalid,
  ).bind(original => {
    match original {
      None => Ok(None)
      Some(value) =>
        value
        .read_body(dispatch, response_limit, receipt_limits, read, invalid)
        .map(response => Some(response))
    }
  })
}

///|
/// Borrow response digests on one Read. The metadata still belongs to each
/// dispatch. A shared body is read and hashed once on the same snapshot.
pub fn[E] client_effect_response_witness_reader(
  request : ClientRequestIdentity,
  checkpoint : ClientCheckpointJournalRecord,
  response_limit : Int32,
  receipt_limits : @checkpoint.WireLimits,
  read : (String, String, Int64) -> Result[ClientJournalPhysicalRow?, E],
  invalid : E,
) -> (@effect.EffectLedgerEntry) -> Result[Bytes?, E] {
  client_effect_witness_response_reader(
    request,
    Some(checkpoint),
    response_limit,
    receipt_limits,
    read,
    invalid,
    None,
  )
}

///|
priv struct ClientEffectResponseSelection {
  dispatches : Map[String, ClientEffectJournalResponse?]
  bodies : Map[String, Bytes]
  allowed : Map[String, Bytes]
}

///|
fn[E] client_effect_witness_response_reader(
  request : ClientRequestIdentity,
  checkpoint : ClientCheckpointJournalRecord?,
  response_limit : Int32,
  receipt_limits : @checkpoint.WireLimits,
  read : (String, String, Int64) -> Result[ClientJournalPhysicalRow?, E],
  invalid : E,
  selected : ClientEffectResponseSelection?,
  direct_file~ : ((
    @effect.EffectLedgerEntry,
    @publication.EffectFileOperationReceipt,
  ) -> Bool)? = None,
) -> (@effect.EffectLedgerEntry) -> Result[Bytes?, E] {
  let scope = client_request_scope_cid(request)
  let observed : Set[String] = Set([])
  entry => {
    read_client_effect_response_original(
      scope,
      entry.cid,
      response_limit,
      receipt_limits,
      read,
      invalid,
    ).bind(value => {
      guard value is Some(original) else { return Ok(None) }
      let capture = match selected {
        Some(selection) if selection.dispatches.contains(entry.cid) =>
          Some(selection)
        _ => None
      }
      if capture is Some(selection) &&
        original.selection is EffectHttpResponseBody(_, _) {
        guard selection.allowed.get(entry.cid) == Some(original.metadata) else {
          return Err(invalid)
        }
      }
      if original.selection is EffectHttpResponseBody(key, metadata) &&
        observed.contains(key) {
        match capture {
          None => return Ok(Some(original.metadata))
          Some(selection) =>
            if selection.bodies.get(key) is Some(body) {
              selection.dispatches[entry.cid] = Some({
                metadata: original.metadata,
                body,
                protocol: HttpOriginal(
                  metadata.credential_use_cid,
                  metadata.status_code,
                ),
              })
              return Ok(Some(original.metadata))
            }
        }
      }
      original
      .read_body(entry.cid, response_limit, receipt_limits, read, invalid)
      .bind(response => {
        let valid = match (checkpoint, response.protocol) {
          (None, FileOriginal(saved)) =>
            direct_file is Some(confirm) && confirm(entry, saved)
          _ =>
            response.protocol.matches_original_dispatch(
              request, checkpoint, entry,
            )
        }
        guard valid else { return Err(invalid) }
        if original.selection is EffectHttpResponseBody(key, _) {
          observed.insert(key)
          if capture is Some(selection) {
            selection.bodies[key] = response.body
          }
        }
        if capture is Some(selection) {
          selection.dispatches[entry.cid] = Some(response)
        }
        Ok(Some(response.metadata))
      })
    })
  }
}

///|
fn admit_client_effect_file_response(
  metadata : Bytes,
  body : Bytes,
  dispatch_cid : String,
  max_response_bytes : Int32,
  receipt_limits : @checkpoint.WireLimits,
) -> ClientEffectResponseProtocol? {
  let wire = @utf8.decode(metadata) catch { _ => return None }
  if body.is_empty() &&
    @publication.admit_saved_effect_store_operation_receipt(
      wire,
      receipt_limits.max_wire_bytes,
      receipt_limits.max_nodes,
      receipt_limits.max_depth,
    )
    is Ok(saved) {
    return if saved.operation.dispatch_entry_cid == dispatch_cid {
      Some(StoreOriginal(saved))
    } else {
      None
    }
  }
  match
    @publication.admit_saved_effect_file_operation_receipt(
      wire,
      body,
      max_response_bytes,
      receipt_limits.max_wire_bytes,
      receipt_limits.max_nodes,
      receipt_limits.max_depth,
    ) {
    Ok(saved) if saved.operation.dispatch_entry_cid == dispatch_cid =>
      Some(FileOriginal(saved))
    _ => None
  }
}

///|
pub fn ClientEffectResponseProtocol::matches_original_dispatch(
  self : Self,
  request : ClientRequestIdentity,
  checkpoint : ClientCheckpointJournalRecord?,
  dispatch : @effect.EffectLedgerEntry,
) -> Bool {
  match self {
    HttpOriginal(_, _) => true
    StoreOriginal(saved) => {
      let operation = saved.operation
      checkpoint is Some(checkpoint) &&
      checkpoint.artifact.checkpoint.run_definition_cid() ==
      Some(operation.run_definition_cid) &&
      checkpoint.artifact.checkpoint.required_artifact_cid ==
      operation.effect_preview_cid &&
      checkpoint.resolution_cid == Some(operation.binding.resolution_cid) &&
      client_request_authority_scope_cid(request) ==
      operation.binding.authorization_context_cid &&
      dispatch.cid == operation.dispatch_entry_cid &&
      dispatch.canonical_request_cid == operation.canonical_request_cid
    }
    FileOriginal(saved) =>
      checkpoint is Some(checkpoint) &&
      saved.operation.effect_preview_cid ==
      checkpoint.artifact.checkpoint.required_artifact_cid &&
      saved.operation.dispatch_entry_cid == dispatch.cid &&
      saved.operation.canonical_request_cid == dispatch.canonical_request_cid &&
      saved.operation.authorization_context_cid ==
      client_request_authority_scope_cid(request) &&
      saved.operation.authority is FileResolution(resolution) &&
      checkpoint.resolution_cid == Some(resolution)
  }
}

///|
/// Bind the terminal row to the exact saved response and ordered Preview row.
pub fn ClientEffectJournalResponse::admit_terminal_receipt(
  self : Self,
  preview : @publication.EffectPreviewIdentity,
  member_index : Int32,
  row_index : Int32,
  dispatch_cid : String,
  receipt : @publication.PublicationContract,
  max_response_bytes : Int32,
  limits : @checkpoint.WireLimits,
) -> Result[Unit, @publication.EffectRowOutcomeIssue] {
  let wire = @publication.publication_contract_json(receipt)
  match self.protocol {
    HttpOriginal(credential_use, status) =>
      @publication.admit_effect_row_outcome_receipt(
        preview,
        member_index,
        row_index,
        dispatch_cid,
        credential_use,
        self.body,
        status,
        wire,
        max_response_bytes,
        limits.max_wire_bytes,
        limits.max_nodes,
        limits.max_depth,
      ).map(_ => ())
    FileOriginal(saved) =>
      @publication.admit_effect_row_outcome_receipt_from_file(
        preview,
        member_index,
        row_index,
        dispatch_cid,
        saved,
        wire,
        limits.max_wire_bytes,
        limits.max_nodes,
        limits.max_depth,
      ).map(_ => ())
    StoreOriginal(saved) =>
      @publication.issue_effect_row_outcome_receipt_from_store(
        preview,
        member_index,
        row_index,
        dispatch_cid,
        saved,
        limits.max_wire_bytes,
        limits.max_nodes,
        limits.max_depth,
      ).bind(expected => {
        if @publication.publication_contract_json(expected) == wire {
          Ok(())
        } else {
          Err(@publication.ForeignResponse)
        }
      })
  }
}

///|
pub fn admit_client_effect_outcome_receipt(
  entry : @effect.EffectLedgerEntry,
  body : Bytes,
  limits : @checkpoint.WireLimits,
) -> @publication.PublicationContract? {
  let wire = @utf8.decode(body) catch { _ => return None }
  let terminal = match entry.state {
    @effect.Applied => "applied"
    @effect.Accepted => "accepted"
    @effect.Failed => "failed"
    _ => return None
  }
  match
    @publication.admit_publication_contract(
      "effect_row_outcome_receipt",
      wire,
      limits.max_wire_bytes,
      limits.max_nodes,
      limits.max_depth,
    ) {
    Ok(receipt) if Some(@publication.publication_contract_identity(receipt)) ==
      entry.outcome_receipt_cid &&
      @publication.effect_row_outcome_receipt_terminal_state(receipt) ==
      Some(terminal) => Some(receipt)
    _ => None
  }
}

///|
/// The physical send follows the returned original Write. An oversized reply
/// proves the attempt may have been sent, so its existing Unknown is recorded
/// without holding the reply or obtaining a second send ticket.
pub async fn[Ticket, Retained, Cause, Observed, Recorded, Issue] drive_client_effect_http_once(
  acquire : async () -> Result[@effect.EffectSendClaim[Ticket, Retained], Issue] noraise,
  dispatch : (Ticket) -> @effect.EffectLedgerEntry,
  send : ClientEffectHttpSend[Cause],
  maximum_response_bytes : Int32,
  capacity : Issue,
  record_response : async (Ticket, @http.Receipt) -> Result[Recorded, Issue] noraise,
  record_unsent : (Ticket, Cause) -> Recorded,
  record_unknown : async (Ticket) -> Result[Observed, Issue] noraise,
  uncertain : (Observed, @http.HttpBodyReadIssue[Cause]) -> Recorded,
) -> Result[@effect.EffectSendClaim[Recorded, Retained], Issue] {
  if maximum_response_bytes < 1 ||
    maximum_response_bytes > CLIENT_EFFECT_SAVED_RESPONSE_BYTES {
    return Err(capacity)
  }
  @effect.send_effect_once_after_write(
    acquire,
    ticket => send(dispatch(ticket)),
    (ticket, reply) => {
      if reply.response.body.length() > maximum_response_bytes {
        record_unknown(ticket).map(original => {
          uncertain(original, @http.BodyByteLimit)
        })
      } else {
        record_response(ticket, reply)
      }
    },
    (ticket, cause) => Ok(record_unsent(ticket, cause)),
    (ticket, cause) => {
      record_unknown(ticket).map(original => {
        uncertain(original, @http.BodyTransport(cause))
      })
    },
  )
}
