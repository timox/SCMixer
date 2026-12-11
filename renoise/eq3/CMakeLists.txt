cmake_minimum_required(VERSION 3.25)
project(SCMixerEQ3 VERSION 0.1.0 LANGUAGES CXX)

set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
if(NOT CMAKE_CONFIGURATION_TYPES AND NOT CMAKE_BUILD_TYPE)
    set(CMAKE_BUILD_TYPE Release CACHE STRING "Build type" FORCE)
endif()

add_library(scmixer_eq3_dsp STATIC
    dsp/Eq3.cpp
)
target_include_directories(scmixer_eq3_dsp PUBLIC dsp)
target_compile_options(scmixer_eq3_dsp PRIVATE -Wall -Wextra -Wpedantic)

enable_testing()
add_executable(scmixer_eq3_dsp_test test/Eq3Test.cpp)
target_link_libraries(scmixer_eq3_dsp_test PRIVATE scmixer_eq3_dsp)
add_test(NAME scmixer_eq3_dsp_test COMMAND scmixer_eq3_dsp_test)

set(VST3_SDK_ROOT "" CACHE PATH "Chemin vers un checkout complet du SDK VST3")
if(VST3_SDK_ROOT)
    set(SMTG_ENABLE_VST3_PLUGIN_EXAMPLES OFF CACHE BOOL "" FORCE)
    set(SMTG_ENABLE_VST3_HOSTING_EXAMPLES OFF CACHE BOOL "" FORCE)
    set(SMTG_ENABLE_VSTGUI_SUPPORT OFF CACHE BOOL "" FORCE)
    add_subdirectory("${VST3_SDK_ROOT}" "${CMAKE_BINARY_DIR}/vst3sdk")

    smtg_add_vst3plugin(SCMixerEQ3 PACKAGE_NAME "SCMixer EQ3" SOURCES_LIST
        vst3/controller.cpp
        vst3/controller.h
        vst3/factory.cpp
        vst3/ids.h
        vst3/processor.cpp
        vst3/processor.h
    )
    target_link_libraries(SCMixerEQ3 PRIVATE scmixer_eq3_dsp sdk)
    target_compile_features(SCMixerEQ3 PRIVATE cxx_std_17)
    if(WIN32)
        target_sources(SCMixerEQ3 PRIVATE "${VST3_SDK_ROOT}/public.sdk/source/main/dllmain.cpp")
        smtg_target_set_bundle(SCMixerEQ3
            BUNDLE_IDENTIFIER "fr.scmixer.eq3"
            COMPANY_NAME "SCMixer"
        )
    elseif(APPLE)
        target_sources(SCMixerEQ3 PRIVATE "${VST3_SDK_ROOT}/public.sdk/source/main/macmain.cpp")
    else()
        target_sources(SCMixerEQ3 PRIVATE "${VST3_SDK_ROOT}/public.sdk/source/main/linuxmain.cpp")
    endif()
endif()
