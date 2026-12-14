import type {SQLInputValue, SQLOutputValue} from 'node:sqlite';
import {nodeSqliteConnectionRuntime} from '../host-common/sqlite-transaction.mjs';
import type {SynchronousRuntimeData} from '../host-common/runtime-result.mjs';
import {localSqliteCombinedFormat} from './local-sqlite-format.generated.mjs';

type SqlRow = Record<string, SQLOutputValue>;
type UncheckedRow = Readonly<Record<string, unknown>>;
type BoundStatement<Row extends object = SqlRow> = Readonly<{
  get(...args: SQLInputValue[]): Row | undefined;
  run(...args: SQLInputValue[]): Readonly<{changes: number | bigint}>;
  all(...args: SQLInputValue[]): readonly Row[];
}>;
type TransactionObservation = Readonly<{outcome?: unknown}> | undefined | null;
type Extent = Readonly<{objects: number; bytes: number}>;
type Usage = Extent & Readonly<{ack_revision: number}>;
type CoverageState = Readonly<{complete: 0 | 1; ack_revision: number}>;
type Fail = (code: string, cause?: unknown) => never;
type IsCid = (value: unknown) => value is string;

const recovery = localSqliteCombinedFormat.physicalObjectRecovery;

export function publicationPhysicalRecoveryRequired(prepare: (sql: string) => Pick<BoundStatement, 'get'>, reject: Fail) {
  const state = nodeSqliteConnectionRuntime().clientReadSqlitePublicationRecovery(
    sql => prepare(sql).get()?.user_version);
  if (state < 0) reject('DeliveryAttemptIndexUnavailable');
  return state === 1;
}
type PhysicalTransactions = Readonly<{
  run<Result extends SynchronousRuntimeData>(body: () => Result): Result;
  requireOpen(): void;
  requireComplete(): void;
  retryOriginal(): void;
  settleUnknown(): void;
  readonly unknown: boolean;
  readonly connectionUsable: boolean;
}>;
type PhysicalState = Usage & CoverageState;
type PhysicalOriginal = Readonly<{cid: string; byte_count: number; device: string; inode: string}>;
type PhysicalPreparation = PhysicalOriginal & Readonly<{semantic_cid?: string; durable?: boolean}>;
type PhysicalChange = Readonly<{retire?: undefined; key: string; before: PhysicalOriginal | undefined; after: PhysicalOriginal | undefined; priorRetired: boolean}>;
type PhysicalLifetime = {
  base: PhysicalState;
  objects: number;
  bytes: number;
  changes: Map<string, PhysicalChange>;
  preparations: Map<string, PhysicalPreparation>;
  retiring: Map<string, PhysicalOriginal>;
  sealing: boolean;
  sealed: boolean;
  seal?: Extent & Readonly<{changes: readonly PhysicalChange[]}>;
};
type PhysicalMutation = 'record' | 'remove';
type PreparationMutation = 'stage' | 'finish';

