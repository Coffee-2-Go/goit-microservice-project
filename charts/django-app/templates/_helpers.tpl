{{- define "django.image" -}}
{{ printf "%s:%s" (required "Set image.repository to the ECR URL" .Values.image.repository) (required "Set image.tag" .Values.image.tag | toString) | quote }}
{{- end -}}

{{- define "django.env" -}}
envFrom:
  - configMapRef:
      name: {{ .Release.Name }}-config
env:
  - name: SECRET_KEY
    valueFrom:
      secretKeyRef:
        name: {{ required "Set existingSecret" .Values.existingSecret }}
        key: SECRET_KEY
  - name: POSTGRES_PASSWORD
    valueFrom:
      secretKeyRef:
        name: {{ .Values.existingSecret }}
        key: POSTGRES_PASSWORD
{{- end -}}
