#!/usr/bin/env python3
"""Tests for the release scripts. Runs on Linux and macOS without secrets: python3 scripts/ci/test_release.py"""
import base64
import contextlib
import datetime
import hashlib
import io
import json
import pathlib
import plistlib
import re
import stat
import subprocess
import sys
import tempfile
import unittest
import urllib.parse

sys.dont_write_bytecode = True  # no __pycache__ in the repository

import asc
import make_site
import plan
import signing

NOW = datetime.datetime(2026, 12, 22)
BUNDLE = "io.github.toastyy1.tern"
CERTIFICATE = b"certificate"


def profile(**changes):
    """An Ad Hoc profile as `security cms -D` decodes it."""
    base = {
        "ApplicationIdentifierPrefix": ["ABCDE12345"],
        "TeamIdentifier": ["ABCDE12345"],
        "Platform": ["iOS", "xrOS", "visionOS"],
        "ExpirationDate": NOW + datetime.timedelta(days=300),
        "ProvisionedDevices": ["00008110-001122334455667F"],
        "DeveloperCertificates": [CERTIFICATE],
        "Entitlements": {
            "application-identifier": f"ABCDE12345.{BUNDLE}",
            "com.apple.developer.team-identifier": "ABCDE12345",
            "get-task-allow": False,
            "keychain-access-groups": ["ABCDE12345.*", "com.apple.token"],
        },
    }
    return plistlib.loads(plistlib.dumps({**base, **changes}))


def with_entitlements(**changes):
    return profile(Entitlements={**profile()["Entitlements"], **{k.replace("_", "-"): v for k, v in changes.items()}})


