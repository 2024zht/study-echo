# 知响 StudyEcho

> 手机与平板一体化的跨端 AI 学习工作台：**拍照/教材收集 → 公式校对与去手写 → 错题盲做与草稿纸 AI 逐步批改 → PDF 题库在线刷题 → FSRS-5 科学记忆 & 挖空背诵 → 48 kHz 高清睡前听单**。

[![Backend Tests](https://img.shields.io/badge/backend%20pytest-42%20passed-25603B)]()
[![Flutter Tests](https://img.shields.io/badge/flutter%20test-10%20passed-1E557D)]()
[![Platform](https://img.shields.io/badge/platform-Android%20%7C%20Tablet%20%7C%20iOS%20%7C%20Windows-191918)]()

---

## Android 安装包下载（内测体验）

- **最新 Release 安装包**：[`releases/StudyEcho-v1.0.0.apk`](releases/StudyEcho-v1.0.0.apk)（Android 手机 & 平板通用，内置 Warm Paper & Ink 三断点自适应布局）
- **2 步快速上手**：
  1. 下载并安装 APK，打开后点击 **「注册」** 创建个人账号（各账号错题本、题库、教材、缓存完全隔离）；
  2. 进入 **「我的 → AI 模型与 API Key」**，粘贴你自己的阿里云百炼（DashScope）`sk-...` Key 保存，即可启用全部多模态识图、AI 批改与高清语音功能（纯本地刷题、FSRS 复习、文字/图片遮罩挖空、红蓝笔迹擦除无需 Key 亦可直接使用）。

---

## 核心功能一览

### 1. 智能采集、多模态 OCR 与 AI 辅助校对
- **选图先预览 + 自定义提示词**：支持拍照、相册选图、桌面选图及 Android 系统分享（`ACTION_SEND`）。选图后先进入可双指缩放的预览页，可选填识别提示词（如「只识别第 15 题」「只提取红笔圈出的题」），确认后再上传识别。
- **高精度公式与考点提取**：接入阿里云通义千问 **`Qwen3.6-Plus`**，自动拆分整页多题、还原 LaTeX 数学公式（内置 JSON/LaTeX 反斜杠转义修复与 `flutter_math_fork` 渲染）、自动识别学科并生成 `#知识点标签`。
- **像素级单题原图截取**：融合 VLM 原生 `bbox_2d` 坐标与本地零 Token `RapidOCR` 文本行贴边对齐，精准切出单题原图用于核对。
- **混合校对编辑器**：普通文字直接手动编辑；数学公式卡片化展示，支持用大白话一键 **「AI 改公式」**（可选对照原图纠错）；支持一键拆分为两题。

### 2. 试卷红蓝手写笔迹一键擦除（零 Token）
- 本地 `Pillow + NumPy` 向量化 HSV / 色度分离算法，无需调用大模型即可擦除试卷上的**红笔、蓝笔、绿笔与荧光笔手写批改痕迹**，同时保持黑色印刷题干与数学公式锐利清晰。
- 在 **校对编辑器（含全屏缩放看图）** 和 **错题本盲做页** 均提供一键 **「去手写 / 查看去手写干净原题」** 开关，重做旧错题彻底告别红笔思路剧透。

### 3. 错题本、无限画布草稿纸与 AI 逐步批改
- **防泄题盲做错题本**：错题按题自动聚合，平板三栏自适应；提交独立作答前严格锁定参考答案与解析，支持多维错因标签、学科与关键词筛选、单删及多选批量删除（可选仅移出错题本或同步彻底删除原题）。
- **全屏无限画布草稿纸**：支持无限平移缩放、题干悬浮置顶自由拖动、多色笔迹与橡皮擦，随时从错题本或题库刷题页呼出。
- **草稿纸手写演算 AI 逐步批改**：演算完成后点击 **「AI 批改步骤」**，自动将画布导出 PNG 发给 Qwen3.6-Plus 逐行核查，精准指出 **「首次出错步骤」**、给出 LaTeX 订正过程与得分，并自动将错因标签沉淀至对应错题记录。

### 4. PDF / JSON / Markdown 题库转换与在线刷题
- **多格式导入与双通道 PDF 转换**：支持 `.pdf`、`.json`、`.md`、`.txt`、`.csv`、`.zip`。
  - 电子文字层 PDF 走本地 `PyMuPDF` **零 Token 秒转**；
  - 扫描件或公式密集 PDF 支持 **AI 高精度转换**（按页码范围并发调用 Qwen3.6-Plus，防止整本百页炸 Token）。
- **一键导出 Markdown / JSON**：任意题库可随时预览、一键复制或导出为排版清晰的 `.md` 文档或可二次秒导的标准 `.json`。
- **独立在线刷题页**：在「资料库 → 题库」中直接点开整套题库刷题，支持按题型筛选（单选/多选/判断/简答）、顺序/随机抽题、做题/背题模式切换、平板右侧答题卡快速跳转、全屏草稿纸联动，答错自动收入错题本。

### 5. 教材 PDF 阅读、划线溯源与双源出题
- 支持双栏教材 PDF 智能解析、指定页码跳转、多色荧光高亮与批注持久化。
- 选中任意教材重点后，可自定义题量与题型，自由选择 **AI 原创出题 / 上传题库原题零 Token 本地 BM25 匹配 / 混合出题**；完整保存每条重点的历史出题记录并支持一键回跳教材原页溯源。

### 6. FSRS-5 科学记忆调度与考试倒计时冲刺
- 内置纯 Python **FSRS-5**（19 参数 DSR 稳定性/难度/可提取性模型），自动纳入活跃错题与已校对知识卡。
- **考试倒计时冲刺模式**：在「今日」页设置目标考试名称与日期（如考研初试），考前 ≤ 60 天自动平滑压缩复习间隔，确保核心卡片在考前充分强化且不排到考后。
- 交互式闪卡复习面板实时展示记忆保持率 `R%` 及 4 档评分（**重来 / 困难 / 良好 / 简单**）对应的预测下次复习天数。

### 7. 文字挖空（Cloze）与图片遮罩挖空（Image Occlusion）
- **文字挖空背诵**：针对思政、408 等背诵卡片提供零 Token 智能一键挖空——自动保护章节标题与冒号左侧提示词（如 `世情：`、`本质：`），精准挖空冒号右侧核心背诵内容，并完整保护 `$...$` LaTeX 公式；支持手动 `{{关键词}}` 编辑、逐个点击揭晓与进度条统计。
- **图片遮罩挖空**：对带原图的思维导图、计组框图或板书笔记，支持在图上直接拖动画矩形遮罩并持久化保存，切换至「背图自测」逐块点击翻开核对。

### 8. 48 kHz 高清睡前听单与声音工坊
- **阿里云 CosyVoice v2 高清合成**：采用 `MPEG-1 / 48000 Hz / 256 kbps` MP3 音频，支持 6 款精选预置音色及 **5–15 秒人声声音克隆**。
- **专为睡前记忆设计**：添加条目时默认过滤高数/线代/概率论重公式计算题；知识卡统一按原文连贯朗读，题目支持 **原文朗读 / 停顿问答（3/5/8/15s 真实静音 WAV 轨，锁屏不失准）/ 仅听问题**；支持离线整单下载、拔耳机自动暂停、静默定时停止、多选移出队列（音频绑定条目版本缓存，移出队列不重复合成扣费）。

### 9. 离线优先、跨端实时同步与全局批量管理
- 本地 Drift SQLite 离线库 + WebSocket 实时同步 + 并发编辑双版本冲突保留。
- 资料库全 4 个分组（**错题本 / 题库 / 收件箱 / 知识卡**）、今日页待校对与听单队列均支持多选批量删除/移出；全局浮动提示条 3 秒自动消失。
- **每账号独立 BYOK（Bring Your Own Key）**：支持在服务器端不存放任何公共 API Key，每位用户在客户端配置自己的阿里云百炼 Key，账号间完全隔离。

---

## 技术架构与目录结构

```text
study-echo/
├── backend/                  # Python FastAPI 后端（51 个业务文件，~11,000 行）
│   ├── app/
│   │   ├── api/v1/           # REST + WebSocket 路由（auth/assets/items/mistakes/playlists/voices/textbooks/question_banks/scratchpad/ink_eraser/fsrs/cloze/sync/privacy）
│   │   ├── db/               # SQLAlchemy Async 模型（核心表 + FSRS 表 + Cloze 表）
│   │   ├── providers/        # Qwen3.6-Plus VLM/LLM、DashScope CosyVoice v2、Edge-TTS、Mock Provider
│   │   ├── services/         # OCR 管道、RapidOCR 贴边切图、红蓝笔迹擦除、草稿纸批改、PDF 题库转换与 BM25 匹配、FSRS-5 调度、智能挖空、TTS 缓存
│   │   └── storage/          # 本地隔离文件存储
│   └── tests/                # 42 项 pytest 自动化集成与单元测试
├── app/                      # Flutter 3.50 跨端客户端（34 个手写业务文件，~24,800 行）
│   ├── lib/
│   │   ├── core/             # 主题/Warm Paper UI 组件、EchoMathText(LaTeX)、无限画布草稿纸、API Client 扩展、隔离存储
│   │   ├── data/             # Drift 本地库、Riverpod 状态管理、离线 Outbox 与同步协调器
│   │   └── features/         # 今日(含 FSRS 冲刺)、资料库(错题本/题库刷题/收件箱/知识卡/挖空)、听单与声音工坊、PDF 教材阅读器、设置(含 BYOK Key)
│   └── test/                 # Flutter 单元与自适应布局状态保持测试
├── releases/                 # 预编译 Android Release 安装包
├── fixtures/                 # 验证样本生成脚本
├── docker-compose.yml        # 容器化编排参考
└── StudyEcho-PRD.md          # 产品需求文档
```

---

## 本地开发与运行

### 1. 启动后端
```powershell
cd backend
uv sync
# 复制 backend/.env.example 为 backend/.env（可选填入阿里云百炼 Key；留空则可在 App 内按账号自填）
uv run uvicorn app.main:app --reload --host 0.0.0.0 --port 8008
```

### 2. 启动客户端
```powershell
cd app
flutter pub get
flutter run
```

### 3. 构建指向公网服务器的 Release APK
```powershell
cd app
flutter build apk --release --dart-define=API_BASE_URL=http://<你的服务器IP>:8008/api/v1
```

---

## Linux 云服务器部署（无外网环境友好）

1. **安装依赖（推荐 Python 3.12 / 3.13 + 清华 PyPI 源）**：
   ```bash
   cd /opt/study-echo/backend
   pip3 install -i https://pypi.tuna.tsinghua.edu.cn/simple uv
   UV_PYTHON_INSTALL_MIRROR=https://registry.npmmirror.com/-/binary/python-build-standalone \
   UV_DEFAULT_INDEX=https://pypi.tuna.tsinghua.edu.cn/simple \
   uv sync --python 3.12
   ```
2. **配置生产环境 `backend/.env`**（支持零公共 Key，由每位用户在 App 内自填）：
   ```env
   DEBUG=false
   PROVIDER_MODE=live
   JWT_SECRET_KEY=<执行 openssl rand -hex 32 生成>

   VLM_API_BASE=https://dashscope.aliyuncs.com/compatible-mode/v1
   VLM_API_KEY=
   VLM_MODEL=qwen3.6-plus
   LLM_MODEL=qwen-plus

   TTS_PROVIDER=dashscope
   DASHSCOPE_API_KEY=
   DASHSCOPE_TTS_MODEL=cosyvoice-v2
   ```
3. **配置 `systemd` 后台常驻**（安全组放行 `8008` 端口）：
   ```ini
   [Unit]
   Description=StudyEcho FastAPI Backend
   After=network.target

   [Service]
   Type=simple
   WorkingDirectory=/opt/study-echo/backend
   ExecStart=/opt/study-echo/backend/.venv/bin/uvicorn app.main:app --host 0.0.0.0 --port 8008 --workers 1
   Restart=always
   RestartSec=3

   [Install]
   WantedBy=multi-user.target
   ```

---

## 自动化测试

```powershell
# 后端全量测试（42 项通过）
cd backend
uv run pytest -v tests/

# 客户端静态检查与测试（0 issues / 10 项通过）
cd app
flutter analyze
flutter test
```
