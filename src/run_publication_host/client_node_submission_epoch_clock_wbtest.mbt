///|
test "Node epoch keeps the original admitted floor until the validity interval changes" {
  let epoch = admit_client_submission_epoch_token(original_submission_token).unwrap()
  fn custody(clock) {
    admit_client_submission_epoch_custody(epoch_authority_fixture_body(clock)).unwrap()
  }
  let first = select_client_node_submission_epoch_clock(
    custody("0"),
    epoch,
    1200L,
    None,
  ).unwrap()
  assert_eq(
    client_node_submission_epoch_clock_values(first),
    (1200L, 1200L, @request_scope.Admissible),
  )
  let within = select_client_node_submission_epoch_clock(
    custody("1200"),
    epoch,
    1500L,
    Some(first),
  ).unwrap()
  assert_eq(
    client_node_submission_epoch_clock_values(within),
    (1500L, 1200L, @request_scope.Admissible),
  )
  let external = select_client_node_submission_epoch_clock(
    custody("1600"),
    epoch,
    1100L,
    Some(within),
  ).unwrap()
  assert_eq(
    client_node_submission_epoch_clock_values(external),
    (1600L, 1600L, @request_scope.Admissible),
  )
  let expired = select_client_node_submission_epoch_clock(
    custody("1600"),
    epoch,
    2000L,
    Some(external),
  ).unwrap()
  assert_eq(
    client_node_submission_epoch_clock_values(expired),
    (2000L, 2000L, @request_scope.Expired),
  )
  let authority = inventory_row(
    "authority",
    epoch_authority_fixture_body("1600"),
    revision=4L,
  )
  assert_true(
    prepare_client_node_submission_epoch_floor(external, authority) is Ok(None),
  )
  assert_eq(
    prepare_client_node_submission_epoch_floor(expired, authority).unwrap(),
    Some(epoch_authority_fixture_body("2000")),
  )
  assert_true(
    prepare_client_node_submission_epoch_floor(expired, {
      ..authority,
      body: epoch_authority_fixture_body("1500"),
    })
    is Err(CustodyLost),
  )
  assert_true(
    prepare_client_node_submission_epoch_floor(expired, {
      ..authority,
      revision: 9223372036854775807L,
    })
    is Err(Encoding),
  )
  let foreign = admit_client_submission_epoch_token(
    original_submission_token.replace(old="2000", new="2001"),
  ).unwrap()
  assert_true(
    select_client_node_submission_epoch_clock(
      custody("1600"),
      foreign,
      2000L,
      Some(external),
    )
    is Err(ChangedEpoch),
  )
  assert_true(
    select_client_node_submission_epoch_clock(
      custody("1600"),
      epoch,
      -1L,
      Some(external),
    )
    is Err(InvalidClock),
  )
}
