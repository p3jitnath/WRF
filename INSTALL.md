# Building WRF and WPS on Grace/AArch64

These instructions reproduce the verified WRF/WPS installation on this
Grace/AArch64 compute environment. No user-specific filesystem location is
assumed.

## Verified versions

- WRF: `v4.8.0`
- WPS: `v4.7.0`
- GNU compiler: `12.3`
- Cray MPICH: `8.1.32` (loaded by `PrgEnv-gnu`)
- NetCDF C: `4.9.0`
- NetCDF Fortran: `4.5.3`
- CMake: `3.28.3`
- WPS GRIB2 dependencies: bundled zlib `1.2.11`, libpng `1.6.37`, and
  Jasper `1.900.29`

The commands below assume an interactive Slurm allocation on a Grace compute
node. Do not perform the parallel compilation on a login node.

## 1. Load the build environment

```bash
module load PrgEnv-gnu/8.6.0
module load gcc-native/12.3
module load cray-hdf5/1.14.3.5
module load cray-netcdf/4.9.0.17

export CC=cc
export CXX=CC
export FC=ftn
export F77=ftn
export NETCDF="$NETCDF_DIR"
```

The `cc`, `CC`, and `ftn` Cray wrappers are important. They supply the correct
Grace target options and Cray MPICH libraries. Avoid the system GCC 7.5
installation in `/usr/bin`.

## 2. Obtain WRF

Run the following from the directory in which the WRF source tree should be
created. `WRF_ROOT` is derived from that current directory, so no system- or
user-specific path is embedded in the build.

```bash
export WRF_ROOT="$PWD/WRF"

git clone --branch v4.8.0 --depth 1 --recursive \
  https://github.com/wrf-model/WRF.git "$WRF_ROOT"

cd "$WRF_ROOT"
```

The recursive clone is required because WRF physics packages are submodules.

## 3. Configure WRF

The CMake configuration reader recognizes the GNU AArch64 stanza, but that
stanza defaults to a serial build. Configure it first, then explicitly enable
MPI:

```bash
./configure_new -p Aarch64 -x -- \
  -DWRF_CORE=ARW \
  -DWRF_NESTING=BASIC \
  -DWRF_CASE=EM_REAL \
  -DCMAKE_C_COMPILER=cc \
  -DCMAKE_CXX_COMPILER=CC \
  -DCMAKE_Fortran_COMPILER=ftn \
  -DCMAKE_BUILD_TYPE=Release

cmake -S . -B _build \
  -DUSE_MPI=ON \
  -DMPI_C_COMPILER=cc \
  -DMPI_Fortran_COMPILER=ftn
```

Before compiling, confirm that the configuration output reports:

```text
WRF_CORE             : ARW
WRF_CASE             : EM_REAL
USE_MPI              : ON
CMAKE_BUILD_TYPE     : Release
```

It should also find the NetCDF and MPI installations supplied by the loaded
Cray modules. Use `nf-config --prefix` and the CMake configuration output to
verify the resolved locations instead of embedding module installation paths.

## 4. Build and install WRF

```bash
cd "$WRF_ROOT"
./compile_new -j 16
```

`compile_new` builds and installs into `$WRF_ROOT/install` by default. A
successful installation contains at least:

```text
install/bin/wrf
install/bin/real
install/bin/ndown
install/bin/tc
```

Check the executables and MPI linkage:

```bash
for exe in wrf real ndown tc; do
  test -x "$WRF_ROOT/install/bin/$exe" || exit 1
done

ldd "$WRF_ROOT/install/bin/wrf" | grep 'not found' && exit 1 || true
readelf -d "$WRF_ROOT/install/bin/wrf" | grep -E 'libmpi|libmpifort'
```

## 5. Obtain and configure WPS

Install WPS inside the WRF tree so that the supplied activation script can
expose both installations:

```bash
cd "$WRF_ROOT"
git clone --branch v4.7.0 --depth 1 --recursive \
  https://github.com/wrf-model/WPS.git WPS
cd WPS
```

WPS v4.7.0 has no selectable AArch64 stanza in `configure_new`, so invoke
CMake directly. `BUILD_EXTERNALS=ON` builds the required legacy Jasper ABI and
the matching PNG/zlib libraries included in the WPS source tree.

```bash
cmake -S . -B _build \
  -DCMAKE_INSTALL_PREFIX="$PWD/install" \
  -DWRF_ROOT="$WRF_ROOT/install" \
  -DBUILD_EXTERNALS=ON \
  -DCMAKE_C_COMPILER=cc \
  -DCMAKE_CXX_COMPILER=CC \
  -DCMAKE_Fortran_COMPILER=ftn \
  -DCMAKE_BUILD_TYPE=Release \
  -DWPS_DEFINITIONS='-D_UNDERSCORE -DBYTESWAP -DLINUX -DIO_NETCDF -DIO_BINARY -DIO_GRIB1 -DBIT32'
```

### WPS v4.7.0 CMake correction

In this release, Jasper/PNG/zlib propagation is commented out for the internal
GRIB2 `g2` target. Without the correction, compilation fails at
`dec_jpeg2000.c` with `jasper/jasper.h: No such file or directory`.

