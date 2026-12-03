///|
#derive(Eq, Debug)
pub(all) struct PortLimits {
  max_results : Int32
  max_work : Int32
  max_nodes : Int32
  max_text_bytes : Int32
  max_depth : Int32
}

///|
pub enum PortIssue {
  InvalidLimits
  BudgetExceeded
  Projection(Int32, @relation.Issue)
  Transfer(Int32, @pipeline.Issue)
}

///|
struct ResultPort {
  orders : CheckedOrders
  index : Int32
  publication : @pipeline.PublishedInput
}

///|
struct ResultPorts {
  orders : CheckedOrders
  entries : Array[ResultPort]
  usage : Usage
}

///|
/// Prepare every named Result with its exact publication strategy and projected
/// producer. This is conditional static evidence, not a runtime import handle.
pub fn prepare_ports(
  orders : CheckedOrders,
  limits : PortLimits,
) -> Result[ResultPorts, PortIssue] {
  if limits.max_results < 0 ||
    limits.max_work < 0 ||
    limits.max_nodes < 0 ||
    limits.max_text_bytes < 0 ||
    limits.max_depth < 0 {
    return Err(InvalidLimits)
  }
  let results = orders.publication.results
  let (prior_work, prior_text) = checked_orders_usage(orders)
  if results.definitions.length() > limits.max_results ||
    prior_work > limits.max_work ||
    prior_text > limits.max_text_bytes {
    return Err(BudgetExceeded)
  }
  let mut work = limits.max_work - prior_work
  let mut nodes = limits.max_nodes
  let mut text = limits.max_text_bytes - prior_text
  let entries : Array[ResultPort] = []
  for i in 0..<results.definitions.length() {
    if work == 0 {
      return Err(BudgetExceeded)
    }
    work -= 1
    let definition = results.definitions[i]
    let (projection, projection_used) = match
      check_result_projection(results, i, {
        max_results: limits.max_results,
        max_work: work,
        max_nodes: nodes,
        max_text_bytes: text,
        max_depth: limits.max_depth,
      }) {
      Err(e) => return Err(e)
      Ok(v) => v
    }
    work -= projection_used.work
    nodes -= projection_used.nodes
    text -= projection_used.text_bytes
    let object = @decode.open_object(definition.source).unwrap()
    let prepared = match
      @pipeline.publish_produced_input(
        results.pipeline,
        definition.target,
        projection,
        @decode.lookup(object, "order_by"),
        {
          max_steps: 0,
          max_work: work,
          max_nodes: nodes,
          max_text_bytes: text,
          max_tokens: 0,
          max_depth: limits.max_depth,
        },
      ) {
      Err(e) => return Err(Transfer(i, e))
      Ok(v) => v
    }
    let used = @pipeline.published_input_usage(prepared)
    work -= used.work
    nodes -= used.nodes
    text -= used.text_bytes
    entries.push({ orders, index: i, publication: prepared, })
  }
  Ok({
    orders,
    entries,
    usage: {
      work: limits.max_work - work,
      nodes: limits.max_nodes - nodes,
      text_bytes: limits.max_text_bytes - text,
    },
  })
}

///|
pub fn ports_orders(ports : ResultPorts) -> CheckedOrders {
  ports.orders
}

///|
pub fn ports_usage(ports : ResultPorts) -> Usage {
  ports.usage
}

///|
pub fn port_count(ports : ResultPorts) -> Int32 {
  ports.entries.length()
}

///|
pub fn port_at(ports : ResultPorts, index : Int32) -> ResultPort? {
  ports.entries.get(index)
}

///|
pub fn lookup_port(ports : ResultPorts, name : String) -> ResultPort? {
  ports.orders.publication.results.names.get(name).map(i => ports.entries[i])
}

///|
pub fn port_orders(port : ResultPort) -> CheckedOrders {
  port.orders
}

///|
pub fn port_result(port : ResultPort) -> ResultDefinition {
  port.orders.publication.results.definitions[port.index]
}

///|
pub fn port_order(port : ResultPort) -> PublicationOrder {
  port.orders.publication.orders[port.index]
}

///|
pub fn port_schema(port : ResultPort) -> @schema.Schema {
  @relation.output_schema(
    @pipeline.producer_projection(port_input(port)).unwrap(),
  )
}

///|
/// Checked producer target for this exact Result port. Runtime consumers use
/// this projection instead of reopening frontend pipeline semantics.
pub fn port_target(port : ResultPort) -> @pipeline.Target {
  @pipeline.producer_target(port_input(port))
}

///|
/// Input field selected for one output field in the checked no-alias Result
/// projection. The frontend owns this semantic projection.
pub fn port_projection_input_at(
  port : ResultPort,
  index : Int32,
) -> @schema.FieldName? {
  let schema = port_schema(port)
  guard @schema.field_at(schema, index) is Some(output) else { return None }
  for
    field in @relation.projection(
      @pipeline.publication_projection(
        @pipeline.input_publication(port.publication),
      ),
    ) {
    if field.output == output.name {
      return Some(field.input)
    }
  }
  None
}

///|
pub fn port_projection_count(port : ResultPort) -> Int32 {
  @relation.projection_field_count(
    @pipeline.publication_projection(
      @pipeline.input_publication(port.publication),
    ),
  )
}

///|
/// Borrow one checked projection entry for resumable runtime lookup. This
/// preserves authored projection order, not canonical output-schema order.
pub fn port_projection_field_at(
  port : ResultPort,
  index : Int32,
) -> @relation.ProjectionField? {
  @relation.projection_field_at(
    @pipeline.publication_projection(
      @pipeline.input_publication(port.publication),
    ),
    index,
  )
}

///|
pub fn port_order_term_count(port : ResultPort) -> Int32 {
  publication_term_count(port_order(port))
}

///|
pub fn port_order_term_at(port : ResultPort, index : Int32) -> PublicationTerm? {
  publication_term_at(port_order(port), index)
}

///|
/// Conditional producer input with this Result's projection and publication
/// order. Source-stage membership and runtime completion are separate checks.
pub fn port_input(port : ResultPort) -> @pipeline.ProducedInput {
  @pipeline.published_input(port.publication)
}

///|
pub fn port_publication(port : ResultPort) -> @pipeline.ResultPublication {
  @pipeline.input_publication(port.publication)
}
