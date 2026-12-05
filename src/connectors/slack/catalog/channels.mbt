///|
priv enum SlackConversationKind {
  PublicChannel
  PrivateChannel
  DirectMessage
  GroupDirectMessage
}

///|
// Read the exact numeric token from this response's original span. The source
// parser's binary64 placeholder never supplies a count or timestamp identity.
// Exact integral decimal/exponent spellings are normalized without rounding.
fn exact_slack_integer(
  cursor : @decode.Cursor,
  token : BytesView,
  max_bytes : Int32,
) -> Int64? {
  guard @decode.view(cursor) is @decode.NumberValue(_) else { return None }
  let raw = @utf8.decode(token) catch { _ => return None }
  guard @admitted.normalize_decimal_text(raw, 19, 0, max_bytes) is Ok(canonical) else {
    return None
  }
  match @scalar.read_decimal_int64(canonical) {
    Ok(value) => Some(value)
    Err(_) => None
  }
}

///|
fn optional_conversation_flag(
  row : @decode.ObjectView,
  name : String,
) -> Result[Bool?, @list.ListIssue] {
  match @decode.lookup(row, name) {
    None => Ok(None)
    Some(value) =>
      match @decode.boolean(value) {
        Ok(flag) => Ok(Some(flag))
        Err(_) => Err(InvalidCell(name))
      }
  }
}

///|
fn conversation_kind(
  row : @decode.ObjectView,
  im : Bool,
  mpim : Bool,
) -> Result[SlackConversationKind?, @list.ListIssue] {
  if im && mpim {
    return Err(InvalidCell("kind"))
  }
  if im {
    return Ok(Some(DirectMessage))
  }
  if mpim {
    return Ok(Some(GroupDirectMessage))
  }
  match optional_conversation_flag(row, "is_group") {
    Err(issue) => return Err(issue)
    // Older private channels use is_group rather than is_channel.
    Ok(Some(true)) => return Ok(Some(PrivateChannel))
    Ok(_) => ()
  }
  match optional_conversation_flag(row, "is_channel") {
    Err(issue) => Err(issue)
    Ok(Some(true)) =>
      optional_conversation_flag(row, "is_private").map(flag => {
        flag.map(flag => if flag { PrivateChannel } else { PublicChannel })
      })
    Ok(_) => Ok(None)
  }
}

