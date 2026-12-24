#!/usr/bin/env python3
"""First step of a release: decides how to sign, the version and the build number.

It never receives a secret. The workflow passes only "true" or "false" for each one (HAS_<NAME>).
"""
import os
import pathlib
import re
import sys

MODES = {
    "certificate": ["SIGNING_CERT_P12_BASE64", "SIGNING_CERT_PASSWORD", "PROVISIONING_PROFILE_BASE64"],
    "api-key": ["ASC_KEY_P8", "ASC_KEY_ID", "ASC_ISSUER_ID", "APPLE_TEAM_ID", "DEVICE_UDIDS"],
}
TITLES = {
    "api-key": "Mode A: App Store Connect API key (a .p8 file)",
    "certificate": "Mode B: certificate and provisioning profile (a .p12 and a .mobileprovision file)",
}


def missing_secrets(env):
    return {mode: [name for name in names if env.get(f"HAS_{name}") != "true"] for mode, names in MODES.items()}


def choose_mode(missing):
    """If both modes are complete, the certificate wins: it needs no Apple service and no Admin key."""
    return next((mode for mode in MODES if not missing[mode]), "none")


def marketing_version(project_text):
    versions = set(re.findall(r"MARKETING_VERSION = ([^;]+);", project_text))
    if len(versions) != 1:
        raise ValueError(f"The project must have exactly one MARKETING_VERSION, found {sorted(versions)}")
    version = versions.pop().strip('"')
    if not re.fullmatch(r"\d{1,4}(\.\d{1,4}){1,2}", version):
        raise ValueError(f"MARKETING_VERSION is not a version number: {version}")
    return version


def build_number(run_number, run_attempt):
    """Increases with each run, and with each repeat of a run. GitHub permits fewer than 100 repeats."""
    return int(run_number) * 100 + int(run_attempt)


def release_tags(text):
    """Pairs of (build, tag) from `git tag` or `git ls-remote --tags`, oldest build first."""
    found = re.findall(r"(?m)(?:^|refs/tags/)(v\d+(?:\.\d+){1,2}-(\d+))$", text)
    return sorted({(int(build), tag) for tag, build in found})


# The jobs of ci.yml that must pass before a release. "App (all tests, ...)" is not here, because it needs a type of Mac
# that GitHub often does not have.
REQUIRED_JOBS = {
    "Release scripts", "TernKit (Linux, real OpenSSH)", "TernKit (macOS)", "Build for a real iPhone",
    "App (unit tests, macos-26-intel)",
}


def is_tested(jobs_text):
    """True if each required job passed for this commit. The text has one line for each job: name, tab, conclusion."""
    results = {}
    for line in jobs_text.splitlines():
        name, _, conclusion = line.partition("\t")
        results.setdefault(name, set()).add(conclusion)
    return all("success" in results.get(name, ()) for name in REQUIRED_JOBS)


def unconfigured_summary(missing, docs_url):
    lines = ["## No app was built: signing is not set up yet", ""]
    if any(len(missing[mode]) < len(MODES[mode]) for mode in MODES):
        lines += ["Some secrets exist, but no mode is complete.", ""]
    lines += ["This is not an error. To get an installable app, complete **one** of these modes.", ""]
    for mode in ("api-key", "certificate"):
        lines.append(f"### {TITLES[mode]}")
        lines += [f"- `{name}`: {'missing' if name in missing[mode] else 'present'}" for name in MODES[mode]]
        lines.append("")
    lines.append(f"Add them in the GitHub environment `release`. Step by step: [docs/RELEASE.md]({docs_url})")
    return "\n".join(lines) + "\n"


def main():
    env = os.environ
    tags = release_tags(sys.stdin.read())
    missing = missing_secrets(env)
    mode = choose_mode(missing)
    has_pages = env.get("PAGES_BUILD_TYPE") == "workflow"
    build = build_number(env["GITHUB_RUN_NUMBER"], env["GITHUB_RUN_ATTEMPT"])
    version = marketing_version(pathlib.Path("App/Tern.xcodeproj/project.pbxproj").read_text())
    docs_url = f"{env['GITHUB_SERVER_URL']}/{env['GITHUB_REPOSITORY']}/blob/main/docs/RELEASE.md"

    summary = ""
    if mode == "none":
        summary = unconfigured_summary(missing, docs_url)
        if not has_pages:
            summary += "\nGitHub Pages is off, so the install page was not published. "
            summary += "Turn it on in Settings > Pages > Source: **GitHub Actions**.\n"
    elif not has_pages:
        sys.exit("::error::Turn on GitHub Pages first: Settings > Pages > Source: GitHub Actions. "
                 "Without it there is no install link.")
    elif tags and tags[-1][0] >= build:
        sys.exit(f"::error::Release {tags[-1][1]} is newer than this run. Start a new run, do not repeat an old one.")

    # Do not replace the page of a real release with the empty page.
    empty_page = mode == "none" and has_pages and not tags
    jobs = pathlib.Path(env["CI_JOBS"])
    tested = jobs.exists() and is_tested(jobs.read_text())
    outputs = {"mode": mode, "version": version, "build": build, "empty_page": str(empty_page).lower(),
               "tested": str(tested).lower()}
    with open(env["GITHUB_OUTPUT"], "a") as file:
        file.writelines(f"{key}={value}\n" for key, value in outputs.items())
    with open(env["GITHUB_STEP_SUMMARY"], "a") as file:
        file.write(summary or f"Tern {version} ({build}), signed with {TITLES[mode]}\n")


if __name__ == "__main__":
    main()
