# The Linux test environment: Debian, with what the tools need. tests/in-docker
# builds it and runs the tests in it, and so does the Tests workflow, so a run on
# a laptop and a run on GitHub test the same thing.
FROM debian:trixie-slim
RUN apt-get update \
 && apt-get install -y --no-install-recommends bash ca-certificates curl gh git jq \
 && rm -rf /var/lib/apt/lists/*
