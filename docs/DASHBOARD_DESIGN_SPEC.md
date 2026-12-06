# NinebotDash 跨车型动态响应式仪表盘设计规范

> 版本：`3.4`  
> 适用范围：NinebotDash 全部内置及后续扩展仪表盘主题（iOS / Android / macOS 全端，覆盖 5 寸主力屏、4.3 寸紧凑屏、6.2 寸 / 7 寸宽屏及未来任意分辨率与异形遮挡新车型）

本文档说明 NinebotDash 仪表盘主题的**硬件与安全边界、原生遮挡与全屏扩散动效分层规范、5 寸小屏实车可读性建议、去网页化无框设计原则、胎压优显与实车档位接入、功率 ↔ 纵向 G 值共用建议、单文件零样板自动注册机制与可调用参数清单**。除明确的跨平台编译约束、BLE 安全红线、原生遮挡读数避让与 CI 自动化门禁项外，其余视觉与排版条款以**推荐实践（尽量避免反模式，而非一刀切禁止）**为主；创作者可在保证实车可读性的前提下自由发挥视觉风格、配色美学、创意动效与版式构图。

---

## 1. 硬件与工程硬限制

| 限制项 | 硬性要求 | 说明 |
| :--- | :--- | :--- |
| 基准画布 | `848 × 480 px`（动态适配 `canvas.screen`） | 左上角原点 `(0, 0)`；响应式主题按 `DashScreenProfile` 实际分辨率与遮挡拓扑原生排版 |
| 物理屏幕 | **5.0 寸 TFT**（约 `11.1 × 6.3 cm`） | 约 `195 PPI`（`1 px ≈ 0.13 mm`），户外骑行视距约 `55–75 cm`（详见第 3 节） |
| 渲染输出 | iOS `32BGRA` (`CVPixelBuffer`) / Android `ARGB_8888` (`Bitmap`) | 纯离屏渲染，支持手机锁屏后台持续推流 |
| 视频链路 | H.264 Baseline 4:2:0 | 硬编推流，按帧率自适应 `550–1200 kbps`，`12–30 FPS`（默认推荐 `15 FPS`），`0.5 s` 关键帧，停车自动 2 FPS 排空（`continuousDynamic` 主题保持 ~12.5 FPS），UDP `5012` / `5013` |
| 跨平台编译 | iOS 16.0+ / macOS 13.0+ / Android API 26+ | 主题源码统一使用 `DashCanvas` 跨平台原语，不可直接调用平台独占绘图 API（否则无法通过 Android 自动转译与编译） |
| 依赖约束 | 核心层零第三方依赖 | `NinebotDashCore` 与 `:core` 仅使用系统原生库 |
| BLE 安全红线 | 日常遥测严格只读（含实车防呆校验） | 日常遥测仅允许 V2 `0x5B`/`0x5D` 认证与 `cmd = 0x01` 读寄存器（及用户显式触发的白名单投屏开屏通知），**绝不发送任何改车或控车写指令**（`0x5C` 仅限独立配对流程在车主短按 P 键物理确认时使用）；所有蓝牙字段均为 `Optional`，并对 `0xFFFF` 无效哨兵、`0xB5 > 100`、`0x26 > 3000` 及跨板错回包做严格过滤 |

---

## 2. 必须空出来的位置与动态主题全屏动效豁免（九号原生遮挡边界与多车型拓扑）

实车投屏时，九号仪表固件会在视频流上方强制叠加原生 UI。以 5 寸主力屏（`848×480`）为例，以下 **2 块常驻遮挡区请勿放置任何需要用户读取的数字、文字、刻度、图标或导航视口**（实车会被原生 UI 直接盖住，所有可读文本须置于 `clipOutKeepouts()` 内）：

| 区域 | 常量名 | 5 寸基准坐标范围 (`CGRect`) | 九号原生叠加内容 | 性质 |
| :--- | :--- | :--- | :--- | :--- |
| **常驻遮挡区 A（全宽顶栏）** | `ninebotTopStatusBarZone` | `x: 0..848, y: 0..48` | 左蓝牙/信号/时间 + **中歌名/媒体信息** + 右自动大灯/`TCS ON`/`READY` | **信息读数必空（动态主题动效可穿透）** |
| **常驻遮挡区 B（右悬浮框）** | `ninebotRightFloatingBox` | `x: 616..844, y: 48..268` | 九号投屏常驻原生车速/功率/电量悬浮卡片 | **信息读数必空（动态主题动效可穿透）** |
| **条件遮挡区（右下角弹窗）** | — | `x: 616..844, y: 404..468` | 开启定速巡航等状态时短暂弹出「定速巡航中」胶囊 | **知晓即可（按需避让）** |

