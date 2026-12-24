///|
pub(all) enum RestOffsetEnd {
  ShortPage
  TotalAt(Array[String])
}

///|
pub(all) enum RestPagination {
  Single
  Cursor(parameter~ : String, at~ : Array[String], more_at~ : Array[String]?)
  PageToken(parameter~ : String, at~ : Array[String])
  Offset(parameter~ : String, start~ : Int64, end~ : RestOffsetEnd)
  NextUrl(at~ : Array[String])
  LinkNext
}

///|
#derive(Eq, Debug)
pub(all) enum RestPageIssue {
  InvalidDefinition
  RejectedResponse
  InvalidResponse
  ProviderError(String)
  InvalidContinuation
  ContinuationLimit
  RepeatedContinuation
  PageLimit
  RowLimit
}

///|
#derive(Eq, Debug)
pub(all) enum RestPagePosition {
  First
  Query(parameter~ : String, value~ : String)
  OffsetAt(parameter~ : String, value~ : Int64)
  Target(String)
  End
}

///|
pub(all) enum RestCursorTokenForm {
  Nullable
  PresentText(empty_ends~ : Bool)
}

///|
fn rest_response_at(
  original : @decode.Cursor,
  path : Array[String],
) -> Result[@decode.Cursor?, RestPageIssue] {
  let mut cursor = original
  for key in path {
    guard @decode.open_object(cursor) is Ok(object) else {
      return Err(InvalidResponse)
    }
    guard @decode.lookup(object, key) is Some(field) else { return Ok(None) }
    cursor = field
  }
  Ok(Some(cursor))
}

///|
pub fn rest_cursor_value(
  field : (Array[String]) -> Result[@decode.Cursor?, RestPageIssue],
  path : Array[String],
  more_at : Array[String]?,
  max_bytes : Int32,
  form~ : RestCursorTokenForm = Nullable,
) -> Result[String?, RestPageIssue] {
  let more = if more_at is Some(flag_path) {
    guard field(flag_path) is Ok(Some(flag)) &&
      @decode.boolean(flag) is Ok(value) else {
      return Err(InvalidResponse)
    }
    Some(value)
  } else {
    None
  }
  guard field(path) is Ok(found) else { return Err(InvalidContinuation) }
  match found {
    None if more is None => Ok(None)
    Some(value) if form is Nullable &&
      @decode.is_null(value) &&
      !(more is Some(true)) => Ok(None)
    Some(value) if !(more is Some(false)) => {
      guard @decode.text(value) is Ok(text) else {
        return Err(InvalidContinuation)
      }
      if text.is_empty() {
        return match form {
          Nullable | PresentText(empty_ends=true) if more is None => Ok(None)
          _ => Err(InvalidContinuation)
        }
      }
      if rest_text_fits(text, max_bytes) {
        Ok(Some(text))
      } else {
        Err(ContinuationLimit)
      }
    }
    _ => Err(InvalidContinuation)
  }
}

///|
fn rest_text_fits(value : String, max_bytes : Int32) -> Bool {
  @scalar.admit_utf8_length(value, max_bytes) is Ok(_)
}

///|
fn rest_token_position(
  original : @decode.Cursor,
  parameter : String,
  at : Array[String],
  more_at : Array[String]?,
  max_bytes : Int32,
) -> Result[RestPagePosition, RestPageIssue] {
  rest_cursor_value(
    path => rest_response_at(original, path),
    at,
    more_at,
    max_bytes,
  ).map(token => {
    match token {
      Some(value) => Query(parameter~, value~)
      None => End
    }
  })
}

///|
fn rest_offset_position(
  original : @decode.Cursor,
  body : Bytes,
  parameter : String,
  offset : Int64,
  row_count : Int32,
  requested_rows : Int32,
  end : RestOffsetEnd,
) -> Result[RestPagePosition, RestPageIssue] {
  guard offset >= 0L &&
    row_count >= 0 &&
    requested_rows > 0 &&
    offset <= 9223372036854775807L - row_count.to_int64() else {
    return Err(InvalidContinuation)
  }
  let next = offset + row_count.to_int64()
  let more = match end {
    ShortPage => row_count >= requested_rows
    TotalAt(path) => {
      guard rest_response_at(original, path) is Ok(Some(total)) &&
        @decode.view(total) is @decode.NumberValue(_) else {
        return Err(InvalidContinuation)
      }
      let span = @decode.cursor_span(total)
      guard span.start_byte >= 0 &&
        span.end_byte > span.start_byte &&
        span.end_byte <= body.length() else {
        return Err(InvalidContinuation)
      }
      let raw = @utf8.decode(body[span.start_byte:span.end_byte]) catch {
        _ => return Err(InvalidContinuation)
      }
      guard @scalar.read_decimal_int64(raw) is Ok(total) && total >= next else {
        return Err(InvalidContinuation)
      }
      next < total
    }
  }
  if !more {
    Ok(End)
  } else if row_count == 0 {
    Err(InvalidContinuation)
  } else {
    Ok(OffsetAt(parameter~, value=next))
  }
}

///|
fn rest_bind_next_target(
  candidate : String,
  origin : String,
  path : String,
  max_bytes : Int32,
) -> Result[RestPagePosition, RestPageIssue] {
  guard rest_text_fits(candidate, max_bytes) else {
    return Err(InvalidContinuation)
  }
  let target = if candidate.has_prefix(origin) {
    candidate[origin.length():].to_owned()
  } else if candidate.has_prefix("?") {
    path + candidate
  } else {
    candidate
  }
  // Bind continuation to the original resource path. Preserve the encoded
  // provider query and never pass an authority or a fragment to the transport.
  guard (target == path || target.has_prefix(path + "?")) &&
    credential_request_target(target) is Some(_) else {
    return Err(InvalidContinuation)
  }
  Ok(Target(target))
}

///|
pub fn rest_first_position(pagination : RestPagination) -> RestPagePosition {
  match pagination {
    Offset(parameter~, start~, ..) => OffsetAt(parameter~, value=start)
    _ => First
  }
}

///|
pub fn rest_next_position(
  pagination : RestPagination,
  position : RestPagePosition,
  original : @decode.Cursor,
  body : Bytes,
  headers : Array[(String, String)],
  origin~ : String,
  path~ : String,
  row_count~ : Int32,
  requested_rows~ : Int32,
  max_continuation_bytes~ : Int32,
) -> Result[RestPagePosition, RestPageIssue] {
  match pagination {
    Single => Ok(End)
    Cursor(parameter~, at~, more_at~) =>
      rest_token_position(
        original, parameter, at, more_at, max_continuation_bytes,
      )
    PageToken(parameter~, at~) =>
      rest_token_position(original, parameter, at, None, max_continuation_bytes)
    Offset(parameter~, start~, end~) => {
      let offset = match position {
        OffsetAt(parameter=current, value~) if current == parameter => value
        First => start
        _ => return Err(InvalidContinuation)
      }
      rest_offset_position(
        original, body, parameter, offset, row_count, requested_rows, end,
      )
    }
    NextUrl(at~) =>
      rest_cursor_value(
        path => rest_response_at(original, path),
        at,
        None,
        max_continuation_bytes,
      ).bind(next => {
        match next {
          None => Ok(End)
          Some(next) =>
            rest_bind_next_target(next, origin, path, max_continuation_bytes)
        }
      })
    LinkNext =>
      rest_next_link(headers, max_continuation_bytes).bind(next => {
        match next {
          None => Ok(End)
          Some(next) =>
            rest_bind_next_target(next, origin, path, max_continuation_bytes)
        }
      })
  }
}
