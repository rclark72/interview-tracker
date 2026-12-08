# The Codespaces (and VS Code Dev Containers) image: the Ruby in .tool-versions,
# Redis 7 for Sidekiq, and what the locked gems need to build.
# Keep the Ruby tag in step with .tool-versions (spec/devcontainer_spec.rb checks).
FROM ruby:3.3.14-bookworm

RUN apt-get update \
 && DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends \
      redis-server sqlite3 libyaml-dev sudo \
 && rm -rf /var/lib/apt/lists/*

# A non-root user, as Codespaces expects, who owns the image's gem directory so
# bundle install works without sudo.
ARG USERNAME=vscode
RUN useradd --create-home --shell /bin/bash "$USERNAME" \
 && echo "$USERNAME ALL=(root) NOPASSWD:ALL" > "/etc/sudoers.d/$USERNAME" \
 && chmod 0440 "/etc/sudoers.d/$USERNAME" \
 && chown -R "$USERNAME" /usr/local/bundle

USER $USERNAME
