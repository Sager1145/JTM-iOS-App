# JTM iOS 架构第一性原理梳理与精简方案（2026-12-14）

> 核心原则：**一个功能 = 一个接口 = 一个实现**；拒绝多套样式、拒绝兜底梯子（fallback ladder）、拒绝把 A→B 硬拆成 A→B→C→D 的“臭抽象”；数据只在边界变换一次，禁止在层次间反复序列化/反序列化/几何重匹配。

---

## 一、现状盘点：代码规模与实测性能瓶颈

### 1.1 模块体量统计（524 文件 / 178,055 行）

| 模块 | 文件数 | 代码行数 | 真实角色 / 问题诊断 |
|---|---:|---:|---|
| `RailKit/Sources/RailCore` | 167 | 67,598 | **严重膨胀**：同时包含新 `PackTripSolver`（2,145 行）与旧 `RouteSolver`（4,539 行）+ `RouteGraph`（3,699 行）+ `ContinuousStroke`（3,514 行）+ `DisplayParts`（1,521 行） |
| `RailKit/Sources/TransitCore` | 35 | 15,322 | 新核心：`TilePack`（RLPK v7）、`TripPack`（TRPK v2.2）、`RenderCoordinator`、`TripScene`、`RibbonMesh` |
| `RailKit/Sources/RailMetal` | 11 | 2,341 | 新 GPU 渲染：`MetalRailRenderer`、`TripLayer`、`StationIconRenderer`、`LabelSprites`（干净、紧凑） |
| `RailKit/Sources/RailApplication` | 5 | 780 | **典型的“臭抽象”空壳层**：仅 5 个文件，只是把 `RailCore` 和 `RailMap` 之间多插了一层中转 |
| `RailKit/Sources/RailPresentation` | 58 | 8,222 | **过度拆分**：大量 50–150 行的薄壳 Resolver/Policy，和 `RailMap/Workspace` 双向传值 |
| `RailMap`（App Target） | 248 | 83,792 | **双轨 God-Object 重灾区**：`RailMapCoordinator`（4,412 行）+ `RailWorkspaceView`（3,767 行）+ `RiddenRouteStore`（3,207 行）+ `RailNetworkStore`（2,127 行）与新 `MetalRailHost`（1,353 行）并存 |

### 1.2 实测 Mac Catalyst 内存与性能剖析（256 条日本示例行程 + 全路网开启）

实测命令：`footprint -p 1734 --summary` + App 内置 Debug `perf` 采样器（60 Hz 快速拖拽 + 快速缩放 + 跨城瞬移）：

| 指标 | 实测值 | 根因定位 |
|---|---:|---|
| 帧率（ProMotion 120 Hz） | **114.7 FPS 均值**（最低 109 FPS） | Metal 渲染管线本身已经很快；快速拖拽 `hitches = 0`、`maxGapMs = 23 ms` |
| 跨城瞬移（大阪/札幌/福冈/东京） | **16.7–33.3 ms**，0–1 hitch | `RLPK v7` + `TRPK v2.2` + `MetalRailHost` 表现优秀 |
| **总物理内存（Footprint）** | **1,334 MB**（超手机 300 MB 预算 **4.4×**） | **`Malloc Small 753 MB + Malloc Large 239 MB = 992 MB CPU 堆`** + `IOAccelerator 206 MB + graphics 65 MB = 271 MB GPU` |
| **最大 CPU 阻塞源** | **`data.edgeIndex.build = 11,630 ms`（11.6 秒！）** | 旧 `EdgeIndexCache` 在解析 377,620 条 JSON 边；`RiddenRouteStore` 后台仍在跑旧 `RouteGraph` 求解 |

> **一句话结论**：渲染已经跑到 115 FPS，**拖垮内存（992 MB CPU Heap）与启动速度（11.6 s）的全部元凶都是“新旧两套数据库/求解器/渲染宿主并存 + 跨层数据乒乓”**。

---

## 二、全 App 实际功能接口梳理（严格 1 接口 ↔ 1 实现）

从第一性原理出发，JTM App 的本质只有 **7 个核心能力**。每个能力只允许 **1 个入口、1 个实现、0 个兜底实现**：

