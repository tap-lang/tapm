# 包管理设计

tap 包管理的规范。**状态：阶段 1 已实现，端到端可用。**

## 分工

| 命令 | 职责 | 用什么写 |
|---|---|---|
| `tap` | 纯编译器：单文件编译 + 模块解析（只认 `TAP_MODULE_PATH`，**不读任何清单**） | C |
| `tapm` | **包模式驱动 + 依赖管理 + 脚手架**（`new` / `build` / `run` / `check` / 填充 `packages/` / 维护锁文件） | tap |

**清单相关的活全部在 `tapm`**：读 `tap.toml` 拿 `entry` / `name`、把 `[modules]` 和
`packages/<依赖>/src` 翻译成 `TAP_MODULE_PATH` 的 `name=path` 条目，再以文件模式调 `tap`。
编译器不解析 TOML、不探测清单文件，只按环境变量里的搜索根解析模块。

**`tap` 不再转发任何包管理命令**：`tap new` 已删除（新建项目直接用 `tapm new`）；
`tap` 自己也没有包模式（`tap build` / 不带文件的 `tap run`、`tap check` 都会报错并提示用 tapm）。
两者完全解耦：tap 只编译显式源文件，清单、依赖、脚手架都在 tapm。

## 目录布局

```
myapp/
├─ tap.toml                 name = "myapp", entry = "src/main.tp"
├─ src/                         本包源码
│   ├─ main.tp
│   └─ util.tp
├─ packages/                    依赖（tapm 负责填充）
│   ├─ foo/
│   │   ├─ tap.toml         name = "foo"
│   │   └─ src/
│   │       ├─ lib.tp                import foo.lib
│   │       └─ internal/util.tp      import foo.internal.util
│   └─ bar/
│       ├─ tap.toml         name = "bar"
│       └─ src/
└─ build/                       构建产物
```

`packages/` 是**单层平铺**的：每个依赖直接是 `packages/` 下的一个目录，不嵌套。

里面的目录有两种来源：

- **远程依赖**：`tapm` 下载到 `packages/<name>/`
- **path 依赖**：`tapm` **符号链接** `packages/<name>` → 清单里写的路径

两种都是「按 `name` 命名目录」。tapm 把每个 `packages/<name>/src` 作为
`TAP_MODULE_PATH` 的 `name=<路径>` 别名交给编译器，编译器不需要知道区别。

### 哪些进版本控制

```gitignore
packages/
build/
```

**`packages/` 不进版本控制**——它是 `tapm install` 生成的。代价是换台机器必须重跑一次
`tapm install`，所以**锁文件必须提交**，否则没法复现。

## tap.toml

```toml
[package]
name = "myapp"
version = "0.1.0"
entry = "src/main.tp"          # 相对 tap.toml 所在目录

[modules]
test = "tests"                 # import test.lib  ->  tests/lib.tp
shared = "../shared"           # 相对包根，也可以写绝对路径

[dependencies]
bar = { path = "../bar" }      # 本地路径依赖
gitfoo = { git = "https://github.com/example/foo.git", rev = "v1.0.0" }
foo = "1.0.0"                  # 精确版本，来自注册表（阶段 3）

[build]                        # 可选：链接外部库
libraries = ["LLVM-23"]        # -> -lLLVM-23
library_dirs = ["D:/llvm/bin"] # -> -LD:/llvm/bin
```

- `entry` 只在 `tapm build` / `run` / `check` 编译**当前包**时使用（由 tapm 读取后传给 tap 文件模式）。
- `[build]` 的 `libraries` / `library_dirs` 是字符串数组，`build` / `run` 依次追加
  `-l<名字>` / `-L<目录>`，顺序即书写顺序；`check` 只做编译期检查，不追加。
- Git 依赖的 `rev` 可省略；支持 commit、tag 和 branch。省略时使用远端默认分支。
- 相对 Git URL 以声明依赖的包目录为基准；安装 Git 依赖要求 `git` 在 `PATH` 中。
- 依赖包自己的 `tap.toml` 里也可以写 `entry`，但作为依赖被导入时用不上。
- **`packages/<name>/` 的目录名必须等于依赖清单里的 `name`**。tapm 按这个目录名生成
  `TAP_MODULE_PATH` 别名，编译器只按别名根解析、不读清单。由 `tapm` 保证。

