function _M0TPC16string10StringView(param0, param1, param2) {
  this.str = param0;
  this.start = param1;
  this.end = param2;
}
function _M0TPB13StringBuilder(param0) {
  this.val = param0;
}
class $PanicError extends Error {}
function $panic(message) {
  throw new $PanicError(message);
}
function _M0TPB4IterGRPC16string10StringViewE(param0, param1) {
  this.f = param0;
  this.size_hint = param1;
}
function _M0TPB4IterGcE(param0, param1) {
  this.f = param0;
  this.size_hint = param1;
}
function $oob() {
  throw new Error("Index out of bounds");
}
function _M0TPB8MutLocalGiE(param0) {
  this.val = param0;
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
function _M0TPB8MutLocalGORPC16string10StringViewE(param0) {
  this.val = param0;
}
function _M0DTPC16option6OptionGdE4None() {}
_M0DTPC16option6OptionGdE4None.prototype.$tag = 0;
var _M0DTPC16option6OptionGdE4None__ = new _M0DTPC16option6OptionGdE4None();
function _M0DTPC16option6OptionGdE4Some(param0) {
  this._0 = param0;
}
_M0DTPC16option6OptionGdE4Some.prototype.$tag = 1;
function _M0TP45actql5actql20physical__operations7startup10AbiVersion(param0, param1, param2) {
  this.major = param0;
  this.minor = param1;
  this.patch = param2;
}
function _M0TP45actql5actql20physical__operations7startup17AbiVersionNumbers(param0, param1, param2) {
  this.major = param0;
  this.minor = param1;
  this.patch = param2;
}
var _M0FP55actql5actql20physical__operations7startup16launcher__export14observed__bool = (value) => typeof value === "boolean";
var _M0FP55actql5actql20physical__operations7startup16launcher__export11true__value = (value) => value === true;
var _M0FP55actql5actql20physical__operations7startup16launcher__export14observed__text = (value) => typeof value === "string" ? value : "";
function _M0TP45actql5actql20physical__operations7startup18ProjectInitSupport(param0, param1, param2, param3, param4) {
  this.explicit_host_default = param0;
  this.default_template = param1;
  this.source_free = param2;
  this.churn_risk = param3;
  this.deal_review = param4;
}
var _M0FP55actql5actql20physical__operations7startup16launcher__export17observed__decimal = (digits) => Number(digits);
var _M0FP092moonbitlang_2fcore_2fbuiltin_2fStringBuilder_24as_24_40moonbitlang_2fcore_2fbuiltin_2eLogger = { method_0: _M0IPB13StringBuilderPB6Logger13write__string, method_1: _M0IP016_24default__implPB6Logger16write__substringGRPB13StringBuilderE, method_2: _M0IPB13StringBuilderPB6Logger11write__view, method_3: _M0IPB13StringBuilderPB6Logger11write__char, method_4: _M0IP016_24default__implPB6Logger28write__string__interpolationGRPB13StringBuilderE, method_5: _M0IP016_24default__implPB6Logger5writeGRPB13StringBuilderE };
var _M0MPB4Iter4nextN6constrS43GRPC16string10StringViewE = 0;
var _M0MPB4Iter4nextN6constrS44GRPC16string10StringViewE = 0;
var _M0MPB4Iter4nextN6constrS51GcE = 0;
var _M0MPB4Iter4nextN6constrS52GcE = 0;
var _M0MPB4Iter4IterN6constrS59GRPC16string10StringViewE = 0;
var _M0MPB4Iter4IterN6constrS65GcE = 0;
var _M0FP45actql5actql20physical__operations7startup24compiled__platform__nameN6constrS257 = "darwin-arm64";
var _M0FP45actql5actql20physical__operations7startup24compiled__platform__nameN6constrS258 = "linux-x64-gnu";
var _M0FP45actql5actql20physical__operations7startup27node__files__platform__nameN6constrS260 = "darwin-x64";
var _M0MPC16string10StringView4findN6constrS187 = 0;
var _M0FP45actql5actql20physical__operations7startup12abi__versionN6recordS266 = new _M0TPC16string10StringView(".", 0, 1);
function _M0MPC16string10StringView12unsafe__view(self, start, end) {
  return new _M0TPC16string10StringView(self.str, self.start + start | 0, self.start + end | 0);
}
function _M0MPB13StringBuilder13write__objectGsE(self, obj) {
  _M0IP016_24default__implPB4Show6outputGsE(obj, { self: self, method_table: _M0FP092moonbitlang_2fcore_2fbuiltin_2fStringBuilder_24as_24_40moonbitlang_2fcore_2fbuiltin_2eLogger });
}
function _M0MPB13StringBuilder13write__objectGbE(self, obj) {
  _M0IP016_24default__implPB4Show6outputGbE(obj, { self: self, method_table: _M0FP092moonbitlang_2fcore_2fbuiltin_2fStringBuilder_24as_24_40moonbitlang_2fcore_2fbuiltin_2eLogger });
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
function _M0IP016_24default__implPB4Show6outputGsE(self, logger) {
  logger.method_table.method_0(logger.self, self);
}
function _M0IP016_24default__implPB4Show6outputGbE(self, logger) {
  logger.method_table.method_0(logger.self, self ? "true" : "false");
}
function _M0MPB4Iter4nextGRPC16string10StringViewE(self) {
  const _func = self.f;
  const result = _func();
  const _bind = self.size_hint;
  if (result === undefined) {
    self.size_hint = _M0MPB4Iter4nextN6constrS44GRPC16string10StringViewE;
  } else {
    if (_bind === undefined) {
    } else {
      const _Some = _bind;
      const _n = _Some;
      self.size_hint = _n > 0 ? _n - 1 | 0 : _M0MPB4Iter4nextN6constrS43GRPC16string10StringViewE;
    }
  }
  return result;
}
function _M0MPB4Iter4nextGcE(self) {
  const _func = self.f;
  const result = _func();
  const _bind = self.size_hint;
  if (result === -1) {
    self.size_hint = _M0MPB4Iter4nextN6constrS52GcE;
  } else {
    if (_bind === undefined) {
    } else {
      const _Some = _bind;
      const _n = _Some;
      self.size_hint = _n > 0 ? _n - 1 | 0 : _M0MPB4Iter4nextN6constrS51GcE;
    }
  }
  return result;
}
function _M0MPB4Iter4IterGRPC16string10StringViewE(f, size_hint) {
  let size_hint$2;
  if (size_hint === undefined) {
    size_hint$2 = undefined;
  } else {
    const _Some = size_hint;
    const _n = _Some;
    size_hint$2 = _n > 0 ? _n : _M0MPB4Iter4IterN6constrS59GRPC16string10StringViewE;
  }
  return new _M0TPB4IterGRPC16string10StringViewE(f, size_hint$2);
}
function _M0MPB4Iter4IterGcE(f, size_hint) {
  let size_hint$2;
  if (size_hint === undefined) {
    size_hint$2 = undefined;
  } else {
    const _Some = size_hint;
    const _n = _Some;
    size_hint$2 = _n > 0 ? _n : _M0MPB4Iter4IterN6constrS65GcE;
  }
  return new _M0TPB4IterGcE(f, size_hint$2);
}
function _M0MPC16string10StringView9to__owned(self) {
  return self.str.substring(self.start, self.end);
}
function _M0MPC16string10StringView4iter(self) {
  const start = self.start;
  const end = self.end;
  const index = new _M0TPB8MutLocalGiE(start);
  return _M0MPB4Iter4IterGcE(() => {
    if (index.val < end) {
      const c1 = self.str.charCodeAt(index.val);
      if (c1 >= 55296 && c1 <= 56319 && (index.val + 1 | 0) < self.end) {
        const c2 = self.str.charCodeAt(index.val + 1 | 0);
        if (c2 >= 56320 && c2 <= 57343) {
          index.val = index.val + 2 | 0;
          return _M0FPB32code__point__of__surrogate__pair(c1, c2);
        }
      }
      index.val = index.val + 1 | 0;
      return c1;
    } else {
      return -1;
    }
  }, undefined);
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
      return _M0MPC16string10StringView4findN6constrS187;
    }
    case 1: {
      return _M0MPC16string10StringView16find__code__unit(self, str.str.charCodeAt(str.start));
    }
    default: {
      return pattern_len > (self.end - self.start | 0) ? undefined : _M0FPB13find__pattern(self, str);
    }
  }
}
function _M0MPB4Iter3mapGcRPC16string10StringViewE(self, f) {
  return new _M0TPB4IterGRPC16string10StringViewE(() => {
    const _bind = _M0MPB4Iter4nextGcE(self);
    if (_bind === -1) {
      return undefined;
    } else {
      const _Some = _bind;
      const _x = _Some;
      return f(_x);
    }
  }, self.size_hint);
}
function _M0IPC14char4CharPB4Show10to__string(self) {
  return String.fromCodePoint(self);
}
function _M0MPC16string10StringView5split(self, sep) {
  const sep_len = sep.end - sep.start | 0;
  if (sep_len === 0) {
    return _M0MPB4Iter3mapGcRPC16string10StringViewE(_M0MPC16string10StringView4iter(self), (c) => {
      const _bind = _M0IPC14char4CharPB4Show10to__string(c);
      return new _M0TPC16string10StringView(_bind, 0, _bind.length);
    });
  }
  const remaining = new _M0TPB8MutLocalGORPC16string10StringViewE(self);
  return _M0MPB4Iter4IterGRPC16string10StringViewE(() => {
    const _bind = remaining.val;
    if (_bind === undefined) {
      return undefined;
    } else {
      const _Some = _bind;
      const _view = _Some;
      const _bind$2 = _M0MPC16string10StringView4find(_view, sep);
      if (_bind$2 === undefined) {
        remaining.val = undefined;
        return _view;
      } else {
        const _Some$2 = _bind$2;
        const _end = _Some$2;
        remaining.val = _M0MPC16string10StringView12unsafe__view(_view, _end + sep_len | 0, _view.end - _view.start | 0);
        return _M0MPC16string10StringView12unsafe__view(_view, 0, _end);
      }
    }
  }, undefined);
}
function _M0MPC16string6String5split(self, sep) {
  return _M0MPC16string10StringView5split(new _M0TPC16string10StringView(self, 0, self.length), sep);
}
function _M0MPC16option6Option10unwrap__orGsE(self, default$$) {
  if (self === undefined) {
    return default$$;
  } else {
    const _Some = self;
    const _t = _Some;
    return _t;
  }
}
function _M0MPC16option6Option10unwrap__orGdE(self, default$$) {
  if (self.$tag === 1) {
    const _Some = self;
    const _t = _Some._0;
    return _t;
  } else {
    return default$$;
  }
}
function _M0MPC16option6Option3mapGRP45actql5actql20physical__operations7startup10AbiVersionRP45actql5actql20physical__operations7startup17AbiVersionNumbersE(self, f) {
  if (self === undefined) {
    return undefined;
  } else {
    const _Some = self;
    const _t = _Some;
    return f(_t);
  }
}
function _M0MPC16option6Option3mapGRPC16string10StringViewdE(self, f) {
  if (self === undefined) {
    return _M0DTPC16option6OptionGdE4None__;
  } else {
    const _Some = self;
    const _t = _Some;
    return new _M0DTPC16option6OptionGdE4Some(f(_t));
  }
}
function _M0FP45actql5actql20physical__operations7startup28runtime__http__library__name(platform, model) {
  switch (platform) {
    case "darwin-arm64": {
      if (model === false) {
        return "libcurl.4.dylib";
      } else {
        return "libcurl-model.4.dylib";
      }
    }
    case "linux-x64-gnu": {
      if (model === false) {
        return "libcurl.so.4";
      } else {
        return "libcurl-model.so.4";
      }
    }
    default: {
      return "";
    }
  }
}
function _M0FP45actql5actql20physical__operations7startup27runtime__system__dependency(platform, name, http) {
  switch (platform) {
    case "darwin-arm64": {
      _L: {
        switch (name) {
          case "/usr/lib/libSystem.B.dylib": {
            return true;
          }
          case "/usr/lib/libz.1.dylib": {
            return true;
          }
          case "/System/Library/Frameworks/LDAP.framework/Versions/A/LDAP": {
            break _L;
          }
          case "/System/Library/Frameworks/CoreFoundation.framework/Versions/A/CoreFoundation": {
            break _L;
          }
          case "/System/Library/Frameworks/CoreServices.framework/Versions/A/CoreServices": {
            break _L;
          }
          case "/System/Library/Frameworks/SystemConfiguration.framework/Versions/A/SystemConfiguration": {
            break _L;
          }
          default: {
            return false;
          }
        }
      }
      return http;
    }
    case "linux-x64-gnu": {
      _L$2: {
        switch (name) {
          case "libc.so.6": {
            return true;
          }
          case "libm.so.6": {
            return true;
          }
          case "libdl.so.2": {
            return true;
          }
          case "libpthread.so.0": {
            return true;
          }
          case "librt.so.1": {
            return true;
          }
          case "ld-linux-x86-64.so.2": {
            return true;
          }
          case "libz.so.1": {
            break _L$2;
          }
          case "libgcc_s.so.1": {
            break _L$2;
          }
          default: {
            return false;
          }
        }
      }
      return http;
    }
    default: {
      return false;
    }
  }
}
function _M0FP45actql5actql20physical__operations7startup30project__init__named__template(name) {
  switch (name) {
    case "source-free": {
      return true;
    }
    case "churn-risk-mock": {
      return true;
    }
    case "deal-review-mock": {
      return true;
    }
    default: {
      return false;
    }
  }
}
function _M0FP45actql5actql20physical__operations7startup28project__init__support__wire(support) {
  if (_M0FP45actql5actql20physical__operations7startup30project__init__named__template(support.explicit_host_default)) {
    const _string_builder = _M0MPB13StringBuilder21StringBuilder_2einner(8);
    const _p = "{\"version\":\"actql-project-init-support/0.1\",\"explicitHostDefault\":\"";
    _string_builder.val = `${_string_builder.val}${_p}`;
    _M0MPB13StringBuilder13write__objectGsE(_string_builder, support.explicit_host_default);
    const _p$2 = "\",\"templates\":{";
    _string_builder.val = `${_string_builder.val}${_p$2}`;
    const _tmp = _string_builder.val;
    const _string_builder$2 = _M0MPB13StringBuilder21StringBuilder_2einner(8);
    const _p$3 = "\"default\":";
    _string_builder$2.val = `${_string_builder$2.val}${_p$3}`;
    _M0MPB13StringBuilder13write__objectGbE(_string_builder$2, support.default_template);
    const _p$4 = ",\"source-free\":";
    _string_builder$2.val = `${_string_builder$2.val}${_p$4}`;
    _M0MPB13StringBuilder13write__objectGbE(_string_builder$2, support.source_free);
    const _p$5 = ",\"churn-risk-mock\":";
    _string_builder$2.val = `${_string_builder$2.val}${_p$5}`;
    _M0MPB13StringBuilder13write__objectGbE(_string_builder$2, support.churn_risk);
    const _p$6 = ",\"deal-review-mock\":";
    _string_builder$2.val = `${_string_builder$2.val}${_p$6}`;
    _M0MPB13StringBuilder13write__objectGbE(_string_builder$2, support.deal_review);
    const _p$7 = "}}";
    _string_builder$2.val = `${_string_builder$2.val}${_p$7}`;
    return `${_tmp}${_string_builder$2.val}`;
  } else {
    return undefined;
  }
}
function _M0FP45actql5actql20physical__operations7startup31select__project__init__template(support, requested, explicit_host) {
  const name = requested === "" && explicit_host ? support.explicit_host_default : requested;
  let available;
  switch (name) {
    case "": {
      available = support.default_template;
      break;
    }
    case "source-free": {
      available = support.source_free;
      break;
    }
    case "churn-risk-mock": {
      available = support.churn_risk;
      break;
    }
    case "deal-review-mock": {
      available = support.deal_review;
      break;
    }
    default: {
      available = false;
    }
  }
  return available ? name : undefined;
}
function _M0FP45actql5actql20physical__operations7startup24compiled__platform__name(observed) {
  switch (observed) {
    case 1: {
      return _M0FP45actql5actql20physical__operations7startup24compiled__platform__nameN6constrS257;
    }
    case 2: {
      return _M0FP45actql5actql20physical__operations7startup24compiled__platform__nameN6constrS258;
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
            return _M0FP45actql5actql20physical__operations7startup27node__files__platform__nameN6constrS260;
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
function _M0FP45actql5actql20physical__operations7startup20abi__version__digits(text) {
  if (!((text.end - text.start | 0) === 0)) {
    const _p = _M0MPC16string10StringView4iter(text);
    let _tmp;
    while (true) {
      const _p$2 = _M0MPB4Iter4nextGcE(_p);
      if (_p$2 === -1) {
        _tmp = true;
        break;
      } else {
        const _p$3 = _p$2;
        const _p$4 = _p$3;
        if (_p$4 >= 48 && _p$4 <= 57) {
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
function _M0FP45actql5actql20physical__operations7startup12abi__version(text, ignore_patch) {
  const parts = _M0MPC16string6String5split(text, _M0FP45actql5actql20physical__operations7startup12abi__versionN6recordS266);
  _L: {
    const _bind = _M0MPB4Iter4nextGRPC16string10StringViewE(parts);
    if (_bind === undefined) {
      break _L;
    } else {
      const _Some = _bind;
      const _major = _Some;
      const _bind$2 = _M0MPB4Iter4nextGRPC16string10StringViewE(parts);
      if (_bind$2 === undefined) {
        break _L;
      } else {
        const _Some$2 = _bind$2;
        const _minor = _Some$2;
        if (!_M0FP45actql5actql20physical__operations7startup20abi__version__digits(_major) || !_M0FP45actql5actql20physical__operations7startup20abi__version__digits(_minor)) {
          return undefined;
        }
        if (ignore_patch) {
          return new _M0TP45actql5actql20physical__operations7startup10AbiVersion(_major, _minor, undefined);
        }
        const patch = _M0MPB4Iter4nextGRPC16string10StringViewE(parts);
        _L$2: {
          _L$3: {
            const _bind$3 = _M0MPB4Iter4nextGRPC16string10StringViewE(parts);
            if (_bind$3 === undefined) {
              if (patch === undefined) {
              } else {
                const _Some$3 = patch;
                const _value = _Some$3;
                if (!_M0FP45actql5actql20physical__operations7startup20abi__version__digits(_value)) {
                  break _L$3;
                }
              }
            } else {
              break _L$3;
            }
            break _L$2;
          }
          return undefined;
        }
        return new _M0TP45actql5actql20physical__operations7startup10AbiVersion(_major, _minor, patch);
      }
    }
  }
  return undefined;
}
function _M0FP45actql5actql20physical__operations7startup19valid__abi__version(text) {
  const _bind = _M0FP45actql5actql20physical__operations7startup12abi__version(text, false);
  return !(_bind === undefined);
}
function _M0FP45actql5actql20physical__operations7startup24launcher__platform__name(os, arch, glibc) {
  const _bind = _M0FP45actql5actql20physical__operations7startup27node__files__platform__name(os, arch);
  if (_bind === undefined) {
    return "";
  } else {
    const _Some = _bind;
    const _x = _Some;
    switch (_x) {
      case "darwin-arm64": {
        return _x;
      }
      case "linux-x64-gnu": {
        return _M0FP45actql5actql20physical__operations7startup19valid__abi__version(glibc) ? _x : "";
      }
      default: {
        return "";
      }
    }
  }
}
function _M0MP45actql5actql20physical__operations7startup10AbiVersion7numbers(self, decimal) {
  return new _M0TP45actql5actql20physical__operations7startup17AbiVersionNumbers(decimal(_M0MPC16string10StringView9to__owned(self.major)), decimal(_M0MPC16string10StringView9to__owned(self.minor)), _M0MPC16option6Option10unwrap__orGdE(_M0MPC16option6Option3mapGRPC16string10StringViewdE(self.patch, (part) => decimal(_M0MPC16string10StringView9to__owned(part))), 0));
}
function _M0FP45actql5actql20physical__operations7startup23abi__version__at__least(actual, required) {
  const major = actual.major - required.major;
  if (major !== 0) {
    return !(major < 0);
  }
  const minor = actual.minor - required.minor;
  if (minor !== 0) {
    return !(minor < 0);
  }
  return !(actual.patch - required.patch < 0);
}
function _M0FP45actql5actql20physical__operations7startup32first__unsupported__library__abi(actual, library_count, required_at, decimal) {
  const observed = _M0MPC16option6Option3mapGRP45actql5actql20physical__operations7startup10AbiVersionRP45actql5actql20physical__operations7startup17AbiVersionNumbersE(_M0FP45actql5actql20physical__operations7startup12abi__version(actual, false), (version) => _M0MP45actql5actql20physical__operations7startup10AbiVersion7numbers(version, decimal));
  let _tmp = 0;
  while (true) {
    const index = _tmp;
    if (index < library_count) {
      const required = _M0FP45actql5actql20physical__operations7startup12abi__version(required_at(index), false);
      let _tmp$2;
      if (observed === undefined) {
        _tmp$2 = false;
      } else {
        const _Some = observed;
        const _current = _Some;
        if (required === undefined) {
          _tmp$2 = false;
        } else {
          const _Some$2 = required;
          const _minimum = _Some$2;
          _tmp$2 = _M0FP45actql5actql20physical__operations7startup23abi__version__at__least(_current, _M0MP45actql5actql20physical__operations7startup10AbiVersion7numbers(_minimum, decimal));
        }
      }
      if (!_tmp$2) {
        return index;
      }
      _tmp = index + 1 | 0;
      continue;
    } else {
      break;
    }
  }
  return -1;
}
function _M0FP45actql5actql20physical__operations7startup37installed__executable__abi__available(platform, actual, required, decimal) {
  if (platform === "darwin-arm64") {
    return _M0FP45actql5actql20physical__operations7startup32first__unsupported__library__abi(actual, 1, (_discard_) => required, decimal) === -1;
  }
  if (platform === "linux-x64-gnu") {
    const _bind = _M0FP45actql5actql20physical__operations7startup12abi__version(actual, true);
    if (_bind === undefined) {
      return false;
    } else {
      const _Some = _bind;
      const _observed = _Some;
      const _bind$2 = _M0FP45actql5actql20physical__operations7startup12abi__version(required, false);
      if (_bind$2 === undefined) {
        return false;
      } else {
        const _Some$2 = _bind$2;
        const _minimum = _Some$2;
        const _bind$3 = _minimum.patch;
        if (_bind$3 === undefined) {
          const major = decimal(_M0MPC16string10StringView9to__owned(_observed.major));
          const minimum_major = decimal(_M0MPC16string10StringView9to__owned(_minimum.major));
          return !(major < minimum_major || major === minimum_major && decimal(_M0MPC16string10StringView9to__owned(_observed.minor)) < decimal(_M0MPC16string10StringView9to__owned(_minimum.minor)));
        } else {
          return false;
        }
      }
    }
  } else {
    return false;
  }
}
function _M0FP55actql5actql20physical__operations7startup16launcher__export38native__project__init__named__template(value) {
  return _M0FP45actql5actql20physical__operations7startup30project__init__named__template(_M0FP55actql5actql20physical__operations7startup16launcher__export14observed__text(value));
}
function _M0FP55actql5actql20physical__operations7startup16launcher__export36native__project__init__support__wire(explicit_host_default, default_template, source_free, churn_risk, deal_review) {
  if (!_M0FP55actql5actql20physical__operations7startup16launcher__export14observed__bool(default_template) || (!_M0FP55actql5actql20physical__operations7startup16launcher__export14observed__bool(source_free) || (!_M0FP55actql5actql20physical__operations7startup16launcher__export14observed__bool(churn_risk) || !_M0FP55actql5actql20physical__operations7startup16launcher__export14observed__bool(deal_review)))) {
    return "";
  }
  return _M0MPC16option6Option10unwrap__orGsE(_M0FP45actql5actql20physical__operations7startup28project__init__support__wire(new _M0TP45actql5actql20physical__operations7startup18ProjectInitSupport(_M0FP55actql5actql20physical__operations7startup16launcher__export14observed__text(explicit_host_default), _M0FP55actql5actql20physical__operations7startup16launcher__export11true__value(default_template), _M0FP55actql5actql20physical__operations7startup16launcher__export11true__value(source_free), _M0FP55actql5actql20physical__operations7startup16launcher__export11true__value(churn_risk), _M0FP55actql5actql20physical__operations7startup16launcher__export11true__value(deal_review))), "");
}
function _M0FP55actql5actql20physical__operations7startup16launcher__export39native__select__project__init__template(requested, explicit_host, explicit_host_default, default_template, source_free, churn_risk, deal_review) {
  return _M0FP45actql5actql20physical__operations7startup31select__project__init__template(new _M0TP45actql5actql20physical__operations7startup18ProjectInitSupport(explicit_host_default, default_template, source_free, churn_risk, deal_review), requested, explicit_host);
}
function _M0FP55actql5actql20physical__operations7startup16launcher__export26native__launcher__platform(os, arch, glibc) {
  return _M0FP45actql5actql20physical__operations7startup24launcher__platform__name(os, arch, _M0FP55actql5actql20physical__operations7startup16launcher__export14observed__text(glibc));
}
function _M0FP55actql5actql20physical__operations7startup16launcher__export25native__library__abi__key(platform) {
  return platform === "darwin-arm64" ? "minimumMacOS" : "minimumGlibc";
}
function _M0FP55actql5actql20physical__operations7startup16launcher__export27valid__native__abi__version(version) {
  return _M0FP45actql5actql20physical__operations7startup19valid__abi__version(_M0FP55actql5actql20physical__operations7startup16launcher__export14observed__text(version));
}
function _M0FP55actql5actql20physical__operations7startup16launcher__export40first__unsupported__native__library__abi(actual, library_count, required_at) {
  return _M0FP45actql5actql20physical__operations7startup32first__unsupported__library__abi(_M0FP55actql5actql20physical__operations7startup16launcher__export14observed__text(actual), library_count, (index) => _M0FP55actql5actql20physical__operations7startup16launcher__export14observed__text(required_at(index)), _M0FP55actql5actql20physical__operations7startup16launcher__export17observed__decimal);
}
function _M0FP55actql5actql20physical__operations7startup16launcher__export34native__executable__abi__available(platform, actual, required) {
  return _M0FP45actql5actql20physical__operations7startup37installed__executable__abi__available(platform, _M0FP55actql5actql20physical__operations7startup16launcher__export14observed__text(actual), _M0FP55actql5actql20physical__operations7startup16launcher__export14observed__text(required), _M0FP55actql5actql20physical__operations7startup16launcher__export17observed__decimal);
}
function _M0FP55actql5actql20physical__operations7startup16launcher__export36native__runtime__http__library__name(platform, model) {
  return _M0FP45actql5actql20physical__operations7startup28runtime__http__library__name(platform, model);
}
function _M0FP55actql5actql20physical__operations7startup16launcher__export35native__runtime__system__dependency(platform, name, http) {
  return _M0FP45actql5actql20physical__operations7startup27runtime__system__dependency(platform, name, http);
}
export { _M0FP55actql5actql20physical__operations7startup16launcher__export38native__project__init__named__template as nativeProjectInitNamedTemplate, _M0FP55actql5actql20physical__operations7startup16launcher__export36native__project__init__support__wire as nativeProjectInitSupportWire, _M0FP55actql5actql20physical__operations7startup16launcher__export39native__select__project__init__template as nativeSelectProjectInitTemplate, _M0FP55actql5actql20physical__operations7startup16launcher__export26native__launcher__platform as nativeLauncherPlatform, _M0FP55actql5actql20physical__operations7startup16launcher__export25native__library__abi__key as nativeLibraryAbiKey, _M0FP55actql5actql20physical__operations7startup16launcher__export27valid__native__abi__version as validNativeAbiVersion, _M0FP55actql5actql20physical__operations7startup16launcher__export40first__unsupported__native__library__abi as firstUnsupportedNativeLibraryAbi, _M0FP55actql5actql20physical__operations7startup16launcher__export34native__executable__abi__available as nativeExecutableAbiAvailable, _M0FP55actql5actql20physical__operations7startup16launcher__export36native__runtime__http__library__name as nativeRuntimeHttpLibraryName, _M0FP55actql5actql20physical__operations7startup16launcher__export35native__runtime__system__dependency as nativeRuntimeSystemDependency }