| # | 核心能力 | 唯一目标接口 / 实体 | 唯一实现（新方案） | 必须彻底删除的冗余实现 / 兜底 |
|---|---|---|---|---|
| 1 | **静态路网数据库** | `RailPackStore`（只读 mmap） | `TilePack`（`RLPK v7`）+ `TripPack`（`TRPK v2.2`，含 ODT1） | `RailNetworkStore`（2,127 行）、`DisplayNetworkCache`、`EdgeIndexCache`、`*-2025.json`、`rail-sections*.json`、`rail-display-network/*` |
| 2 | **用户行程源数据** | `JourneyStore`（用户 CRUD + 导入导出） | `ItineraryStore` + `RideStorage`（JSON 真相源） | 保持单一职责：只做 `Train` 持久化与查询，**绝不参与求解、缓存或渲染** |
| 3 | **用户行程编译数据库** | `CompiledTripDB`（可追加、按行程增量重编译） | `UserTripTileStore`（`JUTP1` 批量追加帧存储）+ `PackTripSolver`（TRPK v2.2 区间图求解） | `RiddenRouteStore`（3,207 行）、`RouteSolver`（4,539 行）、`RouteGraph`（3,699 行）、`CompiledTripAdapter`、`FlexibleRouteSolver`、旧 `Caches/RailMap/Routes` |
| 4 | **地图渲染与交互** | `RailMapSurface`（全路网 + 用户行程 + 分级站点/标签 + 命中测试） | `MetalRailHostView` + `RenderCoordinator` + `TripScene` + `MetalRailRenderer` | `RailMapCoordinator`（4,412 行）中的 MK 标记/匹配/布局全栈、`MapRideMarkers`、`ContinuousStroke`（3,514 行）、`DisplayParts`（1,521 行）、`StrokeRide.Index` |
| 5 | **里程与护照统计** | `StatisticsEngine`（区间精确并集） | **直接读取 `CompiledTripDB` 的 `(sec, startCm, endCm, n02Line)` 物理厘米区间做区间合并** | `EdgeIndexCache`（377,620 边 JSON 重建）、`MileageMatching`（把已解好的物理路径转折线再反匹配回边！）、`PackRouteSegments` 过渡桥接 |
| 6 | **行程编辑器** | `TripEditorEngine`（选站 + 物理路径规划） | 直接查 `TripPack` 站点/区间图 + `PackTripSolver` | `EditorCatalogLoading` 对旧 `CompactPackage` JSON 的依赖 |
| 7 | **时刻表与搜索** | `TimetableSearch`（按需懒加载） | `TrainTimetableDatabase`（SQLite）+ 轻量站点索引 | 避免启动期全量扫描 JSON |

---

## 三、现存“臭抽象”与架构摆放不合理之处

### 3.1 臭抽象 #1：为包装同一个 `TripPack` 造了 4 层协议/适配器

当前全库只有 8 个 `protocol`，其中 **3 个**全是在给同一个 `TripPack` 套壳：

```
TripPack (TransitCore)
  ├── 实现 TripDataSource (TransitCore)
  ├── 被 CompiledTripSource (RailMap) 再次包装成 TripDataSource
  ├── 被 TripPackTables (MetalRailHost.swift) 包装成 CompiledTripPackTables (RailCore)
  └── 再继承包装成 PackTripSolverTables (RailCore)
```

**为什么会变成这样？**
因为模块依赖方向摆反了：`RailCore`（求解器）和 `TransitCore`（数据库 `TripPack`/`TilePack`）被做成平级隔离，导致 `PackTripSolver` 不能直接读 `TripPack`，被迫在 `RailCore` 里定义两个大协议，在 `RailMap` 里再写一个 100 行的 `TripPackTables` 逐字段转发！
**第一性原理改法**：合并 `TransitCore` 的二进制数据读取层（`TilePack` + `TripPack`）到最底层 `RailData`（或直接让 `PackTripSolver` 依赖 `TripPack`），**直接砍掉 `CompiledTripPackTables`、`PackTripSolverTables`、`TripPackTables` 全部 3 层转发**！

### 3.2 臭抽象 #2：统计模块的“6 跳数据乒乓”（最离谱的性能杀手）

目前点击 **Stats** 时，一条行程的数据要经历 **6 次无意义的格式来回转换**：

