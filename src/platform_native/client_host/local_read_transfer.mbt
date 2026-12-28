///|
/// Remember only the last admitted HTTPS configuration. An intervening
/// observation of a different policy invalidates an outstanding answer,
/// even if the original bytes are restored before the callback returns.
priv struct NativeLocalConfiguredAccountObservation {
  configuration : String
}

///|
/// A single SDK observation can enter more than one original Read. The
/// application callback runs between those entries and owns no Journal turn.
struct NativeLocalReadTransfer {
  host : NativeLocalHostConnection
  subject : String
  scope : String
  result_name : String?
  authorities : Array[String]
  https : (String, () -> Bytes?)?
  admission : @authorization.LocalReadAdmission
  observed : NativeLocalConfiguredAccountObservation?
}

///|
fn NativeLocalJournalCapture::read_transfer_account(
  self : Self,
  host : NativeLocalHostConnection,
  settings : LocalHostSettings,
  https : (String, () -> Bytes?)?,
) -> Result[
  (String, @authorization.AdmittedAccountConfiguration),
  NativeLocalAdoptionIssue,
] {
  guard self.read_operation.may_reuse() &&
    self.opening is JournalAcquired(actual) &&
    physical_equal(actual, host) &&
    host.session.configuration.account_id() == settings.account_id else {
    return Err(Journal(AuthorizationDenied))
  }
  match https {
    None =>
      self
      .authority_scope_cid_in_original_read(
        settings.principal,
        settings.connection,
      )
      .map(scope => (scope, host.session.configuration))
    Some((peer, current)) => {
      guard current() is Some(wire) else {
        self.configured_account_observation = None
        return Err(Journal(AuthorizationDenied))
      }
      self
      .observe_configured_https_subject(peer, wire)
      .map_err(installed_run_read_admission_issue)
      .bind(observed => {
        let (_, (principal, connection, scope), account) = observed
        if principal == settings.principal && connection == settings.connection {
          Ok((scope, account))
        } else {
          Err(Journal(AuthorizationDenied))
        }
      })
    }
  }
}

///|
/// Only operator installations can declare answering authorities. Without
/// that declaration the ordinary Allow-only checks remain authoritative.
pub fn NativeLocalJournalCapture::prepare_read_transfer_in_original_read(
  self : Self,
  subject : String,
  requested_scope : String?,
  result_name : String?,
  https : (String, () -> Bytes?)?,
) -> Result[NativeLocalReadTransfer?, NativeLocalAdoptionIssue] {
  guard self.opening is JournalAcquired(host) &&
    self.retained_operator_settings() is Some((settings, _, _)) &&
    !settings.read_answering_authorities.is_empty() else {
    return Ok(None)
  }
  self
  .read_transfer_account(host, settings, https)
  .bind(observed => {
    let (scope, account) = observed
    if requested_scope is Some(expected) && scope != expected {
      return Err(Journal(AuthorizationDenied))
    }
    // At most two independent tuples share this observation. Retain the
    // request arrays and their sorted authority slots across the callback.
    let run = https is None || result_name is None
    let count = if run && result_name is Some(_) { 2L } else { 1L }
    let slots = settings.read_answering_authorities.length().to_int64()
    let units = match result_name {
      None => 0L
      Some(name) => 7L + name.length().to_int64()
    }
    guard @execution.preparation_representation_cost({
        record_headers: 6L + 6L * count,
        reference_slots: 13L + 18L * count + slots * (count + 1L),
        scalar_words: 10L + 8L * count,
        owned_utf16_units: units,
        owned_wire_bytes: 0L,
      })
      is Some(inventory) &&
      self.fund_saved_result_read_metadata(inventory, inventory) else {
      return Err(ConfigurationLimit)
    }
    let memo = self.read_account_memo(account)
    let prepared = observe_read_account_evaluations(memo, () => {
      memo.prepare_local_read(
        settings.principal,
        settings.connection,
        subject,
        scope,
        settings.read_answering_authorities,
        run~,
        result_name~,
        installed_original_result=https is None,
      )
    })
    guard prepared is Some(admission) else {
      return Err(Journal(AuthorizationDenied))
    }
    Ok(
      Some({
        host,
        subject,
        scope,
        result_name,
        authorities: settings.read_answering_authorities.copy(),
        https,
        admission,
        observed: if https is Some(_) {
          self.configured_account_observation
        } else {
          None
        },
      }),
    )
  })
}

