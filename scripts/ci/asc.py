#!/usr/bin/env python3
"""Prepares the Apple developer account through the App Store Connect API.

    asc.py key-file <path>   writes ASC_KEY_P8 (text or base64) to a file that only this user can read
    asc.py prepare <path>    registers the bundle identifier, NFC and the devices, if necessary

Environment: ASC_KEY_P8, ASC_KEY_ID, ASC_ISSUER_ID, APPLE_TEAM_ID, DEVICE_UDIDS, BUNDLE_ID.
Uses only the Python standard library and the openssl command.
"""
import base64
import json
import os
import re
import subprocess
import sys
import time
import urllib.error
import urllib.parse
import urllib.request

API = "https://api.appstoreconnect.apple.com/v1/"


class SetupError(Exception):
    """A problem that the owner of the account can solve. The text contains no secrets."""


def base64url(data):
    return base64.urlsafe_b64encode(data).rstrip(b"=").decode()


def key_pem(secret):
    """Accepts the text of the .p8 file or its base64 form."""
    text = secret.replace("\\n", "\n").strip()
    if "-----BEGIN" not in text:
        try:
            text = base64.b64decode("".join(text.split()), validate=True).decode("ascii").strip()
        except ValueError:
            raise SetupError("ASC_KEY_P8 is neither the text of the .p8 file nor base64.") from None
    if not re.fullmatch(r"-----BEGIN PRIVATE KEY-----[A-Za-z0-9+/=\s]+-----END PRIVATE KEY-----", text):
        raise SetupError("ASC_KEY_P8 is not a .p8 private key.")
    return text + "\n"


def device_ids(text):
    """UDIDs in the two forms that iPhones have: 00008110-001122334455667F, or 40 hexadecimal digits."""
    found = []
    for item in re.split(r"[\s,;]+", text.strip()):
        if re.fullmatch(r"[0-9A-Fa-f]{8}-[0-9A-Fa-f]{16}", item):
            found.append(item.upper())
        elif re.fullmatch(r"[0-9A-Fa-f]{40}", item):
            found.append(item.lower())
        elif item:
            raise SetupError(f"Value {len(found) + 1} in DEVICE_UDIDS is not a UDID.")
    if not found:
        raise SetupError("DEVICE_UDIDS is empty.")
    return list(dict.fromkeys(found))


def raw_signature(der):
    """Converts an ECDSA P-256 signature from DER to the 64 bytes r || s that a JWT needs."""
    if len(der) < 8 or der[0] != 0x30 or der[1] != len(der) - 2:
        raise ValueError("not a P-256 signature")
    parts, rest = [], der[2:]
    for _ in range(2):
        if len(rest) < 2 or rest[0] != 0x02 or len(rest) < 2 + rest[1]:
            raise ValueError("not a P-256 signature")
        number = int.from_bytes(rest[2:2 + rest[1]], "big")
        parts.append(number.to_bytes(32, "big"))
        rest = rest[2 + rest[1]:]
    if rest:
        raise ValueError("not a P-256 signature")
    return b"".join(parts)


def make_token(key_path, key_id, issuer_id, now=None):
    """An ES256 token for 10 minutes. Apple accepts 20 minutes at most."""
    now = int(time.time() if now is None else now)
    header = {"alg": "ES256", "kid": key_id, "typ": "JWT"}
    claims = {"iss": issuer_id, "iat": now, "exp": now + 600, "aud": "appstoreconnect-v1"}
    signed = ".".join(base64url(json.dumps(part, separators=(",", ":")).encode()) for part in (header, claims))
    result = subprocess.run(
        ["openssl", "dgst", "-sha256", "-sign", key_path], input=signed.encode(), capture_output=True)
    if result.returncode != 0:
        raise SetupError("openssl cannot sign with ASC_KEY_P8. Is it the complete .p8 file?")
    return f"{signed}.{base64url(raw_signature(result.stdout))}"


class APIError(Exception):
    def __init__(self, status, codes):
        super().__init__(f"HTTP {status}: {', '.join(codes) or 'no details'}")
        self.status, self.codes = status, codes


class Client:
    def __init__(self, token):
        self.token = token

    def call(self, method, path, query=None, body=None):
        url = API + path + ("?" + urllib.parse.urlencode(query) if query else "")
        request = urllib.request.Request(url, method=method, data=json.dumps(body).encode() if body else None)
        request.add_header("Authorization", f"Bearer {self.token}")
        request.add_header("Content-Type", "application/json")
        for attempt in range(4):
            try:
                with urllib.request.urlopen(request, timeout=30) as response:
                    return json.load(response)
            except urllib.error.HTTPError as error:
                if error.code in (429, 500, 502, 503, 504) and method == "GET" and attempt < 3:
                    time.sleep(5 * 2 ** attempt)
                    continue
                # Apple's detail text can repeat a UDID, so only the codes go into the log.
                try:
                    codes = [str(item.get("code", "")) for item in json.load(error).get("errors", [])]
                except (ValueError, AttributeError):
                    codes = []
                raise APIError(error.code, [re.sub(r"[^A-Za-z0-9._-]", "", code) for code in codes]) from None

    def pages(self, path, query):
        """All items of a list. Follows only the cursor, never the URL that the answer contains."""
        while True:
            answer = self.call("GET", path, query)
            yield from answer["data"]
            following = answer.get("links", {}).get("next")
            cursor = urllib.parse.parse_qs(urllib.parse.urlparse(following or "").query).get("cursor")
            if not cursor:
                return
            query = {**query, "cursor": cursor[0]}