class PlanTests(unittest.TestCase):
    def test_mode(self):
        def mode(*names):
            return plan.choose_mode(plan.missing_secrets({f"HAS_{name}": "true" for name in names}))

        api, certificate = plan.MODES["api-key"], plan.MODES["certificate"]
        self.assertEqual(mode(), "none")
        self.assertEqual(mode(*api), "api-key")
        self.assertEqual(mode(*api[1:]), "none")
        self.assertEqual(mode(*certificate), "certificate")
        self.assertEqual(mode(*api, *certificate), "certificate")
        self.assertEqual(plan.choose_mode(plan.missing_secrets({"HAS_" + name: "false" for name in api})), "none")

    def test_summary_names_each_missing_secret(self):
        missing = plan.missing_secrets({"HAS_ASC_KEY_ID": "true"})
        text = plan.unconfigured_summary(missing, "https://example.com/RELEASE.md")
        self.assertIn("- `ASC_KEY_ID`: present", text)
        for name in [*plan.MODES["certificate"], "ASC_KEY_P8", "DEVICE_UDIDS"]:
            self.assertIn(f"- `{name}`: missing", text)
        self.assertIn("no mode is complete", text)

    def test_version_of_the_real_project(self):
        project = make_site.ROOT / "App/Tern.xcodeproj/project.pbxproj"
        self.assertRegex(plan.marketing_version(project.read_text()), r"^\d+\.\d+(\.\d+)?$")
        for text in ("", "MARKETING_VERSION = 1.0;MARKETING_VERSION = 1.1;", "MARKETING_VERSION = $(X);"):
            with self.assertRaises(ValueError):
                plan.marketing_version(text)

    def test_build_numbers_increase(self):
        numbers = [plan.build_number(run, attempt) for run in (1, 2, 10) for attempt in (1, 2, 50)]
        self.assertEqual(numbers, sorted(set(numbers)))

    def test_tags(self):
        text = "a\trefs/tags/v0.9.0-1001\nb\trefs/tags/v0.10.0-201\nc\trefs/tags/v0.10.0-201^{}\nd\trefs/tags/other-9\n"
        self.assertEqual(plan.release_tags(text), [(201, "v0.10.0-201"), (1001, "v0.9.0-1001")])

    PASSED = "".join(f"{name}\tsuccess\n" for name in sorted(plan.REQUIRED_JOBS))

    def test_tested_needs_every_required_job(self):
        self.assertTrue(plan.is_tested(self.PASSED))
        # The job that often gets no machine does not matter.
        self.assertTrue(plan.is_tested(self.PASSED + "App (all tests, macos-26)\tcancelled\n"))
        self.assertFalse(plan.is_tested(""))
        for name in plan.REQUIRED_JOBS:
            for result in ("failure", "cancelled", "skipped", ""):
                self.assertFalse(plan.is_tested(self.PASSED.replace(f"{name}\tsuccess", f"{name}\t{result}")), name)
            self.assertFalse(plan.is_tested(self.PASSED.replace(f"{name}\tsuccess\n", "")), name)
        # A job that failed and then passed for the same commit counts as passed.
        self.assertTrue(plan.is_tested(self.PASSED.replace("success", "failure") + self.PASSED))

    def test_required_jobs_exist_in_ci(self):
        text = (make_site.ROOT / ".github/workflows/ci.yml").read_text()
        names = set(re.findall(r"(?m)^    name: (.+)$", text))
        names.remove("App (${{ matrix.tests }}, ${{ matrix.runner }})")
        for runner, tests in re.findall(r'"runner":"([^"]+)","tests":"([^"]+)"', text):
            names.add(f"App ({tests}, {runner})")
        self.assertLessEqual(plan.REQUIRED_JOBS, names)

    def run_main(self, tags="", jobs="", **env):
        """Runs plan.py as the workflow does. Returns the exit code, the output values and the summary."""
        with tempfile.TemporaryDirectory() as folder:
            output, summary = pathlib.Path(folder, "output"), pathlib.Path(folder, "summary")
            base = {"GITHUB_RUN_NUMBER": "7", "GITHUB_RUN_ATTEMPT": "1", "GITHUB_SERVER_URL": "https://github.com",
                    "GITHUB_REPOSITORY": "a/b", "GITHUB_OUTPUT": str(output), "GITHUB_STEP_SUMMARY": str(summary),
                    "CI_JOBS": str(pathlib.Path(folder, "jobs"))}
            if jobs:
                pathlib.Path(folder, "jobs").write_text(jobs)
            result = subprocess.run([sys.executable, str(make_site.ROOT / "scripts/ci/plan.py")], input=tags, text=True,
                                    env={**base, **env}, cwd=make_site.ROOT, capture_output=True)
            read = [path.read_text() if path.exists() else "" for path in (output, summary)]
            return result.returncode, dict(line.split("=", 1) for line in read[0].splitlines()), read[1]

    def test_complete_run(self):
        ready = {f"HAS_{name}": "true" for name in plan.MODES["api-key"]}
        self.assertEqual(self.run_main(PAGES_BUILD_TYPE="workflow", **ready)[1]["tested"], "false")
        self.assertEqual(self.run_main(jobs=self.PASSED, PAGES_BUILD_TYPE="workflow", **ready)[1]["tested"], "true")
        code, output, summary = self.run_main(PAGES_BUILD_TYPE="off")
        self.assertEqual((code, output["mode"], output["empty_page"]), (0, "none", "false"))
        self.assertIn("GitHub Pages is off", summary)
        self.assertEqual(self.run_main(PAGES_BUILD_TYPE="workflow")[1]["empty_page"], "true")
        # The empty page must not replace the page of a release.
        old = "x\trefs/tags/v0.1.0-601\n"
        self.assertEqual(self.run_main(old, PAGES_BUILD_TYPE="workflow")[1]["empty_page"], "false")
        code, output, _ = self.run_main(old, PAGES_BUILD_TYPE="workflow", **ready)
        self.assertEqual((code, output["mode"], output["build"]), (0, "api-key", "701"))
        self.assertEqual(self.run_main("x\trefs/tags/v0.1.0-701\n", PAGES_BUILD_TYPE="workflow", **ready)[0], 1)
        self.assertEqual(self.run_main(PAGES_BUILD_TYPE="off", **ready)[0], 1)


