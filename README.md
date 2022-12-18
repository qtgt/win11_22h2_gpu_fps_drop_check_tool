# win11_22h2_gpu_fps_drop_check_tool

升级 Windows 11 22H2 之后玩游戏帧数反而掉了，当时查了半天，发现不是电脑坏了，是 22H2 刚出来那会儿显卡驱动和系统还没磨合好。后来把当时查过的东西写成了个脚本，省得下次重装又到处翻帖子。

## 当时碰到的几种情况

- 22H2 刚发布那阵子，NVIDIA 承认 GeForce 显卡上部分游戏性能会下降，说和 22H2 新加的图形调试功能有关，让把 GeForce Experience 更新到 3.26，驱动也更新（517.48 之后）。
- 2022 年 11 月更新 KB5019980 装完以后，Intel 显卡驱动在 26.20.100.7463 到 30.0.101.1190 之间的电脑，DirectX 程序会时不时弹 apphelp.dll 错误，Photoshop、Office 这些也会被连累。装个比 30.0.101.1190 新的 Intel 驱动就好。
- 526.47 和 526.98 这两个驱动，论坛里不少人说 Premiere 导入 iPhone 拍的视频失败、AE 里 mp4 变绿、Afterburner 功耗设置存不住，退回 522.25 就正常了。剪视频的还是用 Studio 驱动稳一点。
- 22H2 部分游戏帧数偏低的问题，微软后来在 KB5020044（11 月底的预览更新）和 KB5021255（12 月累积更新）里修掉了。
- 回滚显卡驱动以后，Windows 更新过两天又偷偷把新版装回来。可以用 `-BlockWuDriver` 把“更新时附带驱动”关掉，不过关了以后驱动更新也不会自动来了，自己权衡。

## 脚本会看什么

- 系统 build 是不是 22621（22H2）或更新
- 显卡型号、驱动版本、驱动日期；NVIDIA 的会换算成 526.98 这种大家平时说的版本号
- GeForce Experience 版本
- 有没有装 KB5019980、KB5020044、KB5021255
- VBS、内核隔离、硬件加速 GPU 计划开没开
- Windows 更新是不是被设成不附带驱动

然后按 2022 年 12 月那会儿的规则给提示。只看不改，除了 `-BlockWuDriver` 和 `-UnblockWuDriver` 会动一个注册表值。

## 怎么用

```
powershell -ExecutionPolicy Bypass -File .\check-gpu.ps1
```

管理员运行，禁止 Windows 更新附带更新驱动：

```
powershell -ExecutionPolicy Bypass -File .\check-gpu.ps1 -BlockWuDriver
```

恢复：

```
powershell -ExecutionPolicy Bypass -File .\check-gpu.ps1 -UnblockWuDriver
```

## 说明

- 只在 Windows 11 22H2（build 22621）上试过。
- 规则是按 2022 年 12 月的情况写的，驱动和系统后来都更新了，新版本可能对不上。
- 脚本只是把常见的坑列出来提醒一下，不能保证按它做完帧数就回来。帧数问题还可能是内存 XMP、温度、电源计划、游戏本身的更新导致的，得自己一个个排。
- 硬件加速 GPU 计划那个开关，有的人关了帧数涨，有的人开了才正常，只能自己试。
- 笔记本尽量用厂商官网给的驱动，NVIDIA 官网的 Game Ready 不一定适合笔记本。