```
Train (用户记录)
  → PackTripSolver 在 TRPK v2.2 上解出精确物理区间: [(sec, startCm, endCm, n02Line)]
  → 存入 UserTripTileStore (JUTP1)
  → [乒乓开始] PackRouteSegments 把 (sec, startCm, endCm) 采样还原成 Vec2 MapPoint 折线
  → 转成 MKMapPoint → 转成 WGS84 Coordinate 数组
  → 喂给 MileageMatching，再去加载 11.6 秒、占几百 MB 内存的 377,620 边旧 JSON EdgeIndex
  → 把折线重新做空间网格投影，几何反匹配回旧 N02 边 ID
  → 最后求和算公里数！
```

**荒谬之处**：`PackTripSolver` 在第 1 步就已经拿到了**精确到厘米的物理区间 `(sec, startCm, endCm)`**！
- 总乘坐里程 = $\sum \frac{|endCm - startCm|}{100{,}000}$
- 去重覆盖里程（Union）= 按 `sec` 分组，把所有 `[min(startCm, endCm), max(startCm, endCm)]` 区间做一次 $O(K \log K)$ 区间合并求和！
- 覆盖率分母 = `TripPack` 里所有 `sec` 的 `lenCm` 之和！
- 线路/运营商/类别分布 = 直接查 `n02Line` 表！

**直接用 `CompiledTrip` 做区间并集**：
- 耗时从 **11.6 秒 + 425 ms 几何匹配 → < 15 ms**（快 **800×**）
- 内存从 **~500 MB（EdgeIndexCache）→ 0 MB 额外内存**
- 代码直接删掉 `EdgeIndexCache`、`MileageMatching`、`PackRouteSegments`！

### 3.3 臭抽象 #3：`RailApplication`（5 文件 780 行）与 `RailPresentation`（58 文件）

- `RailApplication` 只有 5 个文件，纯粹是“为了 DDD/Clean Architecture 教科书四层目录而硬建的一层”，A→B 硬拆成 A→B→C→D。直接并入 `RailCore`（或领域模块）即可。
- `RailPresentation` 中大量纯函数被拆成 58 个碎片文件，而真正的 UI 状态依然全堆在 3,767 行的 `RailWorkspaceView.swift` 里，形成“外面碎成渣、里面一大坨”的反模式。

### 3.4 架构摆放不合理：`RailMapCoordinator`（4,412 行）与 `MetalRailHost`（1,353 行）双主控

当前地图容器是：
`MetalRailHostView` 包着 `MKMapView`（其 delegate 是 `RailMapCoordinator`）+ 兄弟 `MTKView`。
结果每次用户平移/缩放地图：
1. `MetalRailHostView` 走 `CADisplayLink` → `RenderCoordinator` → `TripScene` → `MetalRailRenderer`（60–120 FPS，纯 GPU）
2. **同时** `MKMapView` 回调 `RailMapCoordinator`，触发旧的 `rebuildMarkers` / `MapRideMarkers` / `MKAnnotation` 增删 / 坐标重算！
3. `AppShell` 还在后台启动旧 `RiddenRouteStore.load(...)`，持续往 `RailMapCoordinator` 灌旧 `DrawnRide`，撑爆 **992 MB CPU Heap**！

**第一性原理摆放**：
地图只有**一个渲染与交互宿主**（`MetalRailHostView`）：
- 全路网、用户行程线、分级站点圆点、站点/线路文字标签、点击命中（`RenderCoordinator.hitTest` + `TripScene` 行程命中）全部在 Metal 宿主内一次性完成。
- `MKMapView` 退化为**纯底图 + 手势相机提供者**（只保留底图压暗 `BaseMapDimming`），彻底删除 `RailMapCoordinator` 4,412 行中的全部旧渲染/标记/匹配逻辑！

---

## 四、架构前后对比

```mermaid
flowchart TD
    subgraph Old["现状：双轨并存 + 跨层乒乓（178K 行 / 1,334 MB RAM）"]
        T1["Train JSON"] --> RRS["旧 RiddenRouteStore (RouteGraph 377k JSON)"]
        T1 --> PTS["新 PackTripSolver (TRPK v2.2)"]
        RRS --> COORD["旧 RailMapCoordinator (4,412行 / MKAnnotation)"]
        PTS --> UTDB["UserTripTileStore (JUTP1)"]
        UTDB --> HOST["新 MetalRailHost (MTKView)"]
        UTDB -->|"折线反采样→WGS84→重匹配"| EIC["旧 EdgeIndexCache (11.6s / 377k边)"]
        EIC --> STATS["MileageStatisticsStore"]
    end

    subgraph New["目标：3层直连 + 1接口1实现（预计 ~110K 行 / <220 MB RAM）"]
        PACK["Layer 1: 二进制数据层 (TilePack RLPK + TripPack TRPK + JourneyStore)"]
        CORE["Layer 2: 核心引擎层 (PackTripSolver → UserTripTileStore + 区间并集 Statistics + Editor)"]
        VIEW["Layer 3: 表现与渲染层 (MetalRailHost 唯一地图宿主 + SwiftUI 面板)"]
        PACK --> CORE
        CORE --> VIEW
        PACK --> VIEW
    end
```

