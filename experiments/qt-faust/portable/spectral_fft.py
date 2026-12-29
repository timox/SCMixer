"""Static single-precision FFTW for the SC-compatible forward analysis."""
from functools import lru_cache
import hashlib
import os
from pathlib import Path
import subprocess
import tarfile
import urllib.request

URL = "https://www.fftw.org/fftw-3.3.10.tar.gz"
SHA256 = "56c932549852cddcfafdab3820b0200c7742675be92179e59e6215b340e26467"
ROOT = Path("win-bench/spectral-fft").resolve()
ARCHIVE = ROOT / URL.rsplit("/", 1)[1]


@lru_cache(maxsize=1)
def prepare():
    ROOT.mkdir(parents=True, exist_ok=True)
    if not ARCHIVE.exists():
        with urllib.request.urlopen(URL, timeout=90) as response:
            data = response.read()
        if hashlib.sha256(data).hexdigest() != SHA256:
            raise ValueError("Invalid FFTW download")
        ARCHIVE.write_bytes(data)
    if hashlib.sha256(ARCHIVE.read_bytes()).hexdigest() != SHA256:
        raise ValueError("Invalid FFTW source archive")
    source = ROOT / "fftw-3.3.10"
    build = ROOT / "build"
    cmake = source / "CMakeLists.txt"
    if not (source / ".prepared").exists():
        with tarfile.open(ARCHIVE) as archive:
            archive.extractall(ROOT, filter="data")
        # Keep the generic binary usable without AVX. FFTW dispatches its
        # vector kernels after CPU detection, not the entire library.
        flags = 'target_compile_options (${fftw3_lib} PRIVATE ${AVX_FLAG})'
        scoped = 'set_source_files_properties(${fftw_dft_simd_avx_SOURCE} ${fftw_rdft_simd_avx_SOURCE} PROPERTIES COMPILE_OPTIONS "${AVX_FLAG}")'
        text = cmake.read_text()
        if text.count(flags) != 1:
            raise ValueError("Unexpected FFTW CMake options")
        cmake.write_text(text.replace(flags, scoped))
        (source / ".prepared").touch()
    # FFTW kernel/kalloc.c provides its own matched allocator/free for MinGW,
    # where neither memalign nor posix_memalign is available.
    generator = ["-G", "MinGW Makefiles", "-DCMAKE_C_FLAGS=-DWITH_OUR_MALLOC=1"] if os.name == "nt" else []
    subprocess.run(["cmake", "-S", source, "-B", build, *generator,
                    "-DCMAKE_POLICY_VERSION_MINIMUM=3.5", "-DCMAKE_BUILD_TYPE=Release",
                    "-DBUILD_SHARED_LIBS=OFF", "-DBUILD_TESTS=OFF", "-DENABLE_FLOAT=ON",
                    "-DENABLE_SSE2=ON", "-DENABLE_AVX=ON", "-DCMAKE_POSITION_INDEPENDENT_CODE=ON"],
                   check=True, timeout=180)
    subprocess.run(["cmake", "--build", build, "--target", "fftw3f", "--parallel", "3"],
                   check=True, timeout=600)
    return ["-I", source / "api", build / "libfftw3f.a"]


def flags(folder):
    return prepare() if (folder / "dAcid.hpp").exists() else []
