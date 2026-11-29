///|
/// Geometry for the work at one existing page construction boundary. The
/// caller still accounts for the original report rows, earlier sealed pages,
/// and its destination array. No capacity or Source authority is conferred.
pub(all) struct FileListingReportPageInventory {
  retained : @shape.CollectionConstructionExtent
  retained_utf16_units : Int64
  workspace : @shape.CollectionConstructionExtent
  workspace_utf16_units : Int64
  workspace_wire_bytes : Int64
}

///|
fn file_listing_report_page_construction_inventory(
  phase : FileListingReportPageConstruction,
) -> FileListingReportPageInventory? {
  match phase {
    MeasureReportPage => {
      // Empty seven-key header and one five-key report writer. Each writer
      // returns scalar usage only. The same loop may normalize one original
      // MIME String before measuring it; its validation bound is unchanged.
      guard @encode.measuring_writer_construction_extent(7, 2) is Some(header) &&
        @encode.measuring_writer_construction_extent(5, 1) is Some(row) &&
        @shape.add_collection_construction_extents(header, row) is Some(writers) else {
        return None
      }
      Some({
        retained: { record_headers: 0L, reference_slots: 0L, scalar_words: 0L, },
        retained_utf16_units: 0L,
        workspace: {
          // One MIME validation result and one string builder with old/new
          // buffers, span/char temporaries, and the two returned usage tuples.
          record_headers: writers.record_headers + 32L,
          reference_slots: writers.reference_slots + 24L,
          scalar_words: writers.scalar_words + 32L,
        },
        workspace_utf16_units: 3L * FILE_LISTING_REPORT_WIRE_BYTES.to_int64(),
        workspace_wire_bytes: 0L,
      })
    }
    MaterializeReportPage(bytes, nodes, depth) =>
      file_listing_report_page_materialization_inventory(bytes, nodes, depth)
  }
}

///|
fn file_listing_report_page_materialization_inventory(
  bytes : Int,
  nodes : Int,
  depth : Int,
) -> FileListingReportPageInventory? {
  if bytes <= FILE_LISTING_REPORT_PAGE_IDENTITY_BYTES ||
    bytes > FILE_LISTING_REPORT_WIRE_BYTES ||
    nodes < FILE_LISTING_REPORT_PAGE_FIXED_NODES + FILE_LISTING_REPORT_ROW_NODES ||
    (nodes - FILE_LISTING_REPORT_PAGE_FIXED_NODES) %
    FILE_LISTING_REPORT_ROW_NODES !=
    0 ||
    nodes > FILE_LISTING_REPORT_NODES ||
    depth != 3 {
    return None
  }
  file_listing_evidence_materialization_inventory(
    bytes,
    nodes,
    depth,
    FILE_LISTING_REPORT_PAGE_IDENTITY_BYTES,
    12,
    "file_listing_report_page",
  )
}

///|
fn file_listing_evidence_materialization_inventory(
  bytes : Int,
  nodes : Int,
  depth : Int,
  identity_bytes : Int,
  live_keys : Int,
  name : String,
) -> FileListingReportPageInventory? {
  guard run_evidence_admission_construction_inventory(bytes, nodes, depth)
    is Some(common) &&
    @encode.text_writer_live_key_inventory(
      bytes - identity_bytes,
      live_keys,
      depth,
    )
    is Some(body) &&
    protocol_wire_validation_construction_extent(nodes.to_int64())
    is Some(before_identity) else {
    return None
  }
  // The existing admission inventory covers the parser, canonical forests,
  // one generated shape check, both serializers and the escaping evidence.
  // Sealing adds the body writer, a second generated shape check, the
  // root String-member insert/copy/sort and the semantic consistency walk.
  // The eight-key root insert can keep the old root and backing. Include the
  // new Array wrapper and up to 24 backing slots, CID entry/variant, sort
  // controls and compare cursors. The consistency walk keeps one row's
  // field lookup carriers and one MIME builder with its temporary buffers.
  Some({
    retained: common.retained,
    retained_utf16_units: common.retained_utf16_units +
    Int::max(0, name.length() - "prepared_invocation".length()).to_int64(),
    workspace: {
      record_headers: common.record_headers +
      body.record_headers +
      before_identity.record_headers +
      48L,
      reference_slots: common.reference_slots +
      body.reference_slots +
      before_identity.reference_slots +
      64L,
      scalar_words: common.scalar_words +
      body.scalar_words +
      before_identity.scalar_words +
      48L,
    },
    workspace_utf16_units: common.owned_utf16_units +
    body.owned_utf16_units +
    3L * bytes.to_int64(),
    workspace_wire_bytes: common.owned_wire_bytes,
  })
}

///|
fn file_listing_source_measurement_inventory() -> FileListingReportPageInventory? {
  // The emitted body owns a seventeen-tuple field array. At most eighteen
  // outer keys and two child keys coexist with three writer containers.
  guard @encode.measuring_writer_construction_extent(20, 3) is Some(writer) else {
    return None
  }
  Some({
    retained: { record_headers: 0L, reference_slots: 0L, scalar_words: 0L, },
    retained_utf16_units: 0L,
    workspace: {
      record_headers: writer.record_headers + 21L,
      reference_slots: writer.reference_slots + 58L,
      scalar_words: writer.scalar_words + 12L,
    },
    workspace_utf16_units: 0L,
    workspace_wire_bytes: 0L,
  })
}

///|
fn file_listing_source_materialization_inventory(
  bytes : Int,
  nodes : Int,
  depth : Int,
) -> FileListingReportPageInventory? {
  guard file_listing_evidence_materialization_inventory(
      bytes,
      nodes,
      depth,
      FILE_LISTING_SOURCE_IDENTITY_BYTES,
      20,
      "source_evidence",
    )
    is Some(body) &&
    file_listing_source_measurement_inventory() is Some(parent) &&
    @encode.measuring_writer_construction_extent(0, 4) is Some(inline) else {
    return None
  }
  // The same Source emitter's literal fields, bigger identity insertion
  // backing, page checks, and one ordered inline-overflow writer with its
  // borrowed canonical cursor. The pages and their CIDs are borrowed here.
  Some({
    ..body,
    workspace: {
      record_headers: body.workspace.record_headers +
      parent.workspace.record_headers +
      inline.record_headers +
      32L,
      reference_slots: body.workspace.reference_slots +
      parent.workspace.reference_slots +
      inline.reference_slots +
      80L,
      scalar_words: body.workspace.scalar_words +
      parent.workspace.scalar_words +
      inline.scalar_words +
      48L,
    },
  })
}
