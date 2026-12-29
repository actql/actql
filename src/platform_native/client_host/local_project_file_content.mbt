///|
fn project_file_reference_scope(
  binding : NativeLocalProjectListingCatalog,
  authority_scope_cid : String,
) -> @values.ResourceReferenceScope {
  let boundary = binding.catalog.scope_cid
  {
    provider_namespace: "local",
    resource_kind: "file",
    provider_identity_cid: boundary,
    authority_scope_cid,
    boundary_cid: boundary,
  }
}

///|
fn project_file_resource(
  binding : NativeLocalProjectListingCatalog,
  scope : String,
  path : String,
) -> Json {
  let original = project_file_reference_scope(binding, scope)
  let identity : Json = { "path": path, "root_scope": original.boundary_cid }
  {
    "$actql_ref": "resource",
    "authority_scope_cid": original.authority_scope_cid,
    "boundary_cid": original.boundary_cid,
    "identity_cid": "sha256:" + @sha.hex(@utf8.encode(identity.stringify())),
    "provider_identity_cid": original.provider_identity_cid,
    "provider_namespace": original.provider_namespace,
    "resource_kind": original.resource_kind,
    "version": "actql-resource-ref/0.1",
  }
}

///|
fn project_file_run_window_current(
  started : Int64,
  remaining : Int64,
  now : Int64,
) -> Bool {
  started >= 0L && now >= started && now - started < remaining
}

///|
fn project_file_keyed_run_window(
  definition : @publication.PublicationContract,
) -> () -> Bool {
  // Use one elapsed clock for the complete lookup. Opening the next body
  // does not renew the original Run's wall-clock deadline.
  let started = native_file_monotonic_now()
  guard @publication.run_definition_lifetime(definition) is Some((_, until)) &&
    @values.timestamp_epoch_milliseconds(until) is Some(run_until) &&
    @clock.read(false) is Ok(clock) &&
    clock.milliseconds() is Some(opened_at) &&
    opened_at >= 0L &&
    opened_at < run_until else {
    return () => false
  }
  let remaining = run_until - opened_at
  () => {
    project_file_run_window_current(
      started,
      remaining,
      native_file_monotonic_now(),
    )
  }
}

///|
fn project_file_body_window_current(started : Int64, now : Int64) -> Bool {
  started >= 0L &&
  now >= started &&
  now - started <= project_file_listing_limits.max_duration_ms.to_int64()
}