class ConnectTests(unittest.TestCase):
    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.key = pathlib.Path(folder.name, "key.p8")
        made = subprocess.run(["openssl", "ecparam", "-name", "prime256v1", "-genkey", "-noout"], capture_output=True, check=True)
        subprocess.run(["openssl", "pkcs8", "-topk8", "-nocrypt", "-out", str(self.key)], input=made.stdout, check=True)

    def test_token_is_a_valid_es256_signature(self):
        for _ in range(20):  # the length of r and s in DER changes from one signature to the next
            token = asc.make_token(str(self.key), "KEYID12345", "issuer", now=1000)
            header, claims, signature = (base64.urlsafe_b64decode(part + "=" * (-len(part) % 4)) for part in token.split("."))
            self.assertEqual(json.loads(header), {"alg": "ES256", "kid": "KEYID12345", "typ": "JWT"})
            self.assertEqual(json.loads(claims), {"iss": "issuer", "iat": 1000, "exp": 1600, "aud": "appstoreconnect-v1"})
            self.assertEqual(len(signature), 64)
            self.assertNotIn("=", token)
            self.verify(token.rpartition(".")[0], signature)

    def verify(self, text, signature):
        """Makes DER again from r || s, and lets openssl check it with the public key."""
        def integer(data):
            data = data.lstrip(b"\0") or b"\0"
            data = b"\0" + data if data[0] & 0x80 else data
            return bytes([2, len(data)]) + data

        body = integer(signature[:32]) + integer(signature[32:])
        folder = self.key.parent
        (folder / "signature").write_bytes(bytes([0x30, len(body)]) + body)
        subprocess.run(["openssl", "pkey", "-in", str(self.key), "-pubout", "-out", str(folder / "public")], check=True)
        subprocess.run(["openssl", "dgst", "-sha256", "-verify", str(folder / "public"), "-signature",
                        str(folder / "signature")], input=text.encode(), check=True, capture_output=True)

    def test_raw_signature(self):
        self.assertEqual(asc.raw_signature(bytes([0x30, 7, 2, 1, 5, 2, 2, 0, 0x80])), b"\0" * 31 + b"\5" + b"\0" * 31 + b"\x80")
        for damaged in (b"", b"\x30\x06\x02\x01\x05\x02\x01", b"\x31\x06\x02\x01\x05\x02\x01\x05", b"\x30\x07\x02\x01\x05\x02\x01\x05\x00"):
            with self.assertRaises(ValueError):
                asc.raw_signature(damaged)

    def test_key_text_and_base64(self):
        text = self.key.read_text()
        encoded = base64.encodebytes(text.encode()).decode()
        for secret in (text, text.strip(), text.replace("\n", "\r\n"), text.replace("\n", "\\n"), encoded):
            self.assertEqual(asc.key_pem(secret).replace("\r", ""), text)
        for wrong in ("", "hello", "-----BEGIN CERTIFICATE-----\nAAAA\n-----END CERTIFICATE-----", base64.b64encode(b"\xff").decode()):
            with self.assertRaises(asc.SetupError):
                asc.key_pem(wrong)

    def test_key_file_is_private(self):
        target = self.key.parent / "written.p8"
        subprocess.run([sys.executable, asc.__file__, "key-file", str(target)], env={"ASC_KEY_P8": self.key.read_text()}, check=True)
        self.assertEqual(stat.S_IMODE(target.stat().st_mode), 0o600)
        self.assertEqual(target.read_text(), self.key.read_text())

    def test_device_ids(self):
        new, old = "00008110-001122334455667f", "A" * 40
        self.assertEqual(asc.device_ids(f"{new}, {old}\n{new.upper()}"), [new.upper(), old.lower()])
        for wrong in ("", " , ", "1234", new + "0"):
            with self.assertRaises(asc.SetupError) as caught:
                asc.device_ids(wrong)
            self.assertNotIn(wrong if wrong.strip(" ,") else "?", str(caught.exception))

    def test_prepare(self):
        client = FakeClient()
        with contextlib.redirect_stdout(io.StringIO()) as log:
            asc.ensure_nfc(client, asc.ensure_bundle_id(client, BUNDLE))
            asc.ensure_nfc(client, "with-nfc")
            asc.ensure_devices(client, ["NEW-DEVICE", "OFF-DEVICE", "ON-DEVICE"])
        self.assertEqual([(method, path) for method, path, _ in client.changes],
                         [("POST", "bundleIds"), ("POST", "bundleIdCapabilities"), ("POST", "devices"),
                          ("PATCH", "devices/id-off")])
        self.assertEqual(client.changes[1][2]["data"]["relationships"]["bundleId"]["data"]["id"], "id")
        self.assertEqual(client.changes[0][2]["data"]["attributes"]["identifier"], BUNDLE)
        self.assertNotIn("DEVICE", log.getvalue())
        with self.assertRaises(asc.SetupError), contextlib.redirect_stdout(io.StringIO()):
            asc.ensure_devices(client, ["WAITING-DEVICE"])


