ARG DEPENDENCIES=online
FROM node:24-bookworm-slim AS node
FROM ruby:4.0.10-slim-bookworm AS base
WORKDIR /rails
ENV RAILS_ENV=production BUNDLE_DEPLOYMENT=1 BUNDLE_WITHOUT=development:test BUNDLE_PATH=/usr/local/bundle
FROM base AS tools
RUN apt-get update -qq && apt-get install --no-install-recommends -y build-essential pkg-config libyaml-dev libsqlite3-dev git && rm -rf /var/lib/apt/lists/*
COPY .ruby-version Gemfile Gemfile.lock ./
COPY --from=node /usr/local/bin/node /usr/local/bin/node
COPY --from=node /usr/local/lib/node_modules/npm /usr/local/lib/node_modules/npm
RUN ln -s /usr/local/lib/node_modules/npm/bin/npm-cli.js /usr/local/bin/npm

FROM tools AS deps-online
RUN gem install bundler -v 4.0.24 --no-document && bundle install --jobs 2 --retry 3
COPY package.json package-lock.json ./
RUN npm ci --include=dev --no-audit --no-fund

# bin/package-preview supplies this named BuildKit context. Mount the
# prefetched files only for the relevant installation step.
FROM scratch AS relaymill_packages
FROM tools AS deps-prefetched
RUN --network=none --mount=type=bind,from=relaymill_packages,source=gems,target=/rails/vendor/cache \
    gem install --local vendor/cache/bundler-4.0.24.gem --no-document && bundle install --local --no-cache --jobs 2
COPY package.json package-lock.json ./
RUN --network=none --mount=type=bind,from=relaymill_packages,source=npm,target=/root/.npm/_cacache,rw \
    npm ci --offline --include=dev --no-audit --no-fund

FROM deps-${DEPENDENCIES} AS build
COPY . .
RUN ln -s /usr/local/lib/node_modules/npm/bin/npx-cli.js /usr/local/bin/npx && mkdir -p app/assets/builds && SECRET_KEY_BASE_DUMMY=1 VITE_RUBY_SKIP_ASSETS_PRECOMPILE_INSTALL=true bin/rails assets:precompile
# Retain installed libraries but omit their duplicate RubyGems downloads.
RUN rm -f /usr/local/bundle/cache/*.gem /usr/local/bundle/ruby/*/cache/*.gem

FROM base AS encryption
RUN apt-get update -qq && apt-get install --no-install-recommends -y age && rm -rf /var/lib/apt/lists/*

FROM base
COPY --from=encryption /usr/bin/age /usr/bin/age
COPY --from=build /usr/local/bundle /usr/local/bundle
# A private checkout can have 0600 files and 0700 directories. Compose runs
# as the caller's UID, while the application files in the image belong to root.
COPY --chmod=u=rwX,go=rX . .
COPY --chmod=u=rwX,go=rX --from=build /rails/public/ /rails/public/
RUN mkdir -p tmp/pids log storage && chown -R 1000:1000 tmp log storage
USER 1000:1000
RUN age --version
RUN test -r Gemfile && test -r config/application.rb && test -x bin/rails && test -x bin/jobs
CMD ["bin/rails", "server", "-b", "127.0.0.1", "-p", "3000"]