```text
(0,0)                                                                     (848,0)
+-------------------------------------------------------------------------------+
|       [遮挡区 A: 全宽顶栏 x: 0..848, y: 0..48 — 读数必空 / 动态主题动效可穿透]   | y = 48
+-------------------------------------------------------+-----------------------+
|                                                       |  [遮挡区 B: 右悬浮框] |
|                 主自由绘制区                          |   x: 616..844         |
|              x: 0..616, y: 48..480                    |   y: 48..268          |
|         (616 × 432 px ≈ 8.0 × 5.6 cm)                 |  读数必空 / 动效可穿透|
|                                                       +-----------------------+ y = 268
|                                                       |  右下自由绘制区       |
|                                                       |  x: 616..848          |
|            (y = 268 以下整条 848 px 全宽畅通)          |  y: 268..480          |
|                                                       |  [404..468 巡航弹窗]  |
+-------------------------------------------------------+-----------------------+
(0,480)                                                                 (848,480)
```

### 2.1 静态主题遮挡留空 vs 动态主题动效扩散全屏

1. **常规静态主题（`continuousDynamic: false`）**：铺满全屏底色后统一调用 `canvas.clipOutKeepouts()` 再绘制内容，确保原生遮挡区内保持纯净底色（0 像素越界）。
2. **动态主题（`continuousDynamic: true`）动效无视遮挡区、做到扩散全屏**：
   - **动效全屏贯穿**：动态主题的背景动态视觉效果（如向外扩散的光点冲击波、3D 曲速隧道与星流光束、萤火粒子/等离子光羽/立绘光晕、全屏边缘呼吸氛围等**非读数动效层**）**无视原生遮挡区，在调用 `canvas.clipOutKeepouts()` 之前直接铺展扩散至完整全屏画布（`0..screen.width × 0..screen.height`）**，尽量不要在顶栏（`y < 48`）或右悬浮框（`616..844 × 48..268`）边缘人为挖出死黑矩形缺口或提前截断衰减（自动化测试也会校验 `continuousDynamic` 主题在遮挡区存在动效像素）。
   - **读数避让遮挡区**：全屏动效层绘制完毕后，统一开启 `canvas.save() + canvas.clipOutKeepouts()` 再绘制所有数字、文字、刻度、图标及高德导航视口，确保有效 HUD 读数不与原生 UI 重叠。

> 遮挡与全屏动效核验命令（静态主题红框 0 重叠，动态主题动效扩散全屏且文字读数 0 入侵红框）：  
> `swift run NinebotDashPreview --dump-dir ./keepout_check --keepout-overlay`

---

## 3. 5 寸小屏实车人因、无框设计、胎压优显与实车档位规范（v3.4）

`848 × 480 px` 落在 **5.0 寸实体屏** 上仅有约 **`11.1 cm × 6.3 cm`**（`~195 PPI`，`1 px ≈ 0.13 mm`）。骑行时人眼距仪表约 **`55–75 cm`**，伴随头盔滤光、路面颠簸与户外强光直射，单次低头扫视安全时间仅 **`≤ 0.5 s`**。

### 3.1 车机 HMI 去网页化无框原则（推荐）

1. **这是车机仪表 UI，不是网页后台 / App 卡片 UI**：
   - **默认尽量不加外框**：数据组件、胎压条、电量块、顶部时间/信号条、迷你进度块与导航视口**尽量不要随意套四边矩形外框**；尤其请尽量避免使用网页式卡片容器接口（`drawSolidCard`、`drawGlassCard` 与带描边 `drawPill` 目前仍由自动化测试默认拦截）。若机械表盘、复古像素、街机机台等特定风格确需主题化外轮廓，可使用原生矢量路径（`fillPath` / `strokePath`）克制表达，避免产生生硬的网页卡片感。
   - **开放式座舱分区语言**：推荐使用**纯净底色留白 + 字号主次对比 + 局部单边细分割线（Hairline Divider / 刻度基线）**划分功能区，让数字、圆环、光带直接生长在车机画布上。
   - **导航视口无框融合**：`drawNavViewportWidget` 默认使用边缘渐变暗角（Vignette Scrim）与主画面自然过渡，尽量不在小地图外围画四边描边方框。

