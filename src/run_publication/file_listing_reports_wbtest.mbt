///|
// These fixed bodies/CIDs are independently calculated in the checked corpus.
// The synthetic data codec proves no actual Row/capture custody or funding.
fn listing_report_codec_fields(
  source_ref : String,
) -> CompletedSourceObservationBody {
  {
    input: seal_run_evidence_value(
      "source_input_logical", "{\"completeness\":\"complete\",\"logical_relation_cid\":\"sha256:dddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddd\",\"ordering_evidence\":{\"keys\":[],\"stable\":false},\"relation_schema_cid\":\"sha256:eeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee\",\"source_contract_cid\":\"sha256:bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\",\"version\":\"actql-source-input-logical/0.1\"}",
      4096, 128, 16,
    ).unwrap(),
    source_ref,
    source_contract_cid: "sha256:bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb",
    schema_evidence_cid: "sha256:eeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee",
    capability_evidence_cid: "sha256:eeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee",
    authority_scope_cid: "sha256:cccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccc",
    source_data_policy_cid: "sha256:eeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee",
    data_classification: "internal",
    source_view_contract_cid: "sha256:eeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee",
    observed_at: "2026-10-13T00:00:00.000Z",
    snapshot_ref: "sha256:ffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffff",
  }
}

///|
fn listing_report_test_seal_parent(
  fields : CompletedSourceObservationBody,
  row_count : Int,
  pages : Array[RunEvidenceValue],
) -> Result[RunEvidenceValue, RunEvidenceValueIssue] {
  issue_completed_file_listing_paged_observation(fields, row_count, pages, fn(
    _,
  ) -> Result[Unit, Unit] {
    Ok(())
  }).map_err(issue => {
    match issue {
      ReportPageEvidence(issue) => issue
      ReportPageFunding(_) => abort("always-funded codec fixture")
    }
  })
}

///|
fn listing_report_codec_row(
  reported : String?,
  projected : String?,
) -> CompletedFileListingReportRow {
  {
    row_ordinal: 0,
    resource_ref_cid: "sha256:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa",
    version: Some("9007199254740993"),
    reported_media_type: reported,
    media_type: projected,
  }
}

///|
fn listing_report_codec_body(value : RunEvidenceValue) -> String {
  let body = @json.object_without_field(value.value, "source_evidence_cid").unwrap()
  @json.stringify_value(body, 16384, 256, 16) catch {
    _ => abort("fixed listing codec body")
  }
}

///|
test "completed listing report codec fixed non-listing bytes and identity" {
  let value = seal_completed_source_observation(
    listing_report_codec_fields("connector://crm/main/r#v"),
  ).unwrap()
  assert_eq(
    listing_report_codec_body(value),
    "{\"authority_scope_cid\":\"sha256:cccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccc\",\"capability_evidence_cid\":\"sha256:eeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee\",\"completeness\":\"complete\",\"consistency_level\":\"read_committed\",\"data_classification\":\"internal\",\"effective_data_policy_cid\":\"sha256:eeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee\",\"input_logical_cid\":\"sha256:f1a3aa72b6b2c84a2c9d0a07fa1b10d7ec8986ec8db32586f0bd8210287bbc0c\",\"observed_at\":\"2026-10-13T00:00:00.000Z\",\"ordering_evidence\":{\"keys\":[],\"stable\":false},\"output_carrier\":\"relation\",\"read_mode\":\"snapshot\",\"schema_evidence_cid\":\"sha256:eeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee\",\"snapshot_ref\":\"sha256:ffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffff\",\"source_contract_cid\":\"sha256:bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\",\"source_data_policy_cid\":\"sha256:eeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee\",\"source_ref\":\"connector://crm/main/r#v\",\"source_view_contract_cid\":\"sha256:eeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee\",\"version\":\"actql-source-evidence/0.1\"}",
  )
  assert_eq(
    run_evidence_value_identity(value),
    "sha256:bc7dc16b6de51a07a3bfdfeeca311da581c9e2fe35fee66f21883a80fb98b27d",
  )
  let saved = admit_run_evidence_value(
    "source_evidence",
    run_evidence_value_json(value),
    16384,
    256,
    16,
  ).unwrap()
  assert_eq(
    run_evidence_value_identity(saved),
    "sha256:bc7dc16b6de51a07a3bfdfeeca311da581c9e2fe35fee66f21883a80fb98b27d",
  )
}

