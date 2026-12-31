# Tokens and private repositories

A token is a password that lets a program use your GitHub or GitLab account. You need one for two things:

- **Recipes with many GitHub packages.** GitHub limits how much you can download without one.
- **Private repositories.**

**Never write a token in a recipe.** `COBLE` runs exactly what the recipe says, so the token would also be in the `.sh`, `.done` and log files, and in the copy of the recipe kept inside the environment or image.

Give every token an expiry date.

## GitHub
Create a token at [github.com/settings/tokens](https://github.com/settings/tokens). For public packages it needs no scopes at all. For your private repositories, a classic token needs the `repo` scope.

Add it to your `~/.bashrc`:
```bash
export GITHUB_PAT="ghp_your-token"
```

`r-github:` packages use it automatically, and so do Docker and Singularity builds, without saving it in the image:
```yaml
r-github:
  - my-group/my-private-package
```

## Python packages from a private repository
`pip` uses `git` to download these, so give the token to `git`. It then adds the token itself, and the recipe only has the plain address. This also works for `git clone` in a `bash:` section.

**Step 1.** Create a token. In GitLab this is in your profile under *Access tokens*, and it only needs the `read_repository` scope.

**Step 2.** Add this to the file `~/.gitconfig`, with your own server and token:
```ini
[url "https://oauth2:YOUR_TOKEN@gitlab.example.org/"]
    insteadOf = https://gitlab.example.org/
```

**Step 3.** Stop other users reading that file. On a shared cluster the administrators still can:
```bash
chmod 600 ~/.gitconfig
```

**Step 4.** Check it works. This should list the branches without asking for a password:
```bash
git ls-remote https://gitlab.example.org/my-group/my-package.git
```

**Step 5.** Use the plain address in the recipe. Add `@` and a tag or commit to pin the version:
```yaml
pip:
  - git+https://gitlab.example.org/my-group/my-package.git@v1.0
```

For a private GitHub repository do the same with `github.com` in place of `gitlab.example.org`.

Do this on every machine you build on. Anyone rebuilding from your recipe needs their own token and access to the repository.

## R packages from a private GitLab
`r-github:` is only for GitHub, and the `git` setting above is not used for R packages. Use `install_gitlab` in a `bash:` section instead:
```yaml
bash:
  - Rscript -e 'remotes::install_gitlab("my-group/my-package@v1.0", host="gitlab.example.org", upgrade="never")'
```

It reads the token from `GITLAB_PAT`, which you can add to your `~/.bashrc`. This token needs the `read_api` scope:
```bash
export GITLAB_PAT="glpat-your-token"
```

An export lists `bash:` lines as comments and does not run them, so add this line to the export yourself if you build from it.

## Container builds
Only `GITHUB_PAT` is passed into Docker and Singularity builds. Your `~/.gitconfig` and `GITLAB_PAT` are not, so private GitLab packages cannot be installed there, and nor can private `pip` packages from GitHub. Do not put the token in the recipe to get round this, as the recipe is saved inside the image.

## Exports
`COBLE` removes logins and tokens from the web addresses it writes in an export. It cannot recognise a token written any other way, for example in a `bash:` line, so check an export before you share it.

## If a token has been shared by accident
1. **Cancel it straight away**, in the same GitHub or GitLab settings page where you created it. This is the only step that makes it safe.
2. Create a new one.
3. Delete it from the file. The old version is still in the git history, which is why it has to be cancelled first.