///|
async fn read_project_file_content(
  input : NativeLocalSiteKeyedRequest,
  binding : NativeLocalProjectListingCatalog,
  journal : NativeLocalJournalCapture,
  scope : String,
  project_current : () -> Bool,
  primitives : @filesystem.LocalRootPrimitives?,
) -> NativeLocalSiteKeyedOutcome noraise {
  let refused : NativeLocalSiteKeyedOutcome = {
    capture: None,
    close: () => true,
    stopped: true,
    failure: None,
  }
  let timed_out = { ..refused, failure: Some(SourceUnavailable), }
  let access = input.http_access
  let current = access.current
  let started = native_file_monotonic_now()
  let before_deadlines = () => {
    (input.before_run_deadline)() &&
    project_file_body_window_current(started, native_file_monotonic_now())
  }
  // The individual body clock controls this physical read, not the lifetime
  // of a ResourceRef or ContentRef already returned to the owning Run.
  let reading = () => current() && before_deadlines()
  let limits = project_file_listing_limits
  guard input.page_bytes > 0 &&
    physical_equal(input.declaration, binding.catalog.declaration) &&
    reading() &&
    input.row_acquisition() is Ok(acquisition) &&
    @rows.keyed_row_acquisition_target(acquisition) is Ok(("contents", columns)) &&
    @host.client_keyed_request_wire(input.request, input.page_bytes, 4096, 16)
    is Ok(wire) &&
    @reader.admit_keyed_file_content_key(wire) is Some(key) &&
    (input.locate)() is Ok(path) &&
    @utf8.encode(path).length() <= limits.max_path_bytes &&
    path.split("/").all(part => !part.is_empty() && part != "." && part != "..") &&
    key.resource == project_file_resource(binding, scope, path) &&
    native_local_input_file_location(binding.catalog.directory(), path)
    is Some((parent, name)) else {
    return if before_deadlines() { refused } else { timed_out }
  }
  let attempt_scope = http_source_binding_cid([
    "actql-keyed-row-source-read/0.1",
    @host.client_request_scope_cid(input.request_identity),
    input.source,
  ])
  let resource_wire = key.resource.stringify()
  let reference = @values.bind_reference_issuer(
    (_, wire) => wire == resource_wire,
    _ => current(),
  )
  let issuer = @values.bind_reference_domains(reference, input.issuer)
  let cleanup = NativeLocalHttpSourceCleanup::new()
  let run : Ref[@rows.RowRun?] = Ref(None)
  let stopped = Ref(true)
  let stop = () => {
    if !stopped.val {
      stopped.val = cleanup.close()
    }
    stopped.val
  }
  let close = () => {
    stop() &&
    (match run.val {
      Some(run) => @rows.close_accounted_row_run(run) is Ok(_)
      None => true
    })
  }
  let opened : Result[
    Result[
      (@rows.RowRun, Bytes, @rows.RowPageCharge),
      NativeLocalSourceReadFailure,
    ],
    NativeClientValuesWorkIssue,
  ] = access.with_original_read_authorization(
    journal,
    authorized => {
      if authorized() is Err(issue) {
        return Err(
          if issue is SourceAccountDenied {
            AccountDenied
          } else {
            SourceUnavailable
          },
        )
      }
      // The Root belongs to this borrowed Read, including on an early refusal.
      // Only the owned bytes and page charge may cross the return boundary.
      stopped.val = false
      defer ignore(stop())
      guard reading() &&
        project_current() &&
        cleanup.open_root(parent, 512, false, primitives) is Ok(root) &&
        root.observe_file_component(name) is Ok(original) &&
        original.generation() is Ok(generation) &&
        original.modified() is Ok((seconds, nanos)) else {
        return Err(SourceUnavailable)
      }
      let size = generation.size
      guard size >= 0L && size <= project_file_max_body_bytes.to_int64() else {
        return Err(FileReadLimit(TransferLimit))
      }
      if !binding.content_version {
        let preimage = @physical_files.project_file_metadata_version_wire(
          size,
          seconds,
          nanos.to_int64(),
        )
        if key.version != "sha256:" + @sha.hex(preimage) {
          return Err(SourceUnavailable)
        }
      }
      let extent = input.page_bytes.to_int64()
      let opened = match
        @rows.start_accounted_keyed_row_acquisition(
          acquisition,
          attempt_scope,
          _ => current(),
          input.ledger,
          size,
          2L * size + extent + 65536L,
          _ => stop(),
        ) {
        Ok(value) => value
        Err(issue) => return Err(native_local_http_source_charge_failure(issue))
      }
      run.val = Some(opened)
      guard reading() &&
        @rows.begin_keyed_row_run(opened, reference_issuer=Some(issuer))
        is Ok(_) &&
        @host.observe_client_keyed_request_attempt(
          input.request,
          @utf8.encode(wire).length().to_int64(),
          native_file_monotonic_now(),
        )
        is Ok(_) &&
        @rows.begin_keyed_row_run_response_attempt(opened, acquisition) is Ok(_) else {
        return Err(SourceUnavailable)
      }
      let body = local_adoption_reader_result(
        original.open_reader_with_custody(),
      ).bind(reader => {
        local_adoption_read_reader(reader, generation, original=Some(original))
      })
      match body {
        Err(ReadAcquisitionFailure(failure)) =>
          cleanup.retain(() => failure.retry_cleanup() is Ok(_))
        Err(ReadPending(reader, _)) =>
          cleanup.retain(() => reader.close() is Ok(_))
        _ => ()
      }
      guard reading() && body is Ok((bytes, _)) else {
        return Err(SourceUnavailable)
      }
      charge_project_file_content(input, opened, bytes).bind(charge => {
        guard original.check_current() is Ok(_) &&
          authorized() is Ok(_) &&
          reading() &&
          project_current() else {
          return Err(SourceUnavailable)
        }
        Ok((opened, bytes, charge))
      })
    },
    metadata=None,
  )
  let returned = stopped.val
  let result = match opened {
    Ok(Ok((run, bytes, charge))) if returned && reading() =>
      finish_project_file_content(
        input, binding, run, key, path, columns, bytes, charge, wire, attempt_scope,
        reading,
      )
    Ok(Err(failure)) => Err(failure)
    Err(SourceAccountDenied) => Err(AccountDenied)
    _ => Err(SourceUnavailable)
  }
  if result is Err(_) {
    @host.fail_client_keyed_request_io(input.request)
  }
  {
    capture: result.to_option(),
    close,
    stopped: returned,
    failure: match result {
      Ok(_) => None
      Err(issue) => Some(issue)
    },
  }
}

