# Aurora · 看山与团云

知乎黑客松 S3 · 湾区共创季，AI × 陪伴与交互。此目录是 Aurora 的独立参赛演示包。

## 本地启动

用 Node.js 22+，在本目录运行以下命令，再打开 [本地 Demo](http://127.0.0.1:4173/)。演示自带脚本模式，浏览器可离线完成主流程。

```sh
node demo/server.mjs
```

首页可进入聊天、互动或桌宠。右上角的「看山｜团云」会切换伙伴主题、招呼动作和对话口吻，选择保存在浏览器中。两位伙伴共用当前页面的对话记录，已发出的消息保留原说话人。接通聊天模型后，聊天页会显示输入框。「开始示例对话」可走一遍小组报告的故事，结束卡可展开查看用到的 PYD 方向，并显示预设知乎搜索词。本地无登录浏览器测试中，知乎搜索返回 HTTP 403，搜索词可在卡片中查看。

## 运行模型模式

参赛版的 Node 服务可调用提供 `POST /chat/completions` 的模型端点。端点位于本机时，推理也在本机完成。下面是本地 llama.cpp 的示例，模型权重和推理程序单独获取。

```sh
llama-server -hf unsloth/Qwen3-4B-Instruct-2507-GGUF:Q4_K_M \
  --alias qwen3-4b-instruct-2507 --host 127.0.0.1 --port 4182 --no-ui
```

在另一个终端启动 Demo。

```sh
AURORA_MODEL_BASE_URL=http://127.0.0.1:4182/v1 \
AURORA_MODEL=qwen3-4b-instruct-2507 node demo/server.mjs
```

有鉴权的模型服务通过服务端环境变量 `AURORA_MODEL_KEY` 提供密钥。示例路线中，浏览器提交情境选项编号，服务端据此组装虚构台词和当轮指引。页面逐轮标注模型生成或脚本回应。服务不可用或示例回应未通过检查时，示例路线自动使用脚本回应。当前会话在浏览器内存中，服务端仅缓存预设路径的模型回应。

网页和桌宠共用自由聊天接口。给 Demo 服务设置服务端环境变量 `DEEPSEEK_API_KEY` 后，自由聊天直连 DeepSeek Flash。也可使用上面的同机模型。模型参考近期对话，按 PYD 5C 回应感受、支持与下一步。网页可以编辑并确认一个下一步。带着校园故事继续聊时，会用故事结尾的文字作为可编辑草稿。遇到回应失败时，输入框保留文字，可再次发送。启用 DeepSeek 时，当前消息、近期对话和用户带入的故事背景会发送至 DeepSeek。登录知乎后，网页自由聊天从第一条消息开始自动保存。可以在「聊天记录」重新打开、改名或另开一段聊天。游客的消息和「下一步」卡片只留在当前页面。

聊天与互动都能问「今天吃什么」和「今天穿什么」。吃饭卡随机给三项。穿搭卡读取香港当前体感温度和今天降雨概率，提供一款三层叠穿和两款其它搭配，并支持换一组。天气数据来自 [Open-Meteo](https://open-meteo.com/en/docs)。

用参赛账号在 [知乎数据开放平台](https://developer.zhihu.com/) 的个人中心新建 Access Secret，并配置服务端环境变量 `ZHIHU_ACCESS_SECRET`。用户确认下一步后，可以主动按预设主题查阅知乎问答。每个问题取一条结果，最多显示三个不同问题的标题、作者、简短摘要和原文链接。每次实际检索前查询该账号的知乎搜索免费额度。额度用完、无法确认或搜索暂不可用时，卡片仍可打开知乎搜索。

参赛站右上角可发起知乎登录。后端通过 `ZHIHU_OAUTH_APP_ID`、`ZHIHU_OAUTH_APP_KEY` 和 `ZHIHU_OAUTH_REDIRECT_URI` 配置，回调地址须与赛事页面登记值完全一致。浏览器保留应用自己的会话 Cookie，用户公开昵称和头像用于账户菜单。会话保存在单个 Node 服务的内存中。登录回调必须携带此次请求的 `state`。运行 `node --test demo/zhihu-auth.test.mjs` 可验证回调和退出流程。

要启用网页聊天记录，在服务端设置 `AURORA_CHAT_HISTORY_DB` 为可写持久卷中的 SQLite 文件路径，并使用支持 `node:sqlite` 的 Node.js。该文件保存账号的聊天记录与桌宠连接，需限制访问权限。运行 `node --test demo/*.test.mjs` 可验证账号隔离、改名和重开后恢复。

## Mac 桌宠

互动页可以点当前伙伴、喂食、玩耍、打盹和叫醒。看山会吃小鱼干和玩球，团云会喝露珠和抛云团。「桌宠」入口用于在 Mac 上打开桌宠。本地网页与桌宠共享一份当前会话的宠物状态。

在 macOS 13 或更新版本用 Swift 工具链构建桌宠。

```sh
/bin/sh desktop/build.sh
```

参赛站的「桌宠」页提供 Mac 试用包，适用于 macOS 13 或更新版本。试用包连接参赛站使用天气与聊天服务，桌宠动作和搭配在本机运行。试用包暂未经过 Apple 公证。

打开最新版 Mac 桌宠后，可在参赛站「伙伴试衣间」选择伙伴、衣服和桌宠窗景，点击「同步到桌宠」。浏览器可能会询问是否打开 Aurora Buddy。校园场景用于试衣间预览。

在构建时设置 `AURORA_DESKTOP_HOSTED_PREVIEW=1` 可启用参赛站模式。`AURORA_DESKTOP_ARCH` 默认使用本机架构，可分别设为 `arm64` 和 `x86_64` 构建，再合并为通用二进制。服务端通过 `AURORA_DESKTOP_DOWNLOAD` 指定已打包的 ZIP 文件。

生成的 `desktop/build/Aurora Buddy.app` 可直接打开。本地 Demo 运行后，桌宠页也会显示「打开 Mac 桌宠」。拖动伙伴可以改位置，右键可以在学习模式、陪伴模式和聊天模式之间切换，或选择「打开网页版」。桌面聊天在伙伴嘴边显示输入条，收到回复才弹出气泡。发送时伙伴会拿出电脑。气泡菜单中的「连接知乎账号」会打开参赛站，输入桌宠显示的连接码后，新聊天会自动保存。网页和桌宠各自开启会话，并在网页的同一份列表里展示，桌宠会话带有「桌宠」标记。系统用首条消息生成标题，用户可在网页改名。桌宠的连接凭据保存在 macOS 钥匙串，有效期为 30 天，可在气泡菜单中断开。未连接时，气泡仍可通过本地 Demo 聊天。实现参考了 [DesktopPetMac](https://github.com/iappyx/DesktopPetMac) 和 [DeskPet](https://github.com/ikentrock/deskpet) 的透明悬浮窗思路。看山图像来自 [知乎 S3 官方素材包](https://zhstatic.zhihu.com/skill/application/beb7-261112/kanshan_material.zip)。

## Windows 桌宠

在 Windows 10 / 11 上用 Node.js 22+ 启动 Demo 服务：

```powershell
node demo/server.mjs
```

保持服务运行，双击 `desktop/windows/launch.cmd`。它通过 Windows PowerShell
和 WPF 打开桌宠，无需 npm。启动脚本的执行策略参数只对这次 PowerShell 进程生效。

默认在主屏幕右下角出现刘看山。左键拖动，右键可以切换到团云、喂食、玩耍、
打盹、叫醒、打开网页、展开聊天或退出。宠物动作和网页共用本地 Demo 的状态。
聊天沿用上文的模型配置。未启动 Demo 时仍可显示和拖动角色。

当前是本地启动版。团云使用静态姿势，Windows 端暂未移植 Mac 的学习模式和换装。
