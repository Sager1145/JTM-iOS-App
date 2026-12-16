# RailMap 代码审计与修复记录

2026-12-14 · [逐文件索引](railmap-file-index.md) · [声明与引用 CSV](railmap-interface-index.csv) · [源码归属](../source-ownership.json)

## 审计范围与判断条件

覆盖 RailMap 应用和 RailKit 生产目标的全部 449 个 Swift 文件及 4 个 Metal 文件，共 135,742 行。读取 Catalyst Debug 编译索引的声明与引用，按文件扫描源文本和重复代码。再对性能采样中的热点、无直接调用者及跨层转发逐项核对。检查测试和辅助工具的调用，未把它们算作生产入口。网站、离线构建工具、归档、上游数据和系统框架不在这次应用代码审计内。没有对每一行做人工语义证明。

- 清单原有 421 项，其中 65 条路径已不存在，另有 97 个文件缺失。保留现有有效归属，补上 TransitCore 与 RailMetal 两组，453 个文件各出现一次。
- 逐项索引收录 8,371 条显式声明和 Metal 入口。CSV 的 references 是静态引用次数，包含同一文件。external_files 是引用该声明的其他文件数。Swift 编译器生成的访问器、局部变量、条件编译未激活的代码不在计数内。Metal 按函数名字符串查找应用绑定点。收录可识别的计算属性。实现路径与行号可定位重载。CSV 对以运算符开头的标识符增加单引号。
- 全文按去掉行尾注释、空行和首尾空白后的连续十行识别重复片段。其作用是定位候选。相同字面量、结构相似的初始化、按地区区分的导入规则，仍需核对输入输出及生命周期。最后仍有七组相同片段，涉及登录菜单、两种目录记录、导入表头、行程详情卡和列表样式。其中两组详情卡片段有重叠。
- 删除条件为生产索引没有调用、代码与测试没有使用，而且没有系统回调、协议实现或按名加载义务。搜到的声明是审查起点。最终仍有八个仅凭名称会被误删的入口，涉及 UIViewRepresentable 拆除、URLSession 委托、相机取消、分享占位、定位授权、SwiftUI 布局、地图覆层属性和控制器载入，均保留。
- 仅测试引用的历史组件仍需决定是否保留为可复用库接口，如 RouteSolveLimiter、RideTapResolver、TrainPatternVariantsValidator 和 ScreenPolylineThinning。没有通过删除测试消除这些候选。

## 修复顺序与落地结果

| 顺序 | 问题 | 处理 | 回归依据 |
|---|---|---|---|
| 1 | 同一地区有独立的解码缓存和行程解码方法 | PackSlot 持有唯一 PackTileStore，RenderCoordinator 与 TripTrackBridge 共用。删除行程独立的 8 MiB 上限。收到内存告警按地区清理瓦片和桥接路径 | 今宫正向预热，清桥接路径，反向复用瓦片。检查命中增加且插入数不变 |
| 2 | 编译后的行程对象重复代理几何接口 | TripDataSource 保留原始几何表、行程和引用表及四种分段查询。移除 14 个几何转发方法。TripStationAlignment 直接读 TripPack | 真实行程网格和 9 项 CompiledTripSourceTests |
| 3 | 行程补轨重复投影、累计里程、切片和反向数组 | 复用 RibbonCenterlines.Polyline 与 TransitCore.Polyline 的几何运算。双向边共享顶点，仅按选中路径的方向读取。现有瓦片分组直接供中心线计算使用 | 正反向路径、站台身份和标记落点 |
| 4 | 平滑和急弯修正重复查找相邻轨道 | 两者调用 JunctionLayout.continuation。一次扫描已分配的槽位，遇到第二个不同邻居就退出。跨瓦片仍使用真实区段序号 | 真实地图缩放与分岔检查 |
| 5 | 每次重绘重建行程 ID 字典，多次遍历编译缓存 | 单次按顺序收集结果和签名，已编译但为空与未编译分开处理。复用且没有选中及虚线时跳过主机端重数，选中时才查索引 | 256 条行程，核对虚线范围与选择顺序代码 |
| 6 | GPU 每批重复上载相同样式 | 绑定纹理时一起设置对应顶点和片元样式，图块、行程、站点采用相同的不可变缓冲分配 | Metal 像素测试和原生相机操作 |
| 7 | 没有消费者的页面输入、缓存索引和菜单样式 | 移除未使用的视图序号映射、队列暂停控制、渲染入口、旧显示设置快照、无调用的网络回调、旧筛选和等待卡片。诊断按需读取当前 Metal 帧 | Catalyst 和 iOS 构建、诊断读取 |
| 8 | 多份业务规则及过多中间状态 | 同地区搜索索引只保留构建中或就绪两种状态，缓存命中直接返回。合并票面日期与时间、车站数据转换、特急候选评分、导入进度、编辑保存、徽标像素读取和线路后缀处理 | 搜索失效与并发、票面识别、导入和特急评分测试 |
| 9 | 日本全网搜索与提示搜索使用相同诊断，且没有提示时断路仍报提示限制 | 合并线路、运营商搜索流程。用同一条边资格判断筛选主路径和备选。全网查询不再累加提示计数，无提示时断路返回 noConnection。有明确限制时仍保留 hintRestricted | PackTripSolverTests 原先失败的 10 条断言通过，新增全网搜索计数检查 |

