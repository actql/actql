///|
let epoch_authority_fixture_key = "AAECAwQFBgcICQoLDA0ODxAREhMUFRYXGBkaGxwdHh8="

///|
fn epoch_authority_fixture_body(clock : String) -> Bytes {
  @utf8.encode(
    "{\"authentication_key\":\"" +
    epoch_authority_fixture_key +
    "\",\"observed_at\":" +
    clock +
    ",\"version\":\"actql-native-submission-epoch-custody/0.1\"}",
  )
}

///|
test "epoch authority preserves the canonical Native bytes at the clock boundaries" {
  let key = Bytes::makei(32, i => i.to_byte())
  for clock in [0L, 1200L, 9007199168340991L] {
    let expected = epoch_authority_fixture_body(clock.to_string())
    assert_eq(
      encode_client_submission_epoch_custody(key, clock).unwrap(),
      expected,
    )
    let actual = admit_client_submission_epoch_custody(expected).unwrap()
    assert_eq(client_submission_epoch_custody_originals(actual), (key, clock))
  }
  for clock in ["-0", "-1", "9007199168340992", "1200.0", "1.2e3", "\"1200\""] {
    assert_true(
      admit_client_submission_epoch_custody(epoch_authority_fixture_body(clock))
      is Err(CustodyLost),
    )
  }
  assert_true(encode_client_submission_epoch_custody(key, -1L) is Err(Encoding))
  assert_true(
    encode_client_submission_epoch_custody(key, 9007199168340992L)
    is Err(Encoding),
  )
  assert_true(encode_client_submission_epoch_custody(b"x", 0L) is Err(Encoding))
}

///|
test "epoch authority refuses changed format and ambiguous closed fields" {
  let original = epoch_authority_fixture_body("0")
  let suffix = ",\"version\":\"actql-native-submission-epoch-custody/0.1\"}"
  for
    wrong in [
      b" " + original,
      @utf8.encode(
        "{\"authentication_key\":\"AA==\",\"observed_at\":0" + suffix,
      ),
      @utf8.encode(
        "{\"authentication_key\":\"" +
        epoch_authority_fixture_key +
        "\",\"observed_at\":0,\"observed_at\":0" +
        suffix,
      ),
      @utf8.encode(
        "{\"authentication_key\":\"" +
        epoch_authority_fixture_key +
        "\",\"observed_at\":0,\"unknown\":null" +
        suffix,
      ),
      Bytes::makei(4097, _ => 32),
    ] {
    assert_true(
      admit_client_submission_epoch_custody(wrong) is Err(CustodyLost),
    )
  }
}

///|
test "physical epoch transition proposes only an advance on the same original" {
  let key = Bytes::makei(32, i => i.to_byte())
  let wire = epoch_authority_fixture_body("1200")
  let original = Some((key, 1200L))
  for sample in [None, Some(1100L), Some(1200L)] {
    let held = prepare_client_submission_epoch_transition(
      wire, original, sample,
    ).unwrap()
    assert_eq(
      (held.key, held.observed_at, held.replacement),
      (key, 1200L, None),
    )
  }
  let next = prepare_client_submission_epoch_transition(
    wire,
    original,
    Some(1300L),
  ).unwrap()
  assert_eq((next.key, next.observed_at), (key, 1300L))
  assert_eq(next.replacement, Some(epoch_authority_fixture_body("1300")))
  assert_true(
    prepare_client_submission_epoch_transition(wire, Some((key, 1201L)), None)
    is Err(ChangedCustody),
  )
  assert_true(
    prepare_client_submission_epoch_transition(
      wire,
      Some((Bytes::make(32, 2), 1200L)),
      Some(1300L),
    )
    is Err(ChangedCustody),
  )
  assert_true(
    prepare_client_submission_epoch_transition(wire, original, Some(-1L))
    is Err(InvalidClock),
  )
  assert_true(
    prepare_client_submission_epoch_transition(b" " + wire, None, Some(1300L))
    is Err(InvalidCustody(CustodyLost)),
  )
}
