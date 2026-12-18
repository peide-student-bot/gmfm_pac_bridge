GMFM PAC3 Bridge  v0.6.2（修复点击"在时间轴编辑"生成重复部件树 / 重复模型：按外观签名识别重复根部件只显示一份；收编遇到重复副本直接丢弃并对应到已保存节点；自动清理既有场景中重复的套装根与重复套装项）
====================================================

这是什么
  一个独立的 Garry's Mod 插件（addon），为 GM:FM（GMFM，创意工坊 3817852435）的
  编辑器增加 PAC3（创意工坊 3527311299）部件管理能力，像"GMFM 内的迷你 PAC3"：
    * 在编辑器中选中一个对象，左栏出现 "PAC 部件" 标签页，显示它穿着的 PAC3 套装
      及其全部子部件（树形）；
    * 选中部件可点"在时间轴编辑"生成同模型的隐藏代理实体，在 GMFM 动画集编辑器
      （ASE）里用原生轨道编辑表情 / 骨骼并打关键帧，插件每帧把代理状态转发给部件
      （变换把代理的世界位移换算成部件所在骨骼的局部矩阵，在旋转过的骨骼上拖动 /
      旋转代理时部件也会沿正确方向平滑跟随）；
    * 可直接在 "PAC 部件" 页面对对象已保存的 PAC3 套装 添加部件（模型 / 分组 /
      骨骼，以及 PAC3 注册的全部其它部件类型：表情 flex、面部姿势器 faceposer、
      光源、精灵、文字、动画、粒子、声音等）或 删除部件（连同其子部件），
      效果与在 PAC3 编辑器里改完保存到该对象一致；
    * "收编穿戴" 可把直接用 PAC3 创建/修改、尚未保存成套装文件的部件写入该对象
      的已保存套装，使它们可以像普通套装部件一样被编辑、删除、做代理；
      若直接对这类未保存部件点 "属性" / "删除部件" / "在时间轴编辑" / "添加子部件"，
      插件会先自动完成同样的收编（提示"已自动收编为套装"）再继续操作；
    * 选中部件点击 "属性" 可通用编辑该部件在 PAC3 里的全部可存储属性（数字、
      开关、文本、枚举下拉、Vector/Angle/Color）：数字与各分量都是可拖动滑块，
      拖动时模型实时变化，停止改动 0.3 秒后自动写回对象保存的套装；
    * 对象的 "关闭物理 / make animatable" 开关会把对象替换成同模型的新对象：
      旧对象上的 PAC3 套装会自动迁移到新对象并重新同步给客户端；
    * 代理实体及其与 PAC3 部件的链接随 GMFM 场景保存，读档后自动重新关联，
      代理实体的关键帧由 GMFM 场景系统原生恢复并继续驱动部件。

  本插件不修改 GMFM 和 PAC3 的任何文件：
    * 通过 GMFM 公开的组件接口（SPeditor.Component + COMP:AddPage +
      COMP:SceneData + COMP:Hook）运行时注册页面、持久化与钩子；
    * 套装数据使用 GMFM 自己的 ent.SPeditor_PAC 存储格式与 S.PACSync 同步流程，
      客户端经 GMFMPB_OutfitSet 网络消息提交，服务端校验后调用 S.PACSync(ent)，
      由 GMFM 现有 cl_pac 定时器重新挂载；
    * 套装编解码使用 PAC3 自带的 luadata（PAC3 编辑器同一套读写器）；
    * 代理实体用 GMFM 公开的 SpawnModel 生成、SPeditor_Hidden 标记隐藏、
      RemoveWithRecord 删除；客户端每帧强制其不绘制（SetNoDraw(true) +
      空 RenderOverride，与 GMFM 自带隐藏对象的做法一致），并在生成时把
      PAC3 部件的材质槽 / 整材质 / 皮肤 / 身体组 / 大小 / 颜色镜像到代理上；
      每帧把 GetFlexWeight / 代理姿态转发给
      PAC3 部件（SetFlexWeight / SetPosition / SetAngles）。代理姿态优先用
      服务端发布的权威值（布娃娃为根物理体，即 GMFM SetTransform 写入的姿态）；
      服务端姿态超过 2 秒未更新时保持最后一个服务端姿态（不回退到布娃娃的
      静态实体原点），仅从未收到过服务端姿态时才用客户端 GetEntityTransform。

安装
  把整个 gmfm_pac_bridge 文件夹放到：
    .../GarrysMod/garrysmod/addons/gmfm_pac_bridge/
  然后在游戏内控制台执行 lua_refresh（或重启游戏）。

  .gma 版本：用 GMod 的 Addon 安装器（主菜单 Addons）安装，或上传创意工坊后订阅。

依赖
  * GM:FM（GMFM / SPeditor）— 必需，没有它插件会安静地等待，不报错；
  * PAC3 — 显示/编辑部件需要它；没有 PAC3 时页面提示 "未检测到 PAC3"，
    添加/删除按钮会给出提示，GMFM 照常工作。

