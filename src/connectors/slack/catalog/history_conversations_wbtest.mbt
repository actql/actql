///|
fn conversation_limits() -> @list.DecodeLimits {
  {
    max_bytes: 8192,
    max_nodes: 512,
    max_depth: 16,
    max_rows: 10,
    max_cursor_bytes: 64,
    max_value_nodes: 100,
    max_value_text_bytes: 4096,
    column_text_limits: {},
  }
}

///|
test "Slack history conversations admit original IM and MPIM fields without invented channel metadata" {
  let raw =
    #|{"ok":true,"channels":[{"id":"D-original","is_im":true,"is_mpim":false},{"id":"G-original","is_im":false,"is_mpim":true,"name":"group","num_members":9007199254740993}],"response_metadata":{"next_cursor":"next+/="}}
  let page = project_slack_list(
    history_channels,
    @utf8.encode(raw),
    conversation_limits(),
  ).unwrap()
  assert_eq(page.data.response_sha256, @sha.hex(@utf8.encode(raw)))
  assert_eq(page.data.next_cursor, Some("next+/="))
  assert_eq(@list.page_keys(page.data).to_owned(), ["D-original", "G-original"])
  assert_eq(
    @list.rows_wire(page.data, ["id", "name", "member_count"][:], 4096, 100, 8).unwrap(),
    (
      #|[{"id":"D-original","name":null,"member_count":null},{"id":"G-original","name":"group","member_count":"9007199254740993"}]
    ),
  )
  assert_true(
    project_slack_list(
      channels_definition(),
      @utf8.encode(raw),
      conversation_limits(),
    )
    is Err(InvalidCell("is_im")),
  )
}

///|
test "Slack conversation kinds are typed until emission and retain missing observations" {
  let raw =
    #|{"ok":true,"channels":[{"id":"C1","is_channel":true,"is_private":false},{"id":"C2","is_channel":true,"is_private":true},{"id":"G-old","is_group":true,"is_private":true},{"id":"D1","is_im":true,"user":"U1"},{"id":"G1","is_mpim":true},{"id":"C-unknown"}]}
  let page = project_slack_list(
    conversations_definition(),
    @utf8.encode(raw),
    conversation_limits(),
  ).unwrap()
  let input = @list.admit_response(@utf8.encode(raw), 8192, 512, 16).unwrap()
  let originals = @decode.lookup(input.root, "channels").unwrap()
  let kinds = []
  for index in 0..<6 {
    let row = @decode.open_object(@decode.element_at(originals, index).unwrap()).unwrap()
    let im = @decode.lookup(row, "is_im") is Some(flag) &&
      @decode.boolean(flag) is Ok(true)
    let mpim = @decode.lookup(row, "is_mpim") is Some(flag) &&
      @decode.boolean(flag) is Ok(true)
    kinds.push(conversation_kind(row, im, mpim).unwrap())
  }
  assert_true(kinds[0] is Some(PublicChannel))
  assert_true(kinds[1] is Some(PrivateChannel))
  assert_true(kinds[2] is Some(PrivateChannel))
  assert_true(kinds[3] is Some(DirectMessage))
  assert_true(kinds[4] is Some(GroupDirectMessage))
  assert_true(kinds[5] is None)
  let expected =
    #|[{"kind":"public_channel","user":null},{"kind":"private_channel","user":null},{"kind":"private_channel","user":null},{"kind":"im","user":"U1"},{"kind":"mpim","user":null},{"kind":null,"user":null}]
  assert_eq(
    @list.rows_wire(page.data, ["kind", "user"][:], 4096, 100, 8).unwrap(),
    expected,
  )
}

///|
test "Slack conversation list checks its extra fields without tightening history admission" {
  for
    row in [
      "{\"id\":\"D1\",\"is_im\":true,\"user\":123}", "{\"id\":\"C1\",\"is_channel\":\"true\"}",
      "{\"id\":\"D1\",\"is_im\":true,\"is_mpim\":true}",
    ] {
    let bytes = @utf8.encode("{\"ok\":true,\"channels\":[" + row + "]}")
    assert_true(
      project_slack_list(
        conversations_definition(),
        bytes,
        conversation_limits(),
      )
      is Err(InvalidCell(_)),
    )
    assert_true(
      project_slack_list(history_channels, bytes, conversation_limits())
      is Ok(_),
    )
  }
}

