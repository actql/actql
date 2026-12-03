#!/bin/sh
set -eu
cc="$1"
shift
for arg do
    case "$arg" in
        */lib/runtime/*.c)
            arg="$ACTQL_EMBED_RUNTIME/$(basename "$arg")"
            test -f "$arg"
            ;;
    esac
    shift
    set -- "$@" "$arg"
done
exec "$cc" -fPIC -DMOONBIT_EMBED_POSIX=1 "$@"
