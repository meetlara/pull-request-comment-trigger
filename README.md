# Pull Request Comment Trigger

Look for a "trigger word" in a pull-request description or comment, so that later steps can know whether or not to run.

Originally a fork of [Khan/pull-request-comment-trigger](https://github.com/Khan/pull-request-comment-trigger). It is now a
[composite action](https://docs.github.com/en/actions/sharing-automations/creating-actions/creating-a-composite-action) written in
bash (`trigger.sh`), with no npm dependencies and no `dist/` bundle: there is nothing to audit or rebuild. It only uses `jq` and the
`gh` CLI, both preinstalled on GitHub-hosted runners.

The comment body reaches the script through an environment variable, never interpolated into it, so a comment cannot inject commands.

## Example usage in a workflow

Your workflow needs to listen to the following events:

```yaml
on:
  pull_request:
    types: [opened]
  issue_comment:
    types: [created]
```

And then you can use the action in your jobs like this:

```yaml
jobs:
  deploy:
    runs-on: ubuntu-latest
    steps:
      - uses: meetlara/pull-request-comment-trigger@master
        id: check
        with:
          trigger: '@deploy'
          prefix_only: true
          reaction: rocket
        env:
          GITHUB_TOKEN: '${{ secrets.GITHUB_TOKEN }}'
      - run: 'echo Found it!'
        if: steps.check.outputs.triggered == 'true'
```

You can also pass arguments in your comment, e.g. `@deploy dev`:

```yaml
      - uses: meetlara/pull-request-comment-trigger@master
        id: check
        with:
          trigger: '@deploy **'
          allow_arguments: true
      - run: 'echo "Deploy on $ENVIRONMENT"'
        if: steps.check.outputs.triggered == 'true'
        env:
          ENVIRONMENT: ${{ fromJson(steps.check.outputs.arguments)[0] }}
```

Pass outputs that come from the comment through `env`, as above, rather than writing `${{ ... }}` inside `run:`.

The reaction must be one of the [reaction types](https://docs.github.com/en/rest/reactions/reactions#about-reactions). If you set a
reaction, you have to provide the `GITHUB_TOKEN` env variable, and the workflow needs `issues: write` or `pull-requests: write`.

## Inputs

| Input | Required? | Description |
| ----- | --------- | ----------- |
| trigger | Yes | The string to look for in pull-request descriptions and comments. For example "#build/android". |
| prefix_only | No (default 'false') | With `allow_arguments`, the trigger must match the whole comment. Without it, the comment must always start with the trigger. |
| reaction | No (default '') | If set, the specified emoji "reaction" is put on the comment to indicate that the trigger was detected. For example, "rocket". |
| allow_arguments | No (default 'false') | If 'true', each ` **` in the trigger matches one word of the comment, returned in `arguments`. The trigger is used as a bash (ERE) regex, where `.` also matches a newline. |

## Outputs

| Output | Description |
| ------ | ----------- |
| triggered | 'true' or 'false' depending on if the trigger phrase was found. |
| comment_body | The comment body. |
| arguments | The comment arguments, as a JSON array. |

## Testing

`bash tests/trigger.test.sh` runs `trigger.sh` against simulated events, locally or in CI.

`.github/workflows/test.yml` runs those tests and then the action from the repo itself (`uses: ./`) on every pull request. Start the PR description with
`#composite-test` to also exercise the match and the reaction. Once merged, commenting `#composite-test` on a PR tests the comment path.
