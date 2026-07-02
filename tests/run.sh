#!/bin/sh
# Offline E2E tests: runs headless nvim with a stubbed curl serving fixtures.
set -e
cd "$(dirname "$0")/.."
PATH="$PWD/tests/bin:$PATH" nvim --headless -u tests/minimal_init.lua \
  +"luafile tests/test_wikiman.lua"
