# 主线程重复扫描与功能接口复查（2026-12-17）

范围：`ios/RailMap/`（App）与 `ios/RailKit/Sources/`。基线：`main` @ `42a78ba`（「Optimize trip card transitions and refine RailMap sharing」）。
本文接着 [功能接口与架构审计（2026-11-05）](feature-interface-audit.md) 写。那份文档的基线 `10001a4be` 不在当前仓库历史里，行号已经对不上；它列出的大部分结构问题仍然成立，本文不重复论证，只在第 4 节标出仍然存在的条目。

路径约定：`App/…` = `ios/RailMap/…`，`Core/…`、`Pres/…` = `ios/RailKit/Sources/RailCore/…`、`RailPresentation/…`。行号对应基线提交。

验证情况：这台机器没有 Swift 工具链，**本次所有改动都没有编译，也没有运行测试**，只做了逐行复查和 grep 核对调用点。合并前需要在 Xcode 里编译一次，并跑 `JourneyPosterTests`、`StatisticsLineCoverageTests` 和工作区搜索相关测试。

## 0. 判断准则

1. 一个功能只有一个接口，一个接口只有一个实现。同一个答案不在两处各算一遍。
2. `body` 只读已经算好的值。凡是“遍历全部行程 / 全部线路 / 全部车站”的计算，要么放在 `Task.detached` 里，要么按输入的代际（`ArrayGeneration.same`、`publishGeneration`、`stationNamingGeneration`）记住结果。
3. 不做兜底：一个值还没准备好时显示占位，而不是在主线程同步算一个“临时版本”。两套结果既浪费，又可能互相矛盾。
4. A + B 能解决的，不拆成 A、B、C、D。只转发的层、永远为空的参数、永远不会被调用的接口，都应该删掉。
5. 数据按“谁拥有、谁派生”放在一层，不在层间来回复制、过滤、重新解码。

参考修法：`42a78ba` 已经把站点时间线挪到后台、把菜单标签改成惰性加载；`TrainServiceBranding.CaptionCache` 与 `RailNetworkStore.logo(for:)` 是“列车服务名称 / 标志”的单一解析入口。本次按同一思路处理同类问题。

## 1. 本次已修复：主线程重复扫描

| # | 位置 | 原来的问题 | 现在的做法 |
|---|------|-----------|-----------|
| 1 | `App/Workspace/RailWorkspaceView.swift` 原 `otherListMatches` | 搜索无结果时，列表空状态在 `body` 里对**另一个列表的全部行程**逐个跑 `JourneySearchMatcher.matches`，每次键入、每帧拖动面板都会重算 | 删掉该函数。`JourneySearch.Request` 带上 `otherDays`，由同一个后台 worker 在本列表无结果时顺带回答 `otherListHasMatch`；站名快照同时覆盖两个列表，Upcoming 与 History 互换时直接复用 |
| 2 | `RailWorkspaceView.journeyDates(for:in:)` | 日期筛选菜单每次 `body` 都对全部行程跑一遍 upcoming 规则并排序日期 | 改走 `WorkspaceDerived.journeyDates(…)`，按行程数组代际 + 区域 + 今天 + 手动日期记住结果（3 个槽位，切换标签不互相挤掉） |
| 3 | `App/Localization/StationNaming.swift` `originName(of:)` / `destinationName(of:)` | 行程卡片标题每帧（拖动面板时）都经注册表标签和运营者标签重新解析两端站名 | 按行程 + `stationNamingGeneration` 记住两端站名；先读代际，保证缓存命中时仍然订阅读音表 / 注册表的变化 |
| 4 | `App/Design/RouteLogoSquare.swift` | 环境里没有 `RailNetworkStore` 时，在 `body` 里同步跑 `JourneyBranding.logoPath` 和 `isLimitedExpress` 扫描 | 标志只有一个解析入口 `RailNetworkStore.logo(for:)`。没有商店（预览）时只画颜色和默认图标，不再做第二套同步查找 |
| 5 | `App/JourneyEditor/TripDraftModel.swift` `loadRegion()` | 先 `loadCatalog` 再取区域包，导致同一个约 10 MB 的 `jp-2025.json` 被解码两次 | 先取 `DisplayNetworkCache` 里常驻的包，`loadCatalog` 直接复用它 |
| 6 | `App/Sharing/ShareComposer.swift` + `ShareCardBuilder.swift` | 列表分享：`content` 每次 `body` 读 3 次以上，每次都重新汇总全部行程；车票的标题、备注输入框**每敲一个字**都重新汇总距离、时长、区域、日期跨度、运营者 | 新增 `ShareCardBuilder.ListTotals`：每个选择（地图几何准备好时）、每次统计发布、每次换语言只汇总一次。摘要卡 `list(_:title:)` 和车票 `listTicket(_:…)` 只负责排版 |
| 7 | `App/Statistics/StatisticsDashboardContent.swift` `lineDetails` | 网络页每次 `body` 都对全网线路按类别过滤、取运营者标签、`localizedStandardCompare` 排序 | 改读 `MileageStatisticsStore.lineCoverage(_:)`，以 `publishGeneration` 为键记住各类别的行。`lineTotals` 与 `view` 只会随 `publishGeneration` 一起变化，所以代际就是完整的键 |
| 8 | `App/Journeys/RideDetailView.swift` `timelineCard` | 展开“自动补全通过站”后，每次 `body` 都在主线程重算整条时间线的线路区间颜色 | 区间和通过站一起在后台准备。键包含徽章、深浅色、区域、是否已有检测线路，任何一个变化都会在后台重新准备 |
| 9 | `App/JourneyEditor/EditorRouteSection.swift` `recordRouteRows` | 后台线路序列还没回来时，每次 `body` 在主线程构造一个临时 `RiddenLineSequence(train:)` 兜底 | 删掉兜底。结果回来前这一行显示“已保存的路线”，回来后显示线路摘要 |

