#!/usr/bin/env bash
# Snapshot a GitHub PR's check state and review feedback, diffed against a
# previous snapshot so a polling loop can tell exactly what is new.
#
# Usage:
#   pr-feedback-state.sh <owner> <repo> <pr> [<previous-state.json>|--init] [--ack=k1,k2,...]
#
#   no 4th arg : every current feedback item lands in .feedback.pending
#   --init     : seed baseline — all current items marked seen AND handled
#   prev file  : .feedback.new = first-seen keys; .feedback.pending = seen-but-unhandled
#   --ack      : comma-separated feedback keys to mark handled before diffing
#
# Env:
#   PR_LOOP_CHECK_IGNORE    ERE of check names that are not CI evidence
#                           (default: metadata bots). Matched names plus
#                           skipped/neutral runs are excluded from .ci.
#   PR_LOOP_CHECK_REQUIRE   ERE of check names that must exist and pass before
#                           .ci may be green (e.g. ^concourse-ci/status$ when a
#                           pipeline posts an aggregate context last). A
#                           missing required context yields pending, never green.
#                           Contexts present on an earlier head but absent now
#                           also hold .ci at pending (lazy re-registration).
#   PR_LOOP_FEEDBACK_IGNORE ERE tested against feedback author+body; matches are
#                           parked under .feedback.ignored, never new/pending.
#
# Output (JSON on stdout):
#   .pr          {number,url,head_sha,head_ref,state}
#   .me          authenticated login (own comments are never feedback)
#   .ci          green | red | pending | none  (meaningful checks, current head)
#   .checks      {pending,failing,passing,items[],names[],meaningful[],ignored[],
#                 expected_missing[],required_missing}
#   .feedback    {total,new[],pending[],ignored[],seen_keys[],handled_keys[]}
#   .actionable  true when .feedback.pending non-empty or .ci == "red"
#                (also echoed to stderr as an ACTIONABLE marker line)
#
# Requires: gh (authenticated), jq. Read-only — mutates nothing.
set -euo pipefail

if [ $# -lt 3 ]; then
  sed -n '4,10p' "$0" >&2
  exit 2
fi
owner=$1 repo=$2 pr=$3
prev="" ack=""
for a in "${@:4}"; do
  case "$a" in
    --init)  prev="--init" ;;
    --ack=*) ack="${a#--ack=}" ;;
    *)       prev="$a" ;;
  esac
done

me=$(gh api user --jq .login)

pr_json=$(gh api "repos/$owner/$repo/pulls/$pr")
head_sha=$(jq -r .head.sha <<<"$pr_json")

