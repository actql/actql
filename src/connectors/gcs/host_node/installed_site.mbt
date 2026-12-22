///|
#export_name("gcsInstalledSiteTextFieldValid")
pub fn gcs_installed_site_text_field_valid(
  field : String,
  value : String,
  max_path_bytes : Int32,
) -> Bool {
  @catalog.installed_gcs_site_text_field_valid(field, value, max_path_bytes)
}