///|
test "Slack history conversations reject malformed discriminants and unselected known fields" {
  for flag in ["is_im", "is_mpim"] {
    for value in ["null", "0", "\"false\"", "[]", "{}"] {
      let raw = "{\"ok\":true,\"channels\":[{\"id\":\"D\",\"" +
        flag +
        "\":" +
        value +
        "}]}"
      match
        project_slack_list(
          history_channels,
          @utf8.encode(raw),
          conversation_limits(),
        ) {
        Err(issue) => assert_eq(issue, InvalidCell(flag))
        Ok(_) => fail("Malformed conversation discriminant: " + flag)
      }
    }
  }
  for
    cell in [
      "\"name\":[]", "\"num_members\":9223372036854775808", "\"is_private\":0", "\"topic\":[]",
    ] {
    let raw = "{\"ok\":true,\"channels\":[{\"id\":\"D\",\"is_im\":true," +
      cell +
      "}]}"
    assert_true(
      project_slack_list(
        history_channels,
        @utf8.encode(raw),
        conversation_limits(),
      )
      is Err(_),
    )
  }
}

///|
test "Slack history conversation budgets duplicate ids and ordinary channel bytes stay exact" {
  let bytes = @utf8.encode(
    (
      #|{"ok":true,"channels":[{"id":"C-original","is_im":false,"is_mpim":false,"created":0}]}
    ),
  )
  let ordinary = project_slack_list(
    channels_definition(),
    bytes,
    conversation_limits(),
  ).unwrap()
  let history = project_slack_list(
    history_channels,
    bytes,
    conversation_limits(),
  ).unwrap()
  assert_eq(ordinary.data.response_sha256, history.data.response_sha256)
  assert_eq(
    @list.rows_wire(
      ordinary.data,
      @list.column_names(channels_definition().spec)[:],
      4096,
      100,
      8,
    ).unwrap(),
    @list.rows_wire(
      history.data,
      @list.column_names(channels_definition().spec)[:],
      4096,
      100,
      8,
    ).unwrap(),
  )
  assert_true(
    project_slack_list(history_channels, bytes, {
      ..conversation_limits(),
      max_bytes: bytes.length() - 1,
    })
    is Err(BudgetExceeded),
  )
  assert_true(
    project_slack_list(history_channels, bytes, {
      ..conversation_limits(),
      max_value_nodes: 7,
    })
    is Err(BudgetExceeded),
  )
  assert_true(
    project_slack_list(
      history_channels,
      @utf8.encode(
        (
          #|{"ok":true,"channels":[{"id":"D","is_im":true},{"id":"D","is_im":true}]}
        ),
      ),
      conversation_limits(),
    )
    is Err(DuplicateKey),
  )
}

///|
test "Slack history conversation is an exact original history selection not a copied identity" {
  let bytes = @utf8.encode(
    (
      #|{"ok":true,"channels":[{"id":"D-original","is_im":true}]}
    ),
  )
  let page = project_slack_list(history_channels, bytes, conversation_limits()).unwrap()
  let copy = project_slack_list(history_channels, bytes, conversation_limits()).unwrap()
  let history = prepare_slack_message_history_from_channel(
    page,
    0,
    {
      max_bytes: 8192,
      max_nodes: 512,
      max_depth: 16,
      max_rows: 10,
      max_cursor_bytes: 64,
      max_value_nodes: 100,
      max_value_text_bytes: 4096,
    },
    4,
  ).unwrap()
  assert_true(slack_message_history_matches_channel(history, page, 0))
  assert_false(slack_message_history_matches_channel(history, copy, 0))
  let request = begin_slack_message_history(history).unwrap()
  assert_eq(slack_message_history_request_channel(request), "D-original")
}

///|
test "Slack conversation labels do not consume the observed text budget" {
  let body = b"{\"ok\":true,\"channels\":[{\"id\":\"D1\",\"is_im\":true,\"user\":\"U1\"}]}"
  let spec = conversations_definition()
  let limits = {
    ..conversation_limits(),
    max_value_text_bytes: 4,
    max_value_nodes: 10,
  }
  let page = project_slack_list(spec, body, limits).unwrap()
  assert_eq(
    @list.rows_wire(page.data, ["kind", "user"][:], 100, 16, 8).unwrap(),
    "[{\"kind\":\"im\",\"user\":\"U1\"}]",
  )
  assert_true(
    project_slack_list(spec, body, { ..limits, max_value_text_bytes: 3, })
    is Err(BudgetExceeded),
  )
  assert_true(
    project_slack_list(spec, body, { ..limits, max_value_nodes: 9, })
    is Err(BudgetExceeded),
  )
}
