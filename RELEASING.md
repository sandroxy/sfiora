# Releasing Sfiora

`plugin.json` declares the product version being prepared. A release candidate
identifies one concrete set of files for that version. After publication, the
consumer repository records the public files as its stable dependencies.

Use the browser for GitHub Release uploads, manual workflow runs, and Central
Portal publication. HBuilderX publishes the accepted UTS module. Local `gh`
installation and a Central API token are not required for these routes.

## Workflow

1. Check the [development environment](DEVELOPMENT.md#environment) and finalize [package documentation](#documentation).
2. [Build and record](#build-and-snapshot) one candidate with its exact artifact hashes.
3. Complete [consumer acceptance](#consumer-acceptance) against those files.
4. [Tag the accepted source](#tag-and-publish), then publish to [GitHub](#github-release), [Maven Central](#android--maven-central), [npm](#react-native--npm), and [DCloud](#uniapp--dcloud).
5. [Record the public files](#public-verification) as the stable consumer dependencies.

## Release states

- Platform directories under `dist/` contain the release files. Their
  filenames are not acceptance evidence.
- `dist/candidate.json` records the current set using paths relative to
  `dist/`, binding every file to its byte length, SHA-256, source commit,
  artifact-set digest, and candidate id. It does not copy the artifacts.
- Clean, signed output with verified provenance has state `candidate`.
  A dirty, unsigned, or unpromoted iOS build uses the same manifest with state
  `rehearsal`; it can test the pipeline but cannot be accepted or published.
- A public stable release exists only after the channel-specific artifacts below
  are published with the accepted bytes. The full candidate also includes local
  verification files; it is not a GitHub upload list. The separate
  `integrated-plugins` repository then pins their public URLs and hashes in
  `verification/stable-lock.json`.

Never use a bare version number to choose local bytes and never overwrite a
published version. Rebuilding a rejected, still-unpublished version replaces
the current manifest; changed bytes or a new source commit change its candidate
id and invalidate previous acceptance results.

## Documentation

The root Chinese and English READMEs introduce the product and link to consumer
guides. Keep their platform coverage, distribution links, and behavior
descriptions aligned. Native and adapter READMEs describe complete integration,
request/result semantics, lifecycle handling, and platform limits. Public
documentation must follow the shipped APIs and must not depend on a business
host or an internal test page.

Keep product-version literals in `plugin.json`, package manifests, changelogs,
and release records; use `<version>` in stable installation examples. Framework
and operating-system requirements remain explicit in consumer documentation.
Historical archive-naming notes may name versions to distinguish the immutable
filenames that users actually download.
Maintain release notes once in `CHANGELOG.md`. Packaging copies that file into
RN and legacy packages as `CHANGELOG.md`, and into the UTS package as
`changelog.md`. The UTS `readme.md` is copied from `adapters/uniapp/README.md`;
edit its source rather than a generated consumer or a second market-only guide.

Before recording a release candidate, finalize its changelog entry and remove
the pending-release label. Summarize observable behavior, including UI changes,
and check the actual release date when publication completes. Run
`ruby scripts/verify-documentation.rb` and follow the source-check and example
validation instructions in [DEVELOPMENT.md](DEVELOPMENT.md).

Finalize packaged documentation before recording a candidate. Documentation
inside an npm tarball or UNI ZIP is part of that artifact's identity. Updating
it requires new adapter packages, a new candidate, and matching automated
consumer results. Native artifacts with unchanged inputs may be reused through
the existing reuse workflow. Additional device checks follow actual executable
changes and risks; do not discard previous physical test observations solely
because wording changed or copy an old acceptance receipt to a new candidate.

After publication, ordinary documentation corrections can be committed to the
default branch. They must not move a public tag, replace release files, or
rebuild an already published version. Registry documentation embedded in a
package remains the copy shipped with that version.

## Build and snapshot

Start from a clean commit whose `plugin.json` version has no local or `origin`
tag, with packaged documentation finalized. Formal Android output requires
`SFIORA_SIGNING_KEY`. The public Swift Package is binary, so iOS uses a
two-commit handoff: build the XCFramework once
from the clean source commit, then record those exact bytes in `Package.swift`.
During that first commit, keep the previous published binary version/checksum
in `Package.swift`; never assign the previous checksum to the next version.
Source checks and CI use `verify-release-metadata.sh --allow-pending-ios` for
this handoff. The default check and formal candidate preparation remain strict:
they require the current version and its actual archive checksum.

```sh
export SFIORA_IOS_SOURCE_COMMIT="$(git rev-parse HEAD)"
./scripts/package-native-ios.sh
export SFIORA_IOS_ARCHIVE="$(pwd)/dist/native-ios/sfiora-<version>.xcframework.zip"
export SFIORA_IOS_SHA256="$(swift package compute-checksum "${SFIORA_IOS_ARCHIVE}")"
```

Update the binary target URL and checksum in `Package.swift`, run the metadata
checks, and commit that release metadata without changing the inputs listed in
[`native-input-digest.rb`](scripts/native-input-digest.rb). Then promote the
already-built archive while preparing the complete native release:

```sh
SFIORA_IOS_ACCEPTED_XCFRAMEWORK_ZIP="${SFIORA_IOS_ARCHIVE}" \
SFIORA_IOS_ACCEPTED_XCFRAMEWORK_SHA256="${SFIORA_IOS_SHA256}" \
SFIORA_IOS_ACCEPTED_SOURCE_COMMIT="${SFIORA_IOS_SOURCE_COMMIT}" \
  ./scripts/prepare-native-release.sh
./scripts/package-react-native.sh
./scripts/package-uniapp.sh
./scripts/package-uniapp-legacy.sh
./scripts/verify-react-native.sh
./scripts/verify-uniapp.sh
./scripts/verify-uniapp-legacy.sh
./scripts/prepare-release-candidate.sh
```

The last command prints the absolute `dist/candidate.json` path. It validates the
native manifest, checksum sidecars, adapter identities, embedded-native
provenance, and the unchanged iOS source lineage before recording the existing
files. A locally rebuilt iOS archive that was not promoted with all three
accepted-binary values can only produce a rehearsal.

Successful recording removes older versioned files only from the selected
filename families. It retains selected files, the current version, and the
latest canonical local Git tag's version. Unknown files, symbolic links, and
historical self-contained candidate directories remain untouched; those older
candidates remain readable. A tag is a local retention boundary, not proof of
publication to every registry.

When a rejected candidate's native inputs are unchanged, reuse those exact
bytes before overwriting any of its files or repackaging adapters:

```sh
ruby scripts/reuse-native-artifacts.rb --candidate "$(pwd)/dist/candidate.json" --plan
./scripts/prepare-native-release.sh \
  --reuse-candidate "$(pwd)/dist/candidate.json" --reuse android --reuse ios \
  --signature-fingerprint "<existing-public-key-fingerprint>"
```

Select only the unchanged groups; other groups are rebuilt. Existing artifacts
at their destination are verified in place. Android reuse verifies signatures
with the existing public key; rebuilding Android still requires signing
credentials. Then package and verify the adapters and record the new candidate
as above. Native reuse does not carry forward acceptance results.

[`release-policy.json`](release-policy.json) is Sfiora's machine-readable
release contract. Candidate creation and the publication gate require an exact
match for the product id, source repository, qualification fields, artifact
roles, and automated/manual acceptance matrix.

For pipeline work only, `--allow-dirty` and `--allow-unsigned` produce a
`rehearsal`. The state is derived from the actual source and signing evidence;
the flags do not make an ineligible build acceptable.

## Consumer acceptance

In a clean checkout of `integrated-plugins`, execute every automated target in
the candidate. Each isolated host must consume the final package bytes.
Record each declared NFC device target as `passed`, `pending`, or `failed`
based on actual testing; keep commands and scenarios in the test repository.
Further interaction checks follow changed behavior and known risks.

Generated receipts stay in the test repository's ignored output directory.
The publication gate requires passing automated results and device statuses
for the exact candidate. The publisher reviews actual NFC behavior and known
issues before deciding to release.

## Tag and publish

After acceptance, confirm that HEAD matches the candidate's recorded source
commit, then create one annotated tag on it. Do not rebuild after tagging.

```sh
git tag -a "<version>" -m "Sfiora <version>"
./scripts/verify-publish-candidate.rb \
  --candidate /absolute/path/to/candidate.json \
  --acceptance /absolute/path/to/accepted-receipt.json
```

The gate requires a clean worktree, an annotated version tag pointing to the
candidate source commit, a clean accepted verifier receipt, and byte-for-byte
matching artifacts. Its output lists the full accepted set across all channels.
`publish-accepted.rb` repeats this gate and prints only the selected channel's
files and manual steps. It does not upload, publish, authenticate, install tools,
or require a Central API token:

```sh
./scripts/publish-accepted.rb \
  --candidate /absolute/path/to/candidate.json \
  --acceptance /absolute/path/to/accepted-receipt.json \
  --channel github
# Other channels: npm, maven, uniapp.
```

If publication tools change after the tag was pushed, keep the tag, candidate,
receipt, and packaged files unchanged. Run the updated tools with `--source`
pointing to a separate clean checkout of that tag. For example:

```sh
git worktree add --detach /absolute/path/to/release-source "<version>"
./scripts/publish-accepted.rb \
  --source /absolute/path/to/release-source \
  --candidate /absolute/path/to/candidate.json \
  --acceptance /absolute/path/to/accepted-receipt.json \
  --channel github
```

The selected source must still be clean, with HEAD and the annotated tag both
equal to the accepted candidate commit. `--source` also applies to
`verify-publish-candidate.rb`; it does not waive source or artifact checks.
Remove the temporary checkout when it is no longer needed.

### GitHub Release

Push the annotated tag, then create its Release in the browser. Use a short
consumer-facing summary and link to the tag's `CHANGELOG.md`. Upload these eight
accepted files initially:

- `sfiora-<version>.xcframework.zip`
- `sfiora-native-<version>.json`
- `sfiora-react-native-<version>.tgz` and its `.sha256`
- `sfiora-uniapp-<version>.zip` and its `.sha256`
- `sfiora-uniapp-legacy-<version>.zip` and its `.sha256`

The npm package identity remains `@sandrox/sfiora`; the GitHub archive name is
independent of the registry's download filename. To rename an accepted archive,
place a byte-identical copy with the public name beside the accepted tarball and
write its `.sha256` using the same digest and the new filename. Keep the original
candidate files and receipt unchanged. `publish-accepted.rb` verifies the copy's
size, hash, and sidecar before listing it. Upload the new pair, verify the public
downloads, and update maintained download references before removing the old
Release attachments. This does not require another npm publication.

From 1.1.0, the default UNI archive is the UTS module shared by classic uni-app
and uni-app x; the `-legacy` archive is the classic native plugin. The published
1.0.0 files retain their original names: `sfiora-uniapp-1.0.0.zip` for legacy and
`sfiora-uniapp-uts-1.0.0.zip` for UTS.

The local Maven ZIP goes to Central Portal. Android AARs and their sidecars are
added by the mirror workflow after Maven Central publication. The XCFramework
sidecar and native `SHA256SUMS` remain local verification files; the public
native JSON and Swift Package already pin the relevant hashes. Do not upload
the full `dist/` directory or mistake candidate roles for channel destinations.

### Android / Maven Central

After 1.3.0, each module supplies five signed files (AAR, POM, Gradle metadata,
sources and Javadoc) with MD5, SHA-1 and SHA-256 checksums for the files only.
The signed ZIP contains 50 files. Older versions retain the original checksums
on both payloads and signatures. The JDK 17 doclet generates searchable pages
for both Java modules. Check the Gradle sources and Javadoc variants, offline
links, search and licenses when changing the documentation tooling.

The Maven instructions report the accepted ZIP's file count, uncompressed
size and archive size. Compare them with the publishing organization's monthly
file, size and release allowances in Usage Center, including other plugins.

In Central Portal, upload the accepted `sfiora-<version>-maven.zip` in
user-managed mode and use `sfiora-<version>` as the Deployment Name. The bundle
contains the signed `io.github.sandroxy:sfiora` and `io.github.sandroxy:sfiora-ui`
publications. Publish after portal validation; do not rebuild or re-sign it.

After both coordinates are publicly available, run **Mirror Android AAR** from
the updated default branch with the release `version`. It checks out that
annotated tag, downloads both AARs from Maven Central, verifies their sizes and
SHA-256 against the accepted native JSON, and attaches both AARs and sidecars to
the public Release. It refuses existing asset names and never replaces files.
If a run is interrupted, inspect the existing mirrors before retrying.

### React Native / npm

After the GitHub Release and Maven Central publications are available, configure
the npm package's Trusted Publisher for GitHub Actions: owner `sandroxy`,
repository `sfiora`, workflow filename `publish-npm.yml`, with direct
`npm publish` allowed. See the [npm configuration guide](https://docs.npmjs.com/trusted-publishers/).

Run **Publish npm** from the updated default branch with the release `version`.
The workflow downloads the accepted tarball, sidecar, native JSON and iOS ZIP
from GitHub, and both native Android AARs from Central. It checks the canonical
tag, packaged source, complete file set, embedded native bytes, and iOS source
provenance before publishing that same tarball through OIDC. It rejects an
already published version and does not rebuild or run package lifecycle hooks.

For a new package that has no npm settings page yet, use the existing
interactive npm login to publish the same accepted tarball once; the `npm`
channel prints that exact command. Then configure Trusted Publishing for later
versions. Never publish a placeholder package or try to publish the initial
version again. Credentials stay in the normal npm authentication flow.

### UniApp / DCloud

Use the test repository's UNI upload preparation to restore the accepted UTS
archive in its fixed UTS or x project. Open that project in HBuilderX,
right-click `uni_modules/Sandrox-Sfiora`, and choose **发布到插件市场**. Use the
packaged `readme.md`; no second manual copy is needed. Keep executable files
unchanged. HBuilderX may write back market metadata and changelog dates. Verify
the public Marketplace installation by preparing an empty module location and
importing into the same project. Compare the downloaded files before running
the downstream consumer check. Do not upload the whole test project. The
legacy ZIP remains a compatibility/offline artifact.

Keep lasting market declarations in the source
[`package.json`](uni_modules/Sandrox-Sfiora/package.json). If HBuilderX changes
those declarations in the consumer copy, reconcile the reviewed capability
fields back to the source for future packages. A platform's `extVersion` describes
its supported plugin version; do not automatically replace every historical
platform declaration with the newest product version. Market-generated dates
and formatting do not make the consumer copy a second documentation source.

Run **Verify UniApp Release Assets** from the updated default branch with the
release `version` and the accepted `uts_sha256` and `legacy_sha256` printed by
the `uniapp` channel. It verifies both GitHub ZIPs and their embedded native
bytes against the public native artifacts, without rebuilding or changing
files. This checks the GitHub mirrors; it does not certify DCloud's normalized
Marketplace installation.

All three workflows are explicitly manual. Publishing a GitHub Release does
not automatically publish to another channel. Workflow-only corrections can
run from the updated default branch while keeping the release tag unchanged.

## Public verification

After every public channel is available, update the Sfiora entry in
`integrated-plugins/verification/stable-lock.json` with the public URLs, byte
lengths, and SHA-256 values. Only that change makes Sfiora the default stable
demo dependency.

After updating the stable lock, retain the current published inputs and at
most one in-progress version. UNI switches those inputs in one project per
mode; retaining artifacts does not require simultaneous runnable copies.
Retire completed source workspaces and older
runnable consumers using the test repository's `verification/sfiora/README.md`.
Candidate hashes identify immutable artifacts and evidence, not additional
runnable hosts. Preserve local inputs, logs, historical packages, receipts and
device observations when removing generated output; do not rebuild a published
product version to recover a consumer project.

Upload directly from the accepted artifact paths. Retire temporary upload
copies after checking their lengths and hashes against the retained originals,
preserving any unique records separately. A candidate's original archive name
may remain referenced by its manifest even after a public filename correction;
do not delete that file merely because the renamed download has identical bytes.