### 3.2 信息展示优先级、胎压优显与实车档位规范

1. **核心大占比焦点（L1）**：设计推荐凸显 **「实时车速」** 与 **「实时电机功率 ↔ 纵向 G 值（推荐共用同一组件）」**，给予最大画面占比与视觉主导地位，确保余光 `0.2–0.3 s` 即可识别。
2. **原厂胎压与胎温：优先上屏、省略 `bar` 并适度放大字号**：
   - **优先上屏**：只要当前快照包含有效胎压/胎温读数（`s.tirePressure.hasSamples == true`，`hasPriorityTirePressure(ctx)` 为真），主题应优先显示前后轮 `F / R` 胎压数值与胎温（`°C`）。
   - **省略 `bar` 单位**：用户对 `2.4` / `2.6` 胎压读数天然可读，**全端仪表与胎压组件默认省略 `bar` 单位字符**（当前自动化审计也会校验不输出 `bar`），省去冗余英文单位占用，直接渲染干净紧凑的数值与温度（如 `● F 2.4 25°C   ● R 2.6 30°C`）。
   - **适度放大字号，尽量无框且不喧宾夺主**：**尽量不要给 `F`/`R` 套方框徽章，也尽量不要给胎压组件额外套外框**；利用省略 `bar` 释放的横向空间将字体适度放大以提升骑行扫视清晰度——5 寸基准下胎压数值字号控制在 **`16.5–18.5 pt`**（自动化审计区间 **`16–19 pt`**，标准组件 `17.5 pt`），轮标 `F/R` 与胎温 `°C` 推荐控制在 **`13–14.5 pt`**（单行高约 `22–26 px`），既一眼看清又不抢主车速焦点。
   - **正常低调、异常醒目**：正常胎压胎温下保持清晰的次级字号常驻；当出现低压（`< 1.85` 橙警、`< 1.55` 红警）、高压（`> 3.10` 橙警、`> 3.35` 红警）或高温（`≥ 52°C` 橙警、`≥ 62°C` 红警）时，微型状态点与胎压数值自动切换橙/红高亮警示。
   - **无胎压车型自动收起**：当车辆无胎压样本（`hasSamples == false`）时，胎压组件推荐 **0 像素平滑收起隐藏**，尽量不要常驻渲染 `F -- / R --` 占位符。
3. **实车档位与切档动效（已适配，按需展示）**：
   - **双源实车档位已原生打通**：NinebotDash 已完整适配 **九号原厂 BLE 档位（`DIS 0x01:0x09`，映射 `A / E / D / S / 4 / X1 / X2`）**、**外接电机控制器档位（远驱 / 凌博等，`R / N / 1..15`）** 及 **模拟骑行预览（`DemoRideSimulator`）**，统一通过 `s.vehicleGear`（`VehicleGearReading`）下发给所有主题。
   - **默认仅可读取当前档位，渲染未选中档位条时须完整列出全部档位**：九号蓝牙 `DIS 0x01:0x09` 默认**只能读取当前激活的单个档位，无法一次性获取车主在九号官方 App 内自定义启用的完整档位清单**（不同车型/车主可能开启或关闭 `A / E / D / S / X1 / X2` 中的任意档位）。因此：
     - 若主题采用**单档位徽章/居中大字**形式，直接渲染当前激活档位 `ctx.effectiveGear.label` 即可；
     - 若主题需要**同时渲染「未选中档位」的横排档位条 / 阶梯尺**，**必须完整渲染全部标准档位（`A / E / D / S / X1 / X2`，若上报保留位 `4` 亦需兼容）**，切勿假设只存在 `E/D/S` 或藏掉 `A/X1/X2` 导致切档时槽位缺失、高亮错位或布局跳动；车主未启用的档位保持低亮度未选中状态即可。
   - **内置切档动效总线与驻车保帧**：当 `s.vehicleGear.hasData == true`（`ctx.signals.hasVehicleGear`）时，主题可自由决定是否展示档位，并可直接复用 `ctx.fx`（`ReactiveThemeState`）提供的 dt 解耦切档动效通道（`gearMix`、`effectiveGear`、`previousGearLabel` → `activeGearLabel`、`gearShiftDirection`、`gearShiftProgress`、`gearShiftPulse`、`gearShiftElapsedSec`）；驻车 `0 km/h` 切档时 `DashboardFrameGate` 会自动维持 `0.90 s` 全帧率，无需将主题设为 `continuousDynamic: true`。
   - **无源自动隐藏与虚拟挡位区分**：当车辆无实车档位数据时（`!s.vehicleGear.hasData` / `ctx.fx.gearMix < 0.01`），档位区域应 **0 像素平滑收起隐藏**，尽量不要画无真实数据源的硬编码假档位占位；若主题本身以「实时功率推导虚拟挡位」作为创意玩法（例如基于 `ctx.fx.virtualPowerGear` 的每 `1000 W` 进挡设计），可自由发挥，但建议在视觉上清晰表达其功率驱动特征，避免与原车物理档位混淆。
