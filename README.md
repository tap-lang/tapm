# tapm

[tap](https://github.com/) 的依赖管理器，用 tap 自己写。

## 它做什么

- `tapm new <名字>` —— 按模板生成一个新项目的骨架
- `tapm install` —— 读项目根目录的 `tap.toml`，把依赖接进 `packages/`，并写一份
  `tap.lock.toml`
- `tapm build` / `tapm run` / `tapm check` —— 读 `tap.toml` 拿入口和包名、把依赖包
  映射成模块搜索根，再调用 tap 的文件模式编译/运行/检查（编译器本身不读清单）

项目布局约定：

```text
myapp/
├─ tap.toml          name / version / entry
├─ src/                  本包源码
└─ packages/             依赖（tapm install 生成，不进版本控制）
```

`tap.toml`：

```toml
[package]
name = "myapp"
version = "0.1.0"
entry = "src/main.tp"

[dependencies]
bar = { path = "../bar" }
foo = { git = "https://github.com/example/foo.git", rev = "v1.0.0" }

# 可选：链接外部库，按书写顺序转成 -l / -L 传给编译器。
[build]
libraries = ["LLVM-23", "tapc_shim"]
library_dirs = ["D:/dev/msys64/ucrt64/bin", "tools/shim"]
```

`[build]` 的 `libraries` / `library_dirs` 是字符串数组，`build` / `run` 会依次追加
`-l<名字>` / `-L<目录>`；库名要写在入口之后才能正确解析符号。不写这一段的包不受影响。

`tapm install` 会把 `packages/bar` 做成指向 `../bar` 的**符号链接**（相对链接，
本地改动实时生效），并把 Git 依赖 clone 到 `packages/foo`。`rev` 可省略；省略时使用
远端默认分支的最新 commit。之后 `tapm build` / `tapm run` / `tapm check` 会把
`packages/<name>/src` 作为 `TAP_MODULE_PATH` 的 `name=path` 别名传给编译器，源码里就能
通过 `import bar.lib` / `import foo.lib` 找到它们。安装 Git 依赖要求 `git` 在 `PATH` 中。

安装时会显示每个依赖的名字和当前阶段，例如：

```text
安装 git 依赖 foo: clone https://github.com/example/foo.git
安装 git 依赖 foo: checkout v1.0.0
已安装 git 依赖 foo (0123456789abcdef...)
安装 path 依赖 bar: link ../../bar
已安装 path 依赖 bar
已安装依赖
```

`git clone` / `git fetch` 使用继承的标准流并启用 Git 的 `--progress`，对象计数、压缩和接收
百分比会由 Git 直接实时刷新到终端，不会等命令结束后才一次性显示。

## 怎么用

需要 tap 编译器在 `PATH` 里（或用完整路径）。

```bash
tap run <tapm 仓库路径>/src/main.tp -- new demo    # 新建项目 demo/
cd demo
tap run <tapm 仓库路径>/src/main.tp -- install      # 装依赖（在项目根目录）
tap run <tapm 仓库路径>/src/main.tp -- build        # 编译，产物在 build/demo
tap run <tapm 仓库路径>/src/main.tp -- run          # 编译并运行
tap run <tapm 仓库路径>/src/main.tp -- check        # 只做编译期检查
tap run <tapm 仓库路径>/src/main.tp -- list         # 列出已接上的依赖
tap run <tapm 仓库路径>/src/main.tp -- help
```

发布后会编译成 `tapm` 二进制，装到 `PATH` 里直接 `tapm new demo` 即可。

## tapm new

`tapm new demo` 在当前目录下建 `demo/`，内容取自 tap 仓库的 `hello` 包：

```text
demo/
├─ tap.toml          name = "demo", entry = "src/main.tp"
├─ .gitignore            build/ 和 packages/
├─ README.md
└─ src/main.tp
```

接着就能直接构建：

```bash
cd demo
tapm build && ./build/demo     # 或 tapm run
```

`new` 只由 tapm 提供（`tap new` 转发已移除）。构建走 `tapm build` / `tapm run`；
tap 编译器只接受显式源文件，不读清单，也不转发包管理命令。

两条约束：

- **目标目录已存在就报错，绝不覆盖。** 宁可失败也不要冲掉别人的东西。
- 项目名里不能有路径分隔符（`/`、`\`）或引号——前者会把文件写到目标目录之外，
  后者会破坏生成的 `tap.toml`。

**不做 `git init`**：`new` 只操作文件系统，不调用外部命令。

## tapm 自己也是一个 tap 包

它遵守自己推行的那套约定：

```text
tapm/
├─ tap.toml          name = "tapm", entry = "src/main.tp"
├─ src/                  main.tp / toml.tp / package.tp / install.tp / new.tp / build.tp / root.tp / test.tp
└─ packages/             依赖（tapm install 生成，不进版本控制）
```

所以在 tapm 自己的目录里可以直接用包命令（会读同目录的 `tap.toml`）：

```bash
cd <tapm 仓库路径>
tapm run -- help               # 编译并运行当前包，`--` 后的参数传给程序
tapm build                     # 产物在 build/tapm（Windows 上是 build/tapm.exe）
tapm check                     # 只检查，不产出
```

因为它是个包，别人安装后也能把 `tapm` 作为依赖导入它的模块（tapm 会把依赖的 `src/` 作为模块根）。

## 源码

| 文件 | 内容 |
|---|---|
| `src/main.tp` | 命令分派 |
| `src/toml.tp` | TOML 子集解析（扁平点分键表示，绕开 tap 没有 map） |
| `src/package.tp` | 清单加载、路径拼接 |
| `src/install.tp` | path/Git 依赖展开（平铺去重）+ 安装 + 锁文件 |
| `src/new.tp` | `tapm new`：内嵌的 hello 模板 + 脚手架 |
| `src/build.tp` | `tapm build` / `run` / `check`：读清单、调 tap 文件模式 |
| `src/root.tp` | 从当前目录向上找 `tap.toml` 确定包根 |
| `src/test.tp` | `tapm test` 运行器 |

## 设计要点

- **依赖平铺**，不嵌套。tap 没有 ABI、没有 `dyn`，同一个包不需要多版本共存，
  所以平铺是安全的。
- **`packages/<名字>` 的目录名必须等于清单里的 `name`**。编译器不读任何清单文件；
  tapm 按这个目录名把 `packages/<名字>/src` 拼成 `TAP_MODULE_PATH` 的 `名字=path` 别名
  交给编译器，`import 名字.模块` 就解析到对应的 `src/模块.tp`。
- **符号链接优先**（本地改动实时生效）。Windows 上创建符号链接需要管理员权限或
  开启开发者模式；建不出来时退回复制目录树，`install` 会打印一行提示 —— 复制出来的是
  快照，改动上游不会自动反映。

## 测试

```sh
tapm test                        # 全部
TEST_FILTER=new tapm test        # 只跑名字含 new 的用例
TAPM=/path/to/tapm tapm test     # 指定要测的二进制
```

**在包根或任意子目录都能跑**：`install` / `list` / `build` / `run` / `check` / `test`
会从当前目录向上找 `tap.toml` 来确定包根（和 cargo 一样），所以 `cd src && tapm test` 也行。

**运行器和用例都是 tap 写的**：

- `src/test.tp` —— 扫描 `tests/*.tp`（跳过断言库 `lib.tp`）、给每个用例建独立临时目录、
  用 `tap run` 起进程执行、统计、报告；
- `tests/lib.tp` —— 断言库：`Case` + `expect_*`，链式返回、失败累加（一条用例里的
  多个断言都会跑到，不会第一个失败就停）；
- `tests/*.tp` —— 除 `lib.tp` 外，每个文件都是一个 tap 测试程序，`main` 返回 0 表示通过。

```tap
fn main(): i32 {
    let c: Case = lib.case();
    let args: Vec<String> = vec.new<String>();
    args = args.push("new");
    args = args.push("demo");
    c = lib.run(c, env.var("TAPM"), args, ".");
    c = lib.expect_exit(c, 0);
    c = lib.expect_file(c, "demo/tap.toml");
    return lib.finish(c);
}
```

**为什么每个用例起独立进程**：用例会 `new` 出目录、改文件系统，进程隔离是最省事的
隔离方式；`TAP_MODULE_PATH` 同时包含 `tests/` 和包的 `src/`：`import lib` 能找到断言库，
用例也能直接导入被测包的源码模块，不需要额外软链接。调用者已有的模块搜索根会保留在末尾。

**为什么不用 tap 自己的 `run-tests.sh`**：那套只比对 stdout/stderr/exit（用例内嵌期望），
而 tapm 的命令会改文件系统——覆盖检查、生成物完整性、manifest 内容都得看文件。

**子进程输出怎么拿**：用标准库 `std.process`（`fork` + `poll`，Windows 上是
`CreateProcessW` + 管道），stdout/stderr 直接拿到，不再重定向到
`out.txt`。tapm 没有外部依赖了，`packages/` 为空。
临时目录在系统临时目录下（POSIX 是 `/tmp/tapm-test`，Windows 是 `%TEMP%/tapm-test`），跑完即删。

## 文档

- [docs/design.md](docs/design.md) —— 完整的包管理设计规范：目录布局、清单格式、
  锁文件、分阶段计划、**设计决定记录（含被否方案和理由）**、已知限制、还没做的事。

tap 编译器只负责模块解析和单文件编译，不读清单；模块搜索顺序、别名规则记在 tap 仓库的
`docs/module.md`。

## 状态

本地 path 依赖和 Git URL 依赖可用，均支持传递依赖和平铺去重。Git 依赖支持可选的
`rev`（commit、tag 或 branch），锁文件记录实际检出的 commit。`install` / `list` /
`build` / `run` / `check` / `test` 会从当前目录向上找 `tap.toml` 确定包根；符号链接建不出来时已回退到复制
目录树。包构建由 `tapm build` / `tapm run` / `tapm check` 驱动，tap 编译器只做文件模式，
不读任何清单。子进程执行使用标准库 `std.process`，tapm 不再有外部依赖。

还没做：

- 锁文件的 `version` 字段写的是空串——依赖清单里的 `version` 还没读进来
- `add` / `remove` / `update` 命令
- 非 path / Git 依赖（注册表版本号）
- 锁文件目前只写不读，`install` 还没有按锁文件重建 `packages/`