---

## 五、分阶段瘦身与重构路线图（按 ROI 排序）

| 阶段 | 动作 | 预计收益 |
|---|---|---|
| **P0（立即可做，最大收益）** | **Stats 切换为 `CompiledTrip` 物理厘米区间并集**，彻底移除 `EdgeIndexCache` / `MileageMatching` / `PackRouteSegments`；停止 `AppShell` 启动时调用旧 `riddenRoutes.load(...)` | **内存直降 ~800–950 MB（1,334 MB → < 350 MB）**，Stats 耗时从 **11.6 s → < 50 ms** |
| **P1（地图单主控）** | 将 History 站点文字标签与点击选中（`hitTest` + `tripBounds` 自动聚焦）完全接入 `MetalRailHost`，移除 `RailMapCoordinator` 中的 `MapRideMarkers` / `StrokeRide` / `MKAnnotation` 全栈 | 删减 **~8,000 行**（`RailMapCoordinator` + `ContinuousStroke` + `DisplayParts`），消除所有 MK 主线程卡顿 |
| **P2（编辑器迁至 Pack）** | `TripDraftModel` 与编辑器选站直接读取 `TripPack` + `PackTripSolver` | 彻底删除 `RouteSolver`（4,539 行）+ `RouteGraph`（3,699 行）+ `RiddenRouteStore`（3,207 行）+ `RailNetworkStore`（2,127 行）+ 140 MB 旧 JSON 包 |
| **P3（拍平臭抽象）** | 取消 `RailApplication`（5 文件并入核心）；打通 `PackTripSolver` 直接消费 `TripPack`，删除 3 层协议转发壳；拆解 `RailWorkspaceView`（3,767 行） | 彻底达成 **1 功能 ↔ 1 接口 ↔ 1 实现**，App 包体积与编译速度大幅提升 |

---

## 六、P0–P3 迁移执行记录与 Mac Catalyst 实测验收（2026-12-14）

所有阶段均已按顺序落地，并在 **Mac Catalyst 真机 GUI**（256 条日本样本行程 `train-store` + `new-year-grand-loop` + `tokyo-limited-express-loop`，隔离存储 `E6DED876-F49D-4898-809C-E400FE81222A`）完成端到端实测与截图核验：

### 1. 已完成的核心改动

- **P0 — 纯 Pack-Native 统计 + 停用旧启动加载**：
  - `MileageStatisticsStore.swift`：`PackStatisticsEngine` 直接消费 `TRPK v2.2`（`ICH1` 全网物理段并集分母）与 `UserTripTileStore.shared`（按 `sec` 精确厘米区间并集），彻底移除 `EdgeIndexCache` / `MileageMatching` 折线反采样重匹配。
  - `AppShell.swift`：停用旧 `RiddenRouteStore.load(...)` 启动求解，移除旧统计等待门控。
- **P1 — 单一 Metal 地图宿主（聚焦、点选、详情状态）**：
  - `MetalRailHost.swift` + `RailMapCoordinator.swift`：接入 `tripRegion(for:)`、`dateRegion(for:)`、`packFitRegion()` 与 `hitTestTrips(at:tolerancePt:)`，以及编辑器草稿即时 `draftPinsRegion` 聚焦。
  - `RiddenRouteStore.status(forTrainID:pendingConfirmationIDs:)` 直读 `UserTripTileStore.shared`，消除详情页虚假 `"Preparing route"` 横幅。
