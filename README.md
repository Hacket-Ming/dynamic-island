# Dynamic Island for macOS

在 MacBook 刘海下方常驻一个胶囊状浮窗，实时显示 Claude Code / Codex CLI
等命令行工具的工作状态；需要确认时弹出按钮，点选后把结果回写给发起方。

> 不依赖 iOS 灵动岛系统 API（macOS 也没有），是用 AppKit + SwiftUI
> 在桌面顶部画的浮窗。Mac 上有刘海则贴着刘海下沿，没有刘海则贴着菜单栏下沿。

---

## 它是什么

- **一个通用事件中心**，不绑死某个工具。任何能写 Unix domain socket
  的程序都能推事件（Claude Code、Codex CLI、自定义脚本、CI 钩子……）。
- 协议很小：换行符分隔的 JSON，详见 [PROTOCOL.md](PROTOCOL.md)。
- 显示四种状态：`idle` / `working` / `notification` / `prompt`。
  `prompt` 状态下用户可以直接在岛上点按钮，结果通过同一条连接回传。

---

## 快速开始

```bash
cd dynamic-island

# 1. 构建并打包成 .app
./scripts/build-app.sh

# 2. 启动
open build/DynamicIsland.app

# 3. 验证（另开终端）
echo '{"type":"status","source":"smoketest","state":"working","message":"hello"}' \
  | nc -U ~/.dynamic-island/island.sock
```

胶囊应该会展开，显示一个小色圆 + "hello"。

退出：点菜单栏椭圆图标 → **退出 Dynamic Island**。或 `pkill DynamicIsland`。

> 默认是 **有任务时显示，无任务时隐藏**。想常驻显示打开菜单栏图标里的
> **「始终显示岛」**。想确认它在运行点 **「临时显示一下」**。

---

## 让 Claude Code 自动驱动

```bash
./scripts/install-claude-hooks.sh
```

这会把 4 个 hook 合入 `~/.claude/settings.json`（备份后再改）：

| Hook | 行为 |
|---|---|
| `PreToolUse` | 推 `working` 状态 + 工具名 |
| `PostToolUse` | 推 `idle` |
| `Stop` | 推 `idle` |
| `Notification` | 推一条 `notification` |

可重复运行（用签名注释做幂等替换，不会重复添加）。
卸载时手动从 `~/.claude/settings.json` 里删掉带 `# dynamic-island-bridge`
注释的条目即可，或者还原备份文件 `settings.json.bak.<时间戳>`。

---

## 让 Codex CLI 也驱动它

```bash
./scripts/install-codex-hooks.sh
```

合入 `~/.codex/hooks.json` 三个 hook（备份后再改）：

| Hook | 行为 |
|---|---|
| `PreToolUse` | 推 `working` 状态 + 工具名 |
| `PostToolUse` | 推 `idle` |
| `Stop` | 推 `idle` |

可重复运行（用同样的签名注释幂等替换）。卸载就还原 `hooks.json.bak.<时间戳>`。

> `~/.codex/config.toml` 里既有的 `notify = [...]` 是 Codex 的 legacy
> 通知路径，不会被动到——两套机制并存。

---

## 接入自定义脚本

不依赖任何 hook 系统，直接往 socket 写就行：

```sh
# 在你的脚本里
echo '{"type":"status","source":"my-build","state":"working","message":"compiling"}' \
  | nc -U ~/.dynamic-island/island.sock
# ……做事……
echo '{"type":"status","source":"my-build","state":"idle"}' \
  | nc -U ~/.dynamic-island/island.sock
```

也可以推交互式 prompt，等用户在岛上点选后再读取回传：

```sh
( echo '{"type":"prompt","source":"my-build","id":"deploy","title":"Deploy?","options":[{"id":"y","label":"Yes"},{"id":"n","label":"No"}]}'
  cat
) | nc -U ~/.dynamic-island/island.sock
# 标准输出会收到一行 {"type":"promptResponse","source":"my-build","id":"deploy","choice":"y"}
```

完整协议见 [PROTOCOL.md](PROTOCOL.md)。

---

## 目录结构

```
dynamic-island/
├── Package.swift                       SPM 包定义，swift-tools-version:5.9
├── Sources/DynamicIsland/              Swift 源码（见 CLAUDE.md）
├── scripts/
│   ├── build-app.sh                    构建 .app 包，ad-hoc 签名
│   ├── install-hooks.sh                自动检测 Claude / Codex 并安装
│   ├── install-claude-hooks.sh
│   └── install-codex-hooks.sh
├── hooks/
│   └── notify-island.sh                工具无关的 hook → socket 桥
├── PROTOCOL.md                         线协议规范（其他项目接入参考）
├── CLAUDE.md                           开发者笔记
└── README.md                           你正在看
```

---

## 系统要求

- macOS 13+（Apple Silicon 或 Intel）
- Xcode Command Line Tools（提供 `swift`、`codesign`）
- 系统自带的 `python3`、`nc`（用于 hook 桥）

零外部依赖：没有 Homebrew 包、没有 SPM 包。

---

## 设置

菜单栏右侧的椭圆图标点开就是设置菜单：

| 菜单项 | 行为 |
|---|---|
| 始终显示岛 | 关掉自动隐藏，岛常驻可见 |
| 临时显示一下 | 把岛显示 2.5 秒（用来确认它在运行） |
| Socket: ... | 当前 UDS 路径（只读，方便复制） |
| 退出 Dynamic Island | 退出 |

`始终显示岛` 状态会写进 `UserDefaults`，下次启动保留。

## 已知限制（v1）

- 应用没运行时事件被静默丢弃（不会回退到系统通知）。
- 颜色、字号、定位偏移等纯视觉参数还在源码里（CLAUDE.md 列了表）。
- Launch-at-Login 还没接入 `SMAppService`，得手动 `open` 启动。
- 仅 ad-hoc 代码签名，没有 notarization。

后续版本计划见 CLAUDE.md。

---

## 卸载

```bash
pkill DynamicIsland 2>/dev/null || true
rm -rf /Applications/DynamicIsland.app
rm -rf ~/.dynamic-island/
# 还原 Claude hooks
cp ~/.claude/settings.json.bak.<最新时间戳> ~/.claude/settings.json
```
