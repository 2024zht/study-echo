# 知响 StudyEcho

手机与平板共用一个 App 的跨端学习应用：**白天收集截图/教材 → 校对与错题重做 → 睡前停顿问答听单 → 次日跨设备复习接续**。

## 目录结构

- [StudyEcho-PRD.md](StudyEcho-PRD.md)：产品需求文档（评审稿 v0.1）
- `backend/`：Python FastAPI 后端（SQLAlchemy Async + SQLite/PostgreSQL + WebSocket 实时同步 + 可插拔 AI/TTS Provider + PyMuPDF 双栏解析）
- `app/`：Flutter 3.50 跨端原生客户端（Android / iOS / Windows，三断点自适应布局 + Drift 离线库 + 按账号隔离缓存）
- `fixtures/`：脱敏验证样本生成脚本与产物（马原双题图、408 图表题、毛概双栏 PDF）
- `docker-compose.yml`：生产/联调可选容器编排（Backend + PostgreSQL + MinIO）

## 快速启动

### 1. 启动后端（零配置本地 SQLite + Mock AI/TTS）

```powershell
cd d:\Learn\study-echo\backend
uv sync
uv run uvicorn app.main:app --reload --host 0.0.0.0 --port 8000
```

如需接入真实多模态模型与 Edge-TTS，复制 `backend/.env.example` 为 `backend/.env` 并设置 `PROVIDER_MODE=live`、`VLM_API_BASE`、`VLM_API_KEY`、`TTS_PROVIDER=edge`。

### 2. 启动 Flutter 客户端

```powershell
cd d:\Learn\study-echo\app
# 连接 Android 模拟器 / 真机（Android Studio 安装完成后）
flutter run
# 或使用 Chrome/Windows 桌面调试（Windows 桌面插件构建需在系统设置开启「开发者模式」）
flutter run -d chrome
```

## 运行自动化测试

```powershell
# 后端全量测试（覆盖 A01–A12 与 100 次同步延迟基准）
cd d:\Learn\study-echo\backend
uv run pytest -v tests/

# 客户端静态分析与单元/组件测试
cd d:\Learn\study-echo\app
flutter analyze
flutter test
```