class FakeClient:
    """Answers like the App Store Connect API."""

    def __init__(self):
        self.changes = []

    def pages(self, path, query):
        if path == "bundleIds":
            return [{"attributes": {"identifier": BUNDLE + ".tests"}}]
        return [{"id": f"id-{name}", "attributes": {"udid": f"{name.upper()}-device", "status": status}}
                for name, status in (("off", "DISABLED"), ("on", "ENABLED"), ("waiting", "PROCESSING"))]

    def call(self, method, path, query=None, body=None):
        if method == "GET":
            names = ["IN_APP_PURCHASE"] + ["NFC_TAG_READING"] * ("with-nfc" in path)
            return {"data": [{"attributes": {"capabilityType": name}} for name in names]}
        self.changes.append((method, path, body))
        return {"data": {"id": "id", "attributes": {"status": "ENABLED"}}}


class SigningTests(unittest.TestCase):
    def test_good_profiles(self):
        self.assertEqual(signing.profile_problems(profile(), BUNDLE, NOW), [])
        wildcard = with_entitlements(application_identifier="ABCDE12345.*")
        self.assertEqual(signing.profile_problems(wildcard, BUNDLE, NOW), [])

    def test_bad_profiles(self):
        cases = {
            "App Store": profile(ProvisionedDevices=[]),
            "enterprise": profile(ProvisionsAllDevices=True),
            "expired": profile(ExpirationDate=NOW),
            "BUNDLE_ID": with_entitlements(application_identifier="ABCDE12345.com.example.other"),
            "not for iOS": profile(Platform=["OSX"]),
            "no certificate": profile(DeveloperCertificates=[]),
            "no team": profile(TeamIdentifier=[]),
        }
        for text, value in cases.items():
            problems = signing.profile_problems(value, BUNDLE, NOW)
            self.assertEqual(len(problems), 1, text)
            self.assertIn(text, problems[0])

    def test_entitlements_are_minimal(self):
        self.assertEqual(signing.entitlements(profile(), BUNDLE), {
            "application-identifier": f"ABCDE12345.{BUNDLE}",
            "com.apple.developer.team-identifier": "ABCDE12345",
            "get-task-allow": False,
            "keychain-access-groups": [f"ABCDE12345.{BUNDLE}"],
            "com.apple.security.smartcard": True,
        })
        self.assertIs(signing.entitlements(with_entitlements(get_task_allow=True), BUNDLE)["get-task-allow"], True)

    def test_nfc_needs_the_permission_of_the_profile(self):
        def signed(formats):
            allowed = profile(Entitlements={**profile()["Entitlements"], signing.NFC: formats})
            return signing.entitlements(allowed, BUNDLE).get(signing.NFC)
        self.assertEqual(signed(["NDEF", "TAG"]), ["TAG"])
        self.assertIsNone(signed(["NDEF"]))

    def test_entitlements_of_the_project(self):
        """Xcode and the release pipeline must give the app the same rights."""
        root = pathlib.Path(signing.__file__).resolve().parents[2]
        project = signing.load(root / "App/Config/Tern.entitlements")
        seed, _ = signing.export_files("ABCDE12345", BUNDLE)
        self.assertEqual(project, {signing.SMART_CARD: True, signing.NFC: ["TAG"]})
        self.assertLessEqual(project.items(), seed.items())

    def app(self, **changes):
        base = {
            "info": {"CFBundleIdentifier": BUNDLE, "CFBundleShortVersionString": "0.1.0", "CFBundleVersion": "701",
                     "CFBundleSupportedPlatforms": ["iPhoneOS"], "MinimumOSVersion": "26.0"},
            "profile": profile(), "entitlements": signing.entitlements(profile(), BUNDLE),
            "certificate": CERTIFICATE, "archs": "arm64\n", "platform": "IOS\n",
        }
        return {**base, **changes}

    EXPECTED = {"bundle_id": BUNDLE, "version": "0.1.0", "build": "701", "team": "ABCDE12345",
                "devices": "00008110-001122334455667f"}

    def test_correct_app(self):
        self.assertEqual(signing.app_problems(self.app(), self.EXPECTED, NOW), [])
        self.assertEqual(signing.app_problems(self.app(), {**self.EXPECTED, "team": "", "devices": ""}, NOW), [])

    def test_wrong_apps(self):
        good = self.app()
        debug = {**good["entitlements"], "get-task-allow": True}
        other = {**good["entitlements"], "application-identifier": "ABCDE12345.other.app"}
        for app in (
            self.app(info={**good["info"], "CFBundleIdentifier": "other.app"}),
            self.app(info={**good["info"], "CFBundleVersion": "700"}),
            self.app(info={**good["info"], "CFBundleShortVersionString": "0.1.1"}),
            self.app(info={**good["info"], "CFBundleSupportedPlatforms": ["iPhoneSimulator"]}),
            self.app(entitlements=debug), self.app(entitlements=other),
            self.app(certificate=b"other"), self.app(archs="arm64 x86_64"), self.app(platform="IOSSIMULATOR"),
        ):
            self.assertEqual(len(signing.app_problems(app, self.EXPECTED, NOW)), 1)
        for change in ({"team": "OTHER12345"}, {"devices": "00008110-0000000000000000"}):
            self.assertTrue(signing.app_problems(good, {**self.EXPECTED, **change}, NOW))

    def test_commands(self):
        with tempfile.TemporaryDirectory() as name:
            folder = pathlib.Path(name)
            valid = profile(ExpirationDate=signing.now() + datetime.timedelta(days=100))
            app = self.app(profile=valid)
            for file in ("Info", "profile", "entitlements"):
                (folder / f"{file}.plist").write_bytes(plistlib.dumps(app["info" if file == "Info" else file]))
            (folder / "certificate.der").write_bytes(CERTIFICATE)
            (folder / "archs.txt").write_text(app["archs"])
            (folder / "platform.txt").write_text(app["platform"])

            def run(*arguments, **env):
                result = subprocess.run([sys.executable, signing.__file__, *map(str, arguments)], env=env, capture_output=True, text=True)
                return result.returncode, result.stdout

            code, _ = run("entitlements", folder / "profile.plist", BUNDLE, folder / "out.plist")
            self.assertEqual((code, signing.load(folder / "out.plist")), (0, signing.entitlements(valid, BUNDLE)))
            self.assertEqual(run("certificates", folder / "profile.plist"), (0, hashlib.sha1(CERTIFICATE).hexdigest().upper() + "\n"))
            self.assertEqual(run("export-files", "ABCDE12345", BUNDLE, folder / "a.plist", folder / "b.plist")[0], 0)
            self.assertEqual(signing.load(folder / "b.plist")["method"], "release-testing")
            env = {"BUNDLE_ID": BUNDLE, "VERSION": "0.1.0", "BUILD": "701"}
            self.assertEqual(run("check", folder, **env)[0], 0)
            self.assertEqual(json.loads((folder / "info.json").read_text()), {"bundle_id": BUNDLE, "minimumOS": "26.0"})
            code, output = run("check", folder, **{**env, "BUILD": "702"})
            self.assertEqual(code, 1)
            self.assertIn("::error::The build number", output)


