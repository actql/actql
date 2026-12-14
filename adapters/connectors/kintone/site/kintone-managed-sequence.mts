// Kintone DATA protocol on the same generic reader's bound response borrow.
// No credential, physical transport, RowRun, charge or cleanup ACK is created here.
import {types} from 'node:util';
import {checked} from '../../../host-common/runtime-result.mjs';
import {KINTONE_FORM_READ_OPERATION, KINTONE_RECORD_READ_OPERATION} from './kintone-record-read.mjs';
import type {KintoneHttpTarget} from './kintone-http-result.mjs';
import type {KintoneResponse} from './kintone-record-read.mjs';

type Operation = typeof KINTONE_FORM_READ_OPERATION | typeof KINTONE_RECORD_READ_OPERATION;
type Kind = 'form' | 'page';
type NativeMethod = (...args: unknown[]) => unknown;
export type KintoneManagedInput = Readonly<{resource: string; columns: readonly string[];
  responseBorrow?: unknown; originalAuthorization?: Readonly<{scope: unknown}>}>;
type SuppliedAuthorization = Readonly<{originalAuthorization: unknown; authorization: unknown; verifyCurrent(): unknown}>;
type Options = Readonly<{moon: unknown; original: unknown;
  bounds: Readonly<{page: unknown; form: unknown; values: unknown}>;
  limits: Readonly<Record<'maxPages' | 'perPage' | 'maxRequestBytes' | 'maxContractPairs', number>>;
  guestSpaceId?: string; baseCapacity: unknown;
  authorizeForm(input: KintoneManagedInput, signal: AbortSignal): SuppliedAuthorization | PromiseLike<SuppliedAuthorization>;
  capacityForResponse(read: unknown, kind: Kind, bytes: number, previous: unknown): unknown}>;
type Request = Readonly<{method: string; path: string; body: string;
  headers: readonly (readonly string[])[]; responseHeaders: readonly string[]}>;
type Response = Pick<KintoneResponse, 'statusCode' | 'body'>;
type ReadChild<Value> = Readonly<{operation: Operation; prepare():
  Readonly<{original: object; request: Request; project(response: Response): Value}> &
  Partial<SuppliedAuthorization>}>;
type Context = Readonly<{signal: AbortSignal; readChild<Value>(options: ReadChild<Value>): Promise<Value>;
  consumeObservation(): Promise<void>; consumeValues(columns: readonly string[], rows: readonly (readonly unknown[])[]): Promise<void>}>;
type Sequence = Readonly<{responseCapacity(bytes: number): unknown; read(context: Context): Promise<void>; retire(): boolean}>;

const fail: (code: string) => never=code=>{throw Object.assign(new Error(code),{code});};
function method(value: unknown,name: string): NativeMethod {
  if(value===null||typeof value!=='object'||types.isProxy(value))fail('InvalidKintoneManagedSequence');
  const field=Object.getOwnPropertyDescriptor(value,name);
  if(!field||!Object.hasOwn(field,'value')||typeof field.value!=='function')fail('KintoneManagedMethodUnavailable');
  return field.value as NativeMethod;
}

