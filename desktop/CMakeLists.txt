cmake_minimum_required(VERSION 3.21)
project(scmixer LANGUAGES CXX)

set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)

set(SCMIXER_QT_MIN 6.12)
if(CMAKE_SYSTEM_NAME STREQUAL "Linux")
    set(SCMIXER_QT_MIN 6.8)
endif()
find_package(Qt6 ${SCMIXER_QT_MIN} REQUIRED COMPONENTS Core Gui Widgets Network WebSockets Qml Quick QuickControls2 Test QuickTest)

qt_standard_project_setup(REQUIRES 6.8)

# Couche cliente de l'API moteur : sans interface graphique, testée seule.
add_library(desktop_core STATIC
    src/WorkspaceSettings.h src/WorkspaceSettings.cpp
    src/HttpTransport.h src/HttpTransport.cpp
    src/EventChannel.h src/EventChannel.cpp
    src/ScGraphResource.cpp src/ScGraphResource.h
    src/Analyzer.h src/Analyzer.cpp
    src/Recording.h src/Recording.cpp
    src/EngineLog.h src/EngineLog.cpp src/JournalFilter.h
    src/NotesStore.h
    src/ProcessingResources.h src/ProcessingResources.cpp
    src/ProbeLog.h src/ProbeLog.cpp src/ProbeWave.cpp
    src/VstInserts.h src/VstInserts.cpp
    src/DspLibrary.h src/DspVariantsResource.cpp src/DspVariantsResource.h
    src/EngineCommands.h
    src/ApiDocument.h src/ApiDocument.cpp
    src/Sources.h src/Sources.cpp
    src/Presets.h src/Presets.cpp
    src/PhysicalOutputs.h src/PhysicalOutputs.cpp
    src/Benches.h src/Benches.cpp
    src/GlobalActions.h
    src/ApiClient.h src/ApiClient.cpp
    src/SourceListModel.h src/SourceListModel.cpp
    src/StateStore.h src/StateStore.cpp
    src/MeterModel.h src/MeterModel.cpp
    src/CurveMath.h src/CurveMath.cpp
    src/GraphLayout.h src/GraphLayout.cpp
    src/ObjectTreeModel.h src/ObjectTreeModel.cpp
    src/EngineAutoStart.h src/EngineAutoStart.cpp
    src/TimoxVasioClient.h src/TimoxVasioClient.cpp
)
qt_add_resources(desktop_core "curve_response" PREFIX "/scmixer"
    BASE "${CMAKE_CURRENT_SOURCE_DIR}/../engine/src/contract"
    FILES "${CMAKE_CURRENT_SOURCE_DIR}/../engine/src/contract/transfer-response.mjs"
          "${CMAKE_CURRENT_SOURCE_DIR}/../engine/src/contract/curve-response.mjs")
target_include_directories(desktop_core PUBLIC src)
target_link_libraries(desktop_core PUBLIC Qt6::Core Qt6::Network Qt6::WebSockets Qt6::Qml)

qt_add_library(desktop_waveform STATIC src/SpectrumHistory.h src/WaveformView.h src/WaveformView.cpp)
target_include_directories(desktop_waveform PUBLIC src)
target_link_libraries(desktop_waveform PUBLIC Qt6::Quick Qt6::WebSockets)

# Icône de l'exécutable (raccourcis, barre des tâches) : resources/scmixer.ico, rendu de assets/logo/scmix-icon.svg.
qt_add_executable(scmixer src/main.cpp resources/scmixer.rc)
if(WIN32)
    add_subdirectory(../experiments/qt-faust/portable/wasapi wasapi)
    add_executable(scmixer-asio src/AsioProbe.cpp)
    target_link_libraries(scmixer-asio PRIVATE Qt6::Core portaudio_static ole32 user32)
    add_dependencies(scmixer scmixer-asio)
endif()
qt_add_resources(scmixer "icons" PREFIX "/icons" BASE resources FILES
    resources/scmixer-16.png resources/scmixer-32.png resources/scmixer-64.png resources/scmixer-256.png)
