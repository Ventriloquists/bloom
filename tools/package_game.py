"""Build local release candidates. Never uploads or publishes anything."""
import argparse
import hashlib
import json
from pathlib import Path
import plistlib
import shutil
import subprocess
import tempfile
import zipfile

ROOT = Path(__file__).resolve().parents[1]
EXTENSIONS = {".lua", ".bin", ".txt", ".ttf", ".png"}
REQUIRED = {
    "main.lua", "conf.lua", "data/words.txt", "data/vectors.bin",
    "data/meta.lua", "data/family.bin", "data/freq.bin", "data/hub.bin",
    "data/style.bin", "data/recipes.txt", "credits.txt",
}
# Davidobot/love.js c4f04e18 compatibility runtime (LOVE 11.5).
LOVEJS_WASM_SHA256 = "8e955d3ca1db20c2c3509313c0093cf81826fc391f509194f85562ac57c601fa"
WEB_PAGE_FILES = (
    "index.html", "favicon.svg", "apple-touch-icon.png", "site.webmanifest",
    "social-card.png", "sitemap.xml",
)


def archive_files(destination, files):
    """Use stable order, permissions and timestamps; exclude workstation metadata."""
    with zipfile.ZipFile(destination, "w", compression=zipfile.ZIP_DEFLATED) as archive:
        for name, source in sorted(files.items()):
            info = zipfile.ZipInfo(name, (2024, 1, 1, 0, 0, 0))
            info.compress_type = zipfile.ZIP_DEFLATED
            info.external_attr = 0o100644 << 16
            archive.writestr(info, source.read_bytes())
    with zipfile.ZipFile(destination) as archive:
        if archive.testzip() is not None:
            raise RuntimeError(f"Archive verification failed: {destination}")


def build_love(destination):
    game = ROOT / "game"
    files = {
        path.relative_to(game).as_posix(): path
        for path in game.rglob("*")
        if path.is_file() and not path.is_symlink()
        and path.suffix in EXTENSIONS
        and not any(part.startswith(".") for part in path.relative_to(game).parts)
    }
    missing = REQUIRED - files.keys()
    if missing:
        raise RuntimeError(f"Missing game assets: {', '.join(sorted(missing))}")
    files["licenses/SCOWL-Copyright.txt"] = ROOT / "tools/SCOWL-Copyright.txt"
    archive_files(destination, files)


def build_mac(runtime, love_file, destination, version):
    if not (runtime / "Contents/MacOS/love").is_file():
        raise RuntimeError(f"Not a LOVE application bundle: {runtime}")
    with tempfile.TemporaryDirectory(prefix="bloomcraft-build-") as temporary:
        app = Path(temporary) / "Bloomcraft.app"
        shutil.copytree(runtime, app, symlinks=True)
        shutil.copy2(love_file, app / "Contents/Resources/game.love")
        plist_path = app / "Contents/Info.plist"
        with plist_path.open("rb") as source:
            plist = plistlib.load(source)
        plist.update(
            CFBundleIdentifier="org.ventriloquists.bloomcraft",
            CFBundleName="Bloomcraft", CFBundleDisplayName="Bloomcraft",
            CFBundleShortVersionString=version, CFBundleVersion=version,
        )
        plist.pop("CFBundleDocumentTypes", None)
        plist.pop("UTExportedTypeDeclarations", None)
        with plist_path.open("wb") as target:
            plistlib.dump(plist, target)
        subprocess.run(["codesign", "--force", "--deep", "--sign", "-", str(app)], check=True)
        subprocess.run(["codesign", "--verify", "--deep", "--strict", str(app)], check=True)
        subprocess.run(
            ["ditto", "-c", "-k", "--keepParent", "--norsrc", str(app), str(destination)],
            check=True,
        )


def build_windows(runtime, love_file, destination):
    with tempfile.TemporaryDirectory(prefix="bloomcraft-build-") as temporary:
        executable = Path(temporary) / "Bloomcraft.exe"
        with executable.open("wb") as target:
            for source in (runtime / "love.exe", love_file):
                with source.open("rb") as stream:
                    shutil.copyfileobj(stream, target)
        files = {path.name: path for path in runtime.glob("*.dll")}
        for required in ("love.dll", "SDL2.dll", "lua51.dll"):
            if required not in files:
                raise RuntimeError(f"Missing Windows runtime library: {required}")
        files.update({"Bloomcraft.exe": executable, "license.txt": runtime / "license.txt"})
        archive_files(destination, files)


