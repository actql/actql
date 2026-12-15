///|
#export_name("create_ordinary_asset_budget")
pub fn create_ordinary_asset_budget() -> @startup.OrdinaryAssetBudget {
  @startup.create_ordinary_asset_budget()
}

///|
#export_name("admit_ordinary_asset_entry")
pub fn admit_ordinary_asset_entry(retained_entries : Double) -> Bool {
  @startup.admit_ordinary_asset_entry(retained_entries)
}

///|
#export_name("read_ordinary_asset")
pub fn read_ordinary_asset(
  regular_file : Bool,
  observed_size : Double,
  read_once : (Double) -> Double,
  retain_prefix : (Double) -> Unit,
) -> Double {
  @startup.read_ordinary_asset(
    regular_file, observed_size, read_once, retain_prefix,
  )
}

///|
#export_name("retain_ordinary_asset_text")
pub fn retain_ordinary_asset_text(
  budget : @startup.OrdinaryAssetBudget,
  code_units : Double,
) -> Bool {
  budget.retain_text(code_units)
}