# Polices IBM Plex (licence SIL OFL 1.1, OFL.txt embarqué avec elles), chargées au démarrage par src/main.cpp.
qt_add_resources(scmixer "fonts" PREFIX "/fonts" BASE resources/fonts FILES
    resources/fonts/IBMPlexSans-Regular.ttf resources/fonts/IBMPlexSans-Medium.ttf resources/fonts/IBMPlexSans-SemiBold.ttf
    resources/fonts/IBMPlexMono-Regular.ttf resources/fonts/IBMPlexMono-Medium.ttf resources/fonts/OFL.txt)
set_source_files_properties(qml/theme/Theme.qml PROPERTIES
    QT_QML_SINGLETON_TYPE TRUE QT_RESOURCE_ALIAS Theme.qml)
set_source_files_properties(qml/theme/ValueFormat.js PROPERTIES QT_RESOURCE_ALIAS ValueFormat.js)
set_source_files_properties(qml/theme/ThemeCanvas.qml PROPERTIES QT_RESOURCE_ALIAS ThemeCanvas.qml)
qt_add_qml_module(scmixer_theme STATIC
    URI SCMixer.Theme
    OUTPUT_DIRECTORY "${CMAKE_CURRENT_BINARY_DIR}/SCMixer/Theme"
    QML_FILES qml/theme/Theme.qml qml/theme/ValueFormat.js qml/theme/ThemeCanvas.qml
)
target_link_libraries(scmixer_theme PRIVATE Qt6::Quick)
set(style_files
    qml/theme/SCMixer/TextField.qml
    qml/theme/SCMixer/ComboBox.qml
    qml/theme/SCMixer/Menu.qml
    qml/theme/SCMixer/ScrollBar.qml
    qml/theme/SCMixer/ToolTip.qml
    qml/theme/SCMixer/Button.qml
    qml/theme/SCMixer/CheckBox.qml
    qml/theme/SCMixer/Slider.qml
    qml/theme/SCMixer/Dialog.qml
    qml/theme/SCMixer/DialogButtonBox.qml
)
foreach(style_file IN LISTS style_files)
    get_filename_component(style_name "${style_file}" NAME)
    set_source_files_properties("${style_file}" PROPERTIES QT_RESOURCE_ALIAS "${style_name}")
endforeach()
# Qt 6.8 rend les imports relatifs ambigus si chaque sous-dossier redéclare le module.
if(Qt6_VERSION VERSION_LESS 6.9)
    set(desktop_qml_options NO_GENERATE_EXTRA_QMLDIRS)
else()
    set(style_imports IMPORTS SCMixer.Theme)
