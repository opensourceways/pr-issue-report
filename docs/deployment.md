# 部署与运维

## 部署形态

项目以 **Jenkins 定时 job** 方式运行，每个社区一个独立 job，互不影响。也支持 Docker（见文末），但当前生产环境用的是 Jenkins。

## Jenkins job 清单

Jenkins 实例：<https://ci.openeuler.openatom.cn>，现有 job：
<https://ci.openeuler.openatom.cn/job/Infra/job/pr-statistics-report/job/pr-statistics-community/>
（需要相应权限；调度 cron、凭据注入方式等以该 job 配置页为准，新人先找管理员开权限，再对照本文档查看。）

| Job | 执行脚本 | 社区 / 运行目录 | 调度 |
|---|---|---|---|
| pr-statistics-community（现有，openEuler） | `jenkins_job_openeuler.sh` | openeuler / `openeuler/` | 见 job 配置页 |
| BoostKit 周报（待新建） | `jenkins_job_boostkit.sh` | boostkit / `boostkit/` | 建议与 openEuler 错开 |
| BoostKit 资料汇总（待新建） | `jenkins_job_boostkit_docs.sh` | boostkit / `boostkit-docs/` | 建议与上面两个错开 |
| BoostKit QA 社区汇总（待新建） | `jenkins_job_boostkit_qa.sh` | boostkit / `boostkit-qa/` | 建议与上面三个错开 |

## job 脚本在做什么

四个脚本结构完全一致，周报脚本仅 `COMMUNITY` 取值不同；资料汇总脚本额外固定 `WORKDIR=boostkit-docs`（对应 `docs_report.workdir`），QA 汇总脚本固定 `WORKDIR=boostkit-qa`（对应 `qa_report.workdir`），运行目录相互隔离，可并行：

1. **代码自更新**：job 工作区内 `git init/fetch/reset --hard` 到本项目（`https://github.com/opensourceways/pr-issue-report.git`）的 `lei_dev` 分支（脚本顶部 `REPO_URL`/`BRANCH` 两个变量控制）。因此 Jenkins job 的构建步骤里**直接粘贴脚本全文**即可，不需要预先配置 SCM。注意 Jenkins 节点需能访问 github.com。
2. **Python 环境**:`source python3.11.env.sh`，在节点上建 `.venv`（python3.11 + requirements.txt）。依赖节点预装 python3.11；PyPI 走清华镜像（节点直连 PyPI 不通）。
3. **运行统计**：周报依次跑 `python3 pr_statistics.py` 和 `python3 issue_statistics.py`；资料汇总只跑 `python3 docs_statistics.py`（一次运行发两封邮件）；QA 汇总只跑 `python3 qa_statistics.py`（一次运行发两封邮件）。
4. **DRY_RUN 时**：清理并重新生成运行目录下的 `test_output/`，打包为 `test_output.tar.gz` 供构建产物归档。

## Jenkins 上需要配置什么

### 环境变量 / 凭据

| 名称 | 配置方式 | 说明 |
|---|---|---|
| `email_username` / `email_password` | 凭据注入（方式参照现有 job 配置页） | SMTP 认证 |
| `smtp_host` / `smtp_port` | 环境变量 | SMTP 服务器，465 走 SSL，其他端口走 STARTTLS |
| `email_sender` | 环境变量 | 发件人地址 |
| `email_reply_to` | 环境变量 | 退订回复邮箱，默认 `huanglei227@h-partners.com` |
| `GITCODE_TOKEN` | 凭据注入（Secret text，已配置在 job 中，参照配置页） | BoostKit 周报、资料汇总与 QA 汇总 job 都需要；GitCode 个人访问令牌 |
| `DRY_RUN` / `test_reviever_email` / `TEST_USER` | 构建参数（可选） | 验证模式，见下节 |
| `QA_CLOSURE_TREND` | QA job 的 Boolean 构建参数（默认不勾） | 不勾 = 按周三自动（周三带趋势、周五只发常规提醒）；勾选 = 本次运行强制生成趋势区，用于非周三提前预览 |

> 注意：openEuler 的存量 job 执行命令要从旧的 `jenkins_job.sh` 改为 `jenkins_job_openeuler.sh`（脚本已改名）。

### 新建一个社区 job 的步骤（以 BoostKit 为例）