配套调整：

- `WorkspaceDerived.listDaysCache` 从 4 个槽位扩到 8 个。搜索现在同时请求本列表和另一列表的日子，槽位不够会互相挤掉，导致数组代际每次都变、搜索每次 `body` 都重跑。
- `JourneyPosterTests.listPosterSummarizesRepeatedRidesAndKeepsAllLines` 改为先 `listTotals` 再 `list`。

## 2. 本次已删除：没有调用者的接口

| 位置 | 说明 |
|------|------|
| `WorkspaceDerived.rideSummary(_:)`、`WorkspaceDerived.rides(_:scopedTo:)` 及其缓存 | 全仓库没有调用者（grep 核对）。地图的 `rides:` 输入恒为 `[]`，见 3.1 |

## 3. 发现但本次没有改的问题（需要编译器或产品决定）

没有编译器时，牵涉多个文件、会改变行为、或需要先决定“修好还是删掉”的条目，只记录不动。按建议顺序排列。

### 3.1 地图行程输入恒为空，行程笔记拾取可能失效（先确认是不是 bug）

`RailWorkspaceView.swift:3408-3409` 给 `RailMapView` 传 `rides: []`、`pickableRides: []`，这两个值一路传到 `RailMapCoordinator.update(rides:)`、`MapRideMarkers`、`TripNotePickOverlay`、`MapTripNoteLayer`、`MetalRailHost`。`RiddenRouteStore.DrawnRide` / `DrawnSegment` 仍有一整套类型和测试（`TripNoteGeometryTests`）。
- 如果行程笔记应该能在地图上点选，这是一个真实的功能缺陷，应当把 `pickableRides` 接回。
- 如果这条路径已经被 Metal 行程层取代，就应整条删除（约 15 个文件、55 处引用）。
两种做法都需要编译验证，所以本次没有动。

### 3.2 `RailNetworkStore` 的空接口

`lines` / `stations` / `mapLines` / `mapStations` 从不赋值，`ensure` / `release` 是空函数，`linePreview` 永远抛错，导致 `RailwayLineCardView` 不可达。这些都是旧绘图管线的残留，应整组删除，并删掉 `RailwayLineCardView`。

### 3.3 永远为空的参数

