///|
/// Immutable source geometry shared by the current scalar and compiler
/// construction domains. This DATA does not select a parser, prove ASCII
/// eligibility or authorize another input-preparation path.
#derive(Eq, Debug)
struct ClosedValuesLexicalFacts {
  input_bytes : Int32
  node_upper : Int32
  objects : Int32
  arrays : Int32
  fields_upper : Int32
  quoted_tokens : Int32
  quoted_utf16_units : Int32
  longest_quoted_utf16 : Int32
  longest_atom_utf16 : Int32
  depth_upper : Int32
}
