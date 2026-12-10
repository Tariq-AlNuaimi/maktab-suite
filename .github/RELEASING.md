# Releasing

Servers on the default channel (`MAKTAB_CHANNEL=stable`) install a release only if:

1. it is the newest tag of the form `vX.Y.Z` (release candidates such as `v1.0.0-rc1`
   are ignored);
2. every GitHub check on the tagged commit finished as success, skipped or neutral;
3. if the version the server already runs ships `.github/release-signers`, the tag is
   signed with an SSH key listed there, so a new signer must ship in one release before
   it can sign the next. A first install checks against the list in the copy it was
   started from. `release.yml` also refuses to publish a tag that is not signed.

**The signers file does not exist yet.** Until a release ships one, servers check CI
but not signatures. Add the maintainer's key (below) before the first release.

## Cutting a release

1. Make sure CI is green on the commit on `main`.
2. Move the `## [Unreleased]` notes in `CHANGELOG.md` under `## [X.Y.Z] - YYYY-MM-DD`,
   update the compare links at the bottom, commit and push, and wait for CI.
3. Sign and push the tag:

   ```sh
   git config gpg.format ssh
   git config user.signingkey ~/.ssh/id_ed25519.pub
   git tag -s vX.Y.Z -m "vX.Y.Z"
   git verify-tag vX.Y.Z   # needs gpg.ssh.allowedSignersFile=.github/release-signers
   git push origin vX.Y.Z
   ```

4. `.github/workflows/release.yml` checks CI on that commit again and publishes the
   GitHub release with that version's CHANGELOG section.

## Adding or removing a signer

Edit `.github/release-signers` (one `<name> namespaces="git" ssh-ed25519 AAAA...` line
per key; the name is only a label, for example the GitHub username) in a normal commit, and release it signed by a key that is already trusted.
Removing a key takes effect for servers once they run the release that removed it.