## 接口与数据方向

| 功能 | 唯一负责实现 | 调用约束 |
|---|---|---|
| 地区判定及显示坐标 | RailCore.GCJ02 负责变换，DatumShift 只做地区门控和地图点转换 | 两种包在读取边界使用同一转换。日本不偏移，台港澳受设备探测结果控制 |
| 解码与缓存 | PackTileStore.tile | 同地区的全线与行程补轨共享。缓存线程安全，同时首次未命中仍可能并发解码，不承诺每个键只解码一次 |
| 几何 | Geometry.swift 的 Geo、CameraState、Polyline | 测距、投影、切片在同一地图坐标系内完成。坐标接近不能证明连接 |
| 全线路布局 | RenderCoordinator 调用 RailMerge、JunctionLayout 和 StationLayout | 仅全线计算槽位、汇合和线路间距。新干线之间仍可合并，与普通线分开 |
| 用户行程 | MetalRailHostView.buildTripMeshBatch → TripScene.buildMesh | 使用已确定的区间和时间顺序，后行程覆盖较早行程，保留每次到站记录。分支及路段顺序不由视觉合并推断 |
| 线面及标记 | RibbonMesh.stripCrossSections、MetalShared、MetalRailRenderer | 统一带状网格截面、缓冲、相机和缩放过渡。全线站点用 StationIconRenderer，行程访问角色用 TripLayer，后者保留停车、通过、夜间和端点区别 |
| 搜索与线路名称 | SearchEngine.index、EditorCatalogBuilder、StationLabel | 搜索缓存失效时旧构建不得覆盖新索引。地名别名用于显示和查找，物理连接须由轨道表确认 |
| 特急候选选择 | PackTripSolver.PatternScore | 包内记录和 JSON 记录各自判断日期与停站，再统一比较车次命中、停站覆盖率、名称。服务间同分时不自动指定 |
| 行程持久化 | ItineraryStore、UserTripTileStore | 前者持有用户记录，后者只存编译产物。日期、分组及单次预览不改变删除基准 |
| 统计 | MileageStatisticsStore 和 StatisticsMembership.Selection | 分组、日期、年份决定输入。移除旧路由等待阶段，保留统计票卡和现有展示 |
| 诊断 | MetalRailHostView.debugRenderStats | 仅 DEBUG 请求时读取。overlays 为网络瓦片及行程网格个数，vertices 为其顶点数，visibleLines 是网格中的线路索引数。底图和最终像素遮挡未计入，无法取得的剔除数返回 null |


## 性能复测

在同一台 arm64 Mac 上，通过 cua-driver 控制原生 Apple 地图与 RailMap Catalyst 窗口。Apple 地图在辅助功能树中确认公共交通模式。两边窗口均为 1366 × 877，东京站附近起始中心 35.6812、139.7671，名义缩放 13。RailMap 开启全线路和 256 条历史行程，使用隔离存储。底图细节、面板遮挡、缩放手感和最终覆盖范围有差异。两个应用的实际工作量不完全相同。

每轮定位后等待 2 秒，静置约 3.2 秒。平移使用六次往返方向的拖动，每次 450 ms、32 步。重新定位后向上滚动三次、向下四次、再向上三次，每次四格。动作后观察 0.65 秒。用 ps 约每 200 ms 采样进程 CPU，100% 对应一个核心。用 footprint 记录每段结束时的进程占用，已包含图形内存。没有计算系统其他进程的负担。

| 场景 | Apple 地图 | RailMap 修改前 Debug | RailMap 修改后 Debug | RailMap 修改后优化版 |
|---|---:|---:|---:|---:|
| 静置 CPU 均值 | 3.6% | 1.9% | 1.7% | 1.6% |
| 平移 CPU 均值 | 43.5% | 52.1% | 50.8% | 39.4% |
| 缩放 CPU 均值 | 65.7% | 146.7% | 130.5% | 81.3% |
| 静置结束占用 | 884 MB | 727 MB | 502 MB | 506 MB |
| 平移结束占用 | 956 MB | 874 MB | 668 MB | 693 MB |
| 缩放结束占用 | 1,066 MB | 1,089 MB | 880 MB | 876 MB |

