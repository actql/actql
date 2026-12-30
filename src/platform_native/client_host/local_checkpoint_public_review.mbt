///|
/// Read a permitted original Checkpoint review by Checkpoint CID.
pub fn NativeLocalJournalCapture::read_checkpoint_public_review_in_original_read(
  self : Self,
  authority : NativeLocalPolicyAuthority,
  namespace_id : String,
  checkpoint_cid : String,
  store : @publication_store.Store,
  requested_bytes : Int32,
  now : Double,
) -> Result[String, String] {
  guard requested_bytes > 0 &&
    @publication.valid_contract_cid(checkpoint_cid) &&
    @values.epoch_milliseconds_timestamp(now.to_int64()) is Some(at) &&
    authority.belongs_to_original_checkpoint_read(self) else {
    return Err("CheckpointReviewDenied")
  }
  let effect_reader = self.effect_review_reader_selected(authority)
  let model_limit = match self.select_model_public_review_limit(authority) {
    Ok(limit) => limit
    Err(issue) => return checkpoint_public_review_response(Err(issue))
  }
  guard model_limit is Some(_) || effect_reader else {
    return Err("CheckpointReviewDenied")
  }
  let observed = self.with_checkpoint_original_read(
    authority,
    namespace_id,
    store,
    (queries, read, binding, key, current) => {
      match
        self.read_expired_public_review_in_snapshot(
          authority,
          namespace_id,
          checkpoint_cid,
          binding,
          at,
          current,
          queries,
          model_allowed=model_limit is Some(_),
          effect_allowed=effect_reader,
        ) {
        Ok(true) => return Ok(Err("CheckpointReviewUnavailable"))
        Ok(false) => ()
        Err(issue) => return Err(issue)
      }
      let (id, bytes) = match
        self.read_checkpoint_review_location_in_snapshot(
          checkpoint_cid, queries, read, key,
        ) {
        Ok(Some(value)) => value
        Ok(None) => return Err(AuthorizationDenied)
        Err(issue) => return Err(issue)
      }
      let original = match
        self.read_scoped_checkpoint_public_review_original(
          authority.host,
          queries,
          namespace_id,
          authority.run_read_scope(),
          binding,
          id,
          retain_output=true,
        ) {
        Ok(Some(value)) => value
        Ok(None) => return Err(AuthorizationDenied)
        Err(issue) => return Err(issue)
      }
      match original {
        @host.PreparationReview(saved) if effect_reader =>
          self.read_preparation_review_in_snapshot(
            authority,
            namespace_id,
            checkpoint_cid,
            requested_bytes.min(@publication.EvidenceLeaf.limit()),
            at,
            current,
            queries,
            read,
            key,
            saved,
            bytes,
          )
        @host.ModelReview(waiting) if model_limit is Some(limit) =>
          self.read_model_review_in_snapshot(
            authority,
            checkpoint_cid,
            requested_bytes.min(limit),
            at,
            current,
            queries,
            read,
            key,
            waiting,
            bytes,
          )
        @host.ClosedModelReview(closed) if model_limit is Some(_) &&
          closed.checkpoint.artifact.checkpoint_cid == checkpoint_cid =>
          Err(CustodyLost)
        @host.EffectReview(effect)
        | @host.TargetReadReview(effect)
        | @host.SourceReadReview(effect) if effect_reader =>
          self.read_effect_review_in_snapshot(
            authority,
            checkpoint_cid,
            requested_bytes.min(@publication.EvidenceLeaf.limit()),
            at,
            current,
            queries,
            effect,
            bytes,
          )
        _ => Err(AuthorizationDenied)
      }
    },
  )
  checkpoint_public_review_response(observed)
}

