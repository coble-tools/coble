import json
import os
import shutil
import subprocess
cwd = os.path.dirname(os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__)))))


"""
pytest tests/github/working/test_set1_circle_platform.py -s
"""

def build(recipe, env):
    result = subprocess.run(['bash', 'code/coble', 'build', '--recipe', str(recipe), '--env', env, '--rebuild'],
        cwd=cwd, capture_output=True, text=True)
    print(result.stdout[-3000:])
    print(result.stderr[-3000:])
    assert result.returncode == 0

def packages(env):
    result = subprocess.run(['conda', 'list', '--name', env, '--json'], capture_output=True, text=True, check=True)
    return {(p['name'], p['version'], p['build_string']) for p in json.loads(result.stdout)}

def test_coble_circle_platform(tmp_path):
    # rebuild from the platform export, eg circle_export_linux-64.cbl, and expect identical builds
    recipe = tmp_path / 'circle.cbl'
    shutil.copy(os.path.join(cwd, 'tests/fixtures/circle.cbl'), recipe)

    build(recipe, 'circplat1')
    exports = list(tmp_path.glob('circle_export_*.cbl'))
    assert len(exports) == 1, exports
    build(exports[0], 'circplat2')

    first = packages('circplat1')
    second = packages('circplat2')
    print(f"{exports[0].name}: {len(first)} and {len(second)} packages")
    print("Only in first:", sorted(first - second))
    print("Only in second:", sorted(second - first))
    assert len(first) > 0
    assert first == second