- `JourneyBranding` / `JourneyRouteIdentity` 里所有 `detected: [Statistics.TraversedLine]` 参数恒为 `[]`：`TraversedLineDetector` 已不存在，`Statistics.traversedLines` 没有调用者。
- `JourneyClock` 的多时区路径：没有地方构造 `JourneyClock(stops:…)`，各处 `clock:` 参数不起作用。
- `RegistryIdentityLookup.identity(forRegion:)` / `whenSettled` 没有生产调用者；同时存在两套“注册表已就绪”通知。

这些参数删掉后，调用点会少一半，但调用点很多，必须在编译器下一次性改完。

### 3.4 仍然存在的主线程重复计算（较轻）

| 位置 | 问题 | 建议 |
|------|------|------|
| `StatisticsDashboardContent.swift:162` `publishedResult` | 每次 `body` 调 `recordTicketContent(trains:)`，其中 `issuedSpan` 对日期排序、`riddenOperatorCount` 遍历全部线路 | 和 `lineCoverage` 一样，在商店里以 `publishGeneration` + 行程数组代际记住 |
| `RailWorkspaceView.swift:2635` `railCommandRefreshKey` | 每次 `body` 复制一遍全部日期 | 换成日期数组的代际或数量 |
| `RailWorkspaceView.swift:3410` | `comparison?.entries.map { $0.train }` 每次 `body` 新建数组，协调器对 `[Train]` 做逐元素比较 | 比较模式开始时存一份，或让协调器按代际比较 |
| `RideDetailView.swift:419` `lineSequence` | 路线待确认时每次读取都新建 `RiddenLineSequence`（每次 `body` 两次） | 让准备任务直接存下待确认时用的序列 |
| `EditorInsertionView.swift:87,224` | 每次 `body` 对每条候选路线跑 `matchesService` | 在模型里随候选一起算好 |
| `MetalRailHost` `dateMapRect` | 对 `tripPack` 线性查找，整体 O(n²) | 先建 id → 索引表 |
| `TripHideSheet`、`JourneyGroupTripPicker` | 每次 `body` 重算区域 / 日历；目录在主 actor 上加载 | 放进 `WorkspaceDerived` 或后台 |

## 4. 功能接口总表：一个功能、一个接口、一个实现

“现状”一栏写出今天的实际入口。标 ✗ 的是同一功能还有其他实现，需要收敛。