4. **推荐必显项与建议精简项**：
   - **推荐必显项**：UI **推荐包含「当前时间（`HH:mm`）」**；当存在有效电池电压（如蓝牙电压估算 / 智能 BMS 模式）时 **推荐展示实时电压（如 `73.9V`）**；除明确设计了手机电量回退的主题外，无车辆电池数据时**不要把手机电量误标/泄露为车辆电量**。
   - **建议精简项（尽量不上投屏画面）**：仪表投屏 UI **尽量不要放置「本次骑行时长」与「海拔」**，**省略胎压单位 `bar`**，也尽量避免无真实数据源的静态假档位占位。注：车端 Gen2 原车运行时长 `0x01:0xBA` 仅在数据源与手机端实时监控卡片中同步展示，默认不上仪表投屏画面。

| 优先级 | 参数范围 | 展示与占位策略 |
| :--- | :--- | :--- |
| **高优先级（核心主位 / 推荐必显）** | **实时车速**、**实时功率 ↔ 纵向 G 值（推荐共用组件）**、**当前时间（推荐必显）** | 车速与功率（或 G 值）占核心主位；当前时间简洁无框展示 |
| **条件高优先级（有数据优显）** | **原厂前后轮胎压 & 胎温（`F / R 数值 + °C`，省略 `bar`、适度放大）**、**骑行导航视口（无框融合，导航中自动挂载）** | 有数据时优先常驻展示（省略 `bar`，胎压字号 `16.5–18.5 pt`）；无数据时 **0 像素彻底收起** |
| **条件可选（已适配，按风格选用）** | **实车档位（`s.vehicleGear`，支持 `A/E/D/S/X1/X2`、`R/N/1..15` 与切档动效总线）** | 有实车档位数据时可按主题风格自由呈现并叠加切档动效；**默认仅能拿到当前激活档位，若同时渲染未选中档位条须列出完整 `A/E/D/S/X1/X2` 防错位**；无数据时 **0 像素收起隐藏** |
| **中优先级（常用辅助）** | 车辆电量 & **电池电压（有电压推荐显示）**、剩余续航、单次里程（`displayedTripDistanceKm`，优先原车 Gen2 里程）、本次极速、本次均速、峰值功率 | 按版面节奏精选 3–5 项排布，清晰易读 |
| **低优先级（仅补位）** | **近期车速曲线**、**航向角 / 指南针**、**GPS 状态与精度**、**当前数据来源**、**最大回收功率** | 不强行上屏、不占大篇幅；仅在无导航/无胎压空缺补位时轻量点缀 |
| **建议精简（尽量不上投屏画面）** | 本次骑行时长、海拔、胎压 `bar` 单位、无真实数据源的静态假档位占位、网页式卡片外框 | 尽量避免出现在仪表投屏画面中（其中省略 `bar` 与不调用 `drawSolidCard` / `drawGlassCard` / 带描边 `drawPill` 由自动化测试守卫） |

### 3.3 5 寸屏物理字高与排版层级建议

