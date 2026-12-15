// Pure Sheets request and typed-page callbacks. The shared Reader owns
// credential/current checks, physical sends, charging, cancellation and close.
type Column = Readonly<{name: string; nullable: boolean; type: string}>;
type Range = Readonly<Record<typeof rangeFields[number], number>>;
type Limits = Readonly<Record<typeof limitFields[number], number>>;
type Coordinates = readonly [sheetId: number, startRow: number, endRow: number, startColumn: number, endColumn: number];
type CodecLimits = readonly [bytes: number, nodes: number, depth: number, cells: number];
type Frame = Readonly<{pageIndex: number; rowCount: number}>;
type Response = Readonly<{accepted: boolean; statusCode: number; body: Buffer}>;
type Projection = (method: (...args: never[]) => unknown, receiver: unknown, args: unknown[]) => unknown;
type GridRequest = Readonly<{method: 'POST'; path: string; query: string[][]; headers: string[][];
  responseHeaders: string[]; body: string}>;
type TargetRequestCodec = Readonly<{
  sheetsRangeTargetHttpRequest(spreadsheetId: string): Readonly<{method: 'GET'; path: string}>;
}>;
type GridCodec = Readonly<{
  sheetsGridRequestJson(schema: string, ...args: [...Coordinates, ...CodecLimits]): string;
  sheetsGridPageJson(body: Buffer, spreadsheetId: string, schema: string, ...args: [...Coordinates, ...CodecLimits]): string;
  sheetsGridHttpRequest(spreadsheetId: string, body: string): GridRequest;
}>;
type TargetCodec = TargetRequestCodec & Readonly<{
  sheetsTargetJson(body: Buffer, spreadsheetId: string, schema: string, ...args: [...Coordinates, appendSheetId: number, ...CodecLimits]): string;
}>;
type Options = Readonly<{spreadsheetId: string; columns: readonly Column[]; range: Range; names: readonly string[]; limits: Limits}>;
type GridPage = Readonly<{rows: readonly unknown[]; excludedBlankRows: number}>;

const fail: (code: string) => never = code=>{throw Object.assign(new Error(code),{code});};
const positive=(value: number)=>Number.isSafeInteger(value)&&value>0&&value<2147483647;
const rangeFields=['sheetId','startRow','endRow','startColumn','endColumn'] as const;
const limitFields=['maxRequestBytes','maxResponseBytes','maxNodes','maxDepth','maxCells','maxRows'] as const;
export const SHEETS_GRID_PAGES_OPERATION='sheets:grid:read';
export class SheetsGridPagesFailure extends Error{
  declare readonly code: 'SheetsGridPagesFailed';
  constructor(cause: unknown){super('SheetsGridPagesFailed',{cause});this.code='SheetsGridPagesFailed';}
}

function prepareSheetsPageConfiguration(spreadsheetId: string,columns: readonly Column[],range: Range,limits: Limits){
  if(typeof spreadsheetId!=='string'||!/^[A-Za-z0-9_-]{1,128}$/u.test(spreadsheetId)||
      !Array.isArray(columns)||columns.length===0||columns.length>64||
      !range||typeof range!=='object'||Object.keys(range).sort().join('\0')!==[...rangeFields].sort().join('\0')||
      !limits||typeof limits!=='object')fail('InvalidSheetsGridPages');
  const bound=Object.freeze({...limits});
  if(!limitFields.every(name=>positive(bound[name]))||bound.maxRows>100||
      !rangeFields.every(name=>Number.isSafeInteger(range[name])&&!Object.is(range[name],-0)&&range[name]>=0&&range[name]<=2147483647)||
      range.endRow-range.startRow>bound.maxRows)fail('InvalidSheetsGridPages');
  const schema=columns.map(column=>{
    if(!column||typeof column!=='object'||Array.isArray(column)||
        Object.keys(column).sort().join('\0')!=='name\0nullable\0type'||
        typeof column.name!=='string'||typeof column.type!=='string'||typeof column.nullable!=='boolean')fail('InvalidSheetsGridPages');
    return Object.freeze({name:column.name,type:column.type,nullable:column.nullable});
  });
  return Object.freeze({bound,schema:Object.freeze(schema),schemaWire:JSON.stringify(schema),
    coordinates:Object.freeze(rangeFields.map(name=>range[name])) as unknown as Coordinates});
}

// This is also the original Effect metadata request. Keeping one constructor
// preserves its method and exact target across both installed consumers.
export function prepareSheetsTargetRequest(moon: TargetRequestCodec,spreadsheetId: string){
  return moon.sheetsRangeTargetHttpRequest(spreadsheetId);
}

