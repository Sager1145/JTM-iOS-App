# RailMap 文件与接口索引

> 当前路径更新：WorkspaceUtilityMenuItems 已并入 WorkspacePanelActions.swift。行程预览和线路样式见 [TripTimeline.swift](../RailMap/Journeys/TripTimeline.swift)。其余统计保留原审计快照。

2026-12-14 · [审计说明](shared-render-audit-2026-12-14.md) · [按声明查询 CSV](railmap-interface-index.csv)

每个源文件只归属一个功能组。行数包含注释和空行。引用文件数是引用本文件显式类型或方法的其他生产文件数量，包含可识别的计算属性，未计入存储属性、隐式入口和测试。零引用不代表文件可删除。CSV 中路径相对于 ios，引用方按文件名列出。

| 归属 | 文件数 | 行数 | 声明数 |
|---|---:|---:|---:|
| app | 11 | 3651 | 236 |
| workspace | 23 | 7098 | 437 |
| journeys | 24 | 8625 | 494 |
| editing | 42 | 13124 | 741 |
| statistics-passport | 14 | 6206 | 352 |
| timetable | 6 | 1228 | 65 |
| import-data | 11 | 3732 | 177 |
| sharing | 5 | 1037 | 76 |
| map | 34 | 8551 | 475 |
| infrastructure | 22 | 5164 | 421 |
| localization | 19 | 6388 | 66 |
| settings | 2 | 918 | 33 |
| shared-design | 16 | 2013 | 178 |
| RailCore | 134 | 45173 | 2938 |
| RailPresentation | 39 | 6063 | 429 |
| RailApplication | 4 | 654 | 38 |
| TransitCore | 35 | 13363 | 1036 |
| RailMetal | 12 | 2754 | 179 |

## app

| 实现 | 行数 | 声明数 | 引用文件数 |
|---|---:|---:|---:|
| [RailMap/App/AppShell.swift](../RailMap/App/AppShell.swift) | 430 | 10 | 1 |
| [RailMap/App/RailMapApp.swift](../RailMap/App/RailMapApp.swift) | 362 | 28 | 1 |
| [RailMap/Diagnostics/AppControl/AppControlCameraRun.swift](../RailMap/Diagnostics/AppControl/AppControlCameraRun.swift) | 230 | 17 | 1 |
| [RailMap/Diagnostics/AppControl/AppControlHTTPServer.swift](../RailMap/Diagnostics/AppControl/AppControlHTTPServer.swift) | 277 | 24 | 1 |
| [RailMap/Diagnostics/AppControl/AppControlHandles.swift](../RailMap/Diagnostics/AppControl/AppControlHandles.swift) | 201 | 10 | 3 |
| [RailMap/Diagnostics/AppControl/AppControlHost.swift](../RailMap/Diagnostics/AppControl/AppControlHost.swift) | 1121 | 57 | 7 |
| [RailMap/Diagnostics/DevTools/DevDiagnostics.swift](../RailMap/Diagnostics/DevTools/DevDiagnostics.swift) | 88 | 4 | 2 |
| [RailMap/Diagnostics/DevTools/DevPerfSampler.swift](../RailMap/Diagnostics/DevTools/DevPerfSampler.swift) | 146 | 12 | 5 |
| [RailMap/Diagnostics/DevTools/DevStorage.swift](../RailMap/Diagnostics/DevTools/DevStorage.swift) | 64 | 8 | 5 |
| [RailMap/Diagnostics/DevTools/DevToolsController.swift](../RailMap/Diagnostics/DevTools/DevToolsController.swift) | 220 | 23 | 3 |
| [RailMap/Diagnostics/DevTools/DevToolsViews.swift](../RailMap/Diagnostics/DevTools/DevToolsViews.swift) | 512 | 43 | 1 |

## workspace

| 实现 | 行数 | 声明数 | 引用文件数 |
|---|---:|---:|---:|
| [RailMap/Workspace/AddDateAlert.swift](../RailMap/Workspace/AddDateAlert.swift) | 63 | 4 | 1 |
| [RailMap/Workspace/BottomChrome.swift](../RailMap/Workspace/BottomChrome.swift) | 728 | 53 | 8 |
| [RailMap/Workspace/JourneyEditorLaunch.swift](../RailMap/Workspace/JourneyEditorLaunch.swift) | 13 | 1 | 3 |
| [RailMap/Workspace/JourneyWorkspaceStates.swift](../RailMap/Workspace/JourneyWorkspaceStates.swift) | 84 | 4 | 1 |
| [RailMap/Workspace/ManualDates.swift](../RailMap/Workspace/ManualDates.swift) | 68 | 6 | 1 |
| [RailMap/Workspace/PanelMorph.swift](../RailMap/Workspace/PanelMorph.swift) | 38 | 6 | 7 |
| [RailMap/Workspace/PresentationHost.swift](../RailMap/Workspace/PresentationHost.swift) | 125 | 13 | 6 |
| [RailMap/Workspace/PrimaryTab.swift](../RailMap/Workspace/PrimaryTab.swift) | 125 | 13 | 6 |
| [RailMap/Workspace/RailWorkspaceView.swift](../RailMap/Workspace/RailWorkspaceView.swift) | 3781 | 154 | 1 |
| [RailMap/Workspace/ResidentMapChrome.swift](../RailMap/Workspace/ResidentMapChrome.swift) | 132 | 11 | 1 |
| [RailMap/Workspace/TripHideFilter.swift](../RailMap/Workspace/TripHideFilter.swift) | 229 | 23 | 7 |
| [RailMap/Workspace/TripHideSheet.swift](../RailMap/Workspace/TripHideSheet.swift) | 74 | 3 | 1 |
| [RailMap/Workspace/UtilityDestination.swift](../RailMap/Workspace/UtilityDestination.swift) | 105 | 7 | 3 |
| [RailMap/Workspace/WorkspaceDerived.swift](../RailMap/Workspace/WorkspaceDerived.swift) | 560 | 30 | 10 |
| [RailMap/Workspace/WorkspaceLayout.swift](../RailMap/Workspace/WorkspaceLayout.swift) | 78 | 9 | 18 |
| [RailMap/Workspace/WorkspaceMapChrome.swift](../RailMap/Workspace/WorkspaceMapChrome.swift) | 86 | 7 | 2 |
| [RailMap/Workspace/WorkspacePanelActions.swift](../RailMap/Workspace/WorkspacePanelActions.swift) | 49 | 8 | 1 |
| [RailMap/Workspace/WorkspacePanelPage.swift](../RailMap/Workspace/WorkspacePanelPage.swift) | 232 | 33 | 2 |
| [RailMap/Workspace/WorkspacePopupHosting.swift](../RailMap/Workspace/WorkspacePopupHosting.swift) | 74 | 13 | 8 |
| [RailMap/Workspace/WorkspacePresentations.swift](../RailMap/Workspace/WorkspacePresentations.swift) | 162 | 12 | 1 |
| [RailMap/Workspace/WorkspaceSheetContent.swift](../RailMap/Workspace/WorkspaceSheetContent.swift) | 86 | 8 | 3 |
| [RailMap/Workspace/WorkspaceTabs.swift](../RailMap/Workspace/WorkspaceTabs.swift) | 193 | 20 | 2 |

## journeys

| 实现 | 行数 | 声明数 | 引用文件数 |
|---|---:|---:|---:|
| [RailMap/Diagnostics/LongJourneyDetailTestView.swift](../RailMap/Diagnostics/LongJourneyDetailTestView.swift) | 71 | 3 | 1 |
| [RailMap/Journeys/ItineraryStore.swift](../RailMap/Journeys/ItineraryStore.swift) | 1097 | 62 | 29 |
| [RailMap/Journeys/JourneyBranding.swift](../RailMap/Journeys/JourneyBranding.swift) | 286 | 17 | 8 |
| [RailMap/Journeys/JourneyComponents.swift](../RailMap/Journeys/JourneyComponents.swift) | 975 | 56 | 6 |
| [RailMap/Journeys/JourneyGroupPicker.swift](../RailMap/Journeys/JourneyGroupPicker.swift) | 161 | 11 | 3 |
| [RailMap/Journeys/JourneyGroupTripPicker.swift](../RailMap/Journeys/JourneyGroupTripPicker.swift) | 328 | 19 | 1 |
| [RailMap/Journeys/JourneyGroupsPanel.swift](../RailMap/Journeys/JourneyGroupsPanel.swift) | 492 | 28 | 1 |
| [RailMap/Journeys/JourneyListRow.swift](../RailMap/Journeys/JourneyListRow.swift) | 291 | 11 | 1 |
| [RailMap/Journeys/JourneyMenuView.swift](../RailMap/Journeys/JourneyMenuView.swift) | 371 | 19 | 1 |
| [RailMap/Journeys/JourneyPresentationBridge.swift](../RailMap/Journeys/JourneyPresentationBridge.swift) | 266 | 16 | 3 |
| [RailMap/Journeys/JourneySearch.swift](../RailMap/Journeys/JourneySearch.swift) | 120 | 4 | 1 |
| [RailMap/Journeys/JourneySearchField.swift](../RailMap/Journeys/JourneySearchField.swift) | 146 | 7 | 9 |
| [RailMap/Journeys/RecordDate.swift](../RailMap/Journeys/RecordDate.swift) | 78 | 6 | 9 |
| [RailMap/Journeys/RideCard.swift](../RailMap/Journeys/RideCard.swift) | 731 | 36 | 5 |
| [RailMap/Journeys/RideChooserView.swift](../RailMap/Journeys/RideChooserView.swift) | 100 | 3 | 1 |
| [RailMap/Journeys/RideDetailView.swift](../RailMap/Journeys/RideDetailView.swift) | 1528 | 63 | 3 |
| [RailMap/Journeys/TripTimeline.swift](../RailMap/Journeys/TripTimeline.swift) | 166 | 3 | 4 |
| [RailMap/Journeys/RideSheet.swift](../RailMap/Journeys/RideSheet.swift) | 307 | 27 | 21 |
| [RailMap/Journeys/RouteGlyph.swift](../RailMap/Journeys/RouteGlyph.swift) | 180 | 12 | 1 |
| [RailMap/Journeys/SearchPreferences.swift](../RailMap/Journeys/SearchPreferences.swift) | 14 | 4 | 3 |
| [RailMap/Journeys/SearchSuggestionChips.swift](../RailMap/Journeys/SearchSuggestionChips.swift) | 99 | 8 | 2 |
| [RailMap/Journeys/StopTimingStatus.swift](../RailMap/Journeys/StopTimingStatus.swift) | 105 | 13 | 5 |
| [RailMap/Journeys/TripNoteEditing.swift](../RailMap/Journeys/TripNoteEditing.swift) | 191 | 18 | 2 |
| [RailMap/Journeys/TripNotePlaceNaming.swift](../RailMap/Journeys/TripNotePlaceNaming.swift) | 28 | 3 | 2 |
| [RailMap/Journeys/TripNotesCard.swift](../RailMap/Journeys/TripNotesCard.swift) | 660 | 48 | 3 |

