#!/usr/bin/env python3
"""Rules for provisioning profiles and signed apps. Reads property lists that `security` and `codesign` decoded.

    signing.py entitlements <profile.plist> <bundle-id> <out.plist>   checks a profile, writes the entitlements
    signing.py certificates <profile.plist>                           prints the SHA-1 of each permitted certificate
    signing.py export-files <team> <bundle-id> <entitlements.plist> <options.plist>   writes the files for a cloud-signed export
    signing.py check <folder>                                         checks a signed app before it is published

`check` reads from the folder: Info.plist, profile.plist, entitlements.plist, certificate.der (the signer), archs.txt and
platform.txt. It reads the expected values from the environment: BUNDLE_ID, VERSION, BUILD, and if they are set also
APPLE_TEAM_ID and DEVICE_UDIDS. It writes info.json for the install page.
"""
import datetime
import hashlib
import json
import os
import pathlib
import plistlib
import re
import sys

NFC = "com.apple.developer.nfc.readersession.formats"
# For security keys on the USB port. Apple does not restrict this one, so no profile contains it.
SMART_CARD = "com.apple.security.smartcard"

MINIMUM_VALIDITY = datetime.timedelta(days=1)


def now():
    """Property lists hold UTC times without a time zone."""
    return datetime.datetime.now(datetime.timezone.utc).replace(tzinfo=None)


def team_of(profile):
    return (profile.get("TeamIdentifier") or [""])[0]


def is_development(profile):
    return profile.get("Entitlements", {}).get("get-task-allow") is True


def allows_bundle(profile, bundle_id):
    """The application identifier is PREFIX.bundle.id or a wildcard such as PREFIX.* or PREFIX.com.example.*"""
    pattern = profile.get("Entitlements", {}).get("application-identifier", "").partition(".")[2]
    if pattern.endswith("*"):
        return bundle_id.startswith(pattern[:-1])
    return pattern == bundle_id


def profile_problems(profile, bundle_id, time):
    problems = []
    if profile.get("ProvisionsAllDevices"):
        problems.append("The provisioning profile is for in-house (enterprise) distribution. "
                        "Apple does not permit this for a public page. Make an Ad Hoc profile.")
    elif not profile.get("ProvisionedDevices"):
        problems.append("The provisioning profile contains no devices. It is probably an App Store profile. "
                        "Make an Ad Hoc profile that contains your iPhone.")
    expiry = profile.get("ExpirationDate")
    if expiry is None or expiry <= time + MINIMUM_VALIDITY:
        problems.append(f"The provisioning profile is expired or expires in less than one day ({expiry}).")
    if not {"iOS", "iPhoneOS"} & set(profile.get("Platform", [])):
        problems.append("The provisioning profile is not for iOS.")
    if not allows_bundle(profile, bundle_id):
        registered = profile.get("Entitlements", {}).get("application-identifier", "").partition(".")[2]
        problems.append(f"The provisioning profile is for the bundle identifier {registered}, not for {bundle_id}. "
                        "Set the repository variable BUNDLE_ID to the identifier of the profile.")
    if not re.fullmatch(r"[A-Z0-9]{10}", team_of(profile)):
        problems.append("The provisioning profile has no team identifier.")
    if not profile.get("DeveloperCertificates"):
        problems.append("The provisioning profile contains no certificate.")
    return problems


def allows_nfc(profile):
    return "TAG" in profile.get("Entitlements", {}).get(NFC, [])


def entitlements(profile, bundle_id):
    """Only what the app needs. Not everything that the profile permits."""
    prefix = profile["Entitlements"]["application-identifier"].partition(".")[0]
    identifier = f"{prefix}.{bundle_id}"
    result = {
        "application-identifier": identifier,
        "com.apple.developer.team-identifier": team_of(profile),
        "get-task-allow": is_development(profile),
        "keychain-access-groups": [identifier],
        SMART_CARD: True,
    }
    # iOS does not install an app that claims more than its profile permits.
    if allows_nfc(profile):
        result[NFC] = ["TAG"]
    return result


def export_files(team, bundle_id):
    """Entitlements for the temporary local signature, and the options for `xcodebuild -exportArchive`."""
    seed = {"application-identifier": f"{team}.{bundle_id}", "com.apple.developer.team-identifier": team,
            SMART_CARD: True, NFC: ["TAG"]}
    options = {
        "method": "release-testing",  # the current name for "ad hoc"
        "destination": "export",
        "signingStyle": "automatic",
        "teamID": team,
        "thinning": "<none>",
    }
    return seed, options


def certificate_hashes(profile):
    return [hashlib.sha1(certificate).hexdigest().upper() for certificate in profile.get("DeveloperCertificates", [])]