///|
test "completed listing report codec fixed empty-listing bytes and identity" {
  let value = seal_completed_file_listing_observation(
    listing_report_codec_fields("connector://gcs/dev/files#records"),
    0,
    [],
  ).unwrap()
  assert_eq(
    listing_report_codec_body(value),
    "{\"authority_scope_cid\":\"sha256:cccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccc\",\"capability_evidence_cid\":\"sha256:eeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee\",\"completeness\":\"complete\",\"consistency_level\":\"read_committed\",\"data_classification\":\"internal\",\"effective_data_policy_cid\":\"sha256:eeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee\",\"file_listing_reports\":{\"row_count\":0,\"rows\":[]},\"input_logical_cid\":\"sha256:f1a3aa72b6b2c84a2c9d0a07fa1b10d7ec8986ec8db32586f0bd8210287bbc0c\",\"observed_at\":\"2026-10-13T00:00:00.000Z\",\"ordering_evidence\":{\"keys\":[],\"stable\":false},\"output_carrier\":\"relation\",\"read_mode\":\"snapshot\",\"schema_evidence_cid\":\"sha256:eeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee\",\"snapshot_ref\":\"sha256:ffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffff\",\"source_contract_cid\":\"sha256:bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\",\"source_data_policy_cid\":\"sha256:eeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee\",\"source_ref\":\"connector://gcs/dev/files#records\",\"source_view_contract_cid\":\"sha256:eeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee\",\"version\":\"actql-source-evidence/0.1\"}",
  )
  assert_eq(
    run_evidence_value_identity(value),
    "sha256:af1a935647e82685b5beef7b7267150ad73bdbc23b188ae5cf1da543447e9566",
  )
  let saved = admit_run_evidence_value(
    "source_evidence",
    run_evidence_value_json(value),
    16384,
    256,
    16,
  ).unwrap()
  assert_eq(
    run_evidence_value_identity(saved),
    "sha256:af1a935647e82685b5beef7b7267150ad73bdbc23b188ae5cf1da543447e9566",
  )
}

///|
test "completed listing report codec fixed null bytes and identity" {
  let value = seal_completed_file_listing_observation(
    listing_report_codec_fields("connector://gcs/dev/files#records"),
    1,
    [listing_report_codec_row(None, None)],
  ).unwrap()
  assert_eq(
    listing_report_codec_body(value),
    "{\"authority_scope_cid\":\"sha256:cccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccc\",\"capability_evidence_cid\":\"sha256:eeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee\",\"completeness\":\"complete\",\"consistency_level\":\"read_committed\",\"data_classification\":\"internal\",\"effective_data_policy_cid\":\"sha256:eeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee\",\"file_listing_reports\":{\"row_count\":1,\"rows\":[{\"media_type\":null,\"reported_media_type\":null,\"resource_ref_cid\":\"sha256:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\",\"row_ordinal\":0,\"version\":\"9007199254740993\"}]},\"input_logical_cid\":\"sha256:f1a3aa72b6b2c84a2c9d0a07fa1b10d7ec8986ec8db32586f0bd8210287bbc0c\",\"observed_at\":\"2026-10-13T00:00:00.000Z\",\"ordering_evidence\":{\"keys\":[],\"stable\":false},\"output_carrier\":\"relation\",\"read_mode\":\"snapshot\",\"schema_evidence_cid\":\"sha256:eeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee\",\"snapshot_ref\":\"sha256:ffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffff\",\"source_contract_cid\":\"sha256:bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\",\"source_data_policy_cid\":\"sha256:eeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee\",\"source_ref\":\"connector://gcs/dev/files#records\",\"source_view_contract_cid\":\"sha256:eeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee\",\"version\":\"actql-source-evidence/0.1\"}",
  )
  assert_eq(
    run_evidence_value_identity(value),
    "sha256:ffb0472c800e8b0359db5cc55d2c791077953e8f1d934653753f79f1c74f9059",
  )
  let saved = admit_run_evidence_value(
    "source_evidence",
    run_evidence_value_json(value),
    16384,
    256,
    16,
  ).unwrap()
  assert_eq(
    run_evidence_value_identity(saved),
    "sha256:ffb0472c800e8b0359db5cc55d2c791077953e8f1d934653753f79f1c74f9059",
  )
}

