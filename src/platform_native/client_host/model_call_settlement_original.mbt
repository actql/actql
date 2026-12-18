///|
/// Commit only after every original proof/response cell has confirmed. Keep
/// this original attempt sticky and the known COMMIT BEFORE returning Read;
/// a later current/return failure cannot erase that historical observation.
/// Existing/missing rows never grant an automatic save, resend or Model ACK.
pub fn NativeClientMockModelWork::commit_settlement_in_original_read(
  self : NativeClientMockModelWork,
) -> Result[Unit, NativeClientMockModelIssue] {
  try {
    guard !self.closing &&
      !self.closed &&
      !self.advancing &&
      self.settlement is Some(saved) &&
      saved.store_complete &&
      saved.stored == saved.leaves.length() &&
      saved.store is Some(store) &&
      !saved.journal_attempted else {
      return Err(ForeignOriginal)
    }
    self.advancing = true
    defer {
      self.advancing = false
    }
    saved.journal_attempted = true
    mock_model_require(
      self.capture
      .with_current_adoption_material_in_original_read((
        host,
        _material,
        operations,
      ) => {
        let (authority, device, inode) = match store.custody_location() {
          Ok(value) => value
          Err(issue) => return Err(Journal(PublicationObservation(issue)))
        }
        let binding = match
          installed_publication_binding(
            self.namespace_id,
            authority,
            device,
            inode,
          ) {
          Ok(value) => value
          Err(issue) => return Err(Journal(issue))
        }
        let entry = match
          read_client_journal_value(
            host.database,
            "client_model_call_originals",
            saved.attempt_cid,
            Some(operations.reads),
          ) {
          Ok(value) if value.revision == 0L => value
          Ok(_) | Err(@sqlite.NotFound) => return Err(Journal(CustodyLost))
          Err(issue) => return Err(Journal(Physical(issue)))
        }
        // Actual immutable strings plus closed punctuation/longest Int.
        // A canonical holding/semantic digest has exactly 71 ASCII units.
        let fixed = "{\"attempt_cid\":\"\",\"entry_digest\":\"\",\"request_scope_cid\":\"\",\"run_definition_cid\":\"\",\"scope_cid\":\"\",\"settled_at\":\"\",\"store_binding\":\"\",\"slot\":2147483647,\"evidence\":[],\"version\":\"actql-native-model-call-settlement-original/0.1\"}"
          .length()
          .to_int64()
        let mut units = saved.attempt_cid.length().to_int64() +
          71L +
          @host.client_request_scope_cid(self.request).length().to_int64() +
          @publication.publication_contract_identity(self.definition)
          .length()
          .to_int64() +
          saved.scope_cid.length().to_int64() +
          binding.length().to_int64()
        for original in saved.leaves {
          units += @publication.run_evidence_value_name(original)
            .length()
            .to_int64() +
            142L
        }
        // The observed UTC timestamp occupies 24 ASCII bytes.
        let syntax = fixed +
          24L +
          saved.leaves.length().to_int64() *
          "{\"cid\":\"\",\"holding_cid\":\"\",\"role\":\"\"},"
          .length()
          .to_int64()
        guard @execution.checked_preparation_add_product(syntax, units, 6L)
          is Some(bound) &&
          bound > 0L &&
          bound < 2147483519L &&
          bound <= self.capture.max_snapshot_bytes else {
          return Err(Journal(CapacityExceeded))
        }
        // Both the expected original Entry and new metadata remain live until
        // Read returns. Fund their combined writer/parse/byte geometry first.
        let dependency = match self.model_entry_dependency(saved.scope_cid) {
          Ok(value) => value
          Err(issue) => return Err(Journal(issue))
        }
        guard native_model_entry_dependency_geometry(dependency)
          is Some((_, nodes, depth)) else {
          return Err(Journal(CapacityExceeded))
        }
        match
          self.capture.prepare_model_entry_construction(
            Some(entry.body.length()),
            nodes~,
            depth~,
            additional=Some((bound.to_int(), 48, 4)),
          ) {
          Ok(_) => ()
          Err(issue) => return Err(issue)
        }
        let expected_entry = match
          native_model_entry_body(
            self.request,
            self.definition,
            saved.slot,
            saved.call,
            saved.leaves[0],
            saved.leaves[3],
            entry.body.length(),
            dependency~,
          ) {
          Ok(value) => value
          Err(issue) => return Err(Journal(issue))
        }
        if entry.body != expected_entry {
          return Err(Journal(CustodyLost))
        }
        let committed = host.journal.with_model_clocked_write(
          Some(self.current_time),
          operations.reads,
          settled_at => {
            guard settled_at is Some(at) &&
              @values.timestamp_epoch_milliseconds(at) is Some(_) else {
              return Err(CustodyLost)
            }
            let record = match
              host.journal.retained(self.request, reads=Some(operations.reads)) {
              Ok(Some(value)) => value
              Ok(None) => return Err(CustodyLost)
              Err(issue) => return Err(issue)
            }
            let owns_recorded = match self.resumption {
              Some(resumed) =>
                resumed.claim.owns_recorded_model_response(record, at)
              None => record.checkpoint is None
            }
            if !self.matches_model_call_journal_run(record) ||
              !owns_recorded ||
              record.publication_binding != Some(binding) {
              return Err(ForeignRun)
            }
            if dependency is Some(_) {
              // The earlier reconstruction quoted this original body. Bind
              // its exact generation and bytes inside the same transaction
              // that records settlement, before changing the scope census.
              match
                read_native_saved_model_row(
                  operations.reads,
                  "client_model_call_originals",
                  saved.attempt_cid,
                  expected_entry.length().to_int64(),
                ) {
                Ok(current) if current == expected_entry => ()
                Ok(_) => return Err(CustodyLost)
                Err(issue) => return Err(issue)
              }
            }
            let usage = match
              read_client_journal_capacity(
                host.database,
                "client_model_call_originals",
                saved.scope_cid,
                operations,
              ) {
              Ok(value) => value
              Err(@sqlite.NotFound) => return Err(CustodyLost)
              Err(issue) => return Err(Physical(issue))
            }
            let recovered = self.resumption.map(resumed => {
              resumed.claim.original.inventory.inventory
            })
            if @model.model_call_predecessor_rows(saved.slot, true, recovered) !=
              Some(usage.reserved_objects) {
              return Err(CustodyLost)
            }
            let body = match
              @model.encode_model_call_settlement_index(
                self.request,
                self.definition,
                saved.slot,
                saved.scope_cid,
                saved.slot_cid,
                saved.attempt_cid,
                authority,
                binding,
                "sha256:" + @sha.hex(entry.body),
                saved.leaves,
                bound.to_int(),
                settled_at=Some(at),
              ) {
              Ok(value) => value
              Err(@model.ForeignOriginal) => return Err(ForeignRun)
              Err(@model.Limit) => return Err(CapacityExceeded)
              Err(@model.Encoding) => return Err(Encoding)
            }
            match
              grow_client_journal_key_capacity(
                host.database,
                "client_model_call_originals",
                saved.scope_cid,
                usage,
                body.length().to_int64(),
                1L,
                self.capture.max_snapshot_bytes,
                saved.count.to_int64() * 2L,
                operations,
              ) {
              Ok(_) => ()
              Err(@sqlite.CapacityExceeded) => return Err(CapacityExceeded)
              Err(issue) => return Err(Physical(issue))
            }
            insert_client_journal_value(
              host.database,
              "client_model_call_settlements",
              saved.attempt_cid,
              body,
              operations,
            )
            .map(_ => ())
            .map_err(issue => Physical(issue))
          },
        )
        match committed {
          Ok(_) => {
            saved.journal_recorded = true
            Ok(())
          }
          Err(issue) => Err(Journal(issue))
        }
      })
      .map_err(issue => NativeClientMockModelIssue::Original(issue)),
    )
    Ok(())
  } catch {
    NativeMockModelStop(issue) => Err(issue)
  }
}