class SiteTests(unittest.TestCase):
    HOSTILE = '</script><script>alert(1)</script> & "x" ]]> {{SHA256}} \u202e\u0007\u2028end'

    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.folder = pathlib.Path(folder.name)

    def build(self):
        ipa = self.folder / "Tern.ipa"
        ipa.write_bytes(b"app")
        notes = make_site.make_notes("Add files\n" + self.HOSTILE)
        make_site.make_build(self.folder / "site", ipa, {"bundle_id": BUNDLE, "minimumOS": "26.0"}, notes, "0.1.0", 701,
                             datetime.datetime(2026, 12, 2, 3, 4, 5))
        return self.folder / "site"

    def test_notes(self):
        notes = make_site.make_notes("one\n\n" + self.HOSTILE + "\n" + "x" * 500)
        self.assertEqual(notes[0], "one")
        self.assertNotRegex(notes[1], "[\u202e\u0007\u2028]")
        self.assertEqual(len(notes[2]), 120)
        self.assertEqual(make_site.make_notes("\n".join(map(str, range(30))))[-1], "And 10 more changes")

    def test_page_escapes_and_has_no_open_placeholder(self):
        page = (self.build() / "index.html").read_text()
        self.assertEqual(page.count("<script"), 1)
        self.assertIn("&lt;script&gt;alert(1)&lt;/script&gt; &amp; &quot;x&quot;", page)
        self.assertEqual(re.findall(r"\{\{\w+\}\}", page), ["{{SHA256}}"])  # the one in the hostile note stays text
        self.assertIn('href="itms-services://?action=download-manifest&amp;url=https%3A%2F%2Ftoastyy-1.github.io%2Fssh-app%2Fmanifest.plist"', page)
        self.assertIn("2 December 2026", page)
        self.assertNotIn("No build yet", page)
        self.assertNotIn("<!-- ", page)

    def test_page_loads_nothing_from_other_hosts(self):
        page = (self.build() / "index.html").read_text()
        self.assertEqual(set(re.findall(r'\ssrc="([^"]+)"', page)), {"icon.png"})
        self.assertNotIn(" style=", page)
        self.assertIn("default-src &#x27;none&#x27;", page)
        script = re.search(r"<script>(.*?)</script>", page, re.S)[1]
        self.assertIn(make_site.csp_hash(script).strip("'"), page)

    def test_manifest(self):
        folder = self.build()
        item = plistlib.loads((folder / "manifest.plist").read_bytes())["items"][0]
        self.assertEqual(item["metadata"]["bundle-identifier"], BUNDLE)
        self.assertEqual([asset["kind"] for asset in item["assets"]], ["software-package", "display-image", "full-size-image"])
        name = urllib.parse.urlparse(item["assets"][0]["url"]).path.rpartition("/")[2]
        self.assertEqual((folder / name).read_bytes(), b"app")
        self.assertTrue(all(asset["url"].startswith(make_site.PAGE_URL) for asset in item["assets"]))

    def test_version_file(self):
        value = json.loads((self.build() / "version.json").read_text())
        self.assertEqual({key: value[key] for key in ("version", "build", "minimumOS", "publishedAt", "size")},
                         {"version": "0.1.0", "build": 701, "minimumOS": "26.0", "publishedAt": "2026-12-02T03:04:05Z", "size": 3})
        self.assertEqual(value["sha256"], hashlib.sha256(b"app").hexdigest())
        self.assertTrue(value["notes"].startswith("• Add files\n• </script>"))

    def test_largest_version_file_fits_the_limit_of_the_app(self):
        notes = make_site.make_notes("\n".join(["\U0001f426" * 500] * 100))
        text = make_site.version_file("0.1.0", 1, "26.0", "x", "x" * 64, 10**9, notes)
        self.assertLess(len(text.encode()), 64 * 1024)

    def test_empty_page(self):
        make_site.make_empty(self.folder / "site")
        page = (self.folder / "site/index.html").read_text()
        self.assertIn("No build yet", page)
        self.assertNotIn("itms-services", page)
        self.assertNotIn("{{", page)

    def test_app_uses_the_same_addresses(self):
        source = (make_site.ROOT / "App/Tern/Updates/UpdateChannel.swift").read_text()
        for address in (make_site.INSTALL_URL, make_site.PAGE_URL, make_site.PAGE_URL + "version.json"):
            self.assertIn(f'"{address}"', source)


if __name__ == "__main__":
    unittest.main()
