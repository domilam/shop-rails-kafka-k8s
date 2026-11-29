# Image de développement pour l'application Rails (Ruby + Node pour Vite/React)
FROM ruby:3.4-slim

RUN apt-get update -qq \
 && apt-get install -y --no-install-recommends \
      build-essential git curl pkg-config libpq-dev libyaml-dev postgresql-client \
 && rm -rf /var/lib/apt/lists/*

# Node.js (pour Vite) copié depuis l'image officielle
COPY --from=node:24-slim /usr/local/bin/node /usr/local/bin/node
COPY --from=node:24-slim /usr/local/lib/node_modules /usr/local/lib/node_modules
RUN ln -s /usr/local/lib/node_modules/npm/bin/npm-cli.js /usr/local/bin/npm \
 && ln -s /usr/local/lib/node_modules/npm/bin/npx-cli.js /usr/local/bin/npx \
 && node --version && npm --version

ENV BUNDLE_PATH=/usr/local/bundle \
    BUNDLE_JOBS=4 \
    RAILS_ENV=development

WORKDIR /rails
EXPOSE 3000
