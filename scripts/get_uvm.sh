#!/bin/bash
# scripts/get_uvm.sh : fetch the Accellera UVM library this project compiles.
# Usage, from anywhere inside the repository:  bash scripts/get_uvm.sh
set -euo pipefail

UVM_TAG="2020.3.1"
UVM_URL="https://github.com/accellera-official/uvm-core.git"
UVM_DIR="uvm/uvm-core"

# Work from the repository root, which is the parent of the scripts folder.
cd "$(dirname "$0")/.."

if [ -f "$UVM_DIR/src/uvm_pkg.sv" ]; then
  echo "UVM library already present in $UVM_DIR"
else
  mkdir -p uvm
  git clone --depth 1 --branch "$UVM_TAG" "$UVM_URL" "$UVM_DIR"
fi

export UVM_HOME="$PWD/$UVM_DIR"
echo "UVM_HOME=$UVM_HOME"
echo "A script cannot set variables in your Terminal. Add this line to ~/.zprofile,"
echo "then open a new Terminal window:"
echo "export UVM_HOME=\"$UVM_HOME\""