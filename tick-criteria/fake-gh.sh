#!/usr/bin/env bash
# Stand-in for `gh` in test.sh. Serves canned data from $FAKE_DIR:
#   graphql.json        raw GraphQL response, filtered with the call's --jq
#   issue-N.json        issue N as the REST API returns it; issue-N.C.json serves
#                       the C-th fetch of issue N instead, when present
#   fail-N              present: the PATCH of issue N fails
# A PATCH payload is recorded in patch-N.json.
set -euo pipefail

dir="$FAKE_DIR"
method=GET
jqexpr=""
target=""
shift # api
while [ $# -gt 0 ]; do
  case "$1" in
    --jq) jqexpr="$2"; shift 2 ;;
    -X) method="$2"; shift 2 ;;
    -f | -F | --input) shift 2 ;;
    --silent | --paginate) shift ;;
    *) [ -n "$target" ] || target="$1"; shift ;;
  esac
done

case "$target" in
  graphql)
    jq -r "$jqexpr" "$dir/graphql.json"
    ;;
  repos/*/issues/*)
    n="${target##*/}"
    if [ "$method" = PATCH ]; then
      cat > "$dir/patch-$n.json"
      if [ -e "$dir/fail-$n" ]; then
        echo "HTTP 403: forbidden" >&2
        exit 1
      fi
    else
      c=$(($(cat "$dir/count-$n" 2>/dev/null || echo 0) + 1))
      echo "$c" > "$dir/count-$n"
      f="$dir/issue-$n.$c.json"
      [ -e "$f" ] || f="$dir/issue-$n.json"
      cat "$f"
    fi
    ;;
  *)
    echo "fake gh: unexpected target $target" >&2
    exit 1
    ;;
esac
