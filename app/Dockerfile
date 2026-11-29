# Image de PRODUCTION de la boutique (utilisée par Kubernetes).
#   docker build -t shop-web:1.0 .
# Multi-étapes : compilateurs, Node et node_modules restent dans l'étape "build" ;
# l'image finale ne contient que Ruby, les gems, le code et les assets compilés.

ARG RUBY_VERSION=3.4
FROM ruby:${RUBY_VERSION}-slim AS base
WORKDIR /rails
RUN apt-get update -qq \
 && apt-get install -y --no-install-recommends curl libpq5 libyaml-0-2 \
 && rm -rf /var/lib/apt/lists/*
ENV RAILS_ENV=production \
    BUNDLE_DEPLOYMENT=1 \
    BUNDLE_PATH=/usr/local/bundle \
    BUNDLE_WITHOUT="development:test"

# ------------------------------------------------------------------ build
FROM base AS build
RUN apt-get update -qq \
 && apt-get install -y --no-install-recommends build-essential git pkg-config libpq-dev libyaml-dev \
 && rm -rf /var/lib/apt/lists/*
COPY --from=node:24-slim /usr/local/bin/node /usr/local/bin/node
COPY --from=node:24-slim /usr/local/lib/node_modules /usr/local/lib/node_modules
# npm ET npx : vite_ruby lance Vite via npx pendant assets:precompile
RUN ln -s /usr/local/lib/node_modules/npm/bin/npm-cli.js /usr/local/bin/npm \
 && ln -s /usr/local/lib/node_modules/npm/bin/npx-cli.js /usr/local/bin/npx

# Dépendances d'abord : couches mises en cache tant que Gemfile.lock / package-lock.json ne changent pas
COPY Gemfile Gemfile.lock ./
RUN bundle install \
 && rm -rf ~/.bundle "${BUNDLE_PATH}"/ruby/*/cache "${BUNDLE_PATH}"/ruby/*/bundler/gems/*/.git \
 && bundle exec bootsnap precompile --gemfile
COPY package.json package-lock.json ./
RUN npm ci --no-audit --no-fund

COPY . .
RUN bundle exec bootsnap precompile app/ lib/
# Compile le CSS (Propshaft) et le bundle React (Vite) dans public/ ; clé factice suffisante pour cette étape
RUN SECRET_KEY_BASE_DUMMY=1 bin/rails assets:precompile \
 && rm -rf node_modules tmp/cache

# ------------------------------------------------------------------ image finale
FROM base
COPY --from=build "${BUNDLE_PATH}" "${BUNDLE_PATH}"
COPY --from=build /rails /rails

# Utilisateur non root
RUN groupadd --system --gid 1000 rails \
 && useradd rails --uid 1000 --gid 1000 --create-home --shell /bin/bash \
 && mkdir -p tmp log \
 && chown -R rails:rails tmp log
USER 1000:1000

EXPOSE 3000
CMD ["bin/rails", "server", "-b", "0.0.0.0", "-p", "3000"]
