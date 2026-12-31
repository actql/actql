///|
/// One exact receiving port for fixed Compute. Supplied rows remain bound to
/// their checked Stage input and are not manufactured as producer completions.
pub enum FixedRelationRead {
  CompletedRelation(ProducerRead)
  SuppliedRelation(SuppliedRelationRead)
}

///|
fn fixed_relation_read_from_trusted(
  input : TrustedOutputInput,
) -> FixedRelationRead? {
  match input.value {
    RelationInput(read) => Some(CompletedRelation(read))
    SuppliedRelationInput(read) => Some(SuppliedRelation(read))
    CarrierInput(_) => None
  }
}

///|
fn bounded_binding_input_available(input : FixedRelationRead) -> Bool {
  fixed_relation_read_available(input) &&
  fixed_relation_read_has_cell_access(input)
}

///|
pub fn fixed_completed_relation_read(read : ProducerRead) -> FixedRelationRead {
  CompletedRelation(read)
}

///|
pub fn fixed_supplied_relation_read(
  read : SuppliedRelationRead,
) -> FixedRelationRead {
  SuppliedRelation(read)
}

///|
pub fn fixed_relation_read_receiver(
  read : FixedRelationRead,
) -> @lower.BoundPrepared {
  match read {
    CompletedRelation(value) => producer_read_receiver(value)
    SuppliedRelation(value) => supplied_relation_read_receiver(value)
  }
}

///|
pub fn fixed_relation_read_available(read : FixedRelationRead) -> Bool {
  match read {
    CompletedRelation(value) => producer_read_available(value)
    SuppliedRelation(value) => supplied_relation_read_available(value)
  }
}

///|
pub fn fixed_relation_read_row_count(read : FixedRelationRead) -> Int32 {
  match read {
    CompletedRelation(value) => producer_read_row_count(value)
    SuppliedRelation(value) => supplied_relation_read_row_count(value)
  }
}

///|
pub fn fixed_relation_read_matches_input(
  read : FixedRelationRead,
  owner : @lower.BoundPrepared,
  input_index : Int32,
) -> Bool {
  match read {
    CompletedRelation(value) =>
      physical_equal(producer_read_receiver(value), owner) &&
      producer_read_input_index(value) == input_index &&
      producer_read_available(value)
    SuppliedRelation(value) =>
      supplied_relation_read_matches_input(value, owner, input_index)
  }
}

///|
pub fn fixed_relation_read_matches_operation_input(
  read : FixedRelationRead,
  owner : @lower.BoundPrepared,
  step : Int32,
  input_index : Int32,
) -> Bool {
  match read {
    CompletedRelation(value) =>
      producer_read_matches_operation_input(value, owner, step, input_index)
    SuppliedRelation(value) =>
      supplied_relation_read_matches_operation_input(
        value, owner, step, input_index,
      )
  }
}

///|
/// Check the exact declared or operation-local origin without re-opening the
/// input. A finished Task can retain this proof after the Reader is returned.
pub fn fixed_relation_read_has_task_input(
  read : FixedRelationRead,
  owner : @lower.BoundPrepared,
  origin : TaskInputOrigin,
) -> Bool {
  match (read, origin) {
    (CompletedRelation(value), DeclaredInput(input)) =>
      physical_equal(value.bound.receiver, owner) &&
      value.bound.consumer_step is None &&
      value.bound.input_index == input
    (CompletedRelation(value), OperationOperand(step, input)) =>
      producer_read_binding_matches_operation_input(value, owner, step, input)
    (SuppliedRelation(value), DeclaredInput(input)) =>
      physical_equal(value.receiver, owner) && value.input_index == input
    (SuppliedRelation(value), OperationOperand(step, input)) =>
      physical_equal(value.receiver, owner) &&
      @lower.node_at(@lower.bound_preparation(owner), step).bind(node => {
        @lower.node_input_target(node, input)
      }) ==
      Some(@pipeline.Input(value.input_index))
  }
}

///|
pub fn fixed_relation_read_matches_task_input(
  read : FixedRelationRead,
  owner : @lower.BoundPrepared,
  origin : TaskInputOrigin,
) -> Bool {
  fixed_relation_read_available(read) &&
  fixed_relation_read_has_task_input(read, owner, origin)
}