| 信息层级 | 典型内容 | 推荐字号 | 底线/上限参考 | 实屏物理字高参考 | 字重与排版建议 |
| :--- | :--- | :--- | :--- | :--- | :--- |
| **L1 主车速** | 实时车速数字 | `100–160 pt` | **`≥ 90 pt`**（5 寸基准） | 约 `9–15 mm` | `.heavy` / `.bold`，绝对主位；小屏通过 `mSp` 自动按人因下限缩放 |
| **L2 次核心数值** | 实时功率（或 G 值）、当前时间、实车档位、里程、车电、电压、续航 | `18–34 pt` | **`≥ 17.5 pt`** | 约 `1.7–3.2 mm` | `.heavy` / `.bold`，尽量无外框，主数字与单位拉开字号差 |
| **L3 紧凑监看状态** | **前后轮胎压数值（省略 `bar`）**、次级状态小计 | `16.5–18.5 pt` | **`16–19 pt`**（适度放大易读且不抢主焦点） | 约 `1.6–1.8 mm` | `.heavy` 等宽数字，配状态色点，省略 `bar`、尽量不套外框 |
| **L4 标签 / 单位 / 胎温** | 中文短标签、`km/h`、`W`、`F/R`、`°C`、数据源 | `11–15 pt`（`F/R` 与胎温 `13–14.5 pt`） | **`≥ 10.5 pt`** | 约 `1.0–1.4 mm` | 优先 `.bold` / `.semibold`，尽量避免细体 |

排版建议与细则：
- **动态数值建议开启等宽数字（`monoDigits: true`）**，防止骑行中数字跳动抖眼。
- **核心实时功率推荐直显完整整数瓦数**：直接显示整数 `W`（如 `1200 W`、`-680 W`），**尽量不要缩写成 `1.2 kW`**。
- **线条与 H.264 4:2:0 保真**：描边推荐走 `mLine(m, w)`（保底 `>= 1.4 px`），避免 1px 细丝在 H.264 4:2:0 下发糊断裂。

### 3.4 天气下雨提示横幅（全主题统一，`WeatherAlertBanner.swift`）

1. **由渲染器统一绘制，主题零改动**：iOS `DashboardRenderer` 与 Android `AndroidDashboardRenderer` 在当前主题绘制完成后统一调用 `drawWeatherAlertBanner(canvas:s:)`，所有官方与社区主题自动获得同一条下雨提示，**主题文件请勿自行再画第二条下雨提示，避免与全局横幅重叠**。
2. **触发与节奏（无状态、按快照时钟推导）**：仅当 `s.weather.rainAlert > 0` 时出现；提醒首次出现（或级别/文案变化）时显示 **12 秒**（0.35 s 淡入、0.6 s 淡出），提醒持续期间每 **10 分钟**重复显示 12 秒。其余时间 0 像素，不常驻、不遮挡车速。
3. **版式**：位于工作区顶部（`topInset` 下方），水平方向自动避开九号右上悬浮车速卡（`floatingKeepout`）；**导航中再让出导航视口一侧**（默认左侧约 30% 工作区宽，原生卡片在左上时镜像让出右侧），绝不遮挡转向箭头与距离；绘制时套 `clipOutKeepouts()`，禁区内 0 像素；高度 `clamp(屏高 × 0.096, 30, 52) px`，宽度最多 11 倍高度并居中；文字 `clamp(高 × 0.46, 14, 24) pt` 粗体白字。
4. **无框规范**：深色半透明底带（`α 0.88`）+ **左侧单边强调色条** + 雨滴图标，不画四边外框（符合 §3.1）。
5. **配色**：「正在下雨」橙色 `rgb(255,150,40)`；「稍后有雨」蓝色 `rgb(80,170,255)`。
6. **文案**（由数据源生成，主题只读）：`正在下小雨 · 注意路滑`、`今天白天有中雨 · 记得带雨具`、`今晚有小雨 · 记得带雨具`（天气词照搬高德原文，雨、雪、雨夹雪、冰雹都算）。
7. **模拟骑行**：开启「下雨天气提醒」时，模拟骑行模式注入一条示例提醒（`今天白天有小雨 · 记得带雨具`），进入模拟后 12 秒内可直接预览横幅效果；关闭开关则不注入。
8. **停车降帧**：横幅显示与淡入淡出期间（`WeatherReading.bannerActive`），`DashboardFrameGate` 视同动效进行中，不降到 2 FPS；提醒级别/文案变化也会立即触发一帧。

---

## 4. 动效平滑过渡、切档动效总线与功率 ↔ 纵向 G 值共用建议

