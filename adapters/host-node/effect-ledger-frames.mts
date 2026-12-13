import type {SynchronousRuntimeData} from '../host-common/runtime-result.mjs';
import type {prepareInstalledEffectControlConstruction} from './installed-effect-plan.mjs';

type InstalledConstruction = ReturnType<typeof prepareInstalledEffectControlConstruction>;
type CodecFrames = Partial<Pick<InstalledConstruction, 'ledgerCodec' | 'receiptCodec'>>;
type LedgerMethod<Receiver> = (this: Receiver, ...args: unknown[]) => SynchronousRuntimeData;

function fail(code: string): never {
  throw Object.assign(new Error(code), {code});
}

// Ledger and Receipt codecs keep their genuine parser/writer families. Their
// immutable original wires can refine workspace without supplying admission.
// These are closed installing-code methods, never caller callbacks.
export function bindEffectLedgerCodecs<Control extends object>(original: Control, construction?: CodecFrames): Readonly<Control> {
  if (typeof construction?.ledgerCodec !== 'function') return original;
  const codec = construction.ledgerCodec;
  const control = {...original};
  for (const name of ['admitLedgerEntry', 'issuePreparedLedgerEntry',
    'issueNextLedgerEntry', 'issueRowReceiptTerminalEntry',
    'issueRowReceiptTerminalEntryFromResponse']) {
    const method = (original as Record<string, unknown>)[name];
    if (typeof method !== 'function') fail('EffectLedgerControlRuntimeUnavailable');
    (control as Record<string, unknown>)[name] = (...args: unknown[]) => Reflect.apply(codec, construction,
      [original, method as LedgerMethod<Control>, args, name === 'admitLedgerEntry' ? args[0] as string : undefined,
        args.at(-2) as number, args.at(-1) as number]);
  }
  const receiptCodec = construction.receiptCodec;
  if (typeof receiptCodec === 'function') {
    for (const [name, wireIndex, receiptWire] of [
      ['issueRowOutcomeReceipt', 7, false],
      ['issueRowOutcomeReceiptFromResponse', 5, false],
      ['admitRowOutcomeReceipt', 7, true],
      ['admitRowOutcomeReceiptFromResponse', 5, true],
      ['issueRowReceiptTerminalEntry', 13, true],
      ['issueRowReceiptTerminalEntryFromResponse', 11, true],
    ] as const) {
      const method = (original as Record<string, unknown>)[name];
      if (typeof method !== 'function') fail('EffectLedgerControlRuntimeUnavailable');
      (control as Record<string, unknown>)[name] = (...args: unknown[]) => Reflect.apply(receiptCodec, construction,
        [original, method as LedgerMethod<Control>, args, args[wireIndex] as string,
          args.at(-2) as number, args.at(-1) as number, receiptWire]);
    }
  }
  return Object.freeze(control);
}