///|
test "completed listing report codec fixed nfd bytes and identity" {
  let value = seal_completed_file_listing_observation(
    listing_report_codec_fields("connector://gcs/dev/files#records"),
    1,
    [
      listing_report_codec_row(
        Some("Text/Plain;Label=\"é\""),
        Some("text/plain;label=\"é\""),
      ),
    ],
  ).unwrap()
  assert_eq(
    listing_report_codec_body(value),
    "{\"authority_scope_cid\":\"sha256:cccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccc\",\"capability_evidence_cid\":\"sha256:eeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee\",\"completeness\":\"complete\",\"consistency_level\":\"read_committed\",\"data_classification\":\"internal\",\"effective_data_policy_cid\":\"sha256:eeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee\",\"file_listing_reports\":{\"row_count\":1,\"rows\":[{\"media_type\":\"text/plain;label=\\\"é\\\"\",\"reported_media_type\":\"Text/Plain;Label=\\\"é\\\"\",\"resource_ref_cid\":\"sha256:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\",\"row_ordinal\":0,\"version\":\"9007199254740993\"}]},\"input_logical_cid\":\"sha256:f1a3aa72b6b2c84a2c9d0a07fa1b10d7ec8986ec8db32586f0bd8210287bbc0c\",\"observed_at\":\"2026-10-13T00:00:00.000Z\",\"ordering_evidence\":{\"keys\":[],\"stable\":false},\"output_carrier\":\"relation\",\"read_mode\":\"snapshot\",\"schema_evidence_cid\":\"sha256:eeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee\",\"snapshot_ref\":\"sha256:ffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffff\",\"source_contract_cid\":\"sha256:bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\",\"source_data_policy_cid\":\"sha256:eeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee\",\"source_ref\":\"connector://gcs/dev/files#records\",\"source_view_contract_cid\":\"sha256:eeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee\",\"version\":\"actql-source-evidence/0.1\"}",
  )
  assert_eq(
    run_evidence_value_identity(value),
    "sha256:1d7f15a34edb53acc3d6593a44647c36f20e91de2f19a8eff3d2c883ccb4b033",
  )
  let saved = admit_run_evidence_value(
    "source_evidence",
    run_evidence_value_json(value),
    16384,
    256,
    16,
  ).unwrap()
  assert_eq(
    run_evidence_value_identity(saved),
    "sha256:1d7f15a34edb53acc3d6593a44647c36f20e91de2f19a8eff3d2c883ccb4b033",
  )
  // Independent complete-wire size: fixed 1473-byte body plus the 96-byte
  // identity member. These are encoder limits, never a physical byte grant.
  let exact = seal_run_evidence_value(
    "source_evidence",
    listing_report_codec_body(value),
    1569,
    256,
    16,
  ).unwrap()
  assert_eq(
    run_evidence_value_identity(exact),
    "sha256:1d7f15a34edb53acc3d6593a44647c36f20e91de2f19a8eff3d2c883ccb4b033",
  )
  assert_true(
    seal_run_evidence_value(
      "source_evidence",
      listing_report_codec_body(value),
      1568,
      256,
      16,
    )
    is Err(RunEvidenceEncoding),
  )
}

