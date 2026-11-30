"""Copy this checkout of Alembic into the game's AddOns folder.

The game runs its own copy, not this folder, so editing files here never changes an addon that's
loaded. Run this when you want the game to have what's here:

    python tools/deploy.py                    # into the client found on this computer
    python tools/deploy.py --game "<folder>"  # another client, e.g. .../World of Warcraft/_forever_

Only the addon is copied: Alembic.toc and the files it lists. The copy is built beside the
installed one and swapped in whole, so the game never sees half of it.

Then, in game: /reload. If the list of files changed, or it's the first install, restart the game
instead: a client only loads files that existed when it started. The script says which.

A copy made this way has no version (the release packager stamps that), so it neither announces
one to the guild nor is told about newer ones.
"""
import argparse
import os
import pathlib
import shutil
import subprocess
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
NAME = "Alembic"
GAMES = [  # where to look when --game isn't given, first found wins
    "/Applications/World of Warcraft/_forever_",
    r"C:\Program Files (x86)\World of Warcraft\_forever_",
]


class DeployError(Exception):
    pass


def listed(root: pathlib.Path) -> list[str]:
    """The .toc and the files it loads, as paths under root."""
    toc = root / f"{NAME}.toc"
    if not toc.is_file():
        raise DeployError(f"no {NAME}.toc in {root}")
    out = [toc.name]
    for line in toc.read_text(encoding="utf-8").splitlines():
        line = line.strip()
        if line and not line.startswith("#"):
            path = line.replace("\\", "/")
            if not (root / path).is_file():
                raise DeployError(f"{NAME}.toc lists {path}, which isn't there")
            out.append(path)
    return out


def files(folder: pathlib.Path) -> set[str]:
    if not folder.is_dir():
        return set()
    return {p.relative_to(folder).as_posix() for p in folder.rglob("*") if p.is_file()}


def deploy(root: pathlib.Path, addons: pathlib.Path) -> bool:
    """Copies the addon to addons/Alembic. Returns whether the game must restart to load it."""
    if not addons.is_dir():
        raise DeployError(f"no AddOns folder at {addons}")
    target, staged, old = addons / NAME, addons / f".{NAME}.new", addons / f".{NAME}.old"
    if target.is_symlink():
        raise DeployError(f"{target} is a link; remove it and run this again")
    if target.exists() and not (target / f"{NAME}.toc").is_file():
        raise DeployError(f"{target} isn't an {NAME} install; not replacing it")
    before = files(target) if target.exists() else None
    for left in (staged, old):  # from a run that was interrupted
        if left.exists():
            shutil.rmtree(left)
    for path in listed(root):
        (staged / path).parent.mkdir(parents=True, exist_ok=True)
        shutil.copy2(root / path, staged / path)
    if target.exists():
        os.rename(target, old)
    os.rename(staged, target)
    if old.exists():
        shutil.rmtree(old)
    return before is None or before != files(target)


def running() -> bool:
    """Whether a WoW client seems to be running. A guess: False when we can't tell."""
    try:
        if os.name == "nt":
            return "wow" in subprocess.run(["tasklist"], capture_output=True, text=True, timeout=10).stdout.lower()
        return subprocess.run(["pgrep", "-if", "World of Warcraft"], capture_output=True, timeout=10).returncode == 0
    except (OSError, subprocess.SubprocessError):
        return False


def main(argv: list[str]) -> int:
    ap = argparse.ArgumentParser(description="Copy Alembic into the game's AddOns folder.")
    ap.add_argument("--game", help="the client's folder, e.g. .../World of Warcraft/_forever_")
    args = ap.parse_args(argv)
    game = pathlib.Path(args.game) if args.game else next((pathlib.Path(g) for g in GAMES if os.path.isdir(g)), None)
    if game is None:
        print('no game client found; pass --game "<folder>"')
        return 2
    addons = game / "Interface" / "AddOns"
    try:
        restart = deploy(ROOT, addons)
    except (DeployError, OSError) as exc:
        print(f"not deployed: {exc}")
        return 1
    print(f"deployed {NAME} to {addons / NAME}")
    if restart:
        print("it's new or its list of files changed: restart the game (a /reload can't load new files)")
    elif running():
        print("/reload in game to use it")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
