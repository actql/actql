///|
/// Resumable admission in the existing source owner. Input Unicode/byte
/// preflight and grammar transitions report their work in the executing poll.
/// Data-key mode preserves keys for typed payload readers; their domain
/// admission still follows. The default identifier-key normalization is intact.
struct JsonParse {
  document : JsonDocument
  mut preflight_offset : Int32
  mut preflight_bytes : Int32
  mut preflight_done : Bool
  mut terminal : Bool
  mut discarded_envelope : (Int32, Int32)?
}

///|
#derive(Eq, Debug)
pub(all) enum JsonParseControlIssue {
  InvalidQuantum
  Terminal
}

///|
pub enum JsonParsePoll {
  JsonParseContinue(work~ : Int32)
  JsonParseComplete(ParsedSource, work~ : Int32)
  JsonParseFailed(ParseError, work~ : Int32)
}

///|
pub fn start_json_parse(
  source : String,
  limits : ParseLimits,
  source_path~ : String = "<memory>",
  data_keys~ : Bool = false,
) -> Result[JsonParse, ParseError] {
  if !valid_limits(limits) {
    return Err(input_error(InvalidLimits, source_path, Unavailable))
  }
  Ok(
    make_json_parse(
      source,
      source_path,
      limits,
      normalize_text=!data_keys,
      effect_literal_keys=false,
    ),
  )
}

///|
/// Use the preserving JSON grammar on the complete original document. The
/// consumer takes one selected array element at a time and validates the
/// enclosing grammar on completion. The final tree contains the two selected
/// paths, with the streamed items array left empty. Discarded syntax contributes
/// to the original envelope's validation but is no longer held in the tree.
pub fn start_json_array_projection(
  bytes : Bytes,
  limits : ParseLimits,
  path : Array[String],
  max_live_nodes : Int32,
  max_live_bytes : Int32,
  fund_window~ : ((Int32, Int32) -> Bool)? = None,
  key_path~ : Array[String]? = None,
  collect_rows~ : Bool = false,
) -> Result[JsonParse, ParseError] {
  if max_live_nodes < 1 ||
    max_live_bytes < 1 ||
    (key_path is Some(path) && path.length() > limits.max_depth) {
    return Err(input_error(InvalidLimits, "<memory>", Unavailable))
  }
  if bytes.length() > limits.max_input_bytes {
    return Err(input_error(InputLimit, "<memory>", Unavailable))
  }
  let source = @utf8.decode(bytes) catch {
    _ => return Err(input_error(InvalidUtf8, "<memory>", Unavailable))
  }
  start_json_parse(source, limits, data_keys=true).map(cursor => {
    // The exact bytes have already passed the UTF-8 decoder and byte limit.
    cursor.preflight_done = true
    cursor.document.parser.projection_window = Some({
      nodes: max_live_nodes,
      bytes: max_live_bytes,
      retired_nodes: 0,
      retired_bytes: 0,
      fund: fund_window,
    })
    cursor.document.projection = Some({
      path: path.copy(),
      key_path: key_path.map(Array::copy),
      depth: 0,
      discarded_nodes: 0,
      discarded_text: 0,
      element_start: 0,
      consumed_through: 0,
      item: None,
      collect_rows,
      active_row: None,
      row: None,
    })
    cursor
  })
}

///|
pub fn take_json_projected_array_item(cursor : JsonParse) -> Node? {
  guard cursor.document.projection is Some(projection) else { return None }
  let item = projection.item
  projection.item = None
  item
}

///|
/// Exact node and decoded UTF-8 debits of pruned envelope members. The
/// selected rows retain their original, separate admission budgets.
pub fn json_projected_discarded_envelope(cursor : JsonParse) -> (Int32, Int32)? {
  cursor.discarded_envelope
}

///|
fn make_json_parse(
  source : String,
  source_path : String,
  limits : ParseLimits,
  normalize_text~ : Bool,
  effect_literal_keys~ : Bool,
) -> JsonParse {
  {
    document: JsonDocument::make(
      Parser::make(
        source,
        source_path,
        limits,
        normalize_text~,
        effect_literal_keys~,
      ),
    ),
    preflight_offset: 0,
    preflight_bytes: 0,
    preflight_done: false,
    terminal: false,
    discarded_envelope: None,
  }
}

