# WSA + SukiSU Nova 速查

WSA 的 kernel 是微软自制的 x86_64 内核，**不是 GKI**，所以 SukiSU 的 LKM/GKI 预编译镜像都用不上，
必须在 WSA 内核源码里打开 `CONFIG_KSU` 重编一个 `kernel` 换进去。

## 0. 先确认你装的是哪种 WSA

```powershell
Get-AppxPackage *WindowsSubsystemForAndroid* | Select-Object Name,Version,InstallLocation
```

- `InstallLocation` 在 `C:\Program Files\WindowsApps\...` → 商店版，目录只读，**换不了 kernel**，
  要先用 WSABuilds 那种「解压到自己的目录 + Add-AppxPackage -Register」的可写安装。
- `InstallLocation` 在你自己选的目录（例如 `C:\WSA`）→ 直接换。

可写安装里应该有：`kernel`、`system.img`、`vendor.img`、`product.img`、`system_ext.img`、
`AppxManifest.xml`、`WsaClient.exe`、`Tools\adb.exe`。

## 1. 拿到当前内核版本

```powershell
C:\WSA\Tools\adb.exe connect 127.0.0.1:58526
C:\WSA\Tools\adb.exe -s 127.0.0.1:58526 shell "uname -r; getprop ro.build.version.release"
```

- `5.15.x-android13-*` → 源码分支 `A13-release`
- `6.1.x` → 分支 `krnl.lnx.6.1.port`

## 2A. 用 GitHub Actions 编译（推荐，不用装 WSL）

仓库结构（把 `wsa-sukisu` 整个推上去就行）：

```
.github/workflows/build-wsa-kernel.yml
wsa-kernel/config.gz        <- 必须，见下
```

取配置（三选一，优先级从高到低）：

```powershell
# 1) 最准：从运行中的 WSA 直接导出
C:\WSA\Tools\adb.exe -s 127.0.0.1:58526 shell "zcat /proc/config.gz" > wsa-kernel\config.gz
# 2) 从原始 kernel 文件抠（CONFIG_IKCONFIG=y 时可用）
copy C:\WSA\kernel wsa-kernel\kernel
# 3) 手搓：把你自己的 .config 放到 configs\wsa.config
```

推到 GitHub 然后点 Run workflow：

```powershell
cd wsa-sukisu
git init; git add -A
git commit -m "wsa kernel with sukisu nova"
git branch -M main
git remote add origin https://github.com/<你的账号>/<仓库名>.git
git push -u origin main
```

- 仓库设 **public**：Actions 分钟数不计量；private 是 2000 分钟/月，这个活单次 20–40 分钟
- 单 job 6 小时上限、14 GB 磁盘 —— workflow 里已经先清掉 dotnet/android/ghc 腾空间
- 产物在 Actions run 页面的 Artifacts 里：`wsa-kernel-sukisu-A13-release-gcc`
- 编译失败看 `Enable configs` 那步的 `CONFIG_KSU=` 有没有 `y`，以及 `Integrate SukiSU Nova` 的日志

## 2B. 本地编译（WSL2 Ubuntu）

```bash
wsl --install -d Ubuntu          # 没装 WSL 时先装，装完重启
cd /mnt/c/Users/28261/Documents/deepseek-harness/default-workspace/wsa-sukisu
chmod +x build-wsa-sukisu.sh
./build-wsa-sukisu.sh /mnt/c/WSA/kernel
```

脚本做的事：克隆 WSA 5.15 内核源码 → 从你现有的 `kernel` 里提取 `.config`（关键，保证驱动齐全能开机）
→ 跑 SukiSU Nova 的 `kernel/setup.sh` 集成 → 打开 `CONFIG_KSU/KPROBES/EXT4_FS` → 编 `bzImage` → 输出 `out/kernel`。

## 3. 换内核

```powershell
Stop-Process -Name WsaClient,WsaService -Force -ErrorAction SilentlyContinue
Copy-Item C:\WSA\kernel C:\WSA\kernel.bak -Force
Copy-Item .\out\kernel C:\WSA\kernel -Force
Start-Process "wsa:"
```

## 4. 装管理器 + 验证

```powershell
C:\WSA\Tools\adb.exe connect 127.0.0.1:58526
C:\WSA\Tools\adb.exe install -r SukiSU-Nova.apk     # 来自 https://git.zako.shirkneko.top:20004/shirkneko/SukiSU/releases
C:\WSA\Tools\adb.exe -s 127.0.0.1:58526 shell "uname -r; su -v; id"
```

成功标志：管理器首页显示「工作中 / 已安装」，`su -v` 打印出版本号，`id` 里出现 `uid=0(root)`。

## 坑

- 开机黑屏/无限重启：`.config` 不是从原 kernel 提的，WSA 驱动（vsock/hvsocket 等）缺失 → 重来，用 `extract-ikconfig` 或 `adb shell zcat /proc/config.gz`。
- 管理器显示「内核未安装」：`CONFIG_KSU` 没编进去，`adb shell zcat /proc/config.gz | grep KSU` 复核。
- 商店版 WSA 会被商店更新覆盖 kernel；可写安装不会被覆盖。
- KPM 需要 `CONFIG_KALLSYMS_ALL`，脚本已开；不需要就别开，省得掉稳定性。