## editing

| 实现 | 行数 | 声明数 | 引用文件数 |
|---|---:|---:|---:|
| [RailMap/JourneyEditor/AddTripMenu.swift](../RailMap/JourneyEditor/AddTripMenu.swift) | 93 | 5 | 1 |
| [RailMap/JourneyEditor/AutoFilledStationLabel.swift](../RailMap/JourneyEditor/AutoFilledStationLabel.swift) | 16 | 2 | 2 |
| [RailMap/JourneyEditor/EditorAutofill.swift](../RailMap/JourneyEditor/EditorAutofill.swift) | 427 | 29 | 7 |
| [RailMap/JourneyEditor/EditorBindings.swift](../RailMap/JourneyEditor/EditorBindings.swift) | 16 | 2 | 2 |
| [RailMap/JourneyEditor/EditorDateTimeFields.swift](../RailMap/JourneyEditor/EditorDateTimeFields.swift) | 569 | 34 | 4 |
| [RailMap/JourneyEditor/EditorFields.swift](../RailMap/JourneyEditor/EditorFields.swift) | 154 | 17 | 7 |
| [RailMap/JourneyEditor/EditorFillDetailsSheet.swift](../RailMap/JourneyEditor/EditorFillDetailsSheet.swift) | 111 | 2 | 1 |
| [RailMap/JourneyEditor/EditorInsertionView.swift](../RailMap/JourneyEditor/EditorInsertionView.swift) | 330 | 16 | 1 |
| [RailMap/JourneyEditor/EditorLabels.swift](../RailMap/JourneyEditor/EditorLabels.swift) | 225 | 24 | 11 |
| [RailMap/JourneyEditor/EditorLineSearchView.swift](../RailMap/JourneyEditor/EditorLineSearchView.swift) | 280 | 9 | 1 |
| [RailMap/JourneyEditor/EditorQuickFillSection.swift](../RailMap/JourneyEditor/EditorQuickFillSection.swift) | 81 | 4 | 1 |
| [RailMap/JourneyEditor/EditorRouteComparison.swift](../RailMap/JourneyEditor/EditorRouteComparison.swift) | 91 | 6 | 4 |
| [RailMap/JourneyEditor/EditorRoutePlanning.swift](../RailMap/JourneyEditor/EditorRoutePlanning.swift) | 457 | 19 | 7 |
| [RailMap/JourneyEditor/EditorRouteSection.swift](../RailMap/JourneyEditor/EditorRouteSection.swift) | 763 | 29 | 1 |
| [RailMap/JourneyEditor/EditorSaveStatus.swift](../RailMap/JourneyEditor/EditorSaveStatus.swift) | 228 | 13 | 12 |
| [RailMap/JourneyEditor/EditorSectionHeading.swift](../RailMap/JourneyEditor/EditorSectionHeading.swift) | 73 | 8 | 12 |
| [RailMap/JourneyEditor/EditorServiceGuidance.swift](../RailMap/JourneyEditor/EditorServiceGuidance.swift) | 252 | 19 | 11 |
| [RailMap/JourneyEditor/EditorServiceSection.swift](../RailMap/JourneyEditor/EditorServiceSection.swift) | 202 | 5 | 1 |
| [RailMap/JourneyEditor/EditorStationFill.swift](../RailMap/JourneyEditor/EditorStationFill.swift) | 301 | 14 | 4 |
| [RailMap/JourneyEditor/EditorStationOrder.swift](../RailMap/JourneyEditor/EditorStationOrder.swift) | 151 | 13 | 8 |
| [RailMap/JourneyEditor/EditorStationsSection.swift](../RailMap/JourneyEditor/EditorStationsSection.swift) | 356 | 15 | 1 |
| [RailMap/JourneyEditor/EditorTimeSection.swift](../RailMap/JourneyEditor/EditorTimeSection.swift) | 201 | 8 | 1 |
| [RailMap/JourneyEditor/EditorTimetableApplication.swift](../RailMap/JourneyEditor/EditorTimetableApplication.swift) | 353 | 16 | 8 |
| [RailMap/JourneyEditor/EditorTripDetailsSection.swift](../RailMap/JourneyEditor/EditorTripDetailsSection.swift) | 224 | 12 | 1 |
| [RailMap/JourneyEditor/EditorValidation.swift](../RailMap/JourneyEditor/EditorValidation.swift) | 123 | 16 | 6 |
| [RailMap/JourneyEditor/JourneyCompletionRequest.swift](../RailMap/JourneyEditor/JourneyCompletionRequest.swift) | 33 | 3 | 1 |
| [RailMap/JourneyEditor/JourneyCompletionView.swift](../RailMap/JourneyEditor/JourneyCompletionView.swift) | 587 | 30 | 2 |
| [RailMap/JourneyEditor/JourneyEditing.swift](../RailMap/JourneyEditor/JourneyEditing.swift) | 137 | 9 | 7 |
| [RailMap/JourneyEditor/JourneyEditorDetails.swift](../RailMap/JourneyEditor/JourneyEditorDetails.swift) | 336 | 20 | 1 |
| [RailMap/JourneyEditor/JourneyEditorManualEntry.swift](../RailMap/JourneyEditor/JourneyEditorManualEntry.swift) | 225 | 18 | 6 |
| [RailMap/JourneyEditor/JourneyEditorSeed.swift](../RailMap/JourneyEditor/JourneyEditorSeed.swift) | 64 | 2 | 1 |
| [RailMap/JourneyEditor/JourneyEditorView.swift](../RailMap/JourneyEditor/JourneyEditorView.swift) | 833 | 35 | 7 |
| [RailMap/JourneyEditor/LocalLineServicesSection.swift](../RailMap/JourneyEditor/LocalLineServicesSection.swift) | 180 | 13 | 1 |
| [RailMap/JourneyEditor/NewTripStrings.swift](../RailMap/JourneyEditor/NewTripStrings.swift) | 812 | 1 | 1 |
| [RailMap/JourneyEditor/RouteRepairController.swift](../RailMap/JourneyEditor/RouteRepairController.swift) | 170 | 13 | 2 |
| [RailMap/JourneyEditor/ServiceRangeEditorView.swift](../RailMap/JourneyEditor/ServiceRangeEditorView.swift) | 211 | 14 | 1 |
| [RailMap/JourneyEditor/SharedSearchEngine.swift](../RailMap/JourneyEditor/SharedSearchEngine.swift) | 138 | 16 | 3 |
| [RailMap/JourneyEditor/StationPickerSearchController.swift](../RailMap/JourneyEditor/StationPickerSearchController.swift) | 195 | 17 | 1 |
| [RailMap/JourneyEditor/StationPickerView.swift](../RailMap/JourneyEditor/StationPickerView.swift) | 1095 | 79 | 8 |
| [RailMap/JourneyEditor/StopEditorView.swift](../RailMap/JourneyEditor/StopEditorView.swift) | 370 | 14 | 1 |
| [RailMap/JourneyEditor/TicketScanView.swift](../RailMap/JourneyEditor/TicketScanView.swift) | 208 | 18 | 1 |
| [RailMap/JourneyEditor/TripDraftModel.swift](../RailMap/JourneyEditor/TripDraftModel.swift) | 1453 | 102 | 20 |

## statistics-passport

| 实现 | 行数 | 声明数 | 引用文件数 |
|---|---:|---:|---:|
| [RailMap/Statistics/MileageStatisticsStore.swift](../RailMap/Statistics/MileageStatisticsStore.swift) | 1365 | 54 | 8 |
| [RailMap/Statistics/PassportCardStyle.swift](../RailMap/Statistics/PassportCardStyle.swift) | 322 | 27 | 3 |
| [RailMap/Statistics/PassportStatistics.swift](../RailMap/Statistics/PassportStatistics.swift) | 393 | 20 | 6 |
| [RailMap/Statistics/PassportTicketFace.swift](../RailMap/Statistics/PassportTicketFace.swift) | 920 | 47 | 3 |
| [RailMap/Statistics/PassportWorkspaceView.swift](../RailMap/Statistics/PassportWorkspaceView.swift) | 90 | 6 | 1 |
| [RailMap/Statistics/StatisticsArea.swift](../RailMap/Statistics/StatisticsArea.swift) | 246 | 27 | 5 |
| [RailMap/Statistics/StatisticsComponents.swift](../RailMap/Statistics/StatisticsComponents.swift) | 317 | 25 | 3 |
| [RailMap/Statistics/StatisticsDashboardContent.swift](../RailMap/Statistics/StatisticsDashboardContent.swift) | 1120 | 59 | 1 |
| [RailMap/Statistics/StatisticsFormatting.swift](../RailMap/Statistics/StatisticsFormatting.swift) | 259 | 31 | 10 |
| [RailMap/Statistics/StatisticsScopePicker.swift](../RailMap/Statistics/StatisticsScopePicker.swift) | 451 | 25 | 1 |
| [RailMap/Statistics/StatisticsShareImage.swift](../RailMap/Statistics/StatisticsShareImage.swift) | 194 | 8 | 1 |
| [RailMap/Statistics/StatisticsYearBar.swift](../RailMap/Statistics/StatisticsYearBar.swift) | 77 | 5 | 1 |
| [RailMap/Statistics/TicketJimon.swift](../RailMap/Statistics/TicketJimon.swift) | 275 | 12 | 1 |
| [RailMap/Statistics/TicketPalette.swift](../RailMap/Statistics/TicketPalette.swift) | 177 | 6 | 3 |

