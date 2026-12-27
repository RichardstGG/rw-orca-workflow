. "$(dirname "$0")/helpers.sh"
here=$(cd "$(dirname "$0")" && pwd)

repo=$(mkrepo alice RoadScope); cd "$repo"
run() { : > "$STUB_LOG"; code=0; out=$("$S/setup.sh" 2>&1) || code=$?; log=$(cat "$STUB_LOG"); }

run
check "Orca down: exit 1" "$code" 1
check_has "Orca down: says so" "$out" "Orca is not running"
check "Orca down: nothing written" "$([ -e "$HOME/automation" ] && echo yes || echo no)" no

# orca double: running; knows the project only when $T/known exists
mkdir -p "$T/bin"; cat > "$T/bin/orca" <<'O'
#!/usr/bin/env bash
echo "orca $*" >> "$STUB_LOG"
case "$1 $2" in "status --json") echo '{"result":{"runtime":{"reachable": true}}}' ;; "repo show") [ -e "$KNOWN" ] ;; esac
O
chmod +x "$T/bin/orca"; export PATH="$T/bin:$PATH" KNOWN=$T/known
run
check "setup: exit 0" "$code" 0
check_has "registers the project in Orca" "$log" "orca repo add --path $repo"
check_has "shows the worktrees made outside Orca" "$log" "orca repo set --repo path:$repo --external-worktree-visibility show"
touch "$KNOWN"; run
check_lacks "known project: not added again" "$log" "repo add"

p=.claude/settings.local.json
check "settings valid json" "$(python3 -m json.tool "$p" >/dev/null && echo ok)" ok
deny=$(python3 -c 'import json,sys; print("\n".join(json.load(open(sys.argv[1]))["permissions"]["deny"]))' "$p")
allow=$(python3 -c 'import json,sys; print("\n".join(json.load(open(sys.argv[1]))["permissions"]["allow"]))' "$p")
for r in "orca terminal send *" "orca terminal create *" "*gh pr merge*" "*gh api*merge*" "git push*--force*" "git -* push*--force*" "git push" "git push origin" "git push* main" "git push*:main" "git -* push" "git -* push origin* main" "git push*--mirror*" "*/scripts/claude-launch.sh*"; do check_has "deny $r" "$deny" "Bash($r)"; done
check_lacks "deny: placeholders filled in" "$deny" "__"
check_lacks "deny: no rule that starts with git * push (hits commit messages)" "$deny" "git * push"
check_has "allow orca terminal wait" "$allow" "Bash(orca terminal wait *)"
check_lacks "no raw orca agent launch" "$allow" "orca agent launch"
check_lacks "no raw worker-start (orca-spawn.sh limits what runs)" "$allow" "worker-start"
check "exclude entries" "$(grep -v '^#' .git/info/exclude)" "$(printf '.tmp/\n.codex/\n.claude/settings.local.json')"
check_lacks "config template: no CODEX_MODEL" "$(cat "$HOME/automation/projects/alice__RoadScope/config.sh")" "CODEX_MODEL"

echo 'RW_BASE=release/2.0' >> "$HOME/automation/projects/alice__RoadScope/config.sh"; run
check_has "base branch from config.sh is protected" "$(cat "$p")" "Bash(git push* release/2.0)"

rules() { python3 -c 'import json,sys; print("\n".join(r for r in json.load(open(sys.argv[1]))["permissions"]["allow"] if "/auto-merge.sh" in r))' "$p"; }
check "auto-merge not allowed by default" "$(rules)" ""
"$S/setup.sh" --allow-auto-merge >/dev/null
check "--allow-auto-merge: full path, no leading wildcard" "$(rules)" "Bash($S/auto-merge.sh *)"
sed -i.bak "s#Bash($S/auto-merge.sh#Bash(/x/rw-orca-workflow/rw-orca-workflow/0.1.0/scripts/auto-merge.sh#" "$p"
run
check "rerun after an update: consent kept, path moved" "$(rules)" "Bash($S/auto-merge.sh *)"
# files left by the earlier plugin, as its setup wrote them, plus the owner's own rules
for v in 0.5.1 0.6.0; do for by in rw-ai-workflow rw-herdr-workflow; do
  python3 - "$here/fixtures/settings-$v.json" "$p" "$by" <<'P'
import json, sys
src, dst, by = sys.argv[1:]
d = json.load(open(src)); d["env"] = {"MINE": "1"}; perm = d["permissions"]
perm["allow"] += ["Bash(my-own *)", f"Bash(/x/{by}/{by}/0.6.0/scripts/auto-merge.sh *)"]; perm["deny"] += ["Bash(my-deny *)"]
json.dump(d, open(dst, "w"))
P
  cp "$p" "$T/before.json"; run
  check "$v settings from $by: one auto-merge rule, this plugin's" "$(rules)" "Bash($S/auto-merge.sh *)"
  check "$v settings from $by: nothing else lost, every template rule there" "$(python3 - "$T/before.json" "$p" "$S/../templates/settings.local.json" <<'P'
import json, sys
b, a = (json.load(open(f)) for f in sys.argv[1:3])
t = json.loads(open(sys.argv[3]).read().replace("__REPO__", "alice/RoadScope").replace("__BASE__", "release/2.0"))
for k in ("allow", "deny"):
    have = a["permissions"][k]; want = [r for r in b["permissions"][k] if "/auto-merge.sh" not in r] + t["permissions"][k]
    print(*(f"missing {k} {r}" for r in want if r not in have), *(f"twice {r}" for r in set(have) if have.count(r) > 1), sep="", end="")
if a.get("env") != b["env"]: print("env changed")
P
)" ""
done; done
check_has "gh pr merge still denied" "$(cat "$p")" "Bash(gh pr merge *)"
code=0; "$S/setup.sh" --bogus >/dev/null 2>&1 || code=$?
check "unknown option: exit 64" "$code" 64

finish
