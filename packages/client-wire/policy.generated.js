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
var _M0FPB12random__seed = () => {
  const cryptoObj = globalThis.crypto;
  if (cryptoObj != null && typeof cryptoObj.getRandomValues === "function") {
    try {
      const array = new Uint32Array(1);
      cryptoObj.getRandomValues(array);
      return array[0] | 0; // Convert to signed 32
    } catch (_) {
      // The host refuses Web Crypto here, e.g. Workers at module load
    }
  }
  return Math.floor(Math.random() * 0x100000000) | 0; // Fallback to Math.random
};
function _M0TPB6Hasher(param0) {
  this.acc = param0;
}
function _M0TPC16string10StringView(param0, param1, param2) {
  this.str = param0;
  this.start = param1;
  this.end = param2;
}
var _M0FPB19int__to__string__js = (x, radix) => {
  return x.toString(radix);
};
function _M0TPB4IterGRP45actql5actql20client__wire__policy6export9WireValueE(param0, param1) {
  this.f = param0;
  this.size_hint = param1;
}
function _M0TPB4IterGsE(param0, param1) {
  this.f = param0;
  this.size_hint = param1;
}
function _M0TPB8MutLocalGiE(param0) {
  this.val = param0;
}
function _M0DTPC16option6OptionGRP45actql5actql20client__wire__policy6export9WireValueE4None() {}
_M0DTPC16option6OptionGRP45actql5actql20client__wire__policy6export9WireValueE4None.prototype.$tag = 0;
var _M0DTPC16option6OptionGRP45actql5actql20client__wire__policy6export9WireValueE4None__ = new _M0DTPC16option6OptionGRP45actql5actql20client__wire__policy6export9WireValueE4None();
function _M0DTPC16option6OptionGRP45actql5actql20client__wire__policy6export9WireValueE4Some(param0) {
  this._0 = param0;
}
_M0DTPC16option6OptionGRP45actql5actql20client__wire__policy6export9WireValueE4Some.prototype.$tag = 1;
function _M0TPB9ArrayViewGRP45actql5actql20client__wire__policy6export9WireValueE(param0, param1, param2) {
  this.buf = param0;
  this.start = param1;
  this.end = param2;
}
function _M0TPB9ArrayViewGsE(param0, param1, param2) {
  this.buf = param0;
  this.start = param1;
  this.end = param2;
}
function $make_array_len_and_init(a, b) {
  const arr = new Array(a);
  arr.fill(b);
  return arr;
}
function _M0TPB3MapGRP45actql5actql20client__wire__policy6export13OwnerIdentityRP45actql5actql20client__wire__policy6export9WireValueE(param0, param1, param2, param3, param4, param5, param6) {
  this.entries = param0;
  this.size = param1;
  this.capacity = param2;
  this.capacity_mask = param3;
  this.grow_at = param4;
  this.head = param5;
  this.tail = param6;
}
function _M0TPB5EntryGRP45actql5actql20client__wire__policy6export13OwnerIdentityRP45actql5actql20client__wire__policy6export9WireValueE(param0, param1, param2, param3, param4, param5) {
  this.prev = param0;
  this.next = param1;
  this.psl = param2;
  this.hash = param3;
  this.key = param4;
  this.value = param5;
}
var $reinterpret_view = new DataView(new ArrayBuffer(8));
function $f64_reinterpret_i64(a) {
  $reinterpret_view.setFloat64(0, a, false);
  return BigInt.asUintN(64, $reinterpret_view.getBigUint64(0, false));
}
function _M0TPC13set3SetGdE(param0, param1, param2, param3, param4, param5, param6) {
  this.entries = param0;
  this.size = param1;
  this.capacity = param2;
  this.capacity_mask = param3;
  this.grow_at = param4;
  this.head = param5;
  this.tail = param6;
}
function _M0TPC13set3SetGRP45actql5actql20client__wire__policy6export13OwnerIdentityE(param0, param1, param2, param3, param4, param5, param6) {
  this.entries = param0;
  this.size = param1;
  this.capacity = param2;
  this.capacity_mask = param3;
  this.grow_at = param4;
  this.head = param5;
  this.tail = param6;
}
function _M0TPC13set5EntryGdE(param0, param1, param2, param3, param4) {
  this.prev = param0;
  this.next = param1;
  this.psl = param2;
  this.hash = param3;
  this.key = param4;
}
function _M0TPC13set5EntryGRP45actql5actql20client__wire__policy6export13OwnerIdentityE(param0, param1, param2, param3, param4) {
  this.prev = param0;
  this.next = param1;
  this.psl = param2;
  this.hash = param3;
  this.key = param4;
}
var _M0FP45actql5actql20client__wire__policy6export20nullable__wire__text = (input, check) => input === null || (typeof input === 'string' && check(input));
var _M0FP45actql5actql20client__wire__policy6export22nullable__wire__number = (input, check) => input === null || (typeof input === 'number' && check(input));
var _M0FP45actql5actql20client__wire__policy6export11wire__array = value => value;
var _M0FP45actql5actql20client__wire__policy6export15wire__is__array = value => Array.isArray(value);
var _M0FP45actql5actql20client__wire__policy6export12wire__string = value => typeof value === 'string' ? value : '';
var _M0FP45actql5actql20client__wire__policy6export14wire__is__text = value => typeof value === 'string';
var _M0FP45actql5actql20client__wire__policy6export12wire__number = value => typeof value === 'number' ? value : NaN;
var _M0FP45actql5actql20client__wire__policy6export10wire__null = value => value === null;
var _M0FP45actql5actql20client__wire__policy6export9wire__has = (value, field) => Object.hasOwn(value, field);
var _M0FP45actql5actql20client__wire__policy6export18wire__object__keys = value => value !== null && typeof value === 'object' && !Array.isArray(value) ? Object.keys(value) : [];
var _M0FP45actql5actql20client__wire__policy6export11wire__field = (value, key) => value[key];
function _M0TP45actql5actql20client__wire__policy6export13OwnerIdentity(param0, param1, param2) {
  this.kind = param0;
  this.scope = param1;
  this.stream = param2;
}
var _M0FP45actql5actql20client__wire__policy6export20owner__limit__object = (maxEntries, maxWireBytes) => Object.freeze({maxEntries, maxWireBytes});
var _M0FP45actql5actql20client__wire__policy6export24owner__request__defaults = (cursors, maxEntries, maxWireBytes) => ({cursors, maxEntries, maxWireBytes});
var _M0FP45actql5actql20client__wire__policy6export19wire__number__value = value => value;
var _M0FP45actql5actql20client__wire__policy6export20owner__source__array = values => values;
var _M0FP45actql5actql20client__wire__policy6export15wire__undefined = value => value === undefined;
function _M0TPB9ArrayViewGRP45actql5actql20client__wire__policy6export13OwnerIdentityE(param0, param1, param2) {
  this.buf = param0;
  this.start = param1;
  this.end = param2;
}
var _M0FP45actql5actql20client__wire__policy6export20wire__run__reference = (value, read) => read(value.namespaceId, value.authorityScopeCid, value.runDefinitionCid);
function _M0TP35actql5actql20client__wire__policy17RunReferenceFacts(param0, param1, param2) {
  this.namespace_id = param0;
  this.authority_scope_cid = param1;
  this.run_definition_cid = param2;
}
var _M0FP45actql5actql20client__wire__policy6export11wire__equal = (left, right) => left === right;
function _M0DTPC16option6OptionGdE4None() {}
_M0DTPC16option6OptionGdE4None.prototype.$tag = 0;
var _M0DTPC16option6OptionGdE4None__ = new _M0DTPC16option6OptionGdE4None();
function _M0DTPC16option6OptionGdE4Some(param0) {
  this._0 = param0;
}
_M0DTPC16option6OptionGdE4Some.prototype.$tag = 1;
function _M0TPB9ArrayViewGdE(param0, param1, param2) {
  this.buf = param0;
  this.start = param1;
  this.end = param2;
}
function _M0TPB9ArrayViewGURP45actql5actql20client__wire__policy6export13OwnerIdentityRP45actql5actql20client__wire__policy6export9WireValueEE(param0, param1, param2) {
  this.buf = param0;
  this.start = param1;
  this.end = param2;
}
var _M0FP45actql5actql20client__wire__policy6export21make__snapshot__check = (ref, owner, snapshot, expected) => ({expected, claim: {version: 'actql-owner-snapshot/0.1', ref, owner, snapshot}});
function _M0TPB5ArrayGRP45actql5actql20client__wire__policy6export9WireValueE(param0, param1) {
  this.buf = param0;
  this.len = param1;
}
var _M0FP45actql5actql20client__wire__policy6export14wire__function = value => typeof value === 'function';
var _M0FP45actql5actql20client__wire__policy6export12named__value = kind => ({kind});
var _M0FP45actql5actql20client__wire__policy6export10wire__true = value => value === true;
var _M0FP45actql5actql20client__wire__policy6export20snapshot__projection = (snapshot, snapshotProblem) => ({snapshot, snapshotProblem});
var _M0FP45actql5actql20client__wire__policy6export19missing__attachment = () => undefined;
function _M0TPB5ArrayGsE(param0, param1) {
  this.buf = param0;
  this.len = param1;
}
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
var _M0FP45actql5actql20client__wire__policy6export21optional__wire__field = (value, key) => value?.[key];
var _M0FP45actql5actql20client__wire__policy6export9wire__set = (value, key, data) => {value[key] = data};
var _M0FP45actql5actql20client__wire__policy6export12wire__delete = (value, key) => {delete value[key]};
var _M0FP45actql5actql20client__wire__policy6export21observed__owner__view = ownerRef => ({owner:ownerRef.kind, ownerRef, kind:'observed'});
var _M0FP45actql5actql20client__wire__policy6export23observed__owner__vector = owner => ({owner});
var _M0FP45actql5actql20client__wire__policy6export23observed__owner__record = (view, vector) => ({view, vector});
var _M0FP45actql5actql20client__wire__policy6export25unmatched__owner__cursors = indices => indices.map(index => ({index, kind:'unavailable'}));
var _M0FP45actql5actql20client__wire__policy6export10wire__text = (value, read, invalid) => typeof value === 'string' ? read(value) : invalid();
var _M0FP45actql5actql20client__wire__policy6export20rejected__attachment = kind => ({kind});
var _M0FP45actql5actql20client__wire__policy6export20accepted__attachment = admission => ({kind: 'admitted', admission});
var _M0FP092moonbitlang_2fcore_2fbuiltin_2fStringBuilder_24as_24_40moonbitlang_2fcore_2fbuiltin_2eLogger = { method_0: _M0IPB13StringBuilderPB6Logger13write__string, method_1: _M0IP016_24default__implPB6Logger16write__substringGRPB13StringBuilderE, method_2: _M0IPB13StringBuilderPB6Logger11write__view, method_3: _M0IPB13StringBuilderPB6Logger11write__char, method_4: _M0IP016_24default__implPB6Logger28write__string__interpolationGRPB13StringBuilderE, method_5: _M0IP016_24default__implPB6Logger5writeGRPB13StringBuilderE };
var _M0MPB4Iter4nextN6constrS149GRP45actql5actql20client__wire__policy6export9WireValueE = 0;
var _M0MPB4Iter4nextN6constrS150GRP45actql5actql20client__wire__policy6export9WireValueE = 0;
var _M0MPB4Iter4nextN6constrS157GsE = 0;
var _M0MPB4Iter4nextN6constrS158GsE = 0;
var _M0MPB4Iter4IterN6constrS167GRP45actql5actql20client__wire__policy6export9WireValueE = 0;
var _M0MPB4Iter4IterN6constrS173GsE = 0;
var _M0FPB4seed = _M0FPB12random__seed();
function _M0FPB13consume4__acc(acc, input) {
  const _p = (acc >>> 0) + ((Math.imul(input, -1028477379) | 0) >>> 0) | 0;
  return Math.imul(_p << 17 | (_p >>> 15 | 0), 668265263) | 0;
}
function _M0MPB6Hasher8consume4(self, input) {
  self.acc = _M0FPB13consume4__acc(self.acc, input);
}
function _M0MPB6Hasher13combine__uint(self, value) {
  self.acc = (self.acc >>> 0) + (4 >>> 0) | 0;
  _M0MPB6Hasher8consume4(self, value);
}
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
function _M0MPB18UninitializedArray12unsafe__blitGRP45actql5actql20client__wire__policy6export9WireValueE(dst, dst_offset, src, src_offset, len) {
  _M0MPC15array10FixedArray12unsafe__blitGRPB17UnsafeMaybeUninitGRP45actql5actql20client__wire__policy6export9WireValueEE(dst, dst_offset, src, src_offset, len);
}
function _M0MPB18UninitializedArray12unsafe__blitGiE(dst, dst_offset, src, src_offset, len) {
  _M0MPC15array10FixedArray12unsafe__blitGRPB17UnsafeMaybeUninitGiEE(dst, dst_offset, src, src_offset, len);
}
function _M0MPB18UninitializedArray12unsafe__blitGsE(dst, dst_offset, src, src_offset, len) {
  _M0MPC15array10FixedArray12unsafe__blitGRPB17UnsafeMaybeUninitGsEE(dst, dst_offset, src, src_offset, len);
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
function _M0MPB18UninitializedArray23unsafe__make__and__blitGsE(src, allocate_len, src_offset, dst_offset, blit_len) {
  const dst = new Array(allocate_len);
  _M0MPB18UninitializedArray12unsafe__blitGsE(dst, dst_offset, src, src_offset, blit_len);
  return dst;
}
function _M0MPB13StringBuilder13write__objectGiE(self, obj) {
  _M0IP016_24default__implPB4Show6outputGiE(obj, { self: self, method_table: _M0FP092moonbitlang_2fcore_2fbuiltin_2fStringBuilder_24as_24_40moonbitlang_2fcore_2fbuiltin_2eLogger });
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
function _M0MPB18UninitializedArray23make__and__blit_2einnerGsE(src, allocate_len, len, src_offset, dst_offset) {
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
    return _M0MPB18UninitializedArray23unsafe__make__and__blitGsE(src, allocate_len, src_offset, dst_offset, len);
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
function _M0MPB6Hasher7combineGdE(self, value) {
  _M0IPC16double6DoublePB4Hash13hash__combine(value, self);
}
function _M0MPB6Hasher7combineGRP45actql5actql20client__wire__policy6export13OwnerIdentityE(self, value) {
  _M0IP45actql5actql20client__wire__policy6export13OwnerIdentityPB4Hash13hash__combine(value, self);
}
function _M0IP016_24default__implPB2Eq10not__equalGRP35actql5actql20client__wire__policy17RunReferenceFactsE(x, y) {
  return !(x.namespace_id === y.namespace_id && x.authority_scope_cid === y.authority_scope_cid && x.run_definition_cid === y.run_definition_cid);
}
function _M0MPB6Hasher14Hasher_2einner(seed) {
  return new _M0TPB6Hasher((seed >>> 0) + (374761393 >>> 0) | 0);
}
function _M0MPB6Hasher6Hasher(seed$46$opt) {
  let seed;
  if (seed$46$opt === undefined) {
    seed = _M0FPB4seed;
  } else {
    const _Some = seed$46$opt;
    seed = _Some;
  }
  return _M0MPB6Hasher14Hasher_2einner(seed);
}
function _M0FPB14avalanche__acc(acc) {
  let acc$2 = acc;
  acc$2 = acc$2 ^ (acc$2 >>> 15 | 0);
  acc$2 = Math.imul(acc$2, -2048144777) | 0;
  acc$2 = acc$2 ^ (acc$2 >>> 13 | 0);
  acc$2 = Math.imul(acc$2, -1028477379) | 0;
  acc$2 = acc$2 ^ (acc$2 >>> 16 | 0);
  return acc$2;
}
function _M0FPB13finalize__acc(acc) {
  return _M0FPB14avalanche__acc(acc);
}
function _M0MPB6Hasher8finalize(self) {
  return _M0FPB13finalize__acc(self.acc);
}
function _M0IP016_24default__implPB4Hash4hashGdE(self) {
  const h = _M0MPB6Hasher6Hasher(undefined);
  _M0MPB6Hasher7combineGdE(h, self);
  return _M0MPB6Hasher8finalize(h);
}
function _M0IP016_24default__implPB4Hash4hashGRP45actql5actql20client__wire__policy6export13OwnerIdentityE(self) {
  const h = _M0MPB6Hasher6Hasher(undefined);
  _M0MPB6Hasher7combineGRP45actql5actql20client__wire__policy6export13OwnerIdentityE(h, self);
  return _M0MPB6Hasher8finalize(h);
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
function _M0MPB4Iter4nextGRP45actql5actql20client__wire__policy6export9WireValueE(self) {
  const _func = self.f;
  const result = _func();
  const _bind = self.size_hint;
  if (result.$tag === 1) {
    if (_bind === undefined) {
    } else {
      const _Some = _bind;
      const _n = _Some;
      self.size_hint = _n > 0 ? _n - 1 | 0 : _M0MPB4Iter4nextN6constrS149GRP45actql5actql20client__wire__policy6export9WireValueE;
    }
  } else {
    self.size_hint = _M0MPB4Iter4nextN6constrS150GRP45actql5actql20client__wire__policy6export9WireValueE;
  }
  return result;
}
function _M0MPB4Iter4nextGsE(self) {
  const _func = self.f;
  const result = _func();
  const _bind = self.size_hint;
  if (result === undefined) {
    self.size_hint = _M0MPB4Iter4nextN6constrS158GsE;
  } else {
    if (_bind === undefined) {
    } else {
      const _Some = _bind;
      const _n = _Some;
      self.size_hint = _n > 0 ? _n - 1 | 0 : _M0MPB4Iter4nextN6constrS157GsE;
    }
  }
  return result;
}
function _M0MPC13int3Int18to__string_2einner(self, radix) {
  return _M0FPB19int__to__string__js(self, radix);
}
function _M0MPB4Iter4IterGRP45actql5actql20client__wire__policy6export9WireValueE(f, size_hint) {
  let size_hint$2;
  if (size_hint === undefined) {
    size_hint$2 = undefined;
  } else {
    const _Some = size_hint;
    const _n = _Some;
    size_hint$2 = _n > 0 ? _n : _M0MPB4Iter4IterN6constrS167GRP45actql5actql20client__wire__policy6export9WireValueE;
  }
  return new _M0TPB4IterGRP45actql5actql20client__wire__policy6export9WireValueE(f, size_hint$2);
}
function _M0MPB4Iter4IterGsE(f, size_hint) {
  let size_hint$2;
  if (size_hint === undefined) {
    size_hint$2 = undefined;
  } else {
    const _Some = size_hint;
    const _n = _Some;
    size_hint$2 = _n > 0 ? _n : _M0MPB4Iter4IterN6constrS173GsE;
  }
  return new _M0TPB4IterGsE(f, size_hint$2);
}
function _M0MPC16string10StringView9to__owned(self) {
  return self.str.substring(self.start, self.end);
}
function _M0IPB13StringBuilderPB6Logger11write__view(self, str) {
  self.val = `${self.val}${_M0MPC16string10StringView9to__owned(str)}`;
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
function _M0MPC15array5Array8capacityGRP45actql5actql20client__wire__policy6export9WireValueE(self) {
  return self.buf.length;
}
function _M0MPC15array5Array8capacityGiE(self) {
  return self.buf.length;
}
function _M0MPC15array5Array8capacityGsE(self) {
  return self.buf.length;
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
function _M0MPC15array5Array14resize__bufferGsE(self, new_capacity) {
  const old_buf = self.buf;
  self.buf = [];
  const len = self.len;
  const copy_len = len < new_capacity ? len : new_capacity;
  const new_buf = _M0MPB18UninitializedArray23make__and__blit_2einnerGsE(old_buf, new_capacity, copy_len, 0, 0);
  self.buf = new_buf;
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
function _M0MPC15array5Array7reallocGsE(self, required) {
  const old_cap = _M0MPC15array5Array8capacityGsE(self);
  const new_cap = _M0FPB23array__growth__capacity(old_cap, self.len, required);
  _M0MPC15array5Array14resize__bufferGsE(self, new_cap);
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
function _M0MPC15array5Array4pushGsE(self, value) {
  if (self.len === self.buf.length) {
    _M0MPC15array5Array7reallocGsE(self, self.len + 1 | 0);
  }
  const length = self.len;
  self.buf[length] = value;
  self.len = length + 1 | 0;
}
function _M0IPC13int3IntPB4Show10to__string(self) {
  return _M0MPC13int3Int18to__string_2einner(self, 10);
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
function _M0MPC15array9ArrayView4iterGsE(self) {
  const i = new _M0TPB8MutLocalGiE(0);
  const len = self.end - self.start | 0;
  return _M0MPB4Iter4IterGsE(() => {
    if (i.val < len) {
      const elem = self.buf[self.start + i.val | 0];
      i.val = i.val + 1 | 0;
      return elem;
    } else {
      return undefined;
    }
  }, len);
}
function _M0MPC15array10FixedArray4iterGRP45actql5actql20client__wire__policy6export9WireValueE(self) {
  return _M0MPC15array9ArrayView4iterGRP45actql5actql20client__wire__policy6export9WireValueE(new _M0TPB9ArrayViewGRP45actql5actql20client__wire__policy6export9WireValueE(self, 0, self.length));
}
function _M0MPC15array10FixedArray4iterGsE(self) {
  return _M0MPC15array9ArrayView4iterGsE(new _M0TPB9ArrayViewGsE(self, 0, self.length));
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
function _M0FPB21calc__grow__threshold(capacity) {
  return (Math.imul(capacity / 16 | 0, 13) | 0) + ((Math.imul(capacity % 16 | 0, 13) | 0) / 16 | 0) | 0;
}
function _M0MPC13int3Int20next__power__of__two(self) {
  if (self >= 0) {
    if (self <= 1) {
      return 1;
    }
    if (self > 1073741824) {
      return 1073741824;
    }
    return (2147483647 >> (Math.clz32(self - 1 | 0) - 1 | 0)) + 1 | 0;
  } else {
    return $panic();
  }
}
function _M0FPB8new__mapGRP45actql5actql20client__wire__policy6export13OwnerIdentityRP45actql5actql20client__wire__policy6export9WireValueE(capacity) {
  const capacity$2 = _M0MPC13int3Int20next__power__of__two(capacity);
  const _bind = capacity$2 - 1 | 0;
  const _bind$2 = _M0FPB21calc__grow__threshold(capacity$2);
  const _bind$3 = $make_array_len_and_init(capacity$2, undefined);
  const _bind$4 = undefined;
  return new _M0TPB3MapGRP45actql5actql20client__wire__policy6export13OwnerIdentityRP45actql5actql20client__wire__policy6export9WireValueE(_bind$3, 0, capacity$2, _bind, _bind$2, _bind$4, -1);
}
function _M0FPB21capacity__for__length(length) {
  if (length <= _M0FPB21calc__grow__threshold(1073741824)) {
    let capacity = _M0MPC13int3Int20next__power__of__two(length);
    if (length > _M0FPB21calc__grow__threshold(capacity)) {
      capacity = Math.imul(capacity, 2) | 0;
    }
    return capacity;
  } else {
    return $panic("Map capacity overflow");
  }
}
function _M0MPB3Map20add__entry__to__tailGRP45actql5actql20client__wire__policy6export13OwnerIdentityRP45actql5actql20client__wire__policy6export9WireValueE(self, idx, entry) {
  const _bind = self.tail;
  if (_bind === -1) {
    self.head = entry;
  } else {
    const _tmp = self.entries;
    const _p = _bind >>> 0 < _tmp.length ? _tmp[_bind] : $oob();
    let _tmp$2;
    if (_p === undefined) {
      _tmp$2 = $panic();
    } else {
      const _p$2 = _p;
      _tmp$2 = _p$2;
    }
    _tmp$2.next = entry;
  }
  self.tail = idx;
  self.entries[idx] = entry;
  self.size = self.size + 1 | 0;
}
function _M0MPB3Map10set__entryGRP45actql5actql20client__wire__policy6export13OwnerIdentityRP45actql5actql20client__wire__policy6export9WireValueE(self, entry, new_idx) {
  const _bind = entry.next;
  if (_bind === undefined) {
    self.tail = new_idx;
  } else {
    const _Some = _bind;
    const _next = _Some;
    _next.prev = new_idx;
  }
  self.entries[new_idx] = entry;
}
function _M0MPB3Map10push__awayGRP45actql5actql20client__wire__policy6export13OwnerIdentityRP45actql5actql20client__wire__policy6export9WireValueE(self, idx, entry) {
  let _tmp = entry.psl + 1 | 0;
  let _tmp$2 = idx + 1 & self.capacity_mask;
  let _tmp$3 = entry;
  while (true) {
    const psl = _tmp;
    const idx$2 = _tmp$2;
    const entry$2 = _tmp$3;
    const _bind = self.entries[idx$2];
    if (_bind === undefined) {
      entry$2.psl = psl;
      _M0MPB3Map10set__entryGRP45actql5actql20client__wire__policy6export13OwnerIdentityRP45actql5actql20client__wire__policy6export9WireValueE(self, entry$2, idx$2);
      return;
    } else {
      const _Some = _bind;
      const _curr_entry = _Some;
      if (psl > _curr_entry.psl) {
        entry$2.psl = psl;
        _M0MPB3Map10set__entryGRP45actql5actql20client__wire__policy6export13OwnerIdentityRP45actql5actql20client__wire__policy6export9WireValueE(self, entry$2, idx$2);
        _tmp = _curr_entry.psl + 1 | 0;
        _tmp$2 = idx$2 + 1 & self.capacity_mask;
        _tmp$3 = _curr_entry;
        continue;
      } else {
        _tmp = psl + 1 | 0;
        _tmp$2 = idx$2 + 1 & self.capacity_mask;
        continue;
      }
    }
  }
}
function _M0MPB3Map20rehash__place__entryGRP45actql5actql20client__wire__policy6export13OwnerIdentityRP45actql5actql20client__wire__policy6export9WireValueE(self, outer) {
  const hash = outer.hash;
  let _tmp = 0;
  let _tmp$2 = hash & self.capacity_mask;
  while (true) {
    const psl = _tmp;
    const idx = _tmp$2;
    const _bind = self.entries[idx];
    if (_bind === undefined) {
      outer.psl = psl;
      outer.prev = self.tail;
      _M0MPB3Map20add__entry__to__tailGRP45actql5actql20client__wire__policy6export13OwnerIdentityRP45actql5actql20client__wire__policy6export9WireValueE(self, idx, outer);
      return undefined;
    } else {
      const _Some = _bind;
      const _curr = _Some;
      if (psl > _curr.psl) {
        _M0MPB3Map10push__awayGRP45actql5actql20client__wire__policy6export13OwnerIdentityRP45actql5actql20client__wire__policy6export9WireValueE(self, idx, _curr);
        outer.psl = psl;
        outer.prev = self.tail;
        _M0MPB3Map20add__entry__to__tailGRP45actql5actql20client__wire__policy6export13OwnerIdentityRP45actql5actql20client__wire__policy6export9WireValueE(self, idx, outer);
        return undefined;
      } else {
        _tmp = psl + 1 | 0;
        _tmp$2 = idx + 1 & self.capacity_mask;
        continue;
      }
    }
  }
}
function _M0MPB3Map4growGRP45actql5actql20client__wire__policy6export13OwnerIdentityRP45actql5actql20client__wire__policy6export9WireValueE(self) {
  const old_head = self.head;
  const new_capacity = self.capacity << 1;
  self.entries = $make_array_len_and_init(new_capacity, undefined);
  self.capacity = new_capacity;
  self.capacity_mask = new_capacity - 1 | 0;
  self.grow_at = _M0FPB21calc__grow__threshold(self.capacity);
  self.size = 0;
  self.head = undefined;
  self.tail = -1;
  let _tmp = old_head;
  while (true) {
    const x = _tmp;
    if (x === undefined) {
      return;
    } else {
      const _Some = x;
      const _e = _Some;
      const next_in_chain = _e.next;
      _e.next = undefined;
      _M0MPB3Map20rehash__place__entryGRP45actql5actql20client__wire__policy6export13OwnerIdentityRP45actql5actql20client__wire__policy6export9WireValueE(self, _e);
      _tmp = next_in_chain;
      continue;
    }
  }
}
function _M0MPB3Map15set__with__hashGRP45actql5actql20client__wire__policy6export13OwnerIdentityRP45actql5actql20client__wire__policy6export9WireValueE(self, key, value, hash) {
  let _tmp = 0;
  let _tmp$2 = hash & self.capacity_mask;
  while (true) {
    const psl = _tmp;
    const idx = _tmp$2;
    const _bind = self.entries[idx];
    if (_bind === undefined) {
      if (self.size >= self.grow_at) {
        _M0MPB3Map4growGRP45actql5actql20client__wire__policy6export13OwnerIdentityRP45actql5actql20client__wire__policy6export9WireValueE(self);
        _tmp = 0;
        _tmp$2 = hash & self.capacity_mask;
        continue;
      }
      const _bind$2 = self.tail;
      const _bind$3 = undefined;
      const entry = new _M0TPB5EntryGRP45actql5actql20client__wire__policy6export13OwnerIdentityRP45actql5actql20client__wire__policy6export9WireValueE(_bind$2, _bind$3, psl, hash, key, value);
      _M0MPB3Map20add__entry__to__tailGRP45actql5actql20client__wire__policy6export13OwnerIdentityRP45actql5actql20client__wire__policy6export9WireValueE(self, idx, entry);
      return undefined;
    } else {
      const _Some = _bind;
      const _curr_entry = _Some;
      let _tmp$3;
      if (_curr_entry.hash === hash) {
        const _p = _curr_entry.key;
        _tmp$3 = _p.kind === key.kind && _p.scope === key.scope && _p.stream === key.stream;
      } else {
        _tmp$3 = false;
      }
      if (_tmp$3) {
        _curr_entry.value = value;
        return undefined;
      }
      if (psl > _curr_entry.psl) {
        if (self.size >= self.grow_at) {
          _M0MPB3Map4growGRP45actql5actql20client__wire__policy6export13OwnerIdentityRP45actql5actql20client__wire__policy6export9WireValueE(self);
          _tmp = 0;
          _tmp$2 = hash & self.capacity_mask;
          continue;
        }
        _M0MPB3Map10push__awayGRP45actql5actql20client__wire__policy6export13OwnerIdentityRP45actql5actql20client__wire__policy6export9WireValueE(self, idx, _curr_entry);
        const _bind$2 = self.tail;
        const _bind$3 = undefined;
        const entry = new _M0TPB5EntryGRP45actql5actql20client__wire__policy6export13OwnerIdentityRP45actql5actql20client__wire__policy6export9WireValueE(_bind$2, _bind$3, psl, hash, key, value);
        _M0MPB3Map20add__entry__to__tailGRP45actql5actql20client__wire__policy6export13OwnerIdentityRP45actql5actql20client__wire__policy6export9WireValueE(self, idx, entry);
        return undefined;
      }
      _tmp = psl + 1 | 0;
      _tmp$2 = idx + 1 & self.capacity_mask;
      continue;
    }
  }
}
function _M0MPB3Map3setGRP45actql5actql20client__wire__policy6export13OwnerIdentityRP45actql5actql20client__wire__policy6export9WireValueE(self, key, value) {
  _M0MPB3Map15set__with__hashGRP45actql5actql20client__wire__policy6export13OwnerIdentityRP45actql5actql20client__wire__policy6export9WireValueE(self, key, value, _M0IP016_24default__implPB4Hash4hashGRP45actql5actql20client__wire__policy6export13OwnerIdentityE(key));
}
function _M0MPB3Map3MapGRP45actql5actql20client__wire__policy6export13OwnerIdentityRP45actql5actql20client__wire__policy6export9WireValueE(arr, capacity) {
  const length = arr.end - arr.start | 0;
  let capacity$2;
  if (capacity === undefined) {
    capacity$2 = length === 0 ? 8 : _M0FPB21capacity__for__length(length);
  } else {
    const _Some = capacity;
    const _capacity = _Some;
    capacity$2 = _capacity >= 0 ? _M0FPB21capacity__for__length(_capacity > length ? _capacity : length) : $panic("capacity must be non-negative");
  }
  const m = _M0FPB8new__mapGRP45actql5actql20client__wire__policy6export13OwnerIdentityRP45actql5actql20client__wire__policy6export9WireValueE(capacity$2);
  const _bind = arr.end - arr.start | 0;
  let _tmp = 0;
  while (true) {
    const _ = _tmp;
    if (_ < _bind) {
      const e = arr.buf[arr.start + _ | 0];
      _M0MPB3Map3setGRP45actql5actql20client__wire__policy6export13OwnerIdentityRP45actql5actql20client__wire__policy6export9WireValueE(m, e._0, e._1);
      _tmp = _ + 1 | 0;
      continue;
    } else {
      break;
    }
  }
  return m;
}
function _M0MPB3Map3getGRP45actql5actql20client__wire__policy6export13OwnerIdentityRP45actql5actql20client__wire__policy6export9WireValueE(self, key) {
  const hash = _M0IP016_24default__implPB4Hash4hashGRP45actql5actql20client__wire__policy6export13OwnerIdentityE(key);
  let _tmp = 0;
  let _tmp$2 = hash & self.capacity_mask;
  while (true) {
    const i = _tmp;
    const idx = _tmp$2;
    const _bind = self.entries[idx];
    if (_bind === undefined) {
      return _M0DTPC16option6OptionGRP45actql5actql20client__wire__policy6export9WireValueE4None__;
    } else {
      const _Some = _bind;
      const _entry = _Some;
      let _tmp$3;
      if (_entry.hash === hash) {
        const _p = _entry.key;
        _tmp$3 = _p.kind === key.kind && _p.scope === key.scope && _p.stream === key.stream;
      } else {
        _tmp$3 = false;
      }
      if (_tmp$3) {
        return new _M0DTPC16option6OptionGRP45actql5actql20client__wire__policy6export9WireValueE4Some(_entry.value);
      }
      if (i > _entry.psl) {
        return _M0DTPC16option6OptionGRP45actql5actql20client__wire__policy6export9WireValueE4None__;
      }
      _tmp = i + 1 | 0;
      _tmp$2 = idx + 1 & self.capacity_mask;
      continue;
    }
  }
}
function _M0MPB3Map8containsGRP45actql5actql20client__wire__policy6export13OwnerIdentityRP45actql5actql20client__wire__policy6export9WireValueE(self, key) {
  const hash = _M0IP016_24default__implPB4Hash4hashGRP45actql5actql20client__wire__policy6export13OwnerIdentityE(key);
  let _tmp = 0;
  let _tmp$2 = hash & self.capacity_mask;
  while (true) {
    const i = _tmp;
    const idx = _tmp$2;
    const _bind = self.entries[idx];
    if (_bind === undefined) {
      return false;
    } else {
      const _Some = _bind;
      const _entry = _Some;
      let _tmp$3;
      if (_entry.hash === hash) {
        const _p = _entry.key;
        _tmp$3 = _p.kind === key.kind && _p.scope === key.scope && _p.stream === key.stream;
      } else {
        _tmp$3 = false;
      }
      if (_tmp$3) {
        return true;
      }
      if (i > _entry.psl) {
        return false;
      }
      _tmp = i + 1 | 0;
      _tmp$2 = idx + 1 & self.capacity_mask;
      continue;
    }
  }
}
function _M0MPB6Hasher14combine__int64(self, value) {
  self.acc = (self.acc >>> 0) + (8 >>> 0) | 0;
  _M0MPB6Hasher8consume4(self, Number(BigInt.asUintN(32, value)) | 0);
  _M0MPB6Hasher8consume4(self, Number(BigInt.asUintN(32, BigInt.asUintN(64, BigInt.asUintN(64, value) >> BigInt(32 & 63)))) | 0);
}
function _M0MPB6Hasher15combine__double(self, value) {
  const bits = $f64_reinterpret_i64(value);
  _M0MPB6Hasher14combine__int64(self, BigInt.asUintN(64, bits) === BigInt.asUintN(64, 9223372036854775808n) ? 0n : bits);
}
function _M0MPB6Hasher15combine__string(self, value) {
  const _bind = value.length;
  let _tmp = 0;
  while (true) {
    const i = _tmp;
    if (i < _bind) {
      _M0MPB6Hasher13combine__uint(self, value.charCodeAt(i));
      _tmp = i + 1 | 0;
      continue;
    } else {
      return;
    }
  }
}
function _M0IPC16string6StringPB4Hash13hash__combine(self, hasher) {
  _M0MPB6Hasher15combine__string(hasher, self);
}
function _M0MPC16double6Double5floor(_tmp) {
  return Math.floor(_tmp);
}
function _M0IPC16double6DoublePB4Hash13hash__combine(self, hasher) {
  _M0MPB6Hasher15combine__double(hasher, self);
}
function _M0FPC13set21calc__grow__threshold(capacity) {
  return (Math.imul(capacity / 16 | 0, 13) | 0) + ((Math.imul(capacity % 16 | 0, 13) | 0) / 16 | 0) | 0;
}
function _M0FPC13set8new__setGdE(capacity) {
  const capacity$2 = _M0MPC13int3Int20next__power__of__two(capacity);
  const _bind = capacity$2 - 1 | 0;
  const _bind$2 = _M0FPC13set21calc__grow__threshold(capacity$2);
  const _bind$3 = $make_array_len_and_init(capacity$2, undefined);
  const _bind$4 = undefined;
  return new _M0TPC13set3SetGdE(_bind$3, 0, capacity$2, _bind, _bind$2, _bind$4, -1);
}
function _M0FPC13set8new__setGRP45actql5actql20client__wire__policy6export13OwnerIdentityE(capacity) {
  const capacity$2 = _M0MPC13int3Int20next__power__of__two(capacity);
  const _bind = capacity$2 - 1 | 0;
  const _bind$2 = _M0FPC13set21calc__grow__threshold(capacity$2);
  const _bind$3 = $make_array_len_and_init(capacity$2, undefined);
  const _bind$4 = undefined;
  return new _M0TPC13set3SetGRP45actql5actql20client__wire__policy6export13OwnerIdentityE(_bind$3, 0, capacity$2, _bind, _bind$2, _bind$4, -1);
}
function _M0FPC13set21capacity__for__length(length) {
  if (length <= _M0FPC13set21calc__grow__threshold(1073741824)) {
    let capacity = _M0MPC13int3Int20next__power__of__two(length);
    if (length > _M0FPC13set21calc__grow__threshold(capacity)) {
      capacity = Math.imul(capacity, 2) | 0;
    }
    return capacity;
  } else {
    return $panic("Set capacity overflow");
  }
}
function _M0MPC13set3Set20add__entry__to__tailGdE(self, idx, entry) {
  const _bind = self.tail;
  if (_bind === -1) {
    self.head = entry;
  } else {
    const _tmp = self.entries;
    const _p = _bind >>> 0 < _tmp.length ? _tmp[_bind] : $oob();
    let _tmp$2;
    if (_p === undefined) {
      _tmp$2 = $panic();
    } else {
      const _p$2 = _p;
      _tmp$2 = _p$2;
    }
    _tmp$2.next = entry;
  }
  self.tail = idx;
  self.entries[idx] = entry;
  self.size = self.size + 1 | 0;
}
function _M0MPC13set3Set20add__entry__to__tailGRP45actql5actql20client__wire__policy6export13OwnerIdentityE(self, idx, entry) {
  const _bind = self.tail;
  if (_bind === -1) {
    self.head = entry;
  } else {
    const _tmp = self.entries;
    const _p = _bind >>> 0 < _tmp.length ? _tmp[_bind] : $oob();
    let _tmp$2;
    if (_p === undefined) {
      _tmp$2 = $panic();
    } else {
      const _p$2 = _p;
      _tmp$2 = _p$2;
    }
    _tmp$2.next = entry;
  }
  self.tail = idx;
  self.entries[idx] = entry;
  self.size = self.size + 1 | 0;
}
function _M0MPC13set3Set10set__entryGdE(self, entry, new_idx) {
  const _bind = entry.next;
  if (_bind === undefined) {
    self.tail = new_idx;
  } else {
    const _Some = _bind;
    const _next = _Some;
    _next.prev = new_idx;
  }
  self.entries[new_idx] = entry;
}
function _M0MPC13set3Set10set__entryGRP45actql5actql20client__wire__policy6export13OwnerIdentityE(self, entry, new_idx) {
  const _bind = entry.next;
  if (_bind === undefined) {
    self.tail = new_idx;
  } else {
    const _Some = _bind;
    const _next = _Some;
    _next.prev = new_idx;
  }
  self.entries[new_idx] = entry;
}
function _M0MPC13set3Set10push__awayGdE(self, idx, entry) {
  let _tmp = entry.psl + 1 | 0;
  let _tmp$2 = idx + 1 & self.capacity_mask;
  let _tmp$3 = entry;
  while (true) {
    const psl = _tmp;
    const idx$2 = _tmp$2;
    const entry$2 = _tmp$3;
    const _bind = self.entries[idx$2];
    if (_bind === undefined) {
      entry$2.psl = psl;
      _M0MPC13set3Set10set__entryGdE(self, entry$2, idx$2);
      return;
    } else {
      const _Some = _bind;
      const _curr_entry = _Some;
      if (psl > _curr_entry.psl) {
        entry$2.psl = psl;
        _M0MPC13set3Set10set__entryGdE(self, entry$2, idx$2);
        _tmp = _curr_entry.psl + 1 | 0;
        _tmp$2 = idx$2 + 1 & self.capacity_mask;
        _tmp$3 = _curr_entry;
        continue;
      } else {
        _tmp = psl + 1 | 0;
        _tmp$2 = idx$2 + 1 & self.capacity_mask;
        continue;
      }
    }
  }
}
function _M0MPC13set3Set10push__awayGRP45actql5actql20client__wire__policy6export13OwnerIdentityE(self, idx, entry) {
  let _tmp = entry.psl + 1 | 0;
  let _tmp$2 = idx + 1 & self.capacity_mask;
  let _tmp$3 = entry;
  while (true) {
    const psl = _tmp;
    const idx$2 = _tmp$2;
    const entry$2 = _tmp$3;
    const _bind = self.entries[idx$2];
    if (_bind === undefined) {
      entry$2.psl = psl;
      _M0MPC13set3Set10set__entryGRP45actql5actql20client__wire__policy6export13OwnerIdentityE(self, entry$2, idx$2);
      return;
    } else {
      const _Some = _bind;
      const _curr_entry = _Some;
      if (psl > _curr_entry.psl) {
        entry$2.psl = psl;
        _M0MPC13set3Set10set__entryGRP45actql5actql20client__wire__policy6export13OwnerIdentityE(self, entry$2, idx$2);
        _tmp = _curr_entry.psl + 1 | 0;
        _tmp$2 = idx$2 + 1 & self.capacity_mask;
        _tmp$3 = _curr_entry;
        continue;
      } else {
        _tmp = psl + 1 | 0;
        _tmp$2 = idx$2 + 1 & self.capacity_mask;
        continue;
      }
    }
  }
}
function _M0MPC13set3Set20rehash__place__entryGdE(self, outer) {
  const hash = outer.hash;
  let _tmp = 0;
  let _tmp$2 = hash & self.capacity_mask;
  while (true) {
    const psl = _tmp;
    const idx = _tmp$2;
    const _bind = self.entries[idx];
    if (_bind === undefined) {
      outer.psl = psl;
      outer.prev = self.tail;
      _M0MPC13set3Set20add__entry__to__tailGdE(self, idx, outer);
      return undefined;
    } else {
      const _Some = _bind;
      const _curr = _Some;
      if (psl > _curr.psl) {
        _M0MPC13set3Set10push__awayGdE(self, idx, _curr);
        outer.psl = psl;
        outer.prev = self.tail;
        _M0MPC13set3Set20add__entry__to__tailGdE(self, idx, outer);
        return undefined;
      } else {
        _tmp = psl + 1 | 0;
        _tmp$2 = idx + 1 & self.capacity_mask;
        continue;
      }
    }
  }
}
function _M0MPC13set3Set20rehash__place__entryGRP45actql5actql20client__wire__policy6export13OwnerIdentityE(self, outer) {
  const hash = outer.hash;
  let _tmp = 0;
  let _tmp$2 = hash & self.capacity_mask;
  while (true) {
    const psl = _tmp;
    const idx = _tmp$2;
    const _bind = self.entries[idx];
    if (_bind === undefined) {
      outer.psl = psl;
      outer.prev = self.tail;
      _M0MPC13set3Set20add__entry__to__tailGRP45actql5actql20client__wire__policy6export13OwnerIdentityE(self, idx, outer);
      return undefined;
    } else {
      const _Some = _bind;
      const _curr = _Some;
      if (psl > _curr.psl) {
        _M0MPC13set3Set10push__awayGRP45actql5actql20client__wire__policy6export13OwnerIdentityE(self, idx, _curr);
        outer.psl = psl;
        outer.prev = self.tail;
        _M0MPC13set3Set20add__entry__to__tailGRP45actql5actql20client__wire__policy6export13OwnerIdentityE(self, idx, outer);
        return undefined;
      } else {
        _tmp = psl + 1 | 0;
        _tmp$2 = idx + 1 & self.capacity_mask;
        continue;
      }
    }
  }
}
function _M0MPC13set3Set4growGdE(self) {
  const old_head = self.head;
  const new_capacity = self.capacity << 1;
  self.entries = $make_array_len_and_init(new_capacity, undefined);
  self.capacity = new_capacity;
  self.capacity_mask = new_capacity - 1 | 0;
  self.grow_at = _M0FPC13set21calc__grow__threshold(self.capacity);
  self.size = 0;
  self.head = undefined;
  self.tail = -1;
  let _tmp = old_head;
  while (true) {
    const x = _tmp;
    if (x === undefined) {
      return;
    } else {
      const _Some = x;
      const _e = _Some;
      const next_in_chain = _e.next;
      _e.next = undefined;
      _M0MPC13set3Set20rehash__place__entryGdE(self, _e);
      _tmp = next_in_chain;
      continue;
    }
  }
}
function _M0MPC13set3Set4growGRP45actql5actql20client__wire__policy6export13OwnerIdentityE(self) {
  const old_head = self.head;
  const new_capacity = self.capacity << 1;
  self.entries = $make_array_len_and_init(new_capacity, undefined);
  self.capacity = new_capacity;
  self.capacity_mask = new_capacity - 1 | 0;
  self.grow_at = _M0FPC13set21calc__grow__threshold(self.capacity);
  self.size = 0;
  self.head = undefined;
  self.tail = -1;
  let _tmp = old_head;
  while (true) {
    const x = _tmp;
    if (x === undefined) {
      return;
    } else {
      const _Some = x;
      const _e = _Some;
      const next_in_chain = _e.next;
      _e.next = undefined;
      _M0MPC13set3Set20rehash__place__entryGRP45actql5actql20client__wire__policy6export13OwnerIdentityE(self, _e);
      _tmp = next_in_chain;
      continue;
    }
  }
}
function _M0MPC13set3Set15add__with__hashGdE(self, key, hash) {
  let idx;
  let psl;
  _L: {
    let _tmp = 0;
    let _tmp$2 = hash & self.capacity_mask;
    while (true) {
      const psl$2 = _tmp;
      const idx$2 = _tmp$2;
      const _bind = self.entries[idx$2];
      if (_bind === undefined) {
        if (self.size >= self.grow_at) {
          _M0MPC13set3Set4growGdE(self);
          _tmp = 0;
          _tmp$2 = hash & self.capacity_mask;
          continue;
        }
        idx = idx$2;
        psl = psl$2;
        break _L;
      } else {
        const _Some = _bind;
        const _curr_entry = _Some;
        if (_curr_entry.hash === hash && _curr_entry.key === key) {
          return undefined;
        }
        if (psl$2 > _curr_entry.psl) {
          if (self.size >= self.grow_at) {
            _M0MPC13set3Set4growGdE(self);
            _tmp = 0;
            _tmp$2 = hash & self.capacity_mask;
            continue;
          }
          _M0MPC13set3Set10push__awayGdE(self, idx$2, _curr_entry);
          idx = idx$2;
          psl = psl$2;
          break _L;
        }
        _tmp = psl$2 + 1 | 0;
        _tmp$2 = idx$2 + 1 & self.capacity_mask;
        continue;
      }
    }
  }
  const _bind = self.tail;
  const _bind$2 = undefined;
  const entry = new _M0TPC13set5EntryGdE(_bind, _bind$2, psl, hash, key);
  _M0MPC13set3Set20add__entry__to__tailGdE(self, idx, entry);
}
function _M0MPC13set3Set15add__with__hashGRP45actql5actql20client__wire__policy6export13OwnerIdentityE(self, key, hash) {
  let idx;
  let psl;
  _L: {
    let _tmp = 0;
    let _tmp$2 = hash & self.capacity_mask;
    while (true) {
      const psl$2 = _tmp;
      const idx$2 = _tmp$2;
      const _bind = self.entries[idx$2];
      if (_bind === undefined) {
        if (self.size >= self.grow_at) {
          _M0MPC13set3Set4growGRP45actql5actql20client__wire__policy6export13OwnerIdentityE(self);
          _tmp = 0;
          _tmp$2 = hash & self.capacity_mask;
          continue;
        }
        idx = idx$2;
        psl = psl$2;
        break _L;
      } else {
        const _Some = _bind;
        const _curr_entry = _Some;
        let _tmp$3;
        if (_curr_entry.hash === hash) {
          const _p = _curr_entry.key;
          _tmp$3 = _p.kind === key.kind && _p.scope === key.scope && _p.stream === key.stream;
        } else {
          _tmp$3 = false;
        }
        if (_tmp$3) {
          return undefined;
        }
        if (psl$2 > _curr_entry.psl) {
          if (self.size >= self.grow_at) {
            _M0MPC13set3Set4growGRP45actql5actql20client__wire__policy6export13OwnerIdentityE(self);
            _tmp = 0;
            _tmp$2 = hash & self.capacity_mask;
            continue;
          }
          _M0MPC13set3Set10push__awayGRP45actql5actql20client__wire__policy6export13OwnerIdentityE(self, idx$2, _curr_entry);
          idx = idx$2;
          psl = psl$2;
          break _L;
        }
        _tmp = psl$2 + 1 | 0;
        _tmp$2 = idx$2 + 1 & self.capacity_mask;
        continue;
      }
    }
  }
  const _bind = self.tail;
  const _bind$2 = undefined;
  const entry = new _M0TPC13set5EntryGRP45actql5actql20client__wire__policy6export13OwnerIdentityE(_bind, _bind$2, psl, hash, key);
  _M0MPC13set3Set20add__entry__to__tailGRP45actql5actql20client__wire__policy6export13OwnerIdentityE(self, idx, entry);
}
function _M0MPC13set3Set6insertGdE(self, key) {
  _M0MPC13set3Set15add__with__hashGdE(self, key, _M0IP016_24default__implPB4Hash4hashGdE(key));
}
function _M0MPC13set3Set6insertGRP45actql5actql20client__wire__policy6export13OwnerIdentityE(self, key) {
  _M0MPC13set3Set15add__with__hashGRP45actql5actql20client__wire__policy6export13OwnerIdentityE(self, key, _M0IP016_24default__implPB4Hash4hashGRP45actql5actql20client__wire__policy6export13OwnerIdentityE(key));
}
function _M0MPC13set3Set3SetGdE(arr, capacity) {
  const length = arr.end - arr.start | 0;
  let capacity$2;
  if (capacity === undefined) {
    capacity$2 = length === 0 ? 8 : _M0FPC13set21capacity__for__length(length);
  } else {
    const _Some = capacity;
    const _capacity = _Some;
    capacity$2 = _capacity >= 0 ? _M0FPC13set21capacity__for__length(_capacity > length ? _capacity : length) : $panic("capacity must be non-negative");
  }
  const m = _M0FPC13set8new__setGdE(capacity$2);
  const _bind = arr.end - arr.start | 0;
  let _tmp = 0;
  while (true) {
    const _ = _tmp;
    if (_ < _bind) {
      const e = arr.buf[arr.start + _ | 0];
      _M0MPC13set3Set6insertGdE(m, e);
      _tmp = _ + 1 | 0;
      continue;
    } else {
      break;
    }
  }
  return m;
}
function _M0MPC13set3Set3SetGRP45actql5actql20client__wire__policy6export13OwnerIdentityE(arr, capacity) {
  const length = arr.end - arr.start | 0;
  let capacity$2;
  if (capacity === undefined) {
    capacity$2 = length === 0 ? 8 : _M0FPC13set21capacity__for__length(length);
  } else {
    const _Some = capacity;
    const _capacity = _Some;
    capacity$2 = _capacity >= 0 ? _M0FPC13set21capacity__for__length(_capacity > length ? _capacity : length) : $panic("capacity must be non-negative");
  }
  const m = _M0FPC13set8new__setGRP45actql5actql20client__wire__policy6export13OwnerIdentityE(capacity$2);
  const _bind = arr.end - arr.start | 0;
  let _tmp = 0;
  while (true) {
    const _ = _tmp;
    if (_ < _bind) {
      const e = arr.buf[arr.start + _ | 0];
      _M0MPC13set3Set6insertGRP45actql5actql20client__wire__policy6export13OwnerIdentityE(m, e);
      _tmp = _ + 1 | 0;
      continue;
    } else {
      break;
    }
  }
  return m;
}
function _M0MPC13set3Set20contains__with__hashGdE(self, key, hash) {
  let _tmp = 0;
  let _tmp$2 = hash & self.capacity_mask;
  while (true) {
    const i = _tmp;
    const idx = _tmp$2;
    const _bind = self.entries[idx];
    if (_bind === undefined) {
      return false;
    } else {
      const _Some = _bind;
      const _entry = _Some;
      if (_entry.hash === hash && _entry.key === key) {
        return true;
      }
      if (i > _entry.psl) {
        return false;
      }
      _tmp = i + 1 | 0;
      _tmp$2 = idx + 1 & self.capacity_mask;
      continue;
    }
  }
}
function _M0MPC13set3Set20contains__with__hashGRP45actql5actql20client__wire__policy6export13OwnerIdentityE(self, key, hash) {
  let _tmp = 0;
  let _tmp$2 = hash & self.capacity_mask;
  while (true) {
    const i = _tmp;
    const idx = _tmp$2;
    const _bind = self.entries[idx];
    if (_bind === undefined) {
      return false;
    } else {
      const _Some = _bind;
      const _entry = _Some;
      let _tmp$3;
      if (_entry.hash === hash) {
        const _p = _entry.key;
        _tmp$3 = _p.kind === key.kind && _p.scope === key.scope && _p.stream === key.stream;
      } else {
        _tmp$3 = false;
      }
      if (_tmp$3) {
        return true;
      }
      if (i > _entry.psl) {
        return false;
      }
      _tmp = i + 1 | 0;
      _tmp$2 = idx + 1 & self.capacity_mask;
      continue;
    }
  }
}
function _M0MPC13set3Set8containsGdE(self, key) {
  return _M0MPC13set3Set20contains__with__hashGdE(self, key, _M0IP016_24default__implPB4Hash4hashGdE(key));
}
function _M0MPC13set3Set8containsGRP45actql5actql20client__wire__policy6export13OwnerIdentityE(self, key) {
  return _M0MPC13set3Set20contains__with__hashGRP45actql5actql20client__wire__policy6export13OwnerIdentityE(self, key, _M0IP016_24default__implPB4Hash4hashGRP45actql5actql20client__wire__policy6export13OwnerIdentityE(key));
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
function _M0IP45actql5actql20client__wire__policy6export13OwnerIdentityPB4Hash13hash__combine(_x_233, _x_234) {
  _M0IPC16string6StringPB4Hash13hash__combine(_x_233.kind, _x_234);
  _M0IPC16string6StringPB4Hash13hash__combine(_x_233.scope, _x_234);
  _M0IPC16string6StringPB4Hash13hash__combine(_x_233.stream, _x_234);
}
function _M0FP45actql5actql20client__wire__policy6export25valid__wait__wire__fields(until, since) {
  return _M0FP45actql5actql20client__wire__policy6export20nullable__wire__text(until, _M0FP35actql5actql20client__wire__policy28valid__wait__condition__text) && _M0FP45actql5actql20client__wire__policy6export22nullable__wire__number(since, _M0FP35actql5actql20client__wire__policy21valid__wait__revision);
}
function _M0FP45actql5actql20client__wire__policy6export15owner__identity(owner) {
  return new _M0TP45actql5actql20client__wire__policy6export13OwnerIdentity(_M0FP45actql5actql20client__wire__policy6export12wire__string(_M0FP45actql5actql20client__wire__policy6export11wire__field(owner, "kind")), _M0FP45actql5actql20client__wire__policy6export12wire__string(_M0FP45actql5actql20client__wire__policy6export11wire__field(owner, "scopeCid")), _M0FP45actql5actql20client__wire__policy6export12wire__string(_M0FP45actql5actql20client__wire__policy6export11wire__field(owner, "streamCid")));
}
function _M0FP45actql5actql20client__wire__policy6export13owner__limits(entries, bytes) {
  return _M0FP35actql5actql20client__wire__policy21valid__wait__revision(entries) && (entries >= 1 && (entries <= 1000 && (_M0FP35actql5actql20client__wire__policy21valid__wait__revision(bytes) && (bytes >= 1024 && bytes <= 65536))));
}
function _M0FP45actql5actql20client__wire__policy6export19owner__wire__limits() {
  return _M0FP45actql5actql20client__wire__policy6export20owner__limit__object(1000, 65536);
}
function _M0FP45actql5actql20client__wire__policy6export29default__owner__wire__request(cursors, entries, bytes) {
  return _M0FP45actql5actql20client__wire__policy6export24owner__request__defaults(_M0FP45actql5actql20client__wire__policy6export15wire__undefined(cursors) ? _M0FP45actql5actql20client__wire__policy6export20owner__source__array([]) : cursors, _M0FP45actql5actql20client__wire__policy6export15wire__undefined(entries) ? _M0FP45actql5actql20client__wire__policy6export19wire__number__value(100) : entries, _M0FP45actql5actql20client__wire__policy6export15wire__undefined(bytes) ? _M0FP45actql5actql20client__wire__policy6export19wire__number__value(65536) : bytes);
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
      const _bind = [];
      const keys = _M0MPC13set3Set3SetGRP45actql5actql20client__wire__policy6export13OwnerIdentityE(new _M0TPB9ArrayViewGRP45actql5actql20client__wire__policy6export13OwnerIdentityE(_bind, 0, 0), undefined);
      const _bind$2 = cursors$2.length;
      let _tmp$2 = 0;
      while (true) {
        const _ = _tmp$2;
        if (_ < _bind$2) {
          const cursor = cursors$2[_];
          const owner = _M0FP45actql5actql20client__wire__policy6export15owner__identity(_M0FP45actql5actql20client__wire__policy6export11wire__field(cursor, "owner"));
          if (!_M0MPC13set3Set8containsGRP45actql5actql20client__wire__policy6export13OwnerIdentityE(keys, owner)) {
            _M0MPC13set3Set6insertGRP45actql5actql20client__wire__policy6export13OwnerIdentityE(keys, owner);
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
function _M0FP45actql5actql20client__wire__policy6export21run__reference__facts(value) {
  return _M0FP45actql5actql20client__wire__policy6export20wire__run__reference(value, (namespace_id, authority_scope_cid, run_definition_cid) => new _M0TP35actql5actql20client__wire__policy17RunReferenceFacts(namespace_id, authority_scope_cid, run_definition_cid));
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
        const _bind = [];
        const indices = _M0MPC13set3Set3SetGdE(new _M0TPB9ArrayViewGdE(_bind, 0, 0), undefined);
        const _bind$2 = _M0FP45actql5actql20client__wire__policy6export11wire__array(unmatched);
        const _bind$3 = _bind$2.length;
        let _tmp$2 = 0;
        while (true) {
          const _ = _tmp$2;
          if (_ < _bind$3) {
            const cursor = _bind$2[_];
            const index = _M0FP45actql5actql20client__wire__policy6export12wire__number(_M0FP45actql5actql20client__wire__policy6export11wire__field(cursor, "index"));
            if (!_M0MPC13set3Set8containsGdE(indices, index) && (_M0FP45actql5actql20client__wire__policy6export15wire__undefined(cursors) || index < _M0FP45actql5actql20client__wire__policy6export11wire__array(cursors).length + 0)) {
              _M0MPC13set3Set6insertGdE(indices, index);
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
      const _bind = [];
      const vectors = _M0MPB3Map3MapGRP45actql5actql20client__wire__policy6export13OwnerIdentityRP45actql5actql20client__wire__policy6export9WireValueE(new _M0TPB9ArrayViewGURP45actql5actql20client__wire__policy6export13OwnerIdentityRP45actql5actql20client__wire__policy6export9WireValueEE(_bind, 0, 0), undefined);
      const _bind$2 = _M0FP45actql5actql20client__wire__policy6export11wire__array(_M0FP45actql5actql20client__wire__policy6export11wire__field(value, "revisionVector"));
      const _bind$3 = _bind$2.length;
      let _tmp$2 = 0;
      while (true) {
        const _ = _tmp$2;
        if (_ < _bind$3) {
          const vector = _bind$2[_];
          const key = _M0FP45actql5actql20client__wire__policy6export15owner__identity(_M0FP45actql5actql20client__wire__policy6export11wire__field(vector, "owner"));
          if (!_M0MPB3Map8containsGRP45actql5actql20client__wire__policy6export13OwnerIdentityRP45actql5actql20client__wire__policy6export9WireValueE(vectors, key)) {
            _M0MPB3Map3setGRP45actql5actql20client__wire__policy6export13OwnerIdentityRP45actql5actql20client__wire__policy6export9WireValueE(vectors, key, vector);
          } else {
            return false;
          }
          _tmp$2 = _ + 1 | 0;
          continue;
        } else {
          break;
        }
      }
      const _bind$4 = [];
      const seen = _M0MPC13set3Set3SetGRP45actql5actql20client__wire__policy6export13OwnerIdentityE(new _M0TPB9ArrayViewGRP45actql5actql20client__wire__policy6export13OwnerIdentityE(_bind$4, 0, 0), undefined);
      const _bind$5 = _M0FP45actql5actql20client__wire__policy6export11wire__array(_M0FP45actql5actql20client__wire__policy6export11wire__field(value, "owners"));
      const _bind$6 = _bind$5.length;
      let _tmp$3 = 0;
      while (true) {
        const _ = _tmp$3;
        if (_ < _bind$6) {
          const view = _bind$5[_];
          _L: {
            if (_M0FP45actql5actql20client__wire__policy6export12wire__string(_M0FP45actql5actql20client__wire__policy6export11wire__field(view, "kind")) === "unavailable") {
              break _L;
            }
            const key = _M0FP45actql5actql20client__wire__policy6export15owner__identity(_M0FP45actql5actql20client__wire__policy6export11wire__field(view, "ownerRef"));
            _L$2: {
              _L$3: {
                if (_M0FP45actql5actql20client__wire__policy6export12wire__string(_M0FP45actql5actql20client__wire__policy6export11wire__field(view, "owner")) === key.kind) {
                  if (!_M0MPC13set3Set8containsGRP45actql5actql20client__wire__policy6export13OwnerIdentityE(seen, key)) {
                    const _bind$7 = _M0MPB3Map3getGRP45actql5actql20client__wire__policy6export13OwnerIdentityRP45actql5actql20client__wire__policy6export9WireValueE(vectors, key);
                    if (_bind$7.$tag === 1) {
                      const _Some = _bind$7;
                      const _vector = _Some._0;
                      if (_M0FP45actql5actql20client__wire__policy6export9wire__has(view, "snapshot") === _M0FP45actql5actql20client__wire__policy6export9wire__has(_vector, "snapshotCid")) {
                        _M0MPC13set3Set6insertGRP45actql5actql20client__wire__policy6export13OwnerIdentityE(seen, key);
                        if (_M0FP45actql5actql20client__wire__policy6export27valid__owner__view__history(_M0FP45actql5actql20client__wire__policy6export11wire__field(view, "history"), _vector, key, entries)) {
                        } else {
                          return false;
                        }
                      } else {
                        break _L$3;
                      }
                    } else {
                      break _L$3;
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
      return seen.size === vectors.size;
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
  const _bind = [];
  const snapshots = _M0MPB3Map3MapGRP45actql5actql20client__wire__policy6export13OwnerIdentityRP45actql5actql20client__wire__policy6export9WireValueE(new _M0TPB9ArrayViewGURP45actql5actql20client__wire__policy6export13OwnerIdentityRP45actql5actql20client__wire__policy6export9WireValueEE(_bind, 0, 0), undefined);
  const _bind$2 = _M0FP45actql5actql20client__wire__policy6export11wire__array(_M0FP45actql5actql20client__wire__policy6export11wire__field(value, "owners"));
  const _bind$3 = _bind$2.length;
  let _tmp = 0;
  while (true) {
    const _ = _tmp;
    if (_ < _bind$3) {
      const view = _bind$2[_];
      if (_M0FP45actql5actql20client__wire__policy6export12wire__string(_M0FP45actql5actql20client__wire__policy6export11wire__field(view, "kind")) === "observed") {
        _M0MPB3Map3setGRP45actql5actql20client__wire__policy6export13OwnerIdentityRP45actql5actql20client__wire__policy6export9WireValueE(snapshots, _M0FP45actql5actql20client__wire__policy6export15owner__identity(_M0FP45actql5actql20client__wire__policy6export11wire__field(view, "ownerRef")), _M0FP45actql5actql20client__wire__policy6export11wire__field(view, "snapshot"));
      }
      _tmp = _ + 1 | 0;
      continue;
    } else {
      break;
    }
  }
  const checks = new _M0TPB5ArrayGRP45actql5actql20client__wire__policy6export9WireValueE([], 0);
  const _bind$4 = _M0FP45actql5actql20client__wire__policy6export11wire__array(_M0FP45actql5actql20client__wire__policy6export11wire__field(value, "revisionVector"));
  const _bind$5 = _bind$4.length;
  let _tmp$2 = 0;
  while (true) {
    const _ = _tmp$2;
    if (_ < _bind$5) {
      const vector = _bind$4[_];
      const expected = _M0FP45actql5actql20client__wire__policy6export11wire__field(vector, "snapshotCid");
      if (!_M0FP45actql5actql20client__wire__policy6export15wire__undefined(expected)) {
        const owner = _M0FP45actql5actql20client__wire__policy6export11wire__field(vector, "owner");
        const _bind$6 = _M0MPB3Map3getGRP45actql5actql20client__wire__policy6export13OwnerIdentityRP45actql5actql20client__wire__policy6export9WireValueE(snapshots, _M0FP45actql5actql20client__wire__policy6export15owner__identity(owner));
        if (_bind$6.$tag === 1) {
          const _Some = _bind$6;
          const _snapshot = _Some._0;
          _M0MPC15array5Array4pushGRP45actql5actql20client__wire__policy6export9WireValueE(checks, _M0FP45actql5actql20client__wire__policy6export21make__snapshot__check(reference, owner, _snapshot, expected));
        } else {
          $panic("Owner snapshot missing from the admitted projection");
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
      _M0MPC15array5Array4pushGsE(kinds, _M0FP45actql5actql20client__wire__policy6export12wire__string(_M0FP45actql5actql20client__wire__policy6export11wire__field(view, "owner")));
      _M0MPC15array5Array4pushGiE(dispositions, _M0FP45actql5actql20client__wire__policy6export10wire__true(_M0FP45actql5actql20client__wire__policy6export11wire__field(record, "revoked")) ? 2 : _M0FP45actql5actql20client__wire__policy6export15wire__undefined(_M0FP45actql5actql20client__wire__policy6export11wire__field(record, "source")) ? 1 : 0);
      _M0MPC15array5Array4pushGsE(keys, _M0FP45actql5actql20client__wire__policy6export12wire__string(_M0FP45actql5actql20client__wire__policy6export11wire__field(view, "kind")) === "observed" ? owner_key(_M0FP45actql5actql20client__wire__policy6export11wire__field(view, "ownerRef")) : "");
      _tmp = _ + 1 | 0;
      continue;
    } else {
      break;
    }
  }
  return select(_M0MPC15array10FixedArray11from__arrayGsE(new _M0TPB9ArrayViewGsE(kinds.buf, 0, kinds.len)), _M0MPC15array10FixedArray11from__arrayGiE(new _M0TPB9ArrayViewGiE(dispositions.buf, 0, dispositions.len)), _M0MPC15array10FixedArray11from__arrayGsE(new _M0TPB9ArrayViewGsE(keys.buf, 0, keys.len)), cursor_keys);
}
function _M0FP45actql5actql20client__wire__policy6export19owner__wire__fields(value, fields) {
  const actual = _M0FP45actql5actql20client__wire__policy6export18wire__object__keys(value);
  if (actual.length === fields.length) {
    const _p = _M0MPC15array10FixedArray4iterGsE(actual);
    let _tmp;
    while (true) {
      const _p$2 = _M0MPB4Iter4nextGsE(_p);
      if (_p$2 === undefined) {
        _tmp = true;
        break;
      } else {
        const _p$3 = _p$2;
        const _p$4 = _p$3;
        const _p$5 = _M0MPC15array10FixedArray4iterGsE(fields);
        let _tmp$2;
        while (true) {
          const _p$6 = _M0MPB4Iter4nextGsE(_p$5);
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
function _M0FP45actql5actql20client__wire__policy6export16owner__host__key(value, admit) {
  const fields = ["kind", "scopeCid", "streamCid"];
  let _tmp;
  if (_M0FP45actql5actql20client__wire__policy6export19owner__wire__fields(value, fields)) {
    const _p = _M0MPC15array10FixedArray4iterGsE(fields);
    let _tmp$2;
    while (true) {
      const _p$2 = _M0MPB4Iter4nextGsE(_p);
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
            _M0MPC15array5Array4pushGsE(kinds, _M0FP45actql5actql20client__wire__policy6export12wire__string(_M0FP45actql5actql20client__wire__policy6export11wire__field(source, "ownerKind")));
            _M0MPC15array5Array4pushGsE(keys, "");
            _M0MPC15array5Array4pushGsE(problems, _M0FP45actql5actql20client__wire__policy6export12wire__string(_M0FP45actql5actql20client__wire__policy6export11wire__field(source, "problem")));
          } else {
            const history = _M0FP45actql5actql20client__wire__policy6export12wire__string(_M0FP45actql5actql20client__wire__policy6export11wire__field(source, "history"));
            if (_M0FP45actql5actql20client__wire__policy6export14wire__function(_M0FP45actql5actql20client__wire__policy6export11wire__field(source, "readSnapshot")) && (history === "not_provided" || history === "formal" && (_M0FP45actql5actql20client__wire__policy6export14wire__function(_M0FP45actql5actql20client__wire__policy6export11wire__field(source, "readPage")) && codec_available))) {
              _M0MPC15array5Array4pushGsE(kinds, "");
              _M0MPC15array5Array4pushGsE(keys, owner_key(_M0FP45actql5actql20client__wire__policy6export11wire__field(source, "owner")));
              _M0MPC15array5Array4pushGsE(problems, "");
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
function _M0FP45actql5actql20client__wire__policy6export27valid__inspect__host__input(valid_ref, valid_limits) {
  return valid_ref && valid_limits();
}
function _M0FP45actql5actql20client__wire__policy6export28read__bounded__inspect__wire(wire, max_bytes, measure, parse) {
  return _M0FP45actql5actql20client__wire__policy6export10wire__text(wire, (text) => measure(text) > max_bytes ? _M0FP45actql5actql20client__wire__policy6export19missing__attachment() : parse(text), _M0FP45actql5actql20client__wire__policy6export19missing__attachment);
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
export { _M0FP45actql5actql20client__wire__policy6export25valid__wait__wire__fields as validWaitWireFields, _M0FP45actql5actql20client__wire__policy6export19owner__wire__limits as ownerWireLimits, _M0FP45actql5actql20client__wire__policy6export29default__owner__wire__request as defaultOwnerWireRequest, _M0FP45actql5actql20client__wire__policy6export27valid__owner__wire__request as validOwnerWireRequest, _M0FP45actql5actql20client__wire__policy6export25valid__owner__wire__reply as validOwnerWireReply, _M0FP45actql5actql20client__wire__policy6export24owner__snapshot__matches as ownerSnapshotMatches, _M0FP45actql5actql20client__wire__policy6export23owner__snapshot__checks as ownerSnapshotChecks, _M0FP45actql5actql20client__wire__policy6export24project__owner__snapshot as projectOwnerSnapshot, _M0FP45actql5actql20client__wire__policy6export17owner__disclosure as ownerDisclosure, _M0FP45actql5actql20client__wire__policy6export16owner__host__key as ownerHostKey, _M0FP45actql5actql20client__wire__policy6export22valid__owner__position as validOwnerPosition, _M0FP45actql5actql20client__wire__policy6export27valid__owner__host__cursors as validOwnerHostCursors, _M0FP45actql5actql20client__wire__policy6export23prepare__owner__sources as prepareOwnerSources, _M0FP45actql5actql20client__wire__policy6export20plan__owner__history as planOwnerHistory, _M0FP45actql5actql20client__wire__policy6export23project__owner__history as projectOwnerHistory, _M0FP45actql5actql20client__wire__policy6export24project__observed__owner as projectObservedOwner, _M0FP45actql5actql20client__wire__policy6export30set__unmatched__owner__cursors as setUnmatchedOwnerCursors, _M0FP45actql5actql20client__wire__policy6export22fit__owner__projection as fitOwnerProjection, _M0FP45actql5actql20client__wire__policy6export19owner__cursor__time as ownerCursorTime, _M0FP45actql5actql20client__wire__policy6export27valid__owner__cursor__clock as validOwnerCursorClock, _M0FP45actql5actql20client__wire__policy6export21owner__cursor__expiry as ownerCursorExpiry, _M0FP45actql5actql20client__wire__policy6export27valid__inspect__host__input as validInspectHostInput, _M0FP45actql5actql20client__wire__policy6export28read__bounded__inspect__wire as readBoundedInspectWire, _M0FP45actql5actql20client__wire__policy6export25valid__run__inspect__view as validRunInspectView, _M0FP45actql5actql20client__wire__policy6export29valid__inspect__legacy__state as validInspectLegacyState, _M0FP45actql5actql20client__wire__policy6export18inspect__has__park as inspectHasPark, _M0FP45actql5actql20client__wire__policy6export24admit__attach__reference as admitAttachReference, _M0FP45actql5actql20client__wire__policy6export20admit__attached__run as admitAttachedRun }
