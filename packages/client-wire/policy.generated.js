function $oob() {
  throw new Error("Index out of bounds");
}
var _M0FP45actql5actql20client__wire__policy6export20nullable__wire__text = (input, check) => input === null || (typeof input === 'string' && check(input));
var _M0FP45actql5actql20client__wire__policy6export22nullable__wire__number = (input, check) => input === null || (typeof input === 'number' && check(input));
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
export { _M0FP45actql5actql20client__wire__policy6export25valid__wait__wire__fields as validWaitWireFields }