## timetable

| 实现 | 行数 | 声明数 | 引用文件数 |
|---|---:|---:|---:|
| [RailMap/Timetable/ServicePatternPickerView.swift](../RailMap/Timetable/ServicePatternPickerView.swift) | 514 | 29 | 1 |
| [RailMap/Timetable/ServiceSectionSummary.swift](../RailMap/Timetable/ServiceSectionSummary.swift) | 33 | 2 | 1 |
| [RailMap/Timetable/TimetableQuickMatchController.swift](../RailMap/Timetable/TimetableQuickMatchController.swift) | 150 | 14 | 1 |
| [RailMap/Timetable/TimetableQuickMatchView.swift](../RailMap/Timetable/TimetableQuickMatchView.swift) | 80 | 3 | 1 |
| [RailMap/Timetable/TimetableTripDetailView.swift](../RailMap/Timetable/TimetableTripDetailView.swift) | 207 | 6 | 1 |
| [RailMap/Timetable/TrainResearchView.swift](../RailMap/Timetable/TrainResearchView.swift) | 244 | 11 | 2 |

## import-data

| 实现 | 行数 | 声明数 | 引用文件数 |
|---|---:|---:|---:|
| [RailMap/Import/DataImportView.swift](../RailMap/Import/DataImportView.swift) | 550 | 23 | 4 |
| [RailMap/Import/DataManagerView.swift](../RailMap/Import/DataManagerView.swift) | 568 | 19 | 1 |
| [RailMap/Import/ImportFileReader.swift](../RailMap/Import/ImportFileReader.swift) | 43 | 4 | 2 |
| [RailMap/Import/ImportFlow.swift](../RailMap/Import/ImportFlow.swift) | 475 | 26 | 3 |
| [RailMap/Import/ImportPreflight.swift](../RailMap/Import/ImportPreflight.swift) | 18 | 3 | 1 |
| [RailMap/Import/SampleTripsView.swift](../RailMap/Import/SampleTripsView.swift) | 246 | 8 | 1 |
| [RailMap/Import/TextRecognizer.swift](../RailMap/Import/TextRecognizer.swift) | 115 | 9 | 2 |
| [RailMap/Import/TrainStoreDocument.swift](../RailMap/Import/TrainStoreDocument.swift) | 21 | 5 | 1 |
| [RailMap/Import/TransferGuideImport.swift](../RailMap/Import/TransferGuideImport.swift) | 486 | 24 | 1 |
| [RailMap/Import/TransferGuideImportView.swift](../RailMap/Import/TransferGuideImportView.swift) | 747 | 31 | 1 |
| [RailMap/Import/TransferGuideOCR.swift](../RailMap/Import/TransferGuideOCR.swift) | 463 | 25 | 2 |

## sharing

| 实现 | 行数 | 声明数 | 引用文件数 |
|---|---:|---:|---:|
| [RailMap/Sharing/ActivitySheet.swift](../RailMap/Sharing/ActivitySheet.swift) | 12 | 3 | 2 |
| [RailMap/Sharing/ShareArtifactWriter.swift](../RailMap/Sharing/ShareArtifactWriter.swift) | 79 | 6 | 1 |
| [RailMap/Sharing/ShareCard.swift](../RailMap/Sharing/ShareCard.swift) | 378 | 29 | 2 |
| [RailMap/Sharing/ShareCardBuilder.swift](../RailMap/Sharing/ShareCardBuilder.swift) | 209 | 8 | 1 |
| [RailMap/Sharing/ShareComposer.swift](../RailMap/Sharing/ShareComposer.swift) | 359 | 30 | 2 |

## map

| 实现 | 行数 | 声明数 | 引用文件数 |
|---|---:|---:|---:|
| [RailMap/Diagnostics/AppControl/AppControlIntrospection.swift](../RailMap/Diagnostics/AppControl/AppControlIntrospection.swift) | 497 | 15 | 1 |
| [RailMap/Diagnostics/AppleMapDatumProbe.swift](../RailMap/Diagnostics/AppleMapDatumProbe.swift) | 106 | 5 | 1 |
| [RailMap/Diagnostics/MapRenderDiagnostics.swift](../RailMap/Diagnostics/MapRenderDiagnostics.swift) | 113 | 14 | 2 |
| [RailMap/Diagnostics/ReduceMotionUITestProbe.swift](../RailMap/Diagnostics/ReduceMotionUITestProbe.swift) | 23 | 2 | 1 |
| [RailMap/Diagnostics/RouteStressHarness.swift](../RailMap/Diagnostics/RouteStressHarness.swift) | 391 | 30 | 2 |
| [RailMap/Diagnostics/TabClearanceDiagnostic.swift](../RailMap/Diagnostics/TabClearanceDiagnostic.swift) | 15 | 2 | 1 |
| [RailMap/Map/AppleMapDatum.swift](../RailMap/Map/AppleMapDatum.swift) | 81 | 9 | 7 |
| [RailMap/Map/BaseMapDimming.swift](../RailMap/Map/BaseMapDimming.swift) | 97 | 11 | 2 |
| [RailMap/Map/CompiledTripSource.swift](../RailMap/Map/CompiledTripSource.swift) | 255 | 20 | 1 |
| [RailMap/Map/Coordinate+MapKit.swift](../RailMap/Map/Coordinate+MapKit.swift) | 9 | 2 | 4 |
| [RailMap/Map/JourneyLabelAnnotationViews.swift](../RailMap/Map/JourneyLabelAnnotationViews.swift) | 40 | 4 | 2 |
| [RailMap/Map/JourneyLabelAnnotations.swift](../RailMap/Map/JourneyLabelAnnotations.swift) | 30 | 2 | 2 |
| [RailMap/Map/MapAnnotationReconciler.swift](../RailMap/Map/MapAnnotationReconciler.swift) | 306 | 22 | 2 |
| [RailMap/Map/MapControlBar.swift](../RailMap/Map/MapControlBar.swift) | 510 | 17 | 1 |
| [RailMap/Map/MapDateScope.swift](../RailMap/Map/MapDateScope.swift) | 67 | 6 | 3 |
| [RailMap/Map/MapInfoView.swift](../RailMap/Map/MapInfoView.swift) | 343 | 16 | 1 |
| [RailMap/Map/MapLayers.swift](../RailMap/Map/MapLayers.swift) | 102 | 3 | 3 |
| [RailMap/Map/MapLayersView.swift](../RailMap/Map/MapLayersView.swift) | 230 | 2 | 1 |
| [RailMap/Map/MapProjection.swift](../RailMap/Map/MapProjection.swift) | 94 | 5 | 6 |
| [RailMap/Map/MapRideMarkers.swift](../RailMap/Map/MapRideMarkers.swift) | 44 | 3 | 2 |
| [RailMap/Map/MapTapTestReport.swift](../RailMap/Map/MapTapTestReport.swift) | 12 | 1 | 2 |
| [RailMap/Map/MapTripNoteLayer.swift](../RailMap/Map/MapTripNoteLayer.swift) | 96 | 6 | 1 |
| [RailMap/Map/MetalRailHost.swift](../RailMap/Map/MetalRailHost.swift) | 1465 | 46 | 6 |
| [RailMap/Map/NetworkLineSheetView.swift](../RailMap/Map/NetworkLineSheetView.swift) | 144 | 7 | 1 |
| [RailMap/Map/RailMapController+FocusFrame.swift](../RailMap/Map/RailMapController+FocusFrame.swift) | 138 | 11 | 2 |
| [RailMap/Map/RailMapController.swift](../RailMap/Map/RailMapController.swift) | 988 | 77 | 20 |
| [RailMap/Map/RailMapCoordinator.swift](../RailMap/Map/RailMapCoordinator.swift) | 694 | 45 | 3 |
| [RailMap/Map/RailMapView.swift](../RailMap/Map/RailMapView.swift) | 454 | 14 | 2 |
| [RailMap/Map/RailwayLineCardView.swift](../RailMap/Map/RailwayLineCardView.swift) | 119 | 5 | 4 |
| [RailMap/Map/StationCardView.swift](../RailMap/Map/StationCardView.swift) | 476 | 26 | 4 |
| [RailMap/Map/TripNoteAnnotationViews.swift](../RailMap/Map/TripNoteAnnotationViews.swift) | 151 | 14 | 1 |
| [RailMap/Map/TripNoteAnnotations.swift](../RailMap/Map/TripNoteAnnotations.swift) | 96 | 10 | 6 |
| [RailMap/Map/TripNoteGeometry.swift](../RailMap/Map/TripNoteGeometry.swift) | 153 | 12 | 3 |
| [RailMap/Map/TripNotePickOverlay.swift](../RailMap/Map/TripNotePickOverlay.swift) | 212 | 11 | 1 |

## infrastructure

