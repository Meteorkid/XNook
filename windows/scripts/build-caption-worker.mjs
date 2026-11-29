import { spawnSync } from 'node:child_process';
import { copyFile, mkdir, stat } from 'node:fs/promises';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const project = path.join(root, 'tools', 'caption-worker', 'CaptionWorker.csproj');
const source = path.join(root, 'tools', 'caption-worker', 'bin', 'Release', 'caption-worker.exe');
const targetDirectory = path.join(root, 'src-tauri', 'binaries');
const target = path.join(targetDirectory, 'caption-worker-x86_64-pc-windows-msvc.exe');

if (process.platform !== 'win32') {
  throw new Error('实时字幕工作进程只随 Windows 客户端构建');
}

const result = spawnSync('dotnet', ['build', project, '-c', 'Release', '--nologo'], {
  cwd: root,
  stdio: 'inherit',
  windowsHide: true,
});
if (result.error) throw new Error(`无法运行 dotnet 构建字幕进程：${result.error.message}`);
if (result.status !== 0) throw new Error(`字幕进程构建失败，退出码 ${result.status}`);

await mkdir(targetDirectory, { recursive: true });
await copyFile(source, target);
const size = (await stat(target)).size;
if (size < 100_000) throw new Error(`字幕进程输出异常，只有 ${size} 字节`);
console.log(`字幕进程已就绪：${path.relative(root, target)}（${(size / 1024).toFixed(0)} KiB）`);
