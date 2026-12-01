# XNook Windows 0.5.1 性能预算

测量脚本：`windows/scripts/perf-budget.ps1`。脚本只统计 XNook 主进程；WebView2 渲染子进程与 GPU 进程需在任务管理器中另行观察，不能用主进程数字掩盖整体内存。

2026-12-01 实测（0.5.1，本机，服务端授权已启用且已加载有效租约）：

| 指标 | 实测 | 预算 |
|---|---:|---:|
| 启动到主窗口句柄 | 233 ms | ≤ 3000 ms |
| 主进程工作集 | 35.3 MiB | ≤ 350 MiB |
| NSIS 安装包 | 4.24 MiB | ≤ 12 MiB |
| `dist/assets` 总体积 | 328.1 KiB | ≤ 360 KiB |

运行：

```powershell
cd windows
./scripts/perf-budget.ps1
```

脚本会先停止现有 `xnook` 进程，启动 release 构建、轮询主窗口句柄、采样工作集，然后停止测试进程；结果写入 `windows/artifacts/perf/windows-perf.json`（已被 `.gitignore` 忽略）。预算基于当前 WebView2 + Tauri 架构，不能当作 mac 原生应用的同等指标。
