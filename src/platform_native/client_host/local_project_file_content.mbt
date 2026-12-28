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
  let access = input.http_access
  let current = access.current
  let limits = project_file_listing_limits
  guard input.page_bytes > 0 &&
    physical_equal(input.declaration, binding.catalog.declaration) &&
    current() else {
    input.record_project_file_failure("select-site", () => {
      "OriginalSourceBindingUnavailable"
    })
    return refused
  }
  guard input.observe_project_file_failure(
      "bind-request",
      input.row_acquisition(),
      project_file_row_failure_kind,
    )
    is Ok(acquisition) else {
    return refused
  }
  guard @rows.keyed_row_acquisition_target(acquisition)
    is Ok(("contents", columns)) &&
    @host.client_keyed_request_wire(input.request, input.page_bytes, 4096, 16)
    is Ok(wire) &&
    @reader.admit_keyed_file_content_key(wire) is Some(key) &&
    (input.locate)() is Ok(path) &&
    @utf8.encode(path).length() <= limits.max_path_bytes &&
    path.split("/").all(part => !part.is_empty() && part != "." && part != "..") &&
    key.resource == project_file_resource(binding, scope, path) &&
    native_local_input_file_location(binding.catalog.directory(), path)
    is Some((parent, name)) else {
    input.record_project_file_failure("locate", () => {
      "OriginalSourceBindingUnavailable"
    })
    return refused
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
      if input.observe_project_file_failure(
          "authorize-read",
          authorized(),
          project_file_authorization_failure_kind,
        )
        is Err(issue) {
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
      guard current() && project_current() else {
        input.record_project_file_failure("open-reader", () => {
          "ReadOrProjectNotCurrent"
        })
        return Err(SourceUnavailable)
      }
      guard input.observe_project_file_failure(
          "open-root",
          cleanup.open_root(parent, 512, false, primitives),
          project_file_adoption_failure_kind,
        )
        is Ok(root) &&
        input.observe_project_file_failure(
          "observe-file",
          root.observe_file_component(name),
          project_file_filesystem_failure_kind,
        )
        is Ok(original) &&
        input.observe_project_file_failure(
          "observe-generation",
          original.generation(),
          project_file_filesystem_failure_kind,
        )
        is Ok(generation) &&
        input.observe_project_file_failure(
          "observe-modified",
          original.modified(),
          project_file_filesystem_failure_kind,
        )
        is Ok((seconds, nanos)) else {
        return Err(SourceUnavailable)
      }
      let size = generation.size
      guard size >= 0L && size <= project_file_max_body_bytes.to_int64() else {
        input.record_project_file_failure("admit-file-size", () => {
          "FileReadLimit(TransferLimit)"
        })
        return Err(FileReadLimit(TransferLimit))
      }
      if !binding.content_version {
        let preimage = @physical_files.project_file_metadata_version_wire(
          size,
          seconds,
          nanos.to_int64(),
        )
        if key.version != "sha256:" + @sha.hex(preimage) {
          input.record_project_file_failure("check-version", () => {
            "VersionMismatch"
          })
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
        Err(issue) => {
          input.record_project_file_failure("reserve-reader", () => {
            project_file_row_failure_kind(issue)
          })
          return Err(native_local_http_source_charge_failure(issue))
        }
      }
      run.val = Some(opened)
      guard input.observe_project_file_failure(
          "open-row-run",
          @rows.begin_keyed_row_run(opened, reference_issuer=Some(issuer)),
          project_file_row_failure_kind,
        )
        is Ok(_) &&
        input.observe_project_file_failure(
          "observe-request",
          @host.observe_client_keyed_request_attempt(
            input.request,
            @utf8.encode(wire).length().to_int64(),
            native_file_monotonic_now(),
          ),
          project_file_lookup_failure_kind,
        )
        is Ok(_) &&
        input.observe_project_file_failure(
          "open-response-attempt",
          @rows.begin_keyed_row_run_response_attempt(opened, acquisition),
          project_file_row_failure_kind,
        )
        is Ok(_) else {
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
      guard input.observe_project_file_failure(
          "read-body", body, project_file_adoption_failure_kind,
        )
        is Ok((bytes, _)) else {
        return Err(SourceUnavailable)
      }
      input
      .observe_project_file_failure(
        "charge-body",
        charge_project_file_content(input, opened, bytes),
        project_file_read_failure_kind,
      )
      .bind(charge => {
        guard input.observe_project_file_failure(
            "check-read-return",
            original.check_current(),
            project_file_filesystem_failure_kind,
          )
          is Ok(_) else {
          return Err(SourceUnavailable)
        }
        guard input.observe_project_file_failure(
            "reauthorize-read",
            authorized(),
            project_file_authorization_failure_kind,
          )
          is Ok(_) else {
          return Err(SourceUnavailable)
        }
        guard current() && project_current() else {
          input.record_project_file_failure("check-read-return", () => {
            "FileReadNotCurrent"
          })
          return Err(SourceUnavailable)
        }
        Ok((opened, bytes, charge))
      })
    },
    metadata=None,
  )
  let returned = stopped.val
  let result = match opened {
    Ok(Ok((run, bytes, charge))) if returned && current() =>
      finish_project_file_content(
        input, binding, run, key, path, columns, bytes, charge, wire, attempt_scope,
        current,
      )
    Ok(Err(failure)) => Err(failure)
    Err(issue) => {
      input.record_project_file_failure("return-authorized-read", () => {
        project_file_authorization_failure_kind(issue)
      })
      if issue is SourceAccountDenied {
        Err(AccountDenied)
      } else {
        Err(SourceUnavailable)
      }
    }
    Ok(Ok(_)) => {
      input.record_project_file_failure("return-reader", () => {
        if returned {
          "ReadNotCurrent"
        } else {
          "ReaderReturnUnconfirmed"
        }
      })
      Err(SourceUnavailable)
    }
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
  guard current() else {
    input.record_project_file_failure("verify-body", () => "ReadNotCurrent")
    return Err(SourceUnavailable)
  }
  guard (input.charge_verification)(bytes.length()) is Ok(_) else {
    return Err(SourceUnavailable)
  }
  let digest = "sha256:" + @sha.hex(bytes)
  guard !binding.content_version || key.version == digest else {
    input.record_project_file_failure("verify-body", () => "VersionMismatch")
    return Err(SourceUnavailable)
  }
  let mime = project_file_media_type(path)
  let invocation = http_source_binding_cid([attempt_scope, wire])
  let captured = match
    (input.capture_content)(bytes, mime, digest, invocation) {
    Ok(value) => value
    Err(issue) => {
      input.record_project_file_failure("capture-content", () => {
        project_file_read_failure_kind(issue)
      })
      return Err(issue)
    }
  }
  let content = @json.parse(captured) catch {
    _ => {
      input.record_project_file_failure("decode-capture", () => "InvalidJson")
      return Err(SourceUnavailable)
    }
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
    Err(issue) => {
      input.record_project_file_failure("observe-response", () => {
        project_file_lookup_failure_kind(issue)
      })
      return Err(keyed_http_lookup_failure(issue))
    }
  }
  match @rows.begin_charged_row_run_keyed_page(run, charge, response) {
    Ok(_) => ()
    Err(issue) => {
      input.record_project_file_failure("open-response-page", () => {
        project_file_row_failure_kind(issue)
      })
      return Err(native_local_http_source_charge_failure(issue))
    }
  }
  while current() {
    match @rows.advance_row_run_keyed_page(run, 4096) {
      Ok(KeyedPageComplete(..)) => {
        guard input.observe_project_file_failure(
            "finish-request-io",
            @host.finish_client_keyed_request_io(
              input.request,
              native_file_monotonic_now(),
            ),
            project_file_lookup_failure_kind,
          )
          is Ok(_) &&
          input.observe_project_file_failure(
            "finish-row-run",
            @rows.finish_row_run(run),
            project_file_row_failure_kind,
          )
          is Ok(_) else {
          return Err(SourceUnavailable)
        }
        return input
          .observe_project_file_failure(
            "retain-response",
            @rows.retain_keyed_row_run(run),
            project_file_row_failure_kind,
          )
          .map_err(_ => SourceUnavailable)
      }
      Ok(KeyedPageContinue(..)) => ()
      Err(issue) => {
        input.record_project_file_failure("advance-response-page", () => {
          project_file_row_failure_kind(issue)
        })
        return Err(native_local_http_source_charge_failure(issue))
      }
    }
  }
  input.record_project_file_failure("advance-response-page", () => {
    "ReadNotCurrent"
  })
  Err(SourceUnavailable)
}