| 功能 | 应有的唯一接口 | 现状 |
|------|--------------|------|
| 行程标志（路线图标、配色） | `RailNetworkStore.logo(for:)`（后台解析 + 缓存） | ✓ 本次去掉了 `RouteLogoSquare` 的同步第二实现 |
| 列车服务名称（特急名等） | `TrainServiceBranding.CaptionCache` | ✓ |
| 服务等级分类（特急 / 快速 / 普通） | 应只有 `TrainServiceBranding` 一处 | ✗ 5 处：`TrainServiceBranding.isLimitedExpress`、`Statistics.serviceGroupOfTrain`（台湾「自強」判定不同）、`usesDetectedLines` 的 `expressMarkers`、`EditorServiceGuidance.serviceClass`、`EditorTimetableApplication:250-255` |
| 两端站名 | `AppLocalization.originName(of:)` / `destinationName(of:)` | ✓ 本次加缓存。✗ 另有 `sectionEndpoint`、`BracketedStationText`、`ShareStationNames.title` 里 `JapaneseRailNames` 的兜底 |
| 站名 → 站码 | `JourneyDetailSnapshot.stationCode(named:recorded:)`（有索引） | ✗ `Train.stationCode(named:)` 是 O(n) 的第二实现 |
| 运营者身份与显示名 | 应只有 `OperatorIdentity` | ✗ 4 个来源：`OperatorBranding` 表、`OperatorIdentity` JSON、`RegistryIdentity`、`brandingSource`；显示文字 3 套规则（如 `ShareCardBuilder:84` 用原始公司名，其他地方用「JR東日本」） |
| 统计线路分类 | 应只有 `Core` 的 `classifySectionMask` | ✗ App 里的 `PackStatisticsEngine.classifyMask` 靠名字猜；`Core` 版本只能经已死的 `buildEdgeIndex` 到达 |
| 单程距离、时长 | 应只有统计护照（`PassportStatistics.journeyKm` / `journeyMinutes`） | ✗ 仪表盘每日距离与 `passport.totalKm` 过滤条件不同；分享卡的 `listMinutes` 对计划行程再算一遍 |
| 已乘路线编译 | 应只有 `RailPackStore.outcome(for:)`，由 `UserTripTileStore` 持久化 | ✗ 5 条编译路径、3 个缓存（`MetalRailHost.compile`、`PackStatisticsEngine`、`RailPackStore.Entry.compiledJourney`、`RiddenRouteStore.resolveAgain` 兜底、`EditorRoutePlanning`），指纹（JSON + SHA-256）在每个使用方各算一遍 |
| 区域包加载 | `DisplayNetworkCache.package(country:)` | ✗ 同一 JSON 3 种解码：启动时的 `Headers`、`StationDirectory`、完整 `CompactPackage`。本次让编辑器复用常驻包 |
| 注册表 ID 升级 | 应只有一个所有者 | ✗ 4 处：`ItineraryStore.applySettledIdentity`、`RideStorage.upgradeSettledFile`、加载时升级、编辑器提交；`BundledRegistry` 在两处解码同一文件 |
| 统计范围切片 | 应只有 `WorkspaceDerived` 一次 | ✗ 3 次：`statisticsScope`、`passportScope`、`MileageStatisticsStore.prepare` |
| 列表分享汇总 | `ShareCardBuilder.listTotals(_:)` | ✓ 本次收敛 |
| 统计线路明细 | `MileageStatisticsStore.lineCoverage(_:)` | ✓ 本次收敛 |
| 搜索（含另一列表是否命中） | `JourneySearch.search(_:alsoNamed:)` | ✓ 本次收敛 |

## 5. 层间数据流：哪些在来回搬运

```
ItineraryStore.loaded ──► tripHide.scoped ──► WorkspaceDerived（listDays / statisticsScope / …）
        │                                              │
        │                                              ├─► metalTripTrains ──► RailMapCoordinator（PackInput）──► MetalRailHost.tripInputs
        │                                              └─► MileageStatisticsStore.prepare（再切一次范围）
        └─► RideStorage / RiddenRouteStore（各自升级注册表 ID、各自编译路线）
```

- `[Train]` 在每一跳都被复制或过滤一次。`ArrayGeneration` 让缓存能识别“同一份数组”，但只要中间某一跳新建了数组，下游所有缓存就全部失效。应当让范围切片只在 `WorkspaceDerived` 做一次，下游一律拿它的结果。
- 已乘路线的编译结果应当由 `RailPackStore` 单独持有，地图、统计、编辑器都只读它；现在三方各自编译、各自缓存。
- 统计领域逻辑（分类、范围切片）放在 App 层，而 `Core` 里已有更正确的实现。应把 App 的版本删掉，改调 `Core`。
- `AppShell` 根视图的 `body` 读取的状态过宽，任何一项变化都会让整个工作区重算；`AppShell.swift:194-212` 还有一段关于 `EdgeIndexCache` / rail-sections 的过期注释。

合理、应当保留的边界：`Core` 的静态目录惰性解码一次；`TrainTimetableDatabase.bundled` 全局共享；`RailPackStore` 是 `.trippack` 的唯一所有者；`CompactPackage.Headers` 是启动用的投影；`Pres` 里的纯策略函数；`StationReadingsStore` actor。

## 6. 建议的后续顺序

1. 先决定 3.1（行程笔记拾取是接回还是删除），这是唯一可能影响用户功能的条目。
2. 在编译器下一次性删除 3.2、3.3 的空接口和恒空参数。
3. 收敛服务等级分类与运营者显示名（第 4 节两个 ✗ 最多的行），这两处会让同一趟车在不同页面显示不同结果。
4. 把路线编译收敛到 `RailPackStore.outcome(for:)`，同时去掉各处重复的指纹计算。
5. 处理 3.4 里剩下的轻量主线程计算。
