# google-play

Google Play as a source. A yard can open an edit of an app, read its tracks, upload a bundle from a file, put it on a track as a draft release with release notes, and commit the edit, as `yardr call google-play ...`. The commit saves the draft into the Play Console, where a person rolls it out. The pack has no call that rolls a release out or changes a store listing. It cannot hold a commit's changes back from Google's review, and "What a commit does about review" below says what is known of that.

**Not tried end to end against Google Play.** The pack was built from Google's API pages and run against a stand-in. One read-only `tracks` request was made for one app on 1 December 2026; no write has been made. "What was checked" lists what remains open, and the first real release is the real check.

The credential is a token minted for each call from a gws login, as the four google packs of yardr do it. No service-account key is stored anywhere. The pack carries two programs: `google-mint`, which needs `gws` and `curl` on the `PATH` of the yard's server, and `install-gws`, which the declaration's `needs` names so that a yard without gws is told and can install it. [SETUP.md](SETUP.md) lists what the operator sets up. `.yardr/test` runs `yardr pack check` and this pack's `test`.

| file | what it is |
| --- | --- |
| `pack.yaml` | the pack: kind `source`, the source it declares, two suggested presets (`read`, `stage`) |
| `google-play.yaml` | the source: Google's Play Developer API v3, one Bearer token, seven calls |
| `google-mint` | the program: a byte-for-byte copy of the mint the google packs of yardr bring (below) |
| `install-gws` | the program the declaration's `needs` names to install gws: a byte-for-byte copy of the install the google packs of yardr bring (below) |
| `SETUP.md` | what the operator does: the API, the Play Console rights, the login, the pack, the card, the grants, a first try |
| `test`, `testdata/` | the pack's tests, a stand-in for Google, its fixtures and the goldens |

## The calls

Every call takes `app`, the package name. Every call but `open` takes `edit`, the id `open` answers. `read` grants the two reads together. The five updates are granted each by its name, and the presets in `pack.yaml` name them.

| call | kind | takes | answers |
| --- | --- | --- | --- |
| `open` | update | `app` | `id` and `expiryTimeSeconds` of a new edit: a copy of what is live that nobody sees until it is committed. |
| `tracks` | read | `app`, `edit` | `tracks`: every track, those with no release too, each with its releases. |
| `track` | read | `app`, `edit`, `track` | one track and its releases. |
| `upload` | update | `app`, `edit`, `bundle` | `versionCode` and `sha256` of the bundle Google read. The bundle is a local file, at most 200 MiB. |
| `release` | update | `app`, `edit`, `track`, `version`, `notes`; `language`, `name` | the track, with the draft release on it. |
| `commit` | update | `app`, `edit` | the edit's `id`. |
| `abandon` | update | `app`, `edit` | an empty object. |

A call's answer is kept as Google gives it, within yardr's bound of 64 KB. `release` puts one draft release on the track: the `version` code `upload` answered, and `notes` in `language` (`en-US` unless given), at most 500 characters. That bound is the pack's: the pages read do not state Google's own. `track` is `production`, `beta` for open testing, `internal` for internal testing, `alpha` for the closed testing track of a new app, another closed testing track's own name, or a form factor's `prefix:name` such as `wear:production`. `tracks` lists the names an app has, so read them there rather than guess.

A release's title in the Play Console is its `name`. Given, it is sent as the release's `name`: free text of at most 100 characters. As with the 500 of the notes, the bound is the pack's, since no page read gives Google's own. Left out, no name is sent, and Google makes the title from the bundle's version name alone: `0.1` for a bundle whose version name is 0.1. A release made in the Console was seen titled with the version code first, `200 (0.1)`. To title a draft that way, write it: `name="207 (0.1)"` for version code 207 and version name 0.1. The pack does not derive a title from the bundle. Google does not require a name to be unique, and its Console help says: "The release name is used only in Play Console and is not visible to users."

## What a commit does about review

The pack stages a draft and saves it. It rolls nothing out, and it cannot keep Google from starting a review. The first plan for the pack said it could. This section says what holds, why the plan changed, and what is still open.

What holds, and what the test holds:

1. The declaration has no call that rolls out. `release` is one `PUT` of a track whose body writes the status as the fixed string `draft`, and no parameter can change it. The pack has no `userFraction`, no country targeting and no other status. Google's discovery document says of `draft`: "The release's APKs are not being served to users."
2. yardr refuses an argument a call does not declare before anything is sent, so `status=completed` on `release` and `changesNotSentForReview=true` on `commit` send nothing.
3. `commit` sends one query, `changesInReviewBehavior=ERROR_IF_IN_REVIEW`. Left out, Google takes `CANCEL_IN_REVIEW_AND_SUBMIT`: cancel a review already in progress, then send all the changes for publishing. `ERROR_IF_IN_REVIEW` refuses where that one cancels. With changes already in review Google answers 400 (the page's sample names `CHANGES_ALREADY_IN_REVIEW`), the edit stays valid, and nothing is cancelled. Google's description of it goes on: "If there aren't any changes in review, then this will continue and send the new changes for publishing." So the query keeps a commit from cancelling a review, and does not keep it from sending.
4. The test runs every case against a stand-in. Every `PUT` it saw is one release with the status `draft`, every commit asked that one query, no request carried `changesNotSentForReview`, and every request is at one of Google's documented addresses.

The first plan had `commit` send `changesNotSentForReview=true`, to keep the edit's changes unsent until a person sends them from the Console. Google's page for the parameter says: "When a rejection happens, the parameter will make sure that the changes in this edit won't be reviewed until they are explicitly sent for review from within the Google Play Console UI." Google's Play Console help says the same from the other side, with one example of an app whose changes go unsent: after a rejected update, "your changes aren't sent for review automatically". Four vendors that publish to Play for their users report what the live API does with the parameter. None is Google, and the pack has tried none of it (read on 30 November 2026):

- Codemagic's knowledge base: an app whose update was rejected gets "Changes cannot be sent for review automatically. Please set the query parameter changesNotSentForReview to true." An app in good standing gets "Changes are sent for review automatically. The query parameter changesNotSentForReview must not be set." Its docs say "Beware, this parameter should not always be true."
- Appcircle's docs: "Only use true if your app/track is in a rejected state. Otherwise, leave it unset or false, so the changes can be sent for review automatically."
- Ionic's Appflow forum, a staff answer: the first message "will be shown when Google Play previously rejected an app update".
- The tracker of the Jenkins Google Play Android Publisher plugin (JENKINS-65815): the same first message, for an app in a rejected state.

If that holds, a commit that always sent the parameter is refused with a 400 by an app in good standing, the usual state in the vendors' pages, and stages nothing. In that state Google sends a commit's changes for review itself, and no query of `edits.commit` holds them back. So the pack sends none. For an app whose last update was rejected, a commit without it is refused too, and the pack has no call that sets it. A person clears that state in the Play Console first.

What is still open is what a commit of this edit starts. The edit holds one draft release and its bundle. Google's Tracks guide ends its draft flow in a plain commit and says the draft "can now be inspected and rolled out via the Google Play Console or the API". Google's description of the query the pack sends says that with nothing in review the commit "will continue and send the new changes for publishing". No page read says what that means for a draft, whether it starts a review, or whether it sends along what the Console holds under "Changes not yet sent for review" (Google's help lists store listing updates, country targeting, app content and store settings). Two things limit the harm if a commit does either. A draft is served to nobody until a person rolls it out. And the Publishing overview lets a person move changes in review back to "Changes not yet sent for review", though Google's help adds that they "may still be subject to review". So the first commit is made by hand, on the internal testing track, where Google's help says updates "are not subject to reviews" (it names two exceptions: an app's first release, and the next submission after a rejection), with the Publishing overview looked at before and after. SETUP.md, step 7, has it. The grant of `commit` comes after.

The pack cannot narrow the account either. The login is the yard's whole Google access, and the account has whatever rights the Play Console gave it. The declaration is the fence: a process that mints a token from the same login could do more. That is true of every google pack.

Google's Edits page adds three rules that show up in use. A user has one edit open at a time, so `open` drops the edit this account already had. A commit by anyone, and any change made in the Play Console, drops every other open edit of the app. And the API changes an app that already has a release: the first upload of an app is made in the Console.

## The mint

`google-mint` is a byte-for-byte copy of `packs/google-drive/google-mint` in the yardr repository at commit `4a66df003`. The four google packs there carry the same bytes, and yardr's own test (`TestGoogleMintCopiesAgree`) holds those four to one text. That test does not see this fifth copy. So `./test` holds this one to the sha256 pinned in `testdata/google-mint.sha256`, with a comment naming where it came from.

The cost is a manual step. When the mint changes in yardr, copy the new file over `google-mint`, read the change, and put its sha256 and the commit in `testdata/google-mint.sha256`. Until then this copy runs the old mint, which is what the test says.

The mint is the operator's to replace: a `mint_command` set on the source wins over the pack's. The test does that, with `testdata/fake-mint`, because the yard hands a mint nothing of its environment but `PATH`, `HOME`, `USER` and `LOGNAME`. The real mint trades a refresh token for an access token at Google and cannot be pointed at a stand-in from there. So the tests never run it. What they hold is its bytes, and that the apply copies those bytes under the yard, mode 0700, with the sha256 the card shows.

`install-gws` is the install the declaration's `needs` names for gws (`GWS_BIN` may name another copy), so a yard without gws is told by `yardr doctor` and the setup card, and `yardr pack install google-play` installs it. It is a byte-for-byte copy of `packs/google-mail/install-gws` in the yardr repository at commit `0a7ea031c`, and the four google packs there carry the same bytes. `./test` holds it to the sha256 in `testdata/install-gws.sha256` as it holds the mint, at the same manual cost when yardr's changes. `curl`, which the mint needs too, is not a need of the declaration: a need carries an install, and `google-mint` already fails in one line without `curl`.

Left out on purpose: a service-account key as the credential, which would be a long-lived key in the yard, and the hosted yard's mint, whose OAuth client would need the `androidpublisher` scope allowed, which is Google's verification to pass.

## What was checked

- Google's Play Developer API pages, read on 30 November 2026: the discovery document (`https://www.googleapis.com/discovery/v1/apis/androidpublisher/v3/rest`, revision 20261130) for every address, parameter, field and enum used; the reference pages for `edits.insert`, `edits.delete`, `edits.commit` (updated 18 March 2026), `edits.tracks` `list`, `get` and `update`, and `edits.bundles.upload`; and the guides "Edits", "Tracks" (its "Draft releases" section is what `release` does) and "Uploading Files". The head of `google-play.yaml` says what held and what differs from the first plan for the pack.
- A release's `name`, read again on 5 December 2026: the discovery document (revision 20261203), the reference page for `edits.tracks`, the Tracks guide's draft example, and the Play Console help "Prepare and roll out a release" (`support.google.com/googleplay/android-developer/answer/9859348`). The reference page's words for it are "The release name. Not required to be unique. If not set, the name is generated from the APK's versionName. If the release contains multiple APKs, the name is generated from the date." The discovery document says the same, with `version_name`. None of those pages gives it a length. The goldens of `release` and `release-name` hold the two calls: the first sends no name and the second sends one.
- Google's Play Console help page on user permissions (`support.google.com/googleplay/android-developer/answer/9844686`), read on 30 November 2026: where to invite a user, and the names of the two release rights SETUP.md gives.
- Google's Play Console help page "Publishing overview" (`support.google.com/googleplay/android-developer/answer/9859654`) and the Android Developers Blog post of 24 January 2023 on controlling when changes are sent for review, read on 30 November 2026: what waits under "Changes not yet sent for review", the rejected-update example, and that updates on the internal testing track "are not subject to reviews".
- The four vendor pages named under "What a commit does about review", read on 30 November 2026. They are all the pack knows of how the live API answers `changesNotSentForReview`.
- `gws auth login --help` of gws 0.22.5, run on 30 November 2026: `--scopes` takes comma-separated custom scopes. No login was run.
- The declaration and every call, through the real yardr in a scratch yard against a stand-in (`testdata/standin.py`): the pack applies from its directory, each call is made with `yardr call`, and what each sent is in a golden: method, path and query as they arrived, headers, the JSON body, and for the upload the raw body's size and sha256 with `application/octet-stream`. Calls the declaration turns away show as no request at all: a package name that is no package name, an edit id with a slash or a colon in it, a track with a path in it, a version that is no number, a bundle over 200 MiB or missing, a status or a fraction on `release`, and the commit's queries as arguments.
- The stand-in answers the shapes in Google's pages. For an upload it answers the sha1 and sha256 of the bytes it received, so that the test holds the answer to the file's own digest.
- The grants SETUP.md teaches, run as written, and the two presets as `pack show` prints them.
- The setup card of SETUP.md, asked as a crew member in a scratch yard on 30 November 2026 (yardr build `7e16228e8164`) against the pack applied from a clean checkout: it is accepted, offers the two presets and the account, and shows the pack's login line. Asked by the operator, it is refused as needless, since the operator types the same steps.
- That a source with no `check` is sent nothing by `yardr source check`: read in yardr's docs and its declaration parser, which refuses a check that is an update or takes a parameter. The pack has none for that reason.
- The track names `production`, `beta`, `alpha` and `internal`, read from a live `tracks` answer of one app on 1 December 2026, the first live try of the connector.
- A yard without gws, in a scratch yard on a `PATH` with no gws, brew or npm, on 2 December 2026 (yardr build `f43d08d4c345`): the plan names `install-gws` with its sha256, `yardr doctor` says gws is not on this machine, and `yardr pack install google-play` runs `install-gws`, which stops in one line for want of Homebrew or npm. The install itself was not run, since it fetches gws from the network, and the setup card was not asked.

**Not checked: a live Play Console.** The stand-in follows Google's pages, not Google's answers. The first release is the real check. Look at:

- the login. `gws auth login --scopes` with the Play scope and the other packs' scopes, whether gws takes it as the pack's SETUP.md says, and what `gws auth status` then lists.
- that the API is enabled in the right project and the account has the right rights. The fixture for a refusal is shaped after Google's standard error body and made up. yardr prints only the status Google answered, not its message.
- `open` with an empty body, and that the id it answers is what the other calls take.
- the upload as a simple upload, `uploadType=media`, with the bundle as the whole body. Google's "Uploading Files" page offers it for "smaller files, for example, 5 MB or less" and recommends resumable upload for most applications. The method's own entry in the discovery document lists both. A bundle of 22 MB goes in one request here, which a declared call cannot do any other way, under yardr's five minutes where Google advises two. A link that breaks mid-upload means the call is made again from the start.
- a draft release on a track that already has a release: the body names only the new version, as Google's draft example does, and whether Google keeps the older release as it was.
- a form factor track such as `wear:production`. yardr sends the colon as it stands in the path, and how Google's front end reads a colon in the last segment of a path was not tried.
- the bounds the pack sets and the pages do not state: 500 characters of notes, 100 of a release name, 255 of a package name, and the 200 MiB of a bundle. The discovery document gives the upload method a larger maximum, 50 GiB.
- the commit: that `changesInReviewBehavior=ERROR_IF_IN_REVIEW` alone is accepted for an app in good standing, that a commit with no change in review lands the draft in the Console as a draft, and what review it starts, if any, of the draft or of what the Console holds unsent. Google's description of the query and the vendors' reports are what is known of the live API, and no vendor is Google. The first commit, by hand (SETUP.md, step 7), answers it.
- that the draft shows in the Console as a draft with its notes, and that sending it for review there works as usual.
- that a `name` is the draft's title in the Console as it was sent: the stand-in shows the body alone, and no release had been made with a name when this was written.

## Limits

yardr's own limits are per caller: 60 calls of a source an hour, 10 of them updates. A release takes four updates (`open`, `upload`, `release`, `commit`), so two releases an hour fit. `yardr source set google-play updates_per_hour=<n>` raises it. Google's own quota for the API was not read.

## The tests

Run `./test` in this directory, or `sh .yardr/test` from the repository, which also runs `yardr pack check`. The test needs `jq`, `python3` and `yardr`, and fails if any is missing instead of skipping. It needs no network and no secret, never touches Google, and takes a few seconds. It has two parts:

1. The pins: `google-mint` is the file `testdata/google-mint.sha256` names, `install-gws` is the file `testdata/install-gws.sha256` names, and both are executable.
2. The real yardr in a scratch yard. It applies the pack from this directory and reads the declaration back (`testdata/declaration.golden`), checks the copy of `google-mint` the apply makes, the presets and what SETUP.md says, runs the grants SETUP.md teaches exactly as written, and makes every case of `testdata/calls/*.case` through `yardr call` against the stand-in, which answers the fixtures of `testdata/answers`. Then it holds all the requests together to the checks above. The token is a made-up string, new for each run and printed by `testdata/fake-mint`. The test holds it to the stand-in, and out of every file of the yard and every output.

`UPDATE_GOLDEN=1 ./test` writes the goldens again from what the programs print. Read the diff before you keep it.