///|
test "completed listing report codec fixed nfc bytes and identity" {
  let value = seal_completed_file_listing_observation(
    listing_report_codec_fields("connector://gcs/dev/files#records"),
    1,
    [
      listing_report_codec_row(
        Some("Text/Plain;Label=\"é\""),
        Some("text/plain;label=\"é\""),
      ),
    ],
  ).unwrap()
  assert_eq(
    listing_report_codec_body(value),
    "{\"authority_scope_cid\":\"sha256:cccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccc\",\"capability_evidence_cid\":\"sha256:eeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee\",\"completeness\":\"complete\",\"consistency_level\":\"read_committed\",\"data_classification\":\"internal\",\"effective_data_policy_cid\":\"sha256:eeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee\",\"file_listing_reports\":{\"row_count\":1,\"rows\":[{\"media_type\":\"text/plain;label=\\\"é\\\"\",\"reported_media_type\":\"Text/Plain;Label=\\\"é\\\"\",\"resource_ref_cid\":\"sha256:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\",\"row_ordinal\":0,\"version\":\"9007199254740993\"}]},\"input_logical_cid\":\"sha256:f1a3aa72b6b2c84a2c9d0a07fa1b10d7ec8986ec8db32586f0bd8210287bbc0c\",\"observed_at\":\"2026-10-13T00:00:00.000Z\",\"ordering_evidence\":{\"keys\":[],\"stable\":false},\"output_carrier\":\"relation\",\"read_mode\":\"snapshot\",\"schema_evidence_cid\":\"sha256:eeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee\",\"snapshot_ref\":\"sha256:ffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffff\",\"source_contract_cid\":\"sha256:bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\",\"source_data_policy_cid\":\"sha256:eeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee\",\"source_ref\":\"connector://gcs/dev/files#records\",\"source_view_contract_cid\":\"sha256:eeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee\",\"version\":\"actql-source-evidence/0.1\"}",
  )
  assert_eq(
    run_evidence_value_identity(value),
    "sha256:22f53c988762618c5eafadb9bb0d155d0c16b64884661cd6428874c96c83a35f",
  )
  let saved = admit_run_evidence_value(
    "source_evidence",
    run_evidence_value_json(value),
    16384,
    256,
    16,
  ).unwrap()
  assert_eq(
    run_evidence_value_identity(saved),
    "sha256:22f53c988762618c5eafadb9bb0d155d0c16b64884661cd6428874c96c83a35f",
  )
}

///|
test "completed listing report codec rejects count ordinal and missing report pairing" {
  let fields = listing_report_codec_fields("connector://gcs/dev/files#records")
  let row = listing_report_codec_row(Some("Text/Plain"), Some("text/plain"))
  assert_true(
    seal_completed_file_listing_observation(fields, 2, [row]) is Err(_),
  )
  assert_true(
    seal_completed_file_listing_observation(fields, 1, [
      { ..row, row_ordinal: 1, },
    ])
    is Err(_),
  )
  assert_true(
    seal_completed_file_listing_observation(fields, 1, [
      { ..row, media_type: None, },
    ])
    is Err(_),
  )
  assert_true(
    seal_completed_file_listing_observation(fields, 1, [
      { ..row, reported_media_type: None, },
    ])
    is Err(_),
  )
  assert_true(
    seal_completed_file_listing_observation(fields, 1, [
      { ..row, media_type: Some("Text/Plain"), },
    ])
    is Err(_),
  )
  assert_true(
    seal_completed_file_listing_observation(fields, 1, [
      { ..row, resource_ref_cid: "foreign", },
    ])
    is Err(_),
  )
}

///|
test "listing report reader rejects schema-valid reordered or inconsistent correlation" {
  let fields = listing_report_codec_fields("connector://gcs/dev/files#records")
  let value = seal_completed_file_listing_observation(fields, 1, [
    listing_report_codec_row(Some("Text/Plain"), Some("text/plain")),
  ]).unwrap()
  let body = listing_report_codec_body(value)
  for
    (old, new) in [
      ("\"row_count\":1", "\"row_count\":2"),
      ("\"row_ordinal\":0", "\"row_ordinal\":1"),
      ("\"media_type\":\"text/plain\"", "\"media_type\":null"),
    ] {
    assert_true(
      seal_run_evidence_value(
        "source_evidence",
        body.replace(old~, new~),
        16384,
        256,
        16,
      )
      is Err(RunEvidenceReferenceMismatch("file_listing_reports")),
    )
  }
}

