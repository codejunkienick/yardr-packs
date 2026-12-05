# The core part of the google-play test, sourced by ./test: the declaration as
# the yard reads it, the mint the apply copies, the presets and the grants
# SETUP.md teaches, and each testdata/calls/*.case made through the real yardr
# against a stand-in on a loopback port (testdata/standin.py). Everything runs in
# a scratch yard under a short path (a unix socket's path is held to 100 bytes)
# with its own home and an environment of nothing but PATH: none of this
# session's YARDR_* variables lead back to a real yard. No daemon is started, so
# no agent is, and the only listener is the stand-in's, on 127.0.0.1 and a port
# the system chooses.
#
# No real login, token or network is used. The calls' token is made up for each
# run and printed by testdata/fake-mint, which the test sets as the source's own
# mint_command (the operator's wins over the pack's, as SETUP.md says): the yard
# hands a mint nothing of its environment but PATH, HOME, USER and LOGNAME, so
# google-mint itself, which trades a refresh token for an access token at
# oauth2.googleapis.com, cannot be pointed at a stand-in from here. What holds
# google-mint to what yardr ships is its sha256, pinned in testdata.
#
# ./test has set $YARDR, $here, $tmp, sha256, check, ok and cleanup (which stops
# the stand-in by its pid, stops the scratch yard's server, and removes the
# scratch yard, whatever core is by then).
core=$(mktemp -d /tmp/gplt.XXXXXX) || { core=; echo "test: core FAILED: no temp directory under /tmp for the scratch yard"; exit 1; }
mkdir -p "$core/h"
yrun() { env -i HOME="$core/h" PATH="$PATH" "$YARDR" --home "$core/y" --actor tester "$@"; }

# The token the fake mint prints: a made-up string, new for each run and no
# secret, which the stand-in takes for the one right token. It stands in the
# scratch home, where the fake mint reads it, and nowhere else.
token=TESTTOKEN-$$-$(date +%s)
printf '%s\n' "$token" >"$core/h/token"
account=yard@example.test

if ! yrun init --harness claude --operator tester >"$core/init.out" 2>&1; then
  echo "test: core FAILED: the scratch yard could not be made: $(tail -c 300 "$core/init.out")"
  fail=1
elif ! yrun pack apply "$here" --yes >"$core/apply.out" 2>&1; then
  echo "test: core FAILED: the pack did not apply from its directory: $(tail -c 300 "$core/apply.out")"
  fail=1
