///|
type InstalledKeyedContentExchange[Charge] = async (
  @connector_io.Request,
  Int32,
) -> Result[(@connector_io.Receipt, Charge), NativeLocalSourceReadFailure] noraise

///|
fn keyed_http_read_remaining_ms(
  current : Bool,
  started : Int64,
  deadline : Int64,
  now : Int64,
) -> Result[Int64, NativeLocalSourceReadFailure] {
  guard current && now >= started else { return Err(SourceUnavailable) }
  guard now < deadline else { return Err(HttpDurationLimit) }
  Ok(deadline - now)
}

///|
fn keyed_http_lookup_failure(
  issue : @host.ClientKeyedRequestIssue,
) -> NativeLocalSourceReadFailure {
  match issue {
    LookupLimit("duration_ms") | Physical(DurationLimit) => HttpDurationLimit
    LookupLimit(
      "network_attempts"
      | "request_bytes_per_attempt"
      | "total_request_bytes",
    )
    | Physical(AttemptLimit) => HttpRequestLimit
    LookupLimit("total_response_wire_bytes" | "total_response_decoded_bytes") =>
      HttpResponseLimit
    _ => SourceUnavailable
  }
}

///|
async fn[Charge] read_installed_keyed_http_media(
  prepared : @local.InstalledHttpKeyedMetadata,
  exchange : InstalledKeyedContentExchange[Charge],
  consume_metadata : (Charge) -> Result[Unit, NativeLocalSourceReadFailure],
) -> Result[
  (@local.InstalledHttpKeyedMedia, @connector_io.Receipt, Charge),
  NativeLocalSourceReadFailure,
] noraise {
  let (original, charge) = match exchange(prepared.request, 0) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  if consume_metadata(charge) is Err(issue) {
    return Err(issue)
  }
  let media = match (prepared.accept)(original) {
    Ok(value) => value
    Err(issue) => return Err(installed_http_source_codec_failure(issue))
  }
  exchange(media.request, 1).map(pair => (media, pair.0, pair.1))
}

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
  selected_site_current~ : (() -> Bool)?,
) -> async (NativeLocalSiteKeyedRequest) -> NativeLocalSiteKeyedOutcome noraise {
  async fn(input) noraise {
    let refused : NativeLocalSiteKeyedOutcome = {
      capture: None,
      close: () => true,
      stopped: true,
      failure: None,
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
    guard access.owner is SourceRun(scope) else { return refused }
    let current = () => (access.current)() && (input.current)()
    let cleanup = NativeLocalHttpSourceCleanup::new()
    let stop = () => cleanup.close()
    let attempt_scope = http_source_binding_cid([
      "actql-keyed-row-source-read/0.1",
      @host.client_request_scope_cid(input.request_identity),
      input.source,
    ])
    let bounds = self.budget.bounds
    let run = match
      @rows.start_accounted_keyed_row_acquisition(
        acquisition,
        attempt_scope,
        _ => current(),
        input.ledger,
        2L * bounds.page.max_bytes.to_int64(),
        bounds.execution_bytes,
        _ => stop(),
      ) {
      Ok(run) => run
      Err(issue) =>
        return {
          ..refused,
          failure: Some(native_local_http_source_charge_failure(issue)),
        }
    }
    let close = () => stop() && @rows.close_accounted_row_run(run) is Ok(_)
    let metadata = NativeLocalSiteReadMetadata::{
      resource,
      authority: self.describe.source_authority(),
    }
    let selected_current = selected_site_current.unwrap_or(() => true)
    let current_site = () => {
      access.site_current(journal, Some(metadata), selected_current)
    }
    let reference_issuer = @values.bind_reference_domains(
      reference,
      input.issuer,
    )
    let result : Result[
      @rows.RowKeyedSourceCapture,
      NativeLocalSourceReadFailure,
    ] = (async fn() -> Result[
      @rows.RowKeyedSourceCapture,
      NativeLocalSourceReadFailure,
    ] noraise {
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
        return Err(SourceUnavailable)
      }
      guard (input.locate)() is Ok(locator) && current() else {
        return Err(SourceUnavailable)
      }
      let prepared = match (definition.prepare)(key, locator) {
        Ok(value) => value
        Err(issue) => return Err(installed_http_source_codec_failure(issue))
      }
      let invocation_cid = http_source_binding_cid([attempt_scope, wire])
      let started = native_file_monotonic_now()
      let allowance = match
        @host.client_keyed_request_remaining_ms(input.request, started) {
        Ok(remaining) if remaining > 0L => remaining
        Ok(_) => return Err(HttpDurationLimit)
        Err(issue) => return Err(keyed_http_lookup_failure(issue))
      }
      let read_deadline = started + allowance
      let read_remaining = now => {
        keyed_http_read_remaining_ms(current(), started, read_deadline, now)
      }
      let within_read = () => {
        read_remaining(native_file_monotonic_now()) is Ok(_)
      }
      let physical = transport()
      let credential : Ref[NativeLocalHttpSourceToken?] = Ref(None)
      let grants : Array[
        () -> @credential_resource.NativeReturnedSourceReadGrant?,
      ] = []
      cleanup.retain(() => {
        guard (physical.close)() else { return false }
        clear_native_local_http_source_token(credential)
        for grant in grants {
          if grant() is Some(original) {
            (scope.retain_returned_credential)(original)
          }
        }
        true
      })
      let exchange : InstalledKeyedContentExchange[@rows.RowPageCharge] = async fn(
        request,
        ordinal,
      ) noraise {
        let declared = definition.operation
        guard request.operation == declared.name &&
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
          return Err(HttpInvalidResponse)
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
        let now = native_file_monotonic_now()
        let allowance = match read_remaining(now) {
          Ok(remaining) => remaining
          Err(issue) => return Err(issue)
        }
        // The original grant still owns authorization. Narrow only its
        // transport expiry with the checked keyed Work's remaining time.
        let deadline = @env.now().reinterpret_as_int64() + allowance
        let exchange = prepare_native_local_http_source_exchange(
          journal,
          issuer,
          original,
          scope,
          route,
          1,
          access,
          selected_site_current~,
          metadata=Some(metadata),
          native_local_http_source_send(
            physical,
            scope,
            access,
            credential,
            deadline_ms=deadline,
          ),
        )
        grants.push(exchange.returned_grant)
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
        if @host.observe_client_keyed_request_attempt(
            input.request,
            request_bytes,
            now,
          )
          is Err(issue) {
          return Err(keyed_http_lookup_failure(issue))
        }
        if @rows.begin_keyed_row_run_response_attempt(run, acquisition)
          is Err(issue) {
          return Err(
            match issue {
              Physical(AttemptLimit) => HttpRequestLimit
              Physical(DurationLimit) => HttpDurationLimit
              issue => native_local_http_source_charge_failure(issue)
            },
          )
        }
        observe_native_local_http_source_row(
          exchange,
          request,
          ordinal,
          within_read,
          body => {
            let charge = @rows.charge_row_run_page(run, body)
            match
              @host.observe_client_keyed_response(
                input.request,
                body.length().to_int64(),
                0L,
                native_file_monotonic_now(),
              ) {
              Ok(_) => charge
              Err(LookupLimit("total_response_wire_bytes")) =>
                Err(@rows.Physical(TransferLimit))
              Err(LookupLimit("duration_ms")) =>
                Err(@rows.Physical(DurationLimit))
              Err(_) => Err(@rows.InvalidState)
            }
          },
          credential,
        )
        .map(pair => (pair.0.response, pair.1))
        .map_err(issue => issue.source_failure(physical.failure))
      }
      let (media, original_media, media_charge) = match
        read_installed_keyed_http_media(prepared, exchange, charge => {
          match @rows.consume_row_run_observation_charge(run, charge) {
            Ok(_) if current_site() => Ok(())
            Ok(_) => Err(SourceUnavailable)
            Err(issue) => Err(native_local_http_source_charge_failure(issue))
          }
        }) {
        Ok(value) => value
        Err(issue) => return Err(issue)
      }
      let verified = match
        (media.accept)(
          original_media,
          input.charge_verification,
          within_read,
          yield_turn,
        ) {
        Ok(value) => value
        Err(issue) => return Err(installed_http_source_codec_failure(issue))
      }
      guard within_read() && stop() && current_site() else {
        return Err(SourceUnavailable)
      }
      let captured = match
        (input.capture_content)(
          original_media.response.body,
          verified.media_type,
          verified.digest,
          invocation_cid,
        ) {
        Ok(value) => value
        Err(issue) => return Err(issue)
      }
      let content = @json.parse(captured) catch {
        _ => return Err(SourceUnavailable)
      }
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
      match
        @host.observe_client_keyed_response(
          input.request,
          0L,
          rows.length().to_int64(),
          native_file_monotonic_now(),
        ) {
        Ok(_) => ()
        Err(issue) => return Err(keyed_http_lookup_failure(issue))
      }
      if @rows.begin_charged_row_run_keyed_page(run, media_charge, rows)
        is Err(issue) {
        return Err(native_local_http_source_charge_failure(issue))
      }
      while true {
        match @rows.advance_row_run_keyed_page(run, 4096) {
          Ok(KeyedPageComplete(..)) => break
          Ok(KeyedPageContinue(..)) if yield_turn() => ()
          _ => return Err(SourceUnavailable)
        }
      }
      guard current() else { return Err(SourceUnavailable) }
      if @host.finish_client_keyed_request_io(
          input.request,
          native_file_monotonic_now(),
        )
        is Err(issue) {
        return Err(keyed_http_lookup_failure(issue))
      }
      guard @rows.finish_row_run(run) is Ok(_) else {
        return Err(SourceUnavailable)
      }
      @rows.retain_keyed_row_run(run).map_err(_ => SourceUnavailable)
    })()
    if result is Err(_) {
      @host.fail_client_keyed_request_io(input.request)
    }
    {
      capture: result.to_option(),
      close,
      stopped: stop(),
      failure: match result {
        Ok(_) => None
        Err(issue) => Some(issue)
      },
    }
  }
}
