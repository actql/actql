import { loadSpecFamily, validateFamilyLinks } from './actql-spec-family.mjs';
const family=loadSpecFamily();
validateFamilyLinks(family);
console.log(JSON.stringify({documents:family.documents.length,
  document_imports:family.reference_audit.document_imports.length,
  machine_imports:family.reference_audit.machine_imports.length,informative_references:family.reference_audit.informative_references.length,conformance:false}));