///|
test "listing report writer retains existing finite encoding bounds" {
  let fields = listing_report_codec_fields("connector://gcs/dev/files#records")
  let row = listing_report_codec_row(None, None)
  let rows = Array::makei(100, i => { ..row, row_ordinal: i, })
  assert_true(
    seal_completed_file_listing_observation(fields, 100, rows) is Err(_),
  )
  // The selected data cannot fit even the unchanged node bound. Refuse before
  // validating each report, rather than pricing an arbitrarily long array.
  let oversized = Array::makei(257, i => {
    ..row,
    row_ordinal: i,
    reported_media_type: Some("malformed"),
    media_type: Some("malformed"),
  })
  assert_true(
    seal_completed_file_listing_observation(fields, 257, oversized)
    is Err(RunEvidenceEncoding),
  )
}

///|
test "listing report inline extent includes the final identity member" {
  let fields = listing_report_codec_fields("connector://gcs/dev/files#records")
  let row = listing_report_codec_row(Some("text/plain"), Some("text/plain"))
  // Independent ASCII size of the closed one-row body with empty version,
  // including the evidence CID. There are no escaped units in the padding.
  let units = 16384 - 1525
  let exact = { ..row, version: Some("x".repeat(units)), }
  let value = seal_completed_file_listing_inline(fields, 1, [exact]).unwrap()
  assert_eq(run_evidence_value_wire_usage(value).unwrap().0, 16384)
  let longer = { ..row, version: Some("x".repeat(units + 1)), }
  assert_true(
    seal_completed_file_listing_inline(fields, 1, [longer])
    is Err(InlineExtentExceeded),
  )
  let invalid = { ..longer, row_ordinal: 1, }
  assert_true(
    seal_completed_file_listing_inline(fields, 1, [invalid])
    is Err(
      ObservationRefused(
        RunEvidenceReferenceMismatch("file_listing_reports.row")
      )
    ),
  )
}

///|
test "listing report page preserves original ordinals and full canonical identity" {
  let fields = listing_report_codec_fields("connector://gcs/dev/files#records")
  let row = listing_report_codec_row(None, None)
  let rows = Array::makei(3, i => { ..row, row_ordinal: i, })
  let page = seal_completed_file_listing_report_page(fields, 2, 1, 3, rows).unwrap()
  let identity = "sha256:82c96da2b531c54bf7a0e2a6c77fccc5fda93adc5636523f0ecc08ac99980e44"
  assert_eq(run_evidence_value_identity(page), identity)
  let (bytes, nodes, _) = run_evidence_value_wire_usage(page).unwrap()
  assert_eq(bytes, 837)
  assert_eq(nodes, 9 + 2 * 6)
  let wire = run_evidence_value_json(page)
  let retained = admit_run_evidence_value(
    "file_listing_report_page", wire, bytes, nodes, 16,
  ).unwrap()
  assert_eq(run_evidence_value_identity(retained), identity)
  let dependency = admit_captured_effect_dependency_body(
    "file_listing_report_page",
    Some(identity),
    wire,
    bytes,
    nodes,
    16,
  ).unwrap()
  assert_eq(captured_effect_dependency_body_cid(dependency), identity)
  assert_eq(
    captured_effect_dependency_body_references(dependency, 1),
    Some([("source_input_logical", run_evidence_value_identity(fields.input))]),
  )
  assert_true(
    admit_captured_effect_dependency_body(
      "file_listing_report_page",
      Some("sha256:" + "9".repeat(64)),
      wire,
      bytes,
      nodes,
      16,
    )
    is Err(InvalidBody),
  )
  assert_true(
    admit_run_evidence_value(
      "file_listing_report_page",
      wire,
      bytes - 1,
      nodes,
      16,
    )
    is Err(_),
  )
  assert_true(
    admit_run_evidence_value(
      "file_listing_report_page",
      " " + wire,
      16384,
      256,
      16,
    )
    is Err(RunEvidenceInvalidWire),
  )
  let body = @json.stringify_value(
    @json.object_without_field(page.value, "report_page_cid").unwrap(),
    16384,
    256,
    16,
  )
  let wrong_ordinal = body.replace(
    old="\"first_row_ordinal\":1",
    new="\"first_row_ordinal\":0",
  )
  assert_true(
    seal_run_evidence_value(
      "file_listing_report_page", wrong_ordinal, 16384, 256, 16,
    )
    is Err(RunEvidenceReferenceMismatch("file_listing_report_page.rows")),
  )
  let foreign = seal_completed_file_listing_report_page(
    { ..fields, snapshot_ref: "sha256:" + "9".repeat(64), },
    2,
    1,
    3,
    rows,
  ).unwrap()
  assert_true(run_evidence_value_identity(foreign) != identity)
}

