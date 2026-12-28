///|
priv enum NativeLocalDiscoveryQueryIssue[Physical] {
  Physical(Physical)
  Codec(@local.InstalledDiscoveryQueryCodecIssue)
  Rejected
  Incomplete
}

///|
/// Discovery owns this exchange. Its receipt is available only after the
/// credential owner has accounted for the actual response and returned it.
type NativeLocalDiscoveryQueryExchange[Issue] = async (
  @local.InstalledHttpSourceRequest,
  Int32,
) -> Result[@connector_io.Receipt, Issue] noraise

///|
async fn[Issue] drive_native_local_discovery_query(
  codec : @local.InstalledDiscoveryQueryCodec,
  exchange : NativeLocalDiscoveryQueryExchange[Issue],
) -> Result[
  @local.InstalledDiscoveryQueryDisplay,
  NativeLocalDiscoveryQueryIssue[Issue],
] {
  let original = match exchange(codec.describe, 0) {
    Ok(reply) if reply.response.accepted => reply
    Ok(_) => return Err(Rejected)
    Err(issue) => return Err(Physical(issue))
  }
  let plan = match (codec.prepare)(original) {
    Ok(value) => value
    Err(issue) => return Err(Codec(issue))
  }
  let current = match exchange(codec.describe, 1) {
    Ok(reply) if reply.response.accepted => reply
    Ok(_) => return Err(Rejected)
    Err(issue) => return Err(Physical(issue))
  }
  let page = match (plan.recheck)(current) {
    Ok(value) => value
    Err(issue) => return Err(Codec(issue))
  }
  let display : Ref[@local.InstalledDiscoveryQueryDisplay?] = Ref(None)
  let ports : @connector_io.QueryHttpPorts[
    @connector_io.Receipt,
    Unit,
    @local.InstalledDiscoveryQueryDisplay,
    NativeLocalDiscoveryQueryIssue[Issue],
  ] = {
    next_path: () => {
      Ok(if display.val is None { Some(page.query.path) } else { None })
    },
    send: (_, _) => exchange(page.query, 2).map_err(issue => Physical(issue)),
    accepted: reply => Ok(reply.response.accepted),
    // The physical exchange uses the credential owner's actual-body
    // observer, including rejected replies. No second charge is due here.
    charge: _ => Ok(()),
    consume: (_, _, reply, _) => {
      (page.display)(reply)
      .map_err(issue => Codec(issue))
      .map(value => display.val = Some(value))
    },
    complete: () => Ok(display.val is Some(_)),
    finish: () => {
      guard display.val is Some(value) else { return Err(Incomplete) }
      Ok(value)
    },
    interrupt: () => Ok(()),
  }
  match @connector_io.drive_query_http(ports) {
    Ok(value) => Ok(value)
    Err(Host(issue)) => Err(issue)
    Err(Rejected) => Err(Rejected)
    Err(Incomplete) => Err(Incomplete)
  }
}

///|
pub(all) enum NativeLocalHttpDiscoveryIssue {
  DiscoveryDenied
  DiscoveryCapacity
  DiscoveryCleanupPending
  DiscoveryTransport
  DiscoveryRejected(String)
  DiscoveryCodec(@local.InstalledDiscoveryQueryCodecIssue)
}

///|
pub struct NativeLocalHttpDiscoverySite {
  connection : String
  principal : String
  catalog : NativeLocalDiscoveryCatalogSite
  read : async (
    @local.InstalledDiscoveryQueryRequest,
    @local.InstalledDiscoveryQuerySubject,
    () -> Bool,
    () -> Bool,
    (() -> Unit) -> () -> Unit,
  ) -> Result[
    @local.InstalledDiscoveryQueryDisplay,
    NativeLocalHttpDiscoveryIssue,
  ] noraise
}

///|
pub struct NativeLocalResourcePeekRefusal {
  code : String
  violation : String?
}

