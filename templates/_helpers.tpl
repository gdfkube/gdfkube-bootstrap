{{/*
gdfkube.repoURL — compose a Gitea repository URL from the chart's
gitea.externalUrl + gitea.owner values plus the repo name passed
by the caller.

Usage:
  repoURL: {{ include "gdfkube.repoURL" (dict "root" $ "repo" .Values.repos.infra) }}

The argument is a dict with two keys:
  - root: the Helm root context ($), so we can read .Values.gitea.*
  - repo: the unqualified repository name (e.g. "gdfkube-infra").
*/}}
{{- define "gdfkube.repoURL" -}}
{{- $url := .root.Values.gitea.externalUrl | trimSuffix "/" -}}
{{- $owner := .root.Values.gitea.owner -}}
{{- printf "%s/%s/%s.git" $url $owner .repo -}}
{{- end -}}
