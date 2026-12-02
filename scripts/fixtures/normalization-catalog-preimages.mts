import type {JsonValue} from '../historical-json.mjs';

export type CatalogPreimages = {
  catalog_preimage: string;
  catalog_cid: string;
  journal_preimage: string;
  journal_cid: string;
};

export type NormalizationCatalog = {
  version: string;
  profile: string;
  applicability: Record<string, JsonValue> & {checked_operations: string[]};
  rules: {id: string}[];
};

export type NormalizationJournal = {
  version: string;
  rule_catalog_cid: string;
  entries: {authored: string; canonical: string; path: string; rule: string}[];
};

export type NormalizationCatalogSchema = {
  additionalProperties: boolean;
  required: string[];
  properties: Record<string, unknown>;
};