///|
/// Peek borrows the configured Site and current principal for this invocation.
/// It leaves credential ownership and physical return with the Site's reader.
pub async fn native_local_peek_http_resource(
  sites : ArrayView[NativeLocalHttpDiscoverySite],
  principal : String,
  connection : String,
  input : @local.InstalledDiscoveryQueryRequest,
  random : (Int32) -> Bytes?,
  authorize : (String, String) -> Bool,
  live : () -> Bool,
  on_stop : (() -> Unit) -> () -> Unit,
) -> Result[
  @local.InstalledDiscoveryQueryDisplay,
  NativeLocalResourcePeekRefusal,
] noraise {
  let refuse = code => Err({ code, violation: None, })
  let site = match
    select_native_local_http_discovery_site(sites, principal, connection) {
    Ok(site) => site
    Err(code) => return refuse(code)
  }
  guard random(32) is Some(nonce) else { return refuse("MoonBitHostFailure") }
  let subject = @local.installed_discovery_query_subject_cid(
    principal,
    connection,
    input.resource,
    FixedArray::from_array(input.fields),
    input.max_rows,
  ) catch {
    _ => return refuse("InvalidClientRequest")
  }
  let invocation_cid = "sha256:" +
    @sha.hex(
      @utf8.encode("actql-resource-peek/0.1:" + subject + ":" + @sha.hex(nonce)),
    )
  let dispatch_cid = "sha256:" +
    @sha.hex(@utf8.encode("actql-resource-peek-dispatch/0.1:" + invocation_cid))
  match
    (site.read)(
      input,
      { invocation_cid, dispatch_cid, },
      () => authorize(connection, input.resource),
      live,
      on_stop,
    ) {
    Ok(display) => Ok(display)
    Err(DiscoveryDenied) => refuse("ResourcePeekDenied")
    Err(DiscoveryCodec(BadRequest)) => refuse("InvalidClientRequest")
    Err(DiscoveryCodec(InvalidValue(code~, wire~))) =>
      Err({ code, violation: Some(wire), })
    Err(DiscoveryRejected(code)) => refuse(code)
    Err(DiscoveryCleanupPending) => refuse("ClientCleanupPending")
    Err(DiscoveryTransport | DiscoveryCapacity | DiscoveryCodec(_)) =>
      refuse("MoonBitHostFailure")
  }
}

///|
fn NativeLocalHttpSourceOriginal::discovery_visible(
  self : Self,
  journal : NativeLocalJournalCapture,
  resource : String,
) -> Bool {
  original_read_resource_visibility(
    self.describe.account.map(account => journal.read_account_memo(account)),
    self.principal,
  )(self.describe.connection, resource)
}

