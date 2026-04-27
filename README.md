# gdfkube-bootstrap

Helm chart that produces the ArgoCD app-of-apps tree the gdfkube
provisioning pipeline syncs at the end of `infra_workloads`.

The repo replaces the legacy `gdfkube-infra-config/Taskfile.yaml` sed
pipeline with a Helm-native approach: every Gitea URL is composed from
`gitea.externalUrl` + `gitea.owner` chart values, injected at sync time
by the AgnosticD `ocp4_workload_gitops_bootstrap` role through its
`_helm_values` parameter.

## Layout

```text
gdfkube-bootstrap/
  Chart.yaml                                # Helm chart metadata (apiVersion v2)
  values.yaml                               # default values (gitea.* sentinels, repos.*, paths.*)
  templates/
    _helpers.tpl                            # gdfkube.repoURL + gdfkube.commonLabels
    appproject-gdfkube-platform.yaml        # AppProject: gdfkube-platform (platform tier)
    appproject-gdfkube-org.yaml             # AppProject: gdfkube-apps (application tier)
    application-platform-namespaces.yaml    # platform-namespaces -> gdfkube-infra/platform/namespaces/
    application-platform-rhacm.yaml         # platform-rhacm     -> gdfkube-infra/platform/rhacm/
    application-mongodb.yaml                # gdfkube-mongodb    -> applications/.../mongodb
    application-kafka.yaml                  # gdfkube-kafka      -> applications/.../kafka
    application-camel-consumer.yaml         # gdfkube-camel      -> applications/.../camel-consumer
    application-camel-gitea-rbac.yaml       # gdfkube-camel-gitea-rbac
    application-portal.yaml                 # gdfkube-portal     -> applications/.../node-app
    applicationset-org-repos.yaml           # org-infra-discovery ApplicationSet
  .yamllint                                 # lint config (mirrors tests/.yamllint-bootstrap.yml)
  .gitignore
  README.md                                 # this file
```

## Sync flow

1. AgnosticD's `ocp4_workload_gitea_operator` mirrors `gdfkube-bootstrap`
   from GitHub into the in-cluster Gitea (Gitea repos are public — no
   Repository Secret needed).
2. AgnosticD's `ocp4_workload_gitops_bootstrap` creates a single ArgoCD
   `Application` named `bootstrap` in `openshift-gitops`. Its
   `spec.source.repoURL` points at
   `http://gitea-gitea.<apps-domain>/<owner>/gdfkube-bootstrap.git`,
   `path: ""` (chart at repo root), and `spec.source.helm.values:` is
   populated from `ocp4_workload_gitops_bootstrap_helm_values` in
   `config.yaml`.
3. ArgoCD's repo-server invokes Helm to render the chart with those
   values. The two AppProjects, the seven Applications, and the one
   ApplicationSet (including the org-infra-discovery one) are produced
   in a single sync — fixing the previous Phase-3 finding F-B where the
   discovery tree was orphaned by a separate kustomize overlay.

## Templating contract

Every `repoURL` is composed via the `gdfkube.repoURL` helper:

```yaml
repoURL: {{ include "gdfkube.repoURL" (dict "root" $ "repo" .Values.repos.infra) }}
```

The helper concatenates `.Values.gitea.externalUrl`,
`.Values.gitea.owner`, and the caller-supplied repo name. Pass any
repo key from `.Values.repos.*` (`infra`, `portal`, `orgDiscovery`).

The chart's `values.yaml` ships intentionally bogus defaults
(`https://gitea.OVERRIDE-ME.local`, `OVERRIDE-ME` for the owner). An
unparameterised `helm template` therefore produces output containing
the literal `OVERRIDE-ME`, which the test suite asserts against — any
future hardcoding of a real host into `values.yaml` is caught by
`tests/test-helm-template.sh`'s default-render assertion.

## AppProject / Application reference contract