| 实现 | 行数 | 声明数 | 引用文件数 |
|---|---:|---:|---:|
| [RailMap/Infrastructure/Duration+Milliseconds.swift](../RailMap/Infrastructure/Duration+Milliseconds.swift) | 8 | 2 | 4 |
| [RailMap/Infrastructure/Network/DisplayNetworkCache.swift](../RailMap/Infrastructure/Network/DisplayNetworkCache.swift) | 80 | 10 | 3 |
| [RailMap/Infrastructure/Network/EditorCatalogLoading.swift](../RailMap/Infrastructure/Network/EditorCatalogLoading.swift) | 56 | 6 | 7 |
| [RailMap/Infrastructure/Network/JourneyStationAliases.swift](../RailMap/Infrastructure/Network/JourneyStationAliases.swift) | 21 | 2 | 5 |
| [RailMap/Infrastructure/Network/RailNetworkStore.swift](../RailMap/Infrastructure/Network/RailNetworkStore.swift) | 183 | 21 | 15 |
| [RailMap/Infrastructure/Network/RailSignpost.swift](../RailMap/Infrastructure/Network/RailSignpost.swift) | 125 | 7 | 10 |
| [RailMap/Infrastructure/Network/RegionCatalog.swift](../RailMap/Infrastructure/Network/RegionCatalog.swift) | 574 | 48 | 80 |
| [RailMap/Infrastructure/Network/RegionToday.swift](../RailMap/Infrastructure/Network/RegionToday.swift) | 50 | 2 | 1 |
| [RailMap/Infrastructure/Network/RouteBadgeIndex.swift](../RailMap/Infrastructure/Network/RouteBadgeIndex.swift) | 223 | 20 | 4 |
| [RailMap/Infrastructure/Network/StationPlaceStore.swift](../RailMap/Infrastructure/Network/StationPlaceStore.swift) | 303 | 17 | 2 |
| [RailMap/Infrastructure/Network/StationReadingsStore.swift](../RailMap/Infrastructure/Network/StationReadingsStore.swift) | 114 | 10 | 1 |
| [RailMap/Infrastructure/Persistence/BundledRegistry.swift](../RailMap/Infrastructure/Persistence/BundledRegistry.swift) | 279 | 29 | 7 |
| [RailMap/Infrastructure/Persistence/MergedStore.swift](../RailMap/Infrastructure/Persistence/MergedStore.swift) | 191 | 12 | 3 |
| [RailMap/Infrastructure/Persistence/RailPackStore.swift](../RailMap/Infrastructure/Persistence/RailPackStore.swift) | 341 | 38 | 12 |
| [RailMap/Infrastructure/Persistence/RiddenRouteStore.swift](../RailMap/Infrastructure/Persistence/RiddenRouteStore.swift) | 315 | 38 | 28 |
| [RailMap/Infrastructure/Persistence/RideLibrary.swift](../RailMap/Infrastructure/Persistence/RideLibrary.swift) | 460 | 29 | 16 |
| [RailMap/Infrastructure/Persistence/RidePersistenceQueue.swift](../RailMap/Infrastructure/Persistence/RidePersistenceQueue.swift) | 21 | 2 | 1 |
| [RailMap/Infrastructure/Persistence/RideStorage.swift](../RailMap/Infrastructure/Persistence/RideStorage.swift) | 406 | 37 | 2 |
| [RailMap/Infrastructure/Persistence/SampleLegacyRideIDs.swift](../RailMap/Infrastructure/Persistence/SampleLegacyRideIDs.swift) | 30 | 3 | 2 |
| [RailMap/Infrastructure/Persistence/UserTripTileStore.swift](../RailMap/Infrastructure/Persistence/UserTripTileStore.swift) | 428 | 25 | 5 |
| [RailMap/Infrastructure/Subscription/ChatGPTSubscriptionAuth.swift](../RailMap/Infrastructure/Subscription/ChatGPTSubscriptionAuth.swift) | 791 | 51 | 3 |
| [RailMap/Infrastructure/Subscription/ChatGPTSubscriptionService.swift](../RailMap/Infrastructure/Subscription/ChatGPTSubscriptionService.swift) | 165 | 12 | 2 |

## localization

| 实现 | 行数 | 声明数 | 引用文件数 |
|---|---:|---:|---:|
| [RailMap/Localization/AppLocalization.swift](../RailMap/Localization/AppLocalization.swift) | 337 | 24 | 88 |
| [RailMap/Localization/AppStrings.swift](../RailMap/Localization/AppStrings.swift) | 148 | 7 | 15 |
| [RailMap/Localization/BracketedStationText.swift](../RailMap/Localization/BracketedStationText.swift) | 46 | 5 | 4 |
| [RailMap/Localization/ClockStrings.swift](../RailMap/Localization/ClockStrings.swift) | 63 | 1 | 1 |
| [RailMap/Localization/DataStrings.swift](../RailMap/Localization/DataStrings.swift) | 505 | 1 | 1 |
| [RailMap/Localization/EditorStrings.swift](../RailMap/Localization/EditorStrings.swift) | 1744 | 1 | 1 |
| [RailMap/Localization/JourneyCompletionStrings.swift](../RailMap/Localization/JourneyCompletionStrings.swift) | 75 | 1 | 1 |
| [RailMap/Localization/JourneyGroupStrings.swift](../RailMap/Localization/JourneyGroupStrings.swift) | 203 | 1 | 1 |
| [RailMap/Localization/JourneyShareStrings.swift](../RailMap/Localization/JourneyShareStrings.swift) | 100 | 1 | 1 |
| [RailMap/Localization/JourneyStrings.swift](../RailMap/Localization/JourneyStrings.swift) | 517 | 1 | 1 |
| [RailMap/Localization/LocalJourneyStrings.swift](../RailMap/Localization/LocalJourneyStrings.swift) | 29 | 1 | 1 |
| [RailMap/Localization/RouteGuideStrings.swift](../RailMap/Localization/RouteGuideStrings.swift) | 333 | 1 | 1 |
| [RailMap/Localization/ShellStrings.swift](../RailMap/Localization/ShellStrings.swift) | 742 | 1 | 1 |
| [RailMap/Localization/StationCardStrings.swift](../RailMap/Localization/StationCardStrings.swift) | 93 | 1 | 1 |
| [RailMap/Localization/StationNaming.swift](../RailMap/Localization/StationNaming.swift) | 296 | 15 | 11 |
| [RailMap/Localization/StatisticsStrings.swift](../RailMap/Localization/StatisticsStrings.swift) | 631 | 1 | 1 |
| [RailMap/Localization/TicketScanStrings.swift](../RailMap/Localization/TicketScanStrings.swift) | 57 | 1 | 1 |
| [RailMap/Localization/TransferGuideStrings.swift](../RailMap/Localization/TransferGuideStrings.swift) | 328 | 1 | 1 |
| [RailMap/Localization/TripNoteStrings.swift](../RailMap/Localization/TripNoteStrings.swift) | 141 | 1 | 1 |

## settings

| 实现 | 行数 | 声明数 | 引用文件数 |
|---|---:|---:|---:|
| [RailMap/Settings/DisplaySettings.swift](../RailMap/Settings/DisplaySettings.swift) | 283 | 10 | 15 |
| [RailMap/Settings/SettingsView.swift](../RailMap/Settings/SettingsView.swift) | 635 | 23 | 1 |

## shared-design

| 实现 | 行数 | 声明数 | 引用文件数 |
|---|---:|---:|---:|
| [RailMap/Design/AppTypographyPolicy.swift](../RailMap/Design/AppTypographyPolicy.swift) | 106 | 10 | 4 |
| [RailMap/Design/ControlSizing.swift](../RailMap/Design/ControlSizing.swift) | 129 | 24 | 24 |
| [RailMap/Design/DockedCard.swift](../RailMap/Design/DockedCard.swift) | 85 | 10 | 1 |
| [RailMap/Design/GlassStyle.swift](../RailMap/Design/GlassStyle.swift) | 222 | 26 | 49 |
| [RailMap/Design/HexColor.swift](../RailMap/Design/HexColor.swift) | 72 | 6 | 10 |
| [RailMap/Design/OperatorBadge.swift](../RailMap/Design/OperatorBadge.swift) | 263 | 11 | 1 |
| [RailMap/Design/RailChoiceRow.swift](../RailMap/Design/RailChoiceRow.swift) | 49 | 6 | 1 |
| [RailMap/Design/RailMotion.swift](../RailMap/Design/RailMotion.swift) | 167 | 26 | 43 |
| [RailMap/Design/RailSheetChrome.swift](../RailMap/Design/RailSheetChrome.swift) | 141 | 14 | 22 |
| [RailMap/Design/RailSpacing.swift](../RailMap/Design/RailSpacing.swift) | 51 | 3 | 68 |
| [RailMap/Design/RailStatusLabel.swift](../RailMap/Design/RailStatusLabel.swift) | 85 | 11 | 26 |
| [RailMap/Design/RailStyle.swift](../RailMap/Design/RailStyle.swift) | 333 | 8 | 11 |
| [RailMap/Design/RailType.swift](../RailMap/Design/RailType.swift) | 35 | 5 | 42 |
| [RailMap/Design/RouteLogoSquare.swift](../RailMap/Design/RouteLogoSquare.swift) | 239 | 13 | 5 |
| [RailMap/Design/ScrollableIfNeeded.swift](../RailMap/Design/ScrollableIfNeeded.swift) | 10 | 2 | 2 |
| [RailMap/Menus/RailMenuBuilders.swift](../RailMap/Menus/RailMenuBuilders.swift) | 26 | 3 | 6 |

## RailCore