endif()
qt_add_qml_module(scmixer_style STATIC
    URI SCMixer.Style
    OUTPUT_DIRECTORY "${CMAKE_CURRENT_BINARY_DIR}/SCMixer/Style"
    ${style_imports}
    QML_FILES ${style_files}
)
target_link_libraries(scmixer_style PRIVATE scmixer_theme Qt6::QuickControls2)
qt_add_qml_module(scmixer
    URI SCMixer.Desktop
    ${desktop_qml_options}
    VERSION 1.0
    QML_FILES
        qml/Main.qml
        qml/MixerWindow.qml
        qml/espace/FenetrePanneaux.qml
        qml/espace/OngletsEspaces.qml
        qml/espace/Zone.qml
        qml/espace/Jonction.qml
        qml/espace/Panneau.qml
        qml/espace/CommandePanneau.qml
        qml/controls/CodeView.qml
        qml/controls/MonoLine.qml
        qml/controls/MixerPalette.qml
        qml/controls/RangeControl.qml
        qml/controls/Knob.qml
        qml/controls/Fader.qml
        qml/controls/ClipIndicator.qml
        qml/controls/StripLevels.qml
        qml/controls/StripChainMap.qml
        qml/controls/LevelAxis.qml
        qml/controls/ScaleAxis.qml
        qml/controls/Meter.qml
        qml/controls/Toggle.qml
        qml/controls/ModelSelector.qml
        qml/controls/ErrorBanner.qml
        qml/controls/ParameterControl.qml
        qml/controls/EngineStatus.js
        qml/controls/Contract.js
        qml/controls/StageControls.qml
        qml/controls/NativeModulationEditor.qml
        qml/dsp/DspCodeTab.qml
        qml/dsp/DspFormulaEditor.qml
        qml/dsp/DspGraphTab.qml
        qml/dsp/DspHelpTab.qml
        qml/dsp/DspStageSidebar.qml
        qml/dsp/DspHelpArticle.qml
        qml/dsp/DspNotesTab.qml
        qml/dsp/DspParamsTab.qml
        qml/dsp/DspSheetButton.qml
        qml/dsp/DspSheetContext.qml
        qml/dsp/DspSheetModel.js
        qml/dsp/DspSheetView.qml
        qml/dsp/DspSheetWindow.qml
        qml/dsp/DspVariantTargets.qml
        qml/dsp/DspVariantActions.qml
        qml/dsp/DspVariantComparison.qml
        qml/dsp/DspVariantEditor.qml
        qml/dsp/DspVariantsTab.qml
        qml/controls/ActionButton.qml
        qml/controls/DisclosureButton.qml
        qml/controls/ObjectTree.qml
        qml/controls/SectionButton.qml
        qml/controls/ToggleSwitch.qml
        qml/controls/SettingRow.qml
        qml/controls/SegmentedControl.qml
        qml/controls/SectionLabel.qml
        qml/controls/Badge.qml
        qml/controls/HintBubble.qml
        qml/controls/ValueField.qml
        qml/controls/ChainStage.qml
        qml/controls/ChainStrip.qml
        qml/graphs/FrequencyGraph.qml
        qml/graphs/FrequencyAxis.qml
        qml/graphs/StageResponse.qml
        qml/measures/ResponsePanel.qml
        qml/controls/CompiledGraphLayout.js
        qml/controls/CompiledGraphMap.qml
        qml/measures/MeasuredOutputs.qml
        qml/measures/MasterOverview.qml
        qml/measures/WaveformPanel.qml
        qml/measures/MeasuresContext.qml
        qml/graphs/ResponseScale.js
        qml/graphs/TransferGraph.qml
        qml/graphs/CompressorGraph.qml
        qml/graphs/StereoPosition.qml
        qml/graphs/SpectrumGraph.qml
        qml/graphs/SpectrumBars.js
        qml/panels/pages/CompressorView.qml
        qml/panels/pages/FiltersPage.qml
        qml/panels/pages/EqPage.qml
        qml/panels/pages/EqPointEditor.qml
        qml/panels/pages/MultibandPage.qml
        qml/panels/pages/StagePage.qml
        qml/panels/pages/HighPassPage.qml
        qml/panels/pages/LimiterPage.qml
        qml/panels/pages/CompactPage.qml
        qml/panels/StagePageRegistry.qml
        qml/panels/ProcessingWorkspace.qml
        qml/panels/LaneMap.js
        qml/panels/LaneMapCanvas.qml
        qml/panels/FixedConsole.js
        qml/panels/FixedConsole.qml
        qml/panels/FixedStrip.qml
        qml/panels/LaneMapLane.qml
        qml/panels/LaneMonitor.qml
        qml/panels/LaneMapMenu.qml
        qml/panels/LaneMapMenuItem.qml
        qml/panels/LaneMapMenuTitle.qml
        qml/panels/LaneMapMenus.qml
        qml/panels/LaneMapPill.qml
        qml/panels/LaneMapBar.qml
        qml/panels/LaneMapMeter.qml
        qml/panels/LaneMapPad.qml
        qml/panels/LaneMapSpectrum.qml
        qml/panels/ProbeHistoryImage.qml
        qml/panels/ProbeAnalysis.js
        qml/panels/ProbeCompare.qml
        qml/panels/ProbeHistory.qml
        qml/panels/ProbeAnalysisDialog.qml
        qml/panels/ProbeWaveDialog.qml
        qml/panels/BeatInspector.qml
        qml/panels/BeatGrid.qml
        qml/panels/LaneBackdrop.qml
        qml/panels/LaneKindBadge.qml
        qml/panels/LaneMapPortal.qml
        qml/panels/LaneSelector.qml
        qml/panels/LanePresentation.js
        qml/panels/LaneTreatmentCard.qml
        qml/panels/LaneSimpleControls.qml
        qml/panels/LaneSpectrum.qml
        qml/panels/LaneStepInspector.qml
        qml/panels/ParameterLinks.qml
        qml/panels/LaneLibrary.qml
        qml/panels/LaneChannelField.qml
        qml/panels/LaneChannelChoice.qml
        qml/panels/LaneDestinations.qml
        qml/panels/CircuitObjectEditor.qml
        qml/panels/CircuitGraph.qml
        qml/panels/FaustCompositionEditor.qml
        qml/panels/FaustReferenceEditor.qml
        qml/panels/CircuitObjects.js
        qml/panels/LaneView.qml
        qml/panels/StageSpectrumProbe.qml
        qml/panels/GraphActivity.qml
        qml/panels/GraphBadge.qml
        qml/panels/GraphInspector.qml
        qml/panels/GraphNavigation.js
        qml/panels/GraphLegend.qml
        qml/panels/GraphToolbox.qml
        qml/panels/GraphToolbar.qml
        qml/panels/GraphMapControl.qml
        qml/panels/GraphRails.qml
        qml/panels/GraphMovePanel.qml
        qml/controls/DspGraph.qml
        qml/panels/SignalRoutingMap.qml
        qml/tabs/VstCatalogTab.qml
        qml/tabs/VstCatalogRows.js
        qml/tabs/VstIncidentList.qml
        qml/tabs/VstEffectTable.qml
        qml/panels/VstInsertCard.qml
        qml/panels/VstSourcePanel.qml
        qml/panels/VstControls.qml
        qml/panels/SourceInserts.qml
        qml/panels/OutputStrip.qml
        qml/panels/SourceStrip.qml
        qml/panels/SourcePairMap.qml
        qml/panels/SourceInputMap.js
        qml/panels/SourcePairRow.qml
        qml/panels/SourceDialog.qml
        qml/tabs/ConsoleTab.qml
        qml/tabs/ProcessingTab.qml
        qml/tabs/VstAudition.qml
        qml/controls/ConfirmButton.qml
        qml/tabs/CircuitDialog.qml
        qml/tabs/CircuitSession.qml
        qml/tabs/PresetsTab.qml
        qml/tabs/EngineTab.qml
        qml/panels/BenchPanel.qml
        qml/tabs/RoutingTab.qml
        qml/tabs/LogTab.qml
        qml/tabs/ApiTab.qml
        qml/tabs/ApiOperations.js
        qml/tabs/DspDictionaryTab.qml
        qml/tabs/DspDictionary.js
        qml/controls/InsertFailureBanner.qml
        qml/panels/EngineBar.qml
        qml/panels/StatusBar.qml
        qml/panels/RecordStatus.qml
        qml/panels/RecordBar.qml
        qml/panels/AnalyzerPanel.qml
)
target_link_libraries(scmixer PRIVATE scmixer_themeplugin scmixer_styleplugin desktop_core desktop_waveform Qt6::Widgets Qt6::Gui Qt6::Quick Qt6::QuickControls2)
set_target_properties(scmixer PROPERTIES WIN32_EXECUTABLE ON)

