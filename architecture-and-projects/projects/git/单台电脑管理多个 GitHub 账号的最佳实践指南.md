# 单台电脑管理多个 GitHub 账号的最佳实践指南

在日常开发中，很多开发者会同时拥有两个或多个 GitHub 账号（例如：**个人日常账号** + **对外发布/工作账号**）。由于 GitHub 限制同一把 SSH 公钥不能绑定到多个账号，且 Git 提交记录会永久保留提交者的用户名和邮箱，如果管理不当，极易出现推送报错或意外泄露个人邮箱的问题。

本文档总结了一套兼顾**安全性**与**无感体验**的主流管理方案：**密钥集中存放，配置按目录隔离**。

---

## 一、 核心设计原则

### 1. 为什么不把 `.ssh` 直接放进工作目录？
虽然按工作目录做物理隔离非常直观，但不建议直接将 `.ssh` 密钥文件夹放入代码工作目录中，原因如下：
*   **SSH 不会自动识别**：系统的 SSH 客户端默认只读取用户主目录（`~/.ssh/`），放入工作目录的密钥无法被自动感知。
*   **私钥泄露风险**：代码工作目录经常执行 `git init`、打包或开启云盘（iCloud / OneDrive）同步，私钥极易被误传或同步到云端。
*   **文件权限损坏**：SSH 严格要求私钥权限为仅当前用户可读（如 `600`），云盘同步或跨目录移动常会破坏权限，导致连接报错。

### 2. 最优架构：密钥集中 + 配置下沉
*   **密钥集中管理**：所有账号的 SSH 私钥统一安全地存放在 `~/.ssh/` 目录下。
*   **配置按目录隔离**：利用 Git 原生的 `includeIf` 条件加载机制，在特定工作目录下放置专属的 `.gitconfig`，同时绑定该目录的**提交身份（用户名/邮箱）**与**专用 SSH 密钥**。

实现效果：**只要在对外工作目录里操作仓库，无需修改任何远程地址，Git 会自动切换到对外身份与密钥，彻底杜绝串号。**

---

## 二、 目录结构规划

假设你的两个账号分别是**个人账号（默认）**和**对外发布账号（Public）**，推荐的本地目录结构如下：

```text
~/
├── .ssh/
│   ├── id_ed25519              # 个人账号私钥（默认）
│   ├── id_ed25519.pub          # 个人账号公钥
│   ├── id_ed25519_public       # 对外账号私钥
│   ├── id_ed25519_public.pub   # 对外账号公钥
│   └── config                  # （可选）SSH 别名兜底配置
├── .gitconfig                  # 全局 Git 配置（默认个人身份 + 目录挂载规则）
└── projects/
    ├── personal/               # 个人项目目录（自动使用全局个人身份）
    │   └── my-private-app/
    └── public/                 # 对外发布工作目录
        ├── .gitconfig          # 对外目录专属配置（锁定对外身份与私钥）
        └── open-source-tool/   # 目录下所有仓库自动继承对外配置
```

---

## 三、 详细配置步骤

### 步骤一：为对外账号生成独立 SSH 密钥

打开终端，使用 `-f` 参数指定一个独立的文件名，避免覆盖原有的个人密钥：

```bash
ssh-keygen -t ed25519 -C "imjustfrank@proton.me" -f ~/.ssh/id_ed25519_public
```

一路回车即可生成。接着查看并复制新生成的**公钥**内容：

```bash
# macOS / Linux / Git Bash
cat ~/.ssh/id_ed25519_public.pub
```

登录你的**对外 GitHub 账号**，进入 **Settings → SSH and GPG keys → New SSH key**，粘贴公钥并保存。

---

### 步骤二：在对外工作目录创建专属配置

创建对外工作目录（如 `~/projects/public/`），并在该目录下新建一个 `.gitconfig` 文件：

