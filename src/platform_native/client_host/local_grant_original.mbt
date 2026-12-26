///|
// Immutable originals in the existing private Native journal. These helpers
// are deliberately private until the checked Provider/installation assembly
// supplies its real request. Custody is not a send or credential-use permit.
priv struct NativeLocalGrantOriginal {
  operation_id : String
  operation_cid : String
  intent : Bytes
  request : @host.ClientRequestIdentity
  issuer_selection_cid : String
  grant : NativeLocalOriginalGrant
  initial_issue : Bytes?
}

///|
fn initialize_local_grant_originals(
  database : @sqlite.Database,
  crypto : @crypto.Library,
  adoption : Bytes,
  bootstrap~ : NativeClientJournalBootstrapAccess? = None,
) -> Result[Unit, NativeLocalAdoptionIssue] {
  for
    table in [
      "client_local_grant_custody",
      "client_local_grant_originals",
      "client_local_preparation_target_originals",
      "client_local_signing_result_originals",
      "client_local_signing_candidate_originals",
      "client_local_host_attestation_prepared_originals",
      LOCAL_GRANT_ACCOUNTING,
    ] {
    match
      scan_client_journal_value(
        database,
        table,
        "",
        bootstrap_journal_reads(bootstrap),
      ) {
      Err(@sqlite.NotFound) => ()
      Ok(_) => return Err(CustodyLost)
      Err(issue) => return Err(Physical(issue))
    }
  }
  match
    bootstrap_journal_capacity_usage(
      database, "client_local_grant_originals", bootstrap,
    ) {
    Ok(value) if value.reserved_bytes == 0L && value.reserved_objects == 0L =>
      ()
    Ok(_) => return Err(CustodyLost)
    Err(issue) => return Err(Physical(issue))
  }
  match
    insert_bootstrap_journal_value(
      database, "client_local_grant_custody", "host", adoption, bootstrap,
    ) {
    Ok(_) => ()
    Err(issue) => return Err(Physical(issue))
  }
  match
    insert_bootstrap_journal_value(
      database, "client_local_grant_custody", "issued", b"0", bootstrap,
    ) {
    Ok(_) => ()
    Err(issue) => return Err(Physical(issue))
  }
  local_grant_balance_packet(
    database,
    crypto,
    LOCAL_GRANT_ACCOUNTING_TOTAL,
    0L,
    native_empty_grant_balance(),
    bootstrap_journal_reads(bootstrap),
  ).bind(packet => {
    insert_bootstrap_journal_value(
      database,
      LOCAL_GRANT_ACCOUNTING,
      LOCAL_GRANT_ACCOUNTING_TOTAL,
      packet,
      bootstrap,
    )
    .map(_ => ())
    .map_err(issue => Physical(issue))
  })
}

///|
// A user-chosen operation ID remains stable if input changes. Its row key
// therefore cannot turn divergent intent bytes into a second grant operation.
fn local_grant_original_key(
  crypto : @crypto.Library,
  request : @host.ClientRequestIdentity,
  operation_id : String,
) -> Result[String, NativeClientRunJournalIssue] {
  if operation_id.is_empty() ||
    operation_id.length() > 256 ||
    operation_id.contains("\u{0}") {
    return Err(ChangedIntent)
  }
  let body = match
    local_adoption_record([
      ("domain", "actql-native-local-grant-operation-key/0.1"),
      ("operation_id", operation_id),
      ("submission_scope_cid", @host.client_request_scope_cid(request)),
    ]) {
    Ok(value) => value
    Err(_) => return Err(Encoding)
  }
  local_adoption_digest(crypto, body).map_err(_ => Encoding)
}

///|
// Resume-original metadata is exercised by custody WBs; installed Preparation
// uses local_owned_grant_original. Keep this private rather than invent a caller.
#warnings("-unused_value")
fn local_grant_original(
  crypto : @crypto.Library,
  operation_id : String,
  request : @host.ClientRequestIdentity,
  issuer_selection_cid : String,
  grant : @credential.LocalCredentialGrant,
) -> Result[NativeLocalGrantOriginal, NativeClientRunJournalIssue] {
  local_owned_grant_original(
    crypto,
    operation_id,
    request,
    issuer_selection_cid,
    ResumeGrant(grant),
  )
}

