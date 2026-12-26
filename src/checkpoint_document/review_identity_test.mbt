///|
fn review_limits(max_wire_bytes : Int32) -> @checkpoint_document.Limits {
  { max_wire_bytes, max_nodes: 1000, max_depth: 16, }
}

// Independent literal preimages: sorted UTF-16 keys, exact DATA strings and
// root-only self exclusion. No product serializer generated these constants.

///|
let model_review_wire = "{\"displayed_scope\":{\"label\":\"é\\r\\n\",\"review_projection_cid\":\"sha256:0000000000000000000000000000000000000000000000000000000000000000\"},\"review_projection_cid\":\"sha256:e6ce9d746e603404a18538dd03b0c2e9cf17b103b9d0ab890082fb1faf639bd9\",\"version\":\"actql-run-review-projection/0.1\"}"

///|
let model_review_cid = "sha256:e6ce9d746e603404a18538dd03b0c2e9cf17b103b9d0ab890082fb1faf639bd9"

///|
let effect_review_wire = "{\"displayed_rows\":[{\"é\":\"é\\r\\n\",\"é\":\"é\",\"😀\":\"astral\",\"\":\"bmp\"}],\"review_projection_cid\":\"sha256:b632384371a1644f6d747d46b6a32fc759af749b602f074985c19a3509aba646\",\"version\":\"actql-review-projection/0.1\"}"

///|
let effect_review_cid = "sha256:b632384371a1644f6d747d46b6a32fc759af749b602f074985c19a3509aba646"

///|
test "pure review integrity preserves existing Model and opaque Effect preimages" {
  for
    (wire, cid) in [
      (model_review_wire, model_review_cid),
      (effect_review_wire, effect_review_cid),
    ] {
    assert_true(
      @checkpoint_document.review_bytes_match_cid(
        @utf8.encode(wire),
        cid,
        review_limits(10000),
      ),
    )
  }
}

///|
test "semantic review requires original canonical bytes while legacy keeps full-byte identity" {
  for wire in [" " + model_review_wire, "\u{feff}" + model_review_wire] {
    assert_false(
      @checkpoint_document.review_bytes_match_cid(
        @utf8.encode(wire),
        model_review_cid,
        review_limits(10000),
      ),
    )
  }
  assert_false(
    @checkpoint_document.review_bytes_match_cid(
      @utf8.encode(
        model_review_wire.replace(
          old="actql-run-review-projection/0.1",
          new="actql-run-review-projection/other",
        ),
      ),
      model_review_cid,
      review_limits(10000),
    ),
  )
  assert_true(
    @checkpoint_document.review_bytes_match_cid(
      b"",
      "sha256:e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855",
      review_limits(10000),
    ),
  )
  assert_true(
    @checkpoint_document.review_bytes_match_cid(
      Bytes::from_array([255]),
      "sha256:a8100ae6aa1940d0b663bb31cd466142ebbdbd5187131b92d93818987832eb89",
      review_limits(10000),
    ),
  )
}

///|
test "review byte allowance is checked before either identity path" {
  let raw = @utf8.encode(effect_review_wire)
  assert_true(
    @checkpoint_document.review_bytes_match_cid(
      raw,
      effect_review_cid,
      review_limits(raw.length()),
    ),
  )
  assert_false(
    @checkpoint_document.review_bytes_match_cid(
      raw,
      effect_review_cid,
      review_limits(raw.length() - 1),
    ),
  )
  assert_false(
    @checkpoint_document.review_bytes_match_cid(
      raw,
      model_review_cid,
      review_limits(10000),
    ),
  )
}

///|
test "review wire checks the original envelope once and verifies canonical bytes" {
  let checkpoint = "sha256:cccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccc"
  let artifact = "sha256:2d711642b726b04401627ca9fbac32f5c8530fb1903cc4db02258717921a4881"
  let wire : Json = {
    "kind": "review",
    "checkpointCid": checkpoint,
    "artifactCid": artifact,
    "byteLength": 1,
    "contentBase64": "eA==",
  }
  let encoded = wire.stringify()
  let result = @checkpoint_document.read_review_reply_wire(
    encoded, checkpoint, 1, 512,
  )
  inspect(result.map(value => value.artifact_cid).unwrap(), content=artifact)
  inspect(result.map(value => value.bytes.length()).unwrap(), content="1")
  assert_true(
    @checkpoint_document.read_review_reply_wire(
      encoded.replace(old="eA==", new="eB=="),
      checkpoint,
      1,
      512,
    )
    is Err(ReviewIntegrityFailed),
  )
  assert_true(
    @checkpoint_document.read_review_reply_wire(
      encoded.replace(old="{", new="{\"kind\":\"review\","),
      checkpoint,
      1,
      512,
    )
    is Err(InvalidHostCheckpointReview),
  )
}