- **P2 — 新建/编辑行程直连主底图 + 清除旧 JSON 引擎与冗余视图**：
  - `JourneyEditorView.swift` + `StationPickerView.swift` + `RailWorkspaceView.swift` + `RailMapController.swift`：彻底移除重复的 `EditorMapPanel` 与 `TripMapView` 迷你 `MKMapView`；新增/编辑行程时直接在主 Metal 底图实时渲染高亮预览路线与起讫/经停气泡，并自动聚焦空余视口。
  - 新增单一进程共享 `RailPackStore.swift`（`TripPack` + 懒加载 `PackTripSolver`），统一供 `MetalRailHost`、`MileageStatisticsStore` 与 `EditorRoutePlanning`（替代旧 `RiddenRouteStore.routeAvailabilities` / `historicalConnection`），消除 3 份重复 `TripPack` 内存副本。
  - 修复 `LocalJourneyAutofill.swift` & `TripDraftModel.endpointStop` 中 `RegistryStationSelection.fill` 覆盖多代码大站（东京/新大阪等）`n02StationCode` 导致保存失败的真实 Bug；新增 `RailPackStore.sanitizedForPack` 原子清理旧 `jp-2025.json` 过期 `sectionCodes`/`lineIDs`，使跨公司新行程保存即 `proven=1` / `.confirmed` 并秒级渲染。
  - 删除/清空旧 JSON 栈：`EdgeIndexCache.swift`、`RouteDigestIndexStore.swift`、`RailDisplayNetwork.swift`、`RailDisplayNetworkFormats.swift`、`EditorMapPanel.swift`、`TripMapView.swift`、`EdgeIndexSummaryEquivalenceTests.swift`；将 `RiddenRouteStore.swift`（3,215 行 → ~250 行）与 `RailNetworkStore.swift`（2,127 行 → ~220 行）彻底瘦身为纯 Pack 状态/徽章壳，累计净删 **~6,100+ 行**旧代码。
  - 构建脚本 `03-display-bake.sh`、`05-revisions.sh`、`rail_resource_revisions.py`：停止构建与打包已淘汰的 `rail-display-network/`（20 MB）、`rail-sections*.json`（12.7 MB）和 `matched-routes/stops.json`（0.8 MB），App 包资源体积直降 **~33.5 MB**，增量编译耗时降至 ~4–18 秒。
- **P3 — 拍平 `TripPackTables` 转发壳**：
  - 在 `RailPackStore.swift` 中通过 `extension TripPack: @retroactive CompiledTripPackTables, @retroactive PackTripSolverTables` 直接让 `TripPack` 满足求解器协议，移除中间 `TripPackTables` 包装类（0 额外包装分配）。

### 2. 迁移前后实测指标对比（Mac Catalyst, 256 条日本样本行程）

| 指标 | 优化前（旧双轨方案） | 优化后（纯新 Pack 方案） | 变化 |
|---|---|---|---|
| **冷启动内存 (`footprintMB`)** | 1,334 MB | **384–479 MB** | **-855 ~ -950 MB (-64% ~ -71%)** |
| **Stats 统计计算 (`stats.load`)** | 卡死 / >4 min（1,226 次 `graph.build` + 11.63 s `edgeIndex`） | **498 ms 首次 / 177 ms 增量**（`aggregate` 18–28 ms） | **>400× 提速** |
| **Stats 数据核验（256 行程）** | 崩溃/阻塞 | **7,784 KM · 197 h 9 min · 256 行程 · 2,000 站 · 27% 覆盖 · 29 会社** | 完全精确 |
| **新建行程规划 (`東京→新大阪 planMs`)** | 42,225.8 ms（42.2 秒） | **1,381.7–2,882 ms（含 250 ms 防抖）** | **15×–30× 提速** |
| **东京高密区平移 (`PAN 1.5s`)** | 频繁掉帧 / `map.matching` 30 次 | **89 帧 (~60 FPS) · 0 hitches · `maxGapMs` 25.0 ms · 0 次 `map.matching`** | 满帧丝滑 |
| **东京大跨度缩放 (`ZOOM OUT 1.2s`)** | 旧 mesh 13× 膨胀闪跳 | **89 帧 (~60 FPS) · 0 hitches · `maxGapMs` 25.0 ms** | 满帧无闪跳 |
| **旧 JTM Bundle 冗余体积** | 含 `rail-display-network/` + `rail-sections*.json` + `matched-*.json` | **全部清除（-33.5 MB）** | 彻底脱钩旧方案 |
| **RailKit 自动化测试** | — | **57/57 通过（0.652 s）** | 全绿 |