// The installing Source supplies exact native typed limits and complete quote
// callbacks. This constructor is not selected by any profile spelling.
export function createKintoneManagedSequence({moon,original,bounds,limits,guestSpaceId,
  authorizeForm,capacityForResponse,baseCapacity}: Options) {
  if(typeof authorizeForm!=='function'||typeof capacityForResponse!=='function'||baseCapacity==null||
      !Number.isSafeInteger(limits?.maxPages)||limits.maxPages<1||limits.maxPages>2147483647||
      !Number.isSafeInteger(limits?.perPage)||limits.perPage<1||
      !Number.isSafeInteger(limits?.maxRequestBytes)||limits.maxRequestBytes<1||
      !Number.isSafeInteger(limits?.maxContractPairs)||limits.maxContractPairs<1||
      guestSpaceId!==undefined&&!/^[1-9][0-9]*$/u.test(guestSpaceId))fail('InvalidKintoneManagedSequence');
  const names=['clientProgramKintoneAdoptManagedBorrow','clientProgramKintoneManagedColumns',
    'clientProgramKintoneManagedFormRequest','clientProgramKintoneManagedPageRequest',
    'clientProgramKintoneManagedRecheckForm','clientProgramKintoneManagedProjectPage',
    'clientProgramKintoneManagedComplete','clientProgramKintoneManagedRetire',
    'clientProgramKintoneOpenManagedHttpRead','clientProgramKintoneManagedHttpReadCurrent',
    'clientProgramKintoneRetireManagedHttpRead','clientProgramKintoneManagedHttpCapacity',
    'clientProgramKintoneRunManagedHttpRead','clientProgramKintoneRequireHttpReadStatus','clientProgramKintoneHttpTarget'] as const;
  const methods=Object.freeze(Object.fromEntries(names.map(name=>[name,method(moon,name)])));
  const call=(name: (typeof names)[number],args: unknown[])=>Reflect.apply(methods[name],moon,args);
  const formTarget=call('clientProgramKintoneHttpTarget',[KINTONE_FORM_READ_OPERATION,guestSpaceId]) as KintoneHttpTarget;
  const recordsTarget=call('clientProgramKintoneHttpTarget',[KINTONE_RECORD_READ_OPERATION,guestSpaceId]) as KintoneHttpTarget;
  const maxPages=limits.maxPages,perPage=limits.perPage,maxRequestBytes=limits.maxRequestBytes,
    maxContractPairs=limits.maxContractPairs;
  const page=bounds.page,values=bounds.values,form=bounds.form;
  return function prepare(input: KintoneManagedInput){
    if(input?.responseBorrow===undefined||input.originalAuthorization===undefined)fail('KintoneManagedBorrowUnavailable');
    let read=checked(call(names[0],[original,input.responseBorrow,page,values,maxContractPairs,perPage]));
    let columns=call('clientProgramKintoneManagedColumns',[read]);
    const http=call('clientProgramKintoneOpenManagedHttpRead',[maxPages,baseCapacity]);
    const requireStatus=(response: Response)=>call('clientProgramKintoneRequireHttpReadStatus',
      [response.statusCode,'KintoneReadHttpRejected']);
    const current=()=>{
      if(call('clientProgramKintoneManagedHttpReadCurrent',[http])!==true)fail('KintoneManagedSequenceClosed');
    };
    const request=(body: string,target: KintoneHttpTarget)=>Object.freeze({method:target.method,path:target.path,body,
      headers:Object.freeze([Object.freeze(['x-http-method-override',target.override!])]),responseHeaders:Object.freeze([])});
    const sequence: Sequence=Object.freeze({
      responseCapacity(bytes: number){
        if(this!==sequence)fail('ForeignKintoneManagedSequence');current();
        // The generic owner has retained and charged the original body before
        // the connector's current phase requests a cumulative quote.
        return call('clientProgramKintoneManagedHttpCapacity',[http,bytes,
          (phase: Kind,width: number,previous: unknown)=>Reflect.apply(
            capacityForResponse,undefined,[read,phase,width,previous])]);
      },
      async read(context: Context){
        if(this!==sequence)fail('ForeignKintoneManagedSequence');
        const observeForm=async(enter: ()=>void)=>{
          context.signal.throwIfAborted();current();
          const supplied=await Reflect.apply(authorizeForm,undefined,[input,context.signal]);
          current();context.signal.throwIfAborted();enter();
          await context.readChild({operation:KINTONE_FORM_READ_OPERATION,prepare(){
            current();return Object.freeze({original:Object.freeze({}),
              originalAuthorization:supplied.originalAuthorization,authorization:supplied.authorization,
              verifyCurrent:supplied.verifyCurrent,
              request:request(checked(call('clientProgramKintoneManagedFormRequest',[read,maxRequestBytes])) as string,formTarget),
              project(response: Response){
                current();requireStatus(response);
                checked(call('clientProgramKintoneManagedRecheckForm',[read,response.body,form]));
              },
            });
          }});
          await context.consumeObservation();
        };
        const consumePage=async(enter: ()=>void)=>{
          current();context.signal.throwIfAborted();enter();
          const rows=await context.readChild({operation:KINTONE_RECORD_READ_OPERATION,prepare(){
            return Object.freeze({original:Object.freeze({}),
              request:request(checked(call('clientProgramKintoneManagedPageRequest',[read,maxRequestBytes])) as string,recordsTarget),
              project(response: Response){
                current();requireStatus(response);
                return checked(call('clientProgramKintoneManagedProjectPage',[read,response.body])) as readonly (readonly unknown[])[];
              },
            });
          }});
          await context.consumeValues(columns as readonly string[],rows);
        };
        const outcome=await call('clientProgramKintoneRunManagedHttpRead',
          [http,observeForm,consumePage,current,()=>call('clientProgramKintoneManagedComplete',[read])===true]) as
          Readonly<{ok: true}> | Readonly<{ok: false; cause: unknown}>;
        if(!outcome.ok)throw outcome.cause;
      },
      retire(){
        if(this!==sequence)fail('ForeignKintoneManagedSequence');
        if(call('clientProgramKintoneRetireManagedHttpRead',[http])===true){
          call('clientProgramKintoneManagedRetire',[read]);read=columns=undefined;
        }
        return true;
      },
    });
    return sequence;
  };
}