enable_testing()
if(WIN32)
    add_test(NAME asio_drivers COMMAND scmixer-asio list)
    set_tests_properties(asio_drivers PROPERTIES PASS_REGULAR_EXPRESSION "drivers")
endif()
find_program(NODE_EXECUTABLE NAMES node REQUIRED)
add_test(NAME api_contract COMMAND "${NODE_EXECUTABLE}" "${CMAKE_CURRENT_SOURCE_DIR}/tests/check-api-boundary.mjs")
add_test(NAME tst_contrast COMMAND "${NODE_EXECUTABLE}" --test "${CMAKE_CURRENT_SOURCE_DIR}/tests/contrast.test.mjs")
# Garde du contournement QV4-CLONEBLOCK (docs/defaut-qt-v4-cloneblock.md).
add_test(NAME qv4_cloneblock_guard COMMAND "${NODE_EXECUTABLE}" --test "${CMAKE_CURRENT_SOURCE_DIR}/tests/qv4-cloneblock.test.mjs")
set(DESKTOP_FIXTURES "${CMAKE_CURRENT_SOURCE_DIR}/tests/fixtures")
set(DESKTOP_SOURCES "${CMAKE_CURRENT_SOURCE_DIR}")

function(desktop_test name)
    qt_add_executable(${name} tests/${name}.cpp)
    target_link_libraries(${name} PRIVATE desktop_core Qt6::Test)
    target_compile_definitions(${name} PRIVATE DESKTOP_FIXTURES="${DESKTOP_FIXTURES}" DESKTOP_SOURCES="${DESKTOP_SOURCES}")
    # Le journal reste sur disque : sous Windows, ctest ne reçoit pas la sortie de ces programmes.
    add_test(NAME ${name} COMMAND ${name} -o ${name}.txt,txt -o -,txt)
