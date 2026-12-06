#!/bin/sh
exec "$(dirname "$0")/agent-run.sh" --agent BuildAgent "$@"