///|
fn local_owned_grant_original(
  crypto : @crypto.Library,
  operation_id : String,
  request : @host.ClientRequestIdentity,
  issuer_selection_cid : String,
  grant : NativeLocalOriginalGrant,
) -> Result[NativeLocalGrantOriginal, NativeClientRunJournalIssue] {
  local_keyed_grant_original(
    crypto, operation_id, request, issuer_selection_cid, grant,
  ).map(value => value.1)
}

///|
fn local_keyed_grant_original(
  crypto : @crypto.Library,
  operation_id : String,
  request : @host.ClientRequestIdentity,
  issuer_selection_cid : String,
  grant : NativeLocalOriginalGrant,
) -> Result[(String, NativeLocalGrantOriginal), NativeClientRunJournalIssue] {
  let key = match local_grant_original_key(crypto, request, operation_id) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let request_wire = match @host.client_request_identity_record_wire(request) {
    Ok(value) => value
    Err(_) => return Err(Encoding)
  }
  let body = match
    local_adoption_record([
      ("domain", "actql-native-local-grant-operation/0.1"),
      ("grant_cid", local_original_grant_cid(grant)),
      ("issuer_selection_cid", issuer_selection_cid),
      ("operation_id", operation_id),
      ("request", request_wire),
    ]) {
    Ok(value) => value
    Err(_) => return Err(Encoding)
  }
  let operation_cid = match local_adoption_digest(crypto, body) {
    Ok(value) => value
    Err(_) => return Err(Encoding)
  }
  Ok(
    (
      key,
      {
        operation_id,
        operation_cid,
        intent: body,
        request,
        issuer_selection_cid,
        grant,
        initial_issue: None,
      },
    ),
  )
}

///|
fn local_grant_original_packet(
  original : NativeLocalGrantOriginal,
) -> Result[Bytes, NativeClientRunJournalIssue] {
  let grant = match local_original_grant_json(original.grant) {
    Ok(value) => value
    Err(_) => return Err(CustodyLost)
  }
  let intent = @utf8.decode(original.intent) catch { _ => return Err(Encoding) }
  try {
    let writer = @encode.writer(49152, 8, 2)
    @encode.begin_object(writer)
    for (key, value) in [("grant", grant), ("intent", intent)] {
      @encode.key(writer, key)
      @encode.string_value(writer, value)
    }
    if original.grant is PreparationGrant(value) {
      @encode.key(writer, "preparation_fence")
      @encode.string_value(
        writer,
        @credential.local_preparation_fence_json(
          @credential.local_preparation_credential_grant_scope(value).preparation_fence,
        ),
      )
    }
    if original.grant is SigningGrant(value) {
      @encode.key(writer, "signing_purpose")
      @encode.string_value(
        writer,
        local_signing_installation_purpose(
          @credential.local_signing_credential_grant_scope(value).purpose,
        ),
      )
    }
    if original.initial_issue is Some(packet) {
      guard original.grant is SigningGrant(_) else { return Err(CustodyLost) }
      @encode.key(writer, "initial_issue")
      @encode.string_value(writer, @utf8.decode(packet))
    }
    @encode.end_object(writer)
    Ok(@utf8.encode(@encode.finish(writer)))
  } catch {
    @encode.OutputLimit => Err(CapacityExceeded)
    _ => Err(Encoding)
  }
}