///|
fn[Issue] NativeLocalHttpSourceOriginal::discovery_site(
  self : Self,
  journal : NativeLocalJournalCapture,
  issuer : @credential_resource.NativeSourceReadCredentialIssuer,
  operations : Array[NativeLocalHttpSourceOperation],
  transport : () -> NativeLocalHttpSourceTransport[Issue],
  definition : @local.InstalledDiscoveryQueryDefinition,
  runtime_bundle_cid : String,
  retain_cleanup : (() -> Bool) -> Unit,
  selected_site_current~ : (() -> Bool)?,
) -> NativeLocalHttpDiscoverySite {
  let selected_current = selected_site_current.unwrap_or(() => true)
  {
    connection: self.describe.connection,
    principal: self.principal,
    catalog: {
      catalog: definition.catalog,
      disclose: (resource, current_account) => {
        journal
        .with_original_read(_ => {
          current_account().map(allowed => {
            allowed &&
            self.discovery_visible(journal, resource) &&
            selected_current()
          })
        })
        .map_err(_ => "ResourceDiscoveryDenied")
        .bind(value => value)
      },
    },
    read: async fn(input, subject, current_account, live, on_stop) noraise {
      let authorize = () => {
        live() &&
        current_account() &&
        self.discovery_visible(journal, input.resource)
      }
      let entered = Ref(false)
      let account_current = () => {
        if entered.val {
          authorize()
        } else {
          journal.with_original_read(_ => authorize()) is Ok(true)
        }
      }
      let access : NativeLocalHttpSourceAccess = {
        live,
        current: account_current,
        owner: Discovery({ journal, authorize, entered, on_stop, }),
      }
      let current = () => access.site_current(journal, None, selected_current)
      guard current() else { return Err(DiscoveryDenied) }
      let codec = match (definition.prepare)(input, subject) {
        Ok(codec) => codec
        Err(issue) => return Err(DiscoveryCodec(issue))
      }
      let remaining = Ref(
        2L * definition.describe_bytes.to_int64() + input.max_bytes.to_int64(),
      )
      let outcome = drive_native_local_discovery_query(codec, async fn(
        request,
        ordinal,
      ) noraise {
        guard current() else { return Err(DiscoveryDenied) }
        guard operations
          .iter()
          .find_first(operation => operation.name == request.operation)
          is Some(declared) else {
          return Err(DiscoveryRejected(codec.rejection_code))
        }
        let (path, route) = match declared.route {
          FixedPath(path, route) => (path, route)
          SelectedExactPath(_) if ordinal < 2 &&
            request.operation == codec.describe.operation =>
            (codec.describe.path, @connector_io.CredentialReadRoute::ExactPath)
          SelectedExactPath(_) =>
            return Err(DiscoveryRejected(codec.rejection_code))
        }
        let operation = (declared.request)(path)
        guard operation.verb is Get else {
          return Err(DiscoveryRejected(codec.rejection_code))
        }
        let response_max = if ordinal == 2 {
          input.max_bytes
        } else {
          definition.describe_bytes
        }
        let max_bytes = Int64::min(remaining.val, response_max.to_int64()).to_int()
        guard max_bytes > 0 else { return Err(DiscoveryCapacity) }
        let scope = self.read_scope(
          subject.invocation_cid,
          runtime_bundle_cid,
          request.operation,
        )
        let scope = {
          ..scope,
          dispatch_request_cid: http_source_binding_cid([
            subject.dispatch_cid,
            request.operation,
            ordinal.to_string(),
          ]),
        }
        let physical = transport()
        let credential : Ref[NativeLocalHttpSourceToken?] = Ref(None)
        let exchange = prepare_native_local_http_source_exchange(
          journal,
          issuer,
          operation,
          scope,
          route,
          1,
          access,
          selected_site_current~,
          native_local_http_source_send(physical, scope, access, credential),
        )
        let observed = (exchange.exchange)(
          {
            operation: request.operation,
            verb: Get,
            path: request.path,
            body: request.body,
            headers: [],
            response_headers: [],
            max_request_bytes: operation.max_request_bytes,
            max_response_bytes: max_bytes,
          },
          ordinal,
          current,
          body => {
            remaining.val -= body.length().to_int64()
            body.length() <= max_bytes
          },
        )
        if observed is Err(issue) {
          invalidate_confirmed_http_source_token(issue, credential.val)
        }
        let returned_grant = () => {
          clear_native_local_http_source_token(credential)
          (exchange.returned_grant)()
        }
        if !(physical.finish)() {
          let mut returned = false
          retain_cleanup(() => {
            if !returned {
              returned = (physical.close)()
            }
            guard returned else { return false }
            match returned_grant() {
              Some(grant) =>
                journal.retain_discovery_credential_for_close(
                  issuer.database,
                  grant,
                )
              None => true
            }
          })
          return Err(DiscoveryCleanupPending)
        }
        if returned_grant() is Some(grant) &&
          !journal.retire_discovery_credential(grant) {
          let retain_return = () => {
            journal.retain_discovery_credential_for_close(
              issuer.database,
              grant,
            )
          }
          if !retain_return() {
            retain_cleanup(retain_return)
          }
          return Err(DiscoveryCleanupPending)
        }
        match observed {
          Ok((reply, true)) => Ok(reply.response)
          Ok((_, false)) => Err(DiscoveryCapacity)
          Err(issue) =>
            match issue.source_failure(physical.failure) {
              HttpCredentialDenied | AccountDenied => Err(DiscoveryDenied)
              HttpResponseLimit => Err(DiscoveryCapacity)
              HttpStatus(_) => Err(DiscoveryRejected(codec.rejection_code))
              _ => Err(DiscoveryTransport)
            }
        }
      }) catch {
        _ => Err(Physical(DiscoveryTransport))
      }
      match outcome {
        Ok(value) if current() => Ok(value)
        Ok(_) => Err(DiscoveryDenied)
        Err(Physical(issue)) => Err(issue)
        Err(Codec(issue)) => Err(DiscoveryCodec(issue))
        Err(Rejected | Incomplete) =>
          Err(DiscoveryRejected(codec.rejection_code))
      }
    },
  }
}

///|
// Retaining a physically returned grant does not enter SQLite or acquire
// authority. Only the same Host's existing close can spend this cleanup loan.
fn NativeLocalJournalCapture::retain_discovery_credential_for_close(
  self : Self,
  database : @sqlite.Database,
  grant : @credential_resource.NativeReturnedSourceReadGrant,
) -> Bool {
  guard self.opening is JournalAcquired(host) &&
    !host.database_closed &&
    physical_equal(host.database, database) else {
    return false
  }
  host.returned_discovery_credentials.push(grant)
  true
}

///|
fn NativeLocalJournalCapture::retire_discovery_credential(
  self : Self,
  grant : @credential_resource.NativeReturnedSourceReadGrant,
) -> Bool {
  self.with_original_read(host => {
    self.with_original_journal_queries((_, queries) => {
      host
      .retire_discovery_credential_in_read(grant, queries.operation_access())
      .map_err(issue => Journal(issue))
    })
  })
  is Ok(Ok(_))
}

///|
fn NativeLocalHostConnection::retire_discovery_credential_in_read(
  self : Self,
  grant : @credential_resource.NativeReturnedSourceReadGrant,
  operations : NativeClientJournalOperationAccess,
) -> Result[Unit, NativeClientRunJournalIssue] {
  let access = self.journal.source_read_retirement_access(operations)
  self.journal.transaction_with_reads(
    () => {
      grant.retire_in_terminal_write(access).map_err(issue => Physical(issue))
    },
    reads=Some(operations.reads),
  )
}
