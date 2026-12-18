# Releasing Margin

> The workflow file isn't on `main` yet: GitHub only accepts it from a sign-in with the
> `workflow` permission (`gh auth refresh -h github.com -s workflow`). Until it lands,
> release from a Mac as described under "Releasing from your Mac".

Push a version tag and GitHub builds the app, signs it with your Developer ID,
notarizes it with Apple, staples the ticket and attaches the `.dmg` to a new
GitHub Release.

```sh
git tag v0.1.0
git push origin v0.1.0
```

The workflow lives in `.github/workflows/release.yml`. You can also start it by
hand from the Actions tab. A manual run builds and notarizes the `.dmg` and keeps
it as a downloadable artifact for 14 days, but it does not publish a release.

## One-time setup

You need five repository secrets. Add them under
**Settings > Secrets and variables > Actions > New repository secret**.

| Secret | What it is |
| --- | --- |
| `DEVELOPER_ID_CERT_P12` | Your "Developer ID Application" certificate and its private key, exported as a .p12 and base64 encoded |
| `DEVELOPER_ID_CERT_PASSWORD` | The password you set when exporting the .p12 |
| `APPLE_ID` | The email of your Apple Developer account |
| `APPLE_APP_PASSWORD` | An app-specific password for that Apple ID (not your real password) |
| `APPLE_TEAM_ID` | Your 10-character Team ID |

### 1. Get the certificate

If you don't have a Developer ID Application certificate yet, open Xcode, go to
**Settings > Accounts**, pick your team, click **Manage Certificates**, then
**+ > Developer ID Application**.

Then export it:

1. Open **Keychain Access** and find "Developer ID Application: Your Name (TEAMID)" under **My Certificates**.
2. Expand it so the private key shows underneath, select both, right click and choose **Export 2 items**.
3. Save as `margin-signing.p12` and set a strong password. That password is `DEVELOPER_ID_CERT_PASSWORD`.
4. Base64 encode it and copy it to the clipboard:

   ```sh
   base64 -i margin-signing.p12 | pbcopy
   ```

   Paste that as `DEVELOPER_ID_CERT_P12`. Then delete the .p12 file from your disk.

### 2. Make an app-specific password

Sign in at [account.apple.com](https://account.apple.com), open **Sign-In and Security > App-Specific Passwords**,
make one called "Margin notarization" and paste it as `APPLE_APP_PASSWORD`.

### 3. Find your Team ID

It is on [developer.apple.com/account](https://developer.apple.com/account) under **Membership details**.
It is also the code in brackets at the end of the certificate name.

## What the app project needs

The workflow runs on GitHub's Xcode 27 image (`runs-on: xcode-27`) and expects these
from the project. All of them are in place:

- `Margin.xcodeproj` at the repo root, with a shared scheme named `Margin` whose
  archive action builds Release. The project is generated from `project.yml`, but it
  is committed, so the runner doesn't need XcodeGen.
- The app is not sandboxed, because reading other apps' selections through
  Accessibility does not work from the sandbox.
- The `com.apple.security.automation.apple-events` entitlement and an
  `NSAppleEventsUsageDescription` string in Info.plist, for asking Preview, Acrobat
  and browsers which document is open. Without them the hardened runtime blocks
  those calls in the signed build even if they work in Xcode.
- `CFBundleShortVersionString` and `CFBundleVersion` come from `MARKETING_VERSION` and
  `CURRENT_PROJECT_VERSION`, which the workflow sets from the tag and the run number.
- Swift packages (KeyboardShortcuts, and the local MarginKit and PaperContext) are
  fetched and signed automatically.

## Releasing from your Mac

The same steps run on a Mac with the Developer ID certificate in its keychain, no
GitHub secrets needed. Save the notarization credentials once, with the
app-specific password from step 2 above (notarytool asks for it and keeps it in
your keychain):

```sh
xcrun notarytool store-credentials margin-notary --apple-id "you@example.com" --team-id 7Z24GAGKL5
```

Then build, notarize, staple and publish:

```sh
NOTARY_PROFILE=margin-notary scripts/release/local-dmg.sh
gh release create v0.1.0 build.noindex/release/Margin-0.1.0.dmg build.noindex/release/Margin-0.1.0.dmg.sha256 \
  --title "Margin v0.1.0" --generate-notes
```

Without `NOTARY_PROFILE` the script stops after signing the .dmg, which is a quick
way to check the build. The version comes from `MARKETING_VERSION` in `project.yml`;
bump it there before the next release.

## The .dmg window

`scripts/release/make-dmg.sh` lays out the window that opens with the .dmg: Margin
beside a shortcut to Applications, on the page in `Branding/dmg`. It uses
[dmgbuild](https://github.com/dmgbuild/dmgbuild), which writes the window's settings
into the .dmg itself instead of scripting Finder, so it needs no permissions and runs
the same on the GitHub runner. The first run installs it into
`build.noindex/tools/dmgbuild-venv`, pinned by hash in `scripts/release/dmg-requirements.txt`,
which needs Python 3.11 or later.

To change the page, edit `scripts/release/dmg-background.swift` and run
`swift scripts/release/dmg-background.swift Branding/dmg` from the top of the repo. The
icon spots and window size in `scripts/release/dmg-settings.py` have to match it.

## Cost

The repo is private, so the macOS runner uses your included GitHub Actions
allowance. On GitHub Free that is $12 of compute a month, and macOS runners cost
about $0.062 a minute, which is roughly 190 macOS minutes. A release takes
around 10 to 20 minutes, mostly waiting on Apple's notary service, so you have
room for about ten releases a month. Past that, runs only keep going if you have
set a spending budget above $0 on your GitHub billing page. Public repos run for
free.

## When something fails

- **Missing repository secret**: one of the five secrets above is not set.
- **No 'Developer ID Application' identity**: the .p12 holds a different certificate
  (often "Apple Development"), or was exported without its private key.
- **Notarization status was 'Invalid'**: the log printed below the error says which
  file Apple rejected and why. The usual cause is a helper binary that was not signed
  with the hardened runtime.
- **Tag already has a release**: delete the release or push a new tag.
- **Margin isn't in the Apps view after installing**: open it once from Applications.
  macOS doesn't trust an app copied into Applications until it has been opened, and
  until then it lists any other copy of Margin it knows about instead.
- **More than one Margin in Spotlight**: Spotlight lists every copy of the app it finds.
  The scripts build into `build.noindex`, which Spotlight skips, and make Launch
  Services forget their copies, so only the one in Applications shows up.
