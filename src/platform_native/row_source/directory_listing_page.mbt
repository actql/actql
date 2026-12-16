///|
priv struct NativeDirectoryListingRow {
  item : NativeDirectoryListingItem
  resource : @admitted.ReferenceValue
  modified : String
}

///|
priv struct NativeDirectoryPage {
  rows : Array[NativeDirectoryListingRow]
  mut index : Int32
  mut token : String?
  mut next : String?
  mut row_bytes : Int32
  mut carried : (NativeDirectoryListingRow, Int32)?
}

///|
fn native_directory_listing_row(
  item : NativeDirectoryListingItem,
  issued : @admitted.CheckedValue,
) -> Result[NativeDirectoryListingRow, NativeRelationFileIssue] {
  guard issued.value is @admitted.Reference(resource) &&
    issued.contract.shape is @contract.ResourceRef(resource_kind="file") &&
    @admitted.reference_available(resource) else {
    return Err(ForeignOriginal)
  }
  guard @admitted.epoch_parts_timestamp(
      item.metadata.modified_seconds,
      item.metadata.modified_nanos,
    )
    is Some(modified) else {
    return Err(InvalidInput)
  }
  Ok({ item, resource, modified, })
}

///|
fn emit_native_directory_listing_row(
  row : NativeDirectoryListingRow,
  writer : @encode.Writer,
) -> Unit raise @encode.EncodeFailure {
  let item = row.item
  @encode.begin_object(writer)
  @encode.key(writer, "resource")
  @identity.emit_value(row.resource.envelope, writer)
  @encode.key(writer, "version")
  @encode.string_value(writer, item.version)
  @encode.key(writer, "name")
  @encode.string_value(writer, item.path)
  @encode.key(writer, "path")
  @encode.string_value(writer, item.path)
  @encode.key(writer, "size")
  @encode.string_value(writer, item.metadata.size.to_string())
  @encode.key(writer, "modified_time")
  @encode.string_value(writer, row.modified)
  @encode.key(writer, "media_type")
  @encode.string_value(writer, @rows.local_file_default_media_type(item.path))
  @encode.key(writer, "size_bytes")
  if item.metadata.size <= 9007199254740991L {
    @encode.number_value(writer, item.metadata.size.to_double())
  } else {
    @encode.null_value(writer)
  }
  @encode.key(writer, "modified_at")
  @encode.string_value(writer, row.modified)
  @encode.end_object(writer)
}

///|
fn encode_native_directory_listing_page(
  rows : Array[NativeDirectoryListingRow],
  request_token : String?,
  next_token : String?,
  limits : @rows.RowPageLimits,
) -> Result[Bytes, NativeRelationFileIssue] {
  if rows.length() > limits.max_rows {
    return Err(FileLimit)
  }
  try {
    let writer = @encode.writer(
      limits.max_bytes,
      limits.max_nodes,
      limits.max_depth,
    )
    @encode.begin_object(writer)
    @encode.key(writer, "items")
    @encode.begin_array(writer)
    for row in rows {
      emit_native_directory_listing_row(row, writer)
    }
    @encode.end_array(writer)
    @encode.key(writer, "request_token")
    match request_token {
      None => @encode.null_value(writer)
      Some(token) => @encode.string_value(writer, token)
    }
    @encode.key(writer, "next_token")
    match next_token {
      None => @encode.null_value(writer)
      Some(token) => @encode.string_value(writer, token)
    }
    @encode.end_object(writer)
    Ok(@utf8.encode(@encode.finish(writer)))
  } catch {
    _ => Err(FileLimit)
  }
}

///|
fn NativeRelationFileCapture::listing_provider(
  self : Self,
) -> NativeRelationFileListingProvider? {
  match self.acquisition {
    Some(ManagedFileListingAcquisition(_, _, _, provider))
    | Some(ManagedFileQueryListingAcquisition(_, _, provider)) => Some(provider)
    _ => None
  }
}

