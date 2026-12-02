///|
/// Original source coordinates: zero-based, end-exclusive UTF-8 byte offsets;
/// one-based lines and Unicode scalar columns. CRLF is one newline; tabs are one
/// column. A leading BOM consumes bytes but does not advance the first column.
#derive(Eq, Debug)
pub(all) struct Span {
  start_byte : Int32
  end_byte : Int32
  start_line : Int32
  start_column : Int32
  end_line : Int32
  end_column : Int32
  source_path : String
}
