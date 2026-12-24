# Release Tern and install it on an iPhone

Each push to `main` can build Tern, sign it, and publish it on <https://toastyy-1.github.io/ssh-app/>. You open that page on the iPhone and tap **Install**. In the app, **Settings > Updates** does the same.

Apple must know who signs the app and which iPhones can run it. This needs a paid Apple Developer account. Developer Mode on the iPhone is not sufficient. The set-up is necessary one time and takes about 15 minutes.

> Use a signing key only if the owner of the Apple account permits it. An app that you sign with it carries the name of that account.

## 1. Find out which key you have

| You have | Mode |
|---|---|
| A file `AuthKey_XXXXXXXXXX.p8` | **A: App Store Connect API key** |
| A file `.p12` (or `.pfx`) and its password | **B: certificate and provisioning profile** |
| Only a `.cer` or `.mobileprovision` file | Not sufficient. These files do not contain a private key. Ask the account owner for one of the files above. |

Keys for push notifications have the same file name form as API keys. They cannot sign an app. If Apple rejects your `.p8` file, this is a possible cause.

If you have both, use mode B if the certificate is valid for a long time, or mode A if you want no yearly work. If the secrets of both modes are complete, the pipeline uses mode B.

## 2. Collect the values

### Mode A

The key must be a **team key** with the role **Admin**. Apple permits signing in its cloud only for this role, and you cannot change the role of a key later. If your key has a different role, ask the account owner for a new key or for the files of mode B.

| Secret | Value |
|---|---|
| `ASC_KEY_P8` | The complete text of the `.p8` file, with the `BEGIN` and `END` lines. Base64 is also possible. |
| `ASC_KEY_ID` | The part of the file name after `AuthKey_`, without `.p8` |
| `ASC_ISSUER_ID` | App Store Connect > Users and Access > Integrations > App Store Connect API. It is above the list of keys and looks like `69a6de70-0000-0000-0000-5b8c7c11a4d1`. |
| `APPLE_TEAM_ID` | developer.apple.com > Account > Membership details. Ten letters and digits. |
| `DEVICE_UDIDS` | The UDID of each iPhone (see below). Put a comma between two UDIDs. |

The issuer ID and the team ID are not in the key file. If you cannot log in, ask the account owner for these two values. They are not secret.

The pipeline registers the app identifier and the iPhones in the account, and turns on *NFC Tag Reading* for the app. Apple keeps the certificate, so there is no certificate file that you can lose.

### Mode B

| Secret | Value |
|---|---|
| `SIGNING_CERT_P12_BASE64` | The `.p12` file as base64. It must contain an *Apple Distribution* certificate with its private key. |
| `SIGNING_CERT_PASSWORD` | The password of the `.p12` file |
| `PROVISIONING_PROFILE_BASE64` | An **Ad Hoc** profile (`.mobileprovision`) as base64. It must be for this certificate, for your app identifier, and contain your iPhone. |

Make the profile at developer.apple.com > Account > Certificates, Identifiers & Profiles:

1. **Identifiers:** add an App ID with the bundle identifier `io.github.toastyy1.tern`. Turn on the capability **NFC Tag Reading**. Without it, the app works, but security keys work only with a cable.
2. **Devices:** add the UDID of your iPhone.
3. **Profiles:** add a profile of the type *Ad Hoc*. Select the App ID, the certificate and the iPhone. Download the file.

If you change the capabilities of the App ID later, the old profile becomes invalid. Edit it, save it, download it again and replace `PROVISIONING_PROFILE_BASE64`.

To convert a file to base64 and copy it:

- Mac: `base64 -i file.p12 | pbcopy`
- Windows (PowerShell): `[Convert]::ToBase64String([IO.File]::ReadAllBytes("C:\path\file.p12")) | Set-Clipboard`

Do not use a website for this conversion. The file is a secret.

### Another bundle identifier

If the account must use another identifier than `io.github.toastyy1.tern`, add it as a repository **variable** (not a secret) with the name `BUNDLE_ID`: Settings > Secrets and variables > Actions > Variables.

