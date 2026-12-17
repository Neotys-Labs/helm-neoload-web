# Development

## Recommended editor

VS Code configuration is part of the repo in `.vscode/extensions.json` and `.vscode/settings.json`.

## Helm unit tests

Install the helm-unittest plugin:
```bash
helm plugin install https://github.com/helm-unittest/helm-unittest
```

Conventions:
- Place test files under tests/ with suffix _test.yaml.
- Run from repo root against the chart directory (example: charts/neoload-web).

Common commands:
```bash
# Run all unit tests
helm unittest ./
```

## Branching and release model

- `master` is the default branch for next-release chart development.
- Maintenance branches follow the `stable/v_<YYYY>_<M>_x` convention aligned with NeoLoad Web On-Premise release lines:
  - `stable/v_2026_1_x`: Helm chart `3.0.x` (`appVersion` `2026.1.x`)
  - `stable/v_2026_2_x`: Helm chart `3.1.x` (`appVersion` `2026.2.x`)
  - `stable/v_2026_3_x`: Helm chart `3.2.x` (`appVersion` `2026.3.x`)
- Each branch keeps semantic versioning for the chart (`version` in `Chart.yaml`) and pins the target NeoLoad Web public version in `appVersion`.
- `master` and `stable/*` branches are protected against deletion and force-push.
- Publishing via `.github/workflows/publish-chart.yaml`:
  - `development` and `incubator` channels can run from `master`, feature branches, or `stable/*` branches.
  - `stable` channel is restricted to `stable/*` branches.