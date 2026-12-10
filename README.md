# Mini PaaS privé : Proxmox + Terraform + Flask

Plateforme qui déploie une application web depuis un dépôt GitHub public,
sans connaissance en administration système.

## Architecture (4 couches)
1. Présentation : interface web (`backend/static/index.html`)
2. Application : backend Flask (validation, allocation d'IP, pilotage de Terraform)
3. Infrastructure : Terraform + provider bpg/proxmox (création des conteneurs LXC)
4. Exécution : conteneur LXC avec Nginx, systemd et l'application

## Flux d'un déploiement
Formulaire -> POST /api/deploy -> validation + IP libre -> dossier de travail
-> terraform apply -> création du LXC -> SSH -> install_framework.sh
-> deploy_app.sh -> statut "en ligne" -> DELETE = terraform destroy

## Frameworks gérés
Flask (testé), site statique (testé), Node.js (script prêt, non testé).

## Lancement
    source ~/.paas_env        # TF_VAR_pm_token et TF_VAR_ssh_public_key
    cd backend
    python3 -m venv venv && source venv/bin/activate
    pip install flask
    python app.py             # http://IP:5000

## Sécurité
Validation par regex et liste blanche, jeton Proxmox en variable
d'environnement, utilisateur applicatif non privilégié.

## Limites
LXC uniquement (pas de KVM sur la machine de test), dépôts publics,
HTTP sans domaine, état stocké en JSON.
