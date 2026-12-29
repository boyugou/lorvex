#!/usr/bin/env python3
"""Check that the changed Swift code compiles, in one light process.

A build of the app takes every processor for minutes and waits for the other heavy work on
this Mac (`script/heavy.sh`). This only checks types, one module at a time, against the modules
of the last build, so it does not wait and takes about a minute. It finds what the compiler
would refuse. It links nothing and runs nothing: the tests still need a build.

Of the package's tests it checks the files that differ and those that name a declaration that
differs (`script/changed_suites.py`); all of them would take several minutes. With `--since` it
looks only at what differs from a later commit, for work on top of changes that were checked.

Usage:
  script/typecheck.py                    the modules that differ from `main`, and those that use them
  script/typecheck.py LorvexApple        only the modules named
  script/typecheck.py --since HEAD       the tests that what is not committed yet can break
  script/typecheck.py --ios              for the iPhone, with the interface tests

The modules of the last build come from this checkout, or from another worktree of this
repository. A module that was built from other code than is here is checked anew as well.
LORVEX_BUILD_PRODUCTS names another folder of build products.
"""

from __future__ import annotations

import argparse
import json
import os
import re
import shutil
import subprocess
import sys
import time
from pathlib import Path

from changed_suites import DEFAULT_BASE, change, files_to_check

ROOT = Path(__file__).resolve().parents[1]
PRODUCTS = {
    "macosx": ("*/out/Products/Debug", "arm64-apple-macosx15.0"),
    "iphonesimulator": ("*/Build/Products/Debug-iphonesimulator", "arm64-apple-ios18.0-simulator"),
}
# Built by the Xcode project, not by the package.
INTERFACE_TESTS = "LorvexMobileUITests"
MAC_ONLY = {"LorvexApple", "LorvexMCPHost", "LorvexAppleTests", "LorvexCoreServiceTests"}
WATCH = {"LorvexWatch", "LorvexWatchApp", "LorvexWatchComplication"}


def run(*command: str, cwd: Path = ROOT) -> str:
    return subprocess.run(command, cwd=cwd, check=True, capture_output=True, text=True).stdout


def modules(ios: bool) -> dict[str, tuple[Path, set[str]]]:
    """Each module's folder and the modules it uses, in an order that builds."""
    found: dict[str, tuple[Path, set[str]]] = {}
    for package in (ROOT / "core", ROOT):
        for target in json.loads(run("swift", "package", "dump-package", cwd=package))["targets"]:
            name, folder = target["name"], "Tests" if target["type"] == "test" else "Sources"
            uses = {next(iter(kind.values()))[0] for kind in target["dependencies"]}
            tests_on_ios = ios and target["type"] == "test"
            if (package / folder / name).is_dir() and not tests_on_ios and not (ios and name in MAC_ONLY | WATCH):
                found[name] = (package / folder / name, uses)
    if ios:
        found[INTERFACE_TESTS] = (ROOT / "Tests" / INTERFACE_TESTS, set())
    ordered: dict[str, tuple[Path, set[str]]] = {}
    while len(ordered) < len(found):
        for name, (folder, uses) in found.items():
            if name not in ordered and uses & found.keys() <= ordered.keys():
                ordered[name] = (folder, uses & found.keys())
    return ordered


def used_by(names: list[str], known: dict[str, tuple[Path, set[str]]]) -> set[str]:
    """The modules that `names` use, directly or through others."""
    found: set[str] = set()
    waiting = list(names)
    while waiting:
        new = known[waiting.pop()][1] - found
        found |= new
        waiting += new
    return found


def with_users(changed: set[str], known: dict[str, tuple[Path, set[str]]]) -> list[str]:
    """The changed modules and every module that uses one of them."""
    chosen: set[str] = set()
    for name, (_, uses) in known.items():
        if name in changed or uses & chosen:
            chosen.add(name)
    return [name for name in known if name in chosen]


def changed_modules(known: dict[str, tuple[Path, set[str]]]) -> set[str]:
    base = run("git", "merge-base", DEFAULT_BASE, "HEAD").strip()
    paths = run("git", "diff", "--name-only", "--relative", base, "--", "*.swift").splitlines()
    paths += run("git", "ls-files", "--others", "--exclude-standard", "--", "*.swift").splitlines()
    return {name for name, (folder, _) in known.items() if any((ROOT / path).is_relative_to(folder) for path in paths)}


