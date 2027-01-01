///|
/// Wire geometry observed during the SAME original Unicode/byte preflight.
/// This is not grammar validation, decoded/normalized text size, a resource
/// grant or a checked Program. Escaped spelling stays raw in these counts.
#derive(Eq, Debug)
pub(all) struct JsonSourceGeometry {
  input_bytes : Int32
  input_utf16_units : Int32
  objects : Int32
  arrays : Int32
  fields : Int32
  quoted_tokens : Int32
  quoted_raw_utf16_units : Int32
  longest_quoted_raw_utf16 : Int32
  atoms : Int32
  longest_atom_utf16 : Int32
  depth_upper : Int32
  node_upper : Int32
}

///|
priv struct JsonGeometryState {
  mut in_string : Bool
  mut escaped : Bool
  mut atom_open : Bool
  mut current_quoted : Int32
  mut current_atom : Int32
  mut depth : Int32
  mut deepest : Int32
  mut node_prefix : Int32
  mut node_upper : Int32
  mut objects : Int32
  mut arrays : Int32
  mut fields : Int32
  mut quotes : Int32
  mut quoted_units : Int32
  mut longest_quote : Int32
  mut atoms : Int32
  mut longest_atom : Int32
}

///|
priv struct JsonObjectWidth {
  fields : FixedArray[Int32]
  mut largest : Int32
}

///|
/// A staging reference to the existing parser, not another parser, Ledger or
/// cleanup engine. Taking transfers that SAME cursor once. The caller funds
/// initial controls before creation and the tree phase before taking/advancing.
struct JsonSourcePreflight {
  mut cursor : JsonParse?
  geometry : JsonGeometryState
  mut completed_geometry : JsonSourceGeometry?
}

///|
#derive(Eq, Debug)
pub(all) enum JsonSourcePreflightIssue {
  InvalidQuantum
  Consumed
  NotReady
}

///|
pub enum JsonSourcePreflightPoll {
  JsonSourceContinue(work~ : Int32)
  JsonSourceReady(JsonSourceGeometry, work~ : Int32)
  JsonSourceFailed(ParseError, work~ : Int32)
}

///|
fn empty_json_geometry() -> JsonGeometryState {
  {
    in_string: false,
    escaped: false,
    atom_open: false,
    current_quoted: 0,
    current_atom: 0,
    depth: 0,
    deepest: 0,
    node_prefix: 0,
    node_upper: 0,
    objects: 0,
    arrays: 0,
    fields: 0,
    quotes: 0,
    quoted_units: 0,
    longest_quote: 0,
    atoms: 0,
    longest_atom: 0,
  }
}

///|
fn make_json_source_preflight(cursor : JsonParse) -> JsonSourcePreflight {
  {
    cursor: Some(cursor),
    completed_geometry: None,
    geometry: empty_json_geometry(),
  }
}

///|
/// Observe ASCII JSON structure in the original UTF-8 bytes, without
/// decoding or allocating a value tree. The parser still validates the body.
/// Non-ASCII bytes cannot act as structural punctuation, or reset an atom.
#derive(Eq, Debug)
pub(all) struct JsonWireStructure {
  node_upper : Int32
  key_bytes : Int32
  largest_key_bytes : Int32
  objects : Int32
  arrays : Int32
  fields : Int32
  quoted_tokens : Int32
  atoms : Int32
  depth_exceeded : Bool
}

///|
priv struct JsonKeyCensus {
  objects : FixedArray[Bool]
  mut expects_key : Bool
  mut reading_key : Bool
  mut current_bytes : Int32
  mut total_bytes : Int32
  mut largest_bytes : Int32
  mut depth_exceeded : Bool
}

///|
fn new_json_key_census(max_depth : Int32) -> JsonKeyCensus {
  {
    objects: FixedArray::make(max_depth, false),
    expects_key: false,
    reading_key: false,
    current_bytes: 0,
    total_bytes: 0,
    largest_bytes: 0,
    depth_exceeded: false,
  }
}

