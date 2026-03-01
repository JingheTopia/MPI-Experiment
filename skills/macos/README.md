# orchestrate.sh — macOS 版

## 放到哪里

把 `orchestrate.sh` 放到你的 **repo 根目录**，然后给它执行权限：

```bash
chmod +x orchestrate.sh
```

---

## 第一次使用

**打开 4 个窗口：**
- 1 个普通终端（在 repo 根目录）
- 3 个 VSCode Copilot Agent Chat（侧边栏 → Agent 模式 → 点 `+` 新建会话）

**在终端运行脚本：**

```bash
# 最简单的用法
./orchestrate.sh -t "给 src/api/user.js 的 fetchUser 加上最多3次重试逻辑"

# 如果知道相关文件，传进去
./orchestrate.sh -t "给 fetchUser 加重试" -f src/api/user.js -f src/utils/http.js
```

**脚本会打印提示，告诉你去哪个窗口发什么消息，例如：**

```
  → Go to Window 1 (Planner) and send:
  #file:.agent/prompt_planner.md  Execute these instructions.
```

你就去对应的 Copilot Agent 窗口，发这句话。Agent 执行完会自动写状态文件，脚本检测到后自动进入下一步。

---

## 你实际要做的事

| 谁做 | 做什么 |
|------|--------|
| 你 | 运行脚本，按提示在对应窗口发一句话 |
| 脚本 | 生成 prompt 文件、轮询状态、决定下一步 |
| Window 1 (Claude) | 读代码，写实现方案到 `.agent/plan.md` |
| Window 2 (Codex/GPT) | 按方案改文件 |
| Window 3 (Claude) | 审查代码，写意见到 `.agent/review.md` |

---

## 其他命令

```bash
./orchestrate.sh --status        # 查看当前状态
./orchestrate.sh --resume        # 崩溃后从当前状态继续
./orchestrate.sh --poll 10       # 改轮询间隔为10秒（默认5秒）
./orchestrate.sh --max-cycles 3  # 最多循环几轮（默认5轮）
```

---

## .gitignore 建议

```
.agent/
```