def build_web(love_file, destination):
    compiler = ROOT / "node_modules/love.js/index.js"
    if not compiler.is_file():
        raise RuntimeError("Browser compiler missing. Run npm ci first.")
    # The npm release stops at 11.4; package.json pins Davidobot/love.js master for 11.5.
    # npm skips integrity checks for git dependencies, so verify the reviewed runtime here.
    runtime_wasm = hashlib.sha256((compiler.parent / "src/compat/love.wasm").read_bytes()).hexdigest()
    if runtime_wasm != LOVEJS_WASM_SHA256:
        raise RuntimeError("Browser runtime is not the pinned LOVE 11.5 build. Run npm ci; "
                           "if love.js was upgraded on purpose, review it and update LOVEJS_WASM_SHA256.")
    output = destination.parent / "web"
    subprocess.run([
        "node", str(compiler), "-c", "-m", str(512 * 1024 * 1024),
        "-t", "Bloomcraft", str(love_file), str(output),
    ], check=True)
    for name in WEB_PAGE_FILES:
        shutil.copy2(ROOT / "tools/web" / name, output / name)
    shutil.copy2(ROOT / "game/credits.txt", output / "credits.txt")
    shutil.copy2(ROOT / "node_modules/love.js/LICENSE", output / "lovejs-license.txt")
    runtime_path = output / "love.js"
    runtime = runtime_path.read_text()
    anchor = "return Love.ready"
    if runtime.count(anchor) != 1:
        raise RuntimeError("love.js runtime changed: review the filesystem sync export")
    # Upstream only syncs on beforeunload, which browsers need not finish.
    runtime = runtime.replace(anchor,
        'Module["syncFilesystem"] = function(callback) { FS.syncfs(false, callback); };\n' + anchor)
    load_error = 'if(err){Module["printErr"](err)}else{Module.removeRunDependency("IDBFS_sync")}'
    if runtime.count(load_error) != 1:
        raise RuntimeError("love.js runtime changed: review the storage initialization error handler")
    runtime = runtime.replace(load_error,
        'if(err){Module["printErr"](err);Module["onAbort"]("Browser storage could not be opened: "+err)}'
        'else{Module.removeRunDependency("IDBFS_sync")}')
    runtime_path.write_text(runtime)
    files = {name: output / name for name in (
        *WEB_PAGE_FILES, "game.js", "game.data", "love.js", "love.wasm", "credits.txt", "lovejs-license.txt",
    )}
    notices = {f"licenses/{path.name}": path for path in (ROOT / "game/licenses").glob("*.txt")}
    notices["licenses/SCOWL-Copyright.txt"] = ROOT / "tools/SCOWL-Copyright.txt"
    for path in (ROOT / "game/assets/fonts").glob("OFL-*.txt"):
        notices[f"assets/fonts/{path.name}"] = path
    for name, source in notices.items():
        target = output / name
        target.parent.mkdir(parents=True, exist_ok=True)
        shutil.copy2(source, target)
        files[name] = target
    archive_files(destination, files)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--web", action="store_true", help="Also compile the experimental browser build")
    parser.add_argument("--mac-app", type=Path, help="Also bundle this local LOVE.app as an ad-hoc signed macOS app")
    parser.add_argument("--win64", type=Path, help="Also bundle this extracted LOVE win64 runtime")
    args = parser.parse_args()
    version = json.loads((ROOT / "package.json").read_text())["version"]
    dist = ROOT / "dist"
    dist.mkdir(exist_ok=True)
    love_file = dist / "Bloomcraft.love"
    build_love(love_file)
    outputs = [love_file]
    if args.win64:
        output = dist / "Bloomcraft-Windows-x86_64.zip"
        build_windows(args.win64, love_file, output)
        outputs.append(output)
    if args.mac_app:
        output = dist / "Bloomcraft-macOS.zip"
        build_mac(args.mac_app.resolve(), love_file, output, version)
        outputs.append(output)
    if args.web:
        output = dist / "Bloomcraft-web.zip"
        build_web(love_file, output)
        outputs.append(output)
    for output in outputs:
        digest = hashlib.sha256(output.read_bytes()).hexdigest()
        output.with_suffix(output.suffix + ".sha256").write_text(f"{digest}  {output.name}\n")
        print(f"Built {output.relative_to(ROOT)} ({output.stat().st_size:,} bytes)")


if __name__ == "__main__":
    main()
