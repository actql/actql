var $reinterpret_view = new DataView(new ArrayBuffer(8));
function $i64_reinterpret_f64(a) {
  $reinterpret_view.setBigUint64(0, BigInt.asUintN(64, a), false);
  return $reinterpret_view.getFloat64(0, false);
}
function _M0TP35actql5actql20client__wire__policy16CheckpointLimits(param0, param1, param2, param3) {
  this.maxPageItems = param0;
  this.maxCursorLength = param1;
  this.maxReviewBytes = param2;
  this.maxResolveItems = param3;
}
function _M0TP35actql5actql20client__wire__policy14ResourceLimits(param0, param1, param2, param3, param4, param5) {
  this.maxQueryLength = param0;
  this.maxListItems = param1;
  this.maxInspectBytes = param2;
  this.maxPeekFields = param3;
  this.maxPeekRows = param4;
  this.maxPeekBytes = param5;
}
function _M0TP35actql5actql20client__wire__policy17DescriptionLimits(param0, param1, param2) {
  this.maxWireBytes = param0;
  this.maxNodes = param1;
  this.maxDepth = param2;
}
function _M0TP35actql5actql20client__wire__policy16ObservationLimitGiE(param0, param1) {
  this.name = param0;
  this.value = param1;
}
function _M0TP35actql5actql13connector__io8RestAuth(param0, param1) {
  this.name = param0;
  this.prefix = param1;
}
function _M0DTP35actql5actql13connector__io28CredentialHttpAdmissionIssue20UnsupportedOperation() {}
_M0DTP35actql5actql13connector__io28CredentialHttpAdmissionIssue20UnsupportedOperation.prototype.$tag = 0;
function _M0DTP35actql5actql13connector__io28CredentialHttpAdmissionIssue16InvalidOperation() {}
_M0DTP35actql5actql13connector__io28CredentialHttpAdmissionIssue16InvalidOperation.prototype.$tag = 1;
function _M0DTP35actql5actql13connector__io28CredentialHttpAdmissionIssue14RequestHeaders(param0) {
  this._0 = param0;
}
_M0DTP35actql5actql13connector__io28CredentialHttpAdmissionIssue14RequestHeaders.prototype.$tag = 2;
function _M0DTP35actql5actql13connector__io28CredentialHttpAdmissionIssue19ResponseHeaderNames() {}
_M0DTP35actql5actql13connector__io28CredentialHttpAdmissionIssue19ResponseHeaderNames.prototype.$tag = 3;
var _M0DTP35actql5actql13connector__io28CredentialHttpAdmissionIssue19ResponseHeaderNames__ = new _M0DTP35actql5actql13connector__io28CredentialHttpAdmissionIssue19ResponseHeaderNames();
function _M0DTPB6ResultGuRP35actql5actql13connector__io28CredentialHttpAdmissionIssueE3Err(param0) {
  this._0 = param0;
}
_M0DTPB6ResultGuRP35actql5actql13connector__io28CredentialHttpAdmissionIssueE3Err.prototype.$tag = 0;
function _M0DTPB6ResultGuRP35actql5actql13connector__io28CredentialHttpAdmissionIssueE2Ok(param0) {
  this._0 = param0;
}
_M0DTPB6ResultGuRP35actql5actql13connector__io28CredentialHttpAdmissionIssueE2Ok.prototype.$tag = 1;
function _M0TPC16string10StringView(param0, param1, param2) {
  this.str = param0;
  this.start = param1;
  this.end = param2;
}
function _M0TP55actql5actql10connectors3llm4wire24RegisteredSdkRequestWireGRP45actql5actql20client__wire__policy6export9WireValueE(param0, param1, param2, param3, param4, param5, param6, param7, param8, param9, param10, param11, param12) {
  this.field = param0;
  this.optional_field = param1;
  this.item = param2;
  this.text = param3;
  this.boolean = param4;
  this.record = param5;
  this.array = param6;
  this.is_missing = param7;
  this.is_text = param8;
  this.is_boolean = param9;
  this.is_number = param10;
  this.is_string = param11;
  this.number_is = param12;
}
function _M0DTPB6ResultGRP35actql5actql20client__wire__policy19ObservationSettingssE3Err(param0) {
  this._0 = param0;
}
_M0DTPB6ResultGRP35actql5actql20client__wire__policy19ObservationSettingssE3Err.prototype.$tag = 0;
function _M0DTPB6ResultGRP35actql5actql20client__wire__policy19ObservationSettingssE2Ok(param0) {
  this._0 = param0;
}
_M0DTPB6ResultGRP35actql5actql20client__wire__policy19ObservationSettingssE2Ok.prototype.$tag = 1;
function _M0TP45actql5actql20client__wire__policy6export20EffectHttpReadLimits(param0, param1) {
  this.response_read_quantum = param0;
  this.max_reads = param1;
}
function $oob() {
  throw new Error("Index out of bounds");
}
class $PanicError extends Error {}
function $panic(message) {
  throw new $PanicError(message);
}
function _M0TPB13StringBuilder(param0) {
  this.val = param0;
}
var _M0FPB19int__to__string__js = (x, radix) => {
  return x.toString(radix);
};
function _M0TPB4IterGcE(param0, param1) {
  this.f = param0;
  this.size_hint = param1;
}
function _M0TPB4IterGRP35actql5actql20client__wire__policy16ObservationLimitGdEE(param0, param1) {
  this.f = param0;
  this.size_hint = param1;
}
function _M0TPB4IterGRP45actql5actql20client__wire__policy6export9WireValueE(param0, param1) {
  this.f = param0;
  this.size_hint = param1;
}
function _M0TPB4IterGRP35actql5actql20client__wire__policy29SavedEffectApplicationRefusalE(param0, param1) {
  this.f = param0;
  this.size_hint = param1;
}
function $make_array_len_and_init(a, b) {
  const arr = new Array(a);
  arr.fill(b);
  return arr;
}
var _M0FPB13js__index__of = (s, start, end, p) => {
  if (end - start < p.length) return -1;
  if (end === s.length) return s.indexOf(p, start);
  const i = s.substring(start, end).indexOf(p);
  return i < 0 ? i : start + i;
};
var _M0FPB13js__substring = (s, start, end) => start === 0 && end === s.length ? s : s.substring(start, end);
var _M0FPB22js__code__unit__string = (c) => String.fromCharCode(c);
function _M0TPB5ArrayGsE(param0, param1) {
  this.buf = param0;
  this.len = param1;
}
function _M0TPB8MutLocalGiE(param0) {
  this.val = param0;
}
function $compare_int(a, b) {
  return (a >= b) - (a <= b);
}
function _M0DTPC16option6OptionGRP45actql5actql20client__wire__policy6export9WireValueE4None() {}
_M0DTPC16option6OptionGRP45actql5actql20client__wire__policy6export9WireValueE4None.prototype.$tag = 0;
var _M0DTPC16option6OptionGRP45actql5actql20client__wire__policy6export9WireValueE4None__ = new _M0DTPC16option6OptionGRP45actql5actql20client__wire__policy6export9WireValueE4None();
function _M0DTPC16option6OptionGRP45actql5actql20client__wire__policy6export9WireValueE4Some(param0) {
  this._0 = param0;
}
_M0DTPC16option6OptionGRP45actql5actql20client__wire__policy6export9WireValueE4Some.prototype.$tag = 1;
function _M0TPB9ArrayViewGRP35actql5actql20client__wire__policy16ObservationLimitGdEE(param0, param1, param2) {
  this.buf = param0;
  this.start = param1;
  this.end = param2;
}
function _M0TPB9ArrayViewGRP45actql5actql20client__wire__policy6export9WireValueE(param0, param1, param2) {
  this.buf = param0;
  this.start = param1;
  this.end = param2;
}
function _M0TPB9ArrayViewGRP35actql5actql20client__wire__policy29SavedEffectApplicationRefusalE(param0, param1, param2) {
  this.buf = param0;
  this.start = param1;
  this.end = param2;
}
function _M0TPB9ArrayViewGURP45actql5actql20client__wire__policy6export13OwnerIdentityRP45actql5actql20client__wire__policy6export9WireValueEE(param0, param1, param2) {
  this.buf = param0;
  this.start = param1;
  this.end = param2;
}
function _M0TPB9ArrayViewGsE(param0, param1, param2) {
  this.buf = param0;
  this.start = param1;
  this.end = param2;
}
function _M0TPB9ArrayViewGRP35actql5actql20client__wire__policy16ObservationEventE(param0, param1, param2) {
  this.buf = param0;
  this.start = param1;
  this.end = param2;
}
function _M0TPB5ArrayGUssEE(param0, param1) {
  this.buf = param0;
  this.len = param1;
}
function _M0TPB12MutArrayViewGsE(param0, param1, param2) {
  this.buf = param0;
  this.start = param1;
  this.end = param2;
}
var _M0FPC28encoding4utf816encode__utf8__js = (() => {
   const encoder = new TextEncoder();
   return function(src, start, len, bom) {
     const end = start + len;
     const encoded = encoder.encode(src.slice(start, end));
     if (!bom) {
       return encoded;
     }
     const result = new Uint8Array(encoded.length + 3);
     result[0] = 0xEF;
     result[1] = 0xBB;
     result[2] = 0xBF;
     result.set(encoded, 3);
     return result;
   };
 })();
function _M0TPC111sorted__set9SortedSetGsE(param0, param1) {
  this.root = param0;
  this.size = param1;
}
function _M0TPC111sorted__set4NodeGsE(param0, param1, param2, param3) {
  this.value = param0;
  this.left = param1;
  this.right = param2;
  this.height = param3;
}
function _M0DTPC16option6OptionGORPC111sorted__set4NodeGsEE4None() {}
_M0DTPC16option6OptionGORPC111sorted__set4NodeGsEE4None.prototype.$tag = 0;
var _M0DTPC16option6OptionGORPC111sorted__set4NodeGsEE4None__ = new _M0DTPC16option6OptionGORPC111sorted__set4NodeGsEE4None();
function _M0DTPC16option6OptionGORPC111sorted__set4NodeGsEE4Some(param0) {
  this._0 = param0;
}
_M0DTPC16option6OptionGORPC111sorted__set4NodeGsEE4Some.prototype.$tag = 1;
function _M0DTPC16option6OptionGdE4None() {}
_M0DTPC16option6OptionGdE4None.prototype.$tag = 0;
var _M0DTPC16option6OptionGdE4None__ = new _M0DTPC16option6OptionGdE4None();
function _M0DTPC16option6OptionGdE4Some(param0) {
  this._0 = param0;
}
_M0DTPC16option6OptionGdE4Some.prototype.$tag = 1;
function _M0DTP35actql5actql20client__wire__policy17SubmissionHistoryGRP45actql5actql20client__wire__policy6export9WireValueE16SubmittedHistory(param0) {
  this._0 = param0;
}
_M0DTP35actql5actql20client__wire__policy17SubmissionHistoryGRP45actql5actql20client__wire__policy6export9WireValueE16SubmittedHistory.prototype.$tag = 0;
function _M0DTP35actql5actql20client__wire__policy17SubmissionHistoryGRP45actql5actql20client__wire__policy6export9WireValueE12SavedHistory() {}
_M0DTP35actql5actql20client__wire__policy17SubmissionHistoryGRP45actql5actql20client__wire__policy6export9WireValueE12SavedHistory.prototype.$tag = 1;
var _M0DTP35actql5actql20client__wire__policy17SubmissionHistoryGRP45actql5actql20client__wire__policy6export9WireValueE12SavedHistory__ = new _M0DTP35actql5actql20client__wire__policy17SubmissionHistoryGRP45actql5actql20client__wire__policy6export9WireValueE12SavedHistory();
function _M0TP35actql5actql20client__wire__policy13RequestLimits(param0, param1, param2, param3, param4) {
  this.formats = param0;
  this.checkpoints = param1;
  this.resources = param2;
  this.description = param3;
  this.checkpointCandidate = param4;
}
function _M0TP35actql5actql20client__wire__policy16ObservationEvent(param0, param1, param2, param3) {
  this.primaryOnly = param0;
  this.name = param1;
  this.operation = param2;
  this.event = param3;
}
function _M0DTP35actql5actql20client__wire__policy20ObservationAttribute4Text(param0, param1) {
  this._0 = param0;
  this._1 = param1;
}
_M0DTP35actql5actql20client__wire__policy20ObservationAttribute4Text.prototype.$tag = 0;
function _M0DTP35actql5actql20client__wire__policy20ObservationAttribute7Numeric(param0, param1) {
  this._0 = param0;
  this._1 = param1;
}
_M0DTP35actql5actql20client__wire__policy20ObservationAttribute7Numeric.prototype.$tag = 1;
function _M0DTP35actql5actql20client__wire__policy20ObservationAttribute4Flag(param0, param1) {
  this._0 = param0;
  this._1 = param1;
}
_M0DTP35actql5actql20client__wire__policy20ObservationAttribute4Flag.prototype.$tag = 2;
function _M0DTP35actql5actql20client__wire__policy20ObservationAttribute8Borrowed(param0) {
  this._0 = param0;
}
_M0DTP35actql5actql20client__wire__policy20ObservationAttribute8Borrowed.prototype.$tag = 3;
function _M0TPB5ArrayGRP35actql5actql20client__wire__policy20ObservationAttributeE(param0, param1) {
  this.buf = param0;
  this.len = param1;
}
function _M0TPB9ArrayViewGRP35actql5actql20client__wire__policy20ObservationAttributeE(param0, param1, param2) {
  this.buf = param0;
  this.start = param1;
  this.end = param2;
}
function _M0TPB8MutLocalGdE(param0) {
  this.val = param0;
}
function _M0TP35actql5actql20client__wire__policy22ObservationLocalBudget(param0, param1, param2, param3, param4, param5, param6) {
  this.nextSequence = param0;
  this.recordExtent = param1;
  this.fitsRecord = param2;
  this.canQueue = param3;
  this.canRecordInSegment = param4;
  this.canRetainOperation = param5;
  this.canStartSegment = param6;
}
function _M0TP35actql5actql20client__wire__policy19ObservationSettings(param0, param1, param2, param3, param4, param5, param6, param7, param8, param9) {
  this.scope = param0;
  this.revision = param1;
  this.limits = param2;
  this.operations = param3;
  this.correlations = param4;
  this.correlation = param5;
  this.externalTrace = param6;
  this.measurements = param7;
  this.attributeExclusions = param8;
  this.eventLevel = param9;
}
function _M0TP35actql5actql20client__wire__policy16ObservationNames(param0, param1, param2, param3, param4) {
  this.operations = param0;
  this.correlations = param1;
  this.measurements = param2;
  this.default_measurements = param3;
  this.attributes = param4;
}
function _M0TP35actql5actql20client__wire__policy22HostObservationProfile(param0, param1, param2, param3, param4, param5, param6, param7, param8, param9, param10, param11, param12, param13, param14) {
  this.limits = param0;
  this.requiredAttributes = param1;
  this.version = param2;
  this.validCid = param3;
  this.validRunId = param4;
  this.diagnostic = param5;
  this.admitRecord = param6;
  this.localBudget = param7;
  this.project = param8;
  this.availableMeasurements = param9;
  this.maxOperations = param10;
  this.maxCorrelations = param11;
  this.maxMeasurements = param12;
  this.maxAttributes = param13;
  this.select = param14;
}
function _M0TP35actql5actql13connector__io20OriginalHttpDeadline(param0, param1) {
  this.remaining = param0;
  this.keyed = param1;
}
function _M0TP35actql5actql13connector__io18EffectHttpOriginal(param0, param1, param2, param3, param4) {
  this.endpoint = param0;
  this.verb = param1;
  this.secret_path = param2;
  this.body = param3;
  this.headers = param4;
}
function _M0TP35actql5actql24https__server__operation10BodyBudget(param0, param1) {
  this.maximum = param0;
  this.received = param1;
}
function _M0TP35actql5actql24https__server__operation16ResponseProgress(param0, param1) {
  this.budget = param0;
  this.phase = param1;
}
function _M0TP35actql5actql24https__server__operation16ListenerProgress(param0, param1, param2) {
  this.accepting = param0;
  this.listener_closed = param1;
  this.finished = param2;
}
function _M0TPB5ArrayGUsRP45actql5actql20client__wire__policy6export9WireValueEE(param0, param1) {
  this.buf = param0;
  this.len = param1;
}
function _M0TP55actql5actql10connectors3llm4wire17RegisteredRequestGRP45actql5actql20client__wire__policy6export9WireValueE(param0, param1, param2, param3, param4, param5, param6, param7, param8) {
  this.model = param0;
  this.name = param1;
  this.schema = param2;
  this.temperature = param3;
  this.top_p = param4;
  this.tokens = param5;
  this.seed = param6;
  this.system = param7;
  this.user = param8;
}
function _M0DTP45actql5actql20physical__operations7startup18StateRootSelection8Explicit(param0) {
  this._0 = param0;
}
_M0DTP45actql5actql20physical__operations7startup18StateRootSelection8Explicit.prototype.$tag = 0;
function _M0DTP45actql5actql20physical__operations7startup18StateRootSelection4Home() {}
_M0DTP45actql5actql20physical__operations7startup18StateRootSelection4Home.prototype.$tag = 1;
var _M0DTP45actql5actql20physical__operations7startup18StateRootSelection4Home__ = new _M0DTP45actql5actql20physical__operations7startup18StateRootSelection4Home();
function _M0DTP45actql5actql20physical__operations7startup18StateRootSelection7Invalid() {}
_M0DTP45actql5actql20physical__operations7startup18StateRootSelection7Invalid.prototype.$tag = 2;
var _M0DTP45actql5actql20physical__operations7startup18StateRootSelection7Invalid__ = new _M0DTP45actql5actql20physical__operations7startup18StateRootSelection7Invalid();
var _M0FP45actql5actql20client__wire__policy6export20nullable__wire__text = (input, check) => input === null || (typeof input === 'string' && check(input));
var _M0FP45actql5actql20client__wire__policy6export22nullable__wire__number = (input, check) => input === null || (typeof input === 'number' && check(input));
var _M0FP45actql5actql20client__wire__policy6export14negative__zero = value => Object.is(value, -0);
var _M0FP45actql5actql20client__wire__policy6export11wire__field = (value, key) => value[key];
var _M0FP45actql5actql20client__wire__policy6export12wire__number = value => typeof value === 'number' ? value : NaN;
var _M0FP45actql5actql20client__wire__policy6export21optional__wire__field = (value, key) => value?.[key];
var _M0FP45actql5actql20client__wire__policy6export14wire__is__text = value => typeof value === 'string';
var _M0FP45actql5actql20client__wire__policy6export12wire__string = value => typeof value === 'string' ? value : '';
var _M0FP45actql5actql20client__wire__policy6export15wire__undefined = value => value === undefined;
function _M0TP35actql5actql20client__wire__policy11ReplyFieldsGRP45actql5actql20client__wire__policy6export9WireValueE(param0, param1, param2) {
  this.field = param0;
  this.text = param1;
  this.number = param2;
}
function _M0TP35actql5actql20client__wire__policy16SubmissionReaderGRP45actql5actql20client__wire__policy6export9WireValueE(param0, param1, param2, param3, param4, param5, param6, param7, param8, param9) {
  this.read = param0;
  this.reference = param1;
  this.restart = param2;
  this.valid_attempt = param3;
  this.connection = param4;
  this.admission = param5;
  this.held = param6;
  this.check = param7;
  this.valid_outcome = param8;
  this.valid_lookup = param9;
}
var _M0FP45actql5actql20client__wire__policy6export22startup__string__value = (path) => path;
var _M0FP45actql5actql20client__wire__policy6export22absent__startup__value = () => null;
var _M0FP45actql5actql20client__wire__policy6export11wire__equal = (left, right) => left === right;
var _M0FP45actql5actql20client__wire__policy6export11wire__array = value => value;
var _M0FP45actql5actql20client__wire__policy6export19missing__attachment = () => undefined;
var _M0FP45actql5actql20client__wire__policy6export15request__object = value => value !== null && typeof value === 'object' && !Array.isArray(value);
var _M0FP45actql5actql20client__wire__policy6export13wire__boolean = value => typeof value === 'boolean';
var _M0FP45actql5actql20client__wire__policy6export9wire__has = (value, field) => Object.hasOwn(value, field);
var _M0FP45actql5actql20client__wire__policy6export15wire__is__array = value => Array.isArray(value);
var _M0FP45actql5actql20client__wire__policy6export10wire__null = value => value === null;
var _M0FP45actql5actql20client__wire__policy6export18wire__object__keys = value => value !== null && typeof value === 'object' && !Array.isArray(value) ? Object.keys(value) : [];
var _M0FP45actql5actql20client__wire__policy6export10wire__true = value => value === true;
var _M0FP45actql5actql20client__wire__policy6export21request__well__formed = value => value.isWellFormed();
var _M0FP45actql5actql20client__wire__policy6export20cancellation__fields = (run, cancelId, expectedRevision) => ({...run, cancelId, expectedRevision});
function _M0DTP35actql5actql20client__wire__policy12ProgramInput8Document() {}
_M0DTP35actql5actql20client__wire__policy12ProgramInput8Document.prototype.$tag = 0;
var _M0DTP35actql5actql20client__wire__policy12ProgramInput8Document__ = new _M0DTP35actql5actql20client__wire__policy12ProgramInput8Document();
function _M0DTP35actql5actql20client__wire__policy12ProgramInput6Source(param0, param1, param2, param3) {
  this._0 = param0;
  this._1 = param1;
  this._2 = param2;
  this._3 = param3;
}
_M0DTP35actql5actql20client__wire__policy12ProgramInput6Source.prototype.$tag = 1;
function _M0DTP35actql5actql20client__wire__policy12ProgramInput7Invalid() {}
_M0DTP35actql5actql20client__wire__policy12ProgramInput7Invalid.prototype.$tag = 2;
var _M0DTP35actql5actql20client__wire__policy12ProgramInput7Invalid__ = new _M0DTP35actql5actql20client__wire__policy12ProgramInput7Invalid();
function _M0TP35actql5actql20client__wire__policy13RequestExtent(param0, param1, param2) {
  this.bytes = param0;
  this.nodes = param1;
  this.depth = param2;
}
var _M0FP45actql5actql20client__wire__policy6export20wire__run__reference = (value, read) => read(value.namespaceId, value.authorityScopeCid, value.runDefinitionCid);
function _M0TP35actql5actql20client__wire__policy17RunReferenceFacts(param0, param1, param2) {
  this.namespace_id = param0;
  this.authority_scope_cid = param1;
  this.run_definition_cid = param2;
}
function _M0DTP35actql5actql20client__wire__policy7RunRead4View() {}
_M0DTP35actql5actql20client__wire__policy7RunRead4View.prototype.$tag = 0;
var _M0DTP35actql5actql20client__wire__policy7RunRead4View__ = new _M0DTP35actql5actql20client__wire__policy7RunRead4View();
function _M0DTP35actql5actql20client__wire__policy7RunRead6Sample(param0, param1, param2, param3) {
  this._0 = param0;
  this._1 = param1;
  this._2 = param2;
  this._3 = param3;
}
_M0DTP35actql5actql20client__wire__policy7RunRead6Sample.prototype.$tag = 1;
function _M0DTP35actql5actql20client__wire__policy7RunRead13LookupControl(param0, param1) {
  this._0 = param0;
  this._1 = param1;
}
_M0DTP35actql5actql20client__wire__policy7RunRead13LookupControl.prototype.$tag = 2;
function _M0DTP35actql5actql20client__wire__policy7RunRead6Resume(param0, param1, param2, param3, param4) {
  this._0 = param0;
  this._1 = param1;
  this._2 = param2;
  this._3 = param3;
  this._4 = param4;
}
_M0DTP35actql5actql20client__wire__policy7RunRead6Resume.prototype.$tag = 3;
function _M0TP45actql5actql20client__wire__policy6export13OwnerIdentity(param0, param1, param2) {
  this.kind = param0;
  this.scope = param1;
  this.stream = param2;
}
function _M0TPB5ArrayGRP45actql5actql20client__wire__policy6export13OwnerIdentityE(param0, param1) {
  this.buf = param0;
  this.len = param1;
}
function _M0DTP35actql5actql20client__wire__policy13ClientRequest6Submit(param0, param1) {
  this._0 = param0;
  this._1 = param1;
}
_M0DTP35actql5actql20client__wire__policy13ClientRequest6Submit.prototype.$tag = 0;
function _M0DTP35actql5actql20client__wire__policy13ClientRequest6Intent(param0, param1, param2, param3, param4) {
  this._0 = param0;
  this._1 = param1;
  this._2 = param2;
  this._3 = param3;
  this._4 = param4;
}
_M0DTP35actql5actql20client__wire__policy13ClientRequest6Intent.prototype.$tag = 1;
function _M0DTP35actql5actql20client__wire__policy13ClientRequest5Check(param0, param1, param2) {
  this._0 = param0;
  this._1 = param1;
  this._2 = param2;
}
_M0DTP35actql5actql20client__wire__policy13ClientRequest5Check.prototype.$tag = 2;
function _M0DTP35actql5actql20client__wire__policy13ClientRequest4Plan(param0, param1, param2) {
  this._0 = param0;
  this._1 = param1;
  this._2 = param2;
}
_M0DTP35actql5actql20client__wire__policy13ClientRequest4Plan.prototype.$tag = 3;
function _M0DTP35actql5actql20client__wire__policy13ClientRequest11Interactive(param0, param1, param2) {
  this._0 = param0;
  this._1 = param1;
  this._2 = param2;
}
_M0DTP35actql5actql20client__wire__policy13ClientRequest11Interactive.prototype.$tag = 4;
function _M0DTP35actql5actql20client__wire__policy13ClientRequest9RequestId(param0) {
  this._0 = param0;
}
_M0DTP35actql5actql20client__wire__policy13ClientRequest9RequestId.prototype.$tag = 5;
function _M0DTP35actql5actql20client__wire__policy13ClientRequest9Resources(param0, param1, param2) {
  this._0 = param0;
  this._1 = param1;
  this._2 = param2;
}
_M0DTP35actql5actql20client__wire__policy13ClientRequest9Resources.prototype.$tag = 6;
function _M0DTP35actql5actql20client__wire__policy13ClientRequest7Inspect(param0, param1, param2) {
  this._0 = param0;
  this._1 = param1;
  this._2 = param2;
}
_M0DTP35actql5actql20client__wire__policy13ClientRequest7Inspect.prototype.$tag = 7;
function _M0DTP35actql5actql20client__wire__policy13ClientRequest4Peek(param0, param1, param2, param3, param4, param5) {
  this._0 = param0;
  this._1 = param1;
  this._2 = param2;
  this._3 = param3;
  this._4 = param4;
  this._5 = param5;
}
_M0DTP35actql5actql20client__wire__policy13ClientRequest4Peek.prototype.$tag = 8;
function _M0DTP35actql5actql20client__wire__policy13ClientRequest11Checkpoints(param0, param1) {
  this._0 = param0;
  this._1 = param1;
}
_M0DTP35actql5actql20client__wire__policy13ClientRequest11Checkpoints.prototype.$tag = 9;
function _M0DTP35actql5actql20client__wire__policy13ClientRequest6Review(param0, param1) {
  this._0 = param0;
  this._1 = param1;
}
_M0DTP35actql5actql20client__wire__policy13ClientRequest6Review.prototype.$tag = 10;
function _M0DTP35actql5actql20client__wire__policy13ClientRequest7Resolve(param0, param1) {
  this._0 = param0;
  this._1 = param1;
}
_M0DTP35actql5actql20client__wire__policy13ClientRequest7Resolve.prototype.$tag = 11;
function _M0DTP35actql5actql20client__wire__policy13ClientRequest6Cancel(param0) {
  this._0 = param0;
}
_M0DTP35actql5actql20client__wire__policy13ClientRequest6Cancel.prototype.$tag = 12;
function _M0DTP35actql5actql20client__wire__policy13ClientRequest8Delivery(param0, param1) {
  this._0 = param0;
  this._1 = param1;
}
_M0DTP35actql5actql20client__wire__policy13ClientRequest8Delivery.prototype.$tag = 13;
function _M0DTP35actql5actql20client__wire__policy13ClientRequest4Read(param0, param1, param2, param3) {
  this._0 = param0;
  this._1 = param1;
  this._2 = param2;
  this._3 = param3;
}
_M0DTP35actql5actql20client__wire__policy13ClientRequest4Read.prototype.$tag = 14;
var _M0FP45actql5actql20client__wire__policy6export13request__item = (value, index) => value[index];
var _M0FP45actql5actql20client__wire__policy6export13request__text = value => value;
var _M0FP45actql5actql20client__wire__policy6export16request__boolean = value => Boolean(value);
var _M0FP45actql5actql20client__wire__policy6export22request__empty__record = () => ({});
var _M0FP45actql5actql20client__wire__policy6export19request__set__field = (target, name, value) => { target[name] = value; };
var _M0FP45actql5actql20client__wire__policy6export14request__array = items => items;
var _M0FP45actql5actql20client__wire__policy6export17request__is__text = (value, expected) => value === expected;
var _M0FP45actql5actql20client__wire__policy6export20request__is__boolean = (value, expected) => value === Boolean(expected);
var _M0FP45actql5actql20client__wire__policy6export19request__is__number = value => typeof value === 'number';
var _M0FP45actql5actql20client__wire__policy6export19request__number__is = (value, expected) => value === expected;
var _M0FP45actql5actql20client__wire__policy6export20owner__limit__object = (maxEntries, maxWireBytes) => Object.freeze({maxEntries, maxWireBytes});
var _M0FP45actql5actql20client__wire__policy6export24owner__request__defaults = (cursors, maxEntries, maxWireBytes) => ({cursors, maxEntries, maxWireBytes});
var _M0FP45actql5actql20client__wire__policy6export19wire__number__value = value => value;
var _M0FP45actql5actql20client__wire__policy6export20owner__source__array = values => values;
function _M0TPB5ArrayGdE(param0, param1) {
  this.buf = param0;
  this.len = param1;
}
function _M0TPB5ArrayGURP45actql5actql20client__wire__policy6export13OwnerIdentityRP45actql5actql20client__wire__policy6export9WireValueEE(param0, param1) {
  this.buf = param0;
  this.len = param1;
}
var _M0FP45actql5actql20client__wire__policy6export21make__snapshot__check = (ref, owner, snapshot, expected) => ({expected, claim: {version: 'actql-owner-snapshot/0.1', ref, owner, snapshot}});
function _M0TPB5ArrayGRP45actql5actql20client__wire__policy6export9WireValueE(param0, param1) {
  this.buf = param0;
  this.len = param1;
}
var _M0FP45actql5actql20client__wire__policy6export14wire__function = value => typeof value === 'function';
var _M0FP45actql5actql20client__wire__policy6export12named__value = kind => ({kind});
var _M0FP45actql5actql20client__wire__policy6export20snapshot__projection = (snapshot, snapshotProblem) => ({snapshot, snapshotProblem});
function _M0TPB5ArrayGiE(param0, param1) {
  this.buf = param0;
  this.len = param1;
}
function _M0TPB9ArrayViewGiE(param0, param1, param2) {
  this.buf = param0;
  this.start = param1;
  this.end = param2;
}
var _M0FP45actql5actql20client__wire__policy6export18owner__null__value = () => null;
var _M0FP45actql5actql20client__wire__policy6export13history__plan = (history, read, after) => ({history, read, after});
var _M0FP45actql5actql20client__wire__policy6export22owner__history__result = (history, head) => ({history, head});
var _M0FP45actql5actql20client__wire__policy6export20owner__history__page = entries => ({kind: 'page', entries});
var _M0FP45actql5actql20client__wire__policy6export18set__owner__cursor = (page, owner, value) => {page.cursor = {owner, value}};
var _M0FP45actql5actql20client__wire__policy6export9wire__set = (value, key, data) => {value[key] = data};
var _M0FP45actql5actql20client__wire__policy6export12wire__delete = (value, key) => {delete value[key]};
var _M0FP45actql5actql20client__wire__policy6export21observed__owner__view = ownerRef => ({owner:ownerRef.kind, ownerRef, kind:'observed'});
var _M0FP45actql5actql20client__wire__policy6export23observed__owner__vector = owner => ({owner});
var _M0FP45actql5actql20client__wire__policy6export23observed__owner__record = (view, vector) => ({view, vector});
var _M0FP45actql5actql20client__wire__policy6export25unmatched__owner__cursors = indices => indices.map(index => ({index, kind:'unavailable'}));
var _M0FP45actql5actql20client__wire__policy6export11wire__false = value => value === false;
var _M0FP45actql5actql20client__wire__policy6export10wire__text = (value, read, invalid) => typeof value === 'string' ? read(value) : invalid();
var _M0FP45actql5actql20client__wire__policy6export10body__port = (accept, received, readCount) => Object.freeze({accept, received, readCount});
function $i64_trunc_f64(a) {
  if (Number.isNaN(a)) return 0n;
  if (a >= 9223372036854775807) return 9223372036854775807n;
  if (a <= -9223372036854775808) return 9223372036854775808n;
  return BigInt.asUintN(64, BigInt(Math.trunc(a)));
}
function $f64_convert_i64(a) {
  return Number(BigInt.asIntN(64, a));
}
var _M0FP45actql5actql20client__wire__policy6export17exact__body__port = (accept, complete) => Object.freeze({accept, complete});
var _M0FP45actql5actql20client__wire__policy6export17null__wire__value = () => null;
var _M0FP45actql5actql20client__wire__policy6export14listener__port = (accepting, stopAdmission, draining, listenerClosed, recordListenerClosed, finished, finish) =>
  Object.freeze({accepting, stopAdmission, draining, listenerClosed, recordListenerClosed, finished, finish});
var _M0FP45actql5actql20client__wire__policy6export14response__port = (mayReply, start, write, end) => Object.freeze({mayReply, start, write, end});
var _M0FP45actql5actql20client__wire__policy6export25public__http__error__wire = (status, code) => ({status, code});
var _M0FP45actql5actql20client__wire__policy6export20no__http__read__wait = () => null;
function _M0DTP35actql5actql13connector__io20HttpReadWaitBoundary16FollowUpReceived() {}
_M0DTP35actql5actql13connector__io20HttpReadWaitBoundary16FollowUpReceived.prototype.$tag = 0;
var _M0DTP35actql5actql13connector__io20HttpReadWaitBoundary16FollowUpReceived__ = new _M0DTP35actql5actql13connector__io20HttpReadWaitBoundary16FollowUpReceived();
function _M0DTP35actql5actql13connector__io20HttpReadWaitBoundary15ChargedResponse(param0) {
  this._0 = param0;
}
_M0DTP35actql5actql13connector__io20HttpReadWaitBoundary15ChargedResponse.prototype.$tag = 1;
var _M0FP45actql5actql20client__wire__policy6export26response__header__name__at = (names, index) => names[index];
var _M0FP45actql5actql20client__wire__policy6export34response__header__names__validated = (validate, names) => !!validate(names);
var _M0FP45actql5actql20client__wire__policy6export34freeze__effect__http__read__limits = Object.freeze;
var _M0FP45actql5actql20client__wire__policy6export38effect__millisecond__is__safe__integer = Number.isSafeInteger;
var _M0FP45actql5actql20client__wire__policy6export23effect__resolve__secret = (secret, finalize) => Promise.resolve(secret).then(finalize);
function _M0TP45actql5actql20client__wire__policy6export25EffectHttpOriginalBinding(param0, param1) {
  this.credentialReference = param0;
  this.prepareRequest = param1;
}
function _M0TP45actql5actql20client__wire__policy6export25EffectHttpPreparedBinding(param0, param1, param2, param3, param4) {
  this.verb = param0;
  this.remaining = param1;
  this.physical = param2;
  this.assertCurrent = param3;
  this.authorize = param4;
}
function _M0TP35actql5actql20client__wire__policy18CancellationReaderGRP45actql5actql20client__wire__policy6export9WireValueE(param0, param1, param2, param3, param4) {
  this.field = param0;
  this.text = param1;
  this.number = param2;
  this.valid_reference = param3;
  this.valid_outcome = param4;
}
var _M0FP45actql5actql20client__wire__policy6export20rejected__attachment = kind => ({kind});
var _M0FP45actql5actql20client__wire__policy6export20accepted__attachment = admission => ({kind: 'admitted', admission});
var _M0FP092moonbitlang_2fcore_2fbuiltin_2fStringBuilder_24as_24_40moonbitlang_2fcore_2fbuiltin_2eLogger = { method_0: _M0IPB13StringBuilderPB6Logger13write__string, method_1: _M0IP016_24default__implPB6Logger16write__substringGRPB13StringBuilderE, method_2: _M0IPB13StringBuilderPB6Logger11write__view, method_3: _M0IPB13StringBuilderPB6Logger11write__char, method_4: _M0IP016_24default__implPB6Logger28write__string__interpolationGRPB13StringBuilderE, method_5: _M0IP016_24default__implPB6Logger5writeGRPB13StringBuilderE };
var _M0FPB18double__max__value = $i64_reinterpret_f64(9218868437227405311n);
var _M0FPB18double__min__value = $i64_reinterpret_f64(18442240474082181119n);
var _M0MPB4Iter4nextN6constrS325GcE = 0;
var _M0MPB4Iter4nextN6constrS326GcE = 0;
var _M0MPB4Iter4nextN6constrS333GRP35actql5actql20client__wire__policy16ObservationLimitGdEE = 0;
var _M0MPB4Iter4nextN6constrS334GRP35actql5actql20client__wire__policy16ObservationLimitGdEE = 0;
var _M0MPB4Iter4nextN6constrS341GRP45actql5actql20client__wire__policy6export9WireValueE = 0;
var _M0MPB4Iter4nextN6constrS342GRP45actql5actql20client__wire__policy6export9WireValueE = 0;
var _M0MPB4Iter4nextN6constrS357GRP35actql5actql20client__wire__policy29SavedEffectApplicationRefusalE = 0;
var _M0MPB4Iter4nextN6constrS358GRP35actql5actql20client__wire__policy29SavedEffectApplicationRefusalE = 0;
var _M0MPB4Iter4IterN6constrS375GcE = 0;
var _M0MPB4Iter4IterN6constrS381GRP35actql5actql20client__wire__policy16ObservationLimitGdEE = 0;
var _M0MPB4Iter4IterN6constrS387GRP45actql5actql20client__wire__policy6export9WireValueE = 0;
var _M0MPB4Iter4IterN6constrS399GRP35actql5actql20client__wire__policy29SavedEffectApplicationRefusalE = 0;
var _M0FP35actql5actql20client__wire__policy20observation__version = "actql-observation/0.1";
var _M0FP35actql5actql20client__wire__policy36saved__effect__application__refusals = [0, 1, 2, 3, 4, 5, 6, 7, 8, 9];
var _M0FP35actql5actql20client__wire__policy15request__limitsN6recordS1490 = new _M0TP35actql5actql20client__wire__policy16CheckpointLimits(100, 512, 1048576, 16);
var _M0FP35actql5actql20client__wire__policy15request__limitsN6recordS1491 = new _M0TP35actql5actql20client__wire__policy14ResourceLimits(255, 1000, 1048576, 100, 200, 4194304);
var _M0FP35actql5actql20client__wire__policy15request__limitsN6recordS1492 = new _M0TP35actql5actql20client__wire__policy17DescriptionLimits(1048576, 10000, 64);
var _M0FP35actql5actql20client__wire__policy15request__limitsN6recordS1493 = new _M0TP35actql5actql20client__wire__policy17DescriptionLimits(16384, 16384, 64);
var _M0FP35actql5actql20client__wire__policy25host__observation__limitsN6recordS1730 = new _M0TP35actql5actql20client__wire__policy16ObservationLimitGiE("recordBytes", 4096);
var _M0FP35actql5actql20client__wire__policy25host__observation__limitsN6recordS1731 = new _M0TP35actql5actql20client__wire__policy16ObservationLimitGiE("queueRecords", 256);
var _M0FP35actql5actql20client__wire__policy25host__observation__limitsN6recordS1732 = new _M0TP35actql5actql20client__wire__policy16ObservationLimitGiE("queueBytes", 1048576);
var _M0FP35actql5actql20client__wire__policy25host__observation__limitsN6recordS1733 = new _M0TP35actql5actql20client__wire__policy16ObservationLimitGiE("requestRecords", 128);
var _M0FP35actql5actql20client__wire__policy25host__observation__limitsN6recordS1734 = new _M0TP35actql5actql20client__wire__policy16ObservationLimitGiE("runRecords", 2048);
var _M0FP35actql5actql20client__wire__policy25host__observation__limitsN6recordS1735 = new _M0TP35actql5actql20client__wire__policy16ObservationLimitGiE("runBytes", 1048576);
var _M0FP35actql5actql20client__wire__policy25host__observation__limitsN6recordS1736 = new _M0TP35actql5actql20client__wire__policy16ObservationLimitGiE("segmentRecords", 512);
var _M0FP35actql5actql20client__wire__policy25host__observation__limitsN6recordS1737 = new _M0TP35actql5actql20client__wire__policy16ObservationLimitGiE("activeSegments", 64);
var _M0FP35actql5actql20client__wire__policy25host__observation__limitsN6recordS1738 = new _M0TP35actql5actql20client__wire__policy16ObservationLimitGiE("shutdownMs", 1000);
var _M0FP35actql5actql20client__wire__policy25host__observation__limitsN6recordS1739 = new _M0TP35actql5actql20client__wire__policy16ObservationLimitGiE("journalRuns", 1024);
var _M0MP35actql5actql20client__wire__policy12HttpReadView5issueN6constrS1848 = "InvalidClientHostRunPlanView";
var _M0FP35actql5actql13connector__io18rest__bearer__authN6recordS2000 = new _M0TP35actql5actql13connector__io8RestAuth("authorization", "Bearer ");
var _M0FP35actql5actql13connector__io32credential__http__header__countsN6constrS2017 = new _M0DTP35actql5actql13connector__io28CredentialHttpAdmissionIssue14RequestHeaders(0);
var _M0FP35actql5actql13connector__io32credential__http__header__countsN6constrS2018 = new _M0DTPB6ResultGuRP35actql5actql13connector__io28CredentialHttpAdmissionIssueE3Err(_M0FP35actql5actql13connector__io32credential__http__header__countsN6constrS2017);
var _M0FP35actql5actql13connector__io18credential__methodN6constrS2089 = 0;
var _M0FP35actql5actql13connector__io18credential__methodN6constrS2090 = 1;
var _M0FP35actql5actql13connector__io18credential__methodN6constrS2091 = 2;
var _M0FP35actql5actql13connector__io18credential__methodN6constrS2092 = 3;
var _M0FP35actql5actql13connector__io18credential__methodN6constrS2093 = 4;
var _M0FP45actql5actql20physical__operations7startup24compiled__platform__nameN6constrS2382 = "darwin-arm64";
var _M0FP45actql5actql20physical__operations7startup24compiled__platform__nameN6constrS2383 = "linux-x64-gnu";
var _M0MP35actql5actql20client__wire__policy16SubmissionReader16attempt__matchesN6constrS1416GRP45actql5actql20client__wire__policy6export9WireValueE = "submit";
var _M0MP35actql5actql20client__wire__policy16SubmissionReader7attemptN6constrS1428GRP45actql5actql20client__wire__policy6export9WireValueE = "already_satisfied";
var _M0MP35actql5actql20client__wire__policy16SubmissionReader7attemptN6constrS1429GRP45actql5actql20client__wire__policy6export9WireValueE = "preparing";
var _M0MP35actql5actql20client__wire__policy16SubmissionReader7attemptN6constrS1430GRP45actql5actql20client__wire__policy6export9WireValueE = "refused";
var _M0MP35actql5actql20client__wire__policy16SubmissionReader7attemptN6constrS1431GRP45actql5actql20client__wire__policy6export9WireValueE = "authorization";
var _M0MP35actql5actql20client__wire__policy16SubmissionReader14named__attemptN6constrS1457GRP45actql5actql20client__wire__policy6export9WireValueE = "observed";
var _M0MP35actql5actql20client__wire__policy16SubmissionReader14named__attemptN6constrS1458GRP45actql5actql20client__wire__policy6export9WireValueE = "unresolvable";
var _M0FP45actql5actql20physical__operations7startup27node__files__platform__nameN6constrS2385 = "darwin-x64";
var _M0MPC16string10StringView4findN6constrS548 = 0;
var _M0MP35actql5actql20client__wire__policy13RequestLimits15program_2einnerN6recordS1511 = new _M0TPC16string10StringView("\u0000", 0, 1);
var _M0FP35actql5actql20client__wire__policy9wire__cidN6recordS1485 = new _M0TPC16string10StringView("sha256:", 0, 7);
var _M0FP45actql5actql20client__wire__policy6export25registered__request__wire = new _M0TP55actql5actql10connectors3llm4wire24RegisteredSdkRequestWireGRP45actql5actql20client__wire__policy6export9WireValueE(_M0FP45actql5actql20client__wire__policy6export11wire__field, _M0FP45actql5actql20client__wire__policy6export21optional__wire__field, _M0FP45actql5actql20client__wire__policy6export13request__item, _M0FP45actql5actql20client__wire__policy6export13request__text, _M0FP45actql5actql20client__wire__policy6export16request__boolean, _M0FP45actql5actql20client__wire__policy6export15request__record, _M0FP45actql5actql20client__wire__policy6export14request__array, _M0FP45actql5actql20client__wire__policy6export15wire__undefined, _M0FP45actql5actql20client__wire__policy6export17request__is__text, _M0FP45actql5actql20client__wire__policy6export20request__is__boolean, _M0FP45actql5actql20client__wire__policy6export19request__is__number, _M0FP45actql5actql20client__wire__policy6export14wire__is__text, _M0FP45actql5actql20client__wire__policy6export19request__number__is);
var _M0MP35actql5actql20client__wire__policy19ObservationSettings10diagnosticN7_2abindS1608 = "infer";
var _M0MP35actql5actql20client__wire__policy16ObservationNames6selectN6constrS1769 = new _M0DTPB6ResultGRP35actql5actql20client__wire__policy19ObservationSettingssE3Err("UnsupportedObservationCostSource");
var _M0MP35actql5actql20client__wire__policy16ObservationNames6selectN6constrS1770 = new _M0DTPB6ResultGRP35actql5actql20client__wire__policy19ObservationSettingssE3Err("InvalidHostObservationLimit");
var _M0MP35actql5actql20client__wire__policy16ObservationNames6selectN7invalidS1771 = "InvalidHostObservationConfiguration";
var _M0MP35actql5actql20client__wire__policy16ObservationNames6selectN18invalid__selectionS1772 = "InvalidHostObservationSelection";
var _M0MPB4Iter4dropN6constrS959GcE = 0;
var _M0FP35actql5actql20client__wire__policy27client__public__http__errorN5tupleS1875 = { _0: 500, _1: "ClientHostFailure" };
var _M0FP45actql5actql20client__wire__policy6export25client__http__view__issueN6constrS2966 = "InvalidClientRequest";
var _M0FP45actql5actql20client__wire__policy6export26effect__http__read__limitsN6recordS2998 = new _M0TP45actql5actql20client__wire__policy6export20EffectHttpReadLimits(16384, 256);
var _M0FP35actql5actql13connector__io50registered__sdk__credential__wire__position__validN6recordS2044 = new _M0TPC16string10StringView(" ", 0, 1);
var _M0FP35actql5actql13connector__io29credential__exchange__headersN5tupleS2083 = { _0: "accept", _1: "application/json" };
var _M0FP35actql5actql13connector__io29credential__exchange__headersN5tupleS2084 = { _0: "content-type", _1: "application/json" };
var _M0FP35actql5actql13connector__io22effect__http__originalN6recordS2095 = new _M0TPC16string10StringView("https://", 0, 8);
var _M0MP35actql5actql20client__wire__policy18CancellationReader7outcomeN6constrS1902GRP45actql5actql20client__wire__policy6export9WireValueE = "accepted";
var _M0MP35actql5actql20client__wire__policy18CancellationReader7attemptN6constrS1945GRP45actql5actql20client__wire__policy6export9WireValueE = "cancel";
var _M0MP35actql5actql20client__wire__policy18CancellationReader7attemptN6constrS1946GRP45actql5actql20client__wire__policy6export9WireValueE = "cancel";
var _M0MP35actql5actql20client__wire__policy18CancellationReader7attemptN6constrS1947GRP45actql5actql20client__wire__policy6export9WireValueE = "refused";
var _M0MP35actql5actql20client__wire__policy18CancellationReader7attemptN6constrS1948GRP45actql5actql20client__wire__policy6export9WireValueE = "already_satisfied";
var _M0MP35actql5actql20client__wire__policy18CancellationReader7attemptN6constrS1949GRP45actql5actql20client__wire__policy6export9WireValueE = "accepted";
function _M0MPC15array10FixedArray12unsafe__blitGRPB17UnsafeMaybeUninitGRP45actql5actql20client__wire__policy6export9WireValueEE(dst, dst_offset, src, src_offset, len) {
  if (dst === src && dst_offset < src_offset) {
    let _tmp = 0;
    while (true) {
      const i = _tmp;
      if (i < len) {
        const _tmp$2 = dst_offset + i | 0;
        const _tmp$3 = src_offset + i | 0;
        if (_tmp$2 >>> 0 < dst.length) {
          dst[_tmp$2] = _tmp$3 >>> 0 < src.length ? src[_tmp$3] : $oob();
        } else {
          $oob();
        }
        _tmp = i + 1 | 0;
        continue;
      } else {
        return;
      }
    }
  } else {
    let _tmp = len - 1 | 0;
    let _tmp$2 = len > 0;
    while (true) {
      const i = _tmp;
      const _more = _tmp$2;
      if (_more) {
        const _tmp$3 = dst_offset + i | 0;
        const _tmp$4 = src_offset + i | 0;
        if (_tmp$3 >>> 0 < dst.length) {
          dst[_tmp$3] = _tmp$4 >>> 0 < src.length ? src[_tmp$4] : $oob();
        } else {
          $oob();
        }
        _tmp = i - 1 | 0;
        _tmp$2 = i > 0;
        continue;
      } else {
        return;
      }
    }
  }
}
function _M0MPC15array10FixedArray12unsafe__blitGRPB17UnsafeMaybeUninitGiEE(dst, dst_offset, src, src_offset, len) {
  if (dst === src && dst_offset < src_offset) {
    let _tmp = 0;
    while (true) {
      const i = _tmp;
      if (i < len) {
        const _tmp$2 = dst_offset + i | 0;
        const _tmp$3 = src_offset + i | 0;
        if (_tmp$2 >>> 0 < dst.length) {
          dst[_tmp$2] = _tmp$3 >>> 0 < src.length ? src[_tmp$3] : $oob();
        } else {
          $oob();
        }
        _tmp = i + 1 | 0;
        continue;
      } else {
        return;
      }
    }
  } else {
    let _tmp = len - 1 | 0;
    let _tmp$2 = len > 0;
    while (true) {
      const i = _tmp;
      const _more = _tmp$2;
      if (_more) {
        const _tmp$3 = dst_offset + i | 0;
        const _tmp$4 = src_offset + i | 0;
        if (_tmp$3 >>> 0 < dst.length) {
          dst[_tmp$3] = _tmp$4 >>> 0 < src.length ? src[_tmp$4] : $oob();
        } else {
          $oob();
        }
        _tmp = i - 1 | 0;
        _tmp$2 = i > 0;
        continue;
      } else {
        return;
      }
    }
  }
}
function _M0MPC15array10FixedArray12unsafe__blitGRPB17UnsafeMaybeUninitGsEE(dst, dst_offset, src, src_offset, len) {
  if (dst === src && dst_offset < src_offset) {
    let _tmp = 0;
    while (true) {
      const i = _tmp;
      if (i < len) {
        const _tmp$2 = dst_offset + i | 0;
        const _tmp$3 = src_offset + i | 0;
        if (_tmp$2 >>> 0 < dst.length) {
          dst[_tmp$2] = _tmp$3 >>> 0 < src.length ? src[_tmp$3] : $oob();
        } else {
          $oob();
        }
        _tmp = i + 1 | 0;
        continue;
      } else {
        return;
      }
    }
  } else {
    let _tmp = len - 1 | 0;
    let _tmp$2 = len > 0;
    while (true) {
      const i = _tmp;
      const _more = _tmp$2;
      if (_more) {
        const _tmp$3 = dst_offset + i | 0;
        const _tmp$4 = src_offset + i | 0;
        if (_tmp$3 >>> 0 < dst.length) {
          dst[_tmp$3] = _tmp$4 >>> 0 < src.length ? src[_tmp$4] : $oob();
        } else {
          $oob();
        }
        _tmp = i - 1 | 0;
        _tmp$2 = i > 0;
        continue;
      } else {
        return;
      }
    }
  }
}
function _M0MPC15array10FixedArray12unsafe__blitGRPB17UnsafeMaybeUninitGdEE(dst, dst_offset, src, src_offset, len) {
  if (dst === src && dst_offset < src_offset) {
    let _tmp = 0;
    while (true) {
      const i = _tmp;
      if (i < len) {
        const _tmp$2 = dst_offset + i | 0;
        const _tmp$3 = src_offset + i | 0;
        if (_tmp$2 >>> 0 < dst.length) {
          dst[_tmp$2] = _tmp$3 >>> 0 < src.length ? src[_tmp$3] : $oob();
        } else {
          $oob();
        }
        _tmp = i + 1 | 0;
        continue;
      } else {
        return;
      }
    }
  } else {
    let _tmp = len - 1 | 0;
    let _tmp$2 = len > 0;
    while (true) {
      const i = _tmp;
      const _more = _tmp$2;
      if (_more) {
        const _tmp$3 = dst_offset + i | 0;
        const _tmp$4 = src_offset + i | 0;
        if (_tmp$3 >>> 0 < dst.length) {
          dst[_tmp$3] = _tmp$4 >>> 0 < src.length ? src[_tmp$4] : $oob();
        } else {
          $oob();
        }
        _tmp = i - 1 | 0;
        _tmp$2 = i > 0;
        continue;
      } else {
        return;
      }
    }
  }
}
function _M0MPB18UninitializedArray12unsafe__blitGUsRP45actql5actql20client__wire__policy6export9WireValueEE(dst, dst_offset, src, src_offset, len) {
  _M0MPC15array10FixedArray12unsafe__blitGRPB17UnsafeMaybeUninitGsEE(dst, dst_offset, src, src_offset, len);
}
function _M0MPB18UninitializedArray12unsafe__blitGRP45actql5actql20client__wire__policy6export9WireValueE(dst, dst_offset, src, src_offset, len) {
  _M0MPC15array10FixedArray12unsafe__blitGRPB17UnsafeMaybeUninitGRP45actql5actql20client__wire__policy6export9WireValueEE(dst, dst_offset, src, src_offset, len);
}
function _M0MPB18UninitializedArray12unsafe__blitGiE(dst, dst_offset, src, src_offset, len) {
  _M0MPC15array10FixedArray12unsafe__blitGRPB17UnsafeMaybeUninitGiEE(dst, dst_offset, src, src_offset, len);
}
function _M0MPB18UninitializedArray12unsafe__blitGdE(dst, dst_offset, src, src_offset, len) {
  _M0MPC15array10FixedArray12unsafe__blitGRPB17UnsafeMaybeUninitGdEE(dst, dst_offset, src, src_offset, len);
}
function _M0MPB18UninitializedArray23unsafe__make__and__blitGUsRP45actql5actql20client__wire__policy6export9WireValueEE(src, allocate_len, src_offset, dst_offset, blit_len) {
  const dst = new Array(allocate_len);
  _M0MPB18UninitializedArray12unsafe__blitGUsRP45actql5actql20client__wire__policy6export9WireValueEE(dst, dst_offset, src, src_offset, blit_len);
  return dst;
}
function _M0MPB18UninitializedArray23unsafe__make__and__blitGRP45actql5actql20client__wire__policy6export9WireValueE(src, allocate_len, src_offset, dst_offset, blit_len) {
  const dst = new Array(allocate_len);
  _M0MPB18UninitializedArray12unsafe__blitGRP45actql5actql20client__wire__policy6export9WireValueE(dst, dst_offset, src, src_offset, blit_len);
  return dst;
}
function _M0MPB18UninitializedArray23unsafe__make__and__blitGiE(src, allocate_len, src_offset, dst_offset, blit_len) {
  const dst = new Array(allocate_len);
  _M0MPB18UninitializedArray12unsafe__blitGiE(dst, dst_offset, src, src_offset, blit_len);
  return dst;
}
function _M0MPB18UninitializedArray23unsafe__make__and__blitGdE(src, allocate_len, src_offset, dst_offset, blit_len) {
  const dst = new Array(allocate_len);
  _M0MPB18UninitializedArray12unsafe__blitGdE(dst, dst_offset, src, src_offset, blit_len);
  return dst;
}
function _M0MPB13StringBuilder13write__objectGiE(self, obj) {
  _M0IP016_24default__implPB4Show6outputGiE(obj, { self: self, method_table: _M0FP092moonbitlang_2fcore_2fbuiltin_2fStringBuilder_24as_24_40moonbitlang_2fcore_2fbuiltin_2eLogger });
}
function _M0MPB18UninitializedArray23make__and__blit_2einnerGUsRP45actql5actql20client__wire__policy6export9WireValueEE(src, allocate_len, len, src_offset, dst_offset) {
  let _tmp;
  if (allocate_len >= 0) {
    let _tmp$2;
    if (len >= 0) {
      let _tmp$3;
      const _p = src.length;
      if (src_offset >= 0 && src_offset <= (_p - len | 0)) {
        _tmp$3 = dst_offset >= 0 && dst_offset <= (allocate_len - len | 0);
      } else {
        _tmp$3 = false;
      }
      _tmp$2 = _tmp$3;
    } else {
      _tmp$2 = false;
    }
    _tmp = _tmp$2;
  } else {
    _tmp = false;
  }
  if (_tmp) {
    return _M0MPB18UninitializedArray23unsafe__make__and__blitGUsRP45actql5actql20client__wire__policy6export9WireValueEE(src, allocate_len, src_offset, dst_offset, len);
  } else {
    const _string_builder = _M0MPB13StringBuilder21StringBuilder_2einner(8);
    const _p = "bounds check failed: allocate_len = ";
    _string_builder.val = `${_string_builder.val}${_p}`;
    _M0MPB13StringBuilder13write__objectGiE(_string_builder, allocate_len);
    const _p$2 = ", src_offset = ";
    _string_builder.val = `${_string_builder.val}${_p$2}`;
    _M0MPB13StringBuilder13write__objectGiE(_string_builder, src_offset);
    const _p$3 = ", dst_offset = ";
    _string_builder.val = `${_string_builder.val}${_p$3}`;
    _M0MPB13StringBuilder13write__objectGiE(_string_builder, dst_offset);
    const _p$4 = ", len = ";
    _string_builder.val = `${_string_builder.val}${_p$4}`;
    _M0MPB13StringBuilder13write__objectGiE(_string_builder, len);
    const _p$5 = ", src.length = ";
    _string_builder.val = `${_string_builder.val}${_p$5}`;
    _M0MPB13StringBuilder13write__objectGiE(_string_builder, src.length);
    return $panic(_string_builder.val);
  }
}
function _M0MPB18UninitializedArray23make__and__blit_2einnerGRP45actql5actql20client__wire__policy6export9WireValueE(src, allocate_len, len, src_offset, dst_offset) {
  let _tmp;
  if (allocate_len >= 0) {
    let _tmp$2;
    if (len >= 0) {
      let _tmp$3;
      const _p = src.length;
      if (src_offset >= 0 && src_offset <= (_p - len | 0)) {
        _tmp$3 = dst_offset >= 0 && dst_offset <= (allocate_len - len | 0);
      } else {
        _tmp$3 = false;
      }
      _tmp$2 = _tmp$3;
    } else {
      _tmp$2 = false;
    }
    _tmp = _tmp$2;
  } else {
    _tmp = false;
  }
  if (_tmp) {
    return _M0MPB18UninitializedArray23unsafe__make__and__blitGRP45actql5actql20client__wire__policy6export9WireValueE(src, allocate_len, src_offset, dst_offset, len);
  } else {
    const _string_builder = _M0MPB13StringBuilder21StringBuilder_2einner(8);
    const _p = "bounds check failed: allocate_len = ";
    _string_builder.val = `${_string_builder.val}${_p}`;
    _M0MPB13StringBuilder13write__objectGiE(_string_builder, allocate_len);
    const _p$2 = ", src_offset = ";
    _string_builder.val = `${_string_builder.val}${_p$2}`;
    _M0MPB13StringBuilder13write__objectGiE(_string_builder, src_offset);
    const _p$3 = ", dst_offset = ";
    _string_builder.val = `${_string_builder.val}${_p$3}`;
    _M0MPB13StringBuilder13write__objectGiE(_string_builder, dst_offset);
    const _p$4 = ", len = ";
    _string_builder.val = `${_string_builder.val}${_p$4}`;
    _M0MPB13StringBuilder13write__objectGiE(_string_builder, len);
    const _p$5 = ", src.length = ";
    _string_builder.val = `${_string_builder.val}${_p$5}`;
    _M0MPB13StringBuilder13write__objectGiE(_string_builder, src.length);
    return $panic(_string_builder.val);
  }
}
function _M0MPB18UninitializedArray23make__and__blit_2einnerGiE(src, allocate_len, len, src_offset, dst_offset) {
  let _tmp;
  if (allocate_len >= 0) {
    let _tmp$2;
    if (len >= 0) {
      let _tmp$3;
      const _p = src.length;
      if (src_offset >= 0 && src_offset <= (_p - len | 0)) {
        _tmp$3 = dst_offset >= 0 && dst_offset <= (allocate_len - len | 0);
      } else {
        _tmp$3 = false;
      }
      _tmp$2 = _tmp$3;
    } else {
      _tmp$2 = false;
    }
    _tmp = _tmp$2;
  } else {
    _tmp = false;
  }
  if (_tmp) {
    return _M0MPB18UninitializedArray23unsafe__make__and__blitGiE(src, allocate_len, src_offset, dst_offset, len);
  } else {
    const _string_builder = _M0MPB13StringBuilder21StringBuilder_2einner(8);
    const _p = "bounds check failed: allocate_len = ";
    _string_builder.val = `${_string_builder.val}${_p}`;
    _M0MPB13StringBuilder13write__objectGiE(_string_builder, allocate_len);
    const _p$2 = ", src_offset = ";
    _string_builder.val = `${_string_builder.val}${_p$2}`;
    _M0MPB13StringBuilder13write__objectGiE(_string_builder, src_offset);
    const _p$3 = ", dst_offset = ";
    _string_builder.val = `${_string_builder.val}${_p$3}`;
    _M0MPB13StringBuilder13write__objectGiE(_string_builder, dst_offset);
    const _p$4 = ", len = ";
    _string_builder.val = `${_string_builder.val}${_p$4}`;
    _M0MPB13StringBuilder13write__objectGiE(_string_builder, len);
    const _p$5 = ", src.length = ";
    _string_builder.val = `${_string_builder.val}${_p$5}`;
    _M0MPB13StringBuilder13write__objectGiE(_string_builder, src.length);
    return $panic(_string_builder.val);
  }
}
function _M0MPB18UninitializedArray23make__and__blit_2einnerGdE(src, allocate_len, len, src_offset, dst_offset) {
  let _tmp;
  if (allocate_len >= 0) {
    let _tmp$2;
    if (len >= 0) {
      let _tmp$3;
      const _p = src.length;
      if (src_offset >= 0 && src_offset <= (_p - len | 0)) {
        _tmp$3 = dst_offset >= 0 && dst_offset <= (allocate_len - len | 0);
      } else {
        _tmp$3 = false;
      }
      _tmp$2 = _tmp$3;
    } else {
      _tmp$2 = false;
    }
    _tmp = _tmp$2;
  } else {
    _tmp = false;
  }
  if (_tmp) {
    return _M0MPB18UninitializedArray23unsafe__make__and__blitGdE(src, allocate_len, src_offset, dst_offset, len);
  } else {
    const _string_builder = _M0MPB13StringBuilder21StringBuilder_2einner(8);
    const _p = "bounds check failed: allocate_len = ";
    _string_builder.val = `${_string_builder.val}${_p}`;
    _M0MPB13StringBuilder13write__objectGiE(_string_builder, allocate_len);
    const _p$2 = ", src_offset = ";
    _string_builder.val = `${_string_builder.val}${_p$2}`;
    _M0MPB13StringBuilder13write__objectGiE(_string_builder, src_offset);
    const _p$3 = ", dst_offset = ";
    _string_builder.val = `${_string_builder.val}${_p$3}`;
    _M0MPB13StringBuilder13write__objectGiE(_string_builder, dst_offset);
    const _p$4 = ", len = ";
    _string_builder.val = `${_string_builder.val}${_p$4}`;
    _M0MPB13StringBuilder13write__objectGiE(_string_builder, len);
    const _p$5 = ", src.length = ";
    _string_builder.val = `${_string_builder.val}${_p$5}`;
    _M0MPB13StringBuilder13write__objectGiE(_string_builder, src.length);
    return $panic(_string_builder.val);
  }
}
function _M0MPB13StringBuilder21StringBuilder_2einner(capacity) {
  return capacity >= 0 ? new _M0TPB13StringBuilder("") : $panic("capacity must be non-negative");
}
function _M0IPB13StringBuilderPB6Logger11write__char(self, ch) {
  self.val = `${self.val}${String.fromCodePoint(ch)}`;
}
function _M0IPB13StringBuilderPB6Logger13write__string(self, str) {
  self.val = `${self.val}${str}`;
}
function _M0FPB32code__point__of__surrogate__pair(leading, trailing) {
  return (((Math.imul(leading - 55296 | 0, 1024) | 0) + trailing | 0) - 56320 | 0) + 65536 | 0;
}
function _M0IP016_24default__implPB2Eq10not__equalGORPC111sorted__set4NodeGsEE(x, y) {
  return !_M0IPC16option6OptionPB2Eq5equalGRPC111sorted__set4NodeGsEE(x, y);
}
function _M0IP016_24default__implPB2Eq10not__equalGRP35actql5actql20client__wire__policy17RunReferenceFactsE(x, y) {
  return !(x.namespace_id === y.namespace_id && x.authority_scope_cid === y.authority_scope_cid && x.run_definition_cid === y.run_definition_cid);
}
function _M0IP016_24default__implPB2Eq10not__equalGOsE(x, y) {
  return !_M0IPC16option6OptionPB2Eq5equalGsE(x, y);
}
function _M0IP016_24default__implPB7Compare2ltGsE(x, y) {
  return _M0IPC16string6StringPB7Compare7compare(x, y) < 0;
}
function _M0IP016_24default__implPB7Compare2gtGsE(x, y) {
  return _M0IPC16string6StringPB7Compare7compare(x, y) > 0;
}
function _M0IP016_24default__implPB7Compare2geGsE(x, y) {
  return _M0IPC16string6StringPB7Compare7compare(x, y) >= 0;
}
function _M0IP016_24default__implPB6Logger28write__string__interpolationGRPB13StringBuilderE(self, show) {
  show.method_table.method_0(show.self, { self: self, method_table: _M0FP092moonbitlang_2fcore_2fbuiltin_2fStringBuilder_24as_24_40moonbitlang_2fcore_2fbuiltin_2eLogger });
}
function _M0IP016_24default__implPB6Logger5writeGRPB13StringBuilderE(self, show) {
  show.method_table.method_0(show.self, { self: self, method_table: _M0FP092moonbitlang_2fcore_2fbuiltin_2fStringBuilder_24as_24_40moonbitlang_2fcore_2fbuiltin_2eLogger });
}
function _M0MPC16string6String21clamped__view_2einner(self, start, end) {
  const len = self.length;
  let lo;
  if (start <= 0) {
    lo = 0;
  } else {
    if (start >= len) {
      lo = len;
    } else {
      let _tmp;
      const _p = self.charCodeAt(start);
      if (_p >= 56320 && _p <= 57343) {
        const _p$2 = self.charCodeAt(start - 1 | 0);
        _tmp = _p$2 >= 55296 && _p$2 <= 56319;
      } else {
        _tmp = false;
      }
      if (_tmp) {
        lo = start + 1 | 0;
      } else {
        lo = start;
      }
    }
  }
  let hi;
  if (end === undefined) {
    hi = len;
  } else {
    const _Some = end;
    const _e = _Some;
    if (_e <= 0) {
      hi = 0;
    } else {
      if (_e >= len) {
        hi = len;
      } else {
        let _tmp;
        const _p = self.charCodeAt(_e);
        if (_p >= 56320 && _p <= 57343) {
          const _p$2 = self.charCodeAt(_e - 1 | 0);
          _tmp = _p$2 >= 55296 && _p$2 <= 56319;
        } else {
          _tmp = false;
        }
        if (_tmp) {
          hi = _e - 1 | 0;
        } else {
          hi = _e;
        }
      }
    }
  }
  return lo >= hi ? new _M0TPC16string10StringView(self, lo, lo) : new _M0TPC16string10StringView(self, lo, hi);
}
function _M0IP016_24default__implPB6Logger16write__substringGRPB13StringBuilderE(self, value, start, len) {
  _M0IPB13StringBuilderPB6Logger11write__view(self, _M0MPC16string6String21clamped__view_2einner(value, start, start + len | 0));
}
function _M0IP016_24default__implPB4Show6outputGiE(self, logger) {
  logger.method_table.method_0(logger.self, _M0IPC13int3IntPB4Show10to__string(self));
}
function _M0MPB4Iter4nextGcE(self) {
  const _func = self.f;
  const result = _func();
  const _bind = self.size_hint;
  if (result === -1) {
    self.size_hint = _M0MPB4Iter4nextN6constrS326GcE;
  } else {
    if (_bind === undefined) {
    } else {
      const _Some = _bind;
      const _n = _Some;
      self.size_hint = _n > 0 ? _n - 1 | 0 : _M0MPB4Iter4nextN6constrS325GcE;
    }
  }
  return result;
}
function _M0MPB4Iter4nextGRP35actql5actql20client__wire__policy16ObservationLimitGdEE(self) {
  const _func = self.f;
  const result = _func();
  const _bind = self.size_hint;
  if (result === undefined) {
    self.size_hint = _M0MPB4Iter4nextN6constrS334GRP35actql5actql20client__wire__policy16ObservationLimitGdEE;
  } else {
    if (_bind === undefined) {
    } else {
      const _Some = _bind;
      const _n = _Some;
      self.size_hint = _n > 0 ? _n - 1 | 0 : _M0MPB4Iter4nextN6constrS333GRP35actql5actql20client__wire__policy16ObservationLimitGdEE;
    }
  }
  return result;
}
function _M0MPB4Iter4nextGRP45actql5actql20client__wire__policy6export9WireValueE(self) {
  const _func = self.f;
  const result = _func();
  const _bind = self.size_hint;
  if (result.$tag === 1) {
    if (_bind === undefined) {
    } else {
      const _Some = _bind;
      const _n = _Some;
      self.size_hint = _n > 0 ? _n - 1 | 0 : _M0MPB4Iter4nextN6constrS341GRP45actql5actql20client__wire__policy6export9WireValueE;
    }
  } else {
    self.size_hint = _M0MPB4Iter4nextN6constrS342GRP45actql5actql20client__wire__policy6export9WireValueE;
  }
  return result;
}
function _M0MPB4Iter4nextGRP35actql5actql20client__wire__policy29SavedEffectApplicationRefusalE(self) {
  const _func = self.f;
  const result = _func();
  const _bind = self.size_hint;
  if (result === undefined) {
    self.size_hint = _M0MPB4Iter4nextN6constrS358GRP35actql5actql20client__wire__policy29SavedEffectApplicationRefusalE;
  } else {
    if (_bind === undefined) {
    } else {
      const _Some = _bind;
      const _n = _Some;
      self.size_hint = _n > 0 ? _n - 1 | 0 : _M0MPB4Iter4nextN6constrS357GRP35actql5actql20client__wire__policy29SavedEffectApplicationRefusalE;
    }
  }
  return result;
}
function _M0MPC13int3Int18to__string_2einner(self, radix) {
  return _M0FPB19int__to__string__js(self, radix);
}
function _M0MPB4Iter4IterGcE(f, size_hint) {
  let size_hint$2;
  if (size_hint === undefined) {
    size_hint$2 = undefined;
  } else {
    const _Some = size_hint;
    const _n = _Some;
    size_hint$2 = _n > 0 ? _n : _M0MPB4Iter4IterN6constrS375GcE;
  }
  return new _M0TPB4IterGcE(f, size_hint$2);
}
function _M0MPB4Iter4IterGRP35actql5actql20client__wire__policy16ObservationLimitGdEE(f, size_hint) {
  let size_hint$2;
  if (size_hint === undefined) {
    size_hint$2 = undefined;
  } else {
    const _Some = size_hint;
    const _n = _Some;
    size_hint$2 = _n > 0 ? _n : _M0MPB4Iter4IterN6constrS381GRP35actql5actql20client__wire__policy16ObservationLimitGdEE;
  }
  return new _M0TPB4IterGRP35actql5actql20client__wire__policy16ObservationLimitGdEE(f, size_hint$2);
}
function _M0MPB4Iter4IterGRP45actql5actql20client__wire__policy6export9WireValueE(f, size_hint) {
  let size_hint$2;
  if (size_hint === undefined) {
    size_hint$2 = undefined;
  } else {
    const _Some = size_hint;
    const _n = _Some;
    size_hint$2 = _n > 0 ? _n : _M0MPB4Iter4IterN6constrS387GRP45actql5actql20client__wire__policy6export9WireValueE;
  }
  return new _M0TPB4IterGRP45actql5actql20client__wire__policy6export9WireValueE(f, size_hint$2);
}
function _M0MPB4Iter4IterGRP35actql5actql20client__wire__policy29SavedEffectApplicationRefusalE(f, size_hint) {
  let size_hint$2;
  if (size_hint === undefined) {
    size_hint$2 = undefined;
  } else {
    const _Some = size_hint;
    const _n = _Some;
    size_hint$2 = _n > 0 ? _n : _M0MPB4Iter4IterN6constrS399GRP35actql5actql20client__wire__policy29SavedEffectApplicationRefusalE;
  }
  return new _M0TPB4IterGRP35actql5actql20client__wire__policy29SavedEffectApplicationRefusalE(f, size_hint$2);
}
function _M0MPC16string10StringView9to__owned(self) {
  return self.str.substring(self.start, self.end);
}
function _M0MPC16string6String20unsafe__range__equal(self, start, other, other_start, len) {
  let _tmp = 0;
  while (true) {
    const i = _tmp;
    if (i < len) {
      if (self.charCodeAt(start + i | 0) === other.charCodeAt(other_start + i | 0)) {
      } else {
        return false;
      }
      _tmp = i + 1 | 0;
      continue;
    } else {
      break;
    }
  }
  return true;
}
function _M0IPB13StringBuilderPB6Logger11write__view(self, str) {
  self.val = `${self.val}${_M0MPC16string10StringView9to__owned(str)}`;
}
function _M0FPB19kmp__failure__table(pattern) {
  const m = pattern.end - pattern.start | 0;
  const table = $make_array_len_and_init(m, 0);
  let k = 0;
  let _tmp = 1;
  while (true) {
    const i = _tmp;
    if (i < m) {
      const c = pattern.str.charCodeAt(pattern.start + i | 0);
      while (true) {
        if (k > 0 && c !== pattern.str.charCodeAt(pattern.start + k | 0)) {
          const _tmp$2 = k - 1 | 0;
          k = _tmp$2 >>> 0 < table.length ? table[_tmp$2] : $oob();
          continue;
        } else {
          break;
        }
      }
      if (c === pattern.str.charCodeAt(pattern.start + k | 0)) {
        k = k + 1 | 0;
      }
      if (i >>> 0 < table.length) {
        table[i] = k;
      } else {
        $oob();
      }
      _tmp = i + 1 | 0;
      continue;
    } else {
      break;
    }
  }
  return table;
}
function _M0FPB24find__pattern__kmp__from(target, pattern, start) {
  const n = target.end - target.start | 0;
  const m = pattern.end - pattern.start | 0;
  const table = _M0FPB19kmp__failure__table(pattern);
  let k = 0;
  let _tmp = start;
  while (true) {
    const i = _tmp;
    if (i < n) {
      const c = target.str.charCodeAt(target.start + i | 0);
      while (true) {
        if (k > 0 && c !== pattern.str.charCodeAt(pattern.start + k | 0)) {
          const _tmp$2 = k - 1 | 0;
          k = _tmp$2 >>> 0 < table.length ? table[_tmp$2] : $oob();
          continue;
        } else {
          break;
        }
      }
      if (c === pattern.str.charCodeAt(pattern.start + k | 0)) {
        k = k + 1 | 0;
      }
      if (k === m) {
        return (i - m | 0) + 1 | 0;
      }
      _tmp = i + 1 | 0;
      continue;
    } else {
      break;
    }
  }
  return undefined;
}
function _M0FPB36find__two__anchor__candidate__scalar(data, start, candidate_end, first, last_offset, last) {
  let _tmp = start;
  while (true) {
    const pos = _tmp;
    if (pos < candidate_end) {
      if (data.charCodeAt(pos) === first && data.charCodeAt(pos + last_offset | 0) === last) {
        return pos;
      }
      _tmp = pos + 1 | 0;
      continue;
    } else {
      return -1;
    }
  }
}
function _M0FPB42find__two__anchor__candidate__from__string(data, start, candidate_end, first, last_offset, last) {
  return _M0FPB36find__two__anchor__candidate__scalar(data, start, candidate_end, first, last_offset, last);
}
function _M0FPB21string__ranges__equal(left, left_start, right, right_start, length) {
  let _tmp = 0;
  while (true) {
    const i = _tmp;
    if (i < length) {
      if (left.charCodeAt(left_start + i | 0) !== right.charCodeAt(right_start + i | 0)) {
        return false;
      }
      _tmp = i + 1 | 0;
      continue;
    } else {
      break;
    }
  }
  return true;
}
function _M0FPB22find__by__two__anchors(target, pattern) {
  const target_len = target.end - target.start | 0;
  const pattern_len = pattern.end - pattern.start | 0;
  const target_start = target.start;
  const pattern_start = pattern.start;
  const last_offset = pattern_len - 1 | 0;
  const candidate_end = ((target_start + target_len | 0) - pattern_len | 0) + 1 | 0;
  const first = pattern.str.charCodeAt(pattern.start);
  const last = pattern.str.charCodeAt(pattern.start + last_offset | 0);
  const middle_len = last_offset - 1 | 0;
  let _tmp = target_start;
  let _tmp$2 = 0;
  while (true) {
    const pos = _tmp;
    const failures = _tmp$2;
    if (pos < candidate_end) {
      const found = _M0FPB42find__two__anchor__candidate__from__string(target.str, pos, candidate_end, first, last_offset, last);
      if (found < 0) {
        return undefined;
      }
      if (_M0FPB21string__ranges__equal(target.str, found + 1 | 0, pattern.str, pattern_start + 1 | 0, middle_len)) {
        return found - target_start | 0;
      }
      const failures$2 = failures + 1 | 0;
      const scanned = found - target_start | 0;
      if (failures$2 > 64 || failures$2 > (4 + (scanned / 8 | 0) | 0)) {
        return _M0FPB24find__pattern__kmp__from(target, pattern, scanned + 1 | 0);
      }
      _tmp = found + 1 | 0;
      _tmp$2 = failures$2;
      continue;
    } else {
      return undefined;
    }
  }
}
function _M0FPB13find__pattern(target, pattern) {
  if ((pattern.end - pattern.start | 0) <= 250) {
    const target_start = target.start;
    const pattern_start = pattern.start;
    const found = _M0FPB13js__index__of(target.str, target_start, target_start + (target.end - target.start | 0) | 0, _M0FPB13js__substring(pattern.str, pattern_start, pattern_start + (pattern.end - pattern.start | 0) | 0));
    return found < 0 ? undefined : found - target_start | 0;
  } else {
    return _M0FPB22find__by__two__anchors(target, pattern);
  }
}
function _M0FPB24find__code__unit__scalar(data, start, end, code) {
  let _tmp = start;
  while (true) {
    const pos = _tmp;
    if (pos < end) {
      if (data.charCodeAt(pos) === code) {
        return pos;
      }
      _tmp = pos + 1 | 0;
      continue;
    } else {
      return -1;
    }
  }
}
function _M0FPB30find__code__unit__from__string(data, start, end, code) {
  return (end - start | 0) <= 8 ? _M0FPB24find__code__unit__scalar(data, start, end, code) : _M0FPB13js__index__of(data, start, end, _M0FPB22js__code__unit__string(code));
}
function _M0FPB28find__code__unit__from__view(target, start, end, code) {
  const target_start = target.start;
  const found = _M0FPB30find__code__unit__from__string(target.str, target_start + start | 0, target_start + end | 0, code);
  return found < 0 ? -1 : found - target_start | 0;
}
function _M0MPC16string10StringView16find__code__unit(self, code) {
  const found = _M0FPB28find__code__unit__from__view(self, 0, self.end - self.start | 0, code);
  return found < 0 ? undefined : found;
}
function _M0MPC16string10StringView4find(self, str) {
  const pattern_len = str.end - str.start | 0;
  switch (pattern_len) {
    case 0: {
      return _M0MPC16string10StringView4findN6constrS548;
    }
    case 1: {
      return _M0MPC16string10StringView16find__code__unit(self, str.str.charCodeAt(str.start));
    }
    default: {
      return pattern_len > (self.end - self.start | 0) ? undefined : _M0FPB13find__pattern(self, str);
    }
  }
}
function _M0MPC16string6String8find__by(self, pred) {
  const _p = new _M0TPC16string10StringView(self, 0, self.length);
  const _p$2 = _p.str;
  const _p$3 = _p.start;
  const _p$4 = _p.end;
  let _tmp = _p$3;
  let _tmp$2 = 0;
  while (true) {
    const _p$5 = _tmp;
    const _p$6 = _tmp$2;
    if (_p$5 < _p$4) {
      let _p$7;
      let _p$8;
      _L: {
        const _p$9 = _p$2.charCodeAt(_p$5);
        if (_p$9 >= 55296 && _p$9 <= 56319 && (_p$5 + 1 | 0) < _p$4) {
          const _p$10 = _p$2.charCodeAt(_p$5 + 1 | 0);
          if (_p$10 >= 56320 && _p$10 <= 57343) {
            const _tmp$3 = _p$5 + 2 | 0;
            const _p$11 = (((Math.imul(_p$9 - 55296 | 0, 1024) | 0) + _p$10 | 0) - 56320 | 0) + 65536 | 0;
            _p$7 = _tmp$3;
            _p$8 = _p$11;
            break _L;
          } else {
            const _tmp$3 = _p$5 + 1 | 0;
            const _p$11 = _p$9;
            _p$7 = _tmp$3;
            _p$8 = _p$11;
            break _L;
          }
        } else {
          const _tmp$3 = _p$5 + 1 | 0;
          const _p$10 = _p$9;
          _p$7 = _tmp$3;
          _p$8 = _p$10;
          break _L;
        }
      }
      if (pred(_p$8)) {
        return _p$6;
      }
      _tmp = _p$7;
      const _p$9 = _p$8;
      _tmp$2 = _p$6 + (_p$9 <= 65535 ? 1 : 2) | 0;
      continue;
    } else {
      return undefined;
    }
  }
}
function _M0MPC16string10StringView11has__suffix(self, str) {
  const self_len = self.end - self.start | 0;
  const str_len = str.end - str.start | 0;
  if (str_len <= self_len) {
    const start = self_len - str_len | 0;
    return str_len === 0 || self.str.charCodeAt(self.start + start | 0) === str.str.charCodeAt(str.start) ? _M0MPC16string6String20unsafe__range__equal(self.str, self.start + start | 0, str.str, str.start, str_len) : false;
  } else {
    return false;
  }
}
function _M0MPC16string6String11has__suffix(self, str) {
  return _M0MPC16string10StringView11has__suffix(new _M0TPC16string10StringView(self, 0, self.length), str);
}
function _M0MPC16string10StringView11has__prefix(self, str) {
  const str_len = str.end - str.start | 0;
  return str_len <= (self.end - self.start | 0) ? (str_len === 0 || self.str.charCodeAt(self.start) === str.str.charCodeAt(str.start) ? _M0MPC16string6String20unsafe__range__equal(self.str, self.start, str.str, str.start, str_len) : false) : false;
}
function _M0MPC16string6String11has__prefix(self, str) {
  return _M0MPC16string10StringView11has__prefix(new _M0TPC16string10StringView(self, 0, self.length), str);
}
function _M0MPC15array5Array13Array_2einnerGsE(capacity) {
  return capacity >= 0 ? (capacity === 0 ? new _M0TPB5ArrayGsE([], 0) : new _M0TPB5ArrayGsE(new Array(capacity), 0)) : $panic("capacity must be non-negative");
}
function _M0FPB23array__growth__capacity(current, len, required) {
  if (required < len) {
    $panic("Array capacity overflow");
  }
  const start = current === 0 ? 8 : current;
  let _tmp = start;
  while (true) {
    const space = _tmp;
    if (space < required) {
      const next = Math.imul(space, 2) | 0;
      if (next <= space) {
        return required;
      }
      _tmp = next;
      continue;
    } else {
      return space;
    }
  }
}
function _M0MPC15array5Array8capacityGUsRP45actql5actql20client__wire__policy6export9WireValueEE(self) {
  return self.buf.length;
}
function _M0MPC15array5Array8capacityGRP45actql5actql20client__wire__policy6export9WireValueE(self) {
  return self.buf.length;
}
function _M0MPC15array5Array8capacityGiE(self) {
  return self.buf.length;
}
function _M0MPC15array5Array8capacityGdE(self) {
  return self.buf.length;
}
function _M0MPC15array5Array14resize__bufferGUsRP45actql5actql20client__wire__policy6export9WireValueEE(self, new_capacity) {
  const old_buf = self.buf;
  self.buf = [];
  const len = self.len;
  const copy_len = len < new_capacity ? len : new_capacity;
  const new_buf = _M0MPB18UninitializedArray23make__and__blit_2einnerGUsRP45actql5actql20client__wire__policy6export9WireValueEE(old_buf, new_capacity, copy_len, 0, 0);
  self.buf = new_buf;
}
function _M0MPC15array5Array14resize__bufferGRP45actql5actql20client__wire__policy6export9WireValueE(self, new_capacity) {
  const old_buf = self.buf;
  self.buf = [];
  const len = self.len;
  const copy_len = len < new_capacity ? len : new_capacity;
  const new_buf = _M0MPB18UninitializedArray23make__and__blit_2einnerGRP45actql5actql20client__wire__policy6export9WireValueE(old_buf, new_capacity, copy_len, 0, 0);
  self.buf = new_buf;
}
function _M0MPC15array5Array14resize__bufferGiE(self, new_capacity) {
  const old_buf = self.buf;
  self.buf = [];
  const len = self.len;
  const copy_len = len < new_capacity ? len : new_capacity;
  const new_buf = _M0MPB18UninitializedArray23make__and__blit_2einnerGiE(old_buf, new_capacity, copy_len, 0, 0);
  self.buf = new_buf;
}
function _M0MPC15array5Array14resize__bufferGdE(self, new_capacity) {
  const old_buf = self.buf;
  self.buf = [];
  const len = self.len;
  const copy_len = len < new_capacity ? len : new_capacity;
  const new_buf = _M0MPB18UninitializedArray23make__and__blit_2einnerGdE(old_buf, new_capacity, copy_len, 0, 0);
  self.buf = new_buf;
}
function _M0MPC15array5Array7reallocGUsRP45actql5actql20client__wire__policy6export9WireValueEE(self, required) {
  const old_cap = _M0MPC15array5Array8capacityGUsRP45actql5actql20client__wire__policy6export9WireValueEE(self);
  const new_cap = _M0FPB23array__growth__capacity(old_cap, self.len, required);
  _M0MPC15array5Array14resize__bufferGUsRP45actql5actql20client__wire__policy6export9WireValueEE(self, new_cap);
}
function _M0MPC15array5Array7reallocGRP45actql5actql20client__wire__policy6export9WireValueE(self, required) {
  const old_cap = _M0MPC15array5Array8capacityGRP45actql5actql20client__wire__policy6export9WireValueE(self);
  const new_cap = _M0FPB23array__growth__capacity(old_cap, self.len, required);
  _M0MPC15array5Array14resize__bufferGRP45actql5actql20client__wire__policy6export9WireValueE(self, new_cap);
}
function _M0MPC15array5Array7reallocGiE(self, required) {
  const old_cap = _M0MPC15array5Array8capacityGiE(self);
  const new_cap = _M0FPB23array__growth__capacity(old_cap, self.len, required);
  _M0MPC15array5Array14resize__bufferGiE(self, new_cap);
}
function _M0MPC15array5Array7reallocGdE(self, required) {
  const old_cap = _M0MPC15array5Array8capacityGdE(self);
  const new_cap = _M0FPB23array__growth__capacity(old_cap, self.len, required);
  _M0MPC15array5Array14resize__bufferGdE(self, new_cap);
}
function _M0MPC15array5Array4pushGUsRP45actql5actql20client__wire__policy6export9WireValueEE(self, value) {
  if (self.len === self.buf.length) {
    _M0MPC15array5Array7reallocGUsRP45actql5actql20client__wire__policy6export9WireValueEE(self, self.len + 1 | 0);
  }
  const length = self.len;
  self.buf[length] = value;
  self.len = length + 1 | 0;
}
function _M0MPC15array5Array4pushGRP45actql5actql20client__wire__policy6export9WireValueE(self, value) {
  if (self.len === self.buf.length) {
    _M0MPC15array5Array7reallocGRP45actql5actql20client__wire__policy6export9WireValueE(self, self.len + 1 | 0);
  }
  const length = self.len;
  self.buf[length] = value;
  self.len = length + 1 | 0;
}
function _M0MPC15array5Array4pushGiE(self, value) {
  if (self.len === self.buf.length) {
    _M0MPC15array5Array7reallocGiE(self, self.len + 1 | 0);
  }
  const length = self.len;
  self.buf[length] = value;
  self.len = length + 1 | 0;
}
function _M0MPC15array5Array4pushGdE(self, value) {
  if (self.len === self.buf.length) {
    _M0MPC15array5Array7reallocGdE(self, self.len + 1 | 0);
  }
  const length = self.len;
  self.buf[length] = value;
  self.len = length + 1 | 0;
}
function _M0FPB36string__contains__code__unit__scalar(str, start, end, code) {
  let _tmp = start;
  while (true) {
    const i = _tmp;
    if (i < end) {
      if (str.charCodeAt(i) === code) {
        return true;
      }
      _tmp = i + 1 | 0;
      continue;
    } else {
      break;
    }
  }
  return false;
}
function _M0FPB28string__contains__code__unit(str, start, end, code) {
  return _M0FPB36string__contains__code__unit__scalar(str, start, end, code);
}
function _M0MPC16string10StringView20contains__code__unit(self, code) {
  return _M0FPB28string__contains__code__unit(self.str, self.start, self.end, code);
}
function _M0MPC16string10StringView8contains(self, str) {
  const _bind = str.end - str.start | 0;
  switch (_bind) {
    case 0: {
      return true;
    }
    case 1: {
      return _M0MPC16string10StringView20contains__code__unit(self, str.str.charCodeAt(str.start));
    }
    default: {
      const _bind$2 = _M0MPC16string10StringView4find(self, str);
      return !(_bind$2 === undefined);
    }
  }
}
function _M0MPC16string6String8contains(self, str) {
  return _M0MPC16string10StringView8contains(new _M0TPC16string10StringView(self, 0, self.length), str);
}
function _M0MPC16string6String4iter(self) {
  const len = self.length;
  const index = new _M0TPB8MutLocalGiE(0);
  return _M0MPB4Iter4IterGcE(() => {
    if (index.val < len) {
      const c1 = self.charCodeAt(index.val);
      if (c1 >= 55296 && c1 <= 56319 && (index.val + 1 | 0) < len) {
        const c2 = self.charCodeAt(index.val + 1 | 0);
        if (c2 >= 56320 && c2 <= 57343) {
          const c = _M0FPB32code__point__of__surrogate__pair(c1, c2);
          index.val = index.val + 2 | 0;
          return c;
        }
      }
      index.val = index.val + 1 | 0;
      return c1;
    } else {
      return -1;
    }
  }, undefined);
}
function _M0MPB4Iter9to__arrayGsE(self) {
  const _bind = self.size_hint;
  let result;
  if (_bind === undefined) {
    result = new _M0TPB5ArrayGsE([], 0);
  } else {
    const _Some = _bind;
    const _n = _Some;
    result = _M0MPC15array5Array13Array_2einnerGsE(_n);
  }
  while (true) {
    const _bind$2 = _M0MPB4Iter4nextGRP35actql5actql20client__wire__policy16ObservationLimitGdEE(self);
    if (_bind$2 === undefined) {
      break;
    } else {
      const _Some = _bind$2;
      const _x = _Some;
      _M0MPC15array5Array4pushGUsRP45actql5actql20client__wire__policy6export9WireValueEE(result, _x);
      continue;
    }
  }
  return result;
}
function _M0MPC14char4Char20is__ascii__uppercase(self) {
  return self >= 65 && self <= 90;
}
function _M0MPC16string6String9to__lower(self) {
  const _bind = _M0MPC16string6String8find__by(self, (c) => _M0MPC14char4Char20is__ascii__uppercase(c));
  if (_bind === undefined) {
    return self;
  } else {
    const _Some = _bind;
    const _idx = _Some;
    const buf = _M0MPB13StringBuilder21StringBuilder_2einner(self.length);
    const head = new _M0TPC16string10StringView(self, 0, _idx);
    _M0IP016_24default__implPB6Logger16write__substringGRPB13StringBuilderE(buf, head.str, head.start, _idx);
    const _bind_end = self.length;
    let _tmp = _idx;
    while (true) {
      const _string_index = _tmp;
      if (_string_index < _bind_end) {
        let _decoded_next_string_index;
        let _decoded_char;
        _L: {
          const _bind$2 = self.charCodeAt(_string_index);
          if (_bind$2 >= 55296 && _bind$2 <= 56319 && (_string_index + 1 | 0) < _bind_end) {
            const _bind$3 = self.charCodeAt(_string_index + 1 | 0);
            if (_bind$3 >= 56320 && _bind$3 <= 57343) {
              const _tmp$2 = _string_index + 2 | 0;
              const _p = (((Math.imul(_bind$2 - 55296 | 0, 1024) | 0) + _bind$3 | 0) - 56320 | 0) + 65536 | 0;
              _decoded_next_string_index = _tmp$2;
              _decoded_char = _p;
              break _L;
            } else {
              const _tmp$2 = _string_index + 1 | 0;
              const _p = _bind$2;
              _decoded_next_string_index = _tmp$2;
              _decoded_char = _p;
              break _L;
            }
          } else {
            const _tmp$2 = _string_index + 1 | 0;
            const _p = _bind$2;
            _decoded_next_string_index = _tmp$2;
            _decoded_char = _p;
            break _L;
          }
        }
        if (_M0MPC14char4Char20is__ascii__uppercase(_decoded_char)) {
          _M0IPB13StringBuilderPB6Logger11write__char(buf, _decoded_char + 32 | 0);
        } else {
          _M0IPB13StringBuilderPB6Logger11write__char(buf, _decoded_char);
        }
        _tmp = _decoded_next_string_index;
        continue;
      } else {
        break;
      }
    }
    return buf.val;
  }
}
function _M0IPC16string6StringPB7Compare7compare(self, other) {
  const len = self.length;
  const _bind = $compare_int(len, other.length);
  if (_bind === 0) {
    let _tmp = 0;
    while (true) {
      const i = _tmp;
      if (i < len) {
        const x = self.charCodeAt(i);
        const y = other.charCodeAt(i);
        if (x !== y) {
          return x < y ? -1 : 1;
        }
        _tmp = i + 1 | 0;
        continue;
      } else {
        break;
      }
    }
    return 0;
  } else {
    return _bind;
  }
}
function _M0IPC13int3IntPB4Show10to__string(self) {
  return _M0MPC13int3Int18to__string_2einner(self, 10);
}
function _M0MPC15array9ArrayView4iterGRP35actql5actql20client__wire__policy16ObservationLimitGdEE(self) {
  const i = new _M0TPB8MutLocalGiE(0);
  const len = self.end - self.start | 0;
  return _M0MPB4Iter4IterGRP35actql5actql20client__wire__policy16ObservationLimitGdEE(() => {
    if (i.val < len) {
      const elem = self.buf[self.start + i.val | 0];
      i.val = i.val + 1 | 0;
      return elem;
    } else {
      return undefined;
    }
  }, len);
}
function _M0MPC15array9ArrayView4iterGRP45actql5actql20client__wire__policy6export9WireValueE(self) {
  const i = new _M0TPB8MutLocalGiE(0);
  const len = self.end - self.start | 0;
  return _M0MPB4Iter4IterGRP45actql5actql20client__wire__policy6export9WireValueE(() => {
    if (i.val < len) {
      const elem = self.buf[self.start + i.val | 0];
      i.val = i.val + 1 | 0;
      return new _M0DTPC16option6OptionGRP45actql5actql20client__wire__policy6export9WireValueE4Some(elem);
    } else {
      return _M0DTPC16option6OptionGRP45actql5actql20client__wire__policy6export9WireValueE4None__;
    }
  }, len);
}
function _M0MPC15array9ArrayView4iterGRP35actql5actql20client__wire__policy29SavedEffectApplicationRefusalE(self) {
  const i = new _M0TPB8MutLocalGiE(0);
  const len = self.end - self.start | 0;
  return _M0MPB4Iter4IterGRP35actql5actql20client__wire__policy29SavedEffectApplicationRefusalE(() => {
    if (i.val < len) {
      const elem = self.buf[self.start + i.val | 0];
      i.val = i.val + 1 | 0;
      return elem;
    } else {
      return undefined;
    }
  }, len);
}
function _M0MPC15array10FixedArray4iterGRP35actql5actql20client__wire__policy16ObservationLimitGdEE(self) {
  return _M0MPC15array9ArrayView4iterGRP35actql5actql20client__wire__policy16ObservationLimitGdEE(new _M0TPB9ArrayViewGRP35actql5actql20client__wire__policy16ObservationLimitGdEE(self, 0, self.length));
}
function _M0MPC15array10FixedArray4iterGRP45actql5actql20client__wire__policy6export9WireValueE(self) {
  return _M0MPC15array9ArrayView4iterGRP45actql5actql20client__wire__policy6export9WireValueE(new _M0TPB9ArrayViewGRP45actql5actql20client__wire__policy6export9WireValueE(self, 0, self.length));
}
function _M0MPC15array10FixedArray4iterGRP35actql5actql20client__wire__policy29SavedEffectApplicationRefusalE(self) {
  return _M0MPC15array9ArrayView4iterGRP35actql5actql20client__wire__policy29SavedEffectApplicationRefusalE(new _M0TPB9ArrayViewGRP35actql5actql20client__wire__policy29SavedEffectApplicationRefusalE(self, 0, self.length));
}
function _M0MPC15array5Array4iterGURP45actql5actql20client__wire__policy6export13OwnerIdentityRP45actql5actql20client__wire__policy6export9WireValueEE(self) {
  return _M0MPC15array9ArrayView4iterGRP35actql5actql20client__wire__policy16ObservationLimitGdEE(new _M0TPB9ArrayViewGURP45actql5actql20client__wire__policy6export13OwnerIdentityRP45actql5actql20client__wire__policy6export9WireValueEE(self.buf, 0, self.len));
}
function _M0MPC15array10FixedArray11from__arrayGRP45actql5actql20client__wire__policy6export9WireValueE(array) {
  const _p = array.end - array.start | 0;
  if (_p <= 0) {
    return [];
  } else {
    const _p$2 = $make_array_len_and_init(_p, array.buf[array.start + 0 | 0]);
    let _tmp = 1;
    while (true) {
      const _p$3 = _tmp;
      if (_p$3 < _p) {
        if (_p$3 >>> 0 < _p$2.length) {
          _p$2[_p$3] = array.buf[array.start + _p$3 | 0];
        } else {
          $oob();
        }
        _tmp = _p$3 + 1 | 0;
        continue;
      } else {
        break;
      }
    }
    return _p$2;
  }
}
function _M0MPC15array10FixedArray11from__arrayGiE(array) {
  const _p = array.end - array.start | 0;
  if (_p <= 0) {
    return [];
  } else {
    const _p$2 = $make_array_len_and_init(_p, array.buf[array.start + 0 | 0]);
    let _tmp = 1;
    while (true) {
      const _p$3 = _tmp;
      if (_p$3 < _p) {
        if (_p$3 >>> 0 < _p$2.length) {
          _p$2[_p$3] = array.buf[array.start + _p$3 | 0];
        } else {
          $oob();
        }
        _tmp = _p$3 + 1 | 0;
        continue;
      } else {
        break;
      }
    }
    return _p$2;
  }
}
function _M0MPC15array10FixedArray11from__arrayGsE(array) {
  const _p = array.end - array.start | 0;
  if (_p <= 0) {
    return [];
  } else {
    const _p$2 = $make_array_len_and_init(_p, array.buf[array.start + 0 | 0]);
    let _tmp = 1;
    while (true) {
      const _p$3 = _tmp;
      if (_p$3 < _p) {
        if (_p$3 >>> 0 < _p$2.length) {
          _p$2[_p$3] = array.buf[array.start + _p$3 | 0];
        } else {
          $oob();
        }
        _tmp = _p$3 + 1 | 0;
        continue;
      } else {
        break;
      }
    }
    return _p$2;
  }
}
function _M0MPC15array10FixedArray10from__iterGsE(iter) {
  const _bind = _M0MPB4Iter9to__arrayGsE(iter);
  return _M0MPC15array10FixedArray11from__arrayGsE(new _M0TPB9ArrayViewGsE(_bind.buf, 0, _bind.len));
}
function _M0MPC15array9ArrayView9rev__iterGURP45actql5actql20client__wire__policy6export13OwnerIdentityRP45actql5actql20client__wire__policy6export9WireValueEE(self) {
  const len = self.end - self.start | 0;
  const i = new _M0TPB8MutLocalGiE(len);
  return _M0MPB4Iter4IterGRP35actql5actql20client__wire__policy16ObservationLimitGdEE(() => {
    if (i.val > 0) {
      i.val = i.val - 1 | 0;
      return self.buf[self.start + i.val | 0];
    } else {
      return undefined;
    }
  }, len);
}
function _M0MPC15array10FixedArray3mapGRP45actql5actql20client__wire__policy6export9WireValueRP45actql5actql20client__wire__policy6export9WireValueE(self, f) {
  if (self.length === 0) {
    return [];
  }
  const len = self.length;
  const res = $make_array_len_and_init(len, f(self[0]));
  let _tmp = 1;
  while (true) {
    const i = _tmp;
    if (i < len) {
      res[i] = f(self[i]);
      _tmp = i + 1 | 0;
      continue;
    } else {
      break;
    }
  }
  return res;
}
function _M0MPC15array10FixedArray8containsGsE(self, value) {
  const _bind = self.length;
  let _tmp = 0;
  while (true) {
    const _ = _tmp;
    if (_ < _bind) {
      const x = self[_];
      if (x === value) {
        return true;
      }
      _tmp = _ + 1 | 0;
      continue;
    } else {
      break;
    }
  }
  return false;
}
function _M0MPC15array10FixedArray3allGsE(self, f) {
  const _p = new _M0TPB9ArrayViewGsE(self, 0, self.length);
  const _p$2 = _p.end - _p.start | 0;
  let _tmp = 0;
  while (true) {
    const _p$3 = _tmp;
    if (_p$3 < _p$2) {
      const _p$4 = _p.buf[_p.start + _p$3 | 0];
      if (!f(_p$4)) {
        return false;
      }
      _tmp = _p$3 + 1 | 0;
      continue;
    } else {
      break;
    }
  }
  return true;
}
function _M0MPC15array10FixedArray3anyGRP35actql5actql20client__wire__policy16ObservationEventE(self, f) {
  const _p = new _M0TPB9ArrayViewGRP35actql5actql20client__wire__policy16ObservationEventE(self, 0, self.length);
  const _p$2 = _p.end - _p.start | 0;
  let _tmp = 0;
  while (true) {
    const _p$3 = _tmp;
    if (_p$3 < _p$2) {
      const _p$4 = _p.buf[_p.start + _p$3 | 0];
      if (f(_p$4)) {
        return true;
      }
      _tmp = _p$3 + 1 | 0;
      continue;
    } else {
      break;
    }
  }
  return false;
}
function _M0MPC15array10FixedArray3anyGsE(self, f) {
  const _p = new _M0TPB9ArrayViewGsE(self, 0, self.length);
  const _p$2 = _p.end - _p.start | 0;
  let _tmp = 0;
  while (true) {
    const _p$3 = _tmp;
    if (_p$3 < _p$2) {
      const _p$4 = _p.buf[_p.start + _p$3 | 0];
      if (f(_p$4)) {
        return true;
      }
      _tmp = _p$3 + 1 | 0;
      continue;
    } else {
      break;
    }
  }
  return false;
}
function _M0MPC15array5Array20unsafe__make__uninitGUssEE(len) {
  return new _M0TPB5ArrayGUssEE(new Array(len), len);
}
function _M0IPC16option6OptionPB2Eq5equalGsE(self, other) {
  if (self === undefined) {
    return other === undefined;
  } else {
    const _Some = self;
    const _x = _Some;
    if (other === undefined) {
      return false;
    } else {
      const _Some$2 = other;
      const _y = _Some$2;
      return _x === _y;
    }
  }
}
function _M0IPC16option6OptionPB2Eq5equalGdE(self, other) {
  if (self.$tag === 0) {
    if (other.$tag === 0) {
      return true;
    } else {
      return false;
    }
  } else {
    const _Some = self;
    const _x = _Some._0;
    if (other.$tag === 1) {
      const _Some$2 = other;
      const _y = _Some$2._0;
      return _x === _y;
    } else {
      return false;
    }
  }
}
function _M0IPC16option6OptionPB2Eq5equalGRPC111sorted__set4NodeGsEE(self, other) {
  if (self === undefined) {
    return other === undefined;
  } else {
    const _Some = self;
    const _x = _Some;
    if (other === undefined) {
      return false;
    } else {
      const _Some$2 = other;
      const _y = _Some$2;
      return _x.value === _y.value;
    }
  }
}
function _M0MPC16option6Option10unwrap__orGAsE(self, default$$) {
  if (self === undefined) {
    return default$$;
  } else {
    const _Some = self;
    const _t = _Some;
    return _t;
  }
}
function _M0MPC16option6Option3mapGlRP35actql5actql24https__server__operation10BodyBudgetE(self, f) {
  if (self === undefined) {
    return undefined;
  } else {
    const _Some = self;
    const _t = _Some;
    return f(_t);
  }
}
function _M0MPC16option6Option4bindGRP45actql5actql20client__wire__policy6export9WireValuesE(self, f) {
  if (self.$tag === 1) {
    const _Some = self;
    const _t = _Some._0;
    return f(_t);
  } else {
    return undefined;
  }
}
function _M0MPB4Iter6filterGsE(self, f) {
  return _M0MPB4Iter4IterGRP35actql5actql20client__wire__policy16ObservationLimitGdEE(() => {
    while (true) {
      const _bind = _M0MPB4Iter4nextGRP35actql5actql20client__wire__policy16ObservationLimitGdEE(self);
      if (_bind === undefined) {
        return undefined;
      } else {
        const _Some = _bind;
        const _x = _Some;
        if (f(_x)) {
          return _x;
        }
        continue;
      }
    }
  }, undefined);
}
function _M0MPB4Iter4dropGcE(self, n) {
  const remaining = new _M0TPB8MutLocalGiE(n);
  const _bind = self.size_hint;
  let size_hint;
  if (_bind === undefined) {
    size_hint = undefined;
  } else {
    const _Some = _bind;
    const _len = _Some;
    size_hint = n <= 0 ? _len : n < _len ? _len - n | 0 : _M0MPB4Iter4dropN6constrS959GcE;
  }
  return new _M0TPB4IterGcE(() => {
    while (true) {
      if (remaining.val > 0) {
        const _bind$2 = _M0MPB4Iter4nextGcE(self);
        if (_bind$2 === -1) {
          return -1;
        } else {
          remaining.val = remaining.val - 1 | 0;
        }
        continue;
      } else {
        return _M0MPB4Iter4nextGcE(self);
      }
    }
  }, size_hint);
}
function _M0MPB4Iter11find__firstGRP35actql5actql20client__wire__policy16ObservationLimitGdEE(self, f) {
  while (true) {
    const _bind = _M0MPB4Iter4nextGRP35actql5actql20client__wire__policy16ObservationLimitGdEE(self);
    if (_bind === undefined) {
      return undefined;
    } else {
      const _Some = _bind;
      const _x = _Some;
      if (f(_x)) {
        return _x;
      }
      continue;
    }
  }
}
function _M0MPB4Iter11find__firstGURP45actql5actql20client__wire__policy6export13OwnerIdentityRP45actql5actql20client__wire__policy6export9WireValueEE(self, f) {
  while (true) {
    const _bind = _M0MPB4Iter4nextGRP35actql5actql20client__wire__policy16ObservationLimitGdEE(self);
    if (_bind === undefined) {
      return undefined;
    } else {
      const _Some = _bind;
      const _x = _Some;
      if (f(_x)) {
        return _x;
      }
      continue;
    }
  }
}
function _M0MPC15array10FixedArray23unsafe__make__and__blitGRP35actql5actql20client__wire__policy16ObservationLimitGiEE(src, allocate_len, init, src_offset, dst_offset, blit_len) {
  const dst = $make_array_len_and_init(allocate_len, init);
  _M0MPC15array10FixedArray12unsafe__blitGRPB17UnsafeMaybeUninitGsEE(dst, dst_offset, src, src_offset, blit_len);
  return dst;
}
function _M0MPC15array10FixedArray23make__and__blit_2einnerGRP35actql5actql20client__wire__policy16ObservationLimitGiEE(src, allocate_len, init, len, src_offset, dst_offset) {
  let _tmp;
  if (allocate_len >= 0) {
    let _tmp$2;
    if (len >= 0) {
      let _tmp$3;
      const _p = src.length;
      if (src_offset >= 0 && src_offset <= (_p - len | 0)) {
        _tmp$3 = dst_offset >= 0 && dst_offset <= (allocate_len - len | 0);
      } else {
        _tmp$3 = false;
      }
      _tmp$2 = _tmp$3;
    } else {
      _tmp$2 = false;
    }
    _tmp = _tmp$2;
  } else {
    _tmp = false;
  }
  if (_tmp) {
    return _M0MPC15array10FixedArray23unsafe__make__and__blitGRP35actql5actql20client__wire__policy16ObservationLimitGiEE(src, allocate_len, init, src_offset, dst_offset, len);
  } else {
    const _string_builder = _M0MPB13StringBuilder21StringBuilder_2einner(8);
    const _p = "bounds check failed: allocate_len = ";
    _string_builder.val = `${_string_builder.val}${_p}`;
    _M0MPB13StringBuilder13write__objectGiE(_string_builder, allocate_len);
    const _p$2 = ", src_offset = ";
    _string_builder.val = `${_string_builder.val}${_p$2}`;
    _M0MPB13StringBuilder13write__objectGiE(_string_builder, src_offset);
    const _p$3 = ", dst_offset = ";
    _string_builder.val = `${_string_builder.val}${_p$3}`;
    _M0MPB13StringBuilder13write__objectGiE(_string_builder, dst_offset);
    const _p$4 = ", len = ";
    _string_builder.val = `${_string_builder.val}${_p$4}`;
    _M0MPB13StringBuilder13write__objectGiE(_string_builder, len);
    const _p$5 = ", src.length = ";
    _string_builder.val = `${_string_builder.val}${_p$5}`;
    _M0MPB13StringBuilder13write__objectGiE(_string_builder, src.length);
    return $panic(_string_builder.val);
  }
}
function _M0MPC15array10FixedArray4copyGRP35actql5actql20client__wire__policy16ObservationLimitGiEE(self) {
  const len = self.length;
  return len === 0 ? [] : _M0MPC15array10FixedArray23make__and__blit_2einnerGRP35actql5actql20client__wire__policy16ObservationLimitGiEE(self, len, 0 >>> 0 < self.length ? self[0] : $oob(), len, 0, 0);
}
function _M0MPC16double6Double7to__int(self) {
  return self !== self ? 0 : self >= 2147483647 ? 2147483647 : self <= -2147483648 ? -2147483648 : self | 0;
}
function _M0MPC16double6Double5floor(_tmp) {
  return Math.floor(_tmp);
}
function _M0MPC16double6Double3min(self, other) {
  return self !== self ? other : other !== other ? self : self < other ? self : other;
}
function _M0MPC15array9ArrayView8containsGsE(self, value) {
  const _bind = self.end - self.start | 0;
  let _tmp = 0;
  while (true) {
    const _ = _tmp;
    if (_ < _bind) {
      const v = self.buf[self.start + _ | 0];
      if (v === value) {
        return true;
      }
      _tmp = _ + 1 | 0;
      continue;
    } else {
      return false;
    }
  }
}
function _M0MPC15array12MutArrayView4swapGsE(arr, i, j) {
  const temp = arr.buf[arr.start + i | 0];
  arr.buf[arr.start + i | 0] = arr.buf[arr.start + j | 0];
  arr.buf[arr.start + j | 0] = temp;
}
function _M0MPC15array12MutArrayView5sliceGsE(arr, start, end) {
  const _bind = arr.end - arr.start | 0;
  if (start < 0 || (start > end || end > _bind)) {
    $panic();
  }
  return new _M0TPB12MutArrayViewGsE(arr.buf, start + arr.start | 0, end + arr.start | 0);
}
function _M0MPC15array12MutArrayView14rev__in__placeGsE(arr) {
  const len = arr.end - arr.start | 0;
  const mid_len = len / 2 | 0;
  let _tmp = 0;
  while (true) {
    const i = _tmp;
    if (i < mid_len) {
      const j = (len - i | 0) - 1 | 0;
      const temp = arr.buf[arr.start + i | 0];
      arr.buf[arr.start + i | 0] = arr.buf[arr.start + j | 0];
      arr.buf[arr.start + j | 0] = temp;
      _tmp = i + 1 | 0;
      continue;
    } else {
      return;
    }
  }
}
function _M0FPB17fixed__get__limit(len) {
  let _tmp = len;
  let _tmp$2 = 0;
  while (true) {
    const len$2 = _tmp;
    const limit = _tmp$2;
    if (len$2 > 0) {
      _tmp = len$2 / 2 | 0;
      _tmp$2 = limit + 1 | 0;
      continue;
    } else {
      return limit;
    }
  }
}
function _M0FPB19fixed__bubble__sortGsE(arr) {
  const _bind = arr.end - arr.start | 0;
  let _tmp = 1;
  while (true) {
    const i = _tmp;
    if (i < _bind) {
      let _tmp$2 = i;
      while (true) {
        const j = _tmp$2;
        if (j > 0 && _M0IP016_24default__implPB7Compare2gtGsE(arr.buf[arr.start + (j - 1 | 0) | 0], arr.buf[arr.start + j | 0])) {
          _M0MPC15array12MutArrayView4swapGsE(arr, j, j - 1 | 0);
          _tmp$2 = j - 1 | 0;
          continue;
        } else {
          break;
        }
      }
      _tmp = i + 1 | 0;
      continue;
    } else {
      return;
    }
  }
}
function _M0FPB20fixed__choose__pivotN7sort__2S1037GsE(_env, a, b) {
  const arr = _env._1;
  const swaps = _env._0;
  if (_M0IP016_24default__implPB7Compare2gtGsE(arr.buf[arr.start + a | 0], arr.buf[arr.start + b | 0])) {
    _M0MPC15array12MutArrayView4swapGsE(arr, a, b);
    swaps.val = swaps.val + 1 | 0;
    return;
  } else {
    return;
  }
}
function _M0FPB20fixed__choose__pivotN7sort__3S1038GsE(_env, a, b, c) {
  _M0FPB20fixed__choose__pivotN7sort__2S1037GsE(_env, a, b);
  _M0FPB20fixed__choose__pivotN7sort__2S1037GsE(_env, b, c);
  _M0FPB20fixed__choose__pivotN7sort__2S1037GsE(_env, a, b);
}
function _M0FPB20fixed__choose__pivotGsE(arr) {
  const len = arr.end - arr.start | 0;
  const swaps = new _M0TPB8MutLocalGiE(0);
  const b = Math.imul(len / 4 | 0, 2) | 0;
  if (len >= 8) {
    const a = Math.imul(len / 4 | 0, 1) | 0;
    const c = Math.imul(len / 4 | 0, 3) | 0;
    const _env = { _0: swaps, _1: arr };
    if (len > 50) {
      _M0FPB20fixed__choose__pivotN7sort__3S1038GsE(_env, a - 1 | 0, a, a + 1 | 0);
      _M0FPB20fixed__choose__pivotN7sort__3S1038GsE(_env, b - 1 | 0, b, b + 1 | 0);
      _M0FPB20fixed__choose__pivotN7sort__3S1038GsE(_env, c - 1 | 0, c, c + 1 | 0);
    }
    _M0FPB20fixed__choose__pivotN7sort__3S1038GsE(_env, a, b, c);
  }
  if (swaps.val === 12) {
    _M0MPC15array12MutArrayView14rev__in__placeGsE(arr);
    return { _0: (len - b | 0) - 1 | 0, _1: true };
  } else {
    return { _0: b, _1: swaps.val === 0 };
  }
}
function _M0FPB17fixed__sift__downGsE(arr, index) {
  const len = arr.end - arr.start | 0;
  let _tmp = index;
  let _tmp$2 = (Math.imul(index, 2) | 0) + 1 | 0;
  while (true) {
    const index$2 = _tmp;
    const child = _tmp$2;
    if (child < len) {
      const child$2 = (child + 1 | 0) < len && _M0IP016_24default__implPB7Compare2ltGsE(arr.buf[arr.start + child | 0], arr.buf[arr.start + (child + 1 | 0) | 0]) ? child + 1 | 0 : child;
      if (_M0IP016_24default__implPB7Compare2geGsE(arr.buf[arr.start + index$2 | 0], arr.buf[arr.start + child$2 | 0])) {
        return undefined;
      }
      _M0MPC15array12MutArrayView4swapGsE(arr, index$2, child$2);
      _tmp = child$2;
      _tmp$2 = (Math.imul(child$2, 2) | 0) + 1 | 0;
      continue;
    } else {
      return;
    }
  }
}
function _M0FPB17fixed__heap__sortGsE(arr) {
  const len = arr.end - arr.start | 0;
  const _bind = len / 2 | 0;
  let _tmp = _bind - 1 | 0;
  let _tmp$2 = _bind > 0;
  while (true) {
    const i = _tmp;
    const _more = _tmp$2;
    if (_more) {
      _M0FPB17fixed__sift__downGsE(arr, i);
      _tmp = i - 1 | 0;
      _tmp$2 = i > 0;
      continue;
    } else {
      break;
    }
  }
  let _tmp$3 = len - 1 | 0;
  let _tmp$4 = len > 1;
  while (true) {
    const i = _tmp$3;
    const _more = _tmp$4;
    if (_more) {
      _M0MPC15array12MutArrayView4swapGsE(arr, 0, i);
      _M0FPB17fixed__sift__downGsE(_M0MPC15array12MutArrayView5sliceGsE(arr, 0, i), 0);
      _tmp$3 = i - 1 | 0;
      _tmp$4 = i > 1;
      continue;
    } else {
      return;
    }
  }
}
function _M0FPB16fixed__partitionGsE(arr, pivot_index) {
  _M0MPC15array12MutArrayView4swapGsE(arr, pivot_index, (arr.end - arr.start | 0) - 1 | 0);
  const pivot = arr.buf[arr.start + ((arr.end - arr.start | 0) - 1 | 0) | 0];
  const _bind = (arr.end - arr.start | 0) - 1 | 0;
  let _tmp = 0;
  let _tmp$2 = 0;
  let _tmp$3 = true;
  while (true) {
    const j = _tmp;
    const i = _tmp$2;
    const partitioned = _tmp$3;
    if (j < _bind) {
      if (_M0IP016_24default__implPB7Compare2ltGsE(arr.buf[arr.start + j | 0], pivot)) {
        if (i !== j) {
          _M0MPC15array12MutArrayView4swapGsE(arr, i, j);
          _tmp = j + 1 | 0;
          _tmp$2 = i + 1 | 0;
          _tmp$3 = false;
          continue;
        } else {
          _tmp = j + 1 | 0;
          _tmp$2 = i + 1 | 0;
          continue;
        }
      } else {
        _tmp = j + 1 | 0;
        continue;
      }
    } else {
      _M0MPC15array12MutArrayView4swapGsE(arr, i, (arr.end - arr.start | 0) - 1 | 0);
      return { _0: i, _1: partitioned };
    }
  }
}
function _M0FPB24fixed__try__bubble__sortGsE(arr) {
  const _bind = arr.end - arr.start | 0;
  let _tmp = 1;
  let _tmp$2 = 0;
  while (true) {
    const i = _tmp;
    const tries = _tmp$2;
    if (i < _bind) {
      let sorted;
      let _tmp$3 = i;
      let _tmp$4 = true;
      while (true) {
        const j = _tmp$3;
        const sorted$2 = _tmp$4;
        if (j > 0 && _M0IP016_24default__implPB7Compare2gtGsE(arr.buf[arr.start + (j - 1 | 0) | 0], arr.buf[arr.start + j | 0])) {
          _M0MPC15array12MutArrayView4swapGsE(arr, j, j - 1 | 0);
          _tmp$3 = j - 1 | 0;
          _tmp$4 = false;
          continue;
        } else {
          sorted = sorted$2;
          break;
        }
      }
      if (!sorted) {
        const tries$2 = tries + 1 | 0;
        if (tries$2 > 8) {
          return false;
        }
        _tmp = i + 1 | 0;
        _tmp$2 = tries$2;
        continue;
      } else {
        _tmp = i + 1 | 0;
        continue;
      }
    } else {
      return true;
    }
  }
}
function _M0FPB18fixed__quick__sortGsE(arr, pred, limit) {
  let _tmp = limit;
  let _tmp$2 = arr;
  let _tmp$3 = pred;
  let _tmp$4 = true;
  let _tmp$5 = true;
  while (true) {
    const limit$2 = _tmp;
    const arr$2 = _tmp$2;
    const pred$2 = _tmp$3;
    const was_partitioned = _tmp$4;
    const balanced = _tmp$5;
    const len = arr$2.end - arr$2.start | 0;
    if (len <= 16) {
      if (len >= 2) {
        _M0FPB19fixed__bubble__sortGsE(arr$2);
      }
      return undefined;
    }
    if (limit$2 === 0) {
      _M0FPB17fixed__heap__sortGsE(arr$2);
      return undefined;
    }
    const _bind = _M0FPB20fixed__choose__pivotGsE(arr$2);
    const _pivot_index = _bind._0;
    const _likely_sorted = _bind._1;
    if (was_partitioned && (balanced && _likely_sorted)) {
      if (_M0FPB24fixed__try__bubble__sortGsE(arr$2)) {
        return undefined;
      }
    }
    const _bind$2 = _M0FPB16fixed__partitionGsE(arr$2, _pivot_index);
    const _pivot = _bind$2._0;
    const _partitioned = _bind$2._1;
    const _p = len - _pivot | 0;
    const balanced$2 = (_pivot > _p ? _p : _pivot) >= (len / 8 | 0);
    const limit$3 = !balanced$2 ? limit$2 - 1 | 0 : limit$2;
    if (pred$2 === undefined) {
    } else {
      const _Some = pred$2;
      const _p$2 = _Some;
      if (_p$2 === arr$2.buf[arr$2.start + _pivot | 0]) {
        let i;
        let _tmp$6 = _pivot;
        while (true) {
          const i$2 = _tmp$6;
          if (i$2 < len && _p$2 === arr$2.buf[arr$2.start + i$2 | 0]) {
            _tmp$6 = i$2 + 1 | 0;
            continue;
          } else {
            i = i$2;
            break;
          }
        }
        _tmp = limit$3;
        _tmp$2 = _M0MPC15array12MutArrayView5sliceGsE(arr$2, i, len);
        _tmp$4 = _partitioned;
        _tmp$5 = balanced$2;
        continue;
      }
    }
    const left = _M0MPC15array12MutArrayView5sliceGsE(arr$2, 0, _pivot);
    const right = _M0MPC15array12MutArrayView5sliceGsE(arr$2, _pivot + 1 | 0, len);
    if ((left.end - left.start | 0) < (right.end - right.start | 0)) {
      _M0FPB18fixed__quick__sortGsE(left, pred$2, limit$3);
      _tmp = limit$3;
      _tmp$2 = right;
      _tmp$3 = arr$2.buf[arr$2.start + _pivot | 0];
      _tmp$4 = _partitioned;
      _tmp$5 = balanced$2;
      continue;
    } else {
      _M0FPB18fixed__quick__sortGsE(right, arr$2.buf[arr$2.start + _pivot | 0], limit$3);
      _tmp = limit$3;
      _tmp$2 = left;
      _tmp$4 = _partitioned;
      _tmp$5 = balanced$2;
      continue;
    }
  }
}
function _M0MPC15array12MutArrayView4sortGsE(self) {
  _M0FPB18fixed__quick__sortGsE(self, undefined, _M0FPB17fixed__get__limit(self.end - self.start | 0));
}
function _M0MPC15array5Array4sortGsE(self) {
  const _bind = self.len;
  _M0MPC15array12MutArrayView4sortGsE(new _M0TPB12MutArrayViewGsE(self.buf, 0, _bind));
}
function _M0MPC15array5Array12unsafe__blitGUssEE(dst, dst_offset, src, src_offset, len) {
  _M0MPC15array10FixedArray12unsafe__blitGRPB17UnsafeMaybeUninitGsEE(dst.buf, dst_offset, src.buf, src_offset, len);
}
function _M0MPC15array5Array17reserve__capacityGsE(self, capacity) {
  if (_M0MPC15array5Array8capacityGUsRP45actql5actql20client__wire__policy6export9WireValueEE(self) >= capacity) {
    return undefined;
  }
  _M0MPC15array5Array14resize__bufferGUsRP45actql5actql20client__wire__policy6export9WireValueEE(self, capacity);
}
function _M0MPC15array5Array4copyGUssEE(self) {
  const len = self.len;
  if (len === 0) {
    return new _M0TPB5ArrayGUssEE([], 0);
  }
  const arr = _M0MPC15array5Array20unsafe__make__uninitGUssEE(len);
  _M0MPC15array5Array12unsafe__blitGUssEE(arr, 0, self, 0, len);
  return arr;
}
function _M0MPC15array5Array8containsGdE(self, value) {
  const _bind = self.len;
  const _bind$2 = self.buf;
  let _tmp = 0;
  while (true) {
    const _ = _tmp;
    if (_ < _bind) {
      const v = _bind$2[_];
      if (v === value) {
        return true;
      }
      _tmp = _ + 1 | 0;
      continue;
    } else {
      return false;
    }
  }
}
function _M0MPC15array5Array8containsGRP45actql5actql20client__wire__policy6export13OwnerIdentityE(self, value) {
  const _bind = self.len;
  const _bind$2 = self.buf;
  let _tmp = 0;
  while (true) {
    const _ = _tmp;
    if (_ < _bind) {
      const v = _bind$2[_];
      if (v.kind === value.kind && v.scope === value.scope && v.stream === value.stream) {
        return true;
      }
      _tmp = _ + 1 | 0;
      continue;
    } else {
      return false;
    }
  }
}
function _M0MPC15array5Array9rev__iterGURP45actql5actql20client__wire__policy6export13OwnerIdentityRP45actql5actql20client__wire__policy6export9WireValueEE(self) {
  return _M0MPC15array9ArrayView9rev__iterGURP45actql5actql20client__wire__policy6export13OwnerIdentityRP45actql5actql20client__wire__policy6export9WireValueEE(new _M0TPB9ArrayViewGURP45actql5actql20client__wire__policy6export13OwnerIdentityRP45actql5actql20client__wire__policy6export9WireValueEE(self.buf, 0, self.len));
}
function _M0MPC15array5Array10push__iterGsE(self, iter) {
  const _bind = iter.size_hint;
  if (_bind === undefined) {
  } else {
    const _Some = _bind;
    const _n = _Some;
    _M0MPC15array5Array17reserve__capacityGsE(self, self.len + _n | 0);
  }
  while (true) {
    const _bind$2 = _M0MPB4Iter4nextGRP35actql5actql20client__wire__policy16ObservationLimitGdEE(iter);
    if (_bind$2 === undefined) {
      return;
    } else {
      const _Some = _bind$2;
      const _x = _Some;
      _M0MPC15array5Array4pushGUsRP45actql5actql20client__wire__policy6export9WireValueEE(self, _x);
      continue;
    }
  }
}
function _M0FPC28encoding4utf814encode_2einner(str, bom) {
  return _M0FPC28encoding4utf816encode__utf8__js(str.str, str.start, str.end - str.start | 0, bom);
}
function _M0FPC111sorted__set6heightGsE(node) {
  if (node === undefined) {
    return 0;
  } else {
    const _Some = node;
    const _x = _Some;
    const _height = _x.height;
    return _height;
  }
}
function _M0FPC111sorted__set16new__sorted__setGsE() {
  return new _M0TPC111sorted__set9SortedSetGsE(undefined, 0);
}
function _M0FPC111sorted__set10height__geGsE(x1, x2) {
  let h1;
  let h2;
  _L: {
    if (x1 === undefined) {
      if (x2 === undefined) {
        h1 = 0;
        h2 = 0;
        break _L;
      } else {
        const _Some = x2;
        const _x = _Some;
        const _h2 = _x.height;
        h1 = 0;
        h2 = _h2;
        break _L;
      }
    } else {
      const _Some = x1;
      const _x = _Some;
      const _h1 = _x.height;
      if (x2 === undefined) {
        h1 = _h1;
        h2 = 0;
        break _L;
      } else {
        const _Some$2 = x2;
        const _x$2 = _Some$2;
        const _h2 = _x$2.height;
        h1 = _h1;
        h2 = _h2;
        break _L;
      }
    }
  }
  return h1 >= h2;
}
function _M0MPC111sorted__set4Node14update__heightGsE(self) {
  const _p = _M0FPC111sorted__set6heightGsE(self.left);
  const _p$2 = _M0FPC111sorted__set6heightGsE(self.right);
  self.height = 1 + (_p > _p$2 ? _p : _p$2) | 0;
}
function _M0FPC111sorted__set9rotate__lGsE(n) {
  const _p = n.right;
  let r;
  if (_p === undefined) {
    r = $panic();
  } else {
    const _p$2 = _p;
    r = _p$2;
  }
  n.right = r.left;
  _M0MPC111sorted__set4Node14update__heightGsE(n);
  r.left = n;
  _M0MPC111sorted__set4Node14update__heightGsE(r);
  return r;
}
function _M0FPC111sorted__set9rotate__rGsE(n) {
  const _p = n.left;
  let l;
  if (_p === undefined) {
    l = $panic();
  } else {
    const _p$2 = _p;
    l = _p$2;
  }
  n.left = l.right;
  _M0MPC111sorted__set4Node14update__heightGsE(n);
  l.right = n;
  _M0MPC111sorted__set4Node14update__heightGsE(l);
  return l;
}
function _M0FPC111sorted__set10rotate__lrGsE(n) {
  const _p = n.left;
  let l;
  if (_p === undefined) {
    l = $panic();
  } else {
    const _p$2 = _p;
    l = _p$2;
  }
  const v = _M0FPC111sorted__set9rotate__lGsE(l);
  n.left = v;
  return _M0FPC111sorted__set9rotate__rGsE(n);
}
function _M0FPC111sorted__set10rotate__rlGsE(n) {
  const _p = n.right;
  let r;
  if (_p === undefined) {
    r = $panic();
  } else {
    const _p$2 = _p;
    r = _p$2;
  }
  const v = _M0FPC111sorted__set9rotate__rGsE(r);
  n.right = v;
  return _M0FPC111sorted__set9rotate__lGsE(n);
}
function _M0FPC111sorted__set7balanceGsE(root) {
  const l = root.left;
  const r = root.right;
  const hl = _M0FPC111sorted__set6heightGsE(l);
  const hr = _M0FPC111sorted__set6heightGsE(r);
  let new_root;
  if (hl > (hr + 1 | 0)) {
    let _bind;
    if (l === undefined) {
      _bind = $panic();
    } else {
      const _p = l;
      _bind = _p;
    }
    const _ll = _bind.left;
    const _lr = _bind.right;
    new_root = _M0FPC111sorted__set10height__geGsE(_ll, _lr) ? _M0FPC111sorted__set9rotate__rGsE(root) : _M0FPC111sorted__set10rotate__lrGsE(root);
  } else {
    if (hr > (hl + 1 | 0)) {
      let _bind;
      if (r === undefined) {
        _bind = $panic();
      } else {
        const _p = r;
        _bind = _p;
      }
      const _rl = _bind.left;
      const _rr = _bind.right;
      new_root = _M0FPC111sorted__set10height__geGsE(_rr, _rl) ? _M0FPC111sorted__set9rotate__lGsE(root) : _M0FPC111sorted__set10rotate__rlGsE(root);
    } else {
      new_root = root;
    }
  }
  _M0MPC111sorted__set4Node14update__heightGsE(new_root);
  return new_root;
}
function _M0FPC111sorted__set17new__node_2einnerGsE(value, left, right, height) {
  return new _M0TPC111sorted__set4NodeGsE(value, left, right, height);
}
function _M0FPC111sorted__set9new__nodeGsE(value, left$46$opt, right$46$opt, height$46$opt) {
  let left;
  if (left$46$opt.$tag === 1) {
    const _Some = left$46$opt;
    left = _Some._0;
  } else {
    left = undefined;
  }
  let right;
  if (right$46$opt.$tag === 1) {
    const _Some = right$46$opt;
    right = _Some._0;
  } else {
    right = undefined;
  }
  let height;
  if (height$46$opt === undefined) {
    height = 1;
  } else {
    const _Some = height$46$opt;
    height = _Some;
  }
  return _M0FPC111sorted__set17new__node_2einnerGsE(value, left, right, height);
}
function _M0FPC111sorted__set9add__nodeGsE(root, value) {
  if (root === undefined) {
    return { _0: _M0FPC111sorted__set9new__nodeGsE(value, _M0DTPC16option6OptionGORPC111sorted__set4NodeGsEE4None__, _M0DTPC16option6OptionGORPC111sorted__set4NodeGsEE4None__, undefined), _1: true };
  } else {
    const _Some = root;
    const _n = _Some;
    const comp = _M0IPC16string6StringPB7Compare7compare(value, _n.value);
    if (comp === 0) {
      return { _0: _n, _1: false };
    } else {
      const l = _n.left;
      const r = _n.right;
      if (comp < 0) {
        const _bind = _M0FPC111sorted__set9add__nodeGsE(l, value);
        const _nl = _bind._0;
        const _inserted = _bind._1;
        _n.left = _nl;
        return { _0: _M0FPC111sorted__set7balanceGsE(_n), _1: _inserted };
      } else {
        const _bind = _M0FPC111sorted__set9add__nodeGsE(r, value);
        const _nr = _bind._0;
        const _inserted = _bind._1;
        _n.right = _nr;
        return { _0: _M0FPC111sorted__set7balanceGsE(_n), _1: _inserted };
      }
    }
  }
}
function _M0MPC111sorted__set9SortedSet6insertGsE(self, value) {
  const _bind = _M0FPC111sorted__set9add__nodeGsE(self.root, value);
  const _new_root = _bind._0;
  const _inserted = _bind._1;
  if (_M0IP016_24default__implPB2Eq10not__equalGORPC111sorted__set4NodeGsEE(self.root, _new_root)) {
    self.root = _new_root;
  }
  if (_inserted) {
    self.size = self.size + 1 | 0;
    return;
  } else {
    return;
  }
}
function _M0MPC111sorted__set9SortedSet9SortedSetGsE(array) {
  const set = _M0FPC111sorted__set16new__sorted__setGsE();
  const _bind = array.end - array.start | 0;
  let _tmp = 0;
  while (true) {
    const _ = _tmp;
    if (_ < _bind) {
      const x = array.buf[array.start + _ | 0];
      _M0MPC111sorted__set9SortedSet6insertGsE(set, x);
      _tmp = _ + 1 | 0;
      continue;
    } else {
      break;
    }
  }
  return set;
}
function _M0MPC111sorted__set9SortedSet8containsGsE(self, value) {
  const _bind = self.root;
  let _tmp = _bind;
  while (true) {
    const root = _tmp;
    if (root === undefined) {
      return false;
    } else {
      const _Some = root;
      const _node = _Some;
      const compare_result = _M0IPC16string6StringPB7Compare7compare(value, _node.value);
      if (compare_result === 0) {
        return true;
      } else {
        if (compare_result < 0) {
          _tmp = _node.left;
          continue;
        } else {
          _tmp = _node.right;
          continue;
        }
      }
    }
  }
}
function _M0FP35actql5actql18check__environment38model__http__chat__accepts__completion(streaming, completion_basis, has_sdk) {
  return !streaming() && (completion_basis() === "generation_finish" && !has_sdk());
}
function _M0FP35actql5actql20client__wire__policy21request__text_2einner(value, maximum) {
  if (value === "" || value.length > maximum) {
    return false;
  }
  const _bind = value.length;
  let _tmp = 0;
  while (true) {
    const i = _tmp;
    if (i < _bind) {
      const unit = i >>> 0 < value.length ? value.charCodeAt(i) : $oob();
      if (unit < 32 || unit === 127) {
        return false;
      }
      _tmp = i + 1 | 0;
      continue;
    } else {
      break;
    }
  }
  return true;
}
function _M0FP35actql5actql20client__wire__policy28valid__wait__condition__text(value) {
  return _M0FP35actql5actql20client__wire__policy21request__text_2einner(value, 128);
}
function _M0FP35actql5actql20client__wire__policy21valid__wait__revision(value) {
  return value >= 0 && (value <= 9007199254740991 && _M0MPC16double6Double5floor(value) === value);
}
function _M0MP35actql5actql20client__wire__policy11ReplyFields10same__textGRP45actql5actql20client__wire__policy6export9WireValueE(self, left, right, key) {
  const _func = self.text;
  const _bind = _func(left, key);
  if (_bind === undefined) {
    return false;
  } else {
    const _Some = _bind;
    const _value = _Some;
    const _func$2 = self.text;
    return _M0IPC16option6OptionPB2Eq5equalGsE(_func$2(right, key), _value);
  }
}
function _M0MP35actql5actql20client__wire__policy11ReplyFields16same__submissionGRP45actql5actql20client__wire__policy6export9WireValueE(self, left, right) {
  if (_M0MP35actql5actql20client__wire__policy11ReplyFields10same__textGRP45actql5actql20client__wire__policy6export9WireValueE(self, left, right, "nonce")) {
    const _func = self.field;
    const _bind = _func(left, "epoch");
    if (_bind.$tag === 1) {
      const _Some = _bind;
      const _original = _Some._0;
      const _func$2 = self.field;
      const _bind$2 = _func$2(right, "epoch");
      if (_bind$2.$tag === 1) {
        const _Some$2 = _bind$2;
        const _actual = _Some$2._0;
        let _bind_buf = ["version", "authorityScopeCid", "epochNonce", "authenticator"];
        let _bind_len = 4;
        const _bind$3 = _bind_len;
        const _bind$4 = _bind_buf;
        let _tmp = 0;
        while (true) {
          const _ = _tmp;
          if (_ < _bind$3) {
            const key = _bind$4[_];
            if (!_M0MP35actql5actql20client__wire__policy11ReplyFields10same__textGRP45actql5actql20client__wire__policy6export9WireValueE(self, _original, _actual, key)) {
              return false;
            }
            _tmp = _ + 1 | 0;
            continue;
          } else {
            break;
          }
        }
        let _bind_buf$2 = ["notBefore", "expiresAt"];
        let _bind_len$2 = 2;
        const _bind$5 = _bind_len$2;
        const _bind$6 = _bind_buf$2;
        let _tmp$2 = 0;
        while (true) {
          const _ = _tmp$2;
          if (_ < _bind$5) {
            const key = _bind$6[_];
            _L: {
              _L$2: {
                const _func$3 = self.number;
                const _bind$7 = _func$3(_original, key);
                if (_bind$7.$tag === 1) {
                  const _Some$3 = _bind$7;
                  const _n = _Some$3._0;
                  const _func$4 = self.number;
                  if (_M0IPC16option6OptionPB2Eq5equalGdE(_func$4(_actual, key), new _M0DTPC16option6OptionGdE4Some(_n))) {
                  } else {
                    break _L$2;
                  }
                } else {
                  break _L$2;
                }
                break _L;
              }
              return false;
            }
            _tmp$2 = _ + 1 | 0;
            continue;
          } else {
            break;
          }
        }
        return true;
      } else {
        return false;
      }
    } else {
      return false;
    }
  } else {
    return false;
  }
}
function _M0MP35actql5actql20client__wire__policy11ReplyFields5scopeGRP45actql5actql20client__wire__policy6export9WireValueE(self, reference) {
  const _func = self.field;
  return _M0MPC16option6Option4bindGRP45actql5actql20client__wire__policy6export9WireValuesE(_func(reference, "epoch"), (epoch) => {
    const _func$2 = self.text;
    return _func$2(epoch, "authorityScopeCid");
  });
}
function _M0MP35actql5actql20client__wire__policy11ReplyFields7restartGRP45actql5actql20client__wire__policy6export9WireValueE(self, prior, fresh) {
  const _bind = _M0MP35actql5actql20client__wire__policy11ReplyFields5scopeGRP45actql5actql20client__wire__policy6export9WireValueE(self, prior);
  if (_bind === undefined) {
    return false;
  } else {
    const _Some = _bind;
    const _scope = _Some;
    if (_M0IPC16option6OptionPB2Eq5equalGsE(_M0MP35actql5actql20client__wire__policy11ReplyFields5scopeGRP45actql5actql20client__wire__policy6export9WireValueE(self, fresh), _scope)) {
      const _func = self.field;
      const _bind$2 = _func(prior, "epoch");
      let _tmp;
      if (_bind$2.$tag === 1) {
        const _Some$2 = _bind$2;
        const _old_epoch = _Some$2._0;
        const _func$2 = self.field;
        const _bind$3 = _func$2(fresh, "epoch");
        if (_bind$3.$tag === 1) {
          const _Some$3 = _bind$3;
          const _new_epoch = _Some$3._0;
          const _func$3 = self.number;
          const _bind$4 = _func$3(_old_epoch, "expiresAt");
          if (_bind$4.$tag === 1) {
            const _Some$4 = _bind$4;
            const _before = _Some$4._0;
            const _func$4 = self.number;
            const _bind$5 = _func$4(_new_epoch, "expiresAt");
            if (_bind$5.$tag === 1) {
              const _Some$5 = _bind$5;
              const _after = _Some$5._0;
              _tmp = _before < _after;
            } else {
              _tmp = false;
            }
          } else {
            _tmp = false;
          }
        } else {
          _tmp = false;
        }
      } else {
        _tmp = false;
      }
      return _tmp;
    } else {
      return false;
    }
  }
}
function _M0MP35actql5actql20client__wire__policy16SubmissionReader7matchesGRP45actql5actql20client__wire__policy6export9WireValueE(self, actual, expected) {
  const _func = self.reference;
  if (_func(actual)) {
    let _tmp;
    const _func$2 = self.reference;
    if (_func$2(expected)) {
      _tmp = _M0MP35actql5actql20client__wire__policy11ReplyFields16same__submissionGRP45actql5actql20client__wire__policy6export9WireValueE(self.read, actual, expected);
    } else {
      _tmp = false;
    }
    return _tmp;
  } else {
    return false;
  }
}
function _M0MP35actql5actql20client__wire__policy16SubmissionReader16history__matchesGRP45actql5actql20client__wire__policy6export9WireValueE(self, actual, expected) {
  const read = self.read;
  if (actual.$tag === 0) {
    if (expected.$tag === 0) {
      return true;
    } else {
      return false;
    }
  } else {
    const _Some = actual;
    const _a = _Some._0;
    if (expected.$tag === 1) {
      const _Some$2 = expected;
      const _b = _Some$2._0;
      if (_M0MP35actql5actql20client__wire__policy11ReplyFields10same__textGRP45actql5actql20client__wire__policy6export9WireValueE(read, _a, _b, "acknowledgement")) {
        const _func = read.field;
        const _bind = _func(_a, "submissionRef");
        let _tmp;
        if (_bind.$tag === 1) {
          const _Some$3 = _bind;
          const _left = _Some$3._0;
          const _func$2 = read.field;
          const _bind$2 = _func$2(_b, "submissionRef");
          if (_bind$2.$tag === 1) {
            const _Some$4 = _bind$2;
            const _right = _Some$4._0;
            _tmp = _M0MP35actql5actql20client__wire__policy16SubmissionReader7matchesGRP45actql5actql20client__wire__policy6export9WireValueE(self, _left, _right);
          } else {
            _tmp = false;
          }
        } else {
          _tmp = false;
        }
        return _tmp;
      } else {
        return false;
      }
    } else {
      return false;
    }
  }
}
function _M0MP35actql5actql20client__wire__policy16SubmissionReader5factsGRP45actql5actql20client__wire__policy6export9WireValueE(self, value, selected, expected, intent, history) {
  const read = self.read;
  const _func = read.field;
  const actual = _func(value, "unresolvedHistory");
  const _func$2 = read.field;
  const _bind = _func$2(value, "submissionRef");
  if (_bind.$tag === 1) {
    const _Some = _bind;
    const _reference = _Some._0;
    if (_M0MP35actql5actql20client__wire__policy16SubmissionReader7matchesGRP45actql5actql20client__wire__policy6export9WireValueE(self, _reference, expected)) {
      _L: {
        if (intent === undefined) {
          break _L;
        } else {
          const _func$3 = read.text;
          if (_M0IPC16option6OptionPB2Eq5equalGsE(_func$3(value, "intentCid"), intent)) {
            break _L;
          } else {
            return false;
          }
        }
      }
      if (history.$tag === 0) {
        const _SubmittedHistory = history;
        const _sent = _SubmittedHistory._0;
        if (!_M0MP35actql5actql20client__wire__policy16SubmissionReader16history__matchesGRP45actql5actql20client__wire__policy6export9WireValueE(self, actual, _sent)) {
          return false;
        }
      }
      if (actual.$tag === 1) {
        const _Some$2 = actual;
        const _link = _Some$2._0;
        const _func$3 = self.restart;
        if (!_func$3(_link, expected)) {
          return false;
        }
      }
      const _func$3 = read.text;
      const _bind$2 = _func$3(value, "kind");
      if (_bind$2 === undefined) {
        return true;
      } else {
        const _Some$2 = _bind$2;
        const _x = _Some$2;
        switch (_x) {
          case "ready": {
            const _func$4 = read.field;
            const _bind$3 = _func$4(value, "admission");
            if (_bind$3.$tag === 1) {
              const _Some$3 = _bind$3;
              const _admission = _Some$3._0;
              const _func$5 = read.field;
              const _bind$4 = _func$5(_admission, "ref");
              if (_bind$4.$tag === 1) {
                const _Some$4 = _bind$4;
                const _run = _Some$4._0;
                const _bind$5 = _M0MP35actql5actql20client__wire__policy11ReplyFields5scopeGRP45actql5actql20client__wire__policy6export9WireValueE(read, expected);
                if (_bind$5 === undefined) {
                  return false;
                } else {
                  const _Some$5 = _bind$5;
                  const _scope = _Some$5;
                  const _func$6 = read.text;
                  if (_M0IPC16option6OptionPB2Eq5equalGsE(_func$6(_run, "authorityScopeCid"), _scope)) {
                    const _func$7 = self.admission;
                    return _func$7(_admission, selected);
                  } else {
                    return false;
                  }
                }
              } else {
                return false;
              }
            } else {
              return false;
            }
          }
          case "held": {
            const _func$5 = read.field;
            const _bind$4 = _func$5(value, "held");
            if (_bind$4.$tag === 1) {
              const _Some$3 = _bind$4;
              const _held = _Some$3._0;
              const _func$6 = read.text;
              const _bind$5 = _func$6(expected, "nonce");
              if (_bind$5 === undefined) {
                return false;
              } else {
                const _Some$4 = _bind$5;
                const _nonce = _Some$4;
                const _func$7 = self.connection;
                if (_func$7(selected)) {
                  const _func$8 = self.held;
                  return _func$8(_held, _nonce);
                } else {
                  return false;
                }
              }
            } else {
              return false;
            }
          }
          default: {
            return true;
          }
        }
      }
    } else {
      return false;
    }
  } else {
    return false;
  }
}
function _M0MP35actql5actql20client__wire__policy16SubmissionReader7outcomeGRP45actql5actql20client__wire__policy6export9WireValueE(self, value, selected, expected, intent, history) {
  const _func = self.valid_outcome;
  if (_func(value)) {
    const _func$2 = self.read.field;
    const _bind = _func$2(value, "checkObservation");
    if (_bind.$tag === 1) {
      const _Some = _bind;
      const _check = _Some._0;
      const _func$3 = self.check;
      if (!_func$3(_check)) {
        return false;
      }
    }
    return _M0MP35actql5actql20client__wire__policy16SubmissionReader5factsGRP45actql5actql20client__wire__policy6export9WireValueE(self, value, selected, expected, intent, history);
  } else {
    return false;
  }
}
function _M0MP35actql5actql20client__wire__policy16SubmissionReader6lookupGRP45actql5actql20client__wire__policy6export9WireValueE(self, value, selected, expected) {
  const _func = self.valid_lookup;
  if (_func(value)) {
    return _M0MP35actql5actql20client__wire__policy16SubmissionReader5factsGRP45actql5actql20client__wire__policy6export9WireValueE(self, value, selected, expected, undefined, _M0DTP35actql5actql20client__wire__policy17SubmissionHistoryGRP45actql5actql20client__wire__policy6export9WireValueE12SavedHistory__);
  } else {
    return false;
  }
}
function _M0MP35actql5actql20client__wire__policy16SubmissionReader16attempt__matchesGRP45actql5actql20client__wire__policy6export9WireValueE(self, value, expected) {
  const read = self.read;
  const _func = read.field;
  const _bind = _func(value, "attemptRef");
  if (_bind.$tag === 1) {
    const _Some = _bind;
    const _actual = _Some._0;
    const _func$2 = self.valid_attempt;
    if (_func$2(expected)) {
      let _tmp;
      const _func$3 = self.valid_attempt;
      if (_func$3(_actual)) {
        let _tmp$2;
        const _func$4 = read.text;
        if (_M0IPC16option6OptionPB2Eq5equalGsE(_func$4(expected, "operation"), _M0MP35actql5actql20client__wire__policy16SubmissionReader16attempt__matchesN6constrS1416GRP45actql5actql20client__wire__policy6export9WireValueE)) {
          _tmp$2 = _M0MP35actql5actql20client__wire__policy11ReplyFields10same__textGRP45actql5actql20client__wire__policy6export9WireValueE(read, _actual, expected, "operation") && _M0MP35actql5actql20client__wire__policy11ReplyFields10same__textGRP45actql5actql20client__wire__policy6export9WireValueE(read, _actual, expected, "attemptId");
        } else {
          _tmp$2 = false;
        }
        _tmp = _tmp$2;
      } else {
        _tmp = false;
      }
      return _tmp;
    } else {
      return false;
    }
  } else {
    return false;
  }
}
function _M0MP35actql5actql20client__wire__policy16SubmissionReader7attemptGRP45actql5actql20client__wire__policy6export9WireValueE(self, value, selected, expected, intent, attempt, history) {
  let _tmp;
  const _func = self.reference;
  if (_func(expected)) {
    _tmp = _M0MP35actql5actql20client__wire__policy16SubmissionReader16attempt__matchesGRP45actql5actql20client__wire__policy6export9WireValueE(self, value, attempt);
  } else {
    _tmp = false;
  }
  if (_tmp) {
    const read = self.read;
    const _func$2 = read.text;
    const kind = _func$2(value, "kind");
    _L: {
      _L$2: {
        if (kind === undefined) {
        } else {
          const _Some = kind;
          const _x = _Some;
          switch (_x) {
            case "recorded": {
              break _L$2;
            }
            case "already_satisfied": {
              break _L$2;
            }
          }
        }
        break _L;
      }
      const _func$3 = read.field;
      const _bind = _func$3(value, "outcome");
      let _tmp$2;
      if (_bind.$tag === 1) {
        const _Some = _bind;
        const _outcome = _Some._0;
        if (_M0MP35actql5actql20client__wire__policy16SubmissionReader7outcomeGRP45actql5actql20client__wire__policy6export9WireValueE(self, _outcome, selected, expected, intent, new _M0DTP35actql5actql20client__wire__policy17SubmissionHistoryGRP45actql5actql20client__wire__policy6export9WireValueE16SubmittedHistory(history))) {
          let _tmp$3;
          if (_M0IP016_24default__implPB2Eq10not__equalGOsE(kind, _M0MP35actql5actql20client__wire__policy16SubmissionReader7attemptN6constrS1428GRP45actql5actql20client__wire__policy6export9WireValueE)) {
            _tmp$3 = true;
          } else {
            const _func$4 = read.text;
            _tmp$3 = _M0IP016_24default__implPB2Eq10not__equalGOsE(_func$4(_outcome, "kind"), _M0MP35actql5actql20client__wire__policy16SubmissionReader7attemptN6constrS1429GRP45actql5actql20client__wire__policy6export9WireValueE);
          }
          _tmp$2 = _tmp$3;
        } else {
          _tmp$2 = false;
        }
      } else {
        _tmp$2 = false;
      }
      return _tmp$2;
    }
    let _tmp$2;
    if (_M0IPC16option6OptionPB2Eq5equalGsE(kind, _M0MP35actql5actql20client__wire__policy16SubmissionReader7attemptN6constrS1430GRP45actql5actql20client__wire__policy6export9WireValueE)) {
      const _func$3 = read.text;
      _tmp$2 = _M0IPC16option6OptionPB2Eq5equalGsE(_func$3(value, "reason"), _M0MP35actql5actql20client__wire__policy16SubmissionReader7attemptN6constrS1431GRP45actql5actql20client__wire__policy6export9WireValueE);
    } else {
      _tmp$2 = false;
    }
    if (_tmp$2) {
      return true;
    } else {
      const _func$3 = read.field;
      const _bind = _func$3(value, "submissionRef");
      let _tmp$3;
      if (_bind.$tag === 1) {
        const _Some = _bind;
        const _actual = _Some._0;
        if (_M0MP35actql5actql20client__wire__policy16SubmissionReader7matchesGRP45actql5actql20client__wire__policy6export9WireValueE(self, _actual, expected)) {
          const _func$4 = read.text;
          _tmp$3 = _M0IPC16option6OptionPB2Eq5equalGsE(_func$4(value, "intentCid"), intent);
        } else {
          _tmp$3 = false;
        }
      } else {
        _tmp$3 = false;
      }
      return _tmp$3;
    }
  } else {
    return false;
  }
}
function _M0MP35actql5actql20client__wire__policy16SubmissionReader14named__attemptGRP45actql5actql20client__wire__policy6export9WireValueE(self, value, selected, name, candidate, intent, attempt) {
  const read = self.read;
  let _tmp;
  const _func = self.connection;
  if (_func(selected)) {
    let _tmp$2;
    const _func$2 = self.reference;
    if (_func$2(candidate)) {
      let _tmp$3;
      if (_M0MP35actql5actql20client__wire__policy16SubmissionReader16attempt__matchesGRP45actql5actql20client__wire__policy6export9WireValueE(self, value, attempt)) {
        let _tmp$4;
        const _func$3 = read.text;
        if (_M0IPC16option6OptionPB2Eq5equalGsE(_func$3(value, "requestName"), name)) {
          const _func$4 = read.text;
          _tmp$4 = _M0IPC16option6OptionPB2Eq5equalGsE(_func$4(value, "intentCid"), intent);
        } else {
          _tmp$4 = false;
        }
        _tmp$3 = _tmp$4;
      } else {
        _tmp$3 = false;
      }
      _tmp$2 = _tmp$3;
    } else {
      _tmp$2 = false;
    }
    _tmp = _tmp$2;
  } else {
    _tmp = false;
  }
  if (_tmp) {
    const _func$2 = read.text;
    if (_M0IP016_24default__implPB2Eq10not__equalGOsE(_func$2(value, "kind"), _M0MP35actql5actql20client__wire__policy16SubmissionReader14named__attemptN6constrS1457GRP45actql5actql20client__wire__policy6export9WireValueE)) {
      return true;
    }
    const _func$3 = read.field;
    const _bind = _func$3(value, "outcome");
    if (_bind.$tag === 1) {
      const _Some = _bind;
      const _outcome = _Some._0;
      const _func$4 = read.field;
      const _bind$2 = _func$4(_outcome, "submissionRef");
      if (_bind$2.$tag === 1) {
        const _Some$2 = _bind$2;
        const _original = _Some$2._0;
        const _func$5 = self.reference;
        if (_func$5(_original)) {
          const _bind$3 = _M0MP35actql5actql20client__wire__policy11ReplyFields5scopeGRP45actql5actql20client__wire__policy6export9WireValueE(read, _original);
          if (_bind$3 === undefined) {
            return false;
          } else {
            const _Some$3 = _bind$3;
            const _scope = _Some$3;
            if (_M0IPC16option6OptionPB2Eq5equalGsE(_M0MP35actql5actql20client__wire__policy11ReplyFields5scopeGRP45actql5actql20client__wire__policy6export9WireValueE(read, candidate), _scope)) {
              const _func$6 = read.text;
              if (_M0IPC16option6OptionPB2Eq5equalGsE(_func$6(_outcome, "kind"), _M0MP35actql5actql20client__wire__policy16SubmissionReader14named__attemptN6constrS1458GRP45actql5actql20client__wire__policy6export9WireValueE)) {
                return _M0MP35actql5actql20client__wire__policy16SubmissionReader6lookupGRP45actql5actql20client__wire__policy6export9WireValueE(self, _outcome, selected, _original);
              } else {
                return _M0MP35actql5actql20client__wire__policy16SubmissionReader7outcomeGRP45actql5actql20client__wire__policy6export9WireValueE(self, _outcome, selected, _original, intent, _M0DTP35actql5actql20client__wire__policy17SubmissionHistoryGRP45actql5actql20client__wire__policy6export9WireValueE12SavedHistory__);
              }
            } else {
              return false;
            }
          }
        } else {
          return false;
        }
      } else {
        return false;
      }
    } else {
      return false;
    }
  } else {
    return false;
  }
}
function _M0FP35actql5actql20client__wire__policy9wire__cid(value) {
  if (value.length !== 71 || !_M0MPC16string6String11has__prefix(value, _M0FP35actql5actql20client__wire__policy9wire__cidN6recordS1485)) {
    return false;
  }
  let _tmp = 7;
  while (true) {
    const i = _tmp;
    if (i < 71) {
      const _bind = i >>> 0 < value.length ? value.charCodeAt(i) : $oob();
      if (_bind >= 97 && _bind <= 102) {
      } else {
        if (_bind >= 48 && _bind <= 57) {
        } else {
          return false;
        }
      }
      _tmp = i + 1 | 0;
      continue;
    } else {
      break;
    }
  }
  return true;
}
function _M0FP35actql5actql20client__wire__policy15request__limits() {
  return new _M0TP35actql5actql20client__wire__policy13RequestLimits(["json", "yaml", "aql-json", "aql-yaml", "aql", "aql-text", "sql"], _M0FP35actql5actql20client__wire__policy15request__limitsN6recordS1490, _M0FP35actql5actql20client__wire__policy15request__limitsN6recordS1491, _M0FP35actql5actql20client__wire__policy15request__limitsN6recordS1492, _M0FP35actql5actql20client__wire__policy15request__limitsN6recordS1493);
}
function _M0FP35actql5actql20client__wire__policy18workspace__matches(asserted, installed) {
  return asserted === undefined ? true : _M0FP35actql5actql20client__wire__policy21request__text_2einner(installed, 256) && _M0IPC16option6OptionPB2Eq5equalGsE(asserted, installed);
}
function _M0FP35actql5actql20client__wire__policy24valid__submission__label(text, bytes) {
  if (bytes > 256) {
    return false;
  }
  const _bind = text.length;
  let _tmp = 0;
  while (true) {
    const i = _tmp;
    if (i < _bind) {
      const unit = i >>> 0 < text.length ? text.charCodeAt(i) : $oob();
      if (unit >= 128 && unit <= 159) {
        return false;
      }
      _tmp = i + 1 | 0;
      continue;
    } else {
      break;
    }
  }
  return true;
}
function _M0FP35actql5actql20client__wire__policy15bounded_2einner(value, maximum, minimum) {
  return value >= minimum + 0 && (value <= maximum + 0 && _M0MPC16double6Double5floor(value) === value);
}
function _M0MP35actql5actql20client__wire__policy13RequestLimits20accepts__description(self, extent, kind) {
  const limits = self.description;
  let minimum;
  if (kind === 2) {
    minimum = 1024;
  } else {
    minimum = 1;
  }
  let maximum;
  if (kind === 0) {
    maximum = limits.maxWireBytes;
  } else {
    maximum = 65536;
  }
  return _M0FP35actql5actql20client__wire__policy15bounded_2einner(extent.bytes, maximum, minimum) && (_M0FP35actql5actql20client__wire__policy15bounded_2einner(extent.nodes, limits.maxNodes, 1) && _M0FP35actql5actql20client__wire__policy15bounded_2einner(extent.depth, limits.maxDepth, 1));
}
function _M0MP35actql5actql20client__wire__policy13RequestLimits15program_2einner(self, input, check) {
  switch (input.$tag) {
    case 0: {
      return true;
    }
    case 2: {
      return false;
    }
    default: {
      const _Source = input;
      const _text = _Source._0;
      const _format = _Source._1;
      const _declarations = _Source._2;
      const _well_formed = _Source._3;
      if (!(_text === "")) {
        let _tmp;
        if (!_M0MPC16string6String8contains(_text, _M0MP35actql5actql20client__wire__policy13RequestLimits15program_2einnerN6recordS1511)) {
          let _tmp$2;
          if (!check || _well_formed) {
            let _tmp$3;
            if (check || _declarations) {
              switch (_format) {
                case "aql": {
                  _tmp$3 = true;
                  break;
                }
                case "aql-text": {
                  _tmp$3 = true;
                  break;
                }
                case "sql": {
                  _tmp$3 = true;
                  break;
                }
                default: {
                  _tmp$3 = false;
                }
              }
            } else {
              _tmp$3 = _M0MPC15array10FixedArray8containsGsE(self.formats, _format);
            }
            _tmp$2 = _tmp$3;
          } else {
            _tmp$2 = false;
          }
          _tmp = _tmp$2;
        } else {
          _tmp = false;
        }
        return _tmp;
      } else {
        return false;
      }
    }
  }
}
function _M0FP35actql5actql20client__wire__policy24distinct__request__names(count, maximum, read) {
  if (count < 1 || count > maximum) {
    return false;
  }
  const _bind = [];
  const seen = _M0MPC111sorted__set9SortedSet9SortedSetGsE(new _M0TPB9ArrayViewGsE(_bind, 0, 0));
  let _tmp = 0;
  while (true) {
    const i = _tmp;
    if (i < count) {
      const name = read(i);
      if (!_M0FP35actql5actql20client__wire__policy21request__text_2einner(name, 256) || _M0MPC111sorted__set9SortedSet8containsGsE(seen, name)) {
        return false;
      }
      _M0MPC111sorted__set9SortedSet6insertGsE(seen, name);
      _tmp = i + 1 | 0;
      continue;
    } else {
      break;
    }
  }
  return true;
}
function _M0MP35actql5actql20client__wire__policy13RequestLimits7accepts(self, request) {
  switch (request.$tag) {
    case 0: {
      const _Submit = request;
      const _id = _Submit._0;
      const _input = _Submit._1;
      return _M0FP35actql5actql20client__wire__policy21request__text_2einner(_id, 256) && _M0MP35actql5actql20client__wire__policy13RequestLimits15program_2einner(self, _input, false);
    }
    case 1: {
      const _Intent = request;
      const _nonce = _Intent._0;
      const _cid = _Intent._1;
      const _attempt = _Intent._2;
      const _input$2 = _Intent._3;
      const _parameters = _Intent._4;
      return _attempt === "submit" && (_M0FP35actql5actql20client__wire__policy21request__text_2einner(_nonce, 256) && (_M0FP35actql5actql20client__wire__policy9wire__cid(_cid) && (_parameters && _M0MP35actql5actql20client__wire__policy13RequestLimits15program_2einner(self, _input$2, false))));
    }
    case 2: {
      const _Check = request;
      const _scope = _Check._0;
      const _input$3 = _Check._1;
      const _parameters$2 = _Check._2;
      return (_scope === "template_only" || _scope === "bound_input" && _parameters$2) && _M0MP35actql5actql20client__wire__policy13RequestLimits15program_2einner(self, _input$3, true);
    }
    case 3: {
      const _Plan = request;
      const _input$4 = _Plan._0;
      const _parameters$3 = _Plan._1;
      const _extent = _Plan._2;
      return _parameters$3 && (_M0MP35actql5actql20client__wire__policy13RequestLimits20accepts__description(self, _extent, 1) && _M0MP35actql5actql20client__wire__policy13RequestLimits15program_2einner(self, _input$4, false));
    }
    case 4: {
      const _Interactive = request;
      const _target = _Interactive._0;
      const _read = _Interactive._1;
      const _extent$2 = _Interactive._2;
      if (_M0MP35actql5actql20client__wire__policy13RequestLimits20accepts__description(self, _extent$2, 2)) {
        let _tmp;
        switch (_read.$tag) {
          case 0: {
            _tmp = true;
            break;
          }
          case 1: {
            const _Sample = _read;
            const _next = _Sample._0;
            const _role = _Sample._1;
            const _by = _Sample._2;
            const _port = _Sample._3;
            _tmp = !_next || _role === "input" && (_by === "id" && _port);
            break;
          }
          case 2: {
            const _LookupControl = _read;
            const _original = _LookupControl._0;
            const _id$2 = _LookupControl._1;
            _tmp = _target.namespace_id === _original.namespace_id && _target.authority_scope_cid === _original.authority_scope_cid && _target.run_definition_cid === _original.run_definition_cid && _M0FP35actql5actql20client__wire__policy21request__text_2einner(_id$2, 256);
            break;
          }
          default: {
            const _Resume = _read;
            const _original$2 = _Resume._0;
            const _id$3 = _Resume._1;
            const _operation = _Resume._2;
            const _unguarded = _Resume._3;
            const _until = _Resume._4;
            _tmp = _target.namespace_id === _original$2.namespace_id && _target.authority_scope_cid === _original$2.authority_scope_cid && _target.run_definition_cid === _original$2.run_definition_cid && (_M0FP35actql5actql20client__wire__policy21request__text_2einner(_id$3, 256) && (_operation === "resume" && (_unguarded && (_until === "step" || _until === "terminal"))));
          }
        }
        return _tmp;
      } else {
        return false;
      }
    }
    case 5: {
      const _RequestId = request;
      const _id$2 = _RequestId._0;
      return _M0FP35actql5actql20client__wire__policy21request__text_2einner(_id$2, 256);
    }
    case 6: {
      const _Resources = request;
      const _connection = _Resources._0;
      const _query = _Resources._1;
      const _limit = _Resources._2;
      return _M0FP35actql5actql20client__wire__policy21request__text_2einner(_connection, 256) && ((_query === "" || _M0FP35actql5actql20client__wire__policy21request__text_2einner(_query, self.resources.maxQueryLength)) && _M0FP35actql5actql20client__wire__policy15bounded_2einner(_limit, self.resources.maxListItems, 1));
    }
    case 7: {
      const _Inspect = request;
      const _connection$2 = _Inspect._0;
      const _resource = _Inspect._1;
      const _bytes = _Inspect._2;
      return _M0FP35actql5actql20client__wire__policy21request__text_2einner(_connection$2, 256) && (_M0FP35actql5actql20client__wire__policy21request__text_2einner(_resource, 256) && _M0FP35actql5actql20client__wire__policy15bounded_2einner(_bytes, self.resources.maxInspectBytes, 1));
    }
    case 8: {
      const _Peek = request;
      const _connection$3 = _Peek._0;
      const _resource$2 = _Peek._1;
      const _rows = _Peek._2;
      const _bytes$2 = _Peek._3;
      const _count = _Peek._4;
      const _field = _Peek._5;
      return _M0FP35actql5actql20client__wire__policy21request__text_2einner(_connection$3, 256) && (_M0FP35actql5actql20client__wire__policy21request__text_2einner(_resource$2, 256) && (_M0FP35actql5actql20client__wire__policy15bounded_2einner(_rows, self.resources.maxPeekRows, 1) && (_M0FP35actql5actql20client__wire__policy15bounded_2einner(_bytes$2, self.resources.maxPeekBytes, 1) && _M0FP35actql5actql20client__wire__policy24distinct__request__names(_count, self.resources.maxPeekFields, _field))));
    }
    case 9: {
      const _Checkpoints = request;
      const _after = _Checkpoints._0;
      const _limit$2 = _Checkpoints._1;
      return _M0FP35actql5actql20client__wire__policy15bounded_2einner(_limit$2, self.checkpoints.maxPageItems, 1) && (_after === "" || _M0FP35actql5actql20client__wire__policy21request__text_2einner(_after, self.checkpoints.maxCursorLength));
    }
    case 10: {
      const _Review = request;
      const _cid$2 = _Review._0;
      const _bytes$3 = _Review._1;
      return _M0FP35actql5actql20client__wire__policy9wire__cid(_cid$2) && _M0FP35actql5actql20client__wire__policy15bounded_2einner(_bytes$3, self.checkpoints.maxReviewBytes, 1);
    }
    case 11: {
      const _Resolve = request;
      const _count$2 = _Resolve._0;
      const _checkpoint = _Resolve._1;
      return _M0FP35actql5actql20client__wire__policy24distinct__request__names(_count$2, self.checkpoints.maxResolveItems, _checkpoint);
    }
    case 12: {
      const _Cancel = request;
      const _attempt$2 = _Cancel._0;
      return _attempt$2 === "cancel";
    }
    case 13: {
      const _Delivery = request;
      const _name = _Delivery._0;
      const _id$3 = _Delivery._1;
      return _M0FP35actql5actql20client__wire__policy21request__text_2einner(_name, 256) && _M0FP35actql5actql20client__wire__policy21request__text_2einner(_id$3, 256);
    }
    default: {
      const _Read = request;
      const _name$2 = _Read._0;
      const _id$4 = _Read._1;
      const _format = _Read._2;
      const _extent$3 = _Read._3;
      if (_M0FP35actql5actql20client__wire__policy21request__text_2einner(_name$2, 256)) {
        let _tmp;
        if (_M0FP35actql5actql20client__wire__policy21request__text_2einner(_id$4, 256)) {
          let _tmp$2;
          _L: {
            _L$2: {
              switch (_format) {
                case "json": {
                  break _L$2;
                }
                case "jsonl": {
                  break _L$2;
                }
                case "csv": {
                  break _L$2;
                }
                default: {
                  _tmp$2 = false;
                }
              }
              break _L;
            }
            if (_extent$3 === undefined) {
              _tmp$2 = true;
            } else {
              if (_extent$3 === undefined) {
                _tmp$2 = false;
              } else {
                const _Some = _extent$3;
                const _value = _Some;
                _tmp$2 = _M0MP35actql5actql20client__wire__policy13RequestLimits20accepts__description(self, _value, 0);
              }
            }
          }
          _tmp = _tmp$2;
        } else {
          _tmp = false;
        }
        return _tmp;
      } else {
        return false;
      }
    }
  }
}
function _M0FP35actql5actql20client__wire__policy24observation__diagnosticsN5routeS1604(name, operation, event) {
  return new _M0TP35actql5actql20client__wire__policy16ObservationEvent(false, name, operation, event);
}
function _M0FP35actql5actql20client__wire__policy24observation__diagnostics() {
  return [_M0FP35actql5actql20client__wire__policy24observation__diagnosticsN5routeS1604("dispatch_reserved", "run", "dispatch_reserved"), _M0FP35actql5actql20client__wire__policy24observation__diagnosticsN5routeS1604("acquisition_started", "source", "attempt_started"), _M0FP35actql5actql20client__wire__policy24observation__diagnosticsN5routeS1604("acquisition_completed", "source", "attempt_completed"), _M0FP35actql5actql20client__wire__policy24observation__diagnosticsN5routeS1604("acquisition_cleanup_started", "cleanup", "cleanup_started"), _M0FP35actql5actql20client__wire__policy24observation__diagnosticsN5routeS1604("acquisition_cleanup_completed", "cleanup", "cleanup_completed"), _M0FP35actql5actql20client__wire__policy24observation__diagnosticsN5routeS1604("computed", "publication", "result_committed"), _M0FP35actql5actql20client__wire__policy24observation__diagnosticsN5routeS1604("dispatch_failed", "run", "dispatch_failed"), _M0FP35actql5actql20client__wire__policy24observation__diagnosticsN5routeS1604("infer_waiting_checkpoint", "approval", "waiting_checkpoint"), _M0FP35actql5actql20client__wire__policy24observation__diagnosticsN5routeS1604("infer_needs_reconciliation", "infer", "needs_reconciliation"), _M0FP35actql5actql20client__wire__policy24observation__diagnosticsN5routeS1604("resume_claimed", "recovery", "resume_claimed"), _M0FP35actql5actql20client__wire__policy24observation__diagnosticsN5routeS1604("recovery_failed", "recovery", "recovery_failed"), _M0FP35actql5actql20client__wire__policy24observation__diagnosticsN5routeS1604("resume_failed", "recovery", "resume_failed"), _M0FP35actql5actql20client__wire__policy24observation__diagnosticsN5routeS1604("model_resume_failed", "recovery", "model_resume_failed"), _M0FP35actql5actql20client__wire__policy24observation__diagnosticsN5routeS1604("model_call_entered", "infer", "attempt_started"), _M0FP35actql5actql20client__wire__policy24observation__diagnosticsN5routeS1604("model_call_observed", "infer", "attempt_observed"), _M0FP35actql5actql20client__wire__policy24observation__diagnosticsN5routeS1604("model_call_replayed", "recovery", "attempt_replayed"), _M0FP35actql5actql20client__wire__policy24observation__diagnosticsN5routeS1604("checkpoint_resolved", "approval", "checkpoint_resolved"), _M0FP35actql5actql20client__wire__policy24observation__diagnosticsN5routeS1604("effect_application_observed", "effect", "application_observed"), _M0FP35actql5actql20client__wire__policy24observation__diagnosticsN5routeS1604("effect_write_observed", "effect", "write_observed")];
}
function _M0MP35actql5actql20client__wire__policy19ObservationSettings10diagnostic(self, diagnostics, name, phase) {
  const _bind = diagnostics.length;
  let _tmp = 0;
  while (true) {
    const _ = _tmp;
    if (_ < _bind) {
      const item = diagnostics[_];
      _L: {
        const _p = item.name;
        if (!(_p === name)) {
          break _L;
        }
        if (name === "dispatch_failed") {
          if (self.eventLevel === "diagnostic") {
            if (_M0MPC15array10FixedArray8containsGsE(self.operations, "infer")) {
              _L$2: {
                _L$3: {
                  if (phase === undefined) {
                    break _L$2;
                  } else {
                    const _Some = phase;
                    const _x = _Some;
                    switch (_x) {
                      case "original_model_acquired_effect_evidence": {
                        break _L$3;
                      }
                      case "original_effect_source_unit_result_export": {
                        break _L$3;
                      }
                      case "original_effect_source_unit_artifact": {
                        break _L$3;
                      }
                      case "original_infer_component": {
                        break _L$3;
                      }
                      default: {
                        break _L$2;
                      }
                    }
                  }
                }
                return [new _M0TP35actql5actql20client__wire__policy16ObservationEvent(true, item.name, _M0MP35actql5actql20client__wire__policy19ObservationSettings10diagnosticN7_2abindS1608, item.event), item];
              }
            }
          }
        }
        return [item];
      }
      _tmp = _ + 1 | 0;
      continue;
    } else {
      break;
    }
  }
  return [];
}
function _M0MP35actql5actql20client__wire__policy19ObservationSettings13admit__record(self, required, diagnostics, operation, event, logical, selected_rows) {
  if (!_M0MPC15array10FixedArray8containsGsE(self.operations, operation)) {
    return "skip";
  }
  _L: {
    _L$2: {
      switch (event) {
        case "logical_boundary_observed": {
          break _L$2;
        }
        case "logical_boundary_unavailable": {
          break _L$2;
        }
        case "selected_rows_observed": {
          if (!selected_rows) {
            return "rowsUnavailable";
          }
          break;
        }
        case "segment_started": {
          break;
        }
        case "segment_ended": {
          break;
        }
        case "check_completed": {
          break;
        }
        case "owner_observed": {
          break;
        }
        case "cancellation_requested": {
          break;
        }
        case "definition_admitted": {
          break;
        }
        case "physical_start_reserved": {
          break;
        }
        case "task_started": {
          break;
        }
        case "task_completed": {
          break;
        }
        case "transport_completed": {
          break;
        }
        case "acquisition_interval": {
          break;
        }
        case "resources_observed": {
          break;
        }
        default: {
          if (!_M0MPC15array10FixedArray3anyGRP35actql5actql20client__wire__policy16ObservationEventE(diagnostics, (item) => item.event === event)) {
            return "limited";
          }
        }
      }
      break _L;
    }
    _L$3: {
      _L$4: {
        if (operation === "compute") {
          if (_M0MPC15array10FixedArray8containsGsE(self.correlations, "task")) {
            if (logical === undefined) {
              break _L$4;
            } else {
              const _Some = logical;
              const _keys = _Some;
              if (_M0MPC15array10FixedArray3anyGsE(_keys, (key) => _M0MPC15array10FixedArray8containsGsE(self.attributeExclusions, key))) {
                return "requiredAttributeExcluded";
              }
            }
          } else {
            break _L$4;
          }
        } else {
          break _L$4;
        }
        break _L$3;
      }
      return "limited";
    }
  }
  if (_M0MPC15array10FixedArray3anyGsE(required, (key) => _M0MPC15array10FixedArray8containsGsE(self.attributeExclusions, key))) {
    return "requiredAttributeExcluded";
  }
  return "emit";
}
function _M0FP35actql5actql20client__wire__policy20observation__run__id(value) {
  return value.length <= 128;
}
function _M0FP35actql5actql20client__wire__policy20observation__outcome(value) {
  switch (value) {
    case "running": {
      return true;
    }
    case "resuming": {
      return true;
    }
    case "succeeded": {
      return true;
    }
    case "failed": {
      return true;
    }
    case "cancelled": {
      return true;
    }
    case "waiting_checkpoint": {
      return true;
    }
    case "needs_reconciliation": {
      return true;
    }
    case "unknown": {
      return true;
    }
    case "pending": {
      return true;
    }
    case "confirmed": {
      return true;
    }
    case "accepted": {
      return true;
    }
    case "already_terminal": {
      return true;
    }
    case "committed": {
      return true;
    }
    case "rejected": {
      return true;
    }
    default: {
      return false;
    }
  }
}
function _M0MP35actql5actql20client__wire__policy19ObservationSettings7projectN4textS1638(_env, key, value) {
  const output = _env._1;
  const self = _env._0;
  if (!_M0MPC15array10FixedArray8containsGsE(self.attributeExclusions, key)) {
    _M0MPC15array5Array4pushGUsRP45actql5actql20client__wire__policy6export9WireValueEE(output, new _M0DTP35actql5actql20client__wire__policy20ObservationAttribute4Text(key, value));
    return;
  } else {
    return;
  }
}
function _M0MP35actql5actql20client__wire__policy19ObservationSettings7projectN7ordinalS1639(_env, key, value) {
  const output = _env._1;
  const self = _env._0;
  if (value.$tag === 1) {
    const _Some = value;
    const _n = _Some._0;
    if (_n >= 0) {
      if (_n <= 9007199254740991) {
        if (_M0MPC16double6Double5floor(_n) === _n) {
          if (!_M0MPC15array10FixedArray8containsGsE(self.attributeExclusions, key)) {
            _M0MPC15array5Array4pushGUsRP45actql5actql20client__wire__policy6export9WireValueEE(output, new _M0DTP35actql5actql20client__wire__policy20ObservationAttribute7Numeric(key, _n));
            return;
          } else {
            return;
          }
        } else {
          return;
        }
      } else {
        return;
      }
    } else {
      return;
    }
  } else {
    return;
  }
}
function _M0MP35actql5actql20client__wire__policy19ObservationSettings7project(self, facts) {
  const output = new _M0TPB5ArrayGRP35actql5actql20client__wire__policy20ObservationAttributeE([], 0);
  const _env = { _0: self, _1: output };
  const _env$2 = { _0: self, _1: output };
  _M0MP35actql5actql20client__wire__policy19ObservationSettings7projectN4textS1638(_env, "actql.operation", facts.operation);
  _M0MP35actql5actql20client__wire__policy19ObservationSettings7projectN4textS1638(_env, "actql.event", facts.event);
  _M0MP35actql5actql20client__wire__policy19ObservationSettings7projectN4textS1638(_env, "actql.observation.version", _M0FP35actql5actql20client__wire__policy20observation__version);
  const _bind = facts.diagnostic;
  const direct = _bind === undefined;
  const _bind$2 = facts.diagnostic;
  let _tmp;
  if (_bind$2 === undefined) {
    _tmp = false;
  } else {
    const _Some = _bind$2;
    const _x = _Some;
    const _x$2 = _x.primaryOnly;
    if (_x$2 === true) {
      _tmp = true;
    } else {
      _tmp = false;
    }
  }
  const occurrence = !_tmp;
  if (occurrence) {
    const _bind$3 = facts.outcome;
    if (_bind$3 === undefined) {
    } else {
      const _Some = _bind$3;
      const _value = _Some;
      if (_M0FP35actql5actql20client__wire__policy20observation__outcome(_value)) {
        _M0MP35actql5actql20client__wire__policy19ObservationSettings7projectN4textS1638(_env, "actql.outcome", _value);
      }
    }
  }
  if (direct) {
    const _bind$3 = facts.checkVerdict;
    if (_bind$3 === undefined) {
    } else {
      const _Some = _bind$3;
      const _value = _Some;
      _L: {
        _L$2: {
          switch (_value) {
            case "verified": {
              break _L$2;
            }
            case "invalid": {
              break _L$2;
            }
            case "undetermined": {
              break _L$2;
            }
          }
          break _L;
        }
        _M0MP35actql5actql20client__wire__policy19ObservationSettings7projectN4textS1638(_env, "actql.check.verdict", _value);
      }
    }
  }
  const task = _M0MPC15array10FixedArray8containsGsE(self.correlations, "task");
  if (task && occurrence) {
    _M0MP35actql5actql20client__wire__policy19ObservationSettings7projectN7ordinalS1639(_env$2, "actql.task.ordinal", facts.task);
  }
  if (facts.event === "dispatch_failed") {
    if (self.eventLevel === "diagnostic") {
      const _bind$3 = facts.primaryDiagnostic;
      if (_bind$3 === undefined) {
      } else {
        const _Some = _bind$3;
        const _failure = _Some;
        _M0MP35actql5actql20client__wire__policy19ObservationSettings7projectN4textS1638(_env, "error.type", _failure.code);
        _M0MP35actql5actql20client__wire__policy19ObservationSettings7projectN4textS1638(_env, "actql.failure.phase", _failure.phase);
        _M0MP35actql5actql20client__wire__policy19ObservationSettings7projectN4textS1638(_env, "actql.failure.kind", _failure.kind);
        if (task) {
          _M0MP35actql5actql20client__wire__policy19ObservationSettings7projectN7ordinalS1639(_env$2, "actql.task.ordinal", _failure.task);
          _M0MP35actql5actql20client__wire__policy19ObservationSettings7projectN7ordinalS1639(_env$2, "actql.unit.ordinal", _failure.unit);
          _M0MP35actql5actql20client__wire__policy19ObservationSettings7projectN7ordinalS1639(_env$2, "actql.step.ordinal", _failure.step);
        }
      }
    }
  }
  const attempt = occurrence && _M0MPC15array10FixedArray8containsGsE(self.correlations, "attempt");
  if (attempt) {
    _M0MP35actql5actql20client__wire__policy19ObservationSettings7projectN7ordinalS1639(_env$2, "actql.attempt.ordinal", facts.attempt);
    _M0MP35actql5actql20client__wire__policy19ObservationSettings7projectN7ordinalS1639(_env$2, "actql.model.slot.ordinal", facts.slot);
  }
  if (direct) {
    _M0MP35actql5actql20client__wire__policy19ObservationSettings7projectN7ordinalS1639(_env$2, "actql.owner.revision", facts.revision);
    const _bind$3 = facts.cleanupPending;
    if (_bind$3 === -1) {
    } else {
      const _Some = _bind$3;
      const _flag = _Some;
      if (!_M0MPC15array10FixedArray8containsGsE(self.attributeExclusions, "actql.cleanup.pending")) {
        _M0MPC15array5Array4pushGUsRP45actql5actql20client__wire__policy6export9WireValueEE(output, new _M0DTP35actql5actql20client__wire__policy20ObservationAttribute4Flag("actql.cleanup.pending", _flag));
      }
    }
    const _bind$4 = facts.physicalStop;
    if (_bind$4 === undefined) {
    } else {
      const _Some = _bind$4;
      const _value = _Some;
      if (_M0FP35actql5actql20client__wire__policy20observation__outcome(_value)) {
        _M0MP35actql5actql20client__wire__policy19ObservationSettings7projectN4textS1638(_env, "actql.physical_stop", _value);
      }
    }
  }
  const _bind$3 = facts.borrowed;
  const _bind$4 = _bind$3.length;
  let _tmp$2 = 0;
  while (true) {
    const _ = _tmp$2;
    if (_ < _bind$4) {
      const name = _bind$3[_];
      if (!_M0MPC15array10FixedArray8containsGsE(self.attributeExclusions, name)) {
        _M0MPC15array5Array4pushGUsRP45actql5actql20client__wire__policy6export9WireValueEE(output, new _M0DTP35actql5actql20client__wire__policy20ObservationAttribute8Borrowed(name));
      }
      _tmp$2 = _ + 1 | 0;
      continue;
    } else {
      break;
    }
  }
  if (_M0MPC15array10FixedArray8containsGsE(self.correlations, "run")) {
    const _bind$5 = facts.definition;
    if (_bind$5 === undefined) {
    } else {
      const _Some = _bind$5;
      const _cid = _Some;
      if (_M0FP35actql5actql20client__wire__policy9wire__cid(_cid)) {
        _M0MP35actql5actql20client__wire__policy19ObservationSettings7projectN4textS1638(_env, "actql.run.definition_cid", _cid);
        const _bind$6 = facts.runId;
        if (_bind$6 === undefined) {
        } else {
          const _Some$2 = _bind$6;
          const _id = _Some$2;
          if (_id.length <= 128) {
            _M0MP35actql5actql20client__wire__policy19ObservationSettings7projectN4textS1638(_env, "actql.run.id", _id);
          }
        }
      }
    }
  }
  if (attempt) {
    const _bind$5 = facts.attemptCid;
    if (_bind$5 === undefined) {
    } else {
      const _Some = _bind$5;
      const _cid = _Some;
      if (_M0FP35actql5actql20client__wire__policy9wire__cid(_cid)) {
        _M0MP35actql5actql20client__wire__policy19ObservationSettings7projectN4textS1638(_env, "actql.model.attempt_cid", _cid);
      }
    }
  }
  if (facts.ingress) {
    let verb;
    const _bind$5 = facts.httpMethod;
    if (_bind$5 === undefined) {
      verb = "_OTHER";
    } else {
      const _Some = _bind$5;
      const _x = _Some;
      switch (_x) {
        case "GET": {
          verb = _x;
          break;
        }
        case "POST": {
          verb = _x;
          break;
        }
        case "PUT": {
          verb = _x;
          break;
        }
        case "DELETE": {
          verb = _x;
          break;
        }
        case "PATCH": {
          verb = _x;
          break;
        }
        case "HEAD": {
          verb = _x;
          break;
        }
        case "OPTIONS": {
          verb = _x;
          break;
        }
        default: {
          verb = "_OTHER";
        }
      }
    }
    _M0MP35actql5actql20client__wire__policy19ObservationSettings7projectN4textS1638(_env, "http.request.method", verb);
    _M0MP35actql5actql20client__wire__policy19ObservationSettings7projectN4textS1638(_env, "http.route", "/actql/client/0.1/{operation}");
    if (facts.event === "segment_ended") {
      const _bind$6 = facts.statusCode;
      if (_bind$6.$tag === 1) {
        const _Some = _bind$6;
        const _code = _Some._0;
        if (_code >= 100) {
          if (_code <= 599) {
            if (_M0MPC16double6Double5floor(_code) === _code) {
              _M0MP35actql5actql20client__wire__policy19ObservationSettings7projectN7ordinalS1639(_env$2, "http.response.status_code", new _M0DTPC16option6OptionGdE4Some(_code));
              if (_code >= 500) {
                _M0MP35actql5actql20client__wire__policy19ObservationSettings7projectN4textS1638(_env, "error.type", _M0MPC13int3Int18to__string_2einner(_M0MPC16double6Double7to__int(_code), 10));
              }
            }
          }
        }
      }
    }
  }
  return _M0MPC15array10FixedArray11from__arrayGsE(new _M0TPB9ArrayViewGRP35actql5actql20client__wire__policy20ObservationAttributeE(output.buf, 0, output.len));
}
function _M0FP35actql5actql20client__wire__policy28observation__selected__limit(limits, name) {
  const _bind = limits.length;
  let _tmp = 0;
  while (true) {
    const _ = _tmp;
    if (_ < _bind) {
      const limit = limits[_];
      if (limit.name === name) {
        return limit.value + 0;
      }
      _tmp = _ + 1 | 0;
      continue;
    } else {
      break;
    }
  }
  return 0;
}
function _M0FP35actql5actql20client__wire__policy26observation__local__budget(settings) {
  const limits = settings.limits;
  const record_bytes = _M0FP35actql5actql20client__wire__policy28observation__selected__limit(limits, "recordBytes");
  const queue_records = _M0FP35actql5actql20client__wire__policy28observation__selected__limit(limits, "queueRecords");
  const queue_bytes = _M0FP35actql5actql20client__wire__policy28observation__selected__limit(limits, "queueBytes");
  const request_records = _M0FP35actql5actql20client__wire__policy28observation__selected__limit(limits, "requestRecords");
  const segment_records = _M0FP35actql5actql20client__wire__policy28observation__selected__limit(limits, "segmentRecords");
  const active_segments = _M0FP35actql5actql20client__wire__policy28observation__selected__limit(limits, "activeSegments");
  const context_records = _M0MPC16double6Double3min(request_records, segment_records);
  const sequence = new _M0TPB8MutLocalGdE(0);
  return new _M0TP35actql5actql20client__wire__policy22ObservationLocalBudget(() => {
    const original = sequence.val;
    sequence.val = sequence.val + 1;
    return original;
  }, (bytes) => bytes + 384, (bytes) => bytes <= record_bytes, (records, bytes, next) => records < queue_records && bytes + next <= queue_bytes, (records) => records < context_records, (children) => children < request_records, (active) => active < active_segments);
}
function _M0FP35actql5actql20client__wire__policy25host__observation__limits() {
  return [_M0FP35actql5actql20client__wire__policy25host__observation__limitsN6recordS1730, _M0FP35actql5actql20client__wire__policy25host__observation__limitsN6recordS1731, _M0FP35actql5actql20client__wire__policy25host__observation__limitsN6recordS1732, _M0FP35actql5actql20client__wire__policy25host__observation__limitsN6recordS1733, _M0FP35actql5actql20client__wire__policy25host__observation__limitsN6recordS1734, _M0FP35actql5actql20client__wire__policy25host__observation__limitsN6recordS1735, _M0FP35actql5actql20client__wire__policy25host__observation__limitsN6recordS1736, _M0FP35actql5actql20client__wire__policy25host__observation__limitsN6recordS1737, _M0FP35actql5actql20client__wire__policy25host__observation__limitsN6recordS1738, _M0FP35actql5actql20client__wire__policy25host__observation__limitsN6recordS1739];
}
function _M0FP35actql5actql20client__wire__policy22valid__positive__limit(value, maximum) {
  return value >= 1 && (value <= maximum + 0 && _M0MPC16double6Double5floor(value) === value);
}
function _M0FP35actql5actql20client__wire__policy25valid__observation__label(value, revision) {
  if (value === "" || value.length > 64) {
    return false;
  }
  const _bind = value.length;
  let _tmp = 0;
  while (true) {
    const _string_index = _tmp;
    if (_string_index < _bind) {
      let _decoded_next_string_index;
      let _decoded_char;
      _L: {
        const _bind$2 = value.charCodeAt(_string_index);
        if (_bind$2 >= 55296 && _bind$2 <= 56319 && (_string_index + 1 | 0) < _bind) {
          const _bind$3 = value.charCodeAt(_string_index + 1 | 0);
          if (_bind$3 >= 56320 && _bind$3 <= 57343) {
            const _tmp$2 = _string_index + 2 | 0;
            const _p = (((Math.imul(_bind$2 - 55296 | 0, 1024) | 0) + _bind$3 | 0) - 56320 | 0) + 65536 | 0;
            _decoded_next_string_index = _tmp$2;
            _decoded_char = _p;
            break _L;
          } else {
            const _tmp$2 = _string_index + 1 | 0;
            const _p = _bind$2;
            _decoded_next_string_index = _tmp$2;
            _decoded_char = _p;
            break _L;
          }
        } else {
          const _tmp$2 = _string_index + 1 | 0;
          const _p = _bind$2;
          _decoded_next_string_index = _tmp$2;
          _decoded_char = _p;
          break _L;
        }
      }
      _L$2: {
        _L$3: {
          if (_decoded_char >= 97 && _decoded_char <= 122) {
          } else {
            if (_decoded_char >= 65 && _decoded_char <= 90) {
            } else {
              if (_decoded_char >= 48 && _decoded_char <= 57) {
              } else {
                if (_decoded_char === 46) {
                } else {
                  if (_decoded_char === 95) {
                  } else {
                    if (_decoded_char === 45) {
                    } else {
                      if (_decoded_char === 47) {
                        if (revision) {
                        } else {
                          break _L$3;
                        }
                      } else {
                        break _L$3;
                      }
                    }
                  }
                }
              }
            }
          }
          break _L$2;
        }
        return false;
      }
      _tmp = _decoded_next_string_index;
      continue;
    } else {
      break;
    }
  }
  return true;
}
function _M0FP35actql5actql20client__wire__policy25valid__observation__names(values, admitted) {
  if (values.length > admitted.length) {
    return false;
  }
  const _bind = values.length;
  let _tmp = 0;
  while (true) {
    const i = _tmp;
    if (i < _bind) {
      const value = values[i];
      let _tmp$2;
      const _bind$2 = values.length;
      const _bind$3 = i < 0 ? 0 : i > _bind$2 ? _bind$2 : i;
      if (_M0MPC15array9ArrayView8containsGsE(new _M0TPB9ArrayViewGsE(values, 0, _bind$3), value)) {
        _tmp$2 = true;
      } else {
        _tmp$2 = !_M0MPC15array10FixedArray8containsGsE(admitted, value);
      }
      if (_tmp$2) {
        return false;
      }
      _tmp = i + 1 | 0;
      continue;
    } else {
      break;
    }
  }
  return true;
}
function _M0MP35actql5actql20client__wire__policy20ObservationSelection6select(self, names, defaults) {
  const requested = _M0MPC16option6Option10unwrap__orGAsE(self.requested, defaults);
  const removed = _M0MPC16option6Option10unwrap__orGAsE(self.removed, []);
  return _M0MPC15array10FixedArray3allGsE(self.keys, (key) => key === "include" || key === "exclude") && (_M0FP35actql5actql20client__wire__policy25valid__observation__names(requested, names) && _M0FP35actql5actql20client__wire__policy25valid__observation__names(removed, names)) ? _M0MPC15array10FixedArray10from__iterGsE(_M0MPB4Iter6filterGsE(_M0MPC15array10FixedArray4iterGRP35actql5actql20client__wire__policy16ObservationLimitGdEE(requested), (name) => !_M0MPC15array10FixedArray8containsGsE(removed, name))) : undefined;
}
function _M0FP35actql5actql20client__wire__policy23valid__observation__key(key) {
  switch (key) {
    case "deliver": {
      return true;
    }
    case "currentContext": {
      return true;
    }
    case "scope": {
      return true;
    }
    case "revision": {
      return true;
    }
    case "limits": {
      return true;
    }
    case "include": {
      return true;
    }
    case "exclude": {
      return true;
    }
    case "correlation": {
      return true;
    }
    case "measurements": {
      return true;
    }
    case "attributes": {
      return true;
    }
    case "events": {
      return true;
    }
    default: {
      return false;
    }
  }
}
function _M0MP35actql5actql20client__wire__policy16ObservationNames6select(self, input, maxima) {
  _L: {
    if (input === undefined) {
      break _L;
    } else {
      const _Some = input;
      const _data = _Some;
      if (_M0MPC15array10FixedArray3allGsE(_data.keys, _M0FP35actql5actql20client__wire__policy23valid__observation__key)) {
        const _bind = _data.limits;
        if (_bind === undefined) {
          break _L;
        } else {
          const _Some$2 = _bind;
          const _limits = _Some$2;
          const _bind$2 = _data.operations;
          if (_bind$2 === undefined) {
            break _L;
          } else {
            const _Some$3 = _bind$2;
            const _requested = _Some$3;
            const scope = _M0MPC16option6Option10unwrap__orGAsE(_data.scope, "local");
            const revision = _M0MPC16option6Option10unwrap__orGAsE(_data.revision, "metadata/0.1");
            _L$2: {
              if (_M0FP35actql5actql20client__wire__policy25valid__observation__label(scope, false)) {
                if (_M0FP35actql5actql20client__wire__policy25valid__observation__label(revision, true)) {
                  const _bind$3 = _M0MP35actql5actql20client__wire__policy20ObservationSelection6select(_requested, self.operations, self.operations);
                  if (_bind$3 === undefined) {
                    break _L$2;
                  } else {
                    const _Some$4 = _bind$3;
                    const _operations = _Some$4;
                    let _tmp;
                    let _p;
                    _L$3: {
                      _L$4: {
                        if (_limits.length === 0) {
                          _p = [];
                          break _L$4;
                        }
                        const _p$2 = _limits.length;
                        const _p$3 = _limits[0];
                        const _p$4 = $make_array_len_and_init(_p$2, _p$3.name);
                        let _tmp$2 = 1;
                        while (true) {
                          const _p$5 = _tmp$2;
                          if (_p$5 < _p$2) {
                            const _p$6 = _limits[_p$5];
                            _p$4[_p$5] = _p$6.name;
                            _tmp$2 = _p$5 + 1 | 0;
                            continue;
                          } else {
                            break;
                          }
                        }
                        _tmp = _p$4;
                        break _L$3;
                      }
                      _tmp = _p;
                    }
                    const _tmp$2 = _tmp;
                    let _tmp$3;
                    let _p$2;
                    _L$4: {
                      _L$5: {
                        if (maxima.length === 0) {
                          _p$2 = [];
                          break _L$5;
                        }
                        const _p$3 = maxima.length;
                        const _p$4 = maxima[0];
                        const _p$5 = $make_array_len_and_init(_p$3, _p$4.name);
                        let _tmp$4 = 1;
                        while (true) {
                          const _p$6 = _tmp$4;
                          if (_p$6 < _p$3) {
                            const _p$7 = maxima[_p$6];
                            _p$5[_p$6] = _p$7.name;
                            _tmp$4 = _p$6 + 1 | 0;
                            continue;
                          } else {
                            break;
                          }
                        }
                        _tmp$3 = _p$5;
                        break _L$4;
                      }
                      _tmp$3 = _p$2;
                    }
                    if (_M0FP35actql5actql20client__wire__policy25valid__observation__names(_tmp$2, _tmp$3)) {
                      let correlations;
                      if (_data.correlationDisabled) {
                        correlations = [];
                      } else {
                        _L$5: {
                          _L$6: {
                            const _bind$4 = _data.correlations;
                            if (_bind$4 === undefined) {
                              break _L$6;
                            } else {
                              const _Some$5 = _bind$4;
                              const _group = _Some$5;
                              const _bind$5 = _M0MP35actql5actql20client__wire__policy20ObservationSelection6select(_group, self.correlations, self.correlations);
                              if (_bind$5 === undefined) {
                                break _L$6;
                              } else {
                                const _Some$6 = _bind$5;
                                correlations = _Some$6;
                              }
                            }
                            break _L$5;
                          }
                          return new _M0DTPB6ResultGRP35actql5actql20client__wire__policy19ObservationSettingssE3Err(_M0MP35actql5actql20client__wire__policy16ObservationNames6selectN18invalid__selectionS1772);
                        }
                      }
                      _L$5: {
                        const _bind$4 = _data.measurements;
                        if (_bind$4 === undefined) {
                          break _L$5;
                        } else {
                          const _Some$5 = _bind$4;
                          const _group = _Some$5;
                          const _bind$5 = _M0MP35actql5actql20client__wire__policy20ObservationSelection6select(_group, self.measurements, self.default_measurements);
                          if (_bind$5 === undefined) {
                            break _L$5;
                          } else {
                            const _Some$6 = _bind$5;
                            const _measurements = _Some$6;
                            if (_M0MPC15array10FixedArray8containsGsE(_measurements, "cost")) {
                              return _M0MP35actql5actql20client__wire__policy16ObservationNames6selectN6constrS1769;
                            }
                            _L$6: {
                              const _bind$6 = _data.attributes;
                              if (_bind$6 === undefined) {
                                break _L$6;
                              } else {
                                const _Some$7 = _bind$6;
                                const _attributes = _Some$7;
                                if (_M0MPC15array10FixedArray3allGsE(_attributes.keys, (key) => key === "exclude")) {
                                  const _bind$7 = _data.events;
                                  if (_bind$7 === undefined) {
                                    break _L$6;
                                  } else {
                                    const _Some$8 = _bind$7;
                                    const _events = _Some$8;
                                    if (_M0MPC15array10FixedArray3allGsE(_events.keys, (key) => key === "level")) {
                                      const exclusions = _M0MPC16option6Option10unwrap__orGAsE(_attributes.removed, []);
                                      const level = _M0MPC16option6Option10unwrap__orGAsE(_events.level, "lifecycle");
                                      if (_M0FP35actql5actql20client__wire__policy25valid__observation__names(exclusions, self.attributes) && (level === "lifecycle" || level === "diagnostic")) {
                                        const selected = _M0MPC15array10FixedArray4copyGRP35actql5actql20client__wire__policy16ObservationLimitGiEE(maxima);
                                        const _bind$8 = maxima.length;
                                        let _tmp$4 = 0;
                                        while (true) {
                                          const i = _tmp$4;
                                          if (i < _bind$8) {
                                            const entry = maxima[i];
                                            const _bind$9 = _M0MPB4Iter11find__firstGRP35actql5actql20client__wire__policy16ObservationLimitGdEE(_M0MPC15array10FixedArray4iterGRP35actql5actql20client__wire__policy16ObservationLimitGdEE(_limits), (item) => item.name === entry.name);
                                            if (_bind$9 === undefined) {
                                            } else {
                                              const _Some$9 = _bind$9;
                                              const _supplied = _Some$9;
                                              if (_M0FP35actql5actql20client__wire__policy22valid__positive__limit(_supplied.value, entry.value)) {
                                                if (i >>> 0 < selected.length) {
                                                  selected[i] = new _M0TP35actql5actql20client__wire__policy16ObservationLimitGiE(entry.name, _M0MPC16double6Double7to__int(_supplied.value));
                                                } else {
                                                  $oob();
                                                }
                                              } else {
                                                return _M0MP35actql5actql20client__wire__policy16ObservationNames6selectN6constrS1770;
                                              }
                                            }
                                            _tmp$4 = i + 1 | 0;
                                            continue;
                                          } else {
                                            break;
                                          }
                                        }
                                        return new _M0DTPB6ResultGRP35actql5actql20client__wire__policy19ObservationSettingssE2Ok(new _M0TP35actql5actql20client__wire__policy19ObservationSettings(scope, revision, selected, _operations, correlations, !(correlations.length === 0), _M0MPC15array10FixedArray8containsGsE(correlations, "external_trace"), _measurements, exclusions, level));
                                      } else {
                                        return new _M0DTPB6ResultGRP35actql5actql20client__wire__policy19ObservationSettingssE3Err(_M0MP35actql5actql20client__wire__policy16ObservationNames6selectN18invalid__selectionS1772);
                                      }
                                    } else {
                                      break _L$6;
                                    }
                                  }
                                } else {
                                  break _L$6;
                                }
                              }
                            }
                            return new _M0DTPB6ResultGRP35actql5actql20client__wire__policy19ObservationSettingssE3Err(_M0MP35actql5actql20client__wire__policy16ObservationNames6selectN18invalid__selectionS1772);
                          }
                        }
                      }
                      return new _M0DTPB6ResultGRP35actql5actql20client__wire__policy19ObservationSettingssE3Err(_M0MP35actql5actql20client__wire__policy16ObservationNames6selectN18invalid__selectionS1772);
                    } else {
                      return new _M0DTPB6ResultGRP35actql5actql20client__wire__policy19ObservationSettingssE3Err(_M0MP35actql5actql20client__wire__policy16ObservationNames6selectN7invalidS1771);
                    }
                  }
                } else {
                  break _L$2;
                }
              } else {
                break _L$2;
              }
            }
            return new _M0DTPB6ResultGRP35actql5actql20client__wire__policy19ObservationSettingssE3Err(_M0MP35actql5actql20client__wire__policy16ObservationNames6selectN7invalidS1771);
          }
        }
      } else {
        break _L;
      }
    }
  }
  return new _M0DTPB6ResultGRP35actql5actql20client__wire__policy19ObservationSettingssE3Err(_M0MP35actql5actql20client__wire__policy16ObservationNames6selectN7invalidS1771);
}
function _M0FP35actql5actql20client__wire__policy26host__observation__profile(resources) {
  const maxima = _M0FP35actql5actql20client__wire__policy25host__observation__limits();
  const required = ["actql.operation", "actql.event", "actql.observation.version"];
  const operations = ["run", "check", "planning", "source", "compute", "infer", "effect", "approval", "checkpoint", "recovery", "publication", "cleanup"];
  const correlations = ["run", "task", "attempt", "external_trace"];
  const measurements = ["duration", "rows", "bytes", "requests", "tokens", "resources", "cost"];
  const _self = new _M0TPB5ArrayGsE([], 0);
  _M0MPC15array5Array10push__iterGsE(_self, _M0MPC15array10FixedArray4iterGRP35actql5actql20client__wire__policy16ObservationLimitGdEE(required));
  _M0MPC15array5Array4pushGUsRP45actql5actql20client__wire__policy6export9WireValueEE(_self, "actql.outcome");
  _M0MPC15array5Array4pushGUsRP45actql5actql20client__wire__policy6export9WireValueEE(_self, "actql.check.verdict");
  _M0MPC15array5Array4pushGUsRP45actql5actql20client__wire__policy6export9WireValueEE(_self, "actql.task.ordinal");
  _M0MPC15array5Array4pushGUsRP45actql5actql20client__wire__policy6export9WireValueEE(_self, "actql.attempt.ordinal");
  _M0MPC15array5Array4pushGUsRP45actql5actql20client__wire__policy6export9WireValueEE(_self, "actql.model.slot.ordinal");
  _M0MPC15array5Array4pushGUsRP45actql5actql20client__wire__policy6export9WireValueEE(_self, "actql.owner.revision");
  _M0MPC15array5Array4pushGUsRP45actql5actql20client__wire__policy6export9WireValueEE(_self, "actql.cleanup.pending");
  _M0MPC15array5Array4pushGUsRP45actql5actql20client__wire__policy6export9WireValueEE(_self, "actql.physical_stop");
  _M0MPC15array5Array4pushGUsRP45actql5actql20client__wire__policy6export9WireValueEE(_self, "actql.run.definition_cid");
  _M0MPC15array5Array4pushGUsRP45actql5actql20client__wire__policy6export9WireValueEE(_self, "actql.run.id");
  _M0MPC15array5Array4pushGUsRP45actql5actql20client__wire__policy6export9WireValueEE(_self, "actql.model.attempt_cid");
  _M0MPC15array5Array4pushGUsRP45actql5actql20client__wire__policy6export9WireValueEE(_self, "http.request.method");
  _M0MPC15array5Array4pushGUsRP45actql5actql20client__wire__policy6export9WireValueEE(_self, "http.route");
  _M0MPC15array5Array4pushGUsRP45actql5actql20client__wire__policy6export9WireValueEE(_self, "http.response.status_code");
  _M0MPC15array5Array4pushGUsRP45actql5actql20client__wire__policy6export9WireValueEE(_self, "error.type");
  _M0MPC15array5Array4pushGUsRP45actql5actql20client__wire__policy6export9WireValueEE(_self, "service.name");
  _M0MPC15array5Array4pushGUsRP45actql5actql20client__wire__policy6export9WireValueEE(_self, "service.version");
  _M0MPC15array5Array4pushGUsRP45actql5actql20client__wire__policy6export9WireValueEE(_self, "deployment.environment.name");
  _M0MPC15array5Array4pushGUsRP45actql5actql20client__wire__policy6export9WireValueEE(_self, "actql.failure.phase");
  _M0MPC15array5Array4pushGUsRP45actql5actql20client__wire__policy6export9WireValueEE(_self, "actql.failure.kind");
  _M0MPC15array5Array4pushGUsRP45actql5actql20client__wire__policy6export9WireValueEE(_self, "actql.unit.ordinal");
  _M0MPC15array5Array4pushGUsRP45actql5actql20client__wire__policy6export9WireValueEE(_self, "actql.step.ordinal");
  _M0MPC15array5Array4pushGUsRP45actql5actql20client__wire__policy6export9WireValueEE(_self, "actql.logical_step.key");
  _M0MPC15array5Array4pushGUsRP45actql5actql20client__wire__policy6export9WireValueEE(_self, "actql.logical_boundary.phase");
  _M0MPC15array5Array4pushGUsRP45actql5actql20client__wire__policy6export9WireValueEE(_self, "actql.logical_boundary.reason");
  _M0MPC15array5Array4pushGUsRP45actql5actql20client__wire__policy6export9WireValueEE(_self, "actql.rows.owner");
  _M0MPC15array5Array4pushGUsRP45actql5actql20client__wire__policy6export9WireValueEE(_self, "actql.rows.selection");
  _M0MPC15array5Array4pushGUsRP45actql5actql20client__wire__policy6export9WireValueEE(_self, "actql.rows.kind");
  _M0MPC15array5Array4pushGUsRP45actql5actql20client__wire__policy6export9WireValueEE(_self, "actql.rows.returned");
  _M0MPC15array5Array4pushGUsRP45actql5actql20client__wire__policy6export9WireValueEE(_self, "actql.rows.unrelated");
  _M0MPC15array5Array4pushGUsRP45actql5actql20client__wire__policy6export9WireValueEE(_self, "actql.rows.coverage");
  _M0MPC15array5Array10push__iterGsE(_self, _M0MPC15array10FixedArray4iterGRP35actql5actql20client__wire__policy16ObservationLimitGdEE(resources));
  const diagnostics = _M0FP35actql5actql20client__wire__policy24observation__diagnostics();
  const groups = new _M0TP35actql5actql20client__wire__policy16ObservationNames(operations, correlations, measurements, _M0MPC15array10FixedArray10from__iterGsE(_M0MPB4Iter6filterGsE(_M0MPC15array10FixedArray4iterGRP35actql5actql20client__wire__policy16ObservationLimitGdEE(measurements), (name) => {
    const _p = "cost";
    return !(name === _p);
  })), _M0MPC15array10FixedArray11from__arrayGsE(new _M0TPB9ArrayViewGsE(_self.buf, 0, _self.len)));
  return new _M0TP35actql5actql20client__wire__policy22HostObservationProfile(maxima, required, _M0FP35actql5actql20client__wire__policy20observation__version, _M0FP35actql5actql20client__wire__policy9wire__cid, _M0FP35actql5actql20client__wire__policy20observation__run__id, (settings, name, phase) => _M0MP35actql5actql20client__wire__policy19ObservationSettings10diagnostic(settings, diagnostics, name, phase), (settings, operation, event, logical, rows) => _M0MP35actql5actql20client__wire__policy19ObservationSettings13admit__record(settings, required, diagnostics, operation, event, logical, rows), _M0FP35actql5actql20client__wire__policy26observation__local__budget, (settings, facts) => _M0MP35actql5actql20client__wire__policy19ObservationSettings7project(settings, facts), ["duration", "resources", "rows"], operations.length, correlations.length, measurements.length, _self.len, (input) => _M0MP35actql5actql20client__wire__policy16ObservationNames6select(groups, input, maxima));
}
function _M0MP35actql5actql20client__wire__policy12HttpReadView5issue(self, valid, max_bytes, encoded_bytes) {
  let invalid;
  let overflow;
  _L: {
    switch (self) {
      case 0: {
        return valid ? undefined : _M0MP35actql5actql20client__wire__policy12HttpReadView5issueN6constrS1848;
      }
      case 1: {
        invalid = "InvalidClientHostRunView";
        overflow = "InvalidClientHostRunView";
        break _L;
      }
      case 2: {
        invalid = "InvalidClientHostRunExplanationView";
        overflow = "RunExplanationReadLimit";
        break _L;
      }
      case 3: {
        invalid = "InvalidClientHostStaticExplanationView";
        overflow = "StaticExplanationReadLimit";
        break _L;
      }
      case 4: {
        invalid = "InvalidClientHostRunSample";
        overflow = "RunSampleReadLimit";
        break _L;
      }
      default: {
        invalid = "InvalidClientHostControlOperationLookup";
        overflow = "RunControlReadLimit";
        break _L;
      }
    }
  }
  return !valid ? invalid : encoded_bytes() <= max_bytes ? undefined : overflow;
}
function _M0MP35actql5actql20client__wire__policy19InstalledHttpFields7accepts(self, names) {
  const _bind = names.length;
  let _tmp = 0;
  _L: while (true) {
    const _ = _tmp;
    if (_ < _bind) {
      const name = names[_];
      _L$2: {
        _L$3: {
          _L$4: {
            _L$5: {
              if (self === 0) {
                switch (name) {
                  case "directory": {
                    break _L$5;
                  }
                  case "workspaceId": {
                    break _L$5;
                  }
                  case "authenticate": {
                    break _L$5;
                  }
                  case "authorization": {
                    break _L$5;
                  }
                  case "resolveSourceSecret": {
                    break _L$5;
                  }
                  case "resolveEffectSecret": {
                    break _L$5;
                  }
                  case "loopbackHttp": {
                    break _L$5;
                  }
                  case "maxRequestBytes": {
                    break _L$5;
                  }
                  case "observation": {
                    break _L$5;
                  }
                  case "verifyRequestValuePolicy": {
                    break _L$5;
                  }
                  case "inferEvidence": {
                    break _L$5;
                  }
                  case "hostCapacityPolicy": {
                    break _L$5;
                  }
                  case "llm": {
                    break _L$5;
                  }
                  case "modelSdkRegistrations": {
                    break _L$5;
                  }
                  default: {
                    break _L$3;
                  }
                }
              } else {
                switch (name) {
                  case "principal": {
                    break _L$4;
                  }
                  case "connection": {
                    break _L$4;
                  }
                  case "realization": {
                    break _L$4;
                  }
                  case "currentAccount": {
                    break _L$4;
                  }
                  case "observe": {
                    break _L$4;
                  }
                  case "decide": {
                    break _L$4;
                  }
                  default: {
                    break _L$3;
                  }
                }
              }
            }
            break _L$2;
          }
          break _L$2;
        }
        return false;
      }
      _tmp = _ + 1 | 0;
      continue;
    } else {
      break;
    }
  }
  return true;
}
function _M0FP35actql5actql20client__wire__policy33accepts__installed__http__request(directory, maximum) {
  return !(directory === "") && _M0FP35actql5actql20client__wire__policy22valid__positive__limit(maximum, 2147483518);
}
function _M0FP35actql5actql20client__wire__policy27authorization__code__family(code, prefix) {
  if (!_M0MPC16string6String11has__prefix(code, new _M0TPC16string10StringView(prefix, 0, prefix.length)) || code.length === prefix.length) {
    return false;
  }
  const _p = _M0MPB4Iter4dropGcE(_M0MPC16string6String4iter(code), prefix.length);
  while (true) {
    const _p$2 = _M0MPB4Iter4nextGcE(_p);
    if (_p$2 === -1) {
      return true;
    } else {
      const _p$3 = _p$2;
      const _p$4 = _p$3;
      if (_p$4 >= 65 && _p$4 <= 90 || _p$4 === 95) {
      } else {
        return false;
      }
      continue;
    }
  }
}
function _M0MP35actql5actql20client__wire__policy29SavedEffectApplicationRefusal4code(self) {
  switch (self) {
    case 0: {
      return "ResumeClaimStale";
    }
    case 1: {
      return "EffectApplicationJournalCapacity";
    }
    case 2: {
      return "EffectApplicationJournalCustodyLost";
    }
    case 3: {
      return "EffectApplicationJournalChangedIntent";
    }
    case 4: {
      return "EffectApplicationReadExecutionLimit";
    }
    case 5: {
      return "EffectApplicationReadRetentionLimit";
    }
    case 6: {
      return "EffectApplicationExecutionLimit";
    }
    case 7: {
      return "EffectApplicationRetentionLimit";
    }
    case 8: {
      return "EffectApplicationPublicationConstructionUnavailable";
    }
    default: {
      return "EffectApplicationPublicationCapacity";
    }
  }
}
function _M0FP35actql5actql20client__wire__policy39is__saved__effect__application__refusal(code) {
  const _p = _M0MPC15array10FixedArray4iterGRP35actql5actql20client__wire__policy29SavedEffectApplicationRefusalE(_M0FP35actql5actql20client__wire__policy36saved__effect__application__refusals);
  while (true) {
    const _p$2 = _M0MPB4Iter4nextGRP35actql5actql20client__wire__policy29SavedEffectApplicationRefusalE(_p);
    if (_p$2 === undefined) {
      return false;
    } else {
      const _p$3 = _p$2;
      const _p$4 = _p$3;
      if (_M0MP35actql5actql20client__wire__policy29SavedEffectApplicationRefusal4code(_p$4) === code) {
        return true;
      }
      continue;
    }
  }
}
function _M0FP35actql5actql20client__wire__policy27client__error__http__status(code) {
  switch (code) {
    case "ExecutionAuthorizationDenied": {
      return 403;
    }
    case "RunStateAccessDenied": {
      return 403;
    }
    case "EffectEvidenceAccessDenied": {
      return 403;
    }
    case "RunObservationAccessDenied": {
      return 403;
    }
    case "StaticExplanationAccessDenied": {
      return 403;
    }
    case "ResultAccessDenied": {
      return 403;
    }
    case "ResultDeliveryDenied": {
      return 403;
    }
    case "ClientAuthenticationDenied": {
      return 403;
    }
    case "ClientConnectionDenied": {
      return 403;
    }
    case "ClientRequestLookupDenied": {
      return 403;
    }
    case "ClientRunStartDenied": {
      return 403;
    }
    case "ClientRunCancellationDenied": {
      return 403;
    }
    case "ClientCancellationDenied": {
      return 403;
    }
    case "ClientRunAttachDenied": {
      return 403;
    }
    case "CheckpointListDenied": {
      return 403;
    }
    case "CheckpointReviewDenied": {
      return 403;
    }
    case "CheckpointAnswerDenied": {
      return 403;
    }
    case "ClientRequestCancellationDenied": {
      return 403;
    }
    case "ResourceDiscoveryDenied": {
      return 403;
    }
    case "ResourcePeekDenied": {
      return 403;
    }
    case "CheckpointReviewUnavailable": {
      return 410;
    }
    case "ClientRunDebugEntryExpired": {
      return 410;
    }
    case "ResultUnavailable": {
      return 410;
    }
    case "ResultDescriptionUnavailable": {
      return 410;
    }
    case "WaitAborted": {
      return 408;
    }
    case "WaitTimeout": {
      return 408;
    }
    case "ClientRequestNotFound": {
      return 404;
    }
    case "ResourceConnectionNotFound": {
      return 404;
    }
    case "UnknownClientOperation": {
      return 404;
    }
    case "ResourceCatalogUnavailable": {
      return 503;
    }
    case "ClientRequestCancellationUnavailable": {
      return 503;
    }
    case "CheckpointLookupUnavailable": {
      return 503;
    }
    case "RunStateObservationUnavailable": {
      return 503;
    }
    case "RunFailureRecordingUnavailable": {
      return 503;
    }
    case "HeldRequestEvidenceUnavailable": {
      return 503;
    }
    case "RunExplanationReadCapacity": {
      return 503;
    }
    case "RunExplanationReadUnavailable": {
      return 503;
    }
    case "RunExplanationReadCapacityUnavailable": {
      return 503;
    }
    case "StaticExplanationOriginalUnavailable": {
      return 503;
    }
    case "RunExplanationReadLimit": {
      return 413;
    }
    case "StaticExplanationReadLimit": {
      return 413;
    }
    case "RunControlReadLimit": {
      return 413;
    }
    case "CheckpointReviewTooLarge": {
      return 413;
    }
    case "ResultDescriptionTooLarge": {
      return 413;
    }
    case "ClientRequestTooLarge": {
      return 413;
    }
    case "ClientOwnerObservationLimit": {
      return 413;
    }
    case "ClientParametersTooLarge": {
      return 413;
    }
    case "RunExplanationEncodingRejected": {
      return 422;
    }
    case "StaticExplanationEncodingRejected": {
      return 422;
    }
    case "ClientProgramNeedsInputs": {
      return 422;
    }
    case "ClientProgramRejected": {
      return 422;
    }
    case "ClientProgramUnsupported": {
      return 422;
    }
    case "ClientProgramAnalysisLimit": {
      return 422;
    }
    case "ClientProgramImplementationLimit": {
      return 422;
    }
    case "InstalledHostConfigurationMismatch": {
      return 409;
    }
    case "ClientRequestIntentConflict": {
      return 409;
    }
    case "ResumeClaimStale": {
      return 409;
    }
    case "ClientSubmittedIntentConflict": {
      return 409;
    }
    case "ClientCancellationIntentConflict": {
      return 409;
    }
    case "ClientCancellationRevisionConflict": {
      return 409;
    }
    case "ClientRunDebugEntryRevisionConflict": {
      return 409;
    }
    case "ClientRunDebugEntryResumeConflict": {
      return 409;
    }
    case "InvalidClientRequest": {
      return 400;
    }
    case "InvalidClientPlanRequest": {
      return 400;
    }
    case "ClientRunDebugEntryInvalidCommand": {
      return 400;
    }
    case "InvalidClientCancellationOperation": {
      return 400;
    }
    case "InvalidClientCancellationLookup": {
      return 400;
    }
    case "ClientProgramInvalidInput": {
      return 400;
    }
    case "ClientParametersInvalid": {
      return 400;
    }
    case "InvalidRunStateRequest": {
      return 400;
    }
    case "InvalidWaitCondition": {
      return 400;
    }
    case "InvalidWaitRevision": {
      return 400;
    }
    case "InvalidResultAccessRequest": {
      return 400;
    }
    case "InvalidCheckpointPage": {
      return 400;
    }
    case "ClientOperationUnavailable": {
      return 501;
    }
    case "ResultAttemptLookupUnavailable": {
      return 501;
    }
    default: {
      return _M0FP35actql5actql20client__wire__policy39is__saved__effect__application__refusal(code) ? 503 : _M0FP35actql5actql20client__wire__policy27authorization__code__family(code, "ACTQL_E_ACCOUNT_") || _M0FP35actql5actql20client__wire__policy27authorization__code__family(code, "ACTQL_E_DELEGATION_") ? 403 : 500;
    }
  }
}
function _M0FP35actql5actql20client__wire__policy27client__public__http__error(code) {
  const status = _M0FP35actql5actql20client__wire__policy27client__error__http__status(code);
  if (status === 500) {
    if (code === "ResultReadFailed") {
      return { _0: 500, _1: code };
    } else {
      return _M0FP35actql5actql20client__wire__policy27client__public__http__errorN5tupleS1875;
    }
  } else {
    return { _0: status, _1: code };
  }
}
function _M0MP35actql5actql20client__wire__policy18CancellationReader12same__targetGRP45actql5actql20client__wire__policy6export9WireValueE(self, actual, expected) {
  let _bind_buf = ["namespaceId", "authorityScopeCid", "runDefinitionCid"];
  let _bind_len = 3;
  const _bind = _bind_len;
  const _bind$2 = _bind_buf;
  let _tmp = 0;
  while (true) {
    const _ = _tmp;
    if (_ < _bind) {
      const key = _bind$2[_];
      _L: {
        _L$2: {
          const _func = self.text;
          const _bind$3 = _func(actual, key);
          if (_bind$3 === undefined) {
            break _L$2;
          } else {
            const _Some = _bind$3;
            const _value = _Some;
            const _func$2 = self.text;
            if (_M0IPC16option6OptionPB2Eq5equalGsE(_func$2(expected, key), _value)) {
            } else {
              break _L$2;
            }
          }
          break _L;
        }
        return false;
      }
      _tmp = _ + 1 | 0;
      continue;
    } else {
      break;
    }
  }
  return true;
}
function _M0MP35actql5actql20client__wire__policy18CancellationReader7matchesGRP45actql5actql20client__wire__policy6export9WireValueE(self, actual, expected) {
  const _func = self.valid_reference;
  if (_func(actual)) {
    let _tmp;
    if (_M0MP35actql5actql20client__wire__policy18CancellationReader12same__targetGRP45actql5actql20client__wire__policy6export9WireValueE(self, actual, expected)) {
      let _tmp$2;
      const _func$2 = self.text;
      const _tmp$3 = _func$2(actual, "cancelId");
      const _func$3 = self.text;
      if (_M0IPC16option6OptionPB2Eq5equalGsE(_tmp$3, _func$3(expected, "cancelId"))) {
        const _func$4 = self.number;
        const _tmp$4 = _func$4(actual, "expectedRevision");
        const _func$5 = self.number;
        _tmp$2 = _M0IPC16option6OptionPB2Eq5equalGdE(_tmp$4, _func$5(expected, "expectedRevision"));
      } else {
        _tmp$2 = false;
      }
      _tmp = _tmp$2;
    } else {
      _tmp = false;
    }
    return _tmp;
  } else {
    return false;
  }
}
function _M0MP35actql5actql20client__wire__policy18CancellationReader7outcomeGRP45actql5actql20client__wire__policy6export9WireValueE(self, value, expected) {
  const _func = self.valid_outcome;
  if (_func(value)) {
    const _func$2 = self.field;
    const _bind = _func$2(value, "cancelRef");
    if (_bind.$tag === 1) {
      const _Some = _bind;
      const _original = _Some._0;
      const _func$3 = self.valid_reference;
      if (_func$3(_original)) {
        const _func$4 = self.field;
        const _bind$2 = _func$4(value, "ref");
        if (_bind$2.$tag === 1) {
          const _Some$2 = _bind$2;
          const _target = _Some$2._0;
          if (_M0MP35actql5actql20client__wire__policy18CancellationReader12same__targetGRP45actql5actql20client__wire__policy6export9WireValueE(self, _target, _original)) {
            const _func$5 = self.number;
            const _bind$3 = _func$5(value, "revision");
            if (_bind$3.$tag === 1) {
              const _Some$3 = _bind$3;
              const _revision = _Some$3._0;
              const _func$6 = self.number;
              const _bind$4 = _func$6(_original, "expectedRevision");
              if (_bind$4.$tag === 1) {
                const _Some$4 = _bind$4;
                const _before = _Some$4._0;
                if (_revision >= _before) {
                  _L: {
                    const _func$7 = self.text;
                    if (_M0IP016_24default__implPB2Eq10not__equalGOsE(_func$7(value, "kind"), _M0MP35actql5actql20client__wire__policy18CancellationReader7outcomeN6constrS1902GRP45actql5actql20client__wire__policy6export9WireValueE)) {
                      break _L;
                    } else {
                      if (_revision > _before) {
                        break _L;
                      } else {
                        return false;
                      }
                    }
                  }
                  if (expected.$tag === 0) {
                    return true;
                  } else {
                    const _Some$5 = expected;
                    const _requested = _Some$5._0;
                    const _func$7 = self.valid_reference;
                    if (_func$7(_requested)) {
                      return _M0MP35actql5actql20client__wire__policy18CancellationReader7matchesGRP45actql5actql20client__wire__policy6export9WireValueE(self, _original, _requested);
                    } else {
                      return false;
                    }
                  }
                } else {
                  return false;
                }
              } else {
                return false;
              }
            } else {
              return false;
            }
          } else {
            return false;
          }
        } else {
          return false;
        }
      } else {
        return false;
      }
    } else {
      return false;
    }
  } else {
    return false;
  }
}
function _M0MP35actql5actql20client__wire__policy18CancellationReader6lookupGRP45actql5actql20client__wire__policy6export9WireValueE(self, value, expected) {
  const _func = self.valid_reference;
  if (_func(expected)) {
    const _func$2 = self.text;
    const _bind = _func$2(value, "kind");
    if (_bind === undefined) {
      return false;
    } else {
      const _Some = _bind;
      const _x = _Some;
      switch (_x) {
        case "found": {
          const _func$3 = self.field;
          const _bind$2 = _func$3(value, "cancellation");
          if (_bind$2.$tag === 1) {
            const _Some$2 = _bind$2;
            const _reply = _Some$2._0;
            return _M0MP35actql5actql20client__wire__policy18CancellationReader7outcomeGRP45actql5actql20client__wire__policy6export9WireValueE(self, _reply, new _M0DTPC16option6OptionGRP45actql5actql20client__wire__policy6export9WireValueE4Some(expected));
          } else {
            return false;
          }
        }
        case "unknown": {
          const _func$4 = self.field;
          const _bind$3 = _func$4(value, "cancelRef");
          if (_bind$3.$tag === 1) {
            const _Some$2 = _bind$3;
            const _actual = _Some$2._0;
            return _M0MP35actql5actql20client__wire__policy18CancellationReader7matchesGRP45actql5actql20client__wire__policy6export9WireValueE(self, _actual, expected);
          } else {
            return false;
          }
        }
        default: {
          return false;
        }
      }
    }
  } else {
    return false;
  }
}
function _M0MP35actql5actql20client__wire__policy18CancellationReader7attemptGRP45actql5actql20client__wire__policy6export9WireValueE(self, value, expected, attempt) {
  const _func = self.valid_reference;
  if (_func(expected)) {
    const _func$2 = self.field;
    const _bind = _func$2(value, "attemptRef");
    if (_bind.$tag === 1) {
      const _Some = _bind;
      const _actual = _Some._0;
      const _func$3 = self.text;
      if (_M0IPC16option6OptionPB2Eq5equalGsE(_func$3(attempt, "operation"), _M0MP35actql5actql20client__wire__policy18CancellationReader7attemptN6constrS1945GRP45actql5actql20client__wire__policy6export9WireValueE)) {
        const _func$4 = self.text;
        if (_M0IPC16option6OptionPB2Eq5equalGsE(_func$4(_actual, "operation"), _M0MP35actql5actql20client__wire__policy18CancellationReader7attemptN6constrS1946GRP45actql5actql20client__wire__policy6export9WireValueE)) {
          const _func$5 = self.text;
          const _bind$2 = _func$5(attempt, "attemptId");
          if (_bind$2 === undefined) {
            return false;
          } else {
            const _Some$2 = _bind$2;
            const _id = _Some$2;
            const _func$6 = self.text;
            if (_M0IPC16option6OptionPB2Eq5equalGsE(_func$6(_actual, "attemptId"), _id)) {
              const _func$7 = self.text;
              const kind = _func$7(value, "kind");
              _L: {
                _L$2: {
                  if (kind === undefined) {
                    return false;
                  } else {
                    const _Some$3 = kind;
                    const _x = _Some$3;
                    switch (_x) {
                      case "accepted": {
                        break _L$2;
                      }
                      case "already_satisfied": {
                        break _L$2;
                      }
                      case "conflict": {
                        break _L;
                      }
                      case "refused": {
                        break _L;
                      }
                      default: {
                        return false;
                      }
                    }
                  }
                }
                const _func$8 = self.field;
                const _bind$3 = _func$8(value, "cancellation");
                if (_bind$3.$tag === 1) {
                  const _Some$3 = _bind$3;
                  const _reply = _Some$3._0;
                  if (_M0MP35actql5actql20client__wire__policy18CancellationReader7outcomeGRP45actql5actql20client__wire__policy6export9WireValueE(self, _reply, new _M0DTPC16option6OptionGRP45actql5actql20client__wire__policy6export9WireValueE4Some(expected))) {
                    _L$3: {
                      const _func$9 = self.text;
                      const _bind$4 = _func$9(_reply, "kind");
                      if (_bind$4 === undefined) {
                        return false;
                      } else {
                        const _Some$4 = _bind$4;
                        const _x = _Some$4;
                        switch (_x) {
                          case "accepted": {
                            return _M0IPC16option6OptionPB2Eq5equalGsE(kind, _M0MP35actql5actql20client__wire__policy18CancellationReader7attemptN6constrS1949GRP45actql5actql20client__wire__policy6export9WireValueE);
                          }
                          case "already_requested": {
                            break _L$3;
                          }
                          case "already_terminal": {
                            break _L$3;
                          }
                          default: {
                            return false;
                          }
                        }
                      }
                    }
                    return _M0IPC16option6OptionPB2Eq5equalGsE(kind, _M0MP35actql5actql20client__wire__policy18CancellationReader7attemptN6constrS1948GRP45actql5actql20client__wire__policy6export9WireValueE);
                  } else {
                    return false;
                  }
                } else {
                  return false;
                }
              }
              const _func$8 = self.field;
              const _bind$3 = _func$8(value, "cancelRef");
              if (_bind$3.$tag === 1) {
                const _Some$3 = _bind$3;
                const _reference = _Some$3._0;
                return _M0MP35actql5actql20client__wire__policy18CancellationReader7matchesGRP45actql5actql20client__wire__policy6export9WireValueE(self, _reference, expected);
              } else {
                return _M0IPC16option6OptionPB2Eq5equalGsE(kind, _M0MP35actql5actql20client__wire__policy18CancellationReader7attemptN6constrS1947GRP45actql5actql20client__wire__policy6export9WireValueE);
              }
            } else {
              return false;
            }
          }
        } else {
          return false;
        }
      } else {
        return false;
      }
    } else {
      return false;
    }
  } else {
    return false;
  }
}
function _M0FP35actql5actql13connector__io31alphanumeric__header__character(character) {
  return character >= 97 && character <= 122 || character >= 48 && character <= 57;
}
function _M0FP35actql5actql13connector__io19valid__header__name(name) {
  if (name === "" || name.length > 64) {
    return false;
  }
  const _bind = name.length;
  let _tmp = 0;
  let _tmp$2 = 0;
  while (true) {
    const _string_index = _tmp;
    const index = _tmp$2;
    if (_string_index < _bind) {
      let _decoded_next_string_index;
      let _decoded_char;
      _L: {
        const _bind$2 = name.charCodeAt(_string_index);
        if (_bind$2 >= 55296 && _bind$2 <= 56319 && (_string_index + 1 | 0) < _bind) {
          const _bind$3 = name.charCodeAt(_string_index + 1 | 0);
          if (_bind$3 >= 56320 && _bind$3 <= 57343) {
            const _tmp$3 = _string_index + 2 | 0;
            const _p = (((Math.imul(_bind$2 - 55296 | 0, 1024) | 0) + _bind$3 | 0) - 56320 | 0) + 65536 | 0;
            _decoded_next_string_index = _tmp$3;
            _decoded_char = _p;
            break _L;
          } else {
            const _tmp$3 = _string_index + 1 | 0;
            const _p = _bind$2;
            _decoded_next_string_index = _tmp$3;
            _decoded_char = _p;
            break _L;
          }
        } else {
          const _tmp$3 = _string_index + 1 | 0;
          const _p = _bind$2;
          _decoded_next_string_index = _tmp$3;
          _decoded_char = _p;
          break _L;
        }
      }
      const _next_char_index = index + 1 | 0;
      if (!_M0FP35actql5actql13connector__io31alphanumeric__header__character(_decoded_char) && (index === 0 || _decoded_char !== 45)) {
        return false;
      }
      _tmp = _decoded_next_string_index;
      _tmp$2 = _next_char_index;
      continue;
    } else {
      break;
    }
  }
  return true;
}
function _M0FP35actql5actql13connector__io10rest__auth(name, prefix) {
  let _tmp;
  if (_M0FP35actql5actql13connector__io19valid__header__name(name)) {
    let _tmp$2;
    if (prefix.length <= 1024) {
      const _p = _M0MPC16string6String4iter(prefix);
      let _tmp$3;
      while (true) {
        const _p$2 = _M0MPB4Iter4nextGcE(_p);
        if (_p$2 === -1) {
          _tmp$3 = true;
          break;
        } else {
          const _p$3 = _p$2;
          const _p$4 = _p$3;
          if (_p$4 >= 32 && _p$4 <= 126) {
          } else {
            _tmp$3 = false;
            break;
          }
          continue;
        }
      }
      _tmp$2 = _tmp$3;
    } else {
      _tmp$2 = false;
    }
    _tmp = _tmp$2;
  } else {
    _tmp = false;
  }
  if (_tmp) {
    return new _M0TP35actql5actql13connector__io8RestAuth(name, prefix);
  } else {
    return undefined;
  }
}
function _M0MP35actql5actql13connector__io8RestAuth6header(self) {
  return { _0: self.name, _1: self.prefix };
}
function _M0FP35actql5actql13connector__io34accepted__credential__http__status(accepted, status, requested_range) {
  if (!accepted) {
    return false;
  }
  const code = status();
  return code === 200 || requested_range && code === 206;
}
function _M0FP35actql5actql13connector__io23http__read__poll__delay(boundary, configured_ms) {
  if (configured_ms === 0) {
    return undefined;
  }
  if (boundary.$tag === 0) {
    return configured_ms;
  } else {
    const _ChargedResponse = boundary;
    const _status = _ChargedResponse._0;
    return _status === 202 ? configured_ms : undefined;
  }
}
function _M0FP35actql5actql13connector__io24original__http__deadline(now, expires_at, operation_timeout, keyed) {
  const absolute = expires_at - now;
  const remaining = absolute !== absolute || absolute < operation_timeout ? absolute : operation_timeout;
  return new _M0TP35actql5actql13connector__io20OriginalHttpDeadline(remaining, keyed && absolute < operation_timeout);
}
function _M0MP35actql5actql13connector__io6Method4name(self) {
  switch (self) {
    case 0: {
      return "GET";
    }
    case 1: {
      return "POST";
    }
    case 2: {
      return "PUT";
    }
    case 3: {
      return "PATCH";
    }
    default: {
      return "DELETE";
    }
  }
}
function _M0FP35actql5actql13connector__io32credential__http__header__counts(request_count, response_count) {
  return request_count < 0 || request_count > 16 ? _M0FP35actql5actql13connector__io32credential__http__header__countsN6constrS2018 : response_count < 0 || response_count > 16 ? new _M0DTPB6ResultGuRP35actql5actql13connector__io28CredentialHttpAdmissionIssueE3Err(_M0DTP35actql5actql13connector__io28CredentialHttpAdmissionIssue19ResponseHeaderNames__) : new _M0DTPB6ResultGuRP35actql5actql13connector__io28CredentialHttpAdmissionIssueE2Ok(undefined);
}
function _M0FP35actql5actql13connector__io23credential__token__fits(token, maximum) {
  if (!(token === "")) {
    let _tmp;
    if (token.length + 0 <= maximum) {
      const _p = _M0MPC16string6String4iter(token);
      let _tmp$2;
      while (true) {
        const _p$2 = _M0MPB4Iter4nextGcE(_p);
        if (_p$2 === -1) {
          _tmp$2 = true;
          break;
        } else {
          const _p$3 = _p$2;
          const _p$4 = _p$3;
          if (_p$4 >= 33 && _p$4 <= 126) {
          } else {
            _tmp$2 = false;
            break;
          }
          continue;
        }
      }
      _tmp = _tmp$2;
    } else {
      _tmp = false;
    }
    return _tmp;
  } else {
    return false;
  }
}
function _M0FP35actql5actql13connector__io46registered__sdk__request__header__count__valid(count) {
  return count > 0 && (count <= 64 + 0 && count === _M0MPC16double6Double5floor(count));
}
function _M0FP35actql5actql13connector__io27model__http__request__limit(value) {
  return value > 0 && (value <= 2147483647 && value === _M0MPC16double6Double5floor(value));
}
function _M0FP35actql5actql13connector__io33model__http__request__limits__fit(body_bytes, header_bytes, header_count) {
  return _M0FP35actql5actql13connector__io27model__http__request__limit(body_bytes) && (_M0FP35actql5actql13connector__io27model__http__request__limit(header_bytes) && _M0FP35actql5actql13connector__io46registered__sdk__request__header__count__valid(header_count));
}
function _M0FP35actql5actql13connector__io43valid__model__http__credential__environment(name) {
  if (name === "" || name.length > 256) {
    return false;
  }
  const _bind = name.length;
  let _tmp = 0;
  let _tmp$2 = 0;
  while (true) {
    const _string_index = _tmp;
    const index = _tmp$2;
    if (_string_index < _bind) {
      let _decoded_next_string_index;
      let _decoded_char;
      _L: {
        const _bind$2 = name.charCodeAt(_string_index);
        if (_bind$2 >= 55296 && _bind$2 <= 56319 && (_string_index + 1 | 0) < _bind) {
          const _bind$3 = name.charCodeAt(_string_index + 1 | 0);
          if (_bind$3 >= 56320 && _bind$3 <= 57343) {
            const _tmp$3 = _string_index + 2 | 0;
            const _p = (((Math.imul(_bind$2 - 55296 | 0, 1024) | 0) + _bind$3 | 0) - 56320 | 0) + 65536 | 0;
            _decoded_next_string_index = _tmp$3;
            _decoded_char = _p;
            break _L;
          } else {
            const _tmp$3 = _string_index + 1 | 0;
            const _p = _bind$2;
            _decoded_next_string_index = _tmp$3;
            _decoded_char = _p;
            break _L;
          }
        } else {
          const _tmp$3 = _string_index + 1 | 0;
          const _p = _bind$2;
          _decoded_next_string_index = _tmp$3;
          _decoded_char = _p;
          break _L;
        }
      }
      const _next_char_index = index + 1 | 0;
      if (!(_decoded_char >= 65 && _decoded_char <= 90 || (_decoded_char === 95 || index > 0 && (_decoded_char >= 48 && _decoded_char <= 57)))) {
        return false;
      }
      _tmp = _decoded_next_string_index;
      _tmp$2 = _next_char_index;
      continue;
    } else {
      break;
    }
  }
  return true;
}
function _M0FP35actql5actql13connector__io50registered__sdk__credential__wire__position__valid(header, prefix, placeholder, maximum) {
  if (!(header === "") && header.length <= 64) {
    const _bind = header.length;
    let _tmp = 0;
    let _tmp$2 = 0;
    while (true) {
      const _string_index = _tmp;
      const index = _tmp$2;
      if (_string_index < _bind) {
        let _decoded_next_string_index;
        let _decoded_char;
        _L: {
          const _bind$2 = header.charCodeAt(_string_index);
          if (_bind$2 >= 55296 && _bind$2 <= 56319 && (_string_index + 1 | 0) < _bind) {
            const _bind$3 = header.charCodeAt(_string_index + 1 | 0);
            if (_bind$3 >= 56320 && _bind$3 <= 57343) {
              const _tmp$3 = _string_index + 2 | 0;
              const _p = (((Math.imul(_bind$2 - 55296 | 0, 1024) | 0) + _bind$3 | 0) - 56320 | 0) + 65536 | 0;
              _decoded_next_string_index = _tmp$3;
              _decoded_char = _p;
              break _L;
            } else {
              const _tmp$3 = _string_index + 1 | 0;
              const _p = _bind$2;
              _decoded_next_string_index = _tmp$3;
              _decoded_char = _p;
              break _L;
            }
          } else {
            const _tmp$3 = _string_index + 1 | 0;
            const _p = _bind$2;
            _decoded_next_string_index = _tmp$3;
            _decoded_char = _p;
            break _L;
          }
        }
        const _next_char_index = index + 1 | 0;
        if (!(_decoded_char >= 97 && _decoded_char <= 122) && !(index > 0 && (_decoded_char >= 48 && _decoded_char <= 57 || _decoded_char === 45))) {
          return false;
        }
        _tmp = _decoded_next_string_index;
        _tmp$2 = _next_char_index;
        continue;
      } else {
        break;
      }
    }
    _L: {
      _L$2: {
        switch (header) {
          case "connection": {
            break _L$2;
          }
          case "content-length": {
            break _L$2;
          }
          case "expect": {
            break _L$2;
          }
          case "host": {
            break _L$2;
          }
          case "proxy-authorization": {
            break _L$2;
          }
          case "proxy-connection": {
            break _L$2;
          }
          case "te": {
            break _L$2;
          }
          case "trailer": {
            break _L$2;
          }
          case "transfer-encoding": {
            break _L$2;
          }
          case "upgrade": {
            break _L$2;
          }
        }
        break _L;
      }
      return false;
    }
    if (!(prefix === "")) {
      if (prefix.length >= 2 && (prefix.length <= 17 && _M0MPC16string6String11has__suffix(prefix, _M0FP35actql5actql13connector__io50registered__sdk__credential__wire__position__validN6recordS2044))) {
        const _bind$2 = prefix.length;
        let _tmp$3 = 0;
        let _tmp$4 = 0;
        while (true) {
          const _string_index = _tmp$3;
          const index = _tmp$4;
          if (_string_index < _bind$2) {
            let _decoded_next_string_index;
            let _decoded_char;
            _L$2: {
              const _bind$3 = prefix.charCodeAt(_string_index);
              if (_bind$3 >= 55296 && _bind$3 <= 56319 && (_string_index + 1 | 0) < _bind$2) {
                const _bind$4 = prefix.charCodeAt(_string_index + 1 | 0);
                if (_bind$4 >= 56320 && _bind$4 <= 57343) {
                  const _tmp$5 = _string_index + 2 | 0;
                  const _p = (((Math.imul(_bind$3 - 55296 | 0, 1024) | 0) + _bind$4 | 0) - 56320 | 0) + 65536 | 0;
                  _decoded_next_string_index = _tmp$5;
                  _decoded_char = _p;
                  break _L$2;
                } else {
                  const _tmp$5 = _string_index + 1 | 0;
                  const _p = _bind$3;
                  _decoded_next_string_index = _tmp$5;
                  _decoded_char = _p;
                  break _L$2;
                }
              } else {
                const _tmp$5 = _string_index + 1 | 0;
                const _p = _bind$3;
                _decoded_next_string_index = _tmp$5;
                _decoded_char = _p;
                break _L$2;
              }
            }
            const _next_char_index = index + 1 | 0;
            const letter = _decoded_char >= 65 && _decoded_char <= 90 || _decoded_char >= 97 && _decoded_char <= 122;
            if (index < (prefix.length - 1 | 0) && (!letter && !(index > 0 && (_decoded_char >= 48 && _decoded_char <= 57 || (_decoded_char === 95 || _decoded_char === 45))))) {
              return false;
            }
            _tmp$3 = _decoded_next_string_index;
            _tmp$4 = _next_char_index;
            continue;
          } else {
            break;
          }
        }
      } else {
        return false;
      }
    }
    return _M0FP35actql5actql13connector__io23credential__token__fits(placeholder, 64) && (maximum > 0 && (maximum <= 4096 && maximum === _M0MPC16double6Double5floor(maximum)));
  } else {
    return false;
  }
}
function _M0FP35actql5actql13connector__io45registered__sdk__credential__header__position(selected, position, header, marker, name, value) {
  const _p = _M0MPC16string6String9to__lower(name);
  if (!(_p === header)) {
    return selected;
  } else {
    return selected === -1 && value === marker ? position : -2;
  }
}
function _M0FP35actql5actql13connector__io40registered__sdk__credential__replacement(token, token_maximum, marker, prefix, header_bytes, header_maximum) {
  return _M0FP35actql5actql13connector__io23credential__token__fits(token, token_maximum) && header_bytes - (marker.length + 0) + (prefix.length + 0) + (token.length + 0) <= header_maximum ? `${prefix}${token}` : undefined;
}
function _M0FP35actql5actql13connector__io29credential__exchange__headers(declared, verb) {
  const fields = _M0MPC15array5Array4copyGUssEE(declared);
  let _tmp;
  let _p;
  _L: {
    _L$2: {
      const _p$2 = fields.len;
      const _p$3 = fields.buf;
      let _tmp$2 = 0;
      while (true) {
        const _p$4 = _tmp$2;
        if (_p$4 < _p$2) {
          const _p$5 = _p$3[_p$4];
          if (_p$5._0 === "accept") {
            _p = true;
            break _L$2;
          }
          _tmp$2 = _p$4 + 1 | 0;
          continue;
        } else {
          break;
        }
      }
      _tmp = false;
      break _L;
    }
    _tmp = _p;
  }
  if (!_tmp) {
    _M0MPC15array5Array4pushGUsRP45actql5actql20client__wire__policy6export9WireValueEE(fields, _M0FP35actql5actql13connector__io29credential__exchange__headersN5tupleS2083);
  }
  let _tmp$2;
  switch (verb) {
    case 0: {
      _tmp$2 = true;
      break;
    }
    case 4: {
      _tmp$2 = true;
      break;
    }
    default: {
      _tmp$2 = false;
    }
  }
  if (!_tmp$2) {
    _M0MPC15array5Array4pushGUsRP45actql5actql20client__wire__policy6export9WireValueEE(fields, _M0FP35actql5actql13connector__io29credential__exchange__headersN5tupleS2084);
  }
  return fields;
}
function _M0FP35actql5actql13connector__io18credential__method(http_method) {
  switch (http_method) {
    case "GET": {
      return _M0FP35actql5actql13connector__io18credential__methodN6constrS2089;
    }
    case "POST": {
      return _M0FP35actql5actql13connector__io18credential__methodN6constrS2090;
    }
    case "PUT": {
      return _M0FP35actql5actql13connector__io18credential__methodN6constrS2091;
    }
    case "PATCH": {
      return _M0FP35actql5actql13connector__io18credential__methodN6constrS2092;
    }
    case "DELETE": {
      return _M0FP35actql5actql13connector__io18credential__methodN6constrS2093;
    }
    default: {
      return undefined;
    }
  }
}
function _M0FP35actql5actql13connector__io22effect__http__original(origin, resource_origin, path, verb_name, secret_path, body, max_request_bytes, declared) {
  _L: {
    if (_M0MPC16string6String11has__prefix(origin, _M0FP35actql5actql13connector__io22effect__http__originalN6recordS2095)) {
      if (origin === resource_origin) {
        const _bind = _M0FP35actql5actql13connector__io18credential__method(verb_name);
        if (_bind === undefined) {
          break _L;
        } else {
          const _Some = _bind;
          const _verb = _Some;
          if (max_request_bytes >= body.length + 0) {
            if (max_request_bytes <= 2147483647) {
              if (max_request_bytes === _M0MPC16double6Double5floor(max_request_bytes)) {
                if (_M0FPC28encoding4utf814encode_2einner(new _M0TPC16string10StringView(body, 0, body.length), false).length + 0 <= max_request_bytes) {
                  if (_verb === 4) {
                    _L$2: {
                      _L$3: {
                        if (!(body === "")) {
                          break _L$3;
                        } else {
                          if (max_request_bytes !== 0) {
                            break _L$3;
                          }
                        }
                        break _L$2;
                      }
                      return undefined;
                    }
                  }
                  return new _M0TP35actql5actql13connector__io18EffectHttpOriginal(`${origin}${path}`, _verb, secret_path, body, _M0FP35actql5actql13connector__io29credential__exchange__headers(declared, _verb));
                } else {
                  break _L;
                }
              } else {
                break _L;
              }
            } else {
              break _L;
            }
          } else {
            break _L;
          }
        }
      } else {
        break _L;
      }
    } else {
      break _L;
    }
  }
  return undefined;
}
function _M0MP35actql5actql13connector__io18EffectHttpOriginal20bind__authentication(self, authentication) {
  const _bind = _M0MP35actql5actql13connector__io8RestAuth6header(authentication);
  const _name = _bind._0;
  const _prefix = _bind._1;
  const normalized = _M0MPC16string6String9to__lower(_name);
  const _p = self.headers;
  let _tmp;
  let _p$2;
  _L: {
    _L$2: {
      const _p$3 = _p.len;
      const _p$4 = _p.buf;
      let _tmp$2 = 0;
      while (true) {
        const _p$5 = _tmp$2;
        if (_p$5 < _p$3) {
          const _p$6 = _p$4[_p$5];
          if (_M0MPC16string6String9to__lower(_p$6._0) === normalized) {
            _p$2 = true;
            break _L$2;
          }
          _tmp$2 = _p$5 + 1 | 0;
          continue;
        } else {
          break;
        }
      }
      _tmp = false;
      break _L;
    }
    _tmp = _p$2;
  }
  if (!_tmp) {
    return (token, maximum) => _M0FP35actql5actql13connector__io23credential__token__fits(token, maximum) ? { _0: _name, _1: `${_prefix}${token}` } : undefined;
  } else {
    return undefined;
  }
}
function _M0MP35actql5actql13connector__io18EffectHttpOriginal7matches(self, url, selection, verb_name, names, values, body) {
  if (self.endpoint === url && (self.secret_path === selection && (_M0MP35actql5actql13connector__io6Method4name(self.verb) === verb_name && (self.body === body && (names.length === self.headers.len && values.length === names.length))))) {
    const _bind = self.headers;
    const _bind$2 = _bind.len;
    const _bind$3 = _bind.buf;
    let _tmp = 0;
    while (true) {
      const index = _tmp;
      if (index < _bind$2) {
        const pair = _bind$3[index];
        let _tmp$2;
        const _p = pair._0;
        const _p$2 = index >>> 0 < names.length ? names[index] : $oob();
        if (!(_p === _p$2)) {
          _tmp$2 = true;
        } else {
          const _p$3 = pair._1;
          const _p$4 = index >>> 0 < values.length ? values[index] : $oob();
          _tmp$2 = !(_p$3 === _p$4);
        }
        if (_tmp$2) {
          return false;
        }
        _tmp = index + 1 | 0;
        continue;
      } else {
        break;
      }
    }
    return true;
  } else {
    return false;
  }
}
function _M0MP35actql5actql24https__server__operation10BodyBudget3new(maximum) {
  return new _M0TP35actql5actql24https__server__operation10BodyBudget(maximum, 0n);
}
function _M0MP35actql5actql24https__server__operation16ResponseProgress3new(maximum) {
  return new _M0TP35actql5actql24https__server__operation16ResponseProgress(_M0MPC16option6Option3mapGlRP35actql5actql24https__server__operation10BodyBudgetE(maximum, _M0MP35actql5actql24https__server__operation10BodyBudget3new), 0);
}
function _M0MP35actql5actql24https__server__operation16ResponseProgress10may__reply(self, headers_sent) {
  const _bind = self.phase;
  if (_bind === 0) {
    return !headers_sent;
  } else {
    return false;
  }
}
function _M0MP35actql5actql24https__server__operation16ResponseProgress5start(self, status, headers_sent, write_head) {
  if (!_M0MP35actql5actql24https__server__operation16ResponseProgress10may__reply(self, headers_sent) || (status < 100 || status > 599)) {
    return false;
  }
  write_head();
  self.phase = 1;
  return true;
}
function _M0MP35actql5actql24https__server__operation10BodyBudget6accept(self, bytes) {
  if (BigInt.asIntN(64, bytes) < BigInt.asIntN(64, 0n) || BigInt.asIntN(64, bytes) > BigInt.asIntN(64, BigInt.asUintN(64, self.maximum - self.received))) {
    return false;
  }
  self.received = BigInt.asUintN(64, self.received + bytes);
  return true;
}
function _M0MP35actql5actql24https__server__operation16ResponseProgress14accepts__bytes(self, bytes) {
  const _bind = self.budget;
  if (_bind === undefined) {
    return BigInt.asIntN(64, bytes) >= BigInt.asIntN(64, 0n);
  } else {
    const _Some = _bind;
    const _budget = _Some;
    return _M0MP35actql5actql24https__server__operation10BodyBudget6accept(_budget, bytes);
  }
}
function _M0MP35actql5actql24https__server__operation16ResponseProgress5write(self, bytes) {
  const _bind = self.phase;
  if (_bind === 1) {
    return _M0MP35actql5actql24https__server__operation16ResponseProgress14accepts__bytes(self, bytes);
  } else {
    return false;
  }
}
function _M0MP35actql5actql24https__server__operation16ResponseProgress3end(self) {
  const _bind = self.phase;
  let _tmp;
  if (_bind === 1) {
    _tmp = true;
  } else {
    _tmp = false;
  }
  if (!_tmp) {
    return false;
  }
  self.phase = 2;
  return true;
}
function _M0MP35actql5actql24https__server__operation16ListenerProgress3new() {
  return new _M0TP35actql5actql24https__server__operation16ListenerProgress(true, false, false);
}
function _M0FP35actql5actql24https__server__operation13route__prefix(received_method, path, expected_method, expected_prefix) {
  return received_method === expected_method && _M0MPC16string6String11has__prefix(path, new _M0TPC16string10StringView(expected_prefix, 0, expected_prefix.length));
}
function _M0FP35actql5actql24https__server__operation21declared__body__bytes(value, maximum) {
  if (value === "" || value.length > 1 && (0 >>> 0 < value.length ? value.charCodeAt(0) : $oob()) === 48) {
    return undefined;
  }
  let length = 0n;
  const _bind = value.length;
  let _tmp = 0;
  while (true) {
    const _string_index = _tmp;
    if (_string_index < _bind) {
      let _decoded_next_string_index;
      let _decoded_char;
      _L: {
        const _bind$2 = value.charCodeAt(_string_index);
        if (_bind$2 >= 55296 && _bind$2 <= 56319 && (_string_index + 1 | 0) < _bind) {
          const _bind$3 = value.charCodeAt(_string_index + 1 | 0);
          if (_bind$3 >= 56320 && _bind$3 <= 57343) {
            const _tmp$2 = _string_index + 2 | 0;
            const _p = (((Math.imul(_bind$2 - 55296 | 0, 1024) | 0) + _bind$3 | 0) - 56320 | 0) + 65536 | 0;
            _decoded_next_string_index = _tmp$2;
            _decoded_char = _p;
            break _L;
          } else {
            const _tmp$2 = _string_index + 1 | 0;
            const _p = _bind$2;
            _decoded_next_string_index = _tmp$2;
            _decoded_char = _p;
            break _L;
          }
        } else {
          const _tmp$2 = _string_index + 1 | 0;
          const _p = _bind$2;
          _decoded_next_string_index = _tmp$2;
          _decoded_char = _p;
          break _L;
        }
      }
      if (_decoded_char < 48 || _decoded_char > 57) {
        return undefined;
      }
      const digit = BigInt.asUintN(64, BigInt(_decoded_char - 48 | 0));
      let _tmp$2;
      if (BigInt.asIntN(64, digit) > BigInt.asIntN(64, maximum)) {
        _tmp$2 = true;
      } else {
        const _tmp$3 = length;
        if (10n === 0n) {
          $panic();
        }
        _tmp$2 = BigInt.asIntN(64, _tmp$3) > BigInt.asIntN(64, BigInt.asUintN(64, BigInt.asIntN(64, BigInt.asUintN(64, maximum - digit)) / BigInt.asIntN(64, 10n)));
      }
      if (_tmp$2) {
        return undefined;
      }
      length = BigInt.asUintN(64, BigInt.asUintN(64, length * 10n) + digit);
      _tmp = _decoded_next_string_index;
      continue;
    } else {
      break;
    }
  }
  return length;
}
function _M0FP35actql5actql24https__server__operation20declared__body__fits(value, maximum) {
  const _bind = _M0FP35actql5actql24https__server__operation21declared__body__bytes(value, maximum);
  return !(_bind === undefined);
}
function _M0MP35actql5actql24https__server__operation10BodyBudget5exact(announced, expected) {
  return announced === expected ? _M0MPC16option6Option3mapGlRP35actql5actql24https__server__operation10BodyBudgetE(_M0FP35actql5actql24https__server__operation21declared__body__bytes(expected, 9223372036854775807n), _M0MP35actql5actql24https__server__operation10BodyBudget3new) : undefined;
}
function _M0MP35actql5actql24https__server__operation10BodyBudget11read__count(self, available, quantum) {
  if (BigInt.asIntN(64, available) < BigInt.asIntN(64, 0n) || BigInt.asIntN(64, quantum) <= BigInt.asIntN(64, 0n)) {
    return 18446744073709551615n;
  }
  const observed = BigInt.asUintN(64, available) === BigInt.asUintN(64, 0n) ? quantum : available;
  const remaining = BigInt.asUintN(64, self.maximum - self.received);
  const bounded = BigInt.asIntN(64, remaining) >= BigInt.asIntN(64, quantum) ? quantum : BigInt.asUintN(64, remaining + 1n);
  return BigInt.asIntN(64, bounded) < BigInt.asIntN(64, observed) ? bounded : observed;
}
function _M0FP55actql5actql10connectors3llm4wire16add__if__presentGRP45actql5actql20client__wire__policy6export9WireValueE(wire, entries, name, value) {
  const _func = wire.is_missing;
  if (!_func(value)) {
    _M0MPC15array5Array4pushGUsRP45actql5actql20client__wire__policy6export9WireValueEE(entries, { _0: name, _1: value });
    return;
  } else {
    return;
  }
}
function _M0FP55actql5actql10connectors3llm4wire10text__partGRP45actql5actql20client__wire__policy6export9WireValueE(wire, kind, content) {
  const _func = wire.record;
  const _func$2 = wire.text;
  return _func(new _M0TPB5ArrayGUsRP45actql5actql20client__wire__policy6export9WireValueEE([{ _0: "type", _1: _func$2(kind) }, { _0: "text", _1: content }], 2));
}
function _M0FP55actql5actql10connectors3llm4wire13user__messageGRP45actql5actql20client__wire__policy6export9WireValueE(wire, content) {
  const _func = wire.record;
  const _func$2 = wire.text;
  return _func(new _M0TPB5ArrayGUsRP45actql5actql20client__wire__policy6export9WireValueEE([{ _0: "role", _1: _func$2("user") }, { _0: "content", _1: content }], 2));
}
function _M0FP55actql5actql10connectors3llm4wire24structured__chat__formatGRP45actql5actql20client__wire__policy6export9WireValueE(wire, request) {
  const _func = wire.record;
  const _func$2 = wire.text;
  const _tmp = { _0: "type", _1: _func$2("json_schema") };
  const _func$3 = wire.record;
  const _tmp$2 = { _0: "name", _1: request.name };
  const _tmp$3 = { _0: "schema", _1: request.schema };
  const _func$4 = wire.boolean;
  return _func(new _M0TPB5ArrayGUsRP45actql5actql20client__wire__policy6export9WireValueEE([_tmp, { _0: "json_schema", _1: _func$3(new _M0TPB5ArrayGUsRP45actql5actql20client__wire__policy6export9WireValueEE([_tmp$2, _tmp$3, { _0: "strict", _1: _func$4(true) }], 3)) }], 2));
}
function _M0FP55actql5actql10connectors3llm4wire13chat__requestGRP45actql5actql20client__wire__policy6export9WireValueE(wire, input, provider_options, mistral) {
  const _func = wire.field;
  const _func$2 = wire.item;
  const _func$3 = wire.field;
  const user_text = _func(_func$2(_func$3(input.user, "content"), 0), "text");
  const entries = new _M0TPB5ArrayGUsRP45actql5actql20client__wire__policy6export9WireValueEE([{ _0: "model", _1: input.model }, { _0: "temperature", _1: input.temperature }, { _0: "top_p", _1: input.top_p }, { _0: "max_tokens", _1: input.tokens }, { _0: "response_format", _1: _M0FP55actql5actql10connectors3llm4wire24structured__chat__formatGRP45actql5actql20client__wire__policy6export9WireValueE(wire, input) }], 5);
  if (mistral) {
    _M0FP55actql5actql10connectors3llm4wire16add__if__presentGRP45actql5actql20client__wire__policy6export9WireValueE(wire, entries, "random_seed", input.seed);
    const _func$4 = wire.record;
    const _func$5 = wire.text;
    const _tmp = { _0: "role", _1: _func$5("system") };
    const _func$6 = wire.field;
    const system = _func$4(new _M0TPB5ArrayGUsRP45actql5actql20client__wire__policy6export9WireValueEE([_tmp, { _0: "content", _1: _func$6(input.system, "content") }], 2));
    const _func$7 = wire.array;
    const user = _M0FP55actql5actql10connectors3llm4wire13user__messageGRP45actql5actql20client__wire__policy6export9WireValueE(wire, _func$7([_M0FP55actql5actql10connectors3llm4wire10text__partGRP45actql5actql20client__wire__policy6export9WireValueE(wire, "text", user_text)]));
    const _func$8 = wire.array;
    _M0MPC15array5Array4pushGUsRP45actql5actql20client__wire__policy6export9WireValueEE(entries, { _0: "messages", _1: _func$8([system, user]) });
  } else {
    _M0FP55actql5actql10connectors3llm4wire16add__if__presentGRP45actql5actql20client__wire__policy6export9WireValueE(wire, entries, "seed", input.seed);
    const _func$4 = wire.field;
    const _func$5 = wire.field;
    _M0FP55actql5actql10connectors3llm4wire16add__if__presentGRP45actql5actql20client__wire__policy6export9WireValueE(wire, entries, "store", _func$4(_func$5(provider_options, "openai"), "store"));
    const _func$6 = wire.array;
    _M0MPC15array5Array4pushGUsRP45actql5actql20client__wire__policy6export9WireValueEE(entries, { _0: "messages", _1: _func$6([input.system, _M0FP55actql5actql10connectors3llm4wire13user__messageGRP45actql5actql20client__wire__policy6export9WireValueE(wire, user_text)]) });
  }
  const _func$4 = wire.record;
  return _func$4(entries);
}
function _M0FP55actql5actql10connectors3llm4wire18responses__requestGRP45actql5actql20client__wire__policy6export9WireValueE(wire, input) {
  const _func = wire.field;
  const _func$2 = wire.item;
  const _func$3 = wire.field;
  const user_text = _func(_func$2(_func$3(input.user, "content"), 0), "text");
  const _func$4 = wire.array;
  const user = _M0FP55actql5actql10connectors3llm4wire13user__messageGRP45actql5actql20client__wire__policy6export9WireValueE(wire, _func$4([_M0FP55actql5actql10connectors3llm4wire10text__partGRP45actql5actql20client__wire__policy6export9WireValueE(wire, "input_text", user_text)]));
  const _func$5 = wire.record;
  const _func$6 = wire.text;
  const _tmp = { _0: "type", _1: _func$6("json_schema") };
  const _tmp$2 = { _0: "name", _1: input.name };
  const _tmp$3 = { _0: "schema", _1: input.schema };
  const _func$7 = wire.boolean;
  const format = _func$5(new _M0TPB5ArrayGUsRP45actql5actql20client__wire__policy6export9WireValueEE([_tmp, _tmp$2, _tmp$3, { _0: "strict", _1: _func$7(true) }], 4));
  const _tmp$4 = { _0: "model", _1: input.model };
  const _func$8 = wire.array;
  const _tmp$5 = { _0: "input", _1: _func$8([input.system, user]) };
  const _func$9 = wire.boolean;
  const _tmp$6 = { _0: "store", _1: _func$9(false) };
  const _func$10 = wire.record;
  const entries = new _M0TPB5ArrayGUsRP45actql5actql20client__wire__policy6export9WireValueEE([_tmp$4, _tmp$5, _tmp$6, { _0: "text", _1: _func$10(new _M0TPB5ArrayGUsRP45actql5actql20client__wire__policy6export9WireValueEE([{ _0: "format", _1: format }], 1)) }], 4);
  _M0FP55actql5actql10connectors3llm4wire16add__if__presentGRP45actql5actql20client__wire__policy6export9WireValueE(wire, entries, "temperature", input.temperature);
  _M0FP55actql5actql10connectors3llm4wire16add__if__presentGRP45actql5actql20client__wire__policy6export9WireValueE(wire, entries, "top_p", input.top_p);
  _M0FP55actql5actql10connectors3llm4wire16add__if__presentGRP45actql5actql20client__wire__policy6export9WireValueE(wire, entries, "max_output_tokens", input.tokens);
  const _func$11 = wire.record;
  return _func$11(entries);
}
function _M0FP55actql5actql10connectors3llm4wire17messages__requestGRP45actql5actql20client__wire__policy6export9WireValueE(wire, input) {
  const _func = wire.record;
  const _func$2 = wire.text;
  const format = _func(new _M0TPB5ArrayGUsRP45actql5actql20client__wire__policy6export9WireValueEE([{ _0: "type", _1: _func$2("json_schema") }, { _0: "schema", _1: input.schema }], 2));
  const _func$3 = wire.record;
  const _tmp = { _0: "model", _1: input.model };
  const _tmp$2 = { _0: "temperature", _1: input.temperature };
  const _tmp$3 = { _0: "max_tokens", _1: input.tokens };
  const _func$4 = wire.array;
  const _func$5 = wire.field;
  const _tmp$4 = { _0: "system", _1: _func$4([_M0FP55actql5actql10connectors3llm4wire10text__partGRP45actql5actql20client__wire__policy6export9WireValueE(wire, "text", _func$5(input.system, "content"))]) };
  const _func$6 = wire.array;
  const _tmp$5 = { _0: "messages", _1: _func$6([input.user]) };
  const _func$7 = wire.record;
  return _func$3(new _M0TPB5ArrayGUsRP45actql5actql20client__wire__policy6export9WireValueEE([_tmp, _tmp$2, _tmp$3, _tmp$4, _tmp$5, { _0: "output_config", _1: _func$7(new _M0TPB5ArrayGUsRP45actql5actql20client__wire__policy6export9WireValueEE([{ _0: "format", _1: format }], 1)) }], 6));
}
function _M0FP55actql5actql10connectors3llm4wire26generate__content__requestGRP45actql5actql20client__wire__policy6export9WireValueE(wire, input) {
  const _func = wire.field;
  const _func$2 = wire.item;
  const _func$3 = wire.field;
  const user_text = _func(_func$2(_func$3(input.user, "content"), 0), "text");
  const _func$4 = wire.record;
  const _tmp = { _0: "temperature", _1: input.temperature };
  const _tmp$2 = { _0: "topP", _1: input.top_p };
  const _tmp$3 = { _0: "maxOutputTokens", _1: input.tokens };
  const _func$5 = wire.text;
  const generation = _func$4(new _M0TPB5ArrayGUsRP45actql5actql20client__wire__policy6export9WireValueEE([_tmp, _tmp$2, _tmp$3, { _0: "responseMimeType", _1: _func$5("application/json") }, { _0: "responseJsonSchema", _1: input.schema }], 5));
  const _func$6 = wire.record;
  const _func$7 = wire.text;
  const _tmp$4 = { _0: "role", _1: _func$7("user") };
  const _func$8 = wire.array;
  const _func$9 = wire.record;
  const contents = _func$6(new _M0TPB5ArrayGUsRP45actql5actql20client__wire__policy6export9WireValueEE([_tmp$4, { _0: "parts", _1: _func$8([_func$9(new _M0TPB5ArrayGUsRP45actql5actql20client__wire__policy6export9WireValueEE([{ _0: "text", _1: user_text }], 1))]) }], 2));
  const _func$10 = wire.record;
  const _func$11 = wire.array;
  const _func$12 = wire.record;
  const _func$13 = wire.field;
  const instructions = _func$10(new _M0TPB5ArrayGUsRP45actql5actql20client__wire__policy6export9WireValueEE([{ _0: "parts", _1: _func$11([_func$12(new _M0TPB5ArrayGUsRP45actql5actql20client__wire__policy6export9WireValueEE([{ _0: "text", _1: _func$13(input.system, "content") }], 1))]) }], 1));
  const _func$14 = wire.record;
  const _tmp$5 = { _0: "generationConfig", _1: generation };
  const _func$15 = wire.array;
  return _func$14(new _M0TPB5ArrayGUsRP45actql5actql20client__wire__policy6export9WireValueEE([_tmp$5, { _0: "contents", _1: _func$15([contents]) }, { _0: "systemInstruction", _1: instructions }], 3));
}
function _M0FP55actql5actql10connectors3llm4wire40registered__sdk__factory__route__matchesGRP45actql5actql20client__wire__policy6export9WireValueE(wire, sdk_provider, model_id, route) {
  const _func = wire.field;
  const mode = _func(route, "apiMode");
  const _func$2 = wire.field;
  const endpoint = _func$2(route, "endpoint");
  switch (sdk_provider) {
    case "openai.chat": {
      const _func$3 = wire.is_text;
      if (_func$3(mode, "chat_completions")) {
        const _func$4 = wire.is_text;
        return _func$4(endpoint, "https://api.openai.com/v1/chat/completions");
      } else {
        return false;
      }
    }
    case "openai.responses": {
      if (model_id === "gpt-4.1-mini") {
        let _tmp;
        const _func$4 = wire.is_text;
        const _func$5 = wire.field;
        if (_func$4(_func$5(route, "modelId"), model_id)) {
          let _tmp$2;
          const _func$6 = wire.is_text;
          if (_func$6(mode, "responses")) {
            const _func$7 = wire.is_text;
            _tmp$2 = _func$7(endpoint, "https://api.openai.com/v1/responses");
          } else {
            _tmp$2 = false;
          }
          _tmp = _tmp$2;
        } else {
          _tmp = false;
        }
        return _tmp;
      } else {
        return false;
      }
    }
    case "anthropic.messages": {
      if (model_id === "claude-sonnet-4-6") {
        let _tmp;
        const _func$4 = wire.is_text;
        if (_func$4(mode, "messages")) {
          const _func$5 = wire.is_text;
          _tmp = _func$5(endpoint, "https://api.anthropic.com/v1/messages");
        } else {
          _tmp = false;
        }
        return _tmp;
      } else {
        return false;
      }
    }
    case "google.generative-ai": {
      if (model_id === "gemini-2.5-flash") {
        let _tmp;
        const _func$4 = wire.is_text;
        if (_func$4(mode, "generate_content")) {
          const _func$5 = wire.is_text;
          _tmp = _func$5(endpoint, "https://generativelanguage.googleapis.com/v1beta/models/gemini-2.5-flash:generateContent");
        } else {
          _tmp = false;
        }
        return _tmp;
      } else {
        return false;
      }
    }
    case "mistral.chat": {
      if (model_id === "mistral-small-2603") {
        let _tmp;
        const _func$4 = wire.is_text;
        const _func$5 = wire.field;
        if (_func$4(_func$5(route, "modelId"), model_id)) {
          let _tmp$2;
          const _func$6 = wire.is_text;
          if (_func$6(mode, "chat_completions")) {
            const _func$7 = wire.is_text;
            _tmp$2 = _func$7(endpoint, "https://api.mistral.ai/v1/chat/completions");
          } else {
            _tmp$2 = false;
          }
          _tmp = _tmp$2;
        } else {
          _tmp = false;
        }
        return _tmp;
      } else {
        return false;
      }
    }
    default: {
      return false;
    }
  }
}
function _M0FP55actql5actql10connectors3llm4wire33registered__sdk__request__matchesGRP45actql5actql20client__wire__policy6export9WireValueE(wire, sdk_provider, options, route, provider_options, compare_wire, same_value) {
  const _func = wire.field;
  const prompt = _func(options, "prompt");
  const _func$2 = wire.field;
  const format = _func$2(options, "responseFormat");
  const _func$3 = wire.field;
  const seed = _func$3(options, "seed");
  const _func$4 = wire.field;
  const top_p = _func$4(options, "topP");
  const _func$5 = wire.field;
  const temperature = _func$5(options, "temperature");
  const _func$6 = wire.field;
  const tokens = _func$6(options, "maxOutputTokens");
  const _func$7 = wire.field;
  const model = _func$7(route, "modelId");
  switch (sdk_provider) {
    case "openai.chat": {
      break;
    }
    case "openai.responses": {
      let _tmp;
      if (_M0FP55actql5actql10connectors3llm4wire40registered__sdk__factory__route__matchesGRP45actql5actql20client__wire__policy6export9WireValueE(wire, sdk_provider, "gpt-4.1-mini", route)) {
        let _tmp$2;
        const _func$8 = wire.is_missing;
        if (_func$8(seed)) {
          const _func$9 = wire.is_boolean;
          const _func$10 = wire.optional_field;
          const _func$11 = wire.field;
          _tmp$2 = _func$9(_func$10(_func$11(provider_options, "openai"), "store"), false);
        } else {
          _tmp$2 = false;
        }
        _tmp = _tmp$2;
      } else {
        _tmp = false;
      }
      if (_tmp) {
      } else {
        return false;
      }
      break;
    }
    case "anthropic.messages": {
      let _tmp$2;
      const _func$8 = wire.number_is;
      if (_func$8(top_p, 1)) {
        let _tmp$3;
        const _func$9 = wire.is_missing;
        if (_func$9(seed)) {
          const _func$10 = wire.is_text;
          const _func$11 = wire.field;
          const _func$12 = wire.field;
          _tmp$3 = _func$10(_func$11(_func$12(provider_options, "anthropic"), "structuredOutputMode"), "outputFormat");
        } else {
          _tmp$3 = false;
        }
        _tmp$2 = _tmp$3;
      } else {
        _tmp$2 = false;
      }
      if (_tmp$2) {
      } else {
        return false;
      }
      break;
    }
    case "google.generative-ai": {
      let _tmp$3;
      const _func$9 = wire.is_missing;
      if (_func$9(seed)) {
        const _func$10 = wire.is_boolean;
        const _func$11 = wire.field;
        const _func$12 = wire.field;
        _tmp$3 = _func$10(_func$11(_func$12(provider_options, "google"), "structuredOutputs"), true);
      } else {
        _tmp$3 = false;
      }
      if (_tmp$3) {
      } else {
        return false;
      }
      break;
    }
    case "mistral.chat": {
      let _tmp$4;
      if (_M0FP55actql5actql10connectors3llm4wire40registered__sdk__factory__route__matchesGRP45actql5actql20client__wire__policy6export9WireValueE(wire, sdk_provider, "mistral-small-2603", route)) {
        let _tmp$5;
        const _func$10 = wire.number_is;
        const _func$11 = wire.field;
        if (_func$10(_func$11(prompt, "length"), 2)) {
          let _tmp$6;
          const _func$12 = wire.is_text;
          const _func$13 = wire.optional_field;
          const _func$14 = wire.item;
          if (_func$12(_func$13(_func$14(prompt, 0), "role"), "system")) {
            const _func$15 = wire.is_text;
            const _func$16 = wire.optional_field;
            const _func$17 = wire.item;
            _tmp$6 = _func$15(_func$16(_func$17(prompt, 1), "role"), "user");
          } else {
            _tmp$6 = false;
          }
          _tmp$5 = _tmp$6;
        } else {
          _tmp$5 = false;
        }
        _tmp$4 = _tmp$5;
      } else {
        _tmp$4 = false;
      }
      if (_tmp$4) {
        const _func$10 = wire.field;
        const _func$11 = wire.item;
        const user_content = _func$10(_func$11(prompt, 1), "content");
        let _tmp$5;
        const _func$12 = wire.number_is;
        const _func$13 = wire.field;
        if (_func$12(_func$13(user_content, "length"), 1)) {
          let _tmp$6;
          const _func$14 = wire.is_text;
          const _func$15 = wire.field;
          const _func$16 = wire.item;
          if (_func$14(_func$15(_func$16(user_content, 0), "type"), "text")) {
            let _tmp$7;
            const _func$17 = wire.is_number;
            if (_func$17(tokens)) {
              let _tmp$8;
              const _func$18 = wire.is_number;
              if (_func$18(temperature)) {
                let _tmp$9;
                const _func$19 = wire.is_number;
                if (_func$19(top_p)) {
                  let _tmp$10;
                  const _func$20 = wire.is_text;
                  const _func$21 = wire.optional_field;
                  if (_func$20(_func$21(format, "type"), "json")) {
                    let _tmp$11;
                    const _func$22 = wire.is_missing;
                    const _func$23 = wire.field;
                    if (!_func$22(_func$23(format, "schema"))) {
                      let _tmp$12;
                      const _func$24 = wire.is_string;
                      const _func$25 = wire.field;
                      if (_func$24(_func$25(format, "name"))) {
                        let _tmp$13;
                        const _func$26 = wire.is_missing;
                        const _func$27 = wire.field;
                        if (_func$26(_func$27(format, "description"))) {
                          const _func$28 = wire.record;
                          const _func$29 = wire.record;
                          const _func$30 = wire.boolean;
                          _tmp$13 = same_value(provider_options, _func$28(new _M0TPB5ArrayGUsRP45actql5actql20client__wire__policy6export9WireValueEE([{ _0: "mistral", _1: _func$29(new _M0TPB5ArrayGUsRP45actql5actql20client__wire__policy6export9WireValueEE([{ _0: "strictJsonSchema", _1: _func$30(true) }], 1)) }], 1)));
                        } else {
                          _tmp$13 = false;
                        }
                        _tmp$12 = _tmp$13;
                      } else {
                        _tmp$12 = false;
                      }
                      _tmp$11 = _tmp$12;
                    } else {
                      _tmp$11 = false;
                    }
                    _tmp$10 = _tmp$11;
                  } else {
                    _tmp$10 = false;
                  }
                  _tmp$9 = _tmp$10;
                } else {
                  _tmp$9 = false;
                }
                _tmp$8 = _tmp$9;
              } else {
                _tmp$8 = false;
              }
              _tmp$7 = _tmp$8;
            } else {
              _tmp$7 = false;
            }
            _tmp$6 = _tmp$7;
          } else {
            _tmp$6 = false;
          }
          _tmp$5 = _tmp$6;
        } else {
          _tmp$5 = false;
        }
        if (_tmp$5) {
        } else {
          return false;
        }
      } else {
        return false;
      }
      break;
    }
    default: {
      return false;
    }
  }
  const _func$10 = wire.field;
  const _tmp$5 = _func$10(format, "name");
  const _func$11 = wire.field;
  const _tmp$6 = _func$11(format, "schema");
  const _func$12 = wire.item;
  const _tmp$7 = _func$12(prompt, 0);
  const _func$13 = wire.item;
  const input = new _M0TP55actql5actql10connectors3llm4wire17RegisteredRequestGRP45actql5actql20client__wire__policy6export9WireValueE(model, _tmp$5, _tmp$6, temperature, top_p, tokens, seed, _tmp$7, _func$13(prompt, 1));
  let _tmp$8;
  switch (sdk_provider) {
    case "openai.chat": {
      _tmp$8 = _M0FP55actql5actql10connectors3llm4wire13chat__requestGRP45actql5actql20client__wire__policy6export9WireValueE(wire, input, provider_options, false);
      break;
    }
    case "openai.responses": {
      _tmp$8 = _M0FP55actql5actql10connectors3llm4wire18responses__requestGRP45actql5actql20client__wire__policy6export9WireValueE(wire, input);
      break;
    }
    case "anthropic.messages": {
      _tmp$8 = _M0FP55actql5actql10connectors3llm4wire17messages__requestGRP45actql5actql20client__wire__policy6export9WireValueE(wire, input);
      break;
    }
    case "google.generative-ai": {
      _tmp$8 = _M0FP55actql5actql10connectors3llm4wire26generate__content__requestGRP45actql5actql20client__wire__policy6export9WireValueE(wire, input);
      break;
    }
    case "mistral.chat": {
      _tmp$8 = _M0FP55actql5actql10connectors3llm4wire13chat__requestGRP45actql5actql20client__wire__policy6export9WireValueE(wire, input, provider_options, true);
      break;
    }
    default: {
      return false;
    }
  }
  return compare_wire(_tmp$8);
}
function _M0FP45actql5actql20physical__operations7startup19select__state__root(supplied) {
  if (supplied === undefined) {
    return _M0DTP45actql5actql20physical__operations7startup18StateRootSelection4Home__;
  } else {
    const _Some = supplied;
    const _x = _Some;
    if (_x === "") {
      return _M0DTP45actql5actql20physical__operations7startup18StateRootSelection7Invalid__;
    } else {
      return new _M0DTP45actql5actql20physical__operations7startup18StateRootSelection8Explicit(_x);
    }
  }
}
function _M0FP45actql5actql20physical__operations7startup21node__state__location(supplied, resolve_path, resolve_home) {
  const _bind = _M0FP45actql5actql20physical__operations7startup19select__state__root(supplied);
  switch (_bind.$tag) {
    case 0: {
      const _Explicit = _bind;
      const _path = _Explicit._0;
      return resolve_path(_path);
    }
    case 1: {
      return resolve_home(".local/share/actql");
    }
    default: {
      return undefined;
    }
  }
}
function _M0FP45actql5actql20physical__operations7startup24compiled__platform__name(observed) {
  switch (observed) {
    case 1: {
      return _M0FP45actql5actql20physical__operations7startup24compiled__platform__nameN6constrS2382;
    }
    case 2: {
      return _M0FP45actql5actql20physical__operations7startup24compiled__platform__nameN6constrS2383;
    }
    default: {
      return undefined;
    }
  }
}
function _M0FP45actql5actql20physical__operations7startup27node__files__platform__name(os, arch) {
  _L: {
    switch (os) {
      case "darwin": {
        switch (arch) {
          case "arm64": {
            return _M0FP45actql5actql20physical__operations7startup24compiled__platform__name(1);
          }
          case "x64": {
            return _M0FP45actql5actql20physical__operations7startup27node__files__platform__nameN6constrS2385;
          }
          default: {
            break _L;
          }
        }
      }
      case "linux": {
        if (arch === "x64") {
          return _M0FP45actql5actql20physical__operations7startup24compiled__platform__name(2);
        } else {
          break _L;
        }
      }
      default: {
        break _L;
      }
    }
  }
  return undefined;
}
function _M0FP45actql5actql20client__wire__policy6export25valid__wait__wire__fields(until, since) {
  return _M0FP45actql5actql20client__wire__policy6export20nullable__wire__text(until, _M0FP35actql5actql20client__wire__policy28valid__wait__condition__text) && _M0FP45actql5actql20client__wire__policy6export22nullable__wire__number(since, _M0FP35actql5actql20client__wire__policy21valid__wait__revision);
}
function _M0FP45actql5actql20client__wire__policy6export18wire__epoch__order(value) {
  const start = _M0FP45actql5actql20client__wire__policy6export11wire__field(value, "notBefore");
  const end = _M0FP45actql5actql20client__wire__policy6export11wire__field(value, "expiresAt");
  return !_M0FP45actql5actql20client__wire__policy6export14negative__zero(start) && (!_M0FP45actql5actql20client__wire__policy6export14negative__zero(end) && _M0FP45actql5actql20client__wire__policy6export12wire__number(end) > _M0FP45actql5actql20client__wire__policy6export12wire__number(start));
}
function _M0FP45actql5actql20client__wire__policy6export13reply__fields() {
  return new _M0TP35actql5actql20client__wire__policy11ReplyFieldsGRP45actql5actql20client__wire__policy6export9WireValueE((item, key) => {
    const part = _M0FP45actql5actql20client__wire__policy6export21optional__wire__field(item, key);
    return _M0FP45actql5actql20client__wire__policy6export15wire__undefined(part) ? _M0DTPC16option6OptionGRP45actql5actql20client__wire__policy6export9WireValueE4None__ : new _M0DTPC16option6OptionGRP45actql5actql20client__wire__policy6export9WireValueE4Some(part);
  }, (item, key) => {
    const part = _M0FP45actql5actql20client__wire__policy6export21optional__wire__field(item, key);
    return _M0FP45actql5actql20client__wire__policy6export14wire__is__text(part) ? _M0FP45actql5actql20client__wire__policy6export12wire__string(part) : undefined;
  }, (item, key) => {
    const n = _M0FP45actql5actql20client__wire__policy6export12wire__number(_M0FP45actql5actql20client__wire__policy6export21optional__wire__field(item, key));
    return n >= _M0FPB18double__min__value && n <= _M0FPB18double__max__value ? new _M0DTPC16option6OptionGdE4Some(n) : _M0DTPC16option6OptionGdE4None__;
  });
}
function _M0FP45actql5actql20client__wire__policy6export22wire__same__submission(left, right) {
  return _M0MP35actql5actql20client__wire__policy11ReplyFields16same__submissionGRP45actql5actql20client__wire__policy6export9WireValueE(_M0FP45actql5actql20client__wire__policy6export13reply__fields(), left, right);
}
function _M0FP45actql5actql20client__wire__policy6export25wire__submission__restart(original, fresh) {
  return _M0MP35actql5actql20client__wire__policy11ReplyFields7restartGRP45actql5actql20client__wire__policy6export9WireValueE(_M0FP45actql5actql20client__wire__policy6export13reply__fields(), original, fresh);
}
function _M0MP45actql5actql20client__wire__policy6export16SubmissionShapes6reader(self) {
  return new _M0TP35actql5actql20client__wire__policy16SubmissionReaderGRP45actql5actql20client__wire__policy6export9WireValueE(_M0FP45actql5actql20client__wire__policy6export13reply__fields(), self.request.submission, self.request.restart, self.request.attempt, self.request.connection, self.admission, self.held, self.check, self.outcome, self.lookup);
}
function _M0FP45actql5actql20client__wire__policy6export29optional__submission__history(value) {
  return _M0FP45actql5actql20client__wire__policy6export15wire__undefined(value) ? _M0DTPC16option6OptionGRP45actql5actql20client__wire__policy6export9WireValueE4None__ : new _M0DTPC16option6OptionGRP45actql5actql20client__wire__policy6export9WireValueE4Some(value);
}
function _M0FP45actql5actql20client__wire__policy6export19wire__submit__reply(shapes, value, selected, id) {
  if (_M0FP45actql5actql20client__wire__policy6export12wire__string(_M0FP45actql5actql20client__wire__policy6export21optional__wire__field(value, "kind")) === "held") {
    const _func = shapes.request.connection;
    if (_func(selected)) {
      const _func$2 = shapes.held;
      return _func$2(value, id);
    } else {
      return false;
    }
  } else {
    const _func = shapes.admission;
    return _func(value, selected);
  }
}
function _M0FP45actql5actql20client__wire__policy6export25wire__submission__outcome(shapes, value, selected, expected, intent, history, provided) {
  return _M0FP45actql5actql20client__wire__policy6export15wire__undefined(intent) || _M0FP45actql5actql20client__wire__policy6export14wire__is__text(intent) ? _M0MP35actql5actql20client__wire__policy16SubmissionReader7outcomeGRP45actql5actql20client__wire__policy6export9WireValueE(_M0MP45actql5actql20client__wire__policy6export16SubmissionShapes6reader(shapes), value, selected, expected, _M0FP45actql5actql20client__wire__policy6export15wire__undefined(intent) ? undefined : _M0FP45actql5actql20client__wire__policy6export12wire__string(intent), provided ? new _M0DTP35actql5actql20client__wire__policy17SubmissionHistoryGRP45actql5actql20client__wire__policy6export9WireValueE16SubmittedHistory(_M0FP45actql5actql20client__wire__policy6export29optional__submission__history(history)) : _M0DTP35actql5actql20client__wire__policy17SubmissionHistoryGRP45actql5actql20client__wire__policy6export9WireValueE12SavedHistory__) : false;
}
function _M0FP45actql5actql20client__wire__policy6export24wire__submission__lookup(shapes, value, selected, expected) {
  return _M0MP35actql5actql20client__wire__policy16SubmissionReader6lookupGRP45actql5actql20client__wire__policy6export9WireValueE(_M0MP45actql5actql20client__wire__policy6export16SubmissionShapes6reader(shapes), value, selected, expected);
}
function _M0FP45actql5actql20client__wire__policy6export25wire__submission__attempt(shapes, value, selected, expected, intent, attempt, history) {
  return _M0FP45actql5actql20client__wire__policy6export14wire__is__text(intent) && _M0MP35actql5actql20client__wire__policy16SubmissionReader7attemptGRP45actql5actql20client__wire__policy6export9WireValueE(_M0MP45actql5actql20client__wire__policy6export16SubmissionShapes6reader(shapes), value, selected, expected, _M0FP45actql5actql20client__wire__policy6export12wire__string(intent), attempt, _M0FP45actql5actql20client__wire__policy6export29optional__submission__history(history));
}
function _M0FP45actql5actql20client__wire__policy6export32wire__named__submission__attempt(shapes, value, selected, name, candidate, intent, attempt) {
  const _func = shapes.request.submissionName;
  if (_func(name)) {
    return _M0FP45actql5actql20client__wire__policy6export14wire__is__text(intent) && _M0MP35actql5actql20client__wire__policy16SubmissionReader14named__attemptGRP45actql5actql20client__wire__policy6export9WireValueE(_M0MP45actql5actql20client__wire__policy6export16SubmissionShapes6reader(shapes), value, selected, _M0FP45actql5actql20client__wire__policy6export12wire__string(name), candidate, _M0FP45actql5actql20client__wire__policy6export12wire__string(intent), attempt);
  } else {
    return false;
  }
}
function _M0FP45actql5actql20client__wire__policy6export26node__startup__state__root(has_override, supplied, resolve_path, resolve_home) {
  const original = has_override ? supplied : undefined;
  const _bind = _M0FP45actql5actql20physical__operations7startup21node__state__location(original, resolve_path, resolve_home);
  if (_bind === undefined) {
    return _M0FP45actql5actql20client__wire__policy6export22absent__startup__value();
  } else {
    const _Some = _bind;
    const _path = _Some;
    return _M0FP45actql5actql20client__wire__policy6export22startup__string__value(_path);
  }
}
function _M0FP45actql5actql20client__wire__policy6export29node__startup__file__platform(os, arch) {
  const _bind = _M0FP45actql5actql20physical__operations7startup27node__files__platform__name(os, arch);
  if (_bind === undefined) {
    return _M0FP45actql5actql20client__wire__policy6export22absent__startup__value();
  } else {
    const _Some = _bind;
    const _name = _Some;
    return _M0FP45actql5actql20client__wire__policy6export22startup__string__value(_name);
  }
}
function _M0FP45actql5actql20client__wire__policy6export14response__same(left, right, name) {
  return _M0FP45actql5actql20client__wire__policy6export11wire__equal(_M0FP45actql5actql20client__wire__policy6export11wire__field(left, name), _M0FP45actql5actql20client__wire__policy6export11wire__field(right, name));
}
function _M0FP45actql5actql20client__wire__policy6export16response__unique(items, key) {
  const _p = items.length;
  let names;
  if (_p <= 0) {
    names = new _M0TPB5ArrayGsE([], 0);
  } else {
    const _p$2 = _M0MPC15array5Array20unsafe__make__uninitGUssEE(_p);
    let _tmp = 0;
    while (true) {
      const _p$3 = _tmp;
      if (_p$3 < _p) {
        const _p$4 = _M0FP45actql5actql20client__wire__policy6export12wire__string(_M0FP45actql5actql20client__wire__policy6export11wire__field(_p$3 >>> 0 < items.length ? items[_p$3] : $oob(), key));
        _p$2.buf[_p$3] = _p$4;
        _tmp = _p$3 + 1 | 0;
        continue;
      } else {
        break;
      }
    }
    names = _p$2;
  }
  _M0MPC15array5Array4sortGsE(names);
  const _bind = names.len;
  let _tmp = 1;
  while (true) {
    const i = _tmp;
    if (i < _bind) {
      const _bind$2 = i - 1 | 0;
      if (_bind$2 < 0 || _bind$2 >= names.len) {
        $panic();
      }
      const _tmp$2 = names.buf[_bind$2];
      if (i < 0 || i >= names.len) {
        $panic();
      }
      if (_tmp$2 === names.buf[i]) {
        return false;
      }
      _tmp = i + 1 | 0;
      continue;
    } else {
      break;
    }
  }
  return true;
}
function _M0FP45actql5actql20client__wire__policy6export23wire__resource__listing(value, expected) {
  const items = _M0FP45actql5actql20client__wire__policy6export11wire__array(_M0FP45actql5actql20client__wire__policy6export11wire__field(value, "resources"));
  return _M0FP45actql5actql20client__wire__policy6export14response__same(value, expected, "resourceConnection") && (items.length + 0 <= _M0FP45actql5actql20client__wire__policy6export12wire__number(_M0FP45actql5actql20client__wire__policy6export11wire__field(expected, "limit")) && _M0FP45actql5actql20client__wire__policy6export16response__unique(items, "name"));
}
function _M0FP45actql5actql20client__wire__policy6export17resource__matches(value, expected) {
  return _M0FP45actql5actql20client__wire__policy6export14response__same(value, expected, "resourceConnection") && _M0FP45actql5actql20client__wire__policy6export14response__same(value, expected, "resource");
}
function _M0FP45actql5actql20client__wire__policy6export20read__resource__text(text, expected, size, parse) {
  return _M0FP45actql5actql20client__wire__policy6export14wire__is__text(text) && size(_M0FP45actql5actql20client__wire__policy6export12wire__string(text)) <= _M0FP45actql5actql20client__wire__policy6export12wire__number(_M0FP45actql5actql20client__wire__policy6export11wire__field(expected, "maxBytes")) ? parse(_M0FP45actql5actql20client__wire__policy6export12wire__string(text)) : _M0FP45actql5actql20client__wire__policy6export19missing__attachment();
}
function _M0FP45actql5actql20client__wire__policy6export26wire__resource__inspection(value, expected, size, parse) {
  if (_M0FP45actql5actql20client__wire__policy6export17resource__matches(value, expected)) {
    const summary = _M0FP45actql5actql20client__wire__policy6export11wire__field(value, "summaryJson");
    const reason = _M0FP45actql5actql20client__wire__policy6export11wire__field(value, "reason");
    return _M0FP45actql5actql20client__wire__policy6export12wire__string(_M0FP45actql5actql20client__wire__policy6export11wire__field(value, "status")) === "ready" ? _M0FP45actql5actql20client__wire__policy6export15wire__undefined(reason) && _M0FP45actql5actql20client__wire__policy6export15request__object(_M0FP45actql5actql20client__wire__policy6export20read__resource__text(summary, expected, size, parse)) : _M0FP45actql5actql20client__wire__policy6export15wire__undefined(summary) && !_M0FP45actql5actql20client__wire__policy6export15wire__undefined(reason);
  } else {
    return false;
  }
}
function _M0FP45actql5actql20client__wire__policy6export20wire__resource__peek(value, expected, size, parse) {
  if (_M0FP45actql5actql20client__wire__policy6export17resource__matches(value, expected) && _M0FP45actql5actql20client__wire__policy6export15wire__is__array(_M0FP45actql5actql20client__wire__policy6export11wire__field(expected, "fields"))) {
    const fields = _M0FP45actql5actql20client__wire__policy6export11wire__array(_M0FP45actql5actql20client__wire__policy6export11wire__field(value, "fields"));
    const requested = _M0FP45actql5actql20client__wire__policy6export11wire__array(_M0FP45actql5actql20client__wire__policy6export11wire__field(expected, "fields"));
    if (fields.length === requested.length) {
      const _bind = fields.length;
      let _tmp = 0;
      while (true) {
        const i = _tmp;
        if (i < _bind) {
          if (!_M0FP45actql5actql20client__wire__policy6export11wire__equal(i >>> 0 < fields.length ? fields[i] : $oob(), i >>> 0 < requested.length ? requested[i] : $oob())) {
            return false;
          }
          _tmp = i + 1 | 0;
          continue;
        } else {
          break;
        }
      }
      const decoded = _M0FP45actql5actql20client__wire__policy6export20read__resource__text(_M0FP45actql5actql20client__wire__policy6export11wire__field(value, "rowsJson"), expected, size, parse);
      if (_M0FP45actql5actql20client__wire__policy6export15wire__is__array(decoded)) {
        const rows = _M0FP45actql5actql20client__wire__policy6export11wire__array(decoded);
        const bound = _M0FP45actql5actql20client__wire__policy6export12wire__number(_M0FP45actql5actql20client__wire__policy6export11wire__field(expected, "maxRows"));
        const count = rows.length + 0;
        if (count <= bound && (_M0FP45actql5actql20client__wire__policy6export10wire__true(_M0FP45actql5actql20client__wire__policy6export11wire__field(value, "limited")) || count < bound)) {
          const _bind$2 = rows.length;
          let _tmp$2 = 0;
          while (true) {
            const _ = _tmp$2;
            if (_ < _bind$2) {
              const row = rows[_];
              if (_M0FP45actql5actql20client__wire__policy6export15request__object(row) && _M0FP45actql5actql20client__wire__policy6export18wire__object__keys(row).length === fields.length) {
                const _bind$3 = fields.length;
                let _tmp$3 = 0;
                while (true) {
                  const _$2 = _tmp$3;
                  if (_$2 < _bind$3) {
                    const field = fields[_$2];
                    const key = _M0FP45actql5actql20client__wire__policy6export12wire__string(field);
                    if (_M0FP45actql5actql20client__wire__policy6export9wire__has(row, key)) {
                      const item = _M0FP45actql5actql20client__wire__policy6export11wire__field(row, key);
                      let _tmp$4;
                      if (_M0FP45actql5actql20client__wire__policy6export10wire__null(item)) {
                        _tmp$4 = true;
                      } else {
                        let _tmp$5;
                        if (_M0FP45actql5actql20client__wire__policy6export13wire__boolean(item)) {
                          _tmp$5 = true;
                        } else {
                          let _tmp$6;
                          if (_M0FP45actql5actql20client__wire__policy6export14wire__is__text(item)) {
                            _tmp$6 = true;
                          } else {
                            const _p = _M0FP45actql5actql20client__wire__policy6export12wire__number(item);
                            _tmp$6 = _p >= _M0FPB18double__min__value && _p <= _M0FPB18double__max__value;
                          }
                          _tmp$5 = _tmp$6;
                        }
                        _tmp$4 = _tmp$5;
                      }
                      if (_tmp$4) {
                      } else {
                        return false;
                      }
                    } else {
                      return false;
                    }
                    _tmp$3 = _$2 + 1 | 0;
                    continue;
                  } else {
                    break;
                  }
                }
              } else {
                return false;
              }
              _tmp$2 = _ + 1 | 0;
              continue;
            } else {
              break;
            }
          }
          return true;
        } else {
          return false;
        }
      } else {
        return false;
      }
    } else {
      return false;
    }
  } else {
    return false;
  }
}
function _M0FP45actql5actql20client__wire__policy6export23client__request__limits() {
  return _M0FP35actql5actql20client__wire__policy15request__limits();
}
function _M0FP45actql5actql20client__wire__policy6export28client__workspace__assertion(asserted, installed) {
  return _M0FP35actql5actql20client__wire__policy18workspace__matches(_M0FP45actql5actql20client__wire__policy6export15wire__undefined(asserted) ? undefined : _M0FP45actql5actql20client__wire__policy6export12wire__string(asserted), _M0FP45actql5actql20client__wire__policy6export12wire__string(installed));
}
function _M0FP45actql5actql20client__wire__policy6export32valid__client__submission__label(text, bytes) {
  return _M0FP35actql5actql20client__wire__policy24valid__submission__label(text, bytes);
}
function _M0FP45actql5actql20client__wire__policy6export19owner__wire__fields(value, fields) {
  const actual = _M0FP45actql5actql20client__wire__policy6export18wire__object__keys(value);
  if (actual.length === fields.length) {
    const _p = _M0MPC15array10FixedArray4iterGRP35actql5actql20client__wire__policy16ObservationLimitGdEE(actual);
    let _tmp;
    while (true) {
      const _p$2 = _M0MPB4Iter4nextGRP35actql5actql20client__wire__policy16ObservationLimitGdEE(_p);
      if (_p$2 === undefined) {
        _tmp = true;
        break;
      } else {
        const _p$3 = _p$2;
        const _p$4 = _p$3;
        const _p$5 = _M0MPC15array10FixedArray4iterGRP35actql5actql20client__wire__policy16ObservationLimitGdEE(fields);
        let _tmp$2;
        while (true) {
          const _p$6 = _M0MPB4Iter4nextGRP35actql5actql20client__wire__policy16ObservationLimitGdEE(_p$5);
          if (_p$6 === undefined) {
            _tmp$2 = false;
            break;
          } else {
            const _p$7 = _p$6;
            const _p$8 = _p$7;
            if (_p$8 === _p$4) {
              _tmp$2 = true;
              break;
            }
            continue;
          }
        }
        if (_tmp$2) {
        } else {
          _tmp = false;
          break;
        }
        continue;
      }
    }
    return _tmp;
  } else {
    return false;
  }
}
function _M0FP45actql5actql20client__wire__policy6export24request__program_2einner(body, check) {
  const input = _M0FP45actql5actql20client__wire__policy6export11wire__field(body, "input");
  if (_M0FP45actql5actql20client__wire__policy6export15request__object(input)) {
    const kind = _M0FP45actql5actql20client__wire__policy6export12wire__string(_M0FP45actql5actql20client__wire__policy6export11wire__field(body, "kind"));
    if (kind === "program") {
      return _M0DTP35actql5actql20client__wire__policy12ProgramInput8Document__;
    }
    if (kind === (check ? "text" : "aql") && (_M0FP45actql5actql20client__wire__policy6export19owner__wire__fields(input, ["text", "format"]) || _M0FP45actql5actql20client__wire__policy6export19owner__wire__fields(input, ["text", "format", "parameterDeclarations"]))) {
      const declarations = _M0FP45actql5actql20client__wire__policy6export11wire__field(input, "parameterDeclarations");
      if (_M0FP45actql5actql20client__wire__policy6export15wire__undefined(declarations) || _M0FP45actql5actql20client__wire__policy6export15request__object(declarations)) {
        const text = _M0FP45actql5actql20client__wire__policy6export12wire__string(_M0FP45actql5actql20client__wire__policy6export11wire__field(input, "text"));
        return new _M0DTP35actql5actql20client__wire__policy12ProgramInput6Source(text, _M0FP45actql5actql20client__wire__policy6export12wire__string(_M0FP45actql5actql20client__wire__policy6export11wire__field(input, "format")), !_M0FP45actql5actql20client__wire__policy6export15wire__undefined(declarations), !check || _M0FP45actql5actql20client__wire__policy6export21request__well__formed(text));
      } else {
        return _M0DTP35actql5actql20client__wire__policy12ProgramInput7Invalid__;
      }
    } else {
      return _M0DTP35actql5actql20client__wire__policy12ProgramInput7Invalid__;
    }
  } else {
    return _M0DTP35actql5actql20client__wire__policy12ProgramInput7Invalid__;
  }
}
function _M0FP45actql5actql20client__wire__policy6export15request__extent(body) {
  return new _M0TP35actql5actql20client__wire__policy13RequestExtent(_M0FP45actql5actql20client__wire__policy6export12wire__number(_M0FP45actql5actql20client__wire__policy6export11wire__field(body, "maxWireBytes")), _M0FP45actql5actql20client__wire__policy6export12wire__number(_M0FP45actql5actql20client__wire__policy6export11wire__field(body, "maxNodes")), _M0FP45actql5actql20client__wire__policy6export12wire__number(_M0FP45actql5actql20client__wire__policy6export11wire__field(body, "maxDepth")));
}
function _M0FP45actql5actql20client__wire__policy6export19request__parameters(body) {
  const parameters = _M0FP45actql5actql20client__wire__policy6export11wire__field(body, "parameters");
  return _M0FP45actql5actql20client__wire__policy6export10wire__null(parameters) || _M0FP45actql5actql20client__wire__policy6export15request__object(parameters);
}
function _M0FP45actql5actql20client__wire__policy6export21run__reference__facts(value) {
  return _M0FP45actql5actql20client__wire__policy6export20wire__run__reference(value, (namespace_id, authority_scope_cid, run_definition_cid) => new _M0TP35actql5actql20client__wire__policy17RunReferenceFacts(namespace_id, authority_scope_cid, run_definition_cid));
}
function _M0MP45actql5actql20client__wire__policy6export13RequestShapes13read__control(self, operation, body) {
  _L: {
    switch (operation) {
      case "run-sample": {
        const selector = _M0FP45actql5actql20client__wire__policy6export11wire__field(body, "selector");
        const _func = self.sample;
        return _func(selector) ? new _M0DTP35actql5actql20client__wire__policy7RunRead6Sample(_M0FP45actql5actql20client__wire__policy6export9wire__has(body, "nextRevision"), _M0FP45actql5actql20client__wire__policy6export12wire__string(_M0FP45actql5actql20client__wire__policy6export11wire__field(selector, "role")), _M0FP45actql5actql20client__wire__policy6export12wire__string(_M0FP45actql5actql20client__wire__policy6export11wire__field(_M0FP45actql5actql20client__wire__policy6export11wire__field(selector, "step"), "by")), !_M0FP45actql5actql20client__wire__policy6export15wire__undefined(_M0FP45actql5actql20client__wire__policy6export11wire__field(selector, "input_port_id"))) : undefined;
      }
      case "lookup-control-operation": {
        const reference = _M0FP45actql5actql20client__wire__policy6export11wire__field(body, "operationRef");
        const _func$2 = self.control;
        return _func$2(reference) ? new _M0DTP35actql5actql20client__wire__policy7RunRead13LookupControl(_M0FP45actql5actql20client__wire__policy6export21run__reference__facts(_M0FP45actql5actql20client__wire__policy6export11wire__field(reference, "run_ref")), _M0FP45actql5actql20client__wire__policy6export12wire__string(_M0FP45actql5actql20client__wire__policy6export11wire__field(reference, "operation_id"))) : undefined;
      }
      case "resume-run": {
        const command = _M0FP45actql5actql20client__wire__policy6export11wire__field(body, "command");
        const _func$3 = self.command;
        if (_func$3(command)) {
          const interval = _M0FP45actql5actql20client__wire__policy6export11wire__field(command, "interval");
          return _M0FP45actql5actql20client__wire__policy6export15request__object(interval) ? new _M0DTP35actql5actql20client__wire__policy7RunRead6Resume(_M0FP45actql5actql20client__wire__policy6export21run__reference__facts(_M0FP45actql5actql20client__wire__policy6export11wire__field(command, "run_ref")), _M0FP45actql5actql20client__wire__policy6export12wire__string(_M0FP45actql5actql20client__wire__policy6export11wire__field(command, "operation_id")), _M0FP45actql5actql20client__wire__policy6export12wire__string(_M0FP45actql5actql20client__wire__policy6export11wire__field(command, "operation")), _M0FP45actql5actql20client__wire__policy6export10wire__null(_M0FP45actql5actql20client__wire__policy6export11wire__field(interval, "guards")), _M0FP45actql5actql20client__wire__policy6export12wire__string(_M0FP45actql5actql20client__wire__policy6export11wire__field(interval, "until"))) : undefined;
        } else {
          return undefined;
        }
      }
      case "inspect-run": {
        break _L;
      }
      case "run-plan": {
        break _L;
      }
      case "run-explanation": {
        break _L;
      }
      case "run-explanation-context": {
        break _L;
      }
      default: {
        return undefined;
      }
    }
  }
  return _M0DTP35actql5actql20client__wire__policy7RunRead4View__;
}
function _M0FP45actql5actql20client__wire__policy6export15owner__identity(owner) {
  return new _M0TP45actql5actql20client__wire__policy6export13OwnerIdentity(_M0FP45actql5actql20client__wire__policy6export12wire__string(_M0FP45actql5actql20client__wire__policy6export11wire__field(owner, "kind")), _M0FP45actql5actql20client__wire__policy6export12wire__string(_M0FP45actql5actql20client__wire__policy6export11wire__field(owner, "scopeCid")), _M0FP45actql5actql20client__wire__policy6export12wire__string(_M0FP45actql5actql20client__wire__policy6export11wire__field(owner, "streamCid")));
}
function _M0FP45actql5actql20client__wire__policy6export13owner__limits(entries, bytes) {
  return _M0FP35actql5actql20client__wire__policy21valid__wait__revision(entries) && (entries >= 1 && (entries <= 1000 && (_M0FP35actql5actql20client__wire__policy21valid__wait__revision(bytes) && (bytes >= 1024 && bytes <= 65536))));
}
function _M0FP45actql5actql20client__wire__policy6export27valid__owner__wire__request(body, cursor_shape) {
  const cursors = _M0FP45actql5actql20client__wire__policy6export11wire__field(body, "cursors");
  if (_M0FP45actql5actql20client__wire__policy6export15wire__is__array(cursors)) {
    const cursors$2 = _M0FP45actql5actql20client__wire__policy6export11wire__array(cursors);
    let _tmp;
    if (cursors$2.length <= 5) {
      const _p = _M0MPC15array10FixedArray4iterGRP45actql5actql20client__wire__policy6export9WireValueE(cursors$2);
      let _tmp$2;
      while (true) {
        const _p$2 = _M0MPB4Iter4nextGRP45actql5actql20client__wire__policy6export9WireValueE(_p);
        if (_p$2.$tag === 1) {
          const _p$3 = _p$2;
          const _p$4 = _p$3._0;
          if (cursor_shape(_p$4)) {
          } else {
            _tmp$2 = false;
            break;
          }
          continue;
        } else {
          _tmp$2 = true;
          break;
        }
      }
      _tmp = _tmp$2;
    } else {
      _tmp = false;
    }
    if (_tmp) {
      const keys = new _M0TPB5ArrayGRP45actql5actql20client__wire__policy6export13OwnerIdentityE([], 0);
      const _bind = cursors$2.length;
      let _tmp$2 = 0;
      while (true) {
        const _ = _tmp$2;
        if (_ < _bind) {
          const cursor = cursors$2[_];
          const owner = _M0FP45actql5actql20client__wire__policy6export15owner__identity(_M0FP45actql5actql20client__wire__policy6export11wire__field(cursor, "owner"));
          if (!_M0MPC15array5Array8containsGRP45actql5actql20client__wire__policy6export13OwnerIdentityE(keys, owner)) {
            _M0MPC15array5Array4pushGUsRP45actql5actql20client__wire__policy6export9WireValueEE(keys, owner);
          } else {
            return false;
          }
          _tmp$2 = _ + 1 | 0;
          continue;
        } else {
          break;
        }
      }
      return _M0FP45actql5actql20client__wire__policy6export13owner__limits(_M0FP45actql5actql20client__wire__policy6export12wire__number(_M0FP45actql5actql20client__wire__policy6export11wire__field(body, "maxEntries")), _M0FP45actql5actql20client__wire__policy6export12wire__number(_M0FP45actql5actql20client__wire__policy6export11wire__field(body, "maxWireBytes")));
    } else {
      return false;
    }
  } else {
    return false;
  }
}
function _M0FP45actql5actql20client__wire__policy6export22admit__client__requestN3getS2552(body, key) {
  return _M0FP45actql5actql20client__wire__policy6export11wire__field(body, key);
}
function _M0FP45actql5actql20client__wire__policy6export22admit__client__requestN4textS2553(body, key) {
  return _M0FP45actql5actql20client__wire__policy6export12wire__string(_M0FP45actql5actql20client__wire__policy6export22admit__client__requestN3getS2552(body, key));
}
function _M0FP45actql5actql20client__wire__policy6export22admit__client__requestN6numberS2554(body, key) {
  return _M0FP45actql5actql20client__wire__policy6export12wire__number(_M0FP45actql5actql20client__wire__policy6export22admit__client__requestN3getS2552(body, key));
}
function _M0FP45actql5actql20client__wire__policy6export22admit__client__request(limits, shapes, operation, body) {
  if (_M0FP45actql5actql20client__wire__policy6export15request__object(body)) {
    const _func = shapes.keys;
    const _bind = _func(operation, body);
    if (_bind === undefined) {
      return false;
    } else {
      const _Some = _bind;
      const _keys = _Some;
      const template = operation === "check" && _M0FP45actql5actql20client__wire__policy6export22admit__client__requestN4textS2553(body, "scope") === "template_only";
      const expected = template ? _M0MPC15array10FixedArray10from__iterGsE(_M0MPB4Iter6filterGsE(_M0MPC15array10FixedArray4iterGRP35actql5actql20client__wire__policy16ObservationLimitGdEE(_keys), (key) => {
        const _p = "parameters";
        return !(key === _p);
      })) : _keys;
      let _tmp;
      if (_M0FP45actql5actql20client__wire__policy6export19owner__wire__fields(body, expected)) {
        let _tmp$2;
        const _func$2 = shapes.connection;
        if (_func$2(_M0FP45actql5actql20client__wire__policy6export22admit__client__requestN3getS2552(body, "connection"))) {
          const _func$3 = shapes.optional;
          _tmp$2 = _func$3(operation, body);
        } else {
          _tmp$2 = false;
        }
        _tmp = _tmp$2;
      } else {
        _tmp = false;
      }
      if (_tmp) {
        _L: {
          _L$2: {
            _L$3: {
              switch (operation) {
                case "connect": {
                  return true;
                }
                case "check": {
                  return _M0MP35actql5actql20client__wire__policy13RequestLimits7accepts(limits, new _M0DTP35actql5actql20client__wire__policy13ClientRequest5Check(_M0FP45actql5actql20client__wire__policy6export22admit__client__requestN4textS2553(body, "scope"), _M0FP45actql5actql20client__wire__policy6export24request__program_2einner(body, true), !template && _M0FP45actql5actql20client__wire__policy6export19request__parameters(body)));
                }
                case "submit": {
                  return _M0MP35actql5actql20client__wire__policy13RequestLimits7accepts(limits, new _M0DTP35actql5actql20client__wire__policy13ClientRequest6Submit(_M0FP45actql5actql20client__wire__policy6export22admit__client__requestN4textS2553(body, "requestId"), _M0FP45actql5actql20client__wire__policy6export24request__program_2einner(body, false)));
                }
                case "plan": {
                  break _L$3;
                }
                case "static-explanation": {
                  break _L$3;
                }
                case "submit-intent": {
                  break _L$2;
                }
                case "submit-named-intent": {
                  break _L$2;
                }
                case "restart-intent": {
                  break _L$2;
                }
                case "lookup-submission": {
                  const _func$2 = shapes.submission;
                  return _func$2(_M0FP45actql5actql20client__wire__policy6export22admit__client__requestN3getS2552(body, "submissionRef"));
                }
                case "lookup-request": {
                  break _L;
                }
                case "cancel-request": {
                  break _L;
                }
                case "resources": {
                  const query = _M0FP45actql5actql20client__wire__policy6export22admit__client__requestN3getS2552(body, "query");
                  return _M0FP45actql5actql20client__wire__policy6export14wire__is__text(query) && _M0MP35actql5actql20client__wire__policy13RequestLimits7accepts(limits, new _M0DTP35actql5actql20client__wire__policy13ClientRequest9Resources(_M0FP45actql5actql20client__wire__policy6export22admit__client__requestN4textS2553(body, "resourceConnection"), _M0FP45actql5actql20client__wire__policy6export12wire__string(query), _M0FP45actql5actql20client__wire__policy6export22admit__client__requestN6numberS2554(body, "limit")));
                }
                case "resource-inspect": {
                  return _M0MP35actql5actql20client__wire__policy13RequestLimits7accepts(limits, new _M0DTP35actql5actql20client__wire__policy13ClientRequest7Inspect(_M0FP45actql5actql20client__wire__policy6export22admit__client__requestN4textS2553(body, "resourceConnection"), _M0FP45actql5actql20client__wire__policy6export22admit__client__requestN4textS2553(body, "resource"), _M0FP45actql5actql20client__wire__policy6export22admit__client__requestN6numberS2554(body, "maxBytes")));
                }
                case "resource-peek": {
                  const fields = _M0FP45actql5actql20client__wire__policy6export22admit__client__requestN3getS2552(body, "fields");
                  if (_M0FP45actql5actql20client__wire__policy6export15wire__is__array(fields)) {
                    const items = _M0FP45actql5actql20client__wire__policy6export11wire__array(fields);
                    return _M0MP35actql5actql20client__wire__policy13RequestLimits7accepts(limits, new _M0DTP35actql5actql20client__wire__policy13ClientRequest4Peek(_M0FP45actql5actql20client__wire__policy6export22admit__client__requestN4textS2553(body, "resourceConnection"), _M0FP45actql5actql20client__wire__policy6export22admit__client__requestN4textS2553(body, "resource"), _M0FP45actql5actql20client__wire__policy6export22admit__client__requestN6numberS2554(body, "maxRows"), _M0FP45actql5actql20client__wire__policy6export22admit__client__requestN6numberS2554(body, "maxBytes"), items.length, (i) => _M0FP45actql5actql20client__wire__policy6export12wire__string(i >>> 0 < items.length ? items[i] : $oob())));
                  } else {
                    return false;
                  }
                }
                case "checkpoints": {
                  const cursor = _M0FP45actql5actql20client__wire__policy6export22admit__client__requestN3getS2552(body, "after");
                  return _M0FP45actql5actql20client__wire__policy6export14wire__is__text(cursor) && _M0MP35actql5actql20client__wire__policy13RequestLimits7accepts(limits, new _M0DTP35actql5actql20client__wire__policy13ClientRequest11Checkpoints(_M0FP45actql5actql20client__wire__policy6export12wire__string(cursor), _M0FP45actql5actql20client__wire__policy6export22admit__client__requestN6numberS2554(body, "limit")));
                }
                case "checkpoint-review": {
                  return _M0MP35actql5actql20client__wire__policy13RequestLimits7accepts(limits, new _M0DTP35actql5actql20client__wire__policy13ClientRequest6Review(_M0FP45actql5actql20client__wire__policy6export22admit__client__requestN4textS2553(body, "checkpointCid"), _M0FP45actql5actql20client__wire__policy6export22admit__client__requestN6numberS2554(body, "maxBytes")));
                }
                case "resolve": {
                  const list = _M0FP45actql5actql20client__wire__policy6export22admit__client__requestN3getS2552(body, "items");
                  if (_M0FP45actql5actql20client__wire__policy6export15wire__is__array(list)) {
                    const items = _M0FP45actql5actql20client__wire__policy6export11wire__array(list);
                    return _M0MP35actql5actql20client__wire__policy13RequestLimits7accepts(limits, new _M0DTP35actql5actql20client__wire__policy13ClientRequest7Resolve(items.length, (i) => {
                      const item = i >>> 0 < items.length ? items[i] : $oob();
                      const _func$3 = shapes.resolve;
                      return _func$3(item) ? _M0FP45actql5actql20client__wire__policy6export12wire__string(_M0FP45actql5actql20client__wire__policy6export11wire__field(item, "checkpointCid")) : "";
                    }));
                  } else {
                    return false;
                  }
                }
                default: {
                  const run = _M0FP45actql5actql20client__wire__policy6export22admit__client__requestN3getS2552(body, "ref");
                  const _func$3 = shapes.run;
                  if (_func$3(run)) {
                    _L$4: {
                      _L$5: {
                        switch (operation) {
                          case "attach": {
                            return true;
                          }
                          case "status": {
                            return true;
                          }
                          case "reconcile": {
                            return true;
                          }
                          case "owner-observations": {
                            return _M0FP45actql5actql20client__wire__policy6export27valid__owner__wire__request(body, shapes.cursor);
                          }
                          case "wait": {
                            return _M0FP45actql5actql20client__wire__policy6export25valid__wait__wire__fields(_M0FP45actql5actql20client__wire__policy6export22admit__client__requestN3getS2552(body, "until"), _M0FP45actql5actql20client__wire__policy6export22admit__client__requestN3getS2552(body, "since"));
                          }
                          case "cancel": {
                            break _L$5;
                          }
                          case "lookup-cancellation": {
                            break _L$5;
                          }
                          case "delivery-attempt": {
                            return _M0MP35actql5actql20client__wire__policy13RequestLimits7accepts(limits, new _M0DTP35actql5actql20client__wire__policy13ClientRequest8Delivery(_M0FP45actql5actql20client__wire__policy6export22admit__client__requestN4textS2553(body, "resultName"), _M0FP45actql5actql20client__wire__policy6export22admit__client__requestN4textS2553(body, "attemptId")));
                          }
                          case "read": {
                            break _L$4;
                          }
                          case "result-describe": {
                            break _L$4;
                          }
                          default: {
                            const _bind$2 = _M0MP45actql5actql20client__wire__policy6export13RequestShapes13read__control(shapes, operation, body);
                            if (_bind$2 === undefined) {
                              return false;
                            } else {
                              const _Some$2 = _bind$2;
                              const _read = _Some$2;
                              return _M0MP35actql5actql20client__wire__policy13RequestLimits7accepts(limits, new _M0DTP35actql5actql20client__wire__policy13ClientRequest11Interactive(_M0FP45actql5actql20client__wire__policy6export21run__reference__facts(run), _read, _M0FP45actql5actql20client__wire__policy6export15request__extent(body)));
                            }
                          }
                        }
                      }
                      if (operation === "cancel") {
                        const attempt = _M0FP45actql5actql20client__wire__policy6export22admit__client__requestN3getS2552(body, "attemptRef");
                        let _tmp$2;
                        const _func$4 = shapes.attempt;
                        if (_func$4(attempt)) {
                          _tmp$2 = _M0MP35actql5actql20client__wire__policy13RequestLimits7accepts(limits, new _M0DTP35actql5actql20client__wire__policy13ClientRequest6Cancel(_M0FP45actql5actql20client__wire__policy6export12wire__string(_M0FP45actql5actql20client__wire__policy6export11wire__field(attempt, "operation"))));
                        } else {
                          _tmp$2 = false;
                        }
                        if (_tmp$2) {
                        } else {
                          return false;
                        }
                      }
                      const _func$4 = shapes.cancellation;
                      return _func$4(_M0FP45actql5actql20client__wire__policy6export20cancellation__fields(run, _M0FP45actql5actql20client__wire__policy6export22admit__client__requestN3getS2552(body, "cancelId"), _M0FP45actql5actql20client__wire__policy6export22admit__client__requestN3getS2552(body, "expectedRevision")));
                    }
                    return _M0MP35actql5actql20client__wire__policy13RequestLimits7accepts(limits, new _M0DTP35actql5actql20client__wire__policy13ClientRequest4Read(_M0FP45actql5actql20client__wire__policy6export22admit__client__requestN4textS2553(body, "resultName"), _M0FP45actql5actql20client__wire__policy6export22admit__client__requestN4textS2553(body, "attemptId"), _M0FP45actql5actql20client__wire__policy6export22admit__client__requestN4textS2553(body, "format"), operation === "read" ? undefined : _M0FP45actql5actql20client__wire__policy6export15request__extent(body)));
                  } else {
                    return false;
                  }
                }
              }
            }
            return _M0MP35actql5actql20client__wire__policy13RequestLimits7accepts(limits, new _M0DTP35actql5actql20client__wire__policy13ClientRequest4Plan(_M0FP45actql5actql20client__wire__policy6export24request__program_2einner(body, false), _M0FP45actql5actql20client__wire__policy6export19request__parameters(body), _M0FP45actql5actql20client__wire__policy6export15request__extent(body)));
          }
          const submission = _M0FP45actql5actql20client__wire__policy6export22admit__client__requestN3getS2552(body, "submissionRef");
          const attempt = _M0FP45actql5actql20client__wire__policy6export22admit__client__requestN3getS2552(body, "attemptRef");
          let _tmp$2;
          const _func$2 = shapes.submission;
          if (_func$2(submission)) {
            let _tmp$3;
            const _func$3 = shapes.attempt;
            if (_func$3(attempt)) {
              let _tmp$4;
              let _tmp$5;
              const _p = "restart-intent";
              if (!(operation === _p)) {
                _tmp$5 = true;
              } else {
                const _func$4 = shapes.restart;
                _tmp$5 = _func$4(_M0FP45actql5actql20client__wire__policy6export22admit__client__requestN3getS2552(body, "unresolvedHistory"), submission);
              }
              if (_tmp$5) {
                let _tmp$6;
                const _p$2 = "submit-named-intent";
                if (!(operation === _p$2)) {
                  _tmp$6 = true;
                } else {
                  const _func$4 = shapes.submissionName;
                  _tmp$6 = _func$4(_M0FP45actql5actql20client__wire__policy6export22admit__client__requestN3getS2552(body, "requestName"));
                }
                _tmp$4 = _tmp$6;
              } else {
                _tmp$4 = false;
              }
              _tmp$3 = _tmp$4;
            } else {
              _tmp$3 = false;
            }
            _tmp$2 = _tmp$3;
          } else {
            _tmp$2 = false;
          }
          if (_tmp$2) {
            return _M0MP35actql5actql20client__wire__policy13RequestLimits7accepts(limits, new _M0DTP35actql5actql20client__wire__policy13ClientRequest6Intent(_M0FP45actql5actql20client__wire__policy6export12wire__string(_M0FP45actql5actql20client__wire__policy6export11wire__field(submission, "nonce")), _M0FP45actql5actql20client__wire__policy6export22admit__client__requestN4textS2553(body, "intentCid"), _M0FP45actql5actql20client__wire__policy6export12wire__string(_M0FP45actql5actql20client__wire__policy6export11wire__field(attempt, "operation")), _M0FP45actql5actql20client__wire__policy6export24request__program_2einner(body, false), _M0FP45actql5actql20client__wire__policy6export19request__parameters(body)));
          } else {
            return false;
          }
        }
        return _M0MP35actql5actql20client__wire__policy13RequestLimits7accepts(limits, new _M0DTP35actql5actql20client__wire__policy13ClientRequest9RequestId(_M0FP45actql5actql20client__wire__policy6export22admit__client__requestN4textS2553(body, "requestId")));
      } else {
        return false;
      }
    }
  } else {
    return false;
  }
}
function _M0FP45actql5actql20client__wire__policy6export17response__matches(left, key, right, other) {
  return _M0FP45actql5actql20client__wire__policy6export11wire__equal(_M0FP45actql5actql20client__wire__policy6export11wire__field(left, key), _M0FP45actql5actql20client__wire__policy6export11wire__field(right, other));
}
function _M0FP45actql5actql20client__wire__policy6export25wire__result__description(value, expected) {
  const serialization = _M0FP45actql5actql20client__wire__policy6export11wire__field(value, "serialization");
  const format = _M0FP45actql5actql20client__wire__policy6export12wire__string(_M0FP45actql5actql20client__wire__policy6export11wire__field(expected, "format"));
  const _p = _M0FP45actql5actql20client__wire__policy6export21run__reference__facts(_M0FP45actql5actql20client__wire__policy6export11wire__field(value, "ref"));
  const _p$2 = _M0FP45actql5actql20client__wire__policy6export21run__reference__facts(_M0FP45actql5actql20client__wire__policy6export11wire__field(expected, "ref"));
  if (_p.namespace_id === _p$2.namespace_id && _p.authority_scope_cid === _p$2.authority_scope_cid && _p.run_definition_cid === _p$2.run_definition_cid) {
    return _M0FP45actql5actql20client__wire__policy6export14response__same(value, expected, "resultName") && (_M0FP45actql5actql20client__wire__policy6export14response__same(serialization, expected, "format") && (_M0FP45actql5actql20client__wire__policy6export12wire__string(_M0FP45actql5actql20client__wire__policy6export11wire__field(serialization, "version")) === `actql-${format}/0.1` && _M0FP45actql5actql20client__wire__policy6export16response__unique(_M0FP45actql5actql20client__wire__policy6export11wire__array(_M0FP45actql5actql20client__wire__policy6export11wire__field(value, "columns")), "name")));
  } else {
    return false;
  }
}
function _M0FP45actql5actql20client__wire__policy6export31explanation__step__key__matches(original, fact) {
  const key = _M0FP45actql5actql20client__wire__policy6export11wire__field(original, "key");
  const facts_key = _M0FP45actql5actql20client__wire__policy6export11wire__field(fact, "key");
  const occurrence = _M0FP45actql5actql20client__wire__policy6export11wire__field(key, "occurrence");
  const facts_occurrence = _M0FP45actql5actql20client__wire__policy6export11wire__field(facts_key, "occurrence");
  return _M0FP45actql5actql20client__wire__policy6export14response__same(key, facts_key, "self_cid") && (_M0FP45actql5actql20client__wire__policy6export14response__same(key, facts_key, "compiled_plan_cid") && (_M0FP45actql5actql20client__wire__policy6export14response__same(key, facts_key, "stage_ordinal") && (_M0FP45actql5actql20client__wire__policy6export14response__same(occurrence, facts_occurrence, "kind") && (_M0FP45actql5actql20client__wire__policy6export12wire__string(_M0FP45actql5actql20client__wire__policy6export11wire__field(occurrence, "kind")) === "operation" ? _M0FP45actql5actql20client__wire__policy6export14response__same(occurrence, facts_occurrence, "operation_ordinal") : _M0FP45actql5actql20client__wire__policy6export14response__same(occurrence, facts_occurrence, "input_port_ordinal")))));
}
function _M0FP45actql5actql20client__wire__policy6export31explanation__step__ports__match(original, fact) {
  const input_ids = _M0FP45actql5actql20client__wire__policy6export11wire__array(_M0FP45actql5actql20client__wire__policy6export11wire__field(fact, "input_ports"));
  const output_ids = _M0FP45actql5actql20client__wire__policy6export11wire__array(_M0FP45actql5actql20client__wire__policy6export11wire__field(fact, "output_ports"));
  let input = 0;
  let output = 0;
  const _bind = _M0FP45actql5actql20client__wire__policy6export11wire__array(_M0FP45actql5actql20client__wire__policy6export11wire__field(original, "ports"));
  const _bind$2 = _bind.length;
  let _tmp = 0;
  while (true) {
    const _ = _tmp;
    if (_ < _bind$2) {
      const port = _bind[_];
      const id = _M0FP45actql5actql20client__wire__policy6export11wire__field(port, "port_id");
      if (_M0FP45actql5actql20client__wire__policy6export12wire__string(_M0FP45actql5actql20client__wire__policy6export11wire__field(port, "role")) === "input") {
        let _tmp$2;
        if (input >= input_ids.length) {
          _tmp$2 = true;
        } else {
          const _tmp$3 = input;
          _tmp$2 = !_M0FP45actql5actql20client__wire__policy6export11wire__equal(id, _tmp$3 >>> 0 < input_ids.length ? input_ids[_tmp$3] : $oob());
        }
        if (_tmp$2) {
          return false;
        }
        input = input + 1 | 0;
      } else {
        let _tmp$2;
        if (output >= output_ids.length) {
          _tmp$2 = true;
        } else {
          const _tmp$3 = output;
          _tmp$2 = !_M0FP45actql5actql20client__wire__policy6export11wire__equal(id, _tmp$3 >>> 0 < output_ids.length ? output_ids[_tmp$3] : $oob());
        }
        if (_tmp$2) {
          return false;
        }
        output = output + 1 | 0;
      }
      _tmp = _ + 1 | 0;
      continue;
    } else {
      break;
    }
  }
  return input === input_ids.length && output === output_ids.length;
}
function _M0FP45actql5actql20client__wire__policy6export25explanation__steps__match(logical, facts) {
  const original = _M0FP45actql5actql20client__wire__policy6export11wire__array(_M0FP45actql5actql20client__wire__policy6export11wire__field(logical, "steps"));
  const explained = _M0FP45actql5actql20client__wire__policy6export11wire__array(_M0FP45actql5actql20client__wire__policy6export11wire__field(facts, "steps"));
  if (original.length !== explained.length) {
    return false;
  }
  const _bind = original.length;
  let _tmp = 0;
  while (true) {
    const i = _tmp;
    if (i < _bind) {
      const step = i >>> 0 < original.length ? original[i] : $oob();
      const fact = i >>> 0 < explained.length ? explained[i] : $oob();
      if (!_M0FP45actql5actql20client__wire__policy6export14response__same(step, fact, "step_id") || (!_M0FP45actql5actql20client__wire__policy6export14response__same(step, fact, "operator") || (!_M0FP45actql5actql20client__wire__policy6export31explanation__step__key__matches(step, fact) || !_M0FP45actql5actql20client__wire__policy6export31explanation__step__ports__match(step, fact)))) {
        return false;
      }
      _tmp = i + 1 | 0;
      continue;
    } else {
      break;
    }
  }
  return true;
}
function _M0FP45actql5actql20client__wire__policy6export32wire__explanation__plan__binding(plan, facts) {
  const effectful = _M0FP45actql5actql20client__wire__policy6export12wire__string(_M0FP45actql5actql20client__wire__policy6export11wire__field(plan, "version")) === "actql-effectful-static-plan-view/0.1";
  const component = effectful ? _M0FP45actql5actql20client__wire__policy6export11wire__field(_M0FP45actql5actql20client__wire__policy6export11wire__field(plan, "computation"), "plan_view") : plan;
  const logical = _M0FP45actql5actql20client__wire__policy6export11wire__field(component, "logical_map");
  return _M0FP45actql5actql20client__wire__policy6export14response__same(logical, component, "compiled_plan_cid") && (_M0FP45actql5actql20client__wire__policy6export14response__same(facts, logical, "program_definition_cid") && (_M0FP45actql5actql20client__wire__policy6export14response__same(facts, component, "compiled_plan_cid") && (_M0FP45actql5actql20client__wire__policy6export17response__matches(facts, "logical_map_cid", logical, "self_cid") && (_M0FP45actql5actql20client__wire__policy6export25explanation__steps__match(logical, facts) && (!effectful || _M0FP45actql5actql20client__wire__policy6export14response__same(logical, plan, "program_definition_cid") && _M0FP45actql5actql20client__wire__policy6export14response__same(facts, plan, "parameter_values_cid"))))));
}
function _M0FP45actql5actql20client__wire__policy6export26wire__explanation__binding(view) {
  const facts = _M0FP45actql5actql20client__wire__policy6export11wire__field(view, "facts");
  const binding = _M0FP45actql5actql20client__wire__policy6export11wire__field(_M0FP45actql5actql20client__wire__policy6export11wire__field(view, "context"), "binding");
  const plan = _M0FP45actql5actql20client__wire__policy6export11wire__field(view, "plan");
  if (_M0FP45actql5actql20client__wire__policy6export32wire__explanation__plan__binding(plan, facts)) {
    let _tmp;
    if (_M0FP45actql5actql20client__wire__policy6export14response__same(binding, facts, "program_definition_cid")) {
      let _tmp$2;
      if (_M0FP45actql5actql20client__wire__policy6export14response__same(binding, facts, "compiled_plan_cid")) {
        let _tmp$3;
        if (_M0FP45actql5actql20client__wire__policy6export14response__same(binding, facts, "logical_map_cid")) {
          let _tmp$4;
          if (_M0FP45actql5actql20client__wire__policy6export14response__same(binding, facts, "parameter_values_cid")) {
            let _tmp$5;
            const _p = _M0FP45actql5actql20client__wire__policy6export12wire__string(_M0FP45actql5actql20client__wire__policy6export11wire__field(plan, "version"));
            const _p$2 = "actql-effectful-static-plan-view/0.1";
            if (!(_p === _p$2)) {
              _tmp$5 = true;
            } else {
              _tmp$5 = _M0FP45actql5actql20client__wire__policy6export14response__same(binding, plan, "check_environment_cid");
            }
            _tmp$4 = _tmp$5;
          } else {
            _tmp$4 = false;
          }
          _tmp$3 = _tmp$4;
        } else {
          _tmp$3 = false;
        }
        _tmp$2 = _tmp$3;
      } else {
        _tmp$2 = false;
      }
      _tmp = _tmp$2;
    } else {
      _tmp = false;
    }
    return _tmp;
  } else {
    return false;
  }
}
function _M0FP45actql5actql20client__wire__policy6export23matches__run__reference(view, expected) {
  if (!_M0FP45actql5actql20client__wire__policy6export15wire__undefined(expected)) {
    const _p = _M0FP45actql5actql20client__wire__policy6export21run__reference__facts(_M0FP45actql5actql20client__wire__policy6export11wire__field(view, "run_ref"));
    const _p$2 = _M0FP45actql5actql20client__wire__policy6export21run__reference__facts(expected);
    return _p.namespace_id === _p$2.namespace_id && _p.authority_scope_cid === _p$2.authority_scope_cid && _p.run_definition_cid === _p$2.run_definition_cid;
  } else {
    return false;
  }
}
function _M0FP45actql5actql20client__wire__policy6export29same__control__operation__ref(left, right) {
  return _M0FP45actql5actql20client__wire__policy6export23matches__run__reference(left, _M0FP45actql5actql20client__wire__policy6export11wire__field(right, "run_ref")) && (_M0FP45actql5actql20client__wire__policy6export11wire__equal(_M0FP45actql5actql20client__wire__policy6export11wire__field(left, "operation_id"), _M0FP45actql5actql20client__wire__policy6export11wire__field(right, "operation_id")) && (_M0FP45actql5actql20client__wire__policy6export11wire__equal(_M0FP45actql5actql20client__wire__policy6export11wire__field(left, "command_cid"), _M0FP45actql5actql20client__wire__policy6export11wire__field(right, "command_cid")) && _M0FP45actql5actql20client__wire__policy6export11wire__equal(_M0FP45actql5actql20client__wire__policy6export11wire__field(left, "accepted_from_revision"), _M0FP45actql5actql20client__wire__policy6export11wire__field(right, "accepted_from_revision"))));
}
function _M0FP45actql5actql20client__wire__policy6export21wire__control__lookup(value, expected) {
  const _p = _M0FP45actql5actql20client__wire__policy6export12wire__string(_M0FP45actql5actql20client__wire__policy6export11wire__field(value, "state"));
  const _p$2 = "found";
  if (!(_p === _p$2)) {
    return true;
  }
  const receipt = _M0FP45actql5actql20client__wire__policy6export11wire__field(value, "receipt");
  const observation = _M0FP45actql5actql20client__wire__policy6export11wire__field(value, "observation");
  const origin = _M0FP45actql5actql20client__wire__policy6export11wire__field(_M0FP45actql5actql20client__wire__policy6export11wire__field(receipt, "observed_state"), "resume_origin");
  if (_M0FP45actql5actql20client__wire__policy6export29same__control__operation__ref(_M0FP45actql5actql20client__wire__policy6export11wire__field(receipt, "operation_ref"), expected)) {
    let _tmp;
    if (_M0FP45actql5actql20client__wire__policy6export29same__control__operation__ref(_M0FP45actql5actql20client__wire__policy6export11wire__field(observation, "operation_ref"), expected)) {
      let _tmp$2;
      if (_M0FP45actql5actql20client__wire__policy6export17response__matches(observation, "original_receipt_cid", receipt, "self_cid")) {
        let _tmp$3;
        const _p$3 = _M0FP45actql5actql20client__wire__policy6export12wire__string(_M0FP45actql5actql20client__wire__policy6export11wire__field(receipt, "outcome"));
        const _p$4 = "accepted";
        if (!(_p$3 === _p$4)) {
          _tmp$3 = true;
        } else {
          let _tmp$4;
          const _p$5 = _M0FP45actql5actql20client__wire__policy6export12wire__string(_M0FP45actql5actql20client__wire__policy6export21optional__wire__field(origin, "kind"));
          const _p$6 = "manual";
          if (!(_p$5 === _p$6)) {
            _tmp$4 = true;
          } else {
            _tmp$4 = _M0FP45actql5actql20client__wire__policy6export14response__same(origin, expected, "command_cid");
          }
          _tmp$3 = _tmp$4;
        }
        _tmp$2 = _tmp$3;
      } else {
        _tmp$2 = false;
      }
      _tmp = _tmp$2;
    } else {
      _tmp = false;
    }
    return _tmp;
  } else {
    return false;
  }
}
function _M0FP45actql5actql20client__wire__policy6export22wire__checkpoint__page(value, limit, id, summary) {
  const limits = _M0FP35actql5actql20client__wire__policy15request__limits().checkpoints;
  if (_M0FP35actql5actql20client__wire__policy21valid__wait__revision(limit) && (limit >= 1 && (limit <= limits.maxPageItems + 0 && (_M0FP45actql5actql20client__wire__policy6export15request__object(value) && _M0FP45actql5actql20client__wire__policy6export9wire__has(value, "items"))))) {
    const _bind = _M0FP45actql5actql20client__wire__policy6export18wire__object__keys(value);
    const _bind$2 = _bind.length;
    let _tmp = 0;
    while (true) {
      const _ = _tmp;
      if (_ < _bind$2) {
        const key = _bind[_];
        let _tmp$2;
        const _p = "items";
        if (!(key === _p)) {
          const _p$2 = "next";
          _tmp$2 = !(key === _p$2);
        } else {
          _tmp$2 = false;
        }
        if (_tmp$2) {
          return false;
        }
        _tmp = _ + 1 | 0;
        continue;
      } else {
        break;
      }
    }
    const entries = _M0FP45actql5actql20client__wire__policy6export11wire__field(value, "items");
    if (_M0FP45actql5actql20client__wire__policy6export15wire__is__array(entries)) {
      const items = _M0FP45actql5actql20client__wire__policy6export11wire__array(entries);
      if (items.length + 0 <= limit) {
        const _bind$3 = items.length;
        let _tmp$2 = 0;
        while (true) {
          const _ = _tmp$2;
          if (_ < _bind$3) {
            const item = items[_];
            if (summary(item) && (_M0FP45actql5actql20client__wire__policy6export15wire__undefined(id) || _M0FP45actql5actql20client__wire__policy6export11wire__equal(_M0FP45actql5actql20client__wire__policy6export11wire__field(item, "checkpointId"), id))) {
            } else {
              return false;
            }
            _tmp$2 = _ + 1 | 0;
            continue;
          } else {
            break;
          }
        }
        const next = _M0FP45actql5actql20client__wire__policy6export11wire__field(value, "next");
        return _M0FP45actql5actql20client__wire__policy6export16response__unique(items, "checkpointCid") && ((_M0FP45actql5actql20client__wire__policy6export15wire__undefined(id) || !_M0FP45actql5actql20client__wire__policy6export9wire__has(value, "next")) && (_M0FP45actql5actql20client__wire__policy6export15wire__undefined(next) || _M0FP35actql5actql20client__wire__policy21request__text_2einner(_M0FP45actql5actql20client__wire__policy6export12wire__string(next), limits.maxCursorLength)));
      } else {
        return false;
      }
    } else {
      return false;
    }
  } else {
    return false;
  }
}
function _M0FP45actql5actql20client__wire__policy6export22wire__resolve__results(value, items, check) {
  if (_M0FP45actql5actql20client__wire__policy6export15wire__is__array(items) && (_M0FP45actql5actql20client__wire__policy6export15request__object(value) && (_M0FP45actql5actql20client__wire__policy6export19owner__wire__fields(value, ["results"]) && _M0FP45actql5actql20client__wire__policy6export15wire__is__array(_M0FP45actql5actql20client__wire__policy6export11wire__field(value, "results"))))) {
    const actual = _M0FP45actql5actql20client__wire__policy6export11wire__array(_M0FP45actql5actql20client__wire__policy6export11wire__field(value, "results"));
    const requested = _M0FP45actql5actql20client__wire__policy6export11wire__array(items);
    if (actual.length === requested.length) {
      const _bind = actual.length;
      let _tmp = 0;
      while (true) {
        const i = _tmp;
        if (i < _bind) {
          const result = i >>> 0 < actual.length ? actual[i] : $oob();
          if (check(result) && (_M0FP45actql5actql20client__wire__policy6export15request__object(i >>> 0 < requested.length ? requested[i] : $oob()) && _M0FP45actql5actql20client__wire__policy6export14response__same(result, i >>> 0 < requested.length ? requested[i] : $oob(), "checkpointCid"))) {
            _L: {
              _L$2: {
                const _bind$2 = _M0FP45actql5actql20client__wire__policy6export12wire__string(_M0FP45actql5actql20client__wire__policy6export11wire__field(result, "status"));
                switch (_bind$2) {
                  case "committed": {
                    break _L$2;
                  }
                  case "duplicate": {
                    break _L$2;
                  }
                  default: {
                    if (_M0FP45actql5actql20client__wire__policy6export15wire__undefined(_M0FP45actql5actql20client__wire__policy6export11wire__field(result, "reason"))) {
                      return false;
                    }
                  }
                }
                break _L;
              }
              if (!_M0FP45actql5actql20client__wire__policy6export15wire__undefined(_M0FP45actql5actql20client__wire__policy6export11wire__field(result, "decision")) && !_M0FP45actql5actql20client__wire__policy6export15wire__undefined(_M0FP45actql5actql20client__wire__policy6export11wire__field(result, "resolutionCid"))) {
              } else {
                return false;
              }
            }
          } else {
            return false;
          }
          _tmp = i + 1 | 0;
          continue;
        } else {
          break;
        }
      }
      return true;
    } else {
      return false;
    }
  } else {
    return false;
  }
}
function _M0FP45actql5actql20client__wire__policy6export22wire__delivery__lookup(value, expected, attempt_shape, record_shape, receipt_shape) {
  if (_M0FP45actql5actql20client__wire__policy6export15request__object(expected) && (_M0FP45actql5actql20client__wire__policy6export19owner__wire__fields(expected, ["attemptId", "runDefinitionCid", "resultName"]) && (_M0FP35actql5actql20client__wire__policy21request__text_2einner(_M0FP45actql5actql20client__wire__policy6export12wire__string(_M0FP45actql5actql20client__wire__policy6export11wire__field(expected, "attemptId")), 256) && (_M0FP35actql5actql20client__wire__policy9wire__cid(_M0FP45actql5actql20client__wire__policy6export12wire__string(_M0FP45actql5actql20client__wire__policy6export11wire__field(expected, "runDefinitionCid"))) && (_M0FP35actql5actql20client__wire__policy21request__text_2einner(_M0FP45actql5actql20client__wire__policy6export12wire__string(_M0FP45actql5actql20client__wire__policy6export11wire__field(expected, "resultName")), 256) && _M0FP45actql5actql20client__wire__policy6export15request__object(value)))))) {
    if (_M0FP45actql5actql20client__wire__policy6export12wire__string(_M0FP45actql5actql20client__wire__policy6export11wire__field(value, "kind")) === "not_found") {
      return _M0FP45actql5actql20client__wire__policy6export19owner__wire__fields(value, ["kind"]);
    }
    if (_M0FP45actql5actql20client__wire__policy6export19owner__wire__fields(value, ["kind", "attempt", "record", "hostReleaseReceipt"]) && _M0FP45actql5actql20client__wire__policy6export12wire__string(_M0FP45actql5actql20client__wire__policy6export11wire__field(value, "kind")) === "found") {
      const attempt = _M0FP45actql5actql20client__wire__policy6export11wire__field(value, "attempt");
      const record = _M0FP45actql5actql20client__wire__policy6export11wire__field(value, "record");
      const receipt = _M0FP45actql5actql20client__wire__policy6export11wire__field(value, "hostReleaseReceipt");
      if (attempt_shape(attempt) && (_M0FP45actql5actql20client__wire__policy6export17response__matches(attempt, "attempt_id", expected, "attemptId") && (_M0FP45actql5actql20client__wire__policy6export17response__matches(attempt, "run_definition_cid", expected, "runDefinitionCid") && _M0FP45actql5actql20client__wire__policy6export17response__matches(attempt, "result_name", expected, "resultName")))) {
        if (_M0FP45actql5actql20client__wire__policy6export10wire__null(record)) {
          return _M0FP45actql5actql20client__wire__policy6export10wire__null(receipt);
        }
        if (record_shape(record) && (_M0FP45actql5actql20client__wire__policy6export14response__same(record, attempt, "delivery_attempt_cid") && _M0FP45actql5actql20client__wire__policy6export12wire__number(_M0FP45actql5actql20client__wire__policy6export11wire__field(record, "sequence")) > 0 === _M0FP45actql5actql20client__wire__policy6export9wire__has(record, "prior_record_cid"))) {
          const _p = _M0FP45actql5actql20client__wire__policy6export12wire__string(_M0FP45actql5actql20client__wire__policy6export11wire__field(record, "state"));
          const _p$2 = "succeeded";
          if (!(_p === _p$2)) {
            return !_M0FP45actql5actql20client__wire__policy6export9wire__has(record, "result_delivery_receipt_cid") && _M0FP45actql5actql20client__wire__policy6export10wire__null(receipt);
          }
          if (receipt_shape(receipt) && (_M0FP45actql5actql20client__wire__policy6export14response__same(record, receipt, "result_delivery_receipt_cid") && (_M0FP45actql5actql20client__wire__policy6export17response__matches(record, "confirmed_byte_count", receipt, "delivered_byte_count") && _M0FP45actql5actql20client__wire__policy6export14response__same(record, receipt, "delivered_sha256")))) {
            let _bind_buf = ["run_definition_cid", "result_manifest_cid", "result_name", "result_artifact_cid", "serialization_contract_cid"];
            let _bind_len = 5;
            const _bind = _bind_len;
            const _bind$2 = _bind_buf;
            let _tmp = 0;
            while (true) {
              const _ = _tmp;
              if (_ < _bind) {
                const key = _bind$2[_];
                if (!_M0FP45actql5actql20client__wire__policy6export14response__same(attempt, receipt, key)) {
                  return false;
                }
                _tmp = _ + 1 | 0;
                continue;
              } else {
                break;
              }
            }
            return true;
          } else {
            return false;
          }
        } else {
          return false;
        }
      } else {
        return false;
      }
    } else {
      return false;
    }
  } else {
    return false;
  }
}
function _M0FP45actql5actql20client__wire__policy6export27wire__request__cancellation(value, expected) {
  return _M0FP35actql5actql20client__wire__policy21request__text_2einner(_M0FP45actql5actql20client__wire__policy6export12wire__string(expected), 256) && (_M0FP45actql5actql20client__wire__policy6export11wire__equal(_M0FP45actql5actql20client__wire__policy6export11wire__field(value, "requestId"), expected) && _M0FP45actql5actql20client__wire__policy6export15wire__undefined(_M0FP45actql5actql20client__wire__policy6export11wire__field(value, "ref")) === _M0FP45actql5actql20client__wire__policy6export15wire__undefined(_M0FP45actql5actql20client__wire__policy6export11wire__field(value, "revision")));
}
function _M0FP45actql5actql20client__wire__policy6export15request__record(entries) {
  const target = _M0FP45actql5actql20client__wire__policy6export22request__empty__record();
  const _bind = entries.len;
  const _bind$2 = entries.buf;
  let _tmp = 0;
  while (true) {
    const _ = _tmp;
    if (_ < _bind) {
      const _foreach_element = _bind$2[_];
      const _name = _foreach_element._0;
      const _value = _foreach_element._1;
      _M0FP45actql5actql20client__wire__policy6export19request__set__field(target, _name, _value);
      _tmp = _ + 1 | 0;
      continue;
    } else {
      break;
    }
  }
  return target;
}
function _M0FP45actql5actql20client__wire__policy6export33registered__sdk__request__matches(provider, options, route, provider_options, compare_wire, same_value) {
  return _M0FP55actql5actql10connectors3llm4wire33registered__sdk__request__matchesGRP45actql5actql20client__wire__policy6export9WireValueE(_M0FP45actql5actql20client__wire__policy6export25registered__request__wire, provider, options, route, provider_options, compare_wire, same_value);
}
function _M0FP45actql5actql20client__wire__policy6export40registered__sdk__factory__route__matches(provider, model_id, route) {
  return _M0FP55actql5actql10connectors3llm4wire40registered__sdk__factory__route__matchesGRP45actql5actql20client__wire__policy6export9WireValueE(_M0FP45actql5actql20client__wire__policy6export25registered__request__wire, provider, model_id, route);
}
function _M0FP45actql5actql20client__wire__policy6export19owner__wire__limits() {
  return _M0FP45actql5actql20client__wire__policy6export20owner__limit__object(1000, 65536);
}
function _M0FP45actql5actql20client__wire__policy6export29default__owner__wire__request(cursors, entries, bytes) {
  return _M0FP45actql5actql20client__wire__policy6export24owner__request__defaults(_M0FP45actql5actql20client__wire__policy6export15wire__undefined(cursors) ? _M0FP45actql5actql20client__wire__policy6export20owner__source__array([]) : cursors, _M0FP45actql5actql20client__wire__policy6export15wire__undefined(entries) ? _M0FP45actql5actql20client__wire__policy6export19wire__number__value(100) : entries, _M0FP45actql5actql20client__wire__policy6export15wire__undefined(bytes) ? _M0FP45actql5actql20client__wire__policy6export19wire__number__value(65536) : bytes);
}
function _M0FP45actql5actql20client__wire__policy6export27valid__owner__view__history(history, vector, key, max_entries) {
  const _p = _M0FP45actql5actql20client__wire__policy6export12wire__string(_M0FP45actql5actql20client__wire__policy6export11wire__field(history, "kind"));
  const _p$2 = "page";
  if (!(_p === _p$2)) {
    return !_M0FP45actql5actql20client__wire__policy6export9wire__has(vector, "historyHead");
  }
  const entries = _M0FP45actql5actql20client__wire__policy6export11wire__array(_M0FP45actql5actql20client__wire__policy6export11wire__field(history, "entries"));
  const cursor = _M0FP45actql5actql20client__wire__policy6export11wire__field(history, "cursor");
  let _tmp;
  if (_M0FP45actql5actql20client__wire__policy6export9wire__has(vector, "historyHead")) {
    let _tmp$2;
    if (entries.length + 0 <= max_entries) {
      let _tmp$3;
      if (_M0FP45actql5actql20client__wire__policy6export15wire__undefined(cursor)) {
        _tmp$3 = true;
      } else {
        const _p$3 = _M0FP45actql5actql20client__wire__policy6export15owner__identity(_M0FP45actql5actql20client__wire__policy6export11wire__field(cursor, "owner"));
        _tmp$3 = _p$3.kind === key.kind && _p$3.scope === key.scope && _p$3.stream === key.stream;
      }
      _tmp$2 = _tmp$3;
    } else {
      _tmp$2 = false;
    }
    _tmp = _tmp$2;
  } else {
    _tmp = false;
  }
  if (_tmp) {
    const head = _M0FP45actql5actql20client__wire__policy6export11wire__field(vector, "historyHead");
    if (_M0FP45actql5actql20client__wire__policy6export10wire__null(head)) {
      return entries.length === 0 && _M0FP45actql5actql20client__wire__policy6export15wire__undefined(cursor);
    }
    if (!_M0FP45actql5actql20client__wire__policy6export15wire__undefined(cursor)) {
      const head_revision = _M0FP45actql5actql20client__wire__policy6export12wire__number(_M0FP45actql5actql20client__wire__policy6export11wire__field(head, "revision"));
      let previous = _M0DTPC16option6OptionGdE4None__;
      const _bind = entries.length;
      let _tmp$2 = 0;
      while (true) {
        const _ = _tmp$2;
        if (_ < _bind) {
          const entry = entries[_];
          const revision = _M0FP45actql5actql20client__wire__policy6export12wire__number(_M0FP45actql5actql20client__wire__policy6export11wire__field(entry, "revision"));
          const cid = _M0FP45actql5actql20client__wire__policy6export11wire__field(entry, "entryCid");
          let _tmp$3;
          const _bind$2 = previous;
          let _tmp$4;
          if (_bind$2.$tag === 1) {
            const _Some = _bind$2;
            const _prior = _Some._0;
            _tmp$4 = revision !== _prior + 1;
          } else {
            _tmp$4 = false;
          }
          if (!_tmp$4) {
            _tmp$3 = revision <= head_revision && ((revision !== head_revision || _M0FP45actql5actql20client__wire__policy6export11wire__equal(cid, _M0FP45actql5actql20client__wire__policy6export11wire__field(head, "entryCid"))) && (revision !== 1 || _M0FP45actql5actql20client__wire__policy6export11wire__equal(cid, _M0FP45actql5actql20client__wire__policy6export11wire__field(head, "generation"))));
          } else {
            _tmp$3 = false;
          }
          if (_tmp$3) {
            previous = new _M0DTPC16option6OptionGdE4Some(revision);
          } else {
            return false;
          }
          _tmp$2 = _ + 1 | 0;
          continue;
        } else {
          break;
        }
      }
      return true;
    } else {
      return false;
    }
  } else {
    return false;
  }
}
function _M0FP45actql5actql20client__wire__policy6export25valid__owner__wire__reply(value, reference, limits, ref_shape, measure, view_shape) {
  if (ref_shape(reference)) {
    const entries = _M0FP45actql5actql20client__wire__policy6export12wire__number(_M0FP45actql5actql20client__wire__policy6export11wire__field(limits, "maxEntries"));
    const bytes = _M0FP45actql5actql20client__wire__policy6export12wire__number(_M0FP45actql5actql20client__wire__policy6export11wire__field(limits, "maxWireBytes"));
    let _tmp;
    if (_M0FP45actql5actql20client__wire__policy6export13owner__limits(entries, bytes)) {
      let _tmp$2;
      if (measure(value, bytes)) {
        let _tmp$3;
        if (view_shape(value)) {
          const _p = _M0FP45actql5actql20client__wire__policy6export21run__reference__facts(_M0FP45actql5actql20client__wire__policy6export11wire__field(value, "ref"));
          const _p$2 = _M0FP45actql5actql20client__wire__policy6export21run__reference__facts(reference);
          _tmp$3 = _p.namespace_id === _p$2.namespace_id && _p.authority_scope_cid === _p$2.authority_scope_cid && _p.run_definition_cid === _p$2.run_definition_cid;
        } else {
          _tmp$3 = false;
        }
        _tmp$2 = _tmp$3;
      } else {
        _tmp$2 = false;
      }
      _tmp = _tmp$2;
    } else {
      _tmp = false;
    }
    if (_tmp) {
      const unmatched = _M0FP45actql5actql20client__wire__policy6export11wire__field(value, "unmatchedCursors");
      if (!_M0FP45actql5actql20client__wire__policy6export15wire__undefined(unmatched)) {
        const cursors = _M0FP45actql5actql20client__wire__policy6export11wire__field(limits, "cursors");
        const indices = new _M0TPB5ArrayGdE([], 0);
        const _bind = _M0FP45actql5actql20client__wire__policy6export11wire__array(unmatched);
        const _bind$2 = _bind.length;
        let _tmp$2 = 0;
        while (true) {
          const _ = _tmp$2;
          if (_ < _bind$2) {
            const cursor = _bind[_];
            const index = _M0FP45actql5actql20client__wire__policy6export12wire__number(_M0FP45actql5actql20client__wire__policy6export11wire__field(cursor, "index"));
            if (!_M0MPC15array5Array8containsGdE(indices, index) && (_M0FP45actql5actql20client__wire__policy6export15wire__undefined(cursors) || index < _M0FP45actql5actql20client__wire__policy6export11wire__array(cursors).length + 0)) {
              _M0MPC15array5Array4pushGdE(indices, index);
            } else {
              return false;
            }
            _tmp$2 = _ + 1 | 0;
            continue;
          } else {
            break;
          }
        }
      }
      const vectors = new _M0TPB5ArrayGURP45actql5actql20client__wire__policy6export13OwnerIdentityRP45actql5actql20client__wire__policy6export9WireValueEE([], 0);
      const _bind = _M0FP45actql5actql20client__wire__policy6export11wire__array(_M0FP45actql5actql20client__wire__policy6export11wire__field(value, "revisionVector"));
      const _bind$2 = _bind.length;
      let _tmp$2 = 0;
      while (true) {
        const _ = _tmp$2;
        if (_ < _bind$2) {
          const vector = _bind[_];
          const key = _M0FP45actql5actql20client__wire__policy6export15owner__identity(_M0FP45actql5actql20client__wire__policy6export11wire__field(vector, "owner"));
          const _p = _M0MPC15array5Array4iterGURP45actql5actql20client__wire__policy6export13OwnerIdentityRP45actql5actql20client__wire__policy6export9WireValueEE(vectors);
          let _tmp$3;
          while (true) {
            const _p$2 = _M0MPB4Iter4nextGRP35actql5actql20client__wire__policy16ObservationLimitGdEE(_p);
            if (_p$2 === undefined) {
              _tmp$3 = false;
              break;
            } else {
              const _p$3 = _p$2;
              const _p$4 = _p$3;
              const _p$5 = _p$4._0;
              if (_p$5.kind === key.kind && _p$5.scope === key.scope && _p$5.stream === key.stream) {
                _tmp$3 = true;
                break;
              }
              continue;
            }
          }
          if (!_tmp$3) {
            _M0MPC15array5Array4pushGUsRP45actql5actql20client__wire__policy6export9WireValueEE(vectors, { _0: key, _1: vector });
          } else {
            return false;
          }
          _tmp$2 = _ + 1 | 0;
          continue;
        } else {
          break;
        }
      }
      const seen = new _M0TPB5ArrayGRP45actql5actql20client__wire__policy6export13OwnerIdentityE([], 0);
      const _bind$3 = _M0FP45actql5actql20client__wire__policy6export11wire__array(_M0FP45actql5actql20client__wire__policy6export11wire__field(value, "owners"));
      const _bind$4 = _bind$3.length;
      let _tmp$3 = 0;
      while (true) {
        const _ = _tmp$3;
        if (_ < _bind$4) {
          const view = _bind$3[_];
          _L: {
            if (_M0FP45actql5actql20client__wire__policy6export12wire__string(_M0FP45actql5actql20client__wire__policy6export11wire__field(view, "kind")) === "unavailable") {
              break _L;
            }
            const key = _M0FP45actql5actql20client__wire__policy6export15owner__identity(_M0FP45actql5actql20client__wire__policy6export11wire__field(view, "ownerRef"));
            _L$2: {
              _L$3: {
                if (_M0FP45actql5actql20client__wire__policy6export12wire__string(_M0FP45actql5actql20client__wire__policy6export11wire__field(view, "owner")) === key.kind) {
                  if (!_M0MPC15array5Array8containsGRP45actql5actql20client__wire__policy6export13OwnerIdentityE(seen, key)) {
                    const _bind$5 = _M0MPB4Iter11find__firstGURP45actql5actql20client__wire__policy6export13OwnerIdentityRP45actql5actql20client__wire__policy6export9WireValueEE(_M0MPC15array5Array4iterGURP45actql5actql20client__wire__policy6export13OwnerIdentityRP45actql5actql20client__wire__policy6export9WireValueEE(vectors), (entry) => {
                      const _p = entry._0;
                      return _p.kind === key.kind && _p.scope === key.scope && _p.stream === key.stream;
                    });
                    if (_bind$5 === undefined) {
                      break _L$3;
                    } else {
                      const _Some = _bind$5;
                      const _x = _Some;
                      const _vector = _x._1;
                      if (_M0FP45actql5actql20client__wire__policy6export9wire__has(view, "snapshot") === _M0FP45actql5actql20client__wire__policy6export9wire__has(_vector, "snapshotCid")) {
                        _M0MPC15array5Array4pushGUsRP45actql5actql20client__wire__policy6export9WireValueEE(seen, key);
                        if (_M0FP45actql5actql20client__wire__policy6export27valid__owner__view__history(_M0FP45actql5actql20client__wire__policy6export11wire__field(view, "history"), _vector, key, entries)) {
                        } else {
                          return false;
                        }
                      } else {
                        break _L$3;
                      }
                    }
                  } else {
                    break _L$3;
                  }
                } else {
                  break _L$3;
                }
                break _L$2;
              }
              return false;
            }
            break _L;
          }
          _tmp$3 = _ + 1 | 0;
          continue;
        } else {
          break;
        }
      }
      return seen.len === vectors.len;
    } else {
      return false;
    }
  } else {
    return false;
  }
}
function _M0FP45actql5actql20client__wire__policy6export24owner__snapshot__matches(computed, expected) {
  return computed === expected;
}
function _M0FP45actql5actql20client__wire__policy6export23owner__snapshot__checks(value, reference) {
  const snapshots = new _M0TPB5ArrayGURP45actql5actql20client__wire__policy6export13OwnerIdentityRP45actql5actql20client__wire__policy6export9WireValueEE([], 0);
  const _bind = _M0FP45actql5actql20client__wire__policy6export11wire__array(_M0FP45actql5actql20client__wire__policy6export11wire__field(value, "owners"));
  const _bind$2 = _bind.length;
  let _tmp = 0;
  while (true) {
    const _ = _tmp;
    if (_ < _bind$2) {
      const view = _bind[_];
      if (_M0FP45actql5actql20client__wire__policy6export12wire__string(_M0FP45actql5actql20client__wire__policy6export11wire__field(view, "kind")) === "observed") {
        _M0MPC15array5Array4pushGUsRP45actql5actql20client__wire__policy6export9WireValueEE(snapshots, { _0: _M0FP45actql5actql20client__wire__policy6export15owner__identity(_M0FP45actql5actql20client__wire__policy6export11wire__field(view, "ownerRef")), _1: _M0FP45actql5actql20client__wire__policy6export11wire__field(view, "snapshot") });
      }
      _tmp = _ + 1 | 0;
      continue;
    } else {
      break;
    }
  }
  const checks = new _M0TPB5ArrayGRP45actql5actql20client__wire__policy6export9WireValueE([], 0);
  const _bind$3 = _M0FP45actql5actql20client__wire__policy6export11wire__array(_M0FP45actql5actql20client__wire__policy6export11wire__field(value, "revisionVector"));
  const _bind$4 = _bind$3.length;
  let _tmp$2 = 0;
  while (true) {
    const _ = _tmp$2;
    if (_ < _bind$4) {
      const vector = _bind$3[_];
      const expected = _M0FP45actql5actql20client__wire__policy6export11wire__field(vector, "snapshotCid");
      if (!_M0FP45actql5actql20client__wire__policy6export15wire__undefined(expected)) {
        const owner = _M0FP45actql5actql20client__wire__policy6export11wire__field(vector, "owner");
        const key = _M0FP45actql5actql20client__wire__policy6export15owner__identity(owner);
        const _bind$5 = _M0MPB4Iter11find__firstGURP45actql5actql20client__wire__policy6export13OwnerIdentityRP45actql5actql20client__wire__policy6export9WireValueEE(_M0MPC15array5Array9rev__iterGURP45actql5actql20client__wire__policy6export13OwnerIdentityRP45actql5actql20client__wire__policy6export9WireValueEE(snapshots), (entry) => {
          const _p = entry._0;
          return _p.kind === key.kind && _p.scope === key.scope && _p.stream === key.stream;
        });
        if (_bind$5 === undefined) {
          $panic("Owner snapshot missing from the admitted projection");
        } else {
          const _Some = _bind$5;
          const _x = _Some;
          const _snapshot = _x._1;
          _M0MPC15array5Array4pushGRP45actql5actql20client__wire__policy6export9WireValueE(checks, _M0FP45actql5actql20client__wire__policy6export21make__snapshot__check(reference, owner, _snapshot, expected));
        }
      }
      _tmp$2 = _ + 1 | 0;
      continue;
    } else {
      break;
    }
  }
  return _M0MPC15array10FixedArray11from__arrayGRP45actql5actql20client__wire__policy6export9WireValueE(new _M0TPB9ArrayViewGRP45actql5actql20client__wire__policy6export9WireValueE(checks.buf, 0, checks.len));
}
function _M0FP45actql5actql20client__wire__policy6export24project__owner__snapshot(value, limit, validate, measure, capture) {
  const problem = validate(_M0FP45actql5actql20client__wire__policy6export18wire__object__keys(value), () => _M0FP45actql5actql20client__wire__policy6export12wire__number(_M0FP45actql5actql20client__wire__policy6export11wire__field(value, "revision")), limit, measure);
  return problem === "" ? _M0FP45actql5actql20client__wire__policy6export20snapshot__projection(capture(), _M0FP45actql5actql20client__wire__policy6export19missing__attachment()) : _M0FP45actql5actql20client__wire__policy6export20snapshot__projection(_M0FP45actql5actql20client__wire__policy6export19missing__attachment(), _M0FP45actql5actql20client__wire__policy6export12named__value(problem));
}
function _M0FP45actql5actql20client__wire__policy6export17owner__disclosure(value, cursor_keys, owner_key, select) {
  const kinds = new _M0TPB5ArrayGsE([], 0);
  const dispositions = new _M0TPB5ArrayGiE([], 0);
  const keys = new _M0TPB5ArrayGsE([], 0);
  const _bind = _M0FP45actql5actql20client__wire__policy6export11wire__array(value);
  const _bind$2 = _bind.length;
  let _tmp = 0;
  while (true) {
    const _ = _tmp;
    if (_ < _bind$2) {
      const record = _bind[_];
      const view = _M0FP45actql5actql20client__wire__policy6export11wire__field(record, "view");
      _M0MPC15array5Array4pushGUsRP45actql5actql20client__wire__policy6export9WireValueEE(kinds, _M0FP45actql5actql20client__wire__policy6export12wire__string(_M0FP45actql5actql20client__wire__policy6export11wire__field(view, "owner")));
      _M0MPC15array5Array4pushGiE(dispositions, _M0FP45actql5actql20client__wire__policy6export10wire__true(_M0FP45actql5actql20client__wire__policy6export11wire__field(record, "revoked")) ? 2 : _M0FP45actql5actql20client__wire__policy6export15wire__undefined(_M0FP45actql5actql20client__wire__policy6export11wire__field(record, "source")) ? 1 : 0);
      _M0MPC15array5Array4pushGUsRP45actql5actql20client__wire__policy6export9WireValueEE(keys, _M0FP45actql5actql20client__wire__policy6export12wire__string(_M0FP45actql5actql20client__wire__policy6export11wire__field(view, "kind")) === "observed" ? owner_key(_M0FP45actql5actql20client__wire__policy6export11wire__field(view, "ownerRef")) : "");
      _tmp = _ + 1 | 0;
      continue;
    } else {
      break;
    }
  }
  return select(_M0MPC15array10FixedArray11from__arrayGsE(new _M0TPB9ArrayViewGsE(kinds.buf, 0, kinds.len)), _M0MPC15array10FixedArray11from__arrayGiE(new _M0TPB9ArrayViewGiE(dispositions.buf, 0, dispositions.len)), _M0MPC15array10FixedArray11from__arrayGsE(new _M0TPB9ArrayViewGsE(keys.buf, 0, keys.len)), cursor_keys);
}
function _M0FP45actql5actql20client__wire__policy6export16owner__host__key(value, admit) {
  const fields = ["kind", "scopeCid", "streamCid"];
  let _tmp;
  if (_M0FP45actql5actql20client__wire__policy6export19owner__wire__fields(value, fields)) {
    const _p = _M0MPC15array10FixedArray4iterGRP35actql5actql20client__wire__policy16ObservationLimitGdEE(fields);
    let _tmp$2;
    while (true) {
      const _p$2 = _M0MPB4Iter4nextGRP35actql5actql20client__wire__policy16ObservationLimitGdEE(_p);
      if (_p$2 === undefined) {
        _tmp$2 = true;
        break;
      } else {
        const _p$3 = _p$2;
        const _p$4 = _p$3;
        if (_M0FP45actql5actql20client__wire__policy6export14wire__is__text(_M0FP45actql5actql20client__wire__policy6export11wire__field(value, _p$4))) {
        } else {
          _tmp$2 = false;
          break;
        }
        continue;
      }
    }
    _tmp = _tmp$2;
  } else {
    _tmp = false;
  }
  if (_tmp) {
    return admit(value);
  } else {
    return "";
  }
}
function _M0FP45actql5actql20client__wire__policy6export22valid__owner__position(value, admit) {
  if (_M0FP45actql5actql20client__wire__policy6export19owner__wire__fields(value, ["generation", "revision", "entryCid"])) {
    let _tmp;
    if (_M0FP45actql5actql20client__wire__policy6export14wire__is__text(_M0FP45actql5actql20client__wire__policy6export11wire__field(value, "generation"))) {
      let _tmp$2;
      const _p = _M0FP45actql5actql20client__wire__policy6export12wire__number(_M0FP45actql5actql20client__wire__policy6export11wire__field(value, "revision"));
      if (!(_p !== _p)) {
        _tmp$2 = _M0FP45actql5actql20client__wire__policy6export14wire__is__text(_M0FP45actql5actql20client__wire__policy6export11wire__field(value, "entryCid")) && admit(value);
      } else {
        _tmp$2 = false;
      }
      _tmp = _tmp$2;
    } else {
      _tmp = false;
    }
    return _tmp;
  } else {
    return false;
  }
}
function _M0FP45actql5actql20client__wire__policy6export27valid__owner__host__cursors(cursors, owner_key) {
  if (_M0FP45actql5actql20client__wire__policy6export15wire__undefined(cursors)) {
    return true;
  }
  if (_M0FP45actql5actql20client__wire__policy6export15wire__is__array(cursors)) {
    const cursors$2 = _M0FP45actql5actql20client__wire__policy6export11wire__array(cursors);
    if (cursors$2.length <= 5) {
      const _p = _M0MPC15array10FixedArray4iterGRP45actql5actql20client__wire__policy6export9WireValueE(cursors$2);
      let _tmp;
      while (true) {
        const _p$2 = _M0MPB4Iter4nextGRP45actql5actql20client__wire__policy6export9WireValueE(_p);
        if (_p$2.$tag === 1) {
          const _p$3 = _p$2;
          const _p$4 = _p$3._0;
          let _tmp$2;
          let _tmp$3;
          if (_M0FP45actql5actql20client__wire__policy6export19owner__wire__fields(_p$4, ["owner", "value"])) {
            const _p$5 = owner_key(_M0FP45actql5actql20client__wire__policy6export11wire__field(_p$4, "owner"));
            const _p$6 = "";
            _tmp$3 = !(_p$5 === _p$6);
          } else {
            _tmp$3 = false;
          }
          if (_tmp$3) {
            const _p$5 = _M0FP45actql5actql20client__wire__policy6export11wire__field(_p$4, "value");
            _tmp$2 = _M0FP45actql5actql20client__wire__policy6export14wire__is__text(_p$5) && _M0FP45actql5actql20client__wire__policy6export12wire__string(_p$5).length <= 8192;
          } else {
            _tmp$2 = false;
          }
          if (_tmp$2) {
          } else {
            _tmp = false;
            break;
          }
          continue;
        } else {
          _tmp = true;
          break;
        }
      }
      return _tmp;
    } else {
      return false;
    }
  } else {
    return false;
  }
}
function _M0FP45actql5actql20client__wire__policy6export23prepare__owner__sources(supplied, codec_available, capture, owner_key, sources_valid) {
  if (_M0FP45actql5actql20client__wire__policy6export15wire__is__array(supplied)) {
    const sources = _M0MPC15array10FixedArray3mapGRP45actql5actql20client__wire__policy6export9WireValueRP45actql5actql20client__wire__policy6export9WireValueE(_M0FP45actql5actql20client__wire__policy6export11wire__array(supplied), (source) => capture(source, _M0FP45actql5actql20client__wire__policy6export12wire__string(_M0FP45actql5actql20client__wire__policy6export11wire__field(source, "kind")) === "problem"));
    const kinds = new _M0TPB5ArrayGsE([], 0);
    const keys = new _M0TPB5ArrayGsE([], 0);
    const problems = new _M0TPB5ArrayGsE([], 0);
    const _bind = sources.length;
    let _tmp = 0;
    while (true) {
      const _ = _tmp;
      if (_ < _bind) {
        const source = sources[_];
        if (_M0FP45actql5actql20client__wire__policy6export14wire__function(_M0FP45actql5actql20client__wire__policy6export11wire__field(source, "authorize"))) {
          if (_M0FP45actql5actql20client__wire__policy6export12wire__string(_M0FP45actql5actql20client__wire__policy6export11wire__field(source, "kind")) === "problem") {
            _M0MPC15array5Array4pushGUsRP45actql5actql20client__wire__policy6export9WireValueEE(kinds, _M0FP45actql5actql20client__wire__policy6export12wire__string(_M0FP45actql5actql20client__wire__policy6export11wire__field(source, "ownerKind")));
            _M0MPC15array5Array4pushGUsRP45actql5actql20client__wire__policy6export9WireValueEE(keys, "");
            _M0MPC15array5Array4pushGUsRP45actql5actql20client__wire__policy6export9WireValueEE(problems, _M0FP45actql5actql20client__wire__policy6export12wire__string(_M0FP45actql5actql20client__wire__policy6export11wire__field(source, "problem")));
          } else {
            const history = _M0FP45actql5actql20client__wire__policy6export12wire__string(_M0FP45actql5actql20client__wire__policy6export11wire__field(source, "history"));
            if (_M0FP45actql5actql20client__wire__policy6export14wire__function(_M0FP45actql5actql20client__wire__policy6export11wire__field(source, "readSnapshot")) && (history === "not_provided" || history === "formal" && (_M0FP45actql5actql20client__wire__policy6export14wire__function(_M0FP45actql5actql20client__wire__policy6export11wire__field(source, "readPage")) && codec_available))) {
              _M0MPC15array5Array4pushGUsRP45actql5actql20client__wire__policy6export9WireValueEE(kinds, "");
              _M0MPC15array5Array4pushGUsRP45actql5actql20client__wire__policy6export9WireValueEE(keys, owner_key(_M0FP45actql5actql20client__wire__policy6export11wire__field(source, "owner")));
              _M0MPC15array5Array4pushGUsRP45actql5actql20client__wire__policy6export9WireValueEE(problems, "");
            } else {
              return _M0FP45actql5actql20client__wire__policy6export19missing__attachment();
            }
          }
        } else {
          return _M0FP45actql5actql20client__wire__policy6export19missing__attachment();
        }
        _tmp = _ + 1 | 0;
        continue;
      } else {
        break;
      }
    }
    return sources_valid(_M0MPC15array10FixedArray11from__arrayGsE(new _M0TPB9ArrayViewGsE(kinds.buf, 0, kinds.len)), _M0MPC15array10FixedArray11from__arrayGsE(new _M0TPB9ArrayViewGsE(keys.buf, 0, keys.len)), _M0MPC15array10FixedArray11from__arrayGsE(new _M0TPB9ArrayViewGsE(problems.buf, 0, problems.len))) ? _M0FP45actql5actql20client__wire__policy6export20owner__source__array(sources) : _M0FP45actql5actql20client__wire__policy6export19missing__attachment();
  } else {
    return _M0FP45actql5actql20client__wire__policy6export19missing__attachment();
  }
}
function _M0FP45actql5actql20client__wire__policy6export20plan__owner__history(formal, index, decode) {
  if (index === -2) {
    return _M0FP45actql5actql20client__wire__policy6export13history__plan(_M0FP45actql5actql20client__wire__policy6export12named__value("cursor_mismatch"), false, _M0FP45actql5actql20client__wire__policy6export18owner__null__value());
  }
  if (!formal) {
    return _M0FP45actql5actql20client__wire__policy6export13history__plan(_M0FP45actql5actql20client__wire__policy6export12named__value("not_provided"), false, _M0FP45actql5actql20client__wire__policy6export18owner__null__value());
  }
  if (index < 0) {
    return _M0FP45actql5actql20client__wire__policy6export13history__plan(_M0FP45actql5actql20client__wire__policy6export12named__value("not_provided"), true, _M0FP45actql5actql20client__wire__policy6export18owner__null__value());
  }
  const cursor = decode();
  const kind = _M0FP45actql5actql20client__wire__policy6export12wire__string(_M0FP45actql5actql20client__wire__policy6export11wire__field(cursor, "kind"));
  return kind === "matched" ? _M0FP45actql5actql20client__wire__policy6export13history__plan(_M0FP45actql5actql20client__wire__policy6export12named__value("not_provided"), true, _M0FP45actql5actql20client__wire__policy6export11wire__field(cursor, "position")) : _M0FP45actql5actql20client__wire__policy6export13history__plan(_M0FP45actql5actql20client__wire__policy6export12named__value(kind), false, _M0FP45actql5actql20client__wire__policy6export18owner__null__value());
}
function _M0FP45actql5actql20client__wire__policy6export23project__owner__history(page, owner, problem, project, sign_cursor) {
  const kind = _M0FP45actql5actql20client__wire__policy6export12wire__string(_M0FP45actql5actql20client__wire__policy6export21optional__wire__field(page, "kind"));
  if (problem(kind)) {
    return _M0FP45actql5actql20client__wire__policy6export22owner__history__result(_M0FP45actql5actql20client__wire__policy6export12named__value(kind), _M0FP45actql5actql20client__wire__policy6export19missing__attachment());
  }
  const projection = project();
  const kind$2 = _M0FP45actql5actql20client__wire__policy6export12wire__string(_M0FP45actql5actql20client__wire__policy6export11wire__field(projection, "kind"));
  const _p = "page";
  if (!(kind$2 === _p)) {
    return _M0FP45actql5actql20client__wire__policy6export22owner__history__result(_M0FP45actql5actql20client__wire__policy6export12named__value(kind$2), _M0FP45actql5actql20client__wire__policy6export19missing__attachment());
  }
  const history = _M0FP45actql5actql20client__wire__policy6export20owner__history__page(_M0FP45actql5actql20client__wire__policy6export11wire__field(projection, "entries"));
  const position = _M0FP45actql5actql20client__wire__policy6export11wire__field(projection, "position");
  if (!_M0FP45actql5actql20client__wire__policy6export10wire__null(position)) {
    _M0FP45actql5actql20client__wire__policy6export18set__owner__cursor(history, owner, sign_cursor(position));
  }
  return _M0FP45actql5actql20client__wire__policy6export22owner__history__result(history, _M0FP45actql5actql20client__wire__policy6export11wire__field(projection, "head"));
}
function _M0FP45actql5actql20client__wire__policy6export26apply__owner__budget__drop(step, view, vector) {
  switch (step) {
    case "drop_history": {
      _M0FP45actql5actql20client__wire__policy6export9wire__set(view, "history", _M0FP45actql5actql20client__wire__policy6export12named__value("limit_exceeded"));
      _M0FP45actql5actql20client__wire__policy6export12wire__delete(vector, "historyHead");
      return;
    }
    case "drop_snapshot": {
      _M0FP45actql5actql20client__wire__policy6export12wire__delete(view, "snapshot");
      _M0FP45actql5actql20client__wire__policy6export9wire__set(view, "snapshotProblem", _M0FP45actql5actql20client__wire__policy6export12named__value("limit_exceeded"));
      _M0FP45actql5actql20client__wire__policy6export12wire__delete(vector, "snapshotCid");
      return;
    }
    default: {
      return;
    }
  }
}
function _M0FP45actql5actql20client__wire__policy6export24project__observed__owner(owner, snapshot, problem, history, head, digest) {
  const view = _M0FP45actql5actql20client__wire__policy6export21observed__owner__view(owner);
  const vector = _M0FP45actql5actql20client__wire__policy6export23observed__owner__vector(owner);
  if (_M0FP45actql5actql20client__wire__policy6export15wire__undefined(snapshot)) {
    _M0FP45actql5actql20client__wire__policy6export9wire__set(view, "snapshotProblem", problem);
  } else {
    _M0FP45actql5actql20client__wire__policy6export9wire__set(view, "snapshot", snapshot);
    _M0FP45actql5actql20client__wire__policy6export9wire__set(vector, "snapshotCid", digest());
  }
  _M0FP45actql5actql20client__wire__policy6export9wire__set(view, "history", history);
  if (!_M0FP45actql5actql20client__wire__policy6export15wire__undefined(head)) {
    _M0FP45actql5actql20client__wire__policy6export9wire__set(vector, "historyHead", head);
  }
  return _M0FP45actql5actql20client__wire__policy6export23observed__owner__record(view, vector);
}
function _M0FP45actql5actql20client__wire__policy6export30set__unmatched__owner__cursors(envelope, indices) {
  if (indices.length === 0) {
    _M0FP45actql5actql20client__wire__policy6export12wire__delete(envelope, "unmatchedCursors");
    return;
  } else {
    _M0FP45actql5actql20client__wire__policy6export9wire__set(envelope, "unmatchedCursors", _M0FP45actql5actql20client__wire__policy6export25unmatched__owner__cursors(indices));
    return;
  }
}
function _M0FP45actql5actql20client__wire__policy6export22fit__owner__projection(view, vector, slot_bytes, fit, measure, append_view, append_vector) {
  if (_M0FP45actql5actql20client__wire__policy6export12wire__string(_M0FP45actql5actql20client__wire__policy6export11wire__field(view, "kind")) === "unavailable") {
    append_view();
    return true;
  }
  const has_history = _M0FP45actql5actql20client__wire__policy6export12wire__string(_M0FP45actql5actql20client__wire__policy6export11wire__field(_M0FP45actql5actql20client__wire__policy6export11wire__field(view, "history"), "kind")) === "page";
  const has_snapshot = !_M0FP45actql5actql20client__wire__policy6export15wire__undefined(_M0FP45actql5actql20client__wire__policy6export11wire__field(view, "snapshot"));
  if (fit(slot_bytes, has_history, has_snapshot, (step) => {
    _M0FP45actql5actql20client__wire__policy6export26apply__owner__budget__drop(step, view, vector);
    return measure();
  })) {
    append_view();
    append_vector();
    return true;
  } else {
    return false;
  }
}
function _M0FP45actql5actql20client__wire__policy6export19owner__cursor__time(expires_at, now) {
  return expires_at < 0 ? "cursor_mismatch" : now() >= expires_at ? "cursor_expired" : "matched";
}
function _M0FP45actql5actql20client__wire__policy6export27valid__owner__cursor__clock(value) {
  return _M0FP35actql5actql20client__wire__policy21valid__wait__revision(_M0FP45actql5actql20client__wire__policy6export12wire__number(value));
}
function _M0FP45actql5actql20client__wire__policy6export21owner__cursor__expiry(now, max_age) {
  const expiry = now + max_age;
  return _M0FP35actql5actql20client__wire__policy21valid__wait__revision(expiry) ? expiry : -1;
}
function _M0FP45actql5actql20client__wire__policy6export26host__observation__profile(resources) {
  return _M0FP35actql5actql20client__wire__policy26host__observation__profile(resources);
}
function _M0FP45actql5actql20client__wire__policy6export38model__http__chat__accepts__completion(installation) {
  return _M0FP35actql5actql18check__environment38model__http__chat__accepts__completion(() => !_M0FP45actql5actql20client__wire__policy6export11wire__false(_M0FP45actql5actql20client__wire__policy6export11wire__field(installation, "streaming")), () => _M0FP45actql5actql20client__wire__policy6export12wire__string(_M0FP45actql5actql20client__wire__policy6export11wire__field(installation, "completion_basis")), () => {
    const sdk = _M0FP45actql5actql20client__wire__policy6export11wire__field(installation, "sdk");
    return !_M0FP45actql5actql20client__wire__policy6export15wire__undefined(sdk) && !_M0FP45actql5actql20client__wire__policy6export10wire__null(sdk);
  });
}
function _M0FP45actql5actql20client__wire__policy6export27valid__inspect__host__input(valid_ref, valid_limits) {
  return valid_ref && valid_limits();
}
function _M0FP45actql5actql20client__wire__policy6export28read__bounded__inspect__wire(wire, max_bytes, measure, parse) {
  return _M0FP45actql5actql20client__wire__policy6export10wire__text(wire, (text) => measure(text) > max_bytes ? _M0FP45actql5actql20client__wire__policy6export19missing__attachment() : parse(text), _M0FP45actql5actql20client__wire__policy6export19missing__attachment);
}
function _M0FP45actql5actql20client__wire__policy6export27valid__run__reference__view(view, expected, shape) {
  return shape(view) && _M0FP45actql5actql20client__wire__policy6export23matches__run__reference(view, expected);
}
function _M0FP45actql5actql20client__wire__policy6export35valid__run__sample__reference__view(view, expected, shape) {
  if (shape(view)) {
    let _tmp;
    const _p = _M0FP45actql5actql20client__wire__policy6export12wire__string(_M0FP45actql5actql20client__wire__policy6export11wire__field(view, "state"));
    const _p$2 = "available";
    if (!(_p === _p$2)) {
      _tmp = true;
    } else {
      _tmp = _M0FP45actql5actql20client__wire__policy6export23matches__run__reference(_M0FP45actql5actql20client__wire__policy6export11wire__field(view, "source"), expected);
    }
    return _tmp;
  } else {
    return false;
  }
}
function _M0FP45actql5actql20client__wire__policy6export29valid__inspect__legacy__state(view) {
  const state = _M0FP45actql5actql20client__wire__policy6export11wire__field(view, "run_state");
  const legacy = _M0FP45actql5actql20client__wire__policy6export11wire__field(state, "legacy_state");
  if (_M0FP45actql5actql20client__wire__policy6export15wire__undefined(legacy)) {
    return true;
  }
  return _M0FP45actql5actql20client__wire__policy6export11wire__equal(_M0FP45actql5actql20client__wire__policy6export11wire__field(legacy, "run_id"), _M0FP45actql5actql20client__wire__policy6export11wire__field(state, "run_id")) && (_M0FP45actql5actql20client__wire__policy6export11wire__equal(_M0FP45actql5actql20client__wire__policy6export11wire__field(legacy, "status"), _M0FP45actql5actql20client__wire__policy6export11wire__field(state, "status")) && (_M0FP45actql5actql20client__wire__policy6export11wire__equal(_M0FP45actql5actql20client__wire__policy6export11wire__field(legacy, "updated_at"), _M0FP45actql5actql20client__wire__policy6export11wire__field(state, "updated_at")) && _M0FP45actql5actql20client__wire__policy6export11wire__equal(_M0FP45actql5actql20client__wire__policy6export21optional__wire__field(_M0FP45actql5actql20client__wire__policy6export11wire__field(legacy, "control"), "revision"), _M0FP45actql5actql20client__wire__policy6export11wire__field(state, "control_revision"))));
}
function _M0FP45actql5actql20client__wire__policy6export18inspect__has__park(pause) {
  return !_M0FP45actql5actql20client__wire__policy6export15wire__undefined(pause) && !_M0FP45actql5actql20client__wire__policy6export15wire__undefined(_M0FP45actql5actql20client__wire__policy6export11wire__field(pause, "logicalMapCid"));
}
function _M0FP45actql5actql20client__wire__policy6export28https__request__body__budget(maximum) {
  const budget = _M0MP35actql5actql24https__server__operation10BodyBudget3new($i64_trunc_f64(maximum));
  return _M0FP45actql5actql20client__wire__policy6export10body__port((bytes) => _M0MP35actql5actql24https__server__operation10BodyBudget6accept(budget, $i64_trunc_f64(bytes)), () => $f64_convert_i64(BigInt.asIntN(64, budget.received)), (available, quantum) => $f64_convert_i64(BigInt.asIntN(64, _M0MP35actql5actql24https__server__operation10BodyBudget11read__count(budget, $i64_trunc_f64(available), $i64_trunc_f64(quantum)))));
}
function _M0FP45actql5actql20client__wire__policy6export27https__declared__body__fits(value, maximum) {
  return _M0FP35actql5actql24https__server__operation20declared__body__fits(value, $i64_trunc_f64(maximum));
}
function _M0FP45actql5actql20client__wire__policy6export19https__exact__route(received_method, path, expected_method, expected_path) {
  return received_method === expected_method && path === expected_path;
}
function _M0FP45actql5actql20client__wire__policy6export20https__route__prefix(received_method, path, expected_method, expected_prefix) {
  return _M0FP35actql5actql24https__server__operation13route__prefix(received_method, path, expected_method, expected_prefix);
}
function _M0FP45actql5actql20client__wire__policy6export27https__exact__request__body(announced, expected) {
  const _bind = _M0MP35actql5actql24https__server__operation10BodyBudget5exact(announced, expected);
  if (_bind === undefined) {
    return _M0FP45actql5actql20client__wire__policy6export17null__wire__value();
  } else {
    const _Some = _bind;
    const _budget = _Some;
    return _M0FP45actql5actql20client__wire__policy6export17exact__body__port((bytes) => _M0MP35actql5actql24https__server__operation10BodyBudget6accept(_budget, $i64_trunc_f64(bytes)), () => BigInt.asUintN(64, _budget.received) === BigInt.asUintN(64, _budget.maximum));
  }
}
function _M0FP45actql5actql20client__wire__policy6export21https__listener__port(port) {
  return port > 0 && port <= 65535;
}
function _M0FP45actql5actql20client__wire__policy6export25https__listener__progress() {
  const state = _M0MP35actql5actql24https__server__operation16ListenerProgress3new();
  return _M0FP45actql5actql20client__wire__policy6export14listener__port(() => state.accepting, () => {
    const _p = state.accepting;
    state.accepting = false;
    return _p;
  }, (outstanding) => !state.accepting && outstanding > 0, () => state.listener_closed, () => {
    state.listener_closed = true;
  }, () => state.finished, () => {
    state.finished = true;
  });
}
function _M0FP45actql5actql20client__wire__policy6export25https__response__progress() {
  const state = _M0MP35actql5actql24https__server__operation16ResponseProgress3new(undefined);
  return _M0FP45actql5actql20client__wire__policy6export14response__port((headers_sent) => _M0MP35actql5actql24https__server__operation16ResponseProgress10may__reply(state, headers_sent), (status, headers_sent, write_head) => _M0MP35actql5actql24https__server__operation16ResponseProgress5start(state, status, headers_sent, write_head), (bytes) => _M0MP35actql5actql24https__server__operation16ResponseProgress5write(state, $i64_trunc_f64(bytes)), () => _M0MP35actql5actql24https__server__operation16ResponseProgress3end(state));
}
function _M0FP45actql5actql20client__wire__policy6export29installed__http__host__fields(names) {
  return _M0MP35actql5actql20client__wire__policy19InstalledHttpFields7accepts(0, names);
}
function _M0FP45actql5actql20client__wire__policy6export38installed__http__authorization__fields(names) {
  return _M0MP35actql5actql20client__wire__policy19InstalledHttpFields7accepts(1, names);
}
function _M0FP45actql5actql20client__wire__policy6export29default__http__request__bytes() {
  return 65536;
}
function _M0FP45actql5actql20client__wire__policy6export33accepts__installed__http__request(directory, maximum) {
  return _M0FP35actql5actql20client__wire__policy33accepts__installed__http__request(directory, maximum);
}
function _M0FP45actql5actql20client__wire__policy6export34accepted__credential__http__status(accepted, status, requested_range) {
  return _M0FP35actql5actql13connector__io34accepted__credential__http__status(accepted, status, requested_range);
}
function _M0FP45actql5actql20client__wire__policy6export27client__error__http__status(code) {
  return _M0FP35actql5actql20client__wire__policy27client__error__http__status(code);
}
function _M0FP45actql5actql20client__wire__policy6export27client__public__http__error(code) {
  const _bind = _M0FP35actql5actql20client__wire__policy27client__public__http__error(code);
  const _status = _bind._0;
  const _public_code = _bind._1;
  return _M0FP45actql5actql20client__wire__policy6export25public__http__error__wire(_status, _public_code);
}
function _M0FP45actql5actql20client__wire__policy6export23wait__after__http__read(boundary, configured_ms, wait) {
  const _bind = _M0FP35actql5actql13connector__io23http__read__poll__delay(boundary, configured_ms);
  if (_bind === undefined) {
    return _M0FP45actql5actql20client__wire__policy6export20no__http__read__wait();
  } else {
    const _Some = _bind;
    const _duration = _Some;
    return wait(_duration);
  }
}
function _M0FP45actql5actql20client__wire__policy6export35wait__after__http__read__follow__up(configured_ms, wait) {
  return _M0FP45actql5actql20client__wire__policy6export23wait__after__http__read(_M0DTP35actql5actql13connector__io20HttpReadWaitBoundary16FollowUpReceived__, configured_ms, wait);
}
function _M0FP45actql5actql20client__wire__policy6export33wait__after__http__read__response(status, configured_ms, wait) {
  return _M0FP45actql5actql20client__wire__policy6export23wait__after__http__read(new _M0DTP35actql5actql13connector__io20HttpReadWaitBoundary15ChargedResponse(status), configured_ms, wait);
}
function _M0FP45actql5actql20client__wire__policy6export25client__http__view__issue(operation, body, expected, view, shapes, encoded_bytes) {
  let kind;
  let valid;
  _L: {
    _L$2: {
      switch (operation) {
        case "run-plan": {
          kind = 0;
          valid = _M0FP45actql5actql20client__wire__policy6export27valid__run__reference__view(view, expected, shapes.plan);
          break _L;
        }
        case "inspect-run": {
          kind = 1;
          valid = _M0FP45actql5actql20client__wire__policy6export27valid__run__reference__view(view, expected, shapes.inspect);
          break _L;
        }
        case "run-explanation": {
          kind = 2;
          valid = _M0FP45actql5actql20client__wire__policy6export27valid__run__reference__view(view, expected, shapes.explanation);
          break _L;
        }
        case "run-explanation-context": {
          kind = 2;
          valid = _M0FP45actql5actql20client__wire__policy6export27valid__run__reference__view(view, expected, shapes.context);
          break _L;
        }
        case "static-explanation": {
          const _func = shapes.staticExplanation;
          kind = 3;
          valid = _func(view);
          break _L;
        }
        case "run-sample": {
          kind = 4;
          valid = _M0FP45actql5actql20client__wire__policy6export35valid__run__sample__reference__view(view, expected, shapes.sample);
          break _L;
        }
        case "lookup-control-operation": {
          break _L$2;
        }
        case "resume-run": {
          break _L$2;
        }
        default: {
          return _M0FP45actql5actql20client__wire__policy6export25client__http__view__issueN6constrS2966;
        }
      }
    }
    let original;
    if (operation === "resume-run") {
      const _func = shapes.resumeRef;
      original = _func(_M0FP45actql5actql20client__wire__policy6export11wire__field(body, "command"));
    } else {
      original = _M0FP45actql5actql20client__wire__policy6export11wire__field(body, "operationRef");
    }
    let valid$2;
    if (_M0FP45actql5actql20client__wire__policy6export23matches__run__reference(original, expected)) {
      let _tmp;
      const _func = shapes.withinLimits;
      if (_func(view, body)) {
        const _func$2 = shapes.control;
        _tmp = _func$2(view, original);
      } else {
        _tmp = false;
      }
      valid$2 = _tmp;
    } else {
      valid$2 = false;
    }
    kind = 5;
    valid = valid$2;
    break _L;
  }
  return _M0MP35actql5actql20client__wire__policy12HttpReadView5issue(kind, valid, _M0FP45actql5actql20client__wire__policy6export12wire__number(_M0FP45actql5actql20client__wire__policy6export11wire__field(body, "maxWireBytes")), encoded_bytes);
}
function _M0FP45actql5actql20client__wire__policy6export24original__http__deadline(now, expires_at, operation_timeout, keyed) {
  return _M0FP35actql5actql13connector__io24original__http__deadline(now, expires_at, operation_timeout, keyed);
}
function _M0FP45actql5actql20client__wire__policy6export40own__credential__response__header__names(names, validate, reject) {
  if (_M0FP45actql5actql20client__wire__policy6export15wire__is__array(names)) {
    const size = _M0FP45actql5actql20client__wire__policy6export12wire__number(_M0FP45actql5actql20client__wire__policy6export11wire__field(names, "length"));
    const count = _M0MPC16double6Double7to__int(size);
    _L: {
      if (count + 0 === size) {
        const _bind = _M0FP35actql5actql13connector__io32credential__http__header__counts(0, count);
        if (_bind.$tag === 1) {
          const owned = $make_array_len_and_init(count, "");
          let _tmp = 0;
          while (true) {
            const index = _tmp;
            if (index < count) {
              const name = _M0FP45actql5actql20client__wire__policy6export26response__header__name__at(names, index);
              if (_M0FP45actql5actql20client__wire__policy6export14wire__is__text(name)) {
                if (index >>> 0 < owned.length) {
                  owned[index] = _M0FP45actql5actql20client__wire__policy6export12wire__string(name);
                } else {
                  $oob();
                }
              } else {
                return reject();
              }
              _tmp = index + 1 | 0;
              continue;
            } else {
              break;
            }
          }
          if (count > 0 && (_M0FP45actql5actql20client__wire__policy6export15wire__undefined(validate) || !_M0FP45actql5actql20client__wire__policy6export34response__header__names__validated(validate, owned))) {
            return reject();
          }
          return owned;
        } else {
          break _L;
        }
      } else {
        break _L;
      }
    }
    return reject();
  } else {
    return reject();
  }
}
function _M0FP45actql5actql20client__wire__policy6export40credential__http__request__header__limit() {
  return 16;
}
function _M0FP45actql5actql20client__wire__policy6export26effect__http__read__limits() {
  return _M0FP45actql5actql20client__wire__policy6export34freeze__effect__http__read__limits(_M0FP45actql5actql20client__wire__policy6export26effect__http__read__limitsN6recordS2998);
}
function _M0FP45actql5actql20client__wire__policy6export40credential__http__authorization__headers(presentation, secret) {
  let selection;
  switch (presentation) {
    case "bearer": {
      selection = _M0FP35actql5actql13connector__io18rest__bearer__authN6recordS2000;
      break;
    }
    case "kintone-api-token": {
      const _p = _M0FP35actql5actql13connector__io10rest__auth("x-cybozu-api-token", "");
      if (_p === undefined) {
        selection = $panic();
      } else {
        const _p$2 = _p;
        selection = _p$2;
      }
      break;
    }
    default: {
      selection = $panic("invalid admitted credential presentation");
    }
  }
  const _bind = _M0MP35actql5actql13connector__io8RestAuth6header(selection);
  const _name = _bind._0;
  const _prefix = _bind._1;
  return [[_name, `${_prefix}${secret}`]];
}
function _M0FP45actql5actql20client__wire__policy6export32credential__http__bearer__prefix() {
  return _M0MP35actql5actql13connector__io8RestAuth6header(_M0FP35actql5actql13connector__io18rest__bearer__authN6recordS2000)._1;
}
function _M0FP45actql5actql20client__wire__policy6export23credential__token__fits(token, maximum) {
  return _M0FP35actql5actql13connector__io23credential__token__fits(token, maximum);
}
function _M0FP45actql5actql20client__wire__policy6export43model__http__credential__environment__valid(name) {
  return _M0FP35actql5actql13connector__io43valid__model__http__credential__environment(name);
}
function _M0FP45actql5actql20client__wire__policy6export46registered__sdk__request__header__count__valid(count) {
  return _M0FP35actql5actql13connector__io46registered__sdk__request__header__count__valid(count);
}
function _M0FP45actql5actql20client__wire__policy6export33model__http__request__limits__fit(body_bytes, header_bytes, header_count) {
  return _M0FP35actql5actql13connector__io33model__http__request__limits__fit(body_bytes, header_bytes, header_count);
}
function _M0FP45actql5actql20client__wire__policy6export36model__http__request__bounded__total(limit, previous, incoming) {
  const _p = previous + incoming;
  return _p <= limit ? _p : -1;
}
function _M0FP45actql5actql20client__wire__policy6export50registered__sdk__credential__wire__position__valid(header, prefix, placeholder, maximum) {
  return _M0FP35actql5actql13connector__io50registered__sdk__credential__wire__position__valid(header, prefix, placeholder, maximum);
}
function _M0FP45actql5actql20client__wire__policy6export45registered__sdk__credential__header__position(selected, position, header, marker, name, value) {
  return _M0FP35actql5actql13connector__io45registered__sdk__credential__header__position(selected, position, header, marker, name, value);
}
function _M0FP45actql5actql20client__wire__policy6export40registered__sdk__credential__replacement(token, token_maximum, marker, prefix, header_bytes, header_maximum) {
  return _M0FP35actql5actql13connector__io40registered__sdk__credential__replacement(token, token_maximum, marker, prefix, header_bytes, header_maximum);
}
function _M0FP45actql5actql20client__wire__policy6export29valid__credential__grant__cid(cid) {
  return _M0FP35actql5actql20client__wire__policy9wire__cid(cid);
}
function _M0FP45actql5actql20client__wire__policy6export32effect__authorization__remaining(expires_at, observed) {
  if (_M0FP45actql5actql20client__wire__policy6export38effect__millisecond__is__safe__integer(expires_at) && (_M0FP45actql5actql20client__wire__policy6export38effect__millisecond__is__safe__integer(observed) && observed < expires_at)) {
    const remaining = expires_at - observed;
    return _M0FP45actql5actql20client__wire__policy6export38effect__millisecond__is__safe__integer(remaining) ? remaining : 0;
  } else {
    return 0;
  }
}
function _M0FP45actql5actql20client__wire__policy6export20refuse__effect__httpGAsE(refuse, code) {
  refuse(code);
  return $panic("Effect HTTP refusal callback returned");
}
function _M0FP45actql5actql20client__wire__policy6export20refuse__effect__httpGdE(refuse, code) {
  refuse(code);
  return $panic("Effect HTTP refusal callback returned");
}
function _M0FP45actql5actql20client__wire__policy6export22effect__http__originalN18require__remainingS3041(_env) {
  const refuse = _env._2;
  const now = _env._1;
  const expires_at = _env._0;
  const remaining = _M0FP45actql5actql20client__wire__policy6export32effect__authorization__remaining(expires_at, now());
  return remaining === 0 ? _M0FP45actql5actql20client__wire__policy6export20refuse__effect__httpGdE(refuse, "InstalledEffectCredentialExpired") : remaining;
}
function _M0FP45actql5actql20client__wire__policy6export22effect__http__original(origin, resource_origin, path, verb_name, credential_environment, site_key, body, limit, headers, authentication_name, authentication_prefix) {
  const credentialReference = _M0MPC16option6Option10unwrap__orGAsE(credential_environment, site_key);
  let authentication;
  _L: {
    _L$2: {
      if (authentication_name === undefined) {
        break _L$2;
      } else {
        const _Some = authentication_name;
        const _name = _Some;
        if (authentication_prefix === undefined) {
          break _L$2;
        } else {
          const _Some$2 = authentication_prefix;
          const _prefix = _Some$2;
          authentication = _M0FP35actql5actql13connector__io10rest__auth(_name, _prefix);
        }
      }
      break _L;
    }
    authentication = _M0FP35actql5actql13connector__io18rest__bearer__authN6recordS2000;
  }
  const declared = new _M0TPB5ArrayGUssEE([], 0);
  const _bind = headers.length;
  let _tmp = 0;
  while (true) {
    const _ = _tmp;
    if (_ < _bind) {
      const pair = headers[_];
      if (pair.length === 2) {
        _M0MPC15array5Array4pushGUsRP45actql5actql20client__wire__policy6export9WireValueEE(declared, { _0: 0 >>> 0 < pair.length ? pair[0] : $oob(), _1: 1 >>> 0 < pair.length ? pair[1] : $oob() });
      } else {
        return undefined;
      }
      _tmp = _ + 1 | 0;
      continue;
    } else {
      break;
    }
  }
  _L$2: {
    if (authentication === undefined) {
      break _L$2;
    } else {
      const _Some = authentication;
      const _authentication = _Some;
      const _bind$2 = _M0FP35actql5actql13connector__io22effect__http__original(origin, resource_origin, path, verb_name, credentialReference, body, limit, declared);
      if (_bind$2 === undefined) {
        break _L$2;
      } else {
        const _Some$2 = _bind$2;
        const _original = _Some$2;
        const _bind$3 = _M0MP35actql5actql13connector__io18EffectHttpOriginal20bind__authentication(_original, _authentication);
        if (_bind$3 === undefined) {
          break _L$2;
        } else {
          const _Some$3 = _bind$3;
          const _authorize = _Some$3;
          return new _M0TP45actql5actql20client__wire__policy6export25EffectHttpOriginalBinding(credentialReference, (url, secret, verb, names, values, wire, expires_at, now, prepare_physical, refuse) => {
            if (_M0MP35actql5actql13connector__io18EffectHttpOriginal7matches(_original, url, secret, verb, names, values, wire)) {
              const physical = prepare_physical();
              const _env = { _0: expires_at, _1: now, _2: refuse };
              const remaining = _M0FP45actql5actql20client__wire__policy6export22effect__http__originalN18require__remainingS3041(_env);
              const assert_current = (before_clock) => {
                before_clock();
                _M0FP45actql5actql20client__wire__policy6export22effect__http__originalN18require__remainingS3041(_env);
              };
              const _bind$4 = (maximum, borrow_secret, before_clock) => {
                const secret$2 = borrow_secret(credentialReference, expires_at);
                return _M0FP45actql5actql20client__wire__policy6export23effect__resolve__secret(secret$2, (token) => {
                  assert_current(before_clock);
                  _L$3: {
                    if (_M0FP45actql5actql20client__wire__policy6export14wire__is__text(token)) {
                      const _bind$5 = _authorize(_M0FP45actql5actql20client__wire__policy6export12wire__string(token), maximum());
                      if (_bind$5 === undefined) {
                        break _L$3;
                      } else {
                        const _Some$4 = _bind$5;
                        const _header = _Some$4;
                        return [_header._0, _header._1];
                      }
                    } else {
                      break _L$3;
                    }
                  }
                  return _M0FP45actql5actql20client__wire__policy6export20refuse__effect__httpGAsE(refuse, "RemoteCredentialSecretUnavailable");
                });
              };
              return new _M0TP45actql5actql20client__wire__policy6export25EffectHttpPreparedBinding(verb, remaining, physical, assert_current, _bind$4);
            } else {
              return _M0FP45actql5actql20client__wire__policy6export20refuse__effect__httpGAsE(refuse, "ForeignInstalledEffectTransport");
            }
          });
        }
      }
    }
  }
  return undefined;
}
function _M0FP45actql5actql20client__wire__policy6export20cancellation__reader(valid_ref, valid_reply) {
  const read = _M0FP45actql5actql20client__wire__policy6export13reply__fields();
  return new _M0TP35actql5actql20client__wire__policy18CancellationReaderGRP45actql5actql20client__wire__policy6export9WireValueE(read.field, read.text, read.number, valid_ref, valid_reply);
}
function _M0FP45actql5actql20client__wire__policy6export27wire__cancellation__outcome(value, expected, valid_ref, valid_reply) {
  return _M0MP35actql5actql20client__wire__policy18CancellationReader7outcomeGRP45actql5actql20client__wire__policy6export9WireValueE(_M0FP45actql5actql20client__wire__policy6export20cancellation__reader(valid_ref, valid_reply), value, _M0FP45actql5actql20client__wire__policy6export15wire__undefined(expected) ? _M0DTPC16option6OptionGRP45actql5actql20client__wire__policy6export9WireValueE4None__ : new _M0DTPC16option6OptionGRP45actql5actql20client__wire__policy6export9WireValueE4Some(expected));
}
function _M0FP45actql5actql20client__wire__policy6export26wire__cancellation__lookup(value, expected, valid_ref, valid_reply) {
  return _M0MP35actql5actql20client__wire__policy18CancellationReader6lookupGRP45actql5actql20client__wire__policy6export9WireValueE(_M0FP45actql5actql20client__wire__policy6export20cancellation__reader(valid_ref, valid_reply), value, expected);
}
function _M0FP45actql5actql20client__wire__policy6export27wire__cancellation__attempt(value, expected, attempt, valid_ref, valid_reply) {
  return _M0MP35actql5actql20client__wire__policy18CancellationReader7attemptGRP45actql5actql20client__wire__policy6export9WireValueE(_M0FP45actql5actql20client__wire__policy6export20cancellation__reader(valid_ref, valid_reply), value, expected, attempt);
}
function _M0FP45actql5actql20client__wire__policy6export26wire__cancellation__target(value, expected, valid_ref, valid_reply) {
  return _M0MP35actql5actql20client__wire__policy18CancellationReader12same__targetGRP45actql5actql20client__wire__policy6export9WireValueE(_M0FP45actql5actql20client__wire__policy6export20cancellation__reader(valid_ref, valid_reply), value, expected);
}
function _M0FP45actql5actql20client__wire__policy6export24admit__attach__reference(value, check_shape) {
  return check_shape(value) ? value : _M0FP45actql5actql20client__wire__policy6export19missing__attachment();
}
function _M0FP45actql5actql20client__wire__policy6export20admit__attached__run(value, selected, requested, check_shape) {
  if (!check_shape(value, selected)) {
    return _M0FP45actql5actql20client__wire__policy6export20rejected__attachment("invalid");
  }
  if (_M0IP016_24default__implPB2Eq10not__equalGRP35actql5actql20client__wire__policy17RunReferenceFactsE(_M0FP45actql5actql20client__wire__policy6export21run__reference__facts(_M0FP45actql5actql20client__wire__policy6export11wire__field(value, "ref")), _M0FP45actql5actql20client__wire__policy6export21run__reference__facts(requested))) {
    return _M0FP45actql5actql20client__wire__policy6export20rejected__attachment("foreign");
  }
  return _M0FP45actql5actql20client__wire__policy6export20accepted__attachment(value);
}
export { _M0FP45actql5actql20client__wire__policy6export25valid__wait__wire__fields as validWaitWireFields, _M0FP45actql5actql20client__wire__policy6export18wire__epoch__order as wireEpochOrder, _M0FP45actql5actql20client__wire__policy6export22wire__same__submission as wireSameSubmission, _M0FP45actql5actql20client__wire__policy6export25wire__submission__restart as wireSubmissionRestart, _M0FP45actql5actql20client__wire__policy6export19wire__submit__reply as wireSubmitReply, _M0FP45actql5actql20client__wire__policy6export25wire__submission__outcome as wireSubmissionOutcome, _M0FP45actql5actql20client__wire__policy6export24wire__submission__lookup as wireSubmissionLookup, _M0FP45actql5actql20client__wire__policy6export25wire__submission__attempt as wireSubmissionAttempt, _M0FP45actql5actql20client__wire__policy6export32wire__named__submission__attempt as wireNamedSubmissionAttempt, _M0FP45actql5actql20client__wire__policy6export26node__startup__state__root as nodeStartupStateRoot, _M0FP45actql5actql20client__wire__policy6export29node__startup__file__platform as nodeStartupFilePlatform, _M0FP45actql5actql20client__wire__policy6export23wire__resource__listing as wireResourceListing, _M0FP45actql5actql20client__wire__policy6export26wire__resource__inspection as wireResourceInspection, _M0FP45actql5actql20client__wire__policy6export20wire__resource__peek as wireResourcePeek, _M0FP45actql5actql20client__wire__policy6export23client__request__limits as clientRequestLimits, _M0FP45actql5actql20client__wire__policy6export28client__workspace__assertion as clientWorkspaceAssertion, _M0FP45actql5actql20client__wire__policy6export32valid__client__submission__label as validClientSubmissionLabel, _M0FP45actql5actql20client__wire__policy6export27valid__owner__wire__request as validOwnerWireRequest, _M0FP45actql5actql20client__wire__policy6export22admit__client__request as admitClientRequest, _M0FP45actql5actql20client__wire__policy6export25wire__result__description as wireResultDescription, _M0FP45actql5actql20client__wire__policy6export32wire__explanation__plan__binding as wireExplanationPlanBinding, _M0FP45actql5actql20client__wire__policy6export26wire__explanation__binding as wireExplanationBinding, _M0FP45actql5actql20client__wire__policy6export29same__control__operation__ref as sameControlOperationRef, _M0FP45actql5actql20client__wire__policy6export21wire__control__lookup as wireControlLookup, _M0FP45actql5actql20client__wire__policy6export22wire__checkpoint__page as wireCheckpointPage, _M0FP45actql5actql20client__wire__policy6export22wire__resolve__results as wireResolveResults, _M0FP45actql5actql20client__wire__policy6export22wire__delivery__lookup as wireDeliveryLookup, _M0FP45actql5actql20client__wire__policy6export27wire__request__cancellation as wireRequestCancellation, _M0FP45actql5actql20client__wire__policy6export33registered__sdk__request__matches as registeredSdkRequestMatches, _M0FP45actql5actql20client__wire__policy6export40registered__sdk__factory__route__matches as registeredSdkFactoryRouteMatches, _M0FP45actql5actql20client__wire__policy6export19owner__wire__limits as ownerWireLimits, _M0FP45actql5actql20client__wire__policy6export29default__owner__wire__request as defaultOwnerWireRequest, _M0FP45actql5actql20client__wire__policy6export25valid__owner__wire__reply as validOwnerWireReply, _M0FP45actql5actql20client__wire__policy6export24owner__snapshot__matches as ownerSnapshotMatches, _M0FP45actql5actql20client__wire__policy6export23owner__snapshot__checks as ownerSnapshotChecks, _M0FP45actql5actql20client__wire__policy6export24project__owner__snapshot as projectOwnerSnapshot, _M0FP45actql5actql20client__wire__policy6export17owner__disclosure as ownerDisclosure, _M0FP45actql5actql20client__wire__policy6export16owner__host__key as ownerHostKey, _M0FP45actql5actql20client__wire__policy6export22valid__owner__position as validOwnerPosition, _M0FP45actql5actql20client__wire__policy6export27valid__owner__host__cursors as validOwnerHostCursors, _M0FP45actql5actql20client__wire__policy6export23prepare__owner__sources as prepareOwnerSources, _M0FP45actql5actql20client__wire__policy6export20plan__owner__history as planOwnerHistory, _M0FP45actql5actql20client__wire__policy6export23project__owner__history as projectOwnerHistory, _M0FP45actql5actql20client__wire__policy6export24project__observed__owner as projectObservedOwner, _M0FP45actql5actql20client__wire__policy6export30set__unmatched__owner__cursors as setUnmatchedOwnerCursors, _M0FP45actql5actql20client__wire__policy6export22fit__owner__projection as fitOwnerProjection, _M0FP45actql5actql20client__wire__policy6export19owner__cursor__time as ownerCursorTime, _M0FP45actql5actql20client__wire__policy6export27valid__owner__cursor__clock as validOwnerCursorClock, _M0FP45actql5actql20client__wire__policy6export21owner__cursor__expiry as ownerCursorExpiry, _M0FP45actql5actql20client__wire__policy6export26host__observation__profile as hostObservationProfile, _M0FP45actql5actql20client__wire__policy6export38model__http__chat__accepts__completion as modelHttpChatAcceptsCompletion, _M0FP45actql5actql20client__wire__policy6export27valid__inspect__host__input as validInspectHostInput, _M0FP45actql5actql20client__wire__policy6export28read__bounded__inspect__wire as readBoundedInspectWire, _M0FP45actql5actql20client__wire__policy6export27valid__run__reference__view as validRunInspectView, _M0FP45actql5actql20client__wire__policy6export35valid__run__sample__reference__view as validRunSampleReferenceView, _M0FP45actql5actql20client__wire__policy6export29valid__inspect__legacy__state as validInspectLegacyState, _M0FP45actql5actql20client__wire__policy6export18inspect__has__park as inspectHasPark, _M0FP45actql5actql20client__wire__policy6export28https__request__body__budget as httpsRequestBodyBudget, _M0FP45actql5actql20client__wire__policy6export27https__declared__body__fits as httpsDeclaredBodyFits, _M0FP45actql5actql20client__wire__policy6export19https__exact__route as httpsExactRoute, _M0FP45actql5actql20client__wire__policy6export20https__route__prefix as httpsRoutePrefix, _M0FP45actql5actql20client__wire__policy6export27https__exact__request__body as httpsExactRequestBody, _M0FP45actql5actql20client__wire__policy6export21https__listener__port as httpsListenerPort, _M0FP45actql5actql20client__wire__policy6export25https__listener__progress as httpsListenerProgress, _M0FP45actql5actql20client__wire__policy6export25https__response__progress as httpsResponseProgress, _M0FP45actql5actql20client__wire__policy6export29installed__http__host__fields as installedHttpHostFields, _M0FP45actql5actql20client__wire__policy6export38installed__http__authorization__fields as installedHttpAuthorizationFields, _M0FP45actql5actql20client__wire__policy6export29default__http__request__bytes as defaultHttpRequestBytes, _M0FP45actql5actql20client__wire__policy6export33accepts__installed__http__request as acceptsInstalledHttpRequest, _M0FP45actql5actql20client__wire__policy6export34accepted__credential__http__status as acceptedCredentialHttpStatus, _M0FP45actql5actql20client__wire__policy6export27client__error__http__status as clientErrorHttpStatus, _M0FP45actql5actql20client__wire__policy6export27client__public__http__error as clientPublicHttpError, _M0FP45actql5actql20client__wire__policy6export35wait__after__http__read__follow__up as waitAfterHttpReadFollowUp, _M0FP45actql5actql20client__wire__policy6export33wait__after__http__read__response as waitAfterHttpReadResponse, _M0FP45actql5actql20client__wire__policy6export25client__http__view__issue as clientHttpViewIssue, _M0FP45actql5actql20client__wire__policy6export24original__http__deadline as originalHttpDeadline, _M0FP45actql5actql20client__wire__policy6export40own__credential__response__header__names as ownCredentialResponseHeaderNames, _M0FP45actql5actql20client__wire__policy6export40credential__http__request__header__limit as credentialHttpRequestHeaderLimit, _M0FP45actql5actql20client__wire__policy6export26effect__http__read__limits as effectHttpReadLimits, _M0FP45actql5actql20client__wire__policy6export40credential__http__authorization__headers as credentialHttpAuthorizationHeaders, _M0FP45actql5actql20client__wire__policy6export32credential__http__bearer__prefix as credentialHttpBearerPrefix, _M0FP45actql5actql20client__wire__policy6export23credential__token__fits as credentialTokenFits, _M0FP45actql5actql20client__wire__policy6export43model__http__credential__environment__valid as modelHttpCredentialEnvironmentValid, _M0FP45actql5actql20client__wire__policy6export46registered__sdk__request__header__count__valid as registeredSdkRequestHeaderCountValid, _M0FP45actql5actql20client__wire__policy6export33model__http__request__limits__fit as modelHttpRequestLimitsFit, _M0FP45actql5actql20client__wire__policy6export36model__http__request__bounded__total as modelHttpRequestBoundedTotal, _M0FP45actql5actql20client__wire__policy6export50registered__sdk__credential__wire__position__valid as registeredSdkCredentialWirePositionValid, _M0FP45actql5actql20client__wire__policy6export45registered__sdk__credential__header__position as registeredSdkCredentialHeaderPosition, _M0FP45actql5actql20client__wire__policy6export40registered__sdk__credential__replacement as registeredSdkCredentialReplacement, _M0FP45actql5actql20client__wire__policy6export29valid__credential__grant__cid as validCredentialGrantCid, _M0FP45actql5actql20client__wire__policy6export22effect__http__original as effectHttpOriginal, _M0FP45actql5actql20client__wire__policy6export27wire__cancellation__outcome as wireCancellationOutcome, _M0FP45actql5actql20client__wire__policy6export26wire__cancellation__lookup as wireCancellationLookup, _M0FP45actql5actql20client__wire__policy6export27wire__cancellation__attempt as wireCancellationAttempt, _M0FP45actql5actql20client__wire__policy6export26wire__cancellation__target as wireCancellationTarget, _M0FP45actql5actql20client__wire__policy6export24admit__attach__reference as admitAttachReference, _M0FP45actql5actql20client__wire__policy6export20admit__attached__run as admitAttachedRun }