else
  # -- the declaration as the yard reads it, with the shipped base
  yrun source show google-play --json | jq -S .declaration >"$core/declaration.json"
  check "declaration as the yard reads it (base, credential, calls)" "$core/declaration.json" testdata/declaration.golden
  # The kinds and the methods are what keep writing apart, and the body and the
  # query what keep a rollout and a cancelled review out: two reads that GET, and
  # five updates, one each of POST for an edit, a bundle and a commit, PUT for a
  # release and DELETE for an abandon. The release's status is the string draft
  # in the declaration's own body and no parameter takes its place; the commit's
  # one query is fixed and no parameter names it; none sends
  # changesNotSentForReview, which Google takes only from an app whose last update
  # was rejected (README.md); and no path goes to anything but an edit, its
  # tracks, its bundles or its commit.
  jq -e '.base == "https://androidpublisher.googleapis.com" and (has("idempotency") | not)
         and ([.calls[] | .name] == ["open", "tracks", "track", "upload", "release", "commit", "abandon"])
         and ([.calls[] | select(.kind == "read") | .name] == ["tracks", "track"])
         and ([.calls[] | select(.kind == "read") | .request.method] | all(. == "GET"))
         and ([.calls[] | select(.kind == "update") | .name] == ["open", "upload", "release", "commit", "abandon"])
         and ([.calls[] | select(.kind == "update") | .request | .method + " " + .path] ==
              ["POST /androidpublisher/v3/applications/{app}/edits",
               "POST /upload/androidpublisher/v3/applications/{app}/edits/{edit}/bundles",
               "PUT /androidpublisher/v3/applications/{app}/edits/{edit}/tracks/{track}",
               "POST /androidpublisher/v3/applications/{app}/edits/{edit}:commit",
               "DELETE /androidpublisher/v3/applications/{app}/edits/{edit}"])
         and ([.calls[] | .request.path] | all(test("^(/upload)?/androidpublisher/v3/applications/\\{app\\}/edits(/\\{edit\\}(:commit|/tracks(/\\{track\\})?|/bundles)?)?$")))
         and ([.calls[] | select(.name == "release") | .request.body] == [{"track": "{track}", "releases": [{"name": "{name}", "versionCodes": ["{version}"], "status": "draft", "releaseNotes": [{"language": "{language}", "text": "{notes}"}]}]}])
         and ([.calls[] | select(.name == "release") | .params[] | .name] == ["app", "edit", "track", "version", "language", "notes", "name"])
         and ([.calls[] | select(.name == "commit") | .request.query] == [[{"key": "changesInReviewBehavior", "value": "ERROR_IF_IN_REVIEW"}]])
         and ([.calls[] | .request.query // [] | .[] | .key] | index("changesNotSentForReview") == null)
         and ([.calls[] | select(.name == "commit") | .params[] | .name] == ["app", "edit"])
         and ([.calls[] | select(.name == "upload") | .request.body, .request.query] == ["{bundle}", [{"key": "uploadType", "value": "media"}]])
         and ([.calls[] | select(.name == "upload") | .params[] | select(.name == "bundle") | .type + " " + (.max | tostring)] == ["file 209715200"])
         and ([.calls[] | .params[] | select(.name == "app") | .pattern] | all(. == "^[a-zA-Z][a-zA-Z0-9_]*(\\.[a-zA-Z][a-zA-Z0-9_]*)+$"))
         and ([.calls[] | select(.name != "open") | .params[] | select(.name == "edit") | .pattern] | all(. == "^[0-9A-Za-z_-]{1,64}$"))
         and .credential.env == "GOOGLE_TOKEN" and .credential.header == "Authorization: Bearer {credential}"
         and .credential.mint_command == ["google-mint"] and .credential.mint_scopes == ["https://www.googleapis.com/auth/androidpublisher"]
         and .credential.mint == ["GOOGLE_ACCOUNT"] and .credential.not_secret == ["GOOGLE_ACCOUNT"] and .credential.bound == ["GOOGLE_ACCOUNT"]
         and (.credential.login.run | length) == 2 and (.credential.login.run[0] | test("^gws auth login --scopes https://www.googleapis.com/auth/androidpublisher$"))
         and .credential.login.run[1] == "gws auth export --unmasked"
         and .needs == [{"program": "gws", "env": "GWS_BIN", "install": ["install-gws"]}]' "$core/declaration.json" >/dev/null
  ok "the declaration is Google Play's base with seven calls (two GET reads; POST an edit, POST a bundle, PUT a release, POST a commit, DELETE an edit), every path an edit's, a release's status is the fixed draft with no status parameter, a commit's one query is fixed with no parameter for it and no call sends changesNotSentForReview, a bundle is the file alone as the body, the credential is a Bearer token minted by google-mint for the androidpublisher scope, and it needs gws, installed by install-gws" $?

  # The call's body being one file alone is API 10's, so the pack says so: a
  # yardr that reads less is told to upgrade, and not left to misread upload.
  grep -q '^api: 10$' pack.yaml
  ok "pack.yaml says api: 10, the number that added a call's body being one file" $?

  # -- the mint. A pack carries the program beside its declaration, and applying
  # it copies those bytes: the copy under the yard's sources is the pinned
  # google-mint, mode 0700, and the plan and source show give its sha256, which
  # is what the apply card puts before the operator.
  copy=$core/y/sources/google-play/google-mint
  [ -f "$copy" ] && [ "$(sha256 "$copy")" = "$pinned" ] && [ "$(mode "$copy")" = 700 ]
  ok "applying the pack copies google-mint, mode 0700, as pinned" $?
  yrun source show google-play >"$core/show.out" 2>&1
  grep -qF "mint: google-mint, the declaration's own (credential.mint_command): file $copy sha256 $pinned" "$core/show.out"
  ok "source show names google-mint as the declaration's own mint, with the pinned sha256" $?
  grep -qF "command credential.mint_command: google-mint, sha256 $pinned" "$core/apply.out" || yrun pack check "$here" 2>&1 | grep -qF "command credential.mint_command: google-mint, sha256 $pinned"
  ok "the plan the operator approves names google-mint with the pinned sha256" $?

  # -- the presets, as pack show prints them
  yrun pack show google-play >"$core/packshow.out" 2>&1
  grep -q '1\. read: ' "$core/packshow.out" && grep -q '2\. stage: ' "$core/packshow.out" &&
    awk '/1\. read: /{ r = 1; next } /2\. stage: /{ r = 2; next } r == 1 && /google-play:/ { read = $0 } r == 2 && /google-play:/ { stage = $0 }
         END { exit !(read ~ /google-play: tracks, track, open, abandon$/ && stage ~ /google-play: tracks, track, open, abandon, upload, release, commit$/) }' "$core/packshow.out"
  ok "pack show prints the two presets, read granting tracks, track, open and abandon, stage granting those and upload, release and commit" $?

  # -- SETUP.md says what to enable, whose rights, which login, and what to try
  grep -q 'Google Play Android Developer API' SETUP.md && grep -q 'play.google.com/console' SETUP.md && grep -q 'Users and permissions' SETUP.md \
    && grep -q 'https://www.googleapis.com/auth/androidpublisher' SETUP.md && grep -q -e '--scopes' SETUP.md && grep -q 'gws auth export --unmasked' SETUP.md \
    && grep -q -e '--setup google-play' SETUP.md && grep -q 'yardr pack apply <pack dir>' SETUP.md \
    && grep -q 'yardr call google-play open app=<package>' SETUP.md && grep -q 'yardr call google-play tracks app=<package> edit=<edit>' SETUP.md && grep -q 'yardr call google-play abandon app=<package> edit=<edit>' SETUP.md
  ok "SETUP.md names the API to enable, the Play Console permission, the login with the androidpublisher scope and --scopes, the export, the setup card, the apply, and the first try: open, tracks, abandon" $?
  # What a commit of a draft does about review is not known (README.md), so SETUP.md
  # has the first one made by hand on the internal testing track with the
  # Publishing overview looked at before and after, and commit granted only then.
  # Both docs carry Google's own sentence on the query the commit sends, that with
  # nothing in review it "will continue and send the new changes for publishing":
  # the pack cannot keep a commit from sending, and the operator is told so.
  grep -q 'yardr call google-play release app=<package> edit=<edit> track=internal ' SETUP.md && grep -q 'Publishing overview' SETUP.md \
    && grep -q 'grant `commit` only after the first commit' SETUP.md && grep -q 'Make the first one by hand' SETUP.md \
    && grep -q 'will continue and send the new changes for publishing' SETUP.md && grep -q 'will continue and send the new changes for publishing' README.md
  ok "SETUP.md has the first commit made by hand on the internal testing track (track=internal) with the Publishing overview looked at, and commit granted only after it, and SETUP.md and README.md say Google's words on what the commit sends" $?
  # That release line names the release too, as the Console would title it, so
  # that the operator sees `name` where the first release is made.
  grep -q '^   yardr call google-play release app=<package> edit=<edit> track=internal version=<versionCode> notes="What is new." name="207 (0.1)"$' SETUP.md
  ok "SETUP.md's release line, step 7, gives name=\"207 (0.1)\" beside the notes" $?

  # -- the grants SETUP.md teaches, run as written. They are read out of
  # SETUP.md and not copied here: a copy would pass whatever SETUP teaches, and
  # --preset is refused for a pack applied from a directory. The card of
  # SETUP.md grants the group reviewers, which a fresh yard has none of.
  grep -o 'source grant [^`"]*' SETUP.md >"$core/grants"
  if [ ! -s "$core/grants" ]; then
    echo "test: grant FAILED: SETUP.md teaches no source grant command"
    fail=1
  elif ! yrun group add reviewers --runner manual >"$core/out" 2>&1; then
    echo "test: grant FAILED: the group of the card could not be made: $(tail -c 300 "$core/out")"
    fail=1
  else
    while IFS= read -r cmd; do
      # A grant is plain words, so $cmd is split on purpose. Its stdin is
      # /dev/null so that it cannot read the rest of the list.
      # shellcheck disable=SC2086
      if yrun $cmd </dev/null >"$core/out" 2>&1; then
        echo "test: grant ok (yardr $cmd)"
      else
        echo "test: grant FAILED: yardr refused 'yardr $cmd', which SETUP.md teaches: $(tail -c 300 "$core/out")"
        fail=1
      fi
    done <"$core/grants"
    # What those grants gave: read as the word for the read calls, and every
    # update by its name; the three that only stage are the stage preset's.
    yrun source grants --json >"$core/grants.json" 2>&1
    jq -e 'length > 0
           and ([.[] | .kinds | to_entries[]] | all((.key == "read" and .value == "read") or (.key | IN("open", "abandon", "upload", "release", "commit")) and .value == "update"))
           and ([.[] | .kinds | has("read")] | any) and ([.[] | .kinds | has("open")] | any) and ([.[] | .kinds | has("abandon")] | any)
           and ([.[] | .kinds | has("upload")] | any) and ([.[] | .kinds | has("release")] | any) and ([.[] | .kinds | has("commit")] | any)' "$core/grants.json" >/dev/null
    ok "SETUP.md's grants give read as read and open, abandon, upload, release and commit as updates, nothing else" $? "$(head -c 300 "$core/grants.json")"
  fi

  # -- the calls, through the real yardr against the stand-in. The operator's
  # copy is the declaration with its base replaced: the real one is https and
  # Google's. The paths stay Google's own, so that the requests the stand-in sees
  # are shaped as the service's.
  mkdir -p "$core/mine"
  # The files the declaration names stand beside it: the mint, and the install
  # its needs names for gws.
  cp "$here/google-mint" "$here/install-gws" "$core/mine/"
  # The bundle over the call's 200 MiB, which yardr refuses before anything is
  # sent: a sparse file, so that the test writes nothing of it.
  dd if=/dev/null of="$core/big.aab" bs=1 count=0 seek=209715201 2>/dev/null
  : >"$core/requests"
  printf '{}\n' >"$core/answer.json"
  python3 -I testdata/standin.py "$core/port" "$core/requests" "$core/answer.json" "$core/h/token" 2>"$core/standin.err" &
  standin_pid=$!
  i=0
  while [ ! -s "$core/port" ] && [ "$i" -lt 200 ]; do sleep 0.05; i=$((i + 1)); done
  if [ ! -s "$core/port" ]; then
    echo "test: core FAILED: the stand-in did not listen: $(cat "$core/standin.err")"
    fail=1
  else
    site=http://127.0.0.1:$(cat "$core/port")
    sed "s|^base: .*|base: $site|" "$here/google-play.yaml" >"$core/mine/google-play.yaml"
    # The account is given as SETUP.md gives it: yardr source key, with the name
    # on its standard input, which the server writes into the source's env file.
    # It is an address, no secret. The token is minted by the test's own command.
    yrun source add "$core/mine/google-play.yaml" >"$core/add.out" 2>&1 \
      && printf 'GOOGLE_ACCOUNT=%s\n' "$account" | yrun source key google-play >>"$core/add.out" 2>&1 \
      && yrun source set google-play mint_command="$here/testdata/fake-mint" >>"$core/add.out" 2>&1 \
      && yrun source set google-play calls_per_hour=1000 >>"$core/add.out" 2>&1 \
      && yrun source set google-play updates_per_hour=1000 >>"$core/add.out" 2>&1
    ok "the operator's copy is added, the account given by source key and the test's own mint set" $? "$(tail -c 300 "$core/add.out")"

    # -- the file names no check call (SETUP.md says why: a check is a read call
    # without a parameter, and every call of Play needs an app and an edit), so
    # source check looks at the credential and sends nothing.
    : >"$core/requests"
    yrun source check google-play >"$core/check.out" 2>&1
    rc=$?
    [ "$rc" = 0 ] && grep -q 'names no check call' "$core/check.out" && [ ! -s "$core/requests" ]
    ok "source check sends nothing, since the file names no check call" $? "exit $rc: $(tail -c 300 "$core/check.out")"

    # A case file is sections, each opened by a line "=== name": args (the
    # call and its parameters, one word to a line; key=@testfile:<name> stands
    # for the fixture under testdata/, key=@tmpfile:<name> for the file the test
    # made under its scratch directory), answer (the stand-in's body; a line
    # "@name" stands for testdata/answers/name.json) and status (its HTTP
    # status, 200 if left out).
    for c in testdata/calls/*.case; do
      n=$(basename "$c" .case)
      d="$core/case_$n"
      mkdir "$d"
      awk -v dir="$d" '/^=== /{ name = substr($0, 5); f = dir "/" name; printf "" > f; next } { print >> f }' "$c"
      if [ -e "$d/answer" ]; then
        first=$(head -n 1 "$d/answer")
        case $first in
          @*) cp "testdata/answers/${first#@}.json" "$core/answer.json" ;;
          *) cp "$d/answer" "$core/answer.json" ;;
        esac
      else
        printf '{}\n' >"$core/answer.json"
      fi
      rm -f "$core/answer.json.status"
      [ ! -e "$d/status" ] || cp "$d/status" "$core/answer.json.status"
      : >"$core/requests"
      set --
      while IFS= read -r word; do
        case $word in
          *=@testfile:*) word="${word%%=@testfile:*}=$here/testdata/${word#*=@testfile:}" ;;
          *=@tmpfile:*) word="${word%%=@tmpfile:*}=$core/${word#*=@tmpfile:}" ;;
        esac
        set -- "$@" "$word"
      done <"$d/args"
      yrun call google-play "$@" --json >"$d/stdout" 2>"$d/stderr"
      status=$?
      {
        echo "--- requests"
        cat "$core/requests"
        echo "--- status"
        echo "$status"
        echo "--- stdout"
        if [ -s "$d/stdout" ]; then jq -S . "$d/stdout" 2>/dev/null || cat "$d/stdout"; fi
        echo "--- stderr"
        cat "$d/stderr"
      } | sed "s|$core|SANDBOX|g" >"$d/golden"
      check "call $n" "$d/golden" "testdata/calls/$n.golden"
    done
    rm -f "$core/answer.json.status"

    # Of all the requests the cases made: each is one of Google's documented
    # addresses for an edit, its tracks, its bundles or its commit, and no other
    # method or address. None is an address that rolls a release out or publishes.
    cat "$core"/case_*/golden >"$core/all.golden"
    grep -c '^GET ' "$core/all.golden" >/dev/null
    ok "the cases made reads" $?
    ! grep -E '^[A-Z]+ ' "$core/all.golden" | grep -vE '^(POST /androidpublisher/v3/applications/com\.example\.app/edits|GET /androidpublisher/v3/applications/com\.example\.app/edits/[0-9A-Za-z_-]+/tracks(/[A-Za-z0-9_:%-]+)?|POST /upload/androidpublisher/v3/applications/com\.example\.app/edits/[0-9A-Za-z_-]+/bundles\?uploadType=media|PUT /androidpublisher/v3/applications/com\.example\.app/edits/[0-9A-Za-z_-]+/tracks/[A-Za-z0-9_:%-]+|POST /androidpublisher/v3/applications/com\.example\.app/edits/[0-9A-Za-z_-]+:commit\?[A-Za-z=&_]+|DELETE /androidpublisher/v3/applications/com\.example\.app/edits/[0-9A-Za-z_-]+)$' | grep -q .
    ok "every request is an open, a read of the tracks, an upload of a bundle, a PUT of a track, a commit or a DELETE of an edit, at the documented address" $?
    # Every PUT carries only draft releases: the test's own cases include a
    # notes value and a name that look like JSON and a status argument, and none
    # may change it. A release has no key but its version codes, its notes and
    # its status, and a name where the call gave one: the cases without one
    # send none, and the one with one sends it.
    awk '/^[A-Z]+ \//{ m = $1 } m == "PUT" && /^  body: /{ sub(/^  body: /, ""); print }' "$core/all.golden" >"$core/puts"
    [ "$(grep -c . "$core/puts")" -gt 1 ] && jq -s -e 'all(.[]; (.releases | length) == 1 and all(.releases[]; .status == "draft" and ((keys | sort) | IN(["releaseNotes", "status", "versionCodes"], ["name", "releaseNotes", "status", "versionCodes"]))) and (keys | sort) == ["releases", "track"])
                                                       and ([.[] | .releases[] | has("name")] | any) and ([.[] | .releases[] | has("name") | not] | any)' "$core/puts" >/dev/null
    ok "every PUT ($(grep -c . "$core/puts")) is one release with the status draft and nothing else of the release but its version codes and notes, and a name where the call gave one" $?
    # Every commit asks the one query and no other, whatever else the cases tried:
    # a commit left without it would cancel a review in progress.
    commits=$(grep -c '^POST .*:commit' "$core/all.golden")
    [ "$commits" -gt 0 ] && [ "$(grep -c '^POST .*:commit?changesInReviewBehavior=ERROR_IF_IN_REVIEW$' "$core/all.golden")" = "$commits" ]
    ok "every commit ($commits) asks changesInReviewBehavior=ERROR_IF_IN_REVIEW and no other query" $?
    # And no request of any call carries changesNotSentForReview. Google takes it
    # only from an app whose last update was rejected and refuses it from any
    # other with a 400, so a commit that always sent it would stage nothing for an
    # app in good standing (README.md). Only the request lines are looked at: a
    # case that names the flag as an argument shows it in its refusal.
    ! grep -E '^[A-Z]+ /' "$core/all.golden" | grep -q 'changesNotSentForReview'
    ok "no request of any case carries changesNotSentForReview" $?
    ! grep -E '^  (accept|content-type|user-agent): ' "$core/all.golden" | grep -vE '^  (accept: application/json|content-type: (application/json|application/octet-stream)|user-agent: yardr)$' | grep -q .
    ok "every request asked for JSON, sent JSON or a raw bundle where it had a body, and named yardr as its User-Agent" $?
    ! grep -q 'auth: WRONG\|auth: missing' "$core/all.golden"
    ok "every request carried the minted token as a Bearer" $?
    # The upload is the file's bytes as they stand: the one bundle the cases
    # send is 1028 bytes, and the stand-in's digests of what arrived are the
    # file's own, which it answered, so the answer's sha256 is held to the file.
    want=$(sha256 testdata/app.aab)
    grep -q "^  body: raw size=1028 sha256=$want\$" "$core/case_upload/golden" && grep -q '^  content-type: application/octet-stream$' "$core/case_upload/golden" \
      && jq -e --arg want "$want" '.versionCode == 43 and .sha256 == $want' "$core/case_upload/stdout" >/dev/null
    ok "the upload is the bundle's own bytes as application/octet-stream, and the sha256 Google answers is the file's" $?

    # -- what the calls handed the mint: the account, and a scope, which for
    # this credential is the empty string (google-mint needs the key, and ignores
    # its value: Google's token narrows by the gws grant, not by call). The yard
    # keeps a minted token in memory by credential and scope, so the mint runs
    # once and not for each call.
    [ -s "$core/h/mint.in" ] && jq -s -e --arg a "$account" 'all(.[]; .inputs == {"GOOGLE_ACCOUNT": $a} and (.scope | type) == "string")' "$core/h/mint.in" >/dev/null
    ok "the mint was handed the account alone, an address, and the scope key google-mint reads each time" $? "$(head -c 300 "$core/h/mint.in")"

    # -- the token is in no file of the yard, and in no output
    kill "$standin_pid" 2>/dev/null
    standin_pid=
    leaks=$(grep -rlF -e "$token" "$core/y" 2>/dev/null)
    [ -z "$leaks" ]
    ok "the token is in no file of the yard" $? "found in: $leaks"
    ! grep -qF -e "$token" "$core/add.out" "$core/all.golden" "$core"/case_*/stdout "$core"/case_*/stderr
    ok "the token is in no output of the yard's commands" $?
  fi
fi
[ -z "${standin_pid:-}" ] || { kill "$standin_pid" 2>/dev/null; standin_pid=; }