export function prepareSheetsGridPages({moon,spreadsheetId,columns,range,names,limits}: Options & {moon: GridCodec},
  applySynchronousProjection: Projection){
  if(!Array.isArray(names)||new Set(names).size!==names.length||typeof applySynchronousProjection!=='function')fail('InvalidSheetsGridPages');
  const {bound,schema,schemaWire,coordinates}=prepareSheetsPageConfiguration(spreadsheetId,columns,range,limits);
  const declared=schema.map(column=>column.name);
  if(names.some(name=>!declared.includes(name)))fail('InvalidSheetsGridPages');
  const codec=Object.freeze(Object.fromEntries((['sheetsGridRequestJson','sheetsGridPageJson','sheetsGridHttpRequest'] as const).map(name=>{
    const original=moon?.[name];if(typeof original!=='function')fail('InvalidSheetsGridPages');
    return[name,(...args: unknown[])=>applySynchronousProjection(original,moon,args)];
  }))) as unknown as GridCodec;
  const decoded=<T,>(wire: unknown): T=>{
    if(typeof wire!=='string')fail('InvalidSheetsGridProjection');
    const result=JSON.parse(wire) as T & {refused?: unknown};
    if(result?.refused!==undefined)throw Object.assign(new Error('SheetsContractRefused'),{code:'SheetsContractRefused',cause:result.refused});
    return result;
  };
  const codecLimits=(bytes: number): CodecLimits=>[bytes,bound.maxNodes,bound.maxDepth,bound.maxCells];
  const body=decoded<{body: unknown}>(codec.sheetsGridRequestJson(schemaWire,...coordinates,...codecLimits(bound.maxRequestBytes))).body;
  if(typeof body!=='string'||!body.isWellFormed()||Buffer.byteLength(body)>bound.maxRequestBytes)fail('SheetsGridRequestLimit');
  const frame=(value: Frame)=>{if(!value||value.pageIndex!==0||value.rowCount!==0)fail('InvalidSheetsGridFrame');};
  return Object.freeze({
    fetchPage(value: Frame){frame(value);return codec.sheetsGridHttpRequest(spreadsheetId,body);},
    decodePage(response: Response,value: Frame){
      frame(value);
      if(!response.accepted||response.statusCode!==200)fail('SheetsReadRejected');
      const {page}=decoded<{page?: GridPage}>(codec.sheetsGridPageJson(response.body,spreadsheetId,schemaWire,
        ...coordinates,...codecLimits(bound.maxResponseBytes)));
      if(!page||!Array.isArray(page.rows)||!Number.isSafeInteger(page.excludedBlankRows)||page.excludedBlankRows<0)fail('InvalidSheetsGridProjection');
      if(page.rows.length>bound.maxRows)fail('SheetsReadRowLimit');
      // All declared cells are admitted before downstream column selection.
      return{rows:page.rows,done:true};
    },
    onError(cause: unknown){return new SheetsGridPagesFailure(cause);},
  });
}

// A range/clear Source emits the SAME original provider ResourceRef only after
// the original metadata codec accepts the full response. The shared Reader
// owns authorization, response charging, currentness and child retirement.
// `target` is retained original DATA, not a selector reconstructed from names
// or observed row positions, and this callback never issues another reference.
export function prepareSheetsRangeTargetPages({moon,spreadsheetId,columns,range,names,limits,target}: Options & {moon: TargetCodec; target: object},
  applySynchronousProjection: Projection){
  if(!Array.isArray(names)||new Set(names).size!==names.length||names.some(name=>name!=='target')||
      typeof applySynchronousProjection!=='function'||!target||typeof target!=='object')fail('InvalidSheetsRangeTargetPages');
  const {bound,schemaWire,coordinates}=prepareSheetsPageConfiguration(spreadsheetId,columns,range,limits);
  const original=moon?.sheetsTargetJson;
  const prepareRequest=moon?.sheetsRangeTargetHttpRequest;
  if(typeof original!=='function'||typeof prepareRequest!=='function')fail('InvalidSheetsRangeTargetPages');
  const request=applySynchronousProjection(prepareRequest,moon,[spreadsheetId]) as ReturnType<TargetRequestCodec['sheetsRangeTargetHttpRequest']>;
  const frame=(value: Frame)=>{if(!value||value.pageIndex!==0||value.rowCount!==0)fail('InvalidSheetsGridFrame');};
  return Object.freeze({
    fetchPage(value: Frame){frame(value);return{...request,query:[],
      headers:[['accept','application/json']],responseHeaders:[]};},
    decodePage(response: Response,value: Frame){
      frame(value);
      if(!response.accepted||response.statusCode!==200)fail('SheetsTargetUnverified');
      const wire=applySynchronousProjection(original,moon,[response.body,spreadsheetId,schemaWire,
        ...coordinates,coordinates[0],bound.maxResponseBytes,bound.maxNodes,bound.maxDepth,bound.maxCells]);
      if(typeof wire!=='string')fail('InvalidSheetsGridProjection');
      const projected=JSON.parse(wire) as {refused?: unknown};
      if(projected.refused!==undefined)throw Object.assign(new Error('SheetsContractRefused'),{
        code:'SheetsContractRefused',cause:projected.refused});
      return{rows:[{target}],done:true};
    },
    onError(cause: unknown){return new SheetsGridPagesFailure(cause);},
  });
}