///|
// The same role scan accepts one raw byte or one already validated UTF-16
// scalar. Count a pending key before the grammar checks the following colon.
fn observe_json_key_scalar(
  census : JsonKeyCensus,
  state : JsonGeometryState,
  unit : Int32,
  bytes : Int32,
  offset : Int32,
) -> Unit {
  if census.depth_exceeded || (offset == 0 && unit == 0xfeff) {
    return
  }
  if state.in_string {
    if census.reading_key {
      if unit == 0x22 && !state.escaped {
        census.total_bytes += census.current_bytes
        census.largest_bytes = Int32::max(
          census.largest_bytes,
          census.current_bytes,
        )
        census.reading_key = false
      } else {
        census.current_bytes += bytes
      }
    }
    return
  }
  match unit {
    0x7b | 0x5b => {
      guard state.depth < census.objects.length() else {
        census.depth_exceeded = true
        return
      }
      let object = unit == 0x7b
      census.objects[state.depth] = object
      census.expects_key = object
    }
    0x2c =>
      census.expects_key = state.depth > 0 && census.objects[state.depth - 1]
    0x22 => {
      census.reading_key = census.expects_key
      census.expects_key = false
      census.current_bytes = 0
    }
    0x20 | 0x09 | 0x0a | 0x0d => ()
    _ => census.expects_key = false
  }
}

///|
pub fn observe_json_wire_structure(
  body : Bytes,
  max_depth : Int32,
) -> JsonWireStructure {
  let state = empty_json_geometry()
  let keys = new_json_key_census(Int32::min(body.length(), max_depth).max(0))
  for offset in 0..<body.length() {
    let byte = body[offset].to_int()
    observe_json_key_scalar(keys, state, byte, 1, offset)
    if keys.depth_exceeded {
      break
    }
    observe_json_wire_scalar(state, None, byte, 1, offset)
  }
  {
    node_upper: if keys.depth_exceeded {
      body.length()
    } else {
      state.node_upper
    },
    key_bytes: if keys.depth_exceeded {
      body.length()
    } else {
      keys.total_bytes
    },
    largest_key_bytes: if keys.depth_exceeded {
      body.length()
    } else {
      keys.largest_bytes
    },
    objects: state.objects,
    arrays: state.arrays,
    fields: state.fields,
    quoted_tokens: state.quotes,
    atoms: state.atoms,
    depth_exceeded: keys.depth_exceeded,
  }
}

///|
pub fn start_json_source_preflight(
  source : String,
  limits : ParseLimits,
  source_path~ : String = "<memory>",
  data_keys~ : Bool = false,
) -> Result[JsonSourcePreflight, ParseError] {
  start_json_parse(source, limits, source_path~, data_keys~).map(
    make_json_source_preflight,
  )
}

///|
/// Retain the existing Program key mode, including its root-anchored Effect
/// literal-key exceptions. A data-key cursor must not stand in for this mode.
pub fn start_program_json_source_preflight(
  source : String,
  limits : ParseLimits,
  source_path~ : String = "<memory>",
) -> Result[JsonSourcePreflight, ParseError] {
  if !valid_limits(limits) {
    return Err(input_error(InvalidLimits, source_path, Unavailable))
  }
  Ok(
    make_json_source_preflight(
      make_json_parse(
        source,
        source_path,
        limits,
        normalize_text=true,
        effect_literal_keys=true,
      ),
    ),
  )
}

///|
fn geometry_node(state : JsonGeometryState) -> Unit {
  state.node_prefix += 1
  state.node_upper = Int32::max(state.node_upper, state.node_prefix)
}