使用
  一、部件树与时间轴编辑
  1. 打开 GMFM 编辑器（gmfm_toggle）；
  2. 在编辑器里选中一个穿着 PAC3 套装的对象；
  3. 左栏 "PAC 部件" 标签页显示该对象的部件树（默认全部展开）；
     单击部件选中（页面底部显示 名称 / 类名 / #UniqueID 前 8 位），再次单击
     展开/折叠它；也可以双击或点左侧小箭头；
  4. 选中一个可动画的部件（如 model2 / bone3），点页面底部代理栏的
     "在时间轴编辑"：生成一个同模型的代理实体（名为 [PAC] ...），它被
     SPeditor_Hidden 标记并在客户端强制不绘制，外观同时镜像 PAC3 部件的
     材质槽 / 皮肤 / 身体组 / 大小 / 颜色（不会显示原始完整模型），
     出现在 GMFM 动画集编辑器里；
  5. 在动画集编辑器里选中该代理，像普通对象一样编辑表情（Face 面板）或骨骼，
     在原生时间轴上打关键帧并播放——插件每帧把代理状态转发给 PAC3 部件；
  6. 再次点按钮（"移除代理"）删除代理实体；右上角刷新按钮可重建部件树。

  二、添加 PAC3 部件（阶段四 + 阶段五扩展）
  0. 对象没有任何 PAC3 套装也可以直接用这里的 "添加部件"（例如刚在 GMFM 模型
     浏览器里创建、还没穿过 PAC3 装扮的模型）：选"新的套装项"或（8 套已满时）
     "并入已有套装"，就能像 PAC3 一样直接在模型上添加模型/骨骼/表情等部件；
  1. 选中对象（可先在树里选中一个部件作为"父部件"）；
  2. 点部件树上方"添加部件"，在对话框中选择：
       - 类型：PAC3 注册的全部部件类型（常用类型排前：模型 model2 / 分组 group /
         骨骼 bone3 / 表情 flex / 面部姿势器 faceposer / 动画 / 光源 light2 /
         精灵 / 文字 / 特效 / 粒子 / 声音 / 拖尾 / 光环 …）；
       - 名称：可留空；
       - 模型（model2）：从场景对象/预设下拉选择，或手动输入 models/... .mdl；
       - 骨骼（model2 / bone3）：从对象模型的骨骼列表选择；
       - 表情（flex）：从对象模型的表情列表选择（也可留空，之后在"属性"里选）；
       - 添加到：选中部件的子部件（前提是选中部件在已保存套装中）/
         某套装项的顶层 / 新的套装项（会新建一个套装项；GMFM 上限为 8 套，
         已满 8 套时该选项改为"新的套装项（已达 8 套上限，将作为顶层部件并入
         较空的套装）"，新部件会作为额外顶层部件合并进压缩数据最小的那个套装项）；
  3. 点"确定"：客户端解码套装 → 修改 → 重新编码，发送给服务器；
     服务器校验后写入 ent.SPeditor_PAC 并 S.PACSync，GMFM 重新挂载套装，
     部件树与 PAC3 编辑器里随即出现新部件。
  4. 新部件使用新的 UniqueID；原有部件保留原 UniqueID，因此已有代理/关键帧
     不受影响。
  5. 非 model2/group/bone3 的部件只写入 ClassName / UniqueID / Name，其余字段
     由 PAC3 按该类默认值补全；之后可在 "属性" 对话框里逐项调整。

  三、删除 PAC3 部件（阶段四）
  1. 在部件树中选中要删除的部件（若它是 PAC3 编辑器直接穿上的未保存部件，
     会先自动收编进套装再弹出确认框）；
  2. 点"删除部件"，确认框会显示将删除的部件名与子部件总数；
  3. 确认后：该部件及其整棵子树从套装中移除，对应的代理实体链接与独立轨
     关键帧一并清理；若它是该套装项最后一个根部件，则整个套装项被移除
     （与 GMFM 自带 PAC3 窗口的删除一致）。

  四、场景持久化（阶段三）
  * 场景保存时，插件通过 COMP:SceneData 把"部件 ↔ 代理实体"链接按场景对象
    序号以及 UniqueID / 套装项 / 部件文件内 UniqueID 保存；
  * 读取场景时，服务器把链接随 "GMFMPB_RestoreLinks" 消息发给客户端；
    客户端等待对象与代理实体生成、GMFM 的 S.PACSync 挂载完套装后，依据
    文件名 UniqueID 重新计算 PAC3 运行时 UniqueID（SHA256(实体索引..文件UID)）
    找到部件并恢复转发，同时把保存时的基准姿态写回；
  * 代理实体的时间轴关键帧由 GMFM 场景系统原生持久化并重映射到恢复后的
    对象；套装本身随对象项保存，无需本插件额外保存；
  * 15 秒内找不到对应部件或对象的链接会超时丢弃并输出日志。

  五、收编穿戴与物理开关迁移（阶段五）
  1. 直接用 PAC3 编辑器在对象身上添加/调整的部件（尚未保存为 PAC3 套装文件）
     在部件树里可见但属于"预览部件"；这类部件不在 GMFM 的 ent.pac_outfits 里，
     而是存放在本地玩家的 PAC3 部件池中（根分组的 OwnerName 指向对象实体索引）；
     插件会同时从这两个来源读取部件（PB.Roots / PB.PacRoots），所以用 PAC3
     编辑器直接穿在地图对象（如 Make Animatable 生成的 prop_animatable）上的
     部件现在也会显示在部件树里。选中该对象，在部件树上方点 "收编穿戴"，
     这些未保存的根部件会通过 PAC3 自带的 part:ToTable() 序列化，写入该对象
     的一个新套装项（占用 1 个套装名额，最多 8 套），随后重新挂载；原 PAC3
     编辑器部件在写入后会被清除（服务端 pace 记录 + 客户端本地部件），避免
     与已保存套装重复渲染。
     若已有 8 个套装项，则把收编的根部件作为额外顶层部件合并进压缩数据最小
     的套装项（受该项 60000 字节压缩上限约束）。收编后即可正常删除、做代理、
     编辑属性。
     说明：8 套是 GMFM 原生 S.PAC_MAX_OUTFITS 的硬编码上限（sv_pac.lua），
     本插件不修改 GMFM 源码；GMFM 同步消息用 4 位写入套装个数，协议极限为
     15 套；而单个套装项内的部件数量没有上限，只受 60000 字节压缩大小限制。
  2. 对对象使用 GMFM 的 "关闭物理 / make animatable"（物理开关）时，GMFM 会
     用同模型的新对象替换旧对象；旧对象若有 PAC3 套装，服务端在旧对象移除时
     自动查找玩家名下刚创建的同模型、无套装的新对象，把套装数据复制过去并
     S.PACSync，客户端随即把套装穿到新对象上。普通删除（没有对应新对象）不会
     触发迁移。

  六、部件属性编辑器（阶段五）
  1. 在部件树选中一个部件，点代理栏的 "属性"（未保存的 PAC3 编辑器部件会先
     自动收编进套装）；
  2. 对话框按 PAC3 注册表里该部件类的属性元数据自动生成控件：
       开关 → 复选框；数字 → 可拖动滑块（滑块右侧数字框也可直接输入数值，
       双击数字可输入）；带枚举的属性 → 下拉框；文本 → 输入框；
       Vector/Angle → 每个分量一条滑块（如 Position.x / Position.y / Position.z）；
       Color → r / g / b / a 四条 0–255 滑块；
     滑块范围优先取 PAC3 元数据 editor_clamp 与 editor_round，否则按属性名
     给常见范围（Position / PositionOffset / AngleOffset -100–100，
     Angles -180–180，Size 0–5（随当前值扩大），Weight / Alpha 0–1，
     Scale -5–5，Color 分量 0–1，其它数字以当前值为中心 ±|当前值|）。
     当前值总会包含在范围内。
  3. 实时预览：每次拖动滑块 / 勾选 / 改枚举 / 输入数字时，立即用 PAC3
     编辑器同款接口 part:SetProperty(属性名, 值) 写到当前挂载的部件上，
     画面马上变化，无需等待服务器往返或套装重挂载（同一部件的多个属性
     连续拖动会即时叠加；若部件有代理链接，代理回到静止时会以当前属性
     作为新基准）；
  4. 持久化：停止改动约 0.3 秒后，把本次对话框里改过的全部属性以当前值
     写入对象保存的套装（解码 → 改对应节点 → 重新编码 → 经服务器写入
     ent.SPeditor_PAC 并 PACSync 重挂载），避免重挂载间隙读到旧缓存而
     把先前改的属性写回旧值；套装短暂重挂载时已有代理链接会保留；
  5. 对话框内每次修改都会按部件 UniqueID 重新定位部件，重挂载后仍可继续编辑。
     文本类属性（如 Model 路径、Material）不实时预览，只在停顿 0.3 秒后
     保存，避免输入中间路径时反复加载模型。

