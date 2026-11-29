///|
/// Inspect the ordered companion count of this already admitted Source body.
/// Inline and non-listing Source bodies have no companion set.
pub fn source_evidence_file_listing_page_count(
  source : RunEvidenceValue,
) -> Int? {
  guard source.name == "source_evidence" &&
    @json.object_field(source.value, "file_listing_reports") is Some(reports) &&
    @json.object_field(reports, "page_cids") is Some(@json.Array(pages)) else {
    return None
  }
  Some(@json.array_count(pages))
}

///|
/// Pair the original sealed parent with its original sealed pages, in situ.
/// The caller owns the admitted page vector and the bounded verification work.
pub fn validate_source_evidence_file_listing_pages(
  source : RunEvidenceValue,
  pages : Array[RunEvidenceValue],
) -> Result[Unit, CapturedEffectDependencyIssue] {
  guard source_evidence_file_listing_page_count(source) is Some(count) &&
    count > 0 &&
    count == pages.length() else {
    return Err(InvalidBody)
  }
  validate_completed_file_listing_report_pages(
    source.value,
    (ordinal, cid) => {
      guard pages.get(ordinal) is Some(page) &&
        page.name == "file_listing_report_page" &&
        page.identity == cid else {
        return None
      }
      Some(page.value)
    },
    None,
  )
}

///|
// Verify this source's particular pages in the admitted dependency inventory.
// The caller's reader and preexisting index stay authoritative; no original
// page is copied, decoded again, fetched by path, or reacquired.
fn validate_completed_file_listing_report_pages(
  source : @json.CanonicalValue,
  find_page : (Int, String) -> @json.CanonicalValue?,
  work : ((Int) -> Bool)?,
) -> Result[Unit, CapturedEffectDependencyIssue] {
  guard @json.object_field(source, "file_listing_reports") is Some(reports) else {
    return Ok(())
  }
  guard @json.object_field(reports, "page_cids") is Some(@json.Array(pages)) else {
    return Ok(())
  }
  guard dependency_binding_field(reports, "row_count", work)
    is Some(@json.Number(count)) &&
    count >= 1.0 &&
    count <= 2147483647.0 &&
    dependency_binding_string(source, "input_logical_cid", work) is Some(input) &&
    dependency_binding_string(source, "authority_scope_cid", work)
    is Some(scope) &&
    dependency_binding_string(source, "snapshot_ref", work) is Some(snapshot) else {
    return Err(InvalidBody)
  }
  let count = count.to_int()
  let mut first = 0
  for page_ordinal in 0..<@json.array_count(pages) {
    if !dependency_validation_work(work, 1) {
      return Err(ReferenceLimit)
    }
    guard @json.array_at(pages, page_ordinal) is Some(@json.String(cid)) else {
      return Err(InvalidBody)
    }
    if !dependency_validation_key_work(work, "file_listing_report_page", cid, 2) {
      return Err(ReferenceLimit)
    }
    guard find_page(page_ordinal, cid) is Some(page) else {
      return Err(MissingDependency)
    }
    guard dependency_binding_string(page, "input_logical_cid", work) ==
      Some(input) &&
      dependency_binding_string(page, "authority_scope_cid", work) ==
      Some(scope) &&
      dependency_binding_string(page, "snapshot_ref", work) == Some(snapshot) &&
      dependency_binding_field(page, "page_ordinal", work)
      is Some(@json.Number(ordinal)) &&
      ordinal == page_ordinal.to_double() &&
      dependency_binding_field(page, "first_row_ordinal", work)
      is Some(@json.Number(start)) &&
      start == first.to_double() &&
      dependency_binding_field(page, "rows", work) is Some(@json.Array(rows)) else {
      return Err(InvalidBody)
    }
    let row_count = @json.array_count(rows)
    if row_count <= 0 || row_count > count - first {
      return Err(InvalidBody)
    }
    first += row_count
  }
  if first != count {
    return Err(InvalidBody)
  }
  if file_listing_reports_exceed_inline_nodes(count) {
    return Ok(())
  }
  require_file_listing_inline_overflow(source, pages, count, find_page, work)
}

///|
fn file_listing_reports_exceed_inline_nodes(count : Int) -> Bool {
  // A complete inline Source Evidence has 25 non-row nodes. Every report
  // contributes one object and five scalars, even with nullable values.
  count > (FILE_LISTING_REPORT_NODES - 25) / FILE_LISTING_REPORT_ROW_NODES
}

///|
// A small page set requires actual inline measurement. Borrow the canonical
// parent and admitted rows with one depth-bounded writer and no joined Array.
// Distinguish declined work from the writer's actual format extent refusal.
fn require_file_listing_inline_overflow(
  source : @json.CanonicalValue,
  pages : @json.FrozenArray[@json.CanonicalValue],
  count : Int,
  find_page : (Int, String) -> @json.CanonicalValue?,
  work : ((Int) -> Bool)?,
) -> Result[Unit, CapturedEffectDependencyIssue] {
  guard source is @json.Object(fields) else { return Err(InvalidBody) }
  let mut refused_work = false
  try {
    let writer = @encode.work_construction_measuring_writer(
      FILE_LISTING_REPORT_WIRE_BYTES,
      FILE_LISTING_REPORT_NODES,
      FILE_LISTING_REPORT_DEPTH,
      units => {
        if !dependency_validation_work(work, units) {
          refused_work = true
        }
        !refused_work
      },
    )
    @encode.begin_ordered_object(writer)
    for at in 0..<@json.array_count(fields) {
      let (key, value) = @json.array_at(fields, at).unwrap()
      @encode.ordered_key(writer, key)
      if key == "file_listing_reports" {
        @encode.begin_ordered_object(writer)
        @encode.ordered_key(writer, "row_count")
        @encode.number_value(writer, count.to_double())
        @encode.ordered_key(writer, "rows")
        @encode.begin_array(writer)
        for index in 0..<@json.array_count(pages) {
          @encode.construction_work_step(writer, 1)
          guard @json.array_at(pages, index) is Some(@json.String(cid)) else {
            return Err(InvalidBody)
          }
          if !dependency_validation_key_work(
              work, "file_listing_report_page", cid, 2,
            ) {
            return Err(ReferenceLimit)
          }
          guard find_page(index, cid) is Some(page) &&
            dependency_binding_field(page, "rows", work)
            is Some(@json.Array(rows)) else {
            return Err(InvalidBody)
          }
          for ordinal in 0..<@json.array_count(rows) {
            @json.emit_value(@json.array_at(rows, ordinal).unwrap(), writer)
          }
        }
        @encode.end_array(writer)
        @encode.end_object(writer)
      } else {
        @json.emit_value(value, writer)
      }
    }
    @encode.end_object(writer)
    @encode.finish_construction_measurement(writer) |> ignore
    Err(InvalidBody)
  } catch {
    @encode.OutputLimit =>
      if refused_work {
        Err(ReferenceLimit)
      } else {
        Ok(())
      }
    _ => Err(InvalidBody)
  }
}
