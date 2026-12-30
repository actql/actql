///|
/// The authenticated origin is chosen at the command or transport boundary.
/// The HTTPS port observes the current Account of a named principal, including
/// the retained Run owner when that owner is distinct from the reviewer.
pub(all) enum NativeLocalCheckpointAnswerOrigin {
  AdoptedLocalCheckpointAnswer
  ConfiguredHttpsCheckpointAnswer(String, (String) -> Bytes?, String)
}

///|
/// Select the current RunRead authority and the adopted Store in the same Read.
pub fn NativeLocalJournalCapture::bind_pending_checkpoint_read_in_original_read(
  self : Self,
  runtime : NativeLocalPackagedRuntime,
  https_subject : (String, Bytes)?,
) -> Result[
  (NativeLocalPolicyAuthority, @local.ClientLocalRunInstallationData),
  NativeLocalAdoptionIssue,
] {
  if https_subject is Some((principal, wire)) &&
    !self.accepts_configured_https_peer("remote", principal) {
    guard self.accepts_configured_https_checkpoint_peer(
      "remote", principal, "checkpoints",
    ) else {
      return Err(Journal(AuthorizationDenied))
    }
    // Select the owner's original Runtime and Store before evaluating the
    // peer. The same Read keeps the peer's Account memo through disclosure.
    return self
      .bind_adopted_sdk_run_policy_in_original_read()
      .bind(policy => {
        guard policy.sdk_publication_store() is Some(installation) else {
          return Err(CustodyLost)
        }
        self
        .bind_adopted_sdk_runtime_in_original_read(runtime, policy)
        .bind(_ => self.admit_configured_effect_checkpoint_read(principal, wire))
        .bind(authority => {
          guard policy.scope == authority.scope else { return Err(CustodyLost) }
          Ok((authority, installation))
        })
      })
  }
  self
  .select_installed_run_read_policy(https_subject)
  .bind(pair => {
    let (authority, policy) = pair
    guard policy.sdk_publication_store() is Some(installation) else {
      return Err(CustodyLost)
    }
    if https_subject is Some(_) {
      return self
        .bind_adopted_sdk_runtime_in_original_read(
          runtime,
          policy,
          https_authority=Some(authority),
        )
        .map(_ => (authority, installation))
    }
    Ok((authority, installation))
  })
}

///|
/// Admit the current configured reviewer connection to the same installed Run
/// used by Checkpoint reads. The signed Reviewer proof is checked separately.
pub fn NativeLocalJournalCapture::bind_configured_checkpoint_resolution_in_original_read(
  self : Self,
  runtime : NativeLocalPackagedRuntime,
  principal : String,
  account : () -> Bytes?,
  expected_scope~ : String? = None,
) -> Result[NativeLocalRunPolicyBinding, NativeLocalAdoptionIssue] {
  guard account() is Some(wire) else {
    return Err(Journal(AuthorizationDenied))
  }
  if self.opening is JournalAcquired(host) &&
    host.configured_https_effect_reviewer(principal) is Some((_, scope)) {
    guard expected_scope.unwrap_or(scope) == scope &&
      self.configured_checkpoint_resolution_current(principal, scope, wire) else {
      return Err(Journal(AuthorizationDenied))
    }
    return self
      .bind_adopted_sdk_run_policy_in_original_read()
      .bind(policy => {
        guard policy.scope == scope else { return Err(CustodyLost) }
        self
        .bind_adopted_sdk_runtime_in_original_read(runtime, policy)
        .map(_ => policy)
      })
  }
  let (authority, policy) = match
    self.select_installed_run_read_policy(Some((principal, wire))) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let scope = authority.run_read_scope()
  guard expected_scope.unwrap_or(scope) == scope &&
    self.configured_checkpoint_resolution_current(principal, scope, wire) else {
    return Err(Journal(AuthorizationDenied))
  }
  self
  .bind_adopted_sdk_runtime_in_original_read(
    runtime,
    policy,
    https_authority=Some(authority),
  )
  .map(_ => policy)
}

///|
fn NativeLocalJournalCapture::configured_checkpoint_resolution_current(
  self : Self,
  authenticated_principal : String,
  expected_scope : String,
  wire : Bytes,
) -> Bool {
  self.configured_checkpoint_resolution_account(
    authenticated_principal, expected_scope, wire,
  )
  is Some(_)
}

///|
fn NativeLocalJournalCapture::configured_model_resume_account_in_original_read(
  self : Self,
  reviewer : (String, () -> Bytes?),
  expected_scope : String,
) -> @authorization.AdmittedAccountConfiguration? {
  let (principal, current_account) = reviewer
  current_account().bind(wire => {
    self.configured_checkpoint_resolution_account(
      principal, expected_scope, wire,
    )
  })
}