### Find the UDID of an iPhone

Connect the iPhone to a computer with a cable and tap *Trust*.

- **Mac:** open Finder and select the iPhone. Click the line below its name until the UDID appears. Right-click to copy it.
- **Windows:** open the *Apple Devices* app and select the iPhone. Click the serial number until the UDID appears.
- **Xcode:** Window > Devices and Simulators > *Identifier*.

The UDID looks like `00008110-001122334455667F`. Do not use a website that promises to show the UDID. Such a site installs a configuration profile on the iPhone, and you cannot know who runs it.

## 3. Set up GitHub

1. **Pages:** Settings > Pages > Source: **GitHub Actions**. Then open Settings > Environments > **github-pages** and add `main` under *Deployment branches and tags*, if it is not there. Without this, the last step stops with "Branch main is not allowed to deploy".
2. **Environment:** Settings > Environments > New environment, with the name `release`.
   - Under *Deployment branches and tags*, select *Selected branches and tags* and add `main`. Other branches and pull requests then cannot read the secrets.
   - If the environment exists already, check this setting. GitHub makes an environment without protection when a workflow uses the name first.
3. **Secrets:** in the same environment, *Add environment secret* for each value of your mode. Do not put them in the general repository secrets, because each branch can read those.
4. **Protect `main`:** Settings > Rules > Rulesets. Forbid force pushes. A person who can push to `main` can publish an app with your signature, so give write access only to people that you trust, and use a passkey or 2FA for your GitHub account.

With the GitHub command line tool, a secret goes directly from the file to GitHub:

```sh
gh secret set ASC_KEY_P8 --env release --repo toastyy-1/ssh-app < AuthKey_XXXXXXXXXX.p8
```

## 4. Make a release

Actions > **Release** > **Run workflow** on `main`. Each push to `main` that changes more than documentation also starts it.

If the CI run of the same commit already passed on another branch, the release does not repeat the tests.

