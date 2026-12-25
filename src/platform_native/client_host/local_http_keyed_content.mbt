///|
type InstalledKeyedContentExchange = async (@connector_io.Request, Int32) -> Result[
  (@connector_io.Receipt, @rows.RowPageCharge),
  Unit,
] noraise

///|
fn[Issue] NativeLocalHttpSourceOriginal::keyed_content_reader(
  self : Self,
  definition : @local.InstalledHttpKeyedContent,
  reference : @values.ReferenceIssuer,
  journal : NativeLocalJournalCapture,
  issuer : @credential_resource.NativeSourceReadCredentialIssuer,
  material : @credential_resource.NativeCredentialMaterial,
  runtime_cid : String,
  transport : () -> NativeLocalHttpSourceTransport[Issue],
  yield_turn : async () -> Bool noraise,
) -> async (NativeLocalSiteKeyedRequest) -> NativeLocalSiteKeyedOutcome noraise {
  async fn(input) noraise {
    let refused : NativeLocalSiteKeyedOutcome = {
      capture: None,
      close: () => true,
      stopped: true,
    }
    guard physical_equal(input.declaration, self.definition.declaration) &&
      (input.current)() &&
      input.row_acquisition() is Ok(acquisition) &&
      @rows.keyed_row_acquisition_target(acquisition) is Ok((resource, columns)) &&
      resource == definition.resource &&
      @reader.keyed_file_content_columns(
        Some(FixedArray::from_array(columns)),
        true,
      )
      is Some(fields) else {
      return refused
    }
    let access = input.http_access
    let current = () => (access.current)() && (input.current)()
    let returns : Array[() -> Bool] = []
    let stop = () => {
      while returns.last() is Some(returned) {
        guard returned() else { return false }
        ignore(returns.pop())
      }
      true
    }
    let attempt_scope = http_source_binding_cid([
      "actql-keyed-row-source-read/0.1",
      @host.client_request_scope_cid(input.request_identity),
      input.source,
    ])
    let bounds = self.budget.bounds
    guard @rows.start_accounted_keyed_row_acquisition(
        acquisition,
        attempt_scope,
        _ => current(),
        input.ledger,
        2L * bounds.page.max_bytes.to_int64(),
        bounds.execution_bytes,
        _ => stop(),
      )
      is Ok(run) else {
      return refused
    }
    let close = () => stop() && @rows.close_accounted_row_run(run) is Ok(_)
    let metadata = NativeLocalSiteReadMetadata::{
      connection: self.describe.connection,
      resource,
      account: self.describe.account,
    }
    let reference_issuer = @values.bind_reference_domains(
      reference,
      input.issuer,
    )
    let result = (async fn() noraise {
      guard @rows.begin_keyed_row_run(
          run,
          reference_issuer=Some(reference_issuer),
        )
        is Ok(_) &&
        @host.client_keyed_request_wire(
          input.request,
          input.page_bytes,
          bounds.page.max_nodes,
          bounds.page.max_depth,
        )
        is Ok(wire) &&
        @reader.admit_keyed_file_content_key(wire) is Some(key) else {
        return None
      }
      guard (input.locate)() is Ok(locator) &&
        current() &&
        (definition.prepare)(key, locator) is Ok(prepared) else {
        return None
      }
      let invocation_cid = http_source_binding_cid([attempt_scope, wire])
      let started = native_file_monotonic_now()
      guard started >= 0L else { return None }
      let read_deadline = started + definition.duration_ms.to_int64()
      let within_read = () => {
        let now = native_file_monotonic_now()
        current() && now >= started && now < read_deadline
      }
      let exchange : InstalledKeyedContentExchange = async fn(
        request,
        ordinal,
      ) noraise {
        let declared = definition.operation
        guard within_read() &&
          request.operation == declared.name &&
          declared.verb is Get &&
          request.verb is Get &&
          request.body.is_empty() &&
          request.max_response_bytes > 0 &&
          request.max_response_bytes <= input.page_bytes &&
          @connector_io.credential_request_target(request.path) is Some(target) &&
          declared.route is FixedPath(path, route) &&
          @connector_io.CredentialReadTarget::{ route, target, }.matches_path(
            path,
          ) &&
          request.response_headers == declared.response_headers &&
          request.headers
          .iter()
          .all(header => {
            declared.request_headers.any(allowed => allowed.0 == header.0)
          }) &&
          @connector_io.credential_request_headers(request.headers)
          is Ok(headers) &&
          @connector_io.credential_response_header_names(
            declared.response_headers,
          )
          is Some(response_headers) else {
          return Err(())
        }
        let scope = self.read_scope(
          invocation_cid,
          runtime_cid,
          request.operation,
        )
        let scope = {
          ..scope,
          dispatch_request_cid: http_source_binding_cid([
            scope.dispatch_request_cid,
            ordinal.to_string(),
          ]),
        }
        let physical = transport()
        let token : Ref[NativeLocalHttpSourceToken?] = Ref(None)
        let send = (physical.exchange)(scope, access)
        let original : @credential_resource.NativeCredentialOperation = {
          resource_origin: self.site.origin,
          operation: request.operation,
          path,
          verb: @http.Get,
          max_request_bytes: 0,
          request_headers: Some(headers),
          response_headers: Some(response_headers),
          credential: material,
        }
        let exchange = prepare_native_local_http_source_exchange(
          journal,
          issuer,
          original,
          scope,
          route,
          1,
          access,
          metadata=Some(metadata),
          async fn(original, bound, allowed) noraise {
            let now = native_file_monotonic_now()
            guard within_read() &&
              @host.client_keyed_request_remaining_ms(input.request, now)
              is Ok(allowance) &&
              allowance > 0L else {
              return Err(@effect.DefinitelyNotSent(None))
            }
            // Grant validity is checked on the original use. Only the
            // physical timeout is narrowed to both existing read allowances.
            let deadline = @env.now().reinterpret_as_int64() +
              Int64::min(allowance, read_deadline - now)
            let physical_request = {
              ..original,
              expires_at_milliseconds: Int64::min(
                original.expires_at_milliseconds,
                deadline,
              ),
            }
            match (physical.resolve)(scope, access, physical_request) {
              Err(issue) => Err(@effect.DefinitelyNotSent(Some(issue)))
              Ok(credential) => {
                token.val = Some(credential)
                match
                  send(physical_request, credential.bytes, bound, () => {
                    within_read() && allowed()
                  }) {
                  Ok(response) => Ok(response)
                  Err(DefinitelyNotSent(issue)) =>
                    Err(DefinitelyNotSent(Some(issue)))
                  Err(PossiblySent(issue)) => Err(PossiblySent(Some(issue)))
                }
              }
            }
          },
        )
        returns.push(() => {
          guard (physical.close)() else { return false }
          if token.val is Some(secret) {
            (secret.clear)()
            token.val = None
          }
          if access.retain_returned_credential is Some(retain) &&
            (exchange.returned_grant)() is Some(grant) {
            retain(grant)
          }
          true
        })
        let now = native_file_monotonic_now()
        let request_wire = Json::object(
          Map([
            ("method", Json("GET")),
            ("target", Json(request.path)),
            (
              "headers",
              Json::array(
                request.headers.map(header => {
                  Json::array([Json(header.0), Json(header.1)])
                }),
              ),
            ),
          ]),
        ).stringify()
        let request_bytes = @utf8.encode(request_wire).length().to_int64()
        guard @host.observe_client_keyed_request_attempt(
            input.request,
            request_bytes,
            now,
          )
          is Ok(_) &&
          @rows.begin_keyed_row_run_response_attempt(run, acquisition) is Ok(_) else {
          return Err(())
        }
        let response = native_local_http_source_row_charge(
          (exchange.exchange)(request, ordinal, within_read, body => {
            let charge = @rows.charge_row_run_page(run, body)
            if @host.observe_client_keyed_response(
                input.request,
                body.length().to_int64(),
                0L,
                native_file_monotonic_now(),
              )
              is Err(_) {
              Err(@rows.InvalidState)
            } else {
              charge
            }
          }),
        )
        if response is Err(issue) {
          invalidate_confirmed_http_source_token(issue, token.val)
        }
        response.map(pair => (pair.0.response, pair.1)).map_err(_ => ())
      }
      guard exchange(prepared.request, 0)
        is Ok((original_metadata, metadata_charge)) &&
        @rows.consume_row_run_observation_charge(run, metadata_charge) is Ok(_) &&
        (prepared.accept)(original_metadata) is Ok(media) &&
        exchange(media.request, 1) is Ok((original_media, media_charge)) &&
        (media.accept)(
          original_media,
          input.charge_verification,
          within_read,
          yield_turn,
        )
        is Ok(verified) &&
        within_read() &&
        stop() &&
        access.metadata_current(journal, metadata) &&
        (input.capture_content)(
          original_media.response.body,
          verified.media_type,
          verified.digest,
          invocation_cid,
        )
        is Ok(captured) else {
        return None
      }
      let content = @json.parse(captured) catch { _ => return None }
      let row = Map([
        ("resource", key.resource),
        ("version", Json(key.version)),
        ("content", content),
      ])
      if fields.name {
        row["name"] = Json(verified.name)
      }
      if fields.media_type {
        row["media_type"] = Json(verified.media_type)
      }
      let rows = @utf8.encode(Json::array([Json::object(row)]).stringify())
      guard @host.observe_client_keyed_response(
          input.request,
          0L,
          rows.length().to_int64(),
          native_file_monotonic_now(),
        )
        is Ok(_) &&
        @rows.begin_charged_row_run_keyed_page(run, media_charge, rows) is Ok(_) else {
        return None
      }
      while true {
        match @rows.advance_row_run_keyed_page(run, 4096) {
          Ok(KeyedPageComplete(..)) => break
          Ok(KeyedPageContinue(..)) if yield_turn() => ()
          _ => return None
        }
      }
      guard current() &&
        @host.finish_client_keyed_request_io(
          input.request,
          native_file_monotonic_now(),
        )
        is Ok(_) &&
        @rows.finish_row_run(run) is Ok(_) else {
        return None
      }
      @rows.retain_keyed_row_run(run).to_option()
    })()
    if result is None {
      @host.fail_client_keyed_request_io(input.request)
    }
    { capture: result, close, stopped: stop(), }
  }
}