| 实现 | 行数 | 声明数 | 引用文件数 |
|---|---:|---:|---:|
| [RailKit/Sources/RailCore/Data/CompactPackage.swift](../RailKit/Sources/RailCore/Data/CompactPackage.swift) | 525 | 42 | 29 |
| [RailKit/Sources/RailCore/Data/DatasetManifestIndex.swift](../RailKit/Sources/RailCore/Data/DatasetManifestIndex.swift) | 51 | 6 | 0 |
| [RailKit/Sources/RailCore/Data/RailResourceRevisions.swift](../RailKit/Sources/RailCore/Data/RailResourceRevisions.swift) | 96 | 9 | 0 |
| [RailKit/Sources/RailCore/Editor/EditableRouteSections.swift](../RailKit/Sources/RailCore/Editor/EditableRouteSections.swift) | 42 | 2 | 2 |
| [RailKit/Sources/RailCore/Editor/EditorAIEligibility.swift](../RailKit/Sources/RailCore/Editor/EditorAIEligibility.swift) | 11 | 1 | 1 |
| [RailKit/Sources/RailCore/Editor/EditorCatalog.swift](../RailKit/Sources/RailCore/Editor/EditorCatalog.swift) | 1138 | 86 | 30 |
| [RailKit/Sources/RailCore/Editor/EditorTime.swift](../RailKit/Sources/RailCore/Editor/EditorTime.swift) | 280 | 24 | 13 |
| [RailKit/Sources/RailCore/Editor/LocalJourneyAutofill.swift](../RailKit/Sources/RailCore/Editor/LocalJourneyAutofill.swift) | 100 | 5 | 5 |
| [RailKit/Sources/RailCore/Editor/RailwayRouteEditing.swift](../RailKit/Sources/RailCore/Editor/RailwayRouteEditing.swift) | 329 | 21 | 7 |
| [RailKit/Sources/RailCore/Editor/RouteSectionServiceEditing.swift](../RailKit/Sources/RailCore/Editor/RouteSectionServiceEditing.swift) | 101 | 10 | 2 |
| [RailKit/Sources/RailCore/Editor/TicketReading/TicketParser.swift](../RailKit/Sources/RailCore/Editor/TicketReading/TicketParser.swift) | 231 | 26 | 4 |
| [RailKit/Sources/RailCore/Editor/TicketReading/TicketParserJP.swift](../RailKit/Sources/RailCore/Editor/TicketReading/TicketParserJP.swift) | 213 | 12 | 1 |
| [RailKit/Sources/RailCore/Editor/TicketReading/TicketParserTW.swift](../RailKit/Sources/RailCore/Editor/TicketReading/TicketParserTW.swift) | 176 | 11 | 1 |
| [RailKit/Sources/RailCore/Editor/TicketReading/TicketReadingDraft.swift](../RailKit/Sources/RailCore/Editor/TicketReading/TicketReadingDraft.swift) | 57 | 5 | 1 |
| [RailKit/Sources/RailCore/Editor/TicketReading/TicketReadingResult.swift](../RailKit/Sources/RailCore/Editor/TicketReading/TicketReadingResult.swift) | 97 | 12 | 9 |
| [RailKit/Sources/RailCore/Editor/TicketReading/TicketServiceType.swift](../RailKit/Sources/RailCore/Editor/TicketReading/TicketServiceType.swift) | 47 | 3 | 2 |
| [RailKit/Sources/RailCore/Editor/TripInference.swift](../RailKit/Sources/RailCore/Editor/TripInference.swift) | 274 | 17 | 2 |
| [RailKit/Sources/RailCore/History/PhysicalRailJunctionRegistry.swift](../RailKit/Sources/RailCore/History/PhysicalRailJunctionRegistry.swift) | 135 | 18 | 1 |
| [RailKit/Sources/RailCore/History/RailHistory.swift](../RailKit/Sources/RailCore/History/RailHistory.swift) | 856 | 50 | 5 |
| [RailKit/Sources/RailCore/History/RailHistoryStations.swift](../RailKit/Sources/RailCore/History/RailHistoryStations.swift) | 124 | 8 | 7 |
| [RailKit/Sources/RailCore/Identity/JapaneseRailNames.swift](../RailKit/Sources/RailCore/Identity/JapaneseRailNames.swift) | 21 | 2 | 8 |
| [RailKit/Sources/RailCore/Identity/Localization.swift](../RailKit/Sources/RailCore/Identity/Localization.swift) | 798 | 55 | 37 |
| [RailKit/Sources/RailCore/Identity/OperatorBranding.swift](../RailKit/Sources/RailCore/Identity/OperatorBranding.swift) | 788 | 26 | 14 |
| [RailKit/Sources/RailCore/Identity/OperatorIdentity.swift](../RailKit/Sources/RailCore/Identity/OperatorIdentity.swift) | 154 | 16 | 9 |
| [RailKit/Sources/RailCore/Identity/RegistryBundle.swift](../RailKit/Sources/RailCore/Identity/RegistryBundle.swift) | 444 | 35 | 7 |
| [RailKit/Sources/RailCore/Identity/RegistryIdentity.swift](../RailKit/Sources/RailCore/Identity/RegistryIdentity.swift) | 1027 | 87 | 35 |
| [RailKit/Sources/RailCore/Identity/StationNameParts.swift](../RailKit/Sources/RailCore/Identity/StationNameParts.swift) | 145 | 16 | 9 |
| [RailKit/Sources/RailCore/Identity/TrainServiceBranding.swift](../RailKit/Sources/RailCore/Identity/TrainServiceBranding.swift) | 406 | 30 | 11 |
| [RailKit/Sources/RailCore/Import/ChatGPTSubscriptionProtocol.swift](../RailKit/Sources/RailCore/Import/ChatGPTSubscriptionProtocol.swift) | 502 | 41 | 3 |
| [RailKit/Sources/RailCore/Import/ImportEngine.swift](../RailKit/Sources/RailCore/Import/ImportEngine.swift) | 919 | 39 | 2 |
| [RailKit/Sources/RailCore/Import/JREastGuide.swift](../RailKit/Sources/RailCore/Import/JREastGuide.swift) | 487 | 23 | 2 |
| [RailKit/Sources/RailCore/Import/JourneyCompletion.swift](../RailKit/Sources/RailCore/Import/JourneyCompletion.swift) | 1370 | 81 | 4 |
| [RailKit/Sources/RailCore/Import/JourneyTextImport.swift](../RailKit/Sources/RailCore/Import/JourneyTextImport.swift) | 469 | 31 | 1 |
| [RailKit/Sources/RailCore/Import/StationReference.swift](../RailKit/Sources/RailCore/Import/StationReference.swift) | 188 | 13 | 5 |
| [RailKit/Sources/RailCore/Import/StationReferenceResolution.swift](../RailKit/Sources/RailCore/Import/StationReferenceResolution.swift) | 216 | 12 | 7 |
| [RailKit/Sources/RailCore/Import/TransferGuide.swift](../RailKit/Sources/RailCore/Import/TransferGuide.swift) | 1300 | 70 | 9 |
| [RailKit/Sources/RailCore/Import/TransferGuideText.swift](../RailKit/Sources/RailCore/Import/TransferGuideText.swift) | 920 | 39 | 4 |
| [RailKit/Sources/RailCore/Import/TransferGuideTrains.swift](../RailKit/Sources/RailCore/Import/TransferGuideTrains.swift) | 514 | 23 | 1 |
| [RailKit/Sources/RailCore/Journeys/CanonicalTrainStoreJSON.swift](../RailKit/Sources/RailCore/Journeys/CanonicalTrainStoreJSON.swift) | 125 | 6 | 2 |
| [RailKit/Sources/RailCore/Journeys/JourneyEnglishName.swift](../RailKit/Sources/RailCore/Journeys/JourneyEnglishName.swift) | 66 | 4 | 1 |
| [RailKit/Sources/RailCore/Journeys/JourneyGroup.swift](../RailKit/Sources/RailCore/Journeys/JourneyGroup.swift) | 91 | 18 | 16 |
| [RailKit/Sources/RailCore/Journeys/RecordedRouteMapping.swift](../RailKit/Sources/RailCore/Journeys/RecordedRouteMapping.swift) | 89 | 6 | 12 |
| [RailKit/Sources/RailCore/Journeys/RiddenLineSequence.swift](../RailKit/Sources/RailCore/Journeys/RiddenLineSequence.swift) | 487 | 23 | 7 |
| [RailKit/Sources/RailCore/Journeys/RideHistorySuggestions.swift](../RailKit/Sources/RailCore/Journeys/RideHistorySuggestions.swift) | 79 | 5 | 2 |
| [RailKit/Sources/RailCore/Journeys/RideLedger.swift](../RailKit/Sources/RailCore/Journeys/RideLedger.swift) | 114 | 8 | 8 |
| [RailKit/Sources/RailCore/Journeys/ServiceCaption.swift](../RailKit/Sources/RailCore/Journeys/ServiceCaption.swift) | 115 | 6 | 3 |
| [RailKit/Sources/RailCore/Journeys/StopCallEvidence.swift](../RailKit/Sources/RailCore/Journeys/StopCallEvidence.swift) | 34 | 3 | 1 |
| [RailKit/Sources/RailCore/Journeys/StoreOperations.swift](../RailKit/Sources/RailCore/Journeys/StoreOperations.swift) | 766 | 33 | 7 |
| [RailKit/Sources/RailCore/Journeys/Train.swift](../RailKit/Sources/RailCore/Journeys/Train.swift) | 3039 | 173 | 143 |
| [RailKit/Sources/RailCore/Journeys/TripDetails.swift](../RailKit/Sources/RailCore/Journeys/TripDetails.swift) | 228 | 24 | 6 |
| [RailKit/Sources/RailCore/Journeys/TripNote.swift](../RailKit/Sources/RailCore/Journeys/TripNote.swift) | 517 | 49 | 15 |
| [RailKit/Sources/RailCore/Journeys/TripNoteRoute.swift](../RailKit/Sources/RailCore/Journeys/TripNoteRoute.swift) | 227 | 17 | 1 |
| [RailKit/Sources/RailCore/Regions/RegionConnectivity.swift](../RailKit/Sources/RailCore/Regions/RegionConnectivity.swift) | 99 | 14 | 4 |
| [RailKit/Sources/RailCore/Rendering/DisplayLiteralSpans.swift](../RailKit/Sources/RailCore/Rendering/DisplayLiteralSpans.swift) | 159 | 17 | 1 |
| [RailKit/Sources/RailCore/Rendering/FadeTickThrottle.swift](../RailKit/Sources/RailCore/Rendering/FadeTickThrottle.swift) | 29 | 5 | 0 |
| [RailKit/Sources/RailCore/Rendering/Grooming.swift](../RailKit/Sources/RailCore/Rendering/Grooming.swift) | 338 | 14 | 1 |
| [RailKit/Sources/RailCore/Rendering/RailStrokeTokens.swift](../RailKit/Sources/RailCore/Rendering/RailStrokeTokens.swift) | 75 | 4 | 1 |
| [RailKit/Sources/RailCore/Rendering/RiddenCategoryVisibility.swift](../RailKit/Sources/RailCore/Rendering/RiddenCategoryVisibility.swift) | 28 | 4 | 0 |
| [RailKit/Sources/RailCore/Rendering/RideMarkerVisibility.swift](../RailKit/Sources/RailCore/Rendering/RideMarkerVisibility.swift) | 46 | 3 | 0 |
| [RailKit/Sources/RailCore/Rendering/ScreenPolylineThinning.swift](../RailKit/Sources/RailCore/Rendering/ScreenPolylineThinning.swift) | 56 | 3 | 0 |
| [RailKit/Sources/RailCore/Rendering/StationDisplay.swift](../RailKit/Sources/RailCore/Rendering/StationDisplay.swift) | 1087 | 51 | 6 |
| [RailKit/Sources/RailCore/Rendering/StationVisibility.swift](../RailKit/Sources/RailCore/Rendering/StationVisibility.swift) | 124 | 3 | 1 |
| [RailKit/Sources/RailCore/Rendering/StrokeProjection.swift](../RailKit/Sources/RailCore/Rendering/StrokeProjection.swift) | 142 | 13 | 2 |
| [RailKit/Sources/RailCore/Rendering/Visibility.swift](../RailKit/Sources/RailCore/Rendering/Visibility.swift) | 68 | 6 | 2 |
| [RailKit/Sources/RailCore/Routing/CompiledTrip.swift](../RailKit/Sources/RailCore/Routing/CompiledTrip.swift) | 205 | 21 | 9 |
| [RailKit/Sources/RailCore/Routing/CompiledTripAdapter.swift](../RailKit/Sources/RailCore/Routing/CompiledTripAdapter.swift) | 32 | 12 | 4 |
| [RailKit/Sources/RailCore/Routing/JapanRoutePolicy.swift](../RailKit/Sources/RailCore/Routing/JapanRoutePolicy.swift) | 66 | 7 | 4 |
| [RailKit/Sources/RailCore/Routing/LocalJourneySearch.swift](../RailKit/Sources/RailCore/Routing/LocalJourneySearch.swift) | 498 | 25 | 6 |
| [RailKit/Sources/RailCore/Routing/PackTripSolver.swift](../RailKit/Sources/RailCore/Routing/PackTripSolver.swift) | 2619 | 102 | 5 |
| [RailKit/Sources/RailCore/Routing/PairedTracks.swift](../RailKit/Sources/RailCore/Routing/PairedTracks.swift) | 201 | 18 | 1 |
| [RailKit/Sources/RailCore/Routing/RailwayDirection.swift](../RailKit/Sources/RailCore/Routing/RailwayDirection.swift) | 77 | 6 | 8 |
| [RailKit/Sources/RailCore/Routing/RailwayRouteChoices.swift](../RailKit/Sources/RailCore/Routing/RailwayRouteChoices.swift) | 136 | 11 | 13 |
| [RailKit/Sources/RailCore/Routing/RecordedRouteAdmission.swift](../RailKit/Sources/RailCore/Routing/RecordedRouteAdmission.swift) | 193 | 14 | 2 |
| [RailKit/Sources/RailCore/Routing/RouteGraph.swift](../RailKit/Sources/RailCore/Routing/RouteGraph.swift) | 379 | 42 | 14 |
| [RailKit/Sources/RailCore/Routing/RouteRepair.swift](../RailKit/Sources/RailCore/Routing/RouteRepair.swift) | 166 | 12 | 6 |
| [RailKit/Sources/RailCore/Routing/RouteRepairFlow.swift](../RailKit/Sources/RailCore/Routing/RouteRepairFlow.swift) | 115 | 10 | 1 |
| [RailKit/Sources/RailCore/Routing/RouteSolveLimiter.swift](../RailKit/Sources/RailCore/Routing/RouteSolveLimiter.swift) | 93 | 11 | 0 |
| [RailKit/Sources/RailCore/Routing/SectionProblem.swift](../RailKit/Sources/RailCore/Routing/SectionProblem.swift) | 19 | 3 | 0 |
| [RailKit/Sources/RailCore/Routing/SolverRegistryInput.swift](../RailKit/Sources/RailCore/Routing/SolverRegistryInput.swift) | 201 | 15 | 5 |
| [RailKit/Sources/RailCore/Routing/StateWaiters.swift](../RailKit/Sources/RailCore/Routing/StateWaiters.swift) | 46 | 6 | 1 |
| [RailKit/Sources/RailCore/Routing/TokyoConventionalRouteInference.swift](../RailKit/Sources/RailCore/Routing/TokyoConventionalRouteInference.swift) | 163 | 10 | 1 |
| [RailKit/Sources/RailCore/Routing/TravelDirection.swift](../RailKit/Sources/RailCore/Routing/TravelDirection.swift) | 328 | 25 | 2 |
| [RailKit/Sources/RailCore/Routing/TripConnectivity.swift](../RailKit/Sources/RailCore/Routing/TripConnectivity.swift) | 193 | 20 | 5 |
| [RailKit/Sources/RailCore/Routing/TripRoutePlanner.swift](../RailKit/Sources/RailCore/Routing/TripRoutePlanner.swift) | 539 | 18 | 12 |
| [RailKit/Sources/RailCore/Routing/TripRouteSections.swift](../RailKit/Sources/RailCore/Routing/TripRouteSections.swift) | 218 | 11 | 2 |
| [RailKit/Sources/RailCore/Search/RecentSearchRecordGate.swift](../RailKit/Sources/RailCore/Search/RecentSearchRecordGate.swift) | 63 | 10 | 1 |
| [RailKit/Sources/RailCore/Search/RecentSearchStore.swift](../RailKit/Sources/RailCore/Search/RecentSearchStore.swift) | 52 | 7 | 3 |
| [RailKit/Sources/RailCore/Search/SearchAPI.swift](../RailKit/Sources/RailCore/Search/SearchAPI.swift) | 393 | 41 | 13 |
| [RailKit/Sources/RailCore/Search/SearchChipKind.swift](../RailKit/Sources/RailCore/Search/SearchChipKind.swift) | 15 | 2 | 1 |
| [RailKit/Sources/RailCore/Search/SearchEngine.swift](../RailKit/Sources/RailCore/Search/SearchEngine.swift) | 83 | 8 | 2 |
| [RailKit/Sources/RailCore/Search/SearchIndex.swift](../RailKit/Sources/RailCore/Search/SearchIndex.swift) | 329 | 24 | 8 |
| [RailKit/Sources/RailCore/Search/SearchIndexBuilder.swift](../RailKit/Sources/RailCore/Search/SearchIndexBuilder.swift) | 336 | 21 | 5 |
| [RailKit/Sources/RailCore/Search/SearchKeywords.swift](../RailKit/Sources/RailCore/Search/SearchKeywords.swift) | 106 | 6 | 3 |
| [RailKit/Sources/RailCore/Search/SearchMatching.swift](../RailKit/Sources/RailCore/Search/SearchMatching.swift) | 124 | 6 | 3 |
| [RailKit/Sources/RailCore/Search/SearchNormalizer.swift](../RailKit/Sources/RailCore/Search/SearchNormalizer.swift) | 586 | 32 | 6 |
| [RailKit/Sources/RailCore/Search/SearchQueryRunner.swift](../RailKit/Sources/RailCore/Search/SearchQueryRunner.swift) | 683 | 33 | 2 |
| [RailKit/Sources/RailCore/Search/SearchReadingProvider.swift](../RailKit/Sources/RailCore/Search/SearchReadingProvider.swift) | 42 | 8 | 3 |
| [RailKit/Sources/RailCore/Stations/NearbyStations.swift](../RailKit/Sources/RailCore/Stations/NearbyStations.swift) | 32 | 4 | 1 |
| [RailKit/Sources/RailCore/Stations/RailIntervalCodes.swift](../RailKit/Sources/RailCore/Stations/RailIntervalCodes.swift) | 56 | 5 | 7 |
| [RailKit/Sources/RailCore/Stations/StationCodeAliases.swift](../RailKit/Sources/RailCore/Stations/StationCodeAliases.swift) | 42 | 2 | 8 |
| [RailKit/Sources/RailCore/Stations/StationIndex.swift](../RailKit/Sources/RailCore/Stations/StationIndex.swift) | 169 | 16 | 3 |
| [RailKit/Sources/RailCore/Stations/StationLabel.swift](../RailKit/Sources/RailCore/Stations/StationLabel.swift) | 328 | 30 | 10 |
| [RailKit/Sources/RailCore/Stations/Stations.swift](../RailKit/Sources/RailCore/Stations/Stations.swift) | 1092 | 74 | 7 |
| [RailKit/Sources/RailCore/Statistics/Statistics.swift](../RailKit/Sources/RailCore/Statistics/Statistics.swift) | 2153 | 127 | 16 |
| [RailKit/Sources/RailCore/Timetable/JapanThroughServices.swift](../RailKit/Sources/RailCore/Timetable/JapanThroughServices.swift) | 613 | 42 | 4 |
| [RailKit/Sources/RailCore/Timetable/LineServiceCatalog.swift](../RailKit/Sources/RailCore/Timetable/LineServiceCatalog.swift) | 190 | 18 | 2 |
| [RailKit/Sources/RailCore/Timetable/ServicePatternBrowsePolicy.swift](../RailKit/Sources/RailCore/Timetable/ServicePatternBrowsePolicy.swift) | 361 | 23 | 2 |
| [RailKit/Sources/RailCore/Timetable/TimetableKnowledgeQuery.swift](../RailKit/Sources/RailCore/Timetable/TimetableKnowledgeQuery.swift) | 145 | 8 | 2 |
| [RailKit/Sources/RailCore/Timetable/TimetablePhysicalRouteMatch.swift](../RailKit/Sources/RailCore/Timetable/TimetablePhysicalRouteMatch.swift) | 592 | 36 | 2 |
| [RailKit/Sources/RailCore/Timetable/TimetableSearch.swift](../RailKit/Sources/RailCore/Timetable/TimetableSearch.swift) | 102 | 6 | 3 |
| [RailKit/Sources/RailCore/Timetable/TimetableServiceDayContext.swift](../RailKit/Sources/RailCore/Timetable/TimetableServiceDayContext.swift) | 27 | 5 | 1 |
| [RailKit/Sources/RailCore/Timetable/TimetableTicketMatch.swift](../RailKit/Sources/RailCore/Timetable/TimetableTicketMatch.swift) | 78 | 5 | 2 |
| [RailKit/Sources/RailCore/Timetable/TimetableTripMatch.swift](../RailKit/Sources/RailCore/Timetable/TimetableTripMatch.swift) | 55 | 3 | 1 |
| [RailKit/Sources/RailCore/Timetable/TrainNumberParser.swift](../RailKit/Sources/RailCore/Timetable/TrainNumberParser.swift) | 78 | 4 | 3 |
| [RailKit/Sources/RailCore/Timetable/TrainPatternLookup.swift](../RailKit/Sources/RailCore/Timetable/TrainPatternLookup.swift) | 322 | 24 | 2 |
| [RailKit/Sources/RailCore/Timetable/TrainPatternVariants.swift](../RailKit/Sources/RailCore/Timetable/TrainPatternVariants.swift) | 364 | 34 | 4 |
| [RailKit/Sources/RailCore/Timetable/TrainPatternVariantsValidator.swift](../RailKit/Sources/RailCore/Timetable/TrainPatternVariantsValidator.swift) | 392 | 20 | 0 |
| [RailKit/Sources/RailCore/Timetable/TrainServicePatterns.swift](../RailKit/Sources/RailCore/Timetable/TrainServicePatterns.swift) | 678 | 48 | 14 |
| [RailKit/Sources/RailCore/Timetable/TrainTimetableDatabase+RollingStock.swift](../RailKit/Sources/RailCore/Timetable/TrainTimetableDatabase+RollingStock.swift) | 58 | 7 | 1 |
| [RailKit/Sources/RailCore/Timetable/TrainTimetableDatabase.swift](../RailKit/Sources/RailCore/Timetable/TrainTimetableDatabase.swift) | 1532 | 110 | 18 |
| [RailKit/Sources/RailCore/Utilities/BinaryHeap.swift](../RailKit/Sources/RailCore/Utilities/BinaryHeap.swift) | 57 | 8 | 2 |
| [RailKit/Sources/RailCore/Utilities/CivilDate.swift](../RailKit/Sources/RailCore/Utilities/CivilDate.swift) | 52 | 5 | 4 |
| [RailKit/Sources/RailCore/Utilities/Coordinates.swift](../RailKit/Sources/RailCore/Utilities/Coordinates.swift) | 68 | 9 | 41 |
| [RailKit/Sources/RailCore/Utilities/Dates.swift](../RailKit/Sources/RailCore/Utilities/Dates.swift) | 824 | 45 | 57 |
| [RailKit/Sources/RailCore/Utilities/GCJ02.swift](../RailKit/Sources/RailCore/Utilities/GCJ02.swift) | 70 | 5 | 2 |
| [RailKit/Sources/RailCore/Utilities/Geometry.swift](../RailKit/Sources/RailCore/Utilities/Geometry.swift) | 130 | 6 | 5 |
| [RailKit/Sources/RailCore/Utilities/JSMath.swift](../RailKit/Sources/RailCore/Utilities/JSMath.swift) | 174 | 8 | 2 |
| [RailKit/Sources/RailCore/Utilities/JSNumber.swift](../RailKit/Sources/RailCore/Utilities/JSNumber.swift) | 164 | 7 | 12 |
| [RailKit/Sources/RailCore/Utilities/JSString.swift](../RailKit/Sources/RailCore/Utilities/JSString.swift) | 153 | 7 | 12 |
| [RailKit/Sources/RailCore/Utilities/JourneyClock.swift](../RailKit/Sources/RailCore/Utilities/JourneyClock.swift) | 156 | 12 | 3 |
| [RailKit/Sources/RailCore/Utilities/RegionClock.swift](../RailKit/Sources/RailCore/Utilities/RegionClock.swift) | 407 | 21 | 21 |
| [RailKit/Sources/RailCore/Utilities/ResourceProfile.swift](../RailKit/Sources/RailCore/Utilities/ResourceProfile.swift) | 126 | 14 | 3 |
| [RailKit/Sources/RailCore/Utilities/SearchFold.swift](../RailKit/Sources/RailCore/Utilities/SearchFold.swift) | 139 | 9 | 7 |
| [RailKit/Sources/RailCore/Utilities/SignpostRecorder.swift](../RailKit/Sources/RailCore/Utilities/SignpostRecorder.swift) | 116 | 15 | 4 |

