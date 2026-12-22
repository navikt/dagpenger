#!/usr/bin/env bash

meta --json project list | jq -r '.results[].data.name | select(. != ".")' | while read -r project; do
  if ! grep -q "includeBuild \"$project\"" settings.gradle; then
    echo "includeBuild \"$project\"" >> settings.gradle
  fi
done