### 4.1 帧率解耦、切档动效总线与首帧直达（`ReactiveThemeState`）
1. 所有响应式主题统一在帧首调用 `beginReactiveThemeFrame(themeKey:canvas:state:powerFX:s:)`，由内核统一按真实 `dt` 推进一阶指数阻尼通道：`navMix`、`powerMix`、`bleMix`、`batteryMix`、`tireMix`、`gearMix`、`speedFrac`、`loadOutFrac`、`loadRegenFrac`、`loadHoldFrac`、`redlineGlow` 及 3D 连续穿梭相位 `warpPhase` / `starPhase` / `rollOffset`。
2. **实车切档动效总线与驻车保帧**：内置 `activeGearLabel` / `previousGearLabel`（旧档滑出 / 新档滑入）、`gearShiftDirection`（`+1` 升档 / `-1` 降档 / `0` 静止）、`gearShiftProgress`（切档后 `0.55 s` 线性推进 `0.0 → 1.0`）、`gearShiftPulse`（`1.0 → 0.0` 指数爆发高光脉冲）及 `gearShiftElapsedSec`；驻车 `0 km/h` 切档时 `DashboardFrameGate` 会自动维持 `0.90 s` 全帧率，确保等红灯/静止切档动效同样丝滑。
3. 当 `dt <= 0`、`dt > 2.0`、切换主题或切换屏幕画像时，自动 **Snap-to-Target（零延迟到位）**，确保离线截图与后台唤醒无半透明残影；在导航结束、功率断开、胎压过期或档位失效的淡出窗口内，自动保留最后一次有效快照（`lastActiveNav` / `lastValidPowerWatts` / `lastValidTires` / `lastValidGear`）防止闪烁 `0W` 或 `--`。

### 4.2 功率与纵向 G 值同组件复用建议
1. **优先单组件复用，尽量不要双摆**：电机实时功率（`W`）与纵向加减速（`±G`）**推荐共用同一个主负载图形与读数载体**，尽量不要在画面角落额外摆放独立的迷你 G 值条或第二套 G 值梯尺，以减少 5 寸小屏的视觉干扰（如特殊遥测主题确需同时展示，也应确保不挤压主车速与核心可读性）。
2. **基于 `ctx.fx.powerMix` 自动无感切换**：
   - 有功率时（`s.vehiclePowerWatts != nil`，`powerMix -> 1`）：正向进度表达动力输出，反向进度表达动能回收，读数推荐显示整数 `W`。
   - 无功率时（`s.vehiclePowerWatts == nil`，`powerMix -> 0`）：同一进度条/圆弧的正向表达加速 `+G`，反向表达制动 `-G`，读数平滑交叉淡入显示 `±0.00 G`。

---

## 5. 原厂实车数据源与参数清单（`TelemetrySnapshot` v3.4）

### 5.1 实车 BLE 寄存器、防呆过滤与跨源解耦规则

| 数据项 | BLE 板址:寄存器 | 原始格式与换算 | 实车防呆与新鲜度策略 | `TelemetrySnapshot` 字段 |
| :--- | :--- | :--- | :--- | :--- |
| **实时车速** | `0x01:0x26` | `UInt16 LE × 0.1 km/h` | 过滤 `0xFFFF` 及 `> 3000`（`>300 km/h` 异常帧）；`6 s` 保鲜 | `speedKmh` |
| **电机实时功率** | `0x01:0xBD` | `Int16 LE` (`1 W`) | 正=输出，负=回收；与车速同轮高频轮询；`6 s` 保鲜 | `vehiclePowerWatts` |
| **车辆电量 SOC** | `0x01:0xB5` | `1B` 或 `2B LE` (`lowByte %`) | 仅接受 `0...100`（拦截未就绪 `0xFF -> 100%` 误判）；`75 s` 保鲜 | `vehicleBatteryPercent` |
| **剩余续航（双模式）** | `0x01:0x25` / `0x01:0xAF` | `UInt16 LE × 0.1 km` | 过滤 `0xFFFF`；支持 `NinebotRangeMode`（`standard` 优先 `0x25` / `precise` 优先 `0xAF`，自动互备回退） | `vehicleRangeKm` |
| **Gen2 原车单次里程** | `0x01:0xB9` | `UInt16 LE × 0.1 km` | 过滤 `0xFFFF`；**与车速源偏好解耦**（即使选 GPS 测速仍同步原车里程，过期自动回退 GPS 积分） | `vehicleTripDistanceKm` / **`displayedTripDistanceKm`** |
| **Gen2 原车运行时长** | `0x01:0xBA` | `UInt16 LE` (`1 s`) | 过滤 `0xFFFF`；与车速源偏好解耦，供手机端实时面板展示 | `vehicleRunningTimeSec` / `displayedTripDurationSec` |
| **原厂胎压与胎温 (TPMS)** | `0x04:0x8A` (`10B`) | M5 P 布局：`后压=b[2]/50 bar`，`前压=b[3]/50 bar`，`后温=b[4]-40 °C`，`前温=b[5]-40 °C` | 字节为 `0` 视为无传感器样本；每 `30 s` 低频轮询，不支持车型超时立即冷却 `60 s / 300 s` 不拖慢车速；`75 s` 保鲜 | `tirePressure` (`TirePressureReading`) |
| **实车档位（双源仲裁）** | `0x01:0x09`（`DIS`）及外接控制器 `gear` | 九号 `1B/2B LE`（高字节为 `0`，低字节 `0..15`：`0→A`、`1→E`、`2→D`、`3→S`、`4→4`、`5→X1`、`6→X2`）；外控 `-1→R`、`0→N`、`1..15→数字档` | **完全按需轮询（默认 `.off` 零发包）**：仅当当前主题声明 `usesGear: true`（且外接控制器未上报档位）或用户展开蓝牙高级车型参数调试区时才轮询 `0x01:0x09`；常规档位主题 `0.42 s`（切档后 `3 s` 突击），换挡动态主题（如 `gearshift`）骑行 `0.20 s` / 驻车 `0.15 s`（外控避让时 `2.4 s`）；过滤 `0xFFFF`、非零高字节及 `> 15` 异常帧，不支持车型自动指数退避冷却 `15 s..300 s`；`15 s` 保鲜；外接控制器有有效档位时优先于九号原厂档位并自动停查九号档位 | `vehicleGear` (`VehicleGearReading`) |