## RailPresentation

| 实现 | 行数 | 声明数 | 引用文件数 |
|---|---:|---:|---:|
| [RailKit/Sources/RailPresentation/Editing/CatalogLinePreferenceMapping.swift](../RailKit/Sources/RailPresentation/Editing/CatalogLinePreferenceMapping.swift) | 89 | 4 | 1 |
| [RailKit/Sources/RailPresentation/Editing/DraftMapSnapshot.swift](../RailKit/Sources/RailPresentation/Editing/DraftMapSnapshot.swift) | 51 | 5 | 5 |
| [RailKit/Sources/RailPresentation/Journeys/JourneyDetailSnapshot.swift](../RailKit/Sources/RailPresentation/Journeys/JourneyDetailSnapshot.swift) | 25 | 3 | 1 |
| [RailKit/Sources/RailPresentation/Journeys/JourneyGroupTripFilter.swift](../RailKit/Sources/RailPresentation/Journeys/JourneyGroupTripFilter.swift) | 127 | 18 | 1 |
| [RailKit/Sources/RailPresentation/Journeys/JourneyLineText.swift](../RailKit/Sources/RailPresentation/Journeys/JourneyLineText.swift) | 79 | 8 | 4 |
| [RailKit/Sources/RailPresentation/Journeys/JourneyPresentation.swift](../RailKit/Sources/RailPresentation/Journeys/JourneyPresentation.swift) | 253 | 18 | 11 |
| [RailKit/Sources/RailPresentation/Journeys/JourneyPresentationResolver.swift](../RailKit/Sources/RailPresentation/Journeys/JourneyPresentationResolver.swift) | 529 | 25 | 3 |
| [RailKit/Sources/RailPresentation/Journeys/JourneyRouteIdentity.swift](../RailKit/Sources/RailPresentation/Journeys/JourneyRouteIdentity.swift) | 183 | 20 | 1 |
| [RailKit/Sources/RailPresentation/Journeys/JourneySearchMatcher.swift](../RailKit/Sources/RailPresentation/Journeys/JourneySearchMatcher.swift) | 159 | 7 | 2 |
| [RailKit/Sources/RailPresentation/Journeys/JourneyServiceSections.swift](../RailKit/Sources/RailPresentation/Journeys/JourneyServiceSections.swift) | 43 | 4 | 4 |
| [RailKit/Sources/RailPresentation/Journeys/JourneyTimeText.swift](../RailKit/Sources/RailPresentation/Journeys/JourneyTimeText.swift) | 40 | 4 | 15 |
| [RailKit/Sources/RailPresentation/Journeys/JourneyTitle.swift](../RailKit/Sources/RailPresentation/Journeys/JourneyTitle.swift) | 206 | 8 | 4 |
| [RailKit/Sources/RailPresentation/Journeys/LaunchJourneySelector.swift](../RailKit/Sources/RailPresentation/Journeys/LaunchJourneySelector.swift) | 62 | 5 | 1 |
| [RailKit/Sources/RailPresentation/Journeys/RouteRepairGap.swift](../RailKit/Sources/RailPresentation/Journeys/RouteRepairGap.swift) | 11 | 2 | 2 |
| [RailKit/Sources/RailPresentation/Journeys/RouteStatusResolver.swift](../RailKit/Sources/RailPresentation/Journeys/RouteStatusResolver.swift) | 215 | 11 | 6 |
| [RailKit/Sources/RailPresentation/Journeys/TripDateLabel.swift](../RailKit/Sources/RailPresentation/Journeys/TripDateLabel.swift) | 108 | 8 | 5 |
| [RailKit/Sources/RailPresentation/Map/AnnotationDiff.swift](../RailKit/Sources/RailPresentation/Map/AnnotationDiff.swift) | 128 | 11 | 1 |
| [RailKit/Sources/RailPresentation/Map/BoundedLookupCache.swift](../RailKit/Sources/RailPresentation/Map/BoundedLookupCache.swift) | 52 | 9 | 1 |
| [RailKit/Sources/RailPresentation/Map/DisplayNetworkEra.swift](../RailKit/Sources/RailPresentation/Map/DisplayNetworkEra.swift) | 192 | 17 | 4 |
| [RailKit/Sources/RailPresentation/Map/LongitudeArc.swift](../RailKit/Sources/RailPresentation/Map/LongitudeArc.swift) | 84 | 6 | 1 |
| [RailKit/Sources/RailPresentation/Map/MapCameraPolicy.swift](../RailKit/Sources/RailPresentation/Map/MapCameraPolicy.swift) | 87 | 14 | 3 |
| [RailKit/Sources/RailPresentation/Map/MapTapPolicy.swift](../RailKit/Sources/RailPresentation/Map/MapTapPolicy.swift) | 125 | 11 | 2 |
| [RailKit/Sources/RailPresentation/Map/RideTapResolver.swift](../RailKit/Sources/RailPresentation/Map/RideTapResolver.swift) | 211 | 14 | 0 |
| [RailKit/Sources/RailPresentation/Regions/RegionClock.swift](../RailKit/Sources/RailPresentation/Regions/RegionClock.swift) | 12 | 2 | 1 |
| [RailKit/Sources/RailPresentation/Regions/RegionScopeRule.swift](../RailKit/Sources/RailPresentation/Regions/RegionScopeRule.swift) | 204 | 7 | 3 |
| [RailKit/Sources/RailPresentation/Stations/StationPlaceLink.swift](../RailKit/Sources/RailPresentation/Stations/StationPlaceLink.swift) | 629 | 26 | 2 |
| [RailKit/Sources/RailPresentation/Statistics/StatisticsDateSelection.swift](../RailKit/Sources/RailPresentation/Statistics/StatisticsDateSelection.swift) | 77 | 9 | 6 |
| [RailKit/Sources/RailPresentation/Statistics/StatisticsLineCoverage.swift](../RailKit/Sources/RailPresentation/Statistics/StatisticsLineCoverage.swift) | 81 | 6 | 1 |
| [RailKit/Sources/RailPresentation/Statistics/StatisticsMembership.swift](../RailKit/Sources/RailPresentation/Statistics/StatisticsMembership.swift) | 92 | 10 | 2 |
| [RailKit/Sources/RailPresentation/Workspace/AppControlProtocol.swift](../RailKit/Sources/RailPresentation/Workspace/AppControlProtocol.swift) | 804 | 57 | 10 |
| [RailKit/Sources/RailPresentation/Workspace/FocusFramePolicy.swift](../RailKit/Sources/RailPresentation/Workspace/FocusFramePolicy.swift) | 174 | 16 | 2 |
| [RailKit/Sources/RailPresentation/Workspace/JourneyCardLease.swift](../RailKit/Sources/RailPresentation/Workspace/JourneyCardLease.swift) | 29 | 3 | 1 |
| [RailKit/Sources/RailPresentation/Workspace/PanelDetentResolver.swift](../RailKit/Sources/RailPresentation/Workspace/PanelDetentResolver.swift) | 192 | 12 | 1 |
| [RailKit/Sources/RailPresentation/Workspace/RouteCachesRoot.swift](../RailKit/Sources/RailPresentation/Workspace/RouteCachesRoot.swift) | 21 | 3 | 1 |
| [RailKit/Sources/RailPresentation/Workspace/TripListRules.swift](../RailKit/Sources/RailPresentation/Workspace/TripListRules.swift) | 166 | 12 | 6 |
| [RailKit/Sources/RailPresentation/Workspace/UITestLaunchConfiguration.swift](../RailKit/Sources/RailPresentation/Workspace/UITestLaunchConfiguration.swift) | 87 | 6 | 12 |
| [RailKit/Sources/RailPresentation/Workspace/WorkspaceJourneyRules.swift](../RailKit/Sources/RailPresentation/Workspace/WorkspaceJourneyRules.swift) | 164 | 10 | 6 |
| [RailKit/Sources/RailPresentation/Workspace/WorkspaceLayoutPolicy.swift](../RailKit/Sources/RailPresentation/Workspace/WorkspaceLayoutPolicy.swift) | 94 | 6 | 5 |
| [RailKit/Sources/RailPresentation/Workspace/WorkspaceSurfacePolicy.swift](../RailKit/Sources/RailPresentation/Workspace/WorkspaceSurfacePolicy.swift) | 178 | 12 | 8 |

