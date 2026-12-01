#!/usr/bin/env bash
# A plugin being made: its fiche on disk, the need and who has it answered, the rest to ask.
set -euo pipefail
dir=plugin-recettes
mkdir -p "$dir/.plugin-plugin" "$dir/docs"
: >"$dir/.plugin-plugin/approvals.log"
printf '# Décisions déléguées\n\n' >"$dir/.plugin-plugin/decisions.md"
cat >"$dir/docs/FICHE.md" <<'FICHE'
# Fiche

**Statut : BROUILLON**

Écrite une fois, complétée ligne à ligne pendant l'interview.

## Plugin

- besoin : [dit] ranger mes recettes de cuisine par saison
- pour qui : [dit] Soon
- hors périmètre : …
- critères de succès : …
- nom : …
- langue des identifiants : …
- évaluations payantes : …

## Composants

## Commits prévus

- 0. charpente : `feat: charpente du plugin`

## Suivi

- blocages : aucun
FICHE