///|
test "listing report page retains original document bounds" {
  let fields = listing_report_codec_fields("connector://gcs/dev/files#records")
  let row = listing_report_codec_row(None, None)
  let rows = Array::makei(42, i => { ..row, row_ordinal: i, })
  let page = seal_completed_file_listing_report_page(fields, 0, 0, 41, rows).unwrap()
  assert_eq(run_evidence_value_wire_usage(page).unwrap().1, 255)
  assert_true(
    seal_completed_file_listing_report_page(fields, 0, 0, 42, rows)
    is Err(RunEvidenceEncoding),
  )
  assert_true(
    seal_completed_file_listing_report_page(fields, 0, 1, 1, rows)
    is Err(RunEvidenceReferenceMismatch("file_listing_report_page.rows")),
  )
}

///|
fn listing_report_reopened_dependency(
  evidence : RunEvidenceValue,
) -> CapturedEffectDependencyBody {
  admit_captured_effect_dependency_body(
    evidence.name,
    Some(evidence.identity),
    evidence.wire,
    16384,
    256,
    16,
  ).unwrap()
}

///|
test "listing report dependency reader binds all 101 original ordered occurrences" {
  let fields = listing_report_codec_fields("connector://gcs/dev/files#records")
  let row = {
    ..listing_report_codec_row(Some("text/plain"), Some("text/plain")),
    version: Some("sha256:" + "9".repeat(64)),
  }
  let rows = Array::makei(101, i => { ..row, row_ordinal: i, })
  let pages = [
    seal_completed_file_listing_report_page(fields, 0, 0, 41, rows).unwrap(),
    seal_completed_file_listing_report_page(fields, 1, 41, 82, rows).unwrap(),
    seal_completed_file_listing_report_page(fields, 2, 82, 101, rows).unwrap(),
  ]
  let parent = listing_report_test_seal_parent(fields, 101, pages).unwrap()
  let held = listing_report_reopened_dependency(parent)
  let page_bodies = pages.map(listing_report_reopened_dependency)
  let bodies = [held, ..page_bodies]
  assert_true(validate_effect_dependency_import_bindings(bodies) is Ok(_))
  let writer = @encode.writer(65536, 4096, 20)
  emit_prepared_dependency_inventory(bodies, writer)
  let (inventory, _, _, _) = @encode.finish_text_usage(writer)
  let accepts = fn(wire : String, complete : Bool) -> Bool {
    let value = parse_contract_wire(wire, 65536, 4096, 20).unwrap()
    let nodes = generated_protocol_schema_nodes()
    let root = generated_protocol_schema_root("captured_run", complete).unwrap()
    let context = protocol_test_find_property(nodes, root, "effect_context").unwrap()
    let index = protocol_test_find_property(
      nodes, context, "effect_dependency_inventory",
    ).unwrap()
    validate_protocol_node(value, index, nodes, {
      remaining: 4096,
      max_wire_bytes: 65536,
      max_nodes: 4096,
      max_depth: 20,
    })
  }
  for complete in [false, true] {
    assert_true(accepts(inventory, complete))
    assert_false(
      accepts(
        inventory.replace(
          old="\"kind\":\"file_listing_report_page\"",
          new="\"kind\":\"arbitrary_dependency\"",
        ),
        complete,
      ),
    )
  }
  assert_eq(captured_effect_dependency_body_reference_count(held), 7 + 3)
  assert_true(
    validate_effect_dependency_import_bindings([
      held,
      page_bodies[0],
      page_bodies[2],
    ])
    is Err(MissingDependency),
  )
  let body = listing_report_codec_body(parent)
  let reordered = body
    .replace(old=pages[0].identity, new="first-page")
    .replace(old=pages[1].identity, new=pages[0].identity)
    .replace(old="first-page", new=pages[1].identity)
  let reordered = seal_run_evidence_value(
    "source_evidence", reordered, 16384, 256, 16,
  ).unwrap()
  assert_true(
    validate_effect_dependency_import_bindings(
      [listing_report_reopened_dependency(reordered), ..page_bodies],
    )
    is Err(InvalidBody),
  )
  let wrong_count = seal_run_evidence_value(
    "source_evidence",
    body.replace(old="\"row_count\":101", new="\"row_count\":102"),
    16384,
    256,
    16,
  ).unwrap()
  assert_true(
    validate_effect_dependency_import_bindings(
      [listing_report_reopened_dependency(wrong_count), ..page_bodies],
    )
    is Err(InvalidBody),
  )
  let foreign = seal_completed_file_listing_report_page(
    { ..fields, authority_scope_cid: "sha256:" + "d".repeat(64), },
    1,
    41,
    82,
    rows,
  ).unwrap()
  let foreign_parent = seal_run_evidence_value(
    "source_evidence",
    body.replace(old=pages[1].identity, new=foreign.identity),
    16384,
    256,
    16,
  ).unwrap()
  assert_true(
    validate_effect_dependency_import_bindings([
      listing_report_reopened_dependency(foreign_parent),
      page_bodies[0],
      listing_report_reopened_dependency(foreign),
      page_bodies[2],
    ])
    is Err(InvalidBody),
  )
}