自检
  控制台命令：
    gmfm_pacbridge_selftest
  打印 GMFM/PAC3 加载状态、组件与页面注册状态、当前选中对象、部件树全量转储；
  根部件数量会分列 ent.pac_outfits 槽位数与 PAC3 编辑器部件根数（PAC3-owned roots）。
  排障时先看这条命令的输出。

    gmfm_pacbridge_nodes
  打印页面里 DTree 控件实际包含的节点（文本、是否展开、子节点数、所属部件）。
  若 selftest 列出了子部件、但界面上只有一个折叠的文件夹，用这条命令区分
  "数据问题" 与 "界面问题"。

    gmfm_pacbridge_proxy
  打印代理实体列表、待恢复链接队列（pending）、每条链接的原始/运行时 UID 与
  套装项、当前变换转发模式（matrix:movable / matrix:bone3 / legacy:原因 / rest）、
  部件基准与实时 Position/Angles、代理世界位置，以及每个 flex 的 proxy（代理）与
  part（PAC3 部件）权重。拖动代理若部件方向不对，看 forward 是 matrix 还是
  legacy（legacy 表示该部件类型/瞄准部件/FollowPart/非 1 缩放走了旧近似）。
  若代理在 ASE 里改了表情但 PAC3 部件不动，用这条命令看是"代理读到 0"（flex 未
  同步到客户端）还是"转发没写"（part 值没变）；读档后若链接未恢复，看 pending
  列表里卡在哪一项。
  v0.5.5 起还会打印 debug / pose / base / bone B 行：当前姿态来源（src=server /
  client / ent）、是否判定移动（moved）、求解结果（solve）、服务端发布姿态及
  其距今时间、基准与部件基准、骨骼矩阵 B、上次写入值（sent）。
  v0.5.6 起在 proxies 行后多一行 hook：hook ticks（客户端转发 Think 计数与距上次
  执行时间）、pose packets（收到的服务端姿态包计数与距今时间）；若 10 秒内执行过
  gmfm_pacbridge_server，还会打印一行 server（服务端链接数 / 本玩家链接数 /
  有效代理数 / poseSent / poseTicks / LinkSync 收包·接受·拒绝计数与最后拒绝原因）。

    gmfm_pacbridge_server
  v0.5.6 新增：向服务端查询代理链路诊断（详见上一条 gmfm_pacbridge_proxy 的
  server 行）。排障顺序：先 gmfm_pacbridge_server，再看 gmfm_pacbridge_proxy
  的 hook 行——ticks 在增长说明转发钩子在跑，pose packets 在增长且 src=server
  说明服务端姿态流已通。

    gmfm_pacbridge_trace [秒数]
  以每秒 10 次采样打印代理转发状态，持续指定秒数（默认 4 秒，范围 0.5–30；
  gmfm_pacbridge_trace 0 可提前停止；最多 200 个样本）。用法：先执行
  gmfm_pacbridge_trace 6，立即拖动/旋转代理，结束后看控制台记录：
    看 src 是否始终为 server（server-stale 表示服务端姿态超 2 秒未更新，
    当前沿用最后收到的服务端姿态；回退到 client/ent 说明从未收到服务端姿态）；
    看 pose/solved/live 是否平滑变化、有无来回跳变；
    若 pose 平滑而 solved 或 live 跳变，问题在骨骼矩阵/求解/部件写入；
    若 server 自身跳变，问题在 GMFM 服务端布娃娃放置（S.SetTransform）。

    gmfm_pacbridge_outfits
  打印当前选中对象的套装项数量、PAC3 编辑器部件根（PAC3-owned roots，尚未保存入
  GMFM 的）与每一项的名称、压缩大小，并解码每个节点，
  列出：类名、名称、文件内 UniqueID、是否已挂载以及挂载后的运行时 UniqueID
  （或未挂载时尝试过的 UID 候选）。排查"部件无法删除（预览部件不在文件中）"或
  "恢复代理找不到部件（UID 不匹配）"时使用。