def ensure_bundle_id(client, bundle_id):
    # The filter also returns longer identifiers that start with the same text.
    for item in client.pages("bundleIds", {"filter[identifier]": bundle_id, "limit": 200}):
        if item["attributes"]["identifier"] == bundle_id:
            print("The bundle identifier is registered.")
            return item["id"]
    attributes = {"identifier": bundle_id, "name": "Tern", "platform": "IOS"}
    try:
        item = client.call("POST", "bundleIds", body={"data": {"type": "bundleIds", "attributes": attributes}})["data"]
    except APIError as error:
        if error.status == 409:
            raise SetupError(f"Apple refused the bundle identifier {bundle_id}. Another team probably has it. "
                             "Choose a different one in the repository variable BUNDLE_ID.") from None
        raise
    print("The bundle identifier was registered.")
    return item["id"]


def ensure_nfc(client, bundle):
    """Permits the app to use security keys over NFC. `bundle` is the ID that Apple gave to the bundle identifier."""
    path = f"bundleIds/{urllib.parse.quote(bundle, safe='')}/bundleIdCapabilities"
    if any(item["attributes"]["capabilityType"] == "NFC_TAG_READING" for item in client.call("GET", path)["data"]):
        print("NFC is on.")
        return
    client.call("POST", "bundleIdCapabilities", body={"data": {
        "type": "bundleIdCapabilities",
        "attributes": {"capabilityType": "NFC_TAG_READING"},
        "relationships": {"bundleId": {"data": {"type": "bundleIds", "id": bundle}}},
    }})
    print("NFC was turned on.")


def ensure_devices(client, wanted):
    known = {item["attributes"]["udid"].lower(): item for item in client.pages("devices", {"limit": 200})}
    for number, udid in enumerate(wanted, 1):
        item = known.get(udid.lower())
        if item is None:
            attributes = {"name": f"iPhone {udid[-4:]}", "platform": "IOS", "udid": udid}
            item = client.call("POST", "devices", body={"data": {"type": "devices", "attributes": attributes}})["data"]
            print(f"Device {number} was registered.")
        elif item["attributes"]["status"] == "DISABLED":
            change = {"type": "devices", "id": item["id"], "attributes": {"status": "ENABLED"}}
            item = client.call("PATCH", f"devices/{urllib.parse.quote(item['id'], safe='')}", body={"data": change})["data"]
            print(f"Device {number} was turned on again.")
        else:
            print(f"Device {number} is registered.")
        status = item["attributes"]["status"]
        if status != "ENABLED":
            raise SetupError(f"Apple has not released device {number} yet (status {status}). "
                             "For a new device this can take up to 72 hours. Run the workflow again later.")


def explain(error):
    if error.status == 401:
        return "Apple rejected the API key. Check ASC_KEY_ID, ASC_ISSUER_ID and ASC_KEY_P8, and that the key is not revoked."
    if error.status == 403:
        if any("AGREEMENT" in code for code in error.codes):
            return "The account holder must accept a new agreement at developer.apple.com before the API works."
        return "The API key has no permission for this. It must be a team key with the role Admin."
    return f"Apple's API answered with {error}"


def check_identifiers(env):
    for name, pattern in {
        "ASC_KEY_ID": r"[A-Z0-9]{8,14}",
        "ASC_ISSUER_ID": r"[0-9a-fA-F]{8}(-[0-9a-fA-F]{4}){3}-[0-9a-fA-F]{12}",
        "APPLE_TEAM_ID": r"[A-Z0-9]{10}",
        "BUNDLE_ID": r"[A-Za-z0-9-]+(\.[A-Za-z0-9-]+)+",
    }.items():
        if not re.fullmatch(pattern, env.get(name, "")):
            raise SetupError(f"{name} does not have the correct form. Remove spaces and line breaks.")


def main():
    command, path = sys.argv[1:]
    env = os.environ
    if command == "key-file":
        with os.fdopen(os.open(path, os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o600), "w") as file:
            file.write(key_pem(env["ASC_KEY_P8"]))
    elif command == "prepare":
        check_identifiers(env)
        devices = device_ids(env["DEVICE_UDIDS"])
        client = Client(make_token(path, env["ASC_KEY_ID"], env["ASC_ISSUER_ID"]))
        ensure_nfc(client, ensure_bundle_id(client, env["BUNDLE_ID"]))
        ensure_devices(client, devices)
    else:
        sys.exit(__doc__)


if __name__ == "__main__":
    try:
        main()
    except SetupError as error:
        sys.exit(f"::error::{error}")
    except APIError as error:
        sys.exit(f"::error::{explain(error)}")
    except urllib.error.URLError as error:
        sys.exit(f"::error::Cannot reach Apple's API: {error.reason}")