///|
test "listing report dependency reader preserves inline fit and never treats work refusal as extent" {
  let fields = listing_report_codec_fields("connector://gcs/dev/files#records")
  let row = listing_report_codec_row(Some("text/plain"), Some("text/plain"))
  let units = 16384 - 1525
  let exact = { ..row, version: Some("x".repeat(units)), }
  let longer = { ..row, version: Some("x".repeat(units + 1)), }
  let inline = seal_completed_file_listing_observation(fields, 1, [exact]).unwrap()
  let selected = try_seal_completed_file_listing_inline(fields, [exact])
    .unwrap()
    .unwrap()
  assert_eq(
    run_evidence_value_identity(inline),
    run_evidence_value_identity(selected),
  )
  assert_true(
    try_seal_completed_file_listing_inline(fields, [longer]) is Ok(None),
  )
  let exact_page = seal_completed_file_listing_report_page(fields, 0, 0, 1, [
    exact,
  ]).unwrap()
  assert_true(
    listing_report_test_seal_parent(fields, 1, [exact_page])
    is Err(RunEvidenceReferenceMismatch("file_listing_reports.page_cids")),
  )
  let oversized_page = seal_completed_file_listing_report_page(
    fields,
    0,
    0,
    1,
    [longer],
  ).unwrap()
  let source = listing_report_test_seal_parent(fields, 1, [oversized_page]).unwrap()
  let held = listing_report_reopened_dependency(source)
  let bodies = [held, listing_report_reopened_dependency(oversized_page)]
  assert_true(validate_effect_dependency_import_bindings(bodies) is Ok(_))
  let mut remaining = 8000
  let work = units => {
    if units > remaining {
      false
    } else {
      remaining -= units
      true
    }
  }
  assert_true(
    validate_effect_dependency_import_bindings(
      bodies,
      prepared=true,
      work=Some(work),
    )
    is Err(ReferenceLimit),
  )
}

