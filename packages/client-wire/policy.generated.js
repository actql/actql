function $oob() {
  throw new Error("Index out of bounds");
}
var _M0FP45actql5actql20client__wire__policy6export20nullable__wire__text = (input, check) => input === null || (typeof input === 'string' && check(input));
var _M0FP45actql5actql20client__wire__policy6export22nullable__wire__number = (input, check) => input === null || (typeof input === 'number' && check(input));
var _M0FP45actql5actql20client__wire__policy6export20wire__run__reference = (value, read) => read(value.namespaceId, value.authorityScopeCid, value.runDefinitionCid);
function _M0TP35actql5actql20client__wire__policy17RunReferenceFacts(param0, param1, param2) {
  this.namespace_id = param0;
  this.authority_scope_cid = param1;
  this.run_definition_cid = param2;
}
var _M0FP45actql5actql20client__wire__policy6export11wire__field = (value, key) => value[key];
var _M0FP45actql5actql20client__wire__policy6export19missing__attachment = () => undefined;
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
function _M0FP45actql5actql20client__wire__policy6export21run__reference__facts(value) {
  return _M0FP45actql5actql20client__wire__policy6export20wire__run__reference(value, (namespace_id, authority_scope_cid, run_definition_cid) => new _M0TP35actql5actql20client__wire__policy17RunReferenceFacts(namespace_id, authority_scope_cid, run_definition_cid));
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
export { _M0FP45actql5actql20client__wire__policy6export25valid__wait__wire__fields as validWaitWireFields, _M0FP45actql5actql20client__wire__policy6export24admit__attach__reference as admitAttachReference, _M0FP45actql5actql20client__wire__policy6export20admit__attached__run as admitAttachedRun }