> **里程字段调用约定**：所有仪表主题展示「里程」时，统一读取 **`s.displayedTripDistanceKm`**（或通过 `MetricKind.tripDistance` 自动解析），即可无缝享有「连上九号蓝牙显示原车 Gen2 单次里程、未连蓝牙自动显示手机 GPS 里程」的一致体验。

### 5.2 天气数据源（高德 Web 服务，`WeatherReading`）

| 项目 | 规则 |
| :--- | :--- |
| **Key 与开关** | 直接复用骑行导航填写的高德「Web服务」Key；设置页「下雨天气提醒」开关（默认开，`nd_weather_alert`）关闭后不发任何天气请求。未配置 Key、开关关闭或无 GPS 定位时 `s.weather` 保持空（`hasData == false`、`rainAlert == 0`） |
| **定位到城市** | 当前位置（WGS-84 → GCJ-02）调用 `/v3/geocode/regeo` 取区县 `adcode`；移动超过 **3 km** 才重新逆地理（与上次请求至少间隔 **2 分钟**），平时缓存 |
| **防重入** | 同一时刻最多一组请求：`markAttempt` 置 `inFlight`，请求结束复位；进行中 `needsRefresh` 恒为 `false`，弱网超时也不会每帧重复提交 |
| **实况 + 预报** | `/v3/weather/weatherInfo?extensions=base`（实况天气、气温）+ `extensions=all`（今天白天/夜间天气）；成功后每 **15 分钟**刷新，失败 **2 分钟**后重试；全部在后台线程，失败静默，绝不影响投屏 |
| **下雨判定** | 天气词含「雨 / 雪 / 冰雹」即视为路面湿滑。实况湿滑 → `rainAlert = 2`（正在下）；18:00 前今天白天预报湿滑，或今晚预报湿滑 → `rainAlert = 1`（稍后有雨）；否则 `0` |
| **`alertSinceSec`** | 提醒级别或文案变化那一刻的 `snapshotClockSec` 值（iOS 为 `timeIntervalSinceReferenceDate`，Android 为 epoch 秒），横幅据此计算显示节奏 |
| **精度说明** | 高德个人 Key 只提供实况与逐日（白天/夜间）预报，没有逐小时或分钟级降水，因此只能提示「今天/今晚有雨」，不能精确到几点下雨 |

| `WeatherReading` 字段 | 类型 | 含义 |
| :--- | :--- | :--- |
| `conditionText` | `String` | 实况天气词（如 `多云`），无数据为空串 |
| `temperatureC` | `Double?` | 实况气温 `°C` |
| `rainAlert` | `Int` | `0` 无 / `1` 稍后有雨 / `2` 正在下 |
| `alertText` | `String` | 横幅文案 |
| `alertSinceSec` | `Double` | 见上表 |

