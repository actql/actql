///|
#export_name("declare_startup_envelope")
pub fn declare_startup_envelope(
  heap_bytes : Double,
  ordinary : Bool,
  limit : (String) -> Double,
  emit : (Double, Double, Double, Double, Double, Double) -> Unit,
) -> Bool {
  guard heap_bytes > 0.0 && heap_bytes <= limit("heapCeilingBytes") else {
    return false
  }
  let source_bytes = limit("sourceBytes")
  let image_files = limit("imageFiles")
  let compiler_bytes = source_bytes *
    (if ordinary { 64.0 } else { limit("compilerBytesPerSourceByte") })
  let module_native_bytes = image_files * limit("moduleNativeBytes")
  let source_backing_bytes = source_bytes + image_files * 16384.0
  let native_bytes = limit("fixedNativeBytes") +
    compiler_bytes +
    module_native_bytes
  let journal_external_bytes = limit("journalCopyReadBufferBytes") +
    limit("journalMarkerBackingBytes")
  let total = heap_bytes +
    native_bytes +
    source_backing_bytes +
    limit("preparationExternalBytes") +
    journal_external_bytes
  guard total <= 9007199254740991.0 else { return false }
  emit(
    compiler_bytes, module_native_bytes, source_backing_bytes, native_bytes, journal_external_bytes,
    total,
  )
  true
}

///|
#export_name("match_ordinary_startup_declaration")
pub fn match_ordinary_startup_declaration(
  same_text : (String, String) -> Bool,
  is_eager_disabled : () -> Bool,
) -> Bool {
  same_text("recipe", "ordinary-installed-public-prefix") &&
  is_eager_disabled() &&
  same_text("compilation", "ordinary-lazy")
}

///|
#export_name("match_startup_environment")
pub fn match_startup_environment(
  same_field : (String) -> Bool,
  inspect_libraries : ((Double, Double, (Double) -> Bool) -> Bool) -> Bool,
) -> Bool {
  for field in ["node", "v8", "openssl", "platform", "arch", "eager"] {
    guard same_field(field) else { return false }
  }
  inspect_libraries((current_count, declared_count, same_library) => {
    guard current_count <= 64.0 && declared_count == current_count else {
      return false
    }
    let mut index = 0.0
    while index < current_count {
      guard same_library(index) else { return false }
      index += 1.0
    }
    true
  })
}

///|
#export_name("select_startup_environment")
pub fn select_startup_environment(
  ordinary : Bool,
  has_inventory : Bool,
  profile_count : () -> Double,
  matches_default : (String) -> Bool,
  matches_profile : (Double) -> Bool,
) -> Bool {
  guard has_inventory else { return false }
  if !ordinary {
    return matches_default("engine")
  }
  let count = profile_count()
  if count == -1.0 {
    return matches_default("ordinaryEngine")
  }
  guard count > 0.0 && count <= 4.0 else { return false }
  let mut matched = false
  let mut index = 0.0
  while index < count {
    if matches_profile(index) {
      guard !matched else { return false }
      matched = true
    }
    index += 1.0
  }
  matched
}

///|
struct StartupInventoryBudget {
  image_file_limit : Double
  image_byte_limit : Double
  source_byte_limit : Double
  path_limit : Double
  dependency_limit : Double
  mut images : Double
  mut source_bytes : Double
  mut dependencies : Double
}

///|
#export_name("create_startup_inventory_budget")
pub fn create_startup_inventory_budget(
  image_file_limit : Double,
  image_byte_limit : Double,
  source_byte_limit : Double,
  path_limit : Double,
  dependency_limit : Double,
) -> StartupInventoryBudget {
  {
    image_file_limit,
    image_byte_limit,
    source_byte_limit,
    path_limit,
    dependency_limit,
    images: 0.0,
    source_bytes: 0.0,
    dependencies: 0.0,
  }
}

///|
#export_name("admit_startup_inventory_packages")
pub fn admit_startup_inventory_packages(
  packages : Double,
  external : Double,
  limit : Double,
) -> Bool {
  packages + external <= limit
}

///|
#export_name("charge_startup_inventory_images")
pub fn StartupInventoryBudget::charge_images(
  self : StartupInventoryBudget,
  count : Double,
) -> Bool {
  guard count <= self.image_file_limit - self.images else { return false }
  self.images += count
  true
}

///|
#export_name("charge_startup_inventory_image")
pub fn StartupInventoryBudget::charge_image(
  self : StartupInventoryBudget,
  original_bytes : Double,
  release_bytes : (String) -> Double,
  path_units : () -> Double,
) -> Bool {
  guard original_bytes >= 0.0 else { return false }
  let alternative = release_bytes("package.json")
  let bytes = if alternative.is_inf() {
    original_bytes
  } else {
    guard alternative >= 0.0 else { return false }
    if original_bytes > alternative {
      original_bytes
    } else {
      alternative
    }
  }
  guard bytes <= self.image_byte_limit &&
    bytes <= self.source_byte_limit - self.source_bytes &&
    path_units() <= self.path_limit else {
    return false
  }
  self.source_bytes += bytes
  true
}

///|
#export_name("charge_startup_inventory_dependencies")
pub fn StartupInventoryBudget::charge_dependencies(
  self : StartupInventoryBudget,
  count : Double,
) -> Bool {
  guard count <= self.dependency_limit - self.dependencies else { return false }
  self.dependencies += count
  true
}

///|
#export_name("read_startup_inventory_usage")
pub fn StartupInventoryBudget::read_usage(
  self : StartupInventoryBudget,
  emit : (Double, Double, Double) -> Unit,
) -> Unit {
  emit(self.images, self.dependencies, self.source_bytes)
}
