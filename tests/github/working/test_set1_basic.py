import subprocess#
import os
import re
cwd = os.path.dirname(os.path.dirname(os.path.dirname(os.path.dirname(__file__))))
#print(f"Current working directory: {cwd}")


def test_coble_help():
    """Test that the coble utility runs and shows help."""
    result = subprocess.run([
        'bash', 'code/coble', '--help'
    ], cwd=cwd, capture_output=True, text=True)
    #print(result)
    assert result.returncode == 0
    assert 'usage' in result.stdout.lower() or 'help' in result.stdout.lower()


def run_coble(*args, prefix=None):
    env = dict(os.environ)
    env.pop('CONDA_PREFIX', None)
    # this can activate another environment each time bash starts
    env.pop('BASH_ENV', None)
    if prefix:
        env['CONDA_PREFIX'] = str(prefix)
    return subprocess.run(['bash', 'code/coble', *args], cwd=cwd, capture_output=True, text=True, env=env)


def test_coble_help_lists_commands():
    result = run_coble('--help')
    for command in ['template', 'build', 'export', 'compare', 'network', 'me', 'validate']:
        assert re.search(rf'^  {command} ', result.stdout, re.M), command


def test_coble_version():
    result = run_coble('--version')
    assert result.returncode == 0
    assert re.search(r'^coble \d+\.\d+\.\d+$', result.stdout, re.M)


def test_coble_unknown_command():
    result = run_coble('biuld')
    assert result.returncode == 1
    assert 'Not a valid command' in result.stderr
    assert 'Usage' in result.stdout


def test_coble_me_and_validate_without_an_environment(tmp_path):
    result = run_coble('me', prefix=tmp_path)
    assert result.returncode == 1
    assert 'No recipe directory' in result.stderr
    result = run_coble('validate', prefix=tmp_path)
    assert result.returncode == 1
    assert 'No validate.sh' in result.stderr
    result = run_coble('validate')
    assert result.returncode == 1
    assert 'No active conda environment' in result.stderr


def test_coble_me_and_validate(tmp_path):
    (tmp_path / 'coble-recipe').mkdir()
    (tmp_path / 'coble-recipe' / 'x.cbl').write_text('coble:\n')
    (tmp_path / 'coble-recipe' / 'x_export.cbl').write_text('# COBLE:export, test header\n')
    result = run_coble('me', prefix=tmp_path)
    assert result.returncode == 0
    assert 'x.cbl' in result.stdout
    assert '# COBLE:export, test header' in result.stdout

    (tmp_path / 'bin').mkdir()
    script = tmp_path / 'bin' / 'validate.sh'
    script.write_text('#!/usr/bin/env bash\necho checked\nexit 3\n')
    script.chmod(0o755)
    result = run_coble('validate', prefix=tmp_path)
    assert 'checked' in result.stdout
    # a failed validation has to fail coble too
    assert result.returncode == 3


OLD_EXPORT = """# COBLE:export
channels:
  - conda-forge
languages:
  - r-base=4.4.1@conda-forge
conda:
  - zlib=1.3.1@conda-forge
r-conda:
  - xml=3.99_0.17@conda-forge
pip:
  - leidenalg==0.8.10
  - humanize==4.17.0
"""
NEW_EXPORT = """# COBLE:export
channels:
  - conda-forge
languages:
  - r-base==4.4.2@conda-forge
r-package:
  - XML=3.99-0.17
conda:
  - zlib==1.3.1@conda-forge
pip:
  - humanize==4.17.0
"""


def test_coble_dependencies_false_reaches_conda(tmp_path):
    for value, option in [('false', '--no-deps'), ('NA', '--no-update-deps')]:
        recipe = tmp_path / 'deps.cbl'
        script = tmp_path / 'deps.sh'
        recipe.write_text('coble:\n  - environment: x\nchannels:\n  - conda-forge\nlanguages:\n  - python=3.12\n'
                          f'flags:\n  - dependencies: {value}\nconda:\n  - zlib==1.3.1\n')
        subprocess.run(['bash', 'code/coble-recipise.sh', '--recipe', str(recipe), '--env', 'x',
                        '--output', str(script), '--outdir', str(tmp_path)], cwd=cwd, check=True, capture_output=True)
        assert re.search(rf'^conda install .* {option} \\\n'.replace('conda', r'\S*conda', 1) + 'zlib==1.3.1', script.read_text(), re.M)