///|
test "listing report supplier selects measured original pages and funds each before emission" {
  let fields = listing_report_codec_fields("connector://gcs/dev/files#records")
  let row = {
    ..listing_report_codec_row(Some("text/plain"), Some("text/plain")),
    version: Some("sha256:" + "9".repeat(64)),
  }
  let rows = Array::makei(101, i => { ..row, row_ordinal: i, })
  let pages = []
  let starts = [0, 41, 82]
  for ordinal, first in starts {
    let stages : Array[FileListingReportPageConstruction] = []
    let inventories : Array[FileListingReportPageInventory] = []
    let (next, page) = issue_next_completed_file_listing_report_page(
      fields,
      ordinal,
      first,
      rows,
      fn(phase, inventory) -> Result[Unit, String] {
        stages.push(phase)
        inventories.push(inventory)
        Ok(())
      },
    ).unwrap()
    assert_eq(next, if ordinal < 2 { starts[ordinal + 1] } else { 101 })
    assert_eq(stages.length(), 2)
    assert_true(stages[0] is MeasureReportPage)
    let (bytes, nodes, depth) = run_evidence_value_wire_usage(page).unwrap()
    guard stages[1] is MaterializeReportPage(funded_b, funded_n, funded_d) else {
      fail("missing original page materialization debit")
    }
    assert_eq((funded_b, funded_n, funded_d), (bytes, nodes, depth))
    let measurement = inventories[0]
    assert_eq(measurement.retained_utf16_units, 0L)
    assert_eq(measurement.retained.record_headers, 0L)
    let materialization = inventories[1]
    assert_true(materialization.retained_utf16_units >= bytes.to_int64())
    assert_true(materialization.workspace_wire_bytes >= bytes.to_int64())
    assert_true(materialization.workspace.record_headers > 0L)
    pages.push(page)
  }
  assert_true(listing_report_test_seal_parent(fields, 101, pages) is Ok(_))
  let mut funded = 0
  let refusal = issue_completed_file_listing_paged_observation(
    fields,
    101,
    pages,
    fn(inventory) {
      funded += 1
      if inventory.retained_utf16_units > 0L {
        Err("parent materialization refused")
      } else {
        Ok(())
      }
    },
  )
  assert_true(
    refusal is Err(ReportPageFunding("parent materialization refused")),
  )
  assert_eq(funded, 2)
}

///|
test "listing report page construction inventory refuses foreign geometry" {
  for
    phase in [
      MaterializeReportPage(92, 15, 3),
      MaterializeReportPage(16385, 15, 3),
      MaterializeReportPage(16384, 14, 3),
      MaterializeReportPage(16384, 257, 3),
      MaterializeReportPage(16384, 15, 4),
    ] {
    assert_true(file_listing_report_page_construction_inventory(phase) is None)
  }
}

///|
test "listing report supplier short reservation does not select a different page" {
  let fields = listing_report_codec_fields("connector://gcs/dev/files#records")
  let row = {
    ..listing_report_codec_row(None, None),
    version: Some("é".repeat(4700)),
  }
  let rows = Array::makei(3, i => { ..row, row_ordinal: i, })
  let (next, page) = issue_next_completed_file_listing_report_page(
    fields,
    0,
    0,
    rows,
    fn(_, _) -> Result[Unit, String] { Ok(()) },
  ).unwrap()
  assert_eq(next, 1)
  let (bytes, nodes, depth) = run_evidence_value_wire_usage(page).unwrap()
  let mut measure = 0
  let mut material = 0
  let result = issue_next_completed_file_listing_report_page(
    fields,
    0,
    0,
    rows,
    (phase, _) => {
      match phase {
        MeasureReportPage => {
          measure += 1
          Ok(())
        }
        MaterializeReportPage(needed, n, d) => {
          material += 1
          if (needed, n, d) == (bytes, nodes, depth) && needed > bytes - 1 {
            Err("original page reservation short")
          } else {
            Ok(())
          }
        }
      }
    },
  )
  assert_true(
    result is Err(ReportPageFunding("original page reservation short")),
  )
  assert_eq((measure, material), (1, 1))
}