///|
/// Delimiters inside quoted spelling never affect envelope counts. Counting a
/// quoted key initially as a node and removing it at its colon bounds every
/// valid prefix; retaining the maximum also covers the prefix before an error.
/// This adds no decoded String, Node, or key Map. The width observer uses only
/// its preallocated numeric counters.
fn observe_json_wire_scalar(
  state : JsonGeometryState,
  width : JsonObjectWidth?,
  unit : Int32,
  units : Int32,
  offset : Int32,
) -> Unit {
  if offset == 0 && unit == 0xfeff {
    return
  }
  if state.in_string {
    if !state.escaped && unit == 0x22 {
      state.in_string = false
      return
    }
    state.current_quoted += units
    state.quoted_units += units
    state.longest_quote = Int32::max(state.longest_quote, state.current_quoted)
    if state.escaped {
      state.escaped = false
    } else if unit == 0x5c {
      state.escaped = true
    }
    return
  }
  if unit == 0x22 {
    state.atom_open = false
    state.current_atom = 0
    state.in_string = true
    state.current_quoted = 0
    state.quotes += 1
    geometry_node(state)
  } else if unit == 0x7b || unit == 0x5b {
    state.atom_open = false
    state.current_atom = 0
    if unit == 0x7b {
      state.objects += 1
    } else {
      state.arrays += 1
    }
    if width is Some(width) && state.depth < width.fields.length() {
      width.fields[state.depth] = 0
    }
    state.depth += 1
    state.deepest = Int32::max(state.deepest, state.depth)
    geometry_node(state)
  } else if unit == 0x7d || unit == 0x5d {
    state.atom_open = false
    state.current_atom = 0
    state.depth = Int32::max(0, state.depth - 1)
  } else if unit == 0x3a {
    state.atom_open = false
    state.current_atom = 0
    state.fields += 1
    if width is Some(width) &&
      state.depth > 0 &&
      state.depth <= width.fields.length() {
      let frame = state.depth - 1
      width.fields[frame] += 1
      width.largest = Int32::max(width.largest, width.fields[frame])
    }
    state.node_prefix -= 1
  } else if unit == 0x2c ||
    unit == 0x20 ||
    unit == 0x09 ||
    unit == 0x0a ||
    unit == 0x0d {
    state.atom_open = false
    state.current_atom = 0
  } else {
    if !state.atom_open {
      state.atom_open = true
      state.atoms += 1
      geometry_node(state)
    }
    state.current_atom += units
    state.longest_atom = Int32::max(state.longest_atom, state.current_atom)
  }
}

///|
fn json_source_geometry(
  value : JsonSourcePreflight,
  cursor : JsonParse,
) -> JsonSourceGeometry {
  let state = value.geometry
  {
    input_bytes: cursor.preflight_bytes,
    input_utf16_units: cursor.document.parser.source.length(),
    objects: state.objects,
    arrays: state.arrays,
    fields: state.fields,
    quoted_tokens: state.quotes,
    quoted_raw_utf16_units: state.quoted_units,
    longest_quoted_raw_utf16: state.longest_quote,
    atoms: state.atoms,
    longest_atom_utf16: state.longest_atom,
    depth_upper: state.deepest,
    node_upper: state.node_upper,
  }
}

///|
/// Stop exactly before the first grammar transition. Unicode/byte failure is
/// produced by the same original preflight step, including its original error
/// precedence/coordinates. No successful preflight is repeated after transfer.
pub fn advance_json_source_preflight(
  value : JsonSourcePreflight,
  quantum : Int32,
) -> Result[JsonSourcePreflightPoll, JsonSourcePreflightIssue] {
  advance_json_source_preflight_observing(value, quantum, None, None)
}

///|
fn advance_json_source_preflight_observing(
  value : JsonSourcePreflight,
  quantum : Int32,
  width : JsonObjectWidth?,
  keys : JsonKeyCensus?,
) -> Result[JsonSourcePreflightPoll, JsonSourcePreflightIssue] {
  if quantum < 1 {
    return Err(InvalidQuantum)
  }
  guard value.cursor is Some(cursor) else { return Err(Consumed) }
  let mut work = 0
  while !cursor.preflight_done && work < quantum {
    work += 1
    let offset = cursor.preflight_offset
    let bytes = cursor.preflight_bytes
    if json_preflight_step(cursor) is Some(error) {
      cancel_json_source_preflight(value)
      return Ok(JsonSourceFailed(error, work~))
    }
    if cursor.preflight_offset > offset {
      let unit = cursor.document.parser.source[offset].to_int()
      if keys is Some(census) {
        observe_json_key_scalar(
          census,
          value.geometry,
          unit,
          cursor.preflight_bytes - bytes,
          offset,
        )
      }
      observe_json_wire_scalar(
        value.geometry,
        width,
        unit,
        cursor.preflight_offset - offset,
        offset,
      )
    }
  }
  if cursor.preflight_done {
    let geometry = match value.completed_geometry {
      Some(original) => original
      None => {
        let original = json_source_geometry(value, cursor)
        value.completed_geometry = Some(original)
        original
      }
    }
    Ok(JsonSourceReady(geometry, work~))
  } else {
    Ok(JsonSourceContinue(work~))
  }
}