1. 复制现有 openEuler job，或新建自由风格 job。
2. 构建步骤粘贴 `jenkins_job_boostkit.sh` 全文。
3. 配置 SMTP 相关环境变量（同上表）。
4. 用 "Secret text" 凭据绑定注入 `GITCODE_TOKEN`。
5. 配置定时调度（Build periodically）。QA 汇总 job 用 `H 8 * * 3,5`：周三、周五各一次——**周三**的邮件带闭环趋势统计，**周五**只发常规的 PR/Issue 提醒（无趋势区、无 SIG 汇总行）。
6. QA 汇总 job 再加一个 **Boolean 参数** `QA_CLOSURE_TREND`（默认不勾）：平时不用管，不勾选时按周三/周五规则；想提前看效果时勾选后手动构建，本次就会生成带趋势的邮件。注意**不要**给它设默认 true，否则周五也会带统计。
7. 按下节流程验证后再放开真实发送。

## 上线验证流程（新社区/大改动必走）

```
第 1 步：DRY_RUN=true 构建一次
         → 归档 test_output.tar.gz，人工抽查 HTML：
           SIG 分组是否正确、仓库/链接能否点开、状态标注是否合理

第 2 步：test_reviever_email=<你的邮箱> 构建一次
         → 真实走 SMTP，但全部重定向给你，最多 3+3 封
           （资料/QA 汇总 job 为 2 封：PR 汇总 + Issue 汇总）
         → 检查邮件客户端渲染效果

第 3 步：去掉测试参数，正式跑
         → 次日抽查 statistics.log 确认无异常
```

单用户排查：`TEST_USER=<gitcode_id> DRY_RUN=true`，只看某一个人的报表。

### 非周三提前看闭环趋势

QA 汇总的趋势区默认只在周三构建生成。想提前看效果，不需要等到周三：

1. 勾选参数 `QA_CLOSURE_TREND`；
2. 先用 `DRY_RUN=true` 构建 → 从 `test_output.tar.gz` 的 `qa_pr_all.html` / `qa_issue_all.html` 看渲染效果；
3. 需要真实邮件时再设 `test_reviever_email=<你的邮箱>` 构建，两封邮件都会带上趋势区。

趋势窗口固定为「上上周三~上周三、上周三~本周三」的对比，无论哪一天手动触发，统计口径都不变。

## 日志与产物

| 位置 | 内容 |
|---|---|
| `<workdir>/statistics.log` | 运行日志（按天滚动，保留 3 份），Jenkins 工作区内。周报在 `<community>/`，资料汇总在 `docs_report.workdir`（`boostkit-docs/`），QA 汇总在 `qa_report.workdir`（`boostkit-qa/`） |
| `<workdir>/email_mapping.yaml` | 当次运行解析出的 gitcode_id → 邮箱映射 |
| `<workdir>/data/` | 中间产物 CSV/XLSX/HTML（每次运行重建） |
| `<workdir>/test_output/` | DRY_RUN 的邮件 HTML |

## 常见问题