///|
fn NativeRelationFileCapture::open_directory(
  self : Self,
  path : String,
  limits : NativeDirectoryListingLimits,
  content_version : Bool,
  now_ms : () -> Int64,
) -> Unit raise FileCaptureStop {
  let root = match
    @files.open_root_in_current_read_context_with_custody(
      path,
      self.limits.diagnostic_ceiling,
    ) {
    Ok(root) => root
    Err(failure) => {
      self.rejected_root = Some(failure)
      raise FileCaptureStop(Filesystem(failure.issue()))
    }
  }
  let directory = new_native_directory_listing(
    root,
    limits,
    () => self.current(),
    now_ms,
    content_version~,
  )
  self.directory = Some(directory)
  self.directory_page = Some({
    rows: [],
    index: 0,
    token: None,
    next: None,
    row_bytes: 0,
    carried: None,
  })
  file_require(directory.open())
  self.phase = DirectoryReading
}

///|
fn NativeRelationFileCapture::submit_directory_page(
  self : Self,
  page : NativeDirectoryPage,
  finished : Bool,
  elapsed : Int64,
) -> Unit raise FileCaptureStop {
  let next = if finished { None } else { Some((page.index + 1).to_string()) }
  let body = file_require(
    encode_native_directory_listing_page(
      page.rows,
      page.token,
      next,
      self.limits.page,
    ),
  )
  file_require(
    @rows.begin_row_run_listing_page(self.run.unwrap(), body, elapsed).map_err(issue => {
      Row(issue)
    }),
  )
  page.next = next
  self.phase = Listing
}

///|
fn NativeRelationFileCapture::begin_directory_page(
  self : Self,
  token : String,
  elapsed : Int64,
) -> Unit raise FileCaptureStop {
  file_require(
    @rows.begin_row_run_listing_request(self.run.unwrap(), Some(token), elapsed).map_err(issue => {
        Row(issue)
      },
    ),
  )
  let page = self.directory_page.unwrap()
  page.index += 1
  page.token = Some(token)
  page.next = None
  page.rows.clear()
  page.row_bytes = 0
  if page.carried is Some((row, bytes)) {
    page.rows.push(row)
    page.row_bytes = bytes
    page.carried = None
  }
  self.phase = DirectoryReading
}

///|
fn NativeRelationFileCapture::advance_directory(
  self : Self,
  elapsed : Int64,
) -> Unit raise FileCaptureStop {
  let directory = self.directory.unwrap()
  let page = self.directory_page.unwrap()
  let limits = self.limits.page
  if page.rows.length() >= limits.max_rows {
    self.submit_directory_page(page, false, elapsed)
    return
  }
  guard file_require(directory.next()) is Some(item) else {
    self.directory = None
    self.transport_complete = true
    self.transport_retired = true
    self.submit_directory_page(page, true, elapsed)
    return
  }
  let provider = self.listing_provider().unwrap()
  let reference = file_require((provider.issue_resource)(item.path))
  if !self.current() {
    raise FileCaptureStop(Unavailable)
  }
  let row = file_require(native_directory_listing_row(item, reference))
  let bytes = try {
    let writer = @encode.measuring_writer(
      limits.max_bytes,
      limits.max_nodes,
      limits.max_depth,
    )
    emit_native_directory_listing_row(row, writer)
    @encode.finish_measurement(writer)
  } catch {
    _ => raise FileCaptureStop(FileLimit)
  }
  // Reserve for either final null or the actual next token. Both are ASCII;
  // rows are already measured with their real JSON escaping and UTF-8 bytes.
  let envelope = file_require(
      encode_native_directory_listing_page([], page.token, None, limits),
    ).length() +
    Int32::max(0, (page.index + 1).to_string().length() + 2 - 4)
  if bytes > limits.max_bytes - envelope {
    raise FileCaptureStop(FileLimit)
  }
  let separators = page.rows.length()
  if bytes > limits.max_bytes - envelope - page.row_bytes - separators {
    page.carried = Some((row, bytes))
    self.submit_directory_page(page, false, elapsed)
    return
  }
  page.rows.push(row)
  page.row_bytes += bytes
}