# --- checks ---------------------------------------------------------------
# Two REST surfaces enumerate everything that reports to the head commit:
#   statuses   — commit statuses (Concourse posts concourse-ci/* contexts here)
#   check-runs — GitHub Apps checks (wip, actions, review bots)
# `gh pr checks` is avoided: --json support varies by version and its rollup
# hides which surface a state came from.
status_items=$(gh api "repos/$owner/$repo/commits/$head_sha/status" --jq '
  [.statuses | group_by(.context)[] | .[0]
   | {name: .context, surface: "status", desc: (.description // ""),
      bucket: (if .state == "success" then "pass"
               elif .state == "pending" then "pending" else "fail" end),
      state, link: .target_url}]')

run_items=$(gh api "repos/$owner/$repo/commits/$head_sha/check-runs" --jq '
  [.check_runs[]
   | {name, surface: "check-run", app: .app.slug, desc: (.output.title // ""),
      bucket: (if .status != "completed" then "pending"
               elif .conclusion == "success" then "pass"
               elif .conclusion == "skipped" or .conclusion == "neutral" then "skipping"
               elif .conclusion == "cancelled" then "cancel" else "fail" end),
      state: (.conclusion // .status), link: .html_url}]')

checks_json=$(jq -n --argjson s "$status_items" --argjson r "$run_items" \
  '$r + $s | group_by(.name) | map(.[0])')

# Metadata/status bots and skipped runs are not CI evidence. A pipeline that
# posts contexts lazily (e.g. concourse-ci/{lint,test,status} registering over
# time) must not read green from the first advisory context alone.
ignore_re=${PR_LOOP_CHECK_IGNORE:-'^(WIP|CodeRabbit|coderabbit.*|qodo-code-review.*)$'}
require_re=${PR_LOOP_CHECK_REQUIRE:-}
require_all_raw=${PR_LOOP_CHECK_REQUIRE_ALL:-}
if [ -n "$require_all_raw" ]; then
  require_all_json=$(printf '%s' "$require_all_raw" | tr ' ' '\n' | jq -R . | jq -s 'map(select(length > 0))')
else
  require_all_json='[]'
fi

prev_meaningful='[]'
if [ -n "$prev" ] && [ "$prev" != "--init" ] && [ -f "$prev" ]; then
  prev_meaningful=$(jq '[(.checks.meaningful // [])[]]' "$prev")
fi

ci_and_checks=$(jq -n --argjson all "$checks_json" \
  --arg ignore "$ignore_re" --arg require "$require_re" \
  --argjson require_all "$require_all_json" \
  --argjson prev_meaningful "$prev_meaningful" '
  ([$all[] | select(.bucket == "skipping" or (.name | test($ignore; "i")))]) as $ignored
  | ([$all[] | select(.bucket != "skipping" and (.name | test($ignore; "i") | not))]) as $m
  | ([$m[].name] | map(select(. as $n | $prev_meaningful | index($n) | not))) as $gained
  | ([$prev_meaningful[] | select(. as $n | [$m[].name] | index($n) | not)]) as $expected_missing
  | ([$m[] | select(.name | test($require; "i"))] | length) as $req_found
  | ([$require_all[] | select(. as $re | ([$m[] | select(.name | test($re; "i"))] | length) == 0)]) as $req_all_missing
  | {ci: (if any($m[]; .bucket == "fail" or .bucket == "cancel") then "red"
          elif any($m[]; .bucket == "pending") then "pending"
          elif ($expected_missing | length) > 0 then "pending"
          elif ($require != "" and $req_found == 0) then "pending"
          elif ($req_all_missing | length) > 0 then "pending"
          elif ($m | length) == 0 then "none"
          else "green" end),
     checks: {
       pending:  ([$m[] | select(.bucket == "pending")] | length),
       failing:  ([$m[] | select(.bucket == "fail" or .bucket == "cancel")] | length),
       passing:  ([$m[] | select(.bucket == "pass")] | length),
       skipping: ([$ignored[] | select(.bucket == "skipping")] | length),
       meaningful:        [$m[].name],
       expected_missing:  $expected_missing,
       required_missing:  (($require != "" and $req_found == 0) or (($req_all_missing | length) > 0)),
       required_missing_patterns: $req_all_missing,
       ignored:  [$ignored[] | {name, bucket, surface}],
       items:    [$m[] | select(.bucket != "pass") | {name, bucket, state, link, surface, desc}],
       names:    [$all[] | {name, bucket, surface}]}}')

ci=$(jq -r .ci <<<"$ci_and_checks")
checks=$(jq .checks <<<"$ci_and_checks")

# --- feedback ---------------------------------------------------------------
# Three surfaces carry findings: inline review comments, submitted review
# summaries with a body, and issue comments (bot summaries land there).
# --paginate streams one object per --jq match; jq -s re-collects pages.
fetch() { gh api --paginate "$1" --jq "$2" | jq -s '.'; }

review_comments=$(fetch "repos/$owner/$repo/pulls/$pr/comments?per_page=100" \
  '.[] | {key:("review:"+(.id|tostring)), kind:"review", url:.html_url,
          author:.user.login, created_at, path, in_reply_to:(.in_reply_to_id//null),
          body:(.body[:400])}')

reviews=$(fetch "repos/$owner/$repo/pulls/$pr/reviews?per_page=100" \
  '.[] | select((.body//"") != "")
      | {key:("summary:"+(.id|tostring)), kind:"summary", url:.html_url,
         author:.user.login, submitted_at, state, body:(.body[:400])}')

issue_comments=$(fetch "repos/$owner/$repo/issues/$pr/comments?per_page=100" \
  '.[] | {key:("issue:"+(.id|tostring)), kind:"issue", url:.html_url,
          author:.user.login, created_at, body:(.body[:400])}')

fb_ignore_re=${PR_LOOP_FEEDBACK_IGNORE:-'billing-blocked|auto-generated|rate.?limit'}

feedback=$(jq -n --arg me "$me" --arg ignore "$fb_ignore_re" \
  --argjson rc "$review_comments" --argjson rv "$reviews" --argjson ic "$issue_comments" \
  '[($rc + $rv + $ic)[] | select(.author != $me)
    | . + {ignored: (((.author // "") + "\n" + (.body // "")) | test($ignore; "i"))}]')

# --- handled / diff -----------------------------------------------------------
prev_seen='[]' prev_handled='[]'
if [ -n "$prev" ] && [ "$prev" != "--init" ] && [ -f "$prev" ]; then
  prev_seen=$(jq '.feedback.seen_keys' "$prev")
  prev_handled=$(jq '.feedback.handled_keys' "$prev")
fi

ack_json=$(jq -n --arg ack "$ack" \
  'if $ack == "" then [] else ($ack | split(",") | map(select(. != ""))) end')

if [ "$prev" = "--init" ]; then
  # Baseline mode: everything currently present counts as seen AND handled.
  prev_seen=$(jq '[.[] | .key]' <<<"$feedback")
  prev_handled="$prev_seen"
fi

out=$(jq -n --arg me "$me" --arg ci "$ci" \
  --argjson pr "$pr_json" --argjson checks "$checks" \
  --argjson feedback "$feedback" \
  --argjson prev_seen "$prev_seen" --argjson prev_handled "$prev_handled" \
  --argjson ack "$ack_json" '
  ($feedback | map(.key)) as $keys
  | (($prev_handled + $ack) | unique) as $handled
  | [$feedback[] | select(.ignored | not)] as $live
  | { pr:     {number: $pr.number, url: $pr.html_url,
               head_sha: $pr.head.sha, head_ref: $pr.head.ref, state: $pr.state},
      me:     $me,
      ci:     $ci,
      checks: $checks,
      feedback: {
        total:   ($live | length),
        new:     [$live[] | select(.key as $k | $prev_seen | index($k) | not)],
        pending: [$live[] | select(.key as $k | $handled | index($k) | not)],
        ignored: [$feedback[] | select(.ignored) | {key, url, author}],
        seen_keys: $keys,
        handled_keys: $handled } }
  | .actionable = ((.feedback.pending | length) > 0 or .ci == "red")')

echo "$out"
if [ "$(jq -r .actionable <<<"$out")" = "true" ]; then
  echo "*** ACTIONABLE: ci=$ci pending=$(jq '.feedback.pending | length' <<<"$out") new=$(jq '.feedback.new | length' <<<"$out") ***" >&2
fi
