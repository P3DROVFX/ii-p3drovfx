#!/usr/bin/env bash
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

source $(eval echo $ILLOGICAL_IMPULSE_VIRTUAL_ENV)/bin/activate
# numpy starts a BLAS thread per core. Nothing here uses them, and they spin until it ends.
export OPENBLAS_NUM_THREADS=1
"$SCRIPT_DIR/find_regions.py" "$@"
deactivate