///|
fn NativeLocalJournalCapture::configured_checkpoint_resolution_account(
  self : Self,
  authenticated_principal : String,
  expected_scope : String,
  wire : Bytes,
) -> @authorization.AdmittedAccountConfiguration? {
  let (principal, connection, account) = if self.opening
    is JournalAcquired(host) &&
    host.configured_https_effect_reviewer(authenticated_principal)
    is Some((reviewer, scope)) {
    guard scope == expected_scope &&
      self.check_current_in_original_read() is Ok(_) &&
      self.configured_https_account_in_original_read(host, wire) is Ok(account) else {
      return None
    }
    (authenticated_principal, reviewer.reviewer.connection, account)
  } else {
    guard self.observe_configured_https_subject(authenticated_principal, wire)
      is Ok((_, (principal, connection, scope), account)) &&
      scope == expected_scope else {
      return None
    }
    (principal, connection, account)
  }
  guard self.evaluate_read_account(account, {
      principal,
      connection,
      resource: "run",
      operation: "resolve",
    })
    is @authorization.Allow(_) else {
    return None
  }
  Some(account)
}

///|
/// Read the pending index and its original Run records in one captured Read.
/// Point lookup and pagination use the same checkpoint admission.
pub fn NativeLocalJournalCapture::read_pending_checkpoint_summaries_in_original_read(
  self : Self,
  authority : NativeLocalPolicyAuthority,
  namespace_id : String,
  store : @publication_store.Store,
  now : Double,
  after : String,
  limit : Int32,
  checkpoint_id : String?,
) -> Result[String, NativeLocalAdoptionIssue] {
  guard after.length() <= 512 &&
    @values.epoch_milliseconds_timestamp(now.to_int64()) is Some(at) else {
    return Err(InvalidInput)
  }
  guard authority.belongs_to_original_checkpoint_read(self) else {
    return Err(Journal(AuthorizationDenied))
  }
  let effect_only = authority.purpose is ReadEffectCheckpointMetadata
  // A foreign peer may look up an exact Checkpoint. The owner order index
  // also contains other kinds and its cursors carry their original CIDs.
  guard !effect_only || checkpoint_id is Some(_) else {
    return Err(Journal(AuthorizationDenied))
  }
  let scope = authority.run_read_scope()
  guard @host.client_checkpoint_pending_page(scope, after, limit) is Ok(page) else {
    return Err(InvalidInput)
  }
  let current = () => {
    authority.belongs_to_original_checkpoint_read(self) &&
    self.check_current_in_original_read() is Ok(_)
  }
  self.with_original_journal_queries((host, queries) => {
    let fund = (bytes, nodes, depth) => {
      self
      .prepare_model_entry_construction(Some(bytes), nodes~, depth~)
      .map_err(_ => NativeClientRunJournalIssue::CapacityExceeded)
    }
    let fund_read = fn(
      bytes : Int64,
    ) -> Result[Unit, NativeClientRunJournalIssue] {
      if self.fund_saved_result_read_metadata(bytes, bytes) {
        Ok(())
      } else {
        Err(CapacityExceeded)
      }
    }
    let access = queries.access()
    let reads = Some(access)
    queries.with_original_journal_snapshot(access, () => {
      if !current() {
        return Err(Journal(AuthorizationDenied))
      }
      let (authority, device, inode) = match store.custody_location() {
        Ok(value) => value
        Err(issue) => return Err(Journal(PublicationObservation(issue)))
      }
      let (binding_bytes, binding_nodes, binding_depth) = native_private_evidence_read_codec_limits
      // A summary checks the bound Store but does not copy an evidence key.
      if fund(binding_bytes, binding_nodes, binding_depth) is Err(_) {
        return Err(Journal(CapacityExceeded))
      }
      let store_binding = match
        installed_publication_binding(namespace_id, authority, device, inode) {
        Ok(value) => value
        Err(issue) => return Err(Journal(issue))
      }
      let read = (namespace_name, key) => {
        client_journal_read(host.database, namespace_name, key, reads~)
      }
      fn admit(
        locator : @host.ClientJournalPhysicalRow,
        observed_at : String?,
      ) -> Result[
        @host.ClientCheckpointPendingOriginal?,
        NativeClientRunJournalIssue,
      ] {
        @host.read_client_pending_run_checkpoint(
          namespace_id,
          scope,
          store_binding,
          locator,
          read,
          row => read_native_model_checkpoint_run(host.database, row, reads),
          (definition, model_scope) => {
            match
              read_native_model_captured_input_scope_index(
                access.read_bounded,
                definition,
                fund,
              ) {
              Ok(Some((_, items))) =>
                Ok(items.any(item => item.scope_cid == model_scope))
              Ok(None) => Err(Physical(@sqlite.NotFound))
              Err(issue) => Err(issue)
            }
          },
          NativeClientRunJournalIssue::CustodyLost,
          fund,
          fund_read,
          before_submission=submitted_decode_construction(host.database, reads),
          observed_at~,
        )
      }
      fn emit(
        count : Int32,
        summary_bytes : Int32,
        render : (@encode.Writer) -> Result[Unit, NativeLocalAdoptionIssue] raise,
      ) -> Result[String, NativeLocalAdoptionIssue] {
        let max_bytes = Int32::min(
          1048576,
          Int32::max(16384 * count, summary_bytes) + 1024,
        )
        let max_nodes = 16 + count * 128
        if fund(max_bytes, max_nodes, 8) is Err(_) {
          return Err(ConfigurationLimit)
        }
        let rendered = try {
          let writer = @encode.writer(max_bytes, max_nodes, 8)
          match render(writer) {
            Ok(_) => Ok(@encode.finish(writer))
            Err(issue) => Err(issue)
          }
        } catch {
          _ => Err(Encoding)
        }
        if !current() {
          return Err(Journal(AuthorizationDenied))
        }
        rendered
      }
      match checkpoint_id {
        Some(id) => {
          guard after.is_empty() &&
            limit == 1 &&
            !id.is_empty() &&
            id.length() <= 512 else {
            return Err(InvalidInput)
          }
          let key = @host.client_checkpoint_locator_key(scope, id)
          let selected = match read("client_checkpoint_id_index", key) {
            Ok(None) => None
            Ok(Some(locator)) =>
              match admit(locator, Some(at)) {
                Ok(value) => value
                Err(issue) => return Err(Journal(issue))
              }
            Err(issue) => return Err(Journal(issue))
          }
          let pending = match selected {
            Some(value) if !effect_only ||
              @host.client_effect_run_checkpoint(value.checkpoint) =>
              Some(value)
            _ => None
          }
          let summary_bytes = pending
            .map(value => value.checkpoint.wire.length() * 3)
            .unwrap_or(0)
          emit(1, summary_bytes, fn(writer) raise {
            @encode.begin_object(writer)
            @encode.key(writer, "items")
            @encode.begin_array(writer)
            if pending is Some(value) && !value.write_summary(writer) {
              return Err(CustodyLost)
            }
            @encode.end_array(writer)
            @encode.end_object(writer)
            Ok(())
          })
        }
        None => {
          if fund(page.count * 256, page.count * 8, 4) is Err(_) {
            return Err(ConfigurationLimit)
          }
          let rows : Array[@host.ClientCheckpointPendingRow] = Array(
            capacity=page.count,
          )
          let originals : Array[@host.ClientCheckpointPendingOriginal] = Array(
            capacity=page.count,
          )
          let mut cursor = page.after_key
          let mut summary_bytes = 0
          for index in 0..<page.count {
            let order = match
              queries.funded_row(
                @host.ReadAfter({
                  namespace_name: page.namespace_name,
                  key: cursor,
                }),
                4096L,
                NativeLocalJournalReadQueries::fund_bounded_row,
              ) {
              Ok(value) => value
              Err(@sqlite.NotFound) => break
              Err(issue) => return Err(Journal(Physical(issue)))
            }
            cursor = order.key
            if fund(order.body.length() * 3, 24, 3) is Err(_) {
              return Err(ConfigurationLimit)
            }
            let key = match
              @host.client_pending_checkpoint_locator_key(order.body) {
              Some(value) => value
              None => return Err(CustodyLost)
            }
            let locator : @host.ClientJournalPhysicalRow = match
              (access.read_bounded)(
                "client_checkpoint_id_index",
                key,
                @host.CLIENT_CHECKPOINT_LOCATOR_BYTES.to_int64(),
              ) {
              Ok(row) => { key, revision: row.revision, body: row.body, }
              Err(issue) => return Err(Journal(Physical(issue)))
            }
            let original = match admit(locator, None) {
              Ok(Some(value)) => value
              Ok(None) => return Err(CustodyLost)
              Err(issue) => return Err(Journal(issue))
            }
            if index < limit {
              summary_bytes += Int32::min(
                1048576,
                original.checkpoint.wire.length() * 3,
              )
            }
            originals.push(original)
            rows.push({ order, originals: [], })
          }
          let mut index = 0
          emit(Int32::min(rows.length(), limit), summary_bytes, writer => {
            page.write(
              writer,
              FixedArray::from_array(rows),
              _ => {
                let original = originals[index]
                index += 1
                Ok(original)
              },
              NativeLocalAdoptionIssue::CustodyLost,
              observed_at=Some(at),
            )
          })
        }
      }
    })
  })
}