def built_module(products: Path, name: str) -> Path | None:
    """Where a build keeps a module: on its own, or in the framework that Xcode makes of it."""
    inside = f"{name}.framework/Modules/{name}.swiftmodule"
    places = (products / f"{name}.swiftmodule", products / "PackageFrameworks" / inside, products / inside)
    return next((place for place in places if place.is_dir()), None)


def built_at(module: Path) -> float:
    return max(part.stat().st_mtime for part in (module, *module.iterdir()))


def newest_build(found: list[Path]) -> Path:
    """The build whose newest module is the latest. A build leaves alone what did not change, so the
    time of any one module says little."""
    patterns = ("*.swiftmodule", "*.framework/Modules/*.swiftmodule", "PackageFrameworks/*.framework/Modules/*.swiftmodule")
    return max(found, key=lambda products: max(
        built_at(module) for pattern in patterns for module in products.glob(pattern) if module.is_dir()))


def last_build(pattern: str) -> Path | None:
    """The newest build products of this checkout, else of another worktree."""
    named = os.environ.get("LORVEX_BUILD_PRODUCTS")
    if named:
        return Path(named)
    trees = [line[9:] for line in run("git", "worktree", "list", "--porcelain").splitlines() if line.startswith("worktree ")]
    for roots in ([ROOT], [Path(tree) / "apps/apple" for tree in trees]):
        found = [path for root in roots for part in (".build", "dist") for path in root.glob(f"{part}/{pattern[2:]}")]
        found += [path for root in roots for path in root.glob(f"dist/{pattern}")]
        # A build of one product has only the packages that product uses.
        found = [path for path in found if all((path / f"{name}.swiftmodule").exists() for name in ("GRDB", "Markdown"))]
        if found:
            return newest_build(found)
    return None


def modules_built_from_other_code(known: dict[str, tuple[Path, set[str]]], products: Path) -> set[str]:
    """The modules in `products` whose code was not what this checkout holds."""
    tree = subprocess.run(
        ("git", "-C", str(products), "rev-parse", "--show-toplevel"), check=False, capture_output=True, text=True
    ).stdout.strip()
    if not tree:
        return set()
    theirs = Path(tree) / "apps/apple"
    paths: list[str] = []
    if not theirs.samefile(ROOT):
        paths += run("git", "diff", "--name-only", "--relative", "HEAD", "--", "*.swift", cwd=theirs).splitlines()
        head = run("git", "rev-parse", "HEAD", cwd=theirs).strip()
        paths += run("git", "diff", "--name-only", "--relative", head, "--", "*.swift", cwd=ROOT).splitlines()
    found: set[str] = set()
    for name, (folder, _) in known.items():
        module = built_module(products, name)
        if module is None:
            continue
        built = built_at(module)
        sources = (theirs / folder.relative_to(ROOT)).rglob("*.swift")
        if any((ROOT / path).is_relative_to(folder) for path in paths) or any(
            source.stat().st_mtime > built for source in sources
        ):
            found.add(name)
    return found


def package_options(products: Path) -> list[str]:
    """What the compiler needs to read the modules of the packages the app uses."""
    checkouts = next(
        (folder / part for folder in products.parents for part in ("checkouts", "SourcePackages/checkouts")
         if (folder / part).is_dir()), None)
    options: list[str] = []
    for file in sorted(checkouts.rglob("module.modulemap")) if checkouts else []:
        if "Tests" not in file.parts and "Benchmarks" not in file.parts:
            options += ["-Xcc", f"-fmodule-map-file={file}", "-Xcc", f"-I{file.parent}"]
    return options


