# Aurora · 刘看山与团云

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

网页和桌宠共用自由聊天接口。给 Demo 服务设置服务端环境变量 `DEEPSEEK_API_KEY` 后，自由聊天直连 DeepSeek Flash。也可使用上面的同机模型。模型参考近期对话，按 PYD 5C 回应感受、支持与下一步。拟好下一步后，可以把原话记进卡片。遇到回应失败时，输入框保留文字，可再次发送。启用 DeepSeek 时，当前消息、近期对话和用户带入的故事背景会发送至 DeepSeek。网页对话记录在当前页面内存中，刷新即清除。

聊天与互动都能问「今天吃什么」和「今天穿什么」。吃饭卡随机给三项。穿搭卡读取香港当前体感温度和今天降雨概率，提供一款三层叠穿和两款其它搭配，并支持换一组。天气数据来自 [Open-Meteo](https://open-meteo.com/en/docs)。

用参赛账号在 [知乎数据开放平台](https://developer.zhihu.com/) 的个人中心新建 Access Secret，并配置服务端环境变量 `ZHIHU_ACCESS_SECRET`。「你选的下一步」用预设主题检索相关问答，最多显示三条的标题、作者、摘要和原文链接。每次实际检索前查询该账号的知乎搜索免费额度。额度用完、无法确认或搜索暂不可用时，卡片仍可打开知乎搜索。

## Mac 桌宠

互动页可以点当前伙伴、喂食、玩耍、打盹和叫醒。看山会吃小鱼干和玩球，团云会喝露珠和抛云团。「桌宠」入口用于在 Mac 上打开桌宠。本地网页与桌宠共享一份当前会话的宠物状态。

在 macOS 13 或更新版本用 Swift 工具链构建桌宠。

```sh
/bin/sh desktop/build.sh
```

生成的 `desktop/build/Aurora Buddy.app` 可直接打开。本地 Demo 运行后，桌宠页也会显示「打开 Mac 桌宠」。拖动伙伴可以改位置，右键可以在学习模式、陪伴模式和聊天模式之间切换，或选择「打开网页版」。桌面聊天在伙伴嘴边显示输入条，收到回复才弹出气泡。发送时伙伴会拿出电脑。对话复用本地 Demo 的接口，草稿与对话保存在桌宠进程内存中。实现参考了 [DesktopPetMac](https://github.com/iappyx/DesktopPetMac) 和 [DeskPet](https://github.com/ikentrock/deskpet) 的透明悬浮窗思路。刘看山图像来自 [知乎 S3 官方素材包](https://zhstatic.zhihu.com/skill/application/beb7-261112/kanshan_material.zip)。

## 参赛提交

- **12 月 4 日 23:59 前**完成报名。单人参赛也需建队。
- 表单中的「参赛想法链接」为必填项。从「去发布想法」发出 Aurora 的项目介绍，保留预填话题「知乎黑客松 2026」，同步到「黑客松脑洞补给站」圈子，再复制该条想法的链接回填。
- **12 月 5 日 10:00 至 12 月 7 日 10:00**开放作品提交。计划于 **12 月 6 日晚上**提交。以上为香港时间。
- 在提交窗口内，用赛事支持的托管环境部署 `demo/`，启动命令为 `node server.mjs`。托管容器可设 `HOST=0.0.0.0` 和平台分配的 `PORT`。自由聊天可在托管环境的密钥设置里提供 `DEEPSEEK_API_KEY`，也可启动同机模型并让 `AURORA_MODEL_BASE_URL` 指向回环地址。用无痕窗口从公网试聊至少两轮，确认下一步卡片和示例入口，再填入体验链接。
- 必交材料为公网可运行体验链接和 [产品说明计划书](product-plan.pdf)。[计划书 HTML 源稿](product-plan.html) 可在浏览器打开并另存为 PDF。

[赛事官网](https://hackathon-s3.event.zhihu.com/) · [报名入口](https://www.zhihu.com/hackathon/register?activity_code=zhihu_hackathon_2026_p3) · [队伍与作品入口](https://www.zhihu.com/hackathon?activity_code=zhihu_hackathon_2026_p3)

本地验证与托管只需 `demo/`。该目录包含自写虚构台词、页面和独立服务。PYD 5C 的理论来源见计划书。模型模式可使用 [Qwen 官方模型](https://huggingface.co/Qwen/Qwen3-4B-Instruct-2507)、[Unsloth GGUF 权重](https://huggingface.co/unsloth/Qwen3-4B-Instruct-2507-GGUF) 和 [llama.cpp](https://github.com/ggml-org/llama.cpp)。开发过程中使用了 Codex 辅助实现与本地验证。
