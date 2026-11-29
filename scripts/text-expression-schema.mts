// Mutable schema views for the registered expression tool inputs.
export type SchemaKind = 'source' | 'node';
export type Schema = {
  $ref?: string;
  $defs?: Record<string, Schema>;
  type?: string;
  const?: unknown;
  additionalProperties?: boolean | Schema;
  properties?: Record<string, Schema>;
  required?: string[];
  oneOf?: Schema[];
  items?: Schema;
  enum?: string[];
  minItems?: number;
  maxItems?: number;
};

export type ExpressionRegistry<Laws = Record<string, unknown>> = {
  schemas: Record<string, Schema>;
  laws: Laws;
  grammar: string;
  grammar_sha256: string;
};
export type ArtifactRegistry = {
  artifact_schemas: Record<string, Schema>;
  artifact_schema_cids: Record<string, string>;
  artifact_registry_cid: string;
};

export function walkSchema(value: unknown, visit: (schema: Schema) => void): void {
  if (!value || typeof value !== 'object') return;
  visit(value as Schema);
  for (const child of Object.values(value)) walkSchema(child, visit);
}

export function schemaAt(root: unknown, path: string): Schema | undefined {
  const value = path.split('/').reduce<unknown>((parent, key) => {
    if (parent && typeof parent === 'object' && Object.hasOwn(parent, key)) {
      return (parent as Record<string, unknown>)[key];
    }
  }, root);
  if (value && typeof value === 'object' && !Array.isArray(value)) return value as Schema;
}