///|
/// Only back in the SAME original Model frame, after actual Store confirmation
/// and known original Journal COMMIT. Neither a CID, caller flag, terminal Run
/// state nor physical process exit can supply this acknowledgement.
pub fn NativeClientMockModelWork::acknowledge_saved_settlement(
  self : NativeClientMockModelWork,
) -> Result[Unit, NativeClientMockModelIssue] {
  try {
    guard !self.closed &&
      !self.advancing &&
      self.settlement is Some(saved) &&
      saved.store_complete &&
      saved.journal_recorded else {
      return Err(ForeignOriginal)
    }
    self.advancing = true
    defer {
      self.advancing = false
    }
    if saved.exporter is Some(exporter) {
      let retired = mock_model_require(
        @model.cleanup_model_capture_export(exporter).map_err(issue => {
          NativeClientMockModelIssue::Capture(issue)
        }),
      )
      if !retired {
        return Err(CleanupPending)
      }
      saved.exporter = None
    }
    let retain = !self.closing &&
      self.provider_role is PortableHttp(_) &&
      @model.model_call_settlement_retains_strict_failure(saved.original)
    if !@model.acknowledge_model_call_settlement(saved.original) {
      return Err(ForeignOriginal)
    }
    if retain {
      saved.store_phase = ModelStoreAcknowledged
    } else {
      self.settlement = None
    }
    Ok(())
  } catch {
    NativeMockModelStop(issue) => Err(issue)
  }
}
