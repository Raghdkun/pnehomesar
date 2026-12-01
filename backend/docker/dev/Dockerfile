# Development image for the app, queue and scheduler containers.
# Production has its own multi-stage image (see deploy/).
FROM serversideup/php:8.5-cli

USER root

# The queue worker runs glTF Transform (a Node.js tool) to make phone-sized
# copies of uploaded models.
COPY --from=node:24-slim /usr/local/bin/node /usr/local/bin/node
COPY --from=node:24-slim /usr/local/lib/node_modules /usr/local/lib/node_modules
RUN ln -s ../lib/node_modules/npm/bin/npm-cli.js /usr/local/bin/npm \
    && npm install --global @gltf-transform/cli@4.5.1 \
    && npm cache clean --force

# KTX-Software: compresses textures for the HD copy.
COPY install-ktx.sh /usr/local/bin/install-ktx
RUN install-ktx && rm /usr/local/bin/install-ktx

ENV OPTIMIZER_BINARY=gltf-transform

USER www-data