def app_problems(app, expected, time):
    """Compares a signed app with what this run should have made. Returns the differences."""
    info, profile, signed = app["info"], app["profile"], app["entitlements"]
    problems = profile_problems(profile, expected["bundle_id"], time)

    def same(name, actual, wanted):
        if actual != wanted:
            problems.append(f"{name} is {actual!r}, expected {wanted!r}.")

    team = expected.get("team") or team_of(profile)
    same("The bundle identifier", info.get("CFBundleIdentifier"), expected["bundle_id"])
    same("The version", info.get("CFBundleShortVersionString"), expected["version"])
    same("The build number", info.get("CFBundleVersion"), expected["build"])
    same("The team of the profile", team_of(profile), team)
    same("The team in the signature", signed.get("com.apple.developer.team-identifier"), team)
    same("get-task-allow", signed.get("get-task-allow", False), is_development(profile))
    prefix, _, signed_bundle = signed.get("application-identifier", "").partition(".")
    same("The application identifier", signed_bundle, expected["bundle_id"])
    same("The application identifier prefix", prefix in profile.get("ApplicationIdentifierPrefix", [team]), True)
    same("The architectures", app["archs"].split(), ["arm64"])
    same("The supported platforms", info.get("CFBundleSupportedPlatforms"), ["iPhoneOS"])
    same("The platform of the program", sorted(set(app["platform"].split())), ["IOS"])
    if app["certificate"] not in profile.get("DeveloperCertificates", []):
        problems.append("The certificate of the signature is not in the provisioning profile.")
    devices = {device.lower() for device in profile.get("ProvisionedDevices", [])}
    for number, udid in enumerate(re.split(r"[\s,;]+", expected.get("devices", "").strip()), 1):
        if udid and udid.lower() not in devices:
            problems.append(f"Device {number} of DEVICE_UDIDS is not in the provisioning profile.")
    return problems


def load(path):
    with open(path, "rb") as file:
        return plistlib.load(file)


def fail_if(problems):
    for problem in problems:
        print(f"::error::{problem}")
    if problems:
        sys.exit(1)


def check(folder, env):
    folder = pathlib.Path(folder)
    app = {
        "info": load(folder / "Info.plist"),
        "profile": load(folder / "profile.plist"),
        "entitlements": load(folder / "entitlements.plist"),
        "certificate": (folder / "certificate.der").read_bytes(),
        "archs": (folder / "archs.txt").read_text(),
        "platform": (folder / "platform.txt").read_text(),
    }
    expected = {
        "bundle_id": env["BUNDLE_ID"], "version": env["VERSION"], "build": env["BUILD"],
        "team": env.get("APPLE_TEAM_ID"), "devices": env.get("DEVICE_UDIDS", ""),
    }
    fail_if(app_problems(app, expected, now()))
    profile = app["profile"]
    if is_development(profile):
        print("::warning::This is a development build: a computer that you trust can debug it. Prefer an Ad Hoc profile.")
    if NFC not in app["entitlements"]:
        print("::warning::Security keys work only with a cable in this build, because the provisioning profile does not "
              "permit NFC. See docs/RELEASE.md, 'Mode B'.")
    if SMART_CARD not in app["entitlements"]:
        print("::warning::Security keys do not work with a cable in this build: the smart card entitlement is missing.")
    remaining = (profile["ExpirationDate"] - now()).days
    print(f"The app is correct. {len(profile['ProvisionedDevices'])} device(s). The profile is valid for {remaining} days.")
    if remaining < 30:
        print(f"::warning::The provisioning profile expires in {remaining} days. See docs/RELEASE.md, 'Once a year'.")
    minimum = app["info"]["MinimumOSVersion"]
    (folder / "info.json").write_text(json.dumps({"bundle_id": env["BUNDLE_ID"], "minimumOS": minimum}))


def main():
    command, *arguments = sys.argv[1:] or [""]
    if command == "entitlements":
        source, bundle_id, target = arguments
        profile = load(source)
        fail_if(profile_problems(profile, bundle_id, now()))
        with open(target, "wb") as file:
            plistlib.dump(entitlements(profile, bundle_id), file)
    elif command == "certificates":
        print("\n".join(certificate_hashes(load(arguments[0]))))
    elif command == "export-files":
        team, bundle_id, *targets = arguments
        for target, content in zip(targets, export_files(team, bundle_id)):
            with open(target, "wb") as file:
                plistlib.dump(content, file)
    elif command == "check":
        check(arguments[0], os.environ)
    else:
        sys.exit(__doc__)


if __name__ == "__main__":
    main()