```ini
# 文件路径：~/projects/public/.gitconfig

[user]
    name = frank
    email = imjustfrank@proton.me

[core]
    sshCommand = ssh -i ~/.ssh/id_ed25519_public -o IdentitiesOnly=yes
```

> **参数说明**：
> *   `-i ~/.ssh/id_ed25519_public`：强制指定该目录下所有 Git 网络操作使用对外私钥。
> *   `-o IdentitiesOnly=yes`：禁止 SSH 尝试系统缓存中的其他密钥（如个人密钥），防止认证串号。

---

### 步骤三：在全局配置中挂载目录规则

打开用户主目录下的全局 `~/.gitconfig` 文件，保留默认的个人身份，并在末尾添加 `includeIf` 规则：

```ini
# 文件路径：~/.gitconfig

[user]
    name = 你的个人用户名
    email = 你的个人邮箱

# 只要仓库位于 /Users/zmf/frank_project/ 目录下，自动加载专属配置覆盖全局设置
[includeIf "gitdir:/Users/zmf/frank_project/"]
    path = /Users/zmf/frank_project/.gitconfig
```

> **重要提醒**：
> 1. `gitdir:` 后面的路径**必须以斜杠 `/` 结尾**，否则不会匹配该目录下的子仓库。
> 2. **Windows 用户注意**：在 Windows 的 Git Bash 环境下，路径同样使用正斜杠 `/`（例如 `gitdir:D:/projects/public/`），或者使用 `gitdir/i:` 以忽略盘符和文件夹的大小写。

---

### 步骤四：（可选但推荐）配置 SSH 别名用于克隆私有仓库

Git 的 `includeIf "gitdir:..."` 规则**仅在已经包含 `.git` 文件夹的仓库目录内生效**。
*   如果你在 `~/projects/public/` 下克隆的是**公开仓库**，克隆本身无需鉴权，进入目录后 `push`/`pull` 会自动生效，不受影响。
*   如果你需要直接 `git clone` 对外账号下的**私有仓库**，因为克隆那一刻本地还没有 `.git` 目录，建议在 `~/.ssh/config` 中配一个别名作为兜底：

```sshconfig
# 文件路径：~/.ssh/config

# 对外账号专属别名（仅在 clone 对外私有仓库时使用）
Host github-pub
    HostName github.com
    User git
    IdentityFile ~/.ssh/id_ed25519_public
    IdentitiesOnly yes
```

克隆对外私有仓库时，只需将 `github.com` 替换为 `github-pub`：

```bash
cd ~/projects/public/
git clone git@github-pub:你的对外用户名/私有仓库名.git
```

克隆完成后进入该仓库，后续的提交与推送均会自动走目录专属配置。

---

## 四、 验证配置是否生效

进入 `~/projects/public/` 下的任意一个 Git 仓库目录，运行以下命令检查生效的配置：

```bash
# 1. 检查当前仓库生效的用户名和邮箱
git config user.name
git config user.email

# 2. 检查当前仓库生效的 SSH 命令
git config core.sshCommand
```

如果输出的内容与你填写的**对外账号信息**完全一致，说明目录隔离已经生效。你可以再进入个人项目目录执行同样的命令，确认其依然返回个人账号信息。

---

## 五、 日常使用与进阶建议

1. **新项目养成好习惯**：对外开源或发布的作品，统一在 `~/projects/public/` 下创建或克隆；个人项目放在其他目录，做到物理隔离。
2. **避免暴露真实邮箱**：如果希望对外发布的 Git 提交记录（Commit）中不暴露真实邮箱，可以在对外 GitHub 账号的 **Settings → Emails** 中勾选 **Keep my email addresses private**，并将 `~/projects/public/.gitconfig` 中的 `email` 替换为 GitHub 提供的 `@users.noreply.github.com` 隐私地址。
3. **跨设备迁移**：更换新电脑时，只需重新生成 SSH 密钥并绑定 GitHub，然后将 `~/.gitconfig` 和工作目录下的 `.gitconfig` 模板复制过去即可快速恢复环境。