///|
fn NativeLocalJournalCapture::read_expired_public_review_in_snapshot(
  self : Self,
  authority : NativeLocalPolicyAuthority,
  namespace_id : String,
  checkpoint_cid : String,
  binding : String,
  at : String,
  current : () -> Bool,
  queries : NativeLocalJournalReadQueries,
  model_allowed~ : Bool,
  effect_allowed~ : Bool,
) -> Result[Bool, NativeClientRunJournalIssue] {
  let access = queries.access()
  let marker = match
    (access.read_bounded)(
      @checkpoint.EXPIRED_CHECKPOINT_REVIEW_NAMESPACE,
      checkpoint_cid,
      520L,
    ) {
    Ok(value) => value
    Err(@sqlite.NotFound) => return Ok(false)
    Err(issue) => return Err(Physical(issue))
  }
  guard marker.revision == 0L &&
    @checkpoint.admit_expired_checkpoint_review_marker_id(marker.body)
    is Some(id) else {
    return Err(CustodyLost)
  }
  let host = authority.host
  self
  .read_scoped_checkpoint_public_review_original(
    host,
    queries,
    namespace_id,
    authority.run_read_scope(),
    binding,
    id,
    retain_output=false,
    expired_review_marker=Some(artifact => {
      artifact.checkpoint_cid == checkpoint_cid &&
      artifact.checkpoint.checkpoint_id == id
    }),
  )
  .bind(original => {
    let (request, checkpoint) = match original {
      Some(@host.ClosedModelReview(closed)) if model_allowed =>
        (closed.request, closed.checkpoint)
      Some(@host.EffectReview(@host.ClosedEffect(closed)))
      | Some(@host.TargetReadReview(@host.ClosedEffect(closed)))
      | Some(@host.SourceReadReview(@host.ClosedEffect(closed))) if effect_allowed =>
        (closed.request, closed.checkpoint)
      _ => return Err(AuthorizationDenied)
    }
    let artifact = checkpoint.artifact
    guard artifact.checkpoint_cid == checkpoint_cid &&
      artifact.checkpoint.checkpoint_id == id &&
      current() &&
      authority.current_for_checkpoint_review(
        host.journal,
        request,
        artifact.checkpoint.kind,
      ) else {
      return Err(AuthorizationDenied)
    }
    guard checkpoint.resolution_cid is None &&
      @checkpoint.checkpoint_expired_at(artifact, checkpoint.updated_at) ==
      Ok(true) &&
      @checkpoint.checkpoint_expired_at(artifact, at) == Ok(true) else {
      return Err(CustodyLost)
    }
    Ok(true)
  })
}

///|
/// Borrow the current scoped Journal and its Store together. The caller
/// selects the installed disclosure policy before entering this Read.
fn[T] NativeLocalJournalCapture::with_checkpoint_original_read(
  self : Self,
  authority : NativeLocalPolicyAuthority,
  namespace_id : String,
  store : @publication_store.Store,
  observe : (
    NativeLocalJournalReadQueries,
    @publication_store.NativePublicationRead,
    String,
    Bytes,
    () -> Bool,
  ) -> Result[T, NativeClientRunJournalIssue],
) -> Result[T, NativeLocalAdoptionIssue] {
  let check_current = fn() -> Result[Unit, NativeLocalAdoptionIssue] {
    guard authority.belongs_to_original_checkpoint_read(self) else {
      return Err(Journal(AuthorizationDenied))
    }
    self.check_current_in_original_read()
  }
  let current = () => check_current() is Ok(_)
  self.with_original_journal_queries((host, queries) => {
    let operations = queries.operation_access()
    let access = operations.reads
    queries.with_original_journal_snapshot(access, () => {
      if check_current() is Err(issue) {
        return Err(issue)
      }
      let result = prepare_saved_model_store_binding(
        store,
        namespace_id,
        access,
        queries.original.read,
      ).bind(binding => {
        self
        .read_saved_model_evidence_key(host, access)
        .bind(key => {
          operations.publication_read
          .with_read(store, read => {
            match observe(queries, read, binding.0, key, current) {
              Err(PublicationObservation(issue)) => Err(issue)
              outcome => Ok(outcome)
            }
          })
          .map_err(issue => PublicationObservation(issue))
          .bind(outcome => outcome)
        })
      })
      result
      .map_err(issue => NativeLocalAdoptionIssue::Journal(issue))
      .bind(value => check_current().map(_ => value))
    })
  })
}

///|
fn checkpoint_public_review_response(
  observed : Result[Result[String, String], NativeLocalAdoptionIssue],
) -> Result[String, String] {
  match observed {
    Ok(result) => result
    Err(Journal(AuthorizationDenied)) => Err("CheckpointReviewDenied")
    Err(_) => Err("CheckpointReviewUnavailable")
  }
}

