# gmfm_pac_bridge
PAC3 Bridge for GMFM — GMFM编辑器PAC3部件桥接插件，支持PAC部件树形视图、时间轴代理动画
# PAC3 Bridge for GMFM（GMFM × PAC3 桥接器）

一个独立的 Garry's Mod 插件（addon），为 **GM:FM（GMFM / SPeditor，创意工坊 3817852435）** 的编辑器增加 **PAC3（创意工坊 3527311299）** 部件管理能力——可以理解为「GMFM 里的迷你 PAC3」：

- 在 GMFM 编辑器中选中对象，左栏出现 **「PAC 部件」** 页面，显示它穿着的 PAC3 套装及全部子部件的树形结构；
- 把 PAC3 部件变成可动画的 **代理实体**，在 GMFM 动画集编辑器（ASE）的原生轨道上编辑表情 / 骨骼并打关键帧，插件每帧把代理状态转发给 PAC3 部件；
- 直接在 GMFM 里 **添加 / 删除 / 收编** PAC3 部件；
- **属性编辑器**：拖动滑块即可 **实时看到模型变化**（位置、角度、大小、颜色等），停止改动 0.3 秒后自动保存到套装；
- 代理实体与部件链接 **随场景保存 / 读取**；
- 与 GMFM 的「关闭物理 / make animatable」开关联动，自动迁移 PAC3 套装。

> 本插件 **不修改 GMFM 和 PAC3 的任何文件**。所有交互都走官方公开接口（GMFM 组件 / PAC 注册表 / luadata），并对缺失接口做了容错：没有安装 GMFM 时不报错、安静等待；没有安装 PAC3 时页面给出提示，GMFM 照常工作。

---

## 目录

