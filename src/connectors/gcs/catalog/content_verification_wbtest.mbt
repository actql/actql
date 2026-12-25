///|
async test "GCS stored content verifies the admitted CRC32C and optional MD5" {
  let metadata = admit_gcs_content_metadata(
    @utf8.encode(
      content_test_wire(extra=",\"md5Hash\":\"JfnnlDI7RTiF9RgfG2JNCw==\""),
    ),
    "bucket",
    "in/é%2F.csv",
    "9007199254740993",
    9L,
    {
      max_bytes: 4096,
      max_nodes: 4096,
      max_depth: 64,
      max_metadata_entries: 4096,
    },
  ).unwrap()
  // "123456789" is the standard CRC32C known byte sequence.
  let observed = []
  let charge : (Int32) -> Result[Unit, String] = count => {
    observed.push(count)
    Ok(())
  }
  let body = b"123456789"
  let verified = verify_gcs_stored_content(metadata, body, charge, () => true, () => {
    true
  })
  assert_eq(verified.unwrap(), "sha256:" + @sha.hex(body))
  assert_eq(observed, [9])
  let wrong_metadata = { ..metadata, md5: Some("AAAAAAAAAAAAAAAAAAAAAA=="), }
  assert_true(
    verify_gcs_stored_content(wrong_metadata, body, charge, () => true, () => {
      true
    })
    is Err(DigestMismatch),
  )
  assert_true(
    verify_gcs_stored_content(metadata, body, charge, () => true, () => false)
    is Err(Interrupted),
  )
}

///|
test "GCS Media uses the admitted exact generation, representation and size" {
  let target = prepare_gcs_versioned_content_target(
    "bucket", "in/", "in/é%2F.csv", "9007199254740993", 2048,
  ).unwrap()
  let metadata_request = target.metadata_request(4096).unwrap()
  assert_eq(
    metadata_request.path,
    "/storage/v1/b/bucket/o/in%2Fe%CC%81%252F.csv?generation=9007199254740993&ifGenerationMatch=9007199254740993",
  )
  assert_eq(metadata_request.headers, [("accept-encoding", "identity")])
  let metadata = target
    .admit_metadata_response(
      {
        use_cid: "original-metadata",
        response: {
          accepted: true,
          status: 200,
          headers: [],
          body: @utf8.encode(
            content_test_wire(extra=",\"contentEncoding\":\"gzip\""),
          ),
        },
      },
      9L,
      {
        max_bytes: 4096,
        max_nodes: 4096,
        max_depth: 64,
        max_metadata_entries: 4096,
      },
    )
    .unwrap()
  let media = target.media_request(metadata).unwrap()
  assert_eq(
    media.path,
    metadata_request.path + "&alt=media&ifMetagenerationMatch=9007199254740995",
  )
  assert_eq(media.headers, [("accept-encoding", "gzip"), ("range", "bytes=0-8")])
  assert_eq(media.max_response_bytes, 9)
  assert_true(
    target.media_request({ ..metadata, generation: "9007199254740992", })
    is None,
  )
}

///|
test "GCS gzip admits only the exact stored byte interval for the observed version" {
  let metadata = admit_gcs_content_metadata(
    @utf8.encode(content_test_wire(extra=",\"contentEncoding\":\"gzip\"")),
    "bucket",
    "in/é%2F.csv",
    "9007199254740993",
    9L,
    {
      max_bytes: 4096,
      max_nodes: 4096,
      max_depth: 64,
      max_metadata_entries: 4096,
    },
  ).unwrap()
  let receipt : @http.Receipt = {
    use_cid: "original-media",
    response: {
      accepted: true,
      status: 206,
      body: b"123456789",
      headers: [
        ("content-encoding", "gzip"),
        ("content-range", "bytes 0-8/9"),
        ("x-goog-generation", "9007199254740993"),
        ("x-goog-metageneration", "9007199254740995"),
      ],
    },
  }
  assert_true(metadata.check_media_response(receipt) is Ok(_))
  assert_true(
    metadata.check_media_response({
      ..receipt,
      response: {
        ..receipt.response,
        headers: [
          ("content-range", "bytes 0-8/*"),
          ("content-encoding", "gzip"),
        ],
      },
    })
    is Err(RepresentationMismatch),
  )
  assert_true(
    metadata.check_media_response({
      ..receipt,
      response: {
        ..receipt.response,
        headers: [
          ("content-range", "bytes 0-8/9"),
          ("content-encoding", "gzip"),
          ("x-goog-generation", "9007199254740994"),
        ],
      },
    })
    is Err(VersionMismatch),
  )
}
