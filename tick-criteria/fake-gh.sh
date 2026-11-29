#!/usr/bin/env bash
# Stand-in for `gh` in test.sh. Serves canned data from $FAKE_DIR:
#   graphql.N.json      page N of the raw GraphQL response, filtered with the
#                       call's --jq; every page is served, in order
#   issue-N.json        issue N as the REST API returns it; issue-N.C.json serves
#                       the C-th fetch of issue N instead, when present
#   fail-graphql        present: the GraphQL call fails
#   fail-get-N          present: reading issue N fails; fail-get-N.C fails only
#                       the C-th read
#   fail-N              present: the PATCH of issue N fails
#   fail-render         present: the markdown call fails; fail-render.C fails only the C-th
# POST markdown serves the HTML that $FAKE_RENDERS (a directory) holds for the
# posted text: <case>.<old|new>.md is a body, <case>.<old|new>.html what GitHub
# rendered for it (recorded live by fixtures/record.sh). It must be sent as
# `--input -` JSON with mode "gfm", context $FAKE_REPO and a string text, and with
# no -f/-F fields; a text with no recorded render fails. Each call is counted in
# renders. A PATCH payload is recorded in patch-N.json. A call that real gh or the action
# would get wrong fails, so the tests catch a broken call: GraphQL without
# --paginate, $endCursor, pageInfo { hasNextPage endCursor } or
# closingIssuesReferences, or without owner, name and -F pr matching
# $FAKE_REPO and $FAKE_PR; a REST target outside repos/$FAKE_REPO/issues/; a PATCH
# without --input -.
set -euo pipefail

dir="$FAKE_DIR"
method=GET
jqexpr=""
target=""
query=""
owner=""
name=""
pr=""
input=""
paginate=0
fields=0
shift # api
while [[ $# -gt 0 ]]; do
  flag="$1"
  value="${2:-}"
  case "$flag" in
    --jq) jqexpr="$value"; shift 2 ;;
    -X) method="$value"; shift 2 ;;
    -f | -F)
      case "$flag:$value" in
        -f:query=*) query="${value#query=}" ;;
        -f:owner=*) owner="${value#owner=}" ;;
        -f:name=*) name="${value#name=}" ;;
        -F:pr=*) pr="${value#pr=}" ;;
        *) ;; # any other field is only counted: the markdown call must send none
      esac
      fields=$((fields + 1))
      shift 2
      ;;
    --input) input="$value"; shift 2 ;;
    --paginate) paginate=1; shift ;;
    --silent) shift ;;
    *) [[ -n "$target" ]] || target="$flag"; shift ;;
  esac
done

die() {
  local message="$*"
  echo "fake gh: $message" >&2
  exit 1
}

case "$target" in
  graphql)
    [[ "$paginate" == 1 ]] || die "graphql call without --paginate"
    [[ "$query" == *"\$endCursor"* ]] || die "graphql query lacks \$endCursor"
    [[ "$query" == *'pageInfo { hasNextPage endCursor }'* ]] || die "graphql query lacks pageInfo { hasNextPage endCursor }"
    [[ "$query" == *closingIssuesReferences* ]] || die "graphql query lacks closingIssuesReferences"
    [[ "$owner" == "${FAKE_REPO%%/*}" ]] || die "graphql owner is '$owner', want ${FAKE_REPO%%/*}"
    [[ "$name" == "${FAKE_REPO#*/}" ]] || die "graphql name is '$name', want ${FAKE_REPO#*/}"
    [[ "$pr" == "$FAKE_PR" ]] || die "graphql -F pr is '$pr', want $FAKE_PR"
    [[ ! -e "$dir/fail-graphql" ]] || die "graphql failed"
    for page in "$dir"/graphql.*.json; do
      jq -r "$jqexpr" "$page"
    done
    ;;
  markdown)
    [[ "$method" == POST ]] || die "markdown call is not a POST"
    [[ "$input" == "-" ]] || die "markdown call without --input - (the text must come through stdin)"
    [[ "$fields" == 0 ]] || die "markdown call with -f/-F fields (they would go to the query string)"
    cat > "$dir/render-request.json"
    [[ "$(jq -r '.mode // ""' "$dir/render-request.json")" == gfm ]] || die "markdown call without mode=gfm"
    [[ "$(jq -r '.context // ""' "$dir/render-request.json")" == "$FAKE_REPO" ]] || die "markdown call without context=$FAKE_REPO"
    [[ "$(jq -r '.text | type' "$dir/render-request.json")" == string ]] || die "markdown call without a text"
    echo x >> "$dir/renders"
    c=$(wc -l < "$dir/renders")
    [[ ! -e "$dir/fail-render.$((c + 0))" ]] || die "HTTP 500 rendering (call $((c + 0)))"
    [[ ! -e "$dir/fail-render" ]] || die "HTTP 500 rendering"
    jq -j .text "$dir/render-request.json" > "$dir/render-text"
    for body in "$FAKE_RENDERS"/*.md; do
      if cmp -s "$body" "$dir/render-text"; then
        cat "${body%.md}.html"
        exit 0
      fi
    done
    die "no recorded render for this text"
    ;;
  "repos/$FAKE_REPO/issues/"*)
    n="${target##*/}"
    if [[ "$method" == PATCH ]]; then
      [[ "$input" == "-" ]] || die "PATCH without --input -"
      cat > "$dir/patch-$n.json"
      [[ ! -e "$dir/fail-$n" ]] || die "HTTP 403: forbidden"
    else
      prev=0
      [[ ! -e "$dir/count-$n" ]] || prev=$(cat "$dir/count-$n")
      c=$((prev + 1))
      echo "$c" > "$dir/count-$n"
      [[ ! -e "$dir/fail-get-$n" ]] || die "HTTP 500 reading issue $n"
      [[ ! -e "$dir/fail-get-$n.$c" ]] || die "HTTP 500 reading issue $n (read $c)"
      f="$dir/issue-$n.$c.json"
      [[ -e "$f" ]] || f="$dir/issue-$n.json"
      cat "$f"
    fi
    ;;
  *)
    die "unexpected target $target"
    ;;
esac