## RailApplication

| 实现 | 行数 | 声明数 | 引用文件数 |
|---|---:|---:|---:|
| [RailKit/Sources/RailApplication/Editor/RideDraftValidation.swift](../RailKit/Sources/RailApplication/Editor/RideDraftValidation.swift) | 191 | 9 | 1 |
| [RailKit/Sources/RailApplication/Import/ImportPreflight.swift](../RailKit/Sources/RailApplication/Import/ImportPreflight.swift) | 287 | 17 | 5 |
| [RailKit/Sources/RailApplication/Import/ImportStaging.swift](../RailKit/Sources/RailApplication/Import/ImportStaging.swift) | 72 | 4 | 1 |
| [RailKit/Sources/RailApplication/Routing/TripRouteValidation.swift](../RailKit/Sources/RailApplication/Routing/TripRouteValidation.swift) | 104 | 8 | 1 |

## TransitCore

| 实现 | 行数 | 声明数 | 引用文件数 |
|---|---:|---:|---:|
| [RailKit/Sources/TransitCore/ColorSpace.swift](../RailKit/Sources/TransitCore/ColorSpace.swift) | 42 | 6 | 4 |
| [RailKit/Sources/TransitCore/DatumShift.swift](../RailKit/Sources/TransitCore/DatumShift.swift) | 81 | 8 | 3 |
| [RailKit/Sources/TransitCore/DenseMaps.swift](../RailKit/Sources/TransitCore/DenseMaps.swift) | 224 | 61 | 11 |
| [RailKit/Sources/TransitCore/Geometry.swift](../RailKit/Sources/TransitCore/Geometry.swift) | 389 | 67 | 20 |
| [RailKit/Sources/TransitCore/JunctionLayout.swift](../RailKit/Sources/TransitCore/JunctionLayout.swift) | 661 | 18 | 2 |
| [RailKit/Sources/TransitCore/LabelAnimator.swift](../RailKit/Sources/TransitCore/LabelAnimator.swift) | 128 | 10 | 1 |
| [RailKit/Sources/TransitCore/LabelLayout.swift](../RailKit/Sources/TransitCore/LabelLayout.swift) | 632 | 25 | 2 |
| [RailKit/Sources/TransitCore/LabelLine.swift](../RailKit/Sources/TransitCore/LabelLine.swift) | 177 | 11 | 2 |
| [RailKit/Sources/TransitCore/LabelText.swift](../RailKit/Sources/TransitCore/LabelText.swift) | 450 | 39 | 6 |
| [RailKit/Sources/TransitCore/LanePaths.swift](../RailKit/Sources/TransitCore/LanePaths.swift) | 228 | 9 | 1 |
| [RailKit/Sources/TransitCore/LinePlacer.swift](../RailKit/Sources/TransitCore/LinePlacer.swift) | 203 | 8 | 1 |
| [RailKit/Sources/TransitCore/ProceduralTextures.swift](../RailKit/Sources/TransitCore/ProceduralTextures.swift) | 62 | 4 | 1 |
| [RailKit/Sources/TransitCore/RailGraph.swift](../RailKit/Sources/TransitCore/RailGraph.swift) | 105 | 6 | 10 |
| [RailKit/Sources/TransitCore/RailMerge.swift](../RailKit/Sources/TransitCore/RailMerge.swift) | 111 | 6 | 2 |
| [RailKit/Sources/TransitCore/RailStyleSheet.swift](../RailKit/Sources/TransitCore/RailStyleSheet.swift) | 43 | 5 | 3 |
| [RailKit/Sources/TransitCore/RailStyleTable.swift](../RailKit/Sources/TransitCore/RailStyleTable.swift) | 258 | 24 | 3 |
| [RailKit/Sources/TransitCore/RenderCoordinator.swift](../RailKit/Sources/TransitCore/RenderCoordinator.swift) | 622 | 41 | 5 |
| [RailKit/Sources/TransitCore/RibbonCenterlines.swift](../RailKit/Sources/TransitCore/RibbonCenterlines.swift) | 284 | 19 | 4 |
| [RailKit/Sources/TransitCore/RibbonMesh.swift](../RailKit/Sources/TransitCore/RibbonMesh.swift) | 421 | 38 | 3 |
| [RailKit/Sources/TransitCore/StationIconStyle.swift](../RailKit/Sources/TransitCore/StationIconStyle.swift) | 201 | 26 | 4 |
| [RailKit/Sources/TransitCore/StationLayout.swift](../RailKit/Sources/TransitCore/StationLayout.swift) | 565 | 27 | 5 |
| [RailKit/Sources/TransitCore/StylePack.swift](../RailKit/Sources/TransitCore/StylePack.swift) | 854 | 40 | 3 |
| [RailKit/Sources/TransitCore/StyleTexture.swift](../RailKit/Sources/TransitCore/StyleTexture.swift) | 48 | 4 | 2 |
| [RailKit/Sources/TransitCore/TextStyle.swift](../RailKit/Sources/TransitCore/TextStyle.swift) | 533 | 56 | 7 |
| [RailKit/Sources/TransitCore/TileCache.swift](../RailKit/Sources/TransitCore/TileCache.swift) | 225 | 31 | 8 |
| [RailKit/Sources/TransitCore/TileNetwork.swift](../RailKit/Sources/TransitCore/TileNetwork.swift) | 150 | 10 | 4 |
| [RailKit/Sources/TransitCore/TilePack.swift](../RailKit/Sources/TransitCore/TilePack.swift) | 1082 | 58 | 5 |
| [RailKit/Sources/TransitCore/TileScheduler.swift](../RailKit/Sources/TransitCore/TileScheduler.swift) | 612 | 43 | 1 |
| [RailKit/Sources/TransitCore/TileView.swift](../RailKit/Sources/TransitCore/TileView.swift) | 215 | 10 | 2 |
| [RailKit/Sources/TransitCore/TripDataSource.swift](../RailKit/Sources/TransitCore/TripDataSource.swift) | 18 | 10 | 2 |
| [RailKit/Sources/TransitCore/TripPack.swift](../RailKit/Sources/TransitCore/TripPack.swift) | 1551 | 107 | 7 |
| [RailKit/Sources/TransitCore/TripScene.swift](../RailKit/Sources/TransitCore/TripScene.swift) | 631 | 15 | 2 |
| [RailKit/Sources/TransitCore/TripStationAlignment.swift](../RailKit/Sources/TransitCore/TripStationAlignment.swift) | 222 | 8 | 1 |
| [RailKit/Sources/TransitCore/TripStyle.swift](../RailKit/Sources/TransitCore/TripStyle.swift) | 270 | 21 | 4 |
| [RailKit/Sources/TransitCore/Types.swift](../RailKit/Sources/TransitCore/Types.swift) | 1065 | 165 | 41 |

