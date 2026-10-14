# Mosaic · Playful Cutout / V5

在 64 秒真实产品 tour 上改用纸片拼贴风格，保留操作叙事，让对象裁片、纸边展开、弹性镜头和分词排版共同构成运动。

- 成片：`out/Mosaic-Playful-Cutout-Tour.mp4`
- 无声版：`out/mosaic-playful-silent.mp4`
- 预览与 V4 对照：`node server.mjs 4185` → http://127.0.0.1:4185/
- 风格：`docs/style.md`；分镜：`docs/shotlist.md`；检查：`docs/review.md`
- 源片入出点：`media-manifest.json`。本版与 V4 使用相同真实素材及操作时间。

使用 Motion Studio 的确定性弹簧函数与异步 `window.seek(t)`，Playwright 渲染，FFmpeg 导出。源片为 30 fps；输出 60 fps 用于镜头与编辑图形。纸张、强调及阴影为后期视觉设计，不属于产品 UI。配乐由脚本合成，无旁白。

## 重渲染

需要 Node、Playwright Chromium、FFmpeg。本机 node_modules 链接到 V4 的安装；移到其他机器时运行 npm install 和 npx playwright install chromium。FFmpeg 使用 /opt/homebrew/bin/ffmpeg。

```sh
node qa.mjs
node render.mjs --start 0 --dur 32 --out out/part-1.mp4
node render.mjs --start 32 --dur 32 --out out/part-2.mp4
node score.mjs
node finish.mjs --parts
```

此前的成片、源录屏与 Mosaic 产品代码未修改。
