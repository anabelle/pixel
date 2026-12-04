#!/usr/bin/env bash
# Deploy de producción de pixel: GitHub Actions → VPS. Es el cuerpo del heredoc de
# .github/workflows/deploy-production.yml, extraído tal cual (2026-12-04, sib #117).
# Lo ejecuta el wrapper forced-command developero/bin/pixel-deploy.sh (llave
# github-actions-deploy con command= + restrict): nada llega por stdin.
set -e
cd /home/pixel/pixel || exit 1

# Guard: NO pisar trabajo en curso. El VPS es el árbol de trabajo vivo
# de agentes — un reset --hard sobre cambios locales destruye trabajo.
git fetch origin master
if ! git diff --quiet || ! git diff --cached --quiet; then
  echo "⏸️  ABORT: parent tiene cambios locales sin commit — deploy diferido"
  exit 1
fi
for sub in lnpixels pixel-agent pixel-landing syntropy-core; do
  [ -e "$sub/.git" ] || continue
  if ! git -C "$sub" diff --quiet 2>/dev/null || ! git -C "$sub" diff --cached --quiet 2>/dev/null; then
    echo "⏸️  ABORT: submodule $sub tiene cambios locales sin commit — deploy diferido"
    exit 1
  fi
done

echo "📥 Fetching latest code..."
git reset --hard origin/master

echo "📦 Updating submodules..."
git submodule update --init --recursive

echo "🔧 Fixing git remote URLs for SSH push..."
# git reset restores HTTPS push URLs, but we need SSH for deploy key auth
git remote set-url --push origin git@github.com:anabelle/pixel.git
for dir in lnpixels pixel-agent pixel-landing syntropy-core; do
  if [ -d "$dir/.git" ] || [ -f "$dir/.git" ]; then
    cd "$dir"
    git remote set-url origin git@github.com:anabelle/${dir}.git 2>/dev/null || true
    git remote set-url --push origin git@github.com:anabelle/${dir}.git 2>/dev/null || true
    cd /home/pixel/pixel
  fi
done

echo "🏗️  Rebuilding containers..."
docker compose build api web landing

echo "🔄 Restarting services..."
# postgres V1 está detenido por diseño — levantar solo los servicios vivos
docker compose up -d api web landing nginx

echo "⏳ Waiting for services to start..."
sleep 10

echo "🔄 Reloading nginx..."
docker exec pixel-nginx-1 nginx -s reload || docker restart pixel-nginx-1

echo "🧹 Cleaning up..."
docker image prune -f

echo "✅ Deployment complete!"