///|
fn read_local_grant_original(
  crypto : @crypto.Library,
  row : @sqlite.NativeJournalEntry,
) -> Result[NativeLocalGrantOriginal, NativeClientRunJournalIssue] {
  if row.revision != 0L {
    return Err(CustodyLost)
  }
  // Reuse the existing finite value-preserving Native custody decoder.
  let packet = match local_grant_packet_object(row.body) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  guard epoch_text(packet, "grant") is Some(grant_wire) &&
    epoch_text(packet, "intent") is Some(intent_wire) else {
    return Err(CustodyLost)
  }
  let fields = match
    local_adoption_fields(@utf8.encode(intent_wire), [
      "domain", "grant_cid", "issuer_selection_cid", "operation_id", "request",
    ]) {
    Ok(value) => value
    Err(_) => return Err(CustodyLost)
  }
  if fields[0] != "actql-native-local-grant-operation/0.1" {
    return Err(CustodyLost)
  }
  let request = match
    @host.admit_client_request_identity_record_wire(fields[4]) {
    Ok(value) => value
    Err(_) => return Err(CustodyLost)
  }
  let grant = match
    local_original_grant_from_packet(crypto, packet, grant_wire, fields[1]) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  if grant is PreparationGrant(value) {
    let fence = @credential.local_preparation_fence_fields(
      @credential.local_preparation_credential_grant_scope(value).preparation_fence,
    )
    if fence.client_request_intent_cid !=
      @host.client_request_intent_cid(request) ||
      fence.client_request_scope_cid != @host.client_request_scope_cid(request) {
      return Err(CustodyLost)
    }
  }
  if grant is SigningGrant(value) &&
    !local_signing_grant_matches_request(value, request) {
    return Err(CustodyLost)
  }
  let (key, decoded) = match
    local_keyed_grant_original(crypto, fields[3], request, fields[2], grant) {
    Ok(value) => value
    Err(_) => return Err(CustodyLost)
  }
  let original = match @decode.lookup(packet, "initial_issue") {
    None => decoded
    Some(_) => {
      guard decoded.grant is SigningGrant(_) &&
        epoch_text(packet, "initial_issue") is Some(wire) else {
        return Err(CustodyLost)
      }
      { ..decoded, initial_issue: Some(@utf8.encode(wire)), }
    }
  }
  guard key == row.key &&
    original.intent == @utf8.encode(intent_wire) &&
    local_grant_original_packet(original) is Ok(exact_packet) &&
    exact_packet == row.body else {
    return Err(CustodyLost)
  }
  Ok(original)
}

///|
const NATIVE_GRANT_RESERVATION_MIN_BYTES : Int64 = 65536L

///|
// Preserve existing 64 KiB reservations and let a retained Effect consume its
// actual encoded evidence within the same installation-wide capacity.
fn native_grant_reservation_bytes(used : Int64) -> Int64 {
  Int64::max(NATIVE_GRANT_RESERVATION_MIN_BYTES, used)
}

///|
priv struct NativeLocalGrantCustody {
  issued_count : Int32
  issued_revision : Int64
}

///|
fn NativeLocalHostConnection::local_grant_issuance(
  self : NativeLocalHostConnection,
  reads : NativeClientJournalReadAccess?,
) -> Result[(Int32, Int64), NativeClientRunJournalIssue] {
  guard scan_client_journal_value(
      self.database,
      "client_local_grant_custody",
      "",
      reads,
    )
    is Ok(host) &&
    host.key == "host" &&
    host.revision == 0L &&
    host.body == self.adoption_body &&
    scan_client_journal_value(
      self.database,
      "client_local_grant_custody",
      "host",
      reads,
    )
    is Ok(issued) &&
    issued.key == "issued" &&
    scan_client_journal_value(
      self.database,
      "client_local_grant_custody",
      "issued",
      reads,
    )
    is Err(@sqlite.NotFound) else {
    return Err(CustodyLost)
  }
  local_journal_related_issuance_count(
    issued.body,
    issued.revision,
    self.journal.max_records,
  ).map(count => (count, issued.revision))
}

