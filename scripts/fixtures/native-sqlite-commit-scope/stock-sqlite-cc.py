#!/usr/bin/env python3
"""Select the stock SQLite/Read source for this one Native test driver."""
import os
from pathlib import Path
import sys

fixture = Path(__file__).resolve().parent
stub = fixture.parents[2] / 'src/platform_native/sqlite/sqlite_stub.c'
arguments = [
    str(fixture / 'stock_sqlite.c') if arg.endswith('/sqlite_stub.c') and Path(arg).resolve() == stub else arg
    for arg in sys.argv[1:]
]
if '-o' in arguments and Path(arguments[arguments.index('-o') + 1]).name == 'native_sqlite_commit_scope.whitebox_test.exe':
    arguments.append('-Wl,-exported_symbol,_actql_native_read_is_current')
compiler = os.environ['ACTQL_TEST_STOCK_SQLITE_CC']
os.execv(compiler, [compiler, *arguments])
