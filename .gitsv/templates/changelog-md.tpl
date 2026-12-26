{{- /* git-sv loads one custom template, so this file has both. */ -}}

{{- /* A bullet that starts with a capital and ends with a full stop. */ -}}
{{- define "bullet" }}
{{- $text := . | trim | trimSuffix "." }}
* {{ $text | trunc 1 | upper }}{{ $text | substr 1 -1 | replace "\n" "\n  " }}.
{{- end -}}

{{- define "sections" -}}
{{- $listed := list }}
{{- range $section := .Sections }}
  {{- $texts := list }}
  {{- if eq $section.SectionType "breaking-changes" }}
    {{- range $section.Messages }}{{ $texts = append $texts . }}{{ end }}
    {{- $listed = $texts }}
  {{- else }}
    {{- range $section.Items }}
      {{- /* A breaking change is already in its own section. */ -}}
      {{- if not (has .Message.Description $listed) }}
        {{- $scope := ternary "" (print " (" .Message.Scope ")") (eq .Message.Scope "") }}
        {{- $texts = append $texts (print (trimSuffix "." .Message.Description) $scope) }}
      {{- end }}
    {{- end }}
  {{- end }}
  {{- if $texts }}

## {{ if eq $section.SectionType "breaking-changes" }}{{ $section.Name }}{{ else }}{{ $section.SectionName }}{{ end }}
{{ range $texts }}{{ template "bullet" . }}{{ end }}
  {{- end }}
{{- end }}
{{- end -}}

{{- define "releasenotes-md.tpl" }}{{ template "sections" . }}{{ end -}}

{{- range $i, $release := . }}
{{- if $i }}

{{ end }}# doorbell {{ if $release.Tag }}{{ trimPrefix "v" $release.Release }}{{ else }}(development version){{ end }}
{{- template "sections" $release }}
{{- end }}
