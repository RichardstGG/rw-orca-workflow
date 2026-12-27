[English version](README-EN.md)

# rw-orca-workflow

**Version:** 0.7.0

這是 **Orca 版**：所有 agent 都由 Orca 啟動，每個 issue 在 Orca 側邊欄有自己的 workspace。
適合平常就用 Orca、想隨時點進去看每個 agent 的人。要注意 issue Claude 執行時不會詢問權限，見[agent 的限制](#agent-的限制)。

用 herdr core（`hc`）的人請改用 [rw-herdr-workflow](https://github.com/RichardstGG/rw-herdr-workflow)。兩個版本都來自原本的 rw-ai-workflow，**每個專案只能啟用其中一個**，原因和做法見[每個專案只啟用一個](#每個專案只啟用一個)。

## 功能

這是 Claude Code 的 plugin，讓三種 agent 分工處理 GitHub issue：

- **Claude** 規劃 issue、在本機（host）驗證、commit、push、開 draft PR。
- **Antigravity（agy）** 實作一般的 issue，**Codex** 實作比較難的，各自在獨立的 git worktree 裡工作。派工的 Claude 會為每個 issue 選實作者和模型；agy 連續失敗兩次時，會先問你要不要改派 Codex。
- **agy** 也負責 review 每個 PR 並留言：結論是 APPROVE 就把 PR 轉成 ready for review，否則維持 draft。
- 開啟自動 merge 後，通過所有條件的 PR 會自動 merge 並清理，其他的停下來等你。
- **Claude Sonnet** 和 **Claude Opus**（effort high）也能實作，但只在你指定或同意時使用。

專案的 git 歷史不會多出任何東西，工作資料都放在 repo 外面：

```
~/projects/<Repo>/                   # 主 checkout（放哪裡都可以）
~/worktree/<owner>__<repo>/issue-N/  # 每個 issue 一個 worktree，分支 ai/issue-N
~/automation/
├── projects/<owner>__<repo>/        # config.sh，以及可選的 verify.sh
├── task-state/<owner>__<repo>/      # issue-N.env：實作者、Orca 的 ID、worktree、PR；issue-N.reviewed、issue-N.verified
├── logs/<owner>__<repo>/issue-N/    # 任務檔、review.diff、review.md、verify.log、ci-failed.log
└── agy-hooks/                       # 控制 agy 能不能搜尋網路
```

`~/automation` 和 `~/worktree` 可以用環境變數 `RW_HOME`、`RW_WORKTREES` 改位置。
主 checkout 裡只會動到 git 不追蹤的 `.git/info/exclude` 和 `.claude/settings.local.json`。每個 worktree 另外有 `.codex/` 和 `.tmp/`，同樣不會進 git。

## 需求

- `git`、`gh`（已登入）、`python3`、`claude`、`codex`（已登入）
- Orca：正在執行，而且 `orca` CLI 在 PATH 上
- 可選：`agy`，review 和 agy 實作需要它

## 安裝

```
/plugin marketplace add RichardstGG/rw-orca-workflow
/plugin install rw-orca-workflow@rw-orca-workflow
```

裝好後重啟 Claude。原本裝過 rw-ai-workflow 或 herdr 版的人，請先看[從其他版本換過來](#從其他版本換過來)。

## 第一次設定：ai-setup

在專案的主 checkout 裡開 Claude，請它跑 **ai-setup**。它會：

- 檢查需要的工具，並建立 `~/automation/projects/<owner>__<repo>/config.sh`（已經有就不動）。
- 把權限規則加進 `.claude/settings.local.json`，只新增，不刪你自己的規則。
- 在 `~/.codex/config.toml` 信任這個專案，修改前會先備份。
- 在 Orca 登記這個專案，並讓側邊欄顯示 `issue-N` workspace。
- 找出專案的 verify 腳本，沒有就擬一份。
- 經你同意後，建立 `ai:*` label。

**每次更新 plugin 後都要重跑 ai-setup**，新的權限規則才會生效。改了 `RW_BASE` 也要重跑，保護規則才會跟著換到新的分支。

資料夾信任：

- Claude 在每個新資料夾會問一次要不要信任。先在 `~/worktree` 開一次 `claude` 並選信任，就涵蓋所有 worktree。
- agy 的信任不包含子資料夾，所以 `agy-launch.sh` 會把每個 issue 的 worktree 加進 `~/.gemini/antigravity-cli/settings.json` 的 `trustedWorkspaces`（只加 `~/worktree/<owner>__<repo>/issue-*`），`cleanup.sh` 再移除。

## 日常使用

### 開主對話

在 Orca 打開專案的 main workspace，在裡面開一個 Claude，這就是主對話。**平常只要在主對話說話**：提問和結果會自動送回來，想知道進度就問它。

想看各個 agent 在做什麼，可以從 Orca 側邊欄點進去（`<r>` 是 repo 名稱的小寫）：

| Workspace | 裡面有什麼 |
|---|---|
| 專案的 main workspace | 主對話，以及每個 issue 的 `<r> #N issue Claude`（聊天或終端機分頁） |
| `issue-N`（每個 issue 一個，連到 GitHub issue） | 終端機分頁 `<r> #N worker (agy)`（或 `codex`、`claude`、`claude-opus`）、`<r> #N verify`、`<r> #N reviewer (agy)` |

- 做完的聊天和分頁會留到清理時才關，隨時可以點進去看。只有同一個角色重新啟動時（重派、再 review 或再 verify），舊分頁才會被換掉。
- 只有一種情況需要你自己點進分頁：畫面停在只有你能回答的提示，例如信任資料夾或登入。主對話會告訴你是哪個 workspace 的哪個分頁。
- issue Claude 開成聊天還是終端機分頁，看 Orca 對 Claude 新分頁的 Chat | CLI 設定。流程都一樣，聊天比較好讀；想用聊天，就在 Orca 設定裡把 Claude 選成 Chat。
- 重開主對話後，新的主對話第一次傳訊息給舊 issue 時會接手。**請先接手再派新的 issue**，因為一個對話一次只收得到一批 issue（一個 Orca Run）的回報。
- 不要拿 Orca worker 的對話當主對話，否則 issue 的回報可能也會送到啟動它的那個對話。

### 常用說法

| 你說 | 會發生什麼 |
|---|---|
| `開跑 #N` | 依難度交給 agy 或 Codex，在 `~/worktree/<owner>__<repo>/issue-N` 實作；Claude 驗證、push `ai/issue-N`、開 draft PR，再由 agy review |
| `開跑 #N agy`、`開跑 #N codex`、`開跑 #N claude`（Sonnet）、`開跑 #N opus` 或 `claude work`（Opus） | 同上，但由你指定實作者。也可以指定模型，例如 `開跑 #N agy gemini-4-neon-xhigh` |
| `派工 #N #M` | 在主對話使用：每個 issue 開一個 issue Claude，各自用一行回報結果。預設是 Sonnet，要用 Opus 會先問你 |
| `PR #X 有 comment` | Claude 把你的 review 意見整理成修正清單，交給同一個實作者修改 |

### 哪些事會先問你

- **派工前**：你沒指定實作者或模型的 issue，Claude 會列出它的選擇，等你同意才開始。
- **換成更強的實作者或模型**：例如 agy → Codex、Codex → Opus。
- **額度用完**：agy 或 Codex 用到上限時會停下來，讓你選另一個實作者、Claude Sonnet、Claude Opus，或等額度恢復。

### worker 啟動時

- `orca-spawn.sh` 會先跑 `preflight.sh`，檢查 `codex`／`agy` 在不在 PATH、你的帳號能不能用指定的 Codex 模型、agy 是否設定好並登入。有問題會一次列完，而且不會開終端機。
- Codex worker 啟動時不檢查更新，也不載入你的 hooks；這些只影響 worker，啟動時不會改 `~/.codex/config.toml`。
- agy 搜尋網路會直接被拒絕，不會跳出詢問。
- worker 還是停在啟動提示時，到它的分頁回答就好，它會自己接著做。

hooks 和網路搜尋都可以在[各專案設定](#各專案設定)裡打開。

## 自動 merge 與限制

### 自動 merge 的條件

預設關閉。在 `config.sh` 設 `RW_AUTO_MERGE=true` 後，issue Claude 會在 review 完成後跑 `auto-merge.sh`，**全部**符合才會 merge：

- agy 的結論是 APPROVE，而且 PR 最新的 commit 就是 review 過的那個。
- 驗證通過：
  - `RW_VERIFY=host`：`verify.sh` 通過的內容要和準備 merge 的完全相同；PR 如果有 check，也要全部通過。
  - `RW_VERIFY=ci`：至少有一個 PR check 成功，而且沒有失敗或還在跑的。完全沒有 check 的 PR 會等你處理。
- PR 不是 draft、沒有衝突，worktree 也沒有還沒 commit 的內容。
- issue 沒有 `ai:human-review` label。
- 改到的檔案都不在 `RW_HUMAN_REVIEW` 清單裡；改名的檔案，新舊名稱都會檢查。

Claude 也會檢查改動有沒有超出 issue 的 Scope。任何一項不符都會停下來，列出原因等你決定。架構類的 PR（規劃時標了 `ai:human-review`，或改到 `RW_HUMAN_REVIEW` 的路徑）一律由你 merge。

review 過的 commit 和驗證過的內容，從 0.5.1 開始才有記錄。更早的版本 review 或驗證過的 PR，要重新 review、重新在本機驗證才能自動 merge。

需要人工驗證的項目，會在 merge 後以留言集中到同一個標了 `ai:verify` 的 issue（「待人工驗證」）。

### 自動 merge 被權限擋下

Claude Code 的 auto mode 會忽略以萬用字元開頭的 allow 規則，改由分類器判斷每次的 `auto-merge.sh`，有時會擋下來。這時 Claude 會說明是被權限擋下，不會當成條件不符。
想固定放行，可以用 `setup.sh --allow-auto-merge` 以完整路徑允許這一支腳本，ai-setup 會先問過你。直接跑 `gh pr merge` 仍然禁止。

### agent 的限制

**issue Claude 執行時不會詢問權限。** Orca 用 `--dangerously-skip-permissions` 啟動它，只靠 setup 寫進 `.claude/settings.local.json` 的 deny 規則來擋。擋下的有：

- 用 `gh pr merge` 或 `gh api` merge；只有 `auto-merge.sh` 能在檢查完條件後 merge。
- push 到 base branch（`RW_BASE`），包括沒寫分支名稱，或使用 `HEAD`、`--all`、`--mirror` 的 push。
- force push。
- 直接啟動 worker，或用 `orca` 開終端機、在終端機裡輸入。
- `sudo`、`apt`、`apt-get`。

**deny 規則比對的是指令文字，不是 sandbox。** 沒列到的寫法會直接執行，例如透過腳本或 shell 變數 push，或在 `git -C` 後面用不叫 `origin` 的 remote。
要真正擋住，請在 GitHub 為 base branch 設 ruleset：一定要走 PR、禁止 force push，而且不要讓 agent 使用的帳號有 bypass 權限。

其他 agent 有各自的限制：

- Codex：`workspace-write` sandbox。設 `RW_CODEX_NETWORK=true` 後它就能連網，這時「不准用 `orca`」只靠指示約束。
- agy：`--sandbox`，加上每次啟動時產生的權限清單。
- Claude worker：auto mode，而且不能用 `git`、`gh`、`orca`。

Claude 只能透過 `orca-spawn.sh` 啟動 agent，而它只接受這個流程自己的程式。

## 各專案設定

設定檔是 `~/automation/projects/<owner>__<repo>/config.sh`：

| 設定 | 預設 | 用途 |
|---|---|---|
| `RW_BASE` | repo 的預設分支 | worktree 和 PR 的 base branch；改了要重跑 ai-setup |
| `RW_VERIFY` | `host` | 怎麼驗證，見下一節 |
| `RW_AUTO_MERGE` | `false` | 開啟自動 merge |
| `RW_HUMAN_REVIEW` | `('.github/*' 'AGENTS.md' 'CLAUDE.md')` | 改到這些路徑的 PR 一律由你 merge。建議加上架構文件、依賴清單與 lockfile、簽章或發版設定、migration |
| `RW_CODEX_NETWORK` | `false` | 測試需要本機 socket 或網路時設 `true` |
| `RW_CODEX_HOOKS` | `false` | `true` 會讓 Codex worker 載入你的 hooks；要先在 codex 裡信任它們，否則會停在提示 |
| `RW_WRITABLE_ROOTS` | `()` | Codex worker 可以額外寫入的目錄 |
| `RW_READ_ROOTS` | `()` | agy worker 可以額外讀取的目錄（不能寫） |
| `RW_AGY_SEARCH` | `false` | `true` 會允許 agy 搜尋網路（只有 `search_web`） |
| `AGY_WORK_MODEL`、`AGY_MODEL` | `gemini-4-neon-high` | agy 實作和 review 的預設模型 |

Codex 的模型和 effort 寫在 `~/.codex/config.toml`。為某個 issue 指定的模型一律優先於這些預設。

例如，測試需要本機 socket 的 Flutter 專案：

```bash
RW_BASE=main
RW_CODEX_NETWORK=true
RW_WRITABLE_ROOTS=("$HOME/.pub-cache" "$HOME/.dart-tool" "$HOME/.config/flutter" "$HOME/sdk/flutter")
RW_READ_ROOTS=("$HOME/.pub-cache" "$HOME/sdk/flutter")
```

### 驗證方式

worker 完成後，Claude 會依 `RW_VERIFY` 檢查：

- **`host`（預設）**：開 PR 前，先在本機跑完整的 verify 腳本。
- **`ci`**：本機只跑 `quick-check.sh`（`git diff --cached --check`，以及對改到的 `.sh` 跑 `bash -n`），接著 push、開 draft PR，用 `ci-wait.sh` 等 CI。適合 CI 已經涵蓋 verify 內容，又不想讓本機跑大型建置的專案。
  - 每個 check 都要通過或略過。
  - CI 失敗：把失敗 job 的 log 交給 worker 修正。
  - check 被取消：停下來問你要不要重跑。
  - 3 分鐘內沒有出現任何 check（例如 workflow 的 `paths` 過濾掉了）：照常 review，但不會自動 merge，留給你處理。

### verify 腳本

`scripts/verify.sh` 會在 repo 根目錄執行 `~/automation/projects/<owner>__<repo>/verify.sh`；沒有的話，用 repo 自己的 `scripts/ai/verify.sh`。
腳本內容應該對應 CI 裡能在 Linux 跑的部分，並支援 `--sandbox`：需要 socket、D-Bus 或網路的步驟不執行，改印 `ENV_LIMITED: skipped <step>`。

## 切換版本

下面的 `<scripts>` 是 `~/.claude/plugins/cache/rw-orca-workflow/rw-orca-workflow/<版本>/scripts`。

### 每個專案只啟用一個

rw-orca-workflow 和 rw-herdr-workflow 的說法相同，也共用 `~/automation` 和 `~/worktree`。兩個都啟用時，`開跑 #N` 可能由任何一個處理。
兩個可以同時安裝，但每個專案只啟用一個。在專案的主 checkout 執行下面的指令，再重啟 Claude：

```
claude plugin disable rw-herdr-workflow@rw-herdr-workflow --scope local
```

- issue 由哪個版本開始，就用哪個版本做完並清理。另一個版本看不到還在跑的 agent，所以會拒絕啟動或清理那個 issue。
- `config.sh`、`verify.sh` 和 log 兩邊通用。
- 執行 `auto-merge.sh` 的權限，屬於最後跑 ai-setup 的那個版本。

### 從其他版本換過來

rw-ai-workflow 已經分成這兩個 plugin，原本的 repo 也改名為 rw-herdr-workflow。plugin 名稱變了，所以 `claude plugin update` 換不過來，要重新安裝。`~/automation` 和 `~/worktree` 不用動。

**已安裝的 rw-ai-workflow 還有 issue 在跑時，不要更新它的 marketplace。** 舊網址現在會轉到 rw-herdr-workflow，更新後 rw-ai-workflow 就無法載入。如果已經發生，照下面第 2、3 步安裝新的 plugin 即可。

1. **先用舊的 plugin 把進行中的 issue 做完並清理。** 還在跑的 issue Claude 會用到舊 plugin 的檔案。真的要把沒做完的 issue 帶過來，看下面的「搬移沒做完的 issue」。
2. 安裝這個版本，移除舊的：
   ```
   claude plugin marketplace add RichardstGG/rw-orca-workflow
   claude plugin install rw-orca-workflow@rw-orca-workflow
   claude plugin uninstall rw-ai-workflow@rw-ai-workflow
   claude plugin marketplace remove rw-ai-workflow
   ```
   從 rw-herdr-workflow 換過來時，後兩行改用它的名稱，或只在[這個專案停用它](#每個專案只啟用一個)。
3. 重啟 Claude，在每個專案跑一次 **ai-setup**。它會加上新的權限規則，把原本給 `auto-merge.sh` 的權限移到這個版本，其他規則全部保留，所以原本禁止的事不會變成允許。
4. 從 `hc` 版（0.5.x 或 rw-herdr-workflow）換過來時，還要：
   - 把 `~/.config/herdr-core/templates/rw-agy-*.md` 裡選過的模型，改填到 `config.sh` 的 `AGY_WORK_MODEL` 和 `AGY_MODEL`。
   - 等所有專案都不用 `hc` 後，可以把那裡的 `rw-*.md` 移到備份資料夾；其他檔案不要動。

**搬移沒做完的 issue**

從 0.6.0：PR 在等你處理的 issue 可以留著，用這個版本清理沒有問題。要繼續修改的話，先在 Orca 關掉它的 `<r> #N issue Claude`，執行 `<scripts>/task-state.sh N DISPATCH=`，再說 `PR #X 有 comment`。跳過這幾步，Orca 會重新打開舊的對話，而它用的還是舊 plugin 的檔案。

從 `hc` 版：

1. 用 `hc ls --label rw_repo=<owner>__<repo>` 列出還在跑的終端機。
2. 在 worktree 裡把要保留的內容 commit 到 `ai/issue-N`。
3. 結束它的終端機：先 `hc kill <名稱>`，再 `hc rm <名稱>`。
4. 清掉記錄：`<scripts>/task-state.sh N TERM_ISSUE= TERM_WORK= TERM_VERIFY= TERM_REVIEW=`
5. 接著做：
   - 已經有 PR：說 `PR #X 有 comment`。
   - 還沒有 PR：在主 checkout 執行 `git worktree remove ~/worktree/<owner>__<repo>/issue-N`，再說 `開跑 #N`，原本的分支會沿用。

**換回 herdr core**：安裝 [rw-herdr-workflow](https://github.com/RichardstGG/rw-herdr-workflow)，照它 README 的「從其他版本換過來」做。

## 疑難排解與清理

### 常見訊息

| 看到 | 怎麼做 |
|---|---|
| setup 說 `Orca is not running` | 打開 Orca，或執行 `orca open`，再重跑 ai-setup。 |
| 側邊欄看不到 `issue-N` | 重跑 ai-setup。Orca 預設會隱藏不是它建立的 worktree，setup 會為這個專案打開顯示。 |
| `preflight codex:` 或 `preflight agy:` | 照列出的項目處理完，請 Claude 再試一次。 |
| 分頁停在信任或登入提示 | 到主對話說的那個分頁回答，worker 會自己接著做。 |
| `is still open` | 同一個角色的分頁還開著，所以沒有再開一個。確認不需要後，用訊息裡的指令關掉它。 |
| `not started:` | Orca 無法確認舊的 agent 是否已經結束，所以沒有啟動。先在 Orca 裡確認，再照訊息處理。 |
| `was started by rw-herdr-workflow` | 這個 issue 是用 herdr 版開始的，請用那個版本做完並清理。 |
| `not merged:` | 自動 merge 的條件不符，後面會列出每個原因，PR 沒有被動到。 |
| `verify passed but was not recorded` | worktree 裡有還沒 stage 或沒追蹤的檔案，處理後要重跑 verify，否則不能自動 merge。 |

### 清理

自動 merge 之後，主對話會自己清理；你手動 merge 的話，跟主對話說一聲即可。它會跑 `cleanup.sh N`：

- 關閉這個 issue 在 Orca 的 issue Claude 和所有分頁，移除 worktree、本機分支和 task-state。
- 關閉還開著的 GitHub issue，並移除 `ai:review` label。
- log 會保留。

為了不弄丟東西，下列情況它會停下來，什麼都不動：

- 分支還沒 merge 進 base branch。squash merge 也會被當成還沒 merge，要自己關閉 agent、移除 worktree，再用 `git branch -D` 刪除分支。
- worktree 或 submodule 裡有還沒 commit 或還沒 push 的內容。
- 這個 issue 是另一個版本開始的。

如果 Orca 無法確認 agent 都已經關閉，worktree 也會保留。處理好原因後，重跑同一個指令即可。看到 `GitHub did not finish` 時，本機已經清理完，只要照列出的指令把 GitHub 的部分補完。
