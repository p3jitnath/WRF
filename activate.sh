#!/usr/bin/env bash

# Source this file to activate the verified WRF v4.8.0 environment:
#   source /path/to/WRF/activate.sh

if ! type module >/dev/null 2>&1; then
    echo "WRF activation failed: the environment-modules command is unavailable." >&2
    return 1 2>/dev/null || exit 1
fi

module load PrgEnv-gnu/8.6.0
module load gcc-native/12.3
module load cray-hdf5/1.14.3.5
module load cray-netcdf/4.9.0.17

wrf_script_dir="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)"
export WRF_ROOT="$wrf_script_dir"
export WRF_INSTALL="$WRF_ROOT/install"
export WPS_ROOT="$WRF_ROOT/WPS"
export WPS_INSTALL="$WPS_ROOT/install"
export NETCDF="$NETCDF_DIR"
export PATH="$WPS_INSTALL/bin:$WRF_INSTALL/bin:$PATH"
unset wrf_script_dir

echo "Activated WRF v4.8.0 (GNU 12.3, Cray MPICH, NetCDF 4.9.0)."
echo "WRF installation: $WRF_INSTALL"
echo "WPS installation: $WPS_INSTALL"