### [modules]：模块别名

键是模块名的**第一段**，值是目录。`tapm` 把它翻译成 `TAP_MODULE_PATH` 的
`name=path` 条目再交给编译器 —— **编译器不解析 TOML**，它只认环境变量。

```text
[modules] test = "tests"   =>   TAP_MODULE_PATH=...:test=<包根>/tests
import test.lib            =>   <包根>/tests/lib.tp
```

语义和 `TAP_MODULE_PATH` 的别名完全一致：只认首段、只剥第一段、**命中即独占**
（不回退到其他搜索根）。名称空间仍是模块名的最后一段，所以 `import test.lib`
之后调用写 `lib.case()`，不是 `test.lib.case()`。详见 tap 仓库
[`docs/module.md`](https://github.com/tap-lang/tap/blob/main/docs/module.md) 的「根目录别名」。

范围：`tapm test`、`tapm build`、`tapm run`、`tapm check` 都会自动带上清单里的别名、
`<包根>/src` 和 `packages/` 下依赖包的源码根。直接调 `tap <文件>` 不经过 tapm，需要自己设
`TAP_MODULE_PATH`。

## 锁文件：tap.lock.toml

格式参考 Cargo.lock，**由 `tapm` 生成，不要手工编辑**：

```toml
# 自动生成，请勿手工修改
version = 1

[[package]]
name = "myapp"
version = "0.1.0"
dependencies = ["bar", "foo"]

[[package]]
name = "bar"
version = "0.1.0"
source = "path+../bar"

[[package]]
name = "foo"
version = ""
source = "git+https://github.com/example/foo.git#0123456789abcdef"
```

要点：

- **必须提交进版本控制。** `packages/` 被 gitignore 了，锁文件是唯一的可复现来源。
- `tapm install` **按锁文件重建 `packages/`，不重新求解**；要重新求解走 `tapm update`。
- path 依赖记 `source = "path+../bar"`，不记 checksum。
- Git 依赖记 `source = "git+URL#commit"`，commit 是实际检出的完整提交号。

## 命令

### `tapm`

```text
tapm new <名字>        # 按模板生成一个新项目的骨架（当前目录下建 <名字>/）
tapm install            # 读 tap.toml，展开依赖，接进 packages/，写锁文件
tapm list               # 列出 packages/ 里已经接上的依赖
tapm build              # 读 tap.toml 编译当前包，产物在 build/<name>
tapm run [-- 参数...]   # 编译并运行当前包
tapm check              # 只做编译期检查，不产出
tapm test               # 跑 tests/ 下的用例
tapm help
```

**`new` 的模板**取自 tap 仓库的 `hello` 包，内容**内嵌在 `src/new.tp` 里**——
tapm 要编译成二进制装到 PATH，运行时不能依赖仓库布局，所以模板必须跟着二进制走。
改了 `hello` 记得同步那个文件。

生成 `tap.toml` / `.gitignore` / `README.md` / `src/main.tp` 四个文件。两条约束：

- **目标目录已存在就报错，绝不覆盖**
- 项目名不能含路径分隔符或引号（前者会写到目标目录之外，后者会破坏 TOML）

**不做 `git init`**：`new` 只生成文件，不调用外部命令。

还没做：`add` / `remove` / `update`。

### `tap`（纯编译器，详见 tap 仓库）

```text
tap main.tp -o out     # 文件模式：编译指定源文件
tap run main.tp        # 文件模式：编译并运行
tap check main.tp      # 文件模式：只检查
```

**`tap new` 已删除**：新建项目直接用 `tapm new`。

**tap 不再有包模式**，也不读 `tap.toml` / 任何清单文件；`tap build` 和不带文件的
`tap run` / `tap check` 会报错并提示改用 `tapm build` / `tapm run` / `tapm check`。
包构建由 tapm 以文件模式驱动：产物固定在 `build/<name>`（Windows 加 `.exe`），
`tapm run` 用 `tap run -o build/<name> <entry>`，跑完产物保留。

## 分阶段计划

**阶段 1：本地布局 + 解析规则** ✅ 已实现

1. ✅ 多目录 `TAP_MODULE_PATH` 与根目录别名（`name=path`）
2. ✅ `tapm` 读取 `entry` / `name` 并驱动 `build` / `run` / `check`
3. ✅ `tapm` 把 `[modules]` 和 `packages/<name>/src` 翻译成模块别名（编译器不读清单）
4. ✅ 已移除编译器侧的包边界探测与隐式 `packages/` 搜索根
5. ✅ `tapm`：读清单、展开 path 依赖、按 `name` 建 `packages/<name>/`（符号链接）

**阶段 2：版本与锁**

6. ⬜ 锁文件的 `version` / `source` 填全
7. ✅ git URL 依赖（可选 `rev`，锁文件记录解析后的 commit）

**阶段 3：注册表**

8. ⬜ 中心 registry + tarball + 内容哈希

**独立线（不阻塞阶段 1-2，但是第三方生态的前提）**

9. ⬜ tap 的 `pub` 类型作用域化 —— 见「已知限制」

## 阶段 1 验收标准

- `myapp/src/main.tp` 里 `import foo.lib`，`foo` 在 `packages/foo/`（含 `tap.toml` +
  `src/lib.tp`）→ `tapm build` / `tapm run` / `tapm check` 都通过
- `[dependencies] bar = { path = "../bar" }` → `tapm install` 处理后能 `import bar.x`
- tap 的现有回归全绿，`std/*` 不受影响

**实测已通过**（tap 侧 186/186，端到端清空重跑两遍）。

## 设计决定记录

留档是为了以后不再重新争论。

| 决定 | 选择 | 被否的方案和理由 |
|---|---|---|
| 依赖目录名 | `packages/` | `deps/`、`vendor/` |
| 源码位置 | `src/` 下，清单在外层 | 源码直接放包根——那样零编译器改动，但目录会乱 |
| import 名来源 | manifest 的 `name` | —— |
| 名字怎么映射到目录 | **甲**：`tapm` 按 `name` 建目录，编译器按目录名解析 | 乙：编译器扫所有 `tap.toml` 建名字表——等于给 C 编译器塞一个 TOML 解析器 |
| path 依赖 | 符号链接接进 `packages/<name>/` | 复制（本地改动不生效）；让 `tapm` 生成 roots 文件给编译器读（多一层耦合） |
| 包管理器用什么写 | tap | C（那就不用单独一个命令了）、shell（TOML 解析会很难受） |
| 包管理器名字 | `tapm` | `tpm`（`TPM` 是 Trusted Platform Module 的通用缩写，搜索可发现性差） |
| 版本约束 | 先只支持精确版本 | semver 范围——需要求解器，等有真实需求 |
| 构建产物名 | `tap.toml` 的 `name` | 入口文件基名 |
| 编译器读清单 | **不读**；由 tapm 读 `tap.toml` 并把所有路径翻成 `TAP_MODULE_PATH` | 编译器极简扫描 `entry` / 探测 `package.toml`——清单解析属于包管理器 |
| `packages/` 进版本控制吗 | **不进**（gitignore） | 提交——但那是生成物，会让 diff 变脏 |
| `TAP_STD_PATH` 支持多目录吗 | **不支持**，保持单目录 | 标准库天然只有一个根，多目录没意义；模块根才需要多目录 |
| 锁文件名 | `tap.lock.toml` | —— |
| 锁文件格式 | 参考 Cargo.lock（`[[package]]` 数组） | 自定义格式——没必要重新发明 |
| `tapm` 源码位置 | **独立仓库**，和 tap 同级（`tap-lang/tapm/`） | 放在 tap 仓库里——但它是独立演进的工具，和编译器没有运行时耦合 |
| 新项目的模板来源 | tap 仓库的 `hello` 包，**内容内嵌进二进制** | 运行时去读 `hello` 目录——tapm 装到 PATH 后不知道仓库在哪 |
| 目标目录已存在 | **报错，绝不覆盖** | 直接写进去——可能冲掉别人的文件 |
| `new` 要不要 `git init` | **不要** | 调用外部命令，破坏「tapm 只操作文件系统」的定位 |
| `tap new` 怎么实现 | **已删除**：`new` 只由 `tapm new` 提供，tap 不再转发包管理命令 | 编译器转发给 `tapm new`（曾短暂实施后移除，让 tap 只做纯编译器） |

**另外否掉的一个方案**：把编译器改名 `tapc`、包管理器叫 `tap`（对应 go / cargo 那套）。
技术上可行，但迁移成本约 35 处引用 / 13 个文件，而收益只是「主入口拿短名字」——
在 `tap` / `tapm` 的分工下没有这个必要。

## 已知限制

### ~~tap 的 `pub` 类型是全局裸名~~（已解决）

两个包各写 `pub struct Point` 曾经会报 `duplicate struct 'Point'`——**每个包都得给类型起
全局唯一名，第三方生态立不起来**。**这一条已经解决**：所有类型现在都改名成
`__tap_module_N.Name`，引用处按三级查找解析：

1. 本模块自己声明的类型（pub 与否都在这一级）
2. 裸名导入明确引入的类型（`import m.T;` / `import m.*;`）
3. 命名空间导入的模块里唯一导出这个名字的那个（`import std.vec as vec;` → 裸名 `Vec`）

第①②级是明确来源，第③级是兜底。实测三种形态：

| 形态 | 结果 |
|---|---|
| 两个包各写 `pub struct Point`，同时命名空间导入，靠 `let p = a.make();` 推断定类型 | ✅ 正常 |
| 一个包定义 `Point`，又依赖另一个也定义 `Point` 的包 | ✅ 正常（第①级压过第③级） |
| 同时导入两个都导出 `Point` 的模块，**又写出裸名** `Point` | 报歧义（正确，但见下） |

**还剩一条限制**：限定类型名（`a.Point`）还不支持，所以上面第三种情况只能靠改名绕过
（不写类型名、靠推断也可以）。见 tap 仓库的 `docs/TODO.md`。

**这条和目录布局无关**，`src/` 怎么放都好——它卡的是类型名解析。

### 精确版本冲突是硬冲突

`packages/` 是平铺的，同一个包只能放一个版本。`foo` 要 `bar 1.0.0`、`baz` 要 `bar 2.0.0`
→ **直接报错**。

理论上可以共存（tap 没有 ABI，全量源码展开），但那要改目录命名方案（`bar@1.0.0`），
先不做。

### 编译时间随依赖数线性涨

依赖是源码级全展开、泛型全量单态化的，每个包每个实例化都进 LLVM。
包多了要做增量编译或缓存 IR。

反过来这也是好处：**没有 ABI，所以不需要 semver 兼容矩阵**，只需要「能编译」。

### 符号链接在 Windows 上需要开发者模式

path 依赖靠符号链接接进 `packages/`，Windows 上创建符号链接需要管理员权限或开启开发者模式。
**建不出来时退回复制目录树**（`install.tp` 的 `copy_tree`），并打印一行提示：复制出来的是
快照，改动上游不会自动反映。复制时必须按「链接所在目录」的基准解析源路径（相对
`packages/`），否则会复制到包外面去。

机制本身已实测：通过符号链接目录导入正常，且两个符号链接指向同一目录时**只加载一次**
（`realpath` 去重生效，不会报重复定义）。

## 还没做

- 锁文件的 `version` 字段是空的——读依赖版本的代码会段错误，见 `src/install.tp` 的 TODO
- `add` / `remove` / `update` 命令
- 非 path 依赖（注册表版本号）
- `tapm` 需要从包根目录运行，不向上找（`tap build` 是向上找的，两者不一致）

## 实现时要同步更新的文档

- tap 仓库的 `docs/module.md`：路径查找顺序、包边界规则、`entry` 读取、包模式命令
- tap 仓库的 `docs/std.md` / `docs/runtime.md`：`tapm` 用到的目录遍历和符号链接 API
