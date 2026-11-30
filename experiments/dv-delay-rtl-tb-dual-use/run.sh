#!/usr/bin/env bash
set -u
cd "$(dirname "$0")" || exit 1
exec bash -x ./scripts/run.sh
