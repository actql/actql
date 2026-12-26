import {canonicalJson, contentCid} from './configuration-wire.mjs';
import {compositeVectorSchema, compositeVectorFacts} from './composite-vector-source-input.mjs';

// The checked machine contract retains the authored fields and the normative
// fixed f32 member, as in the existing Vector scalar Source installation.
// This is declaration input, never an observed or product-generated schema.
const checkedSchema = {...compositeVectorSchema,
  embedding: {...compositeVectorSchema.embedding, element_type: 'f32'}};
export const compositeVectorSchemaWire = canonicalJson(checkedSchema);
export const compositeVectorSchemaCid = contentCid(checkedSchema);
export const compositeVectorFactsWire = canonicalJson(compositeVectorFacts);
export const compositeVectorFactsCid = contentCid(compositeVectorFacts);
