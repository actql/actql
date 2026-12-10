function $oob() {
  throw new Error("Index out of bounds");
}
var _M0FP45actql5actql20client__wire__policy6export20nullable__wire__text = (input, check) => input === null || (typeof input === 'string' && check(input));
var _M0FP45actql5actql20client__wire__policy6export22nullable__wire__number = (input, check) => input === null || (typeof input === 'number' && check(input));
var _M0FP45actql5actql20client__wire__policy6export15wire__undefined = value => value === undefined;
var _M0FP45actql5actql20client__wire__policy6export11wire__equal = (left, right) => left === right;
var _M0FP45actql5actql20client__wire__policy6export21optional__wire__field = (value, key) => value?.[key];
var _M0FP45actql5actql20client__wire__policy6export10wire__text = (value, read, invalid) => typeof value === 'string' ? read(value) : invalid();
var _M0FP45actql5actql20client__wire__policy6export19missing__attachment = () => undefined;
var _M0FP45actql5actql20client__wire__policy6export20wire__run__reference = (value, read) => read(value.namespaceId, value.authorityScopeCid, value.runDefinitionCid);
function _M0TP35actql5actql20client__wire__policy17RunReferenceFacts(param0, param1, param2) {
  this.namespace_id = param0;
  this.authority_scope_cid = param1;
  this.run_definition_cid = param2;
}
var _M0FP45actql5actql20client__wire__policy6export11wire__field = (value, key) => value[key];
var _M0FP45actql5actql20client__wire__policy6export20rejected__attachment = kind => ({kind});
var _M0FP45actql5actql20client__wire__policy6export20accepted__attachment = admission => ({kind: 'admitted', admission});
function _M0IP016_24default__implPB2Eq10not__equalGRP35actql5actql20client__wire__policy17RunReferenceFactsE(x, y) {
  return !(x.namespace_id === y.namespace_id && x.authority_scope_cid === y.authority_scope_cid && x.run_definition_cid === y.run_definition_cid);
}
function _M0MPC16double6Double5floor(_tmp) {
  return Math.floor(_tmp);
}
function _M0FP35actql5actql20client__wire__policy28valid__wait__condition__text(value) {
  if (value.length === 0 || value.length > 128) {
    return false;
  }
  let _tmp = 0;
  while (true) {
    const index = _tmp;
    if (index < value.length) {
      const unit = index >>> 0 < value.length ? value.charCodeAt(index) : $oob();
      if (unit < 32 || unit === 127) {
        return false;
      }
      _tmp = index + 1 | 0;
      continue;
    } else {
      break;
    }
  }
  return true;
}
function _M0FP35actql5actql20client__wire__policy21valid__wait__revision(value) {
  return value >= 0 && (value <= 9007199254740991 && _M0MPC16double6Double5floor(value) === value);
}
function _M0FP45actql5actql20client__wire__policy6export25valid__wait__wire__fields(until, since) {
  return _M0FP45actql5actql20client__wire__policy6export20nullable__wire__text(until, _M0FP35actql5actql20client__wire__policy28valid__wait__condition__text) && _M0FP45actql5actql20client__wire__policy6export22nullable__wire__number(since, _M0FP35actql5actql20client__wire__policy21valid__wait__revision);
}
function _M0FP45actql5actql20client__wire__policy6export27valid__inspect__host__input(valid_ref, valid_limits) {
  return valid_ref && valid_limits();
}
function _M0FP45actql5actql20client__wire__policy6export28read__bounded__inspect__wire(wire, max_bytes, measure, parse) {
  return _M0FP45actql5actql20client__wire__policy6export10wire__text(wire, (text) => measure(text) > max_bytes ? _M0FP45actql5actql20client__wire__policy6export19missing__attachment() : parse(text), _M0FP45actql5actql20client__wire__policy6export19missing__attachment);
}
function _M0FP45actql5actql20client__wire__policy6export21run__reference__facts(value) {
  return _M0FP45actql5actql20client__wire__policy6export20wire__run__reference(value, (namespace_id, authority_scope_cid, run_definition_cid) => new _M0TP35actql5actql20client__wire__policy17RunReferenceFacts(namespace_id, authority_scope_cid, run_definition_cid));
}
function _M0FP45actql5actql20client__wire__policy6export25valid__run__inspect__view(view, expected, shape) {
  if (shape(view)) {
    let _tmp;
    if (!_M0FP45actql5actql20client__wire__policy6export15wire__undefined(expected)) {
      const _p = _M0FP45actql5actql20client__wire__policy6export21run__reference__facts(_M0FP45actql5actql20client__wire__policy6export11wire__field(view, "run_ref"));
      const _p$2 = _M0FP45actql5actql20client__wire__policy6export21run__reference__facts(expected);
      _tmp = _p.namespace_id === _p$2.namespace_id && _p.authority_scope_cid === _p$2.authority_scope_cid && _p.run_definition_cid === _p$2.run_definition_cid;
    } else {
      _tmp = false;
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
export { _M0FP45actql5actql20client__wire__policy6export25valid__wait__wire__fields as validWaitWireFields, _M0FP45actql5actql20client__wire__policy6export27valid__inspect__host__input as validInspectHostInput, _M0FP45actql5actql20client__wire__policy6export28read__bounded__inspect__wire as readBoundedInspectWire, _M0FP45actql5actql20client__wire__policy6export25valid__run__inspect__view as validRunInspectView, _M0FP45actql5actql20client__wire__policy6export29valid__inspect__legacy__state as validInspectLegacyState, _M0FP45actql5actql20client__wire__policy6export18inspect__has__park as inspectHasPark, _M0FP45actql5actql20client__wire__policy6export24admit__attach__reference as admitAttachReference, _M0FP45actql5actql20client__wire__policy6export20admit__attached__run as admitAttachedRun }
