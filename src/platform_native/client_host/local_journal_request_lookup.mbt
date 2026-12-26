///|
fn NativeLocalJournalCapture::select_installed_run_read_policy(
  self : Self,
  https_subject : (String, Bytes)?,
) -> Result[
  (NativeLocalPolicyAuthority, NativeLocalRunPolicyBinding),
  NativeLocalAdoptionIssue,
] {
  match https_subject {
    None =>
      self
      .bind_adopted_sdk_run_policy_in_original_read()
      .bind(policy => {
        let (principal, connection) = policy.subjects()
        self
        .admit_run_read_in_original_read(principal, connection)
        .map_err(installed_run_read_admission_issue)
        .map(authority => (authority, policy))
      })
    Some((principal, account)) =>
      self
      .admit_configured_https_run_read_in_original_read(principal, account)
      .map_err(installed_run_read_admission_issue)
      .bind(authority => {
        self
        .bind_configured_https_read_policy_in_original_read(authority)
        .map(policy => (authority, policy))
      })
  }
}

///|
fn installed_run_read_admission_issue(
  issue : NativeLocalRunReadAdmissionIssue,
) -> NativeLocalAdoptionIssue {
  match issue {
    RunReadDenied => Journal(AuthorizationDenied)
    RunReadScope(issue) => issue
    RunReadUnavailable => CustodyLost
  }
}

///|
/// No Run is selected at this point. A caller name is bound to the exact
/// UTF-8 bytes that the named Request lookup will consume.
pub fn native_local_request_lookup_subject(request_id : String) -> String? {
  guard @host.client_request_lookup_label_valid(request_id) else { return None }
  if @publication.valid_contract_cid(request_id) {
    Some(request_id)
  } else {
    Some("sha256:" + @sha.hex(@utf8.encode(request_id)))
  }
}

///|
/// Observe the original admission and its lookup deadline in one read snapshot.
/// A caller name uses the same authenticated binding as named submission.
pub fn NativeLocalJournalCapture::lookup_installed_request_in_original_read(
  self : Self,
  request_id : String,
  https_subject : (String, Bytes)?,
) -> Result[String, NativeLocalAdoptionIssue] {
  guard @host.client_request_lookup_label_valid(request_id) else {
    return Err(InvalidInput)
  }
  if self.read_transfer is Some(read) &&
    !(native_local_request_lookup_subject(request_id) is Some(subject) &&
    read.matches(subject, None)) {
    return Err(Journal(AuthorizationDenied))
  }
  self
  .select_installed_run_read_policy(https_subject)
  .bind(pair => {
    let (authority, policy) = pair
    guard policy.sdk_publication_store() is Some(installation) else {
      return Err(CustodyLost)
    }
    let namespace_id = installation.namespace_id
    let scope = authority.run_read_scope()
    let (principal, _) = policy.subjects()
    self.with_original_journal_queries((host, queries) => {
      let access = queries.access()
      queries.with_original_journal_snapshot(access, () => {
        let resolved = host.journal.lookup_original_request_deadline_locked(
          host.epoch,
          access,
          namespace_id,
          scope,
          principal,
          request_id,
        )
        guard authority.current_in_original_run_read(self) else {
          return Err(Journal(AuthorizationDenied))
        }
        match resolved {
          Err(_) =>
            Ok(
              "{\"kind\":\"unknown\",\"reason\":\"request_store_unavailable\"}",
            )
          Ok(None) => Ok("{\"kind\":\"not_found\"}")
          Ok(Some(HeldOriginal(held))) => Ok(held.stringify())
          Ok(Some(AdmittedOriginal(definition_cid, expires_at))) => {
            let answer : Json = {
              "kind": "found",
              "requestId": request_id,
              "durability": Json::string(
                host.database.journal_durability().wire(),
              ),
              "lookupExpiresAt": expires_at,
              "ref": {
                "namespaceId": namespace_id,
                "authorityScopeCid": scope,
                "runDefinitionCid": definition_cid,
              },
            }
            Ok(answer.stringify())
          }
        }
      })
    })
  })
}

///|
priv enum NativeLocalRequestObservation {
  AdmittedOriginal(String, String)
  HeldOriginal(Json)
}