- [安装](#安装)
- [依赖](#依赖)
- [使用要求](#使用要求)
- [隐私与数据说明](#隐私与数据说明)
- [快速上手](#快速上手)
- [功能详解](#功能详解)
  - [1. 部件树](#1-部件树)
  - [2. 时间轴代理编辑](#2-时间轴代理编辑)
  - [3. 添加部件](#3-添加部件)
  - [4. 删除部件](#4-删除部件)
  - [5. 部件属性编辑器（滑块实时预览）](#5-部件属性编辑器滑块实时预览)
  - [6. 收编穿戴](#6-收编穿戴)
  - [7. 物理开关迁移](#7-物理开关迁移)
  - [8. 场景保存与恢复](#8-场景保存与恢复)
- [控制台命令](#控制台命令)
- [常见问题排查](#常见问题排查)
- [已知说明与限制](#已知说明与限制)
- [文件结构](#文件结构)
- [版本历史](#版本历史)
- [致谢](#致谢)

---

## 安装

### 方式一：文件夹安装（推荐给本地玩家 / 服务器）

把整个 `gmfm_pac_bridge` 文件夹放到：

```
.../GarrysMod/garrysmod/addons/gmfm_pac_bridge/
```

然后在游戏内控制台执行 `lua_refresh`（或重启游戏）。服务器端需要重启服务器或重新载入 Lua。

### 方式二：.gma 安装

用 GMod 主菜单的 Addons（附加组件）安装器安装 `.gma` 文件，或上传创意工坊后订阅。

发布包同时提供 `.zip`（文件夹形式，含 `addon.json` 与 `lua/`）和 `.gma`。

---

## 依赖

| 依赖 | 说明 |
|---|---|
| **GM:FM（GMFM / SPeditor）** | 必需（创意工坊 3817852435）。没有它插件会安静等待，不报错。 |
| **PAC3** | 显示与编辑部件需要（创意工坊 3527311299）。没有 PAC3 时页面提示「未检测到 PAC3」。 |

界面语言随客户端语言自动切换中文 / 英文。

---

## 使用要求

- **游戏版本**：Garry's Mod 正式版（建议较新的 x86-64 分支）；需要 VGUI 的 `DNumSlider` 与 PAC3 当前公开接口。
- **必需组件**：GM:FM（GMFM / SPeditor，创意工坊 3817852435）与 PAC3（创意工坊 3527311299），两者都需启用且版本互相兼容（较新的 GMFM 负责 PAC3 套装的保存与同步）。
- **安装范围**：
  - 单人 / 聆听服务器：安装本插件一次即可；
  - 多人专用服务器：**客户端与服务端都要安装本插件**——套装写入校验、`S.PACSync` 同步、服务端权威代理姿态流与物理开关迁移都在服务端完成；只装客户端时部件树仍可查看，但添加 / 删除 / 属性保存 / 代理姿态会不完整。
- **权限**：需要通过 GMFM 的编辑权限检查（`SPeditor.CanUse(ply)`）；服务器需允许 PAC3（部分服务器禁用 PAC3 或其同步，此时部件树为空或无法编辑）。
- **平台**：Windows 与 Linux 服务器通用，纯 Lua 实现，无额外二进制依赖；不联网、不访问外部服务器。
- **网络开销**：每个代理仅在姿态变化时或每 0.5 秒心跳时发送一个很小的姿态包（实体索引 + UID + 位置 / 角度）；套装写入为 0.3 秒防抖合并发送。
- **与其他插件共存**：本插件只通过公开接口与 GMFM / PAC3 交互；若有其他插件同时改写 `ent.SPeditor_PAC`、替换对象或删除套装，可能与本插件互相覆盖或导致链接失效。

---

## 隐私与数据说明

- **不收集任何个人信息**：插件不含 SteamID、IP、用户名、机器信息采集，也没有统计、遥测、外部 HTTP 请求或第三方上报。
- **代码与配置干净**：插件源码、`addon.json`、`readme.txt` 与本文件中不包含作者本机路径、系统用户名、密钥、令牌或服务器地址；`addon.json` 当前未写入作者 SteamID / 个人资料字段（发布到创意工坊时可按需自行补充作者信息）。
- **网络消息仅限本局客户端 ↔ 服务器**：`GMFMPB_*` 消息只包含套装压缩数据、部件 / 实体 UID、实体索引、代理姿态与诊断计数，不包含个人隐私；诊断请求 `GMFMPB_DiagReq` 的回复只发给发起请求的玩家本人。
- **场景数据保存在本地**：代理实体与部件链接（场景对象序号、套装项、UniqueID）随 GMFM 场景文件保存在玩家自己的游戏存档 / 场景里，由游戏自身读写，本插件不会发送给任何第三方。
- **控制台输出**：仅包含安装 / 代理 / 套装等诊断信息与错误文本，不含个人隐私。

---

## 快速上手

1. 打开 GMFM 编辑器（`gmfm_toggle`）；
2. 在编辑器里选中一个穿着 PAC3 套装的对象（或任意可编辑对象）；
3. 左栏选择 **「PAC 部件」** 标签页，页面显示部件树，默认全部展开；
4. 选中一个部件：
   - 点 **「在时间轴编辑」** → 生成隐藏代理实体，在 ASE 里像普通对象一样编辑表情 / 骨骼 / 打关键帧；
   - 点 **「属性」** → 用滑块实时调整位置、角度、大小、颜色等；
   - 点 **「删除部件」** → 删除该部件及其子部件；
   - 点 **「添加部件」** → 在选中部件下 / 套装顶层 / 新套装项里添加部件；
5. 用 GMFM 保存场景时，代理实体与部件链接自动一并保存。

---

## 功能详解

### 1. 部件树

- 读取两个来源并合并：GMFM 保存的套装（`ent.SPeditor_PAC` / `ent.pac_outfits`）以及直接用 PAC3 编辑器穿在对象上的未保存部件（本地 PAC3 部件池）；
- 单击部件选中（页面底部显示 名称 / 类名 / #UniqueID 前 8 位），再次单击展开 / 折叠；也可以双击或点左侧小箭头；
- 右上角刷新按钮可手动重建部件树（平时也会自动刷新并保持当前选中部件）；
- 已保存套装与 PAC3 编辑器预览部件都会显示，未保存部件在操作时会自动收编（见 [收编穿戴](#6-收编穿戴)）。

### 2. 时间轴代理编辑

GMFM 的时间轴无法直接给 PAC3 部件打关键帧（PAC3 部件是客户端渲染实体），因此插件为部件创建一个 **同模型的隐藏代理实体**：

1. 选中一个可动画的部件（model2 / bone3 / flex 等），点页面底部代理栏的 **「在时间轴编辑」**；
2. 生成名为 `[PAC] ...` 的隐藏代理实体，自动出现在 GMFM 动画集编辑器（ASE）里（在场景里是一个普通对象，但被标记为隐藏、不渲染）；
3. 在 ASE 里选中该代理，像普通对象一样编辑表情（Face 面板）或骨骼，在原生时间轴上打关键帧并播放——插件每帧把代理状态转发给 PAC3 部件：
   - **表情（flex）**：直接转发到部件所属实体；
   - **变换（位置 / 旋转）**：把代理的世界位移 / 旋转换算到 PAC3 部件所在骨骼的局部矩阵再写回，因此旋转过的骨骼（如手部）上的部件也会沿正确方向平滑跟随；
   - 代理姿态使用 **服务端发布的权威姿态**（布娃娃代理为根物理体，即 GMFM `SetTransform` 实际写入的姿态），避免客户端骨骼插值抖动导致部件抽搐；
   - 代理回到生成姿态时，部件精确写回基准姿态；
4. 再次点按钮（**「移除代理」**）删除代理实体；
5. 代理实体的关键帧由 GMFM 场景系统原生持久化，读档后自动恢复并继续驱动部件。

> 说明：带 `AimPart` / `AimPartName` / `EyeAngles` 的部件、带 `FollowPart` 或非 1 缩放的 `bone3` 部件会自动退回近似的增量转发模式，在旋转骨骼上精度略低；model2 / 旧版 model / bone3 走精确矩阵求解。

### 3. 添加部件

1. 选中对象（可先在树里选中一个部件作为父部件）；
2. 点部件树上方 **「添加部件」**，在对话框中选择：
   - **类型**：PAC3 注册的全部部件类型（常用类型排前：模型 model2 / 分组 group / 骨骼 bone3 / 表情 flex / 面部姿势器 faceposer / 动画 / 光源 light2 / 精灵 / 文字 / 特效 / 粒子 / 声音 / 拖尾 / 光环 …；列出全部已注册类型）；
   - **名称**：可留空；
   - **模型（model2）**：从场景对象 / 预设下拉选择，或手动输入 `models/... .mdl`；
   - **骨骼（model2 / bone3）**：从对象模型的骨骼列表选择；
   - **表情（flex）**：从对象模型的表情列表选择（也可留空，之后在「属性」里选）；
   - **添加到**：
     - 选中部件的子部件（前提：选中部件在已保存套装中）；
     - 某套装项的顶层；
     - 新的套装项（新建一个套装项；GMFM 上限为 8 套，已满 8 套时该选项变为 **「新的套装项（已达 8 套上限，将作为顶层部件并入较空的套装）」**，新部件作为额外顶层部件合并进压缩数据最小的那个套装项）；
3. 点「确定」：客户端解码套装 → 修改 → 重新编码发送给服务器；服务器校验后写入 `ent.SPeditor_PAC` 并 `S.PACSync`，GMFM 重新挂载套装，部件树与 PAC3 编辑器随即出现新部件；
4. 新部件使用新的 UniqueID；原有部件保留原 UniqueID，已有代理 / 关键帧不受影响；
5. 非 model2 / group / bone3 的部件只写入 `ClassName / UniqueID / Name`，其余字段由 PAC3 按默认值补全，之后可在「属性」里逐项调整。

> 对象没有任何 PAC3 套装也可以直接用「添加部件」（例如刚在 GMFM 模型浏览器创建、还没穿过 PAC3 装扮的模型）：选「新的套装项」或（8 套已满时）「并入已有套装」。

### 4. 删除部件

1. 在部件树中选中要删除的部件（未保存的 PAC3 编辑器部件会先自动收编进套装再弹出确认框）；
2. 点「删除部件」，确认框显示将删除的部件名与子部件总数；
3. 确认后：该部件及整棵子树从套装中移除，对应的代理链接与独立轨关键帧一并清理；若它是该套装项最后一个根部件，则整个套装项被移除（与 GMFM 自带 PAC3 窗口一致）。

### 5. 部件属性编辑器（滑块实时预览）

1. 在部件树选中一个部件，点代理栏的 **「属性」**（未保存的 PAC3 编辑器部件会先自动收编进套装）；
2. 对话框按 PAC3 注册表里该部件类的属性元数据（`StorableVars` / `GetPropData`）自动生成控件：
   - **开关** → 复选框；
   - **数字** → 可拖动滑块（右侧数字框也可直接输入）；
   - **带枚举的属性** → 下拉框；
   - **文本** → 输入框；
   - **Vector / Angle** → 每个分量一条滑块（如 `Position.x / y / z`、`Angles.p / y / r`）；
   - **Color** → `r / g / b / a` 四条 0–255 滑块；
3. **实时预览**：拖动滑块 / 勾选 / 切换枚举时，立即用 PAC3 编辑器同款接口 `part:SetProperty(属性名, 值)` 写到当前挂载的部件上，**画面马上变化**，不需要等服务器往返或套装重挂载——就像 GMFM 和 PAC3 编辑器一样，鼠标拖动即可看到效果；
4. **自动保存**：停止改动约 0.3 秒后，把本次对话框内改过的全部属性以当前值写入对象保存的套装（解码 → 改对应节点 → 重新编码 → 服务器写入 `ent.SPeditor_PAC` 并 `PACSync` 重挂载）；
5. 滑块范围优先取 PAC3 元数据 `editor_clamp` / `editor_round`；没有元数据的按属性名给常用范围：
   - `Position` / `PositionOffset` / `AngleOffset`：−100–100
   - `Angles`：−180–180
   - `Size`：0–5（随当前值扩大，负值对称）
   - `Weight` / `Alpha` / `Opacity`：0–1
   - `Scale`：−5–5
   - `Color` 向量：0–1（PAC3 model 的 Color 是 0–1 向量）
   - 其它数字：以当前值为中心 ±|当前值|；
   - 当前值总会包含在范围内；要设置超出范围的值，直接在滑块数字框输入（仍受 PAC3 `editor_clamp` 限制）；
6. 文本类属性（如 `Model` 路径、`Material`）**不实时预览**，只在停顿 0.3 秒后保存，避免输入中间路径时反复加载模型；
7. 对话框内每次修改都会按部件 UniqueID 重新定位部件，套装重挂载后仍可继续编辑。

> 带枚举的属性（如数值型的 `Style`）显示为下拉框而非滑块，这是正常的。

### 6. 收编穿戴

直接用 PAC3 编辑器在对象身上添加 / 调整的部件（尚未保存为 PAC3 套装文件）在部件树里可见，但属于「预览部件」：

- 这类部件不在 GMFM 的 `ent.pac_outfits` 里，而是存放在本地玩家的 PAC3 部件池中（根分组 `OwnerName` 指向对象实体索引）；
- 插件同时读取两个来源（`PB.Roots` / `PB.PacRoots`），所以用 PAC3 编辑器直接穿在地图对象（如 Make Animatable 生成的 `prop_animatable`）上的部件也会显示在部件树里；
- 选中对象，点部件树上方 **「收编穿戴」**：未保存的根部件通过 PAC3 自带 `part:ToTable()` 序列化，写入该对象的一个新套装项（占用 1 个套装名额，最多 8 套），随后重新挂载；原 PAC3 编辑器部件会被清除（服务端 pace 记录 + 客户端本地部件），避免与已保存套装重复渲染；
- 若已有 8 个套装项，则把收编的根部件作为额外顶层部件合并进压缩数据最小的套装项（受该项 60000 字节压缩上限约束）；
- 若直接对未保存部件点 **「属性」/「删除部件」/「在时间轴编辑」/「添加子部件」**，插件会先自动完成同样的收编（提示「已自动收编为套装」）再继续操作；
- 收编后即可正常删除、做代理、编辑属性。

### 7. 物理开关迁移

对对象使用 GMFM 的「关闭物理 / make animatable」（物理开关）时，GMFM 会用同模型的新对象替换旧对象：

- 旧对象若有 PAC3 套装（`ent.SPeditor_PAC`），服务端在旧对象移除时自动查找玩家名下刚创建（10 秒内）、同模型、尚无套装、SPeditor UID 更新的新对象，把套装数据复制过去并 `S.PACSync`，客户端随即把套装穿到新对象上；
- 普通删除（没有对应新对象）不会触发迁移；
- 注意：直接用 PAC3 编辑器穿在旧对象上的部件（玩家 PAC3 部件池）**不随物理开关迁移**——请先「收编穿戴」保存套装再切换物理，或在 make animatable 之后再用 PAC3 穿戴。

### 8. 场景保存与恢复

- 场景保存时，插件通过 `COMP:SceneData` 把「部件 ↔ 代理实体」链接按场景对象序号以及 UniqueID / 套装项 / 部件文件内 UniqueID 保存；
- 读取场景时，服务器把链接随 `GMFMPB_RestoreLinks` 消息发给客户端；客户端等待对象与代理实体生成、GMFM 的 `S.PACSync` 挂载完套装后，依据文件名 UniqueID 重新找到部件并恢复转发，同时把保存时的基准姿态写回；
- 代理实体的时间轴关键帧由 GMFM 场景系统原生持久化并重映射到恢复后的对象；
- 15 秒内找不到对应部件或对象的链接会超时丢弃并输出日志（`gmfm_pacbridge_proxy` 的 pending 列表可见）。

---

## 控制台命令

| 命令 | 作用 |
|---|---|
| `gmfm_pacbridge_selftest` | 打印加载状态、组件与页面注册状态、当前选中对象、部件树全量转储；根部件数量分列 `ent.pac_outfits` 槽位数与 PAC3 编辑器根数。**排障先看这条。** |
| `gmfm_pacbridge_nodes` | 打印页面 DTree 实际包含的节点（文本、展开状态、子节点数、所属部件），区分「数据问题」与「界面问题」。 |
| `gmfm_pacbridge_proxy` | 打印代理实体列表、待恢复链接（pending）、每个代理的原始 / 运行时 UID 与套装项、变换转发模式（`matrix:movable` / `matrix:bone3` / `legacy:原因` / `rest`）、部件基准与实时 Position/Angles、代理世界位置、每个 flex 的 proxy / part 权重；v0.5.5 起含 `debug / pose / base / bone B / sent` 行；v0.5.6 起含 `hook` 行（转发 Think 计数、服务端姿态包计数）与 `server` 行（服务端链接与姿态计数）。 |
| `gmfm_pacbridge_server` | 向服务端查询代理链路诊断（服务端链接数 / 本玩家链接数 / 有效代理数 / poseSent / poseTicks / LinkSync 收包·接受·拒绝计数与最后拒绝原因），结果缓存 10 秒并显示在 `gmfm_pacbridge_proxy` 的 `server` 行。 |
| `gmfm_pacbridge_trace [秒数]` | 以 10Hz 采样打印代理转发状态，默认 4 秒（0.5–30，最多 200 条，`0` 提前停止）。先执行 `gmfm_pacbridge_trace 6` 再拖动代理，观察 `src`、`pose`、`solved`、`live` 是否平滑。 |
| `gmfm_pacbridge_outfits` | 打印当前选中对象的套装项数量、PAC3 编辑器根数，以及每一项的名称、压缩大小；解码每个节点列出类名、名称、文件内 UniqueID、是否已挂载及运行时 UniqueID（或候选 UID）。 |

---

## 常见问题排查

**Q：页面显示「未检测到 PAC3」或部件树为空？**
确认 PAC3 已安装并在创意工坊启用；执行 `gmfm_pacbridge_selftest` 看加载状态。若对象刚在 PAC3 编辑器里穿戴了未保存部件，查看 `gmfm_pacbridge_outfits` 里的 PAC3 编辑器根（PAC3-owned roots）数量；确认对象确实被选中。

**Q：部件在 PAC3 里能看到，但在 GMFM 里点属性 / 删除提示「该部件不在对象保存的 pac3 套装中」？**
该部件是未保存的 PAC3 编辑器部件。对它的属性 / 删除 / 添加子部件 / 时间轴编辑会自动先收编再继续（v0.5.3 起）；若自动收编超时（5 秒）或失败（服务器拒绝 / 套装超过 60000 字节），请手动点「收编穿戴」后重试。

**Q：拖动 / 旋转代理时 PAC3 部件抽搐？**
1. 先执行 `gmfm_pacbridge_server`，再执行 `gmfm_pacbridge_proxy`，看 `hook` 行 `ticks` 是否增长、`pose packets` 是否增长、`src` 是否为 `server`；
2. 执行 `gmfm_pacbridge_trace 6` 并立即拖动代理：
   - `src` 应在 `server`（短暂 `server-stale` 表示服务端姿态超过 2 秒未更新，沿用最后服务端姿态；回退 `client/ent` 说明从未收到服务端姿态）；
   - 若 `pose` 平滑而 `solved` / `live` 跳变，问题在骨骼矩阵 / 求解 / 部件写入；
   - 若 `server` 自身跳变，问题在 GMFM 服务端布娃娃放置。

**Q：代理在 ASE 里改了表情但 PAC3 部件不动？**
用 `gmfm_pacbridge_proxy` 看每个 flex 的 `proxy` 与 `part` 权重：是「代理读到 0」（flex 未同步到客户端）还是「转发没写」（part 值没变）。确认代理与部件是同模型（flex 为同模型同索引直接转发）。

**Q：读档后代理链接没恢复？**
看 `gmfm_pacbridge_proxy` 的 pending 列表卡在哪一项；确认套装随对象已保存、对象与代理实体的 `SPeditor_UID` 匹配。若套装被外部改动导致文件名 UniqueID 改变，链接会在 15 秒后超时丢弃并记录日志。

**Q：「收编穿戴」提示没有未保存的部件？**
说明当前对象所有根部件都已在 `ent.SPeditor_PAC` 中，无需收编；或部件属于其他玩家（多人服务器上只能识别本地玩家自己的 PAC3 编辑器部件）。

**Q：属性滑块拖到极限也调不到想要的数值？**
滑块范围是按 PAC3 元数据 / 属性名估算的，直接点滑块右侧数字框输入数值（仍受 PAC3 `editor_clamp` 限制）。

**Q：拖动属性滑块后套装重挂载瞬间预览闪回旧值？**
正常现象：套装每次防抖重挂载约 0.2–0.4 秒，期间部件可能短暂回到旧值再被新套装刷新。

---

## 已知说明与限制

- **不改动 GMFM / PAC3 源码**：只调用公开接口，并对缺失接口容错。
- **8 套上限**：`S.PAC_MAX_OUTFITS = 8` 是 GMFM 原生硬编码上限；本插件不改 GMFM 源码。8 套已满时，添加 / 收编的部件会合并进压缩数据最小的套装项（受该项 60000 字节压缩上限约束）。套装同步消息的协议极限为 15 套；单个套装项内部件数量没有上限，只受 60000 字节压缩大小限制。
- **套装编解码**：使用 PAC3 自带 luadata（PAC3 编辑器同一套读写器）；未知类型的字段值（如自定义 userdata）会被丢弃，标准部件字段均支持。
- **属性编辑器**：只列出 PAC3 注册表声明为可存储（`StorableVars`）且未隐藏的属性，跳过 UniqueID / 部件引用 UID / 多行备注等内部字段；未知值类型只读显示类型名。实时预览直接改当前挂载的部件对象；若该部件正被代理链接驱动 `Position/Angles`，代理移动时以代理为准，代理静止后可用滑块调整基准。部分 PAC3 `editor_onchange` 内部引用全局 `pace.current_part`（如 `Skin`），已用 pcall 保护，失败则按原值写入。
- **多人服务器**：只能识别本地玩家自己的 PAC3 编辑器部件；其他玩家穿的 PAC3 套装不在本地部件池中，除非由 GMFM 保存套装同步（`ent.pac_outfits`）。服务器端 Lua 需安装本插件才能同步套装写入与物理开关迁移。
- **代理实体**：是场景里的隐藏对象，会随场景保存；model2 用部件自己的模型，bone3 / flex / 其它无自身模型的部件改用所属对象的模型生成代理，都没有模型时提示无模型可代理。部件被外部重挂载导致运行时 UID 变化时，旧代理会因找不到部件而被移除。
- **物理开关迁移**：匹配条件为同主人、刚创建（10 秒内）、同模型、尚无套装、SPeditor UID 更新；普通删除不迁移。旧对象被 GMFM 记入撤销堆时也带原套装，撤销恢复旧对象后可能与新对象各有一份。直接由 PAC3 编辑器穿在旧对象上的部件不在迁移范围内。
- **添加对话框的其它部件类型**只写最小字段，可能包含需要后续在 PAC3 / 属性里配置才有可见效果的部件（如 script / command 等高级部件请谨慎添加）。

---

## 文件结构

```
gmfm_pac_bridge/
├── addon.json
├── README.md                 本使用文档
├── readme.txt                详细开发/更新记录（含各版本修复细节）
└── lua/
    ├── autorun/
    │   ├── gmfm_pac_bridge.lua          服务端入口
    │   └── client/
    │       └── gmfm_pac_bridge_init.lua 客户端入口
    └── gmfm_pac_bridge/
        ├── sh_bridge.lua       共享工具（语言、部件查找、UID 候选等）
        ├── sh_lang.lua         中英文界面文本
        ├── cl_ui_tree.lua      左栏「PAC 部件」页面与部件树
        ├── cl_ui_track.lua     代理栏（在时间轴编辑 / 移除代理 / 属性 / 添加 / 删除 / 收编）
        ├── cl_ui_outfit.lua    添加 / 删除 / 属性对话框
        ├── cl_track.lua        独立轨（已由代理实体取代）
        ├── cl_outfit.lua       套装读写、收编、自动收编（EnsureSaved）
        ├── cl_proxy.lua        代理实体创建、每帧转发、骨骼局部矩阵求解、姿态接收
        ├── cl_selftest.lua     控制台自检命令
        ├── sv_outfit.lua       服务端套装校验与同步、链接保存、物理开关迁移
        └── sv_proxy.lua        服务端代理实体创建 / 删除、权威姿态发布、诊断
```

---

## 版本历史

| 版本 | 日期 | 内容 |
|---|---|---|
| **v0.6.0** | 2026-12-15 | 属性编辑器升级：数字 / Vector / Angle / Color 改为可拖动滑块，拖动实时预览（`part:SetProperty`），停顿 0.3 秒后自动保存（发送会话内全部改动）。 |
| v0.5.6 | 2026-12-15 | 修复代理拖动抽搐：修正 `C.GetEntityTransform` 调用参数、布娃娃不使用实体原点、钩子改用原生 `hook.Add` 避免加载顺序问题；新增服务端诊断 `gmfm_pacbridge_server`。 |
| v0.5.5 | 2026-12-15 | 服务端权威代理姿态流（`GMFMPB_ProxyPose`，布娃娃为根物理体），避免客户端姿态抖动；新增 `gmfm_pacbridge_trace`。 |
| v0.5.4 | 2026-12-15 | 变换转发改为骨骼局部矩阵求解（`Q = B⁻¹·D·B`），修复旋转骨骼上的部件抽搐 / 方向错误。 |
| v0.5.3 | 2026-12-15 | 编辑未保存 PAC3 编辑器部件时自动收编（`EnsureSaved`）；无自身模型部件的代理模型回退。 |
| v0.5.2 | 2026-12-15 | 识别并收编直接用 PAC3 编辑器穿在对象上的部件（如 `prop_animatable`）。 |
| v0.5.1 | 2026-12-15 | 8 套上限时自动并入最空套装项。 |
| v0.5.0 | 2026-12-15 | 阶段五：收编穿戴、物理开关迁移、通用属性编辑器、全部 PAC3 部件类型。 |
| v0.4.2 | 2026-12-14 | 清理页面底部乱码；代理链接跨重挂载保留；树重建保持选中。 |
| v0.4.1 | 2026-12-14 | 兼容 PAC3 运行时 UniqueID 两种候选（原值 / 哈希值）。 |
| v0.4.0 | 2026-12-14 | 阶段三 + 阶段四：场景持久化、添加 / 删除部件。 |
| v0.3.2 | 2026-12-14 | 修复代理未生成时转发竞态报错。 |
| v0.3.1 | 2026-12-14 | 修复代理生成后部件位移；使用 GMFM 同款 `GetEntityTransform`。 |
| v0.3.0 | 2026-12-14 | 阶段二：代理实体与时间轴转发。 |
| v0.2.0 | 2026-12-14 | 独立部件轨（已由代理实体取代）。 |
| v0.1.0 | 2026-12-14 | 阶段一：部件树展示与自检命令。 |

> 更详细的逐版本修复说明见同目录 `readme.txt`。

---

## 致谢

- **GM:FM（GMFM / SPeditor）** 作者与贡献者
- **PAC3** 作者与贡献者
- 本插件不包含 GMFM 或 PAC3 的任何代码与资源，仅通过公开接口与其协作。
# gmfm_pac_bridge
PAC3 Bridge for GMFM — Bridge add‑on to bring PAC3 part tree & timeline‑driven animation support inside GMFM editor

# PAC3 Bridge for GMFM (GMFM × PAC3 Bridge Addon)
A standalone Garry's Mod add‑on that extends **GM:FM (GMFM / SPeditor, Workshop ID: 3817852435)** editor with full‑fledged **PAC3 (Workshop ID: 3527311299)** part management capabilities. Think of it as a mini PAC3 built‑into GMFM:

- When selecting an entity inside the GMFM editor, a new **PAC Parts** tab appears in the left panel, displaying a complete tree view of PAC3 outfits and nested child parts applied to the entity.
- Convert PAC3 render‑only parts into animatable **proxy entities**. You can edit flex expressions / bones and place keyframes on native GMFM Animation Set Editor (ASE) tracks. The add‑on forwards proxy pose state to corresponding PAC3 parts every frame.
- Add, delete and ingest PAC3 parts directly within GMFM UI.
- Built‑in property editor: adjust position, angles, scale, color and more via interactive sliders with real‑time visual preview. Changes auto‑save to outfit after a 0.3‑second idle debounce.
- Proxy‑to‑part links persist and restore together with GMFM scenes.
- Automatically migrate PAC3 outfits when toggling GMFM “disable physics / make animatable”.

> This add‑on **does not modify any source files of GMFM or PAC3**. All interactions go through public exposed APIs (GMFM components, PAC registry, luadata). Graceful fallback is implemented for missing dependencies: it stays dormant without errors if GMFM is absent; a warning message is shown on the tab if PAC3 is missing while GMFM keeps working normally.

---

## Table of Contents
- [Installation](#installation)
- [Dependencies](#dependencies)
- [Requirements](#requirements)
- [Privacy & Data Statement](#privacy--data-statement)
- [Quick Start](#quick-start)
- [Feature Details](#feature-details)
  - [1. Part Tree](#1-part-tree)
  - [2. Timeline Proxy Animation](#2-timeline-proxy-animation)
  - [3. Add Part](#3-add-part)
  - [4. Delete Part](#4-delete-part)
  - [5. Part Property Editor (Real‑time Slider Preview)](#5-part-property-editor-real-time-slider-preview)
  - [6. Ingest Outfit](#6-ingest-outfit)
  - [7. Physics Toggle Outfit Migration](#7-physics-toggle-outfit-migration)
  - [8. Scene Save & Restore](#8-scene-save--restore)
- [Console Commands](#console-commands)
- [Troubleshooting](#troubleshooting)
- [Known Limitations & Notes](#known-limitations--notes)
- [File Structure](#file-structure)
- [Changelog](#changelog)
- [Credits](#credits)

---

## Installation
### Method 1: Folder Install (Recommended for Local / Servers)
Place the whole `gmfm_pac_bridge` folder into:
```
.../GarrysMod/garrysmod/addons/gmfm_pac_bridge/
```
Run `lua_refresh` in the in‑game console or restart the game. Servers require a server restart or Lua reload.

### Method 2: .gma Install
Install the `.gma` file via Garry’s Mod main menu add‑on installer, or publish it to Steam Workshop for subscription.
Release packages provide both `.zip` (contains `addon.json` and `lua/` folder) and `.gma`.

---

## Dependencies
| Dependency | Notes |
|---|---|
| **GM:FM (GMFM / SPeditor)** | Required (Workshop ID: 3817852435). The add‑on remains dormant if missing. |
| **PAC3** | Required for viewing and editing PAC parts (Workshop ID: 3527311299). Tab will show “PAC3 not detected” when unavailable. |

UI automatically switches between Chinese and English according to client game language setting.

---

## Requirements
- **Game Build**: Official Garry’s Mod build (x86‑64 branch recommended). Requires VGUI `DNumSlider` and current public PAC3 APIs.
- **Mandatory Addons**: Both GMFM and PAC3 must be enabled and mutually compatible. Newer GMFM versions handle PAC outfit saving and synchronization.
- **Deployment Scope**:
  - Single‑player / Listenserver: install add‑on once.
  - Dedicated multiplayer server: **install on both client and server**. Outfit validation, `S.PACSync`, server‑authoritative proxy pose streaming and physics‑toggle migration run server‑side. With client‑side‑only install: part tree may display, but add‑part, delete‑part, property saving and proxy pose forwarding will be incomplete.
- **Permissions**: Subject to GMFM edit permission check `SPeditor.CanUse(ply)`. Some servers disable PAC3 or PAC synchronization, resulting in empty part trees or broken editing.
- **Platform**: Works on Windows and Linux servers. Pure‑Lua implementation with zero binary dependencies. No outbound network connections.
- **Network Overhead**: Each proxy sends minimal pose packets (entity index + UID + position / angles) only on pose change or every 0.5‑second heartbeat. Outfit writes are merged and sent after 0.3‑second debounce.
- **Coexistence with Other Addons**: Interacts only via public APIs. Conflicts may occur if other addons overwrite `ent.SPeditor_PAC`, replace entities or delete outfits, breaking proxy‑part links.

---

## Privacy & Data Statement
- **No personal‑data collection**: No SteamID, IP address, username, hardware telemetry, external HTTP requests or third‑party reporting of any kind.
- **Clean source configuration**: Source files, `addon.json` and documentation contain no local file paths, usernames, keys or tokens. `addon.json` leaves author SteamID blank (you may fill it before Workshop publication).
- **Network messages stay within the game session**: `GMFMPB_*` net messages carry compressed outfit data, part / entity UIDs, entity indexes, proxy poses and diagnostic counters only. Diagnostic replies `GMFMPB_DiagReq` reply exclusively to the requesting player.
- **Scene data stays local**: Proxy‑part links (scene object index, outfit entry, UniqueID) are saved inside native GMFM scene files on your local machine and never transmitted externally.
- **Console output**: Only diagnostic logs for add‑on loading, proxies and outfits; no private information.

---

## Quick Start
1. Open GMFM editor with `gmfm_toggle`.
2. Select an entity that wears PAC3 outfits (or any editable entity).
3. Switch to the **PAC Parts** tab in left sidebar. Part tree expands by default.
4. Select a part:
   - Click **Animate in Timeline**: spawn hidden proxy entity. Edit expressions / bones and add keyframes inside ASE as with ordinary entities.
   - Click **Properties**: adjust position, rotation, scale, color etc. via sliders with live preview.
   - Click **Delete Part**: remove this part and its subtree.
   - Click **Add Part**: insert new part as child of selected node, at outfit root or inside a new outfit slot.
5. When saving GMFM scenes, proxy‑part links are persisted automatically.

---

## Feature Details
### 1. Part Tree
- Merges two data sources: GMFM‑saved outfits (`ent.SPeditor_PAC` / `ent.pac_outfits`) and unsaved preview parts from local PAC3 editor part pool.
- Click to select a part (displays name / class / first‑8‑chars of UniqueID at bottom panel); click again or use arrow icon to expand / collapse nodes. Double‑click also toggles expand state.
- Manual refresh button rebuilds tree while preserving current selection.
- Both persisted outfits and unsaved PAC editor preview entries appear. Unsaved parts will be auto‑ingested upon modification (see [Ingest Outfit](#6-ingest-outfit)).

### 2. Timeline Proxy Animation
GMFM timeline cannot operate directly on PAC3 render‑only parts. This add‑on creates **hidden proxy entities** for animatable PAC parts:

1. Select an animatable part (`model2` / `bone3` / `flex`, etc.), click **Animate in Timeline**.
2. A hidden proxy entity named `[PAC] …` spawns and appears inside ASE; it exists in‑world but stays non‑rendering.
3. Select proxy inside ASE. Edit flex faces or bones and place native timeline keyframes. Every frame the add‑on converts proxy state back to PAC part parameters:
   - **Flex expressions**: weights are forwarded to the host entity.
   - **Position / Rotation**: world‑space transform of proxy is mathematically converted into local matrix relative to the parent bone of PAC part. This ensures correct orientation for parts attached to rotated bones such as hands.
   - Proposes use **server‑authoritative pose data** (root physics ragdoll transform set by GMFM `SetTransform`), avoiding jitter caused by client‑side bone interpolation.
   - When proxy returns to its spawn baseline pose, PAC part restores exact base transform.
4. Click **Remove Proxy** to destroy proxy entity.
5. Keyframes belonging to proxies are saved natively inside GMFM scenes and automatically restored on scene‑load to resume driving PAC parts.

> Note: Parts with `AimPart` / `AimPartName` / `EyeAngles`, `FollowPart` or non‑unit‑scale `bone3` fall back to approximate delta forwarding with minor precision loss on rotated bones. Exact matrix solving applies for standard `model2`, legacy `model` and normal `bone3`.

### 3. Add Part
1. Select host entity or target parent part inside tree view.
2. Click **Add Part** above part tree and fill dialog parameters:
   - **Type**: all PAC3‑registered part types (commonly‑used on top: `model2`, `group`, `bone3`, `flex`, `faceposer`, `animation`, `light2`, sprite, text, effect, particle, sound, trail, glow … full list of registered classes).
   - **Name**: optional.
   - **Model (model2)**: pick from scene entities / presets or manually input `models/xxx.mdl`.
   - **Bone (model2 / bone3)**: select bone index from host entity bone list.
   - **Flex (flex)**: select flex controller from host entity (can leave blank and configure later in Properties panel).
   - **Add To**:
     - Child of selected part (only valid for parts inside saved outfit).
     - Root entry of existing outfit slot.
     - New outfit slot (GMFM hard‑limit: maximum 8 slots). When all 8 slots are occupied: “New outfit slot (slot limit reached; will merge as top‑level part into the least‑compressed existing outfit)”.
3. Confirm: client decodes outfit data, applies modifications, encodes and sends update to server. Server validates and writes to `ent.SPeditor_PAC` followed by `S.PACSync`. GMFM reloads outfit; new node appears both in add‑on tree and PAC3 editor.
4. New parts receive fresh UniqueID. Existing parts retain their UniqueID; existing proxies and keyframes remain unaffected.
5. Non‑`model2` / `group` / `bone3` parts only store minimal `ClassName / UniqueID / Name`. Remaining properties assume PAC3 defaults and can be tweaked later via Properties dialog.

> You can add parts to entities with zero pre‑existing PAC outfits: choose new outfit slot or merge into existing slot when full.

### 4. Delete Part
1. Select target part inside tree view. Unsaved PAC‑editor‑only parts are auto‑ingested before confirmation prompt.
2. Click **Delete Part**. Confirm dialog shows part name and total count of child nodes to be removed.
3. On confirmation: selected part and its entire subtree are purged from outfit storage. Associated proxy links are cleaned. If removed node was last root entry of an outfit slot, the whole slot gets removed (consistent with GMFM built‑in PAC UI behavior).

### 5. Part Property Editor (Real‑time Slider Preview)
1. Select a part in tree and click **Properties**. Unsaved preview parts trigger auto‑ingest first.
2. Dialog auto‑generates controls according to PAC3 registry metadata `StorableVars` / `GetPropData`:
   - Boolean → checkbox
   - Numeric value → draggable slider (direct numeric input on text box allowed)
   - Enumerated values → dropdown selector
   - Text → input box
   - Vector / Angle → separate sliders for each component (`Position.x/y/z`, `Angles.p/y/r`)
   - Color → four sliders for `r/g/b/a` ranging from 0‑255
3. **Live preview**: dragging sliders, toggling checkboxes or switching dropdowns immediately calls PAC3 native `part:SetProperty(key, value)` against active mounted part; visual updates happen instantly without waiting for server round‑trip or outfit reload.
4. **Auto‑save**: after stopping edits for ~0.3 seconds, all modified values within dialog are encoded back into outfit storage: decode → modify node → re‑encode → server writes `ent.SPeditor_PAC` and triggers `PACSync` outfit reload.
5. Slider bounds respect PAC3 `editor_clamp` / `editor_round` metadata when available. Heuristic fallback ranges for common properties:
   - `Position` / `PositionOffset` / `AngleOffset`: −100–100
   - `Angles`: −180–180
   - `Size`: 0–5, extends dynamically for larger values; negative values symmetric
   - `Weight` / `Alpha` / `Opacity`: 0‑1
   - `Scale`: −5–5
   - PAC3 model `Color` vector: 0‑1
   - Other numeric fields: centered around current value ± abs(current value).
   Current working value is always within slider range. Input raw numbers on textbox to go beyond slider visual bounds (still constrained by PAC3 `editor_clamp`).
6. Text‑type fields such as `Model` path and `Material` do **not** apply live preview; they only commit after debounce to avoid repeated model loading during typing.
7. Every write relocates target part by its UniqueID, maintaining edit session continuity even after outfit reload.

> Enumerated numeric properties like `Style` render as dropdown instead of slider; expected behavior.

### 6. Ingest Outfit
Parts created in PAC3 editor UI but never saved as outfit files appear in part tree as preview‑only entries:
- These do not live inside GMFM `ent.pac_outfits`, but in local client PAC3 part pool, with root group `OwnerName` pointing to entity index.
- Add‑on reads both sources (`PB.Roots` / `PB.PacRoots`). Parts applied via PAC3 editor onto entities such as `prop_animatable` created by Make Animatable are visible.
- Select entity and click **Ingest Outfit**: unsaved root parts get serialized with PAC3 native `part:ToTable()` and written into a new outfit slot (max total of 8). Outfit reloads afterwards. Original PAC editor parts get cleared both server‑side pace records and client‑side pool to prevent duplicate rendering.
- When all 8 outfit slots are occupied, ingested content merges into outfit entry with smallest compressed byte size (subject to per‑entry 60000‑byte hard compression limit).
- Triggering Properties / Delete Part / Animate in Timeline / Add Child Part on unsaved preview parts automatically runs ingest first with notification “Automatically ingested into outfit”.
- After ingestion, full feature set including deletion and proxy animation becomes available.

### 7. Physics Toggle Outfit Migration
When you toggle GMFM “disable physics / make animatable”, GMFM replaces old ragdoll entity with a new entity sharing the same model.
- If old entity carries `ent.SPeditor_PAC` PAC outfits, server detects newly‑spawned matching entity within 10 seconds: same owner, same model, no existing outfit data, updated `SPeditor_UID`. Outfit data copies over and `S.PACSync` pushes to client so PAC renders on new entity.
- Plain entity deletion without replacement does **not** trigger migration.
> Note: preview parts existing purely in PAC3 client pool on old entity will **not** migrate. Always run Ingest Outfit before toggling physics, or apply PAC after running Make Animatable.

### 8. Scene Save & Restore
- Scene save: add‑on serializes proxy‑part mapping via `COMP:SceneData`, storing scene object index, outfit entry and part file‑persistent UniqueID.
- Scene load: server sends link restoration payload over `GMFMPB_RestoreLinks` net message. Client waits for entities, proxies and PAC outfit mount completion via `S.PACSync`. Parts are relocated by their persisted UniqueID and forwarding resumes with baseline pose restored.
- Proxy entity keyframes are natively persisted by GMFM scene‑system and remapped after loading.
- Links time‑out and discard after 15 seconds if target entity or part cannot be located; warning printed in console log (visible in pending list of `gmfm_pacbridge_proxy`).

---

## Console Commands
| Command | Description |
|---|---|
| `gmfm_pacbridge_selftest` | Print add‑on load status, UI tab registration, selected entity, full dump of part tree. Count root parts from both `ent.pac_outfits` slots and PAC3 editor pool. **Run this first for debugging.** |
| `gmfm_pacbridge_nodes` | Dump DTree UI node state: label, expand flag, child count, associated part object. Differentiate data‑level bugs vs UI rendering bugs. |
| `gmfm_pacbridge_proxy` | List active proxy entities, pending restore links, original / runtime UniqueID, outfit entry, transform forwarding mode (`matrix:movable` / `matrix:bone3` / `legacy:reason` / `rest`), part baseline & live Position/Angles, proxy world position, per‑proxy flex weight mapping. Since v0.5.5 includes `debug / pose / base / bone B / sent`. Since v0.5.6 includes `hook` (forwarding Think tick counter, server pose packet counter) and `server` diagnostic line. |
| `gmfm_pacbridge_server` | Query server‑side proxy diagnostic statistics: total server‑side links, per‑player links count, valid proxy count, `poseSent`, `poseTicks`, LinkSync packet statistics and last rejection reason. Result cached for 10 seconds and shown inside output of `gmfm_pacbridge_proxy`. |
| `gmfm_pacbridge_trace [seconds]` | Sample proxy forwarding status at 10 Hz for debugging. Default duration:4 seconds (valid 0.5‑30, maximum 200 log entries; `0` stops capture early). Execute `gmfm_pacbridge_trace 6` then manipulate proxy and observe `src`, `pose`, `solved`, `live` values for smoothness analysis. |
| `gmfm_pacbridge_outfits` | Print outfit slot count for selected entity, PAC3 editor root count; per‑slot name, compressed byte size, decode and dump each node showing class name, human‑readable name, file‑persistent UniqueID, mount status and runtime candidate UniqueID. |

---

## Troubleshooting
**Q: Tab shows “PAC3 not detected” or part tree is empty?**
Verify PAC3 is installed and enabled on Workshop. Run `gmfm_pacbridge_selftest` to inspect load status. If parts were added in PAC3 editor UI, check PAC3‑owned root count printed by `gmfm_pacbridge_outfits`. Confirm target entity is correctly selected in GMFM editor.

**Q: Parts visible inside PAC3 editor but Properties / Delete prompts “Part not stored in entity‑saved PAC outfit”?**
This part is an unsaved PAC‑editor preview entry. Modifying it will trigger auto‑ingest starting v0.5.3. If auto‑ingest times‑out (5 s) or fails (server reject / outfit exceeds 60000‑byte cap), manually press Ingest Outfit and retry.

**Q: PAC part jitters / shakes when dragging proxy?**
1. Run `gmfm_pacbridge_server`, then `gmfm_pacbridge_proxy`. Check increasing tick counter in `hook` line and rising `pose packets`. Confirm `src` shows `server`.
2. Run `gmfm_pacbridge_trace 6` while dragging proxy:
   - `src` should be `server`. Temporary `server‑stale` means server pose older than 2 seconds (reuse last valid pose). Fallback to `client/ent` means no server pose data received.
   - Smooth `pose` but jumping `solved` / `live` points to matrix‑solver or part‑write logic bug.
   - Jitter originating in `server` field indicates GMFM server‑side ragdoll transform instability.

**Q: Editing flex expressions on proxy inside ASE does not move PAC part flex?**
Inspect per‑flex `proxy` weight vs `part` weight output by `gmfm_pacbridge_proxy`. Distinguish: proxy reads zero flex value (client sync failure) OR forwarding does not write values into PAC part. Ensure proxy entity shares same model as target PAC part (flex indexes map 1:1 only for matching models).

**Q: Proxy‑part links lost after scene load?**
Look for stuck pending entries in `gmfm_pacbridge_proxy`. Verify outfits are saved with scene and entity `SPeditor_UID` match. If external modifications alter part UniqueID stored inside outfit files, links time‑out after 15 seconds and log warning.

**Q: Ingest Outfit says “No unsaved preview parts available”?**
All root‑level parts are persisted within `ent.SPeditor_PAC` already. Or those preview parts belong to other players (multiplayer servers can only access your own PAC3 editor part pool).

**Q: Cannot reach desired numeric value even dragging slider to limit?**
Slider visual bounds are heuristic estimates derived from PAC3 metadata and property name. Directly input number in text input box beside slider (still subject to PAC3 `editor_clamp` hard limits).

**Q: Visual flicker reverts to old values momentarily after moving property slider?**
Expected behavior. Outfit debounced reload takes roughly 0.2‑0.4 s. Parts briefly render old state before new outfit mounts.

---

## Known Limitations & Notes
- **Zero modification to GMFM / PAC3 source**: only public APIs are invoked, missing‑API defensive checks are in‑place.
- **8 outfit‑slot hard cap**: `S.PAC_MAX_OUTFITS = 8` originates inside GMFM and cannot be changed by this add‑on. When full, added / ingested parts merge into outfit entry with smallest compressed payload size (per‑entry cap: 60000 bytes). Net protocol theoretical maximum is 15 slots. Individual outfit entry part count unlimited except by 60000‑byte compression ceiling.
- **Outfit serialization**: re‑uses PAC3 native luadata serializer identical to PAC3 editor. Unknown `userdata`‑type custom fields get discarded; standard PAC part fields are fully supported.
- **Property editor**: only displays properties marked persistable via PAC3 registry `StorableVars`. Internal fields like UniqueID and part references are hidden. Unknown value‑types are displayed read‑only. Live preview writes directly onto mounted runtime part instance. When part is driven by proxy transform, proxy pose takes priority during movement; you can tweak baseline offsets in Properties while proxy stays idle. Some PAC3 `editor_onchange` handlers rely on global `pace.current_part` (example: Skin property). These are wrapped with `pcall` safety and keep original value upon failure.
- **Multiplayer servers**: can only read PAC preview parts created locally by yourself. Other players’ PAC preview parts are invisible unless persisted via GMFM saved outfits inside `ent.pac_outfits`. Both client‑side and server‑side Lua require add‑on installation for outfit writing and migration features.
- **Proxy entities**: hidden scene entities saved within GMFM scenes. `model2` proxies reuse part’s own model. `bone3` / `flex` or other model‑less parts fall back to host‑entity model for proxy rendering. Warning appears when no suitable proxy model exists. If PAC outfit reload changes runtime part UniqueID, old proxy detects missing target and self‑removes.
- **Physics‑toggle migration**: match conditions: same owner, created within last 10 seconds, same model, empty outfit storage, updated `SPeditor_UID`. Plain deletion does not trigger migration. If old entity enters GMFM undo stack, both old entity and new migrated entity may hold separate outfit copies. PAC‑editor‑only preview parts on old entity are not migrated.
- **Add‑part dialog for advanced part classes**: only minimal required fields are written. Script / command and other advanced part types require manual configuration via PAC3 or Properties panel to produce visible output. Use cautiously.

---

## File Structure
```
gmfm_pac_bridge/
├── addon.json
├── README.md                 This documentation file
├── readme.txt                Detailed development / revision log
└── lua/
    ├── autorun/
    │   ├── gmfm_pac_bridge.lua          Server‑side entry point
    │   └── client/
    │       └── gmfm_pac_bridge_init.lua Client‑side entry point
    └── gmfm_pac_bridge/
        ├── sh_bridge.lua       Shared utilities: localization, part lookup, UID candidate resolution
        ├── sh_lang.lua         English / Chinese UI text resources
        ├── cl_ui_tree.lua      Client‑side UI: PAC Parts tab and part‑tree widget
        ├── cl_ui_track.lua     Proxy control bar UI: Animate / Remove Proxy, Properties, Add / Delete / Ingest buttons
        ├── cl_ui_outfit.lua    Dialog windows: add‑part, property editor
        ├── cl_track.lua        Legacy independent‑part track implementation (superseded by proxy‑entity workflow)
        ├── cl_outfit.lua       Client outfit encode‑decode, ingest‑outfit logic, auto‑ingest helper EnsureSaved
        ├── cl_proxy.lua        Proxy spawn / destroy, per‑frame forwarding, bone‑local‑matrix math, pose net message consumer
        ├── cl_selftest.lua     Client‑side diagnostic console commands
        ├── sv_outfit.lua       Server‑side outfit validation & sync, link persistence, physics‑toggle outfit migration
        └── sv_proxy.lua        Server‑side proxy entity lifecycle, authoritative pose broadcasting, server diagnostics
```

---

## Changelog
| Version | Date | Notes |
|---|---|---|
| **v0.6.0** | 2026‑12‑15 | Property editor overhaul: numeric / Vector / Angle / Color controls become draggable sliders with real‑time `part:SetProperty` preview. Debounce 0.3‑s bulk save of all modified properties. |
| v0.5.6 | 2026‑12‑15 | Proxy jitter fixes: corrected `C.GetEntityTransform` parameters; ragdoll uses bone root instead of entity origin; switch to native `hook.Add` to avoid load‑order bugs. Add server diagnostic command `gmfm_pacbridge_server`. |
| v0.5.5 | 2026‑12‑15 | Server‑authoritative proxy pose stream `GMFMPB_ProxyPose` for ragdoll root transform, eliminate client‑side interpolation jitter. Add `gmfm_pacbridge_trace`. |
| v0.5.4 | 2026‑12‑15 | Transform forwarding switched to exact bone‑local matrix solution (`Q = B⁻¹·D·B`). Fix orientation‑error / jitter for parts attached to rotated bones. |
| v0.5.3 | 2026‑12‑15 | Auto‑ingest for unsaved PAC preview parts upon edit (`EnsureSaved`). Fallback proxy‑model logic for parts without own mesh. |
| v0.5.2 | 2026‑12‑15 | Detect and ingest PAC preview parts applied to entities such as `prop_animatable` created by Make Animatable. |
| v0.5.1 | 2026‑12‑15 | Automatically merge into least‑compressed outfit when reaching 8‑slot limit. |
| v0.5.0 | 2026‑12‑15 | Phase‑five feature set: ingest‑outfit, physics‑toggle migration, generic property‑editor, support for all PAC3 part classes. |
| v0.4.2 | 2026‑12‑14 | UI rendering fixes. Preserve proxy‑part links across outfit reload. Keep tree‑node selection state after refresh. |
| v0.4.1 | 2026‑12‑14 | Compatibility for two runtime‑UniqueID schemes (original value / hash value). |
| v0.4.0 | 2026‑12‑14 | Phase‑three & four: scene persistence, add‑part, delete‑part implementation. |
| v0.3.2 | 2026‑12‑14 | Fix race‑condition error when proxy not yet fully initialized. |
| v0.3.1 | 2026‑12‑14 | Fix part offset drift after proxy spawn; reuse GMFM internal `GetEntityTransform`. |
| v0.3.0 | 2026‑12‑14 | Phase‑two: proxy‑entity creation and timeline forwarding core logic. |
| v0.2.0 | 2026‑12‑14 | Early independent‑part track (deprecated; replaced with proxy‑entity workflow). |
| v0.1.0 | 2026‑12‑14 | Phase‑one: basic part‑tree view and diagnostic console commands. |

> For granular commit‑by‑commit notes refer to `readme.txt` inside add‑on folder.

---

## Credits
- Authors & contributors of **GM:FM (GMFM / SPeditor)**
- Authors & contributors of **PAC3**

This add‑on contains no source‑code or assets taken from GMFM or PAC3; it communicates exclusively via their public exposed APIs.