///|
fn public_or_private(row : @decode.ObjectView) -> Result[Unit, @list.ListIssue] {
  match optional_conversation_flag(row, "is_im") {
    Ok(Some(true)) => return Err(InvalidCell("is_im"))
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  match optional_conversation_flag(row, "is_mpim") {
    Ok(Some(true)) => Err(InvalidCell("is_mpim"))
    Ok(_) => Ok(())
    Err(issue) => Err(issue)
  }
}

///|
fn check_direct_flags(
  row : @decode.ObjectView,
) -> Result[Unit, @list.ListIssue] {
  optional_conversation_flag(row, "is_im").bind(_ => {
    optional_conversation_flag(row, "is_mpim").map(_ => ())
  })
}

///|
fn exact_channel_number(
  row : @list.RowInput,
  field : String,
  name : String,
  contract : @contract.Contract,
  convert : (Int64, @contract.Contract) -> @admitted.CheckedValue?,
) -> Result[@admitted.CheckedValue, @list.ListIssue] {
  match @decode.field(row.object, field) {
    Missing | ExplicitNull =>
      Ok(@admitted.checked_null_value(contract).unwrap())
    Present(cursor) => {
      guard @list.original_token(row, cursor) is Some(token) &&
        exact_slack_integer(cursor, token, token.length()) is Some(integer) &&
        integer >= 0L &&
        convert(integer, contract) is Some(value) else {
        return Err(InvalidCell(name))
      }
      Ok(value)
    }
  }
}

///|
fn channel_created(
  integer : Int64,
  contract : @contract.Contract,
) -> @admitted.CheckedValue? {
  guard integer <= 9223372036854775L &&
    @admitted.epoch_milliseconds_timestamp(integer * 1000L) is Some(text) else {
    return None
  }
  @admitted.checked_timestamp_conversion(text, contract)
}

///|
fn channel_columns() -> Array[@list.Column] {
  let count = @contract.primitive(Signed64Type, nullable=true)
  let timestamp = @contract.primitive(TimestampType, nullable=true)
  [
    column("id", StringType, ["id"], nullable=false),
    column("name", StringType, ["name"]),
    column("topic", StringType, ["topic", "value"]),
    column("purpose", StringType, ["purpose", "value"]),
    {
      name: "member_count",
      contract: count,
      text_limit: None,
      source: Derived(row => {
        exact_channel_number(row, "num_members", "member_count", count, (
          value,
          contract,
        ) => {
          @admitted.recheck_runtime_value_usage(
            @admitted.signed64_value(value),
            contract,
            { max_nodes: 1, max_depth: 1, max_text_bytes: 0, },
          ).map(result => result.0)
        })
      }),
    },
    column("is_private", BooleanType, ["is_private"]),
    column("is_archived", BooleanType, ["is_archived"]),
    {
      name: "created",
      contract: timestamp,
      text_limit: None,
      source: Derived(row => {
        exact_channel_number(
          row, "created", "created", timestamp, channel_created,
        )
      }),
    },
  ]
}

///|
fn conversation_kind_value(
  row : @decode.ObjectView,
  labels : @contract.Contract,
) -> Result[@admitted.CheckedValue, @list.ListIssue] {
  let im = @decode.lookup(row, "is_im") is Some(flag) &&
    @decode.boolean(flag) is Ok(true)
  let mpim = @decode.lookup(row, "is_mpim") is Some(flag) &&
    @decode.boolean(flag) is Ok(true)
  conversation_kind(row, im, mpim).map(kind => {
    match kind {
      None => @admitted.checked_null_value(labels).unwrap()
      Some(kind) => {
        let label = match kind {
          PublicChannel => "public_channel"
          PrivateChannel => "private_channel"
          DirectMessage => "im"
          GroupDirectMessage => "mpim"
        }
        @admitted.checked_text_value(
          label,
          @contract.with_nullability(labels, false),
        ).unwrap()
      }
    }
  })
}

///|
fn conversation_user(
  row : @decode.ObjectView,
  contract : @contract.Contract,
) -> Result[@admitted.CheckedValue, @list.ListIssue] {
  guard @decode.lookup(row, "is_im") is Some(im) &&
    @decode.boolean(im) is Ok(true) else {
    return Ok(@admitted.checked_null_value(contract).unwrap())
  }
  match @decode.field(row, "user") {
    Missing | ExplicitNull =>
      Ok(@admitted.checked_null_value(contract).unwrap())
    Present(cursor) => {
      guard @decode.text(cursor) is Ok(peer) && !peer.is_empty() else {
        return Err(InvalidCell("user"))
      }
      Ok(
        @admitted.checked_text_value(
          peer,
          @contract.with_nullability(contract, false),
        ).unwrap(),
      )
    }
  }
}

///|
fn conversation_columns() -> Array[@list.Column] {
  let columns = channel_columns()
  let string = @contract.primitive(StringType, nullable=true)
  let labels = @contract.string_enum_contract(
    ["public_channel", "private_channel", "im", "mpim"],
    { max_nodes: 8, max_depth: 2, max_text_bytes: 64, },
    nullable=true,
  ).unwrap()
  columns.push({
    name: "kind",
    contract: string,
    text_limit: None,
    source: Derived(row => conversation_kind_value(row.object, labels)),
  })
  columns.push({
    name: "user",
    contract: string,
    text_limit: None,
    source: Derived(row => conversation_user(row.object, string)),
  })
  columns
}
