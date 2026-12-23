///|
fn gmail_provider_response(body : String) -> @http.Response {
  { accepted: true, status: 200, headers: [], body: @utf8.encode(body), }
}

///|
fn gmail_fixture_document(wire : String) -> @decode.Cursor {
  let document = @source.parse_json_bytes(@utf8.encode(wire), {
    max_input_bytes: 4096,
    max_nodes: 512,
    max_depth: 16,
  }).unwrap()
  @decode.admit(document, {
    max_nodes: 512,
    max_depth: 16,
    max_string_bytes: 4096,
    max_total_string_bytes: 4096,
  }).unwrap()
}

///|
test "Gmail staged Site admits the list limit and independent metadata limit" {
  let profile_wire =
    #|{"version":"actql-installed-gmail-source/0.1","connectorId":"mailbox","mailbox":"support+box@example.test","resource":"threads","siteProfilePath":"/fixture/gmail-site.json","accountConfigurationWire":"{}","limits":{"maxResponseBytes":4096,"maxTotalResponseBytes":16384,"maxNodes":512,"maxDepth":16,"pageSize":2,"maxPages":2,"maxThreads":2,"maxMailboxBytes":128,"maxTargetBytes":2048,"maxIdBytes":128,"maxTokenBytes":128,"maxMessages":4,"maxLabels":8,"maxHeaders":8,"maxHeaderUnits":128,"maxCommentDepth":4,"maxValueNodes":32,"maxValueTextBytes":4096,"maxRowsWireBytes":4096,"maxRowsWireNodes":128,"maxRowsWireDepth":16,"maxDeclarationBytes":4096,"maxDeclarationNodes":1000,"maxSecretBytes":128,"maxCaBytes":16384}}
  let profile = gmail_fixture_document(profile_wire)
  let site_wire =
    #|{"version":"actql-installed-gmail-site/0.1","apiOrigin":"https://127.0.0.1:12345","credentialAuthorityId":"fixture","credentialKeyId":"key","credentialPrivateKeyPath":"/fixture/authority.key","credentialSecretPath":"/fixture/token","environment":"test","namespaceId":"gmail-fixture","siteKey":"gmail-fixture","siteGeneration":1,"caPath":"/fixture/ca.pem","journalRoot":"/fixture/journal"}
  let site = gmail_fixture_document(site_wire)
  guard read_gmail_source_profile(profile) is Ok(_) else {
    fail("Profile limits")
  }
  let expected_limits = [
    4096, 16384, 512, 16, 1, 2, 4, 2, 128, 128, 2048, 32, 4096, 4096, 128, 16,
  ]
  assert_true(
    @local.installed_json_followup_source_reader_capacity(
      expected_limits, 5, 128, 2, 0,
    )
    is Some(_),
    msg="Follow-up capacity",
  )
  guard admit_gmail_source_definition(profile, site) is Ok(definition) else {
    fail("Site limits")
  }
  assert_eq(definition.operations.length(), 2)
  assert_eq(definition.operations[0].max_responses, 2)
  assert_eq(definition.operations[1].max_responses, 2)
  assert_eq(definition.bounds.max_responses, 4)
  assert_eq(definition.bounds.transfer_bytes, 16384L)
  assert_true(
    definition.operations[1].route
    is FixedPath(
      "/gmail/v1/users/support%2Bbox%40example.test/threads",
      ChildPath,
    ),
  )
}

///|
test "Gmail list names exact dependent metadata requests and rejects another thread" {
  let wire : GmailSourceProjectionLimits = {
    target_bytes: 2048,
    wire_bytes: 4096,
    wire_nodes: 128,
    wire_depth: 16,
  }
  let codec = gmail_threads_codec(
    "/gmail/v1/users/test%40example.test/threads",
    ["id", "subject"],
    2,
    {
      max_bytes: 4096,
      max_nodes: 512,
      max_depth: 16,
      max_rows: 2,
      max_id_bytes: 128,
      max_token_bytes: 128,
    },
    {
      max_bytes: 4096,
      max_nodes: 512,
      max_depth: 16,
      max_messages: 4,
      max_labels: 8,
      max_headers: 8,
      max_header_units: 128,
      max_comment_depth: 4,
      max_value_nodes: 32,
      max_value_text_bytes: 4096,
    },
    wire,
  )
  let first = (codec.request)(None, 2L).unwrap()
  assert_eq(first.operation, "gmail:threads:list")
  let list = gmail_provider_response(
    (
      #|{"threads":[{"id":"a/+"},{"id":"b"}],"nextPageToken":"next/+ ="}
    ),
  )
  guard (codec.consume)(first, list, 2L) is Ok(Followups(followups)) else {
    fail("Gmail did not admit its declared follow-ups")
  }
  assert_eq(followups.requests.length(), 2)
  assert_eq(followups.requests[0].key, "a/+")
  assert_eq(followups.requests[1].key, "b")
  guard followups.after is Cursor(cursor) else { fail("Missing exact cursor") }
  assert_eq(cursor, "next/+ =")
  assert_true(
    (codec.request)(Some(cursor), 2L).unwrap().path.has_suffix(
      "&pageToken=next%2F%2B%20%3D",
    ),
  )
  let detail = followups.requests[0].request
  assert_true(
    detail.path.contains(
      "/threads/a%2F%2B?format=metadata&metadataHeaders=Subject&metadataHeaders=Date&fields=",
    ),
  )
  let response = gmail_provider_response(
    (
      #|{"id":"a/+","messages":[{"id":"message","threadId":"a/+","internalDate":"0","payload":{"headers":[{"name":"Subject","value":"Original é"}]}}]}
    ),
  )
  guard (codec.consume)(detail, response, 2L) is Ok(Rows(page)) else {
    fail("The admitted metadata response did not produce a row")
  }
  assert_eq(page.row_keys, ["a/+"])
  assert_eq(page.rows_wire, "[{\"id\":\"a/+\",\"subject\":\"Original é\"}]")
  assert_true(
    (codec.consume)(followups.requests[1].request, response, 2L)
    is Err(InvalidResponse),
  )
  assert_true((codec.consume)(first, list, 1L) is Err(ResponseCapacity))
}

///|
test "Gmail labels use one exact mailbox response with original row keys" {
  let codec = gmail_labels_codec(
    "/gmail/v1/users/test%40example.test/labels",
    ["name"],
    {
      max_bytes: 4096,
      max_nodes: 128,
      max_depth: 8,
      max_rows: 2,
      max_value_nodes: 16,
      max_value_text_bytes: 128,
    },
    { target_bytes: 1024, wire_bytes: 4096, wire_nodes: 128, wire_depth: 8, },
  )
  let request = (codec.request)(None, 2L).unwrap()
  assert_eq(
    request.path,
    "/gmail/v1/users/test%40example.test/labels?fields=labels%28id%2Cname%2Ctype%29",
  )
  let response = gmail_provider_response(
    (
      #|{"labels":[{"id":"INBOX","name":"Inbox","type":"system"}]}
    ),
  )
  guard (codec.consume)(request, response, 2L) is Ok(Rows(page)) else {
    fail("The Gmail labels response did not produce its declared row")
  }
  assert_eq(page.rows_wire, "[{\"name\":\"Inbox\"}]")
  assert_eq(page.row_keys, ["INBOX"])
  assert_true(page.position is Done)
}