///|
/// The immutable document comes only from a successfully completed writer.
/// Reuse its Unicode and exact byte measurement, never a caller's text/count
/// assertion. Grammar, key normalization, duplicates, node/depth limits and
/// cancellation still use the original parser. Tighter byte bounds retain the
/// original incremental preflight and its failure order.
pub fn start_json_document_parse(
  document : @encode.EncodedDocument,
  limits : ParseLimits,
  source_path~ : String = "<memory>",
  data_keys~ : Bool = false,
) -> Result[JsonParse, ParseError] {
  match
    start_json_parse(
      @encode.document_text(document),
      limits,
      source_path~,
      data_keys~,
    ) {
    Err(error) => Err(error)
    Ok(cursor) => {
      if @encode.document_bytes(document) <= limits.max_input_bytes {
        cursor.preflight_done = true
      }
      Ok(cursor)
    }
  }
}

///|
fn json_preflight_step(cursor : JsonParse) -> ParseError? {
  let parser = cursor.document.parser
  let source = parser.source
  let index = cursor.preflight_offset
  if index >= source.length() {
    cursor.preflight_done = true
    return None
  }
  let first = source[index].to_int()
  let (units, bytes) = if first >= 0xd800 && first <= 0xdbff {
    if index + 1 >= source.length() ||
      source[index + 1].to_int() < 0xdc00 ||
      source[index + 1].to_int() > 0xdfff {
      return Some(
        input_error(InvalidUtf16, parser.source_path, Utf16Offset(index)),
      )
    }
    (2, 4)
  } else if first >= 0xdc00 && first <= 0xdfff {
    return Some(
      input_error(InvalidUtf16, parser.source_path, Utf16Offset(index)),
    )
  } else {
    (1, utf8_width(first))
  }
  if bytes > parser.limits.max_input_bytes - cursor.preflight_bytes {
    return Some(input_error(InputLimit, parser.source_path, Unavailable))
  }
  cursor.preflight_offset += units
  cursor.preflight_bytes += bytes
  None
}

///|
pub fn advance_json_parse(
  cursor : JsonParse,
  quantum : Int32,
) -> Result[JsonParsePoll, JsonParseControlIssue] {
  if quantum < 1 {
    return Err(InvalidQuantum)
  }
  if cursor.terminal {
    return Err(Terminal)
  }
  let mut used = 0
  while used < quantum {
    if cursor.document.projection is Some(projection) &&
      (projection.item is Some(_) || projection.row is Some(_)) {
      return Ok(JsonParseContinue(work=used))
    }
    if !cursor.preflight_done {
      used += 1
      if json_preflight_step(cursor) is Some(error) {
        cancel_json_parse(cursor)
        return Ok(JsonParseFailed(error, work=used))
      }
      continue
    }
    let node = cursor.document.step(quantum=quantum - used) catch {
      ParseAbort(error) => {
        used += cursor.document.advanced
        cancel_json_parse(cursor)
        return Ok(JsonParseFailed(error, work=used))
      }
    }
    used += cursor.document.advanced
    if node is Some(node) {
      let parser = cursor.document.parser
      let parsed : ParsedSource = {
        node,
        usage: {
          input_bytes: parser.byte_offset,
          nodes: parser.nodes,
          depth: parser.deepest,
        },
      }
      if cursor.document.projection is Some(projection) {
        cursor.discarded_envelope = Some(
          (projection.discarded_nodes, projection.discarded_text),
        )
      }
      cancel_json_parse(cursor)
      return Ok(JsonParseComplete(parsed, work=used))
    }
  }
  Ok(JsonParseContinue(work=used))
}

///|
pub fn cancel_json_parse(cursor : JsonParse) -> Unit {
  cursor.document.frames.clear()
  cursor.document.parser.path.clear()
  cursor.document.completed = None
  cursor.document.completed_projected_field = false
  cursor.document.completed_projected_row = None
  cursor.document.string = None
  cursor.document.projection = None
  cursor.document.parser.source = ""
  cursor.terminal = true
}