def test_coble_compare(tmp_path):
    old = tmp_path / 'old.cbl'
    new = tmp_path / 'new.cbl'
    table = tmp_path / 'table.md'
    old.write_text(OLD_EXPORT)
    new.write_text(NEW_EXPORT)
    result = run_coble('compare', str(old), str(new), '--output', str(table))
    assert result.returncode == 1
    assert 'Same: 2   Changed: 2   Only in old: 1   Only in new: 0' in result.stdout
    assert re.search(r'^r-base +conda +4.4.1 +4.4.2 +version changed$', result.stdout, re.M)
    assert re.search(r'^XML +conda -> CRAN +3.99_0.17 +3.99-0.17 +source changed$', result.stdout, re.M)
    assert re.search(r'^leidenalg +pip +0.8.10 +- +only in old$', result.stdout, re.M)
    assert 'zlib' not in result.stdout
    assert '| Package | Source | Old | New | Result |\n|---|---|---|---|---|\n' in table.read_text()

    result = run_coble('compare', str(old), str(new), '--all')
    assert re.search(r'^zlib .* same$', result.stdout, re.M)


def test_coble_compare_listed_twice(tmp_path):
    old = tmp_path / 'old.cbl'
    new = tmp_path / 'new.cbl'
    old.write_text('pip:\n  - scikit_learn==1.5.0\n')
    new.write_text('conda:\n  - scikit-learn=1.7.2@conda-forge\npip:\n  - scikit_learn==1.5.0\n')
    result = run_coble('compare', str(old), str(new))
    assert re.search(r'^scikit_learn +conda 1.7.2, pip 1.5.0 +new$', result.stdout, re.M)
    # it is not a difference if both files have it
    result = run_coble('compare', str(new), str(new))
    assert result.returncode == 0
    assert re.search(r'^scikit_learn +conda 1.7.2, pip 1.5.0 +old and new$', result.stdout, re.M)


def test_coble_compare_environment_checks(tmp_path):
    old = tmp_path / 'old.cbl'
    new = tmp_path / 'new.cbl'
    packages = 'pip:\n  - requests==2.34.2\n\n'
    both = '# pip check, problems found in this environment:\n#  - a 1.0 requires b, which is not installed.\n'
    old.write_text(packages + both)
    new.write_text(packages + both + '#  - requests 2.34.2 requires certifi, which is not installed.\n')
    result = run_coble('compare', str(old), str(new))
    assert re.search(r'^pip check +a 1.0 requires b, which is not installed. +old and new$', result.stdout, re.M)
    assert re.search(r'^pip check +requests 2.34.2 requires certifi, which is not installed. +new$', result.stdout, re.M)
    # an export with no check cannot show that the problems are new
    old.write_text(packages)
    assert 'Only the new file has a pip check result' in run_coble('compare', str(old), str(new)).stdout

    old.write_text(packages + '# conda doctor, no problems found\n')
    new.write_text(packages + '# conda doctor, problems found in this environment:\n'
                   '#  - jaxlib requires libgrpc >=1.56.2,<1.57.0a0, which conda has not installed\n')
    result = run_coble('compare', str(old), str(new))
    assert re.search(r'^conda doctor +jaxlib requires libgrpc .* not installed +new$', result.stdout, re.M)
    assert 'Only the' not in result.stdout


def test_coble_compare_same_and_invalid(tmp_path):
    old = tmp_path / 'old.cbl'
    old.write_text(OLD_EXPORT)
    result = run_coble('compare', str(old), str(old))
    assert result.returncode == 0
    assert 'No differences found' in result.stdout
    assert run_coble('compare', str(old)).returncode == 2
    assert run_coble('compare', str(old), 'missing.cbl').returncode == 2


def test_coble_invalid():
    """Test that the small env runs."""
    result = subprocess.run([
        'bash', 'code/coble', 'build', '--recipe', 'invalid.cbl', '--env', 'x'
    ], cwd=cwd, capture_output=True, text=True)
    assert result.returncode == 1
    assert 'usage' in result.stdout.lower() or 'help' in result.stdout.lower()

def test_coble_small():
    """Test that the small env runs."""
    result = subprocess.run([
        'bash', 'code/coble', 'build', '--recipe', 'tests/fixtures/small.cbl', '--env', 'xxsmall'
    ], cwd=cwd, capture_output=True, text=True)
    assert result.returncode == 0
    assert 'usage' in result.stdout.lower() or 'help' in result.stdout.lower()

if __name__ == "__main__":
    test_coble_small()