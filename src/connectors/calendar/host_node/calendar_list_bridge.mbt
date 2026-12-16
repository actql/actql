///|
#export_name("calendarListOperation")
pub fn calendar_list_operation() -> String {
  @catalog.calendar_list_request().operation
}

///|
#export_name("calendarListSchemaWire")
pub fn calendar_list_schema_wire(
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[String, @catalog.CalendarListIssue] {
  @catalog.calendar_list_schema_wire(max_bytes, max_nodes, max_depth)
}

///|
#export_name("calendarListRelationFactsWire")
pub fn calendar_list_relation_facts_wire() -> String {
  @catalog.calendar_list_facts_wire()
}

///|
pub fn calendar_list_column_names() -> Array[String] {
  @catalog.calendar_list_column_names()
}

///|
#export_name("calendarListColumnNames")
pub fn calendar_list_column_names__js() -> FixedArray[String] {
  let js_boundary_export_result = calendar_list_column_names()
  FixedArray::from_array(js_boundary_export_result[:])
}
