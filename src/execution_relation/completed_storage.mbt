///|
/// Private storage only: no expression state, continuation or success evidence.
/// Numeric buffers are sealed by their builder before reaching completion.
priv struct CompletedNumberColumn {
  values : FixedArray[Double]
  valid : FixedArray[Byte]
}

///|
priv struct CompletedNumbers {
  owner : @lower.BoundPrepared
  id : String
  names : Array[String]
  columns : Array[CompletedNumberColumn]
  count : Int32
  // Composed physical row coordinates, not a chain of mutable views.
  selection : Array[Int32]?
}

///|
priv struct CompletedAdmitted {
  owner : @lower.BoundPrepared
  id : String
  names : Array[String]
  rows : Array[Array[@admitted.Value]]
  projection_measure : ProjectionStorageMeasure?
}

///|
priv struct CompletedPresence {
  owner : @lower.BoundPrepared
  id : String
  names : Array[String]
  rows : Array[AdmittedRelationRow]
}

///|
// Sealed column storage for mixed scalar and admitted value domains. The
// columns are invocation-local while building and are never exposed mutably
// after completion.
priv struct CompletedColumns {
  owner : @lower.BoundPrepared
  id : String
  names : Array[String]
  columns : Array[Array[Value]]
  count : Int32
  // Composed physical row coordinates, not a chain of mutable views.
  selection : Array[Int32]?
}

///|
priv enum CompletedTable {
  RowTable(Table)
  NumberTable(CompletedNumbers)
  AdmittedTable(CompletedAdmitted)
  ColumnTable(CompletedColumns)
  PresenceTable(CompletedPresence)
  ResultOrderTable(CompletedTable, Array[Int32], CompletedOutputOccurrence)
}

///|
fn adopt_completed_table(
  source : CompletedTable,
  owner : @lower.BoundPrepared,
  id : String,
) -> CompletedTable {
  match source {
    RowTable(table) => RowTable({ ..table, owner, id, })
    NumberTable(table) => NumberTable({ ..table, owner, id, })
    AdmittedTable(table) => AdmittedTable({ ..table, owner, id, })
    ColumnTable(table) => ColumnTable({ ..table, owner, id, })
    PresenceTable(table) => PresenceTable({ ..table, owner, id, })
    ResultOrderTable(table, rows, original) =>
      ResultOrderTable(adopt_completed_table(table, owner, id), rows, original)
  }
}

///|
fn completed_table_has_presence(table : CompletedTable) -> Bool {
  match table {
    PresenceTable(_) => true
    ResultOrderTable(source, _, _) => completed_table_has_presence(source)
    _ => false
  }
}

///|
fn completed_table_admitted_cell(
  table : CompletedTable,
  row : Int32,
  column : Int32,
) -> @admitted.Value? {
  match table {
    AdmittedTable(value) => value.rows.get(row).bind(cells => cells.get(column))
    ResultOrderTable(source, rows, _) =>
      rows
      .get(row)
      .bind(index => completed_table_admitted_cell(source, index, column))
    _ => None
  }
}

///|
fn completed_table_presence_row(
  table : CompletedTable,
  row : Int32,
) -> AdmittedRelationRow? {
  match table {
    PresenceTable(table) => table.rows.get(row)
    ResultOrderTable(source, rows, _) =>
      rows.get(row).bind(index => completed_table_presence_row(source, index))
    _ => None
  }
}

///|
impl IndexedRows for CompletedTable with fn row_count(self) {
  match self {
    RowTable(table) => table.rows.length()
    NumberTable(table) => table.count
    AdmittedTable(table) => table.rows.length()
    ColumnTable(table) => table.count
    PresenceTable(table) => table.rows.length()
    ResultOrderTable(_, rows, _) => rows.length()
  }
}

///|
impl IndexedRows for CompletedTable with fn column_count(self) {
  match self {
    RowTable(table) => table.names.length()
    NumberTable(table) => table.names.length()
    AdmittedTable(table) => table.names.length()
    ColumnTable(table) => table.names.length()
    PresenceTable(table) => table.names.length()
    ResultOrderTable(table, _, _) => IndexedRows::column_count(table)
  }
}

///|
impl IndexedRows for CompletedTable with fn row_width(self, row) {
  match self {
    RowTable(table) => table.rows[row].length()
    NumberTable(table) => table.names.length()
    AdmittedTable(table) => table.names.length()
    ColumnTable(table) => table.names.length()
    PresenceTable(table) => table.names.length()
    ResultOrderTable(table, rows, _) => IndexedRows::row_width(table, rows[row])
  }
}

