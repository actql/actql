///|
pub(all) enum NativeLocalSalesforcePreparationIssue {
  InvalidSelection
  ForeignInstallation
  AuthorizationDenied
  Adoption(NativeLocalAdoptionIssue)
  Credential(@credential.RemoteCredentialIssue)
  Issuer(NativeLocalCredentialIssuerIssue)
  Journal(NativeClientRunJournalIssue)
}
