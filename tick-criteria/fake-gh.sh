#!/usr/bin/env bash
# Stand-in for `gh` in test.sh. Serves canned data from $FAKE_DIR:
#   graphql.N.json      page N of the raw GraphQL response, filtered with the
#                       call's --jq; every page is served, in order
#   issue-N.json        issue N as the REST API returns it; issue-N.C.json serves
#                       the C-th fetch of issue N instead, when present
#   fail-graphql        present: the GraphQL call fails
#   fail-get-N          present: reading issue N fails
#   fail-N              present: the PATCH of issue N fails
# A PATCH payload is recorded in patch-N.json. A call that real gh or the action
# would get wrong (GraphQL without --paginate, $endCursor or pageInfo; a PATCH
# without --input -) fails, so the tests catch a broken call.
set -euo pipefail

dir="$FAKE_DIR"
method=GET
jqexpr=""
target=""
query=""
input=""
paginate=0
shift # api
while [ $# -gt 0 ]; do
  case "$1" in
    --jq) jqexpr="$2"; shift 2 ;;
    -X) method="$2"; shift 2 ;;
    -f | -F)
      case "$2" in query=*) query="${2#query=}" ;; esac
      shift 2
      ;;
    --input) input="$2"; shift 2 ;;
    --paginate) paginate=1; shift ;;
    --silent) shift ;;
    *) [ -n "$target" ] || target="$1"; shift ;;
  esac
done

die() { echo "fake gh: $*" >&2; exit 1; }

case "$target" in
  graphql)
    [ "$paginate" = 1 ] || die "graphql call without --paginate"
    [[ "$query" == *'$endCursor'* ]] || die 'graphql query lacks $endCursor'
    [[ "$query" == *'pageInfo { hasNextPage endCursor }'* ]] || die "graphql query lacks pageInfo { hasNextPage endCursor }"
    [ ! -e "$dir/fail-graphql" ] || die "graphql failed"
    for page in "$dir"/graphql.*.json; do
      jq -r "$jqexpr" "$page"
    done
    ;;
  repos/*/issues/*)
    n="${target##*/}"
    if [ "$method" = PATCH ]; then
      [ "$input" = "-" ] || die "PATCH without --input -"
      cat > "$dir/patch-$n.json"
      [ ! -e "$dir/fail-$n" ] || die "HTTP 403: forbidden"
    else
      [ ! -e "$dir/fail-get-$n" ] || die "HTTP 500 reading issue $n"
      c=$(($(cat "$dir/count-$n" 2>/dev/null || echo 0) + 1))
      echo "$c" > "$dir/count-$n"
      f="$dir/issue-$n.$c.json"
      [ -e "$f" ] || f="$dir/issue-$n.json"
      cat "$f"
    fi
    ;;
  *)
    die "unexpected target $target"
    ;;
esac
