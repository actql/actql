import test from 'node:test';
import assert from 'node:assert/strict';
import {setImmediate as turn} from 'node:timers/promises';
import {prepareSelectedChat} from './selected-chat.fixture.mjs';
import {originalSdkCallOptions, pollSdkPreparation, pollSdkDecode, sdkPreparedRequest,
  prepareSdkTransport, startSdkTransport, sdkTransportRawObservation,
  confirmSavedSdkTransportResponse,takeSavedSdkDecodedResult,
  cleanupSdkPreparation} from './_internal/intercepted-request.mjs';

// Fixed independent schema and value-wire. Common admission, call and saved
// receipt are boundary doubles; the pinned SDK/physical port are real. These
// identity observations are not bytes, GC, grant or public Run evidence.
const schema = {type: 'object', additionalProperties: false,
  properties: {answer: {type: 'array', items: {anyOf: [
    {type: 'string'}, {type: 'null'},
  ]}}}, required: ['answer']};
const schemaWire = JSON.stringify(schema);
const inputWire = '["9007199254740993","é\\r\\n",null]';
const instructions = 'Original é\r\n';
const responseWire = '{"model":"reported","choices":[{"index":0,' +
  '"message":{"content":"{\\"answer\\":[\\"é\\",null]}"},' +
  '"finish_reason":"stop"}],"usage":{"completion_tokens":0}}';
const responseBytes = Buffer.from(responseWire);
const limits = {maxBytes: 4096, maxChunkBytes: 4096, maxChunks: 2,
  maxHeaderBytes: 128, observedHeaders: ['content-type']};
type Preparation = ReturnType<typeof prepareSelectedChat>;
type SchemaEnvelope = {response_format: {json_schema: {schema: typeof schema}}};
function prepare() {
  const generation={_0:'fixture-chat',_1:0.25,_2:0.875,_3:16n,_4:undefined};
  const prompt: Parameters<typeof originalSdkCallOptions>[1] = [{role:'system',content:instructions},
    {role:'user',content:[{type:'text',text:inputWire}]}];
  const parsedSchema=JSON.parse(schemaWire,(_key,value)=>
    value!==null&&typeof value==='object'?Object.freeze(value):value);
  const responseFormat: Parameters<typeof originalSdkCallOptions>[2] =
    {type:'json',name:'actql_output',schema:parsedSchema};
  return prepareSelectedChat({selector:'fixture-chat',modelId:'gpt-4.1-nano',
    baseURL:'https://fixture.invalid/v1',apiKey:'private-fixture-only',
    maxRequestBytes:4096,maxHeaderBytes:4096,maxHeaders:16,notify(){},
    options:originalSdkCallOptions(generation,prompt,responseFormat,'RegisteredSdkGenerationUnsupported'),
  });
}
async function until<T>(read: () => T, accept: (value: T) => boolean) {
  for (let i = 0; i < 40; i++) {
    const value = read();
    if (accept(value)) return value;
    await turn();
  }
  assert.fail('Finite SDK phase observation unavailable');
}
const release = (handle: Preparation) => until(() => cleanupSdkPreparation(handle), x => x);

test('actual SDK schema normalization and verification retain distinct trees with shared leaf arrays', async t => {
  const parse = JSON.parse;
  const schemas: (typeof schema)[] = [];
  const envelopes: SchemaEnvelope[] = [];
  let handle: Preparation;
  try {
    // Instrument only preparation. Escaping these trees extends their test
    // lifetime intentionally; it does not measure normal reachability or GC.
    JSON.parse = function(text, ...rest) {
      const value = parse(text, ...rest);
      if (text === schemaWire) schemas.push(value);
      if (value?.model === 'gpt-4.1-nano' && value.response_format) envelopes.push(value);
      return value;
    };
    handle = prepare();
    t.after(() => release(handle));
    await until(() => pollSdkPreparation(handle), x => x.kind === 'ready');
  } finally { JSON.parse = parse; }
  assert.equal(schemas.length, 1);
  assert.equal(envelopes.length, 1);
  assert.notEqual(schemas[0], envelopes[0].response_format.json_schema.schema);
  const request = sdkPreparedRequest(handle);
  assert.ok(request);
  assert.equal(JSON.parse(request.body).messages[1].content, inputWire);
  let sends = 0;
  prepareSdkTransport(handle, {responseLimits:limits,fetch() {
    // Retain the synchronous response of this existing synthetic Fetch port.
    sends++; return new Response(responseBytes,
      {headers: {'content-type': 'application/json'}}) as unknown as ReturnType<typeof fetch>;
  }});
  assert.equal(sends, 0);
  startSdkTransport(handle);
  const raw=await until(()=>sdkTransportRawObservation(handle),Boolean);
  assert.ok(raw);
  assert.equal(pollSdkDecode(handle).kind,'pending');
  const receipt=Object.freeze({});
  const bytes=Uint8Array.from(raw.body);
  confirmSavedSdkTransportResponse(handle,raw,{receipt,bytes});
  await until(() => pollSdkDecode(handle), x => x.kind === 'ready');
  const decoded = takeSavedSdkDecodedResult(handle,receipt,bytes) as {request: {body: SchemaEnvelope}};
  const normalized = decoded.request.body.response_format.json_schema.schema;
  assert.deepEqual(normalized, schema);
  assert.notEqual(normalized, schemas[0]);
  assert.notEqual(normalized.properties, schemas[0].properties);
  assert.notEqual(normalized.properties.answer, schemas[0].properties.answer);
  assert.notEqual(normalized.properties.answer.items, schemas[0].properties.answer.items);
  assert.notEqual(normalized.properties.answer.items.anyOf,
    schemas[0].properties.answer.items.anyOf);
  assert.equal(normalized.required, schemas[0].required);
  assert.notEqual(normalized, envelopes[0].response_format.json_schema.schema);
  await release(handle);
  assert.equal(decoded.request.body.response_format.json_schema.schema, normalized);
  assert.equal(normalized.required, schemas[0].required);
  assert.equal(sends, 1);
  assert.throws(() => startSdkTransport(handle), {code: 'ForeignSdkPreparation'});
});