///|
fn NativeLocalHostConnection::local_grant_custody(
  self : NativeLocalHostConnection,
  crypto : @crypto.Library,
  retained_run~ : NativeClientRunRecord? = None,
  selected_issuer~ : NativeLocalCredentialIssuerBinding? = None,
  capture~ : NativeLocalJournalCapture? = None,
  appending~ : NativeLocalGrantOriginal? = None,
  operations~ : NativeClientJournalOperationAccess,
) -> Result[NativeLocalGrantCustody, NativeClientRunJournalIssue] {
  if appending is Some(_) &&
    (!self.journal.transaction_active || self.journal.fenced) {
    return Err(Fenced)
  }
  let reads = Some(operations.reads)
  let (count, issued_revision) = match self.local_grant_issuance(reads) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let runs : Map[String, (Int32, Int32, Int64)] = Map([])
  let max_reservation = self.journal.max_records.to_int64() *
    NATIVE_GRANT_RESERVATION_MIN_BYTES
  let mut cursor = ""
  let mut observed = 0
  let mut signing_results = 0
  let mut signing_candidates = 0
  let mut host_preparations = 0
  let preparation_for_append = appending.bind(next => {
    match next.grant {
      PreparationGrant(grant) =>
        Some(
          (
            next.operation_id,
            @credential.local_preparation_credential_grant_scope(grant),
          ),
        )
      _ => None
    }
  })
  let mut competing_preparation = false
  while true {
    let row = match
      scan_client_journal_value(
        self.database,
        "client_local_grant_originals",
        cursor,
        reads,
      ) {
      Ok(value) => value
      Err(@sqlite.NotFound) => break
      Err(issue) => return Err(Physical(issue))
    }
    if observed >= count {
      return Err(CustodyLost)
    }
    observed += 1
    let original = match read_local_grant_original(crypto, row) {
      Ok(value) => value
      Err(issue) => return Err(issue)
    }
    let scope = local_original_grant_facts(original.grant)
    // A preparation grant stays bound to its original attempt even after a
    // Run is created. Its Submission and exact locator are checked below.
    let grant_run = if original.is_preparation_signing() {
      None
    } else {
      match retained_run {
        Some(value) if @host.client_request_identity_relation(
            original.request,
            value.request,
          )
          is @host.SameRequest => Some(value)
        _ =>
          match self.journal.retained(original.request, reads~) {
            Ok(Some(value)) => Some(value)
            Ok(None) | Err(_) => return Err(CustodyLost)
          }
      }
    }
    guard scope.host_adoption_cid == self.adoption_cid &&
      scope.account_configuration_cid ==
      self.session.configuration.configuration_cid() &&
      scope.account_id == self.session.configuration.account_id() else {
      return Err(CustodyLost)
    }
    if original.grant is SigningGrant(grant) {
      let retained_run = grant_run.map(run => {
        @publication.publication_contract_identity(run.definition)
      })
      let checked = if original.initial_issue is Some(_) {
        self.check_initial_signing_grant_original_locked(
          original,
          retained_run,
          capture~,
          reads~,
        )
      } else {
        self.check_registered_grant_locked(
          grant,
          original.request,
          retained_run,
          reads~,
        )
      }
      match checked {
        Ok(_) => ()
        Err(issue) => return Err(issue)
      }
    } else if scope.submission_scope_cid !=
      @host.client_request_scope_cid(original.request) ||
      scope.authority_scope_cid !=
      @host.client_request_authority_scope_cid(original.request) {
      return Err(CustodyLost)
    }
    if original.initial_issue is None {
      let selection = match selected_issuer {
        Some(binding) if binding.file.content_cid ==
          original.issuer_selection_cid => binding.selection
        _ => {
          guard self.session.settings.files
            .iter()
            .find_first(file => {
              file.content_cid == original.issuer_selection_cid
            })
            is Some(file) else {
            return Err(CustodyLost)
          }
          match
            admit_native_local_credential_issuer_selection(
              @utf8.decode(file.body) catch {
                _ => return Err(CustodyLost)
              },
            ) {
            Ok(value) => value
            Err(_) => return Err(CustodyLost)
          }
        }
      }
      if (
          !(original.grant is SigningGrant(_)) &&
          scope.principal != selection.principal
        ) ||
        !local_original_grant_matches_issuer(original.grant, selection) {
        return Err(CustodyLost)
      }
    }
    // The same authenticated pass finds a prior Preparation for this
    // observation. Complete the global custody checks before using the match.
    if !competing_preparation &&
      preparation_for_append is Some((operation_id, scope)) &&
      original.grant is PreparationGrant(previous) &&
      original.operation_id != operation_id {
      let saved = @credential.local_preparation_credential_grant_scope(previous)
      competing_preparation = saved.submission_scope_cid ==
        scope.submission_scope_cid &&
        saved.operation_occurrence_cid == scope.operation_occurrence_cid &&
        saved.request_cid == scope.request_cid
    }
    let reservation = local_original_grant_reservation_scope(original)
    let (entries, companions, bytes) = runs
      .get(reservation)
      .unwrap_or((0, 0, 0L))
    let mut result_bytes = 0L
    let mut related = 0
    if local_host_preparation_kind(original) is Some(_) {
      let prepared = match
        local_initial_host_prepared_locked(self, original, reads~) {
        Ok(value) => value
        Err(issue) => return Err(issue)
      }
      result_bytes += prepared.length().to_int64()
      host_preparations += 1
      related += 1
    }
    // Only a Signing original can own a result. The closed census below
    // rejects any extra row, including a result keyed to a non-Signing grant.
    if original.grant is SigningGrant(_) {
      match
        read_client_journal_value(
          self.database,
          "client_local_signing_result_originals",
          original.operation_cid,
          reads,
        ) {
        Err(@sqlite.NotFound) => ()
        Err(issue) => return Err(Physical(issue))
        Ok(result) => {
          let history = match
            local_initial_signing_original_history_locked(
              self,
              original,
              operations~,
            ) {
            Ok(value) if value.observed_outcome() ==
              @credential_resource.Succeeded => value
            _ => return Err(CustodyLost)
          }
          if !self.journal.transaction_active || self.journal.fenced {
            return Err(Fenced)
          }
          let signing_result = match
            admit_local_signing_result_row(
              self,
              original,
              history.original_use(),
              result,
              reads,
            ) {
            Ok(value) => value
            Err(issue) => return Err(issue)
          }
          result_bytes += signing_result.retained_bytes
          signing_results += 1
          related += 1
          if signing_result.candidate is Some(_) {
            signing_candidates += 1
            related += 1
          }
        }
      }
    }
    let next_bytes = bytes + row.body.length().to_int64() + result_bytes
    if next_bytes > max_reservation {
      return Err(CustodyLost)
    }
    runs[reservation] = (entries + 1, companions + related, next_bytes)
    if runs.length() > self.journal.max_records {
      return Err(CustodyLost)
    }
    cursor = row.key
  }
  // No orphan result, candidate or Host preparation may escape its grant.
  for
    (table, expected) in [
      ("client_local_signing_result_originals", signing_results),
      ("client_local_signing_candidate_originals", signing_candidates),
      ("client_local_host_attestation_prepared_originals", host_preparations),
    ] {
    let mut after = ""
    let mut found = 0
    while true {
      match scan_client_journal_value(self.database, table, after, reads) {
        Err(@sqlite.NotFound) => break
        Err(issue) => return Err(Physical(issue))
        Ok(row) => {
          found += 1
          if found > expected {
            return Err(CustodyLost)
          }
          after = row.key
        }
      }
    }
    if found != expected {
      return Err(CustodyLost)
    }
  }
  // Optional old target absence is not repaired. Every retained target row
  // must instead have an immutable original Preparation grant in this bucket.
  let mut target_cursor = ""
  let mut targets = 0
  while true {
    let row = match
      scan_client_journal_value(
        self.database,
        "client_local_preparation_target_originals",
        target_cursor,
        reads,
      ) {
      Ok(value) => value
      Err(@sqlite.NotFound) => break
      Err(issue) => return Err(Physical(issue))
    }
    targets += 1
    if targets > count {
      return Err(CustodyLost)
    }
    let grant_row = match
      read_client_journal_value(
        self.database,
        "client_local_grant_originals",
        row.key,
        reads,
      ) {
      Ok(value) => value
      Err(_) => return Err(CustodyLost)
    }
    let original = match
      read_local_grant_original(crypto, {
        key: row.key,
        body: grant_row.body,
        revision: grant_row.revision,
      }) {
      Ok(value) => value
      Err(issue) => return Err(issue)
    }
    let target = match
      read_local_preparation_target_record(self, original, row, reads~) {
      Ok(value) => value
      Err(issue) => return Err(issue)
    }
    if !self.session.settings.files.any(file => {
        file.name == target.provider_file_name &&
        file.content_cid == target.provider_selection_cid
      }) {
      return Err(CustodyLost)
    }
    let scope = @host.client_request_scope_cid(original.request)
    guard runs.get(scope) is Some((entries, related, bytes)) &&
      row.body.length().to_int64() <= max_reservation - bytes else {
      return Err(CustodyLost)
    }
    runs[scope] = (entries, related + 1, bytes + row.body.length().to_int64())
    target_cursor = row.key
  }
  let mut reserved_bytes = 0L
  for (_, _, used) in runs.values() {
    let each = native_grant_reservation_bytes(used)
    if each > max_reservation - reserved_bytes {
      return Err(CustodyLost)
    }
    reserved_bytes += each
  }
  guard observed == count &&
    client_journal_capacity_usage(
      self.database,
      "client_local_grant_originals",
      operations,
    )
    is Ok(usage) &&
    usage.reserved_objects == runs.length().to_int64() &&
    usage.reserved_bytes == reserved_bytes else {
    return Err(CustodyLost)
  }
  // The existing exact reservation operation is non-mutating for retained
  // matches. A fresh result here means custody loss; the caller's journal
  // transaction rolls back, so lookup cannot persist a replacement reservation.
  for scope, (_, _, used) in runs {
    match
      reserve_client_journal_capacity(
        self.database,
        "client_local_grant_originals",
        scope,
        native_grant_reservation_bytes(used),
        1L,
        max_reservation,
        self.journal.max_records.to_int64(),
        operations,
      ) {
      Ok(false) => ()
      Ok(true) => return Err(CustodyLost)
      Err(issue) => return Err(Physical(issue))
    }
  }
  match self.verify_local_grant_balances(runs, reserved_bytes, reads) {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  if competing_preparation {
    return Err(Checkpoint(NeedsOriginalContinuation))
  }
  Ok({ issued_count: count, issued_revision, })
}

///|
// Equal request bytes can name distinct ordered rows. Only the original
// row head admitted by this Write can authorize its first dispatch.
fn check_local_resume_grant_dispatch(
  operation_id : String,
  scope : @credential.LocalCredentialScope,
  preview : String,
  prior : @effect.EffectLedgerEntry?,
  entry : @effect.EffectLedgerEntry,
) -> Result[Unit, NativeClientRunJournalIssue] {
  guard entry.state is @effect.Dispatching &&
    entry.attempt_sequence == 1L &&
    entry.logical_item_locator_cid == operation_id &&
    entry.logical_request_scope_cid == scope.submission_scope_cid &&
    entry.unit_definition_cid == scope.unit_definition_cid &&
    entry.effect_preview_cid == preview &&
    entry.cid == scope.attempt_id &&
    entry.cid == scope.operation_occurrence_cid &&
    entry.canonical_request_cid == scope.request_cid else {
    return Err(ChangedIntent)
  }
  if prior is Some(head) {
    guard head.state is @effect.Prepared else {
      return Err(Checkpoint(NeedsOriginalContinuation))
    }
    if !@effect.effect_ledger_entry_follows(prior, entry) {
      return Err(ChangedIntent)
    }
  }
  Ok(())
}

///|
// The locked part also accepts the existing original Effect dispatch Write.
// The current opaque claim and retained row stay in that same Journal.
fn NativeLocalCredentialIssuerBinding::retain_grant_original_locked(
  self : NativeLocalCredentialIssuerBinding,
  original : NativeLocalGrantOriginal,
  claim : NativeClientEffectResumeClaim,
  operations : NativeClientJournalOperationAccess,
  purpose : NativeOperatorEffectHttpPurpose,
  capture~ : NativeLocalJournalCapture? = None,
  scoped_resume~ : Bool = false,
) -> Result[Unit, NativeClientRunJournalIssue] {
  let reads = Some(operations.reads)
  if !physical_equal(self.host.database, operations.reads.database) ||
    !self.host.journal.transaction_active {
    return Err(CustodyLost)
  }
  let current_record = (now : Int64) => {
    // The dispatch already holds the SQL Write and admitted this exact Run.
    // Check the live fence again without reopening its entire ledger.
    if purpose is Mutation(staged) {
      if now < 0L || now > 9007199254740991L {
        return Err(
          NativeClientRunJournalIssue::Checkpoint(Resume(InvalidClock)),
        )
      }
      if !physical_equal(self.host.journal, claim.journal) ||
        @host.client_request_identity_relation(
          staged.record.request,
          claim.request,
        ) !=
        @host.SameRequest {
        return Err(Checkpoint(StaleRevision))
      }
      observe_current_effect_resume(staged.record, claim, now).require_current_record()
    } else {
      self.host.journal.require_current_effect_resume_record_locked(
        claim,
        now,
        reads~,
      )
    }
  }
  let current : () -> Result[Unit, NativeClientRunJournalIssue] = () => {
    if self.require_current(self.host, original.operation_cid, capture~)
      is Err(_) {
      return Err(AuthorizationDenied)
    }
    current_record(@env.now().reinterpret_as_int64()).map(_ => ())
  }
  if self.require_current(self.host, original.operation_cid, capture~) is Err(_) {
    return Err(AuthorizationDenied)
  }
  guard original.grant is ResumeGrant(grant) else {
    return Err(AuthorizationDenied)
  }
  let scope = @credential.local_credential_grant_scope(grant)
  let now = @env.now().reinterpret_as_int64()
  let expected_grant = match
    @credential.prepare_local_credential_grant(
      self.selection.issuer_authority,
      scope,
      @values.timestamp_epoch_milliseconds(self.selection.expires_at).unwrap(),
      self.selection.max_uses,
    ) {
    Ok(value) => value
    Err(_) => return Err(ChangedIntent)
  }
  guard @credential.local_credential_grant_cid(expected_grant) ==
    local_original_grant_cid(original.grant) &&
    local_owned_grant_original(
      self.crypto,
      original.operation_id,
      original.request,
      original.issuer_selection_cid,
      original.grant,
    )
    is Ok(exact) &&
    exact.operation_cid == original.operation_cid &&
    exact.intent == original.intent else {
    return Err(ChangedIntent)
  }
  guard @host.client_request_identity_relation(original.request, claim.request)
    is @host.SameRequest &&
    scope.fence_intent_cid == claim.intent_id &&
    scope.fence_claimant == claim.claim.claimant &&
    scope.fence_generation == claim.claim.generation &&
    scope.host_adoption_cid == self.host.adoption_cid &&
    scope.authority_scope_cid == self.scope &&
    scope.submission_scope_cid ==
    @host.client_request_scope_cid(original.request) &&
    scope.account_configuration_cid ==
    self.host.session.configuration.configuration_cid() &&
    scope.account_id == self.host.session.configuration.account_id() &&
    scope.principal == self.principal &&
    original.issuer_selection_cid == self.file.content_cid &&
    local_original_grant_limits(original.grant) ==
    (
      self.selection.max_uses,
      @values.timestamp_epoch_milliseconds(self.selection.expires_at).unwrap(),
    ) else {
    return Err(AuthorizationDenied)
  }
  let record = match current_record(now) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  guard record.checkpoint is Some(checkpoint) else { return Err(CustodyLost) }
  match purpose {
    Mutation(staged) =>
      match
        check_local_resume_grant_dispatch(
          original.operation_id,
          scope,
          checkpoint.artifact.checkpoint.required_artifact_cid,
          staged.prior,
          staged.entry,
        ) {
        Ok(_) => ()
        Err(issue) => return Err(issue)
      }
    CheckTarget(_) | ConfirmResponse(_, _) => {
      let occurrence = match purpose {
        ConfirmResponse(_, use_cid) => use_cid
        _ => scope.request_cid
      }
      guard original.operation_id == occurrence &&
        scope.attempt_id == occurrence &&
        scope.operation_occurrence_cid == occurrence else {
        return Err(ChangedIntent)
      }
    }
  }
  append_local_owned_grant_original_locked(
    self.host,
    self.crypto,
    original,
    current,
    retained_run=Some(record),
    selected_issuer=Some(self),
    capture~,
    scoped_resume~,
    operations~,
  )
}

///|
// Read-only original-operation reconciliation. Absence is unresolved, never
// permission to issue again; corrupt originals/reservations are not rebuilt.
fn NativeLocalCredentialIssuerBinding::lookup_grant_original(
  self : NativeLocalCredentialIssuerBinding,
  reference : NativeLocalGrantOriginal,
  capture~ : NativeLocalJournalCapture? = None,
  operations~ : NativeClientJournalOperationAccess,
) -> Result[NativeLocalGrantOriginal?, NativeClientRunJournalIssue] {
  if reference.grant is SigningGrant(_) {
    return Err(AuthorizationDenied)
  }
  let reads = Some(operations.reads)
  self.host.journal.transaction_with_reads(
    () => {
      if self.require_current(self.host, self.operation_cid, capture~) is Err(_) {
        return Err(AuthorizationDenied)
      }
      guard local_owned_grant_original(
          self.crypto,
          reference.operation_id,
          reference.request,
          reference.issuer_selection_cid,
          reference.grant,
        )
        is Ok(exact) &&
        exact.operation_cid == self.operation_cid &&
        exact.operation_cid == reference.operation_cid &&
        exact.intent == reference.intent &&
        reference.issuer_selection_cid == self.file.content_cid else {
        return Err(ChangedIntent)
      }
      let request = reference.request
      if @host.client_request_authority_scope_cid(request) != self.scope {
        return Err(ForeignRun)
      }
      self.host.lookup_local_grant_original_locked(
        self.crypto,
        reference,
        capture~,
        operations~,
      )
    },
    reads~,
  )
}

///|
// Shared custody read under the existing Run journal transaction. Authorization
// remains with the calling issuer or raw-read operation, not this record reader.
fn NativeLocalHostConnection::lookup_local_grant_original_locked(
  self : NativeLocalHostConnection,
  crypto : @crypto.Library,
  reference : NativeLocalGrantOriginal,
  capture~ : NativeLocalJournalCapture? = None,
  operations~ : NativeClientJournalOperationAccess,
) -> Result[NativeLocalGrantOriginal?, NativeClientRunJournalIssue] {
  let request = reference.request
  let reads = Some(operations.reads)
  let retained_run = if reference.is_preparation_signing() {
    // No Run exists before approval. The custody pass authenticates the
    // same held submission and attempt, and the exact row is compared below.
    None
  } else {
    match self.journal.retained(request, reads~) {
      Ok(Some(value)) => Some(value)
      Ok(None) => return Err(CustodyLost)
      Err(issue) => return Err(issue)
    }
  }
  match self.local_grant_custody(crypto, retained_run~, capture~, operations~) {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  let key = match
    local_grant_original_key(crypto, request, reference.operation_id) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let row = match
    read_client_journal_value(
      self.database,
      "client_local_grant_originals",
      key,
      reads,
    ) {
    Ok(value) => value
    Err(@sqlite.NotFound) => return Ok(None)
    Err(issue) => return Err(Physical(issue))
  }
  let original = match
    read_local_grant_original(crypto, {
      key,
      body: row.body,
      revision: row.revision,
    }) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  if original.operation_cid != reference.operation_cid ||
    original.issuer_selection_cid != reference.issuer_selection_cid ||
    original.intent != reference.intent {
    return Err(ChangedIntent)
  }
  Ok(Some(original))
}

///|
// Variant-specific opaque callers establish their own operational fence. This
// is the same immutable append/counter/reservation Owner, not another issuer.
fn NativeLocalCredentialIssuerBinding::append_owned_grant_original_locked(
  self : NativeLocalCredentialIssuerBinding,
  original : NativeLocalGrantOriginal,
  current : () -> Result[Unit, NativeClientRunJournalIssue],
  target~ : NativeLocalPreparationOriginalTarget? = None,
) -> Result[Unit, NativeClientRunJournalIssue] {
  append_local_owned_grant_original_locked(
    self.host,
    self.crypto,
    original,
    current,
    target~,
    operations=standalone_journal_access(self.host.database),
  )
}

///|
fn NativeLocalGrantOriginal::is_preparation_signing(self : Self) -> Bool {
  self.grant is SigningGrant(signing) &&
  @credential.local_signing_credential_grant_scope(signing)
  is {
    checkpoint_kind: @checkpoint.RunScope,
    run_definition_cid: None,
    subject: @credential.RunScopeSigningSubject(..),
    ..
  }
}
