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
    for command in ['template', 'build', 'export', 'network', 'me', 'validate']:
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