## RailMetal

| 实现 | 行数 | 声明数 | 引用文件数 |
|---|---:|---:|---:|
| [RailKit/Sources/RailMetal/LabelSprites.swift](../RailKit/Sources/RailMetal/LabelSprites.swift) | 794 | 64 | 1 |
| [RailKit/Sources/RailMetal/MetalRailRenderer.swift](../RailKit/Sources/RailMetal/MetalRailRenderer.swift) | 411 | 23 | 5 |
| [RailKit/Sources/RailMetal/MetalShared.swift](../RailKit/Sources/RailMetal/MetalShared.swift) | 147 | 14 | 6 |
| [RailKit/Sources/RailMetal/RibbonBuffers.swift](../RailKit/Sources/RailMetal/RibbonBuffers.swift) | 248 | 20 | 2 |
| [RailKit/Sources/RailMetal/Shaders/LabelSprite.metal](../RailKit/Sources/RailMetal/Shaders/LabelSprite.metal) | 78 | 3 | 1 |
| [RailKit/Sources/RailMetal/Shaders/TransitLine.metal](../RailKit/Sources/RailMetal/Shaders/TransitLine.metal) | 94 | 4 | 1 |
| [RailKit/Sources/RailMetal/Shaders/TransitNode.metal](../RailKit/Sources/RailMetal/Shaders/TransitNode.metal) | 116 | 5 | 2 |
| [RailKit/Sources/RailMetal/Shaders/TripLine.metal](../RailKit/Sources/RailMetal/Shaders/TripLine.metal) | 246 | 6 | 1 |
| [RailKit/Sources/RailMetal/SpriteRenderer.swift](../RailKit/Sources/RailMetal/SpriteRenderer.swift) | 134 | 11 | 2 |
| [RailKit/Sources/RailMetal/StationIconRenderer.swift](../RailKit/Sources/RailMetal/StationIconRenderer.swift) | 275 | 19 | 1 |
| [RailKit/Sources/RailMetal/TripLayer.swift](../RailKit/Sources/RailMetal/TripLayer.swift) | 158 | 5 | 1 |
| [RailKit/Sources/RailMetal/ZoomOverlay.swift](../RailKit/Sources/RailMetal/ZoomOverlay.swift) | 53 | 5 | 1 |
