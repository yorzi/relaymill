FROM node:24-bookworm-slim AS node
FROM ruby:4.0.10-slim-bookworm AS base
WORKDIR /rails
ENV RAILS_ENV=production BUNDLE_DEPLOYMENT=1 BUNDLE_WITHOUT=development:test BUNDLE_PATH=/usr/local/bundle
FROM base AS build
RUN apt-get update -qq && apt-get install --no-install-recommends -y build-essential pkg-config libyaml-dev libsqlite3-dev git && rm -rf /var/lib/apt/lists/*
COPY .ruby-version Gemfile Gemfile.lock ./
RUN gem install bundler -v 4.0.24 --no-document && bundle install --jobs 2 --retry 3
COPY --from=node /usr/local/bin/node /usr/local/bin/node
COPY --from=node /usr/local/lib/node_modules/npm /usr/local/lib/node_modules/npm
COPY package.json package-lock.json ./
RUN ln -s /usr/local/lib/node_modules/npm/bin/npm-cli.js /usr/local/bin/npm && npm ci --include=dev --no-audit --no-fund
COPY . .
RUN ln -s /usr/local/lib/node_modules/npm/bin/npx-cli.js /usr/local/bin/npx && mkdir -p app/assets/builds && SECRET_KEY_BASE_DUMMY=1 VITE_RUBY_SKIP_ASSETS_PRECOMPILE_INSTALL=true bin/rails assets:precompile

FROM base
COPY --from=build /usr/local/bundle /usr/local/bundle
# A private checkout can have 0600 files and 0700 directories. Compose runs
# as the caller's UID, while the application files in the image belong to root.
COPY --chmod=u=rwX,go=rX . .
COPY --chmod=u=rwX,go=rX --from=build /rails/public/ /rails/public/
RUN mkdir -p tmp/pids log storage && chown -R 1000:1000 tmp log storage
USER 1000:1000
RUN test -r Gemfile && test -r config/application.rb && test -x bin/rails && test -x bin/jobs
CMD ["bin/rails", "server", "-b", "127.0.0.1", "-p", "3000"]