- **日志里大量 `Skip pulls boostkit/xxx: HTTP 403`**：正常。约 49 个私有仓库当前 token 不可见，已跳过。要覆盖需给 token 账号加仓库成员权限。
- **BoostKit 报表没有"PR处理率"行**：正常。dsapi.osinfra.cn 不支持 boostkit，配置为 `processed_rate: none`。
- **sig-FlagOS 等 SIG 的 src-openeuler-sig 仓库不出现在报表里**：报表侧已适配，`communities.yaml` 的 openEuler `orgs` 包含 `src-openeuler-sig`，目录解析会带上这些仓库。报表只展示数据接口返回的条目，ipb / Quick-Issue 目前还没有这些仓库的 PR / Issue 数据，所以暂时没有内容；等数据接入后无需再改报表脚本。
- **某 SIG 整组缺失**：先看该 SIG 的 `sig-info.yaml` 是否存在且格式正确（BoostKit 以它为仓库清单来源，`repo_source: sig_info`）。
- **某人收不到邮件**：按序排查——① 其 gitcode_id 是否在 `<community>/email_mapping.yaml` 中且邮箱非空；② `email_controls.yaml` 是否配置了退订；③ 日志中是否有 `does not match any email address` 警告（说明 sig-info.yaml 里没填邮箱）。
- **GitCode API 报错/限流**：确认 `GITCODE_TOKEN` 有效；实测全量 320 次调用约 2 分钟，无 429。资料汇总与 QA 汇总 job 会各自再跑一轮全量抓取，所以 BoostKit 的三个 job 建议错开调度，避免同时打 API。
- **QA 汇总运行变慢**：正常。周三开启 `qa_report.closure_trend` 时会额外对每个仓库拉一轮 `state=all&since=<上上周三>`（PR、Issue 各一次），调用量约翻倍，实测从约 2 分钟增至 4~5 分钟；周五不发趋势，不会多这轮调用。
- **资料汇总收不到邮件**：按序排查——① `communities.yaml` 的 `docs_report.receivers` 是否配了名单（默认是空列表，此时日志里会有 `No docs_report receiver could be resolved`）；② 收件人写的是 gitcode_id 时，该 id 是否在 `docs_report.workdir` 下的 `email_mapping.yaml` 里且邮箱非空（不是 SIG 成员就查不到，此时直接在配置里写邮箱）；③ `email_controls.yaml` 是否退订了 `docs_pr` / `docs_issue`；④ 本期确实没有资料相关条目时不会发空邮件，日志里会有 `No rows for docs_pr, skip docs_pr email`。
- **资料汇总里出现了没改文档的 PR**：先看它的标签是否在 `docs_report.pr_labels` 里，再回查该 PR 的改动文件是否匹配 `docs` / `README.md` / `README_en.md`（标签由 robot 按改动路径自动打，路径表和仓库覆盖范围在 robot 配置里维护，不在本仓库）。**不要把 `docs-ci-pipeline-*` 加进 `pr_labels`**：它是仓库级 CI 状态标签，配了资料流水线的仓库里所有 PR 都会带。
- **QA 社区汇总收不到邮件**：按序排查——① `qa_report.receivers_sig` 指向的 `sig/<SIG>/sig-info.yaml` 是否存在于运行目录的 `community/` 下（克隆失败或 SIG 改名都会导致取不到人，日志有 `sig-info.yaml of sig ... not found`）；② 该 SIG 成员是否都填了 `email`（缺邮箱的人会被跳过，日志有 `has no email`）；③ `email_controls.yaml` 是否退订了 `qa_pr` / `qa_issue`（键是 sig-info 里的 gitcode_id）；④ 社区当期没有待处理条目时不会发空邮件。成员变动（新增/移除 maintainer、换邮箱）**无需改配置**，下一次运行自动生效。**注意**：当前 QA maintainer 使用 163 个人邮箱，未认证 SMTP 发出的邮件容易被判为垃圾邮件，需提醒收件人加白名单或改用企业邮箱。
- **QA 汇总里同一 PR 出现两次**：不应发生。`qa_statistics.py` 会按 PR/Issue 链接去重（BoostKit 的 `CubeSandbox`、`MicroservicesBench` 同时登记在两个 SIG）；若仍重复，检查 `dedupe_rows()` 是否被绕过。
- **邮件已发出但构建判定为 FAILURE**：多半是后置步骤 `Archive the artifacts` 找不到 `test_output.tar.gz`。该包只在 `DRY_RUN=true` 时生成，普通构建没有产物，Jenkins 默认会因此把构建标红。在 job 的「Archive the artifacts」→ 高级里勾选 **Do not fail the build if archiving returns nothing** 即可；脚本也会在每次构建开始时删除上一次遗留的 `test_output.tar.gz`，避免普通构建把旧的测试 HTML 当成本次产物归档。
- **退订请求处理**：流程由代码决定——每封邮件底部带退订说明，注明退订类型后发送至 `email_reply_to`（默认 `huanglei227@h-partners.com`，邮件中渲染为 `mailto:` 链接）；直接回复本邮件收不到，说明里已不再提供该方式。管理员收到退订邮件后，编辑**仓库根目录**的 `email_controls.yaml`（语法见 README，可精确到 PR/Issue × Maintainer/Committer）。注意必须**提交到 `lei_dev` 分支**才生效：job 每次构建都会 `git reset --hard` 到该分支，工作区里的本地修改会被覆盖。改动随下一次定时构建生效。控制文件路径基于代码所在位置解析（`common.py` 同级），与运行时的社区子目录无关，也可用 `EMAIL_CONTROLS_PATH` 覆盖。

## Docker 部署（备选）

```bash
docker build -t pr-statistics .
docker run -e COMMUNITY=boostkit -e GITCODE_TOKEN=... \
           -e email_username=... -e email_password=... \
           -e smtp_host=... -e smtp_port=... -e email_sender=... \
           pr-statistics
```

注意：镜像 ENTRYPOINT 只跑 `pr_statistics.py`，Issue 统计需另行执行 `python3 issue_statistics.py`，资料汇总需另行执行 `python3 docs_statistics.py`，QA 汇总需另行执行 `python3 qa_statistics.py`（均需带 `COMMUNITY=boostkit` / `GITCODE_TOKEN`）；容器每次运行是全新环境，无日志/产物持久化（如需挂载卷）。