| Application | spec.project |
| --- | --- |
| platform-namespaces | `gdfkube-platform` |
| platform-rhacm | `gdfkube-platform` |
| gdfkube-mongodb | `gdfkube-apps` |
| gdfkube-kafka | `gdfkube-apps` |
| gdfkube-camel | `gdfkube-apps` |
| gdfkube-camel-gitea-rbac | `gdfkube-apps` |
| gdfkube-portal | `gdfkube-apps` |
| org-infra-discovery (ApplicationSet template) | `gdfkube-platform` |

Both AppProjects (`gdfkube-platform` and `gdfkube-apps`) are produced
by the same chart, so every Application's `project:` reference resolves
during sync — fixing Phase-3 finding F-C.

## What is intentionally NOT in this chart

- **Operator subscriptions** (AMQ Streams, Camel-K) — delivered by
  native AgnosticD roles `ocp4_workload_amq_streams` and
  `ocp4_workload_camelk`.
- **Custom ArgoCD CR tuning** (`resourceInclusions`,
  `extraConfig.ignoreResourceUpdates`, `controller.env` QPS/BURST,
  `sso.dex`) — documented as post-provision `oc apply` / `oc patch`
  steps in `/workspace/gdfkube/README.md`.
- **APF FlowSchema + PriorityLevelConfiguration** — README post-provision step.
- **OLMConfig `disableCopiedCSVs`** — README post-provision step.
- **Repository Secrets** — Gitea is public; ArgoCD reaches it
  unauthenticated.

## How this repo is mirrored from GitHub

Push the contents under `/workspace/gdfkube/repos/gdfkube-bootstrap/`
to the repo declared in `config.yaml`'s
`ocp4_workload_gitea_operator_repositories_list` (typically
`https://github.com/gdfkube/gdfkube-bootstrap`). Once that GitHub repo
exists, every subsequent provisioning run mirrors the contents into
Gitea and the bootstrap Application picks them up automatically.

```sh
cd /workspace/gdfkube/repos/gdfkube-bootstrap
git init
git remote add origin git@github.com:gdfkube/gdfkube-bootstrap.git
git add -A
git commit -m "Add gdfkube-bootstrap initial Helm chart"
git push -u origin main
```

## Local validation

```sh
bash /workspace/gdfkube/tests/run-all.sh
```

Tools required:

| Tool | Purpose | If missing |
| --- | --- | --- |
| `helm` | Render the chart | `dnf install helm` or `curl -fsSL https://raw.githubusercontent.com/helm/helm/main/scripts/get-helm-3 \| bash` |
| `yamllint` | Lint chart-root YAML and rendered output | `pip install --user yamllint` |
| `kubeconform` (optional) | CRD-aware schema validation in `test-argocd-schemas.sh` | `go install github.com/yannh/kubeconform/cmd/kubeconform@latest` |

When `kubeconform` is missing, `test-argocd-schemas.sh` exits 2 (tool
error) rather than failing the bootstrap; this is acceptable for the
local container environment, but CI should install kubeconform.

## Iterating

```sh
# Render with the same values the test harness uses:
helm template gdfkube-bootstrap /workspace/gdfkube/repos/gdfkube-bootstrap/ \
  --set gitea.externalUrl="http://gitea.test.local" \
  --set gitea.owner="testowner"

# Lint chart-root YAML (templates/ uses Helm syntax that yamllint
# cannot parse — lint the rendered output instead):
yamllint /workspace/gdfkube/repos/gdfkube-bootstrap/Chart.yaml \
         /workspace/gdfkube/repos/gdfkube-bootstrap/values.yaml

# Optional: validate against ArgoCD CRD schemas (requires kubeconform):
helm template gdfkube-bootstrap /workspace/gdfkube/repos/gdfkube-bootstrap/ \
  --set gitea.externalUrl="http://gitea.test.local" \
  --set gitea.owner="testowner" \
  | kubeconform -strict -summary -ignore-missing-schemas \
      -schema-location default \
      -schema-location 'https://raw.githubusercontent.com/datreeio/CRDs-catalog/main/{{ .Group }}/{{ .ResourceKind }}_{{ .ResourceAPIVersion }}.json'
```
