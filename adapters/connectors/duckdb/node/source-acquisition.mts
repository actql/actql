import type {withAdmittedSourceDatabase} from './session.mjs';

export type SourceLimits = Parameters<typeof withAdmittedSourceDatabase>[1];
export type SourceSession = Parameters<Parameters<typeof withAdmittedSourceDatabase>[2]>[0];
export type SourceAccounting = Parameters<typeof withAdmittedSourceDatabase>[4];
export type SourceFields = Awaited<ReturnType<SourceSession['command']>>;
export type SourceParameters = Parameters<SourceSession['command']>[1];
export type SourceChunk = Parameters<Parameters<SourceSession['command']>[2]>[0];

export function sourceFieldsFrame(fields: SourceFields) {
  return JSON.stringify(fields.map(({name, type}) => [
    name, type.id, type.precision === undefined ? null : String(type.precision),
    type.scale === undefined ? null : String(type.scale),
  ]));
}