已知说明与限制
  * GMFM 自己的 PAC3 窗口 / PAC3 编辑器里正在制作中的"预览部件"以及直接用 PAC3
    编辑器穿在对象上的部件也会出现在树中（它们在 PAC3 里是真实挂载的部件）；
    它们不在 ent.SPeditor_PAC 里：对这类部件点"属性" / "删除部件" / "添加子部件" /
    "在时间轴编辑" 时，插件会先调用与"收编穿戴"相同的流程把它（及同对象的其它
    未保存根部件）写入已保存套装（占用 1 个套装名额，最多 8 套；已满时并入最小
    套装项），等重挂载完成（约 0.2–0.4 秒，超时 5 秒提示）再继续原操作。
    若自动收编失败（服务器拒绝、套装超过 60000 字节或重挂载超时），会提示先手动
    点"收编穿戴"再试。
  * "在时间轴编辑"的代理实体模型：model2 用部件自己的模型；bone3 / flex / 其它
    没有自身模型的部件改用其所属对象的模型生成代理（表情转发到部件所属实体）。
    两者都没有模型时会提示无模型可代理。代理在客户端每帧被强制不绘制
    （SetNoDraw(true) + 空 RenderOverride，生成回复 / 姿态包 / 待恢复链接 / 每帧
    转发时都会重新施加），不再依赖 GMFM 隐藏标志的 0.3 秒轮询（且 GMFM 的
    ResendNW2 会在生成后约 0.1 秒和 1 秒把隐藏标志短暂翻回 false）；代理生成时
    还会镜像 PAC3 部件的材质槽（按 ";" 分割，槽位 i-1）、整材质、皮肤
    （ModelModifiers.skin 或 Skin）、身体组（按 PAC3 渲染实体 GetBodyGroups
    的名称查 ModelModifiers，含 "_" 前缀回退）、大小（Size × Scale.x）与颜色
    （Color × Brightness、Alpha），服务端校验材质路径后逐项 pcall 应用。
    客户端与服务端需要同时更新本插件（代理生成消息新增了外观字段）。
  * 添加/删除作用于对象已保存的套装数据；修改后套装由 GMFM 的 PACSync 整体
    重挂载，未改动部件因文件名 UniqueID 不变而保持运行时 UniqueID，其代理链接
    继续有效。
  * 套装编解码经过 PAC3 luadata，未知类型的字段值（如自定义 userdata）会被
    丢弃（标准部件字段均支持）；压缩后超过 60000 字节的套装会被拒绝。
  * 套装项在 GMFM 自带 PAC3 窗口被删除后序号可能变化，本插件在写入前按
    "套装项名称" 二次核对并在必要时重新定位；仍找不到则提示重试。
  * 场景恢复依赖套装随对象一同保存、以及对象/代理实体的 SPeditor_UID 匹配；
    若场景里套装被外部改动导致文件名 UniqueID 改变，对应链接会在 15 秒后超时
    丢弃（记录在待恢复队列）。
  * 代理实体是场景里的一个隐藏对象，会随场景保存（阶段三已自动持久化链接）；
    客户端每帧强制其不绘制，并在生成时镜像 PAC3 部件的外观（材质槽 / 皮肤 /
    身体组 / 大小 / 颜色），不再显示原始完整模型。
    部件被外部重挂载导致运行时 UniqueID 变化时，旧代理会因找不到部件而被移除。
  * 变换转发对 model2 / 旧版 model（base_movable）与 bone3 使用骨骼局部矩阵求解
    （世界增量 D = 代理当前矩阵 × 生成时矩阵的逆；骨骼局部增量 Q = B^-1 × D × B；
    model2/legacy model 解 Q×T(P0)R(A0)，bone3 解 Q×T(P0+偏移)R(A0+偏移) 后减去
    偏移；B 每帧从 PAC3 部件 GetBoneMatrix / bone3 的 bone_matrix 实时读取，因此
    也跟随骨骼自身动画）。带 AimPart / AimPartName / EyeAngles 的部件、bone3 带
    FollowPart 或非 1 缩放、以及其它部件类型（如 entity2 / 旧版 bone / 分组等）
    仍退回旧的"世界增量加到本地偏移 + 欧拉角差值"近似，在旋转骨骼上可能仍不准。
    代理回到生成姿态时会一次性把部件写回基线姿态。
  * 表情（flex）是同模型同索引的直接转发，最可靠。
  * 收编穿戴只收编"对象当前挂载的根部件"；套装项已达 8 套上限时会自动把新
    根部件作为顶层部件并入压缩数据最小的已有套装项（与添加对话框的"并入"行为
    一致）；若所有套装项并入后都超过 60000 字节限制才提示失败。被收编的部件
    保留其现有 UniqueID。合并后的部件与该项原有部件共享 60000 字节压缩上限；
    GMFM 自带的 PAC3 窗口添加套装项时仍会按它的 8 套上限提示。
  * 物理开关迁移的匹配条件是：同主人、刚创建（10 秒内）、同模型、尚无套装、
    SPeditor UID 比旧对象新；普通删除没有这样的新对象，不会迁移。旧对象被
    GMFM 记入撤销堆时也带有原套装，撤销恢复旧对象后可能与新对象各有一份。
    物理开关后旧对象上的代理实体会随旧实体一起移除，新对象上的部件可重新
    创代理。注意：只迁移 GMFM 保存的套装（ent.SPeditor_PAC）；直接用 PAC3
    编辑器穿在旧对象上的部件（玩家 PAC3 部件池）不随物理开关迁移——若先在
    旧对象上用 PAC3 编辑器穿戴再点 make animatable，旧对象被删除后这些部件
    可能因实体索引被新对象复用而可被识别/收编，索引不同则无法关联，请在
    make animatable 之后再用 PAC3 穿戴，或先"收编穿戴"保存套装再切换物理。
  * PAC3 编辑器部件在部件树里可见可收编；未收编前对它的属性/删除/添加子部件/
    代理操作已改为自动先收编（阶段六），不再直接拒绝。多人服务器上只能识别
    本地玩家自己的 PAC3 编辑器部件，其他玩家穿的 PAC3 套装不在本地部件池中，
    除非它们由 GMFM 保存套装同步（ent.pac_outfits）。
  * 属性编辑器只列出 PAC3 注册表声明为可存储（StorableVars）且未隐藏的属性，
    跳过 UniqueID / 部件引用 UID / 多行备注等内部字段；数字与向量分量用滑块
    拖动实时预览，停止改动约 0.3 秒后合并为一次套装写入；文本属性（Model 等）
    不实时预览；未知值类型只读显示类型名。
  * 滑块范围按 PAC3 元数据 / 属性名估算，当前值一定在范围内，要超出范围可直接
    在滑块数字框输入（仍受 PAC3 的 editor_clamp 限制）；Color 的 r/g/b/a 固定
    0–255；枚举属性的数值不显示滑块而显示下拉框。
  * 实时预览直接改当前挂载的部件对象；若该部件已被代理链接驱动 Position/Angles，
    代理移动时仍会按"基准 + 代理增量"覆盖写入，此时以代理为准（回到静止后可继续
    用滑块调整基准）。套装每次防抖重挂载的瞬间（约 0.2–0.4 秒）预览可能短暂
    回到旧值再被新套装刷新，属正常。
  * 添加对话框的其它部件类型只写最小字段，可能包含需要后续在 PAC3/属性里
    配置才有可见效果的部件（如 script / command 等高级部件请谨慎添加）。

