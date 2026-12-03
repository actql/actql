///|
pub(all) struct InferLimits {
  max_work : Int32
  max_nodes : Int32
  max_depth : Int32
  max_text_bytes : Int32
  max_tokens : Int32
  max_key_fields : Int32
  max_input_roles : Int32
}

///|
#derive(Eq, Debug)
pub(all) struct InferUsage {
  work : Int32
  nodes : Int32
  text_bytes : Int32
  tokens : Int32
}

///|
#derive(Eq, Debug)
pub(all) enum InferIssueKind {
  InvalidLimits
  BudgetExceeded
  InvalidBody
  WrongCarrier(@carrier.Kind)
  IncompleteInputContract
  Task(@model_environment.ModelTaskIssueKind)
  InputKeyOwnerMismatch
  CandidateKeyRequired
  AmbiguousCandidateKey
  InvalidKeyTuple
  UnknownKeyField(String)
  InvalidKeyType(String)
  KeyRoleCollision(String)
  UnknownInputRole(String)
  MissingInputRole(String)
  InputTypeMismatch(String)
  ForbiddenModelInput
  Syntax(@expression_syntax.Issue)
  Expression(@typing.IssueKind)
  Guard(@relation.IssueKind)
}

///|
pub struct InferIssue {
  kind : InferIssueKind
  source : @decode.Cursor
}

///|
#derive(Eq, Debug)
pub(all) enum InferResultMode {
  Outcomes
  Fail
}

///|
pub struct InferKeyBinding {
  field : @row.FieldName
  contract : @contract.Contract
}

///|
pub struct InferInputBinding {
  role : String
  source : @decode.Cursor
  expression : @typing.TypedExpression
}

///|
/// Checking binds existing evidence, not an observed unique-key or egress proof.
struct CheckedInfer {
  source : @decode.Cursor
  input : @carrier.Knowledge
  schema : @row.Schema
  task : @model_environment.ModelTaskContract
  parameters : @parameter.Declarations?
  key_witness : KeyedRelation
  keys : Array[InferKeyBinding]
  bindings : Array[InferInputBinding]
  output : @row.Schema
  mode : InferResultMode
  minimum_classification : @model_environment.DataClassification?
  max_items : @relation.CheckedCountValue?
  usage : InferUsage
}

///|
priv struct InferBudget {
  limits : InferLimits
  mut work : Int32
  mut nodes : Int32
  mut text : Int32
  mut tokens : Int32
}

///|
priv suberror InferStop {
  InferStop(InferIssue)
}

///|
fn[T] infer_fail(
  source : @decode.Cursor,
  kind : InferIssueKind,
) -> T raise InferStop {
  raise InferStop({ source, kind, })
}

///|
fn infer_spend(
  b : InferBudget,
  source : @decode.Cursor,
  count~ : Int32 = 1,
) -> Unit raise InferStop {
  if count < 0 || count > b.work {
    infer_fail(source, BudgetExceeded)
  }
  b.work -= count
}

///|
fn infer_charge(
  b : InferBudget,
  source : @decode.Cursor,
  text : String,
) -> Unit raise InferStop {
  match @scalar.admit_utf8_length(text, b.text) {
    Ok(n) => b.text -= n
    Err(_) => infer_fail(source, BudgetExceeded)
  }
}

///|
fn[T] infer_decoded(
  source : @decode.Cursor,
  value : Result[T, @decode.Issue],
) -> T raise InferStop {
  match value {
    Ok(value) => value
    Err(_) => infer_fail(source, InvalidBody)
  }
}

///|
pub fn infer_source(value : CheckedInfer) -> @decode.Cursor {
  value.source
}

///|
pub fn infer_input_records(value : CheckedInfer) -> @carrier.Knowledge {
  value.input
}

///|
pub fn infer_input_schema(value : CheckedInfer) -> @row.Schema {
  value.schema
}

///|
pub fn infer_output_schema(value : CheckedInfer) -> @row.Schema {
  value.output
}

///|
pub fn infer_model_task(
  value : CheckedInfer,
) -> @model_environment.ModelTaskContract {
  value.task
}

///|
pub fn infer_parameters(value : CheckedInfer) -> @parameter.Declarations? {
  value.parameters
}

///|
pub fn infer_key_witness(value : CheckedInfer) -> KeyedRelation {
  value.key_witness
}

///|
pub fn infer_key_count(value : CheckedInfer) -> Int32 {
  value.keys.length()
}

///|
/// Authored key order is distinct from canonical schema and processing order.
pub fn infer_key_at(value : CheckedInfer, index : Int32) -> InferKeyBinding? {
  value.keys.get(index)
}

///|
pub fn infer_input_binding_count(value : CheckedInfer) -> Int32 {
  value.bindings.length()
}

///|
pub fn infer_input_binding_at(
  value : CheckedInfer,
  index : Int32,
) -> InferInputBinding? {
  value.bindings.get(index)
}

///|
pub fn infer_result_mode(value : CheckedInfer) -> InferResultMode {
  value.mode
}

///|
pub fn infer_minimum_classification(
  value : CheckedInfer,
) -> @model_environment.DataClassification? {
  value.minimum_classification
}

///|
pub fn infer_max_items_guard(
  value : CheckedInfer,
) -> @relation.CheckedCountValue? {
  value.max_items
}

///|
pub fn infer_usage(value : CheckedInfer) -> InferUsage {
  value.usage
}