///|
pub fn NativeLocalReadTransfer::matches(
  self : Self,
  subject : String,
  result_name : String?,
) -> Bool {
  self.subject == subject && self.result_name == result_name
}

///|
pub fn NativeLocalReadTransfer::pending(
  self : Self,
) -> @authorization.DecisionRequest? {
  self.admission.pending()
}

///|
fn NativeLocalReadTransfer::current_in_original_read(
  self : Self,
  capture : NativeLocalJournalCapture,
) -> Result[
  @authorization.AdmittedAccountConfiguration,
  NativeLocalAdoptionIssue,
] {
  guard capture.retained_operator_settings() is Some((settings, _, _)) &&
    settings.read_answering_authorities == self.authorities else {
    return Err(Journal(AuthorizationDenied))
  }
  capture
  .read_transfer_account(self.host, settings, self.https)
  .bind(observed => {
    let (scope, current) = observed
    if self.observed is Some(before) &&
      !(capture.configured_account_observation is Some(after) &&
      physical_equal(before, after)) {
      return Err(Journal(AuthorizationDenied))
    }
    if self.admission.matches(current, self.subject, scope) {
      Ok(current)
    } else {
      Err(Journal(AuthorizationDenied))
    }
  })
}

///|
pub fn NativeLocalReadTransfer::receive_in_original_read(
  self : Self,
  capture : NativeLocalJournalCapture,
  answer : @authorization.HostAnswer,
) -> Result[Unit, NativeLocalAdoptionIssue] {
  self
  .current_in_original_read(capture)
  .bind(current => {
    if self.admission.receive(current, answer) {
      Ok(())
    } else {
      Err(Journal(AuthorizationDenied))
    }
  })
}

///|
/// Borrow this admission only for the synchronous, selected operation. It
/// cannot alter submit, sign, Checkpoint, Source or Effect decisions.
pub fn[T] NativeLocalReadTransfer::with_original_read(
  self : Self,
  capture : NativeLocalJournalCapture,
  observe : () -> T,
) -> Result[T, NativeLocalAdoptionIssue] {
  guard capture.read_transfer is None && self.admission.complete() else {
    return Err(Journal(AuthorizationDenied))
  }
  match self.current_in_original_read(capture) {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  capture.read_transfer = Some(self)
  defer {
    capture.read_transfer = None
  }
  Ok(observe())
}

///|
fn NativeLocalJournalCapture::observation_allowed(
  self : Self,
  account : @authorization.AdmittedAccountConfiguration,
  tuple : @authorization.AccessTuple,
) -> Bool {
  @authorization.local_read_permitted(
    account,
    tuple,
    self.read_transfer.map(read => (read.admission, read.subject, read.scope)),
    evaluate=(current, tuple) => self.evaluate_read_account(current, tuple),
  )
}

///|
fn NativeLocalJournalCapture::observed_run_allowed(
  self : Self,
  host : NativeLocalHostConnection,
  material : NativeLocalAdoptionMaterial,
  principal : String,
  connection : String,
  subject : String,
  scope : String,
) -> Result[Bool, NativeLocalAdoptionIssue] {
  guard self.read_transfer is Some(read) && read.https is None else {
    return Ok(false)
  }
  let tuple : @authorization.AccessTuple = {
    principal,
    connection,
    resource: "run",
    operation: "read",
  }
  self.session
  .authorize_account_source(tuple)
  .bind(_ => self.require_current_authority_material(host, material))
  .map(_ => read.admission.permits(material.account, tuple, subject, scope))
}

///|
/// A delegated reader can connect to present a saved reference. There is no
/// Run subject yet, so this path opens no recovery, epoch or protected rows.
pub fn NativeLocalJournalCapture::delegated_read_scope_in_original_read(
  self : Self,
) -> Result[String?, NativeLocalAdoptionIssue] {
  guard self.retained_operator_settings() is Some((settings, _, _)) &&
    !settings.read_answering_authorities.is_empty() else {
    return Ok(None)
  }
  self.with_current_adoption_material_in_original_read((host, material, _) => {
    let tuple : @authorization.AccessTuple = {
      principal: settings.principal,
      connection: settings.connection,
      resource: "run",
      operation: "read",
    }
    self
    .operation_account(host, material, tuple)
    .bind(outcome => {
      guard outcome is Delegate(_) else { return Ok(None) }
      self
      .operation_scope(host, material, tuple.principal, tuple.connection)
      .map(scope => Some(scope))
    })
  })
}