///|
pub fn fixed_relation_read_completed(read : FixedRelationRead) -> ProducerRead? {
  match read {
    CompletedRelation(value) => Some(value)
    SuppliedRelation(_) => None
  }
}

///|
pub fn fixed_relation_read_supplied(
  read : FixedRelationRead,
) -> SuppliedRelationRead? {
  match read {
    CompletedRelation(_) => None
    SuppliedRelation(value) => Some(value)
  }
}

///|
pub fn fixed_relation_read_same(
  left : FixedRelationRead,
  right : FixedRelationRead,
) -> Bool {
  match (left, right) {
    (CompletedRelation(a), CompletedRelation(b)) =>
      producer_read_same_binding(a, b)
    (SuppliedRelation(a), SuppliedRelation(b)) =>
      supplied_relation_read_same_binding(a, b)
    _ => false
  }
}

///|
pub fn fixed_relation_read_schema(read : FixedRelationRead) -> @schema.Schema {
  match read {
    CompletedRelation(value) => producer_read_schema(value)
    SuppliedRelation(value) => supplied_relation_read_schema(value)
  }
}

///|
pub fn fixed_relation_read_has_cell_access(read : FixedRelationRead) -> Bool {
  match read {
    CompletedRelation(value) => producer_read_has_cell_access(value)
    SuppliedRelation(_) => true
  }
}

///|
/// Use the existing admitted geometry at this live receiving port. A
/// retained completion's receipt bounds its complete value forest, so it
/// also bounds a projection of that same forest.
pub fn fixed_relation_read_value_usage(read : FixedRelationRead) -> ValueUsage? {
  match read {
    CompletedRelation(value) =>
      producer_read_retained_material(value).map(material => {
        material.receipt.usage
      })
    SuppliedRelation(value) => supplied_relation_read_value_usage(value)
  }
}

///|
pub fn fixed_relation_read_cell(
  read : FixedRelationRead,
  row : Int32,
  column : Int32,
) -> Value? {
  match read {
    CompletedRelation(value) => producer_read_cell(value, row, column)
    SuppliedRelation(value) =>
      supplied_relation_read_cell(value, row, column).map(capture)
  }
}

///|
fn fixed_relation_read_admitted_cell(
  read : FixedRelationRead,
  row : Int32,
  column : Int32,
) -> @admitted.Value? {
  match read {
    CompletedRelation(value) => producer_read_admitted_cell(value, row, column)
    SuppliedRelation(value) => supplied_relation_read_cell(value, row, column)
  }
}

///|
pub fn fixed_relation_read_exact(
  left : FixedRelationRead,
  right : FixedRelationRead,
) -> Bool {
  match (left, right) {
    (CompletedRelation(a), CompletedRelation(b)) => physical_equal(a, b)
    (SuppliedRelation(a), SuppliedRelation(b)) => physical_equal(a, b)
    _ => false
  }
}

///|
pub fn trusted_output_fixed_relation_input(
  read : FixedRelationRead,
) -> TrustedOutputInput {
  match read {
    CompletedRelation(value) => trusted_output_relation_input(value)
    SuppliedRelation(value) => trusted_output_supplied_relation_input(value)
  }
}

///|
impl IndexedRows for FixedRelationRead with fn row_count(self) {
  fixed_relation_read_row_count(self)
}

///|
impl IndexedRows for FixedRelationRead with fn column_count(self) {
  @schema.field_count(fixed_relation_read_schema(self))
}

///|
impl IndexedRows for FixedRelationRead with fn row_width(self, _row) {
  IndexedRows::column_count(self)
}

///|
impl IndexedRows for FixedRelationRead with fn read_cell(self, row, column) {
  match self {
    CompletedRelation(input) =>
      IndexedRows::read_cell(
        ProducerGuardRows::{ input, table: input.bound.output.table.unwrap(), },
        row,
        column,
      )
    SuppliedRelation(input) =>
      capture(captured_cell(input.rows, row, column).unwrap())
  }
}

///|
impl IndexedRows for FixedRelationRead with fn cell_present(self, row, column) {
  match self {
    CompletedRelation(input) =>
      IndexedRows::cell_present(
        ProducerGuardRows::{ input, table: input.bound.output.table.unwrap(), },
        row,
        column,
      )
    SuppliedRelation(input) =>
      captured_presence_cell(input.rows, row, column) is Ok(Present(_))
  }
}