///|
impl IndexedRows for CompletedTable with fn read_cell(self, row, column) {
  match self {
    RowTable(table) => table.rows[row][column]
    AdmittedTable(table) => capture(table.rows[row][column])
    PresenceTable(table) =>
      // Only a proven-present coordinate may enter an ordinary value reader.
      // Absence is never synthesized as NULL or a Missing scalar.
      capture(table.rows[row].cells[column].unwrap())
    ResultOrderTable(table, rows, _) =>
      IndexedRows::read_cell(table, rows[row], column)
    ColumnTable(table) => {
      let index = match table.selection {
        Some(indices) => indices[row]
        None => row
      }
      table.columns[column][index]
    }
    NumberTable(table) => {
      let index = match table.selection {
        Some(indices) => indices[row]
        None => row
      }
      let buffer = table.columns[column]
      if buffer.valid[index] == b'\x00' {
        Null
      } else {
        Number(buffer.values[index])
      }
    }
  }
}

///|
impl RelationRows for CompletedTable with fn checked_owner(self) {
  match self {
    RowTable(table) => table.owner
    NumberTable(table) => table.owner
    AdmittedTable(table) => table.owner
    ColumnTable(table) => table.owner
    PresenceTable(table) => table.owner
    ResultOrderTable(table, _, _) => RelationRows::checked_owner(table)
  }
}

///|
impl IndexedRows for CompletedTable with fn cell_present(self, row, column) {
  match self {
    PresenceTable(table) => table.rows[row].cells[column] is Some(_)
    ResultOrderTable(table, rows, _) =>
      IndexedRows::cell_present(table, rows[row], column)
    _ => true
  }
}

///|
impl RelationRows for CompletedTable with fn relation_id(self) {
  match self {
    RowTable(table) => table.id
    NumberTable(table) => table.id
    AdmittedTable(table) => table.id
    ColumnTable(table) => table.id
    PresenceTable(table) => table.id
    ResultOrderTable(table, _, _) => RelationRows::relation_id(table)
  }
}

///|
impl RelationRows for CompletedTable with fn field_names(self) {
  match self {
    RowTable(table) => table.names
    NumberTable(table) => table.names
    AdmittedTable(table) => table.names
    ColumnTable(table) => table.names
    PresenceTable(table) => table.names
    ResultOrderTable(table, _, _) => RelationRows::field_names(table)
  }
}

///|
priv enum CompletedStore {
  RowStore(TableStore[Table])
  PhysicalStore(TableStore[CompletedTable])
  ImportedStore(Int32, @pipeline.Target, CompletedTable)
  RetainedStore(Int32, @pipeline.Target, RetainedOutputMaterial)
}

///|
fn CompletedStore::input_count(self : CompletedStore) -> Int32 {
  match self {
    RowStore(store) => store.wiring.input_count
    PhysicalStore(store) => store.wiring.input_count
    ImportedStore(count, _, _) | RetainedStore(count, _, _) => count
  }
}

///|
fn CompletedStore::table_at(
  self : CompletedStore,
  slot : Int32,
) -> CompletedTable? {
  match self {
    RowStore(store) => store.tables[slot].map(held => RowTable(held.table))
    PhysicalStore(store) => store.tables[slot].map(held => held.table)
    ImportedStore(count, target, table) =>
      match target {
        Step(index) => if slot == count + index { Some(table) } else { None }
        Input(_) => None
      }
    RetainedStore(_, _, _) => None
  }
}

///|
// Conservative physical capacity in addition to the common logical-shaped
// table reservation. A short selection retains its entire backing buffers.
// Sharing across handles does not silently discount this receiver's ceiling.
fn reserve_completed_storage(
  table : CompletedTable,
  workspace : RowWorkspace,
  control : ControlBudget,
) -> Bool {
  match table {
    RowTable(_) | AdmittedTable(_) => true
    ResultOrderTable(table, rows, _) =>
      reserve_slots(workspace, rows.length()) &&
      reserve_completed_storage(table, workspace, control)
    PresenceTable(table) => {
      if !reserve_slots(workspace, table.rows.length()) {
        return false
      }
      for row in table.rows {
        if !spend_control(control, 1) ||
          !reserve_slots(workspace, row.cells.length()) {
          return false
        }
      }
      true
    }
    ColumnTable(table) => {
      if !reserve_slots(workspace, table.columns.length()) {
        return false
      }
      for column in table.columns {
        if !spend_control(control, 1) ||
          !reserve_slots(workspace, column.length()) {
          return false
        }
      }
      match table.selection {
        None => true
        Some(indices) => reserve_slots(workspace, indices.length())
      }
    }
    NumberTable(table) => {
      if !reserve_slots(workspace, table.columns.length()) {
        return false
      }
      for column in table.columns {
        if !spend_control(control, 1) ||
          !reserve_slots(workspace, column.values.length()) ||
          !reserve_slots(workspace, column.valid.length()) {
          return false
        }
      }
      match table.selection {
        None => true
        Some(indices) => reserve_slots(workspace, indices.length())
      }
    }
  }
}