///|
fn charge_project_file_content(
  input : NativeLocalSiteKeyedRequest,
  run : @rows.RowRun,
  bytes : Bytes,
) -> Result[@rows.RowPageCharge, NativeLocalSourceReadFailure] {
  let size = bytes.length()
  match
    @host.observe_client_keyed_response(
      input.request,
      size.to_int64(),
      0L,
      native_file_monotonic_now(),
    ) {
    Ok(_) => ()
    Err(issue) => return Err(keyed_http_lookup_failure(issue))
  }
  // The original file may span multiple receive pages. The last ticket is
  // consumed by the one keyed row; its derived wire is not another read.
  let chunk_bytes = input.page_bytes
  let mut offset = 0
  while size - offset > chunk_bytes {
    let next = offset + chunk_bytes
    match
      @rows.charge_row_run_page(run, bytes[offset:next].to_owned()).bind(charge => {
        @rows.consume_row_run_observation_charge(run, charge)
      }) {
      Ok(_) => ()
      Err(issue) => return Err(native_local_http_source_charge_failure(issue))
    }
    offset = next
  }
  @rows.charge_row_run_page(run, bytes[offset:].to_owned()).map_err(
    native_local_http_source_charge_failure,
  )
}

///|
fn finish_project_file_content(
  input : NativeLocalSiteKeyedRequest,
  binding : NativeLocalProjectListingCatalog,
  run : @rows.RowRun,
  key : @reader.KeyedFileContentKey,
  path : String,
  columns : Array[String],
  bytes : Bytes,
  charge : @rows.RowPageCharge,
  wire : String,
  attempt_scope : String,
  current : () -> Bool,
) -> Result[@rows.RowKeyedSourceCapture, NativeLocalSourceReadFailure] {
  guard current() && (input.charge_verification)(bytes.length()) is Ok(_) else {
    return Err(SourceUnavailable)
  }
  let digest = "sha256:" + @sha.hex(bytes)
  guard !binding.content_version || key.version == digest else {
    return Err(SourceUnavailable)
  }
  let mime = project_file_media_type(path)
  let invocation = http_source_binding_cid([attempt_scope, wire])
  let captured = match
    (input.capture_content)(bytes, mime, digest, invocation) {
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
  if columns.contains("path") {
    row["path"] = Json(path)
  }
  if columns.contains("media_type") {
    row["media_type"] = Json(mime)
  }
  let response = @utf8.encode(Json::array([Json::object(row)]).stringify())
  match
    @host.observe_client_keyed_response(
      input.request,
      0L,
      response.length().to_int64(),
      native_file_monotonic_now(),
    ) {
    Ok(_) => ()
    Err(issue) => return Err(keyed_http_lookup_failure(issue))
  }
  match @rows.begin_charged_row_run_keyed_page(run, charge, response) {
    Ok(_) => ()
    Err(issue) => return Err(native_local_http_source_charge_failure(issue))
  }
  while current() {
    match @rows.advance_row_run_keyed_page(run, 4096) {
      Ok(KeyedPageComplete(..)) => {
        guard @host.finish_client_keyed_request_io(
            input.request,
            native_file_monotonic_now(),
          )
          is Ok(_) &&
          @rows.finish_row_run(run) is Ok(_) else {
          return Err(SourceUnavailable)
        }
        return @rows.retain_keyed_row_run(run).map_err(_ => SourceUnavailable)
      }
      Ok(KeyedPageContinue(..)) => ()
      Err(issue) => return Err(native_local_http_source_charge_failure(issue))
    }
  }
  Err(SourceUnavailable)
}
