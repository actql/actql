///|
/// Lend the original Model Checkpoint and its matched Run/Submission to a
/// read-only consumer. The caller uses this Read for the fixed input too
/// and returns it before applying any answer or claim plan. Borrow the
/// existing Content key before entering the Store Read within this callback.
fn[T] NativeLocalJournalCapture::with_model_checkpoint_original_in_original_read(
  self : Self,
  selected : NativeLocalCheckpointSelection,
  principal : String,
  connection : String,
  namespace_id : String,
  store : @publication_store.Store,
  fund : (Int32, Int32, Int32) -> Result[Unit, NativeClientRunJournalIssue],
  fund_task_read : (Int64) -> Result[Unit, NativeClientRunJournalIssue],
  consume : (
    @host.ClientCheckpointReviewOriginal,
    NativeLocalJournalReadQueries,
    () -> Bool,
    () -> Result[Bytes, NativeClientRunJournalIssue],
  ) -> Result[T, NativeClientRunJournalIssue],
  missing_review~ : T? = None,
) -> Result[T, NativeLocalAdoptionIssue] {
  guard selected.checkpoint_kind() == @checkpoint.ModelInvocation else {
    return Err(Journal(ForeignRun))
  }
  self.with_original_journal_queries((host, queries) => {
    let material = match
      self.current_original_adoption_material(host, queries) {
      Ok(value) => value
      Err(issue) => return Err(issue)
    }
    let request = selected.request()
    let scope = @host.client_request_authority_scope_cid(request)
    let scope_failure : Ref[NativeLocalAdoptionIssue?] = Ref(None)
    let current = () => {
      match
        self.original_run_operation_allowed(
          host, material, principal, connection, scope, "read",
        ) {
        Ok(value) => value
        Err(issue) => {
          if scope_failure.val is None {
            scope_failure.val = Some(issue)
          }
          false
        }
      }
    }
    let access = queries.access()
    let reads = Some(access)
    match host.journal.check_transaction_context(reads~) {
      Ok(_) => ()
      Err(issue) => return Err(Journal(issue))
    }
    let outcome = queries.with_original_journal_snapshot(access, () => {
      let read_original = fn() -> Result[T, NativeClientRunJournalIssue] {
        if !current() {
          return Err(AuthorizationDenied)
        }
        let binding = match
          prepare_saved_model_store_binding(
            store,
            namespace_id,
            access,
            queries.original.read,
          ) {
          Ok((value, _)) => value
          Err(issue) => return Err(issue)
        }
        let read = (table, key) => {
          client_journal_read(host.database, table, key, reads~)
        }
        let key = @host.client_checkpoint_locator_key(
          scope,
          selected.checkpoint_id(),
        )
        let locator = match read("client_checkpoint_id_index", key) {
          Ok(Some(value)) => value
          Ok(None) => return Err(CustodyLost)
          Err(issue) => return Err(issue)
        }
        let result = @host.read_client_checkpoint_review_original(
          namespace_id,
          scope,
          binding,
          locator,
          read,
          row => read_native_model_checkpoint_run(host.database, row, reads),
          NativeClientRunJournalIssue::CustodyLost,
          fund,
          fund_task_read,
          before_submission=submitted_decode_construction(host.database, reads),
        ).bind(original => {
          guard original is Some(original) else {
            return match missing_review {
              Some(value) => Ok(value)
              None => Err(CustodyLost)
            }
          }
          let (actual_request, checkpoint) = match original {
            @host.ModelReview(waiting) => {
              guard waiting.submission.record.reference.wire ==
                selected.reference().wire else {
                return Err(CustodyLost)
              }
              match
                host.journal.verify_submission_locked(
                  host.epoch,
                  selected.reference(),
                  scope,
                  true,
                  reads~,
                ) {
                Ok(_) => ()
                Err(issue) => return Err(issue)
              }
              (waiting.run.request, waiting.checkpoint)
            }
            @host.ClosedModelReview(closed) => {
              match
                host.journal.run_reference_original_locked(
                  host.epoch,
                  selected.reference(),
                  scope,
                  reads~,
                ) {
                Ok(Some((_, admitted_request, definition))) => {
                  guard @host.client_request_identity_relation(
                      request, admitted_request,
                    ) ==
                    @host.SameRequest &&
                    @publication.publication_contract_identity(definition) ==
                    selected.run_definition_cid() else {
                    return Err(CustodyLost)
                  }
                }
                Ok(None) => return Err(CustodyLost)
                Err(issue) => return Err(issue)
              }
              (closed.request, closed.checkpoint)
            }
            _ => return Err(CustodyLost)
          }
          guard @host.client_request_identity_relation(request, actual_request) ==
            @host.SameRequest &&
            checkpoint.artifact.checkpoint_cid == selected.checkpoint_cid() &&
            checkpoint.artifact.checkpoint.run_definition_cid() ==
            Some(selected.run_definition_cid()) else {
            return Err(CustodyLost)
          }
          if !current() {
            return Err(AuthorizationDenied)
          }
          let read_key : () -> Result[Bytes, NativeClientRunJournalIssue] = () => {
            if !current() {
              return Err(AuthorizationDenied)
            }
            self.read_saved_model_evidence_key(host, access)
          }
          consume(original, queries, current, read_key)
        })
        if !current() {
          return Err(AuthorizationDenied)
        }
        result
      }
      read_original().map_err(issue => Journal(issue))
    })
    match scope_failure.val {
      Some(issue) => Err(issue)
      None => outcome
    }
  })
}

