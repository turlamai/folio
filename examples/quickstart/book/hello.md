# 从一个 Racket 程序开始

Racket 的设计让你可以用同一种语言写程序、表达数据，甚至定义一套适合问题的新语言。先把下面的程序保存到 `hello.rkt`，再用 `racket hello.rkt` 运行。

## 写下第一个表达式

```racket
#lang racket

(define (greet name)
  (string-append "你好，" name "！"))

(greet "Folio")
```

`define` 给一个值或函数取名。例子中的 `greet` 接受一个名字，返回完整的问候语。复制代码后，试着换一个名字再运行。

## 阅读代码输出

运行结果应当是一个字符串。代码区保留源文件中的缩进和换行，因此从书页复制的例子可以直接交给 Racket。

例如，将参数改成 `"Ada"` 后，你会看到 `"你好，Ada！"`。要返回代码所在位置，打开全书搜索并输入 `string-append`。

## 接下来

去[下一章](../publishing/)看看同一份 Markdown 如何生成带目录和定位链接的章节。