| RailMap 主线程采样 | 修改前 Debug | 修改后 Debug | 修改后优化版 |
|---|---:|---:|---:|
| 平移长帧次数 | 17 | 6 | 9 |
| 平移最长间隔 | 215.6 ms | 185.4 ms | 26.2 ms |
| 缩放长帧次数 | 65 | 30 | 16 |
| 缩放最长间隔 | 33.3 ms | 23.7 ms | 422.1 ms |

DevPerfSampler 以 CADisplayLink 回调间隔超过预期间隔的 1.5 倍加 1 ms 为长帧。此计数反映主线程调度，不等同于实际显示帧率。Apple 地图没有同口径采样。优化版使用 Release、-O 和 DEBUG 测量入口，保留诊断成本。没有修改前的优化版数据。

本次 Debug 缩放进程 CPU 均值降低 16.2 个百分点，约 11%。平移仍有 185.4 ms 的停顿。两个 Debug 版本各测一轮，修改前应用已运行一段时间，修改后重新启动。内存受缓存历史、窗口曝光和地图瓦片加载影响，单次差额不能全部归因于本次代码修改。首次定位、持续缩放、停止后的延迟工作应分别分析。未在 iPhone 真机上测性能。

首轮优化版缩放结束时视野更广，且有一次 422.1 ms 的主线程间隔。复用已启动的优化版，重新定位并重复两边的输入序列，结果如下。

| 第二轮 | Apple 地图平均 CPU | RailMap 平均 CPU | Apple 地图结束占用 | RailMap 结束占用 | RailMap 长帧数 | RailMap 最长间隔 |
|---|---:|---:|---:|---:|---:|---:|
| 静置 | 2.7% | 7.3% | 921 MB | 550 MB | 3 | 73.2 ms |
| 平移 | 46.6% | 49.8% | 972 MB | 642 MB | 21 | 277.5 ms |
| 缩放 | 63.9% | 69.4% | 1,068 MB | 793 MB | 63 | 33.7 ms |

复测缩放结束时 RailMap 的缩放值为 13.76。复测平移时出现 277.5 ms 的停顿。两轮优化版缩放平均 CPU 都高于 Apple 地图，差距分别为 15.6 和 5.5 个百分点。平移的相对顺序发生变化。无法由这两轮推断持续帧率相当，或偶发停顿已经解决。性能采样在最终修正求解诊断前完成，测试使用已编译的历史行程，不测首次路线求解。

修改前的附加采样指向 RenderCoordinator.buildTile、JunctionLayout.compute、SmallMap.index 和 LanePaths 的连续性检查。调用栈样本存在包含关系，不能相加成总耗时。后续若需进一步缩短长帧，可在同一设备上把换级首帧的样式布局、Metal 上传和底图回调分开计时。当前记录没有逐项 GPU 时间。

## 验证与剩余问题

- 最终代码已通过 Mac Catalyst Debug 与 iOS 通用设备 Debug 无签名构建。另构建了用于桌面测量的优化版。恢复 Debug 后，历史页的 256 条行程均可绘制。
- 128 项定向测试通过。其中 7 项为 RailMetal 的站点、缩放及像素测试，使用应用当前数据包。另有 77 项 RailCore 测试、22 项 JourneyPresentationResolverTests、9 项 CompiledTripSourceTests 和 13 项 UserTripTileStoreTests。后四组在临时 SwiftPM 包内链接工作区源码和原测试运行。完整测试目标内的历史用例仍依赖已移除的 RouteGraphStore 等类型，本次未执行完整测试套件。
- 256 条实际历史行程分别使用两档比例生成网格，共检查 4,000 个标记，均落在相应中心线顶点上。这个检查无法证明所有路径在现实中都正确。
- 构建提示四个地区的 trippack 修改时间均晚于 railpack。逐包读取全部 10 档链段并核对线路编号上界，另核对 15 级有绘制编号的车站记录。日本、台湾、香港、澳门分别检查 232,472、2,326、104、84 条链段和 9,567、531、251、17 条车站记录，未发现缺层或越界。范围检查不能判断同一编号是否仍对应同一地物。未改写数据包。
- 原始证据留在本机 railway-evidence/local/shared-render-audit-dec14 目录。Maps-performance.txt、after-performance.txt、optimized-performance.txt、warm-pair.txt 记录窗口和进程采样，wheel-profile.txt 保存调用栈。glass-mac.log、glass-ios.log、release.log、metal-tests.log、railkit-tests.log 和 storage-tests.log 保存构建或测试结果。