Edit `ungrib/src/ngl/g2/CMakeLists.txt` and add the following after the target
properties/definitions and before `target_sources`:

```cmake
target_link_libraries(${FOLDER_COMPILE_TARGET}
  PRIVATE
    Jasper::Jasper
    PNG::PNG
    ZLIB::ZLIB
)
```

Re-run CMake after making the change:

```bash
cmake -S . -B _build
```

If a previous configuration accidentally used the default `/usr/local`
prefix, reset the bundled zlib source before configuring again:

```bash
make -C external/zlib-1.2.11 distclean
```

Then repeat the full WPS CMake command with the explicit
`CMAKE_INSTALL_PREFIX` shown above.

## 6. Build and install WPS

```bash
cd "$WRF_ROOT/WPS"
cmake --build _build --parallel 16
cmake --install _build
```

Validate the installation:

```bash
for exe in geogrid.exe ungrib.exe metgrid.exe g1print g2print; do
  test -x "$WRF_ROOT/WPS/install/bin/$exe" || exit 1
  ldd "$WRF_ROOT/WPS/install/bin/$exe" | grep 'not found' && exit 1 || true
done

"$WRF_ROOT/WPS/install/bin/g1print"
"$WRF_ROOT/WPS/install/bin/g2print"
```

The last two commands should print usage messages. Both GRIB1 and GRIB2 support
must be present; do not use a `NO_GRIB2` configuration.

WPS geographical datasets are distributed separately and are not installed by
these commands. Download the dataset appropriate for the intended grid and set
`geog_data_path` in `namelist.wps` before running `geogrid.exe`.

## 7. Runtime environment

The repository's `activate.sh` loads the verified module versions and defines
the WRF/WPS paths:

```bash
source "$WRF_ROOT/activate.sh"
```

It exports:

```text
WRF_ROOT
WRF_INSTALL=$WRF_ROOT/install
WPS_ROOT=$WRF_ROOT/WPS
WPS_INSTALL=$WPS_ROOT/install
NETCDF=$NETCDF_DIR
```

It also prepends the WPS and WRF `bin` directories to `PATH`.

## 8. Validation and test cases

WRF and WPS currently register no CTest tests, so `ctest --show-only` reports
zero. Validate WRF with its supplied cases instead.

The `em_quarter_ss` case is a useful self-contained MPI test. Reconfigure and
install its initializer:

```bash
cd "$WRF_ROOT"
cmake -S . -B _build \
  -DWRF_CASE=EM_QUARTER_SS \
  -DUSE_MPI=ON \
  -DMPI_C_COMPILER=cc \
  -DMPI_Fortran_COMPILER=ftn
cmake --build _build --parallel 16
cmake --install _build

cd "$WRF_ROOT/install/test/em_quarter_ss"
srun --ntasks=1 ./ideal.exe
grep 'SUCCESS COMPLETE IDEAL INIT' rsl.error.0000

srun --ntasks=4 ./wrf.exe
grep 'SUCCESS COMPLETE WRF' rsl.error.0000
```

The initializer creates `wrfinput_d01`; the forecast creates a `wrfout_d01_*`
NetCDF/HDF5 file.

### Serial-only small-domain tests

The SCM and 2-D cases cannot decompose their very narrow domains for a
distributed-memory executable. Build these with `USE_MPI=OFF` and execute them
directly, not through `srun`:

```bash
cmake -S . -B _build -DWRF_CASE=EM_SCM_XY -DUSE_MPI=OFF
cmake --build _build --parallel 16
cmake --install _build

cd "$WRF_ROOT/install/test/em_scm_xy"
./ideal.exe
```

For a serial build, the `SUCCESS COMPLETE IDEAL INIT` marker is written to the
process output rather than necessarily appearing in `rsl.error.0000`. The same
serial procedure applies to:

- `EM_GRAV2D_X`
- `EM_HILL2D_X`
- `EM_SEABREEZE2D_X`
- `EM_SQUALL2D_X`
- `EM_SQUALL2D_Y`

`EM_REAL` requires externally prepared meteorological input and cannot be run
from the repository files alone. `EM_ESMF_EXP` is present under `test/` but is
not exposed as a WRF CMake case in v4.8.0.

After testing another case or a serial configuration, restore the production
MPI installation:

```bash
cd "$WRF_ROOT"
cmake -S . -B _build \
  -DWRF_CASE=EM_REAL \
  -DUSE_MPI=ON \
  -DMPI_C_COMPILER=cc \
  -DMPI_Fortran_COMPILER=ftn
cmake --build _build --parallel 16
cmake --install _build
```

Finally verify the active configuration:

```bash
cmake -LA -N "$WRF_ROOT/_build" | \
  grep -E '^(USE_MPI|WRF_CASE|WRF_CORE|CMAKE_BUILD_TYPE):'
```

The production result should report `USE_MPI=ON`, `WRF_CASE=EM_REAL`,
`WRF_CORE=ARW`, and `CMAKE_BUILD_TYPE=Release`.
