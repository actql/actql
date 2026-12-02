///|
#derive(Eq, Debug)
pub(all) enum Resource {
  Tokens
  SyntaxNodes
  SyntaxDepth
  LiteralBytes
  Symbols
  GeneratedSteps
  GeneratedFields
  LoweringWork
}

///|
pub(all) struct FrontendLimits {
  max_tokens : Int32
  max_syntax_nodes : Int32
  max_syntax_depth : Int32
  max_literal_bytes : Int32
  max_symbol_count : Int32
  max_generated_steps : Int32
  max_generated_fields : Int32
  max_lowering_work : Int32
}

///|
priv suberror LimitAbort {
  LimitAbort(Resource, Int32)
}

///|
priv struct Budget {
  caps : Array[Int32]
  used : Array[Int32]
}

///|
fn resource_index(resource : Resource) -> Int32 {
  match resource {
    Tokens => 0
    SyntaxNodes => 1
    SyntaxDepth => 2
    LiteralBytes => 3
    Symbols => 4
    GeneratedSteps => 5
    GeneratedFields => 6
    LoweringWork => 7
  }
}

///|
fn budget(limits : FrontendLimits) -> Budget? {
  let caps = [
    limits.max_tokens,
    limits.max_syntax_nodes,
    limits.max_syntax_depth,
    limits.max_literal_bytes,
    limits.max_symbol_count,
    limits.max_generated_steps,
    limits.max_generated_fields,
    limits.max_lowering_work,
  ]
  if caps.any(n => n < 0 || n == 2147483647) {
    return None
  }
  Some({ caps, used: Array::make(8, 0), })
}

///|
fn Budget::charge(
  self : Budget,
  resource : Resource,
  amount : Int32,
  at : Int32,
) -> Unit raise LimitAbort {
  let index = resource_index(resource)
  if resource == SyntaxDepth {
    if amount > self.caps[index] {
      raise LimitAbort(resource, at)
    }
    self.used[index] = self.used[index].max(amount)
  } else {
    if amount < 0 || amount > self.caps[index] - self.used[index] {
      raise LimitAbort(resource, at)
    }
    self.used[index] += amount
  }
}

///|
fn Budget::left(self : Budget, resource : Resource) -> Int32 {
  let index = resource_index(resource)
  self.caps[index] - self.used[index]
}

///|
/// Observed frontend accounting for an immutable, successfully admitted source.
/// Depth is a peak; all other values are cumulative across the whole document.
pub fn usage(parsed : Parsed, resource : Resource) -> Int32 {
  parsed.usage[resource_index(resource)]
}