///|
fn read_native_model_checkpoint_run(
  database : @sqlite.Database,
  row : @host.ClientJournalPhysicalRow,
  reads : NativeClientJournalReadAccess?,
) -> Result[
  (@host.ClientRunJournalEncoding, String?, String?, Bool),
  NativeClientRunJournalIssue,
] {
  match
    @host.decode_native_client_run_journal_row_with_checkpoint_companion(
      row.body,
      None,
      before_construction=run_decode_construction(database, reads),
    ) {
    Ok((run, policy, observation, compact, None)) =>
      Ok((run, policy, observation, compact))
    _ => Err(CustodyLost)
  }
}

///|
/// Open the public review from the same original Journal snapshot as its
/// Checkpoint and continuation. The installed review readers govern disclosure.
pub fn NativeLocalJournalCapture::read_model_checkpoint_public_review_in_original_read(
  self : Self,
  principal : String,
  connection : String,
  namespace_id : String,
  checkpoint_cid : String,
  store : @publication_store.Store,
  requested_bytes : Int32,
  now : Double,
) -> Result[String, String] {
  guard requested_bytes > 0 &&
    @values.epoch_milliseconds_timestamp(now.to_int64()) is Some(at) else {
    return Err("CheckpointReviewDenied")
  }
  guard self.adopted_sdk_model_authorization_in_original_read()
    is Ok(Some((settings, authorization))) &&
    settings.principal == principal &&
    settings.connection == connection &&
    authorization.selection.review_readers.contains(principal) else {
    return Err("CheckpointReviewDenied")
  }
  let limits = authorization.selection.limits
  let maximum = requested_bytes.min(limits.max_review_bytes())
  let fund = (bytes, nodes, depth) => {
    self.prepare_model_entry_construction(Some(bytes), nodes~, depth~) is Ok(_)
  }
  let fund_read = (bytes : Int64) => {
    self.fund_saved_result_read_metadata(bytes, bytes)
  }
  let observed = self.with_original_journal_queries((host, queries) => {
    let material = match
      self.current_original_adoption_material(host, queries) {
      Ok(value) => value
      Err(issue) => return Err(issue)
    }
    let scope = match
      self.operation_scope(host, material, principal, connection) {
      Ok(value) => value
      Err(issue) => return Err(issue)
    }
    let current = () => {
      self.original_run_operation_allowed(
        host, material, principal, connection, scope, "read",
      )
      is Ok(true)
    }
    let access = queries.access()
    let operations = queries.operation_access()
    let reads = Some(access)
    queries.with_original_journal_snapshot(access, () => {
      if !current() {
        return Err(Journal(AuthorizationDenied))
      }
      let reply = prepare_saved_model_store_binding(
        store,
        namespace_id,
        access,
        queries.original.read,
      ).bind(binding => {
        self
        .read_saved_model_evidence_key(host, access)
        .bind(key => {
          with_saved_model_read(store, operations.publication_read, read => {
            let (id, review_parts) = match
              read.read_checkpoint_review_holding(
                checkpoint_cid,
                self.crypto,
                key,
                fund_read,
              ) {
              Ok(body) => {
                guard @host.client_checkpoint_review_parts(body)
                  is Some((id, bytes)) else {
                  return Err(CustodyLost)
                }
                (id, Some(bytes))
              }
              Err(Database(@sqlite.NotFound)) => {
                guard (access.read_bounded)(
                    @checkpoint.EXPIRED_CHECKPOINT_REVIEW_NAMESPACE,
                    checkpoint_cid,
                    520L,
                  )
                  is Ok(marker) &&
                  marker.revision == 0L &&
                  @checkpoint.admit_expired_checkpoint_review_marker_id(
                    marker.body,
                  )
                  is Some(id) else {
                  return Err(AuthorizationDenied)
                }
                (id, None)
              }
              Err(issue) => return Err(PublicationObservation(issue))
            }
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
            let original = @host.read_client_checkpoint_review_original(
              namespace_id,
              scope,
              binding.0,
              locator,
              raw,
              row => read_native_model_checkpoint_run(host.database, row, reads),
              NativeClientRunJournalIssue::CustodyLost,
              (bytes, nodes, depth) => {
                if fund(bytes, nodes, depth) {
                  Ok(())
                } else {
                  Err(CapacityExceeded)
                }
              },
              size => {
                if fund_read(size) {
                  Ok(())
                } else {
                  Err(CapacityExceeded)
                }
              },
              before_submission=submitted_decode_construction(
                host.database,
                reads,
              ),
            )
            let artifact = match original {
              Ok(Some(@host.ModelReview(waiting))) =>
                waiting.checkpoint.artifact
              Ok(Some(@host.ClosedModelReview(closed))) if closed.checkpoint.artifact.checkpoint_cid ==
                checkpoint_cid &&
                (
                  review_parts is Some(_) ||
                  (
                    closed.checkpoint.resolution_cid is None &&
                    @checkpoint.checkpoint_expired_at(
                      closed.checkpoint.artifact,
                      closed.checkpoint.updated_at,
                    ) ==
                    Ok(true)
                  )
                ) => return Err(CustodyLost)
              Ok(_) => return Err(AuthorizationDenied)
              Err(issue) => return Err(issue)
            }
            guard artifact.checkpoint_cid == checkpoint_cid &&
              current() &&
              review_parts is Some(bytes) else {
              return Err(AuthorizationDenied)
            }
            if bytes.length() > maximum {
              return Ok(Err("CheckpointReviewTooLarge"))
            }
            read
            .read_model_checkpoint_continuation(
              artifact,
              self.crypto,
              key,
              fund_read,
            )
            .map_err(issue => PublicationObservation(issue))
            .bind(continuation => {
              let extent = bytes.length()
              let wire_bytes = 4 * ((extent + 2) / 3) + 256
              guard fund_read(4L * wire_bytes.to_int64() + extent.to_int64()) &&
                fund(wire_bytes, 16, 2) &&
                @host.admit_client_model_review_continuation(
                  artifact,
                  continuation,
                  self.max_snapshot_bytes
                  .min(@publication.EvidenceLeaf.limit().to_int64())
                  .to_int(),
                  fund,
                  at,
                  current,
                )
                is Ok(selected) &&
                selected.confirm_public_review(
                  bytes.to_owned(),
                  maximum,
                  fund,
                  at,
                  current,
                )
                is Ok(artifact_cid) else {
                return Err(CustodyLost)
              }
              try {
                let writer = @encode.writer(wire_bytes, 16, 2)
                @encode.begin_object(writer)
                @encode.key(writer, "artifactCid")
                @encode.string_value(writer, artifact_cid)
                @encode.key(writer, "byteLength")
                @encode.number_value(writer, extent.to_double())
                @encode.key(writer, "checkpointCid")
                @encode.string_value(writer, checkpoint_cid)
                @encode.key(writer, "contentBase64")
                @encode.string_value(
                  writer,
                  @values.encode_canonical_base64(bytes),
                )
                @encode.key(writer, "kind")
                @encode.string_value(writer, "review")
                @encode.end_object(writer)
                Ok(Ok(@encode.finish(writer)))
              } catch {
                _ => Err(CapacityExceeded)
              }
            })
          })
        })
      })
      if !current() {
        return Err(Journal(AuthorizationDenied))
      }
      reply.map_err(issue => Journal(issue))
    })
  })
  match observed {
    Ok(result) => result
    Err(Journal(AuthorizationDenied)) => Err("CheckpointReviewDenied")
    Err(_) => Err("CheckpointReviewUnavailable")
  }
}
