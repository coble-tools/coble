import os
import shutil
import subprocess
cwd = os.path.dirname(os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__)))))


"""
pytest tests/github/working/test_set1_export_sources.py -s
"""

def build(recipe, env):
    result = subprocess.run(['bash', 'code/coble', 'build', '--recipe', str(recipe), '--env', env, '--rebuild'],
        cwd=cwd, capture_output=True, text=True)
    print(result.stdout[-3000:])
    print(result.stderr[-3000:])
    assert result.returncode == 0

def run_in_env(env, *command):
    result = subprocess.run(['conda', 'run', '--name', env, *command], capture_output=True, text=True, check=True)
    return sorted(line for line in result.stdout.splitlines() if line.strip())

def installed(env, tmp_path):
    script = tmp_path / 'versions.R'
    script.write_text('''for (p in c("abind", "here", "rprojroot", "praise", "testHelp", "prettyunits", "BiocVersion", "BiocGenerics")) {
        d <- packageDescription(p)
        cat("R", p, d$Version, d$RemoteSha, d$RemoteUrl, "\\n")
    }''')
    r = [line for line in run_in_env(env, 'Rscript', str(script)) if line.startswith('R ')]
    pip = [line for line in run_in_env(env, 'python', '-m', 'pip', 'freeze') if line.startswith(('sampleproject', 'six'))]
    return r + pip

def test_coble_export_sources(tmp_path):
    # packages from GitHub, a url and pip must be the same when rebuilt from the export
    recipe = tmp_path / 'sources.cbl'
    shutil.copy(os.path.join(cwd, 'tests/fixtures/sources.cbl'), recipe)

    build(recipe, 'sources1')
    export = tmp_path / 'sources_export.cbl'
    text = export.read_text()
    print(text[text.index('r-package:'):])
    assert '  - abind=1.4-5\n' in text
    assert text.index('  - rprojroot=2.0.4\n') < text.index('  - here=1.0.1\n')
    assert text.index('  - BiocVersion=3.19.1\n') < text.index('  - BiocGenerics=0.50.0\n')
    assert '  - r-lib/pkgload/tests/testthat/testHelp@96ec0d347598dac5a5eda49302ba4476dfbf4991\n' in text
    assert '  - https://github.com/r-lib/prettyunits/archive/refs/tags/v1.2.0.tar.gz\n' in text
    assert '#  - python -m pip install https://files.pythonhosted.org' in text

    build(export, 'sources2')
    first = installed('sources1', tmp_path)
    second = installed('sources2', tmp_path)
    print("\n".join(first))
    print("\n".join(second))
    assert len(first) == 10
    assert first == second
