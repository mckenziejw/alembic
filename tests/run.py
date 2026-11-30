"""Run Alembic's Lua tests on Lua 5.1, the version WoW embeds.

Each tests/test_*.lua file runs in a fresh Lua state with tests/wow.lua loaded first, so no state
leaks between files. A test is `test("name", function() ... end)`; `check(cond, msg)` fails it.

    uv run --with lupa python tests/run.py           # all tests
    uv run --with lupa python tests/run.py ledger    # files whose name contains "ledger"
"""
import pathlib
import sys

from lupa import lua51

ROOT = pathlib.Path(__file__).resolve().parent.parent
TESTS = ROOT / "tests"

PRELUDE = r"""
results = {}
function test(name, fn)
  local ok, err = pcall(fn)
  results[#results + 1] = { name = name, ok = ok, err = err and tostring(err) or nil }
end
function check(cond, msg)
  if not cond then error(msg or "check failed", 2) end
end
function eq(a, b, msg)
  if a ~= b then error((msg or "values differ") .. ": expected " .. tostring(b) .. ", got " .. tostring(a), 2) end
end
"""


def run_file(path: pathlib.Path) -> tuple[int, int]:
    lua = lua51.LuaRuntime(unpack_returned_tuples=True)
    lua.execute(PRELUDE)
    # The addon's files sit at the top of the repository, whatever its folder is called.
    lua.globals().ALEMBIC_ROOT = str(ROOT).replace("\\", "/")
    lua.globals().ADDON_NAME = "Alembic"
    lua.execute((TESTS / "wow.lua").read_text(encoding="utf-8"))
    try:
        lua.execute(path.read_text(encoding="utf-8"))
    except Exception as exc:  # a test file that does not even load
        print(f"  ERROR loading {path.name}: {exc}")
        return 0, 1
    passed = failed = 0
    results = lua.globals().results
    for i in range(1, len(results) + 1):
        r = results[i]
        if r.ok:
            passed += 1
        else:
            failed += 1
            print(f"  FAIL {path.stem}: {r.name}\n       {r.err}")
    errors = lua.globals().client.errors
    for i in range(1, len(errors) + 1):
        failed += 1
        print(f"  FAIL {path.stem}: error raised inside an event handler\n       {errors[i]}")
    return passed, failed


def main() -> int:
    pattern = sys.argv[1] if len(sys.argv) > 1 else ""
    total_pass = total_fail = 0
    for path in sorted(TESTS.glob("test_*.lua")):
        if pattern in path.stem:
            p, f = run_file(path)
            print(f"{path.stem}: {p} passed, {f} failed")
            total_pass += p
            total_fail += f
    print(f"\n{total_pass} passed, {total_fail} failed")
    return 1 if total_fail else 0


if __name__ == "__main__":
    sys.exit(main())
