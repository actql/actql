///|
/// Callbacks of the original installed Source. The caller retains the Root,
/// response borrow and their cleanup observer. Construction funding includes
/// the writer, a measured pending row and decoded lookahead, and the receiver's
/// live page backing.
pub(all) struct NativeDirectoryListingPorts {
  current : () -> Bool
  before_inventory : (Int, Int) -> Result[Unit, @files.NativeFilesystemIssue]
  before_name : (Int) -> Result[Unit, @files.NativeFilesystemIssue]
  before_page : (@rows.RowRunResponseBorrow, @rows.RowPageLimits) -> Result[
    Unit,
    NativeRelationFileIssue,
  ]
  // Retained increment on the caller's Read, co-held with the active page.
  // project_file funds its issued Reference and version backing separately.
  before_file_hold : (Int64) -> Result[Unit, NativeRelationFileIssue]
  project_file : (
    String,
    @files.NativeOrdinaryFileObservation,
    @files.NativeOrdinaryFileMetadata,
  ) -> Result[(@admitted.CheckedValue, String, String), NativeRelationFileIssue]
}

///|
priv struct NativeDirectoryListingItem {
  file : @files.NativeOrdinaryFileObservation
  path : String
  resource : @admitted.ReferenceValue
  version : String
  media_type : String
  metadata : (Int64, String)
}

///|
priv enum NativeDirectoryListingPhase {
  Build
  Receive(String?)
  Done
  Refused(NativeRelationFileIssue)
}

///|
/// Cursor for sending one directory inventory through the same RowRun.
/// The cursor has no independent physical descriptor or completion authority.
priv struct NativeDirectoryListing {
  run : @rows.RowRun
  borrow : @rows.RowRunResponseBorrow
  mut inventory : @files.NativeDirectoryInventory?
  limits : @rows.RowPageLimits
  ports : NativeDirectoryListingPorts
  project_and_hold : (
    String,
    @files.NativeOrdinaryFileObservation,
    @files.NativeOrdinaryFileMetadata,
  ) -> Result[
    (@admitted.ReferenceValue, String, String),
    NativeRelationFileIssue,
  ]
  mut phase : NativeDirectoryListingPhase
  mut advancing : Bool
  mut ordinal : Int
  mut request : String?
  mut pending : NativeDirectoryListingItem?
  mut lookahead : (@files.NativeDirectoryEntry, String)?
  mut exhausted : Bool
}

///|
/// Start the first request and debit the original response attempt before
/// asking the selected directory for its bounded physical inventory.
fn start_native_directory_listing(
  borrow : @rows.RowRunResponseBorrow,
  before_open : () -> Result[Unit, NativeRelationFileIssue],
  open_directory : () -> Result[
    @files.NativeDirectoryObservation,
    NativeRelationFileIssue,
  ],
  max_entries : Int,
  max_inventory_bytes : Int,
  limits : @rows.RowPageLimits,
  ports : NativeDirectoryListingPorts,
  project_and_hold : (
    String,
    @files.NativeOrdinaryFileObservation,
    @files.NativeOrdinaryFileMetadata,
  ) -> Result[
    (@admitted.ReferenceValue, String, String),
    NativeRelationFileIssue,
  ],
  elapsed_ms : Int64,
) -> Result[NativeDirectoryListing, NativeRelationFileIssue] {
  try {
    if limits.max_rows <= 0 ||
      limits.max_bytes <= 0 ||
      limits.max_nodes <= 0 ||
      limits.max_depth < 3 ||
      elapsed_ms < 0L {
      raise FileCaptureStop(InvalidInput)
    }
    let (run, _) = file_require(
      @rows.row_run_response_original(borrow).map_err(issue => Row(issue)),
    )
    if !(ports.current)() {
      raise FileCaptureStop(Unavailable)
    }
    let complete = @rows.row_run_listing_complete(run)
    let inventory = if complete {
      None
    } else {
      file_require(before_open())
      if !(ports.current)() {
        raise FileCaptureStop(Unavailable)
      }
      file_require(
        @rows.check_row_run_response_borrow_current(borrow).map_err(issue => {
          Row(issue)
        }),
      )
      file_require(
        @rows.begin_row_run_listing_request(run, None, elapsed_ms).map_err(issue => {
          Row(issue)
        }),
      )
      file_require(
        @rows.begin_row_run_response_attempt(borrow).map_err(issue => Row(issue)),
      )
      let directory = file_require(open_directory())
      let inventory = file_require(
        directory
        .capture_command_entries(max_entries, max_inventory_bytes, (
          bytes,
          workspace,
        ) => {
          match (ports.before_inventory)(bytes, workspace) {
            Err(issue) => Err(issue)
            Ok(_) if (ports.current)() &&
              @rows.check_row_run_response_borrow_current(borrow) is Ok(_) =>
              Ok(())
            Ok(_) => Err(@files.GenerationMismatch)
          }
        })
        .map_err(issue => Filesystem(issue)),
      )
      Some(inventory)
    }
    let listing : NativeDirectoryListing = {
      run,
      borrow,
      inventory,
      limits,
      ports,
      project_and_hold,
      phase: Build,
      advancing: false,
      ordinal: 0,
      request: None,
      pending: None,
      lookahead: None,
      exhausted: false,
    }
    if complete {
      // An exact empty selector never opens a walk or consumes a physical
      // attempt. Its original RowRun still has to finish admission.
      listing.finish_response()
    } else {
      listing.check_current()
    }
    Ok(listing)
  } catch {
    FileCaptureStop(issue) => Err(issue)
  }
}