///|
fn NativeClientRunJournal::lookup_original_request_deadline_locked(
  self : Self,
  epoch : NativeClientEpochAuthority,
  reads : NativeClientJournalReadAccess,
  namespace_id : String,
  scope : String,
  principal : String,
  request_id : String,
) -> Result[NativeLocalRequestObservation?, NativeClientRunJournalIssue] {
  fn read(
    table : String,
    key : String,
    bytes : Int64,
  ) -> Result[@host.ClientJournalPhysicalRow?, NativeClientRunJournalIssue] {
    match (reads.read_bounded)(table, key, bytes) {
      Ok(row) => Ok(Some({ key, revision: row.revision, body: row.body, }))
      Err(@sqlite.NotFound) => Ok(None)
      Err(issue) => Err(Physical(issue))
    }
  }
  let before_submission = submitted_decode_construction(
    self.database,
    Some(reads),
  ).unwrap_or(_ => Err(@host.ClientJournalDecodingIssue::CustodyLost))
  let before_run = run_decode_construction(self.database, Some(reads)).unwrap_or(_ => {
      Err(@host.ClientJournalDecodingIssue::CustodyLost)
    },
  )
  let inspect = (id, intent) => {
    @host.read_client_request_lookup_deadline(
      namespace_id,
      scope,
      id,
      read,
      before_submission,
      before_run,
      NativeClientRunJournalIssue::CustodyLost,
      expected_intent=intent,
    ).bind(answer => {
      if answer is Some((cid, until)) {
        return Ok(Some(AdmittedOriginal(cid, until)))
      }
      guard @host.client_request_preparation_id(scope, id)
        is Some(checkpoint_id) else {
        return Ok(None)
      }
      self
      .read_preparation_original_locked(
        namespace_id,
        scope,
        checkpoint_id,
        Some(reads),
      )
      .bind(original => {
        guard original is Some(saved) else { return Ok(None) }
        guard @host.client_request_caller_id(saved.record.request) == id &&
          intent
          .map(expected => {
            @host.client_submitted_intent_cid(saved.submission.intent) ==
            expected
          })
          .unwrap_or(true) &&
          @values.epoch_milliseconds_timestamp(
            @env.now().reinterpret_as_int64(),
          )
          is Some(at) &&
          saved.record.held_request(
            at,
            saved.cancelled,
            lookup_id=request_id,
            durability=self.database.journal_durability(),
          )
          is Some(held) else {
          return Err(CustodyLost)
        }
        Ok(Some(HeldOriginal(held)))
      })
    })
  }
  if @publication.valid_contract_cid(request_id) {
    match inspect(request_id, None) {
      Ok(None) => ()
      original => return original
    }
  }
  self
  .resolve_original_request_name_locked(
    epoch, reads, namespace_id, scope, principal, request_id,
  )
  .bind(name => {
    guard name is Some((request, intent)) else { return Ok(None) }
    inspect(request, Some(intent)).bind(value => {
      guard value is Some(_) else { return Err(CustodyLost) }
      Ok(value)
    })
  })
}

///|
fn NativeClientRunJournal::resolve_original_request_name_locked(
  self : Self,
  epoch : NativeClientEpochAuthority,
  reads : NativeClientJournalReadAccess,
  namespace_id : String,
  scope : String,
  principal : String,
  name : String,
) -> Result[(String, String)?, NativeClientRunJournalIssue] {
  let (key, index) = match
    native_client_submitted_name_index(namespace_id, principal, name, scope) {
    Ok(value) => value
    Err(NamedSubmission(InvalidName)) => return Ok(None)
    Err(issue) => return Err(issue)
  }
  let row = match
    self.read_bounded_journal_point(
      {
        key: { namespace_name: "client_submission_names", key: index, },
        max_body_bytes: 16384L,
      },
      Some(reads),
    ) {
    Ok(Some(row)) => row
    Ok(None) => return Ok(None)
    Err(issue) => return Err(issue)
  }
  self
  .authenticated_name_row(epoch, index, row.body, reads=Some(reads))
  .bind(row => {
    let (original, owner, request, intent) = @host.client_submitted_name_binding_fields(
      row.binding,
    )
    guard original == key && owner == scope else { return Err(CustodyLost) }
    Ok(Some((request, intent)))
  })
}
