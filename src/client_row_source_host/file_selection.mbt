///|
priv enum RowFileSelection {
  AllFiles
  ExactPaths(Array[String])
  GlobFiles(ListingGlob)
}

///|
// Read the common Request owner's already bound values; do not decode a
// connector's description of what it chose or impose SQL raw-origin on data.
fn prepare_row_file_selection(
  request : @sourcequery.ParameterizedRequest,
  max_pattern_units : Int32,
) -> Result[RowFileSelection, RowSourceIssue] {
  let mut selected : RowFileSelection? = None
  for i in 0..<@sourcequery.parameterized_request_field_count(request) {
    let field = @sourcequery.parameterized_request_field_at(request, i).unwrap()
    let name = field.field.slot.field_name
    if name != "paths" && name != "glob" {
      continue
    }
    let value = match field.value {
      CheckedLiteral(value) => value.value
      BoundParameter(parameter) => parameter.value.value
      UnboundHostBinding(_) => return Err(ListingProtocol)
    }
    if value is @admitted.Null {
      continue
    }
    if selected is Some(_) {
      return Err(ListingProtocol)
    }
    selected = match (name, value) {
      ("glob", @admitted.Text(pattern)) => {
        let glob = match compile_listing_glob(pattern, max_pattern_units) {
          Ok(value) => value
          Err(issue) => return Err(issue)
        }
        Some(GlobFiles(glob))
      }
      ("paths", @admitted.Array(values)) => {
        let paths : Array[String] = []
        for index in 0..<@admitted.element_count(values) {
          guard @admitted.element_at(values, index)
            is Some(@admitted.Text(path)) else {
            return Err(ListingProtocol)
          }
          // Keep declared occurrences without a synchronous comparison scan.
          // Output deduplication uses issued Resource identity, not path text.
          paths.push(path)
        }
        Some(ExactPaths(paths))
      }
      _ => return Err(ListingProtocol)
    }
  }
  Ok(selected.unwrap_or(AllFiles))
}

///|
priv enum ListingSelectionCursor {
  Glob(ListingGlobCursor)
  Exact(ListingExactCursor)
  Ready(Bool)
}

///|
priv struct ListingExactCursor {
  path : String
  mut index : Int32
  mut comparison : @admitted.BoundedKeyComparison?
  mut matched : Bool
}

///|
fn begin_listing_selection(
  selection : RowFileSelection,
  path : String?,
  max_units : Int64,
) -> Result[ListingSelectionCursor, RowSourceIssue] {
  if path is Some(text) && text.length().to_int64() > max_units {
    return Err(ListingLimit(ListingPathLength))
  }
  match (selection, path) {
    (AllFiles, _) => Ok(Ready(true))
    (_, None) => Ok(Ready(false))
    (GlobFiles(glob), Some(path)) =>
      begin_listing_glob(glob, path, max_units).map(cursor => Glob(cursor))
    (ExactPaths(_), Some(path)) =>
      Ok(Exact({ path, index: 0, comparison: None, matched: false, }))
  }
}

///|
// Only a checked response row can satisfy the exact-path inventory. The
// directory walk uses the same cursor to decide which files to open.
fn step_listing_selection(
  progress : RowListingProgress,
  selector : ListingSelectionCursor,
  record~ : Bool,
) -> Result[Bool?, RowSourceIssue] {
  match selector {
    Ready(value) => Ok(Some(value))
    Glob(cursor) =>
      match step_listing_glob(cursor, 1) {
        Ok(Continue(1)) => Ok(None)
        Ok(Complete(matched, 1)) => Ok(Some(matched))
        Ok(_) => Err(ListingProtocol)
        Err(issue) => Err(issue)
      }
    Exact(cursor) => {
      guard progress.selection is Some(ExactPaths(paths)) else {
        return Err(ListingProtocol)
      }
      if cursor.index == paths.length() {
        return Ok(Some(cursor.matched))
      }
      if cursor.comparison is None {
        cursor.comparison = Some(
          @admitted.start_bounded_token_comparison(
            cursor.path,
            paths[cursor.index],
          ),
        )
      }
      match
        @admitted.advance_bounded_key_comparison(cursor.comparison.unwrap(), 1) {
        Ok(KeyComparisonContinue(work=1)) => ()
        Ok(KeyComparisonComplete(order~, work=1)) => {
          if order == 0 {
            cursor.matched = true
            if record {
              progress.found_paths[cursor.index] = true
            }
          }
          cursor.index += 1
          cursor.comparison = None
        }
        _ => return Err(ListingProtocol)
      }
      Ok(None)
    }
  }
}

///|
fn select_listing_path(
  read : RowSourceRead,
  path : String,
) -> Result[Bool, RowSourceIssue] {
  guard read.open &&
    read.listing is Some(progress) &&
    progress.request_pending &&
    !progress.complete &&
    progress.page is None &&
    progress.selection is Some(selection) else {
    return Err(ListingProtocol)
  }
  let maximum = match row_listing_maximum(progress, ListingPathLength) {
    Ok(limit) => limit
    Err(issue) => return Err(issue)
  }
  let selector = match begin_listing_selection(selection, Some(path), maximum) {
    Ok(cursor) => cursor
    Err(issue) => return Err(issue)
  }
  while progress.work < read.retention.max_work {
    progress.work += 1
    match step_listing_selection(progress, selector, record=false) {
      Ok(Some(value)) => return Ok(value)
      Ok(None) => ()
      Err(issue) => return Err(issue)
    }
  }
  Err(ListingLimit(ListingWork))
}

///|
/// Borrow the selected and examined item budgets from this original RowRun.
/// A directory walk spends examined items before filtering, and selected items
/// only when opening matching files.
pub fn row_run_listing_walk_counts(
  run : RowRun,
) -> Result[(Int64, Int64), RowHostIssue] {
  guard !run.closed &&
    run.attempt.state is Reading(read) &&
    read.listing is Some(progress) &&
    progress.request_pending else {
    return Err(InvalidState)
  }
  row_listing_maximum(progress, ListingItems)
  .bind(selected => {
    row_listing_maximum(progress, ExaminedItems).map(examined => {
      (selected, examined)
    })
  })
  .map_err(issue => Source(issue))
}

///|
/// Borrow the pending listing Request before the directory opens a file.
/// An error ends the attempt, never silently dropping an unexamined path.
pub fn select_row_run_listing_path(
  run : RowRun,
  path : String,
) -> Result[Bool, RowHostIssue] {
  guard !run.closed && run.attempt.state is Reading(read) else {
    return Err(InvalidState)
  }
  match select_listing_path(read, path) {
    Ok(value) => Ok(value)
    Err(issue) => {
      abort_row_run(run)
      Err(Source(issue))
    }
  }
}