///|
/// Measure object width on the same wire scan. The caller funds the per-depth
/// counter array and its separate controls before entry. This is a lexical
/// observation without a grammar verdict or a transfer of the staging cursor.
pub fn preflight_json_source_with_width(
  source : String,
  limits : ParseLimits,
  data_keys~ : Bool = false,
) -> (JsonSourceGeometry, Int32?)? {
  guard start_json_source_preflight(source, limits, data_keys~) is Ok(cursor) else {
    return None
  }
  defer cancel_json_source_preflight(cursor)
  let width = {
    fields: FixedArray::make(
      Int32::min(limits.max_depth, limits.max_input_bytes),
      0,
    ),
    largest: 0,
  }
  let observer = Some(width)
  while true {
    match
      advance_json_source_preflight_observing(cursor, 4096, observer, None) {
      Ok(JsonSourceReady(geometry, ..)) => {
        let largest = if geometry.depth_upper <= width.fields.length() {
          Some(width.largest)
        } else {
          None
        }
        return Some((geometry, largest))
      }
      Ok(JsonSourceContinue(..)) => ()
      _ => return None
    }
  } nobreak {
    None
  }
}

///|
/// Measure raw key spelling during the original borrowed String preflight.
/// The caller funds one depth-sized boolean array and the census controls
/// before entry. The normal decoder still validates grammar and admission.
pub fn preflight_json_source_with_key_extent(
  source : String,
  limits : ParseLimits,
) -> (JsonSourceGeometry, Int32, Int32)? {
  guard start_json_source_preflight(source, limits, data_keys=true)
    is Ok(cursor) else {
    return None
  }
  defer cancel_json_source_preflight(cursor)
  let keys = new_json_key_census(Int32::min(limits.max_depth, source.length()))
  let observer = Some(keys)
  while true {
    match
      advance_json_source_preflight_observing(cursor, 4096, None, observer) {
      Ok(JsonSourceReady(geometry, ..)) if !keys.depth_exceeded =>
        return Some((geometry, keys.total_bytes, keys.largest_bytes))
      Ok(JsonSourceContinue(..)) => ()
      _ => return None
    }
  } nobreak {
    None
  }
}

///|
/// The original cursor transfers only after preflight, once. A numerical copy
/// of the geometry cannot issue this transfer. The next phase's existing
/// reservation must be admitted BEFORE taking/advancing that parser.
pub fn take_json_source_parser(
  value : JsonSourcePreflight,
) -> Result[JsonParse, JsonSourcePreflightIssue] {
  guard value.cursor is Some(cursor) else { return Err(Consumed) }
  if !cursor.preflight_done {
    return Err(NotReady)
  }
  value.cursor = None
  value.completed_geometry = None
  Ok(cursor)
}

///|
/// Logical data retirement delegates to the original parser. After transfer,
/// this view no longer owns it and cannot cancel the successor's cursor.
/// This is not physical stop, output completion or a Host cleanup ACK.
pub fn cancel_json_source_preflight(value : JsonSourcePreflight) -> Unit {
  if value.cursor is Some(cursor) {
    cancel_json_parse(cursor)
    value.cursor = None
  }
  value.completed_geometry = None
}

///|
#derive(Eq, Debug)
pub(all) struct JsonSourcePreflightControlExtent {
  record_headers : Int64
  reference_slots : Int64
  scalar_words : Int64
}

///|
/// Fixed initial controls BEFORE any preflight: Parser/Document/JsonParse
/// 3H7R16W; two empty arrays4H18R4W; staging reference+Some2H3R1W;
/// geometry1H17W; report/failure alternatives5H5R16W; scalar tuple1H2W.
/// The cached ready DATA adds one optional slot (ref/tag) and Some1H1R1W;
/// its geometry record was already in the original report inventory.
/// Original source/limits/path Strings and backend outer roles remain borrowed
/// separately. This excludes grammar tree/key/normalization construction.
pub fn json_source_preflight_control_extent() -> JsonSourcePreflightControlExtent {
  json_source_preflight_controls
}

///|
// Installed immutable DATA: reading initial demand must not allocate a new
// request-owned recipe before its original initial scope has been funded.
let json_source_preflight_controls : JsonSourcePreflightControlExtent = {
  record_headers: 17L,
  reference_slots: 35L,
  scalar_words: 58L,
}