The run builds the app, signs it, checks the signature, and publishes a [GitHub release](https://github.com/toastyy-1/ssh-app/releases) and the install page. If secrets are missing, the run stays green, builds nothing, and its summary says which secrets are missing.

To change the version, edit `MARKETING_VERSION` in the Xcode project. The build number increases by itself.

## 5. Install

1. On the iPhone, open <https://toastyy-1.github.io/ssh-app/> in Safari.
2. Tap **Install** and confirm.
3. Go to the Home Screen. Tern loads there.

For an update, use the same page or **Settings > Updates** in Tern. The servers, keys and settings in the app stay. iOS can wait with the update until Tern is closed, so close Tern in the app switcher if the icon stays at "Waiting…".

**Do not delete Tern to solve an update problem** if you have keys that exist only in Tern. If you delete the app, its data is lost. The same is true if you change to another Apple team or another bundle identifier: iOS then treats Tern as a different app, and the keys do not move.

## Add another iPhone

- **Mode A:** add the UDID to `DEVICE_UDIDS` and run the workflow. GitHub does not show the old value of a secret, so enter all UDIDs again.
- **Mode B:** register the iPhone, edit the Ad Hoc profile so that it contains the iPhone, download it, replace `PROVISIONING_PROFILE_BASE64`, and run the workflow.

Apple permits 100 iPhones for each account and membership year. A removed iPhone counts until the year ends.

## Once a year

An Ad Hoc profile is valid for one year at most. After that, Tern does not open until you install a new build. The data stays on the iPhone, but you cannot reach it during that time. The release run warns in the last 30 days, but only if you start one, so put a date in your calendar.

- **Mode A:** run the workflow again, then install the update.
- **Mode B:** make a new certificate if it expires, and a new profile. Replace the secrets, run the workflow, then install the update.

The Apple Developer membership must stay active. **Do not revoke the distribution certificate** that signed the installed build. iOS can then refuse to open the app.

## What the public can see

The repository, the releases and the install page are public. Each person can download `Tern.ipa` and read in it (file `embedded.mobileprovision`):

- the name and the ID of the Apple team
- the UDID of each registered iPhone. In mode A, this can be **all** iPhones in the account, not only those in `DEVICE_UDIDS`.

A UDID gives no access to an iPhone, but it identifies the iPhone permanently. Other people cannot run the app. No secret is in the file, and no data from your app.

If this is not acceptable:

- **TestFlight** publishes no UDIDs and no file. It needs an app record in App Store Connect, and a person must log in one time to make it. A TestFlight build works for 90 days. The pipeline does not support TestFlight at the moment.
- **Install with Xcode** from a Mac. Nothing is published.

A private repository does not solve this. Its Pages site needs a paid GitHub plan and is normally still public.

## Check the origin of a file

GitHub signs a statement that this workflow made the file from this repository:

```sh
gh attestation verify Tern.ipa --repo toastyy-1/ssh-app
```

## Problems

### On the iPhone

| Message or effect | Cause and solution |
|---|---|
| Nothing happens after *Install* | Use Safari, and not the browser inside another app. Then look at the Home Screen: iOS shows the progress only there. |
| "Unable to Install" or "Unable to install app. Please try again later." | Usually the iPhone is not in the profile. Check the UDID, run the workflow again, and install the new build. Also possible: no free storage, or an iOS version that is too old. |
| "This app cannot be installed because its integrity could not be verified" | The iPhone is not in the profile, the profile is expired, or the certificate is revoked. Make a new build. |
| "Cannot connect to toastyy-1.github.io" | The page is not published, or a network filter blocks it. Open the page in Safari to test it. |
| The install fails some minutes after a release | GitHub Pages can show old files for up to 10 minutes. Try again later. |
| The icon stays at "Waiting…" or "Loading…" | Close Tern in the app switcher. Then touch and hold the icon and select *Resume Download*. |
| "Tern is no longer available" or the app closes immediately | The profile is expired or the certificate is revoked. Make a new build and install it over the old one. |
| "Untrusted Developer" or "Unable to Verify App" | The iPhone must ask Apple about the certificate. Connect it to the internet. A VPN or DNS filter must permit `ppq.apple.com`. |
| iOS asks for Developer Mode | The profile is a development profile. Turn on Settings > Privacy & Security > Developer Mode, or use an Ad Hoc profile. |

### In the workflow

| Message | Solution |
|---|---|
| "Apple rejected the API key" | Check the key ID, the issuer ID and the text of the key. The key can be revoked, or it is not an App Store Connect key. |
| "This API key cannot use Apple's cloud signing" | The role of the key is not Admin. Use a new key with the role Admin, or mode B. |
| "The account holder must accept a new agreement" | The account holder logs in at developer.apple.com and accepts it. |
| "Apple has not released device … yet" | Apple can need up to 72 hours for a new iPhone. Run the workflow again later. |
| "Another team probably has it" | Choose another bundle identifier and put it in the variable `BUNDLE_ID`. |
| "The .p12 file has no valid certificate …" | The certificate is expired or revoked, or the profile was made for another certificate. Edit the profile, select the correct certificate, and download it again. |
| "Release … is newer than this run" | Start a new run. Do not repeat an old one. |
| "Turn on GitHub Pages first" | See step 3. |

## For developers

| File | Function |
|---|---|
| `.github/workflows/release.yml` | The pipeline. The build job has no secrets. The signing job runs no code from the app or its dependencies. |
| `scripts/ci/plan.py` | Selects the mode, the version and the build number |
| `scripts/ci/asc.py` | App Store Connect API: app identifier and devices |
| `scripts/ci/sign.sh`, `signing.py` | Sign, and the rules for profiles and signed apps |
| `scripts/ci/verify-ipa.sh` | Checks the signed file before it is published |
| `scripts/ci/make_site.py`, `site/index.html` | Install page, manifest, `version.json` |
| `scripts/ci/test_release.py` | Tests. No secrets necessary: `python3 scripts/ci/test_release.py` |