endfunction()

desktop_test(tst_statestore)
desktop_test(tst_apiclient)
desktop_test(tst_resources)
desktop_test(tst_mixerpreview)
target_link_libraries(tst_mixerpreview PRIVATE Qt6::Widgets)
desktop_test(tst_hostsurface)
target_link_libraries(tst_hostsurface PRIVATE Qt6::Widgets)
desktop_test(tst_probelog)
desktop_test(tst_curvemath)
desktop_test(tst_graphlayout)
desktop_test(tst_engineautostart)
desktop_test(tst_noranges)
desktop_test(tst_notheme)
desktop_test(tst_timoxvasio)

qt_add_executable(tst_waveform tests/tst_waveform.cpp)
target_link_libraries(tst_waveform PRIVATE desktop_waveform Qt6::Test)
add_test(NAME tst_waveform COMMAND tst_waveform)

# Tests QML (QuickTest) : composants chargés depuis qml/ par import de répertoire.
qt_add_executable(tst_qml tests/tst_qml.cpp)
target_link_libraries(tst_qml PRIVATE scmixer_themeplugin scmixer_styleplugin desktop_core desktop_waveform Qt6::Quick Qt6::QuickControls2 Qt6::QuickTest)
target_compile_definitions(tst_qml PRIVATE DESKTOP_FIXTURES="${DESKTOP_FIXTURES}" QUICK_TEST_SOURCE_DIR="${CMAKE_CURRENT_SOURCE_DIR}/tests/qml")
add_test(NAME tst_qml COMMAND tst_qml -o tst_qml.txt,txt -o -,txt)

# Défaut présumé de Qt 6.12 (docs/defaut-qt-v4-cloneblock.md) : cas minimal sans code SCMixer,
# qui plante dans le ramasse-miettes de QV4. Échoue tant que le défaut existe ; ne pas le désactiver.
qt_add_executable(tst_qv4_cloneblock tests/tst_qv4_cloneblock.cpp)
target_link_libraries(tst_qv4_cloneblock PRIVATE Qt6::Qml)
target_compile_definitions(tst_qv4_cloneblock PRIVATE DESKTOP_SOURCES="${DESKTOP_SOURCES}")
add_test(NAME tst_qv4_cloneblock COMMAND tst_qv4_cloneblock)
set_tests_properties(tst_qv4_cloneblock PROPERTIES LABELS "defaut-qt-v4-cloneblock")