后续阶段
  （预定的五个阶段已全部实现：部件树、时间轴代理、场景持久化、部件添加/删除、
  阶段五增强：收编穿戴、物理开关迁移、通用属性编辑器、全部部件类型；阶段六：
  未保存部件编辑前自动收编、无自身模型部件的代理回退；后续仅按反馈修复与增强。）

版本
  v0.6.2 — 2026-12-18 — 修复"点击在时间轴编辑后无缘无故生成一个一模一样的、多余的部件树，
                         且动画集编辑器里像套了一层一模一样的模型"：
                          * 根因：PAC3 套装文件里同一根部件树可能出现两份（例如 PAC3 编辑器
                            把同一套装又挂了一份，根分组 OwnerName 一个是旧实体索引、
                            一个是 "self"，子部件 UniqueID 相同），GMFM 的 putOn 会把两份
                            都挂载；而部件树此前只按根 UniqueID 去重、按副本不合并，于是
                            显示两棵树、渲染两个一模一样的外观。另外对属于实时 PAC3 编辑器
                            根（新 UniqueID、不在已保存套装里）的部件点"在时间轴编辑"时，
                            EnsureSaved 自动收编会把整棵实时部件树另存成一个新套装项
                            （如 "3 children"），再挂出第三份副本；
                          * cl_outfit：新增外观签名 PB.NodeSig（部件类名 + 可存储属性，
                            忽略 UniqueID / *UID / OwnerName / Name；缺省值按 PAC3
                            注册表 META 补齐，因此实时部件与已保存数据可比）与
                            PB.DedupeRoots（同签名根只留第一个）；
                          * sh_bridge：PB.Roots 在按 UniqueID 去重之后再做外观签名去重
                            （实时根签名缓存 0.5 秒，GMFM 已保存套装的那份优先），
                            部件树只显示一份；
                          * cl_outfit：CaptureWorn 收编前把已保存（已去重）套装根与本次
                            新部件的签名对比，相同外观的实时根直接丢弃（PAC3 编辑器根
                            用 DropPacRoot 移除）、不新增套装项，仅移除副本时提示
                            pb_capture_dup_only；8 套已满的合并分支同样先去重；
                          * cl_outfit：新增 PB.ResolveDuplicate —— 实时部件与已保存节点
                            外观签名 + 树内路径都匹配时，直接映射到已保存节点的
                            UniqueID（EnsureSaved 改用该映射，丢弃多余实时副本并
                            清理重复，不再新建套装项）；属性 / 删除对话框回调使用
                            映射后的部件（保存的是已保存节点的 UID）；
                          * cl_outfit：新增 PB.CleanSavedDuplicates —— 重写含重复根的
                            套装项（保留第一个）、删除内容完全重复的套装项
                            （S.PAC.Remove 降序删除，避免索引位移）；EnsureSaved、
                            收编后以及后台定时器 GMFMPB.Dedupe（每秒一次，选中对象、
                            无等待中的收编、非发送忙碌期）自动执行，提示 pb_dedupe_ok；
                            发送套装后 1.5 秒内、删除后 1.5 秒内不清理，避免与挂载
                            竞态；
                          * cl_ui_tree：收编按钮在"仅移除重复副本"（返回数量 0）时
                            显示提示而非失败；界面文本新增 pb_capture_dup_only /
                            pb_dedupe_ok（中英文）；版本号 0.6.2。
  v0.6.1 — 2026-12-15 — 修复"把部件（如 anno 模型）添加到时间轴后，代理实体整个显示在模型下面"：
                          * 根因：代理实体的隐藏完全依赖 GMFM 的 SPeditor_Hidden 标志，
                            而该标志只在编辑器激活时由 0.3 秒轮询（实体列表还缓存 0.5 秒）
                            应用为 SetNoDraw，并且 GMFM 的 ResendNW2 会在生成后约 0.1 秒
                            和 1 秒把 SPeditor_Hidden 短暂翻回 false；同时代理用的是
                            原始完整模型，没有任何 PAC3 外观（如 tools/toolsinvisible
                            材质槽、身体组、大小），于是只在头部可见的装扮下凭空出现
                            一整只原始模型（场景套装数据经核对完好，非数据损坏）；
                          * cl_proxy：新增 proxyDrawNothing 与 PB.HideProxy(ent)
                            （SetNoDraw(true) + RenderOverride = 空函数，
                            DrawShadow(false) 只做一次），在生成回复（含孤儿代理分支）、
                            GMFMPB_ProxyPose 接收（链接与 pending）、processPending、
                            resolveProxy 以及 proxyThink 每帧对每个链接重新施加；
                          * cl_proxy：新增 partLook(live) 读取 PAC3 部件外观——材质槽
                            （live.Materials 按 ";" 分割，第 i 项 → 槽 i-1，清洗路径）、
                            整材质（live.Material）、皮肤（ModelModifiers.skin 或
                            live.Skin）、身体组（PAC3 渲染实体 GetBodyGroups 按名称查
                            ModelModifiers，含 "_" 前缀回退，逐项 clamp）、统一大小
                            （Size × Scale.x，限 0.05–10）、颜色 / 透明度
                            （Color × Brightness、Alpha）；GMFMPB_ProxySpawn 在名称后
                            追加这些外观字段；
                          * sv_proxy：cleanMat 清洗材质路径（长度、禁止 ".."、
                            字符集、小写、反斜杠转正斜杠、去 .vmt），readLook 读取，
                            applyLook 用公开 setter（SetMaterial / SetSubMaterial /
                            SetSkinSafe / SetBodygroupSafe / S.SetScale / SetColor /
                            SetRenderMode）逐项 pcall 应用到代理上；
                          * 文档与版本号 0.6.1 同步更新。
  v0.6.0 — 2026-12-15 — 部件属性编辑器升级为"拖动滑块、实时预览"（不再需要输入数值
                          回车后才能看到效果）：
                          * cl_ui_outfit：数字属性改用 GMFM 同款 DNumSlider 拖动滑块
                            （UI.Slider，缺失时回退原生 DNumSlider），数字框可直接
                            输入；Vector / Angle / Color 改为每个分量一条滑块
                            （Position.x/y/z、Angles.p/y/r、Color.r/g/b/a）；
                          * 滑块范围取自 PAC3 元数据 editor_clamp / editor_round
                            （editor_onchange 也作为数值限制/换算），否则按属性名
                            给常用范围（Position/Angle/Size/Weight/Alpha/Scale/
                            Color 等），并保证当前值始终在范围内；
                          * 实时预览：拖动/勾选/选枚举时调用 part:SetProperty
                            （与 PAC3 编辑器 pace.OnVariableChanged 相同的公开接口）
                            直接写入当前挂载的部件，模型立即变化；部件因重挂载
                            被替换时按 UniqueID 重新解析活动部件；
                          * 持久化仍为 0.3 秒防抖，但 flush 改为发送本对话框会话内
                            改过的全部属性（避免重挂载间隙客户端缓存滞后把先前属性
                            写回旧值）；文本属性（Model 等）只保存不实时预览；
                          * 枚举标签优先使用 PAC3 的 editor_friendly 名称；
                            中英文 pb_props_note 文案更新；版本号 0.6.0。
  v0.5.6 — 2026-12-15 — 修复"v0.5.5 后代理拖动仍抽搐、部件不随动"（根据日志定位）：
                          * 根因一：cl_proxy 的客户端姿态读取 pcall(C.GetEntityTransform,
                            C, ent) 多传了 C 本体——GMFM 的 GetEntityTransform(ent)
                            是点函数只收实体，传 (C, ent) 让 ent 实参变成 C 表，
                            每次 pcall 都失败，于是始终回退到 ent:GetPos()/Angles；
                            对布娃娃这是从不移动的实体原点/零角度，与基准产生
                            "假旋转差"，逐帧求解出乱角（日志中 src=ent、
                            solve=-85/-179/93 即由此而来）；
                          * 根因二：转发用的 SPeditor.Hook("Think", ...) 与
                            sv_proxy 的姿态发布 SPeditor.Hook 都在文件加载时调用，
                            插件先于 GMFM 加载时 SPeditor/Hook 尚不存在导致该行
                            报错退出，钩子未注册——日志中 active=nil、sent=-、
                            flex part=0.000（转发从未跑）且服务端姿态 2.42 秒未
                            更新即由此而来；
                          * cl_proxy：clientProxyTransform 改为 pcall(C.GetEntityTransform,
                            ent)；布娃娃永不使用实体原点作姿态；proxyTransform 在
                            服务端姿态过期时沿用最后收到的服务端姿态
                            （src=server-stale），仅从未收到过才读客户端；
                            生成回复回退分支校验 nil；flex 转发单独 pcall 不阻塞
                            姿态转发；Think 钩子改用原生 hook.Add + pcall；
                          * cl_track：SA() 容错（rawget SPeditor + pcall），Think
                            钩子改用原生 hook.Add + pcall；
                          * sv_proxy：姿态发布钩子改用原生 hook.Add("Think",
                            "GMFMPB.ProxyPose", ...) 并计数 poseSent / poseTicks /
                            lastPoseErr；新增 GMFMPB_DiagReq / GMFMPB_Diag 诊断消息；
                          * sv_outfit：GMFMPB_LinkSync 记录 PB.SvLinkStat
                            （recv / acc / rej 与最后拒绝原因）；
                          * cl_selftest：新增 gmfm_pacbridge_server 命令与
                            GMFMPB_Diag 接收；gmfm_pacbridge_proxy 增加 hook 行
                            （Think ticks / pose 包计数）与 server 行；
                          * 版本号 0.5.6。
  v0.5.5 — 2026-12-15 — 修复"收纳地图对象后拖动/旋转代理（布娃娃 prop_ragdoll 代理，
                          如第三方手部模型部件）时 PAC3 部件仍抽搐"：
                          * 根因：v0.5.4 矩阵求解本身正确，但代理姿态取自客户端
                            C.GetEntityTransform（布娃娃→GetBoneWorld→SetupBones
                            后 GetBoneMatrix(骨0)）。GMFM 拖动布娃娃时服务端
                            S.SetTransform 只移动各物理体（不移动实体原点），
                            客户端骨骼矩阵/物理插值在拖动过程中逐帧抖动且滞后，
                            部件被按这个抖动姿态逐帧求解 → 抽搐；另 gmfm_pacbridge_proxy
                            打印的 ent:GetPos() 对布娃娃从不变化，掩盖了这一点；
                          * sv_proxy 新增服务端姿态流 GMFMPB_ProxyPose：对 sv_outfit
                            保存的每条链接，每服务端 Tick 用 S.GetTransform 取服务端
                            实际持有的代理姿态（布娃娃=根物理体，与 SetTransform
                            写入一致；其它=实体位置角度），有变化或每 0.5 秒心跳时
                            发给所属玩家；GMFMPB_ProxySpawned 回复同时附带生成后的
                            服务端姿态；
                          * sv_outfit 新增 PB.EachServerLink 只读遍历链接；
                          * cl_proxy：链接保存 serverPos/serverAng/serverAt，代理姿态
                            优先用 2 秒内新鲜的服务端值（src=server），超时才回退到
                            客户端 GetEntityTransform / 实体原点；生成回复与读档恢复
                            都以服务端姿态为静止基准（静止时增量严格为 0）；
                            新增 PB.serverPoseByEnt 缓存，读档时链接解析前到达的姿态
                            也能立即使用；回到静止写回基准时改为拷贝 Vector/Angle，
                            避免与 PAC3 字段引用混叠；
                          * cl_proxy 新增 PB.ProxyDebug；gmfm_pacbridge_proxy 增加
                            debug/pose/base/bone B/sent 输出；新增控制台命令
                            gmfm_pacbridge_trace [秒数]（10Hz 采样 200 条上限）；
                          * 版本号 0.5.5。
  v0.5.4 — 2026-12-15 — 修复"收纳地图对象并对代理（如手部模型）进行 GMFM 移动 /
                          旋转时 PAC3 部件抽搐"：
                          * 原因：旧转发把代理的世界位移差直接加到 PAC3 部件的
                            骨骼局部 Position 上、把欧拉角差值直接加到局部 Angles
                            上；手部等骨骼朝向与世界的差异导致位移方向错误、
                            旋转合成错误并在欧拉角环绕处跳变（不是 GMFM 的问题）；
                          * cl_proxy 新增矩阵求解：每次转发读取部件所在骨骼世界矩阵
                            B（model2 / 旧版 model 用 GetBoneMatrix，bone3 用
                            bone_matrix），世界增量 D = M(代理当前) × M(代理基准)^-1，
                            局部增量 Q = B^-1 × D × B，再按 PAC3 的世界矩阵公式
                            （base_movable: B×T(P)×R(A)×T(偏移)×R(偏移)；bone3:
                            B×T(P+偏移)×R(A+偏移)）反解新的 Position / Angles，
                            避免逐帧累积与欧拉角跳变；
                          * 代理回到基准姿态时把部件精确写回基准局部姿态；仅在
                            Position/Angles 有变化时写入（缓存上次写入值）；
                          * 套装重挂载后识别新的部件表：基准姿态在代理静止时采用
                            套装当前姿态（属性里改 Position/Angles 不被旧基准覆盖），
                            代理有位移时保留原基准以免重复叠加；
                          * 不支持的部件（AimPart / AimPartName / EyeAngles、bone3
                            的 FollowPart、非 1 缩放、其它类）及矩阵调用出错时
                            自动回退到旧近似，不影响表情转发；
                          * cl_selftest gmfm_pacbridge_proxy 增加转发模式
                            （matrix:movable / matrix:bone3 / legacy:原因 / rest）、
                            基准与实时 Position/Angles、代理世界位置输出；
                          * 版本号 0.5.4。
  v0.5.3 — 2026-12-15 — 阶段六：修复"收纳地图对象后 PAC 部件可见，但点属性/在时间轴
                          编辑仍提示该部件不在对象保存的 pac3 套装中"：
                          * cl_outfit 新增 PB.EnsureSaved(ent, part, onReady, onFail)
                            + 0.1 秒轮询定时器：部件不在已保存套装时自动调用
                            PB.CaptureWorn 收编（保留 UniqueID），等 GMFM PACSync
                            重挂载完成后（约 0.2–0.4 秒，超时 5 秒）再继续原操作；
                          * 属性对话框、删除确认框、添加对话框（选中部件作父部件时）、
                            "在时间轴编辑"代理创建全部接入 EnsureSaved；
                          * PB.SetPartProps 改为仅按 UID 定位（重挂载间隙也能写入）；
                          * cl_proxy 新增 proxyModel 回退：bone3 / flex 等没有自身模型的
                            部件改用所属对象的模型生成代理，都没有模型时弹出提示
                            pb_proxy_no_model；
                          * 提示文案更新："添加部件"可直接给没有任何套装的对象（如
                            刚在 GMFM 里创建的模型）添加模型/骨骼/表情等部件；
                          * 新增中英文语言串 pb_autosave_ok / pb_edit_autosave_timeout /
                            pb_proxy_no_model，更新 pb_no_parts / pb_add_hint。
  v0.5.2 — 2026-12-15 — 识别并收编直接用 PAC3 编辑器穿在对象上的部件（如地图上的
                          make animatable / prop_animatable 实体）：PAC3 编辑器套装不在
                          ent.pac_outfits 而在本地玩家部件池（根分组 OwnerName = 实体
                          索引），此前部件树为空、收编提示"没有未保存的部件"；
                          * sh_bridge 新增 PB.PacRoots（读取 pac.GetLocalParts 与
                            单人/单人超管暴露的 _G.pac_local_parts[ent]），PB.Roots
                            合并两个来源并按 UniqueID 去重（GMFM 挂载优先）；
                          * cl_outfit PB.CaptureWorn 收编成功后通过 PB.DropPacRoot
                            清除 PAC3 编辑器原部件（pace.RemovePartOnServer 清服务端
                            记录 + 本地 part:Remove），避免重复渲染；
                          * 自检命令显示 ent.pac_outfits 槽位数与 PAC3 编辑器根数。
  v0.5.1 — 2026-12-15 — 套装满 8 套不再直接失败：
                          * 添加对话框在已达 8 套上限时提供"新的套装项（已达 8
                            套上限，将作为顶层部件并入较空的套装）"，PB.AddPart
                            把新部件作为额外顶层根部件并入压缩数据最小的套装项；
                          * PB.CaptureWorn 收编时若已满 8 套同样就近并入最小套装项；
                          * 新增中英文语言串 pb_add_to_merge / pb_merged_ok。
  v0.5.0 — 2026-12-15 — 阶段五：
                          * 收编穿戴（PB.CaptureWorn + 工具栏按钮）：把直接由 PAC3
                            创建、未保存的根部件经 part:ToTable() 序列化写入对象
                            新的套装项并重挂载；
                          * 物理开关装扮迁移（sv_outfit EntityRemoved）：旧对象移除
                            时把 SPeditor_PAC 迁移到玩家名下刚创建的同模型无套装
                            新对象并 PACSync；
                          * 通用属性编辑器（PB.PartMeta / PB.PartProps /
                            PB.SetPartProps + 属性对话框）：读 PAC3 注册表
                            StorableVars/PropData 自动生成控件，防抖写回套装；
                          * 添加部件放开 PAC3 注册的全部类型（flex / faceposer /
                            animation / light2 / sprite 等），flex 提供模型表情下拉；
                          * 修复/兼容：部件重挂载间隙不再立即删除代理链接（3 秒宽限）；
                            树重建后按 UniqueID 保持选中部件；
                            恢复 cl_ui_track.lua 紧凑代理栏（阶段二滑块面板已移除）
                            并补充 "属性" 按钮；补齐中英文语言串。
  v0.4.2 — 2026-12-14 — 清理 PAC 部件页底部的乱码：移除阶段二遗留的滑块面板
                          （压缩高度的 DNumSlider 行 + 模型表情名叠在一起显示成乱码），
                          底部只保留一行"选中部件名 + 在时间轴编辑/移除代理"代理栏。
  v0.4.1 — 2026-12-14 — 修复"只有对象已保存的 PAC3 套装里的部件才能在时间轴编辑"
                          （添加/删除部件也误报预览部件）：PAC3 的
                          pac.GenerateNewUniqueID 定义了 fixpart 却从未调用，挂载后
                          部件 UniqueID 实际保持套装文件原值，而插件按"按实体索引
                          哈希"的规则计算导致完全对不上。现同时兼容两种运行时 UID
                          （原值 / pac.Hash(实体索引..原UID)），部件定位、删除、
                          代理恢复与自检全部改为候选匹配。
  v0.4.0 — 2026-12-14 — 阶段三 + 阶段四：
                          * 场景持久化：代理实体与部件链接随 GMFM 场景保存/读取，
                            读档后按输出对象序号与 UniqueID 自动恢复链接并写回基准姿态
                            （COMP:SceneData + GMFMPB_LinkSync / GMFMPB_RestoreLinks
                            + 客户端 0.1s 节流异步恢复 + 15s 超时）；
                          * 添加/删除 PAC3 部件：新增 cl_outfit / cl_ui_outfit /
                            sv_outfit，对对象保存的 PAC3 套装解码、修改、重新编码并
                            经服务端校验后调用 GMFM S.PACSync 重挂载；支持模型/分组/
                            骨骼部件、添加到选中部件/套装顶层/新套装项；删除整个
                            子树并清理对应代理与关键帧；新增 gmfm_pacbridge_outfits；
                          * 代理创建仅限已保存套装中的部件；代理移除消息带实体 UID
                            防止对象索引复用误删；新增孤儿代理清理与图片化错误提示。
  v0.3.2 — 2026-12-14 — 修复竞态报错：点"在时间轴编辑"后、服务器还没回代理实体时，
                          转发循环对未生成的代理调用 Entity(nil) 报错；加"未生成即跳过"
                          守卫。
  v0.3.1 — 2026-12-14 — 修复"点『在时间轴编辑』后部件莫名位移"：变换转发改读
                          GMFM 同款 GetEntityTransform（ragdoll 是 bone0 世界变换，不是
                          GetPos 物理原点），并在代理生成后重新捕获落点作基准，静止时
                          增量为零；加微小阈值防抖动。
  v0.3.0 — 2026-12-14 — 阶段二（代理实体）。选中部件点"在时间轴编辑"生成同模型
                          隐藏代理对象，在 GMFM 动画集编辑器原生轨道上编辑表情/骨骼
                          并打关键帧，插件每帧把代理的 flex 与变换转发给 PAC3 部件；
                          新增 sv_proxy 服务端与 gmfm_pacbridge_proxy 自检命令。
  v0.2.0 — 2026-12-14 — 阶段二（独立部件轨，已由代理实体取代为主路径）。选中部件后
                          编辑 偏移/旋转/缩放/表情，滑块即时生效并在时间轴当前帧打
                          关键帧，播放随播放头插值回写部件。
  v0.1.5 — 2026-12-14 — 修复“树只有一层、子部件不可见”的真正根因：DTree 节点是
                          VGUI 面板（userdata），而 istable() 对面板返回 false，导致
                          addNode 提前 return、从不递归子部件也不展开。改为 IsValid()
                          判断；nodes 命令现在打印每个节点对应的部件名与 UID。
  v0.1.4 — 2026-12-14 — 重建链路加固：页面/树/重建函数改为单一视图对象发布，避免
                          三者错位；签名只在重建成功后锁存；nodes 命令先强制同步
                          重建，并输出视图一致性、页面可见性、同名页数量、实时根部件名。
  v0.1.3 — 2026-12-14 — 修复“换了装扮，页面却仍显示旧树”：GMod 的隐藏面板不运行
                          Think，改为 0.25 秒定时器驱动重建，与标签页是否可见无关；
                          lua_refresh 后会替换编辑器里由旧代码构建的页面；selftest
                          增加 built/live 签名对比，nodes 命令区分“从未展开”。
  v0.1.2 — 2026-12-14 — 部件树可展开/折叠：单击节点即切换展开状态（GMod 的 DTree
                          原生只在双击或点小箭头时展开）；所有层级默认展开；子部件
                          枚举容忍 PAC3 Children 数组中的 nil 空洞；新增
                          gmfm_pacbridge_nodes 界面自检命令。
  v0.1.1 — 2026-12-14 — 对象名兜底修复（GMFM DisplayName 偶发返回 "—" 时改用
                          SPeditor_Name / 模型名 / 类名）。
  v0.1.0 — 2026-12-14 — 阶段一：部件树展示 + 自检命令。