实现：Swift `Sources/NinebotDashCore/Weather/AmapWeather.swift` 与 Kotlin `core/weather/AmapWeather.kt` 为逐行孪生，单测分别为 `AmapWeatherTests.swift` / `AmapWeatherTest.kt`。主题如需常驻显示温度，可读 `s.weather.hasData` / `conditionText` / `temperatureC`，无数据时 0 像素隐藏。

---

## 6. 单文件零样板主题开发与自动注册规范（v3.1）

自 v3.1 起，NinebotDash 实现 **「一个 Swift 文件 = 一套完整跨平台主题」**。开发者新增或下线主题时，**无需手动修改任何枚举、渲染器 `switch/when`、App 主题卡片、网页预览 HTML 或 Xcode 工程文件**。

### 6.1 `@ninebot-theme` 文件头元数据契约

在 `Sources/NinebotDashCore/Themes/<MyTheme>Theme.swift` 顶部声明注释块，并实现统一 4 参数绘制入口：

```swift
import Foundation

// @ninebot-theme
// id: mytheme
// swiftCase: myTheme
// kotlinCase: MY_THEME
// order: 110
// name: 主题中文名
// shortTag: 四字短标
// subtitle: 核心视觉卖点一 · 卖点二 · 卖点三
// entry: drawMyTheme
// reactive: true
// navigation: true
// mapBackdrop: true
// continuousDynamic: false

public func drawMyTheme(
    canvas: DashCanvas,
    powerFX: PowerFXState,
    reactiveFX: ReactiveThemeState,
    s: TelemetrySnapshot
) {
    let ctx = beginReactiveThemeFrame(
        themeKey: "mytheme",
        canvas: canvas,
        state: reactiveFX,
        powerFX: powerFX,
        s: s
    )
    let pal = DashThemePalette(...)
    let stage = resolveResponsiveStage(ctx: ctx, policy: UpperLayoutPolicy.expandHeroWhenNoNav)

    canvas.fillRect(rect: DashRect(x: 0.0, y: 0.0, width: ctx.screen.width, height: ctx.screen.height), color: pal.bgPrimary)
    // 若为动态主题 (`continuousDynamic: true`)，在此处（clipOutKeepouts 之前）无裁剪绘制全屏扩散动效 (`0..ctx.screen.width × 0..ctx.screen.height`)

    canvas.save()
    canvas.clipOutKeepouts()

    // 1. 可插拔无框导航视口（无导航时自动 0 像素收起）
    drawNavViewportWidget(
        canvas: canvas,
        slot: stage.navSlot,
        slideOffsetX: stage.navSlideOffsetX,
        ctx: ctx,
        pal: pal,
        frameStyle: NavFrameStyle.seamlessVignette
    )

    // 2. 优先显示无框原厂胎压（自动去掉 bar 单位并适度放大字号；无胎压时自动 0 像素隐藏）
    if hasPriorityTirePressure(ctx) {
        let tpRect = DashRect(x: stage.lowerLeftSlot.rect.minX, y: stage.lowerLeftSlot.rect.maxY - mHy(ctx.metrics, 26.0), width: stage.lowerLeftSlot.rect.width, height: mHy(ctx.metrics, 25.0))
        drawTirePressureWidget(canvas: canvas, rect: tpRect, ctx: ctx, pal: pal, showFrame: false)
    }

    // 3. 使用 mPx / mWx / mHy / mSp / mLine 绘制自适应主车速与功率/G值共用组件
    canvas.restore()
}
```

### 6.2 一键同步与上线前验收命令

编写完单个 `*Theme.swift` 文件后，仅需执行：

```bash
# 1. 自动生成 iOS/Android 注册表、渲染分发器、Kotlin 主题源码与 Xcode 工程，并校验零漂移
python3 Tools/sync_themes.py && python3 Tools/sync_themes.py --check

# 2. 运行 Swift 核心与 CLI 全量自测
swift test && swift run NinebotDashPreview --self-test

# 3. 运行 Android :core 与 :app 单元测试及 Debug APK 构建（Gradle 亦会自动触发 syncThemes）
cd AndroidApp && ./gradlew :core:test :app:testDebugUnitTest :app:assembleDebug

# 4. 导出多车型屏幕画像 × 巡航/导航/胎压矩阵核验图（确认红框遮挡区 0 重叠、5 寸实寸一眼可读）
swift run NinebotDashPreview --dump-screens ./screen_matrix --theme mytheme --keepout-overlay
```
