#!/usr/bin/env sh
# Start de label-app op Linux en open de browser.
cd "$(dirname "$0")" || exit 1
exec python3 server.py --open "$@"