///|
fn NativeLocalJournalCapture::read_scoped_checkpoint_public_review_original(
  self : Self,
  host : NativeLocalHostConnection,
  queries : NativeLocalJournalReadQueries,
  namespace_id : String,
  scope : String,
  binding : String,
  id : String,
  retain_output~ : Bool,
  expired_review_marker~ : ((@checkpoint.SealedCheckpoint) -> Bool)? = None,
) -> Result[@host.ClientCheckpointReviewOriginal?, NativeClientRunJournalIssue] {
  let reads = Some(queries.access())
  let raw = (table, key) => {
    client_journal_read(host.database, table, key, reads~)
  }
  let locator = match
    raw(
      "client_checkpoint_id_index",
      @host.client_checkpoint_locator_key(scope, id),
    ) {
    Ok(Some(value)) => value
    Ok(None) => return Err(AuthorizationDenied)
    Err(issue) => return Err(issue)
  }
  self.read_checkpoint_at_locator(
    host,
    queries,
    namespace_id,
    scope,
    binding,
    locator,
    retain_output~,
    expired_review_marker~,
  )
}

///|
fn NativeLocalJournalCapture::read_checkpoint_at_locator(
  self : Self,
  host : NativeLocalHostConnection,
  queries : NativeLocalJournalReadQueries,
  namespace_id : String,
  scope : String,
  binding : String,
  locator : @host.ClientJournalPhysicalRow,
  retain_output~ : Bool,
  expired_review_marker~ : ((@checkpoint.SealedCheckpoint) -> Bool)? = None,
) -> Result[@host.ClientCheckpointReviewOriginal?, NativeClientRunJournalIssue] {
  let reads = Some(queries.access())
  let raw = (table, key) => {
    client_journal_read(host.database, table, key, reads~)
  }
  @host.read_client_checkpoint_review_original(
    namespace_id,
    scope,
    binding,
    locator,
    raw,
    row => read_native_model_checkpoint_run(host.database, row, reads),
    NativeClientRunJournalIssue::CustodyLost,
    (bytes, nodes, depth) => {
      self
      .prepare_model_entry_construction(
        Some(bytes),
        nodes~,
        depth~,
        retain_output~,
      )
      .map_err(_ => NativeClientRunJournalIssue::CapacityExceeded)
    },
    size => queries.fund_read_metadata(size, size),
    before_submission=submitted_decode_construction(host.database, reads),
    expired_review_marker~,
  )
}

///|
fn NativeLocalJournalCapture::fund_checkpoint_public_review_wire(
  self : Self,
  queries : NativeLocalJournalReadQueries,
  byte_length : Int32,
  retain_output~ : Bool,
) -> Result[Int32, NativeClientRunJournalIssue] {
  let wire_bytes = 4 * ((byte_length + 2) / 3) + 256
  let buffers = 4L * wire_bytes.to_int64() + byte_length.to_int64()
  queries
  .fund_read_metadata(buffers, buffers)
  .bind(_ => {
    self
    .prepare_model_entry_construction(
      Some(wire_bytes),
      nodes=16,
      depth=2,
      retain_output~,
    )
    .map(_ => wire_bytes)
    .map_err(_ => CapacityExceeded)
  })
}

///|
/// Emit only a projection already authenticated against the selected
/// Checkpoint by its owning Model or Effect proof.
fn checkpoint_public_review_wire(
  checkpoint_cid : String,
  artifact_cid : String,
  bytes : BytesView,
  wire_bytes : Int32,
) -> Result[Result[String, String], NativeClientRunJournalIssue] {
  try {
    let writer = @encode.writer(wire_bytes, 16, 2)
    @encode.begin_object(writer)
    @encode.key(writer, "artifactCid")
    @encode.string_value(writer, artifact_cid)
    @encode.key(writer, "byteLength")
    @encode.number_value(writer, bytes.length().to_double())
    @encode.key(writer, "checkpointCid")
    @encode.string_value(writer, checkpoint_cid)
    @encode.key(writer, "contentBase64")
    @encode.string_value(writer, @values.encode_canonical_base64(bytes))
    @encode.key(writer, "kind")
    @encode.string_value(writer, "review")
    @encode.end_object(writer)
    Ok(Ok(@encode.finish(writer)))
  } catch {
    _ => Err(CapacityExceeded)
  }
}
