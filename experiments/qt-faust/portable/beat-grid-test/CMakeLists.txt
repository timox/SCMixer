cmake_minimum_required(VERSION 3.20)
project(BeatGridTest LANGUAGES CXX)
find_package(Qt6 REQUIRED COMPONENTS Widgets Test)
add_executable(BeatGridTest ../test_beat_grid.cpp)
target_compile_features(BeatGridTest PRIVATE cxx_std_17)
target_link_libraries(BeatGridTest PRIVATE Qt6::Widgets Qt6::Test)
find_program(NODE_EXECUTABLE node REQUIRED)
execute_process(COMMAND "${NODE_EXECUTABLE}" --input-type=module -e
    "import {filePlayerSheet} from './engine/src/contract/file-player.js'; process.stdout.write(JSON.stringify(filePlayerSheet));"
    WORKING_DIRECTORY "${CMAKE_CURRENT_SOURCE_DIR}/../../../.."
    OUTPUT_FILE "${CMAKE_CURRENT_BINARY_DIR}/file-player-reference.json" COMMAND_ERROR_IS_FATAL ANY)
target_compile_definitions(BeatGridTest PRIVATE FILE_PLAYER_REFERENCE="${CMAKE_CURRENT_BINARY_DIR}/file-player-reference.json")
enable_testing()
add_test(NAME BeatGridEditor COMMAND BeatGridTest)
set_tests_properties(BeatGridEditor PROPERTIES ENVIRONMENT "QT_QPA_PLATFORM=offscreen")