// The caller retains the connection, transaction outcome and close duty.
export function bindPublicationPhysicalObjects({
  prepare, exec, transactions, recovering, maxEntries, maxWireBytes, fail: reject, cid: isCid,
}: Readonly<{
  prepare<Row extends object = SqlRow>(sql: string): BoundStatement<Row>;
  exec(sql: string): void;
  transactions: PhysicalTransactions;
  recovering: boolean;
  maxEntries: number;
  maxWireBytes: number;
  fail: Fail;
  cid: IsCid;
}>) {
  const fail: Fail = reject;
  const cid: IsCid = isCid;
  const {run, requireOpen, requireComplete, retryOriginal, settleUnknown} = transactions;
  let physicalRecoveryRequired = recovering, physicalLifetime: PhysicalLifetime | undefined;
  let priorPhysicalReconciliationAllowed = true;
  let uncertainPhysical: Readonly<{kind: PhysicalMutation; originals: readonly PhysicalOriginal[]}> | undefined;
  let uncertainPhysicalPreparation: Readonly<{kind: PreparationMutation; originals: readonly PhysicalPreparation[]}> | undefined;
  let uncertainPhysicalSeal = false;
  const physicalObject = prepare('SELECT * FROM physical_objects WHERE cid=?');
  const physicalPreparation = prepare<PhysicalPreparation>('SELECT * FROM physical_object_preparations WHERE cid=? AND device=? AND inode=?');
  const insertPhysicalPreparation = prepare('INSERT INTO physical_object_preparations VALUES(?,?,?,?,?)');
  const deletePhysicalPreparation = prepare('DELETE FROM physical_object_preparations WHERE cid=? AND device=? AND inode=?');
  const insertPhysicalObject = prepare('INSERT INTO physical_objects VALUES(?,?,?,?)');
  const deletePhysicalObject = prepare('DELETE FROM physical_objects WHERE cid=?');
  const physicalUsage = prepare<PhysicalState>('SELECT * FROM physical_object_usage WHERE id=1');
  const updatePhysicalUsage = prepare(`UPDATE physical_object_usage SET objects=objects+?,
    bytes=bytes+?,ack_revision=ack_revision+1 WHERE id=1`);
  const storedPhysicalState = () => {
    const row = physicalUsage.get();
    if (!row || ![0,1].includes(row.complete) ||
        ![row.objects,row.bytes,row.ack_revision].every(Number.isSafeInteger) ||
        row.objects<0 || row.objects>maxEntries || row.bytes<0 || row.ack_revision<1 ||
        row.complete===0 && (row.objects!==0 || row.bytes!==0)) {
      fail('DeliveryAttemptIndexUnavailable');
    }
    return Object.freeze({...row});
  };
  const physicalState = () => physicalLifetime === undefined ? storedPhysicalState() :
    Object.freeze({...physicalLifetime.base,objects:physicalLifetime.objects,bytes:physicalLifetime.bytes});
  const physicalOriginal = (row: UncheckedRow | undefined): PhysicalOriginal => {
    if (!row || !cid(row.cid) || !Number.isSafeInteger(row.byte_count) ||
        (row.byte_count as number)<0 || (row.byte_count as number)>maxWireBytes ||
        typeof row.device!=='string' || !/^(0|[1-9][0-9]*)$/u.test(row.device) ||
        typeof row.inode!=='string' || !/^(0|[1-9][0-9]*)$/u.test(row.inode)) {
      fail('InvalidDeliveryAttemptIndex');
    }
    return Object.freeze({cid:row.cid,byte_count:row.byte_count as number,device:row.device,inode:row.inode});
  };
  const preparationOriginal = (row: UncheckedRow): PhysicalPreparation => {
    const physical = physicalOriginal(row);
    if (row.semantic_cid == null) return physical;
    if (!cid(row.semantic_cid)) fail('InvalidDeliveryAttemptIndex');
    return Object.freeze({...physical, semantic_cid:row.semantic_cid});
  };
  const samePreparation = (a: PhysicalPreparation,b: PhysicalPreparation) => samePhysical(a,b) && a.semantic_cid===b.semantic_cid;
  const samePhysical = (a: PhysicalOriginal | undefined,b: PhysicalOriginal | undefined) => a!==undefined && b!==undefined &&
    (['cid','byte_count','device','inode'] as const).every(key=>a[key]===b[key]);
  const sameOptionalPhysical = (a: PhysicalOriginal | undefined,b: PhysicalOriginal | undefined) => a===undefined ? b===undefined : samePhysical(a,b);
  const selectedPhysical = (key: string) => {
    const change=physicalLifetime?.changes.get(key);
    if(change!==undefined)return change.after;
    const row=physicalObject.get(key);return row===undefined?undefined:physicalOriginal(row);
  };
  const preparationKey = (row: PhysicalOriginal) => row.cid+'\0'+row.device+'\0'+row.inode;
  const mutateLifetimePhysical = (kind: PhysicalMutation,originals: readonly PhysicalOriginal[],retainPreparations = false) => {
    requireComplete();
    const updates: (PhysicalChange | Readonly<{retire: string}>)[]=[];let count=0,bytes=0;
    for(const row of originals){
      const current=selectedPhysical(row.cid);
      const retiring=physicalLifetime!.retiring.get(preparationKey(row));
      if(kind==='remove'&&retiring!==undefined&&!samePhysical(current,row)){
        if(!samePhysical(retiring,row))fail('PublicationObjectAccountingMismatch');
        updates.push({retire:preparationKey(row)});count--;bytes-=row.byte_count;continue;
      }
      if(current!==undefined&&!samePhysical(current,row)&&
          !(kind==='record'&&physicalLifetime!.retiring.has(preparationKey(current))))fail('PublicationObjectAccountingMismatch');
      if(kind==='record'?!samePhysical(current,row):current!==undefined){
        count+=kind==='record'?1:-1;bytes+=kind==='record'?row.byte_count:-row.byte_count;
        const previous=physicalLifetime!.changes.get(row.cid);
        const before=previous===undefined?current:previous.before;
        updates.push({key:row.cid,before,after:kind==='record'?row:undefined,
          priorRetired:previous?.priorRetired===true || before!==undefined &&
            (kind==='remove' || !samePhysical(before,row))});
      }
    }
    const objects=physicalLifetime!.objects+count,total=physicalLifetime!.bytes+bytes;
    if(!Number.isSafeInteger(total)||total<0||objects<0||objects>maxEntries)fail('DeliveryAttemptIndexLimit');
    // Generation and quota refusal must precede acceptance of the separate
    // preparation. A stale record cannot consume another pending duty.
    if(kind==='record'&&!retainPreparations){
      const durable=originals.map(row=>physicalLifetime!.preparations.get(preparationKey(row)))
        .filter(row=>row?.durable===true);
      if(durable.length!==0)mutatePhysicalPreparation('finish',durable);
    }
    for(const change of updates){
      if(change.retire!==undefined){physicalLifetime!.retiring.delete(change.retire);continue;}
      // Keep a bounded baseline marker after remove/re-record, even if its
      // DATA happens to equal the opening original (including inode reuse).
      // Such a generation is no longer a closed prior-lifetime allocation.
      if(sameOptionalPhysical(change.before,change.after)&&!change.priorRetired)physicalLifetime!.changes.delete(change.key);
      else physicalLifetime!.changes.set(change.key,Object.freeze(change));
    }
    if(kind==='record'){
      if(!retainPreparations)for(const row of originals)physicalLifetime!.preparations.delete(preparationKey(row));
    }else for(const row of originals)physicalLifetime!.retiring.delete(preparationKey(row));
    physicalLifetime!.objects=objects;physicalLifetime!.bytes=total;
    return physicalState();
  };
  const sealPhysicalLifetime = () => {
    if(physicalLifetime===undefined||physicalLifetime.sealed)return;
    // An unrelated unknown business mutation may close its real database
    // without inventing a clean quota seal. Restart then audits actual files.
    if((transactions.unknown&&!uncertainPhysicalSeal)||!transactions.connectionUsable)return;
    if(physicalLifetime.preparations.size!==0||physicalLifetime.retiring.size!==0)fail('DeliveryAttemptIndexCleanupPending');
    const original=physicalLifetime.seal??=Object.freeze({
      changes:Object.freeze([...physicalLifetime.changes.values()]),
      objects:physicalLifetime.objects,bytes:physicalLifetime.bytes});
    physicalLifetime.sealing=true;
    try{
      run(()=>{
        const persisted=storedPhysicalState();
        const sameBase=persisted.objects===physicalLifetime!.base.objects&&persisted.bytes===physicalLifetime!.base.bytes;
        const sameSealed=persisted.objects===original.objects&&persisted.bytes===original.bytes;
        if(!sameBase&&!(uncertainPhysicalSeal&&sameSealed))fail('PublicationObjectAccountingMismatch');
        for(const change of original.changes){
          const value=physicalObject.get(change.key),current=value===undefined?undefined:physicalOriginal(value);
          if(!sameOptionalPhysical(current,change.before)&&
              !(uncertainPhysicalSeal&&sameOptionalPhysical(current,change.after)))fail('PublicationObjectAccountingMismatch');
          deletePhysicalObject.run(change.key);
          if(change.after!==undefined){const row=change.after;insertPhysicalObject.run(row.cid,row.byte_count,row.device,row.inode);}
        }
        if(prepare(`UPDATE physical_object_usage SET objects=?,bytes=?,ack_revision=ack_revision+1 WHERE id=1 AND complete=1`)
          .run(original.objects,original.bytes).changes!==1)fail('DeliveryAttemptIndexUnavailable');
        exec(recovery.seal);
      });
      physicalLifetime.sealed=true;uncertainPhysicalSeal=false;settleUnknown();
    }catch(error){if((error as TransactionObservation)?.outcome==='unknown')uncertainPhysicalSeal=true;throw error;}
  };
  const mutatePhysical = (kind: PhysicalMutation,values: unknown,retainPreparations = false) => {
    if (!Array.isArray(values) || values.length>maxEntries) fail('DeliveryAttemptIndexLimit');
    const originals=values.map(physicalOriginal);
    if (new Set(originals.map(row=>row.cid)).size!==originals.length) fail('InvalidDeliveryAttemptIndex');
    if(physicalLifetime!==undefined)return mutateLifetimePhysical(kind,originals,retainPreparations);
    const sameOriginals = (prior: readonly PhysicalOriginal[] | undefined) => prior?.length===originals.length &&
      prior!.every((row,index)=>samePhysical(row,originals[index]));
    // Physical cleanup may settle the SAME uncertain installation only
    // after its caller has observed unlink/directory ACK. Other work stays
    // blocked; neither a read nor process exit confirms the lost COMMIT.
    const retry=transactions.unknown && sameOriginals(uncertainPhysical?.originals) &&
      (uncertainPhysical!.kind===kind || uncertainPhysical!.kind==='record' && kind==='remove');
    if (retry) retryOriginal();
    else requireComplete();
    const before=physicalState();
    if (before.complete!==1) fail('DeliveryAttemptIndexUnavailable');
    let objects=0,bytes=0;
    const changes=originals.filter(row=>{
      const retained=physicalObject.get(row.cid);
      if (retained!==undefined && !samePhysical(physicalOriginal(retained),row)) {
        fail('PublicationObjectAccountingMismatch');
      }
      const change=kind==='record'?retained===undefined:retained!==undefined;
      if(change){objects++;bytes+=row.byte_count;}
      return change;
    });
    if (!Number.isSafeInteger(bytes) || kind==='record' &&
        (before.objects+objects>maxEntries || !Number.isSafeInteger(before.bytes+bytes))) {
      fail('DeliveryAttemptIndexLimit');
    }
    const prepared = kind==='record'&&!retainPreparations ? originals.filter(row=>{
      const retained=physicalPreparation.get(row.cid,row.device,row.inode);
      if(retained!==undefined&&!samePhysical(physicalOriginal(retained),row))fail('PublicationObjectAccountingMismatch');
      return retained!==undefined;
    }) : [];
    if (changes.length===0 && prepared.length===0 && !retry) return before;
    // Direct legacy mutations do not retain an opening-generation marker.
    // They cannot later supply the closed-lifetime reconciliation path.
    if(changes.length!==0)priorPhysicalReconciliationAllowed=false;
    try {
      run(()=>{
        for(const row of changes) {
          if(kind==='record') insertPhysicalObject.run(row.cid,row.byte_count,row.device,row.inode);
          else deletePhysicalObject.run(row.cid);
        }
        for(const row of prepared)deletePhysicalPreparation.run(row.cid,row.device,row.inode);
        const sign=kind==='record'?1:-1;
        updatePhysicalUsage.run(sign*objects,sign*bytes);
      });
      if(retry){settleUnknown();uncertainPhysical=undefined;}
      return physicalState();
    } catch(error) {
      if((error as TransactionObservation)?.outcome==='unknown') uncertainPhysical={kind,originals};
      throw error;
    }
  };
  const mutatePhysicalPreparation = (kind: PreparationMutation,values: unknown,durable = false) => {
    if(!Array.isArray(values)||values.length>maxEntries)fail('DeliveryAttemptIndexLimit');
    const originals=values.map(preparationOriginal);
    if(new Set(originals.map(row=>row.cid)).size!==originals.length)fail('InvalidDeliveryAttemptIndex');
    if(physicalLifetime!==undefined){
      for(const row of originals){
        const retained=physicalLifetime.preparations.get(preparationKey(row));
        if(retained!==undefined&&!samePreparation(retained,row))fail('PublicationObjectAccountingMismatch');
      }
      const added=originals.filter(row=>!physicalLifetime!.preparations.has(preparationKey(row))).length;
      if(kind==='stage'&&physicalLifetime.preparations.size+added>maxEntries)fail('DeliveryAttemptIndexLimit');
    }
    const persisted=durable || uncertainPhysicalPreparation!==undefined ||
      originals.some(row=>physicalLifetime?.preparations.get(preparationKey(row))?.durable===true);
    if(physicalLifetime!==undefined&&!persisted){
      requireComplete();
      const changes=originals.filter(row=>{
        const retained=physicalLifetime!.preparations.get(preparationKey(row));
        if(retained!==undefined&&!samePreparation(retained,row))fail('PublicationObjectAccountingMismatch');
        return kind==='stage'?retained===undefined:retained!==undefined;
      });
      if(kind==='stage'&&physicalLifetime.preparations.size+changes.length>maxEntries)fail('DeliveryAttemptIndexLimit');
      for(const row of changes){
        if(kind==='stage')physicalLifetime.preparations.set(preparationKey(row),row);
        else physicalLifetime.preparations.delete(preparationKey(row));
      }
      return;
    }
    const retry=transactions.unknown && uncertainPhysicalPreparation?.originals.length===originals.length &&
      uncertainPhysicalPreparation.originals.every((row,index)=>samePreparation(row,originals[index])) &&
      (uncertainPhysicalPreparation.kind===kind ||
        uncertainPhysicalPreparation.kind==='stage' && kind==='finish');
    if (retry) retryOriginal();
    else requireComplete();
    if(physicalState().complete!==1)fail('DeliveryAttemptIndexUnavailable');
    const changes=originals.filter(row=>{
      const retained=physicalPreparation.get(row.cid,row.device,row.inode);
      if(retained!==undefined&&!samePreparation(preparationOriginal(retained),row))fail('PublicationObjectAccountingMismatch');
      return kind==='stage'?retained===undefined:retained!==undefined;
    });
    if(kind==='stage' && prepare<{n: number}>('SELECT count(*) AS n FROM physical_object_preparations').get()!.n+
        changes.length>maxEntries)fail('DeliveryAttemptIndexLimit');
    if(changes.length===0&&!retry)return;
    try{
      run(()=>{
        for(const row of changes) {
          if(kind==='stage')insertPhysicalPreparation.run(row.cid,row.byte_count,row.device,row.inode,row.semantic_cid??null);
          else deletePhysicalPreparation.run(row.cid,row.device,row.inode);
        }
        // A real write also confirms an idempotent retry after lost COMMIT.
        updatePhysicalUsage.run(0,0);
      });
      if(retry){settleUnknown();uncertainPhysicalPreparation=undefined;}
      if(physicalLifetime!==undefined)for(const row of originals){
        if(kind==='stage')physicalLifetime.preparations.set(preparationKey(row),Object.freeze({...row,durable:true}));
        else physicalLifetime.preparations.delete(preparationKey(row));
      }
    }catch(error){
      if((error as TransactionObservation)?.outcome==='unknown')uncertainPhysicalPreparation={kind,originals};
      throw error;
    }
  };
  return Object.freeze({
    get recoveryRequired() { return physicalRecoveryRequired; },
    get sealing() { return physicalLifetime?.sealing === true; },
    get sealUnknown() { return uncertainPhysicalSeal; },
    inspect: physicalState,
    seal: sealPhysicalLifetime,
    rows: Object.freeze({
      physicalObjectUsage() {requireOpen();return physicalState();},
      physicalObjectRecoveryRequired() {requireOpen();return physicalRecoveryRequired;},
      recoverPhysicalObjects(values: unknown) {
        requireComplete();if(!physicalRecoveryRequired||physicalLifetime!==undefined)fail('DeliveryAttemptIndexAlreadyComplete');
        if(!Array.isArray(values)||values.length>maxEntries)fail('DeliveryAttemptIndexLimit');
        const originals=values.map(physicalOriginal),bytes=originals.reduce((sum,row)=>sum+row.byte_count,0);
        if(!Number.isSafeInteger(bytes)||new Set(originals.map(row=>row.cid)).size!==originals.length)fail('InvalidDeliveryAttemptIndex');
        run(()=>{
          // A physical census updates quota, not the separate preparation's
          // acceptance or cleanup duty. Its original stays until settlement.
          exec('DELETE FROM physical_objects');
          for(const row of originals)insertPhysicalObject.run(row.cid,row.byte_count,row.device,row.inode);
          if(prepare(`UPDATE physical_object_usage SET objects=?,bytes=?,ack_revision=ack_revision+1 WHERE id=1 AND complete=1`)
            .run(originals.length,bytes).changes!==1)fail('DeliveryAttemptIndexUnavailable');
          exec(recovery.seal);
        });
        physicalRecoveryRequired=false;return physicalState();
      },
      beginPhysicalObjectLifetime() {
        requireComplete();if(physicalLifetime!==undefined)return;
        const base=storedPhysicalState();
        if(physicalRecoveryRequired||base.complete!==1)fail('DeliveryAttemptIndexUnavailable');
        const pending=prepare('SELECT * FROM physical_object_preparations LIMIT ?').all(maxEntries+1);
        if(pending.length>maxEntries)fail('DeliveryAttemptIndexLimit');
        const preparations=new Map(pending.map(value=>{
          const row=preparationOriginal(value);
          return [preparationKey(row),Object.freeze({...row,durable:true})];
        }));
        run(()=>exec(recovery.begin));
        physicalLifetime={base,objects:base.objects,bytes:base.bytes,changes:new Map(),preparations,retiring:new Map(),sealing:false,sealed:false};
      },
      retainPhysicalRemoval(value: UncheckedRow) {
        requireComplete();const original=physicalOriginal(value);
        if(physicalLifetime===undefined||!samePhysical(selectedPhysical(original.cid),original))fail('PublicationObjectAccountingMismatch');
        physicalLifetime.retiring.set(preparationKey(original),original);
      },
      physicalObject(cidValue: unknown,{priorLifetime=false}={}) {
        requireComplete();if(!cid(cidValue))fail('InvalidDeliveryAttemptIndex');
        if(priorLifetime){
          if(!priorPhysicalReconciliationAllowed||physicalRecoveryRequired||
              physicalLifetime?.changes.get(cidValue)?.priorRetired===true)return undefined;
          const row=physicalObject.get(cidValue),original=row===undefined?undefined:physicalOriginal(row);
          if(!samePhysical(original,selectedPhysical(cidValue)))return undefined;
          const preparing=physicalLifetime===undefined
            ?prepare('SELECT 1 FROM physical_object_preparations WHERE cid=? LIMIT 1').get(cidValue)!==undefined
            :[...physicalLifetime.preparations.values()].some(value=>value.cid===cidValue);
          return preparing?undefined:original;
        }
        return selectedPhysical(cidValue);
      },
      migratePhysicalObjects(values: unknown) {
        requireOpen();if(physicalState().complete!==0)fail('DeliveryAttemptIndexAlreadyComplete');
        if(!Array.isArray(values)||values.length>maxEntries)fail('DeliveryAttemptIndexLimit');
        const originals=values.map(physicalOriginal),bytes=originals.reduce((sum,row)=>sum+row.byte_count,0);
        if(!Number.isSafeInteger(bytes)||new Set(originals.map(row=>row.cid)).size!==originals.length) {
          fail('InvalidDeliveryAttemptIndex');
        }
        priorPhysicalReconciliationAllowed=false;
        run(()=>{
          for(const row of originals)insertPhysicalObject.run(row.cid,row.byte_count,row.device,row.inode);
          prepare(`UPDATE physical_object_usage SET complete=1,objects=?,bytes=?,
            ack_revision=ack_revision+1 WHERE id=1 AND complete=0`).run(originals.length,bytes);
        });
        return physicalState();
      },
      recordPhysicalObjects(values: unknown,{retainPreparations=false}={}) {return mutatePhysical('record',values,retainPreparations);},
      removePhysicalObjects(values: unknown) {return mutatePhysical('remove',values);},
      stagePhysicalObjects(values: unknown,{durable=false}={}) {return mutatePhysicalPreparation('stage',values,durable);},
      finishPhysicalPreparations(values: unknown) {return mutatePhysicalPreparation('finish',values);},
      pendingPhysicalObject(value: UncheckedRow) {
        requireComplete();const original=physicalOriginal(value);
        const retained=physicalLifetime===undefined
          ? physicalPreparation.get(original.cid,original.device,original.inode)
          : physicalLifetime.preparations.get(preparationKey(original));
        if(retained!==undefined&&!samePhysical(retained,original))fail('PublicationObjectAccountingMismatch');
        return retained===undefined?undefined:preparationOriginal(retained);
      },
      pendingPhysicalObjects() {
        requireComplete();
        if(physicalLifetime!==undefined)return Object.freeze([...physicalLifetime.preparations.values()].map(preparationOriginal));
        const rows=prepare('SELECT * FROM physical_object_preparations LIMIT ?').all(maxEntries+1);
        if(rows.length>maxEntries)fail('DeliveryAttemptIndexLimit');
        return Object.freeze(rows.map(preparationOriginal));
      },
    }),
  });
}
