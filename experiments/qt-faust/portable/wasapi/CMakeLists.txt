cmake_minimum_required(VERSION 3.21)
project(scmixer_wasapi LANGUAGES C)
include(FetchContent)
set(CMAKE_POLICY_DEFAULT_CMP0077 NEW)
# PortAudio v19.7 predates CMake 4; set a policy floor for its subproject.
set(CMAKE_POLICY_VERSION_MINIMUM 3.10)
set(PA_BUILD_STATIC ON)
set(PA_BUILD_SHARED OFF)
set(PA_USE_ASIO OFF)
set(PA_USE_DSOUND OFF)
set(PA_USE_WMME OFF)
set(PA_USE_WDMKS OFF)
set(PA_USE_WDMKS_DEVICE_INFO OFF)
set(PA_USE_WASAPI ON)
FetchContent_Declare(portaudio
    URL https://codeload.github.com/PortAudio/portaudio/tar.gz/147dd722548358763a8b649b3e4b41dfffbcfbb6
    URL_HASH SHA256=95457b809ce60d4d4790f84bb692e271f644e59d8adf96feb988c89ab52a506a
    DOWNLOAD_EXTRACT_TIMESTAMP TRUE)
FetchContent_MakeAvailable(portaudio)
configure_file("${portaudio_SOURCE_DIR}/LICENSE.txt" "${CMAKE_BINARY_DIR}/PortAudio-LICENSE.txt" COPYONLY)