def main() -> int:
    parser = argparse.ArgumentParser(description=(__doc__ or "").split("\n")[0])
    parser.add_argument("modules", nargs="*")
    parser.add_argument("--ios", action="store_true")
    parser.add_argument("--since", default=DEFAULT_BASE)
    arguments = parser.parse_args()

    known = modules(arguments.ios)
    unknown = set(arguments.modules) - known.keys()
    if unknown:
        parser.error(f"no such module here: {', '.join(sorted(unknown))}; there are: {', '.join(known)}")
    differing = set(with_users(changed_modules(known), known))
    asked = set(arguments.modules) or differing
    if not asked:
        print(f"No Swift file differs from {DEFAULT_BASE}.")
        return 0

    platform = "iphonesimulator" if arguments.ios else "macosx"
    pattern, target = PRODUCTS[platform]
    products = last_build(pattern)
    if products is None:
        print("No earlier build to check against. Build once, then use this.", file=sys.stderr)
        return 2
    # A module it holds is of use only when it was built from the code that is here.
    needed = differing | set(with_users(modules_built_from_other_code(known, products), known))
    chosen = [name for name in known if name in asked or name in used_by(list(asked), known) & needed]
    developer = Path(run("xcode-select", "-p").strip())
    if not (developer / "Platforms").is_dir():
        developer = Path("/Applications/Xcode.app/Contents/Developer")
    environment = {**os.environ, "DEVELOPER_DIR": str(developer)}
    sdk = subprocess.run(
        ["xcrun", "--sdk", platform, "--show-sdk-path"], env=environment, check=True, capture_output=True, text=True
    ).stdout.strip()
    frameworks = Path(sdk).parents[1]
    output = ROOT / ".build" / f"typecheck-{platform}"
    # Modules of an earlier run can be from another branch.
    shutil.rmtree(output, ignore_errors=True)
    output.mkdir(parents=True)
    options = package_options(products)
    plugins = developer / "Toolchains/XcodeDefault.xctoolchain/usr/lib/swift/host/plugins/testing"

    selected = {str(ROOT / path) for path in files_to_check(*change(arguments.since, with_core=True))}
    for name in chosen:
        folder, _ = known[name]
        files = [str(path) for path in sorted(folder.rglob("*.swift"))]
        # The Xcode project builds everything but the core package as frameworks.
        in_package = not arguments.ios or folder.is_relative_to(ROOT / "core")
        if in_package:
            generated = f"Intermediates.noindex/*/{products.name}/{name}-*.build/DerivedSources/resource_bundle_accessor.swift"
            files += [str(path) for path in products.parents[1].glob(generated)][:1]
        if in_package and folder.parent.name == "Tests":
            files = [part for file in files for part in (("-primary-file", file) if file in selected else (file,))]
            if "-primary-file" not in files:
                print(f"{name}: no test names what differs")
                continue
            server = developer / "Toolchains/XcodeDefault.xctoolchain/usr/bin/swift-plugin-server"
            mode = ["-frontend", "-typecheck", "-enable-objc-interop", "-plugin-path", str(plugins.parent),
                    "-external-plugin-path", f"{frameworks}/usr/lib/swift/host/plugins#{server}"]
        else:
            mode = ["-wmo", "-emit-module", "-emit-module-path", str(output / f"{name}.swiftmodule")]
        started = time.monotonic()
        result = subprocess.run(
            ["nice", "-n", "15", "xcrun", "--sdk", platform, "swiftc", *mode, "-module-name", name, "-swift-version", "6",
             "-target", target, "-sdk", sdk, "-D", "DEBUG", *(["-D", "SWIFT_PACKAGE"] if in_package else []),
             "-Onone", "-enable-testing", "-parse-as-library", "-diagnostic-style", "llvm",
             "-I", str(output), "-I", str(products), "-F", str(products), "-F", str(products / "PackageFrameworks"),
             "-F", str(frameworks / "Library/Frameworks"), "-I", str(frameworks / "usr/lib"),
             "-plugin-path", str(plugins), *options, *files],
            env=environment, capture_output=True, text=True, check=False)
        problems = sorted(set(re.findall(r"^\S+: error: .*$", result.stderr, re.MULTILINE)))
        for problem in problems or ([result.stderr[-2000:]] if result.returncode else []):
            print(problem.replace(f"{ROOT}/", ""))
        print(f"{name}: {'failed' if result.returncode else 'ok'} ({time.monotonic() - started:.0f} s)", flush=True)
        if result.returncode:
            print(f"Modules not named above are from the build in {products}.")
            return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
