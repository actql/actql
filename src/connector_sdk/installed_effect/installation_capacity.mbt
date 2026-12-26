///|
/// Counts of the installed binding's original callable views and selection
/// tables. None of these dimensions is a byte price or a reservation.
pub(all) enum InstalledBindingShape {
  OperationFamilies(kinds~ : Int32)
  OrderedFields(
    fields~ : Int32,
    input_units~ : Int32,
    retained_units~ : Int32,
    key_lookups~ : Int32,
  )
  MappingIndex(
    mappings~ : Int32,
    fields~ : Int32,
    resources~ : Int32,
    input_units~ : Int32,
    operation_units~ : Int32,
    observed_reads~ : Int32,
  )
}

///|
/// Price one installed driver. The driver can borrow a Site and its prior
/// catalog, but owns the callable receiver pairs, the selection vectors and
/// generated spellings. Per-operation payloads have a later lifetime.
pub fn installed_binding_capacity(
  shape : InstalledBindingShape,
  methods~ : Int32,
  member_operations~ : Int32 = 0,
  row_operations~ : Int32 = 0,
  credentials~ : Int32 = 0,
) -> @execution.ExecutionCapacity? {
  if methods < 1 ||
    member_operations < 0 ||
    row_operations < 0 ||
    credentials < 0 {
    return None
  }
  let slots = member_operations.to_int64() +
    row_operations.to_int64() +
    credentials.to_int64()
  let callbacks = match shape {
    // Four installation contexts and two warm selectors for each kind.
    OperationFamilies(kinds~) => methods.to_int64() + 6L * kinds.to_int64()
    _ => methods.to_int64()
  }
  guard @execution.preparation_layout_units(
      [
        // Callable and captured receiver, including its shared closure view.
        Records(callbacks, headers=2L, references=14L, words=0L),
        ReferenceArrays(slots, arrays=0L, items=1L),
      ],
      [],
    )
    is Some(methods) else {
    return None
  }
  match shape {
    OperationFamilies(kinds~) => {
      if kinds < 1 {
        return None
      }
      let k = kinds.to_int64()
      guard @execution.preparation_layout_units(
          [
            // Method dictionary, selector roots, and the original immutable
            // operation labels. Every family holds both initial and maximum
            // extents, selectors and a request-stage Result until selection.
            Records(1L, headers=3L, references=19L, words=1L),
            Records(k, headers=24L, references=0L, words=48L),
            Records(k * 17L, headers=1L, references=8L, words=4L),
            Records(k * 7L, headers=1L, references=3L, words=3L),
            Records(k * 9L, headers=1L, references=2L, words=0L),
            Records(
              k,
              headers=3L + 16L + 4L,
              references=48L + 4L,
              words=32L + 4L,
            ),
            Records(k, headers=3L, references=1L + 10L, words=2L),
            ReferenceArrays(1L, arrays=4L, items=3L + 22L + 8L + 6L),
            ReferenceArrays(k, arrays=9L, items=24L + 4L + 5L + 7L + 4L + 24L),
          ],
          [],
          base=methods,
        )
        is Some(held) else {
        return None
      }
      @execution.preparation_retained_capacity([held])
    }
    OrderedFields(fields~, input_units~, retained_units~, key_lookups~) => {
      if fields < 1 || input_units < 1 || retained_units < 0 || key_lookups < 0 {
        return None
      }
      let f = fields.to_int64()
      let lookups = key_lookups.to_int64()
      guard @execution.preparation_layout_units(
          [
            // Initial and maximum vectors, key selectors, saved request codecs
            // and the original pending and result holders.
            Records(1L, headers=96L, references=768L, words=256L),
            Records(lookups, headers=24L, references=96L, words=16L),
            Records(f, headers=0L, references=8L, words=8L),
            ReferenceArrays(1L, arrays=64L, items=1024L),
            ReferenceArrays(lookups, arrays=8L, items=32L),
            ReferenceArrays(f, arrays=0L, items=8L),
            ScalarArrays(1L, arrays=16L, items=512L),
            Maps(1L, maps=8L, entries=2L),
          ],
          [OwnedText(retained_units.to_int64(), copies=1L)],
          base=methods,
        )
        is Some(held) &&
        @execution.preparation_layout_units(
          [
            Records(1L, headers=256L, references=2048L, words=256L),
            Records(f, headers=0L, references=16L, words=0L),
          ],
          [
            OwnedText(input_units.to_int64(), copies=24L),
            OwnedWire(input_units.to_int64(), copies=12L),
          ],
        )
        is Some(conversion) else {
        return None
      }
      @execution.preparation_workspace_capacity(held, [conversion])
    }
    MappingIndex(
      mappings~,
      fields~,
      resources~,
      input_units~,
      operation_units~,
      observed_reads~,
    ) => {
      if mappings < 1 ||
        fields < mappings ||
        resources < mappings ||
        input_units < 1 ||
        operation_units < 0 ||
        observed_reads < 0 {
        return None
      }
      let m = mappings.to_int64()
      let f = fields.to_int64()
      guard @execution.preparation_layout_units(
          [
            // Recheck, schema projections and both initial and maximum header
            // policy extents for each observed read. Binding identities and
            // operation text escape, their preimages do not.
            Records(1L, headers=72L, references=536L, words=138L),
            Records(1L, headers=1L, references=1L, words=2L),
            Records(3L, headers=3L, references=5L, words=4L),
            Records(
              2L * observed_reads.to_int64(),
              headers=3L,
              references=9L,
              words=5L,
            ),
            Records(1L, headers=4L, references=14L, words=0L),
            Records(m, headers=5L, references=24L, words=12L),
            Records(f, headers=0L, references=2L, words=0L),
            ReferenceArrays(1L, arrays=48L, items=512L),
            ReferenceArrays(m, arrays=2L, items=0L),
            ReferenceArrays(f, arrays=0L, items=2L),
            ScalarArrays(1L, arrays=12L, items=256L),
            Maps(1L, maps=8L, entries=0L),
            Maps(m, maps=0L, entries=1L),
          ],
          [
            OwnedText(71L, copies=2L),
            OwnedText(operation_units.to_int64(), copies=1L),
          ],
          base=methods,
        )
        is Some(held) &&
        @execution.preparation_layout_units(
          [
            Records(1L, headers=32L, references=128L, words=32L),
            Records(
              resources.to_int64() + m,
              headers=6L,
              references=24L,
              words=4L,
            ),
          ],
          [
            OwnedText(input_units.to_int64(), copies=6L),
            OwnedWire(input_units.to_int64(), copies=6L),
          ],
        )
        is Some(conversion) else {
        return None
      }
      @execution.preparation_workspace_capacity(held, [conversion])
    }
  }
}
