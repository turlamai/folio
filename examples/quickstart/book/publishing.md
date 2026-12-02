# 从 Markdown 到书页

Folio 使用 Pollen 渲染手稿。每一章有一个独立地址，目录和搜索使用同一份章节索引。

## 构建站点

```sh
raco folio --manifest examples/quickstart/folio.rktd build
```

这个示例可以从仓库根目录运行。成品写入 `dist/`，既可以在本地静态预览，也可以部署到 GitHub Pages。

## 验证后发布

验证会检查章节、源文本、搜索段落、图片和站内链接。先在浏览器中打开目录，试用浅色、深色和不同字号，再发布生成的静态站点。

[返回第一章](../hello/)