///|
fn NativeDirectoryListing::check_current(
  self : Self,
) -> Unit raise FileCaptureStop {
  if !(self.ports.current)() {
    raise FileCaptureStop(Unavailable)
  }
  file_require(
    @rows.check_row_run_response_borrow_current(self.borrow).map_err(issue => {
      Row(issue)
    }),
  )
  if self.inventory is Some(inventory) {
    file_require(inventory.check_current().map_err(issue => Filesystem(issue)))
  }
}

///|
// Logical admission ends on the same RowRun after the last physical generation
// and current check. Root and cleanup custody stay with the calling owner.
fn NativeDirectoryListing::finish_response(
  self : Self,
) -> Unit raise FileCaptureStop {
  guard @rows.row_run_listing_complete(self.run) &&
    self.pending is None &&
    self.lookahead is None &&
    (self.inventory is None || self.exhausted) else {
    raise FileCaptureStop(ForeignOriginal)
  }
  self.check_current()
  file_require(@rows.finish_row_run(self.run).map_err(issue => Row(issue)))
  // No file references borrow the directory entry frame. Its Root is retained
  // by the provider, separately from this returned inventory backing.
  self.inventory = None
  self.request = None
  self.phase = Done
}

///|
fn NativeDirectoryListing::load_lookahead(
  self : Self,
) -> Unit raise FileCaptureStop {
  if self.lookahead is Some(_) || self.exhausted {
    return
  }
  let inventory = self.inventory.unwrap()
  while true {
    let entry = file_require(
      inventory
      .next(bytes => {
        match (self.ports.before_name)(bytes) {
          Err(issue) => Err(issue)
          Ok(_) if (self.ports.current)() &&
            @rows.check_row_run_response_borrow_current(self.borrow) is Ok(_) =>
            Ok(())
          Ok(_) => Err(@files.GenerationMismatch)
        }
      })
      .map_err(issue => Filesystem(issue)),
    )
    guard entry is Some(entry) else {
      self.exhausted = true
      return
    }
    let (path, kind) = file_require(
      entry.facts().map_err(issue => Filesystem(issue)),
    )
    match kind {
      // Traversal is the Project Source's responsibility. A nested directory
      // cannot be interpreted as an empty or complete subtree here.
      DirectoryEntry => raise FileCaptureStop(Unavailable)
      OtherEntry => continue
      FileEntry => self.lookahead = Some((entry, path))
    }
    return
  }
}

///|
fn NativeDirectoryListing::next_item(
  self : Self,
) -> NativeDirectoryListingItem? raise FileCaptureStop {
  if self.pending is Some(item) {
    self.pending = None
    return Some(item)
  }
  self.load_lookahead()
  guard self.lookahead is Some((entry, path)) else { return None }
  self.lookahead = None
  let file = file_require(
    entry.observe_file().map_err(issue => Filesystem(issue)),
  )
  let metadata = file_require(
    file.metadata().map_err(issue => Filesystem(issue)),
  )
  let modified = @admitted.epoch_parts_timestamp(
    metadata.modified_seconds,
    metadata.modified_nanoseconds,
  ).unwrap_or_else(() => raise FileCaptureStop(InvalidInput))
  let (reference, version, media_type) = file_require(
    (self.project_and_hold)(path, file, metadata),
  )
  self.check_current()
  Some({
    file,
    path,
    resource: reference,
    version,
    media_type,
    metadata: (metadata.size, modified),
  })
}

///|
fn emit_native_directory_listing_item(
  writer : @encode.Writer,
  item : NativeDirectoryListingItem,
) -> Unit raise @encode.EncodeFailure {
  @rows.emit_row_file_listing_item(
    writer,
    item.resource,
    version=item.version,
    name=item.path,
    path=Some(item.path),
    media_type=item.media_type,
    metadata=Some(item.metadata),
  )
}

