///|
/// An installed Host lends this only after selecting the current original
/// Environment on its authorized Read. The reservation callback keeps the
/// temporary work and the surviving declaration on that same Read.
pub struct AdoptedRelationCatalogRead {
  priv environment : @environment.WireEnvironment
  priv original : Bytes
  priv fund : (Int64, Int64, Bool) -> Bool
}

///|
pub fn adopted_relation_catalog_read(
  environment : @environment.WireEnvironment,
  original : Bytes,
  fund : (Int64, Int64, Bool) -> Bool,
) -> AdoptedRelationCatalogRead {
  { environment, original, fund, }
}

///|
fn adopted_relation_text(cursor : @decode.Cursor, name : String) -> String? {
  @decode.lookup_original_field(cursor, name).bind(value => {
    @decode.text(value).to_option()
  })
}

///|
fn AdoptedRelationCatalogRead::original_slice(
  self : Self,
  cursor : @decode.Cursor,
) -> BytesView? {
  let span = @decode.cursor_span(cursor)
  guard span.start_byte >= 0 &&
    span.end_byte > span.start_byte &&
    span.end_byte <= self.original.length() else {
    return None
  }
  Some(self.original[span.start_byte:span.end_byte])
}

///|
fn adopted_relation_matching_catalog(
  environment : @environment.WireEnvironment,
  connector : String,
  version : String,
) -> @environment.Member? {
  let mut selected = None
  for index in 0..<@environment.member_count(environment, ConnectorCatalogs) {
    guard @environment.member_at(environment, ConnectorCatalogs, index)
      is Some(entry) else {
      return None
    }
    let body = @environment.member_body(entry)
    if adopted_relation_text(body, "connector_id") == Some(connector) &&
      adopted_relation_text(body, "connector_version") == Some(version) {
      if selected is Some(_) {
        return None
      }
      selected = Some(entry)
    }
  }
  selected
}

///|
fn adopted_relation_carrier_fields(
  contracts : @decode.Cursor,
  id : String,
) -> @decode.Cursor? {
  guard @decode.array_length(contracts) is Some(count) else { return None }
  let mut selected = None
  for index in 0..<count {
    guard @decode.element_at(contracts, index) is Some(contract) else {
      return None
    }
    if adopted_relation_text(contract, "id") == Some(id) &&
      adopted_relation_text(contract, "kind") == Some("carrier_schema") {
      if selected is Some(_) {
        return None
      }
      selected = @decode.lookup_original_field(contract, "body").bind(body => {
        @decode.lookup_original_field(body, "fields")
      })
    }
  }
  selected
}

///|
fn AdoptedRelationCatalogRead::verified_fields(
  self : Self,
  entry : @environment.Member,
  connector : String,
  views : Array[RowRelationViewSpec],
) -> (String, Int32, Array[Int32])? {
  let catalog = @environment.member_body(entry)
  guard @decode.lookup_original_field(catalog, "commands") is Some(commands) &&
    @decode.array_length(commands) == Some(0) &&
    @decode.lookup_original_field(catalog, "source_views")
    is Some(original_views) &&
    @decode.array_length(original_views) == Some(views.length()) &&
    @decode.lookup_original_field(catalog, "contracts") is Some(contracts) &&
    adopted_relation_text(catalog, "catalog_cid") is Some(cid) &&
    self.original_slice(catalog) is Some(wire) else {
    return None
  }
  let (bytes, _, _) = @environment.member_emission_geometry(entry)
  // Hash the exact borrowed range. A canonical entry's measurement is valid
  // for this optimization only if it describes these original bytes.
  guard wire.length() == bytes &&
    "sha256:" + @sha.hex(wire.to_owned()) == @environment.member_cid(entry) else {
    return None
  }
  let counts = Array(capacity=views.length())
  for view in views {
    guard adopted_relation_carrier_fields(
        contracts,
        connector + "/" + view.resource + "/records/row",
      )
      is Some(fields) &&
      self.original_slice(fields) is Some(schema) &&
      @decode.object_length(fields) is Some(count) &&
      "sha256:" + @sha.hex(schema.to_owned()) == view.schema_cid &&
      @sha.text_hex(view.schema_wire) is Ok(hex) &&
      "sha256:" + hex == view.schema_cid else {
      return None
    }
    counts.push(count)
  }
  Some((cid, bytes, counts))
}

///|
fn adopted_relation_retained_units(
  catalog_bytes : Int32,
  fields : Array[Int32],
) -> @execution.PreparationRepresentationUnits? {
  let views = fields.length().to_int64()
  let columns = fields.fold(init=0L, (total, n) => total + n.to_int64())
  let bytes = catalog_bytes.to_int64()
  @execution.preparation_layout_units(
    [
      Records(1L + views, headers=4L, references=12L, words=4L),
      Records(columns + 12L * views, headers=0L, references=1L, words=0L),
    ],
    [
      // The Catalog contains the view and contract wires. Their separately
      // retained Strings, field names and manifest fit in this measured extent.
      OwnedText(bytes, copies=4L),
    ],
  )
}

///|
/// The current Catalog is an optimization only for exactly corresponding
/// declaration inputs. On a different layout the ordinary bounded constructor
/// still validates the provider's original declaration.
pub fn AdoptedRelationCatalogRead::generate(
  self : Self,
  connector : String,
  registration : String,
  version : String,
  views : Array[RowRelationViewSpec],
) -> Result[RowDeclaration, RowHostIssue]? {
  guard adopted_relation_matching_catalog(self.environment, connector, version)
    is Some(entry) else {
    return None
  }
  let (bytes, _, _) = @environment.member_emission_geometry(entry)
  guard bytes > 0 &&
    bytes <= relation_restore_limits.max_bytes &&
    views.length() > 0 &&
    views.length() <= relation_restore_limits.max_views else {
    return None
  }
  let controls = relation_restore_inputs_quote_inventory(views.length())
  guard @execution.preparation_representation_cost(controls) is Some(quote) &&
    (self.fund)(0L, quote + bytes.to_int64(), false) else {
    return Some(Err(Physical(ExecutionLimit)))
  }
  guard self.verified_fields(entry, connector, views)
    is Some((original_cid, catalog_bytes, fields)) else {
    return None
  }
  let verification_peak = Ref(0L)
  guard relation_restore_inputs_inventory(
      connector,
      registration,
      version,
      views.length(),
      index => {
        let view = views[index]
        (
          view.resource,
          view.resource_kind,
          view.schema_wire,
          view.request_schema_wire,
          view.facts_wire,
          view.acquisition_wire,
          None,
        )
      },
      adopted_fields=Some(fields),
      verification_peak=Some(verification_peak),
    ).bind(@execution.preparation_representation_cost)
    is Some(construction) &&
    adopted_relation_retained_units(catalog_bytes, fields).bind(
      @execution.preparation_representation_cost,
    )
    is Some(retained) &&
    (self.fund)(
      retained,
      Int64::max(construction, verification_peak.val),
      false,
    ) else {
    return Some(Err(Physical(ExecutionLimit)))
  }
  let declaration = generate_relation_row_declaration(
    connector, registration, version, views, relation_restore_limits,
  )
  Some(
    declaration.bind(result => {
      guard result.catalog_cid == original_cid else {
        return Err(InvalidSpecification)
      }
      guard (self.fund)(retained, retained, true) else {
        return Err(Physical(ExecutionLimit))
      }
      Ok(result)
    }),
  )
}