///|
fn native_directory_listing_envelope_extent(
  request : String?,
  next : String?,
) -> (Int, Int) raise @encode.EncodeFailure {
  // Both tokens derive from checked Int ordinals. This measuring writer
  // does not allocate an output or grant any part of the actual page limit.
  let envelope = @encode.measuring_writer(128, 16, 4)
  @rows.begin_row_file_listing_envelope(envelope)
  @rows.end_row_file_listing_envelope(envelope, request, next)
  let (bytes, nodes, _) = @encode.finish_measurement_usage(envelope)
  (bytes, nodes)
}

///|
fn NativeDirectoryListing::send_page(
  self : Self,
  elapsed_ms : Int64,
) -> Unit raise {
  if self.ordinal == 2147483647 {
    raise FileCaptureStop(FileLimit)
  }
  if self.ordinal > 0 {
    file_require(
      @rows.begin_row_run_listing_request(self.run, self.request, elapsed_ms).map_err(issue => {
          Row(issue)
        },
      ),
    )
  }
  let limits = self.limits
  file_require((self.ports.before_page)(self.borrow, limits))
  self.check_current()
  let continuation = Some("p\{self.ordinal + 1}")
  let continued = native_directory_listing_envelope_extent(
    self.request,
    continuation,
  )
  let terminal = native_directory_listing_envelope_extent(self.request, None)
  let writer = @encode.writer(
    limits.max_bytes,
    limits.max_nodes,
    limits.max_depth,
  )
  @rows.begin_row_file_listing_envelope(writer)
  let mut rows = 0
  let mut used_bytes = 0
  let mut used_nodes = 0
  while rows < limits.max_rows && self.next_item() is Some(item) {
    let measured = @encode.measuring_writer(
      limits.max_bytes,
      limits.max_nodes,
      limits.max_depth - 2,
    )
    emit_native_directory_listing_item(measured, item)
    let (bytes, nodes, _) = @encode.finish_measurement_usage(measured)
    self.load_lookahead()
    let (envelope_bytes, envelope_nodes) = if self.lookahead is Some(_) {
      continued
    } else {
      terminal
    }
    let separator = if rows == 0 { 0 } else { 1 }
    if bytes > limits.max_bytes - envelope_bytes - used_bytes - separator ||
      nodes > limits.max_nodes - envelope_nodes - used_nodes {
      if rows == 0 {
        raise FileCaptureStop(FileLimit)
      }
      self.pending = Some(item)
      break
    }
    self.check_current()
    file_require(item.file.check_current().map_err(issue => Filesystem(issue)))
    emit_native_directory_listing_item(writer, item)
    rows += 1
    used_bytes += bytes + separator
    used_nodes += nodes
  }
  let next = if self.pending is Some(_) || self.lookahead is Some(_) {
    continuation
  } else {
    None
  }
  @rows.end_row_file_listing_envelope(writer, self.request, next)
  let wire = @utf8.encode(@encode.finish(writer))
  self.check_current()
  file_require(
    @rows.begin_row_run_listing_page(self.run, wire, elapsed_ms).map_err(issue => {
      Row(issue)
    }),
  )
  self.check_current()
  self.phase = Receive(next)
}

///|
/// Send and consume successive bounded pages. True means the original RowRun
/// finished admitting its response. The physical cleanup observer remains
/// with the caller and continues to control capture and retirement.
fn NativeDirectoryListing::advance(
  self : NativeDirectoryListing,
  quantum : Int,
  elapsed_ms : Int64,
) -> Result[Bool, NativeRelationFileIssue] {
  if self.phase is Refused(issue) {
    return Err(issue)
  }
  if self.phase is Done {
    return Ok(true)
  }
  if self.advancing {
    return Err(Unavailable)
  }
  self.advancing = true
  defer {
    self.advancing = false
  }
  try {
    if quantum <= 0 || elapsed_ms < 0L {
      raise FileCaptureStop(InvalidInput)
    }
    self.check_current()
    match self.phase {
      Build => self.send_page(elapsed_ms)
      Receive(next) =>
        match
          file_require(
            @rows.advance_row_run_listing_page(self.run, quantum, elapsed_ms).map_err(issue => {
                Row(issue)
              },
            ),
          ) {
          ListingPageContinue(_) => ()
          ListingPageComplete(..) => {
            if @rows.row_run_listing_complete(self.run) != (next is None) {
              raise FileCaptureStop(ForeignOriginal)
            }
            match next {
              None => self.finish_response()
              Some(_) => {
                self.check_current()
                self.request = next
                self.ordinal += 1
                self.phase = Build
              }
            }
          }
        }
      Done | Refused(_) => raise FileCaptureStop(Unavailable)
    }
    Ok(self.phase is Done)
  } catch {
    FileCaptureStop(issue) => {
      self.phase = Refused(issue)
      Err(issue)
    }
    _ => {
      self.phase = Refused(FileLimit)
      Err(FileLimit)
    }
  }